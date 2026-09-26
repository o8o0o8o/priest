# The retrospective — why the review loop ran so long, and what would have shortened it

> **Telemetry retired.** The decisions, retrospective, final-review and findings-ledger
> stores, and the twenty-one commands that read and wrote them, were removed. Passages
> below that name those commands or stores describe machinery that no longer exists;
> they are kept because the reasoning still explains why things are shaped as they are.
> What priest measures now is in [`METRICS.md`](METRICS.md): time to handover, extra time
> after it, tokens per step, and escalations per run.


**DRAFT — for review.** A run ends when the last code-review round comes back
clean or when the loop budget is capped. Either way the interesting question is
not *did it pass* but **why did it take that many rounds, and what did nobody
know at Phase 1 that the review had to discover one round at a time.**

This document does two things, in order:

1. **§1–§4 measure it** over the corpus. Per **R8**, no claim without its n.
2. **§5–§6 specify** the retrospective as a step in the protocol (`SKILL.md`
   **2i**, immediately after the final review) and its output shape.
3. **§7 answers the three questions that decide whether it changes anything** —
   what is collected and by what, how it is analysed, and how the result reaches
   a future run. The third is the hard one: the delivery path is constrained by
   Phase 1's own rule against passing hints, and §7.3 resolves it rather than
   stepping around it. §7.4 states what would falsify the whole idea.
4. **§8** the rules that keep it from becoming a self-report.

Build order lives in [`ROADMAP.md`](ROADMAP.md), under "Parallel track — the
retrospective (2i)" — R0 capture, R1 persistence, R2 the prior-art reader (built),
R3 the cell table, R4 the proposal to the plugin, R5 the falsification.

Read [`USE-CASES.md`](USE-CASES.md) first. The retrospective is where its cohort
axes get filled in for a single run, and where a **blind spot** (§5.1 there,
tier 1 — free autonomy) becomes a written work item rather than a mood.

**Sample.** 50 `STATE.json` files across 11 clones, read 2026-08-14. **22** carry
a populated `gates.code_review.rounds[]`; every figure below is over those 22
unless stated. The other 28 either predate the array or never reached Phase 4.

---

## 1. The headline: the loop is not finding the change, it is finding the fixes

```
runs with recorded rounds          22
total review rounds               119        avg 5.4 per run
runs at ≥5 rounds                  11        50%
total REQUIRED findings            94
   … marked reopened               77        82%
   … raised in round 1             35        37%
   … raised in round 2 or later    59        63%
runs with ≥1 reopened finding      18 of 22  82%
```

**82% of required findings are `reopened`.** In this plugin's vocabulary a
reopened finding is one the review had already touched — the previous round's
fix did not close it, or closed its reproducer and not its cause. And 63% of all
required findings do not exist at the moment the diff is first reviewed: they are
created by the fixing.

The clearest statement of the mechanism is in a run's own TRACE, written at the
moment the loop rule surfaced it (`priest fix/telemetry-envelope-gaps`, 10
rounds, 13 required, 13 reopened):

> Nothing found after round 1 was in the original change. Every round from 2
> onward found a defect in the *previous round's fix* — a guard placed too early,
> a probe that was inert, a test whose mutant was the wrong shape, and now a
> fixture that cannot reach the guard it was written to pin. […] the fixes were
> each small and correct in isolation, and the review kept finding that their
> *coverage* was not what it claimed.

That is the target. A retrospective that reports "10 rounds, converged" has
described the cost and none of the cause.

---

## 2. What does **not** predict round count

This section exists because the obvious pre-run lever is the wrong one, and
spending Phase 1 on it would look like a fix.

| Candidate | Reading |
|---|---|
| **Depth of clarifying Q&A** | `clarify ≥ 6 questions`: n=11, **5.8** rounds. `< 6`: n=11, **5.0**. The relationship is flat-to-slightly-*positive*. |
| **Risk score / tier** | `remove-prismic` (heavy, risk 4) ran 12 rounds; `pr-lede-and-review-highlights` (heavy, risk 1) ran 7; `chatbot-technical-difficulties` (risk 5) ran 3. No ordering. |
| **Critique rounds in Phase 1** | 2 on almost every run — no variance to correlate against. |

**More requirements clarity does not buy fewer review rounds.** The findings in
§1 are not "we built the wrong thing"; they are "the thing we built is not
covered the way we said it was". Those are different failures with different
inputs, and Phase 1's clarify bucket only addresses the first.

The one size signal that does hold:

```
loc_added ≥ 500   n=9    avg 7.1 rounds
loc_added <  500  n=10   avg 4.3 rounds
```

Real, and mostly unusable as a lever — **R10** forbids reading diff size as a
quality direction, and "write less code" is not a pre-run context item. It earns
its place as a *cohort* axis, not as advice.

---

## 3. Work type — the classification the report owes

`USE-CASES.md` §5.5 defines the cohort as `type × domain × tier × risk-band`, and
records `domain` as unbuilt. The retrospective is where `domain` gets a value,
because it is the one moment the diff is in hand. Grouping the 22 runs by the
shape of the work rather than the branch prefix:

| Work type | n | avg rounds | avg reopened | What the review kept finding |
|---|---|---|---|---|
| **cli-text-pipeline** — bash/jq/shell over paths and text | 7 | **7.3** | 5.9 | quoting, control characters, path offsets, a fixture that cannot reach its guard |
| **removal-or-config-sweep** — delete a provider, add a tag | 3 | 5.7 | 1.3 | residue *outside* the diff: env vars, deploy values, flags, live tokens |
| **policy-guard-routing** — a fail-closed guard, a redirect table | 3 | 4.7 | 2.3 | a data shape the guard does not handle (polymorphic relations) |
| **concurrency-lifecycle** — reconnect, epochs, retry chains | 8 | 4.2 | 2.6 | interleavings; a guard correct at one call site and missing at its sibling |
| other | 1 | 3.0 | 4.0 | — |

Two honest caveats, because both cut against the table:

- **The classification is assigned from branch name and `followups[]` text, not
  from a read of the diff.** In the protocol it will be assigned by the agent
  that has just read the diff at 2h, which is strictly better evidence than this.
- **`cli-text-pipeline` is almost entirely `priest` and `crusher-plugin`
  itself.** The tail could be intrinsic to text-munging in bash, or it could be
  that the reviewer knows those two repos best and therefore finds more. n=7 over
  2 clones cannot separate those, and the report must not pretend otherwise
  (**R12** — one repo is a hypothesis).

---

## 4. The context that existed and was never read

354 `followups[]` entries across the 50 runs — **7.1 per run** — plus 16
`gates.code_review.deferred[]`. Every one is a defect or a hazard, written by a
reviewer who had just read that code, parked because it was out of scope.

```
crusher-plugin  7 runs   97 followups     repo-A   14 runs  84
repo-B            9 runs   71               repo-F    3 runs  26
repo-C            3 runs   17               repo-D    5 runs  14
repo-G            1 run    13               priest    2 runs  12
repo-E            3 runs   12 (+14 def.)    repo-I    2 runs   3
repo-H            1 run     5
```

**No run reads the previous runs' followups for the files it is about to touch.**
Nothing in the plugin does, and nothing in `priest` did. `bin/priest-prior-art` (retired) now
reads them on demand (**R2 built**) — 22 parked entries key to `cdc/consumer.ts`
alone — but reading them on demand is not the same as a run being handed them, which
is what C1 asks for and what only Route A delivers.

Two measured constraints that the plan assumed away, both from actually building it:
the extraction rate is **repo-dependent and as low as 43.7%** (`repo-B`: 35 of 71
entries name no file at all), and a bare basename is **ambiguous** rather than
resolvable — `repo-A` holds three files named `consumer.ts`, so 21 of those 22 hits
carry the candidate list instead of a confident answer. Both belong in the R4
proposal as limits, not footnotes. The `cdc` chain in
`USE-CASES.md` §2.2 is the same corpus seen from the quality side: three runs
reworked `cdc/consumer.ts` in seven days, and the parked notes from each were
sitting in `.priest/crusher/` when the next one planned.

This is the single largest pre-run context item available, and it costs nothing
to collect: it is a read of state files `priest` already reads, keyed by file
path. **Rule 0 clean** — no field is asked of `crusher`.

---

## 5. The five context items, ranked by the evidence above

Each names the finding class it would have pre-empted. An item that cannot name
one does not go on the list (**R20**'s shape).

| # | Pre-run context | Pre-empts | Evidence | Cost |
|---|---|---|---|---|
| **C1** | **Prior-run followups and deferred findings for the files in the blast radius**, quoted verbatim into Phase 1 | the re-finding of an already-known hazard; the `cdc` chain | 354 parked entries, 0 reads | free — state files, keyed by path |
| **C2** | **A coverage demonstration per AC** — the fixture must be shown to *fail* against the unfixed code, not merely pass against the fixed | the 82% reopened class: "a test whose mutant was the wrong shape", "a fixture that cannot reach the guard" | 77 of 94 required findings | one command per AC |
| **C3** | **The repo's local conventions for the files being touched**, grepped at plan time | `local` vs bare global in bash; `mockSubscribe` before `start()`; passing `req` to `payload.find` — three separate runs, all convention divergence | ~1 finding per run in the sampled followups | a grep |
| **C4** | **Sibling call-site and adjacent-pattern inventory** — every other place the pattern being changed appears | `*/migrations/*` matching `src/nomigrations/`; a guard applied at one epoch check and not its twin | 2 of 3 `policy-guard` runs, 3 of 8 `concurrency` runs | `git grep`, at plan time |
| **C5** | **Deployment and configuration surface** for removal/migration work — env vars, chart values, feature flags, provider tokens | `remove-prismic`'s **blocking merge precondition**: `PAYLOAD_API_URL` missing from five values files, which would have errored 100% of requests. Discovered at handover, not at plan | 1 of 1 sweep runs, and it was the highest-round run in the corpus | an inventory of the config the removed thing owned |

C1 and C2 are the two that address the measured majority. C3–C5 are each
supported by a handful of instances and are listed with their n rather than
promoted above it.

**None of these is a `priest` decision.** They are things a run should have been
handed. That matters for where they land: the retrospective *reports* them, and
the only mechanism that acts on them is a directive on the next run
(non-negotiable #3) or a written change to the plugin's Phase 1, proposed on its
own merits (non-negotiable #7).

---

## 6. `SKILL.md` **2i** — the step

**When.** Once per run, immediately after 2h, at whichever surface 2h fired on —
or at the loop-budget cap, which is the other terminal shape and the one where
the cause matters most. Never twice.

**What it reads.** Only what is already in hand:

1. `gates.code_review.rounds[]` — n, `required`, `blockers`, `reopened`, `files`.
2. `gates.gate_b.passes[].self_inflicted` — the same phenomenon, measured
   content-addressed by the plugin itself.
3. `followups[]`, `gates.code_review.deferred[]`, `requirements[].status`.
4. The 2h reviewer's verdict and the diff it read. 2i does **not** re-read the
   diff independently; it is an analysis of the loop, not a third review.
5. TRACE entries for the review phase, which is where the loop-rule surfacing is
   written in prose.

**What it emits** — six fields, and every one is nullable:

```json
{
  "work_type":       "cli-text-pipeline|concurrency-lifecycle|policy-guard-routing|removal-or-config-sweep|other",
  "cohort":          { "type": "…", "domain": "…|null", "tier": "…", "risk_band": "…" },
  "rounds":          { "n": 0, "required": 0, "reopened": 0, "required_after_r1": 0 },
  "loop_cause":      "original-defect|fix-induced|coverage-claim|out-of-diff-residue|convention-divergence|not-determinable",
  "context_gaps":    ["C1", "C4"],
  "confidence":      "one-run hypothesis | consistent with N prior runs"
}
```

`loop_cause` is the field the whole step exists for, and `not-determinable` is a
first-class value. A run whose rounds carry counts and no prose cannot be
diagnosed from counts alone, and guessing is how a retrospective turns into a
narrative.

**Where it goes.** Phase 3's report gains a section between *Where it stalled*
and *Plugin-level observations* — it is the explanation of the former and the
evidence for the latter. It never appears in an escalation payload: a
retrospective is about the run that already happened and has nothing to say to
someone deciding whether to merge it.

---

## 7. Collection, analysis, and the delivery path

The three questions that decide whether any of this changes an outcome. Two are
mostly answered by things that already exist; the third is the real gap and is
currently **blocked by this repo's own protocol**.

### 7.1 Collection — what is already collected, and the three fields that are not

**The arithmetic is already collected.** `bin/priest-send`'s run envelope reads
`code_review_rounds`, the per-round `required`/`blockers`/`reopened`,
`reopened_total` across both loops, `self_inflicted`, `fix_iterations`,
`review_iterations`, `diff_loc`, `files_changed`, tier and autonomy — all from
`STATE.json` at the paths `CONTRACT.md` pins, with `null` preserved as `null`
(**R9**). §1's entire table was computed from those fields. Nothing new is needed
for it and nothing new should be built.

**Three fields are not collected, and one source is right for all three.**
`work_type`, `loop_cause` and `context_gaps` are judgments, and **R44** already
says the work type must come from the pass that read the diff. That pass exists:
the 2h reviewer. It reads the ask verbatim and the diff, in a fresh context, on a
different model — which is also the only reader in the system with no stake in
the loop it is being asked to explain. So 2i adds **no agent**: it adds a
structured block to what 2h already returns, and the counts are joined to it from
the envelope.

**C1 needs a reader, and it is one of the two genuinely new pieces of code** — the
other is `bin/priest-retro` (retired), which records the three judgment fields below.

**Retired — `bin/priest-prior-art` no longer exists.**

```
bin/priest-prior-art (retired) --repo <clone> --files <path>[,<path>…]
```

Read-only. Globs the clone's `.priest/crusher/*/*/STATE.json` (including archived and
worktree copies), pulls `followups[]` and `gates.code_review.deferred[]`, and
keys each entry by the file paths named inside it. Its honest limitation is in
that last clause: **followup notes are prose, and the paths are extracted by
regex** (`path.ext:line`, which every sampled entry used — see the §4 quotes).
That is a grep, not a schema, so it gets an **H1**-shaped readability rate per
repo (**R39**), published, and an entry whose path cannot be extracted is
reported unextracted rather than dropped.

**Where the rows live.** Not `decisions.jsonl` — that is one row per decision,
shaped by **R28**'s blind-labelling contract, and a retrospective is per *run*
and deliberately not blind. It goes in the run envelope as a nullable `retro`
object, additive, alongside the fields above. It also persists locally, in
`retro.jsonl` at `(claude)/priest/` — per-dispatcher and gitignored, exactly as
`decisions.jsonl` is — so a pruned or garbage-collected clone loses nothing. It
was at the priest *repo root* until that turned out not to mean per-dispatcher:
priest is checked out more than once on a normal machine, so each checkout kept
its own. The
envelope reads that store rather than being handed a row at send time, and ships
the `context_gaps` ids only: the quoted findings **R42** requires stay on the
machine.

### 7.2 Analysis — the cell, not the run

The unit is the **`work_type` × repo** cell, and the statistic is
`required_after_r1` — not total rounds. Total rounds moves with diff size (§2)
and with how long the loop was allowed to run; findings that did not exist at
first review is the quantity §1 identified and the one a context item is supposed
to move.

Two readings, and no third:

1. **Which cell is expensive** — the §3 table, recomputed as the corpus grows,
   with n printed beside every cell and no mean reported for n < 5.
2. **Whether a context item moved its cell** — §7.4.

**No significance claims.** Rounds range 1–12 across 22 runs; the variance is
wide and the sample is small. Medians and counts, and a cell that has not
accumulated evidence says so.

### 7.3 Use — and the collision this repo has to resolve

Here is the problem, stated plainly rather than glossed:

> `SKILL.md` Phase 1: *"Do not pre-plan the task yourself, do not rewrite the
> description, and do not pass hints about what you think the plan should be."*

C1–C5 are, mechanically, hints passed into a plan. Three routes exist and only
two are legitimate.

- **Route A — the plugin, on its own merits. This is the right home for C1.**
  `crusher`'s own Phase 1 reads the prior followups in *its own* `.priest/crusher/`
  directory for the blast radius it just computed. That is the plugin reading its
  own data about its own repo; it involves `priest` nowhere and creates no
  dependency (non-negotiable #7). What `priest` contributes is the *evidence* for
  the proposal — 354 parked entries, 0 reads, and the `cdc` chain — never the
  code. If this is the only thing that comes out of the retrospective, it is the
  thing worth having.
- **Route B — the human, for everything else.** 2i prints a paste-ready context
  block; the user decides whether to include it in the next task's description.
  Phase 1's rule binds `priest`, not the person who is choosing what to ask for.
  This is also the only route available for C5, which needs a judgment about
  deployment surface that no automatic read produces.
- **Route C — `priest` injects the context at handover. Forbidden.** It would
  make `priest`'s read of the corpus part of the plan's input, which means
  `priest` at 2e is judging a plan it helped write. That is not a rule-lawyer's
  objection: the second opinion collapsing into the first is exactly the failure
  Phase 1 exists to prevent, and it would do it silently, because the plan would
  still look independently produced.

> **R45** — Context the retrospective identifies reaches a future run through the
> plugin's own Phase 1 or through the human, never through `priest`'s handover. A
> dispatcher that seeds the plan it will later judge has no second opinion left to
> offer, and nothing downstream can detect that it lost one.

### 7.4 Does it actually improve anything — the falsification

Without this section the claim "collecting context reduced review rounds" joins
the category `USE-CASES.md` §3 warns about: unfalsifiable, and worse than
unsupported because it still reads as evidence.

**The test.** C1 lands in the plugin behind a flag. The measure is
`required_after_r1` per run, compared **within a `work_type` cell** and **within a
plugin revision** — the envelope already resolves the revision, and it has to,
because `crusher` changes faster than this evidence accumulates and a
cross-revision comparison measures two plugins at once.

**The honest cost.** I have not run a power calculation and the variance does not
invite one: 22 runs, rounds spanning 1–12. **Treat any before/after with fewer
than ~15 runs per arm as noise.** At the observed rate — 50 runs across 11 clones
over the corpus window — that is a quarter, not a week. Saying so now is cheaper
than declaring victory on three runs later.

**What would falsify it:** `required_after_r1` unchanged in the cell where C1
fired, with the prior-art block confirmed non-empty. That is a real possibility
and the mechanism it would point at is stated in §1 — if the findings are created
by the *fixing* rather than missing from the *planning*, then no amount of
pre-run context touches them, and the lever is somewhere in the fix loop instead.

## 8. Rules

Numbered from **R41** to leave room for `USE-CASES.md`'s R29–R40, of which only
R33 and R34 have landed in [`RULES.md`](RULES.md).

> **R41** — The retrospective names a **cause**, not a count. "Ten rounds" is the
> observation; a report that stops there has measured the cost of the loop and
> said nothing about it. Where the cause is not determinable from what the run
> recorded, it says `not-determinable` and names the field that was missing.

> **R42** — A context gap is raised only with the finding it would have
> pre-empted, quoted. A gap inferred from "this would generally have helped" is
> advice, and advice accumulates faster than it is checked.

> **R43** — The retrospective never proposes a route change, a policy key, or a
> loosened gate. It reports what a run should have been *given*, never what
> `priest` should be allowed to *decide*. The two are different currencies and
> mixing them is how tier-1 evidence gets spent on a tier-3 promotion
> (`USE-CASES.md` §4, **R35**).

> **R44** — A work type is assigned from the diff, by the pass that read it, or
> it is `other`. Classifying from a branch name is reading `title` by another
> route, which **R38** and `CONTRACT.md` both forbid at a gate — and a
> misclassification here silently mis-files the cohort every later reading
> aggregates over.

---

## 9. What this does not do

- **It does not shorten a loop.** Every reading is taken after the last round.
  The earliest it can help is the *next* run on the same files, via C1.
- **It does not measure quality.** Round count is a process signal that
  `priest`'s own decisions move — **R29**'s exact prohibition. `loop_cause` is a
  diagnosis of the run's *process*, and must never be read as a reading of the
  work.
- **It cannot attribute a fix-induced finding to a specific fix.** The plugin
  does that inside Gate B, content-addressed, via `self_inflicted`. Across review
  rounds no equivalent attribution exists, so 2i reports the plugin's `reopened`
  count and does not compute its own.
- **It has one repo's worth of evidence for its worst-performing class.**
  `cli-text-pipeline` is `priest` and `crusher-plugin`. Until a third clone
  produces a run in that class, the table's top row is a hypothesis with n=7 over
  2 repos, and is labelled as one.
