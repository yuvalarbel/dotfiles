# Placement: where roles and heavy runs go

`RUN` and the root, design lead, implementation lead and monitor always live on the root's machine;
workers and the tester too, unless the run's `Placement` sends them to a remote workspace. Every heavy
command, on any machine, goes through `admit.sh` (§ Capacity). `S=<repo>/.agents/skills/agent-team/scripts`
throughout; each script's usage header gives its flags and output.

Read by section: the root reads § Run notes at kickoff; the starters (the root for the tester, the
implementation lead for workers) read § Placing a role through § Deleting a workspace; a role started
remotely reads § On a remote machine; every role reads § Capacity before a heavy command it runs itself.

## Placement

`Placement` and `Remote workspaces` come from `RUN/setup.md`, which the root resolves from the repo's
settings ([`setup.md`](setup.md) § Defaults; formats in [`repo-settings.md`](repo-settings.md)).
The scripts read them there first (`lib.sh`): from a checkout without the setup link (the main
checkout), run `remote.sh` and `admit.sh` with `AGENT_TEAM_SETUP=<RUN>/setup.md` (`protocol.md` § Start
check); `mirror.sh` and `watch.mjs` set it from their `RUN`. `Placement` names, per role:

| Value | The role runs |
| --- | --- |
| `local` (default) | On the root's machine |
| `remote` | On a remote workspace (§ Remote workspaces) |
| `auto` (`worker` only) | Locally while `admit.sh --check session` prints `ADMIT room`, otherwise remote |

`workspaces=<n>` (default 3) caps the remote workspaces each starter creates for the run. In
`dry-run` every role runs locally (`setup.md` § Validate): its base branches exist only on the root's
machine.

## Run notes

When `Placement` names `remote` or `auto` (and the run is live), the root adds `### Placement` to
Run notes at kickoff, before starting anyone:

- Appends to `steps/<id>/evidence.md` and `skill-feedback.md` go only through
  `bash $S/append.sh <RUN> <path in RUN> < <text file>`; the mirror applies a remote role's appends to
  those two files only.
- Write a message file as `<name>.md.tmp`, then rename it to `<name>.md`. Name paths inside `RUN` as
  `RUN/<path>` in messages; each reader resolves them against its own `RUN`.
- A message naming a SHA to or from a role on another machine is sent only after that branch is
  pushed; the receiver fetches it and checks `git rev-parse --verify '<sha>^{commit}'` before acting.
- On the root's machine, before sending to, or acting on a message from, a remote role (its
  `dispatch.md` line or a `RUN/workspaces/<name>.md` file names it), run `bash $S/mirror.sh <RUN> sync`;
  when it exits 1, send nothing and read `RUN/.mirror.log`.

## Remote workspaces

The `Remote workspaces` setting holds the commands and their contract (`exec` non-interactive and
byte-transparent: [`repo-settings.md`](repo-settings.md)); `scripts/remote.sh` runs them
with `{name}` filled. A workspace this run creates is named `<run>-tester` (the root's) or `<run>-w<k>`
(the implementation lead's), and recorded by its creator in `RUN/workspaces/<name>.md` (creator, roles
on it, created at). Only its creator places roles on it, closes them, and deletes it, until run close:
then the root closes what is left and deletes every workspace (`SKILL.md` § Done when).

## Placing a role

Before each start of a remote tester, and of a worker when the repo sets `Capacity` or `Placement`
sends workers off `local`:

1. **Destination.** From § Placement. For a worker, check it with `bash $S/admit.sh --check session`
   (on a remote workspace add `--host "$(bash $S/remote.sh prefix <ws>)"`): exit 0 is room, 75 none,
   and `fit=<k>` is how many sessions fit now; on `go N`, start at most `k` live. Locally the check is
   enforced only when the repo sets `Capacity`: without it, it always exits 0, and a line starting
   `ADMIT advisory` caps nothing and only informs (`auto` reads it as no room). Exit 70 (the machine could not be read)
   is neither room nor refusal: locally, start the worker and note it once in `progress.md`; on a
   workspace, or 69 (it does not answer), skip that workspace.
2. **Remote: the workspace.** The first of yours whose check passes; else, under `workspaces`, create
   the next (`remote.sh create <run>-w<k>`) and check it.
3. **No room anywhere** (a worker, after a refusal with exit 75; the tester starts at kickoff wherever
   § Placement puts it). On
   herdr, start nothing: write `RUN/slots/<slot>.capacity` holding the destination (`local` or the
   workspace name), and start the step on `EVENT room <destination>` (§ Releasing). On the desktop
   (no starts on a woken turn), start it held (`roles/impl-lead.md` § Dispatch) with the same
   `.capacity` file, on its destination machine (a workspace after steps 4–6 there).
4. **Remote: the merge gate.** The workspace's Claude settings (read in `exec`'s environment, where its
   sessions start) deny `Bash(gh pr merge:*)`. This exits 0 when they do; otherwise, or without
   `python3` there, ask the user as the root's launch check 1 does:

   ```bash
   bash $S/remote.sh exec <ws> -- python3 - << 'EOF'
   import json, os
   p = os.path.join(os.environ.get("CLAUDE_CONFIG_DIR") or os.path.expanduser("~/.claude"), "settings.json")
   d = json.load(open(p)).get("permissions", {}).get("deny", [])
   exit(not (isinstance(d, list) and "Bash(gh pr merge:*)" in d))
   EOF
   ```
5. **Remote: the mirror.** `bash $S/mirror.sh <RUN> add <name> <ws> [--slot <slot>] [--wake <herdr
   label>] <owned…>` (`--wake` on herdr; quote each owned pattern). `<name>` is the role's id: its
   herdr name (`<r>-<step id>`, `<r>-tester`), on the desktop the step id or `tester`; the inbox and the
   herdr wake use it. It prints `mirror=<path>`, the role's `RUN`. Exit 69 means rsync over the exec
   prefix failed: place the role locally and tell the user once.

   | Role | Owned patterns |
   | --- | --- |
   | Worker for step `<id>` | `/steps/<id>/worker.md /steps/<id>/review.md /asks/<id>.md /events/<id>.jsonl` |
   | Tester | `/steps/*/criteria.md /checkpoints/tester.md /asks/tester.md /test-queue.md /envs.md /scenarios.md /regression/** /steps/*/artifacts/**` |

6. **Start** per `runtimes/herdr.md` § Remote start, or on the desktop § Desktop remote start below,
   with the kickoff prompt of `runtime.md` § The start, `RUN=<its mirror>`, prefixed with (`<repo>`
   here is `remote.sh get repo`):

   ```
   You run on remote workspace <ws> (the root's RUN is <root RUN>): read <repo>/.agents/skills/agent-team/references/placement.md § On a remote machine first; it overrides how your role file writes RUN and sends messages.
   ```

   When the adapter's remote target (herdr machine label, desktop SSH connection) is missing, the
   workspace's `create` broke its contract: `mirror.sh <RUN> remove <name> --force`, then place the
   role locally.
7. **Record** the workspace, machine label and mirror name in `RUN/workspaces/<ws>.md`, and for a
   worker also beside its id in `dispatch.md`.

### Desktop remote start

After the role's mirror is registered, on a turn that may start: the start call
(`runtimes/claude-desktop.md` § The start call) with `target: "ssh"`, `host` = `remote.sh get desktop
<ws>` (a saved SSH connection that `mcp__ccd_session__list_start_targets` lists; otherwise step 6's
missing target), `cwd` = `remote.sh get repo <ws>`, `use_worktree: true`, and for a worker
`source_branch: <step base>` after `remote.sh exec <ws> -- git -C <repo> fetch origin +<step
base>:<step base>`. The mirror carries files only, and the app wakes no session when one arrives, so
messages to and from a remote role still go by `SendMessage` (§ The RUN mirror, § On a remote machine).
Close one, for any reason, by § The RUN mirror, Fence and close: `stop_session` alone leaves the
session running, and `archive_session` alone leaves its mirror registered.

### Releasing

A step with a `.capacity` file starts (or its held worker gets its `.go`) when it passes the dispatch
gate, `RUN/STOP` is absent, and `--check session` exits 0 on its destination; delete the `.capacity`
file in the same turn. A held worker that is ready except for a refused check gets a `.capacity` file
then. Release one step per passing check. A step that fails the gate at that moment loses its
`.capacity` file and waits on the gate like any held step. The watcher sends `EVENT room <destination>`
at each passing check while a step waits there.

## The RUN mirror

`scripts/mirror.sh` runs on the root's machine and syncs each remote role's copy every 30 seconds
(its push includes `RUN/STOP`; the rest of what it pulls and pushes: its usage header). A push that fails skips that cycle's deliveries. Each
file keeps one writer.

- **Messages to a remote role:** sync first (§ Run notes). On herdr, the sync delivers the inbox file
  and wakes the recipient once it is idle or done, and the loop wakes a local recipient of a remote role's message. On the
  desktop, `SendMessage` after the sync; the mirror carries files only.
- **Health:** failures go to `RUN/.mirror.log`. Before treating a remote worker as stale, check the
  age of `RUN/mirrors/<name>.ok` (touched at each good pull): an old one means the mirror stopped, not
  the worker; run `mirror.sh <RUN> ensure` and read the log.
- **Fence and close**: how every remote role closes, worker or tester: finished, before a restart or
  replacement, or at run close. Skip steps 1–3 when the provider deleted its workspace (`remote.sh list`
  no longer shows it).
  1. **Stop the old writer.** A `✓` worker first passes `runtime.md` § Who closes what's checks, run in
     its worktree through `remote.sh exec <ws> --`; when one fails, leave it open, except on `tidy`'s
     yes at run close, where step 2 then saves its work. herdr: `herdr
     --machine <label> workspace close <workspace id>`. Desktop: `stop_session`, then wait until
     **list** shows it runs no turn and holds no background work; while a job still runs, ask as step
     3 does.
  2. **Save a worker's work**, unless it is `✓` and passed step 1's checks (its branch is pushed, and
     its merge may have deleted it): unpushed commits to its branch, and uncommitted changes as one commit on a side branch. It
     prints `head <sha>`, the branch head it pushed, and `salvage <ref>` when there were changes: name both in `dispatch.md` and in the replacement's brief (`head:
     <sha>`, `salvage: <ref>`); the replacement acquires against that head, not the older checkpoint.
     When it fails, stop and fix the cause first. Its local form, for a local worker whose replacement goes to
     a workspace (`impl-lead-cases.md` § Recovering a worker): the same `sh -c …` in its worktree,
     without the `remote.sh exec <ws> --` prefix.

     ```bash
     bash $S/remote.sh exec <ws> -- sh -c 'cd "$1" && git push origin "HEAD:refs/heads/$2" &&
       echo "head $(git rev-parse HEAD)" &&
       d=$(mktemp -d) && trap "rm -rf \"$d\"" EXIT && export GIT_INDEX_FILE="$d/index" &&
       git read-tree HEAD && git add -A && t=$(git write-tree) && unset GIT_INDEX_FILE &&
       if [ "$t" != "$(git rev-parse "HEAD^{tree}")" ]; then
         c=$(git commit-tree "$t" -p HEAD -m salvage) && r="$3-$(git rev-parse --short "$c")" &&
         git push origin "$c:refs/heads/$r" && echo "salvage $r"; fi' \
       - <worktree> <branch> agent-team/<run>-<id>-salvage
     ```
  3. **Close.** herdr: `remote.sh exec <ws> -- git -C <rrepo> worktree remove --force <worktree>`.
     Desktop: `archive_session` (refused while live work or Remote Control is active — then add a
     `blocking` asks line "archive <its **link**> from the sidebar, then type `restart <role>`" or for a
     worker "then type `next 1` in the implementation lead", and stop there). Archiving does not remove the
     worktree: once archived, run `remote.sh exec <ws> -- git -C <rrepo> worktree remove --force <worktree>`.
  4. `mirror.sh <RUN> remove <name>`: the last pull; messages delivered but unread return to the root's
     inbox for the replacement, and a release (`.go`) not yet consumed is dropped; then the role is
     unregistered. It exits 1 and keeps the registration when that fails: fix the cause and rerun. For a
     deleted workspace: `remove <name> --force`, and note in `dispatch.md` that its last minute of
     writes may be lost.
  5. A restart or replacement goes through § Placing a role again; its own `mirror.sh add` gets a fresh remote
     directory (`add` exits 64 while the name is still registered). It resumes from the last pulled
     owned files (`worker.md` or the tester's checkpoint), the pushed branch and any salvage ref; a held
     one waits for a new `.go`.

## On a remote machine

Your `RUN` is a mirror of the root's, refreshed every 30 seconds: read any path under the root's `RUN`
(a brief, a slot file) at the same place under yours. These rules override how your role file writes
`RUN` and messages:

1. **First turn**, before your role file's first step: link the setup (`protocol.md` § Start check,
   step 4), then in your worktree run the repo's `prepare` value for your workspace (named in your
   kickoff): `cd <worktree> && p=$(bash $S/remote.sh get prepare <ws>) && bash -c "$p"`.
   `get` exiting 64 with `has no prepare=` on stderr means none is set; any other failure, of `get` or
   of `prepare`, goes to your starter as `status` `blocked` with its last lines.
2. Write whole only your owned files (§ Placing a role, step 5). Add to any other file only with
   `append.sh` (§ Run notes).
3. Send a message by writing its inbox file (`.md.tmp`, then renamed): the mirror delivers it and wakes
   the recipient. On the desktop, `SendMessage` as usual. A decision goes to its decider as a message
   (`decide.mjs` runs on the root's machine).
4. Push your branch after every commit (in live mode), so your checkpoint's head can always be fetched.
   A message naming a SHA you lack: fetch, then `git rev-parse --verify '<sha>^{commit}'` before
   acting. On the desktop, a message from another remote role: wait a minute before reading the files it
   names, so the mirror carries them over.
5. A held slot's `.go` arrives by delivery, up to a minute late.

## Capacity

`scripts/admit.sh` admits work against the machine's real room, as `scripts/capacity.sh` reads it (what
each does, and every outcome: their usage headers); each running command reserves its class cost until
it exits. With a `Capacity` setting it also sets the concurrency from free memory; without one it leaves
the command's own concurrency. Run each heavy command you
start yourself (`Verify`, e2e, a build) as
`bash $S/admit.sh <test|typecheck|build|e2e> -- <command…>` on the machine that runs it; `unit.sh` (its
test and vitest gates) and `merge.sh` (its check) already do. Work a command sends to another machine
(a `Heavy runs` job) is admitted only where the repo's command does so there.

The `Capacity` setting overrides these defaults (`k=v, …`, numbers only; anything else makes
`admit.sh` exit 64): `load=0.7` (a session needs load5 under `load` × CPUs; skipped under a cgroup CPU
quota), `mem=12` (GB a session needs), `disk=15` (GB), `readings=2` (pressured readings in a row before
refusing), `slots=2` (admitted commands at once per machine; `AGENT_TEAM_GATE_SLOTS` overrides),
`task=2` (GB per concurrent task), `wait=0` (minutes a command waits for room before it is forced to
concurrency 1), and class costs in GB: `test=4`, `typecheck=6`, `build=8`, `e2e=10`. Setting
`Capacity` at all also turns the local session check from advisory into a gate (§ Placing a role).

## Out of memory

`unit.sh` counts a try as crashed on exit 137 or a runner diagnostic (an out-of-memory, `Killed`,
`SIGKILL` or worker-crash message). Each try keeps its log (`test-<n>.try<k>.log`; `test-<n>.log`
links the latest) and, after a crash, a `TRY` line in the summary with the concurrency and workers
`admit.sh` ran it with. A crash retries once at half of those (`TURBO_CONCURRENCY`,
`AGENT_TEAM_CONCURRENCY` and the whole-number `VITEST_MAX_WORKERS`; 1 where the tool chose); a crash
at 1, or a second crash, is `INFRA_FAILED`. A `TEST` whose script fixes turbo's `--concurrency`
ignores the halving: write it with
`--concurrency=${AGENT_TEAM_CONCURRENCY:-<n>}`.

After `INFRA_FAILED` on `TEST`, the summary names a `TREE` (`HEAD` plus the unit's own changes, what
its commit would hold) and a `TEST_KEY`. When the repo's `Heavy runs` setting names a place off this
machine:

1. `c=$(git commit-tree <tree> -p HEAD -m 'agent-team test tree')`, then
   `git push origin "$c:refs/heads/agent-team/<run>-<unit>-<tree's first 8>"` (in `dry-run`, skip to the
   stop below).
2. Run the unit's `TEST` at that commit there, as `Heavy runs` says.
3. Write `<unit-dir>/test-<n>.external`: first line `tree=<tree> test=<TEST_KEY> exit=<its status>`,
   then its output. Delete the pushed branch.
4. Rerun `check <n>`: it takes that result in place of a local run while the tree and `TEST` still
   match (otherwise it moves the file to `.stale` and runs locally), as its own `TRY off-machine` line
   and `test-<n>.external.log`, then runs the other gates here.

A crash there too, a summary without a `TREE`, or no `Heavy runs`, `dry-run`, or an `INFRA_FAILED` from the vitest gate: stop the unit:
record `INFRA_FAILED` and the log paths in your checkpoint, send your starter `status` `blocked`
(out of memory), and add one `blocking` asks line naming the logs: "free memory on this machine, set
`Heavy runs`, or move the step to a remote workspace, then tell me to rerun". The implementation lead
may move the step itself when `Placement` names `remote` or `auto`: a replacement placed there, once
`impl-lead-cases.md` § Recovering a worker has fenced the local one and saved its work.

## Deleting a workspace

When every role placed on it has closed through § The RUN mirror, Fence and close, its step 4
`mirror.sh remove` included, and its checkout holds nothing more: with
`<rrepo>` from `remote.sh get repo <ws>`, `remote.sh exec <ws> -- git -C <rrepo> worktree list` shows
only `<rrepo>` itself, `git -C <rrepo> status --short` prints nothing, and `git -C <rrepo> log
--exclude=<branch> … --branches --not --remotes`, with one `--exclude` per closed role's branch (its
work saved or merged), prints nothing either. Then
`remote.sh delete <ws>` and delete `RUN/workspaces/<ws>.md`. Its creator deletes it once empty; the
root deletes what is left at run close.
