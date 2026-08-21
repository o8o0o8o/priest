# MEMORY — collecting findings from runs and serving them back

**Status: proposal, for agreement. Nothing here is built.**

This doc answers four questions and nothing else: **what** we collect, **where** it is
stored, **when** it is loaded, and **how** impact is measured. Each answer carries the
evidence that produced it. Where the evidence says "this cannot be measured yet", that
is written down as the answer rather than filled in with a plausible number.

Two constraints frame everything below and are not negotiable here:

- **R45.** Anything this system produces reaches a run through the plugin's own Phase 1
  or through a human. Never through priest's handover. A plan priest seeded is a plan
  priest cannot then judge at `SKILL.md` 2e.
- **Rule 0.** `auto-task-plugin` never gains a field "for the dispatcher". Everything
  collected here is already written by the plugin today.

---

## 0. The problem, measured

423 parked findings across 60 runs in 12 repos — every one a defect or hazard written by
a reviewer who had just read that code — and no run has ever read one.

The literature has a name for the mechanism and a number for it. Self-admitted technical
debt is removed **54.4% of the time by the same developer who introduced it**
(da Silva Maldonado et al., ICSME 2017). Debt handed to a *different* future actor is the
least likely to ever close. Our 423 are the extreme case of that: not handed to a person
at all, but to a hypothetical future run, keyed only by file path.

**This exact object is unstudied.** Every SATD/TODO/wontfix paper studies debt attached to
a *live* artifact — a comment someone can still see, a ticket someone can still search.
A detached side-channel record that a later, different actor must proactively retrieve is
structurally distinct from anything in the literature. We are not reproducing a known
result; we are building in a gap. That is a reason for humility about the design, not a
reason to skip it.

---

## 0b. The corpus is now frozen (done, 2026-08-21)

`~/.claude/priest/corpus/` — 60 verbatim `STATE.json` copies plus a tab-separated index
(seq, repo root, branch, phase, branch-tip epoch, source path, sha256). 2.2 MB. Outside every
repository, so no `auto-task-gc` run can take it. All 60 verified against source by sha256.
Re-measured from the frozen copy: 407 followups, 16 deferred, 69 fail/drift/reopened —
identical to the live read, so the snapshot is faithful.

Two things the freeze itself taught, both worth keeping:

- **One run's branch ref is already gone**, and it lives under `.auto-task-archived/` rather
  than `.auto-task/`. The TTL in §2.1 is not a forecast; attrition has already started.
- **The corpus is 12 repos, not 13.** The 13th was an artefact of a path-stripping rule that
  handled `.auto-task/` and not `.auto-task-archived/`, so one run's repo root was left as a
  full file path and counted as its own repo. Every per-repo figure quoted before this
  paragraph was corrected; per-finding and per-run figures are unaffected, because the bug
  only touched the grouping key. This is `PROCESS-RULES.md`'s second rule — first-match
  anchors break the day a second match appears — landing on the person who wrote it down.

## 1. What we collect

### 1.1 The sources that exist

Measured by read-only sweep over 60 `STATE.json` files:

| source | count | status |
|---|---|---|
| `followups[]` | 407 | collected today by `priest-prior-art` |
| `gates.code_review.deferred[]` | 16 | collected today |
| `history[]` where `result` ∈ fail/drift/reopened | 69 | hand-harvested once into `PROCESS-RULES.md`; **not** collected by any command |
| `gates.code_review.rounds[]` | 148 | **unused** |
| `gates.gate_b.passes[]` | 92 | **unused** |
| `dimensions[]` | **0** | **the field does not exist in any of 60 runs** |

Two corrections fall out of that table and belong in the roadmap, not here:

- `ROADMAP` A3 plans "Q4 from `dimensions[]`". That source is **absent**, not sparse.
  Risk-dimension information exists only inside prose trigger strings.
- `bin/priest-estimator`'s header claims its self-supervised label "lands every single
  time". Measured: **27 of 48** `done` runs (56%) carry both `estimate.tokens_output` and
  `actuals.tokens_breakdown.output`. The claim is overstated and the header should say 56%.

### 1.2 Store the distilled lesson, not the trajectory

The strongest evidence for *what* to write is Reflexion's ablation: self-reflection
delivers **+8 points absolute over episodic memory alone** — over simply re-reading the
previous trajectory (NeurIPS 2023, Fig. 4c). Removing the reflection step entirely
collapses the gain to zero (Table 3, HumanEval-Rust: base .60 / no-reflection .60 /
full .68). The paper's own conclusion: *"blind trial and error debugging techniques
without self-reflection are ineffective on harder tasks."*

So: an entry is a **distilled claim with its evidence**, never a transcript excerpt. This
is also what `PROCESS-RULES.md` already does by hand — "22 entries, 6 of 11 clones" is
the distillation, and it is why that file is readable at all.

Two limits to carry, both from the same literature:
- ExpeL runs **extraction with a stronger model than the actor** (gpt-4 for insight
  extraction, gpt-3.5-turbo for acting) because the weaker model "hallucinated more" at
  extraction. Distillation quality is the bottleneck, not retrieval.
- Reflexion measured **zero gain on a weak model** (starchat-beta, .26 → .26). Self-
  correction is emergent. A cheap model cannot do the distilling.

### 1.2b Distil once. Never distil a distillation.

The counter-evidence to §1.2 is the sharpest single result in this research pass, and it
constrains the design hard. In a controlled ARC-AGI experiment, an agent solving a puzzle
set at **100% accuracy** was handed the correct answers and asked to consolidate them into
long-term memory. After **10 rounds of consolidation, accuracy on the same set fell to
52.6%** (arXiv:2605.12978). The ablation isolates the *consolidation step* — not the
underlying data — as the cause, with three named failure modes: **misgrouping** (combining
structurally different cases by surface similarity), **overgeneralization** (stripping the
boundary conditions off a locally-valid rule), and **overfit**. The authors' prescription:
treat raw episodes as first-class evidence and gate consolidation explicitly rather than
firing it after every interaction.

Reflexion says distil; this says re-distilling destroys. Both are right, and the
reconciliation is a rule:

- **One distillation hop, from the source.** A finding is distilled from the run that
  produced it, once, and never re-distilled from other distillations.
- **The raw entry stays** as the distilled claim's evidence. This is exactly the shape
  `PROCESS-RULES.md` already has — a rule, plus "22 entries, 6 of 11 clones", plus the
  measured failure quotes. The provenance is what makes it auditable and what stops the
  claim drifting away from what was observed.
- **Never re-extract from what was served.** mem0's production audit is the cautionary
  number: a 32-day, 10,134-entry store was **97.8% junk** on manual review, and one
  hallucinated fact self-amplified to **808 duplicate entries** through an unguarded
  retrieve-then-re-extract loop (mem0 GitHub #4573). Notably, upgrading the extraction
  model did *not* materially reduce the junk rate — this is a pipeline-topology bug, not a
  model-quality one.
- **Do not chain self-generated artifacts.** ExpeL measured that feeding reflection-style
  self-critiques into insight extraction was *disadvantageous*, "possibly due to reflections
  sometimes outputting hallucinations."

### 1.2c Verify before storing

Voyager commits a skill to its library only after it survives environment feedback,
execution-error feedback, and a separate critic agent's verification; failures are logged
and **never indexed**. Its ablation shows the library is what stops progress plateauing.
CRITIC makes the same point from the other side: tool-grounded critique beats ungrounded
self-critique, and self-critique alone gives minimal improvement.

For us the verification is free and already written: a parked finding was produced by a
reviewer who had read the code, and its anchor either still resolves or does not (§2.2).
An entry whose anchor does not resolve is not stored as a hedged entry — it is not stored.

### 1.3 What we do not collect

- `actuals.tokens_*` as a quality measure — already forbidden, `USE-CASES.md` §2.1.
- Self-reported usefulness as the primary signal. See §4.2; it gets the *sign* wrong.
- Anything requiring a new plugin field. Rule 0.

---

## 2. Where it is stored

### 2.1 A dedicated ledger, written when the finding is made

**This supersedes the harvest-as-architecture proposal.** Reading findings back out of
surviving run state is scavenging: it inherits six drifting shapes, day-resolution
timestamps, prose that needs a regex, and a deletion clock. Findings need a store of their
own, written at the moment a reviewer parks one.

The plugin already contains that mechanism, built and debugged, for a different record:

| | `outcomes.jsonl` (exists) | `findings.jsonl` (proposed) |
|---|---|---|
| written by | `record-outcome.sh`, a `Stop` hook | the same hook, one more append |
| path | `<main-tree>/.auto-task/outcomes.jsonl` | `<main-tree>/.auto-task/findings.jsonl` |
| scope | clone-wide, via `hooks/lib/clone-scope.sh` | identical, same helper |
| survives gc | **yes** — gc prunes branch *folders*, not this file | yes, same mechanism |
| consent | opt-in by `touch`; delete to opt out | identical |
| network | none — "no data leaves the machine" | none |
| failure | fail open, every path exits 0 | identical |
| findings | **the count only: `"followups": 6`** | the findings themselves |

**The proposal in one line:** the outcome ledger already records *how many* findings a run
parked. It does not keep *which*. Every other part — clone-wide path, survival, opt-in gate,
fail-open policy — is already built and already correct.

`hooks/lib/clone-scope.sh` exists *only* because a cross-run ledger resolved per-worktree
"fragments into nothing". That is precisely our problem, already diagnosed and already fixed
by them, for a different file.

**Rule 0 is not violated.** The argument is that the plugin should keep the findings it
already counts, in the ledger it already maintains, for its own `auto-task-stats` reader.
It mentions priest nowhere, and the file would be worth writing if priest did not exist.
priest is a consumer.

**What the write side gains beyond survival:** at `Stop` the run knows its own diff and
commit SHA, so anchors are exact and free — the 61.2% extraction reach and 20.4% ambiguity
in §2.2 are artefacts of reading prose after the fact, not facts about findings. Plus a real
timestamp, one shape from the start, and upstream resolution marked by the run that resolved
it rather than inferred by us.

**Harvest is demoted to a one-time backfill.** The 423 already written are seeded from the
frozen corpus (§0b) once, and never again.

**The adoption problem, measured:** the pattern exists and is almost unused — **8 outcome
rows, in 1 of 13 repos.** Twelve clones never ran `touch .auto-task/outcomes.jsonl`. The
opt-in gate that makes it privacy-respecting is the same gate that makes it empty. That
trade-off is correct and should stay; it means the first honest reading of any new ledger is
its opt-in rate.

### 2.2 Anchors must be content-addressed, not positional

Of 245 distinct (repo, path) pairs named by parked findings, resolved against current HEAD:

| | count | share |
|---|---|---|
| resolves to exactly one live file | 161 | 65.7% |
| **no longer in the tree** | 34 | **13.9%** |
| ambiguous — several files share the basename | 50 | 20.4% |

Only 61.2% of the 423 name an extractable path at all, and 42.3% name a line number. So
roughly **40% of parked findings are confidently serviceable today**; 14% would be served
as pure noise.

Line numbers are worthless as anchors and file paths are weak ones. The precedent to copy
is Semgrep's **`match_based_id`** — an identity that survives code being moved — as
opposed to its positional `syntactic_id`. `bin/priest-rework` already does exactly this
via blame-of-the-parent; the store should reuse that mechanism rather than invent one.

### 2.3 Eviction, and what it does not bound

ExpeL's rule, verbatim in spirit: a new insight starts at importance 2; UPVOTE/EDIT
increments, DOWNVOTE decrements, **zero is a hard delete**. Worth copying — but note what
its authors concede twice: the rule bounds the pool against *bad* insights and explicitly
**not** against *volume*. They defer volume control to future retrieval work that they
neither implement nor evaluate.

Decay has a measured shape and we should use it. SATD removal is concentrated in the very
next release and then flattens for years (Potdar & Shihab, ICSME 2014, n=101,762 comments).
Semgrep's telemetry (50,000+ repos) reports findings aging past **90 days** are
"significantly less likely to ever be resolved". TODOs average **166 days** to resolution
when resolved at all (Wang et al., TOSEM 2024, n=2,863).

So an entry gets a **last-confirmed timestamp**, and an entry whose anchor no longer
resolves is **retired automatically**, not served with a hedge. 13.9% of ours are already
in that state.

**Retire by invalidation, not deletion.** Zep's bi-temporal model is the precedent worth
copying: every fact carries two independent timelines — `valid_at`/`invalid_at` (when it was
true of the world) and `created_at`/`expired_at` (when the system believed it). A
contradicted fact is not deleted; its `invalid_at` is set and a new edge is written. That
buys a second query we specifically need: *"what did the system believe when it acted"* —
i.e. what a run was actually told at its gate. Deleting the entry destroys the audit trail
that any impact measurement in §4 depends on.

### 2.4 Local-first, gitignored, schema-versioned

Same reasoning that keeps `decisions.jsonl` and `snapshots/` out of git: the rows are
**identified** — repo paths, branch names, task titles, human free text. A store shipped
to other people must default to local, and must never be the thing that leaks a client's
identity. `schema` field on every row, as `decisions.jsonl` already has.

---

## 2b. Tagging — how a finding finds its moment

A path says *where* a finding applies. It does not say *when* anyone can act on it. Four
tags per finding, and only one of them is a judgement:

| tag | answers | set how | vocabulary |
|---|---|---|---|
| `where` | which code | **exact at write time** — the run knows its diff | path, or a glob for cross-cutting |
| `kind` | what sort of thing | the one distillation judgement | `defect` `hazard` `test-gap` `drift` `convention` |
| `scope` | may it leave this repo | from `kind` + repo-specific identifiers; **fails closed to `repo`** | `repo` `tool` `process` |
| `consume_at[]` | which phase should see it | **fixed table lookup from `kind`** | the plugin's phase names |

**`consume_at` is derived, never guessed.** A model deciding when its own finding should
resurface is unfalsifiable; a table is testable with near-miss fixtures the way
`lib/classify.jq` is. The table:

| kind | serves at | why not elsewhere |
|---|---|---|
| `defect` | `plan`, `code-review` | reviewer should know it is already known |
| `hazard` | `plan`, `implement` | actionable while writing, not while reviewing |
| `test-gap` | `plan`, `verify` | the fixture gets written at verify |
| `drift` | `plan` only | a scoping warning; nothing to do later |
| `convention` | `implement` only | not a decision, so never at plan |

**`plan` is on four of five rows.** So the table's measurable value is *suppression* at plan
time and *reachability* after plan — not clever moment-picking. Say that out loud rather than
overselling the routing.

**`scope` is a safety tag.** Cross-project transfer succeeds in 3.4% of project pairs
(§5b.2), so a `repo`-scoped finding must be structurally incapable of serving elsewhere, not
merely unlikely to.

### Delivery points that actually exist

1. **Plan time** — plugin Phase 1 filters `consume_at ∋ plan · where ∩ blast_radius · scope
   ok · cap 3`. Route A; the diff-time equivalent from §3.1; what R45 permits.
2. **Any phase — `UserPromptSubmit` injection.** `hooks/inject-history-reminder.sh` already
   does exactly this: stdout injected into context, opt-in, settings-gated, off by default.
   This is what makes "right time" real for phases after plan.
3. **Path proximity — nested `CLAUDE.md`.** Claude Code loads a subdirectory `CLAUDE.md`
   *lazily*, only when a file in that directory is read — proximity is the glob, no hook, no
   plugin change, firing exactly when the code is touched. **Objection:** it writes generated
   files into the working tree. Weigh against "never edit a run's source files from outside
   the run" before adopting.

### What is weak about this

- **The table is a guess until measured.** Nothing in the research says a test-gap is best
  surfaced at plan rather than verify. The not-useful rate per `(kind, phase)` cell is what
  corrects it — publish that breakdown from the first serving or the table becomes folklore.
- **Five kinds are frozen now, deliberately.** ODC-style classification requires the taxonomy
  fixed *before* collection, or a category can be retrofitted to make any pattern appear. A
  sixth kind requires a near-miss fixture arguing for it.
- `table_version` on every row, so changing the table re-derives rather than leaving old rows
  on old rules.

## 3. When it is loaded

### 3.1 The single strongest result in this entire research pass

Infer, deployed at Meta, **same analysis and same sub-20% false-positive rate**:

| deployment | fix rate |
|---|---|
| batch mode — nightly, whole-codebase | **~0%** |
| diff time — bot comments on the diff at submission | **>70%** |

Independently reproduced by Semgrep across 50,000+ repos and 400+ orgs: findings detected
at PR time are fixed in **4.8 days**; the *same finding types* caught only in batch scans
take **43 days** — a 9× difference.

Our 423-with-0-reads is not a storage failure and not a relevance failure. **It is batch
mode.** The findings were saved, correctly, in a place nobody was standing at the moment
they mattered.

### 3.2 Corollaries, each measured

- **Scope to the diff.** Tricorder shows results on changed lines by default. A check
  surfaced only on *new* code measurably reduced *existing* instances of the same
  anti-pattern elsewhere over time (Sadowski et al., ICSE 2015, Fig. 8) — new-code
  enforcement drained old debt better than presenting the backlog.
- **Never build a backlog UI.** Google, explicitly: dashboards were *"only useful for
  analysis writers"*, not for driving fixes (ICSE 2015 §VII). Ordinary developers are shown
  no backlog view at all. Any "browse the findings store" feature we build is for us, and
  should be labelled as such.
- **Freshness beats venue.** Google's *earlier* FindBugs-at-code-review attempt also
  failed — not because review was the wrong venue but because results were *"stale or
  delayed"*. Latency budget was <5–10 minutes against a review that averages >1 hour.
- **Surfacing is necessary, not sufficient.** Gao et al. (FSE 2021) proactively submitted
  18 PRs that resurfaced obsolete TODOs *with the fix already written*: 9 merged, 4
  rejected, 5 left open. **~50% uptake is the ceiling**, with the work done.

### 3.3 The mechanism: description-routed, not always-on

Seven independently-built tools have converged on the same five loading modes: always-on
concatenation, glob/path-scoped attachment, **description-matched model-decided inclusion**,
manual invocation, and agent-managed just-in-time memory. The newest convergence — Claude
Skills' L1→L2 split, Cursor's Agent Requested, Windsurf's `model_decision` — is the third:
a one-line description always in context, the body pulled in only if the model judges it
relevant.

Always-on is the mode to avoid, and every vendor caps it: CLAUDE.md *"target under 200
lines... files over 200 lines consume more context and may reduce adherence"*; Cursor
*"keep rules under 500 lines"*; Windsurf hard-caps 12,000 chars workspace / 6,000 global;
Copilot recommends ~2 pages.

The measurements behind those caps:
- Performance degrades **monotonically with input length even on trivially simple tasks**,
  well inside the stated context limit, across 18 models tested; a single distractor
  measurably hurts accuracy (Chroma, *Context Rot*, 2025).
- Retrieval accuracy is U-shaped in position — worst in the middle (Liu et al., *Lost in
  the Middle*, TACL 2024).
- Instruction-following plateaus around **~68%** at ~500 simultaneous instructions, and
  putting critical constraints first stops helping past roughly **N≈150** (IFScale,
  arXiv:2507.11538).
- Reflexion bounds retrieved memory to **Ω = 1–3 experiences**, explicitly to fit context.

**And serving it is not the same as it being used.** AWM measured that when workflows were
exposed as callable actions, *"agents call workflow actions in merely 18.5% of the tasks"* —
available memory went unused in four cases out of five. Worse, AWM's action-F1 came out
*slightly below* the no-memory baseline, which the authors attribute to workflows steering
the agent toward stored actions "not always relevant to the particular environment state."
A served item can make the outcome worse, not merely fail to help. This is the same finding
as the RAG distractor literature: irrelevant retrieved passages actively mislead rather than
being harmlessly ignored (ACL 2025, arXiv:2505.06914), with up to 80% accuracy collapse
under hard distractors (arXiv:2601.07226).

**Therefore: cap what is served.** Not "all prior art for these files" — the top few, and
a count of what was withheld. Our strict measurement shows a max of 12 hits on a single
run; serving 12 items is serving noise.

### 3.4 The hard limit we cannot engineer around

Claude Code's own docs state that a rule file is delivered as a message, not baked into
weights: *"Claude reads it and tries to follow it, but there's no guarantee of strict
compliance."* Hard enforcement requires a hook.

**priest may not ship a hook.** That is an invariant, and it is load-bearing, not a
preference. The consequence is direct and must not be wished away: **anything that must
never be skipped cannot live in this store.** It belongs in the plugin as a gate, argued
on its own merits. The store is advisory by construction. Design it as advisory and it is
honest; design it as a control and it is a control with no enforcement.

---

## 4. How impact is measured

### 4.1 The metric to copy

Tricorder's **"effective false positive"**, verbatim: *"any report from the tool where a
user chooses not to take action to resolve the report."* Correctness in the abstract is
irrelevant — *"developers will decide whether an analysis tool has high impact, and what a
false positive is."*

Their operating thresholds, from full-year 2014 click logs: not-useful rate ≥10% puts an
analyzer on **probation**, ≥25% is a **kill switch**; best analyzers run 0–3%, the whole
fleet ~5%.

This is the right primary metric for us because it is cheap, per-item, and available from
observation one. And note what it actually measures: of 368+340 manually-coded real-world
suppressions, only **4–5% were true false positives** — 61% were "unactionable" and 34%
deliberate deferral (*Quieting the Static*, arXiv:2311.07482, 1,425 repos). The
not-useful signal is an **actionability** signal, not an accuracy signal. That is the
thing we want to know.

### 4.2 What not to measure, with the reason

**Self-reported usefulness gets the sign wrong.** METR's 2025 RCT (16 developers, 246
tasks, task-level randomization): developers predicted a 24% speedup, and *after
finishing* still perceived a 20% speedup — while measured **19% slower**. Peng et al.
(n=95) found the opposite error, self-report *under*-estimating a real 55.8% gain. In one
direction or the other, self-report is not a usable proxy — and this is a validity
problem, not a sample-size problem. More observations do not fix it.

**Volume proxies are not quality.** Already `R10` here; the external corroboration is
GitClear's 153–211M-line analysis, where duplicated blocks rose ~8× and refactoring fell
from 25% to under 10% of changed lines — a volume metric moving *opposite* to quality.
DORA's own 2023 report warns against exactly this use of its metrics.

**"Lessons captured" is not a metric.** GAO-02-195 found NASA's proposed measure was
"number of lessons read per period" — a count with no denominator. Weber & Aha (AAAI 2000),
surveying deployed systems at NASA Goddard, Army CALL, DOE and Lockheed: *"we learned that
LL systems, although well-intentioned, are rarely used."* Our 423/0 is the same finding,
independently reproduced, at small scale.

**Postmortem action-item closure is not evidence of reduced recurrence.** Google's SRE
Workbook tracks closure but cites no study linking it to recurrence; its evidentiary basis
is a single anecdote. Circulating numbers like "<40% closed within 90 days" trace to
unsourced blog arithmetic, not studies.

### 4.3 The attribution problem, stated honestly

Outcome-level attribution — "this retrieved item caused this better outcome" — is an
**unsolved problem on current published evidence**, not merely an under-resourced one.
Case-based reasoning, a sub-field built specifically around retrieved-case reuse, has after
30+ years *"no benchmark datasets nor performance metrics"* for comparing reuse
effectiveness (Aamodt & Plaza, 1994, and since). Confounding (the engineer who consults the
store is the engineer who writes good code anyway), selection, and the absence of a
decision-level counterfactual all converge.

This is the same posture `priest-analyze` already takes by refusing to read the diff and
saying so. Keep it.

### 4.4 What is legitimate at n≈20, and what needs 100+

**Legitimate now:**
- Fix the taxonomy **before** collecting — a post-hoc category can always be retrofitted
  to make a pattern appear. Same discipline as `classify.jq`'s near-miss tests.
- Dual-ledger capture rate, so instrumentation failure is caught before it contaminates
  readings — `R46`'s two-rates-never-one, already built.
- **Not-useful rate per served item** (§4.1). Cheap, per-item, works from n=1.
- Raw recurrence **counts** against a pre-fixed taxonomy: "class C recurred" = ≥2 tagged
  events in a window. Countable at any n.
- Case narratives. At this scale a narrative is legitimate evidence; a "% improvement" is not.

**Needs n≈100+, or is not achievable at small n at all:**
- Any recurrence **rate** or trend line. ODC-style distribution comparison needs hundreds
  to thousands of classified defects; at n=8 a single event swings a rate by >10 points.
- Any ITS / DiD / stepped-wedge estimate reported with a CI implying precision.
- Any causal claim that a served item improved an outcome. The cheapest honest design is a
  **task-level randomized hold-out** with **enforced** non-access — and METR's own Feb 2026
  follow-up found 30–50% of developers avoided submitting tasks into the arm where they
  expected the most help, so voluntary compliance is a measured failure mode, not a
  hypothetical. Realistic minimum is closer to METR's ~250 task instances than to 20.

---

### 4.5 Measure the store, not only the outcome

There is **no published, validated metric for memory quality independent of a downstream
task.** Every system surveyed is scored by an end-task proxy — QA accuracy, success rate,
believability. That is an open problem, not an oversight we can solve here, but it has a
direct practical consequence we must design around:

mem0's LOCOMO scores looked respectable while a real 32-day store was **97.8% junk**. The
end-task proxy did not notice, because the benchmark's questions happened not to probe the
junk. A store can rot invisibly behind a healthy-looking outcome metric.

So we measure the store directly and cheaply, from observation one:

| reading | how | why it is not the outcome metric |
|---|---|---|
| **anchor resolution rate** | share of entries whose anchor still resolves to exactly one live file | already 65.7%; falling is rot |
| **duplicate rate** | entries making the same claim about the same anchor | mem0's 808-from-one is what this catches |
| **served-and-withheld counts** | printed on every serving | `R39`'s discipline: a store that cannot report its own precision is indistinguishable from a noisy one |
| **not-useful rate per item** | §4.1 | actionability, the thing we actually want |
| **age distribution** | against the 90–180 day decay curve (§2.3) | tells us when to stop serving, before someone tells us |

And the caution that goes with all of it: **reported numbers in this field vary more by who
ran the evaluation than by which architecture was used.** The same two memory systems have
been scored 58%, 75%, 84% and 92.5% on the same benchmark depending on the harness and who
ran it, and one vendor's own landing page differs from its own paper by ~25 points. We
should not expect to beat that by being careful; we should expect our own numbers to be
comparable only against themselves, run the same way. That is an argument for a fixed
harness in `tests/`, not for a leaderboard.

## 5. Would it ever fire? The demand measurement

Across 48 runs with resolvable branch diffs, 489 distinct (repo, file) pairs touched:

| touched by | files |
|---|---|
| 1 run | 378 (77.3%) |
| 2 runs | 46 |
| 3 runs | 48 |
| 4–7 runs | 18 |

Hit rate, bounded from both sides because a single number here would be a choice
disguised as a measurement:

- **Loose** — basename match, findings from any run: **44 of 48** runs get ≥1 hit.
- **Strict** — exact path, findings from strictly *earlier* runs only: **15 of 48** (31%),
  **median 0**, max 12.

The gap between 31% and 92% is basename ambiguity plus temporal ordering, and the truth is
inside it. The shape matters more than the midpoint: **the distribution is concentrated,
not uniform.** Most runs get nothing; a few get a lot.

Consequence for §4: "did prior art fire on this run" is the **wrong** metric. It will read
as failure on the 69% of runs where there was legitimately nothing to say. The right metric
is per-served-item not-useful rate (§4.1), plus hit rate on the hot files specifically.

---

## 5b. Shipping it to other people

Three properties change the moment this is not just one person's local store.

### 5b.1 An ingesting store is an attack surface

This is the finding most easily missed, because it does not look like a security question.
A store that harvests findings from runs, and serves them back into a later run's planning
context, is a **persistent-state injection target**. Unlike prompt injection, it does not
reset between sessions.

- **MINJA** (arXiv:2503.03704) achieves **>95% injection success and >70% attack success
  with query-only interaction** — no access to the memory store required — while minimally
  disrupting normal function, which is what makes it hard to notice.
- **MemoryGraft** (arXiv:2512.16962) crafts entries that masquerade as legitimate successful
  experiences and injects them via **benign-looking content such as README files**.

That second one is not hypothetical for us. Our entries are distilled from `followups[]` —
free text written during a run that read repository content. A repo whose files contain
crafted text can shape what a later run is told about it. Existing prompt-injection defences
(input moderation, session isolation) do not cover persistent state.

The mitigations that follow from the design already chosen, rather than new machinery:
one distillation hop with retained provenance (§1.2b) means every served claim can be traced
to the run and file that produced it; invalidate-not-delete (§2.3) means a poisoned entry's
history survives its retirement; capping what is served (§3.3) bounds blast radius; and
**never re-extracting from served content** (§1.2b) is what breaks the amplification loop
that produced mem0's 808 duplicates from one false fact.

### 5b.2 Which tier travels — now measured, and it is discouraging

We have three tiers and they are not equally portable. The evidence is now in, and it is
worse than the optimistic reading:

| tier | our file | travels? | evidence |
|---|---|---|---|
| path-keyed prior art | `LESSONS.md` | **no** | repo-local by construction; no literature even claims otherwise |
| tool/language traps | `PITFALLS.md` | **partially, with a penalty** | STAF: +11pt F1 within-project vs **+6pt cross-project** — roughly half the benefit survives the move |
| process rules | `PROCESS-RULES.md` | **believed, not measured** | practitioners' consensus; the evidence is qualitative |

The governing number: **cross-project defect prediction succeeds in only 21 of 622 project
pairs — 3.4%** (Zimmermann et al., 2009). A model trained on one codebase almost never
transfers usefully to another. Anything path- or code-shaped should be assumed not to
travel until measured, and the burden of proof sits with the claim that it does.

That maps cleanly onto the split this repo already has, which is a genuine vindication of
the existing three-file taxonomy — `PROCESS-RULES.md` says it is shareable, `PITFALLS.md`
says it is shareable, `LESSONS.md` says "no — project-local". Those labels were right. What
changes is confidence: the middle tier carries a measured ~50% penalty when it moves, and
the top tier's portability is still an assertion.

A practical consequence for a tool other people install: **ship the process and pitfall
tiers as content, and ship the path tier as an empty store.** A new user should inherit the
rules and none of the entries.

### 5b.3 Privacy is not a setting, it is the default

The rows are identified: repo paths, branch names, task titles, human free text. Findings
derived from client code are the sharpest case — a distilled claim about a file can carry a
client's architecture in it even after the path is stripped.

Two incidents mark out what actually gets punished, and they are different failures:

- **Homebrew (2016)** — analytics enabled by **opt-out with no consent prompt**. The
  collection itself was modest; the *default* was the offence.
- **Audacity (2021)** — the backlash tracked **vague legal wording** about data use,
  largely independent of what was actually collected.

So the exposure is the default and the description, not the payload. Consequences:
local-first storage, gitignored, no default endpoint, no bundled token, nothing leaves
without an explicit act, and a plainly-worded statement of what a row contains. Sentry's
three-layer redaction (client-side hook, server-side rules, self-hosted relay) is the
pattern to copy if sharing is ever added — redact before transmission, not after.

This is the same rule that already keeps `decisions.jsonl` and `snapshots/` out of git, and
the same rule that keeps real repo names out of this file.

### 5b.4 Governance and schema, from what real projects do

- **No special review track for rule content.** Every mature example converges here —
  Next.js's `AGENTS.md` is actively reviewed as ordinary code; OPA gates policy with
  `opa test` plus fail-safe bundle rejection; Semgrep co-locates test fixtures with rules.
  Our equivalent already exists: `tests/classify.test.sh`'s near-miss requirement. Extend
  it to store entries rather than inventing a review process.
- **Give entries a status lifecycle, not just a timestamp.** Sigma rules carry
  `experimental → stable → deprecated` with **typed supersession links**. Semgrep and CodeQL
  version their packs but have no per-rule deprecation policy — a confirmed gap, so copy
  Sigma here, not them.
- **Version the entries separately from the container.** SARIF's own direction of travel;
  Confluent's `BACKWARD`/`FORWARD`/`FULL` compatibility vocabulary is the cleanest way to
  state what a migration promises. `decisions.jsonl` already carries `schema: 1`.
- **Staleness is normal, not exceptional.** "Up-to-dateness" accounts for **39% of all
  documentation issue reports** (Aghajani et al., ICSE 2019/2020) — the closest thing to a
  real staleness base rate. Budget for retirement as routine work, not cleanup.

## 6. Decisions to ratify

1. **Dedicated storage, written at creation time** — `findings.jsonl` beside
   `outcomes.jsonl`, clone-wide, same `Stop` hook, same opt-in gate (§2.1). Proposed to the
   plugin on its own merits. Harvesting the frozen corpus is a **one-time backfill**, not
   the architecture.
2. **Widen sources** to `history[]` fail/drift/reopened (69 available), `rounds[]` (148),
   `passes[]` (92). Drop `dimensions[]` from all plans — it does not exist.
3. **Store distilled claims with their evidence** (§1.2), extracted by a strong model —
   with **one distillation hop only**, the raw entry retained as provenance, and no
   re-extraction from anything the store has served (§1.2b). Consolidation is the measured
   failure mode: 100% → 52.6% over ten rounds on the same data.
4. **Verify before storing** (§1.2c). An entry whose anchor does not resolve is not
   stored hedged — it is not stored.
5. **Content-address anchors** via the blame mechanism `priest-rework` already has;
   **invalidate** rather than delete when an anchor stops resolving (13.9% already
   qualify), so "what was this run told" stays answerable for §4.
6. **Serve at plan time, scoped to the blast radius, capped at a few items** with a count
   of what was withheld — never as a browsable backlog (§3.1–3.3).
6b. **Tag on four dimensions** (§2b): `where` exact at write time, `kind` the single
   judgement, `scope` failing closed to `repo`, `consume_at` a **fixed table lookup**.
   Publish not-useful rate per `(kind, phase)` cell, or the table becomes folklore.
7. **Serve through Route A or Route B only.** R45 unchanged.
8. **Primary metric is per-item not-useful rate**, with Tricorder's thresholds as the
   starting point: ≥10% probation, ≥25% retire the source (§4.1).
9. **Publish the hit rate and the withheld count** on every serving, the same discipline
   as `R39`'s extraction rate. A store that cannot report its own precision is
   indistinguishable from a noisy one.
10. **Measure the store itself**, not only outcomes (§4.5) — anchor-resolution rate,
   duplicate rate, age distribution. mem0's store was 97.8% junk while its end-task
   scores looked fine.
11. **Local-first, gitignored, schema-versioned**, because the rows are identified (§2.4).

## 7. Open — genuinely undecided

- ~~**Route A or Route B**~~ **— largely settled by §2.1.** The write side belongs to the
  plugin regardless of which route the read side takes, because the findings are the
  plugin's own records and its own `auto-task-stats` reader wants them. What remains open is
  narrower: whether Phase 1 *also* reads `findings.jsonl` natively (Route A) or whether a
  human carries it in (Route B). Route B works against a ledger that already exists, so it
  is no longer blocked on the sibling repo — which removes the sequencing pressure that made
  this a fork in the first place.
- **Whether the process tier really travels across *users*.** Now partly answered (§5b.2):
  the path tier does not travel, the pitfall tier travels at roughly half strength, and the
  process tier's portability remains an assertion. The open part is specifically
  cross-*user*, since `PROCESS-RULES.md`'s "6 of 11 clones" evidence is all one operator.
- **Whether a ratchet is the right shape.** Every major tool converges on it (SARIF
  `baselineState`, GitHub code scanning, Sonar Clean-as-Code, Semgrep diff-aware CI) —
  and **no empirical study compares ratcheting against the alternatives.** The most obvious
  candidate solution is unvalidated. Worth knowing before we assume it.

---

## Sources

Grouped by the section that leans on them. Every number quoted above is traceable here.

**Findings delivery (§3.1–3.2)** — Calcagno et al., "Moving Fast with Software Verification,"
NFM 2015 (Infer batch ~0% vs diff-time >70%); Sadowski, van Gogh, Jaspan, Söderberg, Winter,
"Tricorder: Building a Program Analysis Ecosystem," ICSE 2015 (effective false positive,
not-useful thresholds, Fig. 8 new-code effect, §VII on dashboards); Distefano, Fähndrich,
Logozzo, O'Hearn, "Scaling Static Analyses at Facebook," CACM 62(8) 2019 (Zoncolan 79%
pre-land); Semgrep, "Remediation at Scale," 2025 (50,000+ repos; PR-time 4.8d vs batch 43d
— vendor-produced, no external control); Gao, Xia, Lo, Grundy, Zimmermann, ESEC/FSE 2021
(18 proactive TODO PRs: 9 merged / 4 rejected / 5 open).

**Decay and debt (§2.3)** — Potdar & Shihab, ICSME 2014 (n=101,762 comments);
da Silva Maldonado et al., ICSME 2017 (54.4% self-removal); Wang et al., TOSEM 2024
(n=2,863 TODOs, 166.31 days); Liargkovas, Panourgia, Spinellis, "Quieting the Static,"
arXiv:2311.07482 (1,425 repos; 61% unactionable / 34% deferral / 4–5% true FP).

**Agent memory (§1.2–1.2c, §2.3, §3.3)** — Shinn et al., "Reflexion," NeurIPS 2023,
arXiv:2303.11366 (Ω=1–3; Fig. 4c +8pt; Table 3/4 ablations); Zhao et al., "ExpeL,"
AAAI 2024, arXiv:2308.10144 (importance-counter eviction; reflections-hurt ablation);
Wang et al., "Voyager," arXiv:2305.16291 (verify-before-store, skill-library ablation);
Wang, Mao, Fried, Neubig, "Agent Workflow Memory," arXiv:2409.07429 (18.5% underuse;
action-F1 regression); Park et al., "Generative Agents," UIST 2023 (recency 0.995 ×
importance × relevance); Packer et al., "MemGPT," arXiv:2310.08560; Rasmussen et al., "Zep,"
arXiv:2501.13956 (bi-temporal invalidation); Chhikara et al., "Mem0," arXiv:2504.19413 and
mem0ai/mem0 issue #4573 (97.8% junk, 808 duplicates); Madaan et al., "Self-Refine,"
NeurIPS 2023; Gou et al., "CRITIC," arXiv:2305.11738; "Useful Memories Become Faulty When
Continuously Updated by LLMs," arXiv:2605.12978 (100% → 52.6% over 10 rounds).

**Context limits (§3.3)** — Liu et al., "Lost in the Middle," TACL 2024, arXiv:2307.03172;
Chroma Research, "Context Rot," 2025 (18 models); IFScale, arXiv:2507.11538 (~68% plateau,
N≈150); "The Distracting Effect," ACL 2025, arXiv:2505.06914; "Lost in the Noise,"
arXiv:2601.07226; RGB benchmark, AAAI 2024, arXiv:2309.01431. Vendor guidance: Claude Code
memory docs (200-line target; no-guarantee-of-compliance), Anthropic "Effective context
engineering for AI agents" (2025), Agent Skills best practices (<500 lines), Cursor rules
docs (<500 lines), Windsurf (12k/6k chars), Copilot (~2 pages).

**Poisoning (§5b.1)** — MINJA, arXiv:2503.03704 (>95% ISR, >70% ASR, query-only);
MemoryGraft, arXiv:2512.16962 (injection via README-like content).

**Measurement (§4)** — METR, arXiv:2507.09089 (16 devs, 246 tasks; perceived +20% vs
measured −19%) and its Feb 2026 design-change note (30–50% arm avoidance); Peng et al.,
arXiv:2302.06590 (n=95, 55.8%, CI 21–89%); Forsgren et al., "The SPACE of Developer
Productivity," ACM Queue 19, 2021; DORA/Google Cloud, Accelerate State of DevOps 2023;
*Software Engineering at Google* ch. 7 (QUANTS); GitClear AI code-quality reports 2024–25;
Chillarege et al., IEEE TSE 18(11) 1992 (ODC); Weber & Aha, AAAI WS-00-03 2000 ("rarely
used"); GAO-02-195 (2002); Aamodt & Plaza, AI Communications 1994 (CBR, no benchmarks);
Wagner et al. 2002 and Bernal et al., IJE 46(1) 2017 (ITS); Goodman-Bacon, J. Econometrics
225(2) 2021; Hussey & Hughes, Contemp Clin Trials 28(2) 2007.

**Portability and governance (§5b.2–5b.4)** — Zimmermann et al., 2009 (cross-project defect
prediction: 21/622 = 3.4%); STAF (+11pt within-project vs +6pt cross-project);
Aghajani et al., ICSE 2019/2020 (39% of doc issues are up-to-dateness); Sigma rule status
lifecycle; SARIF versioning direction; Confluent schema-compatibility taxonomy; Homebrew
(2016) and Audacity (2021) telemetry incidents; Sentry three-layer redaction.

**Not evidence-grade, flagged as such** — DeepSource's sub-5% FP and ~30% autofix claims;
CodeClimate/Qlty's quantitative footprint; Sonar's "41% of developers" figure; mem0's
landing-page 92.5 LOCOMO score (vs 66.9 in its own paper); the widely-repeated
"Aloraini et al., 56% of SAST warnings never addressed" attribution, which could not be
traced to a primary source. Also unvalidated: **no empirical study compares ratcheting
against its alternatives**, despite every major tool converging on it.
