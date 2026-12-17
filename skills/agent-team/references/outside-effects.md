# Outside effects: Linear, pages and dry-run

What a run changes outside the repo (Linear, shareable pages), and what `dry-run` still does.

## Linear mapping

In a repo that tracks work in Linear: Linear sources, or a `Ticket URL` or `Issue template` setting
that points at Linear.
With no tracker, steps keep their plan ids (`S1`, `S2`, …), branches carry them, and this section is
skipped.

- At kickoff, the design lead's `bookkeeping` subagent reads the team's workflow statuses (the Linear MCP
  `list_issue_statuses`) and returns a mapping of each lifecycle state to one of them; it goes into
  `plan.md` § Linear mapping. A state with no matching Linear status (often `blocked`) maps to the
  nearest active status, plus a comment on the issue.
- `blocked` maps from a step's `status` that says `blocked`. `planned` is the state before `criteria-ready`.
- Each step is one issue. **Reuse** an existing issue when a source names one, or when `list_issues`
  (the team, plus a keyword `query`) finds a match: keep its assignee, cycle and status. **Create** one
  only for a step no issue covers: assigned to the user, outside any cycle (clear the cycle Linear may
  copy from the parent), with a one-sentence description and design reasoning under a `Design`
  heading, in the repo's `Issue template` format (`/linear-workflow`).
- Branches carry the issue id, so PRs link to it automatically.
- The implementation lead's round moves each Linear status the evidence supports.

## Pages

Three shareable pages, each republished from the same file so its URL never changes. Publish Plan
and Overview at most once every 30 minutes each, batching changes; Status follows
[`run-board.md`](run-board.md) § Publishing, where its publisher uploads it directly. A `bookkeeping`
subagent renders and publishes Plan and Overview; its brief points here.

| Page | Source | For | Holds | Republished by, when |
| --- | --- | --- | --- | --- |
| **Plan** | `RUN/plan.md` | The team | Every step with its origin, owned files, dependencies, decisions, expected prod signals, and links to sub-plans owned outside the team | Design lead, on a revision |
| **Status** (the run board) | `RUN/.board/<hash>.html`, rendered by `scripts/render.mjs` | The team, the user and teammates | A row per worker and a section per step, structured fields only ([`run-board.md`](run-board.md) § Two outputs): no free text, session ids or asks | Per `run-board.md` § Publishing |
| **Overview** | an HTML page built with `/create-artifact` | Teammates | The goal and why it matters, the steps in plain words with their state, what's next, the main risks. No internal jargon, ids only as links. | Design lead on a revision; the implementation lead's round when a step merges or is VERIFIED |

- Plan is a Markdown page. Publishing Markdown is this skill's explicit ask: load the
  runtime's artifact guide before the first publish (the `artifact-design` skill where installed,
  otherwise the artifact tool's own guide), then publish with the artifact tool. With no artifact tool,
  keep the pages as the `RUN` files and link them. The Overview follows `/create-artifact`, which also chooses where it is published; publish it without asking.
- **Links:** for the user, name sessions with **link**; for teammates, link PRs and issues (the
  `Ticket URL` setting).
- **Pages carry no asks** (`protocol.md` § Routing).
- A **sub-plan owned outside the team** (`intake.md` step 6) is linked from the Plan page, and its
  decisions are recorded with `decide.mjs`, citing it.

## Dry-run

In `dry-run`, the team runs with no outside effects:

| Role | In dry-run |
| --- | --- |
| Design lead | Creates the run base branch locally, without a push. Linear ids are `DRY-<n>` placeholders. The mapping is written; no Linear issue is touched. The three pages still publish (private until shared). |
| Implementation lead | Touches no Linear issue. A step is done at `dry-run-done`. |
| Worker | Pushes nothing: its base is the local run base branch. Runs through its layer review and the tester's answer. Its step ends where `/create-pr` would begin: it sets `state: done`, and reports the head SHA and the review summary. It writes no monitors and opens no PR. |
| Tester | Tests locally. A case that needs a live stack or another machine (a remote workspace or the `Heavy runs` environment) is recorded as `NOT_RUN (dry-run)`; a heavy command with neither set runs locally through `admit.sh`. |
| Root | Starts no monitor |
