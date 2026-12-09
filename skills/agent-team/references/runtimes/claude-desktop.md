# Runtime adapter: Claude desktop app

The Code tab of the Claude desktop app, with its session tools (`mcp__ccd_*`; load a deferred one with
ToolSearch before its first call).

## Launch checks

1. `mcp__ccd_session_mgmt__get_session` with `"self"` shows the `root` model of `models.md`,
   `bypassPermissions`, and an effort no lower than medium. A session starts sessions only on its own
   model or a cheaper one, at its own effort or lower, and passes on its permission mode.

## Verbs

| Verb | How |
| --- | --- |
| **start** | `mcp__ccd_session__start_session` (§ The start call) |
| **message** | `SendMessage` to the `local_…` session id |
| **wait** | End the turn. The app wakes a session when a message arrives, when a background command it started exits, and whenever a session it started ends a turn (most of those wakes need nothing: `protocol.md` Principle 7) |
| **self** | `mcp__ccd_session_mgmt__get_session` with `"self"`; use the `local_…` id everywhere |
| **link** | In chat, `[title](#<local_ id>)`; on pages, the `link` field `mcp__ccd_session_mgmt__list_sessions` returns (`claude://claude.ai/epitaxy/<id>`) |
| **title** | `mcp__ccd_session_mgmt__set_session_title` (`"self"` for your own) |
| **group** | A sidebar group named after the run slug: `mcp__ccd_sidebar__list_groups`, then `create_group` if none matches, then `move_sessions`. Sessions you start nest under you, and their children under them |
| **list** | `mcp__ccd_session_mgmt__get_session` per id; for the roster, `list_sessions` with `linked: true`. It ran when `lastActivityAt` is later than `createdAt`; it is dead when it runs no turn and holds no background work for more than 10 minutes after a message to it |
| **read** | `mcp__ccd_session_mgmt__list_events` on its id |
| **close** | `mcp__ccd_session_mgmt__archive_session`. `stop_session` only interrupts a turn: the session and its background jobs live on |
| **notify** | `PushNotification` when available; otherwise the message in the session |
| **usage** | `mcp__ccd_session_mgmt__get_usage` with `"self"`: the current context window, and the plan's 5-hour usage window |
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
- worktree: `use_worktree: true` for a role with its own worktree, with `source_branch: <step base>`
  and `branch_name: <issue-id>-<slug>` for a worker (the app adds the user's prefix); otherwise
  `use_worktree: false`. A start with `use_worktree: false` from inside a worktree session fails to run.

The result gives the new session's `local_…` id. Archiving a session removes its worktree.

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
