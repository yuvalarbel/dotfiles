# Stacking

Each layer is one branch and one PR, bottom to top: a `gh stack` stack when the `gh-stack` extension is
installed (`gh stack --help` succeeds), otherwise plain stacked branches (below). This file changes
[`loop.md`](loop.md) and [`../SKILL.md`](../SKILL.md) as follows; `$S` is as in `loop.md`.

## Layout

- The whole stack is one ticket. The bottom layer is the worktree's branch and keeps its name; each
  layer above follows [`../SKILL.md`](../SKILL.md) § Branch with its own description. The trunk, the
  default branch freshly fetched, is the layer below the bottom.
- Each layer in `## Layers` also names its branch and its **check**: its units' test commands, the
  build or typecheck of what it touches (the `Verify` setting scoped to it, when it can be), and the
  integration tier when it touches a real dependency.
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
- After it: on each layer above, run `bash $S/merge.sh <worktree> <layer below>` and handle it as
  `loop.md` § Babysit, Main says, then `git push` each branch; `gh stack rebase` and
  `sync` would rewrite published commits.

## Steps (`SKILL.md` numbering; an `agent-team` worker maps them per its role file)

| Step | Change for a stack |
| --- | --- |
| 4. Units | `gh stack init <worktree branch>` before writing code (without `gh stack`: skip it). A layer is finished when its check passes on its own branch and its layer review is done; only then does `gh stack add <branch>` (without `gh stack`: `git switch -c <branch>` from the finished layer) start the next. Done when every layer is finished and step 4's own done condition holds on the top layer. |
| 5. Layer review | Per layer, with the layer below as the base of every review and the diff boundary. |
| 6. E2e | `gh stack push`, then run it on the top layer's branch, served in the e2e environment. |
| 7. Prove | First each layer below the top, bottom to top: base the layer below, candidate its head, claims what it delivers and that it is deployable alone, proven by its check on its own branch, not by the layers above. **Then the full-stack proof, which decides done and also proves the top layer**: base the trunk, candidate the top layer's head, claims the ticket's whole definition of done. Write each proof to `.agent-team/proofs/<layer>.md` (or `full-stack.md`). Record `FULL_STACK_PROOF=<top head sha>` in `.agent-team/progress.md`; a later push to any layer moves the top's head and reopens the claims it touches. |
| 9. PRs | `gh stack submit --auto` (drafts), then set each PR's title, body and ticket link (`SKILL.md` step 9) with `gh pr edit`. Each body carries its layer's Testing Notes; the top PR also carries the full-stack proof, which every lower PR links. |

## Babysit

- One watcher per PR. A push that moves a PR's head after its watcher stopped at `ready` restarts
  that watcher. Bind the bottom open PR for status (`loop.md` § Babysit).
- A merge from main lands once on the bottom layer, then carries up; every watcher then resumes.
- A `ready` on a lower PR skips the goal check; the top PR's `ready` runs it on
  `git diff origin/<default branch>...<top branch>`.

**Done** when every PR meets `loop.md` § Babysit's Done on its current head (blocked only on human review or on
the layer below also counts), the full-stack proof is `PROVEN` or its `## Unproven` list is written (`SKILL.md` step 7), and `FULL_STACK_PROOF` and
`GOAL_CHECK` both name the top layer's current head.
