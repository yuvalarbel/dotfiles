# Consolidating the rules

The design lead's procedure for a run without `RUN/rules.md`, or with suspected drift. Consolidate
the files; search transcripts only for the gaps.

**Hold.** Until the user rules on a flagged item, mark each brief whose rules are under review
`under review`. No worker starts or extends that step (`roles/impl-lead.md` § Dispatch).

## Steps

1. **Revision 1.** Open a design branch (reading files only) whose mandate is to turn
   `decisions.md` and every side log (open-question files, branch proposals, mandates, briefs) into
   `rules.md` revision 1 from [the template](../templates/rules.md). It flags:
   - **conflicts:** two live rules that disagree;
   - **silent narrowings:** a later decision or a brief that drops part of an earlier confirmed rule
     without naming it;
   - **unclear rules:** text two readers could test differently.

   It drops noise: agent proposals never confirmed, and superseded rules.
2. **The user rules** on each flagged item; every narrowing of a user-confirmed rule is its own ask.
   Record each ruling (`protocol.md` § Recording a decision).
3. **Conformance pass** over the whole of `rules.md` (`roles/design-lead.md` § Conformance pass).
4. **Gaps.** Only for a topic the files leave silent (for example, the exact wording of a jump between
   two tabs), search the session transcripts, with `transcript-extract` subagents doing the extraction. Each
   recovered item cites a turn the user typed, with the transcript path and timestamp, or a link to the
   message; an item without one is dropped.
