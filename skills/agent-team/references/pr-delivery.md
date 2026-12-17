# PR delivery: from an open PR to mergeable

Read when the first PR opens, by its owner (a worker, or the session running `solo`); until then the
unit loop in [`implement.md`](implement.md) is all you need. `$S`, the budget rules and the unit loop
are `implement.md`'s; every code fix still goes through that loop.

## Babysit

Run the `/babysit-pr` watcher with `--timeout-minutes 120`. In the Claude desktop app, also bind the PR
for its status (`ccd_pr` `bind_pr`; in a team run, the adapter's **bind PR**), never with Auto-fix on:
every fix goes through the unit loop.
The watcher delivers the events, and a wake with no watcher alive restarts it. On a draft, the
watcher's `ready` means only that the bots are done (`/babysit-pr` step 1). **Draft exit**: every
thread resolved or waiting on the user's decision; then run `gh pr ready` and restart the watcher for
the final `ready` (solo: Done also waits for step 7, and 6 and 8 when they apply). This skill authorizes batches past
`/babysit-pr`'s remediation budget (`--authorized-remediation`). Ask the user only for a decision that
is genuinely theirs: product or scope, options with no clear favorite, or the same finding returning
after two fixes. Acknowledge a finding waiting on that decision as a Defer, its thread left open, so
the watcher can reach `ready`; **Done** below settles the open thread.

- **Review findings**: decide each with `/babysit-pr`'s outcomes. Code fixes become one `fix-` unit
  per event. A finding that shows the design is wrong goes back to the plan: revise `plan.md` (solo:
  with the critics; worker: a `decision-request`), then land it as units. Proof claims a fix reopens
  are proven again before done.
- **Declined findings**: before replying to a thread you decline in whole or part, follow
  [`disputes.md`](disputes.md) § Declined PR findings. No thread you declined is resolved on your
  rebuttal alone.
- **CI failures**: `bash $S/ci.sh <worktree> <pr>` (it reads failures as `/babysit-pr` classifies
  them), and act on each `TRIAGE` line. `RERUN`: `/babysit-pr`'s ledger is the one rerun budget, so
  the delivered `attention` event decides both whether a run may be rerun and what is acknowledged.
  A rerun repeats every failed job of its run: rerun a run (from `FAILURES`) only when every failed
  job in it is triaged `RERUN` and `gh run view <run> --json headSha,attempt,jobs`, read right
  before, shows the PR's current head and each failed job's `databaseId` as the `checkRunId` of a
  failure in that event with this `runId`, this `attempt` as its `runAttempt`, and `canAutoRerun`
  true. Then `gh run rerun <run>
  --failed`, and only once it exits 0, acknowledge those failure IDs with `--item` and `--rerun`
  (`/babysit-pr` step 3); a refused rerun records nothing. An event failure whose run shows another
  head or a newer attempt is obsolete: acknowledge it without `--rerun`. Any other `RERUN` is
  `DISCUSS`.
  `FIX` that `FIX RESULT` marks `FIXED`: stage the `CHANGED` files by name, commit, and push. The
  fixer gets only the check name, a category and repository paths, never log text, and reproduces the
  failure itself; a `FIX REJECTED` item is handled as `DISCUSS`. `NOT FIXED` or `DISCUSS`: decide from
  the diagnosis (a fix unit, the plan, or a question for the user). Handle `EXTERNAL` checks per
  `/babysit-pr`'s `ci-failures.md`. `ISOLATION_UNAVAILABLE` (the `ci` key is not a Codex model): never
  read the logs another way; ask the user to triage, or to point `ci` at a Codex model.
- **Main**: merge the default branch (never rebase) when an event, `once` or the gate shows
  `mergeStateStatus` `DIRTY` or `BEHIND`, on a CI failure that is not a transient flake, before every fix push, and on every watcher
  `timeout`, and on a base merge the implementation lead orders, whatever the merge state: `bash $S/merge.sh <worktree> origin/<default branch>`. It replaces `base-updates.md`'s
  stop-and-ask. Export the commit-hook bypass variables the repo's conventions require for merge
  commits in the same call. Its check is `AGENT_TEAM_MERGE_CHECK`, else a `turbo.json` repo's typecheck; on any `CHECK skipped`, run the repo's `Verify` before pushing. Act on its `STATUS`:
  - `MERGED`: push. `UP_TO_DATE`: nothing to do.
  - `MERGED_FOLLOW_UP`: land a fix unit from `OPEN`, then push.
  - `NEEDS_DECISION`: decide each `OPEN` item (ask the user only when it is theirs), write the choices
    to a file, and run `merge.sh <worktree> --decide <file>`.
  - Any other failure: fix the cause it names; while the merge is still in progress, resume it with
    `--decide` and an empty file, otherwise rerun.
- **Threads**: decide, reply and resolve per `/babysit-pr`'s `review-feedback.md`, bot and human
  alike. The repo's and the user's conventions (team: Run notes § Conventions; solo: `CLAUDE.local.md`
  and memory) win over its reply-draft and signature rules: where they authorize replies in human
  threads, post them; where they forbid an attribution line, sign none. A human reviewer's call wins
  over a bot's.
- **Evidence**: each PR body carries one `## Evidence` section in
  [`../templates/evidence.md`](../templates/evidence.md)'s form (its comment gives the rules
  `pr-gate.sh` enforces, cited records included) from the PR's opening on. Only the PR's owner writes
  it, so two body writes never race, from the head's results (team: `evidence.md`'s `<SHA>` headings
  and the tester's `prove-it.md`; solo: `progress.md` and step 7's `.proof/proof.md`), a row per check
  or proof claim. After a push, rewrite it from the new head's results, or, when the push cannot
  affect the tested checks ([`protocol.md`](protocol.md) Principle 2), carry it with the template's
  `equivalent at` line. Edit only it and `## Unproven`: `gh pr view --json body`,
  then `gh pr edit --body-file`.
- **Gate**: `bash $S/pr-gate.sh <every PR URL, a stack's bottom first>` prints per PR `READY <url>
  <sha>`, `READY <url> <sha> awaiting-review` (a required approval is pending: ready for human review
  only), or `BLOCKED <url> <sha>` with reasons, which the bullets above settle (`mergeability
  unknown`: gate again in a minute). It exits 0 only when every PR is READY; a merge offer needs
  `READY` without `awaiting-review`.

**Done** when every PR the run opened is mergeable without merge authority, or `awaiting-review`
([`solo.md`](solo.md) § Terminal states, 1, every condition read on one head SHA; the gate's READY is one). The watcher
reaches `ready` past an acknowledged Defer; the gate stays BLOCKED on any unresolved thread. A thread
waiting on a prerequisite (another change landing, a decision of yours) keeps the run waiting; once
it is met, settle the thread (a fix, or a no-change reply) and resolve it. When no prerequisite is outstanding and every PR is
mergeable or blocked only by threads waiting on the user's decision (a Defer of theirs, a reply draft
awaiting their approval), the run ends at terminal state 3, naming those threads.

## Merge plan

Run `/merge-plan` on every PR opened, in every repo, with the task as the end goal, writing to
`<worktree>/.agent-team/merge-plan.md`. Refresh it on any PR change and whenever the user asks; before
any PR exists, show the planned layers instead. In a team run, the implementation lead owns it.
