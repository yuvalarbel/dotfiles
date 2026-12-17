#!/usr/bin/env bash
# Usage: append.sh <RUN> <path relative to RUN> < text
# Appends text to a RUN file. On the root's machine it appends in place (.tmp + rename, under a lock);
# on a remote role's mirror (RUN/.mirror exists) it leaves a part in RUN/.append/ that mirror.sh
# applies on the root's machine (references/placement.md § On a remote machine).
# The path stays inside RUN: no `..`, no absolute path, no symlink on the way. With AGENT_TEAM_APPEND_ID set (mirror.sh
# sets the part's id), the text is followed by an `<!-- append <id> -->` line, and an id already in the file appends
# nothing.
set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib.sh
. "$HERE/lib.sh"

bad() { echo "append.sh: $REL: $1" >&2; exit 64; }
RUN=$(cd -P "${1:?usage: append.sh <RUN> <path> < text}" && pwd)
REL=${2:?usage: append.sh <RUN> <path> < text}
ID=${AGENT_TEAM_APPEND_ID:-}
[[ $REL =~ ^[A-Za-z0-9._][A-Za-z0-9._/-]*$ ]] && [[ $REL != *..* ]] && [[ $REL != */ ]] || bad "must be a path inside RUN"
[ -z "$ID" ] || [[ $ID =~ ^[A-Za-z0-9._-]+$ ]] || bad "bad append id $ID"

if [ -f "$RUN/.mirror" ]; then
  [ ! -L "$RUN/.append" ] || bad "$RUN/.append is a symlink"
  mkdir -p "$RUN/.append"
  part=$RUN/.append/$(date +%s)-$$$RANDOM-${REL//\//%}
  (set -C; cat > "$part.tmp") || bad "$part.tmp exists"
  mv "$part.tmp" "$part"
  exit 0
fi

p=$RUN
IFS=/ read -r -a parts <<< "$REL"
for c in "${parts[@]}"; do
  p=$p/$c
  [ ! -L "$p" ] || bad "$p is a symlink"
done
target=$RUN/$REL
for f in "$target.mutex" "$target.tmp"; do [ ! -L "$f" ] || bad "$f is a symlink"; done
mkdir -p "$(dirname "$target")"
lock_fd 9 "$target.mutex"
if [ -n "$ID" ] && grep -qxF "<!-- append $ID -->" "$target" 2> /dev/null; then
  cat > /dev/null
  exit 0
fi
if [ -e "$target" ]; then cat "$target" > "$target.tmp"; else : > "$target.tmp"; fi
cat >> "$target.tmp"
if [ -n "$ID" ]; then
  [ ! -s "$target.tmp" ] || [ -z "$(tail -c 1 "$target.tmp")" ] || echo >> "$target.tmp"
  echo "<!-- append $ID -->" >> "$target.tmp"
fi
mv "$target.tmp" "$target"
