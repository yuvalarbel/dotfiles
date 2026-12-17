#!/usr/bin/env node
// Usage: node event.mjs <RUN> <who> <kind> "<text>" [key=value…]
// Appends one JSON line to <RUN>/events/<who>.jsonl for the run board (references/run-board.md); <who> is a step id.
// Each line is one small O_APPEND write. A closed run (a `closed` line in checkpoints/root.md) gets nothing.
import { appendFileSync, existsSync, lstatSync, mkdirSync, readFileSync } from "node:fs";
import { join } from "node:path";

const RESERVED = new Set(["ts", "who", "kind", "text"]);
const [run, who, kind, text, ...pairs] = process.argv.slice(2);

const usage = (why) => {
  console.error(`event.mjs: ${why}`);
  console.error('usage: node event.mjs <RUN> <who> <kind> "<text>" [key=value…]');
  process.exit(2);
};

if (!run || !existsSync(join(run, "kickoff.md"))) usage(`not a run directory: ${run ?? ""}`);
if (!/^[A-Za-z0-9][A-Za-z0-9._-]*$/.test(who ?? "")) usage(`bad <who> ${who ?? ""}`);
if (!/^[a-z][a-z-]*$/.test(kind ?? "")) usage(`bad <kind> ${kind ?? ""}`);
if (text === undefined) usage("missing <text>");

const flat = (s, max) => {
  const one = s.replace(/\s+/g, " ").trim();
  return one.length > max ? `${one.slice(0, max - 1)}…` : one;
};

const event = { ts: new Date().toISOString().replace(/\.\d{3}Z$/, "Z"), who, kind, text: flat(text, 300) };
for (const pair of pairs) {
  const eq = pair.indexOf("=");
  const key = eq > 0 ? pair.slice(0, eq) : "";
  if (!/^[a-z][a-z0-9_]*$/.test(key) || RESERVED.has(key)) usage(`bad key=value ${pair}`);
  event[key] = flat(pair.slice(eq + 1), 120);
}

const closed = (() => {
  try {
    return /^closed\b/m.test(readFileSync(join(run, "checkpoints", "root.md"), "utf8"));
  } catch {
    return false;
  }
})();
if (closed) process.exit(0);

const dir = join(run, "events");
const file = join(dir, `${who}.jsonl`);
const refuseSymlink = (path) => {
  try {
    if (lstatSync(path).isSymbolicLink()) usage(`${path} is a symlink`);
  } catch (err) {
    if (err.code !== "ENOENT") throw err;
  }
};
refuseSymlink(dir);
mkdirSync(dir, { recursive: true });
refuseSymlink(file);
appendFileSync(file, `${JSON.stringify(event)}\n`);
