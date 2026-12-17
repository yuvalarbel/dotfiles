#!/usr/bin/env bash
# Keeps each remote role's copy of RUN in step with the root's RUN (references/placement.md § The RUN mirror).
# Runs on the root's machine only; the remote side needs nothing but rsync (3.x, or macOS's openrsync: both need
# --remove-source-files and --link-dest).
#   mirror.sh <RUN> add <name> <workspace> [--slot <slot>] [--wake <herdr machine label>] <owned pattern…>
#       proves rsync over the workspace's exec prefix, pushes once, registers the role, ensures the loop; prints mirror=<path>.
#       Each add gets a fresh remote directory (<name>-<generation>), so nothing of an earlier registration reaches it;
#       a name still registered exits 64 (remove it first)
#   mirror.sh <RUN> sync            one pull and push for every registered role; exit 1 when one failed (then don't send)
#   mirror.sh <RUN> ensure          starts the loop in the background unless it runs
#   mirror.sh <RUN> loop            syncs every AGENT_TEAM_MIRROR_INTERVAL seconds (30) while a role is registered
#   mirror.sh <RUN> remove <name> [--force]   after the role is closed: a last pull, its unread inbox messages back to the
#       root's inbox (for a replacement), then unregisters it (exit 1 when that fails); a release (.go) not yet consumed is
#       dropped. --force skips the pull and the return, for a workspace the provider deleted
# <name> is the role's id (its herdr name, else the step id or `tester`); names, workspaces and slots match
# [A-Za-z0-9][A-Za-z0-9._-]*. Owned patterns are rsync patterns anchored at RUN (`/steps/S3/worker.md`): the files the
# remote role writes whole. Pull takes them (a file the role deleted is deleted on the root too; symlinks are skipped),
# the role's append parts (applied first, each once, only to skill-feedback.md and steps/<id>/evidence.md) and its
# outgoing messages; push sends the rest, then delivers the role's inbox and its slot's .go. mirrors/<name>.ok is
# touched after each good pull.
set -euo pipefail

SELF=$(cd "$(dirname "$(readlink "${BASH_SOURCE[0]}" || echo "${BASH_SOURCE[0]}")")" && pwd)/mirror.sh
HERE=$(dirname "$SELF")

if [ "$(basename "$0")" = rsh ]; then  # rsync's remote shell, through a link with no spaces: rsh <host> <command…>
  shift
  exec bash "$HERE/remote.sh" -C "$AGENT_TEAM_RSH_REPO" exec "$AGENT_TEAM_RSH_WS" -- "$@"
fi
unset W
# shellcheck source=lib.sh
. "$HERE/lib.sh"

usage() { echo "usage: mirror.sh <RUN> add <name> <workspace> [--slot <slot>] [--wake <label>] <pattern…> | sync | ensure | loop | remove <name> [--force]" >&2; exit 64; }
[ $# -ge 2 ] || usage
RUN=$(cd "$1" && pwd)
MODE=$2
shift 2
REPO=$(git -C "$RUN" rev-parse --show-toplevel)
[ ! -f "$RUN/setup.md" ] || export AGENT_TEAM_SETUP=$RUN/setup.md
REG=$RUN/mirrors
INTERVAL=${AGENT_TEAM_MIRROR_INTERVAL:-30}
RSH=${AGENT_TEAM_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/agent-team}/rsh
case $RSH in *[[:space:]]*) echo "mirror.sh: $RSH has a space; set AGENT_TEAM_STATE to a path without one" >&2; exit 64 ;; esac
mkdir -p "$(dirname "$RSH")"
[ "$(readlink "$RSH" 2> /dev/null)" = "$SELF" ] || { ln -sfn "$SELF" "$RSH.$$" && mv -f "$RSH.$$" "$RSH"; }

log() { echo "$(date -u +%FT%TZ) $*" >> "$RUN/.mirror.log"; }
field() { sed -n "s/^$2=//p" "$REG/$1.env" | head -n 1; }
owns() { field "$1" owns | tr ' ' '\n' | sed '/^$/d'; }  # <name>: its owned patterns, one per line (never glob-expanded)
rs() {  # <workspace> <rsync args…>
  AGENT_TEAM_RSH_REPO=$REPO AGENT_TEAM_RSH_WS=$1 rsync -a --timeout=60 -e "$RSH" "${@:2}" 8>&- 9>&-
}

wake() {  # <name> <machine label, empty for this machine> <inbox path>
  local m=()
  command -v herdr > /dev/null || return 0
  [ -z "$2" ] || m=(--machine "$2")
  (exec 8>&- 9>&-
    herdr "${m[@]+"${m[@]}"}" agent wait "$1" --until idle --until "done" > /dev/null 2>&1 &&
    herdr "${m[@]+"${m[@]}"}" agent prompt "$1" "New message in $3/." > /dev/null 2>&1) &
}

push() {  # <name> [state]; 1 when it failed. Deliveries are batched before the state push, so each arrives after the state
  # it follows; with `state`, only the state goes.
  local name=$1 ws path slot label p f ex out sent=""
  ws=$(field "$name" workspace) path=$(field "$name" path) slot=$(field "$name" slot) label=$(field "$name" wake)
  out=$RUN/.outgoing/$name
  mkdir -p "$out/inbox" "$out/slots" || return 1
  [ "${2:-}" = state ] || for f in "$RUN/inbox/$name"/*.md; do [ -e "$f" ] && { mv "$f" "$out/inbox/" || return 1; }; done
  if [ "${2:-}" != state ] && [ -n "$slot" ] && [ -f "$RUN/slots/$slot.go" ]; then mv "$RUN/slots/$slot.go" "$out/slots/" || return 1; fi
  ex=(--exclude=/inbox/ --exclude=/.append/ --exclude=/.incoming/ --exclude=/.outgoing/ --exclude=/mirrors/
    --exclude='/.mirror*' --exclude='/slots/*.go' --exclude='*.tmp' --exclude='*.mutex')
  while read -r p; do
    ex+=(--exclude="$p")
    while p=${p%/*}; [ -n "$p" ]; do ex+=(--filter="P $p/"); done
  done < <(owns "$name")
  rs "$ws" --delete "${ex[@]}" "$RUN/" "x:$path/" || { log "push $name failed"; return 1; }
  [ "${2:-}" != state ] || return 0
  if [ -n "$(ls "$out/inbox")" ]; then
    rs "$ws" --remove-source-files "$out/inbox/" "x:$path/inbox/$name/" || { log "deliver inbox $name failed"; return 1; }
    sent=1
  fi
  if [ -n "$(ls "$out/slots")" ]; then
    rs "$ws" --remove-source-files "$out/slots/" "x:$path/slots/" || { log "deliver slot $slot failed"; return 1; }
  fi
  [ -z "$sent" ] || [ -z "$label" ] || wake "$name" "$label" "$path/inbox/$name"
}

pull() {  # <name>; 1 when any step failed. Messages are staged first and published last, after what they follow.
  local name=$1 ws path p in=() stage
  ws=$(field "$name" workspace) path=$(field "$name" path)
  while read -r p; do in+=(--include="$p"); done < <(owns "$name")
  stage=$RUN/.incoming/$name
  mkdir -p "$stage/inbox" "$stage/append" "$stage/owned" || return 1
  rs "$ws" --no-links --remove-source-files -m --exclude="/$name/" --include='/*/' --include='/*/*.md' --exclude='*' \
    "x:$path/inbox/" "$stage/inbox/" 2> /dev/null || { log "pull messages $name failed"; return 1; }
  rs "$ws" --no-links --remove-source-files --exclude='*.tmp' "x:$path/.append/" "$stage/append/" 2> /dev/null ||
    { log "pull appends $name failed"; return 1; }
  apply_appends "$name" || return 1
  rm -rf "$stage/owned.new" && mkdir -p "$stage/owned.new" || return 1
  rs "$ws" --no-links -m --link-dest="$stage/owned" --exclude='*.tmp' --include='*/' "${in[@]+"${in[@]}"}" --exclude='*' \
    "x:$path/" "$stage/owned.new/" 2> /dev/null || { log "pull $name failed"; return 1; }
  rm -rf "$stage/owned" && mv "$stage/owned.new" "$stage/owned" || return 1
  apply_owned "$name" || { log "apply owned files of $name failed"; return 1; }
  publish "$name" || return 1
  touch "$REG/$name.ok"
}

inside() {  # <path relative to RUN>: no component of it is a symlink
  local p=$RUN c parts=()
  IFS=/ read -r -a parts <<< "$1"
  for c in "${parts[@]}"; do
    p=$p/$c
    [ ! -L "$p" ] || return 1
  done
}

listing() {  # <dir>: its files, relative, sorted; a name with a newline is left out (never deleted)
  local f
  (cd "$1" && find . -type f -print0 | while IFS= read -r -d '' f; do
    f=${f#./}
    if [[ $f != *$'\n'* ]]; then printf '%s\n' "$f"; fi
  done | LC_ALL=C sort)
}

apply_owned() {  # <name>: the staged owned files onto the root's RUN; those gone since the last apply are deleted there
  local stage=$RUN/.incoming/$1 f
  listing "$stage/owned" > "$stage/owned.list.tmp" || return 1
  if [ -f "$stage/owned.list" ]; then
    while IFS= read -r f; do
      { [ -n "$f" ] && inside "$f"; } || { log "kept $f: a symlink on its path"; continue; }
      rm -f "${RUN:?}/$f" || return 1
    done < <(LC_ALL=C comm -23 "$stage/owned.list" "$stage/owned.list.tmp")
  fi
  rsync -a --no-links "$stage/owned/" "$RUN/" 8>&- 9>&- || return 1
  mv -f "$stage/owned.list.tmp" "$stage/owned.list"
}

apply_appends() {  # <name>: staged parts (<epoch>-<pid+random>-<path, / as %>), each applied once, onto the root's files
  local f base rest id rel
  for f in "$RUN/.incoming/$1"/append/*; do
    [ -f "$f" ] && [ ! -L "$f" ] || continue
    base=$(basename "$f")
    rest=${base#*-}
    id=$1-${base%%-*}-${rest%%-*}
    rel=${rest#*-}
    rel=${rel//%//}
    if [[ $id =~ ^[A-Za-z0-9._-]+$ ]] && [[ $rel =~ ^(skill-feedback\.md|steps/[A-Za-z0-9][A-Za-z0-9._-]*/evidence\.md)$ ]] &&
      [[ $rel != *..* ]]; then
      AGENT_TEAM_APPEND_ID=$id bash "$HERE/append.sh" "$RUN" "$rel" < "$f" || { log "apply $f failed"; return 1; }
    else
      log "dropped $f: a part is <epoch>-<id>-<path>, and a remote role appends only to skill-feedback.md and steps/<id>/evidence.md"
    fi
    rm -f "${f:?}" || return 1
  done
}

publish() {  # <name>: staged messages, into the root's inboxes
  local f t label
  label=$(field "$1" wake)
  for f in "$RUN/.incoming/$1"/inbox/*/*.md; do
    [ -e "$f" ] || continue
    t=$(basename "$(dirname "$f")")
    if ! name_ok "$t" || [ -L "$f" ] || ! inside "inbox/$t"; then log "dropped $f: bad recipient"; rm -f "${f:?}"; continue; fi
    { mkdir -p "$RUN/inbox/$t" && mv "$f" "$RUN/inbox/$t/"; } || { log "publish $f failed"; return 1; }
    if [ ! -f "$REG/$t.env" ] && [ -n "$label" ]; then wake "$t" "" "$RUN/inbox/$t"; fi
  done
}

unqueue() {  # <name> [drop]: deliveries batched for it go back where its starter can see them; with drop, its release is dropped
  local f out=$RUN/.outgoing/$1 slot
  slot=$(field "$1" slot)
  for f in "$out"/inbox/*; do [ ! -e "$f" ] || { mkdir -p "$RUN/inbox/$1" && mv "$f" "$RUN/inbox/$1/"; } || return 1; done
  for f in "$out"/slots/*; do [ ! -e "$f" ] || [ -z "$slot" ] || mv "$f" "$RUN/slots/" || return 1; done
  if [ -n "${2:-}" ] && [ -n "$slot" ] && [ -f "$RUN/slots/$slot.go" ]; then
    rm -f "$RUN/slots/$slot.go" || return 1
    log "dropped $slot.go with $1's registration: a replacement waits for a new release"
  fi
}

seed() {  # <name>: the role's owned files as the root last saw them (a replacement resumes from them), staged as the last pull
  local ws path p in=() stage=$RUN/.incoming/$1
  ws=$(field "$1" workspace) path=$(field "$1" path)
  while read -r p; do in+=(--include="$p"); done < <(owns "$1")
  rm -rf "$stage/owned" && mkdir -p "$stage/owned" || return 1
  rsync -a --no-links -m --exclude=/.incoming/ --exclude=/.outgoing/ --exclude='*.tmp' --include='*/' "${in[@]+"${in[@]}"}" --exclude='*' "$RUN/" "$stage/owned/" 8>&- 9>&- || return 1
  listing "$stage/owned" > "$stage/owned.list" || return 1
  rs "$ws" "$stage/owned/" "x:$path/"
}

locked() {  # <command…>: one sync at a time
  local rc=0
  lock_fd 9 "$RUN/.mirror.mutex"
  "$@" || rc=$?
  unlock_fd 9
  return "$rc"
}

names() { local f; for f in "$REG"/*.env; do [ -e "$f" ] && basename "$f" .env; done; return 0; }
sync_all() { local n rc=0; for n in $(names); do { pull "$n" && push "$n"; } || rc=1; done; return "$rc"; }

add_role() {  # <name> <workspace> <slot> <label> <owned…>
  local name=$1 ws=$2 slot=$3 label=$4 rrepo path probe gen
  shift 4
  if [ -f "$REG/$name.env" ]; then
    echo "mirror.sh: $name is registered; fence it and run remove first (references/placement.md § The RUN mirror)" >&2
    return 64
  fi
  rrepo=$(bash "$HERE/remote.sh" -C "$REPO" get repo "$ws" 9>&-) || return 64
  gen=$(date -u +%Y%m%dT%H%M%SZ)-$$
  path=$rrepo/.agent-team/runs/$(basename "$RUN")/$name-$gen
  [[ $path =~ ^[A-Za-z0-9._/@+~-]+$ ]] || { echo "mirror.sh: the remote path $path needs letters, digits and . _ / @ + - only" >&2; return 64; }
  {
    printf 'set -- %s %s %s %s\n' "$(sq "$path")" "$(sq "$name")" "$(sq "$rrepo")" "$(sq "$name $gen")"
    cat << 'EOF'
set -e
mkdir -p "$1/inbox/$2" "$1/slots" "$1/.append"
printf '%s\n' "$4" > "$1/.mirror"
x=$(git -C "$3" rev-parse --path-format=absolute --git-path info/exclude 2> /dev/null) || exit 0
mkdir -p "$(dirname "$x")"
grep -qxF '.agent-team/' "$x" 2> /dev/null || echo '.agent-team/' >> "$x"
EOF
  } | bash "$HERE/remote.sh" -C "$REPO" exec "$ws" -- sh -s 9>&- || true
  probe=$RUN/.incoming/$name/probe
  mkdir -p "$REG" "$(dirname "$probe")"
  { echo "workspace=$ws"; echo "path=$path"; echo "slot=$slot"; echo "wake=$label"; echo "owns=$*"; echo "generation=$gen"; } > "$REG/$name.env.tmp"
  mv "$REG/$name.env.tmp" "$REG/$name.env"
  if ! rs "$ws" "x:$path/.mirror" "$probe" 2> /dev/null || [ "$(cat "$probe" 2> /dev/null)" != "$name $gen" ] ||
    ! seed "$name" || ! push "$name" state; then
    unqueue "$name"
    rm -f "${REG:?}/${name:?}.env" "${probe:?}"
    echo "mirror.sh: rsync over $ws's exec prefix failed; it must be non-interactive and byte-transparent (references/placement.md § Remote workspaces)" >&2
    return 69
  fi
  rm -f "${probe:?}"
  echo "mirror=$path"
}

unread() {  # <name>: messages delivered to it but not yet read, back into the root's inbox for its replacement
  local ws path
  ws=$(field "$1" workspace) path=$(field "$1" path)
  mkdir -p "$RUN/inbox/$1" || return 1
  rs "$ws" --no-links --remove-source-files --include='/*.md' --exclude='*' "x:$path/inbox/$1/" "$RUN/inbox/$1/" 2> /dev/null ||
    { log "return unread messages of $1 failed"; return 1; }
}

remove_role() {  # <name> [--force]
  if [ "${2:-}" = --force ]; then
    apply_appends "$1" && publish "$1" || return 1
  elif ! pull "$1" || ! unread "$1"; then
    echo "mirror.sh: the last pull of $1 failed; it stays registered (see $RUN/.mirror.log)" >&2
    return 1
  fi
  unqueue "$1" drop || return 1
  rm -f "${REG:?}/${1:?}.env" "${REG:?}/${1:?}.ok" || return 1
  rm -rf "${RUN:?}/.incoming/${1:?}/owned" "${RUN:?}/.incoming/${1:?}/owned.new" "${RUN:?}/.incoming/${1:?}/owned.list"
}

case $MODE in
  add)
    [ $# -ge 2 ] || usage
    name=$1 ws=$2 slot="" label=""
    shift 2
    while [ $# -gt 0 ]; do
      case $1 in
        --slot) slot=${2:?}; shift 2 ;;
        --wake) label=${2:?}; shift 2 ;;
        *) break ;;
      esac
    done
    for v in "$name" "$ws" ${slot:+"$slot"}; do
      name_ok "$v" || { echo "mirror.sh: bad name $v (letters, digits, . _ -)" >&2; exit 64; }
    done
    [ -z "$label" ] || [[ $label =~ ^[A-Za-z0-9][A-Za-z0-9._/@:-]*$ ]] || { echo "mirror.sh: bad herdr label $label" >&2; exit 64; }
    for v in "$@"; do
      [[ $v == /* && $v != *..* && $v =~ ^[A-Za-z0-9._/*-]+$ ]] || { echo "mirror.sh: bad owned pattern $v (anchored at RUN: /…)" >&2; exit 64; }
    done
    locked add_role "$name" "$ws" "$slot" "$label" "$@"
    "$SELF" "$RUN" ensure
    ;;
  sync) locked sync_all ;;
  ensure)
    (lock_fd 8 "$RUN/.mirror.loop" nb) || exit 0
    nohup bash "$SELF" "$RUN" loop >> "$RUN/.mirror.log" 2>&1 < /dev/null &
    ;;
  loop)
    lock_fd 8 "$RUN/.mirror.loop" nb || exit 0
    while [ -n "$(names)" ]; do
      locked sync_all || true
      sleep "$INTERVAL"
    done
    unlock_fd 8
    [ -z "$(names)" ] || exec bash "$SELF" "$RUN" loop
    ;;
  remove)
    { [ $# = 1 ] || { [ $# = 2 ] && [ "$2" = --force ]; }; } && name_ok "$1" && [ -f "$REG/$1.env" ] || usage
    locked remove_role "$@"
    ;;
  *) usage ;;
esac
