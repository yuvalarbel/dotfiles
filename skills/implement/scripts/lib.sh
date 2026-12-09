#!/usr/bin/env bash
# Sourced by the implement scripts. Needs W (the worktree) set before use.

LIB_HERE=$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
MODELS_MD=$LIB_HERE/../references/models.md
RUN_SH=$(dirname "$(dirname "$LIB_HERE")")/codex-exec/scripts/run.sh

repo_root() { git -C "$W" rev-parse --show-toplevel 2> /dev/null || echo "$W"; }

setup_settings() { echo "${AGENT_SKILLS_SETTINGS:-${CLAUDE_CONFIG_DIR:-$HOME/.claude}/skill-settings.md}"; }

setting_in() {  # <name>: the value of `- **<name>**: `<value>`` on stdin
  # shellcheck disable=SC2016
  sed -n "s/^- \*\*$1\*\*: \`\([^\`]*\)\`.*/\1/p" | head -n 1
}

settings_section() {  # <file>: its `## Skill settings` section
  awk '/^## /{ on = ($0 ~ /^## Skill settings[[:space:]]*$/); next } on' "$1" 2> /dev/null
}

setting() {  # <name> [default]: the repo's `## Skill settings` (AGENTS.md, else CLAUDE.md), the setup file, the default
  local root file value
  root=$(repo_root)
  file=$root/AGENTS.md
  [ -f "$file" ] || file=$root/CLAUDE.md
  value=$(settings_section "$file" | setting_in "$1")
  [ -n "$value" ] || value=$(setting_in "$1" 2> /dev/null < "$(setup_settings)")
  echo "${value:-${2:-}}"
}

conventions() {  # the Conventions setting: a file's content when it names a file, else the text itself
  local value path
  value=$(setting Conventions)
  [ -n "$value" ] || return 0
  path=${value/#\~/$HOME}
  case $path in /*) ;; *) path=$(repo_root)/$path ;; esac
  if [ -f "$path" ]; then cat "$path"; else echo "$value"; fi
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

workdir() {  # <worktree>/.agent-team, excluded from git
  local exclude
  mkdir -p "$W/.agent-team"
  exclude=$(git -C "$W" rev-parse --path-format=absolute --git-path info/exclude)
  mkdir -p "$(dirname "$exclude")"
  grep -qxF '.agent-team/' "$exclude" 2> /dev/null || echo '.agent-team/' >> "$exclude"
}

model_of() {  # <key>: prints "<model> <effort>", the Models override winning over models.md
  local key=$1 row model effort override
  row=$(awk -F'|' -v k="\`$key\`" '{ gsub(/^ +| +$/, "", $2) } $2 == k { print $4 "|" $5; exit }' "$MODELS_MD")
  model=$(printf '%s' "${row%%|*}" | tr -d '` ')
  effort=$(printf '%s' "${row#*|}" | tr -d ' ')
  override=$(setting Models | tr ',' '\n' | sed -n "s/^ *$key=\([^ ]*\) *$/\1/p")
  if [ -n "$override" ]; then
    model=${override%%:*}
    case $override in *:*) effort=${override#*:} ;; esac
  fi
  [ -n "$model" ] || { echo "no model for key $key" >&2; return 64; }
  case $effort in '' | —) effort=high ;; esac
  case $model in
    gpt-*) { command -v codex > /dev/null && [ -f "$RUN_SH" ]; } || model=claude-opus-5-5 ;;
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
