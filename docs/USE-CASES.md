# Use cases — task size, and what used to be measured here

**This document lost nine of its ten sections, and the one that remains is the one
with rules in it.**

## §1–§9 — retired with the telemetry corpus

Sections 1 through 9 specified how `priest` would buy **more autonomy at no cost
to quality**: the objective stated so it could fail, the four quality signals that
survived §2.1's disqualifications, the control group that made the claim
falsifiable, the three autonomy tiers, the ranking of unproven cells by cause and
grade and feedback latency, the cohort as `type x domain x tier x risk-band`, the
autonomy and quality metrics, and the traceability a decision row owed.

Every one of them was computed over `decisions.jsonl`, `retro.jsonl`,
`final-review.jsonl` or the findings ledger, and read by commands that no longer
exist. All four stores are retired, so all nine sections describe machinery that
is gone. They are not paused, not deferred, and not waiting on data — the
measurement they specified is not being taken. `decisions.jsonl` has since been restored
as capture only, via `bin/priest-capture`; nothing computes these sections' rates over it,
so the sections stay retired.

**Two things they said outlived them**, and both moved:

- **What is forbidden as a quality measure** (§2.1 — token counts among them).
  That rule now lives in [`COST.md`](COST.md), which forbids reading cost as a
  judgement on the work, and it is the reason [`METRICS.md`](METRICS.md) reports
  figures without ranking a run.
- **`n=0` is reported as `n=0`, never as a rate over nothing.** That is a house
  rule everywhere, not a section of this doc.

`priest-estimator` (retired), `priest-rework`, `priest-reversal`, `priest-leakage` and
`priest-void-floor` (retired) quoted these sections by number in their own output. None of
them ships now, so nothing cites §1–§9 any more.

**What priest measures today is three numbers — time to handover and extra time
after it, the tokens each step cost, and how often a run stopped for a human.**
See [`METRICS.md`](METRICS.md).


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
