#!/usr/bin/env bash
# One Codex run, brief on stdin.
#   run.sh <model> <effort> <sandbox> <worktree> <brief> <result> [codex exec args]
# Settings (`Codex fallback`, `Codex env unset`) come from the repo's `## Skill settings` in AGENTS.md
# (else CLAUDE.md), then the setup's skill-settings.md.
# Exit 3: usage limit hit, with no Codex fallback or on the fallback too.
# CODEX_RESUME_THREAD=<thread id> continues that thread with the brief instead of starting one; a resumed
# run gets no fallback, so a usage limit exits 3.
set -uo pipefail

model=$1 effort=$2 sandbox=$3 worktree=$4 brief=$5 result=$6
shift 6
events="${result%.md}.events.jsonl"
root=$(git -C "$worktree" rev-parse --show-toplevel 2> /dev/null || echo "$worktree")

value_of() {  # <name>: `- **<name>**: `<value>`` on stdin
  # shellcheck disable=SC2016
  sed -n "s/^- \*\*$1\*\*: \`\([^\`]*\)\`.*/\1/p" | head -n 1
}

setting() {  # <name>: the repo's `## Skill settings`, else the setup file
  local file=$root/AGENTS.md value
  [ -f "$file" ] || file=$root/CLAUDE.md
  value=$(awk '/^## /{ on = ($0 ~ /^## Skill settings[[:space:]]*$/); next } on' "$file" 2> /dev/null | value_of "$1")
  [ -n "$value" ] || value=$(value_of "$1" 2> /dev/null < "${AGENT_SKILLS_SETTINGS:-${CLAUDE_CONFIG_DIR:-$HOME/.claude}/skill-settings.md}")
  echo "$value"
}

words() {  # <string>: its shell words, quotes honored, no globbing, NUL-separated
  [ -n "${1// /}" ] || return 0
  printf '%s' "$1" | xargs printf '%s\0'
}

limit_hit() {  # <events>: a usage-limit error in the error events or non-JSON output, not in file contents
  { grep -vE '^[[:space:]]*\{' "$1"; grep -E '"type":"(error|turn\.failed)"' "$1"; } 2> /dev/null \
    | grep -iE 'usage_limit_reached|usagelimitexceeded|usage limit|try again at' > /dev/null
}

unset_args=()
while IFS= read -r -d '' name; do unset_args+=(-u "$name"); done < <(words "$(setting 'Codex env unset')")

resume=()
[ -z "${CODEX_RESUME_THREAD:-}" ] || resume=(resume "$CODEX_RESUME_THREAD")

run() {
  env ${unset_args[@]+"${unset_args[@]}"} \
    codex exec "$@" -c check_for_update_on_startup=false --sandbox "$sandbox" -C "$worktree" \
    --json -o "$result" ${resume[@]+"${resume[@]}"} - < "$brief" > "$events" 2>&1
}

run -m "$model" -c "model_reasoning_effort=\"$effort\"" "$@"
rc=$?
[ "$rc" -eq 0 ] && exit 0
limit_hit "$events" || exit "$rc"
[ "${#resume[@]}" -eq 0 ] || exit 3

fallback=()
while IFS= read -r -d '' arg; do fallback+=("$arg"); done < <(words "$(setting 'Codex fallback')")
[ "${#fallback[@]}" -gt 0 ] || exit 3

echo "fallback: ${fallback[*]}" >&2
mv "$events" "${events%.jsonl}.limit.jsonl"
run "${fallback[@]}" -c "model_reasoning_effort=\"$effort\"" "$@"
rc=$?
[ "$rc" -eq 0 ] && exit 0
limit_hit "$events" && exit 3
exit "$rc"
