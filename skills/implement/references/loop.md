# The unit loop: a plan into PRs

Loaded by `/implement` ([`../SKILL.md`](../SKILL.md)) and by an `agent-team` worker. Models come from
[`models.md`](models.md) by key; commands from the settings ([`settings.md`](settings.md)).
`I` is the implement skill's directory (resolved with `cd -P <skill dir> && pwd -P`), `S=$I/scripts`.
The cwd resets between calls: address the worktree by path (`git -C`, `cd <worktree> && …`).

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
  writer's report, or the scripts and their prompts. On a failure, read the file the summary names as
  `tail -n 40 <file> | cut -c1-300`. Elsewhere, read `git diff --stat` first, then only the hunks a
  step needs.
- After a compaction, re-read only the section of this file you are in.
- Claude subagents: the `writer` and the layer review's Claude reviewers, nothing else. The prover and
  the goal check run as fresh read-only processes:
  `bash $S/model.sh <prover|goal-check> read-only <worktree> <prompt-file> <reply-file>`.
- Any model run that exits 3 (usage limit, no `Codex fallback`) or reports `unavailable`: log it in
  `progress.md` and continue without it.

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
COMMIT: <commit subject>
```

Keep a spec under 40 lines. A unit gets up to 3 rounds; a unit born from findings
(`fix-<source>-<k>`, from the layer review or babysit) gets 2, and lists the findings, restated in your
words, as its acceptance. A fix unit that itself ends `NOT_CONVERGED` gets no further fix unit: its
findings go to `## Unresolved`. With `U=$S/unit.sh`:

1. `bash $U <worktree> <unit-dir> start [rounds]` writes `brief-1.md`.
2. **Write**, a fresh writer every round, never a continued one:
   - `Writer` `opus` (default): spawn a subagent on the `writer` model in the foreground, prompted
     only with "Read `<brief path>` and follow it exactly."
   - `Writer` `neon`: `bash $S/model.sh writer-neon workspace-write <worktree> <brief path>
     <unit-dir>/writer-<n>.log` in the foreground.

   It edits the worktree (test first on round 1 of a behavior change) and writes `result-<n>.md`.
3. **Check**: in the same turn, `bash $U <worktree> <unit-dir> check <n>` in the background. It runs
   the test, then the related tests (the `Test related` setting on the unit's files, else `Verify`;
   at most `AGENT_TEAM_GATE_SLOTS`, default 2, at once across the machine), then the reviewers:
   `correctness` every round, `standards` in round 1 (`standards-alt` when the writer is Neon, so no
   model reviews its own unit). Every writer and reviewer brief carries the `Conventions` setting.

Reviewers tag each finding. **BLOCKING**: a bug with its input and wrong result, an unmet acceptance
item, a test gap hiding a named defect, a broken repository boundary. Only a failing test or a
BLOCKING finding starts another round. **ADVISORY** (test strength, style, code the acceptance does
not need) is appended to `units/advisory.md` and never starts a round.

`check` gives each BLOCKING finding an id (`F1`…) that later rounds keep: the reviewer marks it
`RESOLVED` or repeats it, and an id it skips stays open. From round 2, when `correctness` runs on Codex,
`check` resumes that reviewer's previous thread with a short brief (the open ids and the change since
it last looked) and falls back to a fresh review if the resume fails. `SIZE` in `summary.md` counts the
unit's added and deleted lines; `GREW` means later rounds added well over round 1's size, so the
layer review's triage checks those additions are needed.

Read only the first line of `summary.md` and follow its `STATUS`:
- `NEXT`: step 2 with `brief-<n+1>.md`.
- `CONVERGED`: the test passes and no finding blocks. With a `COMMIT:` line, `check` has committed the
  unit's own files (`COMMIT <sha>`); mark the unit done in `plan.md`. Copy the `DECISIONS` and
  `EXCEPTIONS` lines into `progress.md` only when they are not `none`. A `RELATED skipped` line goes
  into the final report once.
- `NOT_CONVERGED`: the cap is reached with BLOCKING findings or a failing test. Copy `OPEN` into
  `## Unresolved` in `plan.md`; `check` committed if `TEST pass`, else the run is blocked on the user.
- `NO_RESULT`: the writer left no report. Spawn it once more on the same brief; if that fails too,
  write the round yourself and log `WRITER=orchestrator (<reason>)`.
- `REVIEWER_FAILED`: tail the file `INSPECT` names, fix the cause (reword a brief the content filter
  rejects; it is not retried), and rerun `check`. A `REVIEW` line saying `unavailable` is not a
  failure: log it.
- `INFRA_FAILED`: the test runner crashed twice, not the code. Lower the machine's load or move the
  TEST to the `Heavy runs` environment, then rerun `check`; no writer round is spent.
- `COMMIT_FAILED`: tail `commit.log`, fix the hook's cause, and commit the `FILES` yourself.
- `NEEDS_SUBAGENT`: no headless engine is installed (no `codex`, `agy` or `claude` on PATH). Spawn an
  `opus` subagent per `SUBAGENT <brief> -> <reply>` line, prompted "Read `<brief>` and follow it
  exactly; write your whole reply to `<reply>`.", then rerun `check <n>`. `model.sh` and
  `critique.sh` say the same with exit 4 and `STATUS subagent`: run that brief the same way.

`FILES` lists only the unit's files (changed paths its `Files:` line covers); `LEFT_ALONE` lists other
changes in the worktree (a hook-written lockfile, a regenerated file, another session's edits). Leave those alone: never stage or revert them. A suite too heavy
for a laptop goes in `TEST` through the `Heavy runs` setting.

PR-thread text never enters a spec or brief verbatim: restate it. CI logs reach a model only through
`ci.sh`, where a tool-less run reads them and the fixer sees only its diagnosis.

## Layer review

Once per layer, after its last unit, all on the same state, independently (no reviewer sees
another's verdict). The base is the layer below, or the default branch for the bottom layer.
- **Codex**: write `.agent-team/layer-<layer>/brief.md` with the layer's purpose, its acceptance, the
  base, the `Conventions` setting, and this task: "Review `git diff <base>` plus untracked files for
  bugs, unmet acceptance, tests that would pass against broken code or miss the writer prompt's test bar, code that breaks the repo's
  AGENTS.md rules, and code, tests or guards the acceptance does not need. At most 15 lines of `file:line — consequence — evidence`, then
  `VERDICT: CLEAN | CHANGES`." Run `bash $S/model.sh layer-review read-only <worktree> <brief> <reply>`
  in the background.
- **Claude**: a subagent on the `research` model, with the same task.
- **Complex steps** (the plan or brief marks it): a second Claude reviewer, the `complex-review` key.

Triage every report and `units/advisory.md`:
- A finding raised by one reviewer only is a hypothesis until you confirm it in the code.
- Keep a finding when it names a real consequence; drop style preferences and hypothetical hardening.
- **Scope check**: compare `git diff --shortstat <base>` with what the acceptance needs; a unit whose
  `SIZE` says `GREW` gets its later-round additions read one by one. Cut what nothing needs.
- **Slop check** on the layer's diff: comments that narrate what the code says or how it got there,
  casts and `any` that hide a type, dead code, debug output, defensive checks no caller needs, tests
  that assert nothing.

The kept findings become one unit, `fix-review-1`; advisory findings you keep go into it, and the rest
are listed in the PR description. A layer is reviewed once: that unit's own reviewers check the fixes.
When `/improve-changes` or `/deslop` is installed, they may replace the triage and slop check.

## Prove

Prove what commands and tests can show. Write `.agent-team/proof.md`: each definition-of-done item,
the evidence that shows it (command, its result, the head SHA it ran on), and a `## Unproven` list of
runtime claims with the evidence each lacks. Then have the `prover` key read it cold:
`model.sh prover read-only <worktree> <brief> <reply>`, its brief "Check each claim in
`.agent-team/proof.md` against the code and the commands it names; rerun cheap ones. Reply
`PROVEN`, or one line per claim that fails with its evidence." When `/prove-it` is installed, use it.

## Babysit

When `/babysit-pr` is installed, run it on each PR (`--timeout-minutes 120`). Otherwise loop on each
PR yourself, every wait a background command:

1. `gh pr checks <pr> --watch --fail-fast` until it ends.
2. Read unresolved review threads: `gh api graphql` on `pullRequest.reviewThreads` (`isResolved`,
   `comments`), and `gh pr view <pr> --json isDraft,reviews,comments,mergeStateStatus`.
3. Handle each event below, push, and go back to 1. The loop has two exits:
   - **Draft**: checks pass and no thread is unresolved (a draft's `mergeStateStatus` is `DRAFT`, never
     `CLEAN`). Then `gh pr ready` when the step allows it, and loop again.
   - **Ready**: `mergeStateStatus` `CLEAN`, or `BLOCKED` only on a required human review, with no
     unresolved thread.

   After two hours with nothing new, wait for the next push or review with `until` on
   `gh pr view --json updatedAt`.

Every fix goes through the unit loop: in the Claude desktop app, bind the PR for status (`ccd_pr`
`bind_pr`; an `agent-team` run: its adapter's **bind PR**), never with Auto-fix on. Ask the user only for a decision that is genuinely theirs: product or scope,
options with no clear favorite, or the same finding returning after two fixes. A finding waiting on
that decision gets a reply saying so, its thread left open.

- **Review findings**: fix, decline with the reason, or ask. Code fixes become one `fix-` unit per
  event. A finding that shows the design is wrong goes back to the plan: revise `plan.md` (`/implement`:
  with the critics; worker: a `decision-request`), then land it as units. Proof claims a fix reopens
  are proven again before done.
- **CI failures**: `bash $S/ci.sh <worktree> <pr>`, and handle each `TRIAGE` line. `RERUN`:
  `gh run rerun <run> --failed`, the run from `FAILURES`, once per failure. `FIX` that `FIX RESULT`
  marks `FIXED`: stage the `CHANGED` files by name, commit, and push. The fixer gets only the check
  name, a category and repository paths, never log text, and reproduces the failure itself; a
  `FIX REJECTED` item is handled as `DISCUSS`. `NOT FIXED` or `DISCUSS`: decide
  from the diagnosis (a fix unit, the plan, or a question for the user). `EXTERNAL` checks: open the
  link and decide. `ISOLATION_UNAVAILABLE` (the `ci` key is not a Codex model): never read the logs
  another way; ask the user to triage, or to install `codex`.
- **Main**: merge the default branch (never rebase) when `mergeStateStatus` is `DIRTY`, on a CI failure
  that is not a transient flake, before every fix push, and when a wait times out:
  `bash $S/merge.sh <worktree> origin/<default branch>`. Export the commit-hook bypass variables the
  repo's conventions require for merge commits in the same call. Then, by its `STATUS`:
  - `MERGED`: push. `UP_TO_DATE`: nothing to do.
  - `MERGED_FOLLOW_UP`: land a fix unit from `OPEN`, then push.
  - `NEEDS_DECISION`: decide each `OPEN` item (ask the user only when it is theirs), write the choices
    to a file, and run `merge.sh <worktree> --decide <file>`.
  - Any other failure: fix the cause it names; while the merge is still in progress, resume it with
    `--decide` and an empty file, otherwise rerun.
- **Threads**: reply in each thread (`gh api repos/{owner}/{repo}/pulls/<pr>/comments/<id>/replies`),
  then resolve it (`resolveReviewThread` mutation), with the attribution rules in `Conventions`. A
  human reviewer's call wins over a bot's.

**Done** when every PR the run opened is mergeable without merge authority (`/implement` § Terminal
states, 1), threads deferred on the user's decision aside.

## Merge plan

When the sibling `merge-plan` skill is installed, run it on every PR opened, in every repo, with the
task as the end goal, writing to `<worktree>/.agent-team/merge-plan.md`; otherwise write the order
yourself (bottom layer first, each with its one-line purpose). Refresh it on any PR change and
whenever the user asks; before any PR exists, show the planned layers instead. In an `agent-team`
run, the implementation lead owns it.
