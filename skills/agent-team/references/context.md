# Context: compact in place

Loaded by every role. Each role is **one session for the life of the run**: same id, title and group.
Long contexts compact in place — never replace with a spare or successor — so the user finds every role
where it was yesterday.

## Thresholds

Check your context with **usage**, at most once per round, and only on a round of real work. Where the
runtime reports no usage, write the packet (step 1 below) at every phase boundary, and skip the ask.

| Session | Target | Compact mark |
| --- | --- | --- |
| Root, design lead, design branches | 120k | 150k |
| Implementation lead, tester, monitor | 100k | 180k |
| Workers | — | 200k, or a phase boundary past 150k |

A role-specific compact mark in `RUN/kickoff.md` § Run notes overrides the table above. In a run with no
implementation lead yet (`plan-only`), the design lead runs its budget guard (`roles/impl-lead.md` §
Budget guard).

Keep the context near the target: load files by section and decisions by id, and leave sweeps, logs
and raw output in subagents and files.

## At the compact mark

1. **Write the packet.** Update your checkpoint and add `## Packet` (≤ 2k tokens, replacing any older
   packet): objective, binding rule ids and `rules.md` revision, research ids/syntheses backing open
   decisions and reserved research numbers (never content), open asks, ownership (branches, files),
   SHAs, next action, background commands and scheduled jobs, live children's ids, and absolute paths of
   working files.
2. **Ask once.** Commit edits you can't afford to lose, then add one `soon` asks line: "compact me:
   type `/compact` in <your **link**>". Never blocking, so `focus` lists it after real work.
3. **Keep working.** Claude Code auto-compacts when full, and the packet makes that safe; `/compact`
   just happens at a calmer point. A worker prefers to commit and push (`dry-run`: commit only) before
   context fills.

## After a compaction

You see a summary in place of the earlier turns. Before acting:

1. Re-read your role file, your checkpoint (its packet first), `RUN/roster.md`, `RUN/kickoff.md` §
   Run notes, and your asks file. Ids come from these files, not from the summary. When `rules.md`'s
   revision moved past the packet's, re-read the sections your packet cites. The monitor then follows
   `monitor-poller.md` § Recovery.
2. Check that the packet's background commands still run (`jobs`, or the log they write); restart the
   missing ones, except a pending research check, which resumes per `research.md` § Topics and ids,
   and the implementation lead's watcher, which restarts per `roles/impl-lead.md` § First turn.
   Recreate any missing scheduled job.
3. Delete your "compact me" asks line and the packet section, then carry on from the next action.

## A session that died or is stuck

A session that runs no turn and holds no background work for 10+ minutes after a message is dead; one
that never ran (`runtime.md` § Start check) counts as dead, except a session blocked by a runtime gate
(such as Claude Desktop's repo trust prompt), which the app reruns in place under its original id once
cleared — check **list** before replacing so you never create a duplicate. Who restarts it depends on
the role:

- **Design lead, implementation lead, tester, monitor:** whoever notices (the root on the user's word,
  the implementation lead on a missed `ack-by`) adds an asks line, urgency `blocking` if work waits on
  it: "type `restart <role>` in Root (its **link**)". On that user turn, the root checks it with
  **list**:
  - **Dead:** restart it (below).
  - **Alive:** if the user says it lost its way, restart it the same way; otherwise message it and tell
    the user it is working.

  To restart: title the old session `✗ <title>` while **list** shows it, then stop it so its files keep
  one writer: remote tester via `placement.md` § The RUN mirror, Fence and close; local one via
  **close** (on desktop, `stop_session` first). Only the user closes a design lead (`runtime.md` § Who
  closes what): ask once and wait. On herdr, free a held name (`runtimes/herdr.md` § Names). Then start
  a fresh session with the **same title**, role file, and its checkpoint as brief (`RUN/kickoff.md` if
  none); send the new id to the design lead for `roster.md` (a restarted design lead writes its own).
- **Worker:** the implementation lead, per `impl-lead-cases.md` § Recovering a worker (a remote one
  fenced first, as above).
- **Design branch:** the design lead opens a new branch for what is left, on a user turn.

## Design branches

A branch ends with its mandate. A branch that reaches its compact mark first writes its `interim`
summary (`roles/design-branch.md` § Done when) and sends the design lead its path, then compacts like
any role. It never opens a second branch.
