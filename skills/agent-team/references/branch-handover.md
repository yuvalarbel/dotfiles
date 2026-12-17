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

1. Find the branch's newest commit, local or pushed, as a SHA (`<b>` = the PR branch). `ls-remote` exit 2 means
   it was never pushed; any other failure stops here until the fetch works:

   ```bash
   rc=0; git ls-remote --exit-code origin "refs/heads/<b>" > /dev/null || rc=$?
   if [ "$rc" = 0 ]; then git fetch -q origin "+refs/heads/<b>:refs/remotes/origin/<b>" || exit 1
   elif [ "$rc" = 2 ]; then git update-ref -d "refs/remotes/origin/<b>"; else exit "$rc"; fi
   if git rev-parse -q --verify "refs/heads/<b>" > /dev/null &&
     ! git merge-base --is-ancestor "<b>" "origin/<b>" 2> /dev/null; then tip="<b>"; else tip="origin/<b>"; fi
   tip=$(git rev-parse --verify "$tip^{commit}") && echo "$tip"
   ```

2. Check that commit against the **expected SHA**: the brief's `head:` when a fence pushed one
   (`placement.md` § The RUN mirror, Fence and close), else the handoff's head SHA (a replacement's:
   `worker.md`'s), else an adopted step's PR head (`worker.md` step 1; with no PR, none to match). Equal to it, or containing
   it (`git merge-base --is-ancestor <sha> "$tip"`: the predecessor committed after recording it), and
   containing `origin/<b>` when that exists, is the go-ahead. Otherwise ask before going on: the sender when it is alive, else the implementation lead.
3. `git switch -C "<b>" "$tip"` (a fenced replacement adds `--ignore-other-worktrees`: its dead
   predecessor's worktree may hold the branch).
4. Send the sender an `ack`, when it sent a `handoff`.
5. Send the implementation lead a `status` naming you as the owner, your worktree and your `HEAD`, so
   it updates `dispatch.md`.
