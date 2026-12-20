#!/usr/bin/env bash
# The merge-readiness gate. One line per PR: `READY <url> <head sha>` (mergeable), `READY <url> <head sha>
# awaiting-review` (GitHub blocks the merge with a required approving review pending: ready for human review,
# mergeability unconfirmed until the approval lands),
# `READY <url> merged`, or `BLOCKED <url> <head sha> <reason>[; <reason>…]`.
#   pr-gate.sh <pr url | number>…     (numbers resolve from the cwd's repository; a URL's host must be
#   github.com, the cwd's origin host or GH_HOST)
# Each PR is read as a /babysit-pr snapshot bound to its head (pr-snapshot.mjs), with the body, draft state,
# merge state and review decision read before it; then the snapshot and those fields are read again, and any
# change in them or in the reasons they give re-reads the PR.
# READY needs every effective check green and every required check reported, as /babysit-pr classifies
# them; no unresolved review thread; no reviewer whose latest approve-or-request review requests changes;
# not a draft; a merge state of CLEAN, HAS_HOOKS or UNSTABLE, or BLOCKED with review decision REVIEW_REQUIRED
# (awaiting-review); and one `## Evidence` section (outside code fences) with exactly one
# `Tested commit: <full SHA>` (or `<full SHA>, equivalent at <full head SHA>: <reason ending with a
# file>`) naming the head, at least one evidence row, every row with four filled cells, and every Result in every
# Evidence table starting `pass`, or `accepted risk:` and ending with a file (templates/evidence.md). Each
# record an equivalence or accepted risk ends with must exist: `RUN/<path>` under the run linked to the cwd's
# checkout ($AGENT_TEAM_SETUP, else its agent-team-setup.md link), `.agent-team/<path>` in the cwd's worktree, any
# other path a file in the cwd's repository at the head; a URL is no record.
# Code fences and HTML comments are not read. A merged PR is READY, so a stack is gated
# as it merges.
# AGENT_TEAM_PR_GATE_HOOK, when set, is an executable run as `<hook> <pr url> <head sha>`; a non-zero exit blocks with
# its first output line (an extra condition the repo defines).
# In a team run (when <worktree>/.agent-team/run links to RUN and step id), also requires RUN/steps/<id>/evidence.md to
# hold tester results (or an equivalence note) and `GOAL_CHECK <head> pass`, plus a `prove-it.md` artifact or `UNPROVEN`
# record on <head> when the repo has `.agents/skills/prove-it/SKILL.md`.
# Exit 0 all READY, 1 any BLOCKED, 64 usage.
set -euo pipefail

[ $# -gt 0 ] || { echo "usage: pr-gate.sh <pr url | number>..." >&2; exit 64; }
exec node "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/pr-snapshot.mjs" gate "$@"
