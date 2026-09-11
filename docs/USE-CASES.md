# Use cases — buying autonomy without spending quality

**DRAFT — for review.** The end goal is **more autonomy at no cost to quality**.
This document states that as something checkable, names the measure that plays the
role of "quality", and specifies the mechanism without which the claim is
unfalsifiable.

**The quality constraint does not move when the goal does.**
[`VISION.md`](VISION.md) V1 makes `priest` the owner of the task, which is exactly
the pressure §2.1 exists to resist: an owner has the strongest possible motive to
call a process signal a quality signal, because process signals are the ones it can
move. **R55** therefore quotes §2.1 rather than arguing with it — the third mode is
licensed by measured agreement at a surface, never by a detector firing, and every
signal in `GOALS.md` §B is a process signal. Q1 through Q4 are unchanged, and Q1's
line-provenance separator (**R48**) is what keeps them that way.

Read [`GOALS.md`](GOALS.md) and [`DESIGN.md`](DESIGN.md) §3 first. Nothing here
loosens a route on its own; it specifies what would have to be *true* before one
ever loosens.

**Sample.** Every number below comes from **36 real `STATE.json` files across 10
clones**, read 2026-08-13; 33 carry a scoreable `effort` block. Per **R8**, no
threshold is asserted without the count printed beside it.

---

## 1. The objective, stated so it can fail

> **maximise A** (autonomy) **subject to Q** (quality) **not degrading.**

Three consequences follow immediately, and each one is a thing this repo does not
have yet:

1. **Q must be measurable from outside the run.** Every process signal a run
   produces — gate booleans, round counts, loop counts, token spend — is a signal
   `priest`'s own decisions move. Maximising A while measuring Q with those is
   Goodhart's law with extra steps: approve more plans, pass more gates, read it as
   quality. §2.
2. **Q needs a baseline, which means a control group.** "Not degrading" is a
   comparison against runs a *human* gated. A cell where `priest` answers 100% of
   the gates has no counterfactual, and its quality can never be contradicted by
   evidence again. §3.
3. **A is not one thing.** Some autonomy costs no quality risk at all, and it is
   most of what is available. Buying that first is not a shortcut, it is the
   correct order. §4.

The failure this document exists to prevent is not "priest decides something
wrong". It is **"priest decides more and more, and nothing in the system is capable
of noticing that it got worse."**

---

## 2. Q — quality, measured where `priest` cannot reach

### 2.1 What is forbidden as a quality measure

`GOALS.md` already says value is not measurable from run state, and the same logic
disqualifies most of what a run records. Explicitly out:

| Not a quality measure | Why |
|---|---|
| `gates.*.passed` | `priest` approves the plan those gates are written against |
| `gates.code_review.rounds[]`, `iteration.*` | fewer rounds is as easily *less scrutiny* as *better work* |
| `actuals.tokens_*`, `duration_min` | cost, and **R10** already forbids naming a cost proxy as value |
| `quality.*` | assembled by the run, at Phase 5, about itself |
| terminal state `done` | the loop stopping is not the work being right — **G3** |

Every one of these moves in the flattering direction when autonomy rises. That is
the definition of a metric you must not optimise against.

**Two of these rows now carry a measured size, not only an argument**, and the numbers
are sharper than the reasoning they replace. `gates.*.passed` and `test_results`: of
SWE-bench Verified patches counted as resolved, **7.8% fail the repository's own
developer tests**, and **50% (11/22) of manually confirmed-incorrect patches passed
every developer test** — running the full suite does not close it. Terminal state
`done`: **10.7%** of 1,136 passing trajectories are "lucky passes" — the right outcome
via regression cycles, blind retries or missing verification — and that rate ranges
**0.5%–23.2% across model backends**, so the bias does not cancel when two
configurations are compared against each other. Both sources, their caveats, and the
domain transfer they need are in [`RESEARCH.md`](RESEARCH.md); both measure benchmark
agents on GitHub issues rather than this pipeline, so what transfers is the
measurement-validity argument and not the rates.

This **vindicates Q4's design** — coverage of the lines the run touched, not a green
suite — and it is not enough to add a fifth signal. Q1–Q4 are unchanged.

### 2.2 The four signals that survive

| | Signal | Source | Latency | Independent of `priest`? |
|---|---|---|---|---|
| **Q1** | **Rework** — a later run modifies lines this run added | git, content-addressed | days–weeks | ✅ fully |
| **Q2** | **Human reversal** — PR changes-requested, merge-gate rejection, revert | `gh`, git, `decisions.jsonl` | days | ✅ fully — **negative evidence only**, see §6.2 |
| **Q3** | **The G7 verdict** — does the diff deliver the ask | the final review (`SKILL.md` 2h) | immediate | 🟡 same model family, fresh context — **recorded per row**, see below |
| **Q4** | **Verification floor** — `test-coverage = 2` on touched code | `dimensions[]` | immediate | ✅ — a run property, not an outcome |

**Q1 is the load-bearing one**, and it is already visible in the corpus. Seven
`cdc-*` runs in `repo-A` over eight days:

```
Aug 5   fix/re-enable-reconciliation-backstop     index.ts, scheduler/*
Aug 6   fix/cdc-gap-event-handling                cdc/consumer.ts, queue/consumer.ts, change-type.ts
Aug 12  fix/cdc-retry-chain-rearm-on-reconnect    cdc/consumer.ts             ← 2nd
Aug 13  fix/cdc-per-channel-resubscribe-liveness  cdc/consumer.ts, index.ts   ← 3rd
```

`apps/sync/src/core/cdc/consumer.ts` was touched by **four separate branches in
eight days**; `apps/sync/src/index.ts` by two. Every one of those runs passed all of
its own gates. No process metric available inside any of them says anything is wrong,
because from inside each run, nothing was.

> **Correction, from building the detector.** This paragraph said *reworked by three
> separate runs*, and the detector says otherwise: those four branches share the
> **identical** merge-base, none is an ancestor of another, and none is merged into
> `main`. They are **parallel attempts on one file**, not a chain — so by the
> separator stated immediately below, they are not rework at all. Four runs
> independently reworking the same file would be the stronger finding; four runs
> independently *attempting* it is a different one, and possibly worse. Either way
> this is no longer Q1's validation case, and the separator is what caught it.
> A file-overlap detector would have confirmed the claim and been believed.

**Q3's amber mark is now a field, not a footnote.** It used to be prose attached to
no row: every verdict inherited the same caveat whether the review was spawned
separately or produced by the dispatcher session talking to itself, and no row in
the corpus could be checked either way — for any run, ever. `reviewer_model` on the
`final-review.jsonl` row records which model produced the verdict, and
`--tally` counts the rows that carry one against the rows that do not.

This does **not** promote Q3 to a fully independent signal, and the amber stays.
Nothing inside a row can prove a spawn honoured `SKILL.md` 2h's different-model
clause; recording makes a breach **findable**, which is the difference between an
unmeasured invariant and an unmeasurable one. It is the identical argument, and the
identical limit, that `judge_model` carries for **L7** at the plan-approval gate.

**And the clause itself is a precaution, not a finding.** The evidence supports *a
model must not judge its own generation*; the step to *not the same family* is
priest's own, and cross-family versus same-family judges have been reported agreeing
at κ ≈ 0.89–0.97. So the amber on this row is about **family**, and it is a weaker
worry than the row's wording used to imply — what the fresh context already buys is
the removal of the direct self-preference path. `RESEARCH.md` carries both the source
and the two corrections.

**A field is only half of a fix, and the other half is a reader.** A recorder
nobody passes the flag to produces a corpus of nulls that reads exactly like a
corpus nobody could have audited — and nothing surfaces the difference unless some
command counts it. `judge_model` is the cautionary case: it is announced at write
time by `bin/priest-decide` and **aggregated nowhere**, so its coverage is
invisible until someone greps the store by hand. `reviewer_model` ships with
`bin/priest-final-review --tally` counting it for that reason.

No number is published here for either field. Both stores are per-dispatcher and
gitignored, so a count taken on one machine is not a claim this doc can hold
(**R8** — a number whose sample cannot be named gets deleted, not debated; **R40**
is the neighbouring rule about *promoting a cell*, and is not what this is)
— read your own, and treat a high `unaudited` count as a finding about
the process rather than about the store.

**An unaudited verdict still counts toward the Q3 rate.** It is a coverage reading
about the store, not a fourth verdict, and folding it into the numerator or
dropping it from the denominator would compute the G7 negative rate over a
silently smaller corpus — the substitution **R9**/**R11** forbid, arriving by a new
route. The tally prints the two counts above the rate for that reason: a rate read
without knowing how much of it is checkable is what the amber mark stood in for.

**Rework is not the same as decomposition**, and the separator is not a heuristic:
did the later run modify lines the earlier run *added*? That is exactly the
content-addressed attribution `gates.gate_b.passes[].fixed_lines` already performs
for `self_inflicted`, applied across runs instead of across passes. The plugin
proved the technique; `priest` reuses it and asks for no field (Rule 0 clean).

Now enforced as **R48**, and it earned the rule by disqualifying the example above.
Two caveats the first reading makes unavoidable: **most runs never land**, so 21 of
54 are not measurable and are counted rather than read as clean; and **mechanical
files dominate** — an append-only changelog or a version manifest is rewritten near
its last edit by every release, which is bookkeeping. No filename filter is applied,
because deciding which files are mechanical is a judgment; the report leads with the
file so the pattern is legible instead.

**Q4 is different in kind and belongs anyway.** It is not an outcome — it is the
observation that a run's gates *could not have failed*. A run with no test coverage
on touched code that passes self-verify, Gate A, code-review and Gate B has cleared
four gates against evidence with no failure mode. `GOALS.md`'s **G1**, **G3** and
**G4** are all void in that cell, so it is not a run whose clean record means
anything.

> **R29** — Quality is never measured from a signal `priest`'s own decisions
> influence. A quality reading assembled by the run, about the run, is a process
> reading wearing a quality label.

### 2.3 What Q cannot do

Q1 and Q2 arrive **after** the decision, by weeks in the worst case. They cannot
gate a run. They can only gate a *policy* — which is the correct granularity
anyway, and is why §5's promotion ladder is the only place autonomy ever changes.

---

## 3. The control group — the part that makes the claim falsifiable

"Autonomy did not cost quality" is a comparison between two populations:

```
Q( gates priest decided )   vs   Q( gates a human decided )   — same cohort
```

If a promoted cell is answered by `priest` every time, the right-hand side stops
being produced. From that moment the claim is not *supported* — it is
*unfalsifiable*, which is worse than unsupported, because it still reads as
evidence.

> **R30** — A promoted cell **permanently** escalates a random hold-out fraction
> (default 20%, chosen at random and never by risk). Autonomy with no control group
> is reverted, not argued about.

Three things this buys beyond the comparison, which is what makes 20% cheap rather
than a tax:

- **A genuinely blind label.** `SKILL.md` 2d requires forwarding `priest`'s
  recommendation so an escalation is answerable from a phone — which anchors the
  human, and anchoring is what **R28** exists to prevent. A hold-out escalation is
  raised *without* the recommendation, so it is the one label formed from the same
  inputs `priest` had and nothing else.
- **Drift detection on the plugin.** A cell can degrade because `priest-crusher`
  changed, not because `priest` did. The hold-out is measured under the same plugin
  version, so the comparison survives a plugin release.
- **A demotion trigger that needs no argument.** Q(auto) worse than Q(hold-out) by
  more than ε, at sufficient n, demotes the cell. Mechanical, and therefore not
  subject to **R24**'s failure mode.

**Random, not risk-weighted.** A hold-out chosen by "the ones that look riskier"
measures a different population than the one it is the control for, and would
report `priest` as better than it is on exactly the cell where that matters.

---

## 4. A — three tiers, and only one costs anything

This is the part that answers the goal directly. Autonomy is not a single dial.

| | Tier | Mechanism | Quality risk | Available in the corpus |
|---|---|---|---|---|
| **1** | **Free** | fix a *blind spot* — `priest` could always have answered correctly and merely could not read the signal | **none** | 3 undecomposable disclaimers (§5.2) |
| **2** | **Cheap** | remove the gate entirely — a standing policy on a **reversible** surface. No decision is made, so none can be made wrong | **none**, bounded by reversibility | `push` on 28 pr-landing runs; docs + release asks |
| **3** | **Expensive** | promote a judgment cell — `priest` decides where a human used to | **real** — requires §3's hold-out and §2's Q | 17 of 33 plan gates at grade G0/G1 |

**Most of the available autonomy is in tiers 1 and 2, and neither trades quality.**
Tier 2 feels like cheating and is not: a gate never presented cannot be answered
wrong. Reversibility is the entire bound, which is why the merge gate has no policy
key and never will (**L1**) — that boundary is already correct and this document
does not touch it.

Because the tiers are different in kind, the metric must not add them up:

> **R31** — Autonomy is reported split — **gates avoided** (tiers 1–2) versus
> **gates decided** (tier 3). One number hides which kind was bought, and they have
> opposite risk profiles.

### 4.1 The constitutional floor

Some contact never goes away, and knowing its size stops the floor from reading as
failure. Measured across 36 runs:

```
merge gate required          2
clarify forwarded pending    0
unresolved INCONCLUSIVE AC   1
runs with ANY of the above   3 of 36  =  8%
```

**8% is the target, not 0%.** A report that shows human contact falling below the
constitutional floor is reporting a bug — something delegable was delegated that
should not have been.

---

## 5. Ranking the expensive tier

Tier 3 is the only one that needs a queue, because it is the only one where the
order changes the risk taken.

### 5.1 Cause — why did this escalate?

Stamped when the escalation is raised, never reconstructed afterwards.

| Cause | Meaning | Fixed by | Tier |
|---|---|---|---|
| **constitutional** | never delegable — **L1**/**L2** | nothing, ever | — |
| **blind** | `priest` could not *read* the signal | a better read | 1 (free) |
| **unproven** | `priest` could have answered; it has not earned it | measurement | 3 (expensive) |

Keeping these apart is load-bearing, because to the person being interrupted a
blind escalation and an unproven one are identical, and their fixes are opposite.

> **R35** — A blind escalation is never resolved by promotion. It names a field;
> the fix is a read. Granting autonomy to cover a blind spot buys the appearance of
> coverage with none of the evidence.

> **R34** — Cause is stamped at the moment the escalation is raised. A cause
> assigned later is the escalation explaining itself after seeing the outcome.

### 5.2 The blind spots that exist today

`phase-1-preamble.md:508` specifies one shape for the disclaimer record. Across 33
runs it arrives as **four**:

| Shape | n | `clause_disclaimer` today |
|---|---|---|
| `dimensions[]` + `triggers[]` | 16 | fires ✅ |
| `triggers[]` only | 1 | fires ✅ |
| `result: "required…"`, no triggers, no dimensions | **3** | **silent** ❌ |
| `result: "not-required"` | 10 | correctly quiet ✅ |
| entry absent | 3 | caught by `plan_assembled` ✅ |

**Re-measured over 60 runs** (the frozen corpus at `~/.claude/priest/corpus`,
`20260821T053555Z`). The table above is kept as written — it is the reading the
ladder below was designed from, and overwriting it would hide that the shape mix
is stable while the counts are not:

| Shape | n /60 | rung | after the ladder |
|---|---|---|---|
| `dimensions[]` present | 26 | 1 | fires ✅ |
| `triggers[]` only | 1 | 2 | fires ✅ |
| `result: "required…"`, neither | **5** | **3** | **fires ✅ — was silent** |
| `result: "not-required"` | 20 | 4 | correctly quiet ✅ |
| entry absent | 8 | 5 | `plan_assembled` owns it ✅ |

**H1 for this field: 47/52 → 52/52** (90.3% → 100%), denominator per §6.3 being
runs that wrote the field. The ladder is implemented as `disclaimer_rung` in
`lib/classify.jq`; the standing readings and the commands that
reproduce them live in [`BLIND-SPOTS.md`](BLIND-SPOTS.md) §1.

The third row is a measured fail-open: the rule reads `(.triggers // []) | length`,
so a run that declared a disclaimer **required** and recorded why in the `result`
string is judged by `priest` alone. One of the three is
`repo-C fix/payload-hostname-resolution`, whose result reads
`"required (external-integration=2, production-blast=2)"` — two dimensions at
maximum, including the one covering auth, payments, data integrity and
multi-tenancy.

Neither backstop catches it, and neither catches anything else either:

```
clause_heavy fires on runs clause_disclaimer misses : 0
clause_merge fires on runs clause_disclaimer misses : 0
```

> **Corrected over 60 runs.** The first line is **1**, not 0:
> `016 fix/hero-full-side-image-quality` is heavy-tier and bare-`required`, so
> `clause_heavy` catches exactly the run `clause_disclaimer` misses. The claim
> below that both backstops "insure against nothing today" was true of the 33-run
> sample and is not true of the 60. `clause_merge` remains 0.
>
> ```
> clause_heavy fires on runs clause_disclaimer misses : 1
> clause_merge fires on runs clause_disclaimer misses : 0
> ```
>
> Two of the five bare-`required` runs were being judged by `priest` alone
> (`001`, `048`); `006` and `039` already escalated via the fail-closed
> `phase1-preapproval` branch, because their own state does not prove plan
> assembly. So closing this reads **5 runs newly decomposable, 2 newly escalated**
> — the readability gap is wider than the routing gap, and conflating the two
> overstates the fix. Reproduce both from
> [`BLIND-SPOTS.md`](BLIND-SPOTS.md) §1.

Both are subsumed by construction: a disclaimer is REQUIRED when `tier == "heavy"`
**or** `risk >= 5` **or** any dimension is 2 (`phase-1-preamble.md:488`), while
`risk_gate_threshold` defaults to `6` (`settings.sh:94`) and heavy means
`max(D,R) >= 6`. Keep them — they are cheap insurance against a run that fails to
write its own disclaimer — but they insure against nothing today, because the
failure they would need to catch is precisely the one they miss.

The read becomes a ladder, and its last rung is the fix:

```
1. dimensions[] non-empty     → normalise; an unknown name ⇒ escalate      (16)
2. triggers[] non-empty       → declared, dimensions unknown ⇒ escalate     (1)
3. result matches ^required   → declared, dimensions unknown ⇒ escalate     (3)   ← the fix
4. result == "not-required"   → clean                                      (10)
5. no entry                   → plan not assembled; upstream branch owns it  (3)
```

> **R36** — A risk declaration `priest` cannot decompose escalates. "The run said a
> disclaimer was required and did not say why" is the least safe reading available,
> not a missing value to default past.

**The dimension vocabulary is unnormalised** — written by a model, so it clusters
rather than enumerates. Observed, lowercased:

```
9x external integration   6x test coverage    5x production blast
3x tier                   1x reversibility    1x reversibility(data)
1x reversibility/rollback 1x rollback         1x test-coverage
1x difficulty/breadth     1x reversibility-residue(additive column)
```

Four canonical dimensions, plus a `tier`/`difficulty` pseudo-dimension that merely
restates `effort.tier`. Normalisation is an **alias table** whose **fall-through is
the point**: anything unrecognised escalates. `reversibility-residue(additive
column)` is why — a name that looks like a dimension and is not one is exactly
where guessing is worst.

> **Why an alias table and not the substring map this paragraph first specified.**
> Building it exposed the wording as self-defeating: a substring test for
> `reversibility` **matches** `reversibility-residue(additive column)`, so the
> literal reading resolves the one string named here as the case that must fall
> through. Exact lookup — after lowercasing, one trailing-parenthetical strip and
> whitespace collapse — resolves `Reversibility(data)` and
> `test coverage of touched code` while leaving the residue `unknown`. Measured on
> the 60-run corpus: 13 of the 14 lowercased spellings resolve, 1 falls through,
> and the one that falls through is the right one. Decided by the human at the
> plan gate rather than by the run that found it, since it changes a definition
> this document owns. Implementation: `dimension_canonical` in
> `lib/classify.jq`; standing count in
> [`BLIND-SPOTS.md`](BLIND-SPOTS.md) §2.

### 5.3 Grade — how unproven cells are ranked

The grade does not decide anything. It is the queue order for tier 3, and the
disqualifier for cells that never enter the queue at all.

Computed **max-of-axes**, following the reversibility × blast-radius × stakes
grading the agent-safety literature converged on. The highest axis sets the grade;
an average lets two moderate risks cancel a severe one, which is the same
arithmetic **R5** forbids in the report.

| Grade | Set by | Promotable? | n | % |
|---|---|---|---|---|
| **G0** | no disclaimer, tier ≤ standard, risk ≤ 2 | yes — first in the queue | 11 | 33% |
| **G1** | tier heavy, or risk 3–4, no dimension at 2 | yes — after G0 | 6 | 18% |
| **G2** | `external-integration` or `test-coverage` at 2 | **no** | 6 | 18% |
| **G3** | `reversibility` or `production-blast` at 2; risk ≥ threshold; or an undecomposable declaration | **never** | 10 | 30% |

Escalate 16 / judge 17 on n=33 — the same split the current rule produces (18/16).
That is deliberate. This is not a stricter rule, it is a **legible** one: it catches
the three fail-opens, and every escalation now names the axis that caused it.

> **R37** — The grade is the maximum over axes. No clause may average, sum, or
> offset one axis against another.

**Why `test-coverage = 2` disqualifies (G2).** It does not make the change riskier;
it makes the run's own gates meaningless — Q4. Promoting a cell whose runs cannot
produce a failing gate is promoting on evidence that cannot exist.

**Why `reversibility` and `production-blast` disqualify permanently (G3).** They
are the two axes where a wrong answer cannot be walked back by the person who would
have caught it. Same argument as **L1**, one gate earlier, same treatment: not a
later step, never.

### 5.4 Feedback latency — the second disqualifier

n is small (36 runs, 6 dispatched), so power to detect a Q regression is poor. The
standard response is "promote the lowest-risk cells". The better response is
**promote where the quality signal arrives fastest**.

A docs or config change's Q1 is knowable in days. An external-integration change's
may not surface for a quarter — so promoting it means running blind between
promotion reviews no matter how low its risk reads. Latency is an axis independent
of risk, and it happens to correlate with reversibility, which is why the G3
dimensions are disqualified twice rather than once.

> **R32** — A cell is promotable only if its quality signal arrives faster than the
> interval at which promotion is reviewed. Otherwise the system is flying blind
> between reviews and calling it evidence.

### 5.5 Cohorts — the unit a promotion applies to

```
cohort = type × domain × tier × risk-band
```

| Axis | Values | From | Available |
|---|---|---|---|
| `type` | feat · fix · chore · docs · refactor · deps · cleanup | branch prefix — the plugin's own vocabulary (`settings.sh:126-132`) | 36/36 |
| `domain` | repo-defined | `git diff --name-only <base>`, at analysis | 🟡 unbuilt |
| `tier` | light · standard · heavy | `effort.tier` | 33/36 |
| `risk-band` | 0–2 · 3–4 · 5+ | `effort.risk` | 34/36 |

Observed: `fix 21 · chore 5 · feat 5 · feature 3 · cleanup 1 · docs 1` —
**`feat` and `feature` are one type spelled two ways**, so normalise on read or the
cohort halves and neither half reaches n. And **58% of the corpus is `fix`**, so any
aggregate agreement number is really a statement about fixes.

`domain` is **not** derivable from state: `gates.code_review.rounds[].files` looks
right and is populated on 2 of 33 runs. It comes from the diff at analysis time, or
it is reported `null`.

**So the operative cohort today is three axes, not four, and the formula above has
to be read that way.** `bin/priest-retro` writes `domain: null` on every row — 58 of
58 on the development corpus — and renders it as *not derivable from state* rather
than as *not recorded*, so no reader mistakes an unbuilt axis for a lost value. The
promotion unit in force is therefore `type × tier × risk-band`.

That direction is the safe one and it is worth saying which way it cuts. A missing
axis makes cells **coarser**, not finer: runs that a `domain` split would separate
are pooled, so n per cell is larger and a promotion is licensed by a *broader*
sample than §5.5's formula describes. The cost is specificity — a cell promoted
today says nothing about which part of a codebase it was promoted for, and a domain
where `priest` is consistently wrong is invisible inside a cell where it is
consistently right. **R40** still applies unchanged: the promotion records the
sample that justified it, and that sample is a three-axis cell.

The axis stays specified rather than deleted because the derivation is known and
cheap — `git diff --name-only <base>` at analysis time — and deleting it would make
the eventual split look like new scope instead of a gap being closed.

`tier` is a **lossy bucketing** of `max(effort.difficulty, effort.risk)`, which the
plugin derives as `0-2 light, 3-5 standard, 6-8 heavy`. It is kept as the cohort axis
rather than the finer scale for the reason §10.3 gives: an axis with more values
multiplies the cells and divides the per-cohort n. What one unit of that axis *is* —
and why the answer is not more tiers — is **§10**.

> **R38** — A cohort axis never routes. `type` and `domain` may gate the
> *promotion* of a cell; they may not be read at a gate. `CONTRACT.md`'s rule
> against branching on `title` and `classify.jq`'s structured-state-only rule are
> both load-bearing here.

> **R40** — A cell moves one step at a time, in one cohort at a time, and the
> promotion records the sample that justified it. A promotion with no recorded n is
> reverted, not debated.

---

## 6. Metrics

### 6.1 Autonomy

| # | Metric | Definition | Today |
|---|---|---|---|
| **A1** | **Gates avoided** | gates never presented, via policy or a closed blind spot | unmeasured |
| **A2** | **Gates decided** | gates presented and answered by `priest` | unmeasured |
| **A3** | **Human contact rate** | runs with ≥1 escalation ÷ runs | unmeasured; floor **8%** |

### 6.2 Quality — the constraint

| # | Metric | Definition | Today |
|---|---|---|---|
| **Q1** | **Rework rate** | runs whose added lines a later change modified | **built** — `bin/priest-rework`. **16/45 = 35%**, 95% CI [21.9%, 51.2%], of runs that landed; 17 of 62 not measurable (never landed). Latency observed 0–12.1 days, median 4. Sample named below |
| **Q2** | **Reversal rate** | three legs over three denominators — see below | **built** — `bin/priest-reversal`. No baseline published: read your own, and read it as negative evidence only |
| **Q3** | **G7 negative rate** | final reviews finding the diff does not deliver the ask | **built** — `bin/priest-final-review --tally`. Baseline **n=0**: no verdict has ever been persisted. Not `0%` — see below |
| **Q4** | **Void-floor rate** | runs with `test-coverage = 2` ÷ runs | **built** — `bin/priest-void-floor`. **10/45 measurable = 22%**, readability **45/59 = 76%**. Sample named below |
| **ΔQ** | **The constraint itself** | Q(auto) − Q(hold-out), per cell | requires §3 |

**The three baselines, with the samples they rest on (R40 — a promotion with no
recorded n is reverted, not debated).** All three are commands now, so the numbers
below are reproducible rather than recalled. The clones are labelled `repo-A…L`
here: the readings are taken over real client checkouts, and the clone's name is
not the measurement.

**Q1 — 16/45 = 35%, 95% CI [21.9%, 51.2%]**, over the 12 clones the frozen corpus
index names, 62 runs seen. **The interval is 29 points wide and is now printed by
`bin/priest-rework` beside the rate (R51)**: `35%` on its own reads as a precision
45 runs cannot carry, and the span is wider than any difference anyone would act
on. Resolved by `direct` ×22, `squash` ×14, `merge` ×9. The earlier reading of
11/33 stands as what it was — a smaller clone set — and the two are not a trend
(**R12**); the rate moved 33% → 35% while the denominator grew by 12, which is what
a stable rate looks like on a growing sample.

**Reproducing it — and the one baseline the freeze does not protect.** Q1 is the
exception to `--corpus`, by construction rather than by omission: it is
content-addressed through `git blame` of the parent commit (**R48**), so it needs
the *live clones*, not frozen state. `bin/priest-rework` therefore has no
`--corpus` flag, and the invocation is `--repo <clone>` repeated over the twelve
clones the frozen index's repo column names:

```
awk -F'\t' 'NR>1{print $2}' ~/.claude/priest/corpus/meta/index-20260821T053555Z.tsv | sort -u
```

The consequence is worth stating rather than discovering: the freeze was taken
because `priest-crusher-gc` reclaims the worktrees the originals live in, and it
rescues **Q4 but not Q1**. Every reclaimed worktree removes a run from Q1's
denominator permanently, and the rate over the survivors is not the rate over the
corpus — pruning is not random with respect to outcome. A Q1 reading over a
partial clone set must say which clones it saw; `35%` over four of them is a
different claim wearing the same number.

**Q1 IS NOT COMPARABLE TO ANY PUBLISHED CHURN BASELINE, and the reason is the
unit rather than the method.** Rework as a quality signal is established in the
industry as *code churn*, and the published series measures the **percentage of
lines** revised within a **two-week window** — GitClear reports 3.3% pre-AI rising
to 5.7% (2024) and 7.1% (2025). Q1 measures the **percentage of runs** whose added
lines were **ever** touched again, with no time box and a run denominator. Those
are three differences at once (unit, window, denominator), so `35%` may not be read
against `7.1%` in either direction — the numbers are not large and small versions
of the same quantity.

This is a stated limit rather than a defect to be patched over. Re-uniting Q1 to
lines-within-a-window would make it comparable, and would also **invalidate the
baseline this section publishes and `tests/rework.test.sh` binds** — a different
measurement needs a fresh reading over the twelve clones, not a re-labelled old
one. Until someone takes that reading, the honest statement is that Q1 is a valid
*internal* signal, tracked against its own history (**R7/R8**), and carries no
external comparand. Whoever does re-unit it should keep both: the run-level rate
is what an escalation policy can act on, and the line-level rate is what an
outside baseline can be read against.

*Validated by reproducing the `cdc` cluster, which is the one case §2.2 named and
then disqualified — and that disqualification is the validation, not an obstacle to
it.* Run against `fix/cdc-gap-event-handling` the detector reports `rework rate :
n/a — no run has landed on a default branch`, `1 run(s) seen, 0 measurable`,
`not-landed (no-landed-commit)`, and its own `NOT CHECKED` section names the case:
*"Unmerged parallel branches touching one file are the case USE-CASES 2.2 named as
the validation target, and by its own separator they are not rework."* That agrees
with §2.2's correction above — the four `cdc` branches share one merge-base, none is
an ancestor of another, none is merged — so the detector declines exactly the
example a file-overlap detector would have confirmed and been believed on.

This is **R21** discharged rather than asserted: the rule requires a detector be
validated against a real run's state before it is trusted, and its sharpened form
says *"the command ran without error" is not validation* — the reading above is a
real value out of a real state file with the number seen. R21 exists because four
detectors passed their fixtures while reading a field that could not answer the
question; a fixture asserting the same wrong path the reader used proves nothing.

*The mechanical-file caveat §2.2 predicted is now visible in the data, and it
dominates.* The four most-reworked files are all bookkeeping: `release-notes.json`
(6×), `marketplace.json` (5×), `plugin.json` (5×) and `README.md` (5×) — 21 of the
42 file-level hits, all in `priest-crusher-plugin`, all rewritten near their last edit by
every release. Strip them and the signal is a long tail of single hits. No filename
filter is applied, because deciding which files are mechanical is a judgment; the
report leads with the file so the pattern stays legible instead. Two of ours are in
that tail on their own merits — `bin/priest-send` and `skills/priest/SKILL.md`, each
reworked once.

**Q2 — built, and deliberately published with no baseline.** `bin/priest-reversal`
is the collector this table waited on: Q2 was one of only two signals §2.2 marks as
*fully* independent of `priest`, and it was the only one of the four with nothing
collecting it — a row in a table reads as though it were being watched.

**Read it as negative evidence only.** Reverts cover roughly **13%** of the defect
pool, and the claim that a revert is a reliable defect anchor was **refuted 0-3** in
verification ([`RESEARCH.md`](RESEARCH.md), "Reverts are not a defect anchor"); the
precision reported for revert-based labelling comes from added message and LLM triage
rather than from the bare fact of a revert. So a reversal found is evidence something
was wrong, and a reversal **absent is not evidence anything was right**. The command
prints that above its own numbers, because a 0% on a quality page reads as a pass
otherwise.

**Three legs, three denominators, never pooled**, because there is no population all
three are defined over and a rate whose denominator cannot be named is one **R8**
deletes rather than debates:

| leg | denominator | what it misses |
|---|---|---|
| revert | runs whose work landed on the default branch | a revert with no `This reverts commit <sha>` trailer — a hand-reimplemented undo is invisible, and the bias is **downward** |
| changes-requested | runs whose PR review `gh` could actually read | a review comment that asked for changes without the `CHANGES_REQUESTED` state; and every run `gh` could not reach, which is counted unmeasurable rather than clean |
| merge-gate rejection | **labelled** merge-gate rows in `decisions.jsonl` | every unlabelled row — unscored, not clean. `bin/priest-label` is what fills it, which makes this leg share Step 1's bottleneck |

**A revert that was itself reverted is counted apart**, as a re-land. Calling that run
reverted overstates the finding; dropping it hides that the first attempt failed.

No number is published here. Both git corpora are per-clone and `decisions.jsonl` is
per-dispatcher and gitignored, so a count taken on one machine is not a claim this doc
can hold (**R8**) — run it against your own clones.

**Q3 — n=0, and this is the honest baseline rather than a shortfall of one.** The
instrument exists and its corpus is empty: before `bin/priest-final-review` the
verdict reached only `priest-send --final-review` as a free-text argument, so
nothing was ever stored and there is no history to backfill. The tally prints
`not reported` and says the corpus is empty. **It deliberately does not print
`0%`** — zero would claim every review found the diff delivered, which is a
measured negative asserted from an absence, the substitution **R9**/**R11** forbid.
The first real reading arrives one dispatched run at a time, exactly as `--stats`
does for the labelling corpus, and for the same reason: only a driven run produces
the row.

The tally also prints an **independence coverage** pair — `reviewer recorded` and
`unaudited` — above the rate. Those are counts, never a share: the reading the
`reviewer_model` field supports is null-vs-not-null per row, and a percentage there
would invite the **R8** floor and an interval for a quantity that is not an outcome
rate. Neither count touches Q3's arithmetic; §2.2 says why.

**Q4 — 10/45 measurable = 22%**, over the frozen 60-run corpus (`20260821T053555Z`),
59 runs after collapsing the one branch that owns several state files. The closed
population is `decomposable 25 · undecomposable 7 · clean 20 · no-entry 7 = 59`.
Readability **45/59 = 76%**, published because a Q4 rate over a partly unreadable
population is a different claim from the same rate over a readable one (**R39**).
The ten void-floor runs are named in the command's own output; five carry
`test-coverage` alone and five pair it with `external-integration`,
`production-blast` or `reversibility` — so half of the void-floor cell is also
disqualified from promotion on a second axis (§5.3's G2 and G3).

*This supersedes the hand sweep, and agrees with it.* §6.2 previously carried
Reproduce with `bin/priest-void-floor --corpus ~/.claude/priest/corpus/state` —
`--corpus`, never `--repo`. The `--repo` form reads whatever clones are on disk
today and answers a different question; run over an arbitrary subset it returns a
plausible number with no sign that the population changed, which is exactly how a
correct baseline gets mistaken for a rotted one.

Earlier reading: `7 of 33 = 21%` from a one-off jq pass; the command reads 22% on a larger and
differently-scoped sample. The agreement is worth stating because the two
denominators are not the same quantity: the hand sweep divided by *runs*, the
command divides by *measurable* runs and counts the other 14 rather than reading
them as clean.

### 6.3 Instrument health — whether any of the above exists

| # | Metric | Definition | Today |
|---|---|---|---|
| **H0a** | **Ledger capture** | in-vocabulary `dispatcher-*` entries priest also logged ÷ those entries | reported per run by `priest-analyze`; **0 / 18** at the last corpus read |
| **H0b** | **Ledger disclosure** | decisions priest logged that the run also discloses ÷ decisions priest logged | reported per run; **n/a** — no `act`-mode row on record yet |
| **H1** | **Readability** | per routed field, runs writing it in the expected shape | disclaimer **30/33 = 91%** |
| **H2** | **Cause mix** | constitutional / blind / unproven | unmeasured |
| **H3** | **Hold-out integrity** | hold-out escalations actually raised ÷ expected | n/a until §3 |

**H0 was one number and had to become two** (**R46**). The definition above used
to read *rows in `decisions.jsonl` ÷ `dispatcher-* entries`*, and that ratio is
wrong in a way that shows: the two ledgers describe different populations — an
escalation, a park and a held push are all decisions that never resume a run, so
they cannot appear in the denominator — and it read **above 100%** on ordinary
runs. The split is not a refinement of the same reading; a capture miss and a
disclosure miss have opposite fixes, and one averaged number has none. `RULES.md`
R46 carries the settlement and the three excluded buckets.

**H0a is the meta-metric, and it reads zero.** Six runs in the corpus were driven by
`priest` and carry **18 `dispatcher-*` assumptions**; `decisions.jsonl` holds 5
rows, none with a verdict, none labelled. `SKILL.md` 2f was written to fix exactly
this, and cites a run that decided at eight surfaces and logged none — that run is
`fix/payload-hostname-resolution`, still in the corpus with 8 dispatcher entries.
The fix exists as prose. The capture rate is still zero.

Every other metric on this page is `unmeasured` *because* H0a is zero. What changed
is that it is now a **reading** rather than an assertion — `priest-analyze` prints
it per run, so the next dispatched run either moves it or shows exactly which
surface lost the row.

The dispatcher kinds are also freeform — `dispatcher-judgment-call-1`,
`dispatcher-commit-reference`, `dispatcher-state-write-correction` — none of which
is a surface name. So even the run-side ledger cannot be sliced by surface.

> **R33** — Every decision, **including every escalation**, records the answer
> `priest` would have given. An escalation with no recorded would-be answer is a
> lost measurement and is counted as one. `DESIGN.md` §5 specifies this; nothing
> implements it.

> **R39** — Every field the classifier routes on has a published readability rate.
> A rule whose field drops below 95% is reported as *degraded* before it is tuned:
> a detector that stopped firing is indistinguishable from a clean run unless
> something counts the difference.

---

## 7. Traceability — what a decision row must carry

`lib/schema/decisions.schema.json`, additive, all nullable so existing rows stay
valid:

```json
"verdict":      "approve|reject|descope|answer|escalate|park",   // now required on EVERY row
"cause":        "constitutional|blind|unproven",
"grade":        "G0|G1|G2|G3",
"grade_by":     ["the axis that set it"],
"dimensions":   ["normalised|UNKNOWN:<raw>"],
"read_path":    "dimensions|triggers|result|clean|absent",
"cohort":       { "type": "…", "domain": "…|null", "tier": "…", "risk_band": "…" },
"holdout":      true,
"rule_version": "<semver of the routing rule>"
```

`rule_version` is separate from `priest_version` for the reason `priest_version`
exists at all: rows written under one routing rule mean something different under
the next, and a rate computed across the boundary measures two rules at once.
`--stats` already special-cases pre-exception-rule plan-gate rows; this makes that
general.

`read_path` makes **H1** computable without re-reading every state file.
`grade_by` makes an escalation answerable — *"this plan declares an
external-integration risk"* rather than *"priest escalated"*. `holdout` is what
keeps the control group's rows separable from the promoted ones, without which §3
is a comment.

---

## 8. Plan

Build order lives in [`ROADMAP.md`](ROADMAP.md), under "Parallel track — buying
autonomy without spending quality (A0–A4)". The steps are **renumbered A0–A4
there**: they were written here as "Step 0–4" and that collides with the ladder
`ROADMAP.md` owns, which is a different sequence. A0–A3 add no deciding power and
are ungated; A4 is gated on `ROADMAP.md` Step 1's exit criterion.

The sequencing constraint travels with them: **polling cannot produce labels**,
because `priest-shadow` writes `snapshot: null` and **R28** makes a row without a
gate-time snapshot unscorable. That is a supply problem, not a design gap.

---

## 9. What this does not do

- **It does not raise autonomy.** Steps 0–3 are capture, reads, policy and
  instruments. The only behaviour changes are three cells escalating that used to be
  judged.
- **It cannot detect a cell where you are consistently wrong.** Agreement measures
  whether `priest` answered as you would. If a cohort's human answers are the
  problem, promotion proceeds happily. Only Q1/Q2 push back, and slowly.
- **It has no reading on `domain`**, and 2-of-33 is not a basis for one. The axis is
  specified so it can be filled in, and reported `null` until it is.
- **It does not survive the plugin dropping a field.** Every axis except surface
  reversibility is a value `priest-crusher` chooses to record, and Rule 0 forbids asking
  for one. **H1** is the instrument that would notice — not a mitigation.
- **It does not make Q fast.** Q1 and Q2 arrive in days to weeks. Nothing here gates
  a run on quality; it gates a *policy*, which is the only granularity the signal
  supports.

---

## 10. Task size — what one standard-size unit is

**This section exists because `standard-size` was a closed-vocabulary verdict with
no definition.** `already-standard-size` is an enum value in
`lib/schema/decomposition.schema.json`, a validated contradiction in
`bin/priest-decompose`, a branch in `FLOW.md`, and the first line of `priest-ripper`'s own
description — and until this section, nothing said what size it was. Ripper carried
the *unit of measure* and no *quantity*:

> `skills/priest-ripper/SKILL.md` — "Count verification boundaries, never files or line
> estimates. Three files behind one criterion is one unit; one file carrying three
> unrelated criteria is three."

That is the right currency. What follows attaches a number to it, so a size reading
can be wrong rather than merely unargued.

**Numbering note.** These rules are **R56–R57**, **R59**, **R60** and **R61**, not
in this doc's R29–R40 block — that block is exhausted (R29–R40 are all spoken for,
R33 and R34 having landed in `RULES.md`). `RULES.md` continues to own R41+ and R58;
these five live here because the definition they rest on is here, and `RULES.md`
says at its numbering note which block belongs to whom. They are one doctrine read
at four scopes: **R56/R57** size and verify a *child*, **R59** judges the *shape*
of the graph they sit in, **R60** asks whether the *parent* was heavy enough to
split at all, and **R61** asks whether the children the split produced are really
independent.

### 10.1 The definition

| | one standard-size unit |
|---|---|
| independent verification boundaries | exactly **1** |
| acceptance criteria | **1–4**, all checking that **same** boundary |
| `max(difficulty, risk)` | **3–5** |

A **verification boundary** is a place where the work can be checked on its own,
without a sibling task having landed. It is not a file, a layer, or a commit. Three
files behind one criterion is one boundary; one file carrying three unrelated
criteria is three.

> **R56** — A task is standard-size when it has exactly one independent
> verification boundary and `max(difficulty, risk)` is 3–5. `max(D,R) ≥ 6` is a
> **split failure**, not a size — the same judgement `tier=heavy` already carried,
> stated on the axis the tier is derived from. `max(D,R) ≤ 2` with a single
> criterion is a **pass-through or a merge**, never a child of a split.

R56 subsumes the older `tier=heavy` check rather than sitting beside it. The tier is
a lossy bucketing of this same axis — `plugins/priest-crusher/hooks/estimate.sh` derives it
as `0-2 light, 3-5 standard, 6-8 heavy` — so a rule stated on `max(D,R)` catches
every case the tier rule caught and the ones the bucketing hid.

### 10.2 What may not be split

The failure this prevents is the one priest-ripper already names twice and guards
everywhere except at the boundary itself: **a bad split fails green.** Each child
verifies against its own criteria and passes, while the whole is unfinished.

> **R57** — A split may never produce a child that cannot be independently
> verified, and may never move a behavioural criterion onto a child whose work is
> not behavioural. A child whose only criterion is satisfiable without changing
> behaviour — a comment, a rename, a doc line — when the parent's criterion was
> behavioural, is not a task: it is half of one, and its work belongs to the
> sibling that owns the boundary.

Three consequences, each stated because it was reachable before:

- **Never below one verification boundary.** Half a boundary is not a light task.
  It is a task that will pass without doing anything.
- **Never a non-behavioural child of a behavioural parent.** This is the concrete
  shape R57 was written for: a child that lands a comment, verifies itself green
  against a criterion a comment satisfies, and reports success while the behaviour
  the parent asked for is untouched.
- **Never along file lines when one criterion spans the files.** Already priest-ripper's
  rule; restated here because it is the same rule as the first two seen from the
  other side.

### 10.3 Why this is not more tiers

The obvious response to "three sizes is too few" is five sizes. It is the wrong
change, for two reasons this doc can measure:

- **Calibration.** `estimate.sh` states its own sample: **n=4** completed runs with
  actuals, **zero light-tier**, and both light constants extrapolated by two rules
  that disagree (0.56 for tokens, 0.34 for minutes). The project's floor for an
  automated recalibration suggestion is 10. Three tiers already have one fitted pair
  and one guessed pair; five would need five pairs from the same four runs.
- **Cohorts.** §5.5 defines `cohort = type × domain × tier × risk-band` at 33/36
  coverage. `tier` is a multiplicand: 3→5 tiers multiplies the cells by 1.67 and
  divides per-cohort n by the same factor, degrading every baseline this doc
  publishes.

The granularity is therefore taken from the axis that already exists — `max(D,R)`
on 0–8, nine levels where the tier kept three — and the tier stays a **reporting
label**. This adds no fitted constant: the interpolation agrees with the current
tables at the bucket centres and only reads between them.

**One cap is deliberately excluded.** `lb_gate_b_cap` stays a step function of
tier. Its `light = 1` is an argued decision with a measurement behind it, not a
point on a curve — `hooks/lib/loop-budget.sh` records that "Gate B's first pass
found in one pass what six Phase-4 rounds had missed" and that one pass rather than
two is because "the tier exists to be the fast path and a second pass would buy far
less than the first". Interpolating it would overwrite a reasoned step with
arithmetic. The **review/fix round cap** interpolates; the **independent-look count**
does not.

### 10.4 Dependencies — a serial chain is not a split

A dependency edge is not a neutral field. It is the split conceding that it did not
fully separate the work, and §10.1 asks each child for **exactly one independent
verification boundary**. When t2 cannot be checked until t1 lands, the split bought
no parallelism, added coordination, and opened a green-failure path: t1 lands wrong,
t2 verifies green against a wrong foundation.

**The measurement is waves against tasks, never the edge count.** `priest-decompose
--order` already derives execution waves by Kahn's algorithm, and a wave is a
parallel set. Two shapes make the point, and the *worse* one has fewer edges:

```
2 tasks, 2 waves, width 1          4 tasks, 2 waves, width 3
  wave 1  t1 token bucket lib        wave 1  t1 token bucket lib
  wave 2  t2 middleware using it     wave 2  t2 middleware using it
                                             t3 admin bypass
ONE edge. Bought nothing.                    t4 metrics
                                    THREE edges. Bought three parallel children.
```

So a rule keyed to *has dependencies* would refuse the good decomposition and accept
nothing better. The shape that proves the split was cosmetic is the **fully serial
chain**: every child gated on the previous one, width 1 throughout.

> **R59** — A decomposition of two or more tasks whose wave count equals its task
> count is refused. Zero parallelism means the ask was **sequenced, not split** —
> a work plan for one task wearing a split's verdict. **There is no exception.**
> The size escape this rule used to carry — a per-chain justification asserting the
> merged task would breach the standard-size band — was made redundant by **R60**
> below, which asks that same question of the *parent* and makes it the entry
> condition for splitting at all. Every split that reaches this rule has already
> cleared it, so the exception could not fail; an escape hatch nothing can fail is
> a second copy of a threshold, and two copies of one number drift apart.

**The rule punishes the shape, never the disclosure, and that asymmetry is the whole
design.** `depends_on` is load-bearing — a child whose dependency has not landed does
not start, whatever order the human chose, so the graph is the floor under that
choice. A rule that penalised *declaring* an edge would make omitting one the
cheapest way to pass the gate, and the omission is silent: the run then starts a
child on an unbuilt foundation and nothing downstream knows. That is the same
metric-corruption this doc refuses everywhere else — it is why `n=0` is reported as
`n=0` and why counts are printed rather than asserted. Hub-and-spoke is legal at any
edge count. Only width 1 across the whole graph is refused.

**What survives the deletion is the asymmetry, not the escape.** A heavy ask can
still be *sequenced* rather than split, and R60 cannot see that — it reads a single
number about the parent and knows nothing about the shape the children were given.
So this rule keeps its whole job on the shape and gives up only the arm that had
stopped being reachable.

### 10.5 Heaviness — only a heavy ask is split

**§10.1 said what one standard-size unit is, and nothing asked whether the ask was
more than one.** `already-standard-size` and `split-needed` were a closed vocabulary
with a required `reason` and no quantity: the verdict was an argument, and the gate's
only recourse was to find the argument unconvincing. Splitting is not free — every
child is another run, another plan gate, another review loop — so a decompositor with
no floor drifts toward splitting, which is the failure mode §10.2 already names from
the inside.

**The measurement is `max(difficulty, risk)` scored on the ask AS ONE TASK**, on the
plugin's own rubric (`plugins/priest-crusher/skills/priest-crusher/SKILL.md` — four additive 0/1/2
dimensions per axis), recorded as `assessment.merged_max_dr`.

> **R60** — A decomposition records `assessment.merged_max_dr`: the
> `max(difficulty, risk)` the whole ask would carry as a single task. The verdict is
> **derived** from it, not asserted beside it: `>= 6` is a split failure as one task
> (**R56**) and the ask is heavy, so `split-needed`; `<= 5` is one standard-size unit,
> so `already-standard-size`. `priest-decompose` refuses both contradictions, and
> refuses an absent, non-integer or out-of-range value — a verdict derived from a
> field that is not there is a size claim nobody at the gate can check.

**What it is measured against.** Over the 13 decompositions in this clone's dispatch
store: 7 were pass-throughs whose entire ~2,100-token artifact resolved to *run the
task as asked*, and across the corpus `rejected[]` ran to 26,420 characters against
`tasks[]`'s 27,135 — the justification for splits not taken was as large as the
splits. The one decomposition a human overrode at the gate was overridden in the
**over-split** direction: priest-ripper read `split-needed` on three verification
instruments and the human re-read the ask as one unit at D5/R4, which is `max(D,R)=5`
and exactly what this threshold now concludes without them. `n=1` on the override, so
it is a data point rather than a rate, and it is reported as one.

**Why not more tiers instead.** §10.3 already refuses that, and this rule is the
reason it did not need to: the granularity comes from the nine-level `max(D,R)` axis
that already exists, and the tier stays a reporting label. No fitted constant is
added.

**The number is a reading, not a measurement, and the command says so.** Whether the
merged ask really would score that is a judgement about the ask, which is the human's
at the gate — the same standing the verdict itself always had. What changed is that
the judgement is now attached to something that can be wrong.

**Why it is a typed integer and not prose in `signals[]`.** `signals[]` stays free
text, because a human reads it. This is read by a *command*, and grepping a number out
of a sentence would make the one checkable half of the rule depend on phrasing. The
paired `reason` is held to the same non-placeholder standard as `why_unsharp`: a
number with no argument is a size claim nobody can dispute at the gate, which is what
the gate is for.

**`rejected[]` follows the verdict.** A split owes its rejected alternatives — that
is what makes it arguable. A pass-through's argument is `merged_max_dr` and its
`reason`; the verdict there is a reading of a number rather than a choice among
splits, so demanding the alternatives it never chose among asks it to justify a
decision it did not make. `priest-decompose` requires the field on `split-needed`
only.

### 10.6 Isolation — only isolated tasks are split apart

§10.4 asks whether the graph has **any** parallelism. This asks whether the
parallelism it claims is **real**.

Two tasks with no dependency path between them in either direction are asserting they
may run at the same time. Nothing checked what they would *touch*. If both modify the
same file the assertion is false, and false in the shape this whole section exists
for: each child verifies green against its own criteria, and then the two land on the
same lines with no edge to order them.

> **R61** — A decomposition declares `tasks[].writes`: the repo-relative paths or
> globs each child will **modify**, non-empty on every task when the verdict is
> `split-needed`. Two tasks with no dependency path between them in either direction
> may not declare intersecting write sets. The remedy is to **add the `depends_on`
> edge that is really there**, or to merge the two — never to drop the path from the
> declaration.

**Writes, never reads.** A shared read is coordination-free; a shared write is not. A
field that meant "touches" would fire on every pair in a repo with a shared library,
and a check that fires on everything trains people to declare less — which is the one
outcome this rule cannot survive.

**The remedy order is the rule's shape, and it is §10.4's asymmetry seen from the
other side.** That rule punishes the shape and never the disclosure, because
penalising a declared edge would make omitting one the cheapest way through. Here the
same hazard runs through `writes[]`: if the only escape from a collision were merging
two tasks, under-declaring a path would be cheaper than either remedy — and an
omission is silent, where an added edge is one line. So the refusal names the edge
first and the merge second, and says outright that deleting the path does not clear
it.

**Entries are normalised, then compared as git pathspecs, matched both ways.**
Normalisation first, because a text comparison is exactly as blind as its spelling:
`./bin/x.sh`, `bin//x.sh`, `bin/../bin/x.sh` and `bin/x.sh/` all name `bin/x.sh`, and
without it none of them intersected — two children writing one file were reported
isolated and the execution order put them in the same wave. Empty and `.` segments
are dropped, `..` pops the segment before it and survives when there is nothing to
pop, and a trailing separator disappears. Then `*` crosses `/`, the convention
`CLAUDE.md`'s invariant locator settled on after a version that assumed otherwise
returned nothing for a repo whose architecture lived one directory down. Both ways
because neither entry is privileged: `bin/*` in one child and `bin/priest-decompose`
in another intersect regardless of which was written first. The matcher deliberately
over-refuses — this rule's expensive error is the **missed** collision, which fails
green, while its false positive costs one honest edge.

**Invisible characters are stripped before the comparison, and that is the two halves
of this rule agreeing about what a character is.** The declaration check strips them
to decide whether an entry *names* a path at all; until the comparison did the same,
`bin<ZWSP>/x.sh` was accepted as a usable declaration and then matched nothing — two
entries a human cannot tell apart in the transcript they read at the gate, one of them
inert. **Whitespace is deliberately not stripped**, and that is where the two checks
differ on purpose: for *emptiness* a space is not content, for *identity* it is, since
`my file.txt` is a real filename and folding the space would collide it with
`myfile.txt`.

**Case is deliberately not folded, and that is the one equivalence this rule does
not claim.** Whether `BIN/X.SH` and `bin/x.sh` are one file is a property of the
filesystem the run will land on, which the command cannot see; folding it here would
refuse honest pairs on every case-sensitive checkout. It is stated rather than
omitted so the silence is not read as coverage (**R3**).

**What it is measured against.** Of the 6 splits in this clone's dispatch store, **4**
declared a pair of tasks with no dependency path between them that named the same file
in their acceptance criteria. One of those two splits reached execution and hit it: a
7-task decomposition with **zero** `depends_on` edges, whose dispatch note records a
child being re-based onto its sibling's tip by hand because both edited the same test
file. That run stalled at the third of seven children.

**Both halves of this rule were found by an adversarial pass, not by its own tests,
and the pattern is worth naming.** The declaration check first accepted `writes: [""]`
— an entry that satisfies "non-empty array" and can never intersect anything — and
then the comparison accepted four spellings of one path. Each is the same shape: a
check that reads as satisfied while measuring nothing. A rule whose failure mode is a
green result has to be attacked rather than confirmed, which is what the second gate
is for.
