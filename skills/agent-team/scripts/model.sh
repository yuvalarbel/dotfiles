#!/usr/bin/env bash
# Run one models.md key on a brief: the engine, model and effort come from the key's row in the run's setup
# ($AGENT_TEAM_SETUP, else the worktree's agent-team-setup.md link); without either, the repo's Models setting and models.md.
#   model.sh <key> read-only|workspace-write <worktree> <brief> <result> [codex exec args]
# Exit 3: the engine is unavailable (usage limit with no Codex fallback); continue without the run.
# Exit 4: no headless engine (codex, agy and claude missing); run the brief on an opus subagent.
set -uo pipefail

W=$(cd "$3" && pwd) || exit 64
# shellcheck source=lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
[ -f "$(setup_file)" ] || (echo "model.sh: no run setup for $W (set AGENT_TEAM_SETUP=<RUN>/setup.md); using the repo's Models setting and models.md" >&2) || true
run_model "$1" "$2" "$W" "${@:4}"
