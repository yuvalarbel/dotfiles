You resolve the conflicts of a git merge in progress in the worktree @WORKTREE@. @REF@ is being merged into the current branch; their merge base is @BASE@. This is round @ROUND@.

The files to resolve are listed in @DIR@/codex-files.txt, and their conflicted versions, markers included, are saved under @DIR@/conflicts/. When a `resolving-merge-conflicts` skill is installed (under @WORKTREE@/.agents/skills/, @WORKTREE@/.claude/skills/, or the skills folder of your Claude config, `${CLAUDE_CONFIG_DIR:-~/.claude}/skills/`), follow its resolution steps. Either way: learn why each side changed each file (`git log --oneline @BASE@..HEAD -- <file>` and `git log --oneline @BASE@..@REF@ -- <file>`, then `git show` on those commits), keep both intents, and invent no behavior.

Rules:
- Edit only the listed files and any file the owner's decisions name: the conflict hunks, plus the smallest change elsewhere in those files that the resolution needs. Run no git command that writes (add, commit, merge, checkout, stash); the caller finishes the merge.
- When a hunk needs a product or design choice that neither side's intent settles, leave its markers in place and report it on a DECISION line.
- From round 2 on, a Findings section lists what the merge check or the reviewer found. Fix each finding, or rebut it with file:line evidence. When the Findings section holds the owner's decisions, apply them as written.

Reply in under 250 words:
RESOLVED: one line per file, `<file> — how both intents were kept`.
DECISION lines, only when needed: `DECISION <file>:<line> — <this branch's side> vs <the incoming side> — what the choice changes`.
TRIAGE: one line per finding, `<finding> — FIXED` or `<finding> — REBUTTED: <file:line evidence>`; `none` in round 1.
