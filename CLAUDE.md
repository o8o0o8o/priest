# priest — working instructions

`priest` is an **optional dispatcher for plugin workflows**, entered by a human typing `/priest <task>`. It hands the task to a plugin's workflow, stands at that workflow's human gates, answers the ones policy permits, escalates the ones it must not, and reports an analysis at the end.

**It is not crusher-specific.** `crusher` is adapter #1. Core knows nothing about any particular plugin:

```
skills/priest/SKILL.md        the /priest protocol — plugin-neutral
skills/lurker/SKILL.md        stage 1 — read-only context gathering
skills/ripper/SKILL.md        stage 2 — decomposition, always a human gate
skills/gleaner/SKILL.md       stage 3 — the issue report over a finished run
adapters/<name>/ADAPTER.md    the five obligations an adapter owes priest
adapters/<name>/classify.jq   that plugin's stop → route policy
plugins/crusher/              the vendored workflow plugin (crusher, deprecated upstream)
lib/, bin/                    plugin-neutral helpers and read-only diagnostics
```

**Adapters and stages are different contracts.** An adapter is a gated workflow
priest supervises (five obligations, `ADAPTER.md`); a stage is a bounded producer
that runs to completion and hands on a validated artifact (four obligations,
[`docs/PIPELINE.md`](docs/PIPELINE.md)). `crusher` is the first, `lurker`,
`ripper` and `gleaner` the second. Giving a stage gates would manufacture yield points that
exist only so priest has somewhere to stand — and **no stage writes a
`decisions.jsonl` row**, because a stage decides nothing in a human's place and
rows that were never decisions inflate every agreement rate priest publishes.

**All three stages are off by default.** `/priest <task>` with nothing requested goes
straight to the adapter. **Ripper's output is always a human gate, with no
exception rule** — a bad split fails *green*, since each child then verifies
itself against its own criteria while the whole is unfinished. `bin/priest-decompose`
ships no `--approve` flag on purpose.

**A context bundle is the most identified artifact in this repo's orbit** — other
people's message text, ticket titles, names. It is gitignored, scoped to one
profile (`--require-profile` exits 3 on a mismatch, distinct from 2 for
malformed), and **never reaches `priest-send`**: the envelope carries the user's
own runs, and no consent covers third-party messages. `tests/pipeline.test.sh`
holds that rather than this paragraph.

Adding plugin-specific knowledge to `skills/`, `lib/`, or `bin/` is the design smell to watch for — it belongs in an adapter.

## Read before writing any code

1. [`docs/CONTRACT.md`](docs/CONTRACT.md) — the `crusher-plugin` interface. **Load-bearing.** If a field is not in it, do not depend on it.
2. [`docs/GOALS.md`](docs/GOALS.md) — what `priest` is for: guarantees, detectors, limits, the final review.
3. [`docs/RULES.md`](docs/RULES.md) — how it behaves. R1–R28 and R41+, each checkable; eight are enforced by `tests/analyze.test.sh`, `tests/final-review.test.sh` and `tests/plan-gate.test.sh`. **The R29–R40 block belongs to `USE-CASES.md`**, which the numbering deliberately leaves room for — with two exceptions that have landed here, **R33** and **R34**, and RULES.md says so at the point it jumps to R41. Anything else in R29–R40 is USE-CASES' to define.
4. [`docs/USE-CASES.md`](docs/USE-CASES.md) — the quality constraint, and **the one doc whose definitions the code cites by section number**. §2.1 what is forbidden as a quality measure (`actuals.tokens_*` among them), §2.2 the four signals that survive and Q1's rework separator, §3 the control group, §5.5 the cohort as `type × domain × tier × risk-band`. `bin/priest-estimator`, `bin/priest-rework` and their tests quote these sections in their own output — change a definition here and you have changed what those commands claim.
5. [`docs/DESIGN.md`](docs/DESIGN.md) — the loop, the decision function, escalation, calibration.
6. [`docs/ROADMAP.md`](docs/ROADMAP.md) — build order, including the three ungated parallel tracks (G7, the retrospective, autonomy A0–A4). Steps are gated on evidence, not on the previous step existing.

Three harvest files sit outside that list and are read on demand, never at
session start: [`docs/PROCESS-RULES.md`](docs/PROCESS-RULES.md) (six rules keyed
to a phase or a round, measured across 6 of 11 clones),
[`docs/PITFALLS.md`](docs/PITFALLS.md) (tool traps, each with a runnable
reproducer, and shareable with anyone) and
[`docs/LESSONS.md`](docs/LESSONS.md) (path-keyed and project-local). A rule
enters one of them only with the evidence that produced it, and leaves when it
stops matching.

[`docs/BLIND-SPOTS.md`](docs/BLIND-SPOTS.md) is read on demand too and keeps that
same entry-and-exit rule, but it is **not** a fourth harvest file: those three
route a harvested *rule* by its scope, and a blind spot is not a rule. It records
a **field the classifier routes on that some runs write in a shape the read cannot
decompose** — each entry carrying its readability rate, its n, and the command
that reproduces it, which is where **R39**'s "published readability rate" lives.
Read it when a detector's silence needs to be told apart from a clean run.

`docs/RETROSPECTIVE.md` is the evidence base the rules cite (§4's 423 parked entries with 0 reads is why R45 and `priest-prior-art` exist). Read it when a rule's justification matters, not before.

[`docs/COST.md`](docs/COST.md) is read on demand too, and is a **reading rather than a rule** — where a run's time and tokens went, and which of that was avoidable. Its own first section forbids using it as a quality signal: `USE-CASES.md` §2.1 disqualifies `actuals.tokens_*` for that, and cost is not value. Read it when the question is *what to spend less on*, never when the question is *whether the work was good*. Its load-bearing finding is that subagent spend (≈911k tokens over 14 spawns on the run that produced it) is larger than the main loop's own figure and appears in no `actuals` field, so counting only `actuals` reads a run as cheaper than it was.

Eight documents are **not** in any list above and are reachable only from here.
They are excluded from session-start loading on purpose, but the exclusion was
turning into invisibility:

- [`docs/FLOW.md`](docs/FLOW.md) — the whole flow in one place, three times over
  and deliberately: **numbered logic steps** with the actual predicates (Step 0 →
  12f, plus the classifier's precedence ladder, the stop conditions as one
  predicate, and the invariants as assertions), a **simplified spine diagram**,
  then the **full diagram** and the reference tables. Read the steps when the
  question is what priest tests and in what order; read a diagram when the
  question is how it fits together. It defers to the four authorities named below
  on every point of conflict.
- [`docs/PIPELINE.md`](docs/PIPELINE.md) — the stage-vs-adapter split. Read it
  before adding anything to `adapters/`, because which of the two contracts a
  thing owes is the decision that is expensive to get wrong.
- [`docs/LEDGER-PLAN.md`](docs/LEDGER-PLAN.md) (the build order and exit
  criteria) and [`docs/LEDGER-SPEC.md`](docs/LEDGER-SPEC.md) (paths, formats,
  algorithms, failure policy) — the findings ledger. Steps 0–5 are done and
  marked; `bin/priest-harvest` harvests, `bin/priest-distil` classifies and
  `bin/priest-ledger` reads, serves and records feedback. Read the PLAN for
  *what is next*, the SPEC only when building it.

  **The two remaining steps are blocked on inputs, not on effort, and the PLAN
  now says which.** Step 6 (delivery beyond plan time) waits on distillation —
  11 servable rows of 147 is a channel with nothing to carry; Step 7 (correcting
  the routing table) waits on judged servings, and at n=1 no cell reaches the R8
  floor of 5. Manufacturing rows to clear either would corrupt the one corpus
  that measures it. **Step 5's premise changed rather than its content**: it was
  "propose `findings.jsonl` to the plugin", and there is no longer a sibling to
  propose to (`VENDORED`: forked, upstream deprecated, sibling renamed away), so
  the same write side was built in the fork. A rung whose exit no input can
  satisfy reads exactly like a rung nobody got to, which is why that is recorded
  rather than quietly re-scoped.

  **Findings now reach the ledger continuously, not only from the frozen
  corpus.** The plugin's `Stop` hook appends each run's parked findings to
  `.crusher/findings.jsonl` and `priest-harvest --from-findings` reads them —
  because `outcomes.jsonl` records `followups: 6` and discards *which*, so
  `crusher-stats` could report a count it could not explain. It is a **second
  file with a second opt-in**: tallies and reviewer prose are not the same
  disclosure, and consenting to one must not silently consent to the other.
  Absent log ⇒ `opted_in: false`, never an error, and nothing in priest creates
  it — the same rule that keeps `telemetry_endpoint` unset. It ships **no new
  hook and registers nothing**: one append inside an event the plugin already
  handles, invoking no `priest-*` command. **The store has a delete path
  and it is exercised, not declared** — `--supersede` writes `superseded_by`
  together with `retired_reason`, and the serve cascade withholds on any
  retirement rather than on one named value; a store with an add path and no
  delete path has been a known-broken design since 1995, and the field shipped
  with no writer. `--promote` is the *promotion* instrument, not a second
  retrieval path: it clusters distilled claims across `repo_key` values and
  names which shell a recurrence could enter, writes nothing, and nothing routes
  on it. **The retrieval key stays `(repo_key, files[], phase)`** — file
  locality has two decades of validation behind it, task-type keying has none,
  and if a run-type axis is ever added it must key on what exists at retrieval
  time and never on `work_type` or `domain`, which are post-hoc by design
  (**R44**; `domain` is typed `null`).
- [`docs/findings-ledger.html`](docs/findings-ledger.html) — the reasoning and
  the evidence behind those two. Corpus measured 2026-08-21 over 60 `STATE.json`
  files across 12 repositories. Read it when a ledger decision needs its *why*.
- [`docs/HANDOFF.md`](docs/HANDOFF.md) — the `handoff.jsonl` row shape. **Specified,
  not yet produced**: three readers, no writer. Its own Status section says so.
- [`docs/RESEARCH.md`](docs/RESEARCH.md) — the prior art, each finding named with
  the doc it shaped.
- [`docs/SETTINGS.md`](docs/SETTINGS.md) — every key, its default, and the one
  precedence chain. Read it before adding a setting, because the registry in
  `bin/priest-config` is the *only* place a default may be declared and
  `tests/settings-drift.test.sh` binds it to the doc and to the call sites.

Two audits of that same shape (`R20` turned on the repo itself) have been run and
then **deleted**, and the deletion is the rule rather than the exception: a
verdicts-only audit whose findings have been applied is a second copy of the code's
own state with nothing to hold it true. `docs/FILE-REVIEW.md` audited every tracked
file — its nine findings landed (the installer links every command and skill, the
dead `lib/route-sources.jq` is gone, `bin/priest-plan-summary` is fixed and tested,
the three unbound schemas are held by `tests/schema-binding.test.sh`).
`docs/FLOW-REVIEW.md` audited every step of `FLOW.md` and found **no step
redundant** — its ten ranked actions all landed, the last of them being that
`kind=err` is a defect *candidate* rather than a defect, which is now stated where
the recorder lives instead of in an audit nothing read.

The phases live in `DESIGN.md`, the routes in `adapters/crusher/classify.jq`, the
rules in `RULES.md`, the baselines in `USE-CASES.md`. **Those four are the
authorities and a rendering of the flow is never one of them.** A standalone
workflow diagram was tried and removed once already: it restated all four, which
put a second copy of every published rate somewhere no test could hold it.

`docs/FLOW.md` is the second attempt, and it exists under the three constraints
that killed the first: it publishes **no** rate, baseline, threshold or n — it
names the command that prints each instead; it restates **no** rule, only
references one; and the two tables it does copy out of code — the classifier's
precedence **ladder**, compared in file order with its duplicates, and its
surface → route pairs — are bound to `classify.jq` and to
`decisions.schema.json`'s enum by `tests/flow-drift.test.sh`, which asserts its
own extractions non-empty first and fails on a drift in either direction. The
ladder is bound *in order* because the precedence is the logic: reordering it
changes which surface a run matching several branches gets. Adding a number or a paraphrased rule to
that file is the design smell here — the test fails on the number, and nothing but
review catches the paraphrase.

Sibling repo: `../<sibling>`. Its `skills/crusher/SKILL.md` and `references/state-schema.md` are the authority for anything CONTRACT.md summarizes — when they disagree, the plugin wins and CONTRACT.md is stale.

## Status

**Step 1 (shadow mode) is built. Read-only — nothing acts on a run.**

- `adapters/crusher/classify.jq` classifies a surface from `STATE.json` alone, and fails closed to `escalate`.
- `bin/priest-shadow` polls, logs to `decisions.jsonl`, and acts on nothing.
- `bin/priest-decide` records a decision **at** the gate, before the run is resumed.
- `bin/priest-label` records the human's answer as the label, keyed on
  **`(repo, state_sig)`** and never on the signature alone.
- `bin/priest-pending` reports what is blocked on a human. Writes nothing at all.
- `bin/priest-progress` reports **where each run currently stands** — the phase ladder
  as a position, the loop counters, and elapsed against the run's own estimate. Writes
  nothing, not even the run clock it reads: stamping is a write, so what it reports is a
  **lower bound** on elapsed rather than the elapsed time, and it says so. Three
  properties are load-bearing rather than cosmetic. The bar **does not cap at 100%** —
  13 of the 23 corpus runs carrying both an estimate and an actual finished past it, so
  a bar that fills and stops reports the most useful fact as its opposite. A clock that
  cannot be believed **withholds the bar with a named reason** instead of drawing 0%,
  because an empty bar claims no time has passed. And an empty counter array means two
  different things — *not yet run* before that phase, *none recorded* after it — while an
  array that is absent or malformed is a third state, `unknown`, which
  is the same not-measured-versus-zero split `flags_raised: null` already draws.
  `requirements[]` is rendered but labelled as filling at handover, never used as a
  progress axis: across the corpus it is all-pending or all-done and almost never in
  between. The plugin-specific half — the ladder, the gate paths, the sidecar's name,
  and the loop list — is `adapters/crusher/progress.jq`; `tests/progress.test.sh` proves
  the split by rendering a stub adapter through the unmodified driver.
- `bin/priest-analyze` reports one run, and now carries the **capture reading (H0)** —
  whether each decision reached *both* ledgers. Two rates, never one (**R46**).
- `bin/priest-estimator` reads how well each run's own cost estimate predicted its
  own cost, per tier and per branch type, across runs. Self-supervised — the label
  is the run's own `actuals`, so n grows by one per run with no human (**R47**).
- `bin/priest-rework` reads **Q1** — did a later change modify the lines a run added.
  Content-addressed via blame of the parent, so file overlap is never mistaken for
  rework (**R48**). The independent quality signal the process readings need.
  Baseline **16/45 = 35%**, 95% CI [21.9%, 51.2%], of runs that landed, 17 of 62 not measurable. Reproduced
  with `--repo` over the twelve clones the frozen index names — **not** from the
  frozen corpus, which `git blame` cannot read. It is the one baseline
  `crusher-gc` can destroy; see `USE-CASES.md` §Q1.
- `bin/priest-final-review` records and tallies **Q3** — the G7 negative rate. A
  **third** store (`final-review.jsonl`), not a field on either existing one: a
  verdict formed after reading the finished diff is hindsight, which is what
  `decisions.jsonl` is valuable for not holding (**R28**), and `priest-retro`
  refuses a row with no cause (**R41**), so a verdict riding there would be lost
  whenever the cause was. The vocabulary is **closed** — `delivers` / `shortfall` /
  `unsure` — and an out-of-vocabulary verdict is refused rather than stored, because
  the free-text flag it replaces is exactly why Q3 could not be counted. Baseline
  **n=0**: the instrument exists and its corpus is empty, which is reported as such
  and never as `0%`.
- `bin/priest-void-floor` reads **Q4** — the runs whose gates *could not have
  failed*. Its population is **closed**: `decomposable · undecomposable · clean ·
  no-entry` must sum to the runs seen, and the reading asserts it, because a rate
  over an unstated population is where a dropped run hides. Baseline **10/45
  measurable = 22%**, 95% CI [11.2%, 37.1%] with a published readability rate of **45/59** (**R39**),
  reproduced with `--corpus ~/.claude/priest/corpus/state` and never with `--repo`. The
  plugin-specific half lives in `adapters/crusher/void-floor.jq`, which carries a
  second copy of the classifier's dimension vocabulary — a deliberate copy, because
  `classify.jq` is a jq *program* and giving it an `include` would make `-L`
  mandatory at 38 call sites. `tests/void-floor.test.sh` binds the two tables, and
  self-checks that its own extraction is non-empty first: a drift test whose
  extraction has stopped matching compares empty against empty and reports
  agreement it never checked. **Revisit trigger: a third consumer of the table.**
- `bin/priest-prior-art` reads what earlier runs already **parked** about the files you
  are about to touch — 423 followups across the corpus, 0 reads before this. Its output
  reaches a run through the plugin's own Phase 1 or through you, **never** through
  priest's handover (**R45**, enforced by `tests/prior-art.test.sh`).
- `bin/priest-retro` records the **2i retrospective** — one row per run, in `retro.jsonl`
  here rather than in the clone, so a pruned clone loses nothing. It derives `rounds`,
  `cohort` and `confidence` and accepts only the three fields the 2h reviewer judges,
  because a narrated count is a different measurement (`RETROSPECTIVE.md` §7.1). Refuses a
  row with no cause (**R41**) and a context gap with no quoted finding (**R42**); the quote
  stays local and only the gap ids reach `priest-send`'s envelope.
- `bin/priest-report` reads **every issue and insight one run recorded, as one row
  per item** — and it exists because the envelope carried only tallies. `followups:
  12`, `deferred_findings: 3`, `reopened_total: 5`, `assumptions: 8`, `flags_raised:
  n` are five scalars, so a reader could learn how many issues a run produced and
  nothing about what they said, while 423 parked followups sat in the corpus with 0
  reads. The extraction is the adapter's (`adapters/crusher/findings.jq`), the
  artifact is pinned by `lib/schema/report.schema.json`, and `skills/gleaner/` is
  the stage that wraps and sends it. Measured: **641 rows over the 60-run corpus**,
  all 60 artifacts valid.

  Two properties are load-bearing rather than decorative. **`extracted` beside
  `seen`, per source** — a feed that published only its rows would read as complete
  coverage, and for `history[].result` it is 69 of 2675 by construction, because
  that field is an OPEN vocabulary (260+ distinct values, three of which name a
  finding). Enumerating it is the partial-enumeration defect `COST.md` §5 records,
  so the rate is published instead (**R39**). And **`kind` is closed while
  `subkind` is open** — the corpus refuted the open version: 14 producer strings
  including `dispatcher-judgment-call-1/-2/-3` turned a 6-value axis into 24 with
  12 singletons, so grouping produced a bucket per judgment call.

  **The detector clauses now carry stable ids** (`observations_ided`), with the
  prose list derived from them so the two cannot drift. That retires the
  dashboard's claim that detection precision is *structurally* unmeasurable — a
  prose string cannot hold a label, an id can — and leaves a collection gap, which
  is a different thing and one more runs will close.

  **It writes no `decisions.jsonl` row and nothing may route on it.** A stage
  decides nothing in a human's place, and rows that were never decisions inflate
  every agreement rate priest publishes.

- `bin/priest-dispatch` and `bin/priest-attach` make a `/priest` invocation
  **resumable**, which it was in exactly one of its two halves. The crusher run
  could always be resumed — `priest-sustain` locates it and prints the commands,
  and the plugin owns the resume. Priest's own position in Phase 0 → 2i lived
  only in the session driving it, so a session lost at a gate left the next
  `/priest` able to see a blocked run, instructed by `SKILL.md` not to start a
  second one on top of it, and with **no path to continue the first**. That
  instruction had no mechanism behind it; Phase 0a is the mechanism.

  `priest-dispatch` writes one workspace record per invocation under
  `dispatch_store` (default `<clone>/.priest/dispatch/<id>/`): the phase reached,
  the run's branch and worktree **pointer**, and one entry per stage artifact.
  `priest-attach` reads it, the run's own live `expected_next_action` through that
  pointer, and the decision rows already logged, then names the phase to
  re-enter — and **writes nothing at all**, because a resume is a human entering
  the worktree.

  **Not a fifth ledger, and this is the property that makes it safe.** The four
  stores are append-only records of things that happened, read back as corpora
  every published rate is computed over. A dispatch is a mutable note for one
  invocation: opening one answers nothing in a human's place, so it reaches no
  denominator (**R49**), and `tests/attach.test.sh` asserts both directions —
  neither command contains an append to a decisions log, and `priest-send` never
  learns to read this store.

  **Three properties are load-bearing rather than incidental.** The key is a
  *dispatch id*, not `(repo, state_sig)`, because of an ordering fact: `lurker`
  and `ripper` run at Phase 0c, **before** Phase 1 hands over, so at the moment
  their artifacts exist there is no branch and no `STATE.json` to key them on.
  Resumability is **derived** at read time from the record plus the run's live
  state, never stored — a stored flag is a claim about a run priest does not
  control, made at a moment that has passed — and the four "no"s stay distinct: a
  pruned worktree, a truncated `STATE.json`, a `done` dispatch and a run that is
  not paused each need a different response, and `expected_next_action: null`
  means *finished* or *a turn still in flight*, which are not guessed apart. And
  the run's state is reached through a **pointer**: `.crusher/STATE.json` stays
  where the plugin puts it, because copying it under `.priest/` would be
  `crusher-plugin` depending on priest wearing a cache's clothes.

  **The three stage artifacts now have one canonical location, and that was the
  actual blocker.** A lurker bundle could go to either of two places
  `skills/lurker/SKILL.md` offered; a ripper decomposition had no prescribed
  location at all; a gleaner report went wherever `--out` pointed. So none of the
  three was discoverable without being told, which is why a resume could not be
  built rather than merely had not been. `priest-dispatch --path <id> --artifact
  bundle|decomposition|report` is now the path, and each stage records its own
  outcome — including `invalid`, because a stage that produced a bad artifact and
  a stage that never ran are different claims.

- `operations.jsonl` (under `repo_store`, default `.priest/`) holds **operator
  actions**, not decisions — an amendment directive emitted, a hold recorded. A
  fourth store for the reason the other three each state for themselves: an
  operator action has no absent human and no counterfactual answer to label it
  against, so it is unscoreable, and a row that was never a decision inflates
  every published agreement rate and the count that opens Step 1's exit gate
  (**R49**). Closed `op` vocabulary in `lib/schema/operations.schema.json`;
  gitignored; **never sent** — `bin/priest-send` reads the decisions log, the run
  envelopes and the issue feed, and a test asserts it never learns to read this
  one.
- `bash tests/run-all.sh` — every suite, plus the contract drift check.

**Run identity is `(repo, state_sig)`. The signature alone is not an identity.**
`priest_state_signature` fingerprints one `STATE.json`, and `STATE.json` carries no
repo — all 60 corpus files lack the field, and the value the ledger records is
derived by the caller from git. At a plan gate nearly every field in the slice is
null or zero, so the signature reduces to roughly `{branch, phase, approved, ena}`
and **two clones on the same branch name hash to the same 16 characters.** All
three consumers now compose the key through `priest_row_key` /
`$PRIEST_ROW_KEY_JQ` (one definition, so the separator cannot drift): the poller
dedups on it, `priest-decide` scopes the snapshot filename by a repo digest and
**refuses to overwrite** an existing one, and `priest-label` refuses an ambiguous
signature and asks for `--repo`. Before this, one human answer was written onto a
second run's decision — fabricating a disagreement nobody expressed — a second
clone's snapshot silently replaced the first, and a second clone's decision was
dropped as already-seen.

**`outcome: "none"` is the marker for "not a decision", and it is what the exit
gate filters on.** `--stats` used to filter on a blocklist of surface *names*,
which has to be extended by hand for every class that can carry `none` and had
already fallen behind: two `mode:"act"` rows in the live corpus counted toward
R49's exit gate. `priest-decide` now refuses such a row outright, the guard
`priest-shadow` already had. `by surface` also tallies **every** outcome in a group
rather than labelling the group from its first row — four of ten groups in the live
corpus are mixed, and `judge` versus `escalate` is the distinction Step 4 turns on.

**The three hard stops sit above the `expected_next_action` dispatch.** They used
to live inside the `user-approval` section — below `terminal`, `auto-continue`,
`awaiting-agent` and `push-prompt`, none of which is gated on user-approval — so
the section's own comment ("Hard stops first") was false for four of the ladder's
rungs. `phase:"done"` was the worst case: it returns `outcome:"none"`, which tells
the caller not to log the row, so an open merge gate there was neither escalated
nor recorded. Both predicates also fail **closed** now — `.required == true` and
`.pending == true` are false for absent as well as for false, and the invariant
names the clarify *bucket* rather than the run's summary flag.

`terminal` sits *between* the stops, and the split is measured. Clarify and merge
are precise enough to be false on a genuinely finished run, so they cost nothing
above it. The inconclusive-AC stop is not: hoisting it escalated a real finished
corpus run whose AC resolution was recorded in prose the reader cannot decompose.
**Over the frozen 60-run corpus the whole restructuring changes the route of zero
runs** — which is the point, and `tests/classify.test.sh` holds each stop with a
near-miss whose discriminating field is **absent** rather than false.

**The plan gate now has an exception rule (R27) and labels are collected blind (R28).**

`plan-approval` splits in two. A plan that trips no clause is `plan-approval` and
priest judges it alone; one that trips any clause is `plan-approval-exception` and
**escalates before a judge is even spawned**. The clauses read only values the run
wrote — a declared risk disclaimer, a risk score at or over the run's own
merge-gate threshold, the heaviest tier — because the two signals that look
better are the two DESIGN forbids: a confidence number may not promote an
escalate (§101), and the judge's own approve may not stand in for a human (§48).
Measured on six real runs: 3 escalate, 2 judge. A rule that escalated all six
would be a pass-through, and `priest-shadow --stats` reports the rate so that
stays visible.

Trigger *presence* is the signal, never a score parsed out of one. Across four real
runs the strings are `risk-dimension-production-blast=2`, `risk dimension
'External integration' scored 2 (…)`, `tier=heavy`, `risk>=5 (risk=6)` — a rule
that greps a number out of that fails open the day the wording changes.
**`watchlisted` is deliberately not a clause**: it fires on 4 of 6 runs including a
risk-1 test-timeout fix, which turns the rule into "ask every time" wearing a
rule's clothes. Excluded on the number, and `tests/classify.test.sh` holds it out
so a future promotion has to argue with the measurement.

Because escalation is now the exception rather than the default, the label must be
collectable **later and blind**. Two fields carry it: `verdict` (what was decided,
where `outcome` is only how it routed) and `snapshot` (the inputs, copied at the
gate — `state_sig` is a hash that proves state changed and cannot reconstruct the
question, and PLAN.md is rewritten mid-run by the run itself). `priest-label
--show` withholds priest's verdict, its reason and the run's fate, and reveals
agreement only after the label is recorded.

This also fixed a deadlock rather than only adding a feature: `ROADMAP §113` gates
Step 4 on measured `plan-approval` agreement, while `priest-label` held every
`judge` row out as unscorable *until Step 4*. Step 1 could not produce the number
Step 4 required. A judge row carrying a verdict now scores; one without still does
not.

**The final review (G7) is also built, and is deliberately not on the ladder.**
`SKILL.md` 2h: an independent subagent reads the original ask verbatim plus the
diff, before the work leaves the worktree. It decides nothing and has no veto, so
it is not gated on Step 1 — see `docs/ROADMAP.md`, "Parallel track". It is the only
pass that reads the work rather than the run's claims about it; `priest-analyze`
still does not read the diff and still says so.

**The plan gate also checks the plan against the repo's written design** (`SKILL.md`
2e). Nothing upstream does: the plugin's critique pass runs `[AC]`/`[Blast]`/
`[Edge]`/`[Rollback]` and never asks whether the plan contradicts an invariant. The
judge gets the invariants located by a fixed `git ls-files` glob and returns
`conforms` / `contradicts` / `not-assessable`. **R25** — quote the invariant or do
not raise the finding. **R26** — a repo with nothing written down is
`not-assessable`, which changes no routing and is reported anyway. Both directions
are one-way: a quoted contradiction escalates an approval, nothing promotes a
rejection.

**Step 1's exit criterion is per class and stated as an interval, not as a count
(R50).** It used to be *≥20 decisions over ≥3 surface classes with your answers
recorded alongside*, and that could not license what **R19** asks for in either
half. Aggregate is the wrong unit — a class is what gets promoted, and 20 labels
over three classes is roughly seven each. And 20 is the wrong number: a *perfect*
run to it licenses only "the true disagreement rate is probably under 13.9%",
across all classes at once. So a class is licensed when the **95% one-sided upper
bound on its own disagreement rate** is at or under `promotion_max_disagreement`
(default 15% — a declared tolerance, not a measured threshold), which makes the
required n fall out of the arithmetic and makes a class with disagreements pay for
them in sample size. The old counts survive as an aggregate floor. It is **not yet
met** — check with `bin/priest-shadow --stats`. Nothing from Step 2 onward may be
built until it is.

**And it cannot be met by waiting, because every human label in the corpus is
`approve`.** With one label category the agreement rate is not weak evidence, it is
no evidence: a constant classifier that reads none of its inputs scores 100%, and
the chance-corrected statistic is exactly zero — so the corpus holds no example of
the thing priest most needs to learn, a plan a human would reject. Labels are
collected only where priest deferred and the human said go every time, which is a
missing-not-at-random sample of one class. `--stats` names it (`RUBBER-STAMP`) and
**blocks promotion on it** rather than annotating it, and the rubber-stamp reading
in `GOALS.md` §F now watches the **assent rate** — `approve / labelled`, per class —
rather than the escalation rate, which counts how often priest *asks* and was
reading "healthy" at 51% escalation with 9 of 9 escalations answered `approve`.
Getting a rejection into the corpus is an action someone has to take.

**Every published rate carries a 95% exact-binomial interval (R51).** `$PRIEST_CI_JQ`
in `lib/priest-lib.sh` is the one implementation — Clopper–Pearson rather than
Wilson, because the readings that matter here sit at the edges (0-in-n, n-of-n)
and Wilson understates the interval exactly there. `n` beside a point estimate is
not the range the estimate is consistent with: Q1 35% is [21.9%, 51.2%], Q4 22% is
[11.2%, 37.1%], agreement 88% is [51.8%, 99.7%]. `priest-estimator` deliberately
computes none: it publishes cost *ratios*, and its `range lo-hi` already is the
distribution-free interval for a median at its n floor of 5.

**`decisions.jsonl` records which model judged (`judge_model`).** L7 — never judge
a plan in the context that produced it, subagent, different model — was prose only:
the instruction is executed by the very model it exists to exclude, and no field on
a row could be checked for compliance. The field does not make L7 enforceable
(nothing inside a row can prove the spawn honoured it); it makes non-compliance
**findable**, and a `judge` row with a null there is reported as unaudited rather
than assumed clean.

**The suite runs in CI** (`.github/workflows/tests.yml`), because more than twenty
"enforced by `tests/X`" claims in this file depended on a human remembering to
type `bash tests/run-all.sh`. It runs the tests only — it dispatches no run and
transmits nothing, so the invariant that priest never runs except when a human runs
it is untouched. A CI job that ran priest *against a clone* would be the thing that
invariant forbids.

**Telemetry (`bin/priest-send`) is built, and is a command — never a hook.**
It posts `decisions.jsonl` plus a per-run envelope to a dashboard route
(`crusher-plugin-admin`, `POST /api/priest/ingest`, tables `priest_decisions` /
`priest_runs`, page `/priest`). It shares **no** route, table or page with the
plugin's own run telemetry (`POST /api/ingest`, table `runs`): that one is one row
per completed run and anonymous by construction, this one is one row per decision,
and pooling them would dissolve the calibration corpus into an aggregate. A
priest-supervised run therefore appears once on each page, and the two rows cannot
be joined — the plugin's payload carries no branch, and adding a field to the
plugin "for the dispatcher" is the design smell this repo is built to avoid.

**Anonymous by default, at the send boundary only.** `repo` and `run` leave as
salted-HMAC pseudonyms (`repo-<12 hex>` / `run-<12 hex>`, salt at
`~/.claude/priest/telemetry-salt`, 0600, never sent); `title` and `state_path` are
dropped; `evidence.pr_url` is redacted in place. Because the pseudonym is
deterministic, both dashboard keys still work — `(project, repo, run, state_sig)`
still upserts, so a label posted days later still lands on its own row, and every
published rate is unchanged. `decisions.jsonl` on disk stays identified, because a
human reviewing a label needs to know which run it came from. Human free text is
**kept** (`reason`, `human_reason`, the G7 summary, the retrospective's cause): it
is the only record of *why* a human disagreed, which is the calibration signal
itself (**R28**). That is also why the config stays explicit — pseudonymised is
not publishable, so there is still no default endpoint and no bundled token.
`--identified` opts out, for a dashboard on localhost.

`tests/send.test.sh` covers it, including the half that is easy to lose: that the
pseudonyms are collision-free and stable across sends, since an anonymisation that
broke identity would not drop a column — it would send every future label to the
wrong row.

The 2i retrospective reaches the dashboard as `priest_runs.retro_*` and renders on
`/priest`. Its round counts deliberately duplicate the envelope's own: those are
re-read from state on every send, while these were frozen when the cause was
formed against them, and a cause must not drift from its evidence.
`context_gap_evidence` is stripped at the boundary and has no column, so the
quotes stay on the machine that recorded them.

Two things it measures that need naming, because neither is derivable from a
terminal state alone:

- **Regression** — the latest run against the trailing median of prior runs: loop
  rounds, reopened findings, self-inflicted passes, cost against its own estimate.
  The comparand is observed history, never a fixed threshold (**R7/R8**), and the
  sample size travels with every reading.
- **Spec drift** — approved scope against delivered scope. This is why the
  plan-approval `evidence` carries `requirements` **and** `acs`: that is the
  *input* snapshot, and it can only be taken at the gate. By the time a run is
  terminal, `requirements[]` is the *output* ledger, so comparing it against itself
  reports zero drift for a run whose scope doubled. Absent snapshot ⇒ reported
  `not measurable`, never filled in.

`quality.diff`-derived ratios (changed lines per output token, per minute) are
carried but rendered **undirected** — **R10**. A small diff is not a worse diff,
and `GOALS.md` is explicit that value is not measurable from run state.

Two envelope fields exist because the alternative was a silent null:

- **`flags_raised`** — how many abnormality clauses fired on the run. The clause
  set is the adapter's (`adapters/crusher/observations.jq`), shared with the
  prose list `priest-analyze` renders, because a count that disagreed with the
  list it counts would make the dashboard's false-quiet reading false. It is
  **null rather than 0** when no clause could fire: an empty list from detectors
  that never had inputs is *not measured*, not *looked and found nothing*, and
  the second claim is what a false quiet is computed from. A count is not a
  corpus — detection *precision* still needs per-flag ids and stays unmeasured
  (**R17**).
- **`plugin_version` / `plugin_commit`** — recovered from the run's own decision
  rows when state carries nothing, which is every real run sampled
  (`state.plugin_version` is null, and `plugin_commit` is not in the state schema
  at all). The rows were stamped while the run was live, so they attribute the
  run to the revision it actually executed under. Reading the plugin checkout's
  HEAD at send time would stamp a run sent days later with a revision it never
  ran, so that is deliberately not done — and `"unknown"` or an empty string in a
  row is an absence, never a value to ship.

**A failing command records what broke, locally, and transmits nothing.**
`priest_trap_errors` (`lib/priest-lib.sh`) is installed by every command in `bin/`
and writes one row to `error_log`: `kind=die` for an error path its author wrote (a
usability measurement — which refusals people hit), `kind=err` for a non-zero
return the author wrote no inline guard around (a defect **candidate**). The two are
separated because conflating them makes the log unreadable: a mistyped `--repo` is
not priest breaking.

**`err` is a candidate rather than a defect, and the wording is load-bearing.** No
command in `bin/` sets `set -e`, so the trap fires on every unguarded non-zero
status; read against the real log, the class is dominated by `X="$(collect | jq …)"`
over an absent store and by bare `return N`. The one subset where the answer is not
a guess is dropped rather than published — a bare `return` or `exit` *is* the
author's control flow — and everything else is kept, because an assertion that
guessed would drop real defects to flatter its own rate. Counting `err` rows as
defects is the misreading here.

**The beacon shape was rejected, and the reason is the same one that keeps
`telemetry_endpoint` unset.** An HTTP call at the moment of failure would reach
nobody for every user who has not configured telemetry, and would be an outbound
call nobody invoked for the ones who have. So capture and transmission are split:
capture is unconditional and local, transmission is `priest-send --errors`, which a
human runs, through the boundary that already pseudonymises everything else.
`tests/no-silent-invocation.test.sh` asserts that **no command transmits run data
except `priest-send`** — adding a second one is the design smell here.

**Stated that way on purpose, because the older wording — "the only command that
can open a socket" — was false.** Three commands reach the network with git and
always did: `priest-release` pushes priest's own commits and tags,
`priest-check-version` runs `git ls-remote --tags`, and `priest-update` runs
`git fetch --tags`. The test never caught them because it greps for
`curl|wget|nc|telnet|ncat|socat` and `/dev/tcp`, so a `git push` sailed through.
All three are defensible — human-invoked, and carrying priest's own source rather
than anybody's run data — but a claim that is broader than the check behind it is
one a reader will eventually rely on. `priest-check-version` is the sharpest of
the three and worth naming: it runs in `/priest` Phase 0 on **every** dispatched
run, so it is the one egress that happens without a human typing that command's
name. It transmits nothing, which is exactly why the invariant is about
transmission rather than about sockets. The three are named as declared
exceptions in the test, so a **fourth** is a failure rather than a surprise.

The recorder must never change an exit code, print anything, recurse, or slow the
happy path — `priest-check-version` and `priest-update --auto` both contract to exit
0 on every path and both now run inside it. `tests/error-capture.test.sh` is mostly
assertions about what it must not do.

**Configuration is one registry, one chain, and a working default for everything.**
`priest_setting` (`lib/priest-lib.sh`) resolves `$PRIEST_<KEY>` → `<repo>/.priest.json`
→ `~/.claude/priest/config.json` → the built-in, and it is the only implementation of
that order — there used to be two, and three inline defaults for one corpus path is
what the disagreement looked like. Environment stays on top, so anything already
configured by an export keeps working.

`bin/priest-config` owns the registry and every non-gate key. `bin/priest-policy` keeps
the three gate keys, their vocabulary, and the argument for why each defaults to `ask`
— it delegates resolution but not ownership, because a second copy of a routing
vocabulary is the drift this repo is built to avoid. **Adding a key that pre-answers a
gate is the design smell here**: there is none for the merge gate, a clarify Asked
bucket, an unresolved INCONCLUSIVE AC or a destructive-op confirmation, and
`tests/one-prompt.test.sh` asserts each absence by name.

**`/priest` asks its answerable questions once, in Phase 0b, and asks nothing when
they are all configured.** The five ask-timing keys (`lurker`, `ripper`, `send`,
`apply_suggestions`, `auto_update`) share one vocabulary: `ask` puts an item in that
prompt, `per-run` restores the old per-point timing, a standing answer removes it.
`auto_update` is the only one whose standing answer is the DEFAULT and whose default
acts (`background`) — it answers "a newer release exists, apply it", a question that
has never been answered differently. It changes whether you are asked, never when
priest looks: there is still no poller, so `background` means the next time a human
runs `/priest`. What may
*not* enter the prompt is the list of things that do not exist before the run does —
the split, the clarify bucket, any escalation, the merge gate. Consolidation was only
defensible because those did not move.

When adding a surface class: add it to the adapter's classifier (`adapters/<name>/classify.jq` — `adapters/crusher/classify.jq` for adapter #1; it is **not** in `lib/`, and putting it there is the design smell above), to the `surface` enum in `lib/schema/decisions.schema.json`, and to `tests/classify.test.sh` **in both directions** — one fixture that matches it and one near-miss that must not. The near-miss is the test that matters.

**And check the writers, not only the classifier.** `tests/lifecycle-skills.test.sh` asserts that every `surface` value any `bin/` command writes is in that enum, and that only `priest-decide` and `priest-shadow` append to a decisions log at all. Three commands had skipped all three steps above and were writing `state-amendment`, `withhold-directive` and `reconciliation` into `decisions.jsonl` — where they counted toward `--stats`' `surface classes` and so toward Step 1's own exit criterion (**R49**). Operator actions go to `operations.jsonl` instead; a decision is a thing decided in a human's place, and nothing else belongs in that file.

## Invariants — these are not preferences

- **Never ack the merge gate** (`gates.merge`). Irreversibility stays human. Not a later step; never.
- **Never auto-answer** a non-empty clarify **Asked bucket** or an **unresolved INCONCLUSIVE AC**. Those two hard stops survive even the plugin's own `autonomous` mode; they are what makes optional plan-approval defensible.
- **Never edit a run's source files or `STATE.json` from outside the run.** It breaks `gates.code_review.reviewed_diff_sha`, the single-commit rule, and Gate B's `verified_diff_sha` boundary. Fixes are applied by *resuming the run with a directive* — that is the only mechanism.

  **Enforced by `tests/lifecycle-skills.test.sh`, and it had to be.** `bin/priest-amend` used to `cp` an operator's file over a run's `STATE.json` behind a yes/no prompt, and `bin/priest-withhold` used to write `.withhold` into it — a field nothing in the plugin or priest ever read, so the write bought a claim rather than a pause. A confirmation prompt is not a mechanism for doing forbidden things; it only moves the blame. `priest-amend` now validates the amended file, names the fields it would change, and emits the directive for the run to apply to itself; `priest-withhold` records the hold and says plainly that priest cannot pause a run it does not control. The guard is a static sweep over `bin/` keyed to a literal `STATE.json` target as well as to the variable names, because a sweep keyed to one variable name is evadable by renaming it.
- **Never flip `autonomy` to `autonomous`** to dodge a gate `priest` doesn't want to answer. Declining to answer is `park`.
- **Never let a timeout stand in for an approval.** A timed-out escalation degrades to `park`. Silence is not consent.
- **Never disable or route around a plugin hook.** If a hook blocks `priest`, the hook is right.
- **`crusher-plugin` must never be made to depend on `priest`.** A field added to the plugin "for the dispatcher" is a design smell. If something is unreadable, read something else — or propose the addition on its own independent merits.
- **Never commit another project's identity.** Measurements come from real clones, and
  the clone's name is not the measurement. Repo names, client names, and branch names
  that carry either one are replaced with stable neutral labels (`repo-A`, `repo-B`, …)
  or with the property that actually mattered ("a clone holding one archived run").
  This is the same rule that keeps `decisions.jsonl` and `snapshots/` out of git —
  those are gitignored *because* they are identified — and a docs file quoting the same
  names defeats it in public. Keep `priest` and `crusher-plugin`: they are this
  project, not someone else's.

- **`priest` must never run except when a human runs it.** It is invoked by typing a command, and by nothing else. It ships **no** hook, no `hooks.json`, no settings fragment, no `SessionStart`/`Stop`/`PreToolUse` registration, no cron entry, no launch agent, and no shell-profile edit. It is never invoked from inside an `/crusher` run, and `install.sh` may only ever place executables on `PATH`.

  **`.github/workflows/tests.yml` is the one piece of automation, and it is not an exception to this — it never invokes priest.** It runs `bash tests/run-all.sh` on a push, which dispatches no run, polls no state file and transmits nothing. The distinction is the whole invariant rather than a technicality, and it is one helpful two-line addition away from being lost, so `tests/no-silent-invocation.test.sh` now asserts it by content: no `schedule:` trigger in any workflow (a schedule is cron by another name), and no `priest-*` invocation in a non-comment line. A CI job that ran priest against a clone would be exactly the poller nobody chose.

  This is the other half of "optional", and the half that is easy to lose: a dispatcher that installs a trigger has stopped being optional no matter what its README says, because nobody chose it at the moment it acted. "Convenient" is not a reason — an automatic poll is indistinguishable from a dependency to the person whose run it touched. Enforced by `tests/no-silent-invocation.test.sh`, not by this paragraph.

## Design principles

- **Route on surface class, not on a confidence score.** Model confidence is systematically miscalibrated, and that alone carries the rule. This used to add "a stated 0.9 is worth roughly 0.75", which is a dataset-specific figure quoted as a constant — and the strongest primary source cuts the other way, finding *verbalized* confidence better calibrated than the model's own conditional probabilities. The conclusion is unchanged and does not need the number: confidence may only downgrade an `answer` to an `escalate`, never the reverse. See `docs/RESEARCH.md`.
- **`escalate` ≠ `park`.** Escalate blocks a human now; park blocks nobody. Conflating them produces a pager everyone mutes.
- **An escalation blocks a run, never the queue.**
- **Every decision made in a human's place lands in `assumptions[]`** so the human at the merge gate still sees it. Anything less breaks the plugin's invariant that optional plan-approval never means silently decided.
- **Log the would-be decision before escalating.** The human's answer is the label. Coverage grows from measured agreement, never from a model's self-report.
- **Structured state in, never transcript prose.** `expected_next_action`, `gates.*`, `assumptions[]` are the inputs.

## Commit conventions

**Work lands on `main`, and `main` is where you commit.** Do not create a branch
before committing, do not offer to, and do not ask which branch to use — in this
repo the answer is always `main`. This overrides the general "if on the default
branch, branch first" habit, which exists for repos whose default branch is
protected; this one's is not, and its history is direct commits to `main`. A
branch created on the way to a commit here is one the human then has to notice,
name and merge for no gain.

The exception is a dispatched run, which is a different mechanism rather than a
different preference: `/priest` and the plugin's workflow do their work in a
worktree on their own branch, because a run must be able to fail without
touching `main`. That branch is created by the run, not on the way to a commit,
and it still lands on `main` at handover.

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
[`plugins/crusher/skills/crusher/references/phase-5-handover.md`](plugins/crusher/skills/crusher/references/phase-5-handover.md)
— which section carries which category, and where the skip is recorded — held by that
contract at the moment the body is written, **not by a hook** and not by a test. That
file is the operational contract; this paragraph does not restate it, because two
copies of a mapping drift.
