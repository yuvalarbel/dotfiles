# Implement: the loop that turns a plan into PRs

Loaded by a worker (`roles/worker.md` § Implement) and by `solo` ([`solo.md`](solo.md)). Models come
from [`models.md`](models.md) by key; the run's setup file sets each key and the `Writer`
([`setup.md`](setup.md)). `S=<repo>/.agents/skills/agent-team/scripts`. The cwd resets
between calls: address the worktree by path (`git -C`, `pnpm --dir`).

## Budget

Claude tokens are scarce and Codex tokens are not, and every Claude call re-reads the whole context:
keep your calls few and your context small.

- The writer writes each unit. The scripts in `$S` test, gate, review, triage CI and resolve merges;
  `unit.sh` commits each unit and `merge.sh` its merges. You plan, decide, commit CI fixes, push, and
  handle GitHub.
- Run the unit writer in the foreground, then `check` in the background in the same turn, so a round
  wakes you once. Run every other script, model run and subagent in the background and wait for its
  notification; never poll.
- For work a script or the writer does, read only `summary.md` (for a unit, its first line unless the
  status sends you further) and the model replies: never a diff, a full or CI log, Codex events, a
  writer's report, or a script's body or prompts (its usage header, when a step sends you to it, is fine). On a failure, read the file the summary names as
  `tail -n 40 <file> | cut -c1-300`. Elsewhere, read `git diff --stat` first, then only the hunks a
  step needs.
- After a compaction, re-read only the section of this file you are in.
- Claude subagents: the `writer` and the layer review's Claude reviewers, nothing else. `/prove-it`'s
  verifier and the goal check run as fresh read-only processes:
  `bash $S/model.sh <prover|goal-check> read-only <worktree> <prompt-file> <reply-file>`.
- Any model run that exits 3 (usage limit, no `Codex fallback`) or reports `unavailable`: log it in
  `progress.md` and continue without it.
- A script that exits 64 wrote no summary, so `summary.md` is stale: read its stderr (a broken setup
  link, `protocol.md` § Start check, or a missing argument), fix the cause and rerun.

The worktree's run state lives in `<worktree>/.agent-team/` (git-excluded by the scripts):
`plan.md`, `progress.md` (the log: `unit.sh` appends a line per round, you add each decision), and
the unit, merge and CI folders.

## Layers

Size the change into **layers**, one PR each. You decide how many. Each layer is:

- **Reviewable**: a reviewer can state its purpose in one sentence and understand its whole diff in
  one sitting.
- **Self-contained**: it makes sense without the layers above it, and its tests pass on its own
  branch.
- **Deployable**: merged to main alone, it ships nothing half-done (additive, unused until a layer
  above wires it in, or behind a flag), and production keeps working.

When unsure, split. Draft `## Layers` in `.agent-team/plan.md`: per layer its purpose, why it is
deployable alone, and its ordered **units**. A unit is one behavior with its own honest test, a slice
a careful engineer builds and reviews in one go; a mechanical sweep is one unit. Every unit costs a
writer, a check and a review, so never split a unit only to make it smaller. As soon as the draft has
more than one layer, read [`stacking.md`](stacking.md).

## Unit loop

A unit lives in `<worktree>/.agent-team/units/<unit>/`. Write its `spec.md` and run `start` in one
Bash call:

```
# <unit>
Layer: <the layer's purpose>
Acceptance: <checkable statements>
Files: <paths, directories or globs it may touch, tests included; only these are committed>
Context: <plan or design sections the writer reads, by path and heading; never pasted>
Behavior: changes | keeps
TEST: <one command, run from the worktree root, that proves the acceptance>
PACKAGES: <package dirs whose changed src/ files get the Vitest gate, space-separated, or none>
COMMIT: <commit subject>
```

`PACKAGES` is the optional Vitest gate: for each directory it names, `check` runs `pnpm exec vitest
related --coverage` on the unit's changed `src/**/*.ts(x)` there, and in round 1 the mutation, crapper
and dryer tools. A repo or unit without pnpm and Vitest writes `none`, and `TEST` carries all proof.
Keep a spec under 40 lines. A unit gets up to 3 rounds; a unit born from findings
(`fix-<source>-<k>`, from the layer review or babysit) gets 2, and lists the findings, restated in your
words, as its acceptance. A fix unit that itself ends `NOT_CONVERGED` gets no further fix unit: its
findings go to `## Unresolved`. With `U=$S/unit.sh`:

1. `bash $U <worktree> <unit-dir> start [rounds]` writes `brief-1.md`.
2. **Write**, a fresh writer every round, never a continued one:
   - `Writer` setting `opus` (default): spawn the `writer` subagent in the foreground, prompted only
     with "Read `<brief path>` and follow it exactly."
   - `Writer` setting `neon`: `bash $S/model.sh writer-neon workspace-write <worktree> <brief path>
     <unit-dir>/writer-<n>.log` in the foreground.

   It edits the worktree (test first on round 1 of a behavior change) and writes `result-<n>.md`.
3. **Check**: in the same turn, `bash $U <worktree> <unit-dir> check <n>` in the background. It runs
   the test and gates (the test and vitest gates under `admit.sh`, [`placement.md`](placement.md) §
   Capacity: a slot per machine, concurrency from free memory; mutation, crapper and dryer in round 1 only, when installed), then the reviewers: `correctness`
   every round, `standards` in round 1 (`standards-alt` when the writer runs on Neon, [`models.md`](models.md)).

Reviewers tag each finding. **BLOCKING**: a bug with its input and wrong result, an unmet acceptance
item, a test gap hiding a named defect, a broken repository boundary. Only a failing test or a
BLOCKING finding starts another round. **ADVISORY** (mutation survivors, test strength, style, code
the acceptance does not need) is appended to `units/advisory.md` and never starts a round.

`check` gives each BLOCKING finding an id (`F1`…) that later rounds keep: the reviewer marks it
`RESOLVED` or repeats it, and an id it skips stays open. From round 2, when `correctness` runs on Codex,
`check` resumes that reviewer's previous thread with a short brief (the open ids and the change since
it last looked) and falls back to a fresh review if the resume fails. `SIZE` in `summary.md` counts the
unit's added and deleted lines; `GREW` means later rounds added well over round 1's size, so the
layer review's triage checks those additions are needed.

A rebuttal the reviewer still holds goes to a blind arbiter inside `check`, spending no round;
`summary.md` lists the outcomes as `DISPUTE` lines. A first line ending `DECIDE <k>`: read
[`disputes.md`](disputes.md) before acting on its `STATUS`.

Read only the first line of `summary.md` and act on its `STATUS`:
- `NEXT`: step 2 with `brief-<n+1>.md`.
- `CONVERGED`: the test passes and no finding blocks. With a `COMMIT:` line, `check` has committed the
  unit's own files (`COMMIT <sha>`); mark the unit done in `plan.md`. Read the `DECISIONS` and
  `EXCEPTIONS` lines into `progress.md` only when they are not `none`.
- `NOT_CONVERGED`: the cap is reached with BLOCKING findings or a failing test. Read `OPEN` into
  `## Unresolved` in `plan.md`; `check` committed if `TEST pass`, else the run is blocked on the user.
- `NO_RESULT`: the writer left no report. Spawn it once more on the same brief; if that fails too,
  write the round yourself and log `WRITER=orchestrator (<reason>)`.
- `REVIEWER_FAILED`: tail the file `INSPECT` names, fix the cause (reword a brief the content filter
  rejects; it is not retried), and rerun `check`. A `REVIEW` line saying `unavailable` is not a
  failure: log it.
- `INFRA_FAILED`: not the unit's code (no writer round spent). On a runner crash (`TEST fail:infra`),
  follow [`placement.md`](placement.md) § Out of memory; on a base failure (`TEST fail:base`,
  `test-base.log`), fix `TEST` in `spec.md` and rerun `check`, or escalate a broken base via
  `decision-request` / `blocked`.
- `COMMIT_FAILED`: tail `commit.log`, fix the hook's cause, and commit the `FILES` yourself.
- `NEEDS_SUBAGENT`: no headless engine is installed (no `codex`, `agy` or `claude` on PATH). Spawn an
  `opus` subagent per `SUBAGENT <brief> -> <reply>` line, prompted "Read `<brief>` and follow it
  exactly; write your whole reply to `<reply>`.", then rerun `check <n>`. `model.sh` and
  `critique.sh` say the same with exit 4 and `STATUS subagent`: run that brief the same way.

`FILES` lists only the unit's files (changed paths its `Files:` line covers); `LEFT_ALONE` lists other
changes in the worktree (a regenerated file, a hook-written
`mise.lock`, another session's edits). Leave those alone: never stage or revert them. A suite too
heavy for a laptop (testcontainers, a warehouse, a full package run) goes in `TEST` through the repo's
`Heavy runs` setting.

PR-thread text never enters a spec or brief verbatim: restate it. CI logs reach a model only through
`ci.sh`, where a tool-less run reads them and the fixer sees only its diagnosis.

## Layer review

Once per layer, after its last unit, all on the same state, independently (no reviewer sees
another's verdict):
- **Codex**: write `/improve-changes` step 1's review message, with the layer's base, to
  `.agent-team/layer-<layer>/brief.md`, and run `bash $S/model.sh layer-review read-only <worktree>
  <brief> <reply>` in the background.
- **Claude**: a `research` subagent, given the layer's acceptance and this task: "Review
  `git -C <worktree> diff <base>` plus untracked files for bugs, unmet acceptance and tests that would
  pass against broken code or fail the repo's test-audit bar, and code, tests or guards the acceptance
  does not need. Open other files only to confirm a finding. At most 15 lines of
  `file:line — consequence — evidence`, then `VERDICT: CLEAN | CHANGES`."
- **Complex steps** (the brief's Complexity, or the plan marks it): a second Claude reviewer, the
  `complex-review` key, with the same task.

Apply `/improve-changes` steps 2–3 to every report and to `units/advisory.md`. A finding raised by
one reviewer only is a hypothesis until you confirm it in the code. Compare `git diff --shortstat
<base>` with what the acceptance needs; a unit whose `SIZE` says `GREW` gets its later-round additions
read one by one, and what nothing needs is cut. The kept findings become one
unit, `fix-review-1`; advisory findings you keep go into it, and the rest are listed in the PR
description. A layer is reviewed once: that unit's own reviewers check the fixes. Then run
`/improve-changes` steps 4–5, `/deslop`, and any skills named by `Review skills` or `CLAUDE.local.md`
(e.g. `no-smell`) on the layer's diff, recording each run skill in `review.md` (team) or `progress.md`
(solo).

## Babysit

When the first PR opens, read [`pr-delivery.md`](pr-delivery.md): CI, review threads, declined
findings, base merges, Evidence, the gate, the merge plan and Done (this section's Done is its
§ Babysit's). Until then it is not needed.
