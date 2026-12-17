#!/usr/bin/env node
// Usage: node watch.mjs <RUN> [--ack <n>] [--publish] [--stale-minutes 45] [--interval-seconds 60] [--board-minutes 5] [--thread-minutes 15]
//        node watch.mjs <RUN> --stop
// Loops until an actionable event, then prints one line "EVENT <kind> ... #<n>" (<n>: its number) and exits 0:
//   stale <id> <minutes> | merged <id> <pr url> | merged-layer <id> <pr url> | closed <id> <pr url>
//   | ci-fail <id> <pr url> <sha> | ready <id> <pr url> <sha> | thread <id> <pr url> <comment url>...
//   | room <destination> | pressure <reason> | publish-due <hash>
// Events queue in <RUN>/.watch/state.json and print one per start, oldest first; each stays until a start with
// --ack <n> at or past its number: until then every start prints it again first (a consumer that lost it, after a
// compaction, a session restart or a missed wake, gets it back). From the third print on, a start logs the miss to
// <RUN>/.watch/log and waits before printing, doubling from --interval-seconds up to 30 minutes. "EVENT stop"
// (RUN/STOP exists) carries no number. These print "EVENT error <reason>" and exit 2: run-dir-missing,
// bad-option <name>, already-running <pid> (one watcher per RUN; the running one stays).
// --stop: ends the running watcher (one whose start time it can verify) and prints "stopped <pid>" or "not-running" (exit 0), or "EVENT error
// stop-failed <pid>" (exit 2).
// `ready` fires when an open PR's merge blockers the PR owner may be asleep through clear: on its head, a required
// or changes-requested review held it, a thread was unresolved, or GitHub reported BLOCKED with the checks passing,
// and now the review
// allows a merge, no thread is unresolved, the effective checks pass and GitHub's merge state is CLEAN, HAS_HOOKS
// or UNSTABLE. It fires once per such clearing; a
// blocker that comes back arms it again. CI turning green alone never fires it (the owner watches its own CI).
// `merged` fires when every PR of the step has merged; `merged-layer` for a layer while others are not merged;
// `closed` when a PR closes unmerged (the step then never fires `merged`).
// `ci-fail` fires once per failing attempt (/babysit-pr's failureId) among the effective checks
// pr-snapshot.mjs reads (as /babysit-pr classifies them): again on the same SHA when a rerun or another job fails anew.
// `thread` lists new feedback: comments by anyone but the PR author in unresolved review threads, on an open
// PR or within 24h of its merge; after the merge, also people's PR comments. Each comment is listed once. On an
// open PR a comment is listed only once it has stayed in an unresolved thread for --thread-minutes, so feedback
// the PR owner's own babysit watcher settles in time never wakes the lead.
// A PR merged more than 24h ago is not polled again; a closed one is looked at every 10 minutes, and watched
// again once reopened.
// worker.md's `pr:` may list several PR URLs (a stack), comma- or space-separated; a value with no URL
// (none, evidence-only) is skipped, and so, logged once, is a URL off the trusted hosts (pr-url.mjs) and a
// .capacity destination that is not a name; a step with a skipped URL never fires `merged`. Every other PR change
// goes to <RUN>/.watch/log. Each event fires once.
// Every 10 minutes per destination, and at once for a new marker, `admit.sh --check session` runs on each destination
// named in a slots/<slot>.capacity file, and on this machine when the repo sets `Capacity` or a `Placement` naming
// remote or auto: `room` fires when that check passes while a step waits there;
// `pressure` once per pressured episode on this machine (`room`: references/placement.md § Releasing; `pressure`:
// placement.md § Capacity, handled in references/roles/impl-lead.md § Every round).
// Each tick also starts a detached render.mjs --if-older <board-minutes, default 5> (references/run-board.md), and STOP a
// forced one, so the board shows the pause; neither is awaited, and neither touches the watcher's output.
// With --publish, each tick also reads `render.mjs --status`; `publish-due` fires when it reports a candidate hash
// with `due yes` and `publisher impl-lead`: at once for a new hash, and again for the same one while it stays due
// (no receipt yet), 30 minutes after the last wake, then 60, 120, and every 240.
import { execFileSync, spawn, spawnSync } from "node:child_process";
import {
  appendFileSync,
  existsSync,
  linkSync,
  mkdirSync,
  readFileSync,
  readdirSync,
  renameSync,
  statSync,
  unlinkSync,
  writeFileSync,
  writeSync,
} from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

import { parsePrUrl, trustedHosts } from "./pr-url.mjs";

const out = (line) => writeSync(1, `${line}\n`);
const args = process.argv.slice(2);
const run = args[0];
if (!run || !existsSync(run)) {
  out(`EVENT error run-dir-missing ${run ?? ""}`);
  process.exit(2);
}
const opt = (name, fallback, min = Number.MIN_VALUE) => {
  const i = args.indexOf(`--${name}`);
  const raw = i > 0 ? String(args[i + 1] ?? "").trim() : undefined;
  const value = raw === undefined ? fallback : raw === "" ? NaN : Number(raw);
  if (!Number.isFinite(value) || value < min) {
    out(`EVENT error bad-option ${name}`);
    process.exit(2);
  }
  return value;
};
const staleMinutes = opt("stale-minutes", 45);
const intervalMs = opt("interval-seconds", 60) * 1000;
const boardMinutes = opt("board-minutes", 5);
const threadMs = opt("thread-minutes", 15, 0) * 60_000;
const ack = (() => {
  const i = args.indexOf("--ack");
  if (i < 0) return undefined;
  if (!/^\d{1,9}$/.test(String(args[i + 1] ?? ""))) {
    out("EVENT error bad-option ack");
    process.exit(2);
  }
  return Number(args[i + 1]);
})();
const publish = args.includes("--publish");
const renderBoard = (...extra) => {
  try {
    spawn(process.execPath, [join(dirname(fileURLToPath(import.meta.url)), "render.mjs"), run, ...extra], { detached: true, stdio: "ignore" })
      .on("error", () => {})
      .unref();
  } catch {}
};

const watchDir = join(run, ".watch");
const stateFile = join(watchDir, "state.json");
const logFile = join(watchDir, "log");
mkdirSync(watchDir, { recursive: true });

const lockFile = join(watchDir, "lock");
const started = (pid) => {
  const r = spawnSync("ps", ["-o", "lstart=", "-p", String(pid)], { encoding: "utf8", env: { ...process.env, LC_ALL: "C" } });
  return r.error || r.status !== 0 ? "" : r.stdout.trim();
};
const registration = JSON.stringify({ pid: process.pid, started: started(process.pid) });
const holder = (text) => {
  try {
    const { pid, started: at } = JSON.parse(text);
    if (!Number.isInteger(pid) || pid <= 1) return undefined;
    process.kill(pid, 0);
    const now = started(pid);
    return at === "" || now === "" || now === at ? pid : undefined;
  } catch (err) {
    return err.code === "EPERM" ? JSON.parse(text).pid : undefined;
  }
};
if (args.includes("--stop")) {
  let text = "";
  try {
    text = readFileSync(lockFile, "utf8");
  } catch {}
  const pid = holder(text);
  if (pid === undefined) {
    out("not-running");
    process.exit(0);
  }
  const verified = () => {
    try {
      const at = JSON.parse(text).started;
      return at !== "" && started(pid) === at;
    } catch {
      return false;
    }
  };
  if (!verified()) {
    out(`EVENT error stop-failed ${pid}`);
    process.exit(2);
  }
  const gone = () => {
    try {
      process.kill(pid, 0);
    } catch (err) {
      return err.code === "ESRCH";
    }
    return /^Z/.test(spawnSync("ps", ["-o", "stat=", "-p", String(pid)], { encoding: "utf8" }).stdout?.trim() ?? "");
  };
  const wait = (ms) => {
    for (let i = 0; i < ms / 100 && !gone(); i++) spawnSync("sleep", ["0.1"]);
  };
  try {
    process.kill(pid, "SIGTERM");
  } catch {}
  wait(5000);
  if (!gone() && verified()) {
    try {
      process.kill(pid, "SIGKILL");
    } catch {}
    wait(2000);
  }
  if (!gone()) {
    out(`EVENT error stop-failed ${pid}`);
    process.exit(2);
  }
  try {
    if (readFileSync(lockFile, "utf8") === text) unlinkSync(lockFile);
  } catch {}
  out(`stopped ${pid}`);
  process.exit(0);
}
let locked = false;
for (let attempt = 0; attempt < 2 && !locked; attempt++) {
  try {
    const tmp = `${lockFile}.${process.pid}`;
    writeFileSync(tmp, registration);
    try {
      linkSync(tmp, lockFile);
    } finally {
      unlinkSync(tmp);
    }
    locked = true;
  } catch {
    let text = "";
    try {
      text = readFileSync(lockFile, "utf8");
    } catch {}
    const pid = holder(text);
    if (pid !== undefined) {
      out(`EVENT error already-running ${pid}`);
      process.exit(2);
    }
    try {
      if (readFileSync(lockFile, "utf8") === text) unlinkSync(lockFile);
    } catch {}
  }
}
if (!locked) {
  out("EVENT error already-running");
  process.exit(2);
}
process.on("exit", () => {
  try {
    if (readFileSync(lockFile, "utf8") === registration) unlinkSync(lockFile);
  } catch {}
});
for (const [sig, code] of [["SIGINT", 130], ["SIGTERM", 143], ["SIGHUP", 129]]) process.on(sig, () => process.exit(code));

const load = () => {
  try {
    return JSON.parse(readFileSync(stateFile, "utf8"));
  } catch {
    return {};
  }
};
const seen = load();
const NAME = /^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$/;
const own = (map, key) => (Object.hasOwn(map, key) ? map[key] : (map[key] = {}));
const entry = (id) => own(seen, id);

const field = (text, key) => text.match(new RegExp(`^${key}:\\s*(.+)$`, "m"))?.[1].trim();

const checkpoints = () => {
  const stepsDir = join(run, "steps");
  if (!existsSync(stepsDir)) return [];
  return readdirSync(stepsDir)
    .filter((id) => NAME.test(id) && existsSync(join(stepsDir, id, "worker.md")))
    .map((id) => {
      const file = join(stepsDir, id, "worker.md");
      let text;
      try {
        text = readFileSync(file, "utf8");
      } catch {
        return undefined;
      }
      const lastSeen = Math.max(Date.parse(field(text, "heartbeat") ?? "") || 0, statSync(file).mtimeMs);
      const urls = (field(text, "pr") ?? "").split(/[\s,]+/).filter((p) => /^https?:\/\//.test(p));
      const prs = urls.flatMap((p) => {
        const pr = parsePrUrl(p, hosts);
        if (!pr) skipOnce(id, p, `not a PR URL on a trusted host (${[...hosts].join(", ")})`);
        return pr ? [pr.url] : [];
      });
      return { id, lastSeen, state: field(text, "state"), prs, skipped: prs.length < urls.length };
    })
    .filter(Boolean);
};

const prView = (url) => {
  const out = execFileSync(
    "gh",
    ["pr", "view", url, "--json", "state,headRefOid,mergeStateStatus,reviewDecision,statusCheckRollup,mergedAt"],
    { encoding: "utf8", stdio: ["ignore", "pipe", "ignore"], timeout: 60_000 },
  );
  const pr = JSON.parse(out);
  const rollup = pr.statusCheckRollup ?? [];
  const conclusions = rollup.map((c) => c.conclusion || c.state || c.status);
  const GREEN = ["SUCCESS", "NEUTRAL", "SKIPPED"];
  const RUNNING = ["QUEUED", "IN_PROGRESS", "PENDING", "EXPECTED", "WAITING", "REQUESTED"];
  const checks = conclusions.length === 0 ? "none" : conclusions.some((c) => !GREEN.includes(c) && !RUNNING.includes(c))
    ? "fail"
    : conclusions.every((c) => GREEN.includes(c))
      ? "pass"
      : "pending";
  const summary = `${pr.state}/${pr.mergeStateStatus}/${pr.reviewDecision || "NONE"}/checks:${checks}`;
  const mergeState = pr.mergeStateStatus;
  const running = conclusions.some((c) => RUNNING.includes(c));
  return { state: pr.state, sha: pr.headRefOid, checks, running, mergeState, summary, mergedAt: pr.mergedAt, review: pr.reviewDecision || "NONE" };
};

const effectiveFailures = (url) => {
  const out = execFileSync(process.execPath, [join(dirname(fileURLToPath(import.meta.url)), "pr-snapshot.mjs"), "failing", url], {
    cwd: repo,
    encoding: "utf8",
    stdio: ["ignore", "pipe", "pipe"],
    timeout: 120_000,
  });
  const rows = out.split("\n").map((line) => line.split("\t"));
  return {
    sha: rows.find(([kind]) => kind === "head")?.[1],
    failing: rows.filter(([kind, , , id]) => kind === "fail" && id).map(([, , , id]) => id),
  };
};

const POST_MERGE_MS = 24 * 3600_000;
const CLOSED_LOOK_MS = 10 * 60_000;
const FEEDBACK_QUERY =
  "query($owner:String!,$repo:String!,$number:Int!,$endCursor:String){repository(owner:$owner,name:$repo){pullRequest(number:$number){author{login} comments(last:100){nodes{url createdAt author{login __typename}}} reviewThreads(first:100,after:$endCursor){nodes{id isResolved comments(last:20){nodes{url author{login}}}} pageInfo{hasNextPage endCursor}}}}}";

const newFeedback = (url, mergedAt) => {
  const parsed = parsePrUrl(url, hosts);
  if (!parsed) return [];
  const { host, owner, repo: name, number } = parsed;
  const out = execFileSync(
    "gh",
    ["api", "graphql", "--hostname", host, "--paginate", "--slurp", "-f", `owner=${owner}`, "-f", `repo=${name}`,
      "-F", `number=${number}`, "-f", `query=${FEEDBACK_QUERY}`],
    { encoding: "utf8", stdio: ["ignore", "pipe", "ignore"], timeout: 60_000 },
  );
  const pages = JSON.parse(out).map((page) => page.data.repository.pullRequest);
  const author = pages[0]?.author?.login;
  const unresolved = pages.flatMap((pr) => pr.reviewThreads.nodes).filter((t) => !t.isResolved);
  const replies = unresolved
    .flatMap((t) => t.comments.nodes)
    .filter((c) => c.author?.login !== author);
  const comments = mergedAt
    ? (pages[0]?.comments.nodes ?? []).filter(
        (c) => Date.parse(c.createdAt) > Date.parse(mergedAt) && c.author?.login !== author && c.author?.__typename !== "Bot",
      )
    : [];
  return { urls: [...replies, ...comments].map((c) => c.url), unresolved: unresolved.map((t) => t.id || (t.comments.nodes[0]?.url ?? "")) };
};

const logError = (id, url, err) =>
  appendFileSync(logFile, `${new Date().toISOString()} ${id} ${url} gh-error ${String(err.message).split("\n")[0]}\n`);

const skipOnce = (id, value, why) => {
  const e = entry(`${id} skipped`);
  e.values ??= [];
  if (e.values.includes(value)) return;
  e.values.push(value);
  appendFileSync(logFile, `${new Date().toISOString()} ${id} ${value} skipped: ${why}\n`);
  save();
};

const checkFeedback = (id, url, p, mergedAt, beforeEmit = () => {}) => {
  let urls, unresolved;
  try {
    ({ urls, unresolved } = newFeedback(url, mergedAt));
  } catch (err) {
    logError(id, url, err);
    return undefined;
  }
  const seenUrls = (p.feedback ??= []);
  const unseen = urls.filter((u) => !seenUrls.includes(u));
  const waiting = (p.feedbackSince ??= {});
  const gone = Object.keys(waiting).filter((u) => !unseen.includes(u));
  for (const u of gone) delete waiting[u];
  const firstSeen = unseen.filter((u) => waiting[u] === undefined);
  for (const u of firstSeen) waiting[u] = Date.now();
  if (gone.length > 0 || firstSeen.length > 0) save();
  const fresh = mergedAt ? unseen : unseen.filter((u) => Date.now() - waiting[u] >= threadMs);
  for (const u of fresh) delete waiting[u];
  beforeEmit(unresolved);
  if (fresh.length > 0) {
    seenUrls.push(...fresh);
    emit(`thread ${id} ${url} ${fresh.join(" ")}`);
  }
};

const BLOCKING_REVIEW = ["REVIEW_REQUIRED", "CHANGES_REQUESTED"];
const MERGEABLE_STATES = ["CLEAN", "HAS_HOOKS", "UNSTABLE"];
const gateOf = (p, pr) => (p.gate?.sha === pr.sha ? p.gate : (p.gate = { sha: pr.sha }));
const holdForReview = (p, pr) => {
  if (!BLOCKING_REVIEW.includes(pr.review) || gateOf(p, pr).held) return;
  p.gate.held = true;
  save();
};
const checkReady = (id, url, p, pr, ciPasses, unresolved) => {
  const before = JSON.stringify(p.gate ?? null);
  const g = gateOf(p, pr);
  const review = BLOCKING_REVIEW.includes(pr.review);
  if (review || unresolved.length > 0 || (pr.mergeState === "BLOCKED" && ciPasses && pr.checks !== "none")) g.held = true;
  if (g.held && !review && unresolved.length === 0 && ciPasses && MERGEABLE_STATES.includes(pr.mergeState)) {
    delete g.held;
    emit(`ready ${id} ${url} ${pr.sha}`);
  }
  if (JSON.stringify(p.gate) !== before) save();
};

const save = () => {
  writeFileSync(`${stateFile}.tmp-${process.pid}`, JSON.stringify(seen, null, 2));
  renameSync(`${stateFile}.tmp-${process.pid}`, stateFile);
};

const emit = (line) => {
  seen.seq = (Number.isInteger(seen.seq) ? seen.seq : 0) + 1;
  seen.queue.push({ n: seen.seq, line, prints: 0 });
  save();
};

const deliver = () => {
  const head = seen.queue[0];
  out(`EVENT ${head.line} #${head.n}`);
  head.prints = printsOf(head) + 1;
  save();
  process.exit(0);
};

const FREE_PRINTS = 2;
const MAX_BACKOFF_MS = 30 * 60_000;
const printsOf = (e) => (Number.isInteger(e.prints) ? e.prints : e.delivered ? 1 : 0);
const valid = (e) => e && Number.isInteger(e.n) && typeof e.line === "string";
seen.queue = [...(Array.isArray(seen.queue) ? seen.queue : []), ...(seen.pending ? [seen.pending] : [])]
  .filter((e) => valid(e) && !(ack !== undefined && e.n <= ack));
delete seen.pending;
save();
let notBefore = 0;
if (seen.queue.length > 0 && printsOf(seen.queue[0]) >= FREE_PRINTS) {
  const head = seen.queue[0];
  const wait = Math.min(intervalMs * 2 ** (printsOf(head) - FREE_PRINTS), MAX_BACKOFF_MS);
  notBefore = Date.now() + wait;
  appendFileSync(logFile, `${new Date().toISOString()} unacknowledged #${head.n} after ${printsOf(head)} prints, printing again in ${Math.round(wait / 1000)}s: ${head.line}\n`);
}
const due = () => seen.queue.length > 0 && Date.now() >= notBefore;

const PUBLISH_RETRY_MS = 30 * 60_000;
const publishDue = () => {
  let line;
  try {
    line = execFileSync(process.execPath, [join(scripts, "render.mjs"), run, "--status"], {
      encoding: "utf8",
      stdio: ["ignore", "pipe", "ignore"],
      timeout: 60_000,
    });
  } catch {
    return;
  }
  const words = line.trim().split(/\s+/);
  const value = (key) => {
    const i = words.lastIndexOf(key);
    return i > 0 ? words[i + 1] : undefined;
  };
  const hash = words[0] === "BOARD" ? words[1] : undefined;
  if (!hash || !/^[0-9a-f]{40}$/.test(hash) || value("due") !== "yes" || value("publisher") !== "impl-lead") return;
  const last = seen.publishDue?.hash === hash && Number.isInteger(seen.publishDue.tries) ? seen.publishDue : undefined;
  if (last && Date.now() - last.at < PUBLISH_RETRY_MS * Math.min(2 ** (last.tries - 1), 8)) return;
  seen.publishDue = { hash, at: Date.now(), tries: (last?.tries ?? 0) + 1 };
  emit(`publish-due ${hash}`);
};

const tick = () => {
  if (existsSync(join(run, "STOP"))) {
    renderBoard();
    out("EVENT stop");
    process.exit(0);
  }
  if (due()) deliver();
  renderBoard("--if-older", String(boardMinutes));
  if (publish) publishDue();
  for (const cp of checkpoints()) {
    const e = entry(cp.id);
    if (cp.state === "in-progress") {
      const age = (Date.now() - cp.lastSeen) / 60_000;
      if (age > staleMinutes && e.staleAt !== cp.lastSeen) {
        e.staleAt = cp.lastSeen;
        emit(`stale ${cp.id} ${Math.round(age)}`);
      }
    }
    for (const url of cp.prs) {
      const p = entry(`${cp.id} ${url}`);
      if (p.closed) {
        if (Date.now() - (p.closedLook ?? 0) < CLOSED_LOOK_MS) continue;
        p.closedLook = Date.now();
        save();
        let again;
        try {
          again = prView(url);
        } catch (err) {
          logError(cp.id, url, err);
          continue;
        }
        if (again.state === "CLOSED") continue;
        delete p.closed;
        delete p.closedLook;
        appendFileSync(logFile, `${new Date().toISOString()} ${cp.id} ${url} reopened\n`);
        save();
      }
      if (p.merged) {
        if (Date.now() - (Date.parse(p.mergedAt ?? "") || 0) < POST_MERGE_MS) checkFeedback(cp.id, url, p, p.mergedAt);
        continue;
      }
      let pr;
      try {
        pr = prView(url);
      } catch (err) {
        logError(cp.id, url, err);
        continue;
      }
      if (p.summary !== pr.summary) {
        appendFileSync(logFile, `${new Date().toISOString()} ${cp.id} ${url} ${pr.sha} ${pr.summary}\n`);
        p.summary = pr.summary;
        save();
      }
      if (pr.state === "OPEN") holdForReview(p, pr);
      if (pr.state === "MERGED") {
        p.merged = true;
        p.mergedAt = pr.mergedAt;
        const done = !cp.skipped && cp.prs.every((u) => entry(`${cp.id} ${u}`).merged);
        emit(`${done ? "merged" : "merged-layer"} ${cp.id} ${url}`);
        continue;
      }
      if (pr.state === "CLOSED") {
        p.closed = true;
        p.closedLook = Date.now();
        emit(`closed ${cp.id} ${url}`);
        continue;
      }
      if (p.ciFail?.sha !== pr.sha) p.ciFail = { sha: pr.sha, notified: [] };
      let effective;
      if (pr.checks === "fail") {
        try {
          effective = effectiveFailures(url);
        } catch (err) {
          logError(cp.id, url, { message: `pr-snapshot.mjs failing: ${String(err.stderr || err.message).trim()}` });
        }
        const newFailures = effective?.sha === pr.sha ? effective.failing.filter((f) => !p.ciFail.notified.includes(f)) : [];
        if (newFailures.length > 0) {
          p.ciFail.notified.push(...newFailures);
          emit(`ci-fail ${cp.id} ${url} ${pr.sha}`);
        }
      }
      const ciPasses = pr.checks === "pass" || pr.checks === "none" || (!pr.running && effective?.sha === pr.sha && effective.failing.length === 0);
      checkFeedback(cp.id, url, p, undefined, (unresolved) => {
        if (pr.state === "OPEN") checkReady(cp.id, url, p, pr, ciPasses, unresolved);
      });
    }
  }
};

const scripts = dirname(fileURLToPath(import.meta.url));
const capacityMs = 10 * 60_000;
const repo = (() => {
  try {
    return execFileSync("git", ["-C", run, "rev-parse", "--show-toplevel"], { encoding: "utf8", stdio: ["ignore", "pipe", "ignore"] }).trim();
  } catch {
    return run;
  }
})();

const hosts = trustedHosts(repo, process.env.GH_HOST);

const setupEnv = existsSync(join(run, "setup.md")) ? { ...process.env, AGENT_TEAM_SETUP: resolve(run, "setup.md") } : process.env;

const admission = (() => {
  try {
    const text = execFileSync("bash", ["-c", 'W=$1; . "$2/lib.sh"; setting Capacity; echo "|"; setting Placement', "watch", repo, scripts], {
      env: setupEnv,
      encoding: "utf8",
      stdio: ["ignore", "pipe", "ignore"],
      timeout: 30_000,
    });
    const [capacitySetting, placement] = text.split("|").map((x) => x.trim());
    return capacitySetting !== "" || /\b(remote|auto)\b/.test(placement);
  } catch {
    return true;
  }
})();

const checkSession = (dest) => {
  const args = [join(scripts, "admit.sh"), "--check", "session"];
  if (dest !== "local") {
    const prefix = execFileSync("bash", [join(scripts, "remote.sh"), "-C", repo, "prefix", dest], {
      env: setupEnv,
      encoding: "utf8",
      stdio: ["ignore", "pipe", "ignore"],
      timeout: 60_000,
    });
    args.push("--host", prefix.trim());
  }
  try {
    return { room: true, out: execFileSync("bash", args, { cwd: repo, env: setupEnv, encoding: "utf8", stdio: ["ignore", "pipe", "ignore"], timeout: 180_000 }) };
  } catch (err) {
    if (err.status === 75) return { room: false, out: String(err.stdout ?? "") };
    return undefined;
  }
};

const capacity = () => {
  const slotsDir = join(run, "slots");
  const marker = (f) => {
    try {
      const dest = readFileSync(join(slotsDir, f), "utf8").trim() || "local";
      if (!NAME.test(dest) || dest.includes("..")) {
        skipOnce(`slots/${f}`, dest, "not a destination name");
        return undefined;
      }
      return { dest, mtime: statSync(join(slotsDir, f)).mtimeMs };
    } catch {
      return undefined;
    }
  };
  const markers = existsSync(slotsDir)
    ? readdirSync(slotsDir)
        .filter((f) => f.endsWith(".capacity"))
        .map(marker)
        .filter(Boolean)
    : [];
  const state = (seen.capacity ??= {});
  for (const dest of new Set([...(admission ? ["local"] : []), ...markers.map((m) => m.dest)])) {
    const c = own(state, dest);
    const waiting = markers.filter((m) => m.dest === dest);
    const newest = Math.max(0, ...waiting.map((m) => m.mtime));
    if (Date.now() - (c.at ?? 0) < capacityMs && newest <= (c.at ?? 0)) continue;
    c.at = Date.now();
    save();
    let check;
    try {
      check = checkSession(dest);
    } catch {
      check = undefined;
    }
    if (!check) continue;
    if (check.room && waiting.length > 0) emit(`room ${dest}`);
    if (dest !== "local") continue;
    const pressure = check.out.match(/no-room session fit=0 pressure: (.*)/)?.[1];
    if (pressure && !c.pressured) {
      c.pressured = true;
      emit(`pressure ${pressure.trim()}`);
    }
    if (!pressure && c.pressured) {
      c.pressured = false;
      save();
    }
  }
};

for (;;) {
  tick();
  if (due()) deliver();
  capacity();
  if (due()) deliver();
  await new Promise((r) => setTimeout(r, intervalMs));
}
