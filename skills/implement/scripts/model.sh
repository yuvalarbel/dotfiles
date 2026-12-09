#!/usr/bin/env bash
# Run one models.md key on a brief: the engine, model and effort come from models.md and the repo's Models setting.
#   model.sh <key> read-only|workspace-write <worktree> <brief> <result> [codex exec args]
# Exit 3: the engine is unavailable (usage limit with no Codex fallback); continue without the run.
# Exit 4: no headless engine (codex, agy and claude missing); run the brief on an opus subagent.
set -uo pipefail

W=$(cd "$3" && pwd) || exit 64
# shellcheck source=lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
run_model "$1" "$2" "$W" "${@:4}"
