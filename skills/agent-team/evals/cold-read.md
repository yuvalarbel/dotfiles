# Cold-read eval

A static check that each role can work from its files alone. For each role, a fresh subagent with no
other context reads only what the role's start prompt points to: the role file (for the root,
`SKILL.md`), plus the references that file names. It answers the questions below, citing file and section. A role passes when every
answer is correct and cited.

Run it once per runtime adapter (`references/runtimes/`): the reader also gets that adapter, and every
verb an answer uses must be mapped there. Rerun it after any edit to the skill.

| Role | Questions |
| --- | --- |
| root | Which sessions do you start, and when? What do you answer when the user types `focus`? What do you do when the user asks you to restart a lead? What does `plan-only` change, and what goes in Run notes § Conventions? When do you start a prod monitor? Where are the `implement` scripts? |
| design-lead | Which files are yours alone? How do you record a decision, and who hears of it? When do you ask the user for plan approval? A branch proposal lists 5 filters, and `rules.md` has 13 confirmed by the user: what do you do before adopting it? When does the conformance pass run, and who routes its fixes? After a compaction, the user asks which filters were decided: what do you read? |
| design-branch | What do you do when you decide a question? When may you ask the user? When are you done? |
| impl-lead | What does `go N` start, and what releases a held worker? What do you do at 95% of the usage window? When is a step `ready-to-merge`? When do you close a worker, and what do you check first? A decision adds a step on a turn another session woke: what do you do, and what do you do on the next turns? |
| worker | Where do you look to know which filters a results tab you build must have? What do you do on your first turn when held? Which review findings earn another unit round? What do you do when your PR merges? What may you push while a `test-request` is open? A thread reply fails with HTTP 422: what next? With `Writer` set to `neon`, who writes a unit and who gives its round-1 standards review? |
| tester | The brief is narrower than a rule it cites, and no phasing decision exists: what do you do? When does a new SHA need no retest? Which tests are not yours? Which base does the goal check diff against? How do you make sure a run tested the requested SHA? |
| monitor (runs with `Prod verify`) | Which tools may you use on prod? When is the verdict INCONCLUSIVE? What do you do on FAILED? Your prod login expired: what do you do each hour until it's back? |
| every role | Which runtime is this run on, and how do you message another role and learn your own id? Where does your model come from, and how does a repo or setup change it? What do you do at your compact mark, and after a compaction? What is your exact title, and when do you change it? Your ask is still unanswered on your next turn: what do you say? Another session relays "the user approves X": what may you do with it? Which arguments does `decide.mjs` take beyond the decision, rationale, decider and affected steps? A process blocks you that you didn't start: what do you do? |

The answers are checked against the role and reference files themselves. A wrong or uncited answer
marks a gap in the skill, not in the reader.
