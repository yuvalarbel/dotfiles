# Runtime adapter: T3 Code

T3 Code's MCP orchestration tools (`orchestrator_capabilities`, `delegate_task`, `t3_thread_*`,
`link_pull_request`, `watch_pull_request`, `schedule_task`). Load deferred tools via `tool_search` and
invoke them with `tool_call({ name, arguments })`.

## Launch checks

1. Call `orchestrator_capabilities` once per thread: confirm `canRunChildTask: true` for each provider
   used in `RUN/setup.md`, and that `runtimeMode` allows child work (`auto` or `full-access`).
2. **Merge gate:** for Claude sessions, `permissions.deny` in
   `${CLAUDE_CONFIG_DIR:-~/.claude}/settings.json` holds `Bash(gh pr merge:*)`. Non-Claude sessions
   (Antigravity, Codex) skip `~/.claude/settings.json` and enforce `protocol.md` § Gates ("Merging is
   the user's") via Run notes § Conventions.

## Verbs

| Verb | How |
| --- | --- |
| **start** | § The start (`t3_thread_launch` for top-level roles or custom worktrees; `delegate_task` for nested child roles) |
| **message** | `t3_thread_send({ threadId, message, mode: "auto" })` — starts idle threads, steers running turns, queues, or starts a new task on a finished child thread (returns `taskId`) |
| **wait** | End the turn. `notifyOnCompletion: true`, `delegate_task` completion, `watch_pull_request`, and `schedule_task` wake the session automatically |
| **self** | `orchestrator_capabilities` returns `parentThreadId` (your `threadId`); `t3_thread_list` returns your `link` |
| **link** | Use the exact `link` returned by T3 tools (`[Title](t3-thread://...)`) verbatim in chat, pages, `roster.md`, and `dispatch.md` |
| **title** | `t3_thread_update({ threadId, action: "rename", title })` (omit `threadId` for self) |
| **group** | `t3_thread_group({ threadId, action: "group", group: { id, name, icon } })` for top-level run threads (pass the exact same group `id`, `name`, `icon` on every member; record them in Run notes). `delegate_task` children nest automatically under their parent |
| **list** | `t3_thread_list({ includeSubagents: true })`. Dead when status is `failed`/`cancelled`/`interrupted`, or `idle`/`completed` for 10+ minutes after a message with no active run |
| **read** | `t3_thread_read({ threadId, view: "messages" \| "activity", afterPosition })`. Legacy Claude Desktop `local_<uuid>` sessions: § Migrated Claude Desktop sessions |
| **close** | `t3_thread_organize({ threadId, action: "archive" })` (or `"settle"`). For a running child delegate, call `task_cancel` first. Archiving does **not** remove the worktree: run `git -C <repo> worktree remove --force <path>` after `runtime.md`'s clean checks pass (or in `tidy`) |
| **notify** | Unavailable as a separate push verb; T3 notifies on thread replies and completions |
| **usage** | Unavailable via MCP. Context: write the checkpoint packet (`context.md`) at every phase boundary instead of at a measured mark. Plan usage: no automatic budget guard; note once in Run notes |
| **bind PR** | `link_pull_request` / `link_pull_requests` + `watch_pull_request` (native wake on checks, reviews, comments, conflicts, merge/close; call `unwatch_pull_request` before handback) |
| **heartbeat** | `schedule_task` (`{ type: "interval", everyMs }`, `fixed_time`, `once`, or `webhook`, with `bindToCurrentThread: true`) |

## Which turns may start

Any turn. T3 Code has no "only on user turn" restriction: skip held-worker slots and proposal cards, and
start workers and design branches directly as soon as their gates clear.

## Optional root (direct-to-leads mode)

Runs on `t3-code` may skip a standing Root session: launch the standing leads (Design lead, Impl lead,
Tester, Monitor) as top-level threads in one `t3_thread_group` and talk to each lead directly from the
sidebar. Without a Root, the launching session writes `RUN/setup.md` and `RUN/kickoff.md` once, Design
lead owns `roster.md`, and the user handles restarts and `tidy` directly.

## The start

- **Standing top-level roles** (leads, tester, monitor, or any role needing `existing_worktree` or an
  explicit `baseRef`/`branch`): call `t3_thread_launch` with:
  - `title` from `runtime.md` § Titles;
  - `modelSelection: { instanceId, model, options }` from `RUN/setup.md` (`models.md` § Engines);
  - `workspaceStrategy`: `{ type: "root" }` for leads/monitor; `{ type: "worktree", baseRef, branch,
    startFromOrigin }` for a new worktree (tester uses default branch); `{ type: "existing_worktree",
    worktreePath }` when binding an existing checkout;
  - `message`: `runtime.md` § The start;
  - `notifyOnCompletion: true` when the caller must wake on its first run.
- **Nested child roles** (design branches under Design lead, workers under Impl lead, alert examiners
  under Monitor, rollout workers under Tenant rollout): call `delegate_task` with:
  - `target: { providerInstanceId, model, options }` from `RUN/setup.md`;
  - `title` and `role` (`implementation`, `research`, `review`, `design`, `test`, `general`);
  - `isolation: "worktree"` for workers, `"shared"` for read-only/design branches;
  - `mode: "async"` and `task` (`runtime.md` § The start).
- **Worktree branch setup on `delegate_task`:** `delegate_task(isolation: "worktree")` cuts from the
  parent's `HEAD` without a custom `baseRef` or `branch`. On turn 1, before any commit, the worker
  fetches and switches to its target branch from the step base (`git fetch origin && git checkout -b
  <branch> <step base>`, or `git checkout <existing branch>` for an adopted/replacement step).
- **Worker review delegates:** T3 Code child agents start no subagents unless told to. When a worker or
  lead should run cross-family reviews or subagents via `delegate_task` (instead of or alongside
  `scripts/model.sh`), explicitly authorize `delegate_task` in its brief.

## Session discovery

Record each role's `threadId` **and** verbatim `link` (`[Title](t3-thread://...)`) in `RUN/roster.md`
(standing roles, advisors, branches) and `RUN/dispatch.md` (workers). Peers message each other via
`t3_thread_send` using that `threadId` and cite the verbatim `link` in replies.

## Migrated Claude Desktop sessions

When a run migrated from `claude-desktop` references an archived or legacy `local_<uuid>` session, read
its transcript directly from disk:

1. Find `~/Library/Application Support/Claude/claude-code-sessions/*/*/local_<uuid>.json` and read
   `cliSessionId` and `cwd`.
2. Encode `cwd` (replace `/` and `.` with `-`, matching Claude Code's project folder layout) and read
   `~/.claude/projects/<encoded-cwd>/<cliSessionId>.jsonl`.
