# Disputes: settling a finding you rebut

Read when a unit's `summary.md` first line ends `DECIDE <k>` ([`implement.md`](implement.md) § Unit
loop), or before replying to a PR thread you decline ([`pr-delivery.md`](pr-delivery.md) § Babysit).
`$S` is as in `implement.md`.

When the reviewer still holds an id the writer `REBUTTED`, `scripts/dispute.sh` gives the writer's
side (`dispute-writer`) one answer and the reviewer one more, then a blind `arbiter` rules on what
both still hold. When the `arbiter` key resolves to a side's family (as when `agy` is missing), it
still runs blind and fresh, and each outcome says `same-family`. A unit's `disputes.md` keeps every
round's exchanges, read only for the layer review's records. One table settles a unit finding and a
declined PR finding:

| Outcome | Unit finding (in `check`) | PR thread |
| --- | --- | --- |
| `STANDS` | The id closes | Reply with your evidence and the ruling, then resolve |
| `OVERTURNED` | Stays BLOCKING | A fix unit; resolve once it is pushed |
| `DECIDE` (it turns on what a rule, the spec, the acceptance or a test's intent requires) | Leaves the loop as your decision, below | Your decision, below, recorded under the PR and thread; the thread a Defer until it is made |
| `UNSETTLED` (no usable ruling), or no `outcome.md` | Stays BLOCKING | Stays open with no closing reply: a `DECIDE` for its decision owner (worker: a `decision-request` to the design lead; solo: the user, terminal state 3), with `log.md`'s exchanges as the evidence |

Exit 64 means `items.md` broke the format (`dispute.sh`'s header): fix it and rerun; `check` logs it
in `progress.md` and keeps the ids BLOCKING.

## Unit decisions

Handle a first line ending `DECIDE <k>` before its `STATUS`. Record each `DECIDE` line not yet
recorded as pending under its unit and id in your file of record (worker: `review.md` § Local
decisions; solo: `progress.md`), and point your checkpoint's next action at it. Decide it before any
unit that builds on that code and before the layer review, as any decision of yours (`protocol.md` §
Decide locally, escalate rarely and § Gates, escalating only where those say). A decision for the finding becomes a
fix unit, or goes to `## Unresolved` when the finding came from a fix unit.

## Declined PR findings

Before replying to a thread you decline in whole or part, put the declined part to a second model,
once any fix for the rest is pushed, the tree is clean and `HEAD` is the PR's head SHA. In
`.agent-team/pr-<n>/<k>/` write `diff.patch` (`git -C <worktree> diff <base>...HEAD`) and `items.md`:
lines naming that patch, the head SHA, and the acceptance and rules the PR answers to (by path), then
per finding `## T<j>` (`j` counts the batch's threads; keep a `T<j>` → thread URL list beside it;
continuation lines join their field), `ISSUE: <the finding, restated>` and `POSITION: no fix —
<evidence>` (or `partly — <what changed>; <evidence for the rest>`). One `## T<j>` per thread, even
when its comments raise the point twice. Run `bash $S/dispute.sh <worktree> <that dir> layer-review
2> <that dir>/stderr` in the background, leaving the checkout untouched until it ends. After checking
the PR's head SHA and the thread are unchanged, act on each `outcome.md` line by the table's PR
column. Exit 64: fix `items.md` and rerun. Any other end without `outcome.md`: every `T<j>` of the
batch takes the `UNSETTLED` row, with `items.md` and `stderr` as the evidence.
