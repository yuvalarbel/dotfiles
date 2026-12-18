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
4. **The skill**: `runtime.md` § Selection, the `models.md` table, preset `standard`, writer `opus`,
   the `Placement` setting's default.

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
| `standard` | As they are |
| `economy` | Every effort one step lower (`max`→`xhigh`→`high`→`medium`→`low`) |
| `max quality` | Every effort one step higher (`low`→`medium`→`high`→`xhigh`) |
| last profile | The profile's preset, then its overrides for keys the repo's `Models` leaves unset |

A shift skips an effort the repo's `Models` pins (`key=model:effort`), a `—`, and every `subagent` row
(the `Agent` tool takes no effort). The `root` row is this session's own model and effort.

## Validate

Each change below is one line under `RUN/setup.md` § Notes.

- **Values**: each key is a `models.md` key, listed once; `root` is this session and takes no edit. On
  `claude-desktop`/`herdr`, a `session` key takes a `claude-*` model and effort (`low`, `medium`, `high`,
  `xhigh`, `max`); on `t3-code`, it may take any provider/model/effort `orchestrator_capabilities` offers
  (e.g. `gemini-*` + `thought_level`, `gpt-*` + `reasoningEffort`, `claude-*` + `effort`). A `subagent`
  key takes `opus`, `sonnet` or `haiku` (no effort); a `model.sh` key takes `gpt-*` or `claude-*` with
  effort (missing/`—` → `high`), or `gemini-*` with `—`. `Writer` is `opus` or `neon`. Invalid values
  keep defaults.
- **Adapter**: run the runtime adapter's launch checks; a failure stops the launch like any launch
  check. On `claude-desktop` they hold this session to the `root` model, `bypassPermissions` and an
  effort floor.
- **Desktop rule** (`claude-desktop`): top-down, cap each child to its starter's final row: root →
  `design-lead`, `impl-lead`, `tester`, `monitor`; `design-lead` → `design-branch`; `impl-lead` →
  `worker`. A child's model is its starter's or a cheaper tier (opus, then sonnet, then haiku), and its
  effort is its starter's or lower. When a cap drops what the preset asked, name the relaunch of this
  session that avoids it.
- **Placement**, after every answer is in: a remote role needs a `Remote workspaces` setting with the
  chosen runtime's entry (`herdr=` or `desktop=`, `repo-settings.md`). Otherwise, and in `dry-run`, the
  role runs local.
- **Engines**: a key whose CLI is missing names its fallback (`models.md` § Engines). `Writer: neon`
  whose `writer-neon` row falls back becomes `opus`, the model that would write anyway, so `unit.sh`
  picks the reviewers of the writer that runs.

## The file

`RUN/setup.md`, written by the root at kickoff step 1 (`state.md` § Files). It is fixed once the leads
start: a running session keeps its model.

```markdown
# Setup
preset: <preset> · source: <asked | saved | custom>

## Skill settings

- **Runtime**: `<claude-desktop | herdr | t3-code>`
- **Writer**: `<opus | neon>`
- **Placement**: `<in the Placement setting's format>`
- **Remote workspaces**: `<the repo's value, when Placement lets a role run remote>`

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
