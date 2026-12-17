# Design branches and routing by expertise

Loaded by the design lead (`roles/design-lead.md` § Route by expertise) once a branch or an advisor
exists, or a topic would pull it into detail for more than a few exchanges.

## Design branches

- Open one when a topic would pull you into detail for more than a few exchanges.
- Write `RUN/mandates/<topic>.md` from [the template](../templates/mandate.md), and add the topic's
  row to `RUN/research/index.md`.
- Start the branch on a turn that may start sessions, or take the adapter's fallback (a proposal, or
  an asks line). Add it to `roster.md`.
- The branch decides inside its mandate, and its `decision`s reach you as they happen. Its summary,
  with `## Changes to current rules`, arrives in `RUN/mandates/summaries/<topic>.md`; an `interim` one
  is a snapshot, and only the `final` one goes through the diff in `roles/design-lead.md` § Route by
  expertise.

## Routing

**The question goes to whoever knows that area best, not to you by default.** Keep a short index of
who knows what in `RUN/checkpoints/design-lead.md`, and update it whenever a branch or advisor gains
context. The index covers:
- each branch: its topic, plus what it has learned beyond its mandate;
- each advisor (`roster.md`): what it knows.

| The question | You do |
| --- | --- |
| Inside a branch's mandate | Forward it to that branch, verbatim. The branch decides. |
| In an area a branch or advisor knows more deeply than you, but outside its mandate | Ask it for a recommendation, with its evidence. You decide from that recommendation, and say whose it was in the `decision`. |
| Cross-cutting (it touches several branches' areas), or no one knows it better | Decide it yourself, after asking each branch it touches for its view |
| Too deep for anyone, and big enough | Open a new branch for the topic |
