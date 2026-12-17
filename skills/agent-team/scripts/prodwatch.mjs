#!/usr/bin/env node
// Usage: node prodwatch.mjs <RUN> [--interval-seconds 60] [--sweep-hours 4] [--summary-hours 24]
//        node prodwatch.mjs <RUN> --pending <n>
//        node prodwatch.mjs <RUN> --stop
// The prod monitor's poller. Runs the read-only probes in <RUN>/monitor/probes/<id>.json and loops until an
// actionable event, then prints one line "EVENT <kind> ... #<n>" (<n>: its journal number) and exits 0:
//   plan-revised <rev> | breach <id> <signal> <value> | probe-failed <id> <signal|deploy>
//   | deploy-seen <id> <seen at> | window-closed <id> <window end> | sweep | summary <path> | error bad-probe <file>
// "EVENT stop" (RUN/STOP exists) carries no number and is not journaled. These startup errors print
// "EVENT error <reason>" and exit 2, unjournaled: run-dir-missing, bad-option <name>, already-running <pid>,
// lock-failed.
// --pending <n>: prints, as above, each event after journal number <n> that a poller printed and that is still
// current, then exits 0. --stop: stops the running poller and its command's process group, and prints
// "stopped <pid>" or "not-running" (exit 0), or "EVENT error stop-failed <pid>" (exit 2).
// Probe file (the monitor writes it; re-read every tick):
//   { "step": "S3", "planRev": 4, "mergeSha": "<sha>", "mergedAt": "<last PR's merge, ISO-8601>",
//     "windowHours": 72, "everyMinutes": 30,
//     "deploy": "<command; {sha} becomes mergeSha; exit 0 deployed, 1 not yet>" | null,
//     "deployedAt": "<confirmed rollout time, ISO-8601>" | null,
//     "signals": [{ "name": "error-rate", "command": "<command measuring the trailing everyMinutes; last
//                   stdout line is one number>", "max": 0.05, "min": null, "consecutive": 1, "rearm": 0 }],
//     "manual": ["<name of a check the monitor measures by hand>"] }
// Omittable: planRev, everyMinutes (30), deploy, deployedAt, manual ([]), and per signal one of max/min,
// consecutive (1), rearm (0; bump it to re-arm a breach the monitor rejected).
// The deploy command runs until it exits 0 (deploy-seen, once). Signals run, and the window starts, from the
// window start: the monitor's confirmed deployedAt; with neither deployedAt nor deploy, mergedAt; with only
// deploy, none yet. The first sample waits one everyMinutes past the start. Log lines carry each command's
// launch time. Window end: min(start + windowHours, mergedAt + 7 days); with no start: mergedAt + 7 days.
// While an open probe lists manual checks or has no deployedAt, summary comes at least hourly.
// A signal's counters reset when its command, thresholds, rearm, everyMinutes, deployedAt or the merge SHA
// change. A step event's journal entry records the step, its merge SHA, everyMinutes and a definition key: the
// signal's hash (everyMinutes included), the deploy command's hash, or the window end. It is printed, by the
// poller or --pending, only while the probe's merge SHA and that key still match (a deploy event also needs no
// deployedAt yet). Each command runs in its own process group, killed when the command ends, fails, times
// out (120 s) or RUN/STOP appears, and when the poller exits on a signal; a poller that takes over a dead one's
// lock kills that one's command group. A probe whose deploy command or first signal RUN/STOP cut short runs again at
// once on resume; one cut at a later signal waits its cadence, so no completed sample counts twice. A new deploy
// command runs again even after a deploy-seen.
// Command output is data: only one finite number is parsed from it. <RUN>/monitor/.prodwatch/log keeps every
// sample; summary.md holds the latest summary; events journals every event of a tick, one JSON object per
// line, before any is printed, and the poller prints the journal in order, one event per run, saving its
// cursor only after printing, so a crash can repeat an event but never lose one. One poller per RUN (the lock directory).
import { spawn, spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import {
  appendFileSync,
  closeSync,
  existsSync,
  mkdirSync,
  openSync,
  readFileSync,
  readSync,
  readdirSync,
  realpathSync,
  renameSync,
  rmSync,
  rmdirSync,
  statSync,
  unlinkSync,
  writeFileSync,
  writeSync,
} from "node:fs";
import { join, resolve } from "node:path";

const out = (line) => writeSync(1, `${line}\n`);
const args = process.argv.slice(2);
const run = args[0];
if (!run || !existsSync(run)) {
  out("EVENT error run-dir-missing");
  process.exit(2);
}
const NUMBER = /^[-+]?(\d+(\.\d*)?|\.\d+)([eE][-+]?\d+)?$/;
const given = (name) => args.indexOf(`--${name}`) > 0;
const opt = (name, fallback, min = Number.MIN_VALUE) => {
  const i = args.indexOf(`--${name}`);
  const raw = i > 0 ? String(args[i + 1] ?? "") : undefined;
  const value = raw === undefined ? fallback : raw.length <= 64 && NUMBER.test(raw) ? Number(raw) : NaN;
  if (!Number.isFinite(value) || value < min) {
    out(`EVENT error bad-option ${name}`);
    process.exit(2);
  }
  return value;
};
const intervalMs = opt("interval-seconds", 60) * 1000;
const sweepMs = opt("sweep-hours", 4) * 3_600_000;
const summaryMs = opt("summary-hours", 24) * 3_600_000;

const HOUR = 3_600_000;
const CAP_MS = 7 * 24 * HOUR;
const FAILURES = 3;
const TIMEOUT_MS = 120_000;
const NAME = /^[A-Za-z0-9._-]{1,64}$/;

const probesDir = join(run, "monitor", "probes");
const watchDir = join(run, "monitor", ".prodwatch");
const stateFile = join(watchDir, "state.json");
const logFile = join(watchDir, "log");
const eventsFile = join(watchDir, "events");
const summaryFile = join(watchDir, "summary.md");
const lockDir = join(watchDir, "lock");
const groupOf = (owner) => join(watchDir, `group-${owner}`);
mkdirSync(watchDir, { recursive: true });

const now = () => Date.now();
const iso = (ms) => new Date(ms).toISOString().replace(/\.\d{3}Z$/, "Z");
const sleep = (ms) => Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, ms);
const hash = (value) => createHash("sha256").update(JSON.stringify(value)).digest("hex").slice(0, 16);
const writeAtomic = (file, content) => {
  const tmp = `${file}.tmp-${process.pid}`;
  writeFileSync(tmp, content);
  renameSync(tmp, file);
};

const load = () => {
  try {
    const parsed = JSON.parse(readFileSync(stateFile, "utf8"));
    return parsed && typeof parsed === "object" && !Array.isArray(parsed) ? parsed : {};
  } catch {
    return {};
  }
};

const readJournal = () => {
  let text;
  try {
    text = readFileSync(eventsFile, "utf8");
  } catch {
    return [];
  }
  const entries = [];
  for (const line of text.split("\n")) {
    try {
      const e = JSON.parse(line);
      if (e && Number.isInteger(e.n) && typeof e.event === "string") entries.push(e);
    } catch {}
  }
  return entries;
};

const finiteOrNull = (v) => v === undefined || v === null || (typeof v === "number" && Number.isFinite(v));
const isoOrNull = (v) => v === undefined || v === null || (typeof v === "string" && Number.isFinite(Date.parse(v)));

const validProbe = (p) =>
  p &&
  typeof p === "object" &&
  typeof p.step === "string" &&
  NAME.test(p.step) &&
  typeof p.mergeSha === "string" &&
  /^[0-9a-f]{7,40}$/.test(p.mergeSha) &&
  typeof p.mergedAt === "string" &&
  Number.isFinite(Date.parse(p.mergedAt)) &&
  typeof p.windowHours === "number" &&
  Number.isFinite(p.windowHours) &&
  p.windowHours > 0 &&
  finiteOrNull(p.planRev) &&
  (p.everyMinutes === undefined || p.everyMinutes === null || (typeof p.everyMinutes === "number" && p.everyMinutes > 0 && Number.isFinite(p.everyMinutes))) &&
  (p.deploy === undefined || p.deploy === null || (typeof p.deploy === "string" && p.deploy.trim() !== "" && !p.deploy.includes("\0"))) &&
  isoOrNull(p.deployedAt) &&
  (p.manual === undefined || p.manual === null || (Array.isArray(p.manual) && p.manual.every((m) => typeof m === "string" && m.trim() !== "" && m.length <= 200 && !/[\u0000-\u001f]/.test(m)))) &&
  Array.isArray(p.signals) &&
  new Set(p.signals.map((s) => s?.name)).size === p.signals.length &&
  p.signals.every(
    (s) =>
      s &&
      typeof s.name === "string" &&
      NAME.test(s.name) &&
      s.name !== "deploy" &&
      typeof s.command === "string" &&
      s.command.trim() !== "" &&
      !s.command.includes("\0") &&
      finiteOrNull(s.max) &&
      finiteOrNull(s.min) &&
      (typeof s.max === "number" || typeof s.min === "number") &&
      !(typeof s.max === "number" && typeof s.min === "number" && s.min > s.max) &&
      (s.rearm === undefined || s.rearm === null || Number.isInteger(s.rearm)) &&
      (s.consecutive === undefined || s.consecutive === null || (Number.isInteger(s.consecutive) && s.consecutive > 0)),
  );

const readProbes = () => {
  const valid = [];
  const bad = [];
  if (!existsSync(probesDir)) return { valid, bad };
  for (const file of readdirSync(probesDir).filter((f) => f.endsWith(".json")).sort()) {
    let probe;
    try {
      probe = JSON.parse(readFileSync(join(probesDir, file), "utf8"));
    } catch {
      probe = undefined;
    }
    if (validProbe(probe) && `${probe.step}.json` === file) valid.push(probe);
    else bad.push(file);
  }
  return { valid, bad };
};

const everyMinutes = (probe) => probe.everyMinutes ?? 30;
const confirmedAt = (probe) => (probe.deployedAt ? Date.parse(probe.deployedAt) : undefined);
const startOf = (probe) => confirmedAt(probe) ?? (probe.deploy ? undefined : Date.parse(probe.mergedAt));
const windowEnd = (probe) => {
  const cap = Date.parse(probe.mergedAt) + CAP_MS;
  const at = startOf(probe);
  return at === undefined ? cap : Math.min(at + probe.windowHours * HOUR, cap);
};
const signalDef = (s, probe) =>
  hash([probe.mergeSha, probe.deployedAt ?? null, everyMinutes(probe), s.command, s.min ?? null, s.max ?? null, s.consecutive ?? 1, s.rearm ?? 0]);
const deployDef = (probe) => hash([probe.mergeSha, probe.deploy]);

const stillCurrent = (e, probe) => {
  if (!e.step) return true;
  if (!probe || probe.mergeSha !== e.sha) return false;
  if (e.kind === "deploy") return confirmedAt(probe) === undefined && Boolean(probe.deploy) && deployDef(probe) === e.def;
  if (e.kind === "signal") {
    const s = probe.signals.find((x) => x.name === e.name);
    return s !== undefined && signalDef(s, probe) === e.def;
  }
  if (e.kind === "close") return iso(windowEnd(probe)) === e.def;
  return false;
};

const print = (e) => out(`EVENT ${e.event} #${e.n}`);

if (given("pending")) {
  const after = opt("pending", 0, 0);
  const { delivered, skipped } = load();
  const dropped = new Set(Array.isArray(skipped) ? skipped : []);
  const byStep = Object.fromEntries(readProbes().valid.map((p) => [p.step, p]));
  for (const e of readJournal()) {
    if (e.n > after && Number.isInteger(delivered) && e.n <= delivered && !dropped.has(e.n) && stillCurrent(e, byStep[e.step])) print(e);
  }
  process.exit(0);
}

const alive = (pid) => {
  try {
    process.kill(pid, 0);
    return true;
  } catch (err) {
    return err.code === "EPERM";
  }
};
const started = (pid) => {
  const r = spawnSync("ps", ["-o", "lstart=", "-p", String(pid)], { encoding: "utf8", env: { ...process.env, LC_ALL: "C" } });
  const at = r.error || r.status !== 0 ? "" : r.stdout.trim();
  return at || undefined;
};
const runId = (() => {
  try {
    return realpathSync(run);
  } catch {
    return resolve(run);
  }
})();
const pids = (text) =>
  String(text ?? "")
    .split(/\s+/)
    .filter((x) => /^\d{1,10}$/.test(x))
    .map(Number)
    .filter((pid) => pid > 1 && pid !== process.pid);
const readText = (path) => {
  try {
    return readFileSync(path, "utf8");
  } catch {
    return "";
  }
};
// A marker holds its owner's registration, {pid, started, run}: a live pid is this run's poller only while its
// start time matches, so a reused pid is never taken for one; a live owner whose start time cannot be read holds.
const identity = (o) => {
  if (!alive(o.pid)) return "dead";
  let reg;
  try {
    reg = JSON.parse(readText(join(lockDir, o.marker)));
  } catch {
    return "other";
  }
  if (reg?.pid !== o.pid || reg.run !== runId) return "other";
  if (typeof reg.started !== "string") return "unknown";
  const at = started(o.pid);
  if (at === undefined) return alive(o.pid) ? "unknown" : "dead";
  return at === reg.started ? "poller" : "other";
};
const holds = (o) => ["poller", "unknown"].includes(identity(o));
const OWNER = /^owner-(\d+)-[0-9a-f]+$/;
const owners = () => {
  try {
    return readdirSync(lockDir)
      .filter((n) => OWNER.test(n))
      .map((n) => ({ marker: n, pid: Number(n.match(OWNER)[1]) }))
      .filter((o) => pids(String(o.pid)).length === 1);
  } catch {
    return [];
  }
};
const groupGone = (g) => {
  try {
    process.kill(-g, 0);
    return false;
  } catch (err) {
    return err.code === "ESRCH";
  }
};
// A group file holds "<pgid> <leader start>"; its group is killed only while it is still that command's: alive, and
// its leader either gone or started at that time.
const killRecordedGroup = (path) => {
  const text = readText(path);
  const [g] = pids(text.split(" ")[0]);
  const at = text.slice(String(g).length).trim();
  let signaled;
  if (g !== undefined && !groupGone(g) && (!alive(g) || (at !== "" && started(g) === at))) {
    try {
      process.kill(-g, "SIGKILL");
      signaled = g;
    } catch (err) {
      if (err.code !== "ESRCH") return g;
    }
  }
  rmSync(path, { force: true });
  return signaled;
};

if (given("stop")) {
  const failed = (pid) => {
    out(`EVENT error stop-failed ${pid}`);
    process.exit(2);
  };
  const orphans = () => {
    const left = owners()
      .filter((o) => identity(o) === "dead")
      .map((o) => killRecordedGroup(groupOf(o.marker)))
      .filter((g) => g !== undefined);
    for (let i = 0; i < 20 && !left.every(groupGone); i++) sleep(100);
    const live = left.find((g) => !groupGone(g));
    if (live !== undefined) failed(live);
    out("not-running");
    process.exit(0);
  };
  const holder = owners().find(holds);
  if (!holder) orphans();
  const who = identity(holder);
  if (who === "dead") orphans();
  if (who !== "poller") failed(holder.pid);
  const kill = (target, sig) => {
    try {
      process.kill(target, sig);
    } catch {}
  };
  const stat = (pid) => spawnSync("ps", ["-o", "stat=", "-p", String(pid)], { encoding: "utf8" }).stdout?.trim() ?? "";
  kill(holder.pid, "SIGSTOP");
  for (let i = 0; i < 20 && alive(holder.pid) && !/^T/.test(stat(holder.pid)); i++) sleep(50);
  const owned = existsSync(join(lockDir, holder.marker));
  if (!alive(holder.pid) || !owned) {
    if (alive(holder.pid)) kill(holder.pid, "SIGCONT");
    killRecordedGroup(groupOf(holder.marker));
    out("not-running");
    process.exit(0);
  }
  if (!/^T/.test(stat(holder.pid)) || identity(holder) !== "poller") {
    kill(holder.pid, "SIGCONT");
    failed(holder.pid);
  }
  const children = spawnSync("pgrep", ["-P", String(holder.pid)], { encoding: "utf8" });
  if (children.error || ![0, 1].includes(children.status)) {
    kill(holder.pid, "SIGCONT");
    failed(holder.pid);
  }
  const direct = pids(children.stdout);
  const recorded = killRecordedGroup(groupOf(holder.marker));
  const groups = [...direct, ...(recorded === undefined ? [] : [recorded])];
  for (const g of direct) kill(-g, "SIGKILL");
  for (const child of direct) kill(child, "SIGKILL");
  kill(holder.pid, "SIGKILL");
  const stopped = () => (!alive(holder.pid) || /^Z/.test(stat(holder.pid))) && groups.every(groupGone);
  for (let i = 0; i < 50 && !stopped(); i++) sleep(100);
  if (!stopped()) failed(holder.pid);
  try {
    unlinkSync(join(lockDir, holder.marker));
    rmdirSync(lockDir);
  } catch {}
  out(`stopped ${holder.pid}`);
  process.exit(0);
}

// The lock is a directory holding one marker named after its owner, installed by renaming a prepared directory
// (which fails onto a non-empty one); a dead owner's lock is cleared by unlinking that exact marker and then
// rmdir, which fails if a new owner already moved in.
const marker = `owner-${process.pid}-${createHash("sha1").update(`${process.pid}${Math.random()}${now()}`).digest("hex").slice(0, 12)}`;
let locked = false;
const lock = () => {
  const prepared = join(watchDir, `.${marker}`);
  const registration = JSON.stringify({ pid: process.pid, started: started(process.pid) ?? null, run: runId });
  for (let attempt = 0; attempt < 50; attempt++) {
    mkdirSync(prepared, { recursive: true });
    writeFileSync(join(prepared, marker), registration);
    try {
      renameSync(prepared, lockDir);
      locked = true;
      return;
    } catch (err) {
      if (err.code === "ENOTDIR") {
        try {
          unlinkSync(lockDir);
        } catch {
          sleep(20);
        }
        continue;
      }
      if (!["EEXIST", "ENOTEMPTY"].includes(err.code)) break;
    }
    const seen = owners();
    const live = seen.find(holds);
    if (live) {
      rmSync(prepared, { recursive: true, force: true });
      out(`EVENT error already-running ${live.pid}`);
      process.exit(2);
    }
    try {
      for (const o of seen) {
        killRecordedGroup(groupOf(o.marker));
        unlinkSync(join(lockDir, o.marker));
      }
      rmdirSync(lockDir);
    } catch {
      sleep(20);
    }
  }
  rmSync(prepared, { recursive: true, force: true });
  out("EVENT error lock-failed");
  process.exit(2);
};
lock();
let running;
const killRunning = () => {
  if (running === undefined) return;
  try {
    process.kill(-running, "SIGKILL");
  } catch {}
};
process.on("exit", () => {
  if (!locked) return;
  killRunning();
  rmSync(groupOf(marker), { force: true });
  try {
    unlinkSync(join(lockDir, marker));
    rmdirSync(lockDir);
  } catch {}
});
for (const [sig, code] of [["SIGINT", 130], ["SIGTERM", 143], ["SIGHUP", 129]]) process.on(sig, () => process.exit(code));

const state = load();
if (!state.probes || typeof state.probes !== "object") state.probes = {};
if (!Array.isArray(state.badFiles)) state.badFiles = [];
if (!Number.isFinite(state.startedAt)) state.startedAt = now();
const lastJournaled = readJournal().at(-1)?.n ?? 0;
state.seq = Math.max(Number.isInteger(state.seq) ? state.seq : 0, lastJournaled);
if (!Number.isInteger(state.delivered)) state.delivered = 0;
if (!Array.isArray(state.skipped)) state.skipped = [];
delete state.printed;

const save = () => writeAtomic(stateFile, JSON.stringify(state, null, 2));

const tornTail = () => {
  try {
    const size = statSync(eventsFile).size;
    if (size === 0) return false;
    const buf = Buffer.alloc(1);
    const fd = openSync(eventsFile, "r");
    readSync(fd, buf, 0, 1, size - 1);
    closeSync(fd);
    return buf[0] !== 0x0a;
  } catch {
    return false;
  }
};

const journal = (events) => {
  const at = iso(now());
  const lines = events.map(({ rank, line, ...rest }) => JSON.stringify({ n: ++state.seq, at, event: line, ...rest }));
  appendFileSync(eventsFile, `${tornTail() ? "\n" : ""}${lines.map((l) => `${l}\n`).join("")}`);
};

if (Array.isArray(state.pending)) {
  const carried = state.pending.filter((e) => e && typeof e.line === "string" && !["close", "deploy"].includes(e.kind));
  if (carried.length) journal(carried.map((e) => ({ line: e.line })));
  for (const e of state.pending) {
    const ps = e?.step ? state.probes[e.step] : undefined;
    if (!ps) continue;
    if (e.kind === "close") delete ps.closedFor;
    if (e.kind === "deploy") {
      delete ps.deploySeenFor;
      delete ps.commands?.deploy;
    }
  }
}
delete state.pending;

const nextCurrent = (byStep) => {
  if (state.delivered >= state.seq) return undefined;
  for (const e of readJournal()) {
    if (e.n <= state.delivered) continue;
    state.delivered = e.n;
    if (stillCurrent(e, byStep[e.step])) return e;
    state.skipped.push(e.n);
  }
  state.delivered = state.seq;
  return undefined;
};

const deliver = (e) => {
  print(e);
  save();
  process.exit(0);
};

const snippet = (text) =>
  String(text ?? "")
    .replace(/[\u0000-\u001f\u007f-\u009f]+/g, " ")
    .trim()
    .slice(0, 200);

const log = (id, cmd, outcome, detail = "", at = now()) =>
  appendFileSync(logFile, `${iso(at)} ${id} ${cmd} ${outcome}${detail ? ` ${snippet(detail)}` : ""}\n`);

const exec = (command) =>
  new Promise((done) => {
    let child;
    try {
      child = spawn("bash", ["-c", command], { stdio: ["ignore", "pipe", "pipe"], detached: true });
    } catch {
      done({ status: null, out: "", kind: "spawn-error", err: "" });
      return;
    }
    const group = pids(String(child.pid))[0];
    if (group !== undefined) {
      running = group;
      writeFileSync(groupOf(marker), `${group} ${started(group) ?? ""}`);
    }
    const chunks = { out: [], err: [] };
    let size = 0;
    let kind;
    let status;
    let signal;
    let settled = false;
    let timer;
    let stopper;
    let grace;
    const finish = () => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      clearTimeout(grace);
      clearInterval(stopper);
      killRunning();
      running = undefined;
      rmSync(groupOf(marker), { force: true });
      child.stdout.destroy();
      child.stderr.destroy();
      const text = (key) => Buffer.concat(chunks[key]).toString("utf8");
      done({ status: kind ? null : status, out: text("out"), kind: kind ?? `exit:${status ?? signal}`, err: text("err") });
    };
    const end = (why) => {
      kind ??= why;
      killRunning();
      finish();
    };
    const take = (key) => (chunk) => {
      size += chunk.length;
      if (size > 1024 * 1024) end("spawn-error");
      else chunks[key].push(chunk);
    };
    child.stdout.on("data", take("out"));
    child.stderr.on("data", take("err"));
    timer = setTimeout(() => end("timeout"), TIMEOUT_MS);
    stopper = setInterval(() => stopNow() && end("stopped"), 1000);
    child.on("exit", (code, sig) => {
      status = code;
      signal = sig;
      killRunning();
      grace = setTimeout(finish, 1000);
    });
    child.on("error", () => end("spawn-error"));
    child.on("close", finish);
  });

const numberOf = (out) => {
  const last = out.slice(out.trimEnd().lastIndexOf("\n") + 1).trim();
  if (last.length > 64 || !NUMBER.test(last)) return undefined;
  const value = Number(last);
  return Number.isFinite(value) ? value : undefined;
};

const counters = (ps, key, def) => {
  const c = ps.commands[key];
  if (c && c.def === def) return c;
  return (ps.commands[key] = { def });
};

const failure = (c, id, key) => {
  c.failures = (c.failures ?? 0) + 1;
  c.periodFailures = (c.periodFailures ?? 0) + 1;
  c.outside = 0;
  c.breachFired = false;
  if (c.failures >= FAILURES && !c.failedFired) {
    c.failedFired = true;
    return `probe-failed ${id} ${key}`;
  }
  return undefined;
};

const stopNow = () => existsSync(join(run, "STOP"));

const needsHand = (probe) => (Array.isArray(probe.manual) && probe.manual.length > 0) || confirmedAt(probe) === undefined;

const runProbe = async (probe, ps) => {
  const id = probe.step;
  const tag = { step: id, sha: probe.mergeSha, every: everyMinutes(probe) };
  const events = [];
  const start = startOf(probe);
  if (start === undefined) {
    const def = deployDef(probe);
    if (ps.deploySeenFor === def) return events;
    const previous = ps.lastDeployRun;
    ps.lastDeployRun = now();
    const c = counters(ps, "deploy", def);
    const r = await exec(probe.deploy.replaceAll("{sha}", probe.mergeSha));
    if (r.kind === "stopped") {
      ps.lastDeployRun = previous;
      return events;
    }
    if (r.status === 0 || r.status === 1) {
      c.failures = 0;
      c.failedFired = false;
    }
    if (r.status === 0) {
      ps.deploySeenAt = now();
      ps.deploySeenFor = def;
      log(id, "deploy", "deployed");
      events.push({ rank: 4, line: `deploy-seen ${id} ${iso(ps.deploySeenAt)}`, ...tag, kind: "deploy", def });
    } else if (r.status === 1) {
      log(id, "deploy", "not-yet");
    } else {
      log(id, "deploy", `failed ${r.kind}`, r.err);
      const e = failure(c, id, "deploy");
      if (e) events.push({ rank: 3, line: e, ...tag, kind: "deploy", def });
    }
    return events;
  }
  const every = everyMinutes(probe) * 60_000;
  if (now() < start + every) return events;
  const previous = ps.lastRun;
  ps.lastRun = now();
  for (const s of probe.signals) {
    if (stopNow()) {
      if (s === probe.signals[0]) ps.lastRun = previous;
      break;
    }
    if (now() >= windowEnd(probe)) break;
    const def = signalDef(s, probe);
    const c = counters(ps, s.name, def);
    const launched = now();
    const r = await exec(s.command);
    if (r.kind === "stopped") {
      if (s === probe.signals[0]) ps.lastRun = previous;
      break;
    }
    const value = r.status === 0 ? numberOf(r.out) : undefined;
    if (value === undefined) {
      log(id, s.name, `failed ${r.status === 0 ? "not-a-number" : r.kind}`, r.status === 0 ? "" : r.err, launched);
      const e = failure(c, id, s.name);
      if (e) events.push({ rank: 3, line: e, ...tag, kind: "signal", name: s.name, def });
      continue;
    }
    c.failures = 0;
    c.failedFired = false;
    c.last = value;
    c.periodMin = Math.min(c.periodMin ?? value, value);
    c.periodMax = Math.max(c.periodMax ?? value, value);
    c.periodSamples = (c.periodSamples ?? 0) + 1;
    const out = (typeof s.max === "number" && value > s.max) || (typeof s.min === "number" && value < s.min);
    log(id, s.name, out ? "outside" : "ok", String(value), launched);
    if (!out) {
      c.outside = 0;
      c.breachFired = false;
      continue;
    }
    c.outside = (c.outside ?? 0) + 1;
    if (c.outside >= (s.consecutive ?? 1) && !c.breachFired) {
      c.breachFired = true;
      events.push({ rank: 2, line: `breach ${id} ${s.name} ${value}`, ...tag, kind: "signal", name: s.name, def });
    }
  }
  return events;
};

const planRevision = () => {
  try {
    const m = readFileSync(join(run, "plan.md"), "utf8").match(/^\s*-?\s*\*\*Revision:\*\*\s*r?(\d+)/m);
    return m ? Number(m[1]) : undefined;
  } catch {
    return undefined;
  }
};

const writeSummary = (list, t) => {
  const since = state.lastSummary ?? state.startedAt;
  const lines = [`# prodwatch summary ${iso(t)}`, "", `Period since ${iso(since)}.`, ""];
  for (const probe of list) {
    const ps = state.probes[probe.step];
    if (!ps) continue;
    const end = windowEnd(probe);
    if (end < since) continue;
    const at = confirmedAt(probe);
    const deploy =
      at !== undefined
        ? `deployed ${iso(at)}`
        : ps.deploySeenAt !== undefined && probe.deploy && ps.deploySeenFor === deployDef(probe)
          ? `deploy seen ${iso(ps.deploySeenAt)}, unconfirmed`
          : probe.deploy
            ? "deploy not seen"
            : "no deploy check, window from the merge";
    lines.push(`## ${probe.step}`, "", `plan-rev ${probe.planRev ?? "?"}, ${deploy}, window end ${iso(end)}${t >= end ? " (closed)" : ""}`, "");
    if (probe.manual?.length) lines.push(`Manual: ${probe.manual.join(", ")}`, "");
    lines.push("| Command | Last | Min | Max | Samples | Failures |", "| --- | --- | --- | --- | --- | --- |");
    for (const key of ["deploy", ...probe.signals.map((s) => s.name)]) {
      const c = ps.commands[key];
      const s = probe.signals.find((x) => x.name === key);
      if (!c || c.def !== (key === "deploy" ? deployDef(probe) : signalDef(s, probe))) continue;
      lines.push(
        `| ${key} | ${c.last ?? "–"} | ${c.periodMin ?? "–"} | ${c.periodMax ?? "–"} | ${c.periodSamples ?? 0} | ${c.periodFailures ?? 0} |`,
      );
      delete c.periodMin;
      delete c.periodMax;
      c.periodSamples = 0;
      c.periodFailures = 0;
    }
    lines.push("");
  }
  writeAtomic(summaryFile, lines.join("\n"));
};

const tick = async () => {
  if (stopNow()) {
    save();
    out("EVENT stop");
    process.exit(0);
  }
  const { valid: list, bad } = readProbes();
  const byStep = Object.fromEntries(list.map((p) => [p.step, p]));
  const queued = nextCurrent(byStep);
  if (queued) deliver(queued);

  const t = now();
  const events = [];
  state.badFiles = state.badFiles.filter((f) => bad.includes(f));
  for (const file of bad) {
    if (state.badFiles.includes(file)) continue;
    state.badFiles.push(file);
    events.push({ rank: 0, line: `error bad-probe ${NAME.test(file) ? file : "<unprintable>"}` });
  }

  const open = list.filter((p) => t < windowEnd(p));
  const rev = planRevision();
  const known = Math.min(...open.map((p) => p.planRev ?? 0));
  if (rev !== undefined && open.length > 0 && rev > known && rev > (state.announcedRev ?? 0)) {
    state.announcedRev = rev;
    events.push({ rank: 1, line: `plan-revised ${rev}` });
  }

  for (const probe of list) {
    if (stopNow()) break;
    if (state.probes[probe.step]?.mergeSha !== probe.mergeSha) {
      state.probes[probe.step] = { commands: {}, mergeSha: probe.mergeSha };
    }
    const ps = state.probes[probe.step];
    const end = windowEnd(probe);
    if (now() >= end) {
      if (ps.closedFor !== end) {
        ps.closedFor = end;
        const tag = { step: probe.step, sha: probe.mergeSha, every: everyMinutes(probe) };
        events.push({ rank: 5, line: `window-closed ${probe.step} ${iso(end)}`, ...tag, kind: "close", def: iso(end) });
      }
      continue;
    }
    const every = everyMinutes(probe) * 60_000;
    const last = startOf(probe) === undefined ? ps.lastDeployRun : ps.lastRun;
    if (last !== undefined && t - last < every) continue;
    events.push(...(await runProbe(probe, ps)));
  }
  if (stopNow()) {
    events.sort((a, b) => a.rank - b.rank);
    if (events.length) journal(events);
    save();
    out("EVENT stop");
    process.exit(0);
  }

  for (const p of list) {
    const ps = state.probes[p.step];
    if (!ps) continue;
    if (confirmedAt(p) !== undefined) ps.deployedAt = confirmedAt(p);
    else delete ps.deployedAt;
  }
  const recent = Object.values(state.probes).filter((ps) => Number.isFinite(ps?.deployedAt) && t - ps.deployedAt < CAP_MS);
  state.lastSweep ??= t;
  if (open.length > 0 && recent.length >= 2 && t - state.lastSweep >= sweepMs) {
    state.lastSweep = t;
    events.push({ rank: 6, line: "sweep" });
  }
  const summaryEvery = open.some(needsHand) ? Math.min(summaryMs, HOUR) : summaryMs;
  if (t - (state.lastSummary ?? state.startedAt) >= summaryEvery) {
    writeSummary(list, t);
    state.lastSummary = t;
    events.push({ rank: 7, line: `summary ${summaryFile}` });
  }

  if (events.length === 0) {
    save();
    return;
  }
  events.sort((a, b) => a.rank - b.rank);
  journal(events);
  const first = nextCurrent(Object.fromEntries(readProbes().valid.map((p) => [p.step, p])));
  if (first) deliver(first);
  save();
};

for (;;) {
  await tick();
  await new Promise((r) => setTimeout(r, intervalMs));
}
