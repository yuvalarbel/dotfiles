# Run state

Loaded by the design lead and the implementation lead. Other roles reach a section of it through
their own role file's pointer, and the bookkeeping subagents through their brief. Linear, the pages
and `dry-run`: [`outside-effects.md`](outside-effects.md).

## Files

`RUN` is the run directory. Each file's writer is listed below (`protocol.md` Principle 1).

| File | Writer | Holds |
| --- | --- | --- |
| `plan.md` | Design lead | Goal, revision, base, steps, the dependency graph, and the lifecycle → Linear status mapping ([template](../templates/plan.md)) |
| `decisions.md` | Every decider, through `scripts/decide.mjs` only | `D-<n>`: decision, rationale, decided by, affected steps, the rule ids it adds or changes, what it replaces, revision. The history and the reasons, not what holds now. |
| `rules.md` | Design lead only; a design branch proposes edits with its `decision` | The current rules, one section per topic, each with its source `D-` ids (§ Current rules, [template](../templates/rules.md)) |
| `conformance/<date>.md` | Design lead | A conformance pass's deviations, each open or fixed, appended one line each (`roles/design-lead.md` § Conformance pass) |
| `roster.md` | Design lead only. On `restart <role>` the root sends it the new id (`context.md` § A session that died or is stuck), and it replaces that role's entry on receipt; a restarted design lead writes its own (**self**) on its first turn | Each standing role: its active session id, model, checkpoint path; each advisor and what it knows |
| `steps/<id>/brief.md` | Design lead | The step's brief ([template](../templates/brief.md)) |
| `mandates/<topic>.md` | Design lead | A design branch's mandate ([template](../templates/mandate.md)) |
| `mandates/summaries/<topic>.md` | That design branch | Its summary, marked `interim` or `final`: decisions, what is open, `## Changes to current rules`, `## Also knows about` (`roles/design-branch.md` § Done when) |
| `research/index.md` | Design lead | One row per research topic: topic, owner, question (`research.md` § Topics and ids) |
| `research/<topic>/<n>-<slug>.md`, `research/<topic>/raw/<n>/` | The topic owner's `research` subagent; the owner when the runtime refuses that write, and for a copied `research-verify` result | One research note: findings with quoted excerpts, never a decision; saved source snapshots (`research.md` § The note) |
| `research/<topic>/synthesis.md` | The topic owner's `research` subagent, or the owner when that write is refused | Agreements, conflicts, gaps and verified claims across the topic's notes (`research.md` § Synthesis) |
| `state.md` | Implementation lead | `## Current`: a table `\| Step \| State \| Since \| Evidence \|`, one row per step |
| `dispatch.md` | Implementation lead | Per step: worker id, slot, branch, worktree, base SHA, write owner, proposal id (where the runtime has proposals), PR URL |
| `progress.md` | Implementation lead | Per round: each step's state and stall count; is the plan satisfied, looping or progressing; the next action |
| `slots/<slot>.md`, `slots/<slot>.go` | Implementation lead; the held worker deletes its own `.go` | A held worker's assignment, and its start signal |
| `steps/<id>/criteria.md` | Tester | Acceptance criteria, written before coding, with a revision line |
| `steps/<id>/evidence.md` | Tester; the worker appends its suite and mutation results | SHA-tagged results: suites, mutations, e2e, `/prove-it`, goal check, combined tests, equivalence notes |
| `steps/<id>/artifacts/<SHA>/T<n>-<group>/` | Tester, copying a runner's verified staging folder | A scenario group's `scenarios.md`, the runner's `results.md`, and the artifact files its cases cite (`roles/tester.md` § On a `test-request`, steps 5–7) |
| `test-queue.md` | Tester | Every open test request: id, step, SHA, kind, criteria revision (`Rev`), priority, state (`superseded` included), the request verbatim, each group's environment (`roles/tester.md` § Every turn) |
| `envs.md` | Tester | Every test environment of the run: kind, step, group, SHA, lease, size, stop time, state, under a `cleanup:` line while a cleanup wake is pending (`test-envs.md` § The pool) |
| `scenarios.md` | Tester | The run's journeys, `J-<n>`, mapped to criteria ids, with each one's last replay |
| `regression/<SHA>.md` | Tester | A regression replay's verdict per journey on a default-branch SHA, with each group's folder in `regression/<SHA>/` |
| `steps/<id>/worker.md` | Worker | Checkpoint plus heartbeat ([template](../templates/checkpoint.md)) |
| `steps/<id>/review.md` | Worker | Each finding: fixed, disproved, accepted risk or unresolved; `## Advisory`; `## Local decisions` |
| `steps/<id>/verdict.md` | Prod monitor | The verify report, with the plan revision it checked against |
| `monitor/windows.md` | Prod monitor | The last poller event handled, and one row per merged step: plan revision, services, signals, merge, deploy, window end, last and next check, verdict ([template](../templates/windows.md)) |
| `monitor/probes/<id>.json` | Prod monitor | The step's deploy command, signal queries and manual check names for `scripts/prodwatch.mjs`; deleted on the final verdict |
| `monitor/sweep.md` | Prod monitor | Each cross-step sweep and its findings |
| `monitor/.prodwatch/` | `scripts/prodwatch.mjs` | Its state, sample `log`, event journal, `summary.md` and lock; the script's usage header describes each |
| `asks/<role or step id>.md` | That owner | Its open asks to the user (`protocol.md` § Routing) |
| `inbox/<name>/<UTC stamp>-<sender>.md`, `inbox/<name>/read/` | herdr: the sender writes each message file once; `scripts/mirror.sh` moves a remote sender's into the root's inboxes and a remote recipient's into its mirror; the recipient moves it to `read/` | One message per file ([`runtimes/herdr.md`](runtimes/herdr.md) § Messages) |
| `setup.md` | Root | Runtime, writer, placement and every model key's model and effort for the run ([`setup.md`](setup.md)) |
| `kickoff.md` | Root | Plan source, sources by priority group, `## Advisors`, user notes, mode, `## Run notes` |
| `skill-feedback.md` | Every session, append-only | Problems with the skill, in the format at its top |
| `checkpoints/<role>.md` | That role | Checkpoint for the standing roles (`protocol.md` § Checkpoint and STOP). The root's gets `closing <date>`, then `closed <date>` (`SKILL.md` § Done when): only `closed` ends the run for `focus`, run-board events and board refreshes |
| `STOP` | Implementation lead (budget guard, or the user's word), or the user | When present, every role pauses. Line 1 starts with `budget` or `user`. |
| `.watch/log`, `.watch/state.json`, `.watch/lock` | The watcher | Every PR state change it saw; what it already reported, its queue of events, each printed again until a start acknowledges it (`--ack`; backoff: `watch.mjs`'s usage header); the running watcher's pid, so one runs per RUN |
| `slots/<slot>.capacity` | Implementation lead | A step waiting for room, and its destination: `local` or a workspace ([`placement.md`](placement.md) § Releasing) |
| `workspaces/<name>.md` | The workspace's creator | A remote workspace this run created: creator, roles on it, created at. Its creator deletes it once empty; the root deletes the rest at run close |
| `mirrors/<name>.env`, `mirrors/<name>.ok`, `.incoming/`, `.outgoing/`, `.mirror.*` | `scripts/mirror.sh` (started by the role's starter) | A remote role's mirror registration and health; files in transit ([`placement.md`](placement.md) § The RUN mirror) |
| `.append/` (on a remote role's mirror only) | `scripts/append.sh` on that machine; `scripts/mirror.sh` pulls each part and applies it on the root's machine | Append parts in transit to other `RUN` files ([`placement.md`](placement.md) § The RUN mirror) |
| `events/<step id>.jsonl` | `unit.sh`, `merge.sh` and `ci.sh`, append-only, once the step's worktree is linked; a remote worker's arrive through its mirror | One line per unit round, merge and CI outcome ([`run-board.md`](run-board.md) § Events) |
| `board.md`, `.board/` | `scripts/render.mjs` only, under `.board/lock` | The run board, the Status page candidates, and the last publish receipt `page.json` ([`run-board.md`](run-board.md)) |

## Current rules

`rules.md` says what holds now. Briefs, criteria, reviews and answers about decided behaviour cite
its rule ids, never a `D-` id alone.

- A rule keeps its id (`R-<topic>-<n>`) for life and is specific enough to test: lists in full, never
  "the usual filters". It names its source `D-` ids and who confirmed each (user, design lead, branch).
- Open questions live in its `## Open`, not in a separate file.
- When `decisions.md` and `rules.md` disagree, `rules.md` wins, and the disagreement is a defect
  fixed in the same turn.
- A rule change bumps `rules.md`'s revision line, not `plan.md`'s.
- A run without `rules.md`, or with suspected drift, follows [`consolidation.md`](consolidation.md).

## Step lifecycle

```
planned → criteria-ready → in-progress → pr-open → ready-to-merge → merged → VERIFIED
                                       ↘ dry-run-done (dry-run only)
          blocked (from any active state)                                    ↘ FAILED | INCONCLUSIVE
```

| State | Evidence that moves a step into it |
| --- | --- |
| `criteria-ready` | `criteria.md` holds checkable acceptance statements, edge cases, and the tier that proves each one, with none provisional |
| `in-progress` | The worker's first heartbeat |
| `dry-run-done` | The worker reported its head SHA, `evidence.md` has that SHA's results and a `GOAL_CHECK` line |
| `pr-open` | `dispatch.md` has a PR URL |
| `ready-to-merge` | The worker's merge ask holds on the head SHA (`roles/worker.md` § When the PR opens). With **Merge deps**: every Merge dep is VERIFIED and each of its PR merge commits is an ancestor of the head; the lead's `ready-to-merge <SHA>` certifies only that (§ Dependency clearance below). A stack's lower layers may be offered earlier (`stacking.md` § Babysit). |
| `merged` | `gh pr view` shows `MERGED` |
| `VERIFIED` / `FAILED` / `INCONCLUSIVE` | `verdict.md` (`roles/monitor.md`). INCONCLUSIVE is never a pass. |
| `dropped` | The user dropped the step after its PR closed unmerged (a `D-` entry). It settles the step for the run's Done, never for a dependency. |

### Dependency clearance

For a step with **Merge deps** (`RUN/plan.md`), the implementation lead sends the PR's owner `status`
`ready-to-merge <SHA>`, once per SHA, owner and `plan.md` revision (a revision changing the step's Merge deps
voids earlier ones), when, for the head of the PR being offered (in a stack, the
lowest open layer's), every Merge dep step is VERIFIED and the merge commit of each of its PRs
(`gh pr view <url> --json mergeCommit`) is an ancestor of that SHA (`git merge-base --is-ancestor
<merge commit> <SHA>`, after `git fetch origin <default branch> <SHA>`; only exit 1 means missing;
another failure is retried). Nothing else: the owner's merge ask covers CI, threads and evidence, and that
SHA's own tests, on a head holding those merges, are the combined proof, so a dependency's branch,
deleted after its squash merge, is never read. For a head missing a merge commit, the lead orders the owner a
base merge (`pr-delivery.md` § Babysit, Main), and the new head is tested again. A combined test of an unmerged pair
(`test-envs.md` § Combined test) is an early warning and clears nothing. The owner sends the lead a
`status` with each new head SHA of such a step (in a stack, each layer's).
