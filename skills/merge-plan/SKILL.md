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

## Output

A numbered list in merge order. Per PR, at most eight lines:

1. **Link** and title, its state in a few words (draft or ready, CI, approvals), and the PR it must
   merge after.
2. **What it does**: the concrete change, checkable against the diff.
3. **Why**: written for a reader who knows only the end goal. In one or two plain sentences: which
   part of that goal this PR delivers or unblocks (what works, or becomes possible, once it merges),
   and what still waits on later PRs. Every term is either in the end goal or explained in the
   sentence; plan sections, requirement ids and internal labels stay out.
4. **Reviewer**: one or two teammates, and why. Take the `.github/CODEOWNERS` team for its paths and
   the most frequent recent authors of its files
   (`git log --since=6.months --format='%an' -- <files> | sort | uniq -c | sort -rn`), leaving out
   the user and bots. Name them; the user requests the reviews.

Show it in chat. When a caller names a file, write it there as well.
