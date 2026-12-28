#!/usr/bin/env bash
# Print the exact kickoff prompt for an implementation worker (references/runtime.md § The start),
# so the implementation lead never hand-writes an ad-hoc prompt after compaction.
#   worker-prompt.sh <RUN> <brief-path> <starter-id> [slot]
set -euo pipefail

[ $# -ge 3 ] && [ $# -le 4 ] || { echo "usage: worker-prompt.sh <RUN> <brief-path> <starter-id> [slot]" >&2; exit 64; }
run="$1"
brief="$2"
starter="$3"
slot="${4:-}"

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(git -C "$run" rev-parse --show-toplevel 2>/dev/null || git rev-parse --show-toplevel 2>/dev/null || (cd "$script_dir/../../../.." && pwd))"
if [ -f "$repo/.agents/skills/agent-team/references/roles/worker.md" ]; then
  skill_dir="$repo/.agents/skills/agent-team"
else
  skill_dir="$(cd "$script_dir/.." && pwd)"
fi

tester=""
if [ -f "$run/roster.md" ]; then
  tester="$(awk -F'|' '
    {
      for (i = 2; i < NF; i++) {
        cell = $i
        gsub(/^[[:space:]]+|[[:space:]]+$/, "", cell)
        if (tolower(cell) == "tester" || tolower(cell) == "testing agent") {
          next_cell = $(i + 1)
          if (match(next_cell, /`[^`]+`/)) {
            print substr(next_cell, RSTART + 1, RLENGTH - 2)
            exit
          }
        }
      }
    }
  ' "$run/roster.md" || true)"
fi

msg="Read ${skill_dir}/references/roles/worker.md, then ${brief}, then ${repo}/CLAUDE.local.md if it exists (the user's private conventions; a worktree has no copy; they win over this skill's defaults). RUN=${run}. Your starter is ${starter}."
[ -n "$tester" ] && msg="${msg} Your tester is ${tester}."
[ -n "$slot" ] && msg="${msg} Slot: ${slot}."
printf '%s\n' "$msg"
