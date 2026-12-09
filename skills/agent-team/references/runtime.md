# Runtime: sessions, cards and worktrees

Loaded by the roles that start sessions: root, design lead, implementation lead. No other role starts
sessions: a branch that needs an experiment asks the design lead, which routes it to the implementation
lead; a worker that needs help asks the implementation lead.

## When you can start a session

Start a session with `mcp__ccd_session__start_session`, on one of two turns:
- your **first turn** (the turn that runs your brief);
- any **turn the user typed into your session**.

On a turn that another session's message, a background job or an event woke, the app refuses the
start: take the fallback in § Who starts whom. The model is yours or a cheaper one, and the effort is
yours or lower; both come from `$I/references/models.md`. Work that must start later without the user is started early and **held** on a
background wait (held workers).

**At most 5 of the sessions you started may be working at once**; the app refuses more. Start
sessions one after another, the most urgent first. A start refused for the cap is retried on your
next turn that may start sessions; until then, its line in your asks file says so.

## Who starts whom

| Role | Started by, on | Fallback (a woken turn) | `model` | `effort` | Worktree |
| --- | --- | --- | --- | --- | --- |
| Design lead, implementation lead, testing agent, prod monitor (only with `Prod verify`, not in dry-run) | Root, kickoff; a restart on the user's `restart <role>` (`context.md`) | An asks line in the root's file | `models.md` key `design-lead`, `impl-lead`, `tester`, `monitor` | its effort | Testing agent `use_worktree: true`; the others `false` |
| Design branch | Design lead, on a user turn | A card in the design lead's session | key `design-branch` | its effort | `use_worktree: false` |
| Worker, live or held (each for a named step) | Implementation lead, on the user's `go N` / `next N` | A held worker's slot (`roles/impl-lead.md` § Dispatch); without one, ask the user for `next` | key `worker` | its effort | `use_worktree: true`, `source_branch: <run base branch>`, `branch_name: <issue-id>-<slug>` (the app adds the user's prefix) |

Each session gets its own worktree, or none. A start with `use_worktree: false` from inside a worktree
session fails to run.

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
- A session whose job changes renames itself (`mcp__ccd_session_mgmt__set_session_title` with `"self"`)
  in the same turn.
- A finished worker or branch prefixes `✓ ` as its last step, after its work is pushed and its
  checkpoint is final. A dead or abandoned session gets `✗ `, set by whoever records it.

## The start call

Common arguments:
- `initiation: "user_asked"`, `context: "fresh"`;
- a `name` and a `title` from § Titles;
- a `background` of at least 80 characters: the run goal, where this role fits, and the run notes
  (`RUN/kickoff.md` § Run notes);
- a `prompt` of exactly (a held worker's adds `Slot: <slot>.`):

```
Read <A>/references/roles/<role>.md, then <brief path>, then <repo>/CLAUDE.local.md if it exists (the user's private conventions; a worktree has no copy; they win over this skill's defaults). RUN=<RUN>. Your starter is <starter local_ id>.
```

The start result gives the new session's `local_…` id. Right after the start, move it into the run's
sidebar group (`mcp__ccd_sidebar__list_groups`, then `move_sessions`; load them with ToolSearch), and
record it (§ Who records what).

## Start check

Every started session sends its starter a `status` with its id on its first turn (`protocol.md` §
Start check).

- **No status within 10 minutes:** the starter checks with `get_session`. If `lastActivityAt` is later
  than `createdAt`, the session ran: message it, and don't start another. If they are equal, it never
  ran: record `failed`. Then:
  - on a turn the user typed, start it again;
  - otherwise take the fallback in § Who starts whom, and tell the user why.

## Proposing (cards)

- Use the same arguments with `initiation: "own_initiative"`. The result returns a `task_id`. A card
  may not keep `source_branch`, so a session that must start from a given branch is started on a
  user's turn instead.
- The card shows in **your** session. Add it to your asks file (`protocol.md` § Routing) with its
  `task_id`.
- If the card turns stale, withdraw it with `mcp__ccd_session__dismiss_task`.

## Who records what

| Starter | Records in |
| --- | --- |
| Root | Sends the leads' ids to the design lead (`roster.md`) |
| Design lead | `roster.md`, for itself and its branches |
| Implementation lead | `dispatch.md`: worker id, slot, branch, worktree, base SHA (`git merge-base HEAD <run base branch>`, from the worker's first status) |

## Ending a session

- `mcp__ccd_session_mgmt__stop_session` only interrupts a turn. The session and its background jobs
  live on.
- Archiving ends the session's process, but it also removes the session's worktree, so uncommitted
  work is lost. Committed work survives on the branch.
- Never put an "archive me" line in an asks file. `✓`/`✗` titles mark what can go.

### Who archives what

- **Implementation side: the implementation lead, without asking** (the user's standing approval).
  It archives a worker it started (`mcp__ccd_session_mgmt__archive_session`) when:
  - the worker is `✓` and its step is done (`state.md` § Step lifecycle; evidence-only steps and
    `dry-run-done` included); or
  - the worker is `✗` and its replacement has acquired the branch, or the step was dropped.

  First check `get_session`: it is not running a turn or holding background work. Then check its worktree:
  `git status --short` shows nothing but a tool-written file (a lockfile a hook touched), and `git status -sb` shows nothing unpushed.
  If either check fails, message the worker, or leave it for `tidy`. Never archive a `✓` worker while its
  PR is open or its step is FAILED or INCONCLUSIVE. A `✗` worker's PR belongs to its replacement, so
  an open PR does not keep a `✗` worker.
- **Design side: only the user, by hand.** No session archives the design lead, a design branch or
  an advisor. Not even `tidy` touches them; it only lists them.
- **Root, tester and monitor:** the root archives them on the user's yes in `tidy` at run close.
