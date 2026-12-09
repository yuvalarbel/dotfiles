# Models

The one table of who runs on what. Roles, references and scripts name a **key** from it, never a
model. The `Models` setting ([`settings.md`](settings.md)) overrides any row, for every session and
script of the run. Every key whose **Runs as** is `model.sh` runs through
`bash $I/scripts/model.sh <key> read-only|workspace-write <worktree> <brief> <result>` (the
scripts call the same `lib.sh`), never `run.sh` or `agy.sh` directly, so overrides and the missing-CLI
fallback apply.

| Key | Who | Model | Effort | Runs as |
| --- | --- | --- | --- | --- |
| `root` | Run root | `claude-opus-5-5` | medium | the session the user launched |
| `design-lead` | Design lead | `claude-opus-5-5` | medium | session |
| `design-branch` | Design branches | `claude-opus-5-5` | medium | session |
| `impl-lead` | Implementation lead | `claude-opus-5-5` | medium | session |
| `worker` | `agent-team` workers; the session running `/implement` | `claude-opus-5-5` | medium | session |
| `tester` | Testing agent | `claude-opus-5-5` | medium | session |
| `monitor` | Prod monitor (only with a `Prod verify` setting) | `claude-opus-5-5` | medium | session |
| `research` | Research that feeds a decision; the layer review's Claude reviewer | `opus` | — | subagent |
| `bookkeeping` | Mechanical lookups, pages, tracker updates, transcripts | `sonnet` | — | subagent |
| `writer` | Unit writer (`Writer` setting `opus`, the default) | `opus` | medium | subagent, a fresh one per round |
| `writer-neon` | Unit writer (`Writer` setting `neon`) | `gemini-4-neon-high` | — | `model.sh`, `workspace-write` |
| `plan-critic` | Plan critique, first critic | `gpt-6.2-sol` | high | `model.sh`, from `scripts/critique.sh` |
| `plan-critic-2` | Plan critique, second critic | `gemini-4-neon-high` | — | `model.sh`, from `scripts/critique.sh` |
| `correctness` | Unit correctness review, every round | `gpt-6.2-sol` | high | `model.sh`, from `scripts/unit.sh` |
| `standards` | Unit standards review, round 1 | `gemini-4-neon-high` | — | `model.sh`, from `scripts/unit.sh` |
| `standards-alt` | Unit standards review, round 1, when the writer is Neon | `claude-opus-5-5` | high | `model.sh`, from `scripts/unit.sh` |
| `layer-review` | Layer review, the Codex reviewer | `gpt-6.2-sol` | high | `model.sh` |
| `complex-review` | Extra layer reviewer for a step marked complex | `opus` | — | subagent |
| `merge` | Merge conflict resolution and its review | `gpt-6.2-sol` | high | `model.sh`, from `scripts/merge.sh` |
| `ci` | CI triage and fix | `gpt-6.2-sol` | high | `model.sh`, from `scripts/ci.sh` (triage only on a `gpt-*` model: it reads untrusted logs with every tool disabled; any other engine stops at `ISOLATION_UNAVAILABLE`) |
| `prover` | The proof's cold verifier (`loop.md` § Prove) | `gpt-6.2-sol` | high | `model.sh` |
| `goal-check` | Goal check | `gpt-6.2-sol` | high | `model.sh` |

`model.sh` routes `gpt-*` models to the sibling `codex-exec` skill's `scripts/run.sh`; exit 3 means the
plan's usage limit with no `Codex fallback`: record it in your log and continue without that run.

## Engines

The model id picks the engine; `scripts/lib.sh` (`run_model <key> …`) applies it for every script:

| Model id | Engine | Read-only | Writes |
| --- | --- | --- | --- |
| `gpt-*` | `codex-exec/scripts/run.sh` | sandbox `read-only` | sandbox `workspace-write` |
| `gemini-*` | `scripts/agy.sh` (per `/agy-exec`); effort is in the id | mode `plan` | mode `accept-edits` |
| `claude-*` | `scripts/claude.sh` (`claude -p`) | edit tools disallowed | edit tools allowed |
| `opus`, `sonnet` | an `Agent` subagent with that `model` | — | — |

**A CLI that is missing** (`command -v codex` or `agy` fails, or `codex-exec` is not next to this
skill): its rows run on `claude-opus-5-5` instead, through `scripts/claude.sh` (`claude -p`; read-only
runs get only Read, Grep and Glob). With no `claude` CLI on `PATH` either (a desktop-only setup),
`claude.sh` exits 4 and the caller runs the brief on an `opus` subagent (`loop.md` § Unit loop,
`NEEDS_SUBAGENT`). `lib.sh` does this for
scripts; a session does it for its own runs and says so once in its log (`agent-team`: Run notes).
It is never fatal. The one exception is `ci`: CI triage stops at `ISOLATION_UNAVAILABLE` (above).

## Override

```markdown
- **Models**: `<key>=<model>[:<effort>], …` — e.g. `correctness=gpt-6.1-sol:xhigh, standards=claude-opus-5-5`
```

A row's model and effort come from the override when the key is there, else from the table. Every
session reads this file and the `Models` setting once, at its start.
