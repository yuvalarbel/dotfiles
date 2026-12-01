#!/usr/bin/env bash
# On workspace.closed, run herdr-park's own refresh so panes that vanished with the workspace are saved now.
# herdr-park keeps its state in its own plugin state dir, so point it there instead of at this plugin's.
set -u
park="$(ls -d "$HOME"/.config/herdr/plugins/github/herdr-park-*/ 2>/dev/null | head -1)"
[[ -n "$park" ]] || exit 0
export HERDR_PLUGIN_STATE_DIR="$HOME/.local/state/herdr/plugins/herdr-park"
exec "${park}herdr-park" hook refresh
