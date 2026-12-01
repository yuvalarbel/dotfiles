---
name: agy-exec
description: Run a bounded task on Gemini 4 Neon via the Antigravity CLI (`agy`) as a headless worker, like `codex exec`. Use when asked to use agy, neon or Gemini as a subagent, reviewer or second opinion.
---

```bash
cd <worktree> && agy --model gemini-4-neon-high --mode plan --dangerously-skip-permissions \
  -p "$(cat <brief-file>)" --output-format text < /dev/null > <result-file> 2>&1
```

- One process per task, parallel when independent. Read the result file before synthesizing.
- `< /dev/null` and `--dangerously-skip-permissions` are required: headless can't prompt, and denied commands return "no output produced".
- Run in a throwaway worktree, never the primary checkout; `--mode plan` is read-only intent, unverified. Check `git status` after.
- Models: `gemini-4-neon-{low,medium,high,xhigh}`; default high.
- agy reads `AGENTS.md` and `.agents/skills/` but not `CLAUDE.local.md`; put needed conventions in the brief.
