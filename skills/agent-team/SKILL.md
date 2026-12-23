---
name: agent-team
description: Take a multi-step plan to verified-in-prod with a team of agent sessions, or one ticket solo to review-ready PRs.
disable-model-invocation: true
argument-hint: "<goal and plan source; optional sources: sessions, artifacts, Linear, Notion, files, PRs> [dry-run] [plan-only] [setup] | solo <ticket | task> [setup]"
---

# Agent team

**`solo`**: when `$ARGUMENTS` starts with the word `solo`, start no team: run
[`references/solo.md`](references/solo.md) on the rest, in this session, and skip everything below.

Otherwise the team needs a session runtime — Claude desktop app, herdr, or T3 Code
([`references/runtime.md`](references/runtime.md) § Selection); the skill names operations (start,
message, wait, title, group, close…) and the adapter says how. Without one, tell the user
`/agent-team solo` runs one task in any Claude Code, and stop.

You are the **run root**: the session the user launched (optional on `t3-code`, where leads can run
directly in one sidebar group: `runtimes/t3-code.md` § Optional root). You set the team up, then act as
front desk. The design lead owns design decisions. **Goal:** every step is VERIFIED in prod, or blocked
on the user.

## The team

```
Run root (you)                    launch, front desk, focus, restart, tidy
├─ Design lead                    the decision maker; plan, roster, approval
│   └─ Design branches            one per research or design topic
├─ Implementation lead            dispatch, merge focus, recovery, state and budget
│   └─ Worker, one per step       code, suites, reviews, the PR and its threads, until merged
├─ Testing agent                  criteria, adversarial and live tests, goal checks
└─ Prod monitor                   verifies merged steps in prod
```

**One session per role, for the whole run.** A role keeps its session, title and place in the run's group from
kickoff to close; a long context is compacted in place, never handed to a spare or successor
([`references/context.md`](references/context.md)). The tree is at most three deep: only the root, the
design lead and the implementation lead start sessions. Bookkeeping (decision ids, pages, Linear)
runs through `scripts/` and `bookkeeping` subagents. Every model, session or subagent,
comes from [`references/models.md`](references/models.md) by key; the run's `RUN/setup.md` sets each
key's model and effort ([`references/setup.md`](references/setup.md)).

The user can talk to any session. Each one handles what is in its scope and routes the rest
([`references/protocol.md`](references/protocol.md)). Research, reviews and test fan-out run as
subagents inside these sessions, not as sessions of their own.

## Flags

Flags are whole words at the end of `$ARGUMENTS`; the words inside the goal never count ("not a
dry-run" is not the flag). Carry them into `kickoff.md`.

- **`dry-run`** runs the team with no outside effects: no push, no PR, no Linear writes, no prod
  checks. Each role's part is in `references/outside-effects.md` § Dry-run.
- **`setup`** asks the setup questions even when a saved setup exists (`references/setup.md`).
- **`plan-only`** starts only the design lead and the testing agent (approval needs its criteria).
  When the user types `go build` here, start the other leads with the approved plan as their brief,
  and send the design lead their ids.

## Prerequisites

- **A session runtime**: Claude desktop app (Code tab), Claude Code in herdr, or T3 Code, picked at setup.
- **Shared skills roles call**, under `.agents/skills/`: `/codex-exec`, `/agy-exec`, `/improve-changes`,
  `/prove-it`, `/create-pr`, `/babysit-pr`, `/deslop`, `/merge-plan`, `/linear-workflow`,
  `/create-artifact`. Optional (each with a fallback): `/gh-stack`, a tracker, a `/prove-it` env.
  Repo-specific skills join where named (e2e, workflow triggers, prod reads/verify); otherwise roles use
  their generic path.
- **Repo settings**: `## Skill settings` in the repo's `AGENTS.md`, each key in
  [`references/repo-settings.md`](references/repo-settings.md).
- **Your conventions**, copied at kickoff into Run notes § Conventions: the rules from your
  `CLAUDE.local.md` and memory every session must follow (commit and PR attribution, where heavy runs
  go, the scratch folder). Codex workers and fresh sessions don't load your private files.

## Launch checks

Run these before anything else. Stop and tell the user the fix when any check fails:

0. **Folder.** `git rev-parse --git-dir` and `git rev-parse --git-common-dir` resolve to the same
   path, which means this session runs in the repo's main checkout. If they differ, you are in a
   worktree, whose removal would take the leads' folder and the run folder with it: tell the user to
   relaunch from the main checkout.
1. **Merge gate.** For Claude sessions, `permissions.deny` in `${CLAUDE_CONFIG_DIR:-~/.claude}/settings.json`
   holds `Bash(gh pr merge:*)` ([`references/safety.md`](references/safety.md)); without it, tell the
   user and continue only on their yes. Non-Claude sessions on `t3-code` skip this file check
   (`runtimes/t3-code.md` § Launch checks).
2. **Tools and verify.** `gh auth status` succeeds. Missing optional engines (`codex`, `agy`, `claude`
   failing `--version`) fall back (`references/models.md` § Engines), noted in Run notes; without all
   three, reviews run as `opus` subagents (`NEEDS_SUBAGENT`). When the repo sets `Verify`
   (`references/repo-settings.md`), run it once on `HEAD` and record the verified SHA in Run notes: on
   failure, stop and tell the user, or note it in Run notes and continue only on their yes.
3. **Setup and runtime.** Follow [`references/setup.md`](references/setup.md): resolve runtime, models,
   writer and placement (asking only when needed), and run the adapter's launch checks.

You are the root, so you send no start check `status`.

## Kickoff (this turn, or the custom setup reply's turn)

1. **Run directory and group.**
   - Create `RUN=<repo>/docs/plans/<YYYY-MM-DD>-<slug>/` with `steps/`, `checkpoints/`,
     `mandates/`, `asks/` and `slots/`. Every brief and message uses `RUN` as an absolute path. When git does not ignore it
     (`git check-ignore`), add `docs/plans/` to `git rev-parse --git-path info/exclude`.
   - **group** the run, with yourself in it where the adapter allows, and **title** yourself
     `Root · <run>` (`runtime.md` § Titles).
   - Where the runtime can, bring the source and advisor sessions the user named into the group too,
     titled `Advisor · <what it knows> · <run>`. `roster.md` links them.
   - Write the setup to `RUN/setup.md` (`references/setup.md` § The file).
   - Create `RUN/skill-feedback.md` with its header: `## <n>. <title>`, By, File / section, What
     happened, What I did instead.
2. **Write `RUN/kickoff.md`:**
   - goal and plan source, verbatim (or "none: the design lead proposes candidates");
   - `## Sources`: each named session, artifact, Linear, Notion, file, PR or branch, one line with type
     and pointer, grouped by priority (`### Primary`, `### Secondary`, …;
     [`references/intake.md`](references/intake.md) § Sources);
   - `## Advisors`: named advisor sessions and what each knows;
   - user notes and mode (live or dry-run);
   - `## Run notes` (reached by every session): setup line, adapter path and adapter notes (e.g. herdr
     workspace id), and `### Conventions` (§ Prerequisites).
3. **Start the leads**, per [`references/runtime.md`](references/runtime.md) (`plan-only`: design lead
   and testing agent only; on `claude-desktop` with a local tester, start the tester first): design lead,
   implementation lead, testing agent, and prod monitor (skip in `dry-run`). Each brief is `RUN/kickoff.md`.
4. **Tell the user how the run works**, in one self-contained message:
   - each session, as a link, with what to talk to it about;
   - that the design lead is waiting to shape the plan with them now. With sources, it first takes
     them in, and asks the user only about conflicts. Some source sessions may need the user to approve
     its handoff request;
   - that the design lead publishes three shareable pages (Plan, Status, Overview), and that plan
     approval happens in its session;
   - that after approval, they type `go N` into the implementation lead to start up to N workers,
     which keep going unattended;
   - that `focus`, typed here, gives their highest-priority action at any moment.

## Front desk (every later turn)

The runtime may wake you whenever a lead ends a turn. Most of those wake-ups need nothing from you: end them with no
message (`references/protocol.md` Principle 7). Speak when the user asks you something, or when a lead
is stuck in a way only you can fix.

| The user asks | You do |
| --- | --- |
| `focus`, or what to do next | Read the asks files of **every** live run (`<repo>/docs/plans/*/asks/*.md` whose run has no `closed` line in its root checkpoint), plus this run's `progress.md` and open PRs. Drop lines whose owner session is closed, or that a later `D-` decision settles, and say how many you dropped. Answer with at most five lines, each with the run, a link to the one session to act in, and the exact thing to type or click: blocking asks first (gates that stall workers), then the merges that unlock the most, then decisions, then reviews. Below them, one line: live sessions per run, and how many `✓` sessions await closing. `compact me` lines go there too. |
| Where things stand | Answer from `RUN/board.md` and other `RUN` files, with links |
| What was decided | Answer from `RUN/rules.md`, citing rule ids (`references/protocol.md` § Answering what was decided) |
| To pause or resume | Forward it to the implementation lead, which owns `RUN/STOP` |
| Something in a lead's scope | Point them to that session, or forward their words verbatim (`protocol.md` § The user can talk to any session) |
| `restart <role>`, or a session that never started | Check it with **list** on this turn, then do what `context.md` § A session that died or is stuck says for what you find: dead, never started, alive, or lost its way. |
| `tidy` | List `✓`/`✗` sessions (tester only after `done`) and any leftover local worktrees of archived run sessions (`git worktree list`). Ask once to close non-design ones (root, impl lead, tester, monitor, leftover workers/worktrees), closing yourself last (§ Done when); list design-side ones for the user (`runtime.md` § Who closes what). |
| To change the skill mid-run (or the user tells you they did) | After the edit, send every live session a `status` naming the changed files. Each one re-reads them. |

Your checkpoint is `RUN/checkpoints/root.md`.

## Done when

The implementation lead reports every step VERIFIED (in `dry-run`, `dry-run-done`),
accepted as is, handed to the user, dropped, or blocked on the user, and you have closed the run:

1. Write `closing <date>` to `RUN/checkpoints/root.md`, and send the monitor, the testing agent and
   every lead a run-closed `status`.
2. Wait for `done` from the testing agent, the implementation lead and, outside `dry-run`, the
   monitor: a `status`, or the last line of its checkpoint (the implementation lead's is
   `RUN/progress.md`), which you read on every wake while `closing`. The implementation lead's may
   carry `retained <ws>: <worker>` entries. A `blocked` waits as a `blocking` line in `RUN/asks/root.md`.
3. `tidy`, listing each retained worker whatever its title. On its yes, close each remote role (a
   retained worker, the tester) by `placement.md` § The RUN mirror, Fence and close, then delete each
   workspace in `RUN/workspaces/` (its § Deleting a workspace).
4. Once `node <repo>/.agents/skills/agent-team/scripts/render.mjs <RUN>` succeeds, write `closed <date>`,
   title yourself `✓`, and on `tidy`'s yes **close** yourself as your adapter says.
