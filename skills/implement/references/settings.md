# Settings

The skills never name a repo's commands or paths. Every value comes from the first of:

1. **The repo**: the `## Skill settings` section of its `AGENTS.md` (or `CLAUDE.md` when there is no
   `AGENTS.md`); lines elsewhere in the file are ignored;
2. **The setup**: the whole file `${AGENT_SKILLS_SETTINGS:-${CLAUDE_CONFIG_DIR:-$HOME/.claude}/skill-settings.md}`,
   so each Claude setup (work, personal) keeps its own;
3. **The default** below.

Both use the same line format, one setting per line:

```markdown
## Skill settings

- **Verify**: `make check`
- **Test related**: `npx vitest related --run {files}`
```

Scripts read them with `setting <Name> [default]` in `scripts/lib.sh`; `codex-exec`'s `run.sh` has its own
copy for the two Codex keys. A session reads them the same way, once, at its start.

| Key | Value | Default |
| --- | --- | --- |
| `Verify` | The checks to run on changed code before pushing or merging (e.g. `pnpm turbo run build typecheck test --filter=...[origin/main]`, `cargo test`, `make check`) | none: ask |
| `Format` | The formatter, run when CI or a reviewer flags formatting | none |
| `Install` | Reinstall dependencies after a lockfile or manifest change (e.g. `pnpm install --no-frozen-lockfile`) | none: after a merge that changes dependencies, `merge.sh` says it skipped this |
| `Test related` | A command with `{files}` (the unit's changed files, shell-quoted) that runs the tests related to them, after a unit's own test passes | the `Verify` command; neither set: skipped, and the unit's summary says so |
| `Heavy runs` | Where suites, builds and long jobs run when too heavy for a laptop (a remote box, a CI job) | locally |
| `Codex fallback` | `codex exec` args, shell-quoted, retried once when Codex hits the plan's usage limit (e.g. `--profile work -m gpt-6.1-sol`) | none: the run exits 3 |
| `Codex env unset` | Space-separated env var names `run.sh` unsets before starting Codex (e.g. a proxy URL the Claude setup exports) | none |
| `Writer` | `opus` or `neon`: who writes each unit | `opus` |
| `Models` | `<key>=<model>[:<effort>], …`: overrides of [`models.md`](models.md) | none |
| `Tracker` | `none`, `github` (GitHub issues) or `linear` (only when a Linear tool or skill is installed) | `none` |
| `Ticket URL` | The issue link for a ticket id, with `{id}` | none |
| `PR template` | Path to the repo's PR body format | `.github/pull_request_template.md` when present, else Summary / Why / Testing |
| `Conventions` | A file path (absolute, `~/…`, or relative to the repo root) or inline text: rules every writer, reviewer and session must follow (commit attribution, comment rules) | none |
| `Runtime` | `agent-team` only: `claude-desktop` or `herdr`, the session runtime | the desktop app's session tools → `claude-desktop`; else `HERDR_ENV=1` → `herdr`; else agent-team stops |
| `Prod verify` | `agent-team` only: how to check a merged change in prod (a command, a runbook path, or read-only tools to use). Set, it adds the prod monitor role | none: no monitor |

**A missing value the task needs** (most often `Verify`): ask the user once, and suggest the exact line
for the setup file, or for the repo's `AGENTS.md` when the value is the repo's own.

`Conventions` exists because Codex, Gemini and fresh sessions don't load private files such as
`CLAUDE.local.md` or an agent's memory. The scripts append it to every writer and reviewer brief.

**Accounts** are the CLIs' own business. A setup that needs a different Codex account sets `CODEX_HOME`
in that setup's Claude `settings.json` `env`; child processes inherit it. Agy uses its own login.
