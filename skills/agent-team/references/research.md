# Research through subagents

Loaded by the design lead and design branches. Your context holds decisions and the findings they
rest on; subagents read the sources and store what they find under `RUN/research/`, where it
survives a compaction.

## The rule

**Delegate source reading. Ask for findings, never for a decision.** Code, documents, issues,
transcripts and query output are read by `research` subagents, which return what is there with the
decisive excerpt quoted; you weigh it and decide. You read the run's own records directly: your
role's required files, the plan source, `rules.md`, `plan.md`, `decisions.md`, briefs, mandates,
notes and syntheses. Sources listed in `kickoff.md` keep their own procedure ([`intake.md`](intake.md)).

Open source material yourself only for a one-way door, a conflict between findings, or a
load-bearing claim the independent check could not cover (§ Load-bearing claims), and then only
the smallest cited piece: the line range (`Read` with an offset and limit, or
`git show <sha>:<path> | sed -n '<a>,<b>p'`), the issue comment or document section, the query's
result rows.

`bookkeeping` subagents do mechanical lookups (list the callers of X, fetch these issues) and return
lists, not notes. The proposal diff and the conformance pass (`roles/design-lead.md`) keep their own
return formats.

## Topics and ids

- A **topic** is one research question area, with its folder `RUN/research/<topic>/`.
- Its **owner** is the session that opened it: the design lead, or the branch whose mandate it is (a
  branch's research lives in `RUN/research/<mandate topic>/`). Only the owner dispatches into it.
  Every new branch gets a topic no folder uses yet (`<topic>-2`, `-3`, …), and its mandate names any
  earlier folder on the subject as evidence.
- Before each dispatch, the owner reserves the next number in its checkpoint, counting notes and
  checks alike, and gives it to the subagent, so parallel runs and a compaction never reuse one. A
  note's **research id** is `<topic>/<n>`. A pending check's checkpoint line also names the claim,
  the note it checks, and its scratch result, exit-status and worktree paths. After a compaction, resume it in
  this order: its `RUN` outcome exists, done; its exit status exists, consume the result; its job
  still runs, wait; otherwise rerun it.
- `RUN/research/index.md` (design lead only) has one row per topic: topic, owner, question, added
  when the topic opens. Search `decisions.md` for a topic's
  name to find the decisions citing it.

## Briefing a research subagent

A `research` subagent ([`models.md`](models.md)) gets the question, where to look, what you already
know, its note path, its **Model** line, and the note format below; independent questions run in
parallel. It writes the note and returns only the path and a one-line gist. Where the runtime refuses its write to `RUN`, it
returns the note instead, and you write it unchanged; the same holds for a synthesis.

## The note

`RUN/research/<topic>/<n>-<slug>.md`, at most about 1,500 tokens:

~~~markdown
# <topic>/<n>: <question in a line>
- **Inspected:** <repo>@<sha> | <URL or snapshot path, and the locator> | <query, environment, parameters, time window>
- **Model:** <key> → <the model that ran> (the key's `RUN/setup.md` row, or the fallback Run notes name)
- **Confidence:** high | medium | low
- **Unknowns:** what it could not read or confirm

## Findings
1. <finding, one sentence>
   <citation: `<path>:<line>@<sha>`, the URL with its heading or comment id, or the query>
   ```
   <the decisive excerpt, at most 20 lines>
   ```
~~~

Findings state what is there; recommending and ranking options stay with you. A source that can
change under you (a page, an issue) is cited with its retrieval time, or saved to
`RUN/research/<topic>/raw/<n>/` and cited by that path.

## Synthesis

Before a decision rests on a topic with two or more notes, a `research` subagent reads them and
writes `RUN/research/<topic>/synthesis.md`, at most about 2,500 tokens. Batch the checks the
decision needs and refresh it once they land; otherwise refresh it only when a note arrived after
it. It lists:

- **agreements**, each with the ids behind it;
- **conflicts**, with the ids on each side;
- **gaps**: what no note settles, including any claim without a citation;
- each claim a decision may rest on, with its decisive excerpt and citation copied from its note,
  and its check: `verified`, `same-family`, `conflict` or `unverified`, with the check's id, or
  `unchecked`.

You read the synthesis (or the one note of a one-note topic), not every note.

## Load-bearing claims

A claim is **load-bearing** when the decision flips if it is wrong, or it sits behind a one-way door.
Before deciding on one, have it checked independently, on the same evidence and without the first
note's excerpt or reasoning. The brief names the claim and the evidence locator (`<repo>@<sha>`, snapshot path, or
query and window) and asks for the note format, with finding 1 a verdict on the claim (`agrees`,
`disagrees` or `cannot tell`) carrying its own citation and excerpt.

- **In a checkout** at the note's SHA: the main checkout when its `HEAD` is that SHA, else a detached
  scratch worktree (`git -C <repo> worktree add --detach <scratch>/verify-<topic>-<n> <sha>`, removed once its
  result is consumed). Write the brief to a scratch file, then run in the background
  `AGENT_TEAM_SETUP=<RUN>/setup.md bash <repo>/.agents/skills/agent-team/scripts/model.sh research-verify read-only <absolute checkout> <absolute brief> <absolute scratch result>; echo $? > <absolute scratch result>.exit`.
  Exit 4: run the brief as `models.md` § Engines says for exit 4.
- **Outside a checkout** (a document, an issue, live data): a second `research` subagent rereads the
  cited source or reruns the query.

Every outcome is written to `RUN/research/<topic>/<n>-verify-<m>.md` (`<m>`: the note it checks): the
result itself, or a header with `unverified` and why (exit 3, another failure, a verdict without its
citation, or an **Inspected** locator that differs from the note's; retrieval times may differ). You
fill its **Model** line.

| Outcome | Then |
| --- | --- |
| The check ran on another family (its **Model** line) and agrees | `verified`: decide |
| It agrees, but ran on the same family (a fallback, or a source outside a checkout) | `same-family`: open the cited piece yourself, then decide |
| It disagrees | `conflict`: open the cited pieces yourself |
| It could not run, or `cannot tell` | `unverified`: open the cited piece yourself; behind a one-way door, take the claim to the user (`protocol.md` § Gates) |

The decision's rationale names each load-bearing claim's outcome.

## Citing research

A decision names the research ids it rests on in `decide.mjs`'s `<rationale>`
(`… research: auth/2, auth/4`). Your packet carries those ids, never their content
([`context.md`](context.md) § At the compact mark).
