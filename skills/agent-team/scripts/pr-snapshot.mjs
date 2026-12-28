#!/usr/bin/env node
// One head-bound read of a PR through /babysit-pr's snapshot (its check dedupe, superseded-run filter,
// classifier and required-check rules), so this skill and the babysitter judge CI the same way.
//   node pr-snapshot.mjs gate <pr url | number>…   the merge gate (pr-gate.sh documents its output and checks)
//   node pr-snapshot.mjs failing <pr url | number> `head\t<sha>`, then `fail\t<check>\t<link>\t<failure id>` per
//   failed check, the id being /babysit-pr's failureId for that attempt
// A number resolves to its URL through `gh pr view` in the cwd's repository; every read goes to the URL's host,
// which must be trusted (pr-url.mjs).
// /babysit-pr is found beside this skill (its real directory, then the path it was invoked through), else in
// the cwd's repository at .agents/skills/babysit-pr.
import { execFileSync } from "node:child_process";
import { existsSync, readdirSync, readFileSync, realpathSync, statSync } from "node:fs";
import { dirname, join, resolve, sep } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

import { parsePrUrl, trustedHosts } from "./pr-url.mjs";

const babysitDir = (() => {
  const candidates = [
    resolve(dirname(fileURLToPath(import.meta.url)), "../../babysit-pr/scripts"),
    resolve(dirname(resolve(process.argv[1] ?? ".")), "../../babysit-pr/scripts"),
  ];
  try {
    const top = execFileSync("git", ["rev-parse", "--show-toplevel"], { encoding: "utf8", stdio: ["ignore", "pipe", "ignore"] }).trim();
    candidates.push(join(top, ".agents/skills/babysit-pr/scripts"));
  } catch {}
  return candidates.find((dir) => existsSync(join(dir, "github.mts")));
})();
const load = async (file) => {
  try {
    if (!babysitDir) throw new Error("not found beside agent-team or in .agents/skills");
    return await import(pathToFileURL(join(babysitDir, file)).href);
  } catch (error) {
    console.error(`pr-snapshot.mjs needs the babysit-pr skill (${file}): ${String(error.message).split("\n")[0]}`);
    process.exit(64);
  }
};
const { fetchSnapshot } = await load("github.mts");
const { checkIdentity, classifyCheck, stableHash } = await load("model.mts");
const { run } = await load("lib/run-command.mts");

const META_QUERY =
  "query AgentTeamPullRequestMeta($owner:String!,$repo:String!,$number:Int!){repository(owner:$owner,name:$repo){pullRequest(number:$number){url state headRefOid baseRefName isDraft body mergeStateStatus reviewDecision}}}";

export class HeadMoved extends Error {}

const SHA = "[0-9a-f]{40}";

const FENCE = /^ {0,3}(`{3,}|~{3,})(.*)$/;

const blankFences = (lines) => {
  let fence = "";
  return lines.map((line) => {
    const open = line.match(FENCE);
    if (fence) {
      if (open && open[1][0] === fence[0] && open[1].length >= fence.length && /^[ \t]*$/.test(open[2])) fence = "";
      return "";
    }
    if (open && !(open[1][0] === "`" && open[2].includes("`"))) {
      fence = open[1];
      return "";
    }
    return line;
  });
};

const bare = (cell) => cell.replace(/^[`*_\s]+|[`*_\s]+$/g, "");
const isPlaceholder = (text) => /^<[^<>]*>$/.test(bare(text)) && !/^<[A-Za-z][A-Za-z0-9+.-]{1,31}:[^<>\s]*>$/.test(bare(text));
const ENDS_WITH_RECORD = /(<?(https?:\/\/[^\s<>]+?)>?|(?:^|[\s(`])([\w./-]*\w\.(?:md|jsonl?|txt|log))(?:#[\w-]+)?)[`)]?\.?$/;
const isRisk = (result) => /^accepted risk:/i.test(result);
const passes = (result) => /^pass(es|ed|ing)?\b/i.test(result) || (isRisk(result) && ENDS_WITH_RECORD.test(result));
const citation = (text) => {
  const match = text.trim().match(ENDS_WITH_RECORD);
  return match ? { url: match[2], path: match[3] } : undefined;
};
const BLOCK_START = /^ {0,3}(#{1,6}(\s|$)|>|[-*+](\s|$)|\d{1,9}[.)](\s|$)|([-*_])( *\5){2,} *$)/;
const withoutComments = (text) => text.replace(/<!--[\s\S]*?-->/g, (comment) => comment.replace(/[^\n]/g, ""));

export function evidenceReason(rawBody, head, recordReason = () => "") {
  const lines = withoutComments(blankFences(rawBody.replace(/\r/g, "").split("\n")).join("\n")).split("\n");
  const starts = lines.flatMap((line, i) => (/^## Evidence\s*$/.test(line) ? [i] : []));
  if (starts.length === 0) return "no ## Evidence";
  if (starts.length > 1) return `${starts.length} ## Evidence sections`;
  const end = lines.findIndex((line, i) => i > starts[0] && /^#{1,2}\s/.test(line));
  const section = lines.slice(starts[0] + 1, end < 0 ? undefined : end);
  const declarations = section.filter((line) => /^Tested commit:/.test(line));
  if (declarations.length === 0) return "## Evidence has no Tested commit line";
  if (declarations.length > 1) return `## Evidence has ${declarations.length} Tested commit lines`;
  const [line] = declarations;
  const plain = line.match(new RegExp(`^Tested commit:\\s*(${SHA})\\s*$`));
  const carried = line.match(new RegExp(`^Tested commit:\\s*(${SHA}), equivalent at (${SHA}): (.*[A-Za-z0-9].*)$`));
  if (!plain && !carried) {
    return "## Evidence's Tested commit is not `<full SHA>` or `<full SHA>, equivalent at <full head SHA>: <reason>`";
  }
  const named = plain ? plain[1] : carried[2];
  if (named !== head) return `## Evidence does not name head ${head.slice(0, 12)}`;
  if (carried && isPlaceholder(carried[3])) return "## Evidence's equivalence reason is a placeholder";
  if (carried && !ENDS_WITH_RECORD.test(carried[3].trim())) return "## Evidence's equivalence reason does not end citing its record (a file)";
  const cells = (row) =>
    row.trim().replace(/^\|/, "").replace(/(?<!\\)\|$/, "").split(/(?<!\\)\|/).map((cell) => cell.trim());
  const filledCell = (cell) => /[\p{L}\p{N}]/u.test(cell) && !isPlaceholder(cell);
  const isHeader = (i) =>
    cells(section[i]).join("|").toLowerCase() === "check|command|result|link" &&
    cells(section[i + 1] ?? "").length === 4 &&
    cells(section[i + 1] ?? "").every((cell) => /^:?-{3,}:?$/.test(cell));
  const records = [];
  const results = [];
  for (let i = 0; i < section.length; i++) {
    if (!isHeader(i)) continue;
    for (i += 2; i < section.length && section[i].trim() !== "" && !BLOCK_START.test(section[i]); i++) {
      const row = [...cells(section[i]), "", "", "", ""].slice(0, 4);
      if (row.some(filledCell)) results.push(row);
      if (row.every(filledCell)) records.push(row);
    }
  }
  if (records.length === 0) return "## Evidence has no filled row under `| Check | Command | Result | Link |`";
  const unpassed = results.filter(([, , result]) => !passes(bare(result))).map(([check]) => bare(check) || "?");
  if (unpassed.length > 0) return `## Evidence rows neither pass nor are an accepted risk citing its record: ${list(unpassed)}`;
  const partial = results.filter((row) => !row.every(filledCell)).map(([check]) => bare(check) || "?");
  if (partial.length > 0) return `## Evidence rows with an empty cell: ${list(partial)}`;
  const cited = [...(carried ? [carried[3]] : []), ...results.map(([, , result]) => bare(result)).filter(isRisk)];
  const missing = cited.map((text) => recordReason(citation(text))).filter(Boolean);
  if (missing.length > 0) return `## Evidence cites no existing record: ${list(missing)}`;
  return "";
}

const within = (root, path) => {
  try {
    const real = realpathSync(join(root, path));
    return real.startsWith(`${realpathSync(root)}${sep}`) && statSync(real).isFile();
  } catch {
    return false;
  }
};

const git = (cwd, args) => execFileSync("git", ["-C", cwd, ...args], { encoding: "utf8", stdio: ["ignore", "pipe", "ignore"] }).trim();

function runDir(cwd) {
  const setup = process.env.AGENT_TEAM_SETUP ?? (() => {
    try {
      return join(git(cwd, ["rev-parse", "--absolute-git-dir"]), "agent-team-setup.md");
    } catch {
      return "";
    }
  })();
  try {
    return dirname(realpathSync(setup));
  } catch {
    return "";
  }
}

export function recordChecker({ cwd, head }) {
  const run = runDir(cwd);
  return (cited) => {
    if (!cited) return "?";
    if (cited.url) return `${cited.url} (a record is a file: RUN/…, .agent-team/… or a repository path)`;
    const path = cited.path.replace(/^\.\//, "");
    if (path.split("/").some((part) => part === "..")) return path;
    if (path.startsWith("RUN/")) return !run ? `${path} (no run linked: AGENT_TEAM_SETUP)` : within(run, path.slice(4)) ? "" : path;
    if (path.startsWith(".agent-team/")) {
      try {
        return within(git(cwd, ["rev-parse", "--show-toplevel"]), path) ? "" : path;
      } catch {
        return path;
      }
    }
    try {
      if (git(cwd, ["cat-file", "-t", `${head}:${path}`]) === "blob") return "";
    } catch {}
    return `${path} (not a file in the repo at ${head.slice(0, 12)})`;
  };
}

const requiredMatches = (check, required) =>
  check.name === required.context && (required.integrationId === null || check.appId === required.integrationId);

const list = (items) => [...new Set(items.map((item) => item.replace(/\s+/g, " ")))].sort().join(", ");

export const awaitingReview = (meta) => meta.mergeStateStatus === "BLOCKED" && meta.reviewDecision === "REVIEW_REQUIRED";

const MERGEABLE = new Set(["CLEAN", "HAS_HOOKS", "UNSTABLE"]);

function mergeStateReason(meta) {
  const state = meta.mergeStateStatus;
  if (MERGEABLE.has(state) || awaitingReview(meta) || (state === "DRAFT" && meta.isDraft)) return "";
  if (state === "DIRTY") return "conflicts with base";
  if (state === "UNKNOWN") return "mergeability unknown (GitHub is still computing it; gate again)";
  if (state === "BEHIND") return "behind its base branch (merge the base)";
  if (state === "BLOCKED") return `GitHub blocks the merge (review decision ${meta.reviewDecision || "none"})`;
  return `merge state ${state}`;
}

export function gateReasons(snapshot, meta, recordReason) {
  const reasons = [];
  if (meta.isDraft) reasons.push("draft");
  const merge = mergeStateReason(meta);
  if (merge) reasons.push(merge);
  const { checks, requiredChecks } = snapshot;
  if (checks.length === 0) reasons.push("no checks reported");
  const failed = checks.filter((check) => classifyCheck(check) === "failed").map((check) => check.name);
  const pending = checks.filter((check) => classifyCheck(check) === "pending").map((check) => check.name);
  if (failed.length > 0) reasons.push(`ci failing: ${list(failed)}`);
  if (pending.length > 0) reasons.push(`ci pending: ${list(pending)}`);
  const missing = requiredChecks
    .filter((required) => !checks.some((check) => requiredMatches(check, required)))
    .map((required) => required.context);
  if (missing.length > 0) reasons.push(`required check not reported: ${list(missing)}`);

  const feedback = snapshot.feedback ?? { threads: [], reviews: [] };
  const threads = feedback.threads.filter((thread) => !thread.isResolved);
  if (threads.length > 0) {
    const urls = threads.slice(0, 3).map((thread) => thread.comments[0]?.url ?? "?");
    reasons.push(`${threads.length} unresolved thread(s): ${urls.join(" ")}`);
  }
  const latest = new Map();
  for (const review of feedback.reviews) {
    if (review.author === null || review.author === snapshot.pr.author) continue;
    if (review.state === "COMMENTED" || review.state === "PENDING") continue;
    latest.set(review.author, review.state);
  }
  const requesting = [...latest].filter(([, state]) => state === "CHANGES_REQUESTED").map(([author]) => author);
  if (requesting.length > 0) reasons.push(`changes requested by ${list(requesting)}`);
  else if (meta.reviewDecision === "CHANGES_REQUESTED") reasons.push("changes requested");

  const evidence = evidenceReason(meta.body ?? "", snapshot.pr.headOid, recordReason);
  if (evidence) reasons.push(evidence);
  return reasons;
}

const firstLine = (text) => String(text).trim().split("\n")[0].slice(0, 200);

function hasProveItArtifact(stepDir, head) {
  if (existsSync(join(stepDir, "prove-it.md"))) return true;
  const artDir = join(stepDir, "artifacts", head);
  if (!existsSync(artDir)) return false;
  try {
    return readdirSync(artDir).some((entry) => existsSync(join(artDir, entry, "prove-it.md")));
  } catch {
    return false;
  }
}

const PRE_PR_SKILLS = ["test-audit", "improve-changes", "deslop"];

function parseDispatchStep(runDirPath, prUrl) {
  const dispatchPath = join(runDirPath, "dispatch.md");
  if (!existsSync(dispatchPath) || !prUrl) return "";
  const prMatch = prUrl.match(/\/([^/]+)\/pull\/(\d+)$/);
  const shortRef = prMatch ? `${prMatch[1]}#${prMatch[2]}` : "";
  const lines = readFileSync(dispatchPath, "utf8").split(/\r?\n/);
  for (const line of lines) {
    if (!line.trim().startsWith("|")) continue;
    const cells = line.trim().replace(/^\|/, "").replace(/\|$/, "").split("|").map((c) => c.trim());
    if (cells.length < 2 || !cells[0] || /^step$/i.test(cells[0]) || /^:?-{3,}:?$/.test(cells[0])) continue;
    const prCell = cells[cells.length - 1];
    if (prCell.includes(prUrl) || (shortRef && new RegExp(`(?:^|[^\\w-])${shortRef.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}(?!\\d)`).test(prCell))) {
      return cells[0];
    }
  }
  return "";
}

function resolveTeamStep(top, prUrl, explicitRun) {
  const linkFile = join(top, ".agent-team", "run");
  if (existsSync(linkFile)) {
    const [linkedRun, stepId] = readFileSync(linkFile, "utf8").split(/\r?\n/).map((line) => line.trim());
    if (linkedRun && stepId) return { runDir: linkedRun, stepId };
  }
  const run = explicitRun || process.env.AGENT_TEAM_RUN || runDir(top);
  if (!run || !prUrl) return null;
  const stepId = parseDispatchStep(run, prUrl);
  return stepId ? { runDir: run, stepId } : null;
}

export function teamProofReason(cwd, head, opts = {}) {
  let top = cwd;
  try {
    top = git(cwd, ["rev-parse", "--show-toplevel"]);
  } catch {}
  const resolved = resolveTeamStep(top, opts.prUrl ?? "", opts.runDir ?? "");
  if (!resolved) return "";
  const { runDir: run, stepId } = resolved;
  const stepDir = join(run, "steps", stepId);
  const evidencePath = join(stepDir, "evidence.md");
  const short = head.slice(0, 12);
  const reasons = [];
  if (!existsSync(evidencePath)) {
    reasons.push(`missing tester evidence (${evidencePath})`);
  } else {
    const text = readFileSync(evidencePath, "utf8");
    const hasEquiv = new RegExp(`^## ${head} equivalent [0-9a-f]{40} rev \\d+`, "m").test(text);
    const hasTesterRun = new RegExp(`^## ${head} T\\d+-[a-z0-9-]+ rev \\d+(?! \\((?:superseded|cancelled)\\))`, "m").test(text);
    if (!hasTesterRun && !hasEquiv) reasons.push(`missing tester results on ${short}`);
    if (!new RegExp(`^GOAL_CHECK ${head} pass rev \\d+`, "m").test(text)) reasons.push(`missing GOAL_CHECK pass on ${short}`);
    if (existsSync(join(top, ".agents", "skills", "prove-it", "SKILL.md"))) {
      const hasUnproven = new RegExp(`^UNPROVEN ${head}\\b`, "m").test(text);
      if (!hasProveItArtifact(stepDir, head) && !hasUnproven && !hasEquiv) {
        reasons.push(`missing /prove-it proof or UNPROVEN record on ${short}`);
      }
    }
  }
  const installedSkills = PRE_PR_SKILLS.filter((skill) => existsSync(join(top, ".agents", "skills", skill, "SKILL.md")));
  if (installedSkills.length > 0) {
    const reviewPath = join(stepDir, "review.md");
    if (!existsSync(reviewPath)) {
      reasons.push(`missing review.md with pre-PR skills (${installedSkills.join(", ")})`);
    } else {
      const reviewText = readFileSync(reviewPath, "utf8");
      const missingSkills = installedSkills.filter((skill) => !new RegExp(`\\b${skill}\\b`, "i").test(reviewText));
      if (missingSkills.length > 0) reasons.push(`missing pre-PR skills in review.md: ${missingSkills.join(", ")}`);
    }
  }
  return reasons.join("; ");
}

const callerHost = process.env.GH_HOST;
let hosts;

async function context(pr) {
  if (callerHost === undefined) delete process.env.GH_HOST;
  else process.env.GH_HOST = callerHost;
  hosts ??= trustedHosts(process.cwd(), callerHost);
  const url = /^\d+$/.test(pr) ? await run("gh", ["pr", "view", pr, "--json", "url", "--jq", ".url"]) : pr;
  const parsed = parsePrUrl(url, hosts);
  if (!parsed) throw new Error(`not a pull request URL on a trusted host (${[...hosts].join(", ")}): ${String(url).trim()}`);
  process.env.GH_HOST = parsed.host;
  const { owner, repo, number } = parsed;
  return { cwd: process.cwd(), owner, repo, repoWithOwner: `${owner}/${repo}`, number, statePath: "" };
}

async function readMeta(ctx) {
  const output = await run("gh", ["api", "graphql", "--input", "-"], {
    cwd: ctx.cwd,
    input: JSON.stringify({ query: META_QUERY, variables: { owner: ctx.owner, repo: ctx.repo, number: ctx.number } }),
  });
  const response = JSON.parse(output);
  if (response.errors?.length) throw new Error(response.errors.map((error) => error.message).join("; "));
  const meta = response.data?.repository?.pullRequest;
  if (!meta) throw new Error(`PR #${ctx.number} was not found in ${ctx.repoWithOwner}`);
  return meta;
}

const SAME = ["state", "headRefOid", "baseRefName", "isDraft", "body", "mergeStateStatus", "reviewDecision"];

function hookReason(url, head) {
  const hook = process.env.AGENT_TEAM_PR_GATE_HOOK;
  if (!hook) return "";
  try {
    execFileSync(hook, [url, head], { encoding: "utf8", stdio: ["ignore", "pipe", "pipe"], timeout: 120_000 });
    return "";
  } catch (error) {
    return `hook: ${firstLine(`${error.stdout ?? ""}${error.stderr ?? ""}`) || `exit ${error.status}`}`;
  }
}

async function readSnapshot(ctx) {
  try {
    return await fetchSnapshot(ctx, { review: true, reviewChecks: [] });
  } catch (error) {
    if (/head changed/.test(error.message)) throw new HeadMoved(error.message);
    throw error;
  }
}

async function gateRead(ctx, explicitRun = "") {
  const meta = await readMeta(ctx);
  if (meta.state === "MERGED") return { ready: true, line: `READY ${meta.url} merged` };
  if (meta.state === "CLOSED") return { ready: false, line: `BLOCKED ${meta.url} - closed` };
  const hook = hookReason(meta.url, meta.headRefOid);
  const snapshot = await readSnapshot(ctx);
  if (snapshot.pr.state !== "OPEN" || snapshot.feedback === null || snapshot.pr.headOid !== meta.headRefOid) {
    throw new HeadMoved("the PR changed while the gate read it");
  }
  const records = recordChecker({ ...ctx, head: meta.headRefOid });
  const reasons = gateReasons(snapshot, meta, records);
  const confirm = await readSnapshot(ctx);
  const after = await readMeta(ctx);
  if (
    SAME.some((key) => meta[key] !== after[key]) ||
    confirm.pr.headOid !== meta.headRefOid ||
    confirm.feedback === null ||
    JSON.stringify(gateReasons(confirm, after, records)) !== JSON.stringify(reasons)
  ) {
    throw new HeadMoved("the PR changed while the gate read it");
  }
  const teamProof = teamProofReason(ctx.cwd, meta.headRefOid, { prUrl: meta.url, runDir: explicitRun });
  if (teamProof) reasons.push(teamProof);
  if (hook) reasons.push(hook);
  if (reasons.length > 0) return { ready: false, line: `BLOCKED ${meta.url} ${meta.headRefOid} ${reasons.join("; ")}` };
  return { ready: true, line: `READY ${meta.url} ${meta.headRefOid}${awaitingReview(meta) ? " awaiting-review" : ""}` };
}

async function gateOne(pr, explicitRun = "") {
  for (let attempt = 1; attempt <= 3; attempt++) {
    try {
      return await gateRead(await context(pr), explicitRun);
    } catch (error) {
      if (error instanceof HeadMoved) continue;
      return { ready: false, line: `BLOCKED ${pr} - gh failed: ${firstLine(error.message)}` };
    }
  }
  return { ready: false, line: `BLOCKED ${pr} - the PR kept changing while the gate read it` };
}

async function failing(pr) {
  for (let attempt = 1; attempt <= 3; attempt++) {
    const ctx = await context(pr);
    let snapshot;
    try {
      snapshot = await fetchSnapshot(ctx, { review: false, reviewChecks: [] });
    } catch (error) {
      if (/head changed/.test(error.message)) continue;
      throw error;
    }
    const rows = snapshot.checks
      .filter((check) => classifyCheck(check) === "failed")
      .map((check) => {
        const id = stableHash({ headOid: snapshot.pr.headOid, ...checkIdentity(check) });
        return `fail\t${check.name.replace(/[\t\r\n]+/g, " ")}\t${(check.detailsUrl ?? "").replace(/[\t\r\n]+/g, "")}\t${id}`;
      });
    return [`head\t${snapshot.pr.headOid}`, ...rows].join("\n");
  }
  throw new Error("the PR head kept moving");
}

const invoked = (() => {
  try {
    return pathToFileURL(realpathSync(process.argv[1] ?? "")).href;
  } catch {
    return "";
  }
})();
if (import.meta.url === invoked) {
  const [mode, ...rest] = process.argv.slice(2);
  let explicitRun = "";
  const prs = [];
  for (let i = 0; i < rest.length; i++) {
    if (rest[i] === "--run" && i + 1 < rest.length) {
      explicitRun = rest[++i];
    } else {
      prs.push(rest[i]);
    }
  }
  if (mode === "gate" && prs.length > 0) {
    let ok = true;
    for (const pr of prs) {
      const { ready, line } = await gateOne(pr, explicitRun);
      console.log(line);
      ok &&= ready;
    }
    process.exitCode = ok ? 0 : 1;
  } else if (mode === "failing" && prs.length === 1 && !explicitRun) {
    try {
      console.log(await failing(prs[0]));
    } catch (error) {
      console.error(firstLine(error.message));
      process.exitCode = 2;
    }
  } else {
    console.error("usage: pr-snapshot.mjs gate [--run <RUN>] <pr url | number>... | failing <pr url | number>");
    process.exitCode = 64;
  }
}
