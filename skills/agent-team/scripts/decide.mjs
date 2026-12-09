#!/usr/bin/env node
// Usage: node decide.mjs <RUN> "<decision>" "<rationale>" "<decided by>" "<affected steps>"
// Appends the next D-<n> (max D-id anywhere in <RUN>/decisions.md, plus 1) under a lock, and prints the id.
// A file with a D-id table gets a table row; any other file gets a heading block.
import { appendFileSync, closeSync, existsSync, openSync, readFileSync, renameSync, statSync, unlinkSync, writeFileSync, writeSync } from "node:fs";
import { join } from "node:path";

const [run, decision, rationale, decidedBy, affected] = process.argv.slice(2);
if (!run || !existsSync(run) || [decision, rationale, decidedBy, affected].some((a) => !a)) {
  console.error('usage: node decide.mjs <RUN> "<decision>" "<rationale>" "<decided by>" "<affected steps>"');
  process.exit(2);
}

const file = join(run, "decisions.md");
const lock = `${file}.lock`;
const token = `${process.pid}-${Math.random()}`;
const sleep = (ms) => Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, ms);

const acquire = () => {
  for (let i = 0; i < 400; i++) {
    try {
      const fd = openSync(lock, "wx");
      writeSync(fd, token);
      closeSync(fd);
      return;
    } catch (err) {
      if (err.code !== "EEXIST") throw err;
      try {
        if (Date.now() - statSync(lock).mtimeMs > 30_000) unlinkSync(lock);
      } catch {}
      sleep(25 + Math.random() * 25);
    }
  }
  console.error(`could not lock ${lock}`);
  process.exit(1);
};

const revision = () => {
  const plan = join(run, "plan.md");
  if (!existsSync(plan)) return 0;
  return readFileSync(plan, "utf8").match(/\*\*Revision:\*\*\s*(\d+)/)?.[1] ?? 0;
};

const oneLine = (s) => s.replace(/\s*\n\s*/g, " ").trim();
const cells = (line) => line.trim().replace(/^\||\|$/g, "").split("|").map((c) => c.trim());

// The table whose rows carry D-ids, as { header, end } line indexes, or undefined.
const decisionTable = (lines) => {
  let found;
  for (let i = 0; i + 1 < lines.length; i++) {
    if (!/^\s*\|/.test(lines[i]) || !/^\s*\|[\s:|-]+\|\s*$/.test(lines[i + 1])) continue;
    let end = i + 1;
    while (end + 1 < lines.length && /^\s*\|/.test(lines[end + 1])) end++;
    const col = cells(lines[i]).findIndex((h) => /^(d|id|d-id|#)$/i.test(h));
    const hasIds = lines.slice(i + 2, end + 1).some((l) => /^D-\d+$/.test(cells(l)[col] ?? ""));
    if (col >= 0 && (hasIds || end === i + 1)) found = { header: i, end };
    i = end;
  }
  return found;
};

const tableRow = (header, values) =>
  `| ${cells(header)
    .map((h) => {
      const key = h.toLowerCase();
      const match = Object.entries(values).find(([pattern]) => new RegExp(pattern).test(key));
      return (match?.[1] ?? "").replaceAll("|", "\\|");
    })
    .join(" | ")} |`;

acquire();
try {
  const exists = existsSync(file);
  const text = exists ? readFileSync(file, "utf8") : "";
  const last = Math.max(0, ...[...text.matchAll(/\bD-(\d+)\b/g)].map((m) => Number(m[1])));
  const id = `D-${last + 1}`;
  const when = new Date().toISOString();
  const rev = String(revision());
  const lines = text.split("\n");
  const table = decisionTable(lines);
  if (table) {
    const row = tableRow(lines[table.header], {
      "^(d|id|d-id|#)$": id,
      "decision|call": oneLine(decision),
      "rationale|why|reason": oneLine(rationale),
      "by": oneLine(decidedBy),
      "affect|step": oneLine(affected),
      "^rev": rev,
      "date|when|time": when,
    });
    lines.splice(table.end + 1, 0, row);
    writeFileSync(`${file}.tmp`, lines.join("\n"));
    renameSync(`${file}.tmp`, file);
  } else {
    appendFileSync(
      file,
      [
        exists ? (text.endsWith("\n") ? "" : "\n") : "# Decisions\n",
        `\n## ${id} (${when}, rev ${rev})\n`,
        `- Decision: ${oneLine(decision)}\n`,
        `- Rationale: ${oneLine(rationale)}\n`,
        `- Decided by: ${oneLine(decidedBy)}\n`,
        `- Affected steps: ${oneLine(affected)}\n`,
      ].join(""),
    );
  }
  console.log(id);
} finally {
  try {
    if (readFileSync(lock, "utf8") === token) unlinkSync(lock);
  } catch {}
}
