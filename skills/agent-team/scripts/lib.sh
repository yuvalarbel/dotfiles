#!/usr/bin/env bash
# Sourced by the agent-team scripts. Needs W (the worktree) set before use.

LIB_HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
MODELS_MD=$LIB_HERE/../references/models.md
RUN_SH=$LIB_HERE/../../codex-exec/scripts/run.sh

repo_root() { git -C "$W" rev-parse --show-toplevel 2> /dev/null || echo "$W"; }

setup_file() {  # the run's RUN/setup.md: $AGENT_TEAM_SETUP, else the worktree's link to it in its git dir
  local file
  if [ -n "${AGENT_TEAM_SETUP+x}" ]; then
    file=$AGENT_TEAM_SETUP
  else
    file=$(git -C "$W" rev-parse --absolute-git-dir 2> /dev/null) || return 0
    file=$file/agent-team-setup.md
    [ -e "$file" ] || [ -L "$file" ] || { echo "$file"; return; }
  fi
  [ -f "$file" ] && [ -r "$file" ] || { echo "setup $file: not a readable file (RUN/setup.md)" >&2; return 64; }
  echo "$file"
}

skill_setting() {  # <name> <file>: `- **<name>**: `<value>`` in the file's `## Skill settings` section
  [ -r "$2" ] || return 0
  # shellcheck disable=SC2016
  awk '/^## /{ on = ($0 ~ /^## Skill settings[[:space:]]*$/); next } on' "$2" 2> /dev/null \
    | sed -n "s/^- \*\*$1\*\*: \`\([^\`]*\)\`.*/\1/p" | head -n 1
}

setting() {  # <name>: from the run's setup file for the settings it holds, else the repo's AGENTS.md, else CLAUDE.md
  local root file value setup
  case $1 in
    Runtime | Writer | Placement | 'Remote workspaces')
      setup=$(setup_file) || return 64
      value=$(skill_setting "$1" "$setup")
      [ -z "$value" ] || { echo "$value"; return; }
      ;;
  esac
  root=$(repo_root)
  file=$root/AGENTS.md
  [ -f "$file" ] || file=$root/CLAUDE.md
  skill_setting "$1" "$file"
}

default_branch() {
  local b
  git -C "$W" symbolic-ref -q --short refs/remotes/origin/HEAD 2> /dev/null && return
  for b in origin/main origin/master; do
    git -C "$W" rev-parse -q --verify "$b" > /dev/null && { echo "$b"; return; }
  done
  echo origin/main
}

esc() {  # <value>: escaped for the replacement side of sed `s|…|…|`
  printf '%s' "$1" | sed 's/[|&\\]/\\&/g'
}

sq() {  # <value>: single-quoted for a POSIX shell, to embed in a script sent to another machine
  printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"
}

name_ok() {  # <name>: a workspace, role or slot name safe in paths, commands and patterns
  [[ $1 =~ ^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$ ]] && [[ $1 != *..* ]]
}

workdir() {  # <worktree>/.agent-team, excluded from git
  local exclude
  mkdir -p "$W/.agent-team"
  exclude=$(git -C "$W" rev-parse --path-format=absolute --git-path info/exclude)
  mkdir -p "$(dirname "$exclude")"
  grep -qxF '.agent-team/' "$exclude" 2> /dev/null || echo '.agent-team/' >> "$exclude"
}

event() {  # <kind> <text> [key=value…]: a run-board event when the worktree is linked to a run (.agent-team/run: RUN, then the step id)
  local link=$W/.agent-team/run run who
  [ -f "$link" ] || return 0
  { IFS= read -r run && IFS= read -r who; } 2> /dev/null < "$link" || return 0
  node "$LIB_HERE/event.mjs" "$run" "$who" "$@" > /dev/null 2>&1 || true
}

model_of() {  # <key>: prints "<model> <effort>": the setup file's row, else the Models override, else models.md
  local key=$1 row model effort override setup
  row=$(awk -F'|' -v k="\`$key\`" '{ gsub(/^ +| +$/, "", $2) } $2 == k { print $4 "|" $5; exit }' "$MODELS_MD")
  model=$(printf '%s' "${row%%|*}" | tr -d '` ')
  effort=$(printf '%s' "${row#*|}" | tr -d ' ')
  override=$(setting Models | tr ',' '\n' | sed -n "s/^ *$key=\([^ ]*\) *$/\1/p")
  if [ -n "$override" ]; then
    model=${override%%:*}
    case $override in *:*) effort=${override#*:} ;; esac
  fi
  setup=$(setup_file) || return 64
  [ -z "$setup" ] || row=$(awk -F'|' -v k="\`$key\`" '{ gsub(/^ +| +$/, "", $2) } $2 == k { print $3 "|" $4; exit }' "$setup" 2> /dev/null)
  if [ -n "$setup" ] && [ -n "$(printf '%s' "${row%%|*}" | tr -d '` ')" ]; then
    model=$(printf '%s' "${row%%|*}" | tr -d '` ')
    effort=$(printf '%s' "${row#*|}" | tr -d ' ')
  fi
  [ -n "$model" ] || { echo "no model for key $key" >&2; return 64; }
  case $effort in '' | —) effort=high ;; esac
  case $model in
    gpt-*) command -v codex > /dev/null || model=claude-opus-5-5 ;;
    gemini-*) command -v agy > /dev/null || model=claude-opus-5-5 ;;
  esac
  echo "$model $effort"
}

run_model() {  # <key> read-only|workspace-write <worktree> <brief> <result> [codex exec args]
  local key=$1 access=$2 dir=$3 brief=$4 result=$5 model effort
  shift 5
  read -r model effort < <(model_of "$key") || return 64
  case $model in
    gpt-*) bash "$RUN_SH" "$model" "$effort" "$access" "$dir" "$brief" "$result" "$@" ;;
    gemini-*) bash "$LIB_HERE/agy.sh" "$model" "$access" "$dir" "$brief" "$result" ;;
    claude-*) bash "$LIB_HERE/claude.sh" "$model" "$effort" "$access" "$dir" "$brief" "$result" ;;
    *) echo "key $key: $model is not a CLI model" >&2; return 64 ;;
  esac
}

lock_fd() {  # <fd> <file> [nb]: an flock on the file through fd <fd>, held until the fd closes or the shell exits
  eval "exec $1>>\"\$2\""
  if command -v flock > /dev/null; then
    flock ${3:+-n} "$1"
  else
    perl -MFcntl=:flock -e 'open(my $f, ">&=", $ARGV[0]) or exit 2; flock($f, $ARGV[1] ? LOCK_EX | LOCK_NB : LOCK_EX) or exit 1' "$1" "${3:+1}"
  fi
}
unlock_fd() { eval "exec $1>&-"; }  # <fd>
thread_started() {  # <events.jsonl>: the thread id its Codex run started; empty when the run fell back on the usage limit
  [ ! -f "${1%.jsonl}.limit.jsonl" ] || return 0
  grep -E '"type": *"thread\.started"' "$1" 2> /dev/null | sed -nE 's/.*"thread_id": *"([^"]+)".*/\1/p' | head -n 1
}
[ -z "${W+x}" ] || setup_file > /dev/null || exit 64
