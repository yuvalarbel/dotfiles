# Runtime adapter: herdr

herdr is a terminal multiplexer for coding agents: workspaces hold tabs, tabs hold panes, and
`herdr agent` drives the agent in a pane. Every role is a Claude Code TUI in its own pane of the run's
workspace. The user's `/agent-team` request is the explicit ask to create that workspace and its tabs.

Commands return JSON: read ids from the response (`.result…`), never predict them. Never run bare
`herdr` (it attaches the TUI) or `herdr server stop`, and never close a pane, tab or workspace this run
did not create.

## Launch checks

1. `test "$HERDR_ENV" = 1`: this session runs inside a herdr pane.
2. `herdr agent list` succeeds, and `herdr agent get "$HERDR_PANE_ID"` shows a `claude` agent: the
   root is a herdr agent.
3. Merge gate for the children: they start in fresh shells, so they read the default Claude config
   unless told otherwise. When `CLAUDE_CONFIG_DIR` is set in the root's environment, pass it to every
   tab (`--env CLAUDE_CONFIG_DIR=<value>`) and record it in Run notes; check the merge gate in the
   settings file of that directory.

Every role is started with `--permission-mode bypassPermissions`. herdr does not report the root's
own mode: start the root the same way (`claude --permission-mode bypassPermissions`); a permission
prompt in the root means it wasn't.

## Names

The name is the role's id everywhere: in messages, inboxes, `roster.md` and `dispatch.md`. herdr names
match `[a-z][a-z0-9_-]{0,31}` and are unique among live agents on the server.

- **Normalize** every part: lowercase, any character outside `[a-z0-9_-]` becomes `-`, repeated `-`
  collapse, leading and trailing `-`/`_` drop.
- `<r>`: the run slug without its date, normalized, cut to 10 characters, prefixed `r` unless it starts
  with a letter. At kickoff, when `herdr agent list` already shows a name starting `<r>-`, append a
  digit (`<r>2`) until none does; record `<r>` in Run notes.
- `<role>`: `root`, `design`, `impl`, `tester`, `monitor`, `br-<topic>` or the step id, normalized,
  cut so that `<r>-<role>` stays within 32 characters.
- A replacement or restart while the old name is still live: first free it
  (`herdr agent rename <old pane> --clear`), then reuse the name.

Record per role: name, pane id, tab id, and the worktree path when it has one.

## Verbs

| Verb | How |
| --- | --- |
| **start** | § The start |
| **message** | § Messages |
| **wait** | End the turn. A delivered prompt starts a new turn, and a background command you started wakes you when it exits. A child ending its turn wakes no one: children send a `status` on every state change instead |
| **self** | Your name (from `herdr agent get "$HERDR_PANE_ID"`), plus `$HERDR_PANE_ID` and `$HERDR_TAB_ID`. The root names itself once: `herdr agent rename "$HERDR_PANE_ID" <r>-root` |
| **link** | The agent name and pane id, e.g. `` `<r>-impl` (w3:p2) ``; the user opens it with `herdr agent focus <name>` |
| **title** | The name is fixed; set the display title with `herdr tab rename <tab id> "<title>"` (`✓`/`✗` prefixes included) for a tab the run created. The root's tab is the user's: it keeps its label |
| **group** | One workspace per run, created by the root at kickoff: `herdr workspace create --cwd <repo> --label <run> --no-focus` (plus `--env CLAUDE_CONFIG_DIR=…` when set). Record `.result.workspace.workspace_id` (`HERDR_WORKSPACE=`) and the first tab and its root pane in Run notes; the first lead starts in that pane (§ The start, step 2). The root stays in the user's pane |
| **list** | `herdr agent list`, keeping only names starting `<r>-`: each agent's pane and state (`working`, `idle`, `done`, `blocked`, `unknown`). **Dead**: not listed, or listed but with no new checkpoint write and no reply in `herdr agent read <name>` for 10 minutes after a message to it. **Never ran**: listed `idle`/`done` with no reply to its kickoff. **Background work** is invisible to herdr: a worker holds none once `worker.md` says `state: done` and its heartbeat has stopped (no touch for 3 minutes); for any other role, ask it and take its answer |
| **read** | `herdr agent read <name> --source recent-unwrapped --lines 400` while the agent lives; after it exits, `herdr pane read <pane id> --source recent-unwrapped --lines 400` while the pane remains; otherwise the source is unavailable. herdr keeps only the recent screen and scrollback, so a handoff file comes first |
| **close** | Only a pane this run created: `herdr pane close <pane id>`; then `herdr tab close <tab id>` only when `herdr pane list --workspace <HERDR_WORKSPACE>` shows no other pane in that tab. Then, for a role with a worktree, `git -C <repo> worktree remove --force <path>` (after the `runtime.md` clean checks passed). The root never closes its own pane or tab (`tidy` clears its name instead: `herdr agent rename "$HERDR_PANE_ID" --clear`), and no role closes the run's workspace: the user does, once they have closed the design side |
| **notify** | `herdr notification show "<title>" --body "<one line>" --sound request` |
| **usage** | Unavailable. Context: write the checkpoint packet (`context.md`) at every phase boundary instead of at a measured mark. Plan usage: no budget guard; the root says once in Run notes that the team does not pause itself near the plan's limit |
| **bind PR** | Unavailable: skip it |
| **heartbeat** | A background `sleep 3600` whose exit wakes you; restart it each time |

## Messages

1. Write the message to its own file, `RUN/inbox/<target name>/<UTC stamp>-<your name>.md`
   (`mkdir -p` first). Resolve a pane id to its name with `herdr agent get <pane>` before writing.
2. Deliver the wake in the background, so you never block on it:
   `herdr agent wait <target> --until idle --until done && herdr agent prompt <target> "New message in RUN/inbox/<target>/."`.
   It waits out a busy turn and a blocked dialog alike. While the target stays `blocked`, add one asks
   line: "`<target>` waits at a prompt: `herdr agent focus <target>`".
3. **Receiving**: at the start of every turn, read each file in `RUN/inbox/<your name>/`, handle it,
   and move it to `RUN/inbox/<your name>/read/`. Handled files are never read again.

## Which turns may start

Any turn. There are no proposal cards: a design branch is started directly. Held workers still work as
`roles/impl-lead.md` says, so `go N` keeps its meaning.

## The start

1. **Worktree**, when the role has one. Add `.agent-team/` to `git rev-parse --git-path info/exclude`
   unless `git check-ignore` already ignores it. Then `git -C <repo> worktree add <path> …` with
   `<path>` = `<repo>/.agent-team/worktrees/<name>`, or `<name>-<n>` (the next free number) when that
   path exists:
   - a new worker: `-b <branch> <step base>`;
   - an adopted step: `<existing branch>` (fetch first), after any previous owner released it;
   - a replacement: `--detach <step base>`; it then acquires the branch (`branch-handover.md` § Acquire);
   - the tester: `--detach HEAD` (the run base branch may not exist yet; it checks out each requested
     SHA later).
2. **Pane**: the first lead uses the workspace's first pane and renames its tab
   (`herdr tab rename <tab> "<title>"`); every other role gets a tab:
   `herdr tab create --workspace <HERDR_WORKSPACE> --cwd <worktree or repo> --label "<title>" --no-focus`
   (plus `--env CLAUDE_CONFIG_DIR=…` when set); record `.result.tab.tab_id` and
   `.result.root_pane.pane_id`.
3. **Agent**: `herdr agent start <name> --kind claude --pane <pane> -- --model <model> --effort <effort>
   --permission-mode bypassPermissions`. It returns once Claude is ready (`idle` or `done`).
   `agent_not_ready` means it is blocked at startup (a folder-trust dialog, a login): never answer it
   yourself; add one `blocking` asks line "answer the prompt in `<name>`: `herdr agent focus <name>`",
   and start the background `herdr agent wait <name> --until idle --until done`, whose exit wakes you
   to run step 4.
4. **Kickoff**: `herdr agent prompt <name> "<background>. <kickoff prompt>"` without `--wait`, then a
   background `sleep 600` whose wake runs `runtime.md` § Start check.

## Remote start

For a role placed on a remote workspace ([`../placement.md`](../placement.md) § Placing a role), after
its mirror is registered. `<label>` is `remote.sh get herdr <ws>`, which `herdr machine list --json`
must show (otherwise `placement.md` § Placing a role, step 6); `<rrepo>` is `remote.sh get repo`.

1. **Worktree and pane**: `remote.sh exec <ws> -- git -C <rrepo> fetch origin`, then one
   `remote.sh exec <ws> -- git -C <rrepo> worktree add …` with `<path>` under
   `<rrepo>/.agent-team/worktrees/` (the next free `<name>-<n>` when taken):
   - a new worker: `-b <branch> <path> origin/<step base>`;
   - an adopted step: `-B <branch> <path> origin/<branch>`;
   - a replacement: `--detach <path> origin/<step base>`; it acquires the branch
     (`branch-handover.md` § Acquire);
   - the tester: `--detach <path> origin/HEAD`.

   `git -C <path> rev-parse HEAD` there must match that ref. Then `herdr --machine <label> workspace
   create --cwd <path> --label "<title>" --no-focus`; record `.result.workspace.workspace_id` and its
   root pane id, and pass the workspace id in the kickoff (the role's own **title** renames it).
2. **Agent and kickoff**: § The start steps 3 and 4, each `herdr` command with `--machine <label>`,
   with the remote prompt of `../placement.md` § Placing a role, step 6.
3. **Every later herdr command** you run for that role carries `--machine <label>`: **list**,
   **read**, **link** (`herdr --machine <label> agent focus <name>`), **title** (`herdr --machine
   <label> workspace rename <workspace id> "<title>"`); **close**, for any reason, is `placement.md` §
   The RUN mirror, Fence and close, which also unregisters its mirror. The role's own **self** and **title** (`herdr workspace
   rename <its workspace id>`) run on its machine, without `--machine`.
4. **Messages** to it: write the inbox file, then `mirror.sh <RUN> sync`, which delivers it and wakes
   the role once it is idle or done (`placement.md` § The RUN mirror), in place of § Messages step 2. While **list** shows it
   `blocked`, add that step's asks line, with `herdr --machine <label> agent focus <name>`.

## Pitfalls

- A timeout or stall from `agent prompt` does not prove the text was not delivered: check `agent read`
  before sending again; the message file is the record either way.
- A name follows the agent: it clears when the agent exits.
- Compaction: the user types `/compact` in the role's pane (`herdr agent focus <name>`); Claude Code
  also compacts on its own. Whether `herdr agent prompt <name> "/compact"` runs the command is
  unconfirmed, so it is not used.
- Connectors are whatever MCP servers the Claude Code setup has; there is no per-session toggle.
- Use the role's tab and pane ids from `roster.md` / `dispatch.md`, never the UI-focused pane.
