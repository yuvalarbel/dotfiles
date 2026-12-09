# Runtime: verbs, starting sessions, worktrees

Every role loads § Selection and § Verbs, then **only its runtime's adapter**: the runtime is in
`RUN/kickoff.md` § Run notes. The rest of this file is loaded by the roles that start sessions: root,
design lead, implementation lead. No other role starts sessions: a branch that needs an experiment asks
the design lead, which routes it to the implementation lead; a worker that needs help asks the
implementation lead.

## Selection

The root picks the runtime once, at launch, and writes it to Run notes:

1. the `Runtime` setting (`claude-desktop` | `herdr`) wins;
2. else the Claude desktop app's session tools are available (`mcp__ccd_session__start_session`; it
   may be deferred: look it up with ToolSearch) → `claude-desktop`;
3. else `HERDR_ENV=1` in the environment → `herdr`;
4. else stop: agent-team needs one of them. Tell the user `/implement` runs one task in any Claude Code.

| Runtime | Adapter |
| --- | --- |
| `claude-desktop` | [`runtimes/claude-desktop.md`](runtimes/claude-desktop.md) |
| `herdr` | [`runtimes/herdr.md`](runtimes/herdr.md) |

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
| **usage** | This session's context size, and the plan's usage window (where the runtime reports them) |
| **bind PR** | Show a PR's status in the session (optional) |
| **heartbeat** | A recurring wake while the run is unattended (optional) |

A verb the adapter marks unavailable is skipped, and its fallback (in the adapter) applies.

## When you can start a session

The adapter says on which turns **start** works. Work that must start later without the user is
started early and **held** on a background wait (held workers). The model is yours or a cheaper one,
and the effort is yours or lower; both come from `$I/references/models.md`.

**At most 5 of the sessions you started may be working at once.** Start sessions one after another,
the most urgent first. A start refused for the cap is retried on your next turn that may start
sessions; until then, its line in your asks file says so.

## Who starts whom

| Role | Started by, on | Fallback (a turn that may not start) | Model key | Worktree |
| --- | --- | --- | --- | --- |
| Design lead, implementation lead, testing agent, prod monitor (only with `Prod verify`, not in dry-run) | Root, kickoff; a restart on the user's `restart <role>` (`context.md`) | An asks line in the root's file | `design-lead`, `impl-lead`, `tester`, `monitor` | Testing agent: its own; the others: none (the main checkout) |
| Design branch | Design lead, on a user turn | The adapter's proposal, or an asks line | `design-branch` | None |
| Worker, live or held (each for a named step) | Implementation lead, on the user's `go N` / `next N` | A held worker's slot (`roles/impl-lead.md` § Dispatch); without one, ask the user for `next` | `worker` | Its own, cut from the step's base (the run base branch, or `dispatch.md`'s step base), on branch `<issue-id>-<slug>` |

Each session gets its own worktree, or none.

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
Read <A>/references/roles/<role>.md, then <brief path>, then <repo>/CLAUDE.local.md if it exists (the user's private conventions; a worktree has no copy; they win over this skill's defaults). RUN=<RUN>. Your starter is <starter id>.
```

Right after the start, **group** it with the run and record its id (§ Who records what).

## Start check

Every started session sends its starter a `status` with its id on its first turn (`protocol.md` §
Start check).

- **No status within 10 minutes:** the starter checks it with **list**. If it ran (it worked, or is
  working), message it, and don't start another. If it never ran, record `failed`. Then:
  - on a turn that may start sessions, start it again;
  - otherwise take the fallback in § Who starts whom, and tell the user why.

## Who records what

| Starter | Records in |
| --- | --- |
| Root | Sends the leads' ids to the design lead (`roster.md`) |
| Design lead | `roster.md`, for itself and its branches |
| Implementation lead | `dispatch.md`: worker id, slot, branch, worktree, base SHA (`git merge-base HEAD <run base branch>`, from the worker's first status) |

## Ending a session

- **close** ends the session's process and removes the worktree it owns, so uncommitted work is lost.
  Committed work survives on the branch. Interrupting a turn is not closing: the session lives on.
- Never put a "close me" line in an asks file. `✓`/`✗` titles mark what can go.
- Close only sessions this run started.

### Who closes what

- **Implementation side: the implementation lead, without asking** (the user's standing approval).
  It closes a worker it started when:
  - the worker is `✓` and its step is done (`state.md` § Step lifecycle; evidence-only steps and
    `dry-run-done` included); or
  - the worker is `✗` and its replacement has acquired the branch, or the step was dropped.

  First check with **list** that it is not working or holding background work. Then check its worktree:
  `git status --short` shows nothing but a tool-written file (a lockfile a hook touched), and
  `git status -sb` shows nothing unpushed. If either check fails, message the worker, or leave it for
  `tidy`. Never close a `✓` worker while its PR is open or its step is FAILED or INCONCLUSIVE. A `✗`
  worker's PR belongs to its replacement, so an open PR does not keep a `✗` worker.
- **Design side: only the user, by hand.** No session closes the design lead, a design branch or
  an advisor. Not even `tidy` touches them; it only lists them.
- **Root, tester and monitor:** the root closes them on the user's yes in `tidy` at run close.
