# AGENTS.md

Yuval's public dotfiles: a chezmoi source (`.chezmoiroot` = `home/`, symlink mode) plus two private overlay repos,
`dotfiles-act` (work) and `dotfiles-personal` (private projects), checked out next to this one, and an untracked
local layer per overlay. `dot` (`home/dot_local/bin/executable_dot`) drives all of it; `/update-dotfiles` is the agent
workflow.

## Where things go

| Content | Goes to | Path |
|---|---|---|
| Generic shell, git, terminal, editor, macOS, Homebrew, own generic skills | this repo | `home/` in chezmoi naming, `skills/`, `Brewfile` |
| Work content that is harmless in a private git repo (directory aliases, generic settings) | `dotfiles-act` | `home/<path under ~>`, `claude/settings.json`, `Brewfile` |
| Private projects and the personal Claude/Codex accounts | `dotfiles-personal` | `home/<path under ~>`, `claude-personal/settings.json`, `Brewfile` |
| Anything dangerous, privacy-sensitive or non-compliant in git: customer names or ids, account ids, SSO URLs, internal tool and infra details, security posture, work skills, agent memory | the local layer, never committed | `~/.local/share/dotfiles-local/<act\|personal>/` (same layout as a repo root) |
| Files or lines that a tool installs or writes (Act `task local-setup`, dx, Iru/Kandji, IDE installers) | nowhere | left as they are; see "Tool-owned config" |
| Secrets (passwords, tokens, keys) | nowhere | 1Password |

Private repos and local layers are plain mirrors: every file under their `home/` is symlinked to the same path under
`~` by `dot link` (folders listed in `.dirlinks` are linked whole), so edits through a link are edits in the source.
The local layer does not sync between machines. `dot backup` uploads each local layer that has a `.backup-target`
(`<1Password account> [vault]`) to 1Password as one document; `dot status` flags a backup older than 7 days.

## Tool-owned config

Installers append to `~/.zshrc`, `~/.zprofile` and `~/.gitconfig`, so the dotfiles never own those files whole:

- `~/.zshrc` and `~/.zprofile`: the repo owns only the block between `# >>> dotfiles` markers
  (`home/modify_dot_zshrc.tmpl`, content in `home/.chezmoitemplates/`). Lines outside it are machine-local and
  untracked. Machine-only shell lines go there too.
- Git: the repo writes `~/.config/git/config`; `~/.gitconfig` stays machine-local and overrides it.
- Homebrew: a private repo's `.extra-brewfiles` lists Brewfiles other tools own (Act's local-setup); `dot status`
  counts their packages as known and never installs from them. Packages the device manager installs are left out.
- Skills that a tool manages (e.g. `~/.claude/skills/graphify`) are ignored by `dot status`.

## Slots this repo leaves for the private repos and local layers

- The `~/.zshrc` block sources `~/.zshrc.d/*.zsh`: public `1x`–`3x`, act `50-act.zsh`, act local `51-act-local.zsh`,
  personal `60-personal.zsh`.
- `~/.config/git/config` includes `~/.config/git/{act,personal}.gitconfig`.
- `~/.claude/CLAUDE.md` imports `~/.agents/AGENTS.md` (public) and `~/.claude/work.md` (act).
- `~/.claude/settings.json` = live file ⊕ `home/.chezmoitemplates/claude-settings.json` ⊕ `dotfiles-act/claude/settings.json`
  ⊕ `~/.local/share/dotfiles-local/act/claude/settings.json` (`dot_claude/modify_private_settings.json.tmpl`; jq `*`:
  objects merge, arrays are replaced). `~/.claude-personal/settings.json` = live file ⊕
  `dotfiles-personal/claude-personal/settings.json` ⊕ `~/.local/share/dotfiles-local/personal/claude-personal/settings.json`.
- Brewfiles: `Brewfile` here, plus each private repo's `Brewfile`.
- Skills:
  - Shared skills live in `~/.agents/skills/<name>` (read by Codex and other agents, including the personal accounts),
    with `~/.claude/skills/<name>` symlinked to them, the same layout `npx skills` uses. Own ones: this repo's `skills/`.
    Third-party ones: only an entry in `home/.chezmoidata/skills.yaml`.
  - Work skills stay out of `~/.agents/skills`, so personal agents never load them: they live in the act local layer
    under `home/.claude/skills/`, for work Claude only.
  - The personal Claude account keeps its skills in `~/.claude-personal/skills` (dotfiles-personal).

## Rules

- Nothing work- or private-project-specific in this repo. The pre-commit hook rejects lines matching the local layers'
  `.public-leak-patterns` (private names) and `.leak-patterns` (identifiers), absolute `/Users/` paths, and a work
  commit identity; add a pattern when a new private name appears. In a private repo the hook rejects the identifiers
  in its own local layer's `.leak-patterns`. Without the
  local layers (another machine), only gitleaks and the generic checks run.
- Files that a tool also writes are merged (`modify_`), never added whole.
- Keep `chezmoi apply` idempotent and offline-safe: network work (brew, skills) only in `run_onchange_` scripts.
- Verify: `chezmoi diff`, `dot status`, `dot leaks`, `shellcheck` on scripts.
