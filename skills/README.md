# Own skills

Each folder here is linked whole to `~/.agents/skills/<name>` (`home/dot_agents/skills/symlink_<name>.tmpl`), and
`~/.claude/skills/<name>` points at that (`home/dot_claude/skills/symlink_<name>`), so files a skill gains at runtime
land in this repo. Third-party skills are not copied here: list them in
`home/.chezmoidata/skills.yaml`.

## Sharing

Five agent skills work together and are meant to be shared; link each folder into the agent's skills
directory (`ln -s <this repo>/skills/<name> ~/.claude/skills/<name>`), side by side, since they find
each other by real path.

| Skill | What it does | Needs |
| --- | --- | --- |
| `implement` | `/implement <task>`: one task to review-ready PRs in one session (plan, critics, unit loop, reviews, CI, babysit) | `git`, `gh`, `node`; `codex-exec` next to it; optional `codex`, `agy`, `merge-plan` |
| `agent-team` | `/agent-team <goal>`: a team of sessions takes a multi-step plan to merged, checked PRs | the Claude desktop app or herdr, plus everything `implement` needs, linked next to it |
| `codex-exec` | One headless GPT run (`codex exec`), with a usage-limit fallback | `codex` |
| `agy-exec` | One headless Gemini run (`agy`) | `agy` |
| `merge-plan` | Merge order and review asks for a set of PRs | `gh` |

Without `codex` or `agy`, their reviewers run on Claude Opus: headless through the `claude` CLI when it
is on `PATH` (the desktop app does not put it there), otherwise as `opus` subagents of the session. Settings (commands, models, conventions)
come from the first of: the repo's `## Skill settings` in `AGENTS.md` (else `CLAUDE.md`); the setup's
`${AGENT_SKILLS_SETTINGS:-${CLAUDE_CONFIG_DIR:-$HOME/.claude}/skill-settings.md}`; the skill's default.
The keys are in `implement/references/settings.md`.
