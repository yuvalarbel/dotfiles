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
  then the open PRs on the current stack (`gh stack view`). If that still finds nothing, ask.
- **End goal**: the outcome the user is after, in their words, from the first source that has it:
  the goal in `$ARGUMENTS`, `TASK` in `.autonomous-agent/progress.md`, the ticket's title and
  description, or the user's first request in this conversation.

## Gather

Per PR, with `gh pr view <pr> --json number,url,title,body,state,isDraft,baseRefName,headRefName,reviewDecision,mergeStateStatus,statusCheckRollup`
and `gh pr diff <pr> --name-only`. Read diff hunks only when the title, body and file list leave
"What it does" unclear.

**Order**: a PR whose base is another PR's branch merges after it. Then deploy order: per the repo's
AGENTS.md, a backend change a client depends on merges, and is confirmed live, before the client
change. PRs in sibling repos take their place in the same order.

**Sessions**: when the PRs were built in more than one Claude session (an implementation lead's
workers, parallel sessions), find the session in charge of each PR. Take it from the caller's
dispatch file when it names one; otherwise list sessions with
`mcp__ccd_session_mgmt__list_sessions` (`include_archived: true`) and match on `prNumber`, then on
the PR's head branch. A PR with no matching session gets "no session found", never a guess.

**Reviewer**: who understands the part of the code this PR changes, not just who touched its files.

Run steps 1 to 3 as one Haiku subagent per PR (`model: "haiku"`), all in parallel, each given the
PR number, its files, the user's name and these three steps; each returns at most five lines per
candidate (what they built or reviewed here, with PR numbers) and its pick. A runtime without Claude
subagents runs them inline. You choose from their returns and open a PR yourself only to settle a
tie.

1. Candidates: the `.github/CODEOWNERS` team for its paths, and the most frequent recent authors of
   its files (`git log --since=12.months --format='%an' -- <files> | sort | uniq -c | sort -rn`),
   leaving out the user and bots.
2. For the top four, find what they did in this area. Their commits on these files and their
   directories (`git log --author=<name> --format='%h %s' -- <paths>`), with the PR numbers in the
   subjects; open the three largest of those PRs (`gh pr view <n> --json title,body,files`); and the
   PRs on these paths they reviewed (`gh pr list --state merged --search "reviewed-by:<login>"`,
   kept to those touching the paths). Who created the files or the concept is in
   `git log --diff-filter=A --format='%h %an %s' -- <paths>`.
3. Drop a candidate whose commits here are only sweeps: renames, lint, formatting, dependency bumps,
   mass refactors. Choose whoever built, designed, or repeatedly reviewed the specific concept this
   PR changes. Recency breaks ties.

## Output

A numbered list in merge order. Per PR, at most eight lines:

1. **Link** and title, its state in a few words (draft or ready, CI, approvals), and the PR it must
   merge after. When the PRs span sessions, add the session in charge: `[its title](#<sessionId>)`
   in chat, or its `link` in a file.
2. **What it does**: the concrete change, checkable against the diff.
3. **Why**: written for a reader who knows only the end goal. In one or two plain sentences: which
   part of that goal this PR delivers or unblocks (what works, or becomes possible, once it merges),
   and what still waits on later PRs. Every term is either in the end goal or explained in the
   sentence; plan sections, requirement ids and internal labels stay out.
4. **Reviewer**: one or two teammates, chosen as in § Gather, each with what they own here in a few
   words ("built the window bounds in #13059, reviewed both follow-ups"). Name them; the user
   requests the reviews.

Show it in chat. When a caller names a file, write it there as well.
