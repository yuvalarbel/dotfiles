#!/usr/bin/env bash
# Admission against this machine's real room (capacity.sh), so heavy commands and sessions don't pile into an OOM.
#   admit.sh <class> -- <command…>
#       class test|typecheck|build|e2e. Waits for a free slot on this machine (with a Capacity setting or
#       AGENT_TEAM_GATE_SLOTS; unit.sh sets 2 for its gates), reserves the class's memory there while the
#       command runs (other leases' reservations count as used), and exits with the command's status. With a Capacity
#       setting: without room, it waits up to `wait` minutes (default 0), then runs at concurrency 1 ("ADMIT forced …");
#       with room it sets TURBO_CONCURRENCY, AGENT_TEAM_CONCURRENCY and VITEST_MAX_WORKERS from --suggest unless already
#       set. Without one, it changes no concurrency ("ADMIT advisory …" when there is no room). When capacity.sh cannot
#       read the machine it runs without a memory check ("ADMIT unreadable …"). Last, it prints "ADMIT <class>
#       concurrency=<n|default> workers=<n|default>", what the command runs with (concurrency: the lower of
#       TURBO_CONCURRENCY and AGENT_TEAM_CONCURRENCY). All ADMIT lines go to stderr. The command runs in its own
#       process group, on a terminal too (there its stdin is /dev/null when stdin is the terminal, and it ignores
#       SIGTTOU and SIGTTIN, so it can write and set terminal modes from the background); the lease is held until
#       that group is gone, so its leftovers are TERMed, then KILLed after AGENT_TEAM_ADMIT_GRACE seconds (default
#       10), when the command ends or admit.sh gets INT, TERM or HUP (exit 130, 143, 129).
#   admit.sh --check session [--host <exec prefix>]
#       prints "ADMIT room session fit=<k> …" (exit 0), "ADMIT no-room session fit=0 <reason>" (exit 75), or
#       "ADMIT unreadable session …" (exit 70; 69 when the host does not answer). Enforced only with a Capacity setting or
#       --host: otherwise every outcome exits 0, and one that is not room prints "ADMIT advisory <what>: <reason>".
#   admit.sh --suggest [<class>] [--host <exec prefix>]   prints concurrency=<n>
# Thresholds, class costs and slots come from the repo's Capacity setting (references/placement.md § Capacity); a
# malformed one exits 64.
set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
W=${AGENT_TEAM_WORKTREE:-$PWD}
# shellcheck source=lib.sh
. "$HERE/lib.sh"
CAPACITY=${AGENT_TEAM_CAPACITY:-$HERE/capacity.sh}
POLL=${AGENT_TEAM_ADMIT_POLL:-15}

usage() { echo "usage: admit.sh <class> -- <command…> | --check session [--host <prefix>] | --suggest [<class>] [--host <prefix>]" >&2; exit 64; }

MODE=run CLASS="" HOST=""
case ${1:-} in
  --check) MODE=check; CLASS=${2:-}; [ "$CLASS" = session ] || usage; shift 2 ;;
  --suggest) MODE=suggest; shift; case ${1:-} in '' | --*) CLASS='test' ;; *) CLASS=$1; shift ;; esac ;;
  '' | -*) usage ;;
  *) CLASS=$1; shift ;;
esac
while [ $# -gt 0 ]; do
  case $1 in
    --host) [ "$MODE" != run ] || usage; HOST=${2:?}; shift 2 ;;
    --) [ "$MODE" = run ] || usage; shift; break ;;
    *) usage ;;
  esac
done
[ "$MODE" != run ] || [ $# -gt 0 ] || usage

ge() { awk -v a="$1" -v b="$2" 'BEGIN { exit !(a >= b) }'; }
bad() { echo "admit.sh: Capacity: $1 (references/placement.md § Capacity)" >&2; exit 64; }
CONF=$({ setting Capacity || true; })
while IFS= read -r pair; do
  pair=$(printf '%s' "$pair" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
  [ -n "$pair" ] || continue
  k=${pair%%=*} v=${pair#*=}
  k=${k%"${k##*[![:space:]]}"} v=${v#"${v%%[![:space:]]*}"}
  case $k in load | mem | disk | readings | slots | task | wait | test | typecheck | build | e2e) ;; *) bad "unknown key in '$pair'" ;; esac
  [[ $v =~ ^[0-9]{1,5}(\.[0-9]{1,3})?$ ]] || bad "$k=$v is not a number (up to 99999)"
  case $k in
    readings | slots) [[ $v =~ ^[1-9][0-9]*$ ]] || bad "$k=$v must be a whole number of at least 1" ;;
    wait) ;;
    *) ge "$v" 0.001 || bad "$k=$v must be above 0" ;;
  esac
  printf -v "conf_$k" '%s' "$v"
done < <(printf '%s\n' "$CONF" | tr ',' '\n')
conf() { local n=conf_$1; echo "${!n:-$2}"; }

case $CLASS in
  session) COST=$(conf mem 12) ;;
  test) COST=$(conf test 4) ;;
  typecheck) COST=$(conf typecheck 6) ;;
  build) COST=$(conf build 8) ;;
  e2e) COST=$(conf e2e 10) ;;
  *) echo "unknown class $CLASS (test|typecheck|build|e2e)" >&2; exit 64 ;;
esac
LOAD=$(conf load 0.7) DISK=$(conf disk 15) READINGS=$(conf readings 2) TASK=$(conf task 2) WAIT_MIN=$(conf wait 0)
SLOTS=${AGENT_TEAM_GATE_SLOTS:-$(conf slots 2)}
[[ $SLOTS =~ ^[1-9][0-9]{0,4}$ ]] || bad "AGENT_TEAM_GATE_SLOTS=$SLOTS must be a whole number of at least 1"
POOL=""  # without a Capacity setting, only commands given AGENT_TEAM_GATE_SLOTS share slots (unit.sh's TEST, as before)
if [ -z "$CONF" ]; then if [ -n "${AGENT_TEAM_GATE_SLOTS:-}" ]; then POOL=_slot; else SLOTS=99999; fi; fi
D=${AGENT_TEAM_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/agent-team}/admit

alive() { [[ ${1:-} =~ ^[1-9][0-9]*$ ]] && kill -0 "$1" 2> /dev/null; }
group_alive() { [[ ${1:-} =~ ^[1-9][0-9]*$ ]] && { kill -0 -- -"$1" 2> /dev/null || kill -0 "$1" 2> /dev/null; }; }
group_running() {  # <pgid or pid>: a process in that group, or with that pid, that is not a zombie; any member when ps fails
  local table
  [[ ${1:-} =~ ^[1-9][0-9]*$ ]] || return 1
  table=$(ps -A -o pid=,pgid=,stat= 2> /dev/null) || { group_alive "$1"; return; }
  printf '%s\n' "$table" | awk -v g="$1" '($1 == g || $2 == g) && $3 !~ /^Z/ { f = 1 } END { exit !f }'
}

CAP_RC=0
read_capacity() {  # sets cap_<key> for every line capacity.sh prints; CAP_RC is its exit status
  local line k v out args=()
  [ -z "$HOST" ] || args=(--host "$HOST")
  cap_cpus="" cap_cgroup_cpus="" cap_load5=0 cap_mem_avail_gb=0 cap_disk_free_gb=0 cap_psi_cpu=0 cap_psi_mem=0 cap_mem_pressure=normal
  CAP_RC=0
  out=$(bash "$CAPACITY" "${args[@]+"${args[@]}"}" 2> /dev/null) || CAP_RC=$?
  while IFS= read -r line; do
    k=${line%%=*} v=${line#*=}
    [[ $k =~ ^[a-z_0-9]+$ && $v =~ ^[A-Za-z0-9._-]*$ ]] && printf -v "cap_$k" '%s' "$v"
  done <<< "$out"
  [ "$CAP_RC" = 0 ] && [[ $cap_cpus =~ ^[0-9]+$ ]] || { [ "$CAP_RC" != 0 ] || CAP_RC=70; return 1; }
}

pressured() {
  ge "$cap_psi_mem" 5.01 || ge "$cap_psi_cpu" 40.01 || [ "$cap_mem_pressure" = warn ] || [ "$cap_mem_pressure" = critical ]
}

leases() {  # LIVE and RESERVED (GB) of this machine's live leases; drops those whose holder died
  local f pid cost child
  LIVE=0 RESERVED=0
  [ -z "$HOST" ] || return 0
  for f in "$D"/*.lease; do
    [ -e "$f" ] || continue
    pid=${f##*/}
    pid=${pid%%_*}
    cost=0 child=""
    read -r cost child < "$f" 2> /dev/null || true
    if [ "$f" = "${LEASE:-}" ]; then continue; fi
    if alive "$pid" || group_running "$child"; then
      [ -n "$CONF" ] || [[ $f == *_slot.lease ]] || continue
      LIVE=$((LIVE + 1))
      RESERVED=$(awk -v a="$RESERVED" -v b="$cost" 'BEGIN { print a + (b ~ /^[0-9.]+$/ ? b : 0) }')
    else
      rm -f "$f"
    fi
  done
}

suggest() {
  awk -v c="$cap_cpus" -v m="$AVAIL" -v t="$TASK" 'BEGIN { b = int(m / t); n = c < b ? c : b; if (n < 1) n = 1; print n }'
}

fit() {  # sessions that fit in the current reading
  awk -v m="$AVAIL" -v c="$COST" -v d="$cap_disk_free_gb" -v dd="$DISK" -v l="$cap_load5" -v f="$LOAD" -v n="$cap_cpus" -v q="$cap_cgroup_cpus" 'BEGIN {
    k = int(m / c); if (d < dd || (q == "" && l >= f * n)) k = 0; print k }'
}

STRIKES=0
room() {  # sets REASON and AVAIL; 0 room, 1 none, 2 pressured once (unconfirmed), 3 pressure, 4 unreadable
  read_capacity || {
    if [ "$CAP_RC" = 69 ]; then REASON="host unreachable"; else REASON="capacity unreadable"; fi
    return 4
  }
  leases
  AVAIL=$(awk -v a="$cap_mem_avail_gb" -v r="$RESERVED" 'BEGIN { v = a - r; printf "%.1f", (v < 0 ? 0 : v) }')
  if pressured; then STRIKES=$((STRIKES + 1)); else STRIKES=0; fi
  REASON="mem_avail=${AVAIL}G reserved=${RESERVED}G need=${COST}G disk=${cap_disk_free_gb}G load5=$cap_load5 cpus=$cap_cpus psi_mem=$cap_psi_mem psi_cpu=$cap_psi_cpu mem_pressure=$cap_mem_pressure"
  [ "$STRIKES" -lt "$READINGS" ] || { REASON="pressure: $REASON"; return 3; }
  [ "$STRIKES" -eq 0 ] || { REASON="pressure: $REASON"; return 2; }
  ge "$AVAIL" "$COST" || { REASON="memory: $REASON"; return 1; }
  ge "$cap_disk_free_gb" "$DISK" || { REASON="disk: $REASON"; return 1; }
  if [ "$CLASS" = session ] && [ -z "${cap_cgroup_cpus:-}" ] && ge "$cap_load5" "$(awk -v f="$LOAD" -v c="$cap_cpus" 'BEGIN { print f * c }')"; then
    REASON="load: $REASON"
    return 1
  fi
}

case $MODE in
  suggest)
    room > /dev/null 2>&1 || [ $? != 4 ] || { echo "concurrency=1"; exit 0; }
    echo "concurrency=$(suggest)"
    exit 0
    ;;
  check)
    while :; do
      rc=0
      room || rc=$?
      if [ "$rc" != 2 ] || { [ -z "$CONF" ] && [ -z "$HOST" ]; }; then break; fi
      sleep "$POLL"
    done
    case $rc in
      0) line="room session fit=$(fit) $REASON" code=0 ;;
      4) line="unreadable session $REASON" code=$([ "$CAP_RC" = 69 ] && echo 69 || echo 70) ;;
      *) line="no-room session fit=0 $REASON" code=75 ;;
    esac
    if [ -n "$CONF" ] || [ -n "$HOST" ] || [ "$code" = 0 ]; then
      echo "ADMIT $line"
      exit "$code"
    fi
    if [ "$rc" = 4 ]; then echo "ADMIT advisory unreadable: $REASON"; else echo "ADMIT advisory no room for a session: $REASON"; fi
    exit 0
    ;;
esac

mkdir -p "$D"
deadline=$(($(date +%s) + $(awk -v m="$WAIT_MIN" 'BEGIN { printf "%d", m * 60 }')))
LEASE=$D/$$_$CLASS$POOL.lease
GROUP="" RELEASED=0
set +u
BEFORE=$!
set -u
GRACE=${AGENT_TEAM_ADMIT_GRACE:-10}
running() { group_running "$GROUP"; }
gone() {  # <seconds>: whether the command's group ends within them
  local i=0 n
  n=$(awk -v s="$1" 'BEGIN { printf "%d", s * 10 }')
  while running; do
    [ "$i" -lt "$n" ] || return 1
    sleep 0.1
    i=$((i + 1))
  done
}
release() {  # the lease goes only once the command's group is gone; a group that outlives KILL keeps it, and leases() drops it when the group ends
  [ "$RELEASED" = 0 ] || return 0
  RELEASED=1
  trap '' INT TERM HUP
  if [ -z "$GROUP" ]; then
    set +u
    [ "$!" = "$BEFORE" ] || GROUP=$!
    set -u
  fi
  if [ -n "$GROUP" ] && running; then
    kill -TERM -- -"$GROUP" 2> /dev/null || true
    kill -CONT -- -"$GROUP" 2> /dev/null || true
    if ! gone "$GRACE"; then
      kill -KILL -- -"$GROUP" 2> /dev/null || true
      gone 5 || { rm -f "$LEASE.tmp"; return; }
    fi
  fi
  rm -f "$LEASE" "$LEASE.tmp"
}
trap release EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP
while :; do
  lock_fd 9 "$D/.mutex"
  leases
  if [ "$LIVE" -lt "$SLOTS" ]; then
    rc=0
    room || rc=$?
    if [ "$rc" = 0 ] || [ "$rc" = 4 ] || [ "$(date +%s)" -ge "$deadline" ]; then
      echo "$COST" > "$LEASE"
      unlock_fd 9
      break
    fi
  fi
  unlock_fd 9
  sleep "$POLL"
done
case $rc in
  0)
    if [ -n "$CONF" ]; then
      n=$(suggest)
      export TURBO_CONCURRENCY=${TURBO_CONCURRENCY:-$n}
      export AGENT_TEAM_CONCURRENCY=${AGENT_TEAM_CONCURRENCY:-$TURBO_CONCURRENCY}
      export VITEST_MAX_WORKERS=${VITEST_MAX_WORKERS:-$n}
    fi
    ;;
  4) echo "ADMIT unreadable $CLASS ($REASON); running without a memory check" >&2 ;;
  *)
    if [ -n "$CONF" ]; then
      echo "ADMIT forced $CLASS after ${WAIT_MIN}m without room ($REASON); running at concurrency 1" >&2
      export TURBO_CONCURRENCY=1 AGENT_TEAM_CONCURRENCY=1 VITEST_MAX_WORKERS=1
    else
      echo "ADMIT advisory $CLASS without room ($REASON); running as asked" >&2
    fi
    ;;
esac
ran=${TURBO_CONCURRENCY:-${AGENT_TEAM_CONCURRENCY:-default}}
if [[ ${AGENT_TEAM_CONCURRENCY:-} =~ ^[0-9]{1,6}$ && $ran =~ ^[0-9]{1,6}$ ]] && [ $((10#$AGENT_TEAM_CONCURRENCY)) -lt $((10#$ran)) ]; then
  ran=$AGENT_TEAM_CONCURRENCY
fi
echo "ADMIT $CLASS concurrency=$ran workers=${VITEST_MAX_WORKERS:-default}" >&2
if [ -t 0 ]; then exec 3< /dev/null; else exec 3<&0; fi
set -m
"$BASH" -c 'trap "" TTOU TTIN; exec "$@"' admit "$@" <&3 3<&- &
GROUP=$!
set +m
exec 3<&-
echo "$COST $GROUP" > "$LEASE.tmp" && mv -f "$LEASE.tmp" "$LEASE"
rc=0
wait "$GROUP" || rc=$?
release
exit "$rc"
