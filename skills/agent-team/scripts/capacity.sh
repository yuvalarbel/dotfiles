#!/usr/bin/env bash
# Usage: capacity.sh [--host <exec prefix>] [--path <dir>]
# Prints the machine's room as key=value lines: os cpus load5 mem_total_gb mem_avail_gb disk_free_gb, plus
# psi_cpu psi_mem (some avg10, the cgroup's own where it has them), cgroup_* where a cgroup v2 limit applies to this
# process or an ancestor (mem_avail_gb and cpus are then the tightest of host and limits), and mem_pressure on darwin
# (unknown when the sysctl is refused). Darwin's mem_avail_gb is the kernel's free percentage (memory_pressure's) of
# hw.memsize, else free and inactive pages.
# --host runs the probe through a command prefix (e.g. `ssh box`), its stdin forwarded.
# Exit 69 when the host does not answer; 70 (error=unreadable) when cpus, memory or load cannot be read.
set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib.sh
. "$HERE/lib.sh"
HOST="" DIR=.
while [ $# -gt 0 ]; do
  case $1 in
    --host) HOST=${2:?--host needs a prefix}; shift 2 ;;
    --path) DIR=${2:?--path needs a directory}; shift 2 ;;
    *) echo "usage: capacity.sh [--host <exec prefix>] [--path <dir>]" >&2; exit 64 ;;
  esac
done

probe() {
  printf 'dir=%s\n' "$(sq "$DIR")"
  cat << 'EOF'
LC_ALL=C
export LC_ALL
num() { case $1 in '' | *[!0-9]*) return 1 ;; esac; }
gb() { awk -v b="$1" 'BEGIN { printf "%.1f", b / 1073741824 }'; }
disk=$(df -Pk "$dir" 2> /dev/null | awk 'NR == 2 { printf "%.0f", $4 * 1024 }')
case $(uname -s) in
  Darwin)
    cpus=$(sysctl -n hw.ncpu 2> /dev/null)
    total=$(sysctl -n hw.memsize 2> /dev/null)
    load5=$(sysctl -n vm.loadavg 2> /dev/null | awk '{ print $3 }')
    free=$(sysctl -n kern.memorystatus_level 2> /dev/null)
    case $free in
      '' | *[!0-9]*) avail=$(vm_stat 2> /dev/null | awk '/page size of/ { ps = $8 } /^Pages (free|inactive):/ { gsub(/\./, "", $NF); n += $NF } END { if (ps) printf "%d", n * ps }') ;;
      *) avail=$(awk -v t="$total" -v p="$free" 'BEGIN { if (t != "") printf "%d", t * p / 100 }') ;;
    esac
    level=$(sysctl -n kern.memorystatus_vm_pressure_level 2> /dev/null || echo 0)
    case $level in 4) pressure=critical ;; 2) pressure=warn ;; 1) pressure=normal ;; *) pressure=unknown ;; esac
    echo os=darwin
    ;;
  *)
    cpus=$(nproc 2> /dev/null || getconf _NPROCESSORS_ONLN 2> /dev/null)
    total=$(awk '/^MemTotal:/ { printf "%.0f", $2 * 1024 }' /proc/meminfo 2> /dev/null)
    avail=$(awk '/^MemAvailable:/ { printf "%.0f", $2 * 1024 }' /proc/meminfo 2> /dev/null)
    load5=$(awk '{ print $2 }' /proc/loadavg 2> /dev/null)
    for v in "$cpus" "$total" "$avail"; do
      case $v in '' | *[!0-9]*) echo error=unreadable; exit 70 ;; esac
    done
    echo os=linux
    root=/sys/fs/cgroup
    cg=$root$(sed -n 's/^0:://p' /proc/self/cgroup 2> /dev/null | head -n 1)
    [ -d "$cg" ] || cg=$root
    for kind in cpu memory; do
      f=$cg/$kind.pressure
      [ -r "$f" ] || f=/proc/pressure/$kind
      [ -r "$f" ] || continue
      v=$(awk '/^some/ { split($2, a, "="); print a[2] }' "$f")
      [ "$kind" = cpu ] && echo "psi_cpu=$v" || echo "psi_mem=$v"
    done
    max="" head="" q=""
    d=$cg
    while :; do
      m=$(cat "$d/memory.max" 2> /dev/null || true)
      u=$(cat "$d/memory.current" 2> /dev/null || echo 0)
      if num "$m" && num "$u"; then
        h=$((m - u))
        [ "$h" -ge 0 ] || h=0
        [ -n "$max" ] && [ "$max" -le "$m" ] || max=$m
        [ -n "$head" ] && [ "$head" -le "$h" ] || head=$h
      fi
      if [ -r "$d/cpu.max" ]; then
        read -r quota period < "$d/cpu.max" || true
        if num "$quota" && num "${period:-}" && [ "$period" -gt 0 ]; then
          c=$(( (quota + period - 1) / period ))
          [ -n "$q" ] && [ "$q" -le "$c" ] || q=$c
        fi
      fi
      [ "$d" != "$root" ] && [ "${d#"$root"/}" != "$d" ] || break
      d=$(dirname "$d")
    done
    if [ -n "$max" ]; then
      echo "cgroup_mem_max_gb=$(gb "$max")"
      echo "cgroup_mem_headroom_gb=$(gb "$head")"
      [ "$head" -ge "$avail" ] || avail=$head
    fi
    if [ -n "$q" ]; then
      echo "cgroup_cpus=$q"
      [ "$q" -ge "$cpus" ] || cpus=$q
    fi
    ;;
esac
for v in "$cpus" "$total" "$avail" "$load5" "$disk"; do
  case $v in '' | *[!0-9.]* | .) echo error=unreadable; exit 70 ;; esac
done
echo "cpus=$cpus"
echo "load5=$load5"
echo "mem_total_gb=$(gb "$total")"
echo "mem_avail_gb=$(gb "$avail")"
echo "disk_free_gb=$(gb "$disk")"
[ -z "${pressure:-}" ] || echo "mem_pressure=$pressure"
EOF
}

if [ -z "$HOST" ]; then
  probe | sh -s
  exit
fi
out=$(probe | bash -c "$HOST sh -s" 2> /dev/null) || true
if printf '%s\n' "$out" | grep -qx 'error=unreadable'; then
  echo "error=unreadable"
  exit 70
fi
if ! printf '%s\n' "$out" | grep -q '^cpus='; then
  echo "error=unreachable"
  exit 69
fi
printf '%s\n' "$out"
