#!/usr/bin/env bash
# Merge <ref> into the worktree's current branch; the `merge` model (references/models.md) resolves
# conflicts and reviews the result, the script verifies and commits.
#   merge.sh <worktree> <ref>                     start a merge (origin/<branch> is fetched first)
#   merge.sh <worktree> --decide <decision-file>  resume a merge stopped at NEEDS_DECISION
# Writes summary.md in <worktree>/.agent-team/merges/<stamp>/ and prints its path.
# A repo whose commit hooks need bypass variables for a merge commit gets them from the caller's environment.
# Lockfile conflicts take the incoming side, then the `Install` setting runs. The post-merge check is
# AGENT_TEAM_MERGE_CHECK, else the `Verify` setting, else none.
# Exit 0 committed or up to date, 2 not committed (see STATUS), 64 usage.
set -uo pipefail

W=$(cd "$1" && pwd) || exit 64
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib.sh
. "$HERE/lib.sh"
workdir
ROOT=$W/.agent-team/merges

g() { git -C "$W" "$@"; }

finish() {  # <status> [detail lines...]
  local status=$1
  {
    echo "MERGE $REF  STATUS $1  HEAD $(g rev-parse --short HEAD)"
    shift
    [ $# -eq 0 ] || printf '%s\n' "$@"
    [ -s "$D/conflicted.txt" ] && { echo "CONFLICTED"; sed 's/^/  /' "$D/conflicted.txt"; }
    [ -s "$D/overlap.txt" ] && { echo "OVERLAP (changed on both sides)"; sed 's/^/  /' "$D/overlap.txt"; }
    [ -s "$D/open.md" ] && { echo "OPEN"; head -n 40 "$D/open.md"; }
    [ -s "$D/notes.md" ] && { echo "NOTES"; cat "$D/notes.md"; }
    [ -z "$(g ls-files --others --exclude-standard)" ] || { echo "UNTRACKED (not committed)"; g ls-files --others --exclude-standard | sed 's/^/  /'; }
  } > "$D/summary.md"
  echo "- $(date -u +%FT%TZ) merge $REF: $(head -n 1 "$D/summary.md" | sed 's/^.*STATUS \([A-Z_]*\).*/\1/')" >> "$W/.agent-team/progress.md"
  echo "$D/summary.md"
  case $status in MERGED | MERGED_FOLLOW_UP | UP_TO_DATE) exit 0 ;; *) exit 2 ;; esac
}

fill() {  # <template> <round>
  local text
  sed -e "s|@WORKTREE@|$(esc "$W")|g" -e "s|@DIR@|$(esc "$D")|g" -e "s|@REF@|$(esc "$REF")|g" -e "s|@BASE@|$MB|g" \
    -e "s|@ROUND@|$2|g" "$HERE/prompts/$1"
  text=$(conventions)
  [ -z "$text" ] || printf '\n## Conventions\n\n%s\n' "$text"
}

LOCKFILES='(^|/)(pnpm-lock\.yaml|package-lock\.json|npm-shrinkwrap\.json|yarn\.lock|bun\.lockb?|Cargo\.lock|go\.sum|poetry\.lock|uv\.lock|Pipfile\.lock|Gemfile\.lock|composer\.lock|mix\.lock|pubspec\.lock|Package\.resolved|flake\.lock)$'
MANIFESTS='(^|/)(package\.json|Cargo\.toml|go\.mod|pyproject\.toml|requirements[^/]*\.txt|Pipfile|Gemfile|composer\.json|mix\.exs|pubspec\.yaml|Package\.swift|flake\.nix)$'

nul() { tr '\n' '\0' < "$1"; }

decision_lines() {  # <file>: DECISION lines that name a decision (not `none`)
  grep -E '^[-*[:space:]]*DECISIONS?([[:space:]:]|$)' "$1" 2> /dev/null \
    | grep -viE '^[-*[:space:]]*DECISIONS?( lines[^:]*)?[[:space:]]*:?[[:space:]]*(none|n/a)?\.?[[:space:]]*$'
}

markers() { [ -s "$D/codex-files.txt" ] && (cd "$W" && nul "$D/codex-files.txt" | xargs -0 grep -lE '^(<<<<<<<|>>>>>>>)( |$)' 2> /dev/null); }

deps() {  # unmerged lockfiles take the incoming side (its deletion too); reinstall after a dependency change
  local install f took=""
  while read -r f; do
    [ -n "$f" ] && [ -n "$(g ls-files -u -- "$f")" ] || continue
    if g ls-files -u -- "$f" | awk '$3 == 3 { found = 1 } END { exit !found }'; then
      { g checkout --theirs -- "$f" && g add -- "$f"; } || finish LOCKFILE_FAILED "Could not take the incoming $f."
    else
      g rm -q -- "$f" || finish LOCKFILE_FAILED "Could not apply the incoming deletion of $f."
    fi
    took+=" $f"
  done < <(grep -E "$LOCKFILES" "$D/conflicted.txt")
  { g diff --name-only "$MB" "$REF"; cat "$D/conflicted.txt"; } | grep -E "$LOCKFILES|$MANIFESTS" > /dev/null || return 0
  install=$(setting Install)
  if [ -z "$install" ]; then
    if [ -n "$took" ]; then
      echo "- Lockfiles conflicted and no Install setting is set; they now hold the incoming side:$took. Regenerate them, then resume." >> "$D/open.md"
      finish NEEDS_DECISION "Regenerate the lockfiles OPEN names (or set Install), then run: merge.sh $W --decide /dev/null"
    fi
    echo "- Dependencies changed and no Install setting is set; nothing was reinstalled." >> "$D/notes.md"
    return 0
  fi
  (cd "$W" && bash -c "$install" > "$D/install.log" 2>&1) || finish INSTALL_FAILED "$(tail -n 20 "$D/install.log")"
}

typecheck() {  # <round>: AGENT_TEAM_MERGE_CHECK, else the Verify setting
  local check=${AGENT_TEAM_MERGE_CHECK:-}
  [ -n "$check" ] || check=$(setting Verify)
  if [ -z "$check" ]; then
    grep -qs 'No merge check' "$D/notes.md" || echo "- No merge check ran: set Verify or AGENT_TEAM_MERGE_CHECK." >> "$D/notes.md"
    return 0
  fi
  (cd "$W" && bash -c "$check" > "$D/typecheck-$1.log" 2>&1) && return 0
  { echo "- The merge check \`$check\` fails; full log in $D/typecheck-$1.log:"; tail -n 30 "$D/typecheck-$1.log"; } > "$D/typecheck-$1.md"
  return 1
}

review() {  # <round>; sets verdict
  sort -u "$D/codex-files.txt" "$D/overlap.txt" > "$D/review-files.txt"
  : > "$D/vs-ours-$1.patch" && : > "$D/vs-theirs-$1.patch"
  if [ -s "$D/review-files.txt" ]; then
    nul "$D/review-files.txt" | xargs -0 git -C "$W" diff HEAD -- > "$D/vs-ours-$1.patch"
    nul "$D/review-files.txt" | xargs -0 git -C "$W" diff "$REF" -- > "$D/vs-theirs-$1.patch"
  fi
  fill merge-review.md "$1" > "$D/review-$1.brief.md"
  rm -f "$D/review-$1.md"
  run_model merge read-only "$W" "$D/review-$1.brief.md" "$D/review-$1.md"
  if [ "$?" = 4 ]; then
    verdict=CLEAN
    echo "- The merge review did not run: no headless engine (codex, agy, claude). Review OVERLAP yourself." >> "$D/notes.md"
    return
  fi
  verdict=$(sed -nE 's/^VERDICT: (CLEAN|CHANGES|DECISION)[[:space:]]*$/\1/p' "$D/review-$1.md" 2> /dev/null | tail -n 1)
}

if [ "${2:-}" = --decide ]; then
  { [ -r "${3:-}" ] && g rev-parse -q --verify MERGE_HEAD > /dev/null; } \
    || { echo "usage: merge.sh <worktree> --decide <file> (empty or /dev/null to resume), while a merge is stopped" >&2; exit 64; }
  D=$(cat "$ROOT/current" 2> /dev/null)
  { [ -n "$D" ] && [ "$(cat "$D/merge-head" 2> /dev/null)" = "$(g rev-parse MERGE_HEAD)" ] \
    && [ "$(cat "$D/head" 2> /dev/null)" = "$(g rev-parse HEAD)" ]; } \
    || { echo "The merge in progress is not the one merge.sh started; finish or abort it by hand." >&2; exit 2; }
  REF=$(cat "$D/ref") MB=$(cat "$D/base")
  cp "$3" "$D/findings.md"
  : > "$D/open.md"
  ROUNDS=decide
else
  REF=${2:?usage: merge.sh <worktree> <ref>}
  if g rev-parse -q --verify MERGE_HEAD > /dev/null; then
    echo "A merge is already in progress: $(cat "$ROOT/current" 2> /dev/null)/summary.md; resume it with --decide." >&2
    exit 2
  fi
  D=$ROOT/$(date -u +%Y%m%dT%H%M%SZ)
  mkdir -p "$D" && echo "$REF" > "$D/ref"
  : > "$D/findings.md" && : > "$D/open.md"
  [ -z "$(g status --porcelain --untracked-files=no)" ] || finish DIRTY_WORKTREE "Commit the uncommitted changes first."
  case $REF in origin/*) g fetch -q origin "${REF#origin/}" || finish FETCH_FAILED ;; esac
  g merge-base --is-ancestor "$REF" HEAD && finish UP_TO_DATE
  MB=$(g merge-base HEAD "$REF")
  echo "$MB" > "$D/base"
  comm -12 <(g diff --name-only "$MB" HEAD | sort) <(g diff --name-only "$MB" "$REF" | sort) > "$D/overlap.txt"
  g merge --no-commit --no-ff "$REF" > "$D/merge.log" 2>&1
  g rev-parse -q --verify MERGE_HEAD > /dev/null || finish MERGE_FAILED "$(tail -n 20 "$D/merge.log")"
  echo "$D" > "$ROOT/current"
  g rev-parse MERGE_HEAD > "$D/merge-head"
  g rev-parse HEAD > "$D/head"
  g diff --name-only --diff-filter=U > "$D/conflicted.txt"
  grep -vE "$LOCKFILES" "$D/conflicted.txt" > "$D/codex-files.txt"
  while read -r f; do mkdir -p "$D/conflicts/$(dirname "$f")" && cp "$W/$f" "$D/conflicts/$f"; done < "$D/codex-files.txt"
  ROUNDS="1 2"
fi

conflicts=false writer=false
[ -s "$D/codex-files.txt" ] && conflicts=true
if [ "$ROUNDS" = decide ]; then [ -s "$D/findings.md" ] && writer=true; else writer=$conflicts; fi
verdict="" pending=""
for n in $ROUNDS; do
  pending=""
  if $writer; then
    { fill merge-writer.md "$n"; [ -s "$D/findings.md" ] && { printf '\n## Findings\n\n'; cat "$D/findings.md"; }; } > "$D/brief-$n.md"
    run_model merge workspace-write "$W" "$D/brief-$n.md" "$D/result-$n.md"
    rc=$?
    [ "$rc" = 4 ] && finish NEEDS_DECISION "No headless engine (codex, agy, claude): resolve the conflicts with an opus subagent on $D/brief-$n.md (or by hand), then run: merge.sh $W --decide /dev/null"
    [ "$rc" = 0 ] || finish WRITER_FAILED "INSPECT $D/result-$n.md and any $D/result-$n.events.jsonl (exit 3: usage limit, no Codex fallback)"
    left=$(markers)
    decisions=$(decision_lines "$D/result-$n.md")
    if [ -n "$left" ] || [ -n "$decisions" ]; then
      { [ -z "$decisions" ] || echo "$decisions"; [ -z "$left" ] || echo "Conflict markers remain in: $left"; } > "$D/open.md"
      finish NEEDS_DECISION "Decide each item in OPEN, write the choices to a file, then run: merge.sh $W --decide <file>"
    fi
  fi
  deps
  if ! typecheck "$n"; then
    if $writer; then cp "$D/typecheck-$n.md" "$D/findings.md"; pending="merge check"; continue; fi
    cat "$D/typecheck-$n.md" >> "$D/open.md"
  fi
  if $conflicts || [ -s "$D/overlap.txt" ]; then
    review "$n"
    case $verdict in
      CLEAN) ;;
      DECISION)
        grep -v '^VERDICT:' "$D/review-$n.md" > "$D/open.md"
        finish NEEDS_DECISION "The reviewer found a choice the merge cannot make alone; decide it, then run: merge.sh $W --decide <file>"
        ;;
      CHANGES)
        if $writer; then grep -v '^VERDICT:' "$D/review-$n.md" > "$D/findings.md"; pending=review; continue; fi
        grep -v '^VERDICT:' "$D/review-$n.md" >> "$D/open.md"
        ;;
      *) finish REVIEWER_FAILED "INSPECT $D/review-$n.md and any $D/review-$n.events.jsonl" ;;
    esac
  fi
  break
done
if [ -n "$pending" ]; then
  cp "$D/findings.md" "$D/open.md"
  finish NEEDS_DECISION "The $pending still fails after the last round; decide the fix, then run: merge.sh $W --decide <file>"
fi

{ cat "$D/conflicted.txt"; g diff --name-only; } | sort -u | while IFS= read -r f; do
  [ -e "$W/$f" ] || [ -n "$(g ls-files -- "$f")" ] && echo "$f"
done > "$D/staged.txt"
[ -s "$D/staged.txt" ] && nul "$D/staged.txt" | xargs -0 git -C "$W" add -A --
g commit --no-edit > "$D/commit.log" 2>&1 || finish COMMIT_FAILED "$(tail -n 20 "$D/commit.log")"
rm -f "$ROOT/current"
[ -s "$D/open.md" ] && finish MERGED_FOLLOW_UP "Committed. Main's changes break this branch as OPEN shows: land a fix unit before pushing."
finish MERGED "REVIEW ${verdict:-not needed}"
