#!/usr/bin/env bash
# Link a worker's worktree to its run, so the scripts it runs add run-board events (references/run-board.md).
#   link.sh <worktree> <RUN> <step id>
# Writes <worktree>/.agent-team/run (line 1 RUN, line 2 the step id), git-excluded.
set -euo pipefail

[ $# -eq 3 ] || { echo "usage: link.sh <worktree> <RUN> <step id>" >&2; exit 64; }
W=$(cd "$1" && pwd)
RUN_DIR=$(cd "$2" && pwd)
STEP=$3
[ -f "$RUN_DIR/kickoff.md" ] || { echo "link.sh: $RUN_DIR is not a run directory" >&2; exit 64; }
[[ $STEP =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || { echo "link.sh: bad step id $STEP" >&2; exit 64; }
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib.sh
. "$HERE/lib.sh"
workdir
printf '%s\n%s\n' "$RUN_DIR" "$STEP" > "$W/.agent-team/run.tmp.$$"
mv -f "$W/.agent-team/run.tmp.$$" "$W/.agent-team/run"
