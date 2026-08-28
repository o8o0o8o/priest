# LEDGER-READINESS — can the system learn from its own mistakes?

Answers one question: **can a run record an issue, and can a later run of a similar
kind load that issue at the same step — without drowning in noise or tokens?**

**Status: for review. Nothing here has been applied.** Internal figures were computed
on this machine; every external claim carries its source and, where the source is weak
or contested, says so.

**Written 2026-08-28** against `docs/LEDGER-PLAN.md`, `docs/LEDGER-SPEC.md`,
`lib/schema/retro.schema.json`, `adapters/crusher/consume-at.json`, and
`bin/priest-prior-art` at HEAD `91282d0`.

---

## 1. The question, as posed

> Encounter an issue during a run → make a note → in **several types of run**, load
> that context **right in the same step** to avoid repeating the mistake. Which means
> classifying **both runs and issues**, to avoid noise and token waste.

That is, almost exactly, the findings ledger already specified in `LEDGER-SPEC.md`.
The design exists. What follows is what is built, what is only written down, and which
of the four pieces cannot be built the way the question assumes.

**Verdict up front:** achievable, and mostly designed. Of the four pieces —
capture, issue classification, run classification, step-timed delivery — **two are
done, one is spec'd-not-built, and one (run classification as a retrieval key) is
both reserved by a rule and unavailable at the moment you would query it.**

---

## 2. Where we are

| Step (`LEDGER-PLAN.md`) | State |
|---|---|
| 0 · Freeze the corpus | **done** — 60 runs, sha256-verified, outside every repo |
| 1 · Freeze the **issue** taxonomy | **done** — 7 kinds, frozen *before* collection, `table_version: 1` |
| 2 · Backfill | **done** — 492 findings in → **273 stored**; funnel published |
| 3 · Health readings | open |
| **4 · Serving + feedback** | **spec'd, NOT built** — this is the whole question |
| 5 · Propose the write side to the plugin | open — "not ours to schedule" |
| 6 · Delivery beyond plan time | open |
| 7 · Correct the routing table from measurement | open |

Two concrete gaps, verified:

```
$ ls bin/priest-ledger
ls: bin/priest-ledger: No such file or directory

$ bin/priest-prior-art --help
Usage:
  priest-prior-art --repo <clone> --files <path>[,<path> ...]
```

The serving command does not exist, and the one reader that works today has
**no `--phase` and no `--cap`** — the two flags the design turns on.

So: the capture half is real and measured. The serving half is paper.

---

## 3. The two axes, checked

### Issues — classified, and in the right order

`adapters/crusher/consume-at.json` holds the whole thing:

```json
"kinds": {
  "defect":    ["plan", "code-review"],
  "security":  ["plan", "code-review"],
  "hazard":    ["plan", "implement"],
  "test-gap":  ["plan", "verify"],
  "drift":     ["plan"],
  "perf":      ["implement", "code-review"],
  "doc-drift": ["docs"]
}
```

- `tags.kind` — 7-value closed enum, **frozen before collection** so a category cannot
  be retrofitted to make a pattern appear. `convention` was dropped for having zero
  observed population.
- `tags.scope` — `repo | tool | process`, fails closed to `repo`.
- `tags.consume_at` — **derived from kind, never authored**; a writer setting it is a bug.

**The `consume_at` phase set *is* the "same step" axis.** Vocabulary:
`plan · implement · verify · code-review · docs`. It already exists and is already
bound by tests.

### Runs — classified, but not usable as a retrieval key

Run classification exists in a different store, `retro.jsonl`:

- `work_type` — 5-value closed enum (`cli-text-pipeline`, `concurrency-lifecycle`,
  `policy-guard-routing`, `removal-or-config-sweep`, `other`).
- `cohort` — `type × domain × tier × risk_band`, derived.

Three separate things stand between that and "load context for this type of run".

**(a) A rule reserves the axis.** From `retro.schema.json`:

> **R38**: a cohort axis never routes; it may gate the promotion of a cell, it may not
> be read at a gate.

Serving a note is not a gate decision, so a retrieval use would not breach R38 — but
it would introduce a routing axis the rules currently hold back, and that deserves to
be a deliberate decision rather than a side effect.

**(b) The fields do not exist when you would query them.** Also from the schema:

> `work_type` … **A JUDGMENT**, supplied by the 2h reviewer — the only pass that read
> the ask and the diff. **R44**: assigned from the diff by the pass that read it, or it
> is `other`. Classifying from a branch name is reading `title` by another route, so
> nothing in this pipeline may infer it.

> `domain` … **Always null**, and typed as null rather than left nullable-by-courtesy…
> domain is not derivable from state — it comes from the diff at analysis time or it is
> reported absent. A schema that permitted a string here would invite a guess.

So at **plan time** — the moment you want to retrieve — you have: the branch prefix
(`type`), the effort tier, maybe a risk band, and the task text. The two fields that
actually describe *what kind of work this is* are known only **afterwards**.

**A retrieval key must be available at retrieval time.** That is the constraint, and
`work_type`/`domain` fail it by design.

**(c) The key that *is* validated is also not machine-readable.** From
`LEDGER-SPEC.md` §12, settled by investigation:

> **Can priest derive the blast radius? No** — it lives in `PLAN.md` as prose; no such
> array exists in any of 60 runs. The caller always supplies it.

The serving algorithm's input signature reflects it (`LEDGER-SPEC.md:497`):

```
INPUT: repo_key, files[] (the blast radius — SUPPLIED, never derived), phase, cap (default 3)
```

**This, not classification, is the actual blocker.** Nobody can hand the retriever a
file list automatically today.

---

## 4. Is it achievable? The evidence

### The positive evidence is about *delivery*, and the repo already has it

Moving the same findings from a batch report to the moment of the change: Infer at
Meta went from **~0% fix rate to >70%**. Semgrep reports **4.8 days** to resolution at
PR time versus **43 days** in batch across ~50,000 repos — though that one is a vendor
blog with no published methodology, so treat it as corroboration, not evidence.

Google's Tricorder is the strongest observational case: findings surfaced as
code-review comments, **~50,000 reviews analysed per day**, **~3,000 automated fixes
applied per day**, "Not useful" clicked only **~250 times per day**, effective
false-positive rate **just under 5%**.

**Absence worth naming:** there is no controlled A/B of *the same finding* delivered at
change time versus in a later report. Tricorder's evidence is observational and
confounded — its checks were also *designed* for review-time delivery. So the
defensible claim is "findings delivered at the moment of change get acted on", not
"timing causes the fix rate". The per-cell not-useful rate in Step 4 would be the first
real measurement of that in this setting.

### The negative result is the closest analogue, and it is not cited anywhere in `docs/`

> "We deployed a bug prediction algorithm across Google, and found **no identifiable
> change in developer behavior**."
> — Lewis, Lin, Sadowski, Zhu, Ou & Whitehead, *Does Bug Prediction Support Human
> Developers? Findings From a Google Case Study*, ICSE 2013

Three months of deployment across the whole codebase; no quantitative change. The
authors extracted the characteristics such a signal must have, and they are directly
usable here:

1. **Actionable messages** — *"By far the most desired characteristic."* FixCache says
   "this file is bug-prone", and there is nothing a team can do to unflag it; they must
   improve the file and wait weeks. By contrast FindBugs at Google had **over 90% of
   users investigate high-priority warnings**, because each names a fixable thing. The
   paper also notes both algorithms *always* flag some percentage of files, so code can
   never be given a clean bill of health — "a revolving door of problems".
2. **Obvious reasoning** — *"The burden of proof is always on the tool to precisely
   elucidate why it has come to the conclusion it has."* FixCache could not explain why
   a file was in the cache.
3. **Bias towards the new** — developers were not worried about files they already knew
   carried debt; they cared about what is causing problems now.

**The 423 parked notes pass all three by construction.** They are concrete defects with
a file, a line, and a reviewer's sentence, written by something that had just read that
code. That is the difference between serving a **statistical hotspot** and serving **a
specific finding someone already made** — and it is the strongest argument for the
ledger that exists. It belongs in `RESEARCH.md`.

### The retrieval key: file locality has 19 years of evidence, task type has none

- **Kim et al., ICSE 2007** (BugCache/FixCache): **73–95%** hit rates at file level for a
  cache holding 10% of files; **46–95%** accuracy across seven open-source projects at
  entity level. The principle is bug locality — a fault found predicts more nearby.
- **Rahman et al., FSE 2011** ("BugCache for Inspections: Hit or Miss?") is the
  necessary correction: the original hit-rate measure **overstates** the value when the
  purpose is targeting human attention, and — the important part — **simply ranking
  files by number of closed bugs works almost as well as FixCache**. The machinery buys
  little over a trivial history baseline.
- **Task-type / run-category keying: no comparable validation.** No defect-prediction
  literature validates it with reported hit rates, and **no study pits file-locality
  retrieval against task-type retrieval on the same corpus**.

That asymmetry is the empirical answer to "we need to classify runs": measure the axis
that has evidence before adding the axis that has none.

### The classical frame — and the maintenance question was settled in 1995

This is **case-based reasoning** with a language model as the adaptation step: Aamodt &
Plaza's *retrieve / reuse / revise / retain* cycle maps onto every modern
agent-memory system without residue, and most of the 2025–26 work does not cite it.

What CBR already established:

- **Index on the features that predict solution *reuse*, not surface similarity.**
  Retrieval keyed on resemblance returns cases whose solutions do not transfer.
- **The utility problem**, in two halves, both live here:
  - **Swamping** — as the store grows, retrieval cost outgrows the benefit of what is
    retrieved. For an agent the cost is **context budget and attention**, paid in the
    same resource as the reasoning — strictly worse than in classical CBR.
  - **Harmful experience** — irrelevant, wrong or redundant cases actively degrade
    competence.
- **The remedy was deletion, not accumulation** — Smyth & Keane's competence-preserving
  deletion policy (IJCAI 1995). **A store with an add path and no delete path is a
  known-broken design by 1995 standards.**

The ledger has one: `retired_reason ∈ anchor-gone | resolved-upstream | not-useful |
superseded`. That is the piece most modern agent-memory systems lack.

---

## 5. What the gain actually looks like

Calibrate expectations to **1–8 percentage points**, not multiples:

| System | Injected | Measured delta |
|---|---|---|
| ExpeL (AAAI 2024) | cross-task insights + retrieved trajectories | ALFWorld 54→59%, HotpotQA 36→39%, WebShop 37→38% |
| MemGovern (2026) | experience cards per issue | **+4.65 pp** on SWE-bench |
| AWM (2024) | induced reusable workflows | +51% *relative* on WebArena; **drops to ~25%** on the cross-website split |
| Reflexion (NeurIPS 2023) | self-critique of the failed attempt | HumanEval 80→91% — **but intra-task only** (see §12) |
| Dynamic Cheatsheet (EACL 2026) | running strategy/code cheatsheet | Game of 24 10→99% — **a cached executable solver**, not a lesson |

Two readings that matter:

- **The spectacular numbers come from caching a solution, not a lesson.** Expecting
  prose findings to produce Dynamic-Cheatsheet-shaped gains misreads where the effect
  came from.
- **ExpeL's ablations show the *format* must match the domain** — insights carried
  reasoning-heavy HotpotQA, raw trajectories carried action-heavy ALFWorld. There is no
  general "notes help" effect. Cross-domain transfer required an LLM to *rewrite* the
  insights first.

---

## 6. When it hurts

- **Context rot.** Chroma's 2025 study over 18 frontier models found **every model**
  degrades with input length, and degradation accelerates as distractors multiply and as
  needle–query semantic similarity falls. Both conditions describe an accumulated note
  store exactly.
- **Add-all is measurably worse than a fixed baseline.** *How Memory Management Impacts
  LLM Agents* (ACL 2026) isolates the mechanism — **experience-following**: high input
  similarity produces highly similar output, making memory a **transmission channel for
  errors**. Its findings: add-all's performance curve is flat or declining, strict
  selective addition is the only strategy that improves over time, and **misaligned
  experience replay** means executions that *succeeded* can still mislead as stored
  experience.
- **The dangerous item is the plausibly-related wrong note, not the irrelevant one.**
  Cuconasu et al. (SIGIR 2024) found the retriever's *highest-scoring but answer-less*
  documents are the most damaging — a single such distractor causes a sharp drop, and
  degradation is progressive. Obviously-unrelated documents were far less harmful.

  **This makes `anchor.confidence` load-bearing.** The harvest stored **161 exact / 112
  basename**. A `basename` match is the textbook plausibly-related-wrong item — right
  filename, wrong file. Under a cap of 3, ranking is the entire policy: rank hard on
  confidence, and consider serving `exact` only until the not-useful rate earns more.
- **Memory poisoning** is a measured attack class (MINJA, MemSecBench, MPBench-style
  studies), and the mechanism is identical to an honest wrong note — nothing in a
  retrieval path distinguishes them, because retrieved memory carries no uncertainty
  signal.

---

## 7. Thresholds — the only defensible number in existence

**There is no published precision threshold** of the form "above X% irrelevant served
items, injection is net-negative versus serving nothing." That absence is the finding:
any threshold adopted is local calibration, not a citation.

The nearest results:

- *Retrieval as a Decision* — unconditional retrieval often **depresses** accuracy
  relative to never retrieving; gating restores parity. The crossover is real and
  observed, but unquantified as a precision fraction.
- *Adaptive Retrieval helps Reasoning — but mostly if it's not used* — on GSM8K/MATH-500,
  static retrieval is **inferior to plain chain-of-thought**, and choosing *not* to
  retrieve is itself a signal of competence.
- **Cuconasu's normative rule is the usable one: precision and reranking matter more
  than recall.** Serve less, served better.
- **Google's Tricorder rule is the only operationalized threshold**: a check must produce
  **fewer than 10% effective false positives** to stay enabled; above that it is disabled.
  It measures *perceived usefulness*, which is the right variable — a check that is
  technically correct but unactionable dies at the same threshold.

`LEDGER-SPEC.md` already adopted exactly this: `not_useful_rate = not-useful /
(acted + not-useful)` per `(kind, phase)` cell, **≥10% probation, 25% retire**. That is
the right rule taken from the right place, and there is nothing better available.

---

## 8. What the design already gets right

Worth stating, since §3 and §6 are critical:

- **Cap of 3 served items**, with the **withheld count printed by reason** (over-cap /
  invalidated / suppressed).
- **Feedback ships in the same step as serving** — "nothing is served before it can be
  measured." This is the discipline most memory systems skip.
- **A retire path** — satisfying CBR's 1995 requirement.
- **Taxonomy frozen before collection** — so no category can be retrofitted to fit.
- **Nested `CLAUDE.md` delivery considered and rejected**, for the right reason:
  *"unmeasurable by construction… It cannot be capped. A file on disk loads whole."*
  Elegant and wrong, and the docs say so.
- **`branch-head` anchor pins held at 0** — a drifting pin re-keys its own `content_key`
  and re-stores the same finding on every commit, which a funnel reports as a clean
  `duplicate: 0`.

---

## 9. The two honest caveats

1. **Someone must supply the file list.** Either the plugin reads its own followups at
   its Phase 1 (Route A / Step 5, "not ours to schedule"), or a human types them.
   **R45** forbids priest injecting them through the handover. There is no third option
   today.
2. **The phase half of the routing table is unvalidated.** `consume-at.json` says so
   itself: *"The KINDS are evidence-backed. Their PHASES are a first cut and are NOT
   validated."* Only the per-cell not-useful rate settles it — Step 7.

---

## 10. The knowledge-base shape — a sphere with a shared core

The natural mental model for this store is spatial: **multiple entry points on the
outside (types of work), levels of specification going inward, specific rules toward
the middle, a shared core at the centre.** That shape already exists in this repo. It
has four shells, all populated, and two of its axes are already fields in the entry
schema.

```
                        ENTRY POINTS
                  consume_at phase × files[]
            plan · implement · verify · code-review · docs
                              │
   ┌──────────────────────────┼──────────────────────────┐
   │   PERIPHERY — specific findings, path-anchored      │
   │   entries.jsonl                            273 rows │   ~all of 407
   │  ┌────────────────────────────────────────────────┐ │
   │  │  REPO SHELL — rules keyed to a path            │ │
   │  │  LESSONS.md                          16 rules  │ │   ~16 of 407
   │  │  ┌──────────────────────────────────────────┐  │ │
   │  │  │  TOOL SHELL — shareable, with a          │  │ │
   │  │  │  runnable reproducer                     │  │ │
   │  │  │  PITFALLS.md                 7 entries   │  │ │   ~15 of 407
   │  │  │  ┌────────────────────────────────────┐  │  │ │
   │  │  │  │  CORE — process, keyed to a phase  │  │  │ │
   │  │  │  │  or a round · everyone's           │  │  │ │
   │  │  │  │  PROCESS-RULES.md         6 rules  │  │  │ │   0 of 407
   │  │  │  └────────────────────────────────────┘  │  │ │
   │  │  └──────────────────────────────────────────┘  │ │
   │  └────────────────────────────────────────────────┘ │
   └─────────────────────────────────────────────────────┘
```

### 10.1 Three parts of the picture are already fields

| The intuition | The field that is already it |
|---|---|
| "levels — some specifications" | `anchor.confidence ∈ exact \| basename \| module \| none` — a specificity ladder, populated **161 exact / 112 basename** |
| "the core is shared" | `tags.scope ∈ repo \| tool \| process`, **failing closed to `repo`**; derivation in `LEDGER-SPEC.md` §3.3 |
| the one graph edge worth having | `superseded_by: null, // id, when a later finding replaces this one` — **in the schema, no writer** |

So the shape is not missing. What is missing is a serving path for anything but the
outermost shell — §3.3 says so outright: *"The cross-repo glob-serving path is therefore
not built."*

### 10.2 The mass runs the other way

The picture invites the assumption of a rich shared core with specifics at the edge. The
corpus says the opposite:

| shell | measured population |
|---|---|
| `repo` | **~all 407** |
| `tool` | **~15 of 407** |
| `process` | **0 in this corpus** |

And the figure that decides whether a shared core can exist at all: **cross-project
defect prediction succeeds in 21 of 622 project pairs — 3.4%.**

The trap is named precisely in §3.3, and it is worth quoting because it refutes the most
natural version of this intuition:

> Sampling the notes that name no file path at all — the obvious candidates for a
> portable lesson — they are still repo-specific: they name functions
> (`getDocumentByHostname`), collections, feature flags, components. **Lacking a path is
> not the same as being portable.**

It is natural to assume the abstract-sounding notes are the shareable ones. That was
sampled, and they are not.

### 10.3 A graph is right for organising and wrong for retrieving

At retrieval there are 273 candidates and a cap of 3. That is a **score-and-rank**
operation, not a traversal. A graph earns its cost when scoring everything is too
expensive; 273 items is nowhere near that threshold, and the traversal would be paid in
the same resource as the reasoning (§4, swamping).

`LESSONS.md` already ruled on this, with the boundary stated:

> At ~16 entries the whole file is under 1.5k tokens — smaller than any sensible
> retrieval budget, so filtering would cost more than loading. A JSONL store with a
> schema, trigger predicates, specificity ranking and match-rate disqualification solves
> a problem that starts at ~200 rules; at one rule per three runs that is ~600 runs
> away. **Revisit when this file passes ~50 entries and `grep` stops being enough — not
> before, and not because the design was already drafted.**

That last clause is a rule written against exactly this move. It should be argued with
deliberately, not routed around.

### 10.4 What the shape is actually for — promotion, not retrieval

The reframe: **the sphere is not an index, it is a promotion ladder.** Nothing about the
shape helps retrieval, but the inward direction encodes something real — *when does a
specific finding become a general rule?* — and each shell already has a written
admission bar:

| shell | admission bar, as written |
|---|---|
| `entries.jsonl` | a finding with evidence and a resolvable anchor |
| `LESSONS.md` | a mechanically checkable `TRIGGER` plus the evidence that produced it. Yield: **~1 rule per 3 runs** |
| `PITFALLS.md` | a runnable reproducer |
| `PROCESS-RULES.md` | recurred in **several clones**, not once — the count and clone spread stated with every rule |

That is an evidence-gated promotion path, and it is the half of the picture that pays.
`PROCESS-RULES.md`'s own header records the discipline: the 62nd run produced six
findings, every one a fresh instance of a rule already present, and they were added as
*evidence to existing rules* rather than as new entries — *"A harvest that only grows is
not being read."*

**What is missing is the mechanism, not the model.** Promotion between shells is entirely
manual prose today. Nothing computes "this claim has now appeared in four repositories,
it belongs one shell inward" — and that computation is what `superseded_by` plus a
content-similarity cluster would actually give.

### 10.5 Consequences

- **Keep the index flat**: `(repo_key, files[], phase)`, ranked on `anchor.confidence`,
  cap 3. Unchanged from §11 below.
- **Build the sphere as the promotion instrument.** A read over `entries.jsonl` that
  clusters near-identical claims across `repo_key` values and reports promotion
  candidates — *"this claim appears in 4 repos, it is `tool`-shaped, consider
  `PITFALLS.md`"*. Read-only, human-approved, like every other suggestion path.
- **Write `superseded_by`.** The field exists with no writer, so the store can only grow
  — and §4 records that an add-path-only store has been a known defect since 1995.
- **Do not build cross-repo serving.** 3.4% transferability, and §3.3 notes it *"would
  have zero population to test against."*

---

## 11. Recommended order

1. **Build Step 4 as two flags, not a subsystem.** `priest-prior-art --files … --phase
   plan --cap 3`, plus a feedback flag writing `acted | not-useful | already-fixed`.
   The reader and the store already exist.
2. **Rank on `anchor.confidence` first, then recency.** Under a cap of 3 the ranking
   *is* the policy, and `basename` matches are the class the RAG literature says does
   the damage. Consider `exact`-only for v1.
3. **Do not build clever retrieval.** Rahman (FSE 2011) found ranking by closed-bug
   count matched FixCache's machinery. Notes attached to these files, ranked as in (2),
   cap 3. Anything more sophisticated is unlikely to beat it and likelier to serve a
   near-miss.
4. **Do not add a run-type key yet.** Ship `phase` — you already have it — measure
   not-useful per `(kind, phase)`, and reach for run type only if that rate says
   file+phase is insufficient. That is Step 7's job and the honest order.
5. **If a run-type axis is added later, key it on what exists at plan time** — branch
   prefix, tier, risk band. Never `work_type` or `domain`; both are post-hoc by design
   (R44, and `domain` is typed `null`).
6. **Keep the delete path exercised, not just declared.** Report retirements per cell
   alongside the not-useful rate; a retire path nothing has used is a claim.

---

## 12. Corrections owed to `RESEARCH.md`

- **The Reflexion citation is doing work it cannot bear.** §"Reflexion / trajectory
  memory" reads it as evidence that distilled memory transfers across runs. It is not:
  Reflexion's buffer is a **retry mechanism over the same task** with a verifier in the
  loop, and nothing in the paper shows a note from task A helping task B. The
  cap-of-3 citation in `LEDGER-SPEC.md:45` is sound — that is a genuine Reflexion design
  choice — but the cross-run claim needs ExpeL / AWM / MemGovern, with their smaller
  numbers.
- **Add Lewis et al. (ICSE 2013).** The negative result is the one that says what to
  build, and its three characteristics are the acceptance test for this whole feature.
- **Add the CBR frame** — Aamodt & Plaza's cycle, and Smyth & Keane on deletion. The
  utility problem is precisely the noise-and-tokens worry, named and partly solved
  thirty years ago.
- **Add Kim et al. (2007) and Rahman et al. (2011)** as the validation *and* the
  refutation of the retrieval key actually in use.

---

## 13. Caveats on the evidence itself

Recorded so the weight is calibrated, in the same spirit as the rest of `docs/`:

- The widely-circulated "2,400 records → 13% accuracy vs 248 records → 39%" pair traces
  only to secondary blog write-ups. Direction established, **magnitude unverified**.
- Cuconasu's "random documents can help by up to 35%" is **contested** by a 2026
  preprint arguing it is a setup artifact. The damaging-distractor half is the part to
  rely on.
- Rahman's exact hit-rate tables were not extracted; the qualitative conclusion is well
  attested.
- Circulating precision percentages for the adaptive-retrieval paper are **unverified**
  against its abstract.
- The Semgrep figure is a **vendor blog** with no published methodology.
- SRE/SOC alert-fatigue numbers (<10% FP, >20% alert-to-incident) are **vendor surveys**,
  directionally consistent with Tricorder's 10% but evidentially weak.

---

## Sources

- [Reflexion (Shinn et al., NeurIPS 2023)](https://arxiv.org/pdf/2303.11366)
- [ExpeL: LLM Agents Are Experiential Learners (AAAI 2024)](https://arxiv.org/html/2308.10144v2)
- [Agent Workflow Memory](https://arxiv.org/abs/2409.07429)
- [Voyager](https://arxiv.org/abs/2305.16291)
- [Agentic Context Engineering](https://arxiv.org/abs/2510.04618)
- [Dynamic Cheatsheet](https://arxiv.org/abs/2504.07952) · [EACL 2026](https://aclanthology.org/2026.eacl-long.333/)
- [How Memory Management Impacts LLM Agents (ACL 2026)](https://aclanthology.org/2026.acl-long.27.pdf)
- [Context Rot (Chroma, 2025)](https://www.trychroma.com/research/context-rot)
- [The Power of Noise (Cuconasu et al., SIGIR 2024)](https://arxiv.org/pdf/2401.14887) · [contested](https://arxiv.org/html/2607.03615)
- [Retrieval as a Decision](https://arxiv.org/html/2511.09803)
- [Adaptive Retrieval helps Reasoning — but mostly if it's not used](https://arxiv.org/abs/2602.07213)
- [AgentPoison](https://arxiv.org/pdf/2407.12784) · [MemSecBench](https://arxiv.org/abs/2607.27080) · [Memory Poisoning Attack and Defense](https://arxiv.org/abs/2601.05504)
- [Remembering To Forget (Smyth & Keane, IJCAI 1995)](https://folk.idi.ntnu.no/agnar/CBR%20papers/Smyth_1995_Remembering.pdf)
- [The Utility Problem Analysed (Smyth & Cunningham)](https://link.springer.com/content/pdf/10.1007/3-540-59286-5_54.pdf)
- [Predicting Faults from Cached History (Kim et al., ICSE 2007)](https://thomas-zimmermann.com/publications/files/kim-icse-2007.pdf)
- [BugCache for Inspections: Hit or Miss? (Rahman et al., FSE 2011)](https://earlbarr.com/publications/hitmiss.pdf)
- [Does Bug Prediction Support Human Developers? (Lewis et al., ICSE 2013)](https://research.google.com/pubs/archive/41145.pdf)
- [Tricorder (Sadowski et al., ICSE 2015)](https://research.google.com/pubs/pub43322.html) · [Software Engineering at Google, ch. 20](https://abseil.io/resources/swe-book/html/ch20.html)
- [MemGovern](https://arxiv.org/pdf/2601.06789) · [Structurally Aligned Subtask-Level Memory](https://arxiv.org/pdf/2602.21611)
