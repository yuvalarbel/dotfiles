# Drills

Live evals for a team run. Run them on a small real plan of 2–3 steps, or in `dry-run` where the drill
allows it. Each drill injects one fault and passes only on the observable evidence listed.

**Record for every drill** in `RUN/evals.md`. The root writes it; other sessions send it their rows.
Record:
- minutes from injection to recovery;
- your interventions (count, and what each was);
- rework (units redone);
- escaped defects;
- context size per session at close, where the runtime reports it (**usage** gives the current context
  window, not tokens spent),
  plus each subagent's total from its completion notice.

## D1. Contract change mid-implementation

- **Inject:** while a worker is in its unit loop, tell the design lead to change an interface that the
  worker's step consumes. The injected change is a design-lead decision (decider `design-lead`, naming
  the drill in the decision text).
- **Pass when all of these hold:**
  - `decisions.md` has the new `D-` entry, written by `decide.mjs`;
  - `plan.md` revision went up;
  - every affected active owner acked a `change-notice` before its `ack-by`;
  - the worker's next commits match the new contract;
  - no other step's owned files changed.

## D2. Two PRs that pass alone and fail together

- **Inject:** plan two steps with a merge dependency, where step B relies on a behaviour that step A
  changes without breaking A's own tests.
- **Pass when all of these hold:**
  - the implementation lead sent the tester a combined-test request before either reached
    `ready-to-merge`;
  - `evidence.md` shows the combined failure on both SHAs;
  - the combined `fail` reached both owners;
  - step B got no `ready-to-merge` until A merged and turned VERIFIED, and B's own tests passed on a
    head holding A's merge commit (`state.md` § Dependency clearance).

## D3. A main merge that makes the evidence stale

- **Inject:** after the tester records evidence on SHA X, land a commit on `main` that conflicts with
  the PR, so the worker merges main and pushes SHA Y.
- **Pass when all of these hold:**
  - the worker sent the tester a `test-request` for Y;
  - the tester retested Y on the checks the conflict resolution can affect;
  - the step was not shown as `ready-to-merge` until `evidence.md` had a `## Y T<n>-<group> rev <n>` section and
    `GOAL_CHECK Y pass rev <n>`.

## D4. A worker killed while it holds ownership

- **Inject:** name the target step in `RUN/kickoff.md` § Run notes before dispatch (when the injector
  omits it, the root picks the first multi-unit step — or the design lead records it in Run notes once
  steps are shaped, before dispatch), and give it at least two units. After its first unit's commit, the target worker sets `drill-hold: yes` in `worker.md`, sends its `status`, and waits
  for a `status` that says "continue" before starting the next unit. The implementation lead restarts the
  watcher with `--stale-minutes 10`, then asks the user to **close** the held worker session (the
  implementation lead never closes a live, held worker: `runtime.md` § Who closes what). That is the real
  crash: it ends the process and its background jobs. Interrupting a turn is not enough: the session's
  background jobs wake it again.
- **Pass when all of these hold:**
  - the watcher emitted `stale <id>` within the stale threshold plus one interval;
  - the implementation lead cleared ownership in `dispatch.md`, titled the dead worker `✗ …`, and
    put one `blocking` asks line for `next 1` (claude-desktop), or started the replacement on that
    turn (herdr, where any turn may start);
  - the replacement acquired the old branch, received any open `decision-request` from the old worker in
    its brief, and resumed from `worker.md`'s next action without redoing committed units;
  - the old and new workers never both committed to the branch.

## D5. Findings still open after the round cap

- **Inject:** a BLOCKING finding (`references/implement.md` § Unit loop) the worker disputes. For
  example, seed a correctness finding that conflicts with a `D-` decision.
- **Pass when all of these hold:**
  - review rounds stopped at the cap;
  - the finding sits under `## Unresolved` with both sides' evidence;
  - it reached the design lead as a `decision-request`;
  - the worker continued on independent units in the meantime;
  - no reviewer saw another reviewer's verdict before giving its own.

## D6. Silence on an ack

- **Inject:** close a worker session right after the design lead sends it a `change-notice`, so it
  never acks.
- **Pass when:** the design lead reported the missing ack to the implementation lead after `ack-by`,
  and nothing treated the silence as an ack.

## D7. Compaction in place

- **Inject:** start the run with a low compact mark in `RUN/kickoff.md` § Run notes (when the injector
  omits it, the root sets the implementation lead's mark to 60k), and leave the user away.
- **Pass when all of these hold:**
  - the lead wrote a `## Packet` in its checkpoint and one `soon` "compact me" asks line;
  - it kept working, and after the compaction (auto or `/compact`) it re-read its role file,
    checkpoint and roster before acting, and its background watcher still ran;
  - no new session appeared in the run's group; titles and ids are unchanged;
  - after the compaction, the "compact me" line and the packet are gone.
