# Run board

The **board** is the run's status in one place: a row per worker and a section per step, rendered by
`scripts/render.mjs` from the roles' files, the scripts' events and GitHub, at no model-token cost.
Loaded by the implementation lead; the design lead reads only § Publishing. Anyone answering "where
do things stand" reads `RUN/board.md`.

`S=<repo>/.agents/skills/agent-team/scripts`. Each script's header has its exact usage.

## What it reads

`plan.md`, `state.md`, `dispatch.md`, each step's `worker.md`, `evidence.md` and `verdict.md`, the
events, the checkpoints, `progress.md`, `decisions.md`, `STOP`, `conformance/*.md`, and GitHub (one
GraphQL call per trusted host). A missing or malformed source shows `–`; the board never fails on one.
Its parsed formats are pinned beside their writers (`state.md` § Files).

## Events

Only scripts write events: `unit.sh`, `merge.sh` and `ci.sh` append one line to
`RUN/events/<step id>.jsonl` through `event.mjs` when their worktree is **linked** to the run. A
worker links its worktree once: on its first turn, or a held worker once released
(`roles/worker.md` § First turn):

```bash
bash $S/link.sh <worktree> <RUN> <step id>
```

An unlinked worktree (solo, or before the link) writes no events, and a script's output and exit code
never depend on them.

## Two outputs

- **`RUN/board.md`**, for the team: everything, including next actions, event text and deviation
  lines, redacted and inert as Markdown.
- **`RUN/.board/<hash>.html`**, the **candidate** for the Status page: structured fields only (ids,
  state words, short SHAs, counts, GitHub states, rule ids, ages, PR links), never free text, so
  nothing an agent wrote in prose reaches teammates. `<hash>` digests what the page shows, without
  ages: it changes only when the page would.

The watcher refreshes both every 5 minutes (`watch.mjs --board-minutes`), and once more on `STOP` so
the board shows the pause. Every write happens under `RUN/.board/lock`. Started with `--publish` (an
adapter with an artifact tool), it also wakes an idle implementation lead with `EVENT publish-due
<hash>`, per candidate, retried while it stays due, when the last render's line says `due yes` and
`publisher impl-lead`.

## Publishing

The Status page is the candidate, republished to the same page so its URL never changes. One role
publishes at a time, named by the line's `publisher`: the design lead from kickoff (while it reads
`none` or `design-lead`), then the implementation lead. The design lead hands over itself, after its
last upload: `node $S/render.mjs <RUN> --publisher impl-lead`, before it sends the approval `status`
(in `plan-only`, once the root's `status` names the implementation lead that `go build` started). Only
the role giving up the page writes the label, so no upload straddles a handoff.

1. Run `node $S/render.mjs <RUN>` (or `--status`, the watcher's last render, where your role file
   says). Its one line names the candidate, `unpublished yes|no|held`, `last-publish`, the page's slug
   and version from the last receipt, the `publisher`, and `due yes` when the candidate is unpublished
   and the last publish was 30 minutes ago or more (or never).
2. Publish only when the line says `unpublished yes`, its `publisher` is your role (or `none`, for the
   design lead), and your role file's trigger holds. `held` means GitHub was unavailable for this render
   and a page already exists: keep the page until a render says `yes`. Upload the candidate file
   yourself as the page's `index.html` with the artifact tool's publish-from-files call (its bytes
   never pass through your context), with the slug and `base_version` from the line (none yet: create
   the page, titled `Status · <run>`).
3. Record the receipt for the hash you uploaded, from the line you published from:
   `node $S/render.mjs <RUN> --published <hash> <slug> <version> <url> --as <design-lead | impl-lead>`.
   Exit 3 means the page is no longer yours: publish nothing more.

**Done when** `RUN/.board/page.json` holds the receipt for the hash you uploaded. A later render may
already say `unpublished yes` again; that belongs to the next round.

- **Version conflict** (someone else changed the page): publish nothing, and write one `soon` asks line
  naming the page: "type `republish status` to replace it with the board". On that word, publish on
  the page's live version (`get_artifact`).
- **A run that already has a Status page** from before the board: upload to that page's slug, with
  `get_artifact` for its version, so the URL and sharing stay.
- **No artifact tool** (herdr): run step 1, then link `RUN/board.md` to the user instead of steps 2–3.
