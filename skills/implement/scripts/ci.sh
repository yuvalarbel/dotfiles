#!/usr/bin/env bash
# Triage a PR's failing CI checks: an isolated `ci` model (references/models.md) reads the logs and
# classifies each failure as RERUN, FIX or DISCUSS; a second run applies the FIX items from that diagnosis alone.
#   ci.sh <worktree> <pr-number>
# Writes summary.md in <worktree>/.agent-team/ci/<stamp>/ and prints its path.
# The triage reads untrusted logs, so it runs only on a Codex (gpt-*) model, the one engine run with every tool
# disabled and checked for it; any other engine stops at ISOLATION_UNAVAILABLE.
# Exit 0 triaged or nothing failing, 2 not triaged (see STATUS).
set -uo pipefail

W=$(cd "$1" && pwd) || exit 64
PR=${2:?usage: ci.sh <worktree> <pr-number>}
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib.sh
. "$HERE/lib.sh"
workdir
D=$W/.agent-team/ci/$(date -u +%Y%m%dT%H%M%SZ)
mkdir -p "$D/logs"
ISOLATED=(--disable shell_tool --disable unified_exec --disable apps --disable plugins --disable multi_agent
  --disable browser_use --disable computer_use --disable in_app_browser -c 'web_search="disabled"' -c 'mcp_servers={}')

g() { git -C "$W" "$@"; }
gh_() { (cd "$W" && gh "$@"); }

finish() {  # <status> [detail lines...]
  local status=$1
  {
    echo "CI PR $PR  STATUS $1  HEAD $(g rev-parse --short HEAD)"
    shift
    [ $# -eq 0 ] || printf '%s\n' "$@"
    [ -s "$D/failures.txt" ] && { echo "FAILURES (id run job check)"; sed 's/^/  /' "$D/failures.txt"; }
    [ -s "$D/external.txt" ] && { echo "EXTERNAL (no log; check the link)"; sed 's/^/  /' "$D/external.txt"; }
    [ -s "$D/triage.txt" ] && { echo "TRIAGE"; cat "$D/triage.txt"; }
    [ -s "$D/fix-rejected.txt" ] && { echo "FIX REJECTED (decide these as DISCUSS)"; sed 's/^/  /' "$D/fix-rejected.txt"; }
    [ -s "$D/fix.md" ] && { echo "FIX RESULT"; head -n 30 "$D/fix.md"; }
    echo "CHANGED"
    g status --porcelain --untracked-files=all | sed 's/^/  /'
  } > "$D/summary.md"
  echo "- $(date -u +%FT%TZ) ci PR $PR: $status" >> "$W/.agent-team/progress.md"
  echo "$D/summary.md"
  case $status in TRIAGED | NO_FAILURES) exit 0 ;; *) exit 2 ;; esac
}

isolated() {  # <events file>: true only when the run answered and used no tool at all
  local types
  types=$(node -e '
    for (const line of require("fs").readFileSync(process.argv[1], "utf8").split("\n")) {
      try { const e = JSON.parse(line); if (e && e.item) console.log(e.item.type); } catch {}
    }' "$1") || return 1
  grep -qx agent_message <<< "$types" || return 1
  ! grep -vqxE 'agent_message|reasoning' <<< "$types"
}

head=$(gh_ pr view "$PR" --json headRefOid -q .headRefOid) || finish GH_FAILED "gh pr view failed"
[ "$(g rev-parse HEAD)" = "$head" ] || finish STALE "The worktree's HEAD is not the PR head $head; push or pull first."
[ -z "$(g status --porcelain --untracked-files=all)" ] || finish DIRTY_WORKTREE "Commit or remove the uncommitted and untracked files first."

gh_ pr checks "$PR" --json name,bucket,link > "$D/checks.json" 2> "$D/checks.err"
# shellcheck disable=SC2016
node -e '
  const checks = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
  if (!Array.isArray(checks)) process.exit(1);
  for (const c of checks) if (c.bucket === "fail" || c.bucket === "cancel") console.log(`${c.name}\t${c.link}`);
' "$D/checks.json" > "$D/failing.tsv" 2> /dev/null || finish GH_FAILED "$(tail -n 5 "$D/checks.err")"
[ -s "$D/failing.tsv" ] || finish NO_FAILURES

i=0
: > "$D/failures.txt" && : > "$D/external.txt"
while IFS=$'\t' read -r name link; do
  if [[ $link =~ /actions/runs/([0-9]+)/job/([0-9]+) ]]; then
    i=$((i + 1))
    run=${BASH_REMATCH[1]} job=${BASH_REMATCH[2]}
    gh_ api --allow-escape-sequences "repos/{owner}/{repo}/actions/jobs/$job/logs" 2>&1 \
      | LC_ALL=C sed $'s/\x1b\\[[0-9;?]*[A-Za-z]//g' > "$D/logs/$i.log"
    if grep -q '##\[error\]' "$D/logs/$i.log"; then
      grep -B 40 '##\[error\]' "$D/logs/$i.log" | tail -n 300 > "$D/logs/$i.excerpt"
    else
      tail -n 150 "$D/logs/$i.log" > "$D/logs/$i.excerpt"
    fi
    echo "$i $run $job $name" >> "$D/failures.txt"
  else
    echo "$name $link" >> "$D/external.txt"
  fi
done < "$D/failing.tsv"
[ -s "$D/failures.txt" ] || finish EXTERNAL_ONLY "Every failing check is outside GitHub Actions."

base_ref=$(gh_ pr view "$PR" --json baseRefName -q .baseRefName 2> /dev/null)
if [ -n "$base_ref" ] && g fetch -q origin "$base_ref" 2> /dev/null; then base_ref=origin/$base_ref; else base_ref=$(default_branch); fi
BASE=$(g merge-base HEAD "$base_ref")
[ -n "$BASE" ] || finish GH_FAILED "No merge base between HEAD and $base_ref."
g diff --stat "$BASE" HEAD | tail -n 60 > "$D/branch.stat"
{
  cat "$HERE/prompts/ci-triage.md"
  printf '\n## Files this branch changes\n\n```\n'; cat "$D/branch.stat"; printf '```\n'
  while read -r id run job name; do
    printf '\n## Failure %s: %s\n\n```\n' "$id" "$name"; cat "$D/logs/$id.excerpt"; printf '```\n'
  done < "$D/failures.txt"
} > "$D/triage-brief.md"
read -r ci_model _ < <(model_of ci)
case $ci_model in
  gpt-*) ;;
  *) finish ISOLATION_UNAVAILABLE "The ci key resolves to $ci_model, which cannot read untrusted CI logs with every tool disabled; set it to a gpt-* model with codex installed, or triage by hand." ;;
esac
run_model ci read-only "$W" "$D/triage-brief.md" "$D/triage.md" "${ISOLATED[@]}" \
  || finish TRIAGE_FAILED "INSPECT $D/triage.events.jsonl (exit 3: usage limit, no Codex fallback)"
isolated "$D/triage.events.jsonl" || finish TRIAGE_FAILED "The triager used a tool; its output was discarded."
grep -E '^[0-9]+ — (RERUN|FIX|DISCUSS) — ' "$D/triage.md" | cut -c1-400 > "$D/triage.txt"
while read -r id _; do
  grep -qE "^$id — " "$D/triage.txt" || finish TRIAGE_FAILED "No valid triage line for failure $id; INSPECT $D/triage.md"
done < "$D/failures.txt"

# The fixer can write, so it sees only structured fields: the check's name from GitHub, a category from a
# fixed list, and paths that exist in the repository. No text from the logs or the triager's cause.
: > "$D/fix-items.txt"
while IFS= read -r line; do
  id=${line%% — *} rest=${line#* — FIX — }
  category=${rest%% — *} rest=${rest#* — }
  files=${rest%% — *}
  case $category in format | lint | type | test | build) ;; *) echo "$id — category '$category' is not fixable unattended" >> "$D/fix-rejected.txt"; continue ;; esac
  valid=""
  IFS=', ' read -ra paths <<< "$files"
  for f in ${paths[@]+"${paths[@]}"}; do
    case $f in -* | *..*) continue ;; esac
    g ls-files --error-unmatch -- "$f" > /dev/null 2>&1 && valid+=" $f"
  done
  name=$(awk -v id="$id" '$1 == id { $1 = $2 = $3 = ""; sub(/^ +/, ""); print }' "$D/failures.txt")
  echo "$id — check \`$name\` — $category — files:${valid:- none named}" >> "$D/fix-items.txt"
done < <(grep -E '^[0-9]+ — FIX — ' "$D/triage.txt")

if [ -s "$D/fix-items.txt" ]; then
  {
    sed -e "s|@WORKTREE@|$(esc "$W")|g" -e "s|@BASE@|$BASE|g" -e "s|@FORMAT@|$(esc "$(setting Format none)")|g" \
      -e "s|@VERIFY@|$(esc "$(setting Verify none)")|g" "$HERE/prompts/ci-fix.md"
    conventions=$(conventions)
    [ -z "$conventions" ] || printf '\n## Conventions\n\n%s\n' "$conventions"
    printf '\n## Fixes\n\n'
    cat "$D/fix-items.txt"
  } > "$D/fix-brief.md"
  run_model ci workspace-write "$W" "$D/fix-brief.md" "$D/fix.md" \
    || finish FIX_FAILED "INSPECT $D/fix.md and any $D/fix.events.jsonl"
fi
finish TRIAGED
