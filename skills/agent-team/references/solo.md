# Solo: one ticket to review-ready PRs, in this session

`/agent-team solo <ticket | task> [notes]` runs one step with no team: this session plans, decides
and ships; the loop in [`implement.md`](implement.md) writes and checks. **Goal: every PR ready for
human review.** Models come from [`models.md`](models.md), as [`setup.md`](setup.md) § Solo settles
them before step 1; repo commands from the repo's `## Skill settings`; `$S` is as in `implement.md`. `/improve-changes`, `/prove-it` and `/create-pr` are user-invoked: read each
one's `SKILL.md` and follow it inline (`/prove-it` as step 7 limits it). Read `<repo>/CLAUDE.local.md` if it exists.

## Terminal states

The run ends in exactly one of three ways; anything else means continue.

1. Every PR is ready for human review or mergeable: `bash $S/pr-gate.sh <every PR>` prints `READY`
   for each, `awaiting-review` included (`pr-delivery.md` § Babysit, Gate), `/babysit-pr` reports `ready`, and the goal check
   passes on the current head.
   Report the URLs and that evidence. No session merges (`safety.md`).
2. A PR `CLOSED` unmerged: report the reason.
3. A blocker only the user can clear (a decision the run cannot make, no environment the task needs;
   for open threads, `pr-delivery.md` § Babysit's Done): notify the user, say what you need, stop.

A turn ends only at a terminal state or while a background job the harness reports back on is
running. A user message mid-run is answered in that turn, folded into the run, and the run continues;
a request to stop ends it. The run is a **persistence loop** on the goal: after every step and fix,
re-check the terminal states.

## Steps

A step starts once every step in its **After** cell is done; steps whose inputs are met run
concurrently.

| Step | After | What |
| --- | --- | --- |
| 1. Ticket | | § Ticket |
| 2. Worktree | 1 | § Worktree; start the e2e environment in the background when step 6 will need one |
| 3. Plan | 2 | § Plan, then the critique |
| 4. Units | 3 | `implement.md` § Layers and § Unit loop. When a repo skill in `.agents/skills/` owns the task type (match its `description`), its edits go through the unit loop too; read its whole directory, branch files included. Done when the ticket's definition of done holds and the test tier that exercises the change passes: a change touching a real dependency (DB, external call) needs its integration tier |
| 5. Layer review | 4 | `implement.md` § Layer review, once per layer; then re-run step 4's test tier |
| 6. E2e | 4, environment ready | When the repo's skills give the change an end-to-end run, run it on the e2e environment. Record durations and peak memory in `progress.md` as the lead for step 7's footprint claim |
| 7. Prove | 4 | `/prove-it` with the ticket and worktree, evidence only: its §§ 1–3, never its § Publish, so this session alone writes the PR body (step 9). Its verifier is the `prover` key (`implement.md` § Budget). A capture on the e2e environment waits for step 6's run. Done at `PROVEN`, or its `## Unproven` list written, in `.proof/proof.md`. Without the environment `/prove-it` needs (or without `/prove-it`), prove what commands and tests can show, list each runtime claim under `## Unproven` with the evidence it lacks, and go on: Done stays reachable |
| 8. Monitoring | 5 | When `plan.md` calls the change big, or the final diff adds a service, queue, worker, scheduled job or asynchronous path: write its monitors where the repo's monitoring skill or conventions keep them, in a sibling worktree with its own draft PR when they live in another repo. Done when every new path has its monitor, or `plan.md` gives the reason it needs none |
| 9. PRs | 5, and 8 when it applies | `/create-pr`, once per layer, bottom first (with no tracker, `/create-pr` stops on its issue check: open each PR with `gh pr create --draft`, its body in the repo's `PR template` or `/pr-description`'s format, titled without a ticket id); pass `## Unresolved` and the monitor PR's link; write the `## Evidence` section yourself (`pr-delivery.md` § Babysit, Evidence): a row per `proof.md` claim, and its `## Unproven` items under the body's `## Unproven` |
| 10. Babysit | 9 | [`pr-delivery.md`](pr-delivery.md) § Babysit, which sets the draft exit; the final `ready` waits for step 7, and 6 and 8 when they apply. On `ready`, run the goal check |
| 11. Cleanup | 10 | § Cleanup |

With more than one layer, [`stacking.md`](stacking.md) changes steps 4–10.

## Rules

- **Sub-skills run unattended**: only a sub-skill's own gates stop the run. Pass each the ticket and
  the worktree, so the whole run stays on one ticket and one branch.
- **Never wait idle.** Start anything slow as soon as its inputs are known (the e2e environment, the
  critics, CI); meanwhile do the next step that doesn't need it. Two jobs that write to the same
  checkout or environment never run at once. A fix that lands while steps 6–9 run invalidates only
  the claims and checks it touches.
- **Heavy runs** (suites, builds, e2e) go where the repo's `Heavy runs` setting says; without one,
  locally.
- **Durable state**: `<worktree>/.agent-team/progress.md` holds the ticket, `TASK`, worktree, branch,
  each PR, the e2e environment (`ENV=`), each `SIBLING=`, and each step's outcome. Re-read it after a
  compaction.
- **Unattended in an interactive session**: create an hourly recurring job on an
  off-minute (`CronCreate` when available; else a background `sleep 3600` restarted on each wake), prompting "Heartbeat for the solo run: name what is running and its last progress; if
  nothing is, or a stage made no progress for an hour, take the next step now." Delete it at the
  report.

## Ticket

Steps 1 and 2 run on every invocation; prior conversation is context, not instruction.

- **Named in the task** (an id or tracker URL): fetch it to confirm it exists and read its title and
  definition of done.
- **Otherwise, in a repo that tracks work in Linear** (its `Ticket URL` points at `linear.app`, or its
  `Issue template` names Linear; `outside-effects.md` § Linear mapping): create one with `/linear-workflow`,
  assigned to the user running the skill.
- **No tracker, or one that is not Linear**: the task text is the ticket; its id is a 3–6 word kebab
  slug of it.

## Worktree

Create a fresh worktree unless the task names one to keep working in, or the current linked worktree
already holds this task's work (commits past the default branch or uncommitted changes, all made for
this task in this conversation; reuse it, renaming its branch to § Branch before any commit). The
primary checkout, and a clean worktree at the default branch, always get a fresh one; a tree holding
unrelated work is left alone. Use the repo's worktree command when its instructions name one,
otherwise `git fetch origin && git worktree add -b <branch> <path> origin/<default branch>`.

Every other repo the run edits gets its own worktree on the same branch name, recorded as
`SIBLING=<repo> <path>`. Seed `.agent-team/progress.md` as soon as the worktree exists, with `TASK`:
the task verbatim, plus every scope change the user makes mid-run, verbatim and dated (a later entry
supersedes what it contradicts).

### Branch

`<handle>/<ticket-id>-<short-kebab-description>`: the GitHub login (`gh api user --jq .login`),
lowercase; the lowercase ticket id with its dash (omit it with no tracker); 3–6 words from the title.

## Plan

Draft `.agent-team/plan.md`:

- **Goal** and the definition of done.
- **Owner skill**: the repo skill that owns the task type and the branch files the run takes through
  it, or "none".
- **Changes**: each file or module and what changes there.
- **Layers** (`implement.md` § Layers), with units.
- **Verification**: the test tier per change, the e2e run when it applies, the `/prove-it` proof kind
  per definition-of-done item, and a footprint claim per hot path, with its input size.
- **Risks**: what could break outside the diff, and how the plan covers it.
- **Monitoring**: `big` or `small`, with the reason.

Done when every definition-of-done item maps to a change and a verification line, every hot path has
a footprint claim, and every seam has its own layer.

### Critique

Two critics attack the plan independently, in parallel. Round 1 writes
`.agent-team/critique/round-1/brief.md` (both critics read it) and runs `bash $S/critique.sh <worktree>
<round dir>` in the background. A later round writes one brief per critic still in, `brief-1.md` and
`brief-2.md`, and passes only their numbers (`critique.sh <worktree> <round dir> 2`). Round 1's brief:

```
You are an adversarial reviewer of an implementation plan in this repository. Read files and run
read-only commands; edit nothing. Read AGENTS.md, the ticket below, and .agent-team/plan.md, then the
code the plan touches. Attack the plan: missed definition-of-done items, a layer that fails the
reviewable / self-contained / deployable tests, the wrong module, a repo skill or skill branch it
skips, a verification tier too weak to catch the change breaking, a hot path with no footprint claim,
a test that earns no place or reshapes production code to be testable, callers or contracts it
ignores. Each objection names a concrete consequence and cites file:line. Style preferences and
hypothetical hardening are out of scope.

Reply in this format:
VERDICT: AGREE | OBJECT
1. <objection> — <consequence> — <evidence>
On a later round, also answer each rebuttal: WITHDRAWN or HELD with a reason.

Ticket: <id> <title>
<definition of done>
```

Answer every objection from both critics: **ACCEPT** (revise `plan.md`, quote the changed lines) or
**REBUT** (file:line, command output, ticket text). A critic's next brief is round 1's plus your
answers to that critic's own objections, never the other critic's; a critic that said `AGREE` with nothing contested sits out.
**Converged** when every available critic says `AGREE` on the current plan and holds no rebuttal you
contest. After 5 rounds, decide each open objection yourself and list it under `## Unresolved` with
both positions. A critic `unavailable` or `failed` twice drops out (logged); with none left, re-read
the plan once against the ticket as its own adversary. Append rounds and outcomes to `progress.md`.

## Goal check

A green, approved PR can still miss the task. Before reporting mergeable, write a brief with `TASK`,
the definition of done and `gh pr diff` (for a stack, `git diff origin/<default branch>...<top
branch>`), and run it on the `goal-check` key, a cold process with no plan or history. It marks every
requirement met (naming the file) or unmet, and lists every change that serves no requirement. It
passes when nothing is unmet and the list is empty: record `GOAL_CHECK=<head sha> pass` in
`progress.md`. Otherwise fix the gap and re-run on the new head, or, for a gap only the user can
accept, end at terminal state 3 with the list.

## Cleanup

After terminal state 1 or 2: remove the e2e environment `ENV=` names (unless the run executes inside
it), and, for merged or closed PRs only, the worktree and every `SIBLING=` worktree, with the repo's
worktree command or `git worktree remove`. A cleanup failure is logged and reported.

**Final report**: each PR's URL and state, the merge plan (`pr-delivery.md` § Merge plan), the monitor
PR (or why none), the evidence, `## Unresolved`, the decisions waiting on the user, and the log
summary.
