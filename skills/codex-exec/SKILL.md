---
name: codex-exec
description: Run a bounded task on a GPT model via `codex exec` as a headless worker or reviewer. Use on codex, GPT, Sol.
---

# Codex exec

Twin of `/agy-exec`: one GPT process per task, the brief in a file, the final message in a result file.

```bash
bash <this skill>/scripts/run.sh <model> <effort> <sandbox> <worktree> <brief-file> <result-file> [codex exec args]
```

- **Defaults**: `gpt-6.2-sol`, effort `high`, sandbox `read-only`. Use `workspace-write` only for
  approved edits in a throwaway worktree, never the primary checkout; check `git status` after.
- The final message goes to `<result-file>`, the event stream to `<result-file minus .md>.events.jsonl`.
  Read the result file before synthesizing; read events only to debug or count tokens.
- One process per task, parallel when independent. Run it as a background command and wait for it.
- Codex reads `AGENTS.md` but not `CLAUDE.local.md`, memory or Claude skills; put needed conventions in
  the brief.
- **Usage limit**: when the run fails on the plan's usage limit, `run.sh` retries once with the
  `Codex fallback` setting (e.g. `--profile work -m gpt-6.1-sol`) and prints `fallback: <args>` to
  stderr. With no such setting, or when the fallback hits a limit too, it exits 3: report the limit and its reset time from the events file,
  and continue without that run.
- **Resume**: `CODEX_RESUME_THREAD=<thread id>` (the `thread_id` of a run's `thread.started` event)
  sends the brief as the next turn of that thread, same sandbox; a resumed run gets no fallback.
- Untrusted input (CI logs, third-party text): pass it as content with tools disabled, per the
  caller's rules; a read-only sandbox alone does not isolate it.

## Settings

Read from the `## Skill settings` section of the repo's `AGENTS.md` (else `CLAUDE.md`), then the whole
setup file `${AGENT_SKILLS_SETTINGS:-${CLAUDE_CONFIG_DIR:-$HOME/.claude}/skill-settings.md}`, one line
each (values shell-quoted):

```markdown
- **Codex fallback**: `--profile work -m gpt-6.1-sol`
- **Codex env unset**: `ANTHROPIC_BASE_URL ANTHROPIC_CUSTOM_HEADERS`
```

`Codex env unset` names env vars `run.sh` removes before starting Codex (default none), for a Claude
setup that exports variables Codex must not inherit.

## Setup

- Install the Codex CLI and sign in (`codex login`). A setup that needs a different Codex account sets
  `CODEX_HOME` in that setup's Claude `settings.json` `env`; child processes inherit it.
- Link it: `ln -s <dir>/codex-exec ~/.claude/skills/codex-exec`. `implement` and `agent-team` find it
  as their sibling, by real path.
