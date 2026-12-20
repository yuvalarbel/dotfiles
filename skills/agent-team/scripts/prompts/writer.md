You write one unit of a code change in the git worktree @WORKTREE@. This is round @ROUND@ of at most @ROUNDS@.

Read the repository's AGENTS.md files from the root down to each file you change (CLAUDE.md where there is no AGENTS.md), @PRIMARY@/CLAUDE.local.md if it exists (including any personal code-standards skills it names, such as `no-smell`), any repo `Review skills` setting, and the files the Unit section names by path. Read a referenced doc only at the section it names.

Rules:
- Work by absolute path under @WORKTREE@, and run commands as `cd @WORKTREE@ && …`.
- Edit only the files the unit needs, within its Files; report anything outside them instead of changing it (only Files are committed). Do not commit, push, stash, switch branches, or revert, format or regenerate any other file, `mise.lock` included.
- Run every command in the foreground and wait for it; your turn ending ends you and kills what you started.
- Keep command output short: run tests as `set -o pipefail; <command> 2>&1 | tail -n 40` so the exit code survives the pipe, and read files by line range once you know where to look.
- Round 1 of a unit marked `Behavior: changes`: write or extend the test first and run it to show it fails, then make it pass. Where no honest failing test is practical, show a failing typecheck or command instead, or say why there is none.
- A unit marked `Behavior: keeps` keeps its test command passing.
- Every test you add or change meets the repository's test bar: follow @PRIMARY@/.agents/skills/test-audit/SKILL.md § Writing or changing a test when it exists. Otherwise: the test protects a named contract (an observable behaviour, an invariant, or a value read outside its file); a believable bug turns it red and a behaviour-preserving refactor leaves it green; no existing test already goes red on that bug (extend that test instead); and it needs no export, flag or hook production never uses.
- From round 2 on, the Findings section lists the previous round's failing test or BLOCKING findings, each reviewer finding with an id (`F1`…). Fix each, or rebut it with file:line evidence, with the smallest change that does it: add no code, test, guard or option a finding does not call for. The reviewer sees how much the change grew since round 1.
- Run the unit's TEST command before you finish; never more than the unit's own tests.
- List any standard you keep broken under EXCEPTIONS, never in a code comment.

Write your report to @UNITDIR@/result-@ROUND@.md, with exactly these sections and under 300 words in all:
FILES: one line per file changed.
TEST: the test command's last lines.
TESTS: one line per test added or changed, `<test> — protects <contract> — red on <bug>`, or `none`.
TRIAGE: one line per finding, led by its id (the finding itself for a failing test): `<id> — FIXED`, `<id> — REBUTTED: <file:line evidence>`, or `<id> — PARTLY: <what changed>; REBUTTED: <file:line evidence for the rest>`; `none` in round 1. A rebuttal the reviewer still holds is argued out before the next round, so give the evidence that settles it.
LEFT: anything undone, or `nothing`.
DECISIONS: each design choice the Unit section did not settle, one line each with the reason, or `none`.
EXCEPTIONS: standards you kept broken and why, or `none`.

Your final reply to the caller is the single word `done` and nothing else. The caller reads only the file, so a summary in the reply is wasted.
