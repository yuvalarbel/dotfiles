---
name: merge-plan
description: Merge plan for a set of pull requests - merge order, what each does, why it matters to the end goal, and who should review it. Use on "merge plan", "what do I merge first", or "summarize my PRs for review".
argument-hint: [PR numbers or URLs | branch | ticket] [end goal]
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
"What it does" unclear.

**Order**: a PR whose base is another PR's branch merges after it. Then deploy order: per the repo's
AGENTS.md, a backend change a client depends on merges, and is confirmed live, before the client
change. PRs in sibling repos take their place in the same order.

**Sessions**: when the PRs were built in more than one agent session (an implementation lead's
workers, parallel sessions), find the session in charge of each PR. Take it from the caller's
dispatch file when it names one; otherwise by runtime (the caller's run notes name it; called alone,
the desktop app's session tools first, then `HERDR_ENV=1`): in the Claude desktop app, list sessions
with `mcp__ccd_session_mgmt__list_sessions` (`include_archived: true`) and match on `prNumber`, then on
the PR's head branch; in herdr, match `herdr agent list` panes on the PR's head branch (check each
pane's cwd). Elsewhere, leave the session column out. A PR with no
matching session gets "no session found", never a guess.

**Reviewer**: who understands the part of the code this PR changes, not just who touched its files.

Three stages, all PRs at once. A runtime without Claude subagents runs them inline.

1. **Candidates** (you, one command per PR, no subagent): the `.github/CODEOWNERS` team for its
   paths, and the most frequent recent authors of its files
   (`git log --since=12.months --format='%an' -- <files> | sort | uniq -c | sort -rn`), leaving out
   the user and bots. Keep the top four.
2. **Evidence swarm**: one Haiku subagent (`model: "haiku"`) per probe, every probe of every PR in
   parallel. Give each the PR number, its paths and one probe; it returns at most three lines
   of facts with PR numbers and no opinion. The probes:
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

A numbered list in merge order. Per PR, at most eight lines:

1. **Link** and title, its state in a few words (draft or ready, CI, approvals), and the PR it must
   merge after. When the PRs span sessions, add the session in charge: in the desktop app `[its title](#<sessionId>)`
   in chat, or its `link` in a file; in herdr its agent name and pane id.
2. **What it does**: the concrete change, checkable against the diff.
3. **Why**: written for a reader who knows only the end goal. In one or two plain sentences: which
   part of that goal this PR delivers or unblocks (what works, or becomes possible, once it merges),
   and what still waits on later PRs. Every term is either in the end goal or explained in the
   sentence; plan sections, requirement ids and internal labels stay out.
4. **Reviewer**: one or two teammates, the judge's pick, each with what they own here in a few
   words ("built the window bounds in #42, reviewed both follow-ups"). Name them; the user
   requests the reviews.

Show it in chat. When a caller names a file, write it there as well.
