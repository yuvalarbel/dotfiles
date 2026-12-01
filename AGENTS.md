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
| Work or private content too sensitive for git: customer names or ids, account ids, SSO URLs, infra and security posture, agent memory | the private repo's local layer, never in git | `~/.local/share/dotfiles-local/<act\|personal>/`, same layout as the repo root |
| Secrets (passwords, tokens, keys) | none | 1Password, or `~/.zshrc.local` / `~/.gitconfig.local` |

Private repos are plain mirrors: every file under their `home/` is symlinked to the same path under `~`
by `dot link` (folders listed in `.dirlinks` are linked whole), so edits through the link are edits in the repo.
Each private repo also has a local layer outside any checkout, `~/.local/share/dotfiles-local/<name>/` (`home/`,
`.dirlinks`, `claude/settings.json`, `.leak-patterns`), linked and merged the same way but never committed. It does not
sync between machines and is backed up only by whatever backs up the disk (Time Machine).

## Slots this repo leaves for the private repos

- `~/.zshrc` sources `~/.zshrc.d/*.zsh` (public files are `1x`–`3x`; act links `50-act.zsh`, personal `60-personal.zsh`),
  then `~/.zshrc.local`.
- `~/.gitconfig` includes `~/.config/git/{act,personal}.gitconfig` and `~/.gitconfig.local`.
- `~/.claude/CLAUDE.md` imports `~/.agents/AGENTS.md` (public) and `~/.claude/work.md` (act).
- `~/.claude/settings.json` = live file ⊕ `home/.chezmoitemplates/claude-settings.json` ⊕ `dotfiles-act/claude/settings.json`
  ⊕ `~/.local/share/dotfiles-local/act/claude/settings.json` (`dot_claude/modify_private_settings.json.tmpl`; jq `*`: objects merge,
  arrays are replaced). `~/.claude-personal/settings.json` = live file ⊕ `dotfiles-personal/claude-personal/settings.json`
  ⊕ `~/.local/share/dotfiles-local/personal/claude-personal/settings.json`.
- Brewfiles: `Brewfile` here, plus each private repo's `Brewfile`.
- Skills: every skill lives in `~/.agents/skills/<name>` (read by Codex and other agents) and
  `~/.claude/skills/<name>` is a symlink to it, the same layout `npx skills` uses. Own skills: this repo's `skills/`
  or `dotfiles-act/home/.agents/skills/`. Third-party skills: only an entry in `home/.chezmoidata/skills.yaml`.
  The personal Claude account keeps its own skills in `~/.claude-personal/skills` (its `implement` differs from work's).

## Rules

- Nothing work- or private-project-specific in this repo. The pre-commit hook rejects lines matching the private
  repos' `.leak-patterns` (and the local layers'), absolute `/Users/` paths, and a work commit identity; add a pattern
  when a new private name appears. In a private repo the hook rejects the identifiers in its local layer's `.leak-patterns`.
- Files that a tool also writes (Claude `settings.json`) are merged by a `modify_` script, never added whole.
- Keep `chezmoi apply` idempotent and offline-safe: network work (brew, skills) only in `run_onchange_` scripts.
- Verify: `chezmoi diff`, `dot status`, `dot leaks`, `shellcheck` on scripts.
