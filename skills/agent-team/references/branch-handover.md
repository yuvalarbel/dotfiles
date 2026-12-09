# Branch handover

Loaded by the worker. Each owner of a PR branch (the worker, or the worker replacing a dead one) has
its own worktree, and only the current **owner** has the branch checked out.

## Release

1. Commit your owned changes.
2. Run `git switch --detach`.
3. Send the `handoff` to the next owner, or, when the next owner isn't known yet (a replacement),
   write the same into `worker.md`:
   - what ownership passes;
   - the head SHA;
   - open issues;
   - the next action;
   - `ack-by`.

From then on, make no commits to the branch until a `handoff` comes back.

## Acquire

1. Run `git switch <PR branch>`, and check that its head is the handoff's head SHA. If it isn't, ask
   the sender before going on. A replacement whose predecessor died holding the branch, once fenced
   (`roles/impl-lead.md` § Recovering a worker), switches with `--ignore-other-worktrees`.
2. Send the sender an `ack`, when it sent a `handoff`.
3. Send the implementation lead a `status` naming you as the owner, so it updates `dispatch.md`.
