#!/usr/bin/env node
// Usage: node watch.mjs <RUN> [--stale-minutes 45] [--interval-seconds 60]
// Loops until an actionable event, then prints one line "EVENT <kind> ..." and exits 0:
//   stop | stale <id> <minutes> | merged <id> <pr url> | merged-layer <id> <pr url> | closed <id> <pr url>
//   | ci-fail <id> <pr url> <sha>
// `merged` fires when every PR of the step has merged; `merged-layer` for a layer while others are not merged;
// `closed` when a PR closes unmerged (the step then never fires `merged`).
// A merged or closed PR is not polled again.
// worker.md's `pr:` (templates/checkpoint.md) may list several PR URLs (a stack), comma- or space-separated; a value with no URL
// (none, evidence-only) is skipped. Every other PR change goes to <RUN>/.watch/log. Each event fires once.
import { execFileSync } from "node:child_process";
import { appendFileSync, existsSync, mkdirSync, readFileSync, readdirSync, renameSync, statSync, writeFileSync } from "node:fs";
import { join } from "node:path";

const args = process.argv.slice(2);
const run = args[0];
if (!run || !existsSync(run)) {
  console.log(`EVENT error run-dir-missing ${run ?? ""}`);
  process.exit(2);
}
const opt = (name, fallback) => {
  const i = args.indexOf(`--${name}`);
  const value = i > 0 ? Number(args[i + 1]) : fallback;
  if (!Number.isFinite(value) || value <= 0) {
    console.log(`EVENT error bad-option ${name}`);
    process.exit(2);
  }
  return value;
};
try {
  execFileSync("gh", ["--version"], { stdio: "ignore", timeout: 30_000 });
} catch {
  console.log("EVENT error gh-missing: install the GitHub CLI (gh) and run `gh auth login`, then restart the watcher");
  process.exit(2);
}
const staleMinutes = opt("stale-minutes", 45);
const intervalMs = opt("interval-seconds", 60) * 1000;

const watchDir = join(run, ".watch");
const stateFile = join(watchDir, "state.json");
const logFile = join(watchDir, "log");
mkdirSync(watchDir, { recursive: true });
const load = () => {
  try {
    return JSON.parse(readFileSync(stateFile, "utf8"));
  } catch {
    return {};
  }
};
const seen = load();
const entry = (id) => (seen[id] ??= {});

const field = (text, key) => text.match(new RegExp(`^${key}:\\s*(.+)$`, "m"))?.[1].trim();

const checkpoints = () => {
  const stepsDir = join(run, "steps");
  if (!existsSync(stepsDir)) return [];
  return readdirSync(stepsDir)
    .filter((id) => existsSync(join(stepsDir, id, "worker.md")))
    .map((id) => {
      const file = join(stepsDir, id, "worker.md");
      const text = readFileSync(file, "utf8");
      const lastSeen = Math.max(Date.parse(field(text, "heartbeat") ?? "") || 0, statSync(file).mtimeMs);
      const prs = (field(text, "pr") ?? "").split(/[\s,]+/).filter((p) => /^https?:\/\//.test(p));
      return { id, lastSeen, state: field(text, "state"), prs };
    });
};

const prView = (url) => {
  const out = execFileSync(
    "gh",
    ["pr", "view", url, "--json", "state,headRefOid,mergeStateStatus,reviewDecision,statusCheckRollup"],
    { encoding: "utf8", stdio: ["ignore", "pipe", "ignore"], timeout: 60_000 },
  );
  const pr = JSON.parse(out);
  const conclusions = (pr.statusCheckRollup ?? []).map((c) => c.conclusion || c.state || c.status);
  const FAIL = ["FAILURE", "ERROR", "TIMED_OUT", "CANCELLED", "ACTION_REQUIRED", "STARTUP_FAILURE"];
  const GREEN = ["SUCCESS", "NEUTRAL", "SKIPPED"];
  const checks = conclusions.some((c) => FAIL.includes(c))
    ? "fail"
    : conclusions.every((c) => GREEN.includes(c))
      ? "pass"
      : "pending";
  const summary = `${pr.state}/${pr.mergeStateStatus}/${pr.reviewDecision || "NONE"}/checks:${checks}`;
  return { state: pr.state, sha: pr.headRefOid, checks, summary };
};

const save = () => {
  writeFileSync(`${stateFile}.tmp`, JSON.stringify(seen, null, 2));
  renameSync(`${stateFile}.tmp`, stateFile);
};

const emit = (line) => {
  save();
  console.log(`EVENT ${line}`);
  process.exit(0);
};

const tick = () => {
  if (existsSync(join(run, "STOP"))) emit("stop");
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
      if (p.merged || p.closed) continue;
      let pr;
      try {
        pr = prView(url);
      } catch (err) {
        appendFileSync(logFile, `${new Date().toISOString()} ${cp.id} ${url} gh-error ${String(err.message).split("\n")[0]}\n`);
        continue;
      }
      if (p.summary !== pr.summary) {
        appendFileSync(logFile, `${new Date().toISOString()} ${cp.id} ${url} ${pr.sha} ${pr.summary}\n`);
        p.summary = pr.summary;
        save();
      }
      if (pr.state === "MERGED") {
        p.merged = true;
        const done = cp.prs.every((u) => entry(`${cp.id} ${u}`).merged);
        emit(`${done ? "merged" : "merged-layer"} ${cp.id} ${url}`);
      }
      if (pr.state === "CLOSED") {
        p.closed = true;
        emit(`closed ${cp.id} ${url}`);
      }
      if (pr.checks === "fail" && p.ciFailSha !== pr.sha) {
        p.ciFailSha = pr.sha;
        emit(`ci-fail ${cp.id} ${url} ${pr.sha}`);
      }
    }
  }
};

for (;;) {
  tick();
  await new Promise((r) => setTimeout(r, intervalMs));
}
