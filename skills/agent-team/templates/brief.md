# <issue id>: <step title>

RUN=<absolute run dir>. Run notes: `RUN/kickoff.md` § Run notes.

- **Plan revision:** <n>
- **Mode:** live | dry-run
- **Dispatch gate:**
  - Priority: <the user's words confirming this step is a current priority, with date>
  - Criteria: `RUN/steps/<id>/criteria.md` pending (design lead fills `revision <n>, none provisional` on `criteria-ready`; `stale: <reason>` while revising)
  - One-way-door schemas: <D-id of the user's review, or none>
- **Objective:** <one or two sentences: the intended behaviour, and why it matters to the run goal>
- **Out of scope:** <what this step must not change>
- **Acceptance:** `RUN/steps/<id>/criteria.md`
- **Rules:** <`RUN/rules.md` sections and rule ids that bind this step>, at `rules.md` revision <n>. History: <D-ids, optional>
- **Phasing:** <each cited rule this step covers only in part, with the D-id that says when the rest lands, or none>
- **Owned files:** <paths or globs this step may edit>
- **Origin:** merged | in-flight | new
- **Intake (adopted steps):** <exact `RUN/intake/` file paths>
- **Implementation deps:** <step ids, or none>
- **Merge deps:** <step ids that must be merged and VERIFIED before this step's PRs merge (`RUN/plan.md`), or none>
- **Run base:** `RUN/plan.md`'s **Base** line. Step base: `RUN/dispatch.md`, row `<id>`.
- **Test command:** <one command that runs this step's tests; through the repo's `Heavy runs` setting when too heavy for a laptop>
- **Units (if known):** <ordered units, and any check to run before a unit>
- **Complexity:** standard | complex (complex adds a `complex-review` reviewer, `references/implement.md` § Layer review)
- **Kind:** change | experiment (stop-and-report: phases, envelope, stop conditions)
- **Expected output:** <PR(s): layers if known; monitor PR if the change is big>
- **Expected prod signals:** <signals, baseline, threshold, observation window>
- **Interfaces:** <interfaces handed to or from other steps, or none>

## Context

<what a worker needs that the rules don't say: code pointers, gotchas, prior findings. Point to
spec files by path.>
