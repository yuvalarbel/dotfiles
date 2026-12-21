# Setup: runtime, models and placement for the run

The root runs this as its last launch check, before any session starts; `solo` runs § Solo. It
resolves the runtime, the writer, where each role runs, and every `models.md` key's model and effort,
which kickoff writes to `RUN/setup.md` for every role and script (`models.md` § Override). The order:
§ Ask or reuse, the questions when asking, § Validate, the profile when asking, then the line.
**Done when** § Validate passes and the line is printed.

## Defaults

For each item, the first source that sets it wins:

1. **This run's answers** ([`setup-questions.md`](setup-questions.md)), when asked.
2. **Repo settings** (`repo-settings.md`): `Runtime`, `Writer`, `Models`, `Placement`, `Remote workspaces`.
   Each is a pin for every run in that repo: it wins over the profile, and only this run's answers
   override it, for this run. `Remote workspaces` comes only from here.
3. **Profile**: the user's last setup in any repo (`setup-questions.md` § Profile). A saved runtime that
   is unavailable now is dropped. A profile value a pin overrides is one line under `RUN/setup.md` §
   Notes.
4. **The skill**: `runtime.md` § Selection, `models.md`, preset `standard`, writer `opus`, `Placement`
   default; on `t3-code`, `Root: no` and `Groups: single`.

## Ask or reuse

A root started by another session (no human watching) takes defaults without asking, writes the profile
when absent (`setup-questions.md` § Profile), and notes it in `RUN/setup.md` § Notes. Otherwise ask
([`setup-questions.md`](setup-questions.md)) when any of these holds, else take defaults:

- no profile exists (`${CLAUDE_CONFIG_DIR:-~/.claude}/agent-team/profile.md`);
- the `setup` flag, or the repo's `Setup` setting is `ask`;
- the environment **drifted** from the profile's fingerprint: a resolved CLI (`codex`, `agy`, `claude`)
  is gone, the saved runtime is unavailable, or herdr appeared where it was absent.

The line, printed last and repeated in Run notes and the kickoff message:
`Setup: <preset> · <runtime> · workers <where> · tester <where> · writer <writer> (<asked | saved>; add
the word setup to change it)`.

## Presets

A preset starts from the `models.md` table with the repo's `Models` override applied:

| Preset | Model and effort |
| --- | --- |
| `standard` | As they are (all-Claude sessions) |
| `economy` | Every effort −1 step (`max`→`xhigh`→`high`→`medium`→`low`) |
| `max quality` | Every effort +1 step (`low`→`medium`→`high`→`xhigh`) |
| `multi-provider` (`t3-code` only, when Antigravity, Codex & Claude are available) | `design-lead`/`design-branch`: `claude-opus-5-5` (`effort: medium`); `impl-lead`/`worker`: `gemini-4-neon` (`thought_level: medium`); `tester`: `gpt-6.3-astra` (`reasoningEffort: high`); `monitor`: `gpt-6.3-astra` (`reasoningEffort: medium`); `Writer`: `neon`; `gpt-*` review/`model.sh` keys (`correctness`, `layer-review`, `merge`, `ci`, `prover`, `goal-check`, `research-verify`, `plan-critic`): `gpt-6.3-astra` (`high`). Missing providers fall back per § Validate. |
| last profile | Profile's preset, then its overrides for keys repo `Models` leaves unset |

Shifts skip repo-pinned efforts (`key=model:effort`), `—`, and `subagent` rows. `root` is this session's
own model and effort.

## Validate

Each change below is one line under `RUN/setup.md` § Notes.

- **Values**: each key is a `models.md` key, listed once; `root` takes no edit. On `claude-desktop`/`herdr`,
  `session` keys take `claude-*` + effort (`low`–`max`) and `subagent` keys take `opus`/`sonnet`/`haiku`
  (no effort). On `t3-code`, both `session` and `subagent` keys may take any provider/model/effort
  `orchestrator_capabilities` offers (e.g. `gemini-*` + `thought_level`, `gpt-*` + `reasoningEffort`,
  `claude-*` + `effort`) as well as `opus`/`sonnet`/`haiku` for `subagent` keys. `model.sh` keys take
  `gpt-*`/`claude-*` + effort (missing/`—` → `high`), or `gemini-*` with `—`. `Writer` is `opus` or
  `neon`; `Root` is `yes`/`no`; `Groups` is `single`/`by-area`. Invalid values keep defaults.
- **Adapter**: run the adapter's launch checks; a failure stops launch. On `claude-desktop` they hold
  this session to `root`, `bypassPermissions` and effort ≥ medium.
- **Desktop rule** (`claude-desktop`): cap each child top-down to its starter's model tier (opus →
  sonnet → haiku) and effort (root → leads/tester/monitor; `design-lead` → `design-branch`; `impl-lead` →
  `worker`). When a cap drops the preset, name the relaunch that avoids it.
- **Placement**: remote roles need `Remote workspaces` with the runtime's entry (`herdr=`/`desktop=`,
  `repo-settings.md`); otherwise, and in `dry-run`, they run local.
- **Engines**: missing-CLI keys name their fallback (`models.md` § Engines). `Writer: neon` whose
  `writer-neon` falls back becomes `opus` so `unit.sh` picks matching reviewers.

## The file

`RUN/setup.md`, written at kickoff step 1 (`state.md` § Files); fixed once leads start.

```markdown
# Setup
preset: <preset> · source: <asked | saved | custom>

## Skill settings

- **Runtime**: `<claude-desktop | herdr | t3-code>`
- **Writer**: `<opus | neon>`
- **Placement**: `<in the Placement setting's format>`
- **Remote workspaces**: `<the repo's value, when Placement lets a role run remote>`
- **Root**: `<no | yes>` *(on `t3-code`)*
- **Groups**: `<single | by-area>` *(on `t3-code`)*

## Models

| Key | Model | Effort |
| --- | --- | --- |
| `<every models.md key>` | `<model>` | <effort> |

## Notes
```

Scripts find it through `$AGENT_TEAM_SETUP` or the worktree's link (`protocol.md` § Start check); a
broken one stops them (exit 64).

## Solo

`solo` starts no sessions. It asks only when its arguments end with `setup`, and then only the preset
and the writer (`setup-questions.md` § Questions 1 and 4); `custom` takes inline `key=model:effort`
pairs for the keys solo runs. Otherwise it takes the defaults. It validates the result (§ Validate's
**Values** and **Engines**), prints `Setup: <preset> · writer <writer> (<asked | saved>)`, and at step 2 writes the setup to `<worktree>/.agent-team/setup.md`,
replacing any earlier one, and links it as `protocol.md` § Start check does; a script on a sibling
checkout gets `AGENT_TEAM_SETUP=<that file>`. Solo leaves the profile as it is.
