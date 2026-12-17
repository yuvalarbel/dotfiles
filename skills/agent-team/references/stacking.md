# Stacking

Each layer is one branch and one PR in a `/gh-stack` stack, bottom to top; this file changes
[`implement.md`](implement.md), [`pr-delivery.md`](pr-delivery.md) and [`solo.md`](solo.md) as follows; `$S` is as in `implement.md`.

## Layout

- The whole stack is one ticket. The bottom layer is the worktree's branch and keeps its name; each
  layer above follows [`solo.md`](solo.md) § Branch with its own description. The trunk, the
  default branch freshly fetched, is the layer below the bottom.
- Each layer in `## Layers` also names its branch and its **check**: its units' test commands,
  the typecheck or build of the packages it touches, and the integration tier when it touches a real
  dependency.
- Briefs and reviews also carry the unit's layer purpose; the writer keeps to that layer's concern.
- One event's findings form one unit per layer they touch, lowest first, named
  `fix-<layer>-<source>-<k>`. Check out its layer (`gh stack checkout <branch>`) before the unit
  starts; after the step's or event's last commit there, carry the change up.

## Without `gh stack`

When `gh stack --help` fails, use plain stacked branches: create each layer's branch from the layer
below (`git switch -c <branch>`), push each with `git push -u origin <branch>`, and open each PR with
`gh pr create --draft --base <layer below>` (the bottom against the default branch). Wherever this file
says `gh stack checkout`, `top`, `push` or `submit`, use `git switch` and these commands; carry changes
up with `merge.sh` from the start (`gh stack rebase --upstack` has no equivalent before the first push).

## Carrying a change up

Update every layer above, bottom to top, re-run each one's check, then return to the top
(`gh stack top`):

- Before the first push: `gh stack rebase --upstack`.
- After it: on each layer above, run `bash $S/merge.sh <worktree> <layer below>` and act on it as
  `pr-delivery.md` § Babysit, Main says, then `git push` each branch; `gh stack rebase` and
  `sync` would rewrite published commits. This replaces `/babysit-pr`'s `base-updates.md` stack row
  (`gh stack sync`, then `gh stack push`) too: in this skill a published layer only takes merges.

## Steps (`solo.md` numbering; a worker maps them per `roles/worker.md` § Implement)

| Step | Change for a stack |
| --- | --- |
| 4. Units | `gh stack init <worktree branch>` before writing code (without `gh stack`: skip it), then check each branch head against your commits and restore a moved one with `git branch -f <branch> <sha>` from the reflog. A layer is finished when its check passes on its own branch and its layer review is done; only then does `gh stack add <branch>` (without `gh stack`: `git switch -c <branch>` from the finished layer) start the next. Done when every layer is finished and step 4's own done condition holds on the top layer. |
| 5. Layer review | Per layer, with the layer below as the base of every review and the diff boundary. |
| 6. E2e | `gh stack push`, then run it on the top layer's branch, served in the e2e environment. |
| 7. `/prove-it` | Each proof as `solo.md` step 7 runs it (evidence only, never its § Publish). First each layer below the top, bottom to top: base the layer below, candidate its head, claims what it delivers and that it is deployable alone, proven by its check on its own branch, not by the layers above. **Then the full-stack proof, which decides done and also proves the top layer**: base the trunk, candidate the top layer's head, claims the ticket's whole definition of done. Archive each proof to `.agent-team/proofs/<layer>/` (or `full-stack/`) when it ends, and restore it into `.proof/` before rerunning it. Record `FULL_STACK_PROOF=<top head sha>` in `.agent-team/progress.md`; a later push to any layer moves the top's head and reopens the claims it touches. |
| 9. PRs | `gh stack submit --auto` (drafts), then apply `/create-pr`'s title, body and ticket link to each PR with `gh pr edit`. Each body carries its layer's `## Evidence` (`pr-delivery.md` § Babysit, Evidence), written by you; the top PR's also carries the full-stack proof, which every lower PR links. |

## Babysit

- One watcher per PR. A push that moves a PR's head after its watcher stopped at `ready` restarts
  that watcher. Bind the bottom open PR for status (`pr-delivery.md` § Babysit).
- A merge from main lands once on the bottom layer, then carries up; every watcher then resumes.
- A `ready` on a lower PR skips the goal check; the top PR's `ready` runs it on
  `git diff origin/<default branch>...<top branch>`.

**The lowest open layer goes first, on its own.** Gate it alone (`bash $S/pr-gate.sh <its URL>`): once
it prints `READY` (`awaiting-review`: ask for its review first) and its layer proof is `PROVEN` or its
`## Unproven` list written, it is offered for merge whatever the layers above show. A worker sends the
merge ask at once (with Merge deps in its brief, once a `ready-to-merge` names that layer's head:
`state.md` § Dependency clearance); the top layer, last, meets `roles/worker.md`'s whole merge ask.
It keeps babysitting the layers above; `solo` offers it when it stops (**Done** below). Its command: with `gh stack`,
`gh stack merge --squash` from the stack's checkout in a terminal, picking this PR in its picker (a bare number is read as a stack number first); without it,
`gh pr merge <its URL> --squash --delete-branch --match-head-commit <the gated SHA>`. List the upper layers' open
threads in that offer, each a thread waiting on this merge; they stay open and visible, never resolved
early. After it merges (`READY <url> merged`): confirm the next layer's PR now targets the default
branch (`gh pr view <url> --json baseRefName`; if not, `gh pr edit <url> --base <default branch>`),
carry main up into it (§ Carrying a change up), push, gate it against its current head, and repeat.

**Done** when every PR is merged, or the lowest open layer is offered (or, `awaiting-review`, handed
off for review) and every layer above meets
`pr-delivery.md` § Babysit's Done on its current head except for threads waiting on a lower layer's
merge; one closed unmerged is terminal state 2. The full-stack proof is `PROVEN` or its `## Unproven`
list is written (`solo.md` step 7), and `FULL_STACK_PROOF` and `GOAL_CHECK` both name the top layer's
current head before the top layer is offered. `solo` then stops: at terminal state 1 when every open
layer prints `READY`; otherwise at terminal state 3, by the lowest open layer's latest gate line: `READY` without
`awaiting-review` offers its merge, naming the threads that wait on it; `awaiting-review` hands it off
for review instead.
