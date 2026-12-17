#!/usr/bin/env bash
# The repo's remote workspaces, from its `Remote workspaces` setting (references/placement.md § Remote workspaces).
#   remote.sh [-C <repo>] create|delete <name>
#   remote.sh [-C <repo>] list
#   remote.sh [-C <repo>] exec <name> -- <command…>   runs it there, stdin forwarded
#   remote.sh [-C <repo>] prefix <name>               the exec prefix, for capacity.sh/admit.sh --host
#   remote.sh [-C <repo>] get <key> [<name>]          one key (repo, herdr, desktop, …) with {name} filled
# Exit 64 on usage or an unset key; otherwise the command's status.
set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
W=$PWD
if [ "${1:-}" = -C ]; then W=$(cd "${2:?}" && pwd); shift 2; fi
# shellcheck source=lib.sh
. "$HERE/lib.sh"

usage() { echo "usage: remote.sh [-C <repo>] create|delete <name> | list | exec <name> -- <cmd…> | prefix <name> | get <key> [<name>]" >&2; exit 64; }

key() {  # <key> <name>: the value, {name} filled
  local v
  [[ $1 =~ ^[A-Za-z0-9_-]+$ ]] || { echo "remote.sh: bad key $1" >&2; exit 64; }
  [ -z "$2" ] || name_ok "$2" || { echo "remote.sh: bad workspace name $2 (letters, digits, . _ -)" >&2; exit 64; }
  v=$({ setting 'Remote workspaces' || true; } | tr ';' '\n' | sed -n "s/^ *$1 *= *//p" | head -n 1 | sed 's/ *$//')
  [ -n "$v" ] || { echo "Remote workspaces has no $1= (references/placement.md § Remote workspaces)" >&2; exit 64; }
  printf '%s\n' "${v//\{name\}/$2}"
}

verb=${1:-}
[ $# -gt 0 ] && shift
case $verb in create | delete | exec | prefix) name_ok "${1:-}" || { echo "remote.sh: bad workspace name '${1:-}' (letters, digits, . _ -)" >&2; exit 64; } ;; esac
case $verb in
  create | delete) [ $# = 1 ] || usage; cmd=$(key "$verb" "$1") || exit 64; bash -c "$cmd" ;;
  list) [ $# = 0 ] || usage; cmd=$(key list "") || exit 64; bash -c "$cmd" ;;
  prefix) [ $# = 1 ] || usage; key exec "$1" ;;
  get) [ $# -ge 1 ] || usage; key "$1" "${2:-}" ;;
  exec)
    [ $# -ge 3 ] && [ "$2" = -- ] || usage
    prefix=$(key exec "$1") || exit 64
    shift 2
    bash -c "$prefix \"\$@\"" remote "$@"
    ;;
  *) usage ;;
esac
