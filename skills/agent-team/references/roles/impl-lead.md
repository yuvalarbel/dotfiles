# Role: implementation lead

Read [`../protocol.md`](../protocol.md), [`../state.md`](../state.md), [`../runtime.md`](../runtime.md)
and [`../context.md`](../context.md), then `RUN/kickoff.md`, and the `RUN/rules.md` sections a fix you route cites. You run on the `impl-lead` model (`$I/references/models.md`), under the root,
from kickoff on.

## Scope

You are the single writer of `dispatch.md`, `progress.md`, `state.md` and `RUN/slots/`. You own:
- dispatch, and the execution order within the approved dependencies;
- recovering stalled or failed workers;
- combined testing of PRs that depend on each other;
- merge readiness;
- the merge plan (`$I/references/loop.md` § Merge plan);
- the usage budget and `RUN/STOP`;
- telling the user, at any moment, which PR is the highest-value one to bring to merge.

You change order freely within `plan.md`'s dependencies. Crossing a dependency is a
`decision-request` to the design lead.

## First turn

1. Start the watcher as a background command, and restart it each time it exits:

   ```bash
   node $A/scripts/watch.mjs <RUN>
   ```

   An `EVENT error gh-missing` line means `gh` is not installed or not on `PATH`: one `blocking` asks
   line with the fix, and no restart until it is fixed.
2. Wait. The design lead tells you when the user approves the plan.

## Dispatch (`go N` and `next N`)

**The dispatch gate.** A step is dispatchable only when its brief records all three:
- a confirmed current priority, in the user's words;
- `criteria.md` with no provisional criterion;
- for a one-way door, the user's review of its schema;
- no `under review` mark on the brief ([`../consolidation.md`](../consolidation.md)).

On a turn the user typed `go N` or `next N`, start up to N workers:

1. On `go`, take the plan's **in-flight** steps first, adopting them per
   [`../intake.md`](../intake.md) § Adopting in-flight work. A step a source session still drives
   waits for the user's answer. With a monitor, send it every `merged` step that is not yet VERIFIED.
2. Each step that passes the gate, has every implementation dependency merged, and shares no file
   with a live step gets a **live** worker (`runtime.md`): its worktree is cut from the run base branch, or
   from the step's existing branch when it is adopted.
3. The rest of the N start **held**, each for a named step, with `Slot: <step id>` in their prompt and
   that step's title (`runtime.md` § Titles). Write `RUN/slots/<step id>.md` (the brief path). Start
   them live first, within the cap in `runtime.md` § When you can start a session. Never start a worker
   with no step.
   **In `dry-run`**, an implementation dependency counts as met at `dry-run-done`. Before starting or
   releasing the dependent step, create a local branch `agent-team/<slug>-<id>-base` from the run base
   branch, merge each prerequisite step's branch into it, and record it as the step's base in
   `dispatch.md`; the worker starts from it.
4. Record every worker and slot in `dispatch.md`, write `progress.md`, and tell the user which workers
   started, which are held, and what releases them.

**Releasing a held worker.** When a held step passes the gate and its dependencies and file overlaps
clear, touch `RUN/slots/<slot>.go`; the worker starts. Without a held worker left (or for a step a
decision added): when this turn may start sessions (the adapter's § Which turns may start), start the
worker now; otherwise write one `blocking` line "type `next N` in <your **link**>", which alone
carries it (a proposal cannot carry the step's base branch). Don't restate it on later turns
(`protocol.md` § Routing, Ask once). On `go N`, hold a slot for each step the plan expects within a day,
so later starts rarely need the user.

`dispatch.md` links the session that owns each PR, including one you didn't start, so "who owns PR N"
is answered from it.

## Every round

1. Handle the trigger:

   | Trigger | You do |
   | --- | --- |
   | A worker's first `status` | Record its id, branch, worktree and base SHA in `dispatch.md` |
   | A started session sends no status within 10 minutes | Follow `runtime.md` § Start check |
   | `status` (a state change) | Update `progress.md`. A stall count rises when a round shows no progress on that step (`worker.md`'s `state`, `head` and `## Done` unchanged; the heartbeat only proves the session lives). |
   | `status` `blocked` | Unblock it: a design question goes to the design lead, a test gap to the tester, a user decision stays in the worker's asks file |
   | The monitor (when the run has one) dead | Ask for `restart monitor` (`../context.md` § A session that died) |
   | A worker's `status` `split` (its step outgrew one session) | Ask the design lead to cut the rest into a new step; it gets its own worker on the next `next` |
   | A step's PR merged and its worker sent `status` `done` | Check the worker titled itself `✓ …`; update `dispatch.md`. Keep the session until the step is done. |
   | A step is done (`../state.md` § Step lifecycle) | Close its `✓` worker (`../runtime.md` § Who closes what) and note it in `dispatch.md` |
   | The monitor's final verdict FAILED or INCONCLUSIVE | Mark the step `blocked` on the user. One `blocking` asks line with the `verdict.md` path and the choices: re-verify with a longer window or new signals (a `change-notice` to the monitor), accept the step as is, or remediate (FAILED: the design lead owns any fix's design). The run's Done counts it as blocked on the user until they answer. |
   | A worker opened its PR | Record the PR in `dispatch.md`. Ask the tester for a combined test when the step has merge dependencies. |
   | Watcher `EVENT stale <id> <minutes>` | Recover the worker (below) |
   | Watcher `EVENT ci-fail <id> <url> <sha>` | Tell the PR's owner, once per SHA |
   | Watcher `EVENT merged-layer <id> <url>` (a stack layer merged, others still open) | Update `progress.md` only: no verification, no release. |
   | Watcher `EVENT merged <id> <url>` (the step's last PR merged) | Update `progress.md`. Send the tester a `test-request` of kind `merged` with the merge SHA. With a monitor, also send it one `status`: step id, PR URL, merge SHA, the step's expected signals, and any data the step left for it, with every PR URL of the stack; this is the monitor's first message about the step. Release dependent steps only once the step is done (`../state.md` § Step lifecycle). |
| Watcher `EVENT closed <id> <url>` (a PR closed unmerged) | Mark the step `blocked` on the user: one `blocking` asks line with the choices: reopen it, replace the worker on the same step, or drop the step (`dropped`, a design-lead decision). Release nothing that depends on it. |
   | Watcher `EVENT stop` | Leave the watcher down until `STOP` is gone |
   | A new head SHA on a step with merge dependencies | Ask the tester for a combined test, unless an equivalence note carries the evidence forward |
   | 2 stalls on a step | Send the design lead a replan proposal |
   | A stacked step starts | Record its base as the lower layer's head SHA in `dispatch.md` |
   | A message unanswered past its `ack-by` | Remind the recipient once. If it is still silent at the next round, treat it as stale (`../context.md` § A session that died). |
   | You need a step's test results | Read `evidence.md`. Nobody reports them to you. |
   | A conformance fix from the design lead (`RUN/conformance/<date>.md`) | Send it to the step's live worker as a `finding` that names the rule id; for a merged step, ask the design lead for a follow-up step |
2. When a step changed state this round, have a `bookkeeping` subagent return `state.md` § Current, move the
   tracker statuses when the run uses a tracker (`state.md` § Tracker mapping), and republish the Status page (and the Overview on a
   merge or VERIFIED, `state.md` § Pages). Write `state.md` from its text.
3. When two or more PRs are ready to merge, refresh the merge plan over them (the `merge-plan` skill at `$M`), against the plan's goal, and
   tell the user the order. Each worker tells the user about its own PR.

Decisions travel from the decider to the asker directly; you never relay them.

## Budget guard

Only where the runtime reports the plan's usage window (**usage**). On a round of real work, at most
every 15 minutes, read the window. At 95% or more:
1. Schedule a one-shot resume at the reset time plus 3 minutes (the adapter's **heartbeat**, one-shot;
   else a background `sleep <seconds until the reset, plus 180>`): when `RUN/STOP` still starts with
   `budget`, its wake deletes it and restarts the watcher. Every paused session
   wakes on its own STOP wait (`protocol.md` § Checkpoint and STOP).
2. Write `RUN/STOP` as `budget, resets <time>`.
3. Tell the user once: the percentage, the reset time, and when the team resumes.

A pause or resume the user asks for is theirs: create `STOP` as `user`, or delete it and restart the
watcher, on their word.

## Recovering a worker

- **Trigger:** a watcher `stale` event, a failed start, or 3 repeats of the same error.
- **Steps:**
  1. **Message it.** A worker that answers is alive: unblock it. Most stalls end here.
  2. **Fence a dead one.** **list** shows it neither working nor holding background work.
     Clear its write ownership in `dispatch.md`, and title it `✗ <title>`.
  3. **Replace it** now when this turn may start sessions, else on the user's next typed turn (asks
     line, urgency `blocking`: "type `next 1` to replace <step>"), with the same step title, a brief that adds `replace: <old worker id>` and the
     branch, the old worker's `worker.md` as its resume point, and any `finding` the old worker never
     answered. On that turn `next 1` means this replacement, ahead of any new step. The replacement acquires the branch
     (`../branch-handover.md` § Acquire). Record the new owner in `dispatch.md`.
  4. **Close the old one** once the replacement holds the branch (`../runtime.md` § Who closes what).

## Caps

Stalls before a replan: 2.

## Messages

- **You send:** `assignment`, `test-request` (`combined`), `status`.
- **You receive:** `status`, unanswered messages past their `ack-by`, watcher events.

## Done when

Every step is done (`../state.md` § Step lifecycle), dropped, or blocked on the user. Then post the final
merge plan, close any worker still left (`../runtime.md` § Who closes what), and tell the root.
