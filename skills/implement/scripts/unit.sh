#!/usr/bin/env bash
# One implement unit, a round at a time. The writer (the caller spawns it) works from brief-<n>.md
# and writes result-<n>.md; `check` then runs the test, the gates and the reviewers (references/models.md).
#   unit.sh <worktree> <unit-dir> start [rounds]   rounds default to 3; writes brief-1.md
#   unit.sh <worktree> <unit-dir> check <round>    after the writer; writes brief-<round+1>.md on NEXT
# <unit-dir>/spec.md describes the unit; its TEST: and COMMIT: lines drive the checks.
# After TEST passes, the gate runs the `Test related` setting on the unit's files ({files}), else `Verify`,
# else nothing (said in the summary).
# Only BLOCKING findings (a bug, an unmet acceptance item, a test gap hiding a named defect) or a failing
# test start another round. ADVISORY findings go to <unit-dir>/../advisory.md.
# With a COMMIT: line, check commits the unit's own files once the test passes and no round follows.
# Each call ends by writing <unit-dir>/summary.md, whose first line carries the status.
# Exit 0 converged, 1 next round, 2 not converged, 3 no writer result, 4 reviewer failed,
# 5 test infrastructure failed, 6 commit failed, 7 a reviewer needs an opus subagent (no headless engine), 64 usage.
set -uo pipefail

W=$(cd "$1" && pwd) || exit 64
U=$(cd "$2" && pwd) || exit 64
MODE=${3:-}
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib.sh
. "$HERE/lib.sh"
UNIT=$(basename "$U")
ADVISORY=$(dirname "$U")/advisory.md
SLOTS=${AGENT_TEAM_GATE_SLOTS:-2}
SLOT_DIR=${TMPDIR:-/tmp}/agent-team-gate-slots
spec_line() { sed -n "s/^$1: *//p" "$U/spec.md" | head -n 1; }
TEST=$(spec_line TEST)
SUBJECT=$(spec_line COMMIT)
FILES_SPEC=$(spec_line Files | tr ',' ' ' | sed 's/^ *none *$//')
PRIMARY=$(git -C "$W" worktree list --porcelain | sed -n '1s/^worktree //p')
[ -n "$TEST" ] || { echo "$U/spec.md has no TEST: line" >&2; exit 64; }
workdir

log() { echo "- $(date -u +%FT%TZ) unit $UNIT: $*" >> "$W/.agent-team/progress.md"; }

fill() {  # <template> <round>
  sed -e "s|@WORKTREE@|$(esc "$W")|g" -e "s|@PRIMARY@|$(esc "$PRIMARY")|g" -e "s|@UNITDIR@|$(esc "$U")|g" \
    -e "s|@BASE@|$BASE|g" -e "s|@ROUND@|$2|g" -e "s|@PREV@|$(($2 - 1))|g" -e "s|@ROUNDS@|$MAX|g" \
    -e "s|@LAST@|${LAST:-}|g" "$HERE/prompts/$1"
}

brief() {  # <round> [findings file]
  {
    fill writer.md "$1"
    conventions_section
    printf '\n## Unit\n\n'; cat "$U/spec.md"
    if [ -n "${2:-}" ]; then printf '\n## Findings\n\n'; cat "$2"; fi
  } > "$U/brief-$1.md"
}

foreign() {  # drop files dirty before the unit, and mise.lock unless the spec names it
  if grep -qF mise.lock "$U/spec.md"; then grep -vxF -f "$U/dirty-at-start"; else grep -vxF -f "$U/dirty-at-start" | grep -vE '(^|/)mise\.lock$'; fi
}
conventions_section() {
  local text
  text=$(conventions)
  [ -z "$text" ] || printf '\n## Conventions\n\n%s\n' "$text"
}

owned() {  # keep the paths the spec's Files: line covers (exact, a directory, or a glob); all with no Files: line
  local f tok
  if [ -z "$FILES_SPEC" ]; then cat; return; fi
  set -f
  while IFS= read -r f; do
    for tok in $FILES_SPEC; do
      # shellcheck disable=SC2053
      if [ "$f" = "$tok" ] || [[ $f == "${tok%/}"/* ]] || [[ $f == $tok ]]; then echo "$f"; break; fi
    done
  done
  set +f
}

new_files() { new_files_all | foreign; }
unit_files() { { git -C "$W" diff --name-only --no-renames "$BASE" | foreign; new_files; } | owned | sort -u; }
left_alone() { { git -C "$W" diff --name-only "$BASE"; new_files_all; } | sort -u | grep -vxF -f <(unit_files); }
new_files_all() { git -C "$W" ls-files --others --exclude-standard | grep -v '^\.agent-team/'; }

slot_take() {
  mkdir -p "$SLOT_DIR"
  while :; do
    for i in $(seq 1 "$SLOTS"); do
      if mkdir "$SLOT_DIR/$i" 2> /dev/null; then
        echo $$ > "$SLOT_DIR/$i/pid.tmp" && mv "$SLOT_DIR/$i/pid.tmp" "$SLOT_DIR/$i/pid"
        SLOT=$SLOT_DIR/$i
        return
      fi
      pid=$(cat "$SLOT_DIR/$i/pid" 2> /dev/null) && [ -n "$pid" ] && ! kill -0 "$pid" 2> /dev/null && rm -rf "${SLOT_DIR:?}/$i"
    done
    sleep 10
  done
}
slot_free() { [ -z "${SLOT:-}" ] || rm -rf "$SLOT"; SLOT=; }
trap slot_free EXIT

CRASH='worker exited unexpectedly|ERR_IPC_CHANNEL_CLOSED|heap out of memory|Timeout starting (forks|threads) runner|Worker terminated|ENOMEM|Killed: 9'

run_test() {  # <round>; one retry when the runner, not the code, crashed
  local log=$U/test-$1.log
  for try in 1 2; do
    slot_take
    (cd "$W" && bash -c "$TEST") > "$log" 2>&1
    test_rc=$?
    slot_free
    [ "$test_rc" -ne 0 ] && grep -qiE "$CRASH" "$log" || return 0
    [ "$try" = 2 ] || sleep "${AGENT_TEAM_INFRA_WAIT:-60}"
  done
  test_rc=infra
}

gates() {  # <round>: the tests related to the unit's files
  local cmd files quoted f
  cmd=$(setting 'Test related')
  [ -n "$cmd" ] || cmd=$(setting Verify)
  if [ -z "$cmd" ]; then
    echo "RELATED SKIPPED (no Test related or Verify setting)"
    return
  fi
  files=$(unit_files)
  quoted=""
  while IFS= read -r f; do [ -z "$f" ] || quoted+=" $(printf '%q' "$f")"; done <<< "$files"
  case $cmd in *'{files}'*)
    [ -n "$quoted" ] || { echo "RELATED SKIPPED (the unit changed no files for {files})"; return; } ;;
  esac
  cmd=${cmd//\{files\}/${quoted# }}
  echo "## related: $cmd"
  if ! (cd "$W" && bash -c "$cmd") > "$U/related.log" 2>&1; then
    if grep -qiE "$CRASH" "$U/related.log"; then echo "RUNNER CRASHED"; else echo "RELATED TESTS FAILED"; fi
    tail -n 40 "$U/related.log"
    return
  fi
  echo "RELATED PASSED"
  tail -n 10 "$U/related.log"
}

size_of() {  # <round>: lines the unit adds and deletes, its new files counted in full
  local add del f
  read -r add del < <(awk '/^(\+\+\+|---) /{ next } /^\+/{ a++ } /^-/{ d++ } END { print a + 0, d + 0 }' "$U/diff-$1.patch")
  while IFS= read -r f; do [ -f "$W/$f" ] && add=$((add + $(wc -l < "$W/$f"))); done < <(new_files | owned)
  echo "$add $del"
}

size_note() {  # <round>: the SIZE line, GREW when review rounds added a quarter more than round 1 (and 10+ lines)
  local a d a1 d1
  [ -s "$U/size-$1" ] || return 0
  read -r a d < "$U/size-$1"
  printf 'SIZE +%s -%s' "$a" "$d"
  if [ "$1" != 1 ] && [ -s "$U/size-1" ]; then
    read -r a1 d1 < "$U/size-1"
    printf ' (round 1: +%s -%s)' "$a1" "$d1"
    [ $((a + d)) -le $(((a1 + d1) * 5 / 4 + 10)) ] || printf ' GREW'
  fi
  echo
}

last_thread() {  # <round>: the latest earlier round with a correctness review on Codex, and its thread id
  local r ev id model
  read -r model _ < <(model_of correctness) || return 1
  case $model in gpt-*) ;; *) return 1 ;; esac
  for ((r = $1 - 1; r >= 1; r--)); do
    ev=$U/review-correctness-$r.events.jsonl
    [ -f "$ev" ] && [ -s "$U/review-correctness-$r.md" ] || continue
    [ ! -f "${ev%.jsonl}.limit.jsonl" ] || return 1
    id=$(sed -nE 's/.*"type":"thread\.started","thread_id":"([^"]+)".*/\1/p' "$ev" | head -n 1)
    [ -n "$id" ] && { echo "$r $id"; return 0; }
    return 1
  done
  return 1
}

run_reviewer() {  # <role> <models.md key> <round>; one retry when the reply has no verdict
  local out=$U/review-$1-$3.md rc
  [ -f "$U/review-$1-$3.subagent" ] && [ -n "$(verdict "$1" "$3")" ] && return 0
  if [ -s "$U/review-$1-$3.resume.md" ] && [ -n "${THREAD:-}" ]; then
    rm -f "$out"
    CODEX_RESUME_THREAD=$THREAD run_model "$2" read-only "$W" "$U/review-$1-$3.resume.md" "$out" &&
      [ -n "$(verdict "$1" "$3")" ] && { touch "$U/review-$1-$3.resumed"; return 0; }
    mv -f "$out" "${out%.md}.resume-failed.md" 2> /dev/null
  fi
  for _ in 1 2; do
    rm -f "$out"
    run_model "$2" read-only "$W" "$U/review-$1-$3.brief.md" "$out"
    rc=$?
    [ "$rc" = 4 ] && { touch "$U/review-$1-$3.subagent"; echo subagent > "$U/review-$1-$3.status"; return; }
    [ "$rc" = 3 ] && { mv -f "$out" "${out%.md}.failed.md" 2> /dev/null; echo unavailable > "$U/review-$1-$3.status"; return; }
    [ "$rc" = 0 ] && [ -n "$(verdict "$1" "$3")" ] && return 0
    grep -qiE 'content[_ ]filter|invalid_prompt|flagged' "${out%.md}.events.jsonl" "$out" 2> /dev/null && break
  done
  mv -f "$out" "${out%.md}.failed.md" 2> /dev/null
}

verdict() {
  if [ -f "$U/review-$1-$2.status" ]; then cat "$U/review-$1-$2.status"; return; fi
  sed -nE 's/^VERDICT: (CLEAN|CHANGES)[[:space:]]*$/\1/p' "$U/review-$1-$2.md" 2> /dev/null | tail -n 1
}

review() {  # <round>; round 1 runs both reviewers, later rounds only correctness
  local n=$1 role roles=correctness standards_key=standards
  [ "$n" = 1 ] && roles="correctness standards"
  [ "$(setting Writer)" = neon ] && standards_key=standards-alt
  rm -f "$U"/review-*-"$n".status "$U"/review-*-"$n".failed.md
  : > "$U/diff-$n.patch"
  [ -z "$(unit_files)" ] || unit_files | tr '\n' '\0' | xargs -0 git -C "$W" diff "$BASE" -- > "$U/diff-$n.patch"
  new_files > "$U/new-$n.txt"
  size_of "$n" > "$U/size-$n"
  rm -f "$U/review-correctness-$n.resume.md" "$U/review-correctness-$n.resumed"
  THREAD="" LAST=""
  [ "$n" = 1 ] || read -r LAST THREAD < <(last_thread "$n")
  for role in $roles; do
    {
      fill "review-$role.md" "$n"
      conventions_section
      printf '\n## Unit\n\n'; cat "$U/spec.md"
      size_section "$n"
      printf "\n## Writer's report\n\n"; cat "$U/result-$n.md"
    } > "$U/review-$role-$n.brief.md"
  done
  if [ -n "$THREAD" ]; then
    { fill review-correctness-resume.md "$n"; size_section "$n"; printf "\n## Writer's report\n\n"; cat "$U/result-$n.md"; } \
      > "$U/review-correctness-$n.resume.md"
  fi
  run_reviewer correctness correctness "$n" &
  [ "$n" = 1 ] && run_reviewer standards "$standards_key" "$n" &
  wait
  [ ! -f "$U/review-correctness-$n.resumed" ] || resumed=$LAST
  v_correctness=$(verdict correctness "$n")
  if [ "$n" = 1 ]; then v_standards=$(verdict standards "$n"); else v_standards=skipped; fi
}

size_section() {  # <round>
  [ "$1" != 1 ] && [ -s "$U/size-1" ] || return 0
  printf '\n## Size\n\n%s\n' "$(size_note "$1")"
}

open_ids() {  # <round>: the BLOCKING findings with an id that the round before left open
  grep -E '^BLOCKING F[0-9]+ ' "$U/findings-$(($1 - 1)).md" 2> /dev/null
}

ledger() {  # <round>: its BLOCKING findings, each with an id; an open id the reviewer neither resolved nor repeated stays open
  local last id rest line
  last=$(cat "$U"/findings-*.md 2> /dev/null | sed -nE 's/^BLOCKING F([0-9]+) .*/\1/p' | sort -n | tail -n 1)
  last=${last:-0}
  while IFS= read -r line; do
    if [[ $line =~ ^BLOCKING\ F[0-9]+\  ]]; then echo "$line"; else last=$((last + 1)); echo "BLOCKING F$last ${line#BLOCKING }"; fi
  done < <(findings_of BLOCKING "$1")
  while read -r _ id rest; do
    grep -qE "^[-*[:space:]]*(\*\*)?($id(\*\*)?:? +RESOLVED|BLOCKING(\*\*)?:? +$id )" "$U/review-correctness-$1.md" 2> /dev/null ||
      echo "BLOCKING $id (not checked in round $1) $rest"
  done < <(open_ids "$1")
}

tagged() {  # <kind> <files...>: finding lines of that kind, list and bold markers stripped
  local kind=$1
  shift
  cat "$@" 2> /dev/null | sed -nE "s/^[-*[:space:]]*(\*\*)?$kind(\*\*)?:?[[:space:]]+/$kind /p"
}
findings_of() { tagged "$1" "$U/review-correctness-$2.md" "$U/review-standards-$2.md"; }

untagged_changes() {  # <round>: a reviewer that said CHANGES but tagged no finding
  local role
  for role in correctness standards; do
    [ "$(verdict "$role" "$1")" = CHANGES ] || continue
    [ -n "$(tagged BLOCKING "$U/review-$role-$1.md")$(tagged ADVISORY "$U/review-$role-$1.md")" ] || echo "$role"
  done
}

commit_unit() {
  local files
  files=$(unit_files)
  [ -n "$SUBJECT" ] && [ -n "$files" ] || return 0
  for _ in 1 2; do
    printf '%s\n' "$files" | tr '\n' '\0' | git -C "$W" add -A --pathspec-from-file=- --pathspec-file-nul > "$U/commit.log" 2>&1 &&
      printf '%s\n' "$files" | tr '\n' '\0' | git -C "$W" commit -q --only -m "$SUBJECT" --pathspec-from-file=- --pathspec-file-nul \
        >> "$U/commit.log" 2>&1 && { committed=$(git -C "$W" rev-parse --short HEAD); return 0; }
  done
  committed=failed
}

summarize() {  # <status> <round> [detail]
  local tst blocking advisory
  case ${test_rc:-} in
    '') tst="not-run" ;;
    0) tst=pass ;;
    related) tst="fail:related" ;;
    infra) tst="fail:infra" ;;
    *) tst="fail:$test_rc" ;;
  esac
  blocking=$(cat "${findings:-/dev/null}" 2> /dev/null | grep -c '^BLOCKING')
  advisory=$(findings_of ADVISORY "$2" | wc -l | tr -d ' ')
  {
    echo "UNIT $UNIT  STATUS $1  ROUND $2/$MAX  TEST $tst  BLOCKING $blocking  ADVISORY $advisory  COMMIT ${committed:-none}"
    [ -z "${3:-}" ] || echo "$3"
    echo "REVIEW correctness=${v_correctness:-none} standards=${v_standards:-none}${resumed:+ (correctness resumed its round-$resumed thread)}"
    size_note "$2"
    sed -n 's/^RELATED SKIPPED (\(.*\))$/RELATED skipped: \1/p' "$U/gates-$2.log" 2> /dev/null
    case $tst in
      pass | not-run) ;;
      fail:related) echo "TEST_LOG $U/gates-$2.log" ;;
      fail:infra) if [ -s "$U/gates-$2.log" ]; then echo "TEST_LOG $U/gates-$2.log"; else echo "TEST_LOG $U/test-$2.log"; fi ;;
      *) echo "TEST_LOG $U/test-$2.log" ;;
    esac
    if [ "$1" = CONVERGED ] || [ "$1" = NOT_CONVERGED ] || [ "$1" = COMMIT_FAILED ]; then
      echo "FILES"
      unit_files | sed 's/^/  /'
      [ -z "$(left_alone)" ] || { echo "LEFT_ALONE (not the unit's; not staged, not reverted)"; left_alone | sed 's/^/  /'; }
    fi
    if { [ "$1" = NOT_CONVERGED ] || [ "$1" = COMMIT_FAILED ]; } && [ -s "${findings:-}" ]; then
      echo "OPEN"
      head -n 40 "$findings"
      [ "$(wc -l < "$findings")" -le 40 ] || echo "(more in $findings)"
    fi
    if [ "$1" = CONVERGED ] || [ "$1" = NOT_CONVERGED ]; then
      [ -s "$U/result-$2.md" ] && sed -n '/^DECISIONS:/,$p' "$U/result-$2.md"
    fi
  } > "$U/summary.md"
  log "$1 at round $2"
}

case $MODE in
  start)
    echo "${4:-3}" > "$U/rounds"
    git -C "$W" rev-parse HEAD > "$U/base"
    { git -C "$W" diff --name-only HEAD; git -C "$W" ls-files --others --exclude-standard | grep -v '^\.agent-team/'; } | sort -u > "$U/dirty-at-start"
    MAX=$(cat "$U/rounds") BASE=$(cat "$U/base")
    brief 1
    summarize NEXT 0 "BRIEF $U/brief-1.md"
    exit 1
    ;;
  check)
    n=${4:?usage: unit.sh <worktree> <unit-dir> check <round>}
    [ -s "$U/base" ] && [ -s "$U/rounds" ] || { echo "run start first" >&2; exit 64; }
    MAX=$(cat "$U/rounds") BASE=$(cat "$U/base")
    [ -f "$U/dirty-at-start" ] || : > "$U/dirty-at-start"
    ;;
  *) echo "usage: unit.sh <worktree> <unit-dir> start [rounds] | check <round>" >&2; exit 64 ;;
esac

test_rc="" v_correctness="" v_standards="" committed="" resumed=""
findings=$U/findings-$n.md
rm -f "$findings" "$U/gates-$n.log"
[ -s "$U/result-$n.md" ] || { summarize NO_RESULT "$n" "The writer left no $U/result-$n.md."; exit 3; }

finish() {  # <status> <exit>: commit when the test passes and no round follows
  [ "${test_rc:-}" != 0 ] || commit_unit
  if [ "${committed:-}" = failed ]; then
    summarize COMMIT_FAILED "$n" "INSPECT $U/commit.log"
    exit 6
  fi
  summarize "$1" "$n"
  exit "$2"
}

next() {  # <reason>: brief the next round, or stop at the cap
  log "round $n: $1"
  if [ "$n" -lt "$MAX" ]; then
    brief $((n + 1)) "$findings"
    summarize NEXT "$n" "BRIEF $U/brief-$((n + 1)).md"
    exit 1
  fi
  finish NOT_CONVERGED 2
}

run_test "$n"
if [ "$test_rc" = infra ]; then
  summarize INFRA_FAILED "$n" "INSPECT $U/test-$n.log (the test runner crashed twice; fix the machine, then rerun check)"
  exit 5
fi
if [ "$test_rc" -ne 0 ]; then
  { echo "BLOCKING \`$TEST\` exits $test_rc; full output in $U/test-$n.log. Its last lines:"; echo '```'; tail -n 30 "$U/test-$n.log"; echo '```'; open_ids "$n"; } > "$findings"
  next "test failed (exit $test_rc)"
fi

slot_take
gates "$n" > "$U/gates-$n.log" 2>&1
slot_free
if grep -q '^RUNNER CRASHED' "$U/gates-$n.log"; then
  test_rc=infra
  summarize INFRA_FAILED "$n" "INSPECT $U/gates-$n.log (the related-test runner crashed; fix the machine, then rerun check)"
  exit 5
fi
if grep -q '^RELATED TESTS FAILED' "$U/gates-$n.log"; then
  test_rc=related
  { echo "BLOCKING Tests related to the changed files fail:"; echo '```'; sed -n '/^RELATED TESTS FAILED/,$p' "$U/gates-$n.log"; echo '```'; open_ids "$n"; } > "$findings"
  next "related tests failed"
fi

review "$n"
if [ "$v_correctness" = subagent ] || [ "$v_standards" = subagent ]; then
  {
    echo "No headless engine for a reviewer (codex, agy and claude are missing). For each line, spawn an opus"
    echo "subagent prompted \"Read <brief> and follow it exactly; write your whole reply to <reply>.\", then rerun check $n."
    for role in correctness standards; do
      [ "$(verdict "$role" "$n")" = subagent ] && echo "SUBAGENT $U/review-$role-$n.brief.md -> $U/review-$role-$n.md"
    done
  } > "$U/subagents.txt"
  summarize NEEDS_SUBAGENT "$n" "$(cat "$U/subagents.txt")"
  exit 7
fi
untagged=$(untagged_changes "$n")
if [ -n "$untagged" ]; then
  for role in $untagged; do mv -f "$U/review-$role-$n.md" "$U/review-$role-$n.failed.md"; done
  v_correctness=$(verdict correctness "$n")
  [ "$n" = 1 ] && v_standards=$(verdict standards "$n")
  summarize REVIEWER_FAILED "$n" "INSPECT $U/review-*-$n.failed.md: VERDICT CHANGES with no BLOCKING or ADVISORY line (${untagged//$'\n'/ })"
  exit 4
fi
if [ -z "$v_correctness" ] || [ -z "$v_standards" ]; then
  summarize REVIEWER_FAILED "$n" "INSPECT $U/review-*-$n.failed.md and any $U/review-*-$n.events.jsonl"
  exit 4
fi
if [ -n "$(findings_of ADVISORY "$n")" ]; then
  { echo "## $UNIT round $n"; findings_of ADVISORY "$n" | sed 's/^ADVISORY /- /'; echo; } >> "$ADVISORY"
fi
ledger "$n" > "$findings"
if [ -s "$findings" ]; then
  next "test passed, $(wc -l < "$findings" | tr -d ' ') blocking"
fi
log "round $n: test passed, no blocking findings"
finish CONVERGED 0
