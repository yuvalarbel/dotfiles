# dotfiles

macOS (and Linux) setup managed with [chezmoi](https://chezmoi.io), in symlink mode: most files in `~` are
links into this repo, so editing them edits the repo. Optional private overlay repos add machine-specific
parts through documented slots (see [AGENTS.md](AGENTS.md)).

## New machine

```bash
sh -c "$(curl -fsLS get.chezmoi.io)" -- -b ~/.local/bin init --apply yuvalarbel
```

Linux, devcontainers, CI: `./install.sh` from a checkout (non-interactive, skips Homebrew and macOS defaults).

## Daily use

```bash
dot status        # what drifted: uncommitted edits, chezmoi diffs, new configs, brew vs Brewfile
dot pull          # pull every repo and apply
dot adopt <path> <public|act|personal>   # start tracking a file
dot push -m "…"   # leak-check, commit and push every repo with changes
```

A daily launchd job runs `dot status --notify`; new shells show a one-line notice while anything is out of sync.
In Claude Code, `/update-dotfiles` walks through the same loop and sorts each change into the right repo.

## Layout

```
home/                    chezmoi source (target: ~)
  .chezmoidata/          third-party skills list
  .chezmoiscripts/       brew bundle, macOS defaults, skills, private-repo links, launchd
  .chezmoitemplates/     tracked Claude settings keys
  modify_dot_zshrc.tmpl, dot_zshrc.d/  shell (the repo owns a marked block; installer lines stay local)
  dot_claude/, dot_agents/, dot_codex/   agent instructions, settings merge, skill links
skills/                  own skills (linked to ~/.agents/skills, and from ~/.claude/skills)
  dot_local/bin/dot      the sync CLI
Brewfile                 Homebrew packages (brew bundle)
config/karabiner/        linked whole, since Karabiner rewrites its file
install.sh               non-interactive install
```
