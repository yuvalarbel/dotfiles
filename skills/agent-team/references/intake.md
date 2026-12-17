# Intake: starting from existing work

Loaded by the design lead when `RUN/kickoff.md` § Sources is non-empty: the run picks up work that
other sessions, documents and PRs already hold. Read the sources in their priority groups, highest
first; `## Advisors` names sessions to keep as advisors from the start.

## Sources

The root copies the user's list into `RUN/kickoff.md` § Sources, one line each, with a type and a
pointer:

| Type | Pointer | Read with |
| --- | --- | --- |
| `session` | the runtime's session id or name, or exact title | **message** (a handoff request), or **read** as the fallback |
| `artifact` | claude.ai artifact URL | Artifact tool, `action: "read"` |
| `linear` | issue id, project or view | the Linear MCP |
| `notion` | page URL | the Notion MCP |
| `file` | absolute path (plan, handoff doc) | Read |
| `pr` / `branch` | URL or name | `gh pr view`, `git log` |

A lead never reads an `artifact` source itself: a subagent extracts its text into `RUN/intake/raw/`
and returns the path, since one read can return tens of thousands of tokens of page code.

Copy every source file that sits in a temp folder (a `file` source, or a handoff a session wrote
elsewhere) into `RUN/intake/raw/` first, and read the copy.

## Intake steps (design lead)

1. **Ask every source session for a handoff**, all at once, with the message below. These sessions are
   not team members: they keep their own work, so this is a request, not an assignment. Give an
   `ack-by` of 30 minutes.

   ```
   handoff-request | step - | rev 0 | from design-lead | ack-by <time>
   A new agent-team run is consolidating this work into one plan: <run goal>. Please write a handoff for its design lead to <RUN>/intake/session-<your-slug>.md, following <repo>/.agents/skills/handoff/SKILL.md when it exists (reference artifacts by path or URL instead of copying them; redact secrets), with these sections:
   ## Scope — what part of the work you own or explored
   ## Decisions — each with its reason, and whether the user confirmed it
   ## Done — merged PRs, branches, SHAs, verified or not
   ## In flight — open PRs and branches, their state, and who is driving them now
   ## Open questions and risks
   ## Where your rich context lives — artifacts, docs, issues, and what you know that isn't written anywhere
   Then reply with the path. Keep your own session as it is: the run's design lead may come back to you with questions.
   ```

   A session that doesn't answer by `ack-by` (held, busy or gone): have a `bookkeeping` subagent read its
   transcript with **read**, and write the same file from it, marked `(from transcript)`.
2. **Read every other source** through subagents, one per source or per small group (`research` for plans and
   design documents, `bookkeeping` for issue lists). Each returns the same sections as text, and you write
   `RUN/intake/<type>-<slug>.md`. **Short-circuit:** when § Sources holds only one `file` source, small
   (≤ 200 lines) or already copied verbatim into `kickoff.md`, read it directly and write both its
   intake file and `RUN/intake/summary.md` yourself, skipping the research subagents in steps 2–3.
3. **Consolidate.** A `research` subagent reads every intake file and returns the consolidated text, and you
   write `RUN/intake/summary.md` from it:
   - the work as one list: done, in flight, not started;
   - every decision, with its source;
   - **conflicts:** two sources disagreeing, a decision made in one place and contradicted in another,
     a PR that does more or less than its issue says;
   - gaps: work some source assumes that no source owns.
4. **Settle conflicts with the user.** Resolve what you can from the evidence. Ask the user only about
   real conflicts, each with the options and a recommendation. Then record every decision, old and
   new, with `decide.mjs`, naming the source.
5. **Keep the advisors.** Each source session that answered stays an **advisor**: list it in
   `roster.md` with what it knows. Advisors supply recommendations, reached through the design
   lead; assignments go to team members.

6. **A source still at work** (it keeps researching, or owns a sub-plan it is still updating) stays an
   **external owner** of its area until a handover point, which the user names or the source
   reports:
   - until then: link its sub-plan, cite its decisions, and re-read it when it changes; questions go
     to it as an advisor, and its documents stay its own;
   - at the handover: ask it for a final handoff. The design branch for that area (or the design lead)
     becomes the owner: record the sub-plan's decisions with `decide.mjs`, and fold its steps into
     `plan.md`. From then on, the team's pages supersede the source's documents.

Intake is done when every named source has an intake file, `summary.md` covers each one, and every
conflict has a resolution recorded as a `D-` entry.
Then shape the remaining plan with the user as usual (`roles/design-lead.md`).

## Existing work in the plan

`plan.md` covers the whole effort, not only what is left. Each step gets an **Origin**:

| Origin | State at kickoff | Then |
| --- | --- | --- |
| `merged` | `merged`, or `VERIFIED` when a source shows prod evidence | The monitor verifies the unverified ones once the run starts |
| `in-flight` (an open PR or a branch) | `in-progress` or `pr-open` | The implementation lead adopts it (below) |
| `new` | `planned` | The normal flow |

For each in-flight step, record the existing branch and PR, and who drives it now: a source session,
or nobody.

## Adopting in-flight work (implementation lead)

- **A step nobody drives:** on the user's `go N`, start a worker whose worktree is cut from its branch, and
  a brief that marks it adopted. The worker reads the intake files, finishes what is missing, and
  keeps the PR as usual. If nothing is missing, it goes straight to the tester.
- **A step a source session still drives:** one writer per branch. Ask the user which way it goes:
  - the source session keeps it, and the team tracks it as `external: <session>`;
  - or the team adopts it, and the user tells that session to stop before the worker starts.
