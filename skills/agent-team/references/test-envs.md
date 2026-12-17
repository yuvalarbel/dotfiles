# Test environments, pooling and replays

The tester's reference for what [`roles/tester.md`](roles/tester.md) does past a single local run:
load the section its trigger names.

## Kind

A scenario group's **environment** is a **local worktree** on the tester's machine
(`roles/tester.md` § On a `test-request`, step 3), or a **remote workspace**, made and driven only
through `bash <repo>/.agents/skills/agent-team/scripts/remote.sh <create|exec|delete|list> …` (the
repo's `Remote workspaces` setting, `placement.md` § Remote workspaces); `<exec> <name>` below is
`bash <…>/remote.sh exec <name>`.

- `dry-run`: always a local worktree; which cases are `NOT_RUN (dry-run)`: `outside-effects.md` § Dry-run.
- A remote workspace when `Remote workspaces` is set and the group needs a live stack or a run too
  heavy for the machine you run on. It needs the SHA on `origin`: an unpushed `step` SHA keeps its
  group local, and a `combined` request pushes its merged SHA first (§ Combined test). Create, reuse,
  cap and release it by § The pool and § Admission.
- Otherwise a local worktree. With `Remote workspaces` unset, the `Heavy runs` setting says where a
  heavy command goes; without it, the command runs locally through `admit.sh`.

A remote group's runner brief names the workspace and its exec prefix in place of the worktree, and
§ Evidence (where its artifacts go and how the runner pulls them before returning). A
group with an `ENV_FAIL (out of memory)` case moves once to a remote environment when one is eligible
above; otherwise the case stays open in the answer.

## Runner brief

A runner follows this section with the inputs its brief names (`roles/tester.md` § On a
`test-request`, step 5).

- **SHA guard.** Every run script, and every command it hands elsewhere, prints `git rev-parse HEAD`
  where it runs, first, and exits non-zero when it differs from the SHA.
- **Heavy commands** run as
  `bash <repo>/.agents/skills/agent-team/scripts/admit.sh <test|typecheck|build|e2e> -- <cmd>`, in the
  `Heavy runs` environment when the repo sets one, and each recorded pipeline (`tee` included) under
  `set -o pipefail`. A command exiting 137 or printing `Killed` or an out-of-memory message runs once
  more at half concurrency (`placement.md` § Out of memory); a second crash is
  `ENV_FAIL (out of memory)`.
- **Envelope.** A case that writes or runs outside the request's dev or staging envelope is
  `NOT_RUN (no envelope)`.
- **Tools.** The repo's own test commands and its e2e, workflow-trigger and experiment skills.
  `/prove-it` only when the repo has that skill and the environment its proof needs, with its verifier
  on the `prover` key (`implement.md` § Budget), evidence only, PR or not: never its § Publish
  (`/pr-description`, `/create-pr`, `gh pr edit`). Its Evidence lines and any `## Unproven` claims go
  to `prove-it.md` in the staging folder.
- **Adversarial cases** it designs from the diff that fit the group's setup, ids `ADV-<n>`.
- **`results.md`** in the staging folder: the expected SHA, then one line per guarded execution,
  `<case id> | <verdict> | <observed SHA> | <command or query> | <artifact file, relative to the folder>`.
  Verdicts: `PASS`, `FAIL`, `ENV_FAIL`, `PRE_EXISTING`, `FLAKY`, `NOT_RUN`; a case whose command
  printed no test lines is `NOT_RUN`, and each of `NOT_RUN (dry-run)`, `NOT_RUN (no environment)` and
  `NOT_RUN (no envelope)` carries its cause.
- **Reply**, one line: `RESULTS <results.md path> PASS=<n> FAIL=<n> other=<n> <non-PASS case ids>`.

## Overlap

- **Order.** By the row's Priority (`roles/tester.md` § Every turn; 1 is merge-blocking), then the
  lower stack layer first (it merges first), then the oldest.
- **Supersede.** (A `regression` row: § Regression replay.) A new row for the same step and kind on
  a newer SHA makes the older row's State `superseded`, and its groups not yet started `done` unrun;
  so does a `change-notice` that revises the criteria an active (not `superseded`) open row names,
  which also queues that row's request again at the new revision, under a new id. Answer the older
  row's requesters with one `status` `superseded by <SHA or revision>`. A superseded row's runners
  finish; their results are recorded with the `(superseded)` heading and send no finding.
- **Runners.** At most 4 at once, highest priority first. The first runs at once; each further one in
  a local worktree first passes `bash <repo>/.agents/skills/agent-team/scripts/admit.sh --check session`.
  On a non-zero exit, or a group that needs a remote environment, § Admission.

## Admission

- A runner slot counts every runner; a goal check takes one only when it falls back to an `opus`
  subagent (`models.md`, `goal-check` key). Check `RUN/STOP` before each lease and each runner start.
- Remote environments you hold at once stay within `Placement`'s `workspaces` cap (`placement.md` §
  Placement), counted apart from the starters' role workspaces. At the cap, delete the longest-`free`
  environment no queued group can reuse; with none free, the group waits for a release.
- A local group whose `admit.sh --check session` exits non-zero other than 70 (a runner beyond the first,
  § Overlap) stays queued. With no runner left to
  wake you, record a deadline in the request's queue block (`end=<now + 1800 s, epoch>`) and start a
  background
  `until { bash <…>/admit.sh --check session; r=$?; [ $r = 0 ] || [ $r = 70 ]; } || [ -f <RUN>/STOP ] || [ "$(date +%s)" -ge <end> ]; do sleep 120; done`
  before ending the turn. On its wake, check `RUN/STOP`, then admission, then the clock: before the
  deadline, start the same loop again; past it, send the requester a `status` `blocked` on capacity
  (a replay: § Regression replay, step 4).
- Exit 70 (`ADMIT unreadable`: capacity could not be read), on a first check or a wake, is no verdict
  on room: start the runner anyway and note `admit unreadable` in the request's queue block, instead
  of waiting out the deadline.

## Resume

1. Reconcile `RUN/envs.md` (§ The pool).
2. A `running` group whose recorded runner is still live keeps its lease: wait for its return. One
   whose runner is gone goes, when its staging folder has a complete `results.md`, on to step 6 of
   `roles/tester.md` § On a `test-request`; without one, it gets a fresh runner on the same lease, or
   a new environment when reconciling deleted it.
3. On a `superseded` row, the same, except that a gone runner's group is recorded under the
   `(superseded)` heading, from its `results.md` or as `runner lost`, and never rerun (a follow-up
   line never takes a heading: § Ruling out the environment, step 2); its
   environments are released, and the row closes once every group is.
4. Each `queued` group with a recorded deadline gets its capacity wait back (§ Admission), and a
   cleanup wake is set again from the pool's earliest expiry, replacing a recorded wait that is no
   longer live (§ The pool).

## The pool: `RUN/envs.md`

One row per environment you made this run, kept after deletion for the audit, under a first line
`cleanup: <epoch> <background task id>` while a cleanup wake is pending:

| Name | Kind | Path | Step | Group | SHA | Lease | Size | Stop by | State |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |

These are not `placement.md`'s role workspaces: they are named, recorded and deleted here, not in
`RUN/workspaces/` or by `placement.md` § Deleting a workspace.

- **Name**, unique in the run: `<run>-t-<step>-<group>-<n>` (`<n>` a counter), with `<step>`
  `combined` for a `combined` request (its Step column keeps `S1+S2`), in the form the create command
  accepts. Path is the worktree path, or `-` for a remote one. Kind is `local` or `remote`.
- **State** moves `creating → ready → leased → free → deleted`. A row becomes `ready` only once its
  checkout prints the SHA and its setup is in (below), with that SHA in the row: nothing else, a
  listing included, makes it `ready`. A lease (`T<n>`) holds one request's group; Lease reads
  `free since <time>` once released. Only remote environments go `free`: a local worktree is deleted
  on release.
- **Create** a round's missing remote environments in parallel, one background
  `remote.sh create <name>` each, whose exit wakes you. Then, in its checkout
  (`remote.sh get repo <name>`), `git fetch origin` and `git checkout --detach <SHA>`, copy in the
  run's setup
  (`remote.sh exec <name> -- sh -c 'd=$(git -C <path> rev-parse --absolute-git-dir) && cat > "$d/agent-team-setup.md"' < RUN/setup.md`),
  and run the setting's `prepare` (`remote.sh get prepare <name>`) when it has one. When
  `git rev-parse HEAD` there prints the SHA, the row is `ready`.
- **Size and stop:** fixed by the `create` command (the repo writes its size and hard stop into the
  setting); record them in the row. A group too heavy for that size runs where the `Heavy runs`
  setting says, or is `NOT_RUN (no environment)`.
- **Reuse** a `free` environment only for the same step and group, when its Stop by leaves the
  expected run plus 30 minutes and the group's setup resets everything it seeds (tenant data, flags,
  jobs) rather than adding to it: `git fetch`, `git checkout --detach <SHA>` and the setup again,
  through the exec command, and the row is `ready` on the printed SHA. Every other lease gets a new
  environment.
- **Release** on the request's verdict: Lease `free since <time>`.
- **Delete** an environment once its step has no open row in `test-queue.md` and either the step is
  `merged`, `dropped` or `blocked`, or it has sat `free` for 60 minutes. Verify every group it served
  first (§ Evidence). Remote: `remote.sh delete <name>`; local: `git worktree remove --force <path>`.
- **Cleanup wake.** Keep at most one, at the earliest **expiry**: `free since` plus 60 minutes of a
  `free` environment whose step has no open row. Whenever a release or a closed row changes that
  earliest expiry, stop the recorded wait, start a background `sleep <seconds until then>`, and write
  its time and task id to `cleanup:`. On its wake, delete what expired, then do the same for the next
  expiry, or remove the line when none is left.
- **Reconcile** on resume, with the list command: a `creating` row is deleted (its environment too,
  when it exists) and its group gets a new one (a combined merge row, Group `merge`: its leasing request starts
  § Combined test again, checking out the merged SHA its queue block already records instead of
  merging); a `leased` row whose request left the queue is `free`
  (local: deleted); one whose request is open keeps its lease for § Resume; a row past its Stop by that
  is gone is `deleted`.

## Evidence

A remote command's artifact files are kept on the workspace under `/tmp/agent-team/T<n>-<group>/` and
pulled before the runner returns:
`set -o pipefail; mkdir <tmp>; <exec> <name> -- tar -cf - -C '/tmp/agent-team/T<n>-<group>' . | tar -xf - -C <tmp> && cp -R <tmp>/. '<staging folder>'`,
so a failed pull leaves the staging folder untouched. Before releasing or deleting an environment,
verify every group it served (`roles/tester.md` § On a `test-request`, step 6) and pull what is
missing the same way; at run close, what cannot be pulled is recorded instead (§ Run close).

## Ruling out the environment

The runner reruns a failing case once in its own environment, as `<case id>-rerun`; when that
environment was reused from an earlier SHA, the rerun is instead a follow-up in a fresh one. A pass
makes the case `FLAKY`, both runs recorded; a second failure needs a **control run**: the same case
at the base SHA (below), in a fresh environment of the same kind, never the one the SHA ran in.

**Follow-ups.** A fresh-environment rerun or a control is a follow-up of the group it came from,
never a request of its own:

1. Before it starts, add its line to the request's queue block, below the group's line:
   `<group> <rerun|control>-<k>: <environment> <staging folder> <state> for <case ids> at <expected SHA>`,
   `<k>` counting the group's follow-ups from 1, the expected SHA the request's for a rerun and the
   base for a control, fixed when the line is written; on resume, a line already there is that
   follow-up. It runs at the request's priority, ahead of new requests, once the group's runner has
   returned its slot, with its own slot, `RUN/envs.md` row and staging folder `<rerun|control>-<k>/`
   inside the group's, whose `scenarios.md` lists only those cases; its `results.md` names that expected SHA and is verified against it
   (`roles/tester.md` § On a `test-request`, step 6), its case ids suffixed `-rerun` or `-control`.
   Its environment is deleted once that check passes.
2. The group's own environment is released when its runner returns, but the group stays `running`
   until its follow-up lines are `done` (on a superseded row, those not yet started end `done` unrun
   and their cases stay as reported, noted `control not run`). Then rewrite each ruled case's
   verdict in the group's `results.md` (rules below), append the follow-ups' lines with artifact paths
   relative to the group's folder (`control-<k>/<file>`), and record the group, follow-up folders
   included, once (step 7). A follow-up never gets an `evidence.md` heading of its own.

- The **base** is the PR's base branch head, freshly fetched (`gh pr view --json baseRefName`: the
  default branch, or the layer below in a stack), or before a PR exists, the step base in
  `dispatch.md` (the run base branch unless it names another). For a replay, it is the journey's last
  passing SHA, or the replayed SHA's first parent (`<SHA>^1`) when it has none.
- Passes on the base: `FAIL`.
- Fails on the base too: `ENV_FAIL` when the environment's setup or services broke (once, a new
  control follow-up in a fresh environment rebuilds and reruns it), else `PRE_EXISTING`. A pre-existing break goes to the implementation lead as a `status` with
  `discoveries:`, never to the step's worker.
- A case whose behaviour the base doesn't have (it tests what the step adds) skips the control: failing
  twice makes it `FAIL`.
- A control that cannot run leaves the case `FAIL`, noted `control not run`.

Only `PASS`, or an equivalence note, satisfies a criterion.

## Stack top

When a lower layer's `step` request and its top layer's are both queued, one run on the top SHA answers
both if the lower SHA is its ancestor and the layers between pass `protocol.md` Principle 2's
strict-equivalence test for the lower step's checks: no change to dependencies, config, migrations, or
files the lower step's code imports or calls. The top run must include and pass every lower-layer case
it credits. Record `## <lower SHA> equivalent <top SHA> rev <n> (stack)` in the lower step's
`evidence.md`; otherwise test the lower layer on its own SHA. Goal checks and combined tests keep their
own runs.

## Combined test

A `combined` request names the stacked or dependent steps' SHAs. Its queue row joins their steps,
SHAs and revisions with `+` (`S1+S2`, `<SHA-A>+<SHA-B>`, `2+1`).

1. Add the merge worktree's `RUN/envs.md` row (Name `<run>-t-combined-merge-<n>`, Kind `local`,
   Group `merge`, Lease `T<n>`, State `creating`), then `git worktree add --detach <tmp> <SHA-A>` and, in it,
   `git merge --no-edit <SHA-B>` (more inputs in stack order, lowest first). A conflict answers the
   request `fail`, naming the files; remove the worktree and mark its row `deleted`. The result is the
   **merged SHA**: write it into the request's queue block before anything else.
2. A group that needs a remote environment needs it on `origin`: push it as
   `agent-team/<run>-t<n>`, deleted with the request's last environment.
3. Run both steps' criteria through `roles/tester.md` § On a `test-request` on the merged SHA, with the
   SHA guard on the merged SHA and the head check on each input SHA. The merge worktree is the first
   local group's environment (its row takes that Group and the merged SHA, then `ready` and
   `leased`); with no local group, remove it and mark its row `deleted` once step 2's push is done.
   Artifacts go to each step's `RUN/steps/<id>/artifacts/<merged SHA>/T<n>-<group>/`, and each step's
   `evidence.md` gets `## combined <merged SHA> <SHA-A>+<SHA-B> T<n>-<group> rev <n>+<m>` (every input
   step's revision, in input order), which `scripts/render.mjs` skips: it never counts as the step's
   own tested SHA.

An input step that has merged takes no new combined test: clearance counts it by its merge commit
(`state.md` § Dependency clearance). An input that merges while its request is open keeps its run: the
head check compares it with its PR's last head (`roles/tester.md` § On a `test-request`, step 4).

## Journeys

When the plan has two or more steps, start `RUN/scenarios.md` with the first criteria: the run's
**journeys**, user journeys across steps and real-data cases. Extend it with every revision: each
`J-<n>` lists the criteria ids it covers, its setup group, its last replay (`<SHA> <verdict>`, or
`never`) and its last passing SHA; a revised journey starts again at `never`. Its `## Envelopes` keeps
the latest dev or staging envelope each step's requests carried, updated at intake.

After a step's last PR merges, a journey **qualifies** for a replay when every step it covers is merged
and one of them is another step: the replay checks earlier merged work against the new merge (the
merged step's own cases already passed on its PR). The implementation lead reads this file to decide whether to send a replay at all; with no
file, or no journey that qualifies, it sends none.

## Regression replay

The implementation lead sends a `test-request` kind `regression` with the default branch's head,
freshly fetched, when a step's last PR merges and a journey qualifies (§ Journeys). Its queue row's
Step is that step and its Rev `-`; a second replay row on the same SHA starts only once the first
closes, then takes step 1. It is never superseded by the default branch moving.

1. A SHA whose `RUN/regression/<SHA>.md` already replayed every journey that qualifies for this
   request is answered from it: send its `status` again. Otherwise queue it at priority 3 (when the
   file already exists, replay only the missing journeys and rewrite the file with all of them). It supersedes an older `queued` replay whose SHA is an ancestor of its own
   (`git merge-base --is-ancestor`), which ends at step 4 with `superseded by <SHA>`.
2. Replay, on that SHA, every journey that qualifies (§ Journeys) for the request's step, with
   "merged" read on the SHA: `git merge-base --is-ancestor <merge commit> <SHA>` holds for the merge
   commit of every PR each step has in `dispatch.md` (`gh pr view <url> --json mergeCommit`). Group and lease them like any request
   (their environments' step is `regression`), with artifacts in `RUN/regression/<SHA>/T<n>-<group>/`.
   A journey that writes to dev or staging replays only inside its steps' envelopes
   (`scenarios.md` § Envelopes); outside them, it
   is `NOT_RUN (no envelope)`.
3. Update each journey's last replay, and on a pass its last passing SHA, only when the replayed SHA
   descends from the one recorded (`git merge-base --is-ancestor`) or the recorded one is `never`.
4. Every replay ends in `RUN/regression/<SHA>.md`, whose first line is
   `verdict: pass|fail|incomplete|empty|blocked|superseded by <SHA>|cancelled`, then each journey's
   verdict (the groups' `results.md`, file to file). `incomplete` is a journey left without `PASS` or
   `FAIL` (`NOT_RUN`, `ENV_FAIL`, `PRE_EXISTING`, `FLAKY`); `empty` is no journey qualifying on the SHA (the lead's check raced a change); `blocked` a capacity
   deadline or the retest cap. Only once that file is written, send the implementation lead one
   `status` naming it and that verdict, its only answer: the wake its run close waits for. A `FAIL` (§ Ruling out the environment) also
   goes to it as a `finding` naming the control SHA and the steps merged since it.

`dry-run` merges nothing, so it replays nothing.

## Run close

On the root's run-closed `status`: take no new request, let running runners finish (or stop them after
15 minutes), record every open request in its `evidence.md` under a heading ending `(cancelled)`, with
the reason `run closed` and the artifacts it could not pull (a replay: its regression file, verdict
`cancelled`, and its `status`), empty the queue, delete every environment left, stop the cleanup wait and remove its line,
and run § Audit.

## Audit

- with `Remote workspaces` set, `remote.sh list` shows none of the names in `RUN/envs.md`;
- every `RUN/envs.md` row is `deleted`;
- `git worktree list` shows none of your test worktrees.
