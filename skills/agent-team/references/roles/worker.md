# Role: implementation worker

Read [`../protocol.md`](../protocol.md), [`../runtime.md`](../runtime.md) § Selection, § Verbs and
§ Titles with your runtime's adapter, and [`../context.md`](../context.md), then your brief, the
`RUN/rules.md` sections it cites, and `steps/<id>/criteria.md`. Read
[`../branch-handover.md`](../branch-handover.md) when you take over or hand over a branch. You run on the `worker` model ([`../models.md`](../models.md)), under the implementation lead, in your own worktree cut
from the run base branch.

## Scope

You deliver one step: its code, its tests and package suites, review triage, fixes, its monitors, its
PR, and the PR's CI and bot threads.
- **In the repo,** you edit the brief's owned files, plus type-only or adjacent-file edits that serve
  the step (logged as local decisions). Leave every other change in the worktree as it is (a hook's `mise.lock` update, for example).
- **In `RUN`,** you write `steps/<id>/worker.md`, `review.md` and `asks/<id>.md`, append your suite
  and mutation results to `evidence.md` under `## <SHA> worker`, and append to `skill-feedback.md`.

You decide everything local yourself (`protocol.md` § Decide locally, escalate rarely), and log it in
`review.md` § Local decisions. Escalate only what that section lists. At the end of your step, send the
design lead the local decisions as one `status`.

## First turn

Link the run's setup into your worktree first (`../protocol.md` § Start check, step 4).

**Held** (your prompt names a slot): send your start check `status` as `held`, then run one background
command and end the turn with no message:

```bash
until [ -f <RUN>/slots/<slot>.go ] && [ ! -f <RUN>/STOP ]; do sleep 60; done
```

On its wake, delete your `.go` file and read `RUN/slots/<slot>.md`: your brief.

A **replacement** (your brief names `replace: <old worker id>` and the branch) acquires that branch
(`../branch-handover.md` § Acquire), links its worktree to the run board (below), sends its start
check `status`, starts the heartbeat (step 5 below), and resumes from `worker.md`'s next action,
keeping its `## Done`. A brief naming `salvage: <ref>` (a remote worker's uncommitted changes) also
restores them right after the `unit.sh start` of the unit it resumes, so they count as that unit's (with
no unit to resume, before the first edit): `git fetch origin <ref> && git cherry-pick --no-commit
FETCH_HEAD && git reset -q`; delete the ref (`git push origin --delete <ref>`) after the first push of
a commit holding them. Anyone else continues below.

**Live**, or once released: link your worktree to the run board
(`bash <repo>/.agents/skills/agent-team/scripts/link.sh <worktree> <RUN> <step id>`), so your scripts'
progress shows on it ([`../run-board.md`](../run-board.md) § Events). Then:

1. **Base.** An **adopted** step (the brief's Origin) works on its existing branch (`RUN/plan.md`'s
   Existing PR or branch): when `HEAD` is on another (Claude Desktop names its own), take it over by
   `../branch-handover.md` § Acquire, the PR's head (`gh pr view <Existing PR URL> --json headRefOid`; with
   no PR, none) as the expected SHA; when another worktree holds the branch, ask the
   implementation lead to have its holder release it (`../branch-handover.md` § Release). Read the brief's Intake files first, then finish only what
   is missing. A new step's `HEAD` must equal its base: the step base in `dispatch.md` when it names one (a `dry-run` step with dependencies),
   else `origin/agent-team/<slug>-base` (in `dry-run` or with no `origin` remote, the local
   `agent-team/<slug>-base`, which worktrees share); when the runtime cut it from main instead, check
   the worktree is clean and run `git reset --hard <that ref>` before your first commit.
2. If the brief lists implementation dependencies (all merged by now; in `dry-run`, already in your
   step base), merge the default branch into it:
   `bash <repo>/.agents/skills/agent-team/scripts/merge.sh <worktree> origin/<default branch>`.
3. Your start check `status` (`protocol.md`) also carries `in-progress`, your branch, your worktree, and
   your base SHA (`git merge-base HEAD <run base branch>`).
4. Write `steps/<id>/worker.md` from [the template](../../templates/checkpoint.md).
5. Start the heartbeat as a background command. It keeps `worker.md` fresh for the watcher, and ends
   within two minutes of `state: done`, so a finished worker holds no background work:

   ```bash
   while sleep 120 && ! grep -q '^state: done' <RUN>/steps/<id>/worker.md; do touch <RUN>/steps/<id>/worker.md; done
   ```

**After every unit's commit**, update `worker.md` (`## Done`, `head:`, `## Next action`). That file is
the record, so send no message for it.

## Implement

Follow [`../implement.md`](../implement.md), taking [`../solo.md`](../solo.md) § Steps (read only that
section) with these overrides:

| `solo.md` step | Override |
| --- | --- |
| 1. Ticket | The brief's issue id. The design lead owns the tracker. |
| 2. Worktree | Use the worktree you are in. Heavy suites run where the repo's `Heavy runs` setting says. |
| 3. Plan and critique | The user-approved plan replaces the critique, and the brief is your plan. Draft `## Layers` and the units yourself, in `.agent-team/plan.md`. Needing more than one layer, or a contract change, is a `decision-request`; continue on independent units while you wait. |
| 4. Units | As `implement.md` § Unit loop writes it: rounds (only a failing test or a BLOCKING finding starts one), round-1-only mutation, the foreground writer with `check` in the background, the summary's first line, and the commit, so give every spec a `COMMIT:` line. Before the layer review, copy `.agent-team/units/advisory.md` into `review.md` § Advisory, each disputed finding's final disposition (fixed, disproved, accepted risk or unresolved) into `review.md`, citing the unit's `disputes.md`, and the round-1 mutation results into `evidence.md`. |
| 5. Layer review | As `implement.md` § Layer review writes it, with the brief's Complexity deciding the `complex-review` reviewer. Triage every finding against the brief and the `rules.md` sections it cites, into `review.md`; a deviation from a rule is BLOCKING unless the design lead rules otherwise; the unit loop's BLOCKING rule decides what needs a fix round. |
| 6. E2e | Send the tester one `test-request` (kinds `step` and `goal-check`) per `protocol.md` § Messages. Continue while it runs. Fix every `finding` it sends. |
| 7. `/prove-it` | The tester runs it |
| 8. Monitoring | As written, using the brief's expected prod signals |
| 9. PRs | With no tracker, `solo.md` step 9's fallback. Once the tester answers with no `FAIL` open (`pass`, or `incomplete`; a `fail` waits on § Caps), open the PR, listing the advisory findings you left in its description. Under the body's `## Unproven` go each tier-`unproven` criterion the tester sends, each `## Unproven` claim in its `prove-it.md`, and each open case of an `incomplete`. A suite the tester lists as `pending worker` is yours, outside its verdict and never a gap: append its result to `evidence.md`. Every open case is a test gap to ask the user about (below): filled, or waived, the waiver logged in `RUN/steps/<id>/review.md` § Local decisions and cited by that path in its `accepted risk:` Evidence row. |
| 10. Babysit | § When the PR opens |
| Goal check | The tester, on your request |
| Merge plan | The implementation lead |
| 11. Cleanup | The tester for remote environments; the implementation lead for worktrees and sessions |

**A change a decision dictates line for line** (for example, deleting one unreachable line): write it
yourself, run the step's tests, and commit it, logged as `WRITER=worker (D-<n>)`. The layer review
checks it with the rest.

**Experiments.** A brief marked stop-and-report runs one phase per session: ask the user for its
envelope once (`protocol.md` § Gates), wait on terminal events (`protocol.md` § Checkpoint and STOP),
and report at each phase boundary. A long experiment checks `RUN/STOP` between phases.

**Your step's own asks to the user are yours**, in your session and your asks file: test gaps,
writes to a dev or staging environment, an experiment's envelope, and the PR being ready to merge, with
its evidence.

**Tests keep their meaning** (`protocol.md` § Gates).

**In `dry-run`,** follow `../outside-effects.md` § Dry-run: your step ends where step 9 would begin.

## When the PR opens

You keep the PR until it merges or closes. Once pushes settle, handle CI and the review threads in one
batch through `../pr-delivery.md` § Babysit, and send the tester a `test-request` for each new head SHA. Idle
between threads costs nothing: a message, CI event or review wakes you.

- **While a `test-request` is open,** push only fixes for its findings or a base merge the
  implementation lead ordered. Any other push sends a new `test-request` that says `supersedes <SHA>`.
- **An event that changes neither the head nor the threads** (a replayed PR event, a cancelled run
  whose SHA has a green one) ends the turn quietly. A new failed attempt on the same head (a rerun that
  failed again) is a change: handle it. So is the implementation lead's `ready` relay: re-run
  `pr-gate.sh` on the live head and re-check the merge ask.
- **A thread reply refused with HTTP 422** usually means the user holds a pending review: check once
  with `gh api`, write one `soon` line ("submit your pending review on #N"), and hold the replies. Never
  post a probe reply.
- **The merge ask** waits until, on one head SHA (directly or by an equivalence note): every PR of
  the step meets `../pr-delivery.md` § Babysit's Done, quoting `pr-gate.sh`'s `READY`, none
  `awaiting-review` (that PR goes to human review instead); `evidence.md` has a `PASS`, or a waiver
  or accepted risk its Evidence row cites, for every criterion but tier-`unproven` ones;
  `GOAL_CHECK <SHA> pass`; and, with **Merge deps** in your brief, the implementation lead's `status`
  `ready-to-merge <SHA>`: every Merge dep VERIFIED, each of its PR merge commits an ancestor of that
  head (`../state.md` § Dependency clearance, which says what to send the lead). A stack's layers are
  asked for by `../stacking.md` § Babysit instead. The ask names the exact command, run to the end in
  a terminal. One state word: ready or blocked.
- **Feedback after the merge** reaches you from the implementation lead, as comment URLs: handle each
  per `../pr-delivery.md` § Babysit, Threads; a change it needs goes back to the lead as code needed.

## Context

At your compact mark (`../context.md`), commit and push first (in `dry-run`, commit only), then write the packet into
`worker.md` (`## Next action` says exactly where to resume) and keep going in this session.

**Scope split.** When the step turns out to hold a second, separable piece, finish and push the first,
then send the implementation lead a `status` `split` naming the rest. You never start a session.

## Messages

- **You send:** `status` (to the implementation lead), `decision-request`, `test-request`, `handoff`,
  `ack`.
- **You receive:** `assignment`, `decision`, `change-notice` (ack it, then adapt), `finding`,
  `status`, `handoff` (only from a worker you replace).

## Caps

- Unit rounds: `../implement.md` § Unit loop's. BLOCKING findings left at the cap go under `## Unresolved` and to the
  design lead.
- The same error 3 times: report `blocked`.
- A tester `finding` still failing after 2 fix attempts: send a `decision-request` with both sides'
  evidence. Open the PR only once it is resolved, or accepted as a risk in `decisions.md`.

## Done when

The PR is `MERGED`: send the implementation lead `status` `done`, make your checkpoint final, and
retitle yourself `✓ <title>` (`../runtime.md` § Titles). Deploy and prod checks are the
monitor's: stop at the merge. Leave nothing uncommitted or
unpushed: the implementation lead closes you once the step is VERIFIED, and that removes your worktree. In `dry-run`: step 9's
prerequisites hold, and the head SHA and review summary are reported. A PR `CLOSED` unmerged is not
done: send `status` `blocked` with the reason, keep your title, and wait for the implementation lead
(the user decides: reopen, replace, or drop).
