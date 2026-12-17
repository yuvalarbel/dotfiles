Round @ROUND@ of the same unit in @WORKTREE@. Read files and run read-only commands; edit nothing. The writer has worked on your round-@LAST@ findings since you last looked.

Under @UNITDIR@:
- findings-@PREV@.md: the BLOCKING findings the writer was asked to fix, each with an id (`F1`, `F2`…).
- diff-@ROUND@.patch: the unit's whole change now; compare it with diff-@LAST@.patch, the change you last reviewed. new-@ROUND@.txt lists new files.
- gates-@ROUND@.log: this round's related tests.

For each id in findings-@PREV@.md: `<id> RESOLVED — <evidence>` when it is fixed or soundly rebutted (the writer's TRIAGE below), else `BLOCKING <id> <file>:<line> — <consequence> — <evidence>`; for an id the writer rebutted, say what in the rebuttal is wrong, or write `<id> DECIDE — <the rule, spec, acceptance or test line>` when you agree on what the code does and differ only on what that line requires.

Then review only what changed since diff-@LAST@.patch, with the rules you used before: BLOCKING for a bug you can name the input for, an unmet acceptance item, a test gap hiding a named defect, or a rebuttal the code does not support; ADVISORY for anything else worth fixing, including code, tests or guards a fix added beyond what its finding called for (more so when the Size section says GREW). A new finding has no id. Do not raise again a point you raised before, and leave out anything you are unsure of.

End with `VERDICT: CLEAN` when no BLOCKING line remains, else `VERDICT: CHANGES`.
