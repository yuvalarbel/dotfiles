#!/usr/bin/env bash
# One Gemini run through the Antigravity CLI, per /agy-exec.
#   agy.sh <model> read-only|workspace-write <worktree> <brief> <result>
# Relative paths resolve against the caller's directory, as in codex-exec's run.sh.
# Exit 3: agy is not installed.
set -uo pipefail

abs() { case $1 in /*) echo "$1" ;; *) echo "$PWD/$1" ;; esac; }
model=$1 access=$2 worktree=$3 brief=$(abs "$4") result=$(abs "$5")
command -v agy > /dev/null || { echo "agy not installed" > "$result"; exit 3; }
mode=plan
[ "$access" = workspace-write ] && mode=accept-edits
cd "$worktree" || exit 64
agy --model "$model" --mode "$mode" --dangerously-skip-permissions --disable-slash-commands -p "$(cat "$brief")" \
  --output-format text < /dev/null > "$result" 2>&1
