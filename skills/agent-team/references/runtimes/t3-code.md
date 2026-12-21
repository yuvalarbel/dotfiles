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
| **start** | § The start (`t3_thread_launch` for every persistent role session; `delegate_task` strictly for ephemeral subagents) |
| **message** | `t3_thread_send({ threadId, message, mode: "auto" })` — starts idle threads, steers running turns, or queues |
| **wait** | End the turn. `notifyOnCompletion: true`, `delegate_task` completion, `watch_pull_request`, and `schedule_task` wake the session automatically |
| **self** | `orchestrator_capabilities` returns `parentThreadId` (your `threadId`); `t3_thread_list` returns your `link` |
| **link** | Use the exact `link` returned by T3 tools (`[Title](t3-thread://...)`) verbatim in chat, pages, `roster.md`, and `dispatch.md` |
| **title** | `t3_thread_update({ threadId, action: "rename", title })` (omit `threadId` for self) |
| **group** | `t3_thread_group({ threadId, action: "group", group: { id, name, icon } })` (pass the exact same `id`, `name`, `icon` on every member; record them in Run notes). Because `t3_thread_launch` inherits the launcher's group, call `t3_thread_group({ threadId, action: "ungroup" })` first before moving a thread into a different group (avoids `invalid_request`). Large teams may use one `<run>` group or per-area subgroups (e.g. `<run> · Design`, `<run> · Impl`, `<run> · Ops`) |
| **list** | `t3_thread_list({ includeSubagents: true })`. Dead when status is `failed`/`cancelled`/`interrupted`, or `idle`/`completed` for 10+ minutes after a message with no active run |
| **read** | `t3_thread_read({ threadId, view: "messages" \| "activity", afterPosition })`. Legacy Claude Desktop `local_<uuid>` sessions: § Migrated Claude Desktop sessions |
| **close** | `t3_thread_organize({ threadId, action: "archive" })` (or `"settle"`). Archiving does **not** remove the worktree: run `git -C <repo> worktree remove --force <path>` after `runtime.md`'s clean checks pass (or in `tidy`). Cancel a running ephemeral `delegate_task` with `task_cancel` |
| **notify** | Unavailable as a separate push verb; T3 notifies on thread replies and completions |
| **usage** | Unavailable via MCP. Context: write the checkpoint packet (`context.md`) at every phase boundary instead of at a measured mark. Plan usage: no automatic budget guard; note once in Run notes |
| **bind PR** | `link_pull_request` / `link_pull_requests` + `watch_pull_request` (native wake on checks, reviews, comments, conflicts, merge/close; call `unwatch_pull_request` before handback) |
| **heartbeat** | `schedule_task` (`{ type: "interval", everyMs }`, `fixed_time`, `once`, or `webhook`, with `bindToCurrentThread: true`) |

## Which turns may start

Any turn. T3 Code has no "only on user turn" restriction: skip held-worker slots and proposal cards, and
start **already user-approved** workers and design branches as soon as their gates clear. Never auto-start
a worker for a newly added or unapproved step without explicit user approval (`roles/impl-lead.md` §
Dispatch).

## Optional root (direct-to-leads mode)

Configured via `Root` (`no` | `yes`, default `no`) and `Groups` (`single` | `by-area`, default `single`)
in `RUN/setup.md` (`setup-questions.md` § Questions). With `Root: no`, launch the standing leads (Design
lead, Impl lead, Tester, Monitor) as top-level threads in one `t3_thread_group` (or per-area subgroups
when `Groups: by-area`) and talk to each lead directly from the sidebar; the launching session writes
`RUN/setup.md` and `RUN/kickoff.md` once, Design lead owns `roster.md`, and the user handles restarts
and `tidy` directly.

## The start

- **Every persistent role session** (leads, tester, monitor, design branches, workers, alert examiners,
  rollout workers): call `t3_thread_launch` — never `delegate_task` (T3 Code treats `delegate_task`
  subagents as ephemeral, marks them `settled: true` as soon as their turn finishes, and hides them from
  persistent sidebar rows even after `unsettle`). `t3_thread_launch` creates permanent, searchable
  sidebar threads with PR badges and native `workspaceStrategy`:
  - `title` from `runtime.md` § Titles;
  - `modelSelection: { instanceId, model, options }` from `RUN/setup.md` (`models.md` § Engines);
  - `workspaceStrategy`: `{ type: "root" }` for leads, monitor, and design branches; `{ type: "worktree",
    baseRef, branch, startFromOrigin }` for workers (exact step base and branch) and tester (default
    branch); `{ type: "existing_worktree", worktreePath }` when binding an existing checkout;
  - `message`: `runtime.md` § The start;
  - `notifyOnCompletion: true` when the caller must wake on its first run.
  - Right after launch, place the thread in the run's group (or area subgroup): because `t3_thread_launch`
    inherits the launching thread's group, call `t3_thread_group({ threadId, action: "ungroup" })` first
    before `action: "group"` whenever the target group differs.
- **Ephemeral subagents only (`delegate_task`):** Reserve `delegate_task` (`target: { providerInstanceId,
  model, options }`, `mode: "async"`, `isolation: "shared"` or `"worktree"`) strictly for one-shot
  subagents — code reviews, research fan-out, bookkeeping, remote test runs. Explicitly authorize
  `delegate_task` in a role's brief when it should run cross-family reviews or subagents via
  `delegate_task` alongside or instead of `scripts/model.sh`.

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
