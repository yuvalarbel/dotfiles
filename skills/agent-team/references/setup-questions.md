# Setup questions

Loaded by the root when [`setup.md`](setup.md) § Ask or reuse says to ask (or when an unattended root
writes an absent profile, § Profile), and by `solo` on its `setup` flag. **Done when** the round is
answered or dismissed: continue at `setup.md` § Validate, and once it passes, write the profile
(§ Profile; solo skips it).

## Questions

One round of the runtime's question tool (Claude Code: `AskUserQuestion`), at most four questions. Each
lists its default (`setup.md` § Defaults) first, labelled `(current)`. Where a repo setting pins the
default, each other option is labelled `(this run only)`: the profile keeps none of them (§ Profile). Ask only a
question with two or more possible answers; a question left out takes its default.

1. **Preset**: the last profile (when there is one), `standard`, `economy`, `max quality`
   (`setup.md` § Presets). `custom` is the free-text answer (without a profile, the fourth option).
2. **Runtime**, only when two runtimes are available now (`runtime.md` § Selection, steps 2–3).
3. **Where workers and the tester run**, only when the repo's `Remote workspaces` has the runtime's
   entry (`herdr=` or `desktop=`): the current `Placement`, all local, workers remote, workers and
   tester remote. When question 2 is asked and only one runtime has an entry, ask this one in a second
   round, after the runtime answer. An answer sets only the `worker`
   and `tester` entries; the rest of `Placement` stays.
4. **Writer**, only when `agy --version` succeeds: `opus` or `neon` (the `Writer` setting).

A dismissed round or question, a runtime with no question tool, or a root started by another session
with no human watching takes the defaults. That counts as the answer: § Profile saves it (for an
unattended root, when absent), so the next run reuses it instead of asking again.

## Custom

A free-text answer of `key=model:effort` pairs applies them last and continues. Otherwise write the
defaults (`setup.md` § The file) to `${CLAUDE_CONFIG_DIR:-~/.claude}/agent-team/draft-<run slug>.md`,
tell the user to edit it and reply, and end the turn. Their reply is a user turn, so kickoff can start
sessions on it: read the draft, take `Remote workspaces` from the repo again, validate, and continue
the launch.

## Profile

`${CLAUDE_CONFIG_DIR:-~/.claude}/agent-team/profile.md`, shared by every repo. Every round writes it,
answered or dismissed, after `setup.md` § Validate passes, in `setup.md` § The file's format, with
these differences:

- the preset line: for `custom`, the preset the draft started from; for the last profile, its saved one;
- `## Skill settings`: the runtime, writer and placement as chosen, without `setup.md` § Validate's
  fallbacks. A value that came from a repo setting, or overrides one (`(this run only)`), stays out;
  for `Placement`, only the `worker` and `tester` entries the user picked are saved;
- `## Overrides` in place of `## Models`: the saved overrides when the base was the last profile,
  merged with the rows the user changed this run; never repo pins or `setup.md` § Validate caps;
- `## Fingerprint` in place of `## Notes`: which of `codex`, `agy` and `claude` are on `PATH`, and which
  runtimes are available.

A dismissed drift round updates only the fingerprint. Delete the custom draft.
