#!/usr/bin/env bash
# Plan critique: the plan-critic (1) and plan-critic-2 (2) keys each read their own brief, in parallel, independently.
#   critique.sh <worktree> <round-dir> [critic numbers, default 1 2]
# Critic <n> reads <round-dir>/brief-<n>.md, else <round-dir>/brief.md, and writes critic-<n>.md.
# Prints one line per critic run: CRITIC <n> <key> STATUS ok|unavailable|subagent|failed VERDICT AGREE|OBJECT|none
# subagent: no headless engine; run that critic's brief on an opus subagent, writing critic-<n>.md.
set -uo pipefail

[ $# -ge 2 ] || { echo "usage: critique.sh <worktree> <round-dir> [critic numbers]" >&2; exit 64; }
W=$(cd "$1" && pwd) || exit 64
R=$(cd "$2" && pwd) || exit 64
shift 2
critics=${*:-1 2}
# shellcheck source=lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

key_of() { if [ "$1" = 1 ]; then echo plan-critic; else echo plan-critic-2; fi; }
brief_of() { if [ -s "$R/brief-$1.md" ]; then echo "$R/brief-$1.md"; else echo "$R/brief.md"; fi; }
verdict() { sed -nE 's/^VERDICT: (AGREE|OBJECT)[[:space:]]*$/\1/p' "$1" 2> /dev/null | tail -n 1; }

critic() {  # <n>; one retry when the reply carries no verdict
  local out=$R/critic-$1.md rc
  for _ in 1 2; do
    rm -f "$out"
    run_model "$(key_of "$1")" read-only "$W" "$(brief_of "$1")" "$out"
    rc=$?
    [ "$rc" = 3 ] && { echo unavailable > "$R/critic-$1.status"; return; }
    [ "$rc" = 4 ] && { echo subagent > "$R/critic-$1.status"; return; }
    [ "$rc" = 0 ] && [ -n "$(verdict "$out")" ] && { echo ok > "$R/critic-$1.status"; return; }
  done
  echo failed > "$R/critic-$1.status"
}

for n in $critics; do
  case $n in 1 | 2) ;; *) echo "critic numbers are 1 and 2" >&2; exit 64 ;; esac
  [ -s "$(brief_of "$n")" ] || { echo "no brief for critic $n in $R" >&2; exit 64; }
done
for n in $critics; do critic "$n" & done
wait
for n in $critics; do
  echo "CRITIC $n $(key_of "$n") STATUS $(cat "$R/critic-$n.status") VERDICT $(verdict "$R/critic-$n.md" | grep . || echo none)"
done
