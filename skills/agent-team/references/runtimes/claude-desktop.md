# Runtime adapter: Claude desktop app

The Code tab of the Claude desktop app, with its session tools (`mcp__ccd_*`; load a deferred one with
ToolSearch before its first call).

## Launch checks

1. `mcp__ccd_session_mgmt__get_session` with `"self"` shows the `root` model of `models.md`,
   `bypassPermissions`, and effort ≥ medium. A session starts children only at its own model/effort or
   lower, passing on its permission mode.

## Verbs

| Verb | How |
| --- | --- |
| **start** | `mcp__ccd_session__start_session` (§ The start call) |
| **message** | `SendMessage` to the `local_…` session id |
| **wait** | End the turn. The app wakes a session when a message arrives, when a background command it started exits, and whenever a session it started ends a turn (most of those wakes need nothing: `protocol.md` Principle 7) |
| **self** | `mcp__ccd_session_mgmt__get_session` with `"self"`; use the `local_…` id everywhere |
| **link** | In chat, `[title](#<local_ id>)`; on pages, the `link` field `mcp__ccd_session_mgmt__list_sessions` returns (`claude://claude.ai/epitaxy/<id>`) |
| **title** | `mcp__ccd_session_mgmt__set_session_title` (`"self"` for your own) |
| **group** | Children nest under their starter: nesting is the group (`move_sessions` refuses nested sessions). When top-level, group root and top-level advisors under the run slug (`list_groups`, `create_group`, `move_sessions`); when nested, skip `create_group` |
| **list** | `mcp__ccd_session_mgmt__get_session` per id; roster via `list_sessions` (`linked: true`). Ran when `lastActivityAt > createdAt`; dead after 10m with no turn or background work after a message |
| **read** | `mcp__ccd_session_mgmt__list_events` on its id |
| **close** | `mcp__ccd_session_mgmt__archive_session` (refused with live work or Remote Control on — ask user to archive from sidebar; record its worktree path for `tidy`). `stop_session` only interrupts a turn. Archiving does **not** remove the worktree: run `git -C <repo> worktree remove --force <path>` after `runtime.md`'s clean checks (or in `tidy`) |
| **notify** | `PushNotification` when available; else the session message |
| **usage** | `mcp__ccd_session_mgmt__get_usage` with `"self"`: context window, every plan window (5-hour, weekly, model-specific), and extra-usage credits |
| **bind PR** | `ccd_pr` `bind_pr` with the PR URL. Never turn on its Auto-fix (`set_monitor`): every fix goes through the unit loop |
| **heartbeat** | `CronCreate` (an off-minute); without it, a background `sleep` loop |

## Which turns may start

`start_session` works on two turns only:
- your **first turn** (the turn that runs your brief);
- any **turn the user typed into your session**.

On a turn that another session's message, a background job or an event woke, the app refuses the
start: take the fallback in `runtime.md` § Who starts whom. The app also refuses more than 5 working
sessions started by one session.

## The start call

- `initiation: "user_asked"`, `context: "fresh"`;
- a `name` and a `title` from `runtime.md` § Titles;
- a `background` of at least 80 characters (`runtime.md` § The start);
- `model` and `effort` from the role's key;
- the `prompt` from `runtime.md` § The start, with the starter's `local_…` id;
- worktree: `use_worktree: true` for a role with its own worktree:
  - worker: `source_branch: <step base>`, `branch_name: <issue-id>-<slug>` (scratch branch for a
    replacement/adopted step: `branch-handover.md` § Acquire);
  - tester: `source_branch: <default branch>` (checks out each requested SHA later),
    `branch_name: tester-<run slug>`;
  - else `use_worktree: false` (never from inside a worktree session).

The result gives the `local_…` id. On kickoff with a local tester, start the tester first so any repo
trust gate surfaces before other leads. Right after each `start_session`, call `get_session` on the new
id in the same turn (re-checking once after a few seconds if still starting; a woken turn cannot start
sessions later). An immediate `use_worktree: true` failure with no worktree created indicates the repo
trust gate: ask the user to click Trust repository — the app reruns that session in place under its
original id (do not start a duplicate). For any other `failed` state, retry once in that turn; if the
retry fails, record `failed` with a `blocking` asks line.

## Remote start

A role placed on a remote workspace starts per [`../placement.md`](../placement.md) § Desktop remote
start, and closes, for any reason, by its § The RUN mirror, Fence and close.

## Proposing (cards)

A design branch on a woken turn can be proposed as a card instead:

- Use the same arguments with `initiation: "own_initiative"`. The result returns a `task_id`. A card
  may not keep `source_branch`, so a session that must start from a given branch (a worker) is started
  on a user's turn instead.
- The card shows in **your** session. Add it to your asks file (`protocol.md` § Routing) with its
  `task_id`.
- If the card turns stale, withdraw it with `mcp__ccd_session__dismiss_task`.

## Pitfalls

- `wrap_up`, when the app offers it, is called once, at the end of a turn, and never restates an ask
  (`protocol.md` § Routing, Ask once).
- A connector enabled this turn loads its tools only on the next turn: set a wake (`sleep 60`).
- Connectors toggle with `mcp__ccd_connectors__set_session_connector_enabled` (e.g. connector
  `Datadog`, `enabled: true`), off again when the work is done.
- Compaction: the user types `/compact` in the session; Claude Code also compacts on its own.
