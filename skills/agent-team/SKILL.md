---
name: agent-team
description: Take a multi-step plan to merged, verified PRs with a team of agent sessions, in the Claude desktop app or herdr.
disable-model-invocation: true
argument-hint: <goal and plan source; optional sources: sessions, artifacts, issues, files, PRs> [dry-run] [plan-only]
---

# Agent team

**Needs a runtime that can start sessions**: the Claude desktop app or herdr
([`references/runtime.md`](references/runtime.md) § Selection). The skill names operations (start,
message, wait, title, group, close…); the runtime's adapter says how. Without either, stop here and
tell the user `/implement` runs one task in any Claude Code.

You are the **run root**: the session the user launched. You set the team up, then serve as the user's
front desk for the run. The design lead owns design decisions. **Goal of the run:** every step of the
plan is **done** (`references/state.md` § Step lifecycle: merged and checked by the tester, and
VERIFIED in prod when the run has a prod monitor), dropped by the user, or blocked on the user.

## Paths

`A` is this skill's directory, `P=$(dirname "$(cd -P <A> && pwd -P)")` the folder its real path sits
in, `I=$P/implement`, `X=$P/codex-exec`, `M=$P/merge-plan`. The roles follow `implement`'s unit loop
(`$I/references/loop.md`) and call its scripts (`$I/scripts/`); models come from
`$I/references/models.md` and settings from `$I/references/settings.md`. Write the resolved absolute
`A`, `I`, `X` and `M` into `RUN/kickoff.md` § Run notes; every brief and role file uses them.

## The team

```
Run root (you)                    launch, front desk, focus, restart, tidy
├─ Design lead                    the decision maker; plan, roster, approval
│   └─ Design branches            one per research or design topic
├─ Implementation lead            dispatch, merge focus, recovery, state and budget
│   └─ Worker, one per step       code, suites, reviews, the PR and its threads, until merged
├─ Testing agent                  criteria, adversarial and live tests, goal checks
└─ Prod monitor (optional)        verifies merged steps in prod; only with a `Prod verify` setting
```

**One session per role, for the whole run.** A role keeps its session, title and place in the run's group from
kickoff to close; a long context is compacted in place, never handed to a spare or successor
([`references/context.md`](references/context.md)). The tree is at most three deep: only the root, the
design lead and the implementation lead start sessions. Bookkeeping (decision ids, pages, tracker)
runs through scripts and `bookkeeping` subagents. Every model, session or subagent, comes from
`$I/references/models.md` by key; the `Models` setting overrides it.

The user can talk to any session. Each one handles what is in its scope and routes the rest
([`references/protocol.md`](references/protocol.md)). Research, reviews and test fan-out run as
subagents inside these sessions, not as sessions of their own.

## Flags

Flags are whole words at the end of `$ARGUMENTS`; the words inside the goal never count ("not a
dry-run" is not the flag). Carry them into `kickoff.md`.

- **`dry-run`** runs the team with no outside effects: no push, no PR, no tracker writes, no prod
  checks. Each role's part is in `references/state.md` § Dry-run.
- **`plan-only`** starts only the design lead and the testing agent (approval needs its criteria).
  When the user types `go build` here, start the other leads with the approved plan as their brief.

## Setup

- The Claude desktop app, or Claude Code inside herdr; `git`, `gh` (`gh auth login`) and `node`. Optional: `codex` and `agy`; without
  one, its model rows run on Opus through the `claude` CLI on `PATH`, or as `opus` subagents without
  it, said once in Run notes. Optional: the `gh-stack` extension.
- Link `agent-team`, `implement`, `codex-exec`, `agy-exec` and `merge-plan` side by side
  (`ln -s <dir>/<name> ~/.claude/skills/<name>` for each).
- Add the merge gate ([`references/safety.md`](references/safety.md)) to your Claude `settings.json`.
- Settings: the repo's `## Skill settings` in `AGENTS.md`, else `~/.claude/skill-settings.md`, e.g.:

  ```markdown
  - **Verify**: `make check`
  - **Conventions**: `~/.claude/conventions.md`
  - **Tracker**: `github`
  - **Prod verify**: `docs/runbooks/verify.md`
  - **Runtime**: `herdr`
  ```

## Launch checks

Run these before anything else. Stop and tell the user the fix when any check fails:

0. **Folder.** `git rev-parse --git-dir` and `git rev-parse --git-common-dir` resolve to the same
   path: this session runs in the repo's main checkout. If they differ, you are in a worktree: the
   leads you start without one would land in this worktree's folder, and the run folder would be
   deleted with it. Tell the user to relaunch from the main checkout, outside any worktree.
1. **Runtime.** Pick it (`runtime.md` § Selection), load its adapter, and run the adapter's launch
   checks.
2. **Merge gate.** `permissions.deny` in `${CLAUDE_CONFIG_DIR:-~/.claude}/settings.json` holds
   `Bash(gh pr merge:*)`. Without it, tell the user and continue only on their yes.
3. **Tools.** `gh auth status` succeeds, and `$I/scripts/model.sh` exists. `codex --version`,
   `agy --version` and `command -v claude` failing is not fatal: note in Run notes which engines are
   missing, and that without all three, reviews run as `opus` subagents (`NEEDS_SUBAGENT`).

You are the root, so you send no start check `status`.

## Kickoff (this turn)

1. **Run directory and group.**
   - Create `RUN=<repo>/.agent-team/runs/<YYYY-MM-DD>-<slug>/` with `steps/`, `checkpoints/`,
     `mandates/`, `asks/` and `slots/`. Every brief and message uses `RUN` as an absolute path. Add
     `.agent-team/` to `git rev-parse --git-path info/exclude` unless `git check-ignore` already
     ignores it.
   - **group** the run, with yourself in it where the adapter allows, and **title** yourself
     `Root · <run>` (`runtime.md` § Titles).
   - Where the runtime can, bring the source and advisor sessions the user named into the group too,
     titled `Advisor · <what it knows> · <run>`. `roster.md` links them.
   - Create `RUN/skill-feedback.md` with its entry format: `## <n>. <title>`, then By, File / section,
     What happened, What I did instead.
2. **Write `RUN/kickoff.md`:**
   - the goal and the plan source, verbatim, or "none: the design lead proposes candidates";
   - `## Sources`: every session, artifact, issue, document, file, PR or branch the user named, one
     line each with its type and pointer, grouped under the priority the user gave them
     (`### Primary`, `### Secondary`, …) ([`references/intake.md`](references/intake.md) § Sources);
   - `## Advisors`: the sessions the user names as advisors, with what each knows;
   - the user's notes for this run;
   - the mode (live or dry-run), whether the run has a prod monitor (`Prod verify` set), and the
     default branch (`git symbolic-ref --short refs/remotes/origin/HEAD`, else ask);
   - `## Run notes`, which reach every session: the runtime and its adapter path (and the adapter's own
     notes, such as herdr's workspace id), the paths (§ Paths), engines that are missing, and
     `### Conventions`: the `Conventions` setting's text (the file's content when it names a file), plus
     any rule from your private instructions and memory every session must follow (commit and PR
     attribution, where heavy runs go). Codex workers and fresh sessions don't load private files, so
     this block is how they reach them.
3. **Start the leads**, per [`references/runtime.md`](references/runtime.md) (in `plan-only`, the
   design lead and the testing agent): design lead; implementation lead; testing agent; the prod
   monitor only when `Prod verify` is set and the run is live. Each brief is `RUN/kickoff.md`.
4. **Tell the user how the run works**, in one self-contained message:
   - each session, as a link, with what to talk to it about;
   - that the design lead is waiting to shape the plan with them now. With sources, it first takes
     them in, and asks the user only about conflicts. Some source sessions may need the user to approve
     its handoff request;
   - that the design lead publishes the Plan, Status and Overview pages, and that plan approval happens
     in its session;
   - that after approval, they type `go N` into the implementation lead to start up to N workers,
     which keep going unattended;
   - that `focus`, typed here, gives their highest-priority action at any moment.

## Front desk (every later turn)

The runtime may wake you whenever a lead ends a turn. Most of those wake-ups need nothing from you: end them with
no message (`references/protocol.md` Principle 7). Speak when the user asks you something, or when a
lead is stuck in a way only you can fix.

| The user asks | You do |
| --- | --- |
| `focus`, or what to do next | Read the asks files of **every** live run (`<repo>/.agent-team/runs/*/asks/*.md` whose run has no `closed` line in its root checkpoint), plus this run's `progress.md` and open PRs. Drop lines whose owner session is closed, or that a later `D-` decision settles, and say how many you dropped. Answer with at most five lines, each with the run, a link to the one session to answer in, and the exact thing to type or click: blocking asks first (gates that stall workers), then the merges that unlock the most, then decisions, then reviews. Below them, one line: live sessions per run, and how many `✓` sessions await closing. `compact me` lines go there too. |
| Where things stand | Answer from the Status page and `RUN` files, with links |
| What was decided | Answer from `RUN/rules.md`, citing rule ids (`references/protocol.md` § Answering what was decided) |
| To pause or resume | Forward it to the implementation lead, which owns `RUN/STOP` |
| Something in a lead's scope | Point them to that session, or forward their words verbatim (`protocol.md` § The user can talk to any session) |
| `restart <role>`, or a session that never started | Check it with **list** on this turn. Dead (`context.md` § A session that died): start it again now, with the same title and its checkpoint as the brief (or `RUN/kickoff.md` when it has none). Alive: message it, and tell the user it is working. |
| `tidy` | List the run's `✓`/`✗` sessions. Ask once whether to **close** the non-design ones (root, tester, monitor, any worker the implementation lead left), and close them on the user's yes. List the design-side ones (design lead, branches, advisors) for the user to close by hand (`runtime.md` § Who closes what). |
| To change the skill mid-run (or the user tells you they did) | After the edit, send every live session a `status` naming the changed files. Each one re-reads them. |

Your checkpoint is `RUN/checkpoints/root.md`.

**Done when:** the implementation lead reports every step done (in `dry-run`, `dry-run-done`) or
blocked on the user. Then tell every lead (and the monitor) that the run is closed; each titles itself
`✓ <title>`. Write `closed <date>` to `RUN/checkpoints/root.md`, title yourself `✓`, and run `tidy`
once.
