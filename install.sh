#!/bin/bash
# Non-interactive install from this checkout (Linux boxes, CI, devcontainers).
# A new Mac: sh -c "$(curl -fsLS get.chezmoi.io)" -- -b ~/.local/bin init --apply yuvalarbel
# Each private overlay is enabled when its repo is reachable with the current gh login,
# unless DOTFILES_ACT / DOTFILES_PERSONAL is already set (1 or 0).
set -euo pipefail
cd "$(dirname "$0")"
command -v chezmoi >/dev/null || sh -c "$(curl -fsLS get.chezmoi.io)" -- -b "$HOME/.local/bin"
export PATH="$HOME/.local/bin:$PATH"
export DOTFILES_HEADLESS="${DOTFILES_HEADLESS:-1}"
reachable() { command -v gh >/dev/null && gh repo view "yuvalarbel/$1" --json name >/dev/null 2>&1 && echo 1 || echo 0; }
export DOTFILES_ACT="${DOTFILES_ACT:-$(reachable dotfiles-act)}"
export DOTFILES_PERSONAL="${DOTFILES_PERSONAL:-$(reachable dotfiles-personal)}"
chezmoi init --apply --force --no-tty --source "$PWD"
