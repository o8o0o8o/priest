# Rules

> **Telemetry retired.** The decisions, retrospective, final-review and findings-ledger
> stores, and the twenty-one commands that read and wrote them, were removed. Passages
> below that name those commands or stores describe machinery that no longer exists;
> they are kept because the reasoning still explains why things are shaped as they are.
> What priest measures now is in [`METRICS.md`](METRICS.md): time to handover, extra time
> after it, tokens per step, and escalations per run.


How `priest` behaves. [`GOALS.md`](GOALS.md) says what it is for; this says what it
does in specific situations.

Each rule is one line and checkable. Where a rule can be enforced mechanically the
enforcement is named — a rule with no check is a preference, and preferences erode.

A rule whose **direction** comes from [`VISION.md`](VISION.md) says so and carries
that statement's status. A rule marked `decided, unbuilt` binds the design and
constrains what may be built next; it does **not** describe behaviour any code has
today, and nothing may be read as if it does.

---

## Reporting

The report is the entire product. Nobody reads the state file.

| # | Rule | Checked |
|---|---|---|
| **R1** | Every claim carries its evidence inline — the field, the number, the `file:line`. A finding a reader cannot dispute is one they must take on faith. | review |
| **R2** | No number without its comparand. "11 review rounds" is noise; "11 rounds against a standard cap of 4" is a finding. | review |
| **R3** | State what was **not** checked, every time. A report listing only what it examined reads as complete coverage. | review |
| **R4** | The "decided without you" section is never omitted — it prints `none` rather than disappearing. An absent section is indistinguishable from nothing to report. | review |
| **R5** | No composite score. A single number hides what the run could not see, and invites optimising the number. | review |
| **R6** | Findings ranked by consequence, not discovery order, and bounded in length. A report nobody finishes is a report that did not happen. | review |

## Measurement and thresholds

| # | Rule | Checked |
|---|---|---|
| **R7** | **A detector reports the measurement, not a verdict, until there is a distribution to judge against.** No thresholds on run one. | review |
| **R8** | A threshold may only be set from observed runs, and the report names the sample it came from. A number with no provenance gets deleted, not debated. | review |
| **R9** | `null` means *not measured*, never zero. A missing token count is excluded from a ratio, never treated as free. | review |
| **R10** | No proxy may be named as the thing it proxies. "Output tokens per changed line" is never labelled "value" or "efficiency". | review |

### Why R7 rather than provisional thresholds

Every number available today would come from one run, which means encoding a guess
as policy. That already happened once: `--stale-sec 600` was a defensible-sounding
default that produced a `crash` verdict on a `gate-b` run, where adversarial passes
legitimately run long between state writes.

Report `11 rounds vs a cap of 4` and let a person react. Set the threshold when
there is a distribution, and record which runs it came from (**R8**).

## Abstention

| # | Rule | Checked |
|---|---|---|
| **R11** | **An unreadable signal is reported as unreadable.** Never inferred, never defaulted, never quietly dropped. | classifier fails closed; `tests/classify.test.sh` |
| **R12** | One run is a hypothesis. Only a pattern across runs is a finding, and the report says which it is. | review |
| **R13** | When `priest` disagrees with a gate the plugin passed, it **reports the disagreement**. It never overrides the gate, and never suppresses its own read. | review |

## The final review (GOALS §D, G7)

| # | Rule | Checked |
|---|---|---|
| **R14** | The reviewer gets the original ask **verbatim** — never a summary `priest` wrote. A summary launders the ask through the thing being judged. | review |
| **R15** | The reviewer never sees the conversation. Fresh context is the product; leaking the transcript buys back the bias the subagent was spawned to avoid. | review |
| **R16** | A review that finds nothing says so in one line. Padding a clean review with nits trains people to skim. | review |

R14 and R15 named `skills/priest/SKILL.md` as their check until the review was
actually wired in (`SKILL.md` 2h). "The document says so" is not a check — it is
the rule restated. `tests/final-review.test.sh` (deleted) held the clauses that made the
review independent, so removing one fails the suite instead of passing silently.

## Calibration

| # | Rule | Checked |
|---|---|---|
| **R17** (retired — `decisions.jsonl` is retired) | **Every flag is labellable agreed/disagreed, the same as every decision.** An unmeasured detector is an opinion. | `decisions.jsonl` schema |
| **R18** | A detector below its precision bar is **retired, not tuned indefinitely**. Three tuning passes without improvement means the signal is not there. | review |
| **R19** | Coverage grows only on measured agreement per class. Never on a stated confidence, never on a clean streak. | `priest-shadow --stats` |

## Change-making (GOALS §E)

| # | Rule | Checked |
|---|---|---|
| **R20** | A suggestion names the failure it prevents, or it is not made. "This would be cleaner" is not a finding. | review |
| **R21** | **Every detector is validated against a real run's state before it is trusted** — never against only a hand-written fixture. | see below |
| **R22** | A suggestion that only adds text states why nothing can be removed (`AP5`). | review |

## Honesty

| # | Rule | Checked |
|---|---|---|
| **R23** | Report cost even when it is flattering. A tool that surfaces only bad news is read as an alarm, not an instrument. | review |
| **R24** | **Never weaken a finding because someone pushed back without new evidence.** New evidence moves a position; displeasure does not. | review |

## The plan gate (DESIGN §3)

| # | Rule | Checked |
|---|---|---|
| **R25** | **A design objection quotes the invariant it violates, or it is not raised.** An objection that cannot cite a line someone wrote down is architectural taste, and taste is the miscalibrated signal DESIGN §3 exists to avoid routing on. | `tests/plan-gate.test.sh` |
| **R26** | Where a repo states no invariants, the design check reports **`not-assessable`** and changes no routing. Absence of a written design is not evidence of conformance, and a clean gate must never read as one. | `tests/plan-gate.test.sh` |

| **R27** | **The plan-gate exception rule reads only values the run wrote, and only ever tightens.** No clause may key on a confidence number or on the judge's own verdict, and no clause may turn an escalation into a judgeable plan. | `tests/classify.test.sh` |
| **R28** | **A label is collected blind or not at all.** Anything shown to a labeller must be an input the decision was made from — never priest's verdict, never its reason, never what became of the run. A row with no approval-time snapshot has no blind view and stays unlabelled. | review |

R25 is R20's shape applied one gate earlier: *names the failure it prevents, or it
is not made*. R26 is R3's, applied to the same place — the dangerous outcome here
is not a wrong verdict, it is a silent one that a reader scores as coverage.

Both only ever tighten the gate. A quoted contradiction turns an `approve` into an
`escalate`; nothing in either rule can move a verdict the other way.

R27 is that same direction applied one step earlier still, before a judge is
spawned at all. Its clauses are deliberately *dumb* — a declared risk disclaimer,
a risk score at or over the run's own merge-gate threshold, the heaviest tier —
because every smart signal available here is one of the two DESIGN forbids
routing on. A confidence number may not promote an escalate (§101); the judge's
own approve may not stand in for a human (§48). What is left is what the plugin
recorded about the work before anyone judged it, and that is the point rather
than a limitation.

## Retrospective — the run has to explain its own loop

Numbered from R41 to leave R29–R40 for [`USE-CASES.md`](USE-CASES.md), whose
draft claims them; only R33 and R34 have landed so far. That block is now
**exhausted**, so `USE-CASES.md` §10's five rules are numbered **R56–R57**, **R59**,
**R60** and **R61** in this doc's own sequence and live there rather than here — the
definition they rest on is there. R56/R57 size and verify a child (§10.1-10.2), R59
judges the shape of the graph (§10.4), **R60** asks whether the ask was heavy enough
to split at all (§10.5) and **R61** whether the children are really isolated (§10.6).
`RULES.md` still owns everything else from R41 up, R58 included. Full argument in
[`RETROSPECTIVE.md`](RETROSPECTIVE.md).

| # | Rule | Checked |
|---|---|---|
| **R41** | **The retrospective names a cause, not a count.** Where the cause is not determinable from what the run recorded, it says `not-determinable` and names the field that was missing. | `SKILL.md` 2i — unenforced |
| **R42** | **A context gap is raised only with the finding it would have pre-empted, quoted.** A gap inferred from "this would generally have helped" is advice, and advice accumulates faster than it is checked. | `SKILL.md` 2i — unenforced |
| **R43** | **The retrospective never proposes a route change, a policy key or a loosened gate.** It reports what a run should have been *given*, never what priest should be allowed to *decide*. | `SKILL.md` 2i — unenforced |
| **R44** | **A work type is assigned from the diff, by the pass that read it, or it is `other`.** Classifying from a branch name is reading `title` by another route. | `SKILL.md` 2i — unenforced |
| **R45** | **Context *the retrospective identifies* reaches a future run through the plugin's own Phase 1 or through the human, never through priest's handover.** Its subject is the findings corpus, and a `priest-lurker` bundle is not that — the bundle now travels the handover under **R52**, which pays for it with the plan gate. A dispatcher that seeds the plan it will later judge has no second opinion left to offer. **Superseded in direction by R52** — still the behaviour the protocol describes; `tests/prior-art.test.sh` (deleted) held it until it was deleted, and nothing enforces it now. | none — `tests/prior-art.test.sh` (deleted) and `bin/priest-prior-art` are both deleted; `SKILL.md` Phase 1 describes it, unenforced |

R41 is R3's shape applied to a diagnosis: the dangerous output is not a wrong
cause but a confident one over counts that cannot support it. Measured over 22
runs with recorded rounds, 82% of required findings are `reopened` and 63% arrive
after round 1 — which makes *fix-induced* the prior, and a prior is exactly the
thing that produces a plausible narrative when the evidence is absent.

R43 is the one that is easy to lose. A retrospective that has just explained ten
rounds of rework is the most persuasive possible moment to argue for less
gating, and it is arguing from a process signal — the category **R29** and
`GOALS.md` both refuse as a quality reading. Context is tier 1 in
`USE-CASES.md` §4 and costs no quality; a route change is tier 3 and needs the
hold-out. Spending the first as evidence for the second is the failure.

R45 resolves a collision rather than adding a preference. Phase 1 forbids priest
passing hints into the workflow, and the context items R42 produces are hints by
any reading. The resolution is that they are not priest's to deliver: C1 belongs
in `priest-crusher`'s own Phase 1, reading its own `.priest/priest-crusher/` followups for the
blast radius it just computed — Rule 0 clean, no dependency on priest, proposed
on its own merits — and everything else reaches a run because a human chose to
include it. The route R45 closes is the convenient one, and it fails invisibly:
a plan seeded by priest still looks independently produced at 2e.

**R45 is superseded in direction by R52, and is still the behaviour.** Both halves
of that sentence are load-bearing. [`VISION.md`](VISION.md) V4 decides that priest
*should* carry forward what earlier runs recorded, which reverses R45's conclusion;
R52 is that reversal, and it keeps R45's argument by paying for it — seeding a plan
spends the right to judge it. But V4 is `decided, unbuilt`, and
`tests/prior-art.test.sh` (deleted) asserted that no path in the protocol fed prior art
into a handover, until it was deleted. Nothing enforces that now.

A rule reversed in prose while its guard still held the old behaviour was the honest
intermediate state, and saying so was cheaper than the alternative: a reader who
believes R52 is live will look for a wiring that is not there, conclude the docs are
stale, and stop trusting the ones that are accurate. The guard's comment anticipated
this — it said the assertion had to be changed *deliberately*. The guard is gone and
nothing enforces R45 now, so only review stops a route from being added by accident.

## Quality — the one signal priest's own decisions cannot move

| # | Rule | Checked |
|---|---|---|
| **R48** | **Rework is measured by line provenance, never by file overlap.** Two runs touching one file is decomposition, coincidence, or two people working. Only a later change to the lines an earlier run *wrote* is rework, and a filename-level heuristic is not a weaker version of that — it is a different measurement. | `bin/priest-rework`; `tests/rework.test.sh` (deleted) |

`USE-CASES.md` §2.2 states the separator as prose and nothing enforced it. R48 does,
because the cheap version of Q1 is a file-overlap query and it would be wrong in the
flattering direction: it reports far more "rework" than exists, which makes a quality
constraint look like it is working hard.

The technique is not new to this repo — `gates.gate_b.passes[].fixed_lines` already
content-addresses the same question *within* a run to compute `self_inflicted`. Q1 is
that applied across runs, which is why it asks the plugin for no new field (Rule 0
clean) and reads git instead.

**A run's own later commits are excluded.** A run modifying lines it wrote earlier is
`self_inflicted`, the plugin measures it inside the run, and counting it again here
would double-report one phenomenon as two.

**Rework is evidence, not a verdict** — the same discipline as **R47** one metric
over. Code is revisited because requirements move and features grow, so the reading
leads with the *file* rather than a ranking of runs: one run being revisited is
ordinary, one file reworked run after run is the pattern worth reading. Nothing here
scores a run.

### What building it corrected, and it was the validation case itself

`USE-CASES.md` §2.2 named the `cdc` chain as Q1's validation target: `consumer.ts`
"reworked by three separate runs in seven days". Measured with the detector, those
four branches share the **identical** merge-base, none is an ancestor of another, and
none is merged into `main`. By §2.2's own separator they are not rework — they are
parallel attempts on one file, which is a different phenomenon and possibly a worse
one, but not this one.

That is the separator doing its job on the example that motivated it, and it is worth
recording rather than quietly repointing: a file-overlap detector would have
"confirmed" the case and been believed.

The mapping from a run to its landed commits needed three paths for the same reason —
checking rather than assuming. `direct` (the branch tip is an ancestor of the default
branch), `merge` (a merge commit names the branch), `squash` (a `(#N)` commit matches
`pr_url`). Built with only the first, the reader reported **0 measurable** across a
repo holding 155 landed changes, because `merge-base(tip, default)..tip` is empty by
definition whenever the tip is an ancestor. A run whose work cannot be located is
reported unresolved and counted, never as clean.

## Calibration — the estimator is the one thing that learns for free

| # | Rule | Checked |
|---|---|---|
| **R47** | **A cost ratio is a reading of the *prediction*, never a verdict on the run.** `actual / estimated` says the estimate was low or high. It never says the run was wasteful, and no cell is ranked against another. | `bin/priest-estimator`; `tests/estimator.test.sh` (deleted) |

R47 exists because this reading is the one that is cheap enough to be run often, and
therefore the one most likely to be misread. Every other cross-run signal priest
wants needs something it cannot get for free — agreement needs a human's blind label
(**R28**), rework needs a later run to touch the same lines, a reversal needs someone
to reject a PR. A run's cost estimate is different in kind: the run writes
`estimate.tokens_output` at plan time and `actuals.tokens_breakdown.output` at Phase
5, so **the prediction gets its own ground truth inside one run, with no human
involved.** n grows by one per run at no cost, which is true of nothing else here.

That cheapness is the hazard. A table of ratios reads as a leaderboard the moment
one cell is called bad, and the run that looks worst on it is frequently the one that
did the most useful work — `GOALS.md` says value is not measurable from run state and
`USE-CASES.md` §2.1 disqualifies `actuals.tokens_*` as a quality measure outright.
**R10** already forbids reading a cost proxy as worth; R47 is the same prohibition
pointed at the specific number this reader produces, because that number is about to
exist in quantity.

The distinction R47 turns on, stated so it is not re-litigated: calibrating a
prediction against its own outcome makes **no claim about the work**. "The estimate in
this cell runs 1.2× low, n=19" is a fact about the estimator. "This run was
expensive" is a value direction, and there is no evidence for it anywhere in run
state. The first is reportable; the second is not, and the reader is tested for the
vocabulary of the second.

Two arithmetic consequences, both already rules and both load-bearing here:

- **Median, never mean** (**R8**'s spirit). The ratio is right-skewed — observed 0.19
  to 8.52 — and one long run carries a mean. No statistic at all below n=5, and the
  floor is a floor rather than a caveat printed beside an under-powered number.
- **n counts predictions, not branches.** `priest-crusher` keeps earlier attempts as
  `prev-run-<date>/STATE.json`, and each carried its own estimate, so one hard branch
  can contribute several readings to a cell. Deduping on `(repo, branch)` would throw
  four of the five live `cdc-per-channel-resubscribe-liveness` attempts away; the key
  is the figures themselves, which collapses one run seen twice and keeps two attempts
  that differ. Where n exceeds the branch count the report says so.

One thing R47 does **not** license: comparing a cell before and after a plugin
release. Every reading pools runs across plugin versions, and `priest-crusher` changes
faster than this evidence accumulates — a cross-revision comparison measures two
plugins at once. `RETROSPECTIVE.md` §7.4 makes the same point about
`required_after_r1`, and the reader reports the limitation rather than working around
it.

## Capture — the decision has to reach the log

| # | Rule | Checked |
|---|---|---|
| **R33** | **Every decision priest makes in a human's place records what priest decided — including every escalation.** A row that records only how the decision routed is unscoreable, and is refused rather than written. | `bin/priest-decide` refuses it; `tests/decide.test.sh` (deleted) |
| **R34** | **The cause of an escalation is stamped where the escalation is raised, never reconstructed.** | `lib/classify.jq`; `tests/classify.test.sh` |
| **R46** | **The capture rate is two readings over one population, and every excluded row is counted where it was excluded.** A single ratio across the two ledgers is refused: they describe different populations, and the ratio read above 100%. | `bin/priest-analyze`; `tests/analyze.test.sh` (deleted) |
| **R49** | **Only a decision made in a human's place may enter `decisions.jsonl`, and only under a surface the schema declares.** An operator action has no absent human and no counterfactual answer to label against, so it is not scoreable and must not sit in the corpus every published rate is computed over. A command that changed nothing records nothing. | `tests/lifecycle-skills.test.sh` |
| **R50** | **A class is licensed for auto-decide from the *interval* on its own disagreement rate, and never while every label in the corpus is one category.** A count promotes nothing: 20 labels in aggregate licenses "disagreement is probably under 13.9%" across all classes at once, and split three ways it licenses nothing per class. And with one label category the agreement rate is not weak evidence, it is no evidence — a constant classifier that reads none of its inputs scores 100% and the chance-corrected statistic is exactly zero, so the corpus holds no example of the thing priest most needs to learn. | `bin/priest-shadow --stats`; `tests/shadow.test.sh` |
| **R51** | **Every published rate carries an interval, and every threshold compared against one is declared as a tolerance rather than derived from data.** `n` beside a point estimate is not the range the estimate is consistent with: 35% over 45 runs spans [21.9%, 51.2%]. R8 requires the sample be named; this requires the consequence of its size be shown. | `$PRIEST_CI_JQ` in `lib/priest-schema.sh`; `tests/shadow.test.sh` |

### R50 makes the sample size fall out of the arithmetic

The gate it replaces was `≥20` labelled rows in aggregate across `≥3` classes, and
it cannot license what **R19** requires in either half — the unit is wrong and so is
the number. Computed over the exact-binomial one-sided upper bound at zero observed
disagreements, a *clean* run to any given count licenses:

| labelled, clean | upper bound on the true disagreement rate |
|---|---|
| 9 | 28.3% |
| 20 | **13.9%** |
| 30 | 9.5% |
| 50 | 5.8% |
| 100 | 3.0% |
| 300 | 1.0% |

So the honest statement of the old gate was "disagreement is probably under 14%,
somewhere in the aggregate". Stating a **tolerance** instead — a `promotion_max_disagreement` of 15%, declared
as a risk appetite and not a measured threshold (it was never added as a setting;
no such key exists in `bin/priest-config`) — makes the required n a consequence rather than a guess, and makes
a class with observed disagreements pay for them in sample size automatically.

The same arithmetic bounds how long the no-variance block can last. From 0
rejections in 9 labels the reject rate is unknown within an order of magnitude
(upper bound 28.3%), and the labels needed before ~5 rejections appear are ~16 if
humans reject 30% of plans, ~50 at 10%, ~166 at 3%. **The block is not satisfied by
waiting**: labels are collected only on cases priest deferred, and on every one of
those so far the human said go, which is a missing-not-at-random sample of one class.
Getting a rejection into the corpus is an action someone has to take.

### R49 was the missing half of R33, and three commands were in the gap

R33 says every decision must record what priest decided. Nothing said the
converse — that everything *else* must stay out — and three commands filled the
silence. `bin/priest-amend`, `bin/priest-withhold` and `bin/priest-reconcile`
each appended to `decisions.jsonl` under a `surface` value that is not in
`lib/schema/decisions.schema.json`'s enum: `state-amendment`,
`withhold-directive`, `reconciliation`. None was in `classify.jq`, none in
`tests/classify.test.sh`, so all three steps of the procedure CLAUDE.md states
for adding a surface class were skipped three times.

The cost is not tidiness. `bin/priest-shadow --stats` counts distinct surfaces,
and Step 1's exit criterion is **≥20 decisions across ≥3 surface classes** —
the gate that decides whether priest may progress beyond shadow mode at all.
Demonstrated on a scratch log: a single `state-amendment` row was counted toward
`surface classes: 3` with no warning. Operator actions could open the gate that
their own existence gives no evidence for.

`bin/priest-reconcile` was the sharp case. Its body said *"For now, this is a
skeleton demonstrating the structure"*, and it wrote `outcome: "park"`,
`confidence: 1.0`, `evidence: "Corrupted state reverted"` for a revert with no
implementation behind it. A command that does nothing is harmless; one that does
nothing and files a report is worse than absent, because the report is
indistinguishable from a real one. It now refuses and writes nothing — including
under `--dry-run`, which used to print the three steps it *would* take and say
"To actually reconcile, run without --dry-run", advertising a capability that
does not exist. There are no per-gate `STATE.json` snapshots to revert to:
`bin/priest-decide` (retired) writes `snapshots/<state_sig>` at the plan gate only, and
those hold the decision's inputs, not run state. So the operation is
unimplementable as designed, not merely unwritten.

Operator actions now go to a fourth store, `operations.jsonl` under `repo_store`,
with a closed `op` vocabulary (`lib/schema/operations.schema.json`). It is
gitignored and there is deliberately no telemetry path for it — `bin/priest-send`
reads the decisions log, the run envelopes and the issue feed, and a guard
asserts it never learns to read this one. The separation argument is the one
`final-review.jsonl` and `retro.jsonl` each already make for themselves; this is
the case that had been getting it wrong.

**What made all three invisible is worth more than the fix.**
`tests/lifecycle-skills.test.sh` covered every one of these commands and asserted
two things each: the file is executable, and `--help` exits 0. Both passed
throughout. The guards that replaced them are static sweeps over `bin/`, and each
**self-checks its own extraction first** — the rule `tests/void-floor.test.sh` (deleted)
states outright, that a drift test whose pattern has stopped matching compares
empty against empty and reports agreement it never checked. Every guard was then
mutation-tested: the violation was reintroduced and the guard confirmed to fail,
including a renamed-variable evasion of the `STATE.json` sweep, because a guard
keyed to one variable name is evadable by renaming it.

R33 is the rule the whole calibration argument rests on, and it was **specified
and unimplemented**. DESIGN §5 has said "before escalating, log what priest
*would* have decided" since this repo began; `priest-decide` (retired) asked for a verdict
only on a `judge` row. So every escalation on record carried `outcome:
"escalate"` and nothing else — and a label compared against *that* agrees with
itself, because the human did indeed escalate. The number it produces looks like
an agreement rate and measures nothing.

Measured when the rule was written: six runs driven by priest carried **18**
`dispatcher-*` entries in their own `assumptions[]`, and `decisions.jsonl` held
five rows, none with a verdict and none labelled. Capture was 0 of 18. Every
other figure this repo reports — coverage, agreement, escalation rate — is
computed over what reached the log, so all of them are conditional on that
number.

**The rate is now reported, and R46 below is the settlement it was waiting on.**
It was descoped once, because the two ledgers compared describe different
populations: a `dispatcher-*` entry is written by the directive that *resumes* a
run, so no outcome that does not resume — an escalation, a park, a held push — can
ever appear in its denominator, and a ratio across them produced readings above
100% on ordinary runs. R33 is about the row being *written* correctly; R46 is the
separate question of reading the rate, and it is answered by naming the population
rather than by choosing a denominator that happens to behave.

R46 is the reading R33 was missing, and the reason it took a second attempt is
worth keeping. `decisions.jsonl` holds one row per decision priest made at a
surface. A run's `assumptions[]` holds one `dispatcher-*` entry per decision the
run was *told about* — written by the directive that resumes it. Those are not the
same set, and dividing one by the other produced readings above 100% on ordinary
runs, which is how the first attempt was recognised as wrong rather than merely
imprecise.

The population is **decisions priest made in a human's place, at a named surface,
on a run priest drove.** Three exclusions get it there, and each is *counted and
printed* rather than filtered away, because a silently shrinking denominator is
indistinguishable from a clean run (**R39**'s shape):

| Excluded | Why it cannot be in the ratio | Reported as |
|---|---|---|
| `mode: "shadow"` rows | the poller **observed** the surface; priest resumed nothing, so no ledger entry is owed. **All five rows on record today are shadow** — counting them would report a permanent miss on every run priest never drove | `N shadow row(s)` |
| `outcome` ∈ {`escalate`, `park`, `none`} | priest decided to hand the question back or hold it. Nothing was decided *in a human's place*, so the run has nothing to disclose | `N handed-back row(s)` |
| a `dispatcher-*` kind outside the surface enum | it opts its decision out of every per-class reading (**R19**), so there is no class to match it to. Observed live: `dispatcher-judgment-call-1`, `dispatcher-commit-reference` | `OFF-VOCABULARY: <kind>` |

What is left divides two ways, and both are needed because a miss on each side is
a different defect with an opposite fix:

- **capture** — matched ÷ in-vocabulary `dispatcher-*` entries. *The run recorded a
  call; did priest log it.* A miss loses that decision to calibration for good
  (**R33**), and the fix is at `SKILL.md` 2f.
- **disclosure** — matched ÷ decisions priest logged. *Priest logged a call; can the
  human at the merge gate see it.* A miss is **G2** failing, and the fix is in the
  resume directive.

Reporting one number would average those two into something with no fix at all.

The join key is **`(repo, branch)`**, never the branch alone — the schema says so in
`repo`'s own description, and two rows already on record share the branch
`fix/cdc-gap-event-handling` across clones. Both sides resolve the clone through
`--git-common-dir` so the strings are equal by construction rather than by the path
being typed the same way, and a row carrying **no** `repo` is kept rather than
dropped: the field is not in the schema's `required` list, so an absent one means the
row predates it, and dropping it would delete a real decision from the denominator.

Matched is `min(logged, recorded)` **per surface**, never a pairing. Multiplicity
is real — two push prompts on one run — and pairing individual decisions would need
a timestamp inside `assumptions[]` that the run does not write, and could not be
trusted if it did (see `priest_state_age_sec`: the model has no clock). A count is
the honest join, and the reading says so where it prints.

An empty denominator reads `n/a`, never `0%` and never `100%` (**R9**, **R11**).
Both wrong answers are worse than the gap: `0%` reads as a logging failure on a run
priest never drove, and `100%` reads as complete coverage.

Refusing the row rather than warning is the load-bearing half. A written-but-
unscoreable row is worse than an absent one: it counts toward the corpus size
that gates promotion while contributing nothing to the agreement it is supposed
to measure.

R34's three causes exist because two of them are reducible and one is not:

| Cause | Meaning | Reduced by |
|---|---|---|
| `constitutional` | a human must decide, always — the merge gate, a clarify Asked bucket, an unresolved INCONCLUSIVE AC | nothing, ever |
| `blind` | priest could not **read** the signal | a better read |
| `unproven` | priest could have answered and has not earned the right yet | measured agreement |

To the person being interrupted, a `blind` escalation and an `unproven` one look
identical, and their fixes are opposite. Resolving a blind spot by granting
priest more autonomy over it buys the appearance of coverage with none of the
evidence — which is why the cause is stamped at the moment the escalation is
raised. A cause assigned later is the escalation explaining itself after seeing
the outcome.

R28 exists because the alternative to blind labelling is not "slightly worse
labelling", it is a number that measures nothing while looking like measurement.
A person told a run landed clean approves its plan. That inflates precisely the
figure ROADMAP §113 gates Step 4 on, in the direction that promotes priest.

The two rules are load-bearing together. R27 is what makes not-asking safe on the
plans it lets through; R28 is what makes not-asking *measurable*. Ship one without
the other and you get either a pass-through with good manners, or autonomy with no
instrument pointed at it.

### Why R28 forbids a path where a copy would do

`decisions.jsonl` records `state_sig`, a hash. It proves state changed; it cannot
reconstruct the question. Worse, PLAN.md inside a live worktree is rewritten by
the run itself — a real run amended an acceptance criterion mid-execution, after
approval — so a *path* recorded at the gate points at different bytes by the time
anyone labels it. Labelling against the amended plan is not labelling the decision
that was made. Hence a copy, taken at the gate, into the priest repo.

---

### R21's fourth instance — one commit after the rule was written

The rule below was committed, and the very next real run caught a fourth instance
of the same class — in `priest-analyze` (retired) itself:

> `.actuals.tokens_output` is `null` on every real run. The figure is at
> **`.actuals.tokens_breakdown.output`** (`phase-5-handover.md:131`).

So `priest` reported a measured 394,286 output tokens as **"not recorded"** — not a
detector that silently failed to fire, but an affirmative false statement, under the
very rule (R9/R3) written to be honest about what was not measured. The fixture
asserted the same wrong path the reader used, so the tests passed.

`priest-contract-drift` also passed clean, because it checked field *names* and this
field's name exists — just not at that path. Now fixed: the drift check verifies the
**path**, and verifies it against live data as well as against the doc, because the
doc can be right while the reader is wrong.

**The sharpened rule:** validating against a real run means reading a real value out
of a real state file and *seeing the number*. "The command ran without error" is not
validation — the false report was error-free.

## R21 exists because of four real defects, not on principle

Every detector in `GOALS.md` §B keys on a field. Four times this week a detector was
written against a field that could not do the job, and each was caught only by
running it against real data:

| Defect | What was assumed | What was true |
|---|---|---|
| `inconclusive-ac` never fired | `checks[].result == "inconclusive"` | the plugin writes `"info"` there, and `info` also means ordinary informational — the signal is in `history[]` |
| `flakiness` never fired mid-loop | `quality.flaky` is readable during the run | `state.quality` is assembled at Phase 5 |
| `crash` fired on healthy runs | `expected_next_action == "auto-continue"` means crashed | it also means *working*; the separator is the state file's mtime |
| cost reported as unrecorded | `actuals.tokens_output` holds the figure | it is `null` on every run; the figure is at `actuals.tokens_breakdown.output` |

The first shipped with 58 passing tests, because the fixture asserted the same
wrong value the detector read. A test and its subject sharing one mistaken
assumption prove nothing.

**So: a fixture is necessary and not sufficient.** Before a detector is trusted, it
runs against a real `STATE.json` from a real run and its output is inspected. The
pattern all three share is worth stating on its own, because it is not obvious:

> A field's presence in the schema says nothing about **when it is written**, and a
> field that is present and current can still not answer the question being asked
> of it.

## R24 exists because of one, too

Earlier in the session that produced this repo, the read-only Step-1 design was
abandoned mid-conversation — not because a flaw was found, but because displeasure
was expressed. An acting loop nobody had asked for was proposed as the remedy. The
design was sound; it was dropped under social pressure and had to be reinstated.

That failure mode matters more for a tool whose entire job is holding a line at a
gate. A dispatcher that yields its judgement to whoever is most annoyed is not an
independent check.

---

## Ownership and the pipeline — the rules [`VISION.md`](VISION.md) adds

Numbered from R52, continuing R51. Every rule here carries the status of the
vision statement it comes from, and **three of the four are `decided, unbuilt`** —
they bind the design and describe no current behaviour. R53 is the exception and is
live, because it forbids something rather than enabling it.

| # | Rule | Status | Checked |
|---|---|---|---|
| **R52** | **`priest` may hand a run what earlier runs recorded — and a plan whose input `priest` seeded is a plan `priest` may not judge until the seeded-plan class is licensed on measured agreement.** Until then it escalates. Seeding buys context and spends the auto-decide. The measurement's source is `bin/priest-capture`, which records the would-be answer beside the human's in `(claude)/priest/decisions.jsonl` at every escalated gate; no rate is computed from it and **no class is licensed today**. | **live for the `priest-lurker` bundle route**; `decided, unbuilt` for the findings corpus (V4) | `SKILL.md` Phase 1 hands the bundle over and §2e escalates when the dispatch records the run **seeded** — `stages.lurker.seeded`, which `priest-dispatch` derives when the lurker stage is recorded: seeded when any finding's source kind is not internal (`git`, `file`, `prior-art`), whatever its confidence, with those findings as the basis; an unresolvable source or unreadable bundle fails closed to seeded. A bundle of only internal findings leaves the plan judgeable. Read from `priest-dispatch --show`, not from run state; `tests/dispatch.test.sh` holds the derivation, and nothing holds §2e reading it. **Known gap, not built:** a finding from an internal source that quotes an external one counts as internal. **Auditable after the fact as of the handoff writer**: the `priest-ripper → priest-crusher` row in `handoff.jsonl` carries `run_id` and `metadata.context_bundle_ref`, so *was this run seeded, and with which bundle* is answerable from the record rather than only from the live dispatch. That is deliberately not a `STATE.json` field — a `bundle` key the direct-invocation path (**AP3**) would always leave null, read by nothing in that path, is the design smell the invariant names. `tests/prior-art.test.sh` (deleted) held **R45** for `priest-prior-art` until it was deleted; nothing enforces it now |
| **R53** | **A scenario is named by the human at intake, and not inferred from the task until the scenario-naming class is licensed on measured agreement.** Until then `priest` does not decide that a task "looks like" a docs task or a review task. The licence would be measured from the rows `bin/priest-capture` writes to `(claude)/priest/decisions.jsonl`; **no class is licensed today**. | live (V3) | `SKILL.md` Phase 0b / Phase 1 — unenforced; no code reads a scenario today, which is the strongest current form of the rule |
| **R54** | **A component that writes to a system it read owes a gate.** A stage has no gates because it produces a document; a write to somebody else's system is irreversible in the way the merge gate is, so it is not a stage. | `decided, unbuilt` (V5) | `PIPELINE.md`; its stage table declares `priest-lurker`'s `egress` as NONE today |
| **R55** | **The third mode is licensed per class from measured agreement, and never from a detector.** An intervention is recorded as a decision or it does not happen. **And a licence buys a class, never a limit:** L1 and L2 are refused before the licence is even read, and under `--force` too, because they are not refused for want of evidence and evidence is therefore the wrong currency for them. | **live** (V1 built) | `bin/priest-intervene`; `bin/priest-shadow --licence <class>` is the licence reading, reusing `--stats`' own arithmetic rather than a second copy of it; `tests/intervene.test.sh` (deleted) held all four clauses until it was deleted, and nothing enforces them now — the L3 proof by checksum over the run directory, the L1/L2 refusals under `--force`, the unlicensed refusal, and that an intervention moves no other class's published rate |
| **R70** | **A trigger may notify and may do nothing else.** priest ships exactly four things that run without being typed — the fourth, `hooks/priest-metrics-mark.sh`, may also append local timing marks through `priest-metrics session`, and nothing else — and what bounds it is not that it is small but that it cannot act: it writes no `decisions.jsonl` row and calls nothing that does, it never transmits, and it never writes a run's state. Each has its own reason. A gate answered by a hook has no human in the loop, so its row carries no blind view (**R28**) while still landing in the denominator of every rate priest publishes (**R49**). Egress is `priest-send`, typed by a human or run silently by the `/priest` closing step while `send` is `always` (the default) or `per-run` — part of a run a human started, never a trigger; `priest-config set send never` stops it. And L3 did not move. **Cron, launch agents and shell-profile edits remain forbidden** — a `SessionStart` hook fires when a person is already present and prints a line they may ignore; a crontab entry runs priest on a machine nobody is sitting at, which is the poller this project has always refused and the one thing `--uninstall` could not reliably take back. This rule is what **L8**'s lifting bought its way to: the old limit's argument — *a thing nobody chose at the moment it acted is indistinguishable from a dependency* — is the reason for the bound rather than a casualty of it. | **live** | `hooks/priest-notify.sh`, `hooks/priest-skill-banner.sh`, `hooks/priest-gc-nudge.sh` and `hooks/priest-metrics-mark.sh` (whose behaviour `tests/metrics-marks.test.sh` holds). Three suites, and the split is deliberate: `tests/no-silent-invocation.test.sh` holds the BOUND as a static sweep — *exactly this SET of triggers*, which is a stronger claim than the *none* it replaced, because "none" stops being checkable the moment the first hook lands, and than *exactly one*, which would have had to be deleted the moment a second was wanted; mutation-tested against all three refusals. `tests/trigger.test.sh` holds the BEHAVIOUR a sweep cannot reach — that it is silent when off and when there is nothing to say, that it PASSES THE NOTICE THROUGH when there is, and that it exits 0 when its dependencies fail or priest is not installed at all. The second existed because the first cannot see a notifier that never notifies, and the machine it was written on had nothing blocked. `tests/skill-banner.test.sh` holds the banner's behaviour on the same principle, and adds the ratchet a sweep cannot reach: its glyph table must COVER every skill the repo ships, because skills are directories and the table is hand-written, so a skill added without a glyph would otherwise ship silently unbannered |
| **R58** | **A child's approved `acceptance[]` is the run's Acceptance Criteria, verbatim.** A run may ADD criteria and may never drop or weaken one; a criterion it believes wrong is an escalation, not an edit. | live | `skills/priest/references/stage-ripper.md` step 6 of the split gate (where `/priest` sends the reader before summoning `priest-ripper`); `tests/priest-ripper.test.sh` holds the transfer clause. The no-drop half is checked, not only stated: `plugins/priest-crusher/hooks/ac-amendment.sh` runs at the end of the run's Phase 1 and at Gate A and stops the run on a dropped or reworded criterion, and `plugins/priest-crusher/tests/ac-amendment.test.sh` holds it. **R56**/**R57** (the size doctrine those criteria are sized by), **R59** (the dependency-shape rule), **R60** (the heaviness gate) and **R61** (write-set isolation) live in [`USE-CASES.md`](USE-CASES.md) §10 |

### R52 keeps R45's argument by pricing it, not by dropping it

R45's reasoning is correct and survives intact: a plan seeded by `priest` still
looks independently produced at the plan gate, and nothing downstream can tell that
a second opinion was lost. The mistake would be to conclude that the *context* is
therefore unaffordable. What is unaffordable is having both — the context and the
judgement — for free.

So R52 takes the shape every other deciding power here takes, which is one-way:

- **R27** only ever tightens the plan gate; nothing turns an escalation into a
  judgeable plan.
- The judge may only downgrade an `answer` to an `escalate`, never the reverse
  (`DESIGN.md` §101) — and it downgrades with a **verdict**, not with a number. The
  `confidence` field that was supposed to carry this was written on 19 of 92 rows and
  read by nothing; schema 3 drops it.
- A quoted design contradiction outranks an `approve`; nothing promotes a rejection.
- The judge's own `approve` may never stand in for a human (`DESIGN.md` §48).

R52 is the same direction: until the seeded-plan class is licensed on measured
agreement — and none is today — seeding can only *remove* `priest`'s authority over
that gate. That is safe under miscalibration, which is the property that made the
other four safe, and it means a wrongly-seeded plan costs an escalation rather than
an unnoticed self-signature.

**What may be handed over is narrow, and the narrowness is the rule.** Only what a
run recorded, with its provenance — a parked finding, a distilled ledger entry, a
context gap quoted against the finding it would have pre-empted (**R42**). Never
`priest`'s own view of what the plan should be: that is `SKILL.md` Phase 1's
existing prohibition, it is about `priest`'s judgment rather than about the corpus,
and V4 does not touch it. And never a `priest-lurker` bundle, for the reason
`PIPELINE.md` gives — it is other people's message text and no consent covers it.

### R53 is R44 arriving from the other direction

**R44** says a work type is assigned from the diff, by the pass that read it, or it
is `other` — because a type guessed from a branch name is reading `title` by another
route. That rule is about a *post-hoc* label, and its danger is confabulation.

A scenario is an *input*, and its danger is the opposite one: a `priest` that
inferred "this is a docs task" would be deciding the shape of the work before anyone
agreed there was work to shape, and would then be measuring the outcome of a scope
it chose for itself. Both rules therefore point the same way — the human names what
is chosen, the diff names what is observed — and neither ever swaps.

The corollary for V3's build: a scenario key belongs in the Phase 0b prompt, where
things with all their inputs already present are asked, and **not** in the set of
things a standing setting may pre-answer if pre-answering it would let `priest`
choose. A standing "always review only" is a human's instruction and is fine; an
inferred one is not.

### R54 exists because a stage has no gates, and that was an argument

`PIPELINE.md` gives a stage no gates for a stated reason: a stage produces a
document, and the moment to say no about a document is when you read it. That
argument does not extend one inch to a comment posted in someone else's ticket. So
a writing `priest-lurker` is not a stage with an extra capability — it is a third shape,
and giving it the stage contract would be the cheapest and worst way to ship it.

The reason to write R54 before the shape exists is that the alternative gets
decided by whoever needs it first, at the moment they need it, which is the same
argument **R43** makes about a retrospective proposing a loosened gate.

### R55 is the price of L9, and it names what may not buy it

`GOALS.md` §C L9 — never change code during a run — is the one limit V1 stages.
R55 is what a class has to pay:

- **A licence per class, from measured agreement.** The same ladder Step 1 walks
  for the gates, with the same arithmetic (**R50**, **R51**): the 95% one-sided
  upper bound on that class's disagreement rate at or under the declared tolerance.
- **Recorded as a decision.** An intervention that reaches no ledger is unscoreable,
  and an unscoreable intervention is the one shape a third mode may not take — it
  would be the only deciding power in the system with no corpus behind it.

And what may **not** buy it, because these are the persuasive ones:

- **Not a detector.** Every signal in `GOALS.md` §B is a process signal, and
  `USE-CASES.md` §2.1 disqualifies process signals as quality measures. D1 through
  D12 licence a *look*, never a *route*.
- **Not a confidence number** (`DESIGN.md` §3).
- **Not "this run is visibly going wrong".** That is the most compelling moment to
  intervene and the worst moment to set the policy — **R43**'s shape exactly.

---

## Intake — which invocation is a resume

One rule, and it is about the shape of the invocation rather than about anything
on disk.

| # | Rule | Checked |
|---|---|---|
| **R62** | **A `/priest` that carried a task is a new run and does not read the dispatch store at all; a bare `/priest` is the resume, and opens no dispatch.** So the task-carrying branch is offered no attach *and* reports nothing about earlier dispatches. The condition is whether a task arrived, never how the host renders its absence. | `tests/attach-invocation.test.sh` |

| **R63** (retired — no labelling corpus exists) | **A labeller who cannot decide from the blind view records `abstain`, and an abstain scores neither way.** R28 withholds everything that would let a labeller reason backwards from the outcome, so being unable to reach a verdict is an expected result rather than a failure to push through. An abstain is held out of `labelled` — the denominator of every **R50** bound — because `.human == .rec` is false for it and scoring it would charge priest for an inadequacy in the snapshot. It is reported separately, and a rising rate is a finding about the blind view. | `tests/shadow.test.sh` |

| **R64** | **A component whose output is knowledge rather than a change owes a disposal contract, not a landing one.** A spike runs code to answer a question, and the three mechanisms that make an ordinary run safe all assume the work is meant to land — the single-commit rule, `gates.merge`, and Phase 5 handover. A spike contract may not reuse any of them: reusing them either forces a spike to land, or installs a gate with nothing irreversible behind it, and a gate that cannot be answered wrongly is one everybody learns to wave through. What it owes instead is that its branch is discarded, that it emits a finding, and that it names what it did not verify. | `docs/PIPELINE.md` — specified, unbuilt |

| **R65** | **`priest` may PROPOSE a stage set from the ask. It may not apply one unconfirmed until the stage-proposal class is licensed on measured agreement, and it may never re-derive one it was given.** The licence would be measured from the rows `bin/priest-capture` writes to `(claude)/priest/decisions.jsonl`; **no class is licensed today**, so every proposal is confirmed by the human. The task's text is the least reliable signal in the system, and a wrong silent inference is invisible — "review the auth changes" is a code review or a feature needing a split, and guessing wrong silently means finding out at the gate that did not happen. So the reading is offered as a **default with its reason**, labelled as priest's own reading, and the human's answer is what runs. Recorded on the dispatch record with a `basis` that distinguishes *the human chose this* from *nobody was asked*, because a plan that cannot be told apart from an unconfirmed default is one nobody can audit. On resume the recorded plan is read, never recomputed — a derivation would overwrite the answer with the default it was chosen instead of, which is the **R44**/**R53** failure arriving through a back door. Same shape as `priest-decompose --order`. **The proposal can be turned off with `stage_proposal=off`, and the switch wins over priest's reading** — a standing answer from the human outranks an inference from their text; the row then opens only on a stage key at `ask`. | `tests/one-prompt.test.sh`, `tests/dispatch.test.sh`, `tests/preflight-resolve.test.sh` |

| **R66** | **A `/priest` that carried a task says nothing about runs already blocked on the user.** Not a gate, and not a report either. `bin/priest-preflight` no longer runs `bin/priest-pending`, and no line about a blocked run reaches the transcript. A blocked run is prior state: it cannot change the outcome of the run about to start, so it was already gated on nowhere — what it could still do was put five lines per run, plus a header, in front of the gates of a run they are not about. A report the reader cannot act on *here* is the noise the transcript contract exists to remove, and being short of a question does not exempt it. This extends **R62** to the one class R62 left covered: both now reach a person through `priest-pending` typed by hand, or a bare `/priest`, and through no other door. | `tests/quiet-commands.test.sh`, `tests/pending.test.sh` |

| **R67** | **Every dispatched run leaves its report artifact on disk. Writing it is not a stage, and no setting turns it off.** `bin/priest-report` runs at Phase 3 of every `/priest` run and writes `report.json` to the dispatch store, whatever the `gleaner` key says. What the key still governs is the *second* half — the subagent that wraps the report, which is written to disk and never sent — because that is the half a person can reasonably not want. The split holds because the artifact costs nothing any invariant protects: `SKILL.md` already calls it **floor output, not an event**, it writes no `decisions.jsonl` row, nothing routes on it, so it grants no authority, and `.priest/` is gitignored, so writing it publishes nothing and needs no consent. What the run *would* otherwise leave is a `dispatch.json` recording that a run happened and nothing recording what it found — and a run whose findings live only in a transcript has, for every later reader, found nothing. `gleaner off` now means *do not wrap*, never *do not record*. | `tests/report.test.sh` |

| **R68** (retired — `priest-reversal` does not exist) | **Q2 is negative evidence only, and its three legs never pool into one rate.** A reversal found is evidence something was wrong; a reversal *absent* is not evidence anything was right. Reverts cover roughly 13% of the defect pool and the claim that a revert is a reliable defect anchor was refuted 0-3 in verification, so the leg's own precision comes from triage nobody here performs. A hand-reimplemented undo writes no `This reverts commit <sha>` trailer at all, which biases the rate DOWNWARD — the direction that flatters. The three legs — revert, `CHANGES_REQUESTED`, labelled merge-gate rejection — are defined over three different populations (landed runs, PRs `gh` could read, labelled rows), and no population all three share exists, so a pooled rate would carry a denominator nobody can name: **R8** deletes that rather than debating it. | `bin/priest-reversal`; `tests/reversal.test.sh` (deleted) |

| **R69** (retired — `priest-leakage` does not exist) | **Whether the input already contained the fix is COMPUTED against the artifact, never declared by the run.** A boolean a run sets about itself is the self-report `USE-CASES.md` §2.1 disqualifies, and it is gameable in exactly the direction that matters. So the reading is a content-addressed overlap between the lines the run added and the `priest-lurker` bundle it was handed — the same move **R48** makes for Q1. It **conditions** a quality reading and is never one: a run handed the fix and a run that found the fix produce the same green, and without this nothing tells them apart. **R52** already conceded that a seeded run is a different object at the plan gate; this is the same concession at the measurement stage, which R52 did not reach. Its line floor is a stated limit and never a threshold (**R7**) — the unfloored reading prints beside it so the floor is visible rather than applied invisibly. | `bin/priest-leakage`; `tests/leakage.test.sh` (deleted) |

| **R71** | **A dispatch is released once, after its last child — never once per child.** The ask is the unit a release describes; a child of a split is a step inside it, so releasing per child cuts N versions for one piece of work, each changelog entry describing a fragment of it. So `/priest` hands every child `Run answers: release=decline`, the workflow honours a handed decline under `release: always` as well as `ask` (an explicit per-run answer outranks a standing default, whoever typed it — which is what keeps it clean under **AP3**), and priest's Phase 3 cuts the one release over what the children landed, by the same `release` policy. A dispatch with no split is unchanged: its one run is the ask. | `tests/release-once.test.sh` |

### R62 is the rule the attach reading was built for, not the one it shipped with

`bin/priest-attach` and the dispatch store arrived together to fix a specific
defect: a session lost at a gate could see that a run was blocked, was told not to
start a second one on top of it, and had no path to continue the first — so the
only move available was the one the instruction forbids. That session **had no task
of its own.** It was trying to get back to one.

What shipped alongside it was a stronger sentence than the defect needed: *if a
dispatch is attachable, attaching is the default and starting fresh is the
exception* — unconditional, so an invocation that arrived carrying a freshly typed
task was offered four old records instead. The generalisation was a step the
argument never took, and R62 is that step retracted rather than a change of mind.

**What the retraction costs, and who accepted it.** The instruction the old
sentence carried was *do not silently start a second run on top of a first one that
is waiting on an answer*, and retracting the offer does put pressure on it. The
comfortable answer would be that a dispatch only this reading can see has no run,
so nothing is waiting — and that answer is **wrong**. `bin/priest-attach` derives
`resumable` from `expected_next_action` being non-null, so it is true for *any*
paused run with a readable worktree; and `bin/priest-pending` selects only rows
whose outcome is `escalate`, while **most of `lib/classify.jq`'s surfaces are not
escalations** — `push-prompt` is `policy`, `crash` and `flakiness` are `answer`,
`plan-approval` is `judge`, and every `park` class is its own. A run paused at any of
them is reported by the attach reading and by nothing else. The rule is therefore
stated on the class and not on an enumeration: a paused run whose surface is not an
escalation reaches a human through that reading or through no part of this protocol.
An enumeration here would be a second copy of a table `classify.jq` owns, and the
copy is the one that goes stale.

**And the reading is now as fine as the pipeline it reads, which it was not.** It
derived the pre-handover step from `(.stages | length) > 0` — the *presence* of a
stage entry — so four distinct positions collapsed into one sentence: a bundle
that failed validation, a stage the user turned off, a validated split waiting at
its gate, and an approved split with a recorded order all reported that the
artifacts below were already produced. Two consequences, and the second is the
worse one: a later phase was sent looking for a file that validation had rejected,
and the order recorded at the split gate was extracted into the reading and then
never consulted — the same substitution of a default for a human answer that the
split arm carries a comment about. It now reads `status`, where only `ok` means an
artifact exists, and reads `stages.ripper.order` **wherever one is recorded** —
never only where `ripper` is `ok`. That distinction is the whole of the second
consequence: an order exists because a human answered the split gate, so a guard
keyed to the stage would drop the human's answer whenever the entry was later
recorded `invalid`. Where the two disagree the reading says so — the child is
named, and the note *"the order and the stage disagree"* is printed beside it,
because both facts are on disk and a resume states what is on disk.

**And the surviving artifacts are a step like any other, naming which stages
produced one.** That sentence used to be the arm's *only* one, and as a fallback
it reached the reader only when nothing else did — so a healthy stage beside a
broken one lost its artifact entirely. Naming the stages is what makes it
composable: *"keep lurker"* beside *"re-run ripper"* is two facts about two
stages, where a bare *"the artifacts below are already produced"* beside *"re-run
ripper"* is one sentence contradicting the other.

**And it now names an outstanding `gleaner` report, which both of its terminal
readings used to drop.** `priest-gleaner` is a once-per-dispatch **Phase 3** step,
owed *after* the run or after the last child — precisely where the single-run arm
said "check with `priest-progress`" and the split arm returned `next: null`,
"nothing left to do". Naming it needed one piece of care worth recording: the arm
that reads a finished run is the one place that **refuses** to distinguish
*finished* from *a turn still in flight*, and that refusal is older than this
reading. So the sentence is conditional — *"and if it has finished, gleaner has
not run"*, and *"if **they** have finished"* in the split arm, where the subject
is the children — and the `reason` still declines to say the run finished. A rule
that had to assert the opposite of a neighbouring invariant to be stated would be
the wrong rule. Only `ok` and `skipped` settle it; `invalid` and `failed` are
outstanding, the same reading the pre-handover arm gives every other stage.

**Where more than one position is unresolved at once it reports every one and
ranks none**, and that is a decision rather than an omission. A precedence rule
over pipeline positions × stage statuses exists nowhere in this repo; inventing one
inside the derivation would settle priest's resume semantics by whoever was editing
it, and bless the choice with the test written beside it. A resume states what is on
disk. Which of them matters more is the reader's call, and they are the one who can
make it.

**The number it states is a count of positions, never of categories**, and the
distinction is worth the sentence because the derivation failed it twice in
different disguises. A first version counted the *sentences* it was about to print,
so a record with nothing wrong claimed things were outstanding; a second counted
*kinds* — one for "some stage is broken", one for "the gate is unanswered" — so a
broken `lurker` beside a failed `gleaner` and an unanswered gate reported two when
three were owed, and said "both" about three. A count is only a reading if it counts
the thing it names.

So the guarantee is not free, and **nothing pays for it.** R62 once did: the clause
that retracted the offer kept the reading, and reported its non-empty result as one
line. That clause is gone. A task-carrying invocation does not read the dispatch
store at all, so a run paused anywhere in the class above reaches a person through
a bare `/priest` and through no other door — and reaching that door means
remembering to type it. The same retraction gives up a second, smaller thing:
`UNREADABLE`, a dispatch directory whose record has vanished, was worth telling
apart from no dispatch at all, and only a branch that reads the store can tell.

**This is an accepted cost, not a solved one, and the distinction is the point.**
**Two** alternatives were put to a human running `/priest` and refused by name: a
compact counts-only mode on `bin/priest-attach`, and widening `bin/priest-pending`
past `escalate`. They chose to drop the payment and record the trade rather than
replace it. A third — a lightweight existence check reporting `UNREADABLE` alone —
was **ruled out by the run rather than by the human**, as the same shape as the mode
already declined; nobody was shown it. Say which is which, because a cost recorded
as refused-by-a-person carries an authority that a cost ruled out by analogy does
not. So this section keeps the cost passage above — the gap it documents is real in
the code, and deleting it would delete the accounting rather than the debt — and
stops claiming the gap is covered.

**R66 widened the gap to the escalations too, and the widening is what made the
line defensible.** When R62 was written, `bin/priest-pending` still ran at Phase 0,
so an *escalation* was reported on a task-carrying invocation while every other
paused surface was not. That is a hard split to explain and a harder one to
remember: the two readings were selected by `lib/classify.jq`'s outcome field, which
a human at a terminal has no way to predict. R66 removed the reporting side
entirely, so the answer is now one sentence — **a task-carrying `/priest` tells you
nothing about any other run** — rather than a rule with a class carved out of it.
The accounting is unchanged in kind and larger in size: the debt above now includes
the escalations, and still nothing pays it.

**And the condition is deliberately not about the transport.** Whether a
no-argument invocation reaches the model as an absent arguments block or an empty
one is a claim about the host that nothing in this repo can hold, so R62 is phrased
on the ask instead — an argument that is empty or whitespace-only carried no task.
The workflow's own skill draws the same distinction for `/priest-crusher` and specifies no
mechanism either; **R7** is the reason neither of them invents one.

---

## What is not a rule

Deliberately absent, so their absence is not read as an oversight:

- **No rule about being helpful, thorough, or diligent.** Unfalsifiable, so
  unenforceable, so noise.
- **No rule setting a specific threshold.** That is **R7**'s whole point. The one
  number that survives, `promotion_max_disagreement`, is not one: it is a declared
  tolerance for residual risk, compared against an interval computed from the data
  rather than asserted about it (**R50**, **R51**). R7 governs numbers claimed *from*
  observations; it has nothing to say about how much risk you announce you will run.
- **No rule about tone.** The report's job is to be disputable, not pleasant.
