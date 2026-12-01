# AGENTS.md

Yuval's public dotfiles: a chezmoi source (`.chezmoiroot` = `home/`) plus two private overlay repos,
`dotfiles-act` (work) and `dotfiles-personal` (private projects), checked out next to this one.
`dot` (`home/dot_local/bin/executable_dot`) drives all three; `/update-dotfiles` is the agent workflow.

## Where things go

| Content | Repo | Path |
|---|---|---|
| Generic shell, git, terminal, editor, macOS, Homebrew, own generic skills | this repo | `home/` in chezmoi naming |
| Anything about Act: aliases, AWS/k8s profiles, work skills, work agent rules, work settings keys | `dotfiles-act` | `home/<path under ~>`, `claude/settings.json`, `Brewfile` |
| Private projects and the personal Claude/Codex accounts | `dotfiles-personal` | `home/<path under ~>`, `claude-personal/settings.json`, `Brewfile` |
| Secrets (passwords, tokens, keys) | none | `~/.zshrc.local`, `~/.gitconfig.local`, or 1Password |

Private repos are plain mirrors: every file under their `home/` is symlinked to the same path under `~`
by `dot link`, so edits through the link are edits in the repo.

## Slots this repo leaves for the private repos

- `~/.zshrc` sources `~/.zshrc.d/*.zsh` (public files are `1x`–`3x`; act links `50-act.zsh`, personal `60-personal.zsh`),
  then `~/.zshrc.local`.
- `~/.gitconfig` includes `~/.config/git/{act,personal}.gitconfig` and `~/.gitconfig.local`.
- `~/.claude/CLAUDE.md` imports `~/.agents/AGENTS.md` (public) and `~/.claude/work.md` (act).
- `~/.claude/settings.json` = live file ⊕ `home/.chezmoitemplates/claude-settings.json` ⊕ `dotfiles-act/claude/settings.json`
  (`dot_claude/modify_settings.json.tmpl`; jq `*`: objects merge, arrays are replaced).
  `~/.claude-personal/settings.json` = live file ⊕ `dotfiles-personal/claude-personal/settings.json`.
- Brewfiles: `Brewfile` here, plus each private repo's `Brewfile`.
- Skills: own skills as files under `~/.claude/skills/<name>/` in whichever repo owns them; third-party skills
  only as entries in `home/.chezmoidata/skills.yaml` (installed by `npx skills`).

## Rules

- Nothing work- or private-project-specific in this repo. The pre-commit hook rejects lines matching the private
  repos' `.leak-patterns`; add a pattern there when a new private name appears.
- Files that a tool also writes (Claude `settings.json`) are merged by a `modify_` script, never added whole.
- Keep `chezmoi apply` idempotent and offline-safe: network work (brew, skills) only in `run_onchange_` scripts.
- Verify: `chezmoi diff`, `dot status`, `dot leaks`, `shellcheck` on scripts.
