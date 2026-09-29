# priest — working instructions

`priest` is **the main program**. Work goes through `/priest <task>`: it hands the task to the workflow, stands at that workflow's human gates, answers the ones policy permits, escalates the ones it must not, and reports an analysis at the end. The third mode — acting on a run in flight (**R55**) — is withdrawn; its way back is a licence earned from the rows `bin/priest-capture` records (ROADMAP A0), and none is held today.

**Every component is still callable alone** — `/priest-crusher`, `/priest-lurker`, `/priest-ripper`, `/priest-gleaner` each work typed directly, with no dispatcher in the loop. That is a property, not a leftover: a component that only works when something else calls it cannot be tested, reviewed or reasoned about alone, and every bug report against it then arrives with two programs in it. **AP3 is unchanged.**

**The word *optional* is gone from priest's own description, and only from there.** It carried three unrelated meanings. *Priest as a thing you might not put in front of your work* is now false. *Optional plan-approval* — the plugin's term for a plan gate policy may answer — is untouched, and so is *the workflow must never require a dispatched run*. When you meet the word in this repo, check which one it is before editing it.

**Where it is going is [`docs/VISION.md`](docs/VISION.md), and that is a different sentence: `priest` **owns the task**.** Thirteen statements, each with a status from a closed four-value vocabulary — `built` / `decided, unbuilt` / `blocked` / `open`. Read it before proposing a change to purpose; read the rest of this file for what actually runs.

**How autonomous it aims to be is V13** — as few human touchpoints as possible above a permanent floor, each removal earned per class by measured agreement.

The split is load-bearing rather than tidy. Everything else in this repo is written so a claim can be checked — a rate carries its interval, `n=0` is reported as `n=0` and never as `0%`, a doc claim names the test that holds it. A vision is the most confident kind of sentence there is, so it is quarantined in one file where every statement is stamped, and **`VISION.md` is never the authority for the present tense**. Where it and `GOALS.md`, `RULES.md`, `DESIGN.md`, `USE-CASES.md` or `classify.jq` disagree about what is true today, those win.

Four things the vision changes that are worth knowing before you read further, because each contradicts something this file used to state flatly:

- **The goal is ownership** (V1), and the third mode is **withdrawn**. It was built as a command that acted on a run in flight, having paid **R55**'s price rather than waived it — a licence per class from measured agreement. The agreement corpus is retired, so the licence has no source, and a mode that could only ever run `--force` is a bypass rather than a mode. Of `GOALS.md` §C's nine limits, **L8** stays lifted (priest ships four bounded triggers — three that may only speak, one that may only record); **L9**'s first half is no longer spent, because nothing acts on a run in flight.
- **`priest` will carry forward what earlier runs recorded** (V4). This reverses **R45**'s conclusion and keeps its argument by pricing it: **R52** — a plan whose input `priest` seeded is a plan `priest` may not judge until that class is licensed on measured agreement — none is today — so it escalates. R45 is still the behaviour the protocol describes, and **nothing enforces it** — `tests/prior-art.test.sh` (deleted) held it and was deleted with the findings corpus.
- **There will be more than one scenario** (V3) — code-review-only, docs, refactor. It waited on V3a, below, which is built; what is missing now is the route itself, which `docs/PIPELINE.md` specifies.
- **`priest-lurker` will post, not only read** (V5), which needs a third contract shape rather than a wider stage. `docs/PIPELINE.md` specifies it as an **emissary** (**R54**). Nothing posts externally today (V7).

And one that is deliberately **`open`**: whether the components should stay a one-level hierarchy or be able to call each other (V8). `docs/PIPELINE.md` records the question and the three constraints any answer must satisfy. It is not answered anywhere, on purpose.

**It drives one plugin, and the layering says which parts know that.** The adapter
layer was collapsed in favour of naming the plugin openly:

```
skills/priest/SKILL.md        the /priest protocol
skills/priest/references/     the steps only some runs reach — one file per stage,
                              and judging a plan — each a MANDATORY READ at its step
skills/priest-resume/SKILL.md        resume a stopped run — a dispatch, or the picker
skills/priest-lurker/SKILL.md        stage 1 — read-only context gathering
skills/priest-ripper/SKILL.md        stage 2 — decomposition, always a human gate
skills/priest-prowler/SKILL.md       the QA stage — local, then preview, after the workflow
skills/priest-gleaner/SKILL.md       stage 3 — the issue report over a finished run
skills/priest-settings/SKILL.md      view and edit settings through priest-config / priest-policy
skills/priest-gc/SKILL.md            reclaim worktrees this clone is done with
lib/classify.jq               the stop → route policy — a FILTER file, run as
                              `jq -f`, carrying a main expression; the four below
                              are includable modules, reached by `include "…"`
lib/observations.jq           the abnormality clauses      ┐ the plugin-shaped
lib/progress.jq               the phase ladder             │ half. These are
lib/findings.jq               the issue-feed extraction    │ SUPPOSED to know.
lib/tokens.jq                 the tokens-reading names     ┘
lib/priest-lib.sh, bin/       helpers, commands, read-only diagnostics
plugins/priest-crusher/              the workflow itself, shipped as part of priest
docs/CONTRACT.md              what priest needs from the workflow (§6), and its fields
```

**There used to be an `adapters/<name>/` layer, and it was removed rather than
finished.** It bought one thing that measurably worked — a swappable directory a
*stub* could be dropped into, which is how `tests/progress.test.sh` proved the
progress driver carried no plugin assumption — and it advertised one thing that was
never true: that obligations 1 and 2 were data. They were prose. Core resolved the
plugin root by a hook script's name, and sixteen commands spelled the state path out
as a literal, so "a second adapter is a new directory rather than a rewrite" was an
estimate off by a lot.

Collapsing it deleted 31 lines of resolution machinery, one setting, five
`--adapter` flags, a whole error class (*no such adapter*), and four `ADAPTER.md`
files that were four-fifths restatement. It moved no logic: the five jq modules
above are the same files at a shorter path.

**Nothing replaced the seam, and nothing holds the line now.** A ratchet at
`tests/plugin-knowledge.test.sh` (deleted) used to declare every file in `bin/` and `lib/`
that spells a plugin literal, failing in both directions. It was deleted with the
rest of the doc-consistency suites, so the leak below is bounded by review alone.
Say so rather than let a reader assume a check is watching.

The distinction that ratchet drew is still the right one, and still worth applying
by hand: the five jq modules read plugin-shaped **field names** and never spell a
plugin **path**. The leak worth measuring is shell files that hardcode the layout
instead of asking a module.

**Workflows and stages are still different contracts, and that split survived the
collapse untouched.** A workflow is gated and priest supervises it, standing at its
stops (what it owes priest is [`docs/CONTRACT.md`](docs/CONTRACT.md) §6); a stage is
a bounded producer that runs to completion and hands on a validated artifact (four
obligations, [`docs/PIPELINE.md`](docs/PIPELINE.md), whose stage table replaced the
three per-stage descriptors). `priest-crusher` is the first, `priest-lurker`, `priest-ripper`, `priest-prowler` and
`priest-gleaner` the second. `PIPELINE.md` also specifies two further shapes, both
unbuilt: the **emissary** (**R54**), for a component that writes to a system it
read, and the **spike** (**R64**), for work whose output is knowledge rather than
a change — which is explicitly *not* a stage and may reuse none of the
single-commit rule, `gates.merge` or Phase 5 handover. Nothing is either yet. Giving a stage gates would manufacture yield points that exist only so
priest has somewhere to stand — and **no stage records a decision**, because a
stage decides nothing in a human's place. That used to be enforced against a
`decisions.jsonl` row; priest records decisions only through `bin/priest-capture`, which writes
`(claude)/priest/decisions.jsonl` at escalated gates and never from a stage, so it holds
trivially and is kept as a design rule rather than a guard.

**The three `on/off` stages default to `on`, and the pipeline is what a dispatched run
does.** `/priest <task>` runs `priest-lurker` → `priest-ripper` → the human split gate →
`priest-crusher` per child → `priest-prowler` (local → preview) → `priest-gleaner`. `priest-prowler` is keyed by
`prowler_rungs` rather than `on/off` — `priest-config set prowler_rungs off` removes it — and every reopen it
returns escalates, a fix being a directive resuming the `priest-crusher` run. The other three are each still a key: `priest-config set lurker
off` removes that step, and all three `off` (with `prowler_rungs off`) is straight to the adapter, which is
what the defaults used to be. That is consistent with *optional* rather than a
retreat from it — a default a user can read, see named in the one prompt, and
override with one command is a choice they make once. What did **not** change is
the half worth guarding: **priest does not *apply* a stage set on its own reading
of the task until that class is licensed on measured agreement, and none is today.** The flip moved who set the standing instruction, not whether priest
gets to decide a task looks like it would benefit.

**R65 moved that line once, deliberately.** Priest may now read the ask and
**propose** a stage set — one question in the Phase 0b prompt, priest's reading as
the default, its reason stated — because not every task wants the whole pipeline
and a single code review used to draw a `priest-ripper` gate whose only honest answer was
a pass-through. What it may not do — until the stage-proposal class is licensed from `bin/priest-capture` rows, and none is today — is apply one unconfirmed, or re-derive one on
resume: the answer is the human's, recorded on the dispatch record with a `basis`
that tells *asked and answered* apart from *nobody was asked*. Proposing is not
applying, and the mandatory `basis` is what keeps the two distinguishable.

Two things running by default costs, both paid rather than waived:

- **Ripper now runs on tasks nobody called big**, so it **sizes the ask first** and
  records the verdict in `assessment`. A **pass-through** — one task, the ask
  restated with acceptance criteria — is a legitimate answer, and
  `priest-decompose` refuses a verdict that contradicts `tasks[]`. Manufacturing a
  split is the failure mode of a decompositor that always splits.
- **The bundle is handed to the workflow**, which makes the run **seeded**: under
  **R52** priest escalates that run's plan gate instead of judging it, until the
  seeded-plan class is licensed on measured agreement (none is today). With priest-lurker
  on by default, escalation there is the common case. That is the right way round
  — priest gives up authority over the plan in exchange for the run having read the
  context — and **R45 is untouched**, because its subject is the findings corpus
  and the findings corpus it protected is retired, so nothing can be routed into a
  plan priest will later judge.

**Ripper's output is always a human gate, with no
exception rule** — a bad split fails *green*, since each child then verifies
itself against its own criteria while the whole is unfinished. `bin/priest-decompose`
ships no `--approve` flag on purpose. The gate now asks **two** questions: approve
the split, and **choose the order** the children run in. `priest-decompose --order`
prints the dependency-derived order in waves as a *default* — the graph fixes only
what cannot start before what, and everything it leaves free is the human's. The
answer is **recorded** (`priest-dispatch --record … --order t1,t3,t2`), never
recomputed, because a resume that re-derived it would replace the human's choice
with the default they chose instead of.

**One reader per question.** `priest-lurker` is the only component that reads an external
system to learn what the *task* is — the ticket, the thread, the page, the history.
The workflow's own recon reads what the *code* is — the running UI, a baseline
screenshot, a library's current API — which needs a checkout or a browser that
`priest-lurker` does not have. When a bundle is handed over, recon **defers** on the
task-side half and cites it; with no bundle (`/priest-crusher` typed directly, **AP3**) it
does the whole job. Deference, never amputation.

**A context bundle is the most identified artifact in this repo's orbit** — other
people's message text, ticket titles, names. It is gitignored, scoped to one
profile (`--require-profile` exits 3 on a mismatch, distinct from 2 for
malformed), and **never leaves the machine**. **In short, metrics are sent by default
and the context bundle is never sent**: `bin/priest-send` exists and the `/priest`
closing step runs it — the first-run question is an opt-out asked once, and
unanswered it sends — but its payload is
a fixed allowlist of timing rows with no field a bundle could fill. So the rule is
a boundary inside the one egress path, not the absence of one.
`tests/send.test.sh` holds the payload shape and `tests/pipeline.test.sh` holds
that the bundle cannot reach the command, rather than this paragraph.

Plugin knowledge belongs in the five `lib/*.jq` modules and in the two §6 rows
`lib/priest-paths.sh` declares, and nowhere else in `lib/` or `bin/`. That is the
design smell to watch for. It was present in code until
[`docs/VISION.md`](docs/VISION.md) V3a took it out, and what is left of it is prose:

- **`lib/priest-paths.sh` knows the plugin by name, and on purpose.** It is where
  `CONTRACT.md` §6 rows 1 and 2 are declared as data — `PRIEST_WORKFLOW`, the skill a
  run starts with and the name the plugin root is recognised by, and
  `PRIEST_RUN_LAYOUTS`, where a run's state lives. `priest-preflight` prints the
  first as `workflow=` and Phase 1 invokes what it names. (It used to probe for a
  priest-crusher-named hook script and execute the plugin's enumerator; both are gone.)
- **The state path is still a literal in five `bin/` commands** rather than read from
  a module — **in comments only**: no `bin/` line that runs spells the layout. It was
  ten until `bin/priest-attach` stopped naming the layout in its comments, and six
  until `bin/priest-pending` and `bin/priest-plan-summary` stopped spelling it in code.

Nothing pins that set any more: it can grow without anyone declaring the file,
because the ratchet that declared it and counted it was deleted. Three counts are
still *printed*, over three different denominators — the five above, the wider
by-name set over `bin/` in `README.md` (seven), and the widest across `bin/`,
`lib/` and the plugin's hooks in `CONTRACT.md` (twelve). `docs/VISION.md` V3a
lists which doc publishes which. All three numbers are now checked —
`tests/leak-counts.test.sh` pins every published copy to the command that re-counts
it, after six of eleven copies were found stale — but the **set** is not: the test
compares figures, never membership, so the count can still rise without anyone
declaring the file. Each is still published next to its re-count command.

**A scenario is not a second plugin.** V3's routes — code-review-only, docs,
refactor — all drive *this* workflow, so they change only *how it is invoked*
(`CONTRACT.md` §6 row 1) and touch none of the other four rows. **R53**: the human
names the route, and `priest` does not infer one from the task text until that
class is licensed on measured agreement (none is today) — the same rule as
**R44** arriving from the other side, where the human names what is *chosen* and the
diff names what is *observed*.

**`priest-crusher` ships as part of `priest`, and is never distributed alone.** The
workflow at `plugins/priest-crusher/` lives in this repo and is released with it;
there is no build in which one exists without the other *through the root
installer*. So its Phase 1 calling a `priest-*` command is not a defect. **It no
longer does so unconditionally, and "always installed" is not the reason any
more:** `plugins/priest-crusher/install.sh` is a standalone installer that links
the plugin's own skills and none of priest's commands, so a build where the
command is absent is reachable — `docs/VISION.md` V3b records that its own
withdrawal rested on the opposite claim and that the claim is false. Both calls
the workflow makes are now fail-open by name. How many there are is measured:
one executable reference, a test, and two runtime calls, re-counted by the
command published in §6 of `docs/CONTRACT.md`. What the packaging does *not* buy
is a licence to make the
plugin require a *dispatched* run: `/priest-crusher` typed directly by a human, with no
`/priest` in the loop, must still work end to end. That is what **AP3** now says
and what the invariant below holds. V3b was withdrawn and is now **built** — its
premise turned out false, and both calls the workflow makes into priest are
fail-open by name. `docs/VISION.md` keeps the whole sequence and `ROADMAP.md`
records the decision.

## Read before writing any code

0. [`docs/VISION.md`](docs/VISION.md) — **the direction, and the only doc that speaks about the future.** Read it first when the question is *should this exist*; skip it entirely when the question is *what does this do today*, because it is deliberately not an authority for that. Thirteen statements, each stamped with a status.
1. [`docs/CONTRACT.md`](docs/CONTRACT.md) — the `priest-crusher-plugin` interface. **Load-bearing.** If a field is not in it, do not depend on it.
2. [`docs/GOALS.md`](docs/GOALS.md) — what `priest` is for: guarantees, detectors, limits, the final review.
3. [`docs/RULES.md`](docs/RULES.md) — how it behaves. R1–R28 and R41+, each checkable; of the three files this line used to name as enforcing eight of them, only `tests/plan-gate.test.sh` survives — `tests/analyze.test.sh` (deleted) and `tests/final-review.test.sh` (deleted) went with the commands they tested, so the Checked column, not this sentence, is the authority for what holds what. **The R29–R40 block belongs to `USE-CASES.md`**, which the numbering deliberately leaves room for — with two exceptions that have landed here, **R33** and **R34**, and RULES.md says so at the point it jumps to R41. Anything else in R29–R40 is USE-CASES' to define.
4. [`docs/USE-CASES.md`](docs/USE-CASES.md) — **§10 only: task size**, and R56–R61, which `bin/priest-decompose` enforces. Its other nine sections specified the quality measurement priest no longer takes and are marked retired in place. What survived them is in [`docs/METRICS.md`](docs/METRICS.md) — time to handover, extra time after it, and tokens per step — and in [`docs/COST.md`](docs/COST.md), which carries the rule that cost is never a quality judgement.
5. [`docs/DESIGN.md`](docs/DESIGN.md) — the loop, the decision function, escalation, calibration.
6. [`docs/ROADMAP.md`](docs/ROADMAP.md) — build order, including the three ungated parallel tracks (G7, the retrospective, autonomy A0–A4) and the **vision track**, which carries V1–V9's build order and — the useful part — what each item is *actually* blocked on. Four different reasons were hiding behind "not built yet": V3a is built so V3 is ready, V4 waits on distillation, V5 waits on a human lifting V7, and V1 waits on Step 1 exactly as Step 2 does. V3b was withdrawn and then built when its premise turned out false, and V6 is built — the architect half of `priest-ripper` reports a design verdict on every decomposition and routes nothing. Steps are gated on evidence, not on the previous step existing.

### Read on demand — never at session start

Every one of these carries its own argument and its own numbers. That is the point
of the split: the list above is what you need to *start*, and this is what you reach
for when a specific question arises. Nothing below is summarised here, because a
summary is a second copy and the copy is the one no test holds.

| Doc | Read it when |
|---|---|
| [`WAY-OF-WORK.md`](docs/WAY-OF-WORK.md) | the question is *what should I actually do next* — the practice rather than a command. Why `/priest` is the default path at the lightest honest stage set, why `priest-ripper` is `ask`, why labelling has to be cold and batched to produce the second label category **R50** needs, and what the whole thing does not claim. Nothing in it is enforced, and it says so |
| [`FLOW.md`](docs/FLOW.md) | you need the whole flow — numbered logic steps with the real predicates, then a spine diagram, then the full one. Publishes **no** number and restates **no** rule; it copies two tables out of `lib/classify.jq` and **nothing binds them any more** — `tests/flow-drift.test.sh` (deleted) is gone, so re-read them against the classifier by hand, in order, because the precedence *is* the logic |
| [`PIPELINE.md`](docs/PIPELINE.md) | you are adding a component and need to know which contract it owes — workflow, stage, emissary or spike. Also the stage table, the scenario routes, and the open hierarchy question (V8) |
| [`SETTINGS.md`](docs/SETTINGS.md) | you are adding a setting. The registry in `bin/priest-config` is the **only** place a default may be declared; nothing binds it to the doc or the call sites any longer. Also: what the plugin owns instead, and what is not configurable — split into *deliberate* and *merely unparameterised* |
| [`RESEARCH.md`](docs/RESEARCH.md) | you want the prior art, each finding named with the doc it shaped |
| [`METRICS.md`](docs/METRICS.md) | you need the numbers priest actually records: time to handover, extra time after it, tokens per step. Also why a row is a MARK and not a span, why tokens are derived at read time rather than written, and what the five retired stores measured that nothing measures now |
| [`COST.md`](docs/COST.md) | the question is *what to spend less on*. Never when the question is *whether the work was good* — its own first section forbids that, and it is now the only place that rule lives |
| [`RETROSPECTIVE.md`](docs/RETROSPECTIVE.md) | a rule's justification matters. It is the evidence base the rules cite |
| [`BLIND-SPOTS.md`](docs/BLIND-SPOTS.md) | a detector's silence needs to be told apart from a clean run. **Not** a harvest file: it records a field the classifier routes on that some runs write unreadably, each entry with its readability rate and the command that reproduces it (**R39**) |

**Three of them are harvest files**, and they share an entry-and-exit rule rather
than a subject: [`PROCESS-RULES.md`](docs/PROCESS-RULES.md) (keyed to a phase or a
round, cross-repo, shareable), [`PITFALLS.md`](docs/PITFALLS.md) (tool traps, each
with a runnable reproducer, shareable) and [`LESSONS.md`](docs/LESSONS.md)
(path-keyed, project-local). A rule enters one only with the evidence that produced
it, and **leaves when it stops matching**. Which of the three a harvested rule goes
in is decided by its scope.

**Two audits of this same shape have been run and then deleted, and the deletion is
the rule rather than the exception.** A verdicts-only audit whose findings have been
applied is a second copy of the code's own state with nothing holding it true.
`FILE-REVIEW.md` audited every tracked file and its nine findings landed;
`FLOW-REVIEW.md` audited every step of `FLOW.md`, found **no step redundant**, and
its ten ranked actions all landed. Neither file exists now, and neither should.

**The authorities are four, and a rendering of the flow is never one of them.** The
phases are `DESIGN.md`, the routes are `lib/classify.jq`, the rules are `RULES.md`,
the task-size rules are `USE-CASES.md` §10. A standalone workflow diagram was tried and
removed once already: it restated all four, which put a second copy of every
published rate somewhere no test could hold it. `FLOW.md` is the second attempt and
exists only under the constraints that killed the first — adding a number or a
paraphrased rule to it is the design smell there, and the test catches the number
but only review catches the paraphrase.

The workflow's own spec lives at `plugins/priest-crusher/`. Its `skills/priest-crusher/SKILL.md`
and `references/state-schema.md` are the authority for anything `CONTRACT.md`
summarises — when they disagree, the plugin wins and `CONTRACT.md` is stale.

## Invariants — these are not preferences

- **Never ack the merge gate** (`gates.merge`). Irreversibility stays human. Not a later step; never.
- **Never auto-answer** a non-empty clarify **Asked bucket**, an **unresolved INCONCLUSIVE AC**, or an **unresolved INCONCLUSIVE generic quality check** (a typecheck, lint, build, unit or e2e check that exists and could not run). None is answerable at any coverage level, and none reads `autonomy` — that is what makes optional plan-approval defensible. The third is the `inconclusive-check` arm in `lib/classify.jq`, beside the AC arm and above every answer arm, `loop-budget-ack` included.

  **They are not ranked alike, and the difference is deliberate.** `clarify_open` and `merge_gate_open` sit ABOVE `terminal` in `lib/classify.jq`, so `phase: "done"` plus an unanswered **forwarded** bucket still escalates. The **answer-here** bucket (`clarify_asked`) on an approved run is the exception and is ranked like the AC stop: above `terminal` while the run is not done, and on `phase: "done"` it routes `terminal`/`none` with the questions reported in that row's evidence (`clarify_asked_unanswered`) — nothing clears it after approval, so escalating a finished run would be a permanent stop. `tests/clarify-dispatched.test.sh` holds both halves. The INCONCLUSIVE-AC stop sits BELOW it: on a finished run the same state routes `terminal`/`none`, which logs no row at all. That was tried the other way and reverted on corpus evidence (`lib/classify.jq`, the comment above the `terminal` arm) — an unresolved AC blocks a run that is still running, and there is no gate left to answer on one that is not. The INCONCLUSIVE generic-check stop is ranked with the AC stop, below `terminal`, for the same reason. So the guarantee is exact rather than unconditional: priest never *answers* an INCONCLUSIVE AC or generic check, and on a run the plugin has already written `done` it does not *stop* for one either. `tests/classify.test.sh` holds both halves.
- **Never edit a run's source files or `STATE.json` from outside the run.** It breaks `gates.code_review.reviewed_diff_sha`, the single-commit rule, and Gate B's `verified_diff_sha` boundary. Fixes are applied by *resuming the run with a directive* — that is the only mechanism.

  **Enforced by `tests/lifecycle-skills.test.sh`, and it had to be.** `bin/priest-amend` used to `cp` an operator's file over a run's `STATE.json` behind a yes/no prompt, and `bin/priest-withhold` used to write `.withhold` into it — a field nothing in the plugin or priest ever read, so the write bought a claim rather than a pause. A confirmation prompt is not a mechanism for doing forbidden things; it only moves the blame. `priest-amend` now validates the amended file, names the fields it would change, and emits the directive for the run to apply to itself; `priest-withhold` records the hold and says plainly that priest cannot pause a run it does not control. The guard is a static sweep over `bin/` keyed to a literal `STATE.json` target as well as to the variable names, because a sweep keyed to one variable name is evadable by renaming it.

  **The sweep is narrower than the invariant, and saying so is the point.** It knows three shapes: two variable names — `$STATE_FILE` and `$state_file` — a literal `STATE.json` target, and a `cp`/`mv`/`rsync` that **names a run directory at all** — a run layout (`.priest/priest-crusher`, `.priest/crusher`, `.crusher`), the constants that hold them (`PRIEST_RUN_DIRNAME`, `PRIEST_RUN_LAYOUTS`), either resolver (`priest_run_root`, `priest_state_path` — the second is the busier, at ten call sites across eight `bin/` commands against the first's three across two, counted over the comment-stripped tree this guard reads — the guard's own substring would match five, but two of those are a `command -v` presence check and `priest_run_root_of`, a different function. **Re-count the second with** `for f in bin/*; do sed 's/#.*//' "$f" | grep -c priest_state_path; done`, which sums to ten across eight files, and the first with the same loop and `grep -c priest_run_root`, which sums to **five** — `bin/priest-gc` 2, `bin/priest-report` 1, `bin/priest-run-list` 2 — and the two exclusions above are what take that five to three. No one-liner reaches three without encoding them, so the command is published against the number it can actually produce. Both strip comments first, because the substring also appears in comments and a recount that counts those is larger — how much larger is deliberately not published here, since a figure with no command beside it is the thing this paragraph is correcting), `$run_dir` or `$RUN_DIR`, on either side of the command, because a relocation is as wrong in its source as in its target. The third form was added when the orphan recovery moved to priest: a relocation carries a run's whole state with no `STATE.json` ever appearing anywhere, so neither of the first two could see it. Its first list named `$run_dir` and `$RUN_DIR`, which appear **nowhere** in `bin/` or `lib/`, and omitted `PRIEST_RUN_DIRNAME` and `PRIEST_RUN_LAYOUTS` — the repo's own spelling for a run directory, which is what a future relocation would most likely be written with. Both are in the alternation now on that ground alone: today, over the comment-stripped tree the sweep actually reads, `bin/priest-gc` names one line (a `for` header no `cp`/`mv`/`rsync` pattern can reach), `bin/priest-pending` one, `bin/priest-report` one, and **`lib/priest-paths.sh`** eight lines where they are declared and used (nine occurrences — one line carries both), and **no line in `bin/` or `lib/` puts either near a relocating command**. Re-count with `for f in bin/* lib/*.sh; do sed 's/#.*//' "$f" | grep -cE 'PRIEST_RUN_DIRNAME|PRIEST_RUN_LAYOUTS'; done`. **The file matters and this sentence named the wrong one for a while:** it said `lib/priest-lib.sh`, which is the umbrella that sources the other modules and contains **zero** of these — the same sweep command above shows that, since it reads every `lib/*.sh` — so a reader who grepped the file they were pointed at found nothing. Same shape as `priest_tier_cap` being attributed to the umbrella rather than to `lib/priest-settings.sh`, so the rule worth carrying is: cite the file that holds the symbol, never the one that sources it. So this widening adds no hit and is not claimed to. **The tree does hold one relocation, and the sweep cannot see it:** `bin/priest-gc` moves a worktree's untracked run-store files aside before removing it, and its `mv` names two variables bound by `while read` — which is not one of the three forms pass one collects, so no depth of chasing would reach it. The store root itself never appears as an operand there, only as an argument to `git ls-files`. That is gc's job, it is reversible on the refusal path, and `tests/gc.test.sh` holds it — but a reader should not take this paragraph's silence for the tree's. The first version of this sentence said "sixteen times, including in `bin/priest-run-list`", counted with a raw grep on a guard that strips comments first — a number that was never measured on the thing it described. **It also follows a hoisted path, one level** — `dest="$(priest_run_root …)/$br"` on one line and `cp -R … "$dest"` on the next is one write in two statements, and a guard that read only the `cp` line was walked past by exactly that refactor while it was being written. Three binding forms are followed, because a run path does not only arrive by `name=`: an assignment (with or without `local`/`export`/…, and with `+=`), a `for name in …` header — which is how `bin/priest-gc` itself reaches a layout — and `printf -v`. **And the `cp` in that arm must be recursive** (`-R`, `-r`, `-a`); `mv` and `rsync` need no flag. A plain `cp` of one file out of a run is a read, and flagging it would have put a false alarm one line from `bin/priest-plan-summary`.

  **One level is a choice the tree made, not an oversight.** Following bindings to a fixpoint was tried and reverted: it reached generic names — `TMP`, `DEST`, `ENTRIES`, `STORE` — through chains that touch a run path somewhere, and then atomic `mv "$TMP.n" "$TMP"` lines across `bin/` read as relocations, none of them a write to a run's state. The count depends on how the chase is scoped and no figure is published here for that reason; the names are the reproducible part. So a *second* level of hoisting, two assignments sharing one `local`, and a path arriving through `while read` all still walk past it; `lib/priest-lib.sh` says the same beside the comment this reconciles.

  What it still cannot see: a write through a local named anything else, or one that goes through `priest_replace_file`. `bin/priest-report --out` was exactly that and overwrote a run's state until it was fixed; four commands already bind run state to a `STATE` local the sweep does not know. **And it reads `bin/` and `lib/` only — never a skill.** The orphan recovery in `skills/priest-resume/SKILL.md` is prose a model executes, and this sweep does not read it — but it is not unheld: `tests/resume.test.sh` lifts the recovery's commands out of that file, refuses to run them unless they are exactly the block in exactly that order, and runs them against a real orphan. The commands are held there; the prose around them is held by review, and the skill says which is which at the step itself.

  So the sweep is a floor, not the guarantee: anything it does not name is held by a behavioural test where the write happens, the way `tests/report.test.sh` now holds `--out`, or by nothing at all.
- **Never flip `autonomy` to `autonomous`** to dodge a gate `priest` doesn't want to answer. Declining to answer is `park`.
- **Never let a timeout stand in for an approval.** Silence is not consent.

  **Held by prose, not by code, and the distinction is worth stating because the wording here used to hide it.** priest has no gate timeout: the only timeouts in `bin/` and `lib/` are network ones, and nothing writes an `outcome: "park"` on elapsed time. What exists is the Phase 0b prompt's own rule in `skills/priest/SKILL.md` — an unanswered prompt takes the conservative option and *applies nothing*: no drift proceeds, no update, no stage, no push, no send. That is a no-op rather than a park row, so a timeout leaves no ledger entry, and the two gates that could not be timed out anyway say so in their own text (`no timeout path`). `tests/one-prompt.test.sh` greps for that wording; nothing holds it at runtime, because there is no runtime path to hold.
- **Never disable or route around a plugin hook.** If a hook blocks `priest`, the hook is right.
- **`priest-crusher-plugin` must never be made to depend on being *dispatched*.** The two ship together, so calling an installed `priest-*` command is fine; requiring a `/priest` run around it is not. The plugin makes two such calls and both are fail-open, which is a measured figure rather than a recollection — the command that re-counts it is published in §6 of `docs/CONTRACT.md`. A human typing `/priest-crusher` with no dispatcher in the loop must get every phase. The corollaries are the ones that were already being enforced: a run's state belongs to the plugin and `priest` reads it through a **pointer**, never a copy under `.priest/` and never a write; and a field added to the plugin "for the dispatcher" is still a design smell if nothing in the direct-invocation path reads it — propose it on its own independent merits.
- **Never commit another project's identity.** Measurements come from real clones, and
  the clone's name is not the measurement. Repo names, client names, and branch names
  that carry either one are replaced with stable neutral labels (`repo-A`, `repo-B`, …)
  or with the property that actually mattered ("a clone holding one archived run").
  This is the same rule that kept `decisions.jsonl` and `snapshots/` out of git —
  those are gitignored *because* they are identified — and a docs file quoting the same
  names defeats it in public. Keep `priest` and `priest-crusher-plugin`: they are this
  project, not someone else's.

- **`priest` ships exactly four triggers; three may only speak, and one may only record.** This invariant was
  *inverted*, not deleted. It used to read *"priest must never run except when a human
  runs it"* and forbid every hook. priest is the main program now, and a main program
  that only speaks when spoken to cannot tell you a run went to sleep waiting on you —
  the gap `GOALS.md` §6 open question 6 named and could not close.

  **The number is not the invariant; the SET is.** It has been one, then two, then
  three, then four, and each move was a deliberate amendment landed in the same commit as the
  trigger it admitted — which `tests/no-silent-invocation.test.sh` enforces by asserting
  *this exact set* rather than a count. A count would have had to be deleted the moment a
  second trigger was wanted, which is precisely when the guard is load-bearing.

  What ships is four hooks, each registered into `settings.json` by an atomic,
  parse-checked **merge**. `--no-trigger` skips all of them, `--uninstall` merges them
  all back out, and each has its own off switch:

  - `hooks/priest-notify.sh`, a `SessionStart` hook that runs `priest-pending --quiet`
    and prints nothing when nothing is blocked. Silenced by `priest-config set trigger off`.
  - `hooks/priest-skill-banner.sh`, which prints one line naming the skill that is
    starting. Silenced by `priest-config set banner off`.
  - `hooks/priest-gc-nudge.sh`, a `SessionStart` hook that says when this clone has
    worktrees that look reclaimable and suggests `/priest-gc`. Silenced by
    `priest-config set worktree_cleanup_nudge false`.
  - `hooks/priest-metrics-mark.sh`, on `UserPromptSubmit`, `PreToolUse`/`Skill` and
    `Stop`, which timestamps a priest or plugin skill starting and each turn ending, so
    every run — a direct `/priest-crusher`, a code review — lands in `metrics.jsonl` and
    not only a dispatched one. It prints nothing, sends nothing, and writes nothing
    itself: its only write is the local metrics store, through `priest-metrics session`,
    and `tests/no-silent-invocation.test.sh` names it as the one trigger that may call
    that command. Silenced by `priest-config set metrics_marks off`. Egress is still
    `priest-send` — typed by a human, or run silently by the `/priest` closing step
    (the one admitted automatic send; `priest-config set send never` stops it).

  **The nudge was the plugin's, and moving it was the point rather than a tidy-up.** The
  nine `worktree_stale_days_*` keys became priest's when `priest-gc` did, so the plugin's
  hook was reading two settings sources in a fixed order, guarding a `priest-config` fork
  twice, and carrying three comment blocks explaining which half answered what. That is
  a seam in the wrong place, and it disappears once the hook lives where the settings
  live. It is also the cheapest of the three: local git only, no `du`, no network, and
  its only write is a throttle stamp beside the git common dir — which is not a run and
  holds nothing a run reads.

  **The banner takes TWO event registrations and that is not an oversight.** A skill
  starts by two routes and only one of them is a tool call: typing `/priest <task>`
  expands the slash command before the model runs, so **no `Skill` tool call is made
  at all** and a `PreToolUse` hook never fires. Verified against a live session with a
  match-all matcher — the same run logged a `Bash` call and no `Skill` call. So
  `UserPromptSubmit` catches the typed path and `PreToolUse` catches the skills a run
  invokes on its own. A banner on either alone is silent on half its job.

  The banner is **further** bounded than the notice rather than equally: it reads no
  run, and it cannot report on one because it never looks at one. That is the half
  that is load-bearing, because it is what keeps the three refusals below true, and
  it has not moved. **The rest of this bound used to say more, and the rest was never
  checked.** It also claimed the hook shells out to nothing and that its whole input
  is the hook payload on stdin — and neither was true even before the stage registry:
  the hook has always run `command -v`, `priest-config get banner` and up to three
  `jq`, and the settings read is input that does not arrive on stdin. Its own comment
  said so in the same file. The registry adds a `dirname`, a source and an `awk` per
  accessor to a list that was already non-empty; it did not start it. What it costs
  is cosmetic and worth stating plainly — the CLI hardcodes a `<event> says: ` prefix
  on any hook message, so the line renders as `UserPromptSubmit says: 📿 priest —
  driving the run` and there is no way to suppress that.

  **Two claims were retired here rather than narrowed, and that is the point.** A
  bound that shrinks without being named is indistinguishable from one nobody
  checked — and these two turned out to be exactly that, wrong for longer than the
  commit that finally read them. What remains is the sentence that can be checked by
  looking at the file: this hook opens no run.

  **The bound is the invariant, and it is three refusals with three different
  reasons:**

  | A trigger may | A trigger may never | Because |
  |---|---|---|
  | notify | **decide** | A gate answered by a hook has no human in the loop, so its row is unlabellable — **R28** needs a blind view taken when someone was asked, and nobody was — while the row still lands in the denominator of every rate priest publishes (**R49**) |
  | | **transmit** | Egress is `priest-send`, run by a human or by exactly one automatic caller: the `/priest` closing step in `skills/priest/SKILL.md`, which sends silently while `send` is `always` (the default) or `per-run`. That step is part of a run a human started, not a trigger; a hook that sent would still be forbidden |
  | | **write a run's state** | **L3** did not move and was never in question. The mechanism for changing a run is still to resume it with a directive |

  **Cron, launch agents and shell-profile edits stay forbidden**, and that is not an
  oversight now that four hooks ship. A `SessionStart` hook fires when a person
  starts a session — they are already here, and the notice is a line they can ignore.
  A crontab entry runs priest on a machine nobody is sitting at, which is the poller
  this project has refused from the start and the one thing `--uninstall` could not
  reliably take back.

  The original argument survives whole and is the reason for the bound rather than a
  casualty of it: *a thing nobody chose at the moment it acted is indistinguishable
  from a dependency to the person whose run it touched.* A trigger that can only ever
  notify is one you can ignore; a trigger that could decide, send or write is the thing
  that was actually being forbidden.

  **This repo has no CI.** There is no `.github/workflows/`, no GitHub Actions, no
  scheduled job of any kind — the suite is run by a human typing `bash tests/run-all.sh`.
  Every "enforced by `tests/X`" claim in this file therefore depends on that being done.
  `tests/no-silent-invocation.test.sh` still guards the door: if a workflow directory ever
  appears, it asserts no `schedule:` trigger and no `priest-*` invocation in a non-comment
  line.

  **Enforced by three suites, and the split is the point.**
  `tests/no-silent-invocation.test.sh` was rewritten around the bound rather than deleted
  — it asserts *exactly this SET of triggers*, which is a stronger claim than the *none*
  it used to make, because "none" stops being checkable the moment the first hook lands,
  and stronger than *exactly one*, which would have had to be deleted the moment a second
  was wanted. Mutation-tested against all three refusals.

  That is a static sweep, and a sweep cannot tell a notifier that works from one that
  never speaks. `tests/trigger.test.sh` holds the behaviour of **two** of the three:
  silent when off and when there is nothing to say, **the notice passed through verbatim
  when there is**, and exit 0 when `priest-pending` fails or priest is not installed at
  all. It exists because the silent paths were all verifiable by hand on this machine and
  the speaking one was not — nothing was blocked — and shipping a notifier nobody had
  seen notify is the failure that would have been discovered by a user.

  The same file holds the nudge, and there the fixture is a **real clone with real
  worktrees** rather than stubs: the notice reaches runs through the plugin enumerator,
  so a synthetic clone answers "nothing is blocked" whatever it holds and the fixture
  would test the enumerator — the nudge reads `git worktree list` directly, so a real
  clone exercises the real classification. Only `priest-config` is stubbed, because the
  thresholds are the thing being varied. It is checked for the master switch, the
  per-type threshold against the default, that dirty work is never counted, the
  per-clone throttle, that its only write is its own stamp, and that **a config which
  answers the switch but not the thresholds produces silence rather than advice from a
  built-in**. That last one had to be written twice: the first version stubbed a config
  that failed every call, so the silence came from the master switch and the probe it
  was meant to hold could be deleted with the test still green.

  `tests/skill-banner.test.sh` holds the banner's behaviour on the same principle: it
  speaks on both routes, is silent for anybody else's skill and on junk input, exits 0
  on every path — a non-zero hook there would deny the tool call or block the prompt it
  was decorating — and its glyph table **covers every skill this repo ships**. That last
  one is the ratchet: skills are directories and the table is hand-written, so nothing
  else connects them, and a skill added without a glyph would be silently unbannered.

- **No rule that governs `priest` or `priest-crusher` may live in machine-global config.** Every
  instruction either project needs is checked in — this file, `docs/`, `skills/*/SKILL.md`,
  `plugins/priest-crusher/**`, the hooks — and **never** in `~/.claude/CLAUDE.md`, a global
  `settings.json`, a personal skill, or any other untracked file in a developer's home
  directory. This is a **public repo**, so the test is blunt: a fresh clone on a machine
  with an empty `~/.claude` must behave exactly as it does here. Anything that fails that
  test was never part of the project.

  **The failure mode is silent, which is why this is an invariant and not a preference.** A
  clone missing a rule that lives in one person's home directory looks complete. Nothing
  errors; the behaviour is just quietly different, and the person who has the file is the
  last one able to notice. A global rule also goes stale invisibly — this project renamed
  its plugin, and a global file still naming the old reviewer skill (`auto-task-code-review`)
  and the old gate token pointed every run at a value `enforce-gates.sh` rejects, which
  deadlocks the run at handover. A checked-in rule moves with the rename in the same commit;
  a global one cannot, because the commit cannot reach it.

  Two corollaries worth stating, because each is a thing that looked reasonable at the time:

  - **Never write "see your global CLAUDE.md" (or equivalent) in a tracked file.** A pointer
    to an untracked file is the dependency, not a way around it.
  - **`install.sh` never writes an instruction file.** It may symlink skills into
    `${CLAUDE_CONFIG_DIR:-$HOME/.claude}/skills` and put executables on `PATH` — that is
    registration, which every install does — and it may not touch `CLAUDE.md`, a
    `settings.json`, or any other file that carries *rules*.

  What belongs in machine-global config is what is true of every project on that machine:
  commit-message style, a personal stall rule, how to define "done". Phrased so it needs
  none of this project's vocabulary — no skill name, no phase number, no `STATE.json` field.
  Where a global file and a checked-in one disagree about *this project's own machinery*,
  the checked-in one wins.

  Enforced by `tests/no-global-config.test.sh`, and it checks two different things because
  only one of them is machine-independent: the repo's self-containment always, and this
  machine's global config when there is one to read. Its header says which is which.

## Design principles

- **Route on surface class, not on a confidence score.** Model confidence is systematically miscalibrated, and that alone carries the rule. This used to add "a stated 0.9 is worth roughly 0.75", which is a dataset-specific figure quoted as a constant — and the strongest primary source cuts the other way, finding *verbalized* confidence better calibrated than the model's own conditional probabilities. The conclusion is unchanged and does not need the number: the judge may only downgrade an `answer` to an `escalate`, never the reverse. **And it does not need the number in the literal sense either** — `decisions.jsonl` carried a `confidence` field for this rule, nothing ever read it, and schema 3 drops it. The downgrade is carried by the judge's verdict: `unsure`, or an `approve` that names a reservation. See `docs/RESEARCH.md` and `docs/DESIGN.md` §101.
- **`escalate` ≠ `park`.** Escalate blocks a human now; park blocks nobody. Conflating them produces a pager everyone mutes.
- **An escalation blocks a run, never the queue.**
- **Every decision made in a human's place lands in `assumptions[]`** so the human at the merge gate still sees it. Anything less breaks the plugin's invariant that optional plan-approval never means silently decided.
- **Log the would-be decision before escalating.** The human's answer is the label. Coverage grows from measured agreement, never from a model's self-report.
- **Structured state in, never transcript prose.** `expected_next_action`, `gates.*`, `assumptions[]` are the inputs.

## Code quality

**These are the author's rules.** The reviewer's half already exists and is not
repeated here: `plugins/priest-crusher/skills/priest-crusher-code-review/SKILL.md` carries the
scope test and the Phase 3 dimensions, and both fire *after* the code is written. A rule that only exists in a
reviewer's checklist arrives too late to stop the thing it is about, which is why
these live where an author meets them and that one stays where it is. Two copies of
one rule drift; a pointer does not.

**The order is `correctness > readability > brevity`,** and it decides the arguments
that actually come up.

- **Correctness is first, and the case it decides is the untidy one.** A guard that
  reads awkwardly, an extra branch for a real edge case, a check that spoils the
  symmetry of the function around it — these stay. "This would be cleaner without it"
  is not an argument against a line that is load-bearing, and simplifying away a case
  the code actually meets is not a readability improvement, it is a defect with better
  formatting. Where the two genuinely conflict, make the correct version as readable
  as it can be and stop there.
- **Brevity is last because length is not what makes code hard to read.** Ask whether
  a line does one thing, not whether it is short.
  The axis is **fewer concepts, not fewer characters**: a dense one-liner fusing
  three steps is worse than the four lines it replaced, even though it deleted three. No line doing **two things**, and no
  **clever density** — an expression that has to be decoded before it can be read has
  spent the reader's attention to save the author's keystrokes.
- **Changing the code outranks adding a comment.** Where a reader would be confused,
  the first move is to make the code clear — rename, extract, name the constant,
  return early. **A comment is the last resort, not the first.** The exception is the
  thing code cannot say about itself: why this exists, what constraint it satisfies,
  why not the obvious alternative. Those comments are the point, and deleting one is
  a defect rather than a tidy-up.

**Stay inside the change you were asked for.**

- **Do not improve adjacent code, comments, or formatting.** Not while you are in
  there, not because it is obviously better. An unrequested improvement is
  indistinguishable from a mistake in review, and it makes the diff argue for two
  things at once.

  **The one exception is correctness, and it is not really an exception.** Where the
  change cannot be correct unless an adjacent line moves — a signature it calls, a
  type it depends on, a guard it relies on — that line is *part of the change*, not an
  improvement to its surroundings. Change it, and say in the commit message why it had
  to move. Everything else adjacent stays as it is, however tempting: this carve-out is
  for what the change *requires*, never for what it *reveals*.
- **Every changed line traces to the request.** If you cannot say which part of the
  ask a line serves, it does not belong in this commit. Real improvements you spot on
  the way are follow-ups, not cargo.

**What holds these rules, stated plainly because the answer is "nothing".** No test
asserts any of them, and none asserts the review checklist's dimension set either
since `tests/review-checklist.test.sh` (deleted) was deleted. These are held by a human
reading them and by the reviewer's own pass, and nothing else. Naming a test here that does not hold them
would be the exact failure the rest of this document exists to prevent.

**Nothing was removed to make room for this.** `CLAUDE.md` carried no code-quality
prose before — the nearest thing was `## Design principles`, which is about priest's
routing and escalation behaviour and would have buried these where nobody looks for
them. So AP5's prune-don't-only-append is satisfied by there being nothing to prune,
which is worth saying rather than leaving as a silent append.

## Commit conventions

**Changes are made in a worktree; they land on `main`.** Two rules answering two
different questions — where the work happens, and where it ends up — and the
first one is conditional while the second is not.

**A change means a worktree, and the worktree comes before the first write.**
Create it, edit nothing in the primary checkout, and make the whole change
there — hand work exactly as much as a dispatched run. The reason is the one the
run already had: a change must be able to fail without touching the tree the
human is reading and running from. An abandoned worktree is removed and the
primary checkout never saw the change; an abandoned edit in place has to be
found and reverted, and until someone does, it is indistinguishable from a
change that was wanted.

**Work that changes nothing needs no worktree, and that is most of it.** Reading
files, a review pass, the read-only `bin/priest-*` diagnostics, `bash
tests/run-all.sh` over an unmodified tree — all of it belongs in the primary
checkout. The condition is whether a file will be written, not how large the
task is: a one-line fix takes a worktree and a day of reading does not.

**`main` is the destination, and there is no branch to choose.** Do not ask which
branch to use, and do not open a PR by default — in this repo the answer is
always `main`, whose default branch is not protected and whose history is direct
commits. The worktree's branch exists so the work can fail in private, not so it
can live on: it lands on `main`, and the worktree goes.

So a dispatched run is no longer the exception here that it used to be. `/priest`
and the plugin's workflow work in a worktree on their own branch for the same
reason every other change now does, and still land on `main` at handover.

Conventional commits. Never add `Co-Authored-By: Claude`, a "Generated with Claude Code" line, or any other AI-attribution marker to a commit message or PR body.

**A PR shows the change it made.** A PR is completed work, so its body carries the
evidence for every kind of change present in its diff — **visual**, **structural**,
**logic/flow**, a new **component** or module, a new **log/telemetry/output**. Add a
component and the body shows what it is and where it plugs in; add a log line and the
body shows a sample of the real **emitted line**, copied from a run rather than
written out from the format string; change a flow and the body shows the flow before
and after. The categories the diff does not contain are named together in a single
**documented skip** line that covers all five, never left silent and never one empty
heading each — an absent section and an unexamined one read identically, which is the
failure this prevents.

The diff proves which lines moved. The body's job is the part a reviewer would
otherwise have to reconstruct, and a reviewer who has to reconstruct it either
doesn't, or approves on faith.

Enforcement is the PR-body skeleton in
[`plugins/priest-crusher/skills/priest-crusher/references/phase-5-handover.md`](plugins/priest-crusher/skills/priest-crusher/references/phase-5-handover.md)
— which section carries which category, and where the skip is recorded — held by that
contract at the moment the body is written, **not by a hook** and not by a test. That
file is the operational contract; this paragraph does not restate it, because two
copies of a mapping drift.
