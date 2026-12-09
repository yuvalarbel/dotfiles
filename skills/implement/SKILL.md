---
name: implement
description: Take one task or ticket to review-ready PRs in this session, with GPT and Gemini writers and reviewers.
disable-model-invocation: true
argument-hint: <task | ticket id or URL> [notes]
---

# Implement

`/implement <task | ticket> [notes]` runs one task with no team: this session plans, decides and
ships; [`references/loop.md`](references/loop.md) writes and checks. **Goal: every PR
ready for human review.** Models come from [`references/models.md`](references/models.md); commands
from the settings ([`references/settings.md`](references/settings.md)). `I` is this skill's directory
(`cd -P <this skill> && pwd -P`), `S=$I/scripts`. Read `<repo>/CLAUDE.local.md` if it exists. Works in
any Claude Code.

## Setup

- Install `git`, `gh` (`gh auth login`) and `node`. Optional: `codex` (GPT) and `agy` (Gemini); their
  rows then run on Opus through the `claude` CLI on `PATH`, or, without it, as `opus` subagents.
- Link `implement`, `codex-exec`, `agy-exec` and `merge-plan` side by side
  (`ln -s <dir>/<name> ~/.claude/skills/<name>`); scripts find siblings by real path.
- Settings: the repo's `## Skill settings`, else `~/.claude/skill-settings.md` (`references/settings.md`):

  ```markdown
  - **Verify**: `npm test`
  - **Test related**: `npx vitest related --run {files}`
  - **Conventions**: `~/.claude/conventions.md`
  ```

## Terminal states

The run ends in exactly one of three ways; anything else means continue.

1. Every PR is mergeable: `loop.md` § Babysit is done, no review thread is unresolved,
   `gh pr view --json mergeStateStatus` is `CLEAN`, or `BLOCKED` only on a required human review,
   and the goal check passes on the current head. Report the URLs and that evidence. Never merge.
2. A PR `CLOSED` unmerged: report the reason.
3. A blocker only the user can clear (a decision the run cannot make, a missing environment or
   setting): say what you need, and stop.

A turn ends only at a terminal state or while a background job that reports back is running. A user
message mid-run is answered and folded into the run; a request to stop ends it. After every step and
fix, re-check the terminal states.

## Steps

A step starts once every step in its **After** cell is done; steps whose inputs are met run
concurrently.

| Step | After | What |
| --- | --- | --- |
| 1. Ticket | | § Ticket |
| 2. Worktree | 1 | § Worktree; start the end-to-end environment in the background when step 6 needs one |
| 3. Plan | 2 | § Plan, then § Critique |
| 4. Units | 3 | `loop.md` § Layers and § Unit loop. When a repo skill owns the task type (match its `description`), its edits go through the unit loop too. Done when the ticket's definition of done holds and the test tier that exercises the change passes: a change touching a real dependency (DB, external call) needs its integration tier |
| 5. Layer review | 4 | `loop.md` § Layer review, once per layer; then re-run step 4's test tier |
| 6. E2e | 4, environment ready | When the repo gives the change an end-to-end run (a skill, a script, a staging deploy), run it. Record durations and peak memory in `progress.md` for step 7's footprint claims |
| 7. Prove | 4 | `loop.md` § Prove. A claim on the end-to-end run waits for step 6. Done at `PROVEN`, or with its `## Unproven` list written |
| 8. Monitoring | 5 | When `plan.md` calls the change big, or the diff adds a service, queue, worker, scheduled job or asynchronous path: add its monitors where the repo keeps them (a sibling repo gets its own worktree and PR); with no such place, list the signals to watch in the PR description |
| 9. PRs | 5, and 8 when it applies | Once per layer, bottom first: `/create-pr` when installed, else `gh pr create --draft`, titled with the ticket id (none with no tracker), its body in the `PR template` format or Summary / Why / Testing. Include `## Unresolved`, the monitor PR's link, and step 7's evidence (or add it with `gh pr edit` when it finishes) |
| 10. Babysit | 9 | `loop.md` § Babysit: its draft exit, then `gh pr ready` once step 7 (and 6 and 8 when they apply) is done, then its ready exit and the goal check |
| 11. Cleanup | 10 | § Cleanup |

With more than one layer, [`references/stacking.md`](references/stacking.md) changes steps 4–10.

## Rules

- **Sub-skills run unattended**, passed the ticket and the worktree; only their own gates stop the run.
- **Never wait idle.** Start anything slow as soon as its inputs are known (the environment, the
  critics, CI); meanwhile do the next step that doesn't need it. Two jobs that write to the same
  checkout or environment never run at once. A fix that lands while steps 6–9 run invalidates only
  the claims and checks it touches.
- **Heavy runs** (suites, builds, e2e) go where the `Heavy runs` setting says; without one, locally.
- **Durable state**: `<worktree>/.agent-team/progress.md` holds the ticket, `TASK`, worktree, branch,
  each PR, the e2e environment (`ENV=`), each `SIBLING=`, and each step's outcome. Re-read it after a
  compaction.
- **Unattended**: an hourly recurring job on an off-minute (`CronCreate` when available; else a
  background `sleep 3600` restarted on each wake), prompting "Heartbeat for the implement run: name what is running and its last progress; if nothing
  is, or a stage made no progress for an hour, take the next step now." Delete it at the report.

## Ticket

Steps 1 and 2 run on every invocation; prior conversation is context, not instruction.

- **Named in the task** (an id or URL): fetch it (`gh issue view`, or the tracker's tool) and read its
  title and definition of done.
- **Otherwise, by the `Tracker` setting**: `github`: `gh issue create --assignee @me` with a
  one-sentence body; `linear`: create it with the installed Linear skill or tool, assigned to the user;
  `none` (default): the task text is the ticket, its id a 3–6 word kebab slug of it.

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
lowercase; the lowercase ticket id (omit it with no tracker); 3–6 words from the title.

## Plan

Draft `.agent-team/plan.md`:

- **Goal** and the definition of done.
- **Owner skill**: the repo skill that owns the task type, or "none".
- **Changes**: each file or module and what changes there.
- **Layers** (`loop.md` § Layers), with units.
- **Verification**: the test tier per change, the e2e run when it applies, the proof per
  definition-of-done item, and a footprint claim per hot path, with its input size.
- **Risks**: what could break outside the diff, and how the plan covers it.
- **Monitoring**: `big` or `small`, with the reason.

Done when every definition-of-done item maps to a change and a verification line, and every hot path
has a footprint claim.

### Critique

Two critics attack the plan independently, in parallel. Round 1 writes
`.agent-team/critique/round-1/brief.md` (both read it) and runs
`bash $S/critique.sh <worktree> <round dir>` in the background. A later round writes one brief per
critic still in, `brief-1.md` and `brief-2.md`, and passes only their numbers
(`critique.sh <worktree> <round dir> 2`). Round 1's brief:

```
You are an adversarial reviewer of an implementation plan in this repository. Read files and run
read-only commands; edit nothing. Read AGENTS.md, the ticket below, and .agent-team/plan.md, then the
code the plan touches. Attack the plan: missed definition-of-done items, a layer that fails the
reviewable / self-contained / deployable tests, the wrong module, a repo skill it skips, a
verification tier too weak to catch the change breaking, a hot path with no footprint claim, a test
that earns no place or reshapes production code to be testable, callers or contracts it ignores. Each
objection names a concrete consequence and cites file:line. Style preferences and hypothetical
hardening are out of scope.

Reply in this format:
VERDICT: AGREE | OBJECT
1. <objection> — <consequence> — <evidence>
On a later round, also answer each rebuttal: WITHDRAWN or HELD with a reason.

Ticket: <id> <title>
<definition of done>
<the Conventions setting, when set>
```

Answer every objection: **ACCEPT** (revise `plan.md`, quote the changed lines) or **REBUT**
(file:line, command output, ticket text). A critic's next brief is round 1's plus your answers to its
own objections, never the other critic's; a critic that said `AGREE` with nothing contested sits out.
**Converged** when every available critic says `AGREE` and holds no rebuttal you contest. After 5
rounds, decide each open objection yourself and list it under `## Unresolved` with both positions. A
critic `unavailable` or `failed` twice drops out (logged); with none left, re-read the plan once
against the ticket as its own adversary. Append rounds and outcomes to `progress.md`.

## Goal check

A green, approved PR can still miss the task. Before reporting mergeable, write a brief with `TASK`,
the definition of done and `gh pr diff` (for a stack, `git diff origin/<default branch>...<top
branch>`), and run it on the `goal-check` key, a cold process with no plan or history. It marks every
requirement met (naming the file) or unmet, and lists every change that serves no requirement. It
passes when nothing is unmet and the list is empty: record `GOAL_CHECK=<head sha> pass` in
`progress.md`. Otherwise fix the gap and re-run on the new head, or, for a gap only the user can
accept, end at terminal state 3 with the list.

## Cleanup

After terminal state 1 or 2: remove the environment `ENV=` names (unless the run executes inside it),
and, for merged or closed PRs only, the worktree and every `SIBLING=` worktree (the repo's worktree
command or `git worktree remove`). A cleanup failure is logged and reported.

**Final report**: each PR's URL and state, the merge plan (`loop.md` § Merge plan), the monitor PR
(or why none), the evidence, `## Unresolved`, skipped checks and engines, the decisions waiting on the
user, and the log summary.
