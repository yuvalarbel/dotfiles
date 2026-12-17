## Evidence

Tested commit: <full 40-character head SHA>

| Check | Command | Result | Link |
| --- | --- | --- | --- |
| <criterion, suite or proof claim> | `<command>` | <pass, with the count or decisive line; or accepted risk: why, ending with the file recording the user's acceptance> | <CI run or artifact URL, or `local`> |

<`/prove-it`'s per-claim lines, or `/pr-description`'s Before / After, when they apply>

<!-- One section, one `Tested commit:` line, at least one row, every row with all four cells filled, and every Result
starting `pass` or `accepted risk:` ending with its record: `pr-gate.sh` blocks otherwise. A record (here and in an
equivalence) is a file: `RUN/<path>` (a team run's, e.g. `RUN/steps/<id>/review.md`), `.agent-team/<path>` (solo), or
a file in the repo at the head; `pr-gate.sh` blocks one that does not exist. A failing check is fixed, or its row waits for
the user's acceptance, recorded in the file its Result ends with. A case not run or a claim not proven goes under `## Unproven`, after this section, until it passes or the user waives it (then an `accepted risk:` row).
After a push that cannot affect these checks, keep the rows and make the line
`Tested commit: <tested full SHA>, equivalent at <head full SHA>: <reason, ending with the file (….md) where the equivalence is recorded>`. -->
