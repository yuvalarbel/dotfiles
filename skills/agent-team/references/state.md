# Run state

Loaded by the design lead and the implementation lead. Other roles reach a section of it through
their own role file's pointer, and the bookkeeping subagents through their brief.

## Files

`RUN` is the run directory. Each file's writer is listed below (`protocol.md` Principle 1).

| File | Writer | Holds |
| --- | --- | --- |
| `plan.md` | Design lead | Goal, revision, base, steps, the dependency graph, and the lifecycle → tracker status mapping when the run uses a tracker ([template](../templates/plan.md)) |
| `decisions.md` | Every decider, through `scripts/decide.mjs` only | `D-<n>`: decision, rationale, decided by, affected steps, the rule ids it adds or changes, what it replaces, revision. The history and the reasons, not what holds now. |
| `rules.md` | Design lead only; a design branch proposes edits with its `decision` | The current rules, one section per topic, each with its source `D-` ids (§ Current rules, [template](../templates/rules.md)) |
| `conformance/<date>.md` | Design lead | A conformance pass's deviations, each open or fixed (`roles/design-lead.md` § Conformance pass) |
| `roster.md` | Design lead; the root on a restart | Each standing role: its active session id, model, checkpoint path; each advisor and what it knows |
| `steps/<id>/brief.md` | Design lead | The step's brief ([template](../templates/brief.md)) |
| `state.md` | Implementation lead | `## Current`: each step's state, since when, and the evidence |
| `dispatch.md` | Implementation lead | Per step: worker id, slot, branch, worktree, base SHA, write owner, proposal id (where the runtime has proposals), PR URL |
| `progress.md` | Implementation lead | Per round: each step's state and stall count; is the plan satisfied, looping or progressing; the next action |
| `slots/<slot>.md`, `slots/<slot>.go` | Implementation lead; the held worker deletes its own `.go` | A held worker's assignment, and its start signal |
| `steps/<id>/criteria.md` | Tester | Acceptance criteria, written before coding, with a revision line |
| `steps/<id>/evidence.md` | Tester; the worker appends its suite and related-test results | SHA-tagged results: suites, e2e, proofs, goal check, combined tests, equivalence notes |
| `steps/<id>/worker.md` | Worker | Checkpoint plus heartbeat ([template](../templates/checkpoint.md)) |
| `steps/<id>/review.md` | Worker | Each finding: fixed, disproved, accepted risk or unresolved; `## Advisory`; `## Local decisions` |
| `steps/<id>/verdict.md` | Prod monitor (runs with `Prod verify`) | The verify report |
| `asks/<role or step id>.md` | That owner | Its open asks to the user (`protocol.md` § Routing) |
| `kickoff.md` | Root | Plan source, sources by priority group, `## Advisors`, user notes, mode, `## Run notes` |
| `skill-feedback.md` | Every session, append-only | Problems with the skill, in the format at its top |
| `checkpoints/<role>.md` | That role | Checkpoint for the standing roles (`protocol.md` § Checkpoint and STOP) |
| `STOP` | Implementation lead (budget guard, or the user's word), or the user | When present, every role pauses. Line 1 starts with `budget` or `user`. |
| `.watch/log` | The watcher | Every PR state change it saw |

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
planned → criteria-ready → in-progress → pr-open → ready-to-merge → merged → VERIFIED (with a monitor)
                                       ↘ dry-run-done (dry-run only)
          blocked (from any active state)                                    ↘ FAILED | INCONCLUSIVE
```

A step is **done** at `VERIFIED` when the run has a prod monitor (`Prod verify` is set), and when it
has none, at `merged` once `evidence.md` has `MERGED <merge SHA> pass` (the tester's merged check, a
retest or an equivalence note). In `dry-run`, at `dry-run-done`. A step whose PR closed unmerged is
`blocked` on the user until they choose; a step they drop is `dropped`, recorded with `decide.mjs`,
and counts as settled for the run's Done (never as done for a dependency).

| State | Evidence that moves a step into it |
| --- | --- |
| `criteria-ready` | `criteria.md` holds checkable acceptance statements, edge cases, and the tier that proves each one, with none provisional |
| `in-progress` | The worker's first heartbeat |
| `dry-run-done` | The worker reported its head SHA, `evidence.md` has that SHA's results and a `GOAL_CHECK` line |
| `pr-open` | `dispatch.md` has a PR URL |
| `ready-to-merge` | All of these hold on the head SHA, directly or carried forward by an equivalence note: CI is green, no thread is unresolved, `evidence.md` shows every criterion passing and the goal check passing, combined tests pass with every step in its **Merge deps** column (`plan.md`), and every one of those steps is done |
| `merged` | `gh pr view` shows `MERGED` |
| `VERIFIED` / `FAILED` / `INCONCLUSIVE` | `verdict.md` (`roles/monitor.md`), runs with a monitor only. INCONCLUSIVE is never a pass. |

## Tracker mapping

By the `Tracker` setting. With `none` (the default), steps keep their plan ids (`S1`, `S2`, …),
branches carry them, and this section is skipped.

- Each step is one issue. **Reuse** an existing issue when a source names one, or when a search of the
  tracker finds a match: keep its assignee and status. **Create** one only for a step no issue covers:
  assigned to the user, with a one-sentence description and design reasoning under a `Design` heading.
- `github`: `gh issue create` / `gh issue edit`; lifecycle states become labels (`agent-team:<state>`),
  created on first use.
- `linear`: only with a Linear tool or skill installed. At kickoff, the design lead's `bookkeeping`
  subagent reads the team's workflow statuses and returns a mapping of each lifecycle state to one of
  them, written into `plan.md` § Tracker mapping. A state with no matching status (often `blocked`)
  maps to the nearest active one, plus a comment on the issue.
- `blocked` maps from a step's `status` that says `blocked`. `planned` is the state before `criteria-ready`.
- Branches carry the issue id, so PRs link to it.
- The implementation lead's round moves each issue's status as the evidence supports.

## Pages

Three shareable pages, each republished from the same file so its URL never changes. Publish on a
cadence: at most once every 30 minutes per page, batching changes. A `bookkeeping` subagent renders and
publishes them; its brief points here.

| Page | Source | For | Holds | Republished by, when |
| --- | --- | --- | --- | --- |
| **Plan** | `RUN/plan.md` | The team | Every step with its origin, owned files, dependencies, decisions, expected prod signals, and links to sub-plans owned outside the team | Design lead, on a revision |
| **Status** (the run board) | `RUN/board.md`, rendered from `state.md` | The team, the user and teammates | Each step's state in a line, with its PR link and verdict, plus what changed since the last update, and the open deviations in `RUN/conformance/`. No SHAs, owners or findings. | Implementation lead's round, when a step changed state |
| **Overview** | an HTML page (`RUN/overview.html`) | Teammates | The goal and why it matters, the steps in plain words with their state, what's next, the main risks. No internal jargon, ids only as links. | Design lead on a revision; the implementation lead's round when a step merges or is VERIFIED |

- When an artifact tool is available, publish all three with it (private until the user shares them),
  after loading its own guide before the first publish; publishing them is this skill's explicit ask.
  Without one, the pages are the `RUN` files themselves (`plan.md`, `board.md`, `overview.html`):
  link those.
- **Links:** for the user, name sessions with **link**; for teammates, link PRs and issues (the
  `Ticket URL` setting).
- **Pages carry no asks** (`protocol.md` § Routing).
- A **sub-plan owned outside the team** (`intake.md` step 6) is linked from the Plan page, and its
  decisions are recorded with `decide.mjs`, citing it.

## Dry-run

In `dry-run`, the team runs with no outside effects:

| Role | In dry-run |
| --- | --- |
| Design lead | Creates the run base branch locally, without a push. Issue ids are `DRY-<n>` placeholders. The mapping is written; no tracker issue is touched. The three pages still publish (private until shared). |
| Implementation lead | Touches no tracker issue. A step is done at `dry-run-done`. |
| Worker | Pushes nothing: its base is the local run base branch. Runs through its layer review and the tester's answer. Its step ends where opening the PR would begin: it sets `state: done`, and reports the head SHA and the review summary. It writes no monitors and opens no PR. |
| Tester | Tests locally. A case that needs the `Heavy runs` environment or a live stack is recorded as `not run (dry-run)`. |
| Root | Starts no monitor |
