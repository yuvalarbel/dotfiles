---
name: agy-exec
description: Run a bounded task on Gemini 4 Neon via the Antigravity CLI (`agy`) as a headless worker or reviewer.
---

# Agy exec

Twin of `/codex-exec`: one Gemini process per task, the brief in a file, the reply in a result file.

```bash
cd <worktree> && agy --model gemini-4-neon-high --mode plan --dangerously-skip-permissions \
  --disable-slash-commands -p "$(cat <brief-file>)" --output-format text < /dev/null > <result-file> 2>&1
```

- One process per task, parallel when independent. Read the result file before synthesizing.
- `< /dev/null` and `--dangerously-skip-permissions` are required: headless can't prompt, and denied
  commands return "no output produced". `--disable-slash-commands` keeps a brief that starts with `/`
  plain text.
- Run in a throwaway worktree, never the primary checkout; `--mode plan` is read-only intent,
  unverified. Check `git status` after. `--mode accept-edits` lets it write.
- Models: `gemini-4-neon-{low,medium,high,xhigh}`; default high.
- agy reads `AGENTS.md` and `.agents/skills/` but not `CLAUDE.local.md` or memory; put needed
  conventions in the brief.
- Not installed (`command -v agy` fails): tell the caller, which continues without the Gemini run.

## Setup

Install the Antigravity CLI and sign in once interactively (`agy`). Link the skill:
`ln -s <dir>/agy-exec ~/.claude/skills/agy-exec`. `implement` runs agy through its own `scripts/agy.sh`,
which follows this page.
