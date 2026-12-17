#!/usr/bin/env node
// Usage: node render.mjs <RUN> [--if-older <minutes> | --status | --published <hash> <slug> <version> [<url>] --as <role> | --publisher <role>]
// Renders the run board (references/run-board.md) from RUN files, RUN/events/*.jsonl and GitHub (one GraphQL call per
// trusted host, pr-url.mjs) into RUN/board.md (the team's, with free text) and the Status page
// candidate RUN/.board/<hash>.html (allowlisted fields only; <hash> digests its shareable content). Prints one line:
//   BOARD <hash> html <candidate> github ok|partial|none|unavailable unpublished yes|no|held last-publish <n>m|never page <slug|none> version <v|none> publisher <role|none> due yes|no
// due yes: unpublished yes, and last-publish never or at least PUBLISH_MINUTES ago (the publisher's idle cadence).
// unpublished held: the candidate differs, but GitHub was unavailable for it and a page already exists: keep that page.
// --if-older: render only when board.md is older than <minutes>, no render is running and the run is open (the watcher's call).
// --status: print the line for the last render. --published: record the receipt for candidate <hash>; exits 3,
// recording nothing, when <role> is not the publisher (none counts as design-lead).
// --publisher: record which role publishes the Status page from now on.
// Every write happens under RUN/.board/lock, so board files have one writer at a time.
import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import { existsSync, mkdirSync, readFileSync, readdirSync, renameSync, rmSync, rmdirSync, statSync, unlinkSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { PR_URL, parsePrUrl, trustedHosts } from "./pr-url.mjs";

const STALE_MINUTES = 45;
const PUBLISH_MINUTES = 30;
const KEEP_GENERATIONS = 5;
const LOCK_WAIT_MS = 150_000;
const runClosed = () => {
  try {
    return /^closed\b/m.test(readFileSync(join(run, "checkpoints", "root.md"), "utf8"));
  } catch {
    return false;
  }
};

const args = process.argv.slice(2);
const run = args[0];
const fail = (why) => {
  console.error(`render.mjs: ${why}`);
  console.error("usage: node render.mjs <RUN> [--if-older <minutes> | --status | --published <hash> <slug> <version> [<url>] --as <role> | --publisher <role>]");
  process.exit(2);
};
if (!run || !existsSync(join(run, "kickoff.md"))) fail(`not a run directory: ${run ?? ""}`);
const flag = (name) => args.indexOf(`--${name}`);
const boardDir = join(run, ".board");
const pageFile = join(boardDir, "page.json");
const latestFile = join(boardDir, "latest.json");

const readJson = (file) => {
  try {
    const value = JSON.parse(readFileSync(file, "utf8"));
    return value && typeof value === "object" && !Array.isArray(value) ? value : {};
  } catch {
    return {};
  }
};
const replace = (file, content) => {
  const tmp = `${file}.tmp-${process.pid}`;
  writeFileSync(tmp, content);
  renameSync(tmp, file);
};
const sleep = (ms) => Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, ms);
// The lock is a directory holding one marker file named after its owner; it is installed by renaming a
// prepared directory (which fails onto a non-empty one), and a dead owner's lock is cleared by unlinking
// that exact marker and then rmdir, which fails if a new owner already moved in.
const lockDir = join(boardDir, "lock");
const marker = `owner-${process.pid}-${createHash("sha1").update(`${process.pid}${Math.random()}${Date.now()}`).digest("hex").slice(0, 12)}`;
let locked = false;
const alive = (pid) => {
  try {
    process.kill(pid, 0);
    return true;
  } catch (e) {
    return e.code === "EPERM";
  }
};
const lock = (waitMs) => {
  const until = Date.now() + waitMs;
  const prepared = join(boardDir, `.${marker}`);
  mkdirSync(boardDir, { recursive: true });
  for (;;) {
    mkdirSync(prepared, { recursive: true });
    writeFileSync(join(prepared, marker), "");
    try {
      renameSync(prepared, lockDir);
      locked = true;
      return true;
    } catch (err) {
      if (!["EEXIST", "ENOTEMPTY"].includes(err.code)) throw err;
    }
    let cleared = false;
    try {
      const owners = readdirSync(lockDir).filter((n) => /^owner-\d+-/.test(n));
      const dead = owners.filter((n) => !alive(Number(n.split("-")[1])));
      for (const n of dead) unlinkSync(join(lockDir, n));
      rmdirSync(lockDir);
      cleared = true;
    } catch {}
    if (cleared) continue;
    if (Date.now() >= until) {
      rmSync(prepared, { recursive: true, force: true });
      return false;
    }
    sleep(250);
  }
};
process.on("exit", () => {
  if (!locked) return;
  try {
    unlinkSync(join(lockDir, marker));
    rmdirSync(lockDir);
  } catch {}
});

const statusLine = () => {
  const latest = readJson(latestFile);
  const page = readJson(pageFile);
  const at = Date.parse(page.at ?? "");
  const differs = !latest.hash || page.hash !== latest.hash;
  const held = differs && page.hash && latest.github === "unavailable";
  const ago = Number.isFinite(at) ? Math.max(0, Math.floor((Date.now() - at) / 60_000)) : undefined;
  const due = Boolean(latest.hash) && existsSync(join(boardDir, `${latest.hash}.html`)) && differs && !held && (ago === undefined || ago >= PUBLISH_MINUTES);
  return [
    "BOARD",
    latest.hash ?? "none",
    "html",
    latest.hash ? join(boardDir, `${latest.hash}.html`) : "none",
    "github",
    latest.github ?? "none",
    "unpublished",
    !differs ? "no" : held ? "held" : "yes",
    "last-publish",
    ago === undefined ? "never" : `${ago}m`,
    "page",
    page.slug || "none",
    "version",
    page.version || "none",
    "publisher",
    page.publisher || "none",
    "due",
    due ? "yes" : "no",
  ].join(" ");
};

if (flag("status") > 0) {
  console.log(statusLine());
  process.exit(0);
}
if (flag("published") > 0) {
  const [hash, slug, version, maybeUrl] = args.slice(flag("published") + 1);
  const url = maybeUrl === "--as" ? undefined : maybeUrl;
  const role = flag("as") > 0 ? args[flag("as") + 1] : undefined;
  if (!/^[0-9a-f]{40}$/.test(hash ?? "") || !/^[\w-]{1,100}$/.test(slug ?? "") || !/^[\w.:-]{1,100}$/.test(version ?? "") || !/^[a-z][a-z-]{0,39}$/.test(role ?? "")) {
    fail("--published needs <hash> <slug> <version> [<url>] --as <role>");
  }
  if (!lock(LOCK_WAIT_MS)) fail("the board is locked");
  if (!existsSync(join(boardDir, `${hash}.html`))) fail(`no candidate ${hash}`);
  const prior = readJson(pageFile);
  if ((prior.publisher || "design-lead") !== role) {
    console.error(`render.mjs: ${role} is not the publisher (${prior.publisher || "none"}); nothing recorded`);
    process.exit(3);
  }
  replace(pageFile, `${JSON.stringify({ ...prior, hash, slug, version, url: url ?? prior.url ?? "", at: new Date().toISOString() }, null, 2)}\n`);
  console.log(statusLine());
  process.exit(0);
}
if (flag("publisher") > 0) {
  const role = args[flag("publisher") + 1];
  if (!/^[a-z][a-z-]{0,39}$/.test(role ?? "")) fail("--publisher needs <role>");
  if (!lock(LOCK_WAIT_MS)) fail("the board is locked");
  replace(pageFile, `${JSON.stringify({ ...readJson(pageFile), publisher: role }, null, 2)}\n`);
  console.log(statusLine());
  process.exit(0);
}
if (flag("if-older") > 0) {
  const minutes = Number(args[flag("if-older") + 1]);
  if (!Number.isFinite(minutes) || minutes <= 0) fail("--if-older needs <minutes>");
  const fresh = () => {
    try {
      return Date.now() - statSync(join(run, "board.md")).mtimeMs < minutes * 60_000;
    } catch {
      return false;
    }
  };
  const current = () => fresh() && !(readJson(latestFile).paused && !existsSync(join(run, "STOP")));
  if (runClosed() || current() || !lock(0) || current()) process.exit(0);
} else if (!lock(LOCK_WAIT_MS)) {
  fail("the board is locked");
}

const now = Date.now();
const read = (...p) => {
  try {
    return readFileSync(join(run, ...p), "utf8");
  } catch {
    return "";
  }
};
const mtime = (...p) => {
  try {
    return statSync(join(run, ...p)).mtimeMs;
  } catch {
    return undefined;
  }
};
const list = (...p) => {
  try {
    return readdirSync(join(run, ...p));
  } catch {
    return [];
  }
};

const SECRETS = [
  [/\b(gh[pousr]_[A-Za-z0-9]{16,}|github_pat_\w{16,})/g, "[redacted]"],
  [/\b(sk|rk|pk)-[A-Za-z0-9_-]{16,}/g, "[redacted]"],
  [/\b(AKIA|ASIA)[0-9A-Z]{16}\b/g, "[redacted]"],
  [/\bxox[abposr]-[A-Za-z0-9-]{8,}/g, "[redacted]"],
  [/\beyJ[\w-]{8,}\.[\w-]{8,}\.[\w-]{8,}/g, "[redacted]"],
  [/-----BEGIN [A-Z ]+-----[\s\S]*?(-----END [A-Z ]+-----|$)/g, "[redacted]"],
  [/\b(password|passwd|secret|token|api[_-]?key|authorization)(\s*[=:]\s*)("[^"]*"|'[^']*'|\S+)/gi, "$1$2[redacted]"],
];
const clean = (s, max = 160) => {
  let t = String(s ?? "").replace(/\s+/g, " ").trim();
  for (const [re, to] of SECRETS) t = t.replace(re, to);
  return t.length > max ? `${t.slice(0, max - 1)}…` : t;
};
const cells = (line) =>
  line
    .trim()
    .replace(/^\||(?<!\\)\|$/g, "")
    .split(/(?<!\\)\|/)
    .map((c) => c.trim().replace(/\\\|/g, "|"));
const section = (text, heading) => {
  const lines = text.split("\n");
  const start = lines.findIndex((l) => new RegExp(`^##\\s+${heading}\\b`, "i").test(l));
  if (start < 0) return [];
  const end = lines.findIndex((l, i) => i > start && /^##\s/.test(l));
  return lines.slice(start + 1, end < 0 ? undefined : end);
};
const table = (lines) => {
  const at = lines.findIndex((l, i) => /^\s*\|/.test(l) && /^\s*\|[\s:|-]+\|\s*$/.test(lines[i + 1] ?? ""));
  if (at < 0) return [];
  const header = cells(lines[at]).map((h) => h.toLowerCase());
  const rows = [];
  for (let i = at + 2; i < lines.length && /^\s*\|/.test(lines[i]); i++) {
    const row = cells(lines[i]);
    rows.push({ ...Object.fromEntries(header.map((h, j) => [h, row[j] ?? ""])), _line: lines[i] });
  }
  return rows;
};
const column = (row, name) => row?.[Object.keys(row).find((k) => k.split(/[\s(]/)[0] === name)];
const field = (text, key) => text.match(new RegExp(`^${key}:[ \\t]*(.+)$`, "m"))?.[1].trim();
const stripMd = (s) => (s ?? "").replace(/[`*]/g, "").trim();
const sha7 = (sha) => (/^[0-9a-f]{7,40}$/.test(sha ?? "") ? sha.slice(0, 7) : "");
const sameSha = (a, b) => Boolean(a && b && (a.startsWith(b) || b.startsWith(a)));
const prUrls = (text) => (text ?? "").match(/https:\/\/[^\s|)<>,`"']+/g)?.filter((u) => PR_URL.test(u)) ?? [];

const events = [];
for (const name of list("events").filter((f) => f.endsWith(".jsonl")).sort()) {
  const who = name.slice(0, -".jsonl".length);
  for (const line of read("events", name).split("\n")) {
    if (!line.trim()) continue;
    try {
      const e = JSON.parse(line);
      const at = typeof e?.ts === "string" ? Date.parse(e.ts) : NaN;
      if (!Number.isFinite(at) || typeof e.kind !== "string") continue;
      const strings = Object.fromEntries(Object.entries(e).filter(([, v]) => typeof v === "string"));
      events.push({ ...strings, who, at });
    } catch {}
  }
}
events.sort((a, b) => a.at - b.at);
const eventOf = (e) => ({
  at: e.at,
  who: clean(e.who, 40),
  kind: clean(e.kind, 20),
  text: clean(e.text),
  unit: clean(e.unit, 40),
  round: clean(e.round, 8),
  open: (() => {
    const ids = String(e.open ?? "").split(",").filter((x) => /^F\d{1,4}$/.test(x));
    return ids.length > 12 ? `${ids.slice(0, 12).join(",")},+${ids.length - 12}` : ids.join(",");
  })(),
  status: clean(e.status ?? e.text?.match(/^([A-Z_]+) at round \d+$/)?.[1], 30),
});

const plan = read("plan.md");
const title = clean(plan.match(/^#\s+(.+)$/m)?.[1] ?? run.split("/").filter(Boolean).pop(), 120);
const planRows = Object.fromEntries(table(section(plan, "Steps")).map((r) => [stripMd(r.id), r]));
const stepIds = Object.keys(planRows).filter(Boolean);
if (!stepIds.length) stepIds.push(...list("steps").filter((id) => !id.startsWith(".")).sort());
const current = Object.fromEntries(table(section(read("state.md"), "Current")).map((r) => [stripMd(r.step), r]));
const dispatchRows = table(read("dispatch.md").split("\n"));

const ORIGIN = { merged: "merged", "in-flight": "in-flight", new: "planned" };
const lastSeen = {};
const steps = stepIds.map((id) => {
  const worker = read("steps", id, "worker.md");
  const seen = Math.max(Date.parse(field(worker, "heartbeat") ?? "") || 0, mtime("steps", id, "worker.md") ?? 0);
  lastSeen[id] = seen;
  const workerState = worker ? field(worker, "state") ?? "" : "";
  const norm = (u) => {
    const [, host, owner, repo, number] = u.match(PR_URL);
    return `https://${host.toLowerCase()}/${owner}/${repo}/pull/${number}`;
  };
  const stack = (field(worker, "pr") ?? "").split(/[\s,]+/).filter((u) => PR_URL.test(u)).map(norm);
  const known = [...prUrls(planRows[id]?._line), ...dispatchRows.filter((r) => stripMd(cells(r._line)[0]) === id).flatMap((r) => prUrls(r._line))].map(norm);
  const urls = [...known.filter((u) => !stack.includes(u)), ...stack];
  const next = section(worker, "Next action").find((l) => l.trim()) ?? "";
  const evidence = read("steps", id, "evidence.md");
  const tested = [...evidence.matchAll(/^##[ \t]+([0-9a-f]{7,40})[ \t]+(?:T\d+-(?![a-z0-9-]*-(?:rerun|control)[ \t])[a-z0-9]+(?:-[a-z0-9]+)*|equivalent[ \t]+[0-9a-f]{7,40})[ \t]+rev[ \t]+\d+(?:[ \t]*\((stack|superseded|cancelled)\))?[ \t]*\r?$/gm)]
    .filter((m) => m[2] === undefined || m[2] === "stack")
    .pop()?.[1];
  const goal = [...evidence.matchAll(/^[ \t*`-]*GOAL_CHECK[ \t]+([0-9a-f]{7,40})[ \t]+(pass|fail)(?:[ \t]+rev[ \t]+\d+)?[ \t`*.\r]*$/gm)].pop();
  const verdictText = read("steps", id, "verdict.md");
  const verdict =
    verdictText.match(/^\s*verdict:\s*(IN PROGRESS|VERIFIED|FAILED|INCONCLUSIVE)\s*$/im)?.[1].toUpperCase() ??
    verdictText.match(/^[#*\s]*(?:[Vv]erdict\W*)?(IN PROGRESS|VERIFIED|FAILED|INCONCLUSIVE)[*.\s]*$/m)?.[1] ??
    "";
  const own = events.filter((e) => e.who === id);
  const unit = own.filter((e) => e.kind === "unit").pop();
  const held = !worker && existsSync(join(run, "slots", `${id}.md`));
  return {
    id: clean(id, 40),
    title: clean(stripMd(planRows[id]?.title), 100),
    state: clean(stripMd(current[id]?.state) || (ORIGIN[stripMd(column(planRows[id], "origin")).toLowerCase()] ?? (workerState || held ? "" : "planned")), 40),
    since: clean(stripMd(current[id]?.since), 40),
    worker: clean(workerState || (held ? "held" : ""), 30),
    stale: workerState === "in-progress" && now - seen > STALE_MINUTES * 60_000,
    head: /^[0-9a-f]{7,40}$/.test(field(worker, "head") ?? "") ? field(worker, "head") : "",
    now: clean(next),
    urls: [...new Set(urls)],
    unit: unit ? eventOf(unit) : undefined,
    tested: sha7(tested),
    goal: goal ? { sha: sha7(goal[1]), result: goal[2] } : undefined,
    verdict,
    accessLost: /^[ \t]*(?:[-*][ \t]+)?access lost(?:[ \t]+\S.*)?[ \t]*\r?$/im.test(verdictText),
    events: own.slice(-5).map(eventOf),
  };
});

const hosts = trustedHosts(run, process.env.GH_HOST);

const github = (() => {
  const urls = [...new Set(steps.flatMap((s) => s.urls))];
  if (!urls.length) return { status: "none", prs: {} };
  const byHost = new Map();
  for (const url of urls) {
    const host = parsePrUrl(url, hosts)?.host.toLowerCase();
    if (host) byHost.set(host, [...(byHost.get(host) ?? []), url]);
  }
  if (!byHost.size) return { status: "none", prs: {} };
  const CI = { SUCCESS: "pass", FAILURE: "fail", ERROR: "fail", PENDING: "pending", EXPECTED: "pending" };
  const prs = {};
  let answered = 0;
  let seen = 0;
  for (const [host, hostUrls] of byHost) {
    const variables = {};
    const decls = [];
    const parts = hostUrls.map((url, i) => {
      const { owner, repo, number } = parsePrUrl(url, hosts);
      Object.assign(variables, { [`o${i}`]: owner, [`r${i}`]: repo, [`n${i}`]: number });
      decls.push(`$o${i}: String!, $r${i}: String!, $n${i}: Int!`);
      return `p${i}: repository(owner: $o${i}, name: $r${i}) { pullRequest(number: $n${i}) { state isDraft headRefOid reviewDecision commits(last: 1) { nodes { commit { statusCheckRollup { state } } } } reviewThreads(first: 100) { totalCount nodes { isResolved } } } }`;
    });
    const body = JSON.stringify({ query: `query(${decls.join(", ")}) { ${parts.join(" ")} }`, variables });
    let out;
    try {
      out = execFileSync("gh", ["api", "graphql", "--hostname", host, "--input", "-"], {
        input: body,
        encoding: "utf8",
        stdio: ["pipe", "pipe", "pipe"],
        timeout: 60_000,
      });
    } catch (err) {
      out = err.stdout;
    }
    let data;
    let errors = [];
    try {
      const answer = JSON.parse(out);
      data = answer?.data;
      if (Array.isArray(answer?.errors)) errors = answer.errors;
    } catch {}
    const errored = (alias, part) => errors.some((e) => Array.isArray(e?.path) && e.path[0] === alias && (!part || e.path.includes(part)));
    hostUrls.forEach((url, i) => {
      const pr = data?.[`p${i}`]?.pullRequest;
      if (!pr) return;
      seen++;
      const alias = `p${i}`;
      const commit = pr.commits?.nodes?.[0]?.commit;
      const rollup = errored(alias, "commits") || !commit || typeof commit !== "object" || !("statusCheckRollup" in commit) ? undefined : commit.statusCheckRollup;
      const threads = pr.reviewThreads;
      const threadsOk =
        !errored(alias, "reviewThreads") &&
        Number.isInteger(threads?.totalCount) &&
        Array.isArray(threads?.nodes) &&
        threads.nodes.every((t) => t && typeof t.isResolved === "boolean");
      if (!errored(alias) && rollup !== undefined && threadsOk) answered++;
      prs[url] = {
        state: pr.isDraft && pr.state === "OPEN" ? "DRAFT" : clean(pr.state, 20),
        head: /^[0-9a-f]{40}$/.test(pr.headRefOid ?? "") ? pr.headRefOid : "",
        review: clean(pr.reviewDecision ?? "", 30),
        ci: rollup === undefined ? "?" : rollup === null ? "none" : CI[rollup?.state] ?? "?",
        threads: threadsOk ? `${threads.nodes.length < threads.totalCount ? "≥" : ""}${threads.nodes.filter((t) => !t.isResolved).length}` : "?",
      };
    });
  }
  const status = answered === [...byHost.values()].flat().length ? "ok" : seen ? "partial" : "unavailable";
  if (status !== "ok") {
    const last = readJson(join(boardDir, `${readJson(latestFile).hash ?? "none"}.json`));
    for (const p of (Array.isArray(last.steps) ? last.steps : []).flatMap((s) => (Array.isArray(s?.pulls) ? s.pulls : []))) {
      const known = p?.gh;
      if (!known || typeof known !== "object" || !byHost.get(parsePrUrl(p.url ?? "", hosts)?.host.toLowerCase())?.includes(p.url)) continue;
      const now = prs[p.url];
      const same = now && known.head && now.head === known.head;
      prs[p.url] = !now ? { ...known, ci: "?", threads: "?" } : same ? { ...now, ci: now.ci === "?" ? known.ci : now.ci, threads: now.threads === "?" ? known.threads : now.threads } : now;
    }
  }
  return { status, prs };
})();

const roleNames = list("checkpoints").filter((f) => f.endsWith(".md")).map((f) => f.slice(0, -3));
if (existsSync(join(run, "progress.md"))) roleNames.push("impl-lead");
const lastDecision = [...read("decisions.md").matchAll(/\bD-(\d+)\b/g)].map((m) => Number(m[1])).sort((a, b) => a - b).pop();
const paused = clean(read("STOP").trim().split(/[\s,]+/)[0], 10).toLowerCase();
const activity = {};
const roles = [...new Set(roleNames)].sort().map((name) => {
  activity[name] = name === "impl-lead" ? mtime("progress.md") : mtime("checkpoints", `${name}.md`);
  return { name: clean(name, 40), decision: name === "design-lead" && lastDecision ? `D-${lastDecision}` : "" };
});

const deviationMap = new Map();
for (const file of list("conformance").filter((f) => f.endsWith(".md")).sort()) {
  for (const line of read("conformance", file).split("\n")) {
    const m = line.match(/^\s*[-*]\s*(R-[\w-]+)\s*·\s*(.+?)\s*·\s*(open|fixed)\b(.*)$/i);
    if (m) deviationMap.set(`${m[1]}|${m[2]}`, { rule: m[1], where: clean(m[2], 80), state: m[3].toLowerCase(), rest: clean(m[4].replace(/^[\s—:-]+/, ""), 100) });
  }
}
const deviations = [...deviationMap.values()].filter((d) => d.state === "open");

const model = {
  title,
  github: github.status,
  paused,
  steps: steps.map((s) => ({ ...s, urls: undefined, pulls: s.urls.map((url) => ({ url, number: url.match(PR_URL)[4], gh: github.prs[url] ?? null })) })),
  roles,
  deviations,
  recent: events.slice(-10).map(eventOf),
};
const age = (t) => {
  if (!t) return "";
  const m = Math.max(0, Math.round((now - t) / 60_000));
  return m < 60 ? `${m}m` : m < 2880 ? `${Math.round(m / 60)}h` : `${Math.round(m / 1440)}d`;
};
const rendered = new Date(now).toISOString().replace(/\.\d{3}Z$/, "Z");
const ID = /^[A-Za-z0-9][A-Za-z0-9._-]{0,39}$/;
const STATES = new Set(["planned", "criteria-ready", "in-progress", "pr-open", "ready-to-merge", "merged", "VERIFIED", "FAILED", "INCONCLUSIVE", "dry-run-done", "blocked", "dropped", "held", "in-flight", "done"]);
const VERDICTS = new Set(["IN PROGRESS", "VERIFIED", "FAILED", "INCONCLUSIVE"]);
const CIS = new Set(["pass", "fail", "pending", "none", "?"]);
const OUTCOMES = new Set(
  "NEXT CONVERGED NOT_CONVERGED NO_RESULT REVIEWER_FAILED INFRA_FAILED COMMIT_FAILED NEEDS_SUBAGENT WRITER_FAILED MERGED MERGED_FOLLOW_UP UP_TO_DATE NEEDS_DECISION MERGE_FAILED FETCH_FAILED INSTALL_FAILED LOCKFILE_FAILED TRIAGED NO_FAILURES EXTERNAL_ONLY STALE DIRTY_WORKTREE GH_FAILED ISOLATION_UNAVAILABLE TRIAGE_FAILED FIX_FAILED".split(" "),
);
const one = (set) => (v) => (set.has(v) ? v : "");
const allow = {
  id: (v) => (ID.test(v ?? "") ? v : ""),
  state: one(STATES),
  verdict: one(VERDICTS),
  ci: one(CIS),
  kind: one(new Set(["unit", "merge", "ci"])),
  paused: one(new Set(["budget", "user"])),
  prState: one(new Set(["OPEN", "DRAFT", "CLOSED", "MERGED"])),
  review: one(new Set(["APPROVED", "CHANGES_REQUESTED", "REVIEW_REQUIRED"])),
  outcome: one(OUTCOMES),
  sha: (v) => (/^[0-9a-f]{7}$/.test(v ?? "") ? v : ""),
  num: (v) => (/^\d{1,4}$/.test(v ?? "") ? v : ""),
  fids: (v) => (/^F\d+(,F\d+)*(,\+\d+)?$/.test(v ?? "") ? v : ""),
  threads: (v) => (/^≥?\d{1,4}$|^\?$/.test(v ?? "") ? v : ""),
  rule: (v) => (/^R-[\w-]{1,40}$/.test(v ?? "") ? v : ""),
  what: (v) => (/^(added|removed|state|worker|verdict|#\d+ (state|ci|review|removed|added))$/.test(v ?? "") ? v : ""),
};
const pass = Object.fromEntries(Object.keys(allow).map((k) => [k, (v) => (v === undefined || v === null ? "" : String(v))]));
const spaced = (v) => v.replace(/_/g, " ");
const changeValue = (f, what, v) =>
  spaced(what.endsWith(" ci") ? f.ci(v) : what.endsWith(" review") ? f.review(v) : what.endsWith(" state") && what.startsWith("#") ? f.prState(v) : what === "verdict" ? f.verdict(v) : f.state(v));

const shared = {
  github: model.github,
  paused: allow.paused(model.paused),
  steps: model.steps.map((s) => {
    const last = s.events.at(-1);
    return {
      id: allow.id(s.id),
      state: allow.state(s.state),
      worker: allow.state(s.worker),
      stale: s.stale,
      head: allow.sha(sha7(s.head)),
      unit: s.unit && [allow.id(s.unit.unit), allow.num(s.unit.round), allow.outcome(s.unit.status), allow.fids(s.unit.open)],
      pulls: s.pulls.map((p) => [p.url, p.gh && [allow.prState(p.gh.state), allow.ci(p.gh.ci), allow.review(p.gh.review), allow.threads(p.gh.threads)]]),
      headMismatch: s.head && s.pulls.at(-1)?.gh?.head && !sameSha(s.head, s.pulls.at(-1).gh.head) ? allow.sha(sha7(s.pulls.at(-1).gh.head)) : "",
      tested: allow.sha(s.tested),
      goal: s.goal && [allow.sha(s.goal.sha), s.goal.result],
      verdict: allow.verdict(s.verdict),
      accessLost: s.accessLost,
      last: last && [last.at, allow.kind(last.kind), allow.id(last.unit), allow.num(last.round), allow.outcome(last.status)],
    };
  }),
  roles: model.roles.map((r) => [allow.id(r.name), r.decision]),
  deviations: model.deviations.map((d) => allow.rule(d.rule)),
};
const hash = createHash("sha1").update(JSON.stringify(shared)).digest("hex");

const page = readJson(pageFile);
const before = !page.hash ? undefined : page.hash === hash ? model : readJson(join(boardDir, `${page.hash}.json`));
const changes = [];
if (Array.isArray(before?.steps)) {
  const old = Object.fromEntries(before.steps.filter((s) => s && typeof s === "object").map((s) => [s.id, s]));
  const ids = new Set(model.steps.map((s) => s.id));
  for (const s of model.steps) {
    const o = old[s.id];
    if (!o) {
      changes.push({ step: s.id, what: "added", from: "", to: s.state });
      continue;
    }
    for (const key of ["state", "worker", "verdict"]) if (o[key] !== s[key]) changes.push({ step: s.id, what: key, from: o[key], to: s[key] });
    const oldPulls = Object.fromEntries((Array.isArray(o.pulls) ? o.pulls : []).map((p) => [p?.url, p?.gh ?? {}]));
    for (const p of s.pulls) {
      if (!(p.url in oldPulls)) {
        changes.push({ step: s.id, what: `#${p.number} added`, from: "", to: "" });
        continue;
      }
      for (const key of ["state", "ci", "review"]) {
        const from = oldPulls[p.url]?.[key] ?? "";
        const to = p.gh?.[key] ?? "";
        if (from !== to) changes.push({ step: s.id, what: `#${p.number} ${key}`, from, to });
      }
    }
    const urls = new Set(s.pulls.map((p) => p.url));
    for (const p of Array.isArray(o.pulls) ? o.pulls : []) {
      if (p?.url && !urls.has(p.url)) changes.push({ step: s.id, what: `#${p.number} removed`, from: "", to: "" });
    }
  }
  for (const id of Object.keys(old)) if (!ids.has(id)) changes.push({ step: id, what: "removed", from: old[id].state, to: "" });
}

const view = (f) => {
  const workerCell = (s) => (f.state(s.worker) ? [s.stale ? "stale" : f.state(s.worker), age(lastSeen[s.id])].filter(Boolean).join(" ") : "");
  const unitCell = (s) => (s.unit ? [f.id(s.unit.unit), f.num(s.unit.round) && `r${s.unit.round}`, spaced(f.outcome(s.unit.status))].filter(Boolean).join(" ") : "");
  const testedCell = (s) => f.sha(s.tested);
  const goalCell = (s) => (s.goal && f.sha(s.goal.sha) ? `${s.goal.result} on ${s.goal.sha}` : "");
  const headCell = (s) => {
    const head = f.sha(sha7(s.head));
    const prHead = s.pulls.at(-1)?.gh?.head;
    return head && prHead && !sameSha(s.head, prHead) ? `${head} ≠ PR ${sha7(prHead)}` : head;
  };
  const pullCell = (p) =>
    p.gh ? [f.prState(p.gh.state), `CI ${f.ci(p.gh.ci) || "?"}`, spaced(f.review(p.gh.review)), `${f.threads(p.gh.threads) || "?"} unresolved threads`].filter(Boolean).join(" · ") : "?";
  const eventText = (e) =>
    f === allow
      ? [f.kind(e.kind), f.id(e.unit), f.num(e.round) && `round ${e.round}`, spaced(f.outcome(e.status))].filter(Boolean).join(" ")
      : [e.kind, e.text].filter(Boolean).join(": ");
  const verdictCell = (s) => [f.verdict(s.verdict), s.accessLost && "(access lost)"].filter(Boolean).join(" ");
  return { workerCell, unitCell, testedCell, goalCell, headCell, pullCell, eventText, verdictCell };
};

const WORKER_HEAD = ["Step", "State", "Worker", "Unit", "Open", "PRs", "Head", "Tested", "Goal check", "Verdict", "Last event"];
const workerRow = (f, v, s, link, esc, sep) => {
  const last = s.events.at(-1);
  return [
    esc(f.id(s.id)),
    esc(f.state(s.state)),
    esc(v.workerCell(s)),
    esc(v.unitCell(s)),
    esc(f.fids(s.unit?.open)),
    s.pulls.map((p) => `${link(p)} ${esc(v.pullCell(p))}`).join(sep),
    esc(v.headCell(s)),
    esc(v.testedCell(s)),
    esc(v.goalCell(s)),
    esc(v.verdictCell(s)),
    esc(last ? `${v.eventText(last)} (${age(last.at)})` : ""),
  ];
};
const facts = (f, v, s, withText) =>
  [
    ["State", [f.state(s.state), withText && s.since && `since ${s.since}`, f.state(s.worker) && `worker ${v.workerCell(s)}`].filter(Boolean).join(", ")],
    ["Now", withText && s.now],
    ["Unit", s.unit && [v.unitCell(s), f.fids(s.unit.open) && `open ${s.unit.open}`, withText && s.unit.text].filter(Boolean).join(" · ")],
    ["Head", v.headCell(s)],
    ["Tests", [v.testedCell(s) && `tested ${v.testedCell(s)}`, v.goalCell(s) && `goal check ${v.goalCell(s)}`].filter(Boolean).join(" · ")],
    ["Verdict", v.verdictCell(s)],
  ].filter(([, x]) => x);
const changeLine = (f, c) => `${f.id(c.step)} ${f.what(c.what)}: ${changeValue(f, c.what, c.from) || "–"} → ${changeValue(f, c.what, c.to) || "–"}`;
const header = (f) => [`Rendered ${rendered}`, `GitHub ${model.github}`, f.paused(model.paused) && `paused (${model.paused})`].filter(Boolean).join(" · ");
const roleRow = (f, r) => [
  f.id(r.name),
  age(activity[r.name]),
  [r.decision && `last decision ${r.decision}`, r.name === "impl-lead" && f.paused(model.paused) && `paused (${model.paused})`].filter(Boolean).join(", "),
];

const md = (() => {
  const f = pass;
  const v = view(f);
  const esc = (x) => String(x ?? "").replace(/[\\|[\]`*_]/g, "\\$&").replace(/</g, "&lt;").replace(/>/g, "&gt;");
  const link = (p) => `[#${p.number}](${p.url})`;
  const tbl = (head, rows) => [`| ${head.join(" | ")} |`, `| ${head.map(() => "---").join(" | ")} |`, ...rows.map((r) => `| ${r.map((c) => c || "–").join(" | ")} |`)].join("\n");
  const out = [`# Status · ${esc(model.title)}`, "", esc(header(f)), "", "## Changed since the last publish", ""];
  out.push(...(before?.steps ? (changes.length ? changes.map((c) => `- ${esc(changeLine(f, c))}`) : ["Nothing."]) : ["No earlier publish."]), "", "## Workers", "");
  const head = [...WORKER_HEAD.slice(0, 3), "Now", ...WORKER_HEAD.slice(3)];
  const rows = model.steps.map((s) => {
    const row = workerRow(f, v, s, link, esc, ", ");
    return [...row.slice(0, 3), esc(s.now), ...row.slice(3)];
  });
  out.push(rows.length ? tbl(head, rows) : "No steps yet.", "", "## Roles", "");
  out.push(model.roles.length ? tbl(["Role", "Active", "Note"], model.roles.map((r) => roleRow(f, r).map(esc))) : "No roles yet.", "", "## Steps", "");
  for (const s of model.steps) {
    out.push(`### ${esc(s.id)}${s.title ? ` · ${esc(s.title)}` : ""}`, "");
    for (const [k, x] of facts(f, v, s, true)) out.push(`- **${k}:** ${esc(x)}`);
    for (const p of s.pulls) out.push(`- **PR** ${link(p)}: ${esc(v.pullCell(p))}`);
    if (s.events.length) out.push("- **Events:**", ...s.events.map((e) => `  - ${age(e.at)} ${esc(e.kind)}: ${esc(e.text)}`));
    out.push("");
  }
  out.push("## Open deviations", "", ...(model.deviations.length ? model.deviations.map((d) => `- ${esc(d.rule)} · ${esc(d.where)}${d.rest ? ` · ${esc(d.rest)}` : ""}`) : ["None."]), "");
  out.push("## Recent", "", ...(model.recent.length ? model.recent.map((e) => `- ${age(e.at)} ${esc(e.who)} ${esc(e.kind)}: ${esc(e.text)}`) : ["No events yet."]), "");
  return out.join("\n");
})();

const html = (() => {
  const f = allow;
  const v = view(f);
  const esc = (x) => String(x ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]);
  const link = (p) => `<a href="${esc(p.url)}">#${esc(p.number)}</a>`;
  const tbl = (head, rows) =>
    `<div class="scroll"><table><thead><tr>${head.map((h) => `<th>${esc(h)}</th>`).join("")}</tr></thead><tbody>${rows
      .map((r) => `<tr>${r.map((c) => `<td>${c || "–"}</td>`).join("")}</tr>`)
      .join("")}</tbody></table></div>`;
  const ul = (items, empty) => (items.length ? `<ul>${items.map((i) => `<li>${i}</li>`).join("")}</ul>` : `<p>${empty}</p>`);
  const out = [
    "<!DOCTYPE html>",
    '<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">',
    "<title>Status</title>",
    "<style>:root{color-scheme:light dark;--fg:#1d1d1f;--bg:#fff;--muted:#6e6e73;--line:#d2d2d7}@media (prefers-color-scheme:dark){:root{--fg:#f5f5f7;--bg:#1c1c1e;--muted:#a1a1a6;--line:#3a3a3c}}body{margin:0;font:14px/1.45 system-ui,sans-serif;color:var(--fg);background:var(--bg)}main{max-width:1400px;margin:0 auto;padding:24px}h1{font-size:22px}h2{font-size:17px;margin-top:28px}h3{font-size:15px;margin:18px 0 6px}.muted{color:var(--muted)}.scroll{overflow-x:auto}table{border-collapse:collapse;width:100%}th,td{border-bottom:1px solid var(--line);padding:6px 8px;text-align:left;vertical-align:top}th{font-weight:600;white-space:nowrap}ul{margin:4px 0;padding-left:20px}a{color:inherit}</style>",
    "</head><body><main>",
    "<h1>Status</h1>",
    `<p class="muted">${esc(header(f))}</p>`,
    "<h2>Changed since the last publish</h2>",
    before?.steps
      ? ul(
          changes.filter((c) => /removed|added/.test(c.what) || changeValue(f, c.what, c.from) !== changeValue(f, c.what, c.to)).map((c) => esc(changeLine(f, c))),
          "Nothing.",
        )
      : "<p>No earlier publish.</p>",
    "<h2>Workers</h2>",
    model.steps.length ? tbl(WORKER_HEAD, model.steps.map((s) => workerRow(f, v, s, link, esc, "<br>"))) : "<p>No steps yet.</p>",
    "<h2>Roles</h2>",
    model.roles.length ? tbl(["Role", "Active", "Note"], model.roles.map((r) => roleRow(f, r).map(esc))) : "<p>No roles yet.</p>",
    "<h2>Steps</h2>",
  ];
  for (const s of model.steps) {
    out.push(`<h3>${esc(f.id(s.id))}</h3>`);
    const items = [
      ...facts(f, v, s, false).map(([k, x]) => `<strong>${esc(k)}:</strong> ${esc(x)}`),
      ...s.pulls.map((p) => `<strong>PR</strong> ${link(p)}: ${esc(v.pullCell(p))}`),
    ];
    out.push(ul(items, "Planned."));
  }
  out.push("<h2>Open deviations</h2>", ul(model.deviations.map((d) => esc(`${f.rule(d.rule) || "–"} open`)), "None."));
  out.push("</main></body></html>", "");
  return out.join("\n");
})();

if (flag("if-older") > 0 && runClosed()) process.exit(0);
replace(join(run, "board.md"), md);
replace(join(boardDir, `${hash}.json`), JSON.stringify(model));
replace(join(boardDir, `${hash}.html`), html);
const generations = readdirSync(boardDir)
  .filter((name) => /^[0-9a-f]{40}\.html$/.test(name))
  .map((name) => ({ hash: name.slice(0, 40), at: statSync(join(boardDir, name)).mtimeMs }))
  .sort((a, b) => b.at - a.at);
for (const g of generations.slice(KEEP_GENERATIONS)) {
  if (g.hash === page.hash || g.hash === hash || now - g.at < 24 * 60 * 60_000) continue;
  for (const ext of ["html", "json"]) {
    try {
      unlinkSync(join(boardDir, `${g.hash}.${ext}`));
    } catch {}
  }
}
replace(latestFile, `${JSON.stringify({ hash, github: github.status, paused: Boolean(paused), at: new Date(now).toISOString() })}\n`);
console.log(statusLine());
