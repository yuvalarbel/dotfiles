# Models

The one table of who runs on what. Roles, references and scripts name a **key** from it, never a
model. The run's `RUN/setup.md` ([`setup.md`](setup.md)) and the repo's `Models` setting override
rows (§ Override, which sets the precedence) for every session and script of the run. Every key whose
**Runs as** is `model.sh` runs through `bash scripts/model.sh <key> read-only|workspace-write <worktree> <brief> <result>` (the scripts call
the same `lib.sh`), never `run.sh` or `agy.sh` directly, so overrides and the missing-CLI fallback
apply.

| Key | Who | Model | Effort | Runs as |
| --- | --- | --- | --- | --- |
| `root` | Run root | `claude-opus-5-5` | medium | the session the user launched |
| `design-lead` | Design lead | `claude-opus-5-5` | medium | session |
| `design-branch` | Design branches | `claude-opus-5-5` | medium | session |
| `impl-lead` | Implementation lead | `claude-opus-5-5` | medium | session |
| `worker` | Workers; the session running `solo` | `claude-opus-5-5` | medium | session |
| `tester` | Testing agent | `claude-opus-5-5` | medium | session |
| `monitor` | Prod monitor | `claude-opus-5-5` | medium | session |
| `research` | Research that feeds a decision; the layer review's Claude reviewer | `opus` | — | subagent |
| `bookkeeping` | Mechanical lookups, pages, Linear, transcripts | `sonnet` | — | subagent |
| `research-verify` | Independent check of a load-bearing research claim, on another family than `research` ([`research.md`](research.md)) | `gpt-6.2-sol` | high | `model.sh`, `read-only` |
| `transcript-extract` | Extracting items from session transcripts ([`consolidation.md`](consolidation.md) step 4) | `haiku` | — | subagent |
| `writer` | Unit writer (`Writer` setting `opus`, the default) | `opus` | — | subagent, a fresh one per round |
| `writer-neon` | Unit writer (`Writer` setting `neon`) | `gemini-4-neon-high` | — | `model.sh`, `workspace-write` |
| `plan-critic` | Plan critique, first critic | `gpt-6.2-sol` | high | `model.sh`, from `scripts/critique.sh` |
| `plan-critic-2` | Plan critique, second critic | `gemini-4-neon-high` | — | `model.sh`, from `scripts/critique.sh` |
| `correctness` | Unit correctness review, every round | `gpt-6.2-sol` | high | `model.sh`, from `scripts/unit.sh` |
| `standards` | Unit standards review, round 1 | `gemini-4-neon-high` | — | `model.sh`, from `scripts/unit.sh` |
| `standards-alt` | Unit standards review, round 1, when the writer is Neon and `agy` is installed | `claude-opus-5-5` | high | `model.sh`, from `scripts/unit.sh` |
| `dispute-writer` | The writer's side of a review dispute | `claude-opus-5-5` | medium | `model.sh`, from `scripts/dispute.sh` |
| `arbiter` | Settles a review dispute both sides hold, blind; on a family neither the dispute's reviewer key nor `dispute-writer` uses, else (as when `agy` is missing, or the key is set to a side's family) a fresh blind run whose every outcome says `same-family` | `gemini-4-neon-high` | — | `model.sh`, from `scripts/dispute.sh` |
| `layer-review` | Layer review, the Codex reviewer | `gpt-6.2-sol` | high | `model.sh` |
| `complex-review` | Extra layer reviewer for a step marked complex | `opus` | — | subagent |
| `merge` | Merge conflict resolution and its review | `gpt-6.2-sol` | high | `model.sh`, from `scripts/merge.sh` |
| `ci` | CI triage and fix | `gpt-6.2-sol` | high | `model.sh`, from `scripts/ci.sh` (triage only on a `gpt-*` model: it reads untrusted logs with every tool disabled; any other engine stops at `ISOLATION_UNAVAILABLE`) |
| `prover` | `/prove-it`'s verifier | `gpt-6.2-sol` | high | `model.sh` |
| `goal-check` | Goal check | `gpt-6.2-sol` | high | `model.sh` |

`model.sh` routes `gpt-*` models to `<repo>/.agents/skills/codex-exec/scripts/run.sh`; exit 3 means the ChatGPT plan's
usage limit with no `Codex fallback`: record it in your log and continue without that run.

**Multi-provider sessions & subagents (`t3-code`):**
- `session` keys default to Claude above, and on `t3-code` may target any provider/model/effort
  `orchestrator_capabilities` offers (e.g. Antigravity `gemini-4-neon` with `thought_level`, Codex
  `gpt-6.3-astra`/`gpt-6.2-sol` with `reasoningEffort`, Claude `claude-opus-5-5` with `effort`), via
  `RUN/setup.md` (including the `multi-provider` preset) or `Models`.
- `subagent` keys (`research`, `bookkeeping`, `transcript-extract`, `writer`, `complex-review`): Claude
  sessions use their native `Agent` aliases (`opus`/`sonnet`/`haiku`); non-Claude sessions (Antigravity,
  Codex) resolve them via `delegate_task` (or their provider's native subagent when same-provider) using
  the provider/model/options from `RUN/setup.md`.

## Engines

The model id picks the engine; `scripts/lib.sh` (`run_model <key> …`) applies it for every script:

| Model id | Engine | Read-only | Writes |
| --- | --- | --- | --- |
| `gpt-*` | `run.sh` | sandbox `read-only` | sandbox `workspace-write` |
| `gemini-*` | `scripts/agy.sh` (per `/agy-exec`); effort is in the id | mode `plan` | mode `accept-edits` |
| `claude-*` | `scripts/claude.sh` (`claude -p`) | edit tools disallowed | edit tools allowed |
| `opus`, `sonnet`, `haiku` | an `Agent` subagent with that `model` | — | — |

**A CLI that is missing** (`command -v codex` or `agy` fails): its rows run on `claude-opus-5-5`
instead, through `scripts/claude.sh` (`claude -p`; read-only runs get only Read, Grep and Glob).
`lib.sh` does this for scripts; a session does it for its own runs, and the root notes it in Run
notes. With no `claude` CLI on `PATH` either, `claude.sh` exits 4 and the caller runs the brief on an
`opus` subagent (`implement.md` § Unit loop, `NEEDS_SUBAGENT`).

## Override

```markdown
- **Models**: `<key>=<model>[:<effort>], …` — e.g. `correctness=gpt-6.1-sol:xhigh, standards=claude-opus-5-5`
```

A row's model and effort come from the run's setup file when its row for the key names a model
(`RUN/setup.md`; `solo`'s is `<worktree>/.agent-team/setup.md`; scripts reach it through `setup.md` §
The file), else from the repo's `Models` override when it names the key (`key=model` without
`:<effort>` keeps the table's effort), else from the table; `model.sh` runs a missing or `—` effort as
`high`. Every session reads its key's row in `RUN/setup.md` at its start check.
