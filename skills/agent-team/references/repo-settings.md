# Repo settings

Shared skills never name a repo's commands or paths. They read them from the consuming repo's
instruction file (`AGENTS.md`, or `CLAUDE.md` where there is no `AGENTS.md`), under one heading:

```markdown
## Skill settings

- **Verify**: `<command>` — the checks to run on changed code before pushing or merging.
- **Format**: `<command>` — the formatter to run when CI or a reviewer flags formatting.
- **Install**: `<command>` — reinstall dependencies after a lockfile or store change.
- **Setup surfaces**: `<paths>` — files whose change affects every developer's local setup
  (the `/add-repo-update` gate in `/create-pr`).
- **One-way doors**: `<paths or code areas>` — changes a revert cannot undo (schema migrations,
  persisted wire formats, deterministic workflow code); `/pr-description`'s door verdict checks them.
- **Issue template**: `<path>` — the Linear issue body format, when the repo has its own (default:
  linear-workflow's `references/issue-template.md`).
- **PR template**: `<path>` — the repo's own PR body format (default: pr-description's own format).
- **Test evidence**: `<command>` — prints, as Markdown, the local test runs that saw `HEAD`;
  `/pr-description` pastes it under Evidence.
- **PR state**: `judge` (default), `draft` or `ready` — how `/create-pr` opens a PR; `judge` opens it
  ready once verified.
- **Pre-push review**: `<command or doc link>` — an optional review `/create-pr` runs per PR after its
  commits and before the first push, so the push carries its fixes; it never holds the push.
- **Deploy check**: `<command with {sha}>` — exits 0 when that merge commit is deployed, 1 when not
  yet; `/explainer-artifact` reports each merged PR's rollout with it, and `/agent-team`'s monitor
  waits for it before measuring a step.
- **Prod verify**: `<path>` — the repo's procedure for verifying one merged change in prod (signals,
  deploy evidence, verdict rules); `/agent-team`'s monitor measures and judges each step by it.
- **Ticket URL**: `<URL with {id}>` — the issue link for a ticket id; `/explainer-artifact` links ids in PR titles.
- **Heavy runs**: `<command or instructions>` — where tests, builds and long jobs run when they're too
  heavy for a laptop (e.g. a remote workspace); default: locally.
- **Codex fallback**: `<codex exec args>` — retried once when Codex hits the ChatGPT plan's usage
  limit (e.g. `--profile <profile> -m <model>`); default: none.
- **Writer**: `opus` (default) or `neon` — who writes code in `/agent-team`.
- **Runtime**: `claude-desktop`, `herdr` or `t3-code` — where `/agent-team` starts its sessions;
  default: `t3-code` when T3 MCP tools are available, else `claude-desktop` when its session tools are
  available, else `herdr` when `HERDR_ENV=1`.
- **Models**: `<key>=<model>[:<effort>], …` — overrides of `/agent-team`'s model table
  (its `references/models.md`); default: none.
- **Setup**: `saved` (default) or `ask` — whether `/agent-team` reuses the last run's setup or asks
  each run (its `references/setup.md`).
- **Placement**: `worker=<local|remote|auto>, tester=<local|remote>, workspaces=<n>` — where
  `/agent-team` runs its workers and tester (its `references/placement.md`); default: all local.
- **Remote workspaces**: `create=<cmd>; exec=<prefix>; delete=<cmd>; list=<cmd>; repo=<path>;
  prepare=<cmd>; herdr=<machine label>; desktop=<saved SSH connection>` — bash snippets with `{name}`
  for the workspace, needed when `Placement` names `remote` or `auto`. `create` returns once `exec`
  works there and `repo` is a checkout with the repo's skills, `rsync` and Claude Code (its settings
  denying `gh pr merge`), and the machine label or SSH connection is saved; `exec <cmd…>` runs a
  command there non-interactively, without a terminal, with stdin, stdout, arguments and exit status
  passed through unchanged; `prepare` readies a new worktree there. E.g., for a workspace CLI `ws`:
  `create=ws create {name} --wait; exec=ws ssh {name} --; delete=ws rm {name}; list=ws ls --json;
  repo=/workspace/<repo>; prepare=<the repo's worktree setup command>; herdr=<cluster>/{name};
  desktop=<SSH connection prefix>{name}`.
- **Capacity**: `<key>=<number>, …` — `/agent-team`'s admission thresholds and costs (its
  `references/placement.md` § Capacity); default: its defaults.
- **Review skills**: `<skill names>` — extra code-standards or audit skills every worker runs in
  `unit.sh` / layer review before opening a PR (in addition to `test-audit`, `improve-changes`,
  `deslop`, and any skills in `CLAUDE.local.md`); default: none.
```

Each value sits on one line in the repo's file; the examples above wrap only for reading. A skill missing a value asks the user once and suggests adding the line.

Repo-specific review checks live in `.agents/review-tasks/*.md`, one file per check, with `tier:`
(`low|medium|high`) and `paths:` (globs, `!` excludes) frontmatter; `/review-pr` loads the ones whose
paths the diff touches. A file named like a shared task replaces it.
