#!/usr/bin/env bash
# One headless Claude run, brief on stdin.
#   claude.sh <model> <effort> read-only|workspace-write <worktree> <brief> <result>
# Relative paths resolve against the caller's directory, as in codex-exec's run.sh.
# read-only runs get only Read, Grep and Glob, and no MCP servers.
# Exit 4: no `claude` CLI on PATH; the caller runs the brief on an opus subagent instead.
set -uo pipefail

abs() { case $1 in /*) echo "$1" ;; *) echo "$PWD/$1" ;; esac; }
model=$1 effort=$2 access=$3 worktree=$4 brief=$(abs "$5") result=$(abs "$6")
if ! command -v claude > /dev/null; then
  echo "unavailable: no claude CLI on PATH; run $brief on an opus subagent" > "$result"
  exit 4
fi
tools=()
[ "$access" = workspace-write ] || tools=(--tools "Read,Grep,Glob" --strict-mcp-config)
cd "$worktree" || exit 64
env -u CLAUDECODE claude -p --model "$model" --effort "$effort" --permission-mode bypassPermissions \
  --disable-slash-commands ${tools[@]+"${tools[@]}"} < "$brief" > "$result" 2>&1
