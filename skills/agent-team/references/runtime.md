# Runtime: verbs, starting sessions, worktrees

Only the root loads § Selection. Every role loads § Verbs, § Titles, and **only its runtime's
adapter**: the runtime is in `RUN/kickoff.md` § Run notes. Roles that start sessions (root, design
lead, implementation lead) also load the remaining sections. No other role starts sessions: a branch that needs an experiment asks
the design lead, which routes it to the implementation lead; a worker that needs help asks the
implementation lead.

## Selection

The root picks the runtime once, at launch, during [setup](setup.md), and writes it to Run notes:

1. the setup's `Runtime` wins, then the `Runtime` setting (`claude-desktop` | `herdr` | `t3-code`);
2. else T3 Code MCP tools are available (`orchestrator_capabilities`, `t3_thread_launch`, or `delegate_task`) → `t3-code`;
3. else Claude desktop session tools are available (`mcp__ccd_session__start_session`; check ToolSearch if deferred) → `claude-desktop`;
4. else `HERDR_ENV=1` in the environment → `herdr`;
5. else stop: agent-team needs one of them. Tell the user `/agent-team solo` runs one task in any Claude Code.

| Runtime | Adapter |
| --- | --- |
| `claude-desktop` | [`runtimes/claude-desktop.md`](runtimes/claude-desktop.md) |
| `herdr` | [`runtimes/herdr.md`](runtimes/herdr.md) |
| `t3-code` | [`runtimes/t3-code.md`](runtimes/t3-code.md) |

## Verbs

The skill names these operations, never a tool; the adapter's section of the same name says how.

| Verb | Meaning |
| --- | --- |
| **start** | Start a role session: title, model and effort, worktree or none, kickoff prompt; returns its id |
| **message** | Send a role a message; the sender never blocks on it |
| **wait** | End the turn with a wake set: a message, an event, or a background command's exit |
| **self** | This session's id |
| **link** | How to name a session to the user so they can open it |
| **title** | Set a session's title |
| **group** | Keep the run's sessions together where the user looks |
| **list** | The run's sessions and their state: working, idle, or dead |
| **read** | Read another session's recent transcript (a source that doesn't answer a handoff request) |
| **close** | End a role session for good (its process, and its worktree when it owns one) |
| **notify** | Get the user's attention outside the session |
| **usage** | This session's context size, plus every plan usage window and extra-usage credits (where reported) |
| **bind PR** | Show a PR's status in the session (optional) |
| **heartbeat** | A recurring wake while the run is unattended (optional) |

A verb the adapter marks unavailable is skipped, and its fallback (in the adapter) applies.

## When you can start a session

The adapter says on which turns **start** works. Work that must start later without the user is
started early and **held** on a background wait (held workers). Start each session on its role's row
in `RUN/setup.md` ([`models.md`](models.md) § Override); on the desktop app the setup already caps
each row to its starter's model and effort (`setup.md` § Validate).

**At most 5 of the sessions you started may be working at once.** Start sessions one after another,
the most urgent first. A start refused for the cap is retried on your next turn that may start
sessions; until then, its line in your asks file says so.

## Who starts whom

| Role | Started by, on | Fallback (a turn that may not start) | Model key | Worktree |
| --- | --- | --- | --- | --- |
| Design lead, implementation lead, testing agent, prod monitor (not in dry-run) | Root, kickoff; a restart on the user's `restart <role>` (`context.md`) | An asks line in the root's file | `design-lead`, `impl-lead`, `tester`, `monitor` | Testing agent: its own; the others: none (the main checkout) |
| Design branch | Design lead, on a user turn | The adapter's proposal, or an asks line | `design-branch` | None |
| Worker, live or held (each for a named step) | Implementation lead, on the user's `go N` / `next N` | A held worker's slot (`roles/impl-lead.md` § Dispatch); without one, ask the user for `next` | `worker` | Its own, cut from the step's base (the run base branch, or `dispatch.md`'s step base), on branch `<issue-id>-<slug>` |

Each session gets its own worktree, or none.

**Machine.** Workers and the tester run on the root's machine. Only when the run's `Placement` sends a
role off `local`, or the repo sets `Capacity`, read [`placement.md`](placement.md): the sections its
header names for your role.

**The run base branch** is `agent-team/<slug>-base`, created and pushed by the design lead at the
plan's base commit. Every worker cuts its worktree from it, so every step starts from the same base.

## Titles

A title names the role, never how the session was born. `<run>` is the run slug without its date
(`login-rework` for `2026-11-25-login-rework`).

| Role | Title |
| --- | --- |
| Root | `Root · <run>` |
| Design lead, implementation lead, tester, monitor | `Design lead · <run>`, `Impl lead · <run>`, `Tester · <run>`, `Monitor · <run>` |
| Design branch | `Branch: <topic> · <run>` |
| Advisor or source session the user named | `Advisor · <what it knows> · <run>` |
| Worker | `<step id> · <what it ships> · <run>` (a held worker carries its step's title from the start) |

- No `spare`, `successor`, `replacement`, `held` or version suffix, ever.
- A session whose job changes retitles itself (**title**) in the same turn.
- A finished worker or branch prefixes `✓ ` as its last step, after its work is pushed and its
  checkpoint is final. A dead or abandoned session gets `✗ `, set by whoever records it.
- An adapter whose titles are short names (herdr) gives each role a fixed short name as well.

## The start

**start** with a title from § Titles, the model and effort of the role's key, the worktree from § Who
starts whom, a background of the run goal, where this role fits, and the run notes (`RUN/kickoff.md` §
Run notes), and a kickoff prompt of exactly (a held worker's adds `Slot: <slot>.`):

```
Read <repo>/.agents/skills/agent-team/references/roles/<role>.md, then <brief path>, then <repo>/CLAUDE.local.md if it exists (the user's private conventions; a worktree has no copy; they win over this skill's defaults). RUN=<RUN>. Your starter is <starter id>.
```

For workers, generate this prompt with `bash <skill>/scripts/worker-prompt.sh <RUN> <brief path> <starter id> [slot]`
(it also appends the tester id from `RUN/roster.md`) instead of writing it from memory.
A role started on a remote workspace gets a prefixed prompt (`placement.md` § Placing a role, step 6).

Right after the start, **group** it with the run and record its id (§ Who records what).

## Start check

Every started session sends its starter a `status` with its id on its first turn (`protocol.md` §
Start check).

- **No status within 10 minutes:** check with **list**. If it ran, message it instead of starting another.
  If a runtime gate blocked startup (e.g. Claude Desktop's repo trust prompt), clearing the gate reruns it
  in place — do not replace it (`context.md` § A session that died or is stuck). Otherwise record
  `failed`: restart on a turn that may start sessions, or take § Who starts whom's fallback and tell the
  user why.

## Who records what

| Starter | Records in (id + verbatim **link** where the runtime gives one) |
| --- | --- |
| Root | Sends leads' ids/links to the design lead (`roster.md`) |
| Design lead | `roster.md`, for itself and its branches |
| Implementation lead | `dispatch.md`: worker id/link, slot, branch, worktree, base SHA (`git merge-base HEAD <run base branch>`, from first status) |

## Ending a session

- **close** ends the session's process and removes the worktree it owns, so uncommitted work is lost.
  Committed work survives on the branch. Interrupting a turn is not closing: the session lives on.
- Never put a "close me" line in an asks file. `✓`/`✗` titles mark what can go.
- Close only sessions this run started.

### Who closes what

- **Implementation side: implementation lead, without asking** (standing approval). Close a worker you
  started when:
  - it is `✓` and VERIFIED, or needs no prod check (evidence-only, `dry-run-done`); or
  - it is `✗` and its replacement acquired the branch, or the step was dropped.

  Remote workers (`✓` or `✗`) close only via `placement.md` § The RUN mirror, Fence and close.

  First verify with **list** that it has no active turn or background work, `git status --short` shows
  only hook-rewritten files (e.g. `mise.lock`), and `git status -sb` shows nothing unpushed (else message
  it or leave for `tidy`). Never close a `✓` worker with an open PR or FAILED/INCONCLUSIVE verdict (a `✗`
  worker's PR belongs to its replacement).
- **Design side: only the user, by hand.** No session closes the design lead, a design branch or
  an advisor. Not even `tidy` touches them; it only lists them.
- **Root, implementation lead, tester and monitor,** and any worker the implementation lead left: the
  root closes them on the user's yes in `tidy` at run close (`SKILL.md` § Done when).
