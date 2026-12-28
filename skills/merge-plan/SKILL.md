---
name: merge-plan
description: Merge plan for a set of PRs - order, what each does, why it matters, who should review it. Use on "merge plan".
argument-hint: "[PR numbers or URLs | branch | ticket] [end goal] [no-reviewers] [with-focus]"
---

# Merge plan

Lay out a set of PRs as a plan the user can act on: what to get approved and merged, in what order,
and why each one matters.

## Inputs

- **PRs**: those `$ARGUMENTS` names (numbers, URLs, a branch, a stack, or a ticket id whose PRs to
  find with `gh pr list --search <id>`). With none named: the PRs this session opened or worked on,
  then the open PRs on the current stack (`gh stack view` when `gh stack --help` succeeds; otherwise
  `gh pr list --head <current branch>` and the PRs based on it). If that still finds nothing, ask.
- **End goal**: the outcome the user is after, in their words, from the first source that has it:
  the goal in `$ARGUMENTS`, `TASK` in `.agent-team/progress.md`, the ticket's title and
  description, or the user's first request in this conversation.

## Gather

Per PR, with `gh pr view <pr> --json number,url,title,body,state,isDraft,baseRefName,headRefName,reviewDecision,mergeStateStatus,statusCheckRollup`
and `gh pr diff <pr> --name-only`. Read diff hunks only when the title, body and file list leave
"What it does" unclear. In an `agent-team` run (`RUN/dispatch.md` exists), also run
`pr-gate.sh --run <RUN> <PRs...>` and mark every `BLOCKED` PR as blocked with its gate reasons (missing
tester proof, `GOAL_CHECK`, `/prove-it`, or pre-PR skills) — never classify it as ready to merge or
awaiting human approval only.

**Order**: a PR whose base is another PR's branch merges after it. Then deploy order: per the repo's
AGENTS.md, a backend change a client depends on merges, and is confirmed live, before the client
change. PRs in sibling repos take their place in the same order.

**Sessions**: when the PRs were built in more than one agent session (an implementation lead's
workers, parallel sessions), find the session in charge of each PR. Take its id and link from the
caller's `dispatch.md` / `roster.md` when present; otherwise by runtime (Run notes name it; called alone,
T3 Code MCP tools first, then Claude desktop session tools, then `HERDR_ENV=1`):
- **T3 Code**: `t3_thread_list(includeSubagents: true)` matched on linked PR or head branch; use the
  returned `link` (`[Title](t3-thread://...)`) verbatim.
- **Claude desktop**: `mcp__ccd_session_mgmt__list_sessions` (`include_archived: true`), matching on
  `prNumber` then head branch; link as `[title](#<sessionId>)` in chat or its `link` in a file.
- **herdr**: match `herdr agent list` panes on the PR's head branch (pane cwd); name agent and pane id.

Elsewhere, leave the session out. A PR with no matching session gets "no session found", never a guess.

**Focus items** (whenever `RUN/asks/*.md` exist, or the user asks to fold in focus points): read all open
`RUN/asks/*.md` lines (dropping lines whose owner session is closed or settled by a later `D-` decision),
plus `RUN/progress.md` and `RUN/dispatch.md` for non-PR actions needing the user — reading or answering a
session, deciding an open question, approving a gate, or starting/replacing a worker (`go N`/`next N`).

**Reviewer** (skip this whole section when `no-reviewers` / `-reviewers` is given, or when called from
`agent-team`'s implementation lead): who understands the part of the code this PR changes, not just who
touched its files.

**A PR in another repo** is looked up against that repo: every `gh` call takes `-R <owner/repo>`,
CODEOWNERS comes from `gh api repos/<owner/repo>/contents/.github/CODEOWNERS`, and the `git log` steps
run in a local clone of it (`git -C <clone>`, such as a sibling checkout). With no clone, skip the
`git log` steps, rank from CODEOWNERS and `gh` searches alone, and say so in the Reviewer line.

Three stages, all PRs at once. A runtime without Claude subagents runs them inline.

1. **Candidates** (you, one command per PR, no subagent): the `.github/CODEOWNERS` team for its
   paths, and the most frequent recent authors of its files
   (`git log --since=12.months --format='%an' -- <files> | sort | uniq -c | sort -rn`), leaving out
   the user and bots. Keep the top four.
2. **Evidence swarm**: one Haiku subagent (`model: "haiku"`) per probe, every probe of every PR in
   parallel. Give each the PR number, its repo (and clone path, when not this
   one), its paths and one probe; it returns at most three lines of facts with PR numbers and no opinion. The probes:
   - per candidate, **built**: their commits on these paths and directories
     (`git log --author=<name> --format='%h %s' -- <paths>`), the three largest of those PRs opened
     (`gh pr view <n> --json title,body,files`), and in a phrase each, the concept it built;
   - per candidate, **reviewed**: the merged PRs on these paths they reviewed
     (`gh pr list --state merged --search "reviewed-by:<login>"`, kept to those touching the paths);
   - per PR, **origin**: who created the files or the concept
     (`git log --diff-filter=A --format='%h %an %s' -- <paths>`).
3. **Judge**: one Sonnet subagent (`model: "sonnet"`) per PR, in parallel, given the PR's title and
   one-line purpose and its probes' facts. It drops a candidate whose commits here are only sweeps
   (renames, lint, formatting, dependency bumps, mass refactors), picks whoever built, designed or
   repeatedly reviewed the specific concept this PR changes (recency breaks ties), and returns one or
   two names, each with what they own here in a few words.

## Output

One numbered list ordered by highest-leverage unblock first (blocking user gates and PRs that unlock the
most downstream work at the top, strictly respecting PR dependency and deploy order). Fold non-PR focus
items into this same list alongside PRs whenever gathered.

- **Per PR** (at most eight lines):
  1. **Clickable PR link** (`[#N](url)`) and title, state in a few words (draft/ready, CI, approvals),
     dependency (`after #M` if any), and **clickable responsible session link** (when multi-session).
  2. **What it does**: concrete change, checkable against the diff.
  3. **Why**: one or two plain sentences for a reader who knows only the end goal (what this delivers or
     unblocks, and what waits on later PRs; no internal labels or requirement ids).
  4. **Reviewer** *(omit when skipped)*: one or two teammates, the judge's pick, each with what they own
     here in a few words ("built the window bounds in #42, reviewed both follow-ups").
- **Per non-PR focus item** (1–2 lines):
  1. **Action** (`Read`, `Answer`, `Decide`, `Start worker`, `Approve`) + **clickable session link** +
     the exact thing to read, answer, decide, or type (and what it unblocks).

Show it in chat. When a caller names a file, write it there as well.
