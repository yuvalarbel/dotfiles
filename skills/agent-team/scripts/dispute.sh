#!/usr/bin/env bash
# Settle disputed review items between a reviewer and the writer side, at most two exchanges each, then
# a blind arbiter on a third model family. File in, file out; every model turn is read-only.
#   dispute.sh <worktree> <dir> <reviewer key> [--thread <codex thread id>]
# <dir>/items.md: context lines, then one block per item: `## <id>` (a letter, then letters, digits, `_` or `-`:
# `F3`, `T2`), `ISSUE: …`, `POSITION: no fix|partly — <evidence>`, and `HOLD: …` or `DECIDE: …` when the
# reviewer already answered it. A line under a field that names no field continues it.
# When the arbiter key resolves to a family a side uses (as with no `agy` installed), it still runs blind and
# fresh, and every outcome it gives says `same-family`.
# Writes <dir>/outcome.md (`<id> STANDS|OVERTURNED|DECIDE|UNSETTLED — …`) and <dir>/log.md.
# Exit 0 every item STANDS or OVERTURNED, 1 any DECIDE or UNSETTLED, 64 usage.
set -uo pipefail

usage() { echo "usage: dispute.sh <worktree> <dir> <reviewer key> [--thread <id>]" >&2; exit 64; }
[ $# = 3 ] || { [ $# = 5 ] && [ "$4" = --thread ] && [ -n "$5" ]; } || usage
W=$(cd "$1" && pwd) || exit 64
D=$(cd "$2" && pwd) || exit 64
KEY=$3 THREAD=${5:-}
unset CODEX_RESUME_THREAD
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib.sh
. "$HERE/lib.sh"
[ -s "$D/items.md" ] || { echo "$D/items.md is missing" >&2; exit 64; }
S=$D/state
rm -rf "$S" "$D"/turn-* "$D/outcome.md" "$D/log.md" "$D/log.tmp"
mkdir -p "$S"

S=$S awk '
  function bad(why) { print "items.md line " NR ": " why > "/dev/stderr"; exit 1 }
  BEGIN { s = ENVIRON["S"] }
  /^## / { id = $2; last = ""; if (id !~ /^[A-Za-z][A-Za-z0-9_-]*$/) bad("bad item id"); print id >> (s "/ids"); next }
  id == "" { print > (s "/context"); next }
  /^(ISSUE|POSITION|HOLD|DECIDE): / {
    f = tolower(substr($0, 1, index($0, ":") - 1)); v = $0; sub(/^[A-Z]+: */, "", v)
    if (v !~ /[[:alnum:]]/) bad("empty " f)
    if ((id SUBSEP f) in seen) bad("repeated " f)
    seen[id, f] = 1; last = f; print v > (s "/" id "." f); next
  }
  /^[[:space:]]*$/ { next }
  last == "" { bad("text before the first field of " id) }
  { print > (s "/" id "." last) }
' "$D/items.md" || exit 64
[ -s "$S/ids" ] || { echo "$D/items.md has no ## <id> block" >&2; exit 64; }
[ -z "$(sort -f "$S/ids" | uniq -di)" ] || { echo "$D/items.md repeats an id (case-insensitively)" >&2; exit 64; }
while read -r id; do
  [ -s "$S/$id.issue" ] && [ -s "$S/$id.position" ] || { echo "$D/items.md: $id needs ISSUE and POSITION" >&2; exit 64; }
done < "$S/ids"
touch "$S/context"

settle() { printf '%s — %s\n' "$2" "$(printf '%s' "$3" | tr '\n' ' ')" > "$S/$1.outcome"; }
unsettled() {  # <stage file suffix>: unsettled ids that reached that stage
  local id
  while read -r id; do [ -f "$S/$id.outcome" ] || [ ! -f "$S/$id.$1" ] || echo "$id"; done < "$S/ids"
}
answer() {  # <reply> <id> <words regex>: "<WORD> <text>" when every line for that id gives one word and one of them a reason
  local lines
  lines=$(sed -nE "s/^[-*[:space:]]*(\*\*)?$2(\*\*)?:?[[:space:]]+(\*\*)?($3)(\*\*)?(([[:space:]]*(:|—|–|-)[[:space:]]*|[[:space:]]+)(.*))?$/\4 \9/p" "$1" 2> /dev/null)
  [ -n "$lines" ] && [ "$(printf '%s\n' "$lines" | cut -d' ' -f1 | sort -u | wc -l)" -eq 1 ] || return 0
  printf '%s\n' "$lines" | awk '{ t = $0; sub(/^[^ ]+ /, "", t) } t ~ /[[:alnum:]]/' | head -n 1
}
family() { read -r model _ < <(model_of "$1") && echo "${model%%-*}"; }
fill() {  # <prompt>
  sed -e "s|@WORKTREE@|$(esc "$W")|g" "$HERE/prompts/$1"
  printf '\n## Context\n\n'; cat "$S/context"
}
item() {  # <id> <label:file suffix>...: the item's statements under their labels
  local id=$1 pair
  shift
  printf '\n### %s\n' "$id"
  for pair in "$@"; do [ ! -s "$S/$id.${pair#*:}" ] || printf '%s: %s\n' "${pair%%:*}" "$(cat "$S/$id.${pair#*:}")"; done
}
answers() {  # <reply> <rc> <words regex> <turn name> <ids>: "<id> <WORD> <text>" per id, UNSETTLED when it has no single valid answer
  local id a
  for id in $5; do
    a=""
    [ "$2" != 0 ] || a=$(answer "$1" "$id" "$3")
    if [ -n "$a" ]; then echo "$id $a"; else echo "$id UNSETTLED no single valid answer from the $4 (exit $2)"; fi
  done
}

ask_reviewer() {  # <exchange> <attempt> <ids>: runs one reviewer call, prints its answers
  local brief=$D/turn-$1-reviewer-$2.brief.md out=$D/turn-$1-reviewer-$2.md id rc
  { fill review-dispute.md; for id in $3; do item "$id" ISSUE:issue POSITION:position "YOUR HOLD":hold1 COUNTER:counter; done; } > "$brief"
  if [ "$2" = resumed ]; then CODEX_RESUME_THREAD=$THREAD run_model "$KEY" read-only "$W" "$brief" "$out"; else run_model "$KEY" read-only "$W" "$brief" "$out"; fi
  rc=$?
  [ "$2" = resumed ] || [ "$rc" != 0 ] || thread_started "${out%.md}.events.jsonl" > "${out%.md}.thread"
  answers "$out" "$rc" 'CONCEDE|HOLD|DECIDE' "reviewer at exchange $1" "$3"
}

reviewer_turn() {  # <exchange> <ids>: a resumed call when the reviewer is on Codex, then a fresh one for every id it left unanswered
  local model id word text missing=$2 all=$D/turn-$1-reviewer.answers
  : > "$all"
  read -r model _ < <(model_of "$KEY") || return
  if [ -n "$THREAD" ] && [[ $model == gpt-* ]]; then
    ask_reviewer "$1" resumed "$2" > "$all.resumed"
    grep -v '^[^ ]* UNSETTLED ' "$all.resumed" >> "$all"
    missing=$(sed -n 's/^\([^ ]*\) UNSETTLED .*/\1/p' "$all.resumed")
    [ -s "$all" ] || THREAD=""
  fi
  if [ -n "$missing" ]; then
    ask_reviewer "$1" fresh "$missing" >> "$all"
    [ -n "$THREAD" ] || THREAD=$(cat "$D/turn-$1-reviewer-fresh.thread" 2> /dev/null)
  fi
  while read -r id word text; do
    case $word in
      CONCEDE) settle "$id" STANDS "conceded at exchange $1: $text" ;;
      HOLD) printf '%s\n' "$text" > "$S/$id.hold$1" ;;
      DECIDE) settle "$id" DECIDE "$text" ;;
      *) settle "$id" UNSETTLED "$text" ;;
    esac
  done < "$all"
}

writer_turn() {  # <ids>
  local brief=$D/turn-writer.brief.md out=$D/turn-writer.md id word text rc
  { fill dispute-writer.md; for id in $1; do item "$id" ISSUE:issue POSITION:position HOLD:hold1; done; } > "$brief"
  run_model dispute-writer read-only "$W" "$brief" "$out"
  rc=$?
  while read -r id word text; do
    case $word in
      ACCEPT) settle "$id" OVERTURNED "accepted at exchange 2: $text" ;;
      COUNTER) printf '%s\n' "$text" > "$S/$id.counter" ;;
      DECIDE) settle "$id" DECIDE "$text" ;;
      *) settle "$id" UNSETTLED "$text" ;;
    esac
  done < <(answers "$out" "$rc" 'ACCEPT|COUNTER|DECIDE' "writer side" "$1")
}

arbiter_turn() {  # <ids>
  local brief=$D/turn-arbiter.brief.md out=$D/turn-arbiter.md id f a word text rc
  local same=""
  a=$(family arbiter)
  [ -n "$a" ] || { for id in $1; do settle "$id" UNSETTLED "no model for the arbiter key"; done; return; }
  for f in "$(family "$KEY")" "$(family dispute-writer)"; do [ "$f" != "$a" ] || same="same-family ($a, as a side): "; done
  {
    fill dispute-arbiter.md
    for id in $1; do item "$id" "CLAIM A":issue "CLAIM A, again":hold1 "CLAIM A, again":hold2 "CLAIM B":position "CLAIM B, again":counter; done
  } > "$brief"
  run_model arbiter read-only "$W" "$brief" "$out"
  rc=$?
  while read -r id word text; do
    case $word in
      A) settle "$id" OVERTURNED "${same}the arbiter found the issue holds: $text" ;;
      B) settle "$id" STANDS "${same}the arbiter found the position holds: $text" ;;
      DECIDE) settle "$id" DECIDE "$same$text" ;;
      *) settle "$id" UNSETTLED "$same$text" ;;
    esac
  done < <(answers "$out" "$rc" 'A|B|DECIDE' arbiter "$1")
}

ids=""
while read -r id; do
  if [ -s "$S/$id.decide" ]; then settle "$id" DECIDE "$(cat "$S/$id.decide")"
  elif [ -f "$S/$id.hold" ]; then mv "$S/$id.hold" "$S/$id.hold1"
  else ids+="$id"$'\n'
  fi
done < "$S/ids"
[ -z "$ids" ] || reviewer_turn 1 "$ids"
ids=$(unsettled hold1)
[ -z "$ids" ] || writer_turn "$ids"
ids=$(unsettled counter)
[ -z "$ids" ] || reviewer_turn 2 "$ids"
ids=$(unsettled hold2)
[ -z "$ids" ] || arbiter_turn "$ids"

rc=0
: > "$D/outcome.tmp"
: > "$D/log.tmp"
while read -r id; do
  [ -f "$S/$id.outcome" ] || settle "$id" UNSETTLED "no turn settled it"
  o=$(cat "$S/$id.outcome")
  echo "$id $o" >> "$D/outcome.tmp"
  case $o in DECIDE* | UNSETTLED*) rc=1 ;; esac
  {
    printf '### %s\n' "$id"
    for f in issue position hold1 counter hold2; do [ ! -s "$S/$id.$f" ] || printf -- '- %s: %s\n' "$f" "$(cat "$S/$id.$f")"; done
    printf -- '- outcome: %s %s\n\n' "$id" "$o"
  } >> "$D/log.tmp"
done < "$S/ids"
mv -f "$D/log.tmp" "$D/log.md"
mv -f "$D/outcome.tmp" "$D/outcome.md"
exit "$rc"
