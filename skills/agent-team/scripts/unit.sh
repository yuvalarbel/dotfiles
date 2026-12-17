#!/usr/bin/env bash
# One agent-team unit, a round at a time. The writer (the caller spawns it) works from brief-<n>.md
# and writes result-<n>.md; `check` then runs the test, the gates and the reviewers (references/models.md).
#   unit.sh <worktree> <unit-dir> start [rounds]   rounds default to 3; writes brief-1.md
#   unit.sh <worktree> <unit-dir> check <round>    after the writer; writes brief-<round+1>.md on NEXT
# <unit-dir>/spec.md describes the unit; its TEST:, PACKAGES: and COMMIT: lines drive the checks.
# Only BLOCKING findings (a bug, an unmet acceptance item, a test gap hiding a named defect) or a failing
# test start another round. ADVISORY findings go to <unit-dir>/../advisory.md. Mutation runs in round 1,
# when the gate tools (crapper, dryer, mutator) are installed.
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
spec_line() { sed -n "s/^$1: *//p" "$U/spec.md" | head -n 1; }
TEST=$(spec_line TEST)
PACKAGES=$(spec_line PACKAGES | sed 's/^none$//')
SUBJECT=$(spec_line COMMIT)
FILES_SPEC=$(spec_line Files | tr ',' ' ' | sed 's/^ *none *$//')
PRIMARY=$(git -C "$W" worktree list --porcelain | sed -n '1s/^worktree //p')
[ -n "$TEST" ] || { echo "$U/spec.md has no TEST: line" >&2; exit 64; }
workdir

log() { echo "- $(date -u +%FT%TZ) unit $UNIT: $*" >> "$W/.agent-team/progress.md"; event unit "$*" unit="$UNIT" round="${n:-0}" open="$(sed -nE 's/^BLOCKING (F[0-9]+) .*/\1/p' "${findings:-/dev/null}" 2> /dev/null | paste -sd, -)"; }

fill() {  # <template> <round>
  sed -e "s|@WORKTREE@|$(esc "$W")|g" -e "s|@PRIMARY@|$(esc "$PRIMARY")|g" -e "s|@UNITDIR@|$(esc "$U")|g" \
    -e "s|@BASE@|$BASE|g" -e "s|@ROUND@|$2|g" -e "s|@PREV@|$(($2 - 1))|g" -e "s|@ROUNDS@|$MAX|g" \
    -e "s|@LAST@|${LAST:-}|g" "$HERE/prompts/$1"
}

brief() {  # <round> [findings file]
  {
    fill writer.md "$1"
    printf '\n## Unit\n\n'; cat "$U/spec.md"
    if [ -n "${2:-}" ]; then printf '\n## Findings\n\n'; cat "$2"; fi
  } > "$U/brief-$1.md"
}

foreign() {  # drop files dirty before the unit, and mise.lock unless the spec names it
  if grep -qF mise.lock "$U/spec.md"; then grep -vxF -f "$U/dirty-at-start"; else grep -vxF -f "$U/dirty-at-start" | grep -vE '(^|/)mise\.lock$'; fi
}
new_files() { new_files_all | foreign; }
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
unit_files() { { git -C "$W" diff --name-only --no-renames "$BASE" | foreign; new_files; } | owned | sort -u; }
left_alone() { { git -C "$W" diff --name-only "$BASE"; new_files_all; } | sort -u | grep -vxF -f <(unit_files); }
new_files_all() { git -C "$W" ls-files --others --exclude-standard | grep -v '^\.agent-team/'; }

gate_slots() {  # the test gate's shared slots: AGENT_TEAM_GATE_SLOTS, else 2 without a Capacity setting, else empty (Capacity's)
  local slots=${AGENT_TEAM_GATE_SLOTS:-}
  [ -n "$slots" ] || [ -n "$(setting Capacity)" ] || slots=2
  printf '%s\n' "$slots"
}
admitted() {  # <log> <command…>: from the worktree, once admit.sh finds the machine room for a test run
  local log=$1
  shift
  (cd "$W" && AGENT_TEAM_GATE_SLOTS=$(gate_slots) bash "$HERE/admit.sh" test -- "$@") > "$log" 2>&1
}
ran_with() {  # <log> concurrency|workers: what admit.sh ran the command with, a number or `default`
  local line
  line=$(grep -m 1 -E '^ADMIT test concurrency=[^ ]+ workers=[^ ]+$' "$1") || return 0
  case $2 in
    concurrency) line=${line#*concurrency=}; echo "${line%% *}" ;;
    *) echo "${line##*workers=}" ;;
  esac
}
lower() {  # <n, n% or default>: half of it, at least 1; 1 when the tool chose (default), whose own limit is unknown here
  case $1 in '' | default) echo 1 ;; *) halve "$1" ;; esac
}
smaller() {  # <next> <ran>: the next limit is below the one that ran
  case $2 in '' | default) [ "${1%\%}" != default ] ;; *) [ "$(workers_of "$1")" -lt "$(workers_of "$2")" ] ;; esac
}

halve() {  # <n or n%>: half, at least 1 (or 1%)
  local v=${1%\%}
  [[ $v =~ ^[0-9]{1,6}$ ]] || v=2
  v=$((10#$v / 2 > 0 ? 10#$v / 2 : 1))
  case $1 in *%) echo "$v%" ;; *) echo "$v" ;; esac
}
workers_of() {  # <n or n%>: a worker count (vitest reads VITEST_MAX_WORKERS as a whole number)
  local v=${1%\%} cpus
  [[ $v =~ ^[0-9]{1,6}$ ]] || { echo 1; return; }
  v=$((10#$v))
  case $1 in
    *%) cpus=$(getconf _NPROCESSORS_ONLN 2> /dev/null || echo 2); v=$((cpus * v / 100)) ;;
  esac
  echo $((v > 0 ? v : 1))
}
tree_id() {  # HEAD plus the unit's own changes (unit_files), as a git tree id: what COMMIT would commit; 1 when git fails
  local d t changed others files=()
  changed=$(git -C "$W" diff --name-only --no-renames "$BASE") || return 1
  others=$(git -C "$W" ls-files --others --exclude-standard) || return 1
  d=$(mktemp -d) || return 1
  while IFS= read -r t; do [ -z "$t" ] || files+=("$t"); done < <({ printf '%s\n' "$changed" | foreign; printf '%s\n' "$others" | grep -v '^\.agent-team/' | foreign; } | sed '/^$/d' | owned | sort -u)
  t=$(export GIT_INDEX_FILE=$d/index
    git -C "$W" read-tree HEAD && { [ ${#files[@]} = 0 ] || git -C "$W" add -A -- "${files[@]}"; } && git -C "$W" write-tree) || t=""
  rm -rf "$d"
  [[ $t =~ ^[0-9a-f]{40,64}$ ]] || return 1
  echo "$t"
}
test_key() { printf '%s' "$TEST" | git hash-object --stdin | cut -c1-12; }
external() {  # <round>: take an off-machine result for this tree and TEST when one was written (sets test_rc)
  local f=$U/test-$1.external line rc tree crash="" log=$U/test-$1.external.log tries=$U/test-$1.tries
  [ -f "$f" ] || return 1
  tree=$(tree_id) || return 1
  IFS= read -r line < "$f" || true
  rc=$(printf '%s\n' "$line" | sed -nE "s/^tree=$tree test=$(test_key) exit=([0-9]{1,3})\$/\1/p")
  if [ -z "$rc" ] || [ "$rc" -gt 255 ]; then
    mv -f "$f" "$f.stale"
    return 1
  fi
  { echo "(result written off this machine)"; tail -n +2 "$f"; } > "$log"
  ln -sfn "${log##*/}" "$U/test-$1.log"
  test_rc=$rc
  if [ "$rc" != 0 ] && crashed "$rc" "$log"; then test_rc=infra crash=" crashed"; fi
  { grep -v '^TRY off-machine' "$tries" 2> /dev/null; echo "TRY off-machine exit=$rc$crash $log"; } > "$tries.tmp"
  mv -f "$tries.tmp" "$tries"
}

CRASH='worker exited unexpectedly|ERR_IPC_CHANNEL_CLOSED|heap out of memory|Timeout starting (forks|threads) runner|Worker terminated|ENOMEM|Killed: 9|[0-9]+ Killed|signal SIGKILL|signal: killed'
crashed() { [ "$1" = 137 ] || grep -qiE "$CRASH" "$2"; }

try() {  # <round> <k> [<concurrency> <workers>]: TEST into test-<round>.try<k>.log (test-<round>.log links the latest), one TRY line
  local log=$U/test-$1.try$2.log crash=""
  if [ -n "${3:-}" ]; then
    TURBO_CONCURRENCY=$3 AGENT_TEAM_CONCURRENCY=$3 VITEST_MAX_WORKERS=$(workers_of "$4") admitted "$log" bash -c "$TEST"
  else
    admitted "$log" bash -c "$TEST"
  fi
  test_rc=$?
  ln -sfn "${log##*/}" "$U/test-$1.log"
  [ "$test_rc" = 0 ] || ! crashed "$test_rc" "$log" || crash=" crashed"
  echo "TRY $2 here concurrency=$(ran_with "$log" concurrency) workers=$(ran_with "$log" workers) exit=$test_rc$crash $log" >> "$U/test-$1.tries"
  [ -z "$crash" ]
}

base_test_fails() {  # 0 when TEST also fails on BASE with the same exit code (cached by BASE+TEST)
  local tmp rc cache f
  cache=$U/base-test-ok.$BASE-$(test_key)
  [ ! -f "$cache" ] || return 1
  ! grep -q '^TRY off-machine' "$U/test-$1.tries" 2> /dev/null || return 1
  for f in node_modules .venv venv vendor; do [ ! -d "$W/$f" ] || return 1; done
  while IFS= read -r f; do
    [ -n "$f" ] && [[ $TEST == *"$f"* ]] && return 1
  done < <(new_files)
  tmp=$(mktemp -d) || return 1
  if ! git -C "$W" worktree add --quiet --detach "$tmp" "$BASE" 2> /dev/null; then
    rm -rf "$tmp"
    return 1
  fi
  (cd "$tmp" && bash -c "$TEST") > "$U/test-base.log" 2>&1
  rc=$?
  git -C "$W" worktree remove --force "$tmp" 2> /dev/null || { rm -rf "$tmp"; git -C "$W" worktree prune 2> /dev/null || true; }
  if [ "$rc" -eq 0 ]; then
    touch "$cache"
    return 1
  fi
  [ "$rc" -eq "$test_rc" ]
}

run_test() {  # <round>; one retry at half the crashed try's concurrency and workers, when that is smaller (each try keeps its log)
  local c w n v
  external "$1" && return 0
  : > "$U/test-$1.tries"
  try "$1" 1 && return 0
  c=$(ran_with "$U/test-$1.try1.log" concurrency) w=$(ran_with "$U/test-$1.try1.log" workers)
  n=$(lower "$c") v=$(lower "$w")
  if smaller "$n" "$c" || smaller "$v" "$w"; then
    sleep "${AGENT_TEAM_INFRA_WAIT:-60}"
    try "$1" 2 "$n" "$v" && return 0
  fi
  test_rc=infra
}

gates() {  # <round>
  local files pkg src srcs rc slots
  files=$(unit_files) slots=$(gate_slots)
  for pkg in $PACKAGES; do
    if [ "$pkg" = . ]; then src=$files; else src=$(printf '%s\n' "$files" | sed -n "s|^$pkg/||p"); fi
    src=$(printf '%s\n' "$src" | grep -E '^src/.*\.tsx?$' | grep -Ev '\.(test|spec)\.tsx?$')
    [ -n "$src" ] || continue
    IFS=$'\n' read -r -d '' -a srcs <<< "$src" || true
    echo "## $pkg"
    (
      cd "$W/$pkg" || exit
      AGENT_TEAM_GATE_SLOTS=$slots bash "$HERE/admit.sh" test -- bash -c 'exec pnpm exec vitest related --run ${VITEST_MAX_WORKERS:+--maxWorkers "$VITEST_MAX_WORKERS"} --coverage --coverage.reporter=lcov "$@"' vitest "${srcs[@]}" > "$U/related.log" 2>&1
      rc=$?
      if [ "$rc" -ne 0 ]; then
        if crashed "$rc" "$U/related.log"; then echo "RUNNER CRASHED in $pkg (exit $rc, workers $(w=$(ran_with "$U/related.log" workers); echo "${w:-default}"))"; else echo "RELATED TESTS FAILED in $pkg"; fi
        tail -n 40 "$U/related.log"
        exit
      fi
      [ "$1" = 1 ] || { rm -rf .metrics target coverage; exit; }
      if command -v crapper > /dev/null; then
        echo "### crapper"
        crapper --use-existing-coverage src 2>&1
        echo "(exit $?)"
      fi
      if command -v dryer > /dev/null; then
        echo "### dryer"
        dryer --threshold 0.8 src 2>&1
        echo "(exit $?)"
      fi
      if command -v mutator > /dev/null; then
        for f in "${srcs[@]}"; do
          echo "### mutator $f"
          AGENT_TEAM_GATE_SLOTS=$slots bash "$HERE/admit.sh" test -- mutator --use-existing-coverage --test-command "pnpm exec vitest related --run ${srcs[*]}" "$f" 2>&1
          echo "(exit $?)"
        done
      fi
      rm -rf .metrics target coverage
    )
  done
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
  [ "$(setting Writer)" = neon ] && command -v agy > /dev/null && standards_key=standards-alt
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

round_thread() {  # <round>: the Codex thread of the round's correctness review
  local id
  [ ! -f "$U/review-correctness-$1.events.limit.jsonl" ] || return 0
  id=$(thread_started "$U/review-correctness-$1.events.jsonl")
  [ -n "$id" ] || { [ -f "$U/review-correctness-$1.resumed" ] && id=${THREAD:-}; }
  echo "$id"
}

dispute() {  # <round>: dispute.sh on the round's held rebuttals; STANDS and recorded DECIDE ids leave findings-<round>.md
  local n=$1 d=$U/dispute-$1 id rebuttal kind hold decide drop=() thread=()
  case $v_correctness in CLEAN | CHANGES) ;; *) return 0 ;; esac
  while IFS=$'\t' read -r id rebuttal; do
    grep -qE "^BLOCKING $id " "$findings" || continue
    grep -qE "^BLOCKING $id " "$U/findings-$((n - 1)).md" || continue
    ! grep -qx "## $id" "$d/items.md" 2> /dev/null || continue
    mkdir -p "$d"
    [ -s "$d/items.md" ] || printf 'The change: %s (against %s); new files listed in %s. The unit, with the plan and rules its Context names: %s.\n' \
      "$U/diff-$n.patch" "$BASE" "$U/new-$n.txt" "$U/spec.md" > "$d/items.md"
    {
      kind="no fix"
      [[ $rebuttal != PARTLY* && $rebuttal != \*\*PARTLY* ]] || kind=partly
      printf '\n## %s\nISSUE: %s\nPOSITION: %s — %s\n' "$id" "$(grep -m 1 -E "^BLOCKING $id " "$U/findings-$((n - 1)).md" | sed "s/^BLOCKING $id //")" "$kind" "$rebuttal"
      hold=$(tagged BLOCKING "$U/review-correctness-$n.md" | grep -m 1 -E "^BLOCKING $id " | sed "s/^BLOCKING $id //")
      decide=$(tagged "$id" "$U/review-correctness-$n.md" | sed -nE "s/^$id (\*\*)?DECIDE(\*\*)?([[:space:]]*(—|–|-|:)[[:space:]]*|[[:space:]]+)(.*[[:alnum:]].*)$/\5/p")
      if [ -n "$hold" ]; then printf 'HOLD: %s\n' "$hold"
      elif [ -n "$decide" ] && [ "$(printf '%s\n' "$decide" | wc -l)" -eq 1 ]; then printf 'DECIDE: %s\n' "$decide"
      fi
    } >> "$d/items.md"
  done < <(awk '/^TRIAGE:/{ on = 1 } /^(LEFT|DECISIONS|EXCEPTIONS):/{ on = 0 } on' "$U/result-$n.md" |
    sed -nE 's/^[-*[:space:]]*(TRIAGE:[[:space:]]*)?(\*\*)?(F[0-9]+)(\*\*)?([[:space:]]|—|–|-|:)+((\*\*)?(REBUTTED(\*\*)?:.*[[:alnum:]]|PARTLY(\*\*)?:.*[[:alnum:]].*;[[:space:]]*(\*\*)?REBUTTED(\*\*)?:.*[[:alnum:]]).*)$/\3'$'\t''\6/p')
  [ -s "$d/items.md" ] || return 0
  id=$(round_thread "$n")
  [ -z "$id" ] || thread=(--thread "$id")
  bash "$HERE/dispute.sh" "$W" "$d" correctness ${thread[@]+"${thread[@]}"} 2> "$d/stderr"
  [ "$?" != 64 ] || log "round $n: dispute rejected items.md ($(head -n 1 "$d/stderr")); its ids stay BLOCKING"
  [ -s "$d/outcome.md" ] || return 0
  dispute_record
  while read -r id rebuttal; do
    case $rebuttal in
      STANDS*) drop+=("$id") ;;
      DECIDE*) ! grep -q "^$id DECIDE " "$U/decide.md" || drop+=("$id") ;;
    esac
  done < "$d/outcome.md"
  [ "${#drop[@]}" -eq 0 ] || { grep -vE "^BLOCKING ($(IFS='|'; echo "${drop[*]}")) " "$findings" > "$findings.tmp"; mv -f "$findings.tmp" "$findings"; }
}

dispute_record() {  # writes disputes.md and decide.md
  local d
  for d in "$U"/dispute-*/; do
    [ -s "$d/outcome.md" ] || continue
    printf '## round %s\n\n' "$(basename "$d" | sed 's/^dispute-//')"; cat "$d/log.md"
  done > "$U/disputes.md.tmp"
  cat "$U"/dispute-*/outcome.md 2> /dev/null | grep -E '^[^ ]+ DECIDE ' > "$U/decide.md.tmp"
  mv -f "$U/disputes.md.tmp" "$U/disputes.md"
  mv -f "$U/decide.md.tmp" "$U/decide.md"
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
  local tst blocking advisory decide
  case ${test_rc:-} in
    '') tst="not-run" ;;
    0) tst=pass ;;
    related) tst="fail:related" ;;
    infra) tst="fail:infra" ;;
    base_infra) tst="fail:base" ;;
    *) tst="fail:$test_rc" ;;
  esac
  blocking=$(cat "${findings:-/dev/null}" 2> /dev/null | grep -c '^BLOCKING')
  decide=$(grep -c . "$U/decide.md" 2> /dev/null | sed 's/^0$//')
  advisory=$(findings_of ADVISORY "$2" | wc -l | tr -d ' ')
  {
    echo "UNIT $UNIT  STATUS $1  ROUND $2/$MAX  TEST $tst  BLOCKING $blocking  ADVISORY $advisory  COMMIT ${committed:-none}${decide:+  DECIDE $decide}"
    [ -z "${3:-}" ] || echo "$3"
    if [ -n "${test_rc:-}" ] && [ -s "$U/test-$2.tries" ] && { [ "$(wc -l < "$U/test-$2.tries")" -gt 1 ] || grep -q ' crashed ' "$U/test-$2.tries"; }; then
      cat "$U/test-$2.tries"
    fi
    echo "REVIEW correctness=${v_correctness:-none} standards=${v_standards:-none}${resumed:+ (correctness resumed its round-$resumed thread)}"
    [ ! -s "$U/dispute-$2/outcome.md" ] || sed 's/^/DISPUTE /' "$U/dispute-$2/outcome.md"
    [ -z "$decide" ] || sed 's/^/DECIDE /' "$U/decide.md"
    size_note "$2"
    case $tst in
      pass | not-run) ;;
      fail:related) echo "TEST_LOG $U/gates-$2.log" ;;
      fail:infra) if [ -s "$U/gates-$2.log" ]; then echo "TEST_LOG $U/gates-$2.log"; else echo "TEST_LOG $U/test-$2.log"; fi ;;
      fail:base) echo "TEST_LOG $U/test-base.log" ;;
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
rm -rf "$U/dispute-$n"
dispute_record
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

ROUTE="references/placement.md § Out of memory"
if [ -n "${VITEST_MAX_WORKERS:-}" ]; then
  VITEST_MAX_WORKERS=$(workers_of "$VITEST_MAX_WORKERS")
  export VITEST_MAX_WORKERS
fi
run_test "$n"
if [ "$test_rc" = infra ]; then
  if grep -q '^TRY off-machine' "$U/test-$n.tries"; then
    summarize INFRA_FAILED "$n" "The test runner crashed on every try (TRY lines), off this machine too: stop ($ROUTE)"
  elif tree=$(tree_id); then
    summarize INFRA_FAILED "$n" "The test runner crashed on every try (TRY lines). TREE $tree TEST_KEY $(test_key): run TEST off this machine on that tree and write $U/test-$n.external, or stop ($ROUTE)"
  else
    summarize INFRA_FAILED "$n" "The test runner crashed on every try (TRY lines), and git could not compute the unit's tree: stop ($ROUTE)"
  fi
  exit 5
fi
if [ "$test_rc" -ne 0 ]; then
  if base_test_fails "$n"; then
    test_rc=base_infra
    summarize INFRA_FAILED "$n" "TEST also fails on base $BASE (see $U/test-base.log): fix TEST in spec.md and rerun check, or escalate a broken base"
    exit 5
  fi
  { echo "BLOCKING \`$TEST\` exits $test_rc; full output in $U/test-$n.log. Its last lines:"; echo '```'; tail -n 30 "$U/test-$n.log"; echo '```'; open_ids "$n"; } > "$findings"
  next "test failed (exit $test_rc)"
fi

crash_workers() { sed -nE 's/^RUNNER CRASHED in .*, workers ([^)]*)\)$/\1/p' "$1" | head -n 1; }  # <gates log>
gates "$n" > "$U/gates-$n.log" 2>&1
if grep -q '^RUNNER CRASHED' "$U/gates-$n.log"; then
  w1=$(crash_workers "$U/gates-$n.log")
  w1=${w1:-default} v=$(lower "$w1")
  mv -f "$U/gates-$n.log" "$U/gates-$n.try1.log"
  tries="$U/gates-$n.try1.log (workers $w1)"
  if ! smaller "$v" "$w1"; then
    echo "RUNNER CRASHED at workers $w1, the fewest" > "$U/gates-$n.log"
  else
    sleep "${AGENT_TEAM_INFRA_WAIT:-60}"
    VITEST_MAX_WORKERS=$(workers_of "$v") gates "$n" > "$U/gates-$n.log" 2>&1
    tries="$tries and $U/gates-$n.log (workers $(crash_workers "$U/gates-$n.log"))"
  fi
fi
if grep -q '^RUNNER CRASHED' "$U/gates-$n.log"; then
  test_rc=infra
  summarize INFRA_FAILED "$n" "INSPECT $tries: vitest crashed on every try: stop ($ROUTE)"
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
[ "$n" = 1 ] || dispute "$n"
if [ -s "$findings" ]; then
  next "test passed, $(wc -l < "$findings" | tr -d ' ') blocking"
fi
log "round $n: test passed, no blocking findings"
finish CONVERGED 0
