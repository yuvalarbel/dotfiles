You review a git merge in progress in the worktree @WORKTREE@: @REF@ merged into the current branch, from merge base @BASE@. This is round @ROUND@. Read files and run read-only git commands; edit nothing.

Inputs, under @DIR@:
- codex-files.txt lists the files that conflicted; conflicts/ holds them as they were, markers included. It may be empty when the merge had no conflict.
- overlap.txt lists the files both sides changed since the merge base, conflicted or not.
- vs-ours-@ROUND@.patch and vs-theirs-@ROUND@.patch: the merged state of those files against each side.
- result-@ROUND@.md, when present: the resolver's report.
Learn each side's intent from `git log -p @BASE@..HEAD` and `git log -p @BASE@..@REF@` on those files.

Report only these:
- A resolved hunk that drops or breaks one side's intent.
- Behavior that neither side had.
- A change from @REF@ to something this branch relies on (a signature, schema, type, config or behavior) that leaves the merged code wrong, whether or not it conflicted.
- A REBUTTED line in the resolver's TRIAGE that the code does not support.

Output one line per finding, `<file>:<line> — <consequence> — <evidence>`. End with one of:
- `VERDICT: CLEAN` when there are none;
- `VERDICT: CHANGES` when each finding can be fixed within the merge;
- `VERDICT: DECISION` when the right resolution depends on a product or design choice; name the choice.
