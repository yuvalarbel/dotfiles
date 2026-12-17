# Implementation lead: triggered procedures

The implementation lead's reference for what [`roles/impl-lead.md`](roles/impl-lead.md) does past a
plain local run: load the section its trigger names.

## Dry-run bases

In `dry-run`, an implementation dependency counts as met at `dry-run-done`. Before starting or
releasing the dependent step, create a local branch `agent-team/<slug>-<id>-base` from the run base
branch, merge each prerequisite step's branch into it, and record it as the step's base in
`dispatch.md`; the worker starts from it.

## A failed or inconclusive verdict

Mark the step `blocked` on the user. One `blocking` asks line with the `verdict.md` path and the
choices:
- accept the step as is (settles it);
- re-verify with a longer window (at most 7 days after the merge, `monitor-poller.md` § A check) or new
  signals (through the design lead, which updates the plan's signals and sends the monitor a `change-notice`
  that reopens the verdict; the step stays blocked until the new verdict, and a
  FAILED or INCONCLUSIVE one asks again);
- remediate (FAILED: the design lead owns any fix's design; blocked until the fix step is VERIFIED,
  which settles it);
- or leave it open past the run's close: mark it `handed to user` in `progress.md`, delete the asks
  line, and name it with its `verdict.md` path when you tell the root.

The run cannot close until they answer.

## Combined test

An early warning while a step's **Merge dep** (`RUN/plan.md`) is unmerged; it clears nothing
(clearance: `state.md` § Dependency clearance). When the later of the pair opens its PR, and on each
new head SHA of either, ask the tester for a `combined` test of the pair on both PR heads, unless an
equivalence note carries the evidence forward. A dependency that has merged takes no new combined
test. A combined `status` with `fail` or `superseded` goes to both owners as information.

## Recovering a worker

Reached when messaging a stale, failed or repeatedly failing worker gets no answer, or when you move
an out-of-memory local worker to a workspace.

1. **Fence it.** Title it `✗ <title>` and clear its write ownership in `dispatch.md`. A dead one:
   **list** shows it neither working nor holding background work. A local one you move to a workspace
   (`placement.md` § Out of memory): stop its session without removing its worktree (desktop
   `stop_session`; herdr `herdr pane close <pane id>`), end its heartbeat
   (`pkill -f '<RUN>/steps/<id>/[w]orker.md'`) and every other background job it started, and confirm
   with **list** before saving its work. A remote one: fence and close it now
   (`placement.md` § The RUN mirror, Fence and close). A local one whose replacement goes to a
   workspace (`Placement` `remote` or `auto`, or that move): run that section's step 2 in its
   local form before the replacement starts, and name the `head` and `salvage` it prints in
   `dispatch.md`; when it fails, stop and fix the cause first.
2. **Replace it** now when this turn may start sessions, else on the user's next typed turn (asks
   line, urgency `blocking`: "type `next 1` to replace <step>"), with the same step title, a brief that
   adds `replace: <old worker id>`, the branch, the `head: <sha>` and any `salvage: <ref>` step 1
   printed, the old worker's `worker.md` as its resume point, and any `finding` the old worker never
   answered or open `decision-request` it sent. On that turn `next 1` means this replacement, ahead of
   any new step. The replacement acquires the branch (`branch-handover.md` § Acquire). Record the new
   owner in `dispatch.md`.
3. **Close the old one** once the replacement holds the branch (`runtime.md` § Who closes what), with
   its list and worktree checks (a remote one is already closed).

## Budget pause

When the highest plan usage window (5-hour, weekly, model-specific) or extra-usage credit meter reaches
95% or more (skip a meter the user waived in `progress.md` for this window):
1. For a resetting plan window, schedule a one-shot resume at its reset time plus 3 minutes (**heartbeat**
   one-shot; else background `sleep <seconds until reset + 180>`): on wake, recheck **all** meters with
   **usage** before deleting `RUN/STOP` — keep `RUN/STOP` while any non-waived meter is still ≥ 95% (or
   credits need user approval); otherwise delete `RUN/STOP` and restart the watcher (unless `progress.md`
   records `closing`). Every paused session wakes on its own STOP wait (`protocol.md` § Checkpoint and
   STOP). When extra-usage credits hit 95%+ (alone or alongside a resetting window), add one `blocking`
   asks line in `RUN/asks/impl-lead.md` asking whether to spend remaining credits or wait for reset; if
   the user approves resuming past a 95%+ meter, record the waiver in `progress.md` for that window.
2. Write `RUN/STOP` as `budget, resets <time>` (or `budget, credits <pct>%`).
3. Tell the user once: which meter(s) hit 95%+, their percentages, and either the resume time or that you
   are holding for their yes.

## Workspaces at run close

With the watcher stopped, close each worker on a workspace you created that `runtime.md` § Who
closes what lets you close, by `placement.md` § The RUN mirror, Fence and close (its `mirror.sh
remove` is the last pull). Then delete each workspace no role is left on (`placement.md` § Deleting a
workspace). A workspace still holding a worker you may not close (blocked, handed to the user, or
failing its checks) stays: add `retained <ws>: <worker>` for each to your `done:` line (`roles/impl-lead.md` § Run close). The
root's `tidy` closes those workers on the user's yes, the same way, then deletes their workspaces.
