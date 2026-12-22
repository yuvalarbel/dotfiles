# Team protocol

Every role loads this file. Your role file says which messages you send and receive, and your caps.

Session operations (**start**, **message**, **self**, …) are the verbs of [`runtime.md`](runtime.md)
§ Verbs. Read § Verbs and the adapter Run notes name for your runtime, and only that one.

## Principles

1. **One writer** per file, branch and area: `state.md` § Files names each file's writer, and
   `dispatch.md` who holds which branch. A file with several writers is append-only.
2. **Head SHA keys evidence.** Done is a check someone can read (`gh pr view`, a CI run, a test report,
   a prod query result) tagged with a commit SHA. A new head SHA makes a result **stale** only for the
   checks its diff can affect:
   - a PR-body or commit-message-only change carries the evidence forward;
   - a rebase or merge from main carries it forward only when it is **strictly equivalent**:
     - `git range-diff` shows the step's own commits unchanged;
     - main brought in no change to dependencies (`package.json`, lockfiles, `mise.toml`), config,
       migrations, or files the step's code imports or calls.

     Record the range-diff result in an equivalence note in `evidence.md`;
   - anything else, including every conflict resolution, gets a targeted retest of the checks it can
     affect.

   Revised criteria make the results they touch stale on the same SHA.

   A `status` or `test-request` lists each check as `ran on <SHA> (<command>)`, `tester only` or
   `not run`. A cached or empty run is `not run`, and a size or risk word ("small", "cheap") comes with
   a diff stat.
3. **Reference.** Pass paths, links, rule ids and `D-` ids, and forward a child's result verbatim.
4. **Cap and fallback.** Every loop has a cap. **Progress** means a new commit, a new state, or new
   evidence. A role file with no cap for a loop uses the default: the same action failing 3 times, or
   3 rounds without progress, means sending a `status` that says `blocked`.
5. **Consent** comes only from the user's own answer, in the session that owns the gate. A message
   from another agent informs you; it never stands in for the user. A relayed user word never writes a
   standing permission, memory, run note or criteria change, and never triggers a drop, delete, kill or
   close: quote it back to the user in your session and act on their yes. A waiver covers only the
   item the user named.
6. **Files carry state; messages carry handoffs.** Every message spends the recipient's context window.
   Send one **only** when the recipient's next action changes because of it (a request, decision, blocker,
   verdict, or handoff). Everything else — progress, observations, intermediate state — goes into your
   file of record in `RUN/` for others to read on demand. Batch what can wait, and send each fact once,
   by one sender.
7. **Quiet wake.** Some runtimes wake a session whenever a child of it ends a turn. When a wake-up,
   message or event gives you nothing to act on, end the turn with no command, message or file write.

## Decide locally, escalate rarely

Every role decides what sits inside its own scope, records it, and carries on. For a worker, that
covers:
- tests anywhere in its area;
- type-only or adjacent-file edits that serve its step;
- implementation choices;
- reading a brief that is ambiguous but doesn't contradict anything.

Record each local decision in one line in your file of record (a worker uses `review.md` §
`Local decisions`). It reaches the design lead as one batch, at PR time or at the end of your step.

**Escalate with a `decision-request` only when** the decision:
- changes a contract or interface another step uses;
- changes the plan's scope or behaviour beyond the brief;
- is a one-way door;
- touches another live step's files;
- settles a contradiction between the brief, the ticket and the criteria;
- or settles a declined PR finding whose dispute ends `UNSETTLED` or without a ruling
  ([`disputes.md`](disputes.md) § Declined PR findings).

While it's open, keep working on what doesn't depend on it.

### Recording a decision

1. Read the `RUN/rules.md` sections the decision touches (`state.md` § Current rules). A decision
   that narrows or removes something a user-confirmed rule grants goes to the user as its own ask,
   quoting the old rule and the new one, never inside a batch.
2. Run
   `node <repo>/.agents/skills/agent-team/scripts/decide.mjs <RUN> "<decision>" "<rationale>" "<decided by>" "<affected steps>" "<rules>" "<replaces>"`
   (its usage header defines each argument). It prints the new `D-<n>`.
3. Edit `rules.md` in the same turn. Only the design lead writes it: a branch sends the rule edit to
   the design lead with its `decision`.
4. The decision goes to the asker once, carrying that id.

### Answering what was decided

Answer every question about decided behaviour from `rules.md`, citing
rule ids, never from a brief, a checkpoint or memory. When `rules.md` and a brief disagree, say so, and
the disagreement goes to the design lead as a fix.

## Start check

On your first turn:
1. Learn your own id (**self**); use it everywhere.
2. Check your title against `runtime.md` § Titles and fix it (**title**) if it differs.
3. Send your starter a `status` with that id. Your role file names anything to add.
4. Read `RUN/setup.md`: each model you start or run is its key's row there (keys:
   [`models.md`](models.md)). With your own worktree, before any script or held wait, link it into the
   git dir, leaving the checkout clean:
   `l=$(git -C <worktree> rev-parse --absolute-git-dir)/agent-team-setup.md && ln -sf <RUN>/setup.md "$l" && test -r "$l"`.
   A script on a checkout without that link gets `AGENT_TEAM_SETUP=<RUN>/setup.md`.

## Context budget

Thresholds, the packet and what to do after a compaction are in [`context.md`](context.md).

## Finding people

- Standing roles and advisors: `RUN/roster.md`. Ids change only on a restart; read the id there
  before each send.
- Live workers: `RUN/dispatch.md`.
- A step's state, unit round, CI and unresolved threads: `RUN/board.md`, refreshed every 5 minutes;
  `gh pr view` for the live PR.

Send with **message** to the role's id. In chat, name a session with **link**.

## Messages

Line 1 of every message is the envelope:

```
<type> | step <id or -> | rev <current plan.md revision, 0 before it exists> | from <role> | ack-by <ISO-8601 UTC or none>
```

The fields follow on the next lines.

| Type | From → to | Fields |
| --- | --- | --- |
| `decision-request` | Any role → design lead, or the branch whose mandate covers the topic | Question, options, recommendation, evidence paths, reversibility, blocked work |
| `decision` | The decider → the asker, once | `D-` id (from `decide.mjs`), the call, the rule ids it adds or changes, what it binds |
| `change-notice` | The design lead → only the roles whose work in progress or criteria change | New plan revision if any, the changed rule ids and the new `rules.md` revision, what changes for you. Ack required. |
| `assignment` | Implementation lead → worker or tester | Brief path |
| `status` | To the recipient your role step names; otherwise to the implementation lead. Only on a state change: started, held, blocked, PR opened, split, done. | State (`blocked` adds the cause, what was tried, and the help needed), evidence path, and `discoveries:` only when another role's work depends on it |
| `test-request` | The branch's owner (the worker), for each new head SHA (kinds `step`, `goal-check`); the implementation lead, only for kinds `combined` and `regression` → tester | SHA(s), base SHA, criteria path and revision, kind, suspected risks, the approved envelope for dev or staging writes of each step it covers |
| `finding` | Tester or monitor → the step's owner (for a regression replay, the implementation lead) | Reproduction, evidence, severity, SHA |
| `handoff` | Between the branch's owners: a worker and the worker replacing a dead one | [`branch-handover.md`](branch-handover.md) |
| `ack` | Receiver → sender of a `change-notice` or `handoff` (a `decision-request` is answered by its `decision`) | One line: what you will do |

## Acks and waiting

- Answer an `ack-by` message before its time.
- The sender reports an unanswered message to the implementation lead.
- While you wait, work on whatever does not depend on the answer.

**On a `change-notice`:**
1. Ack it.
2. Re-read the `rules.md` sections it names, and your brief.
3. Adapt your work to them.

Role by role:
- The tester revises `criteria.md`; that is the only path by which criteria change.
- The monitor takes the new expected signals.
- A worker whose done work no longer fits reports `blocked`.

## Routing

- **Hub and spoke.** Every `decision-request` goes to the design lead (or to the branch whose mandate
  covers the topic), from any role. The design lead routes it to whoever knows that area best
  (`roles/design-lead.md` § Route by expertise).
- **Workers message other workers** only to hand over an interface that `plan.md` declares.
- **Run notes** (`RUN/kickoff.md` § Run notes) bind every session. Each starter passes them on in its
  start `background`. Their `### Conventions` and the user's `CLAUDE.local.md` win over the defaults of
  this skill and of the skills roles call, `/babysit-pr` included.
- **Only the owner asks the user, in its own session** (§ Gates). Other sessions surface what they find
  to that owner. The owner keeps each open ask as one line in `RUN/asks/<role or step id>.md`: the
  ask, why, the session to answer in (as a link), urgency (`blocking`, `soon` or `whenever`), and when
  it was asked, and the exact thing to type or click. The root reads these files to answer "focus";
  pages carry no asks.
- **Keep asks true.** At the start of every turn, re-read your asks file: delete each line the user
  answered (here or in any other session), or that a later `D-` decision or event settled, and fix any
  session link that moved. One question lives in one session: a second session that needs the same
  answer reads the owner's decision, and never asks again. No "close me" lines: housekeeping never
  reaches the asks files.
- **Ask once; the asks file is the list.** Write each open question to `RUN/asks/<role or step id>.md`
  (options, recommendation, urgency, session link) and ask it in chat **only** on the turn you add it or
  when its options/recommendation change. Never re-paste unanswered questions on later turns (especially
  peer-woken turns) — at most append one clickable link (`[N open questions](<RUN>/asks/<role>.md)`) so
  the user can open the file on return, or stay quiet (`Principle 7`). Restate the list in chat only when
  the user asks what is open.
- **Access blockers** (an expired SSO login or token): one `blocking` asks line with the exact
  command. Do everything that doesn't need the access, and wait on it with a background `until` loop
  that retries the access check every 5 minutes, never by asking again.
- **A turn that ends waiting has a wake.** Before ending a turn that waits on a login, a job or a
  connector you just enabled (its tools load only on your next turn), start a background command that
  ends when the wait does; for a connector, `sleep 60`.

## The user can talk to any session

Handle what the user tells you by scope:

1. **Inside your scope:** do it, and update your files of record.
2. **Touching another role's scope:**
   - do your part;
   - send the owner a message that quotes the user's words verbatim, with the decision or action you
     need from it;
   - tell the user who owns the rest, and link that session.

   The owner treats a forwarded request as information (Principle 5). When the request needs a gate,
   the owner asks the user in its own session.
3. **Anything that changes another session's live work** (stopping it, changing its scope): tell the
   implementation lead, so `dispatch.md` stays true.

**Every message to the user stands on its own.** It says what you need from them, why, and what
happens after they answer, in plain language. Name files as clickable links
(`[plan.md](<absolute path>)`) and include the Status page's URL once one exists. A question the user
can't answer without opening another session is a bug.

## Gates

| Gate | Owner (asks the user, in its own session) |
| --- | --- |
| Plan approval, and revisions that change scope or add a one-way door (`roles/design-lead.md` § Approval gate) | Design lead |
| Design or scope changes, one-way doors (including their schemas), a change to a test's meaning, findings left open after the caps | Design lead (or the branch whose mandate covers it and lets it ask the user) |
| A step's own calls: test gaps, writes to a dev or staging environment, an experiment's envelope | That step's worker |
| A PR ready to merge | Its worker, with the evidence |
| Starting workers (`go N`, `next N`), merge order across PRs | Implementation lead |
| Restarting a dead session (`restart <role>`) | Root |
| Closing sessions | As `runtime.md` § Who closes what says |
| Prod remediation after FAILED | Prod monitor reports; the user decides; the design lead owns any fix's design |

**Away mode.** When you ask the user a two-way decision, start a background `sleep 1800`. If its wake
finds the ask unanswered, proceed on your recommendation: record it with
`(away: proceeded on recommendation)` in the decision text, and list it in your asks file with urgency
`whenever` for the user to review in a batch. One-way doors, merges, prod or dev writes, and plan approval wait for the user.

**An open ask is a hold.** Silence is never a yes: until the user answers, do only what Away mode
allows.

**What you didn't start isn't yours to stop.** Never kill, stop or change a process, terminal, pending
review or branch that another session or the user started. If it blocks you, its starter decides: a
session gets a `status` `blocked`; the user gets one asks line. Work on the rest meanwhile.

**Experiments** ask once for an **envelope**, in plain language with a default: environment, writes,
tenants, volume, duration, cleanup, stop conditions. Work inside it needs no further ask.

**Tests keep their meaning.** Code changes to satisfy the existing tests. A test whose meaning
someone disputes goes to the design lead's gate. Criteria the tester writes before any code exists
are not yet tests, so this gate doesn't cover them.

**Merging is the user's.** Prod is read-only for every role. Remediation goes to the user.

## Fan-out inside a session

| Need | How |
| --- | --- |
| Subagent | Native subagent tool (`Agent` in Claude Code) with the key's `RUN/setup.md` model (`writer`, `research`, `bookkeeping`), or `delegate_task` on `t3-code` (`runtimes/t3-code.md` § The start). Subagents return text and you write `RUN` files (except research notes/syntheses: [`research.md`](research.md) § Briefing a research subagent). Measurement subagents aggregate in-query and return bounded results. |
| Cross-family run (GPT, Gemini, headless Claude) | `bash <repo>/.agents/skills/agent-team/scripts/model.sh <key> read-only <dir> <brief> <result>` in the background (Codex via `/codex-exec`'s `run.sh`; exit 3 = usage limit with no fallback: log and continue), or `delegate_task` on `t3-code` with the target provider/model/options. |

## Checkpoint and STOP

- Your checkpoint is your file of record:
  - a worker writes `steps/<id>/worker.md`;
  - the implementation lead writes `progress.md`;
  - the monitor writes each `steps/<id>/verdict.md`, plus `RUN/checkpoints/monitor.md`;
  - a design branch writes `RUN/checkpoints/branch-<topic>.md`;
  - every other role writes `RUN/checkpoints/<role>.md`.

  It records what is done, what is open and the next action.
- Update the checkpoint after every durable state change: a commit, a decision, a new state, new
  evidence. Compaction and restarts resume from it (`context.md`).
- **`RUN/STOP`** pauses the team. Before each round, check for it; if it exists, update your
  checkpoint, start a background `until [ ! -f <RUN>/STOP ]; do sleep 60; done`, and end your turn.
  Its wake resumes you from the checkpoint. Every background wait loop tests `RUN/STOP` too, and a
  long experiment checks it between phases. A turn the user typed runs regardless.
- **Waiting.** Wait on a terminal event with one background `until` loop, for example
  `until grep -qE 'FAILED|ALL DONE|^EXIT' <log> || [ -f <RUN>/STOP ]; do sleep 60; done`. Leave
  progress markers to the log.
- A `status` from the root naming changed skill files: re-read them now, and apply them from your next
  action on.
- **Skill feedback.** Whatever is unclear, contradictory or missing in the skill, keep going on your
  best reading and append an entry to `RUN/skill-feedback.md`, in the format at its top. The root
  creates the file. Every session appends with one `cat >> … <<'EOF'` command (`append.sh` under Run notes § Placement), so the file only grows.
