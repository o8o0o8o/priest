# Goals

What `priest` is for, stated so each goal can be checked rather than believed.

**DRAFT — for review.** The operational rules are in [`RULES.md`](RULES.md).

---

## The one-line goal

> Guarantee that work driven through a plugin workflow is **reliable and
> trustworthy**, and surface any run where that is in doubt.

`priest` does not do the work — the workflow does. What `priest` adds is three
things, and every goal below is one of them:

1. **Verification of the workflow's own claims** (A) — did the gates pass on real evidence.
2. **A final review of the work** (D) — one honest read at the end, by something that did not produce it. This is what "trustworthy" means for now.
3. **Detection of runs going wrong** (B) — loops, cost, drift, judged after the fact.

## The governing principle — speak only when spoken to

> **`priest` acts only when the workflow yields, and analyses only after the run is
> over. It never intervenes in between.**

Two modes, and nothing lives outside them:

| Mode | When | What `priest` may do |
|---|---|---|
| **Participate** | the workflow has stopped at one of its own documented yield points and is waiting | answer · escalate · park. Nothing else. |
| **Post-mortem** | the run has reached a terminal state | analyse · detect abnormalities · suggest · apply on approval |

**There is no third mode.** A run that is working is left alone — no matter what
the round count, the token spend, or a detector says. `priest` does not stop a
healthy run, redirect it, correct its course, or edit anything it is using.

Why the line sits exactly there:

- **A yield is an invitation.** The workflow set `expected_next_action` and stopped;
  answering is participating in a protocol it opened, not interrupting it.
- **Anything else is interference,** and interference mid-run destroys the run's own
  evidence. Edit what a gate already reviewed and `reviewed_diff_sha` goes stale
  under a passed gate. Redirect the work and a bad outcome becomes unattributable —
  was it the task, or the intervention?
- **Nothing being detected is urgent.** Every abnormality in section B is still true
  ten minutes later, at the end, where it can be judged against the outcome instead
  of guessed at mid-flight.

**The cost, stated plainly:** a runaway run burns to completion before anyone hears
about it. Post-mortem detection cannot prevent the waste it measures — it can only
stop the *next* run from repeating it. That is the trade being made deliberately,
and the alternative was worse: a dispatcher that halts runs on a threshold it has
no evidence for.

One case that looks like an exception and is not: **a crashed run.** A turn that
ended while `expected_next_action` still said `auto-continue` has not finished —
the run's own recorded intent is "keep going". Resuming it honours that intent
rather than overriding it, so it is participation, not interference.

## A note on what "value" can mean here

The request behind G4 was "too many tokens for too little value". **Value is not
measurable from run state**, and pretending otherwise would produce a detector
that fires on exactly the wrong runs — a three-line fix to a race condition is the
highest-value change in this repo, and it looks identical to a wasted run by every
available metric.

So none of the goals below claim to measure value. They measure **cost against the
run's own predictions** and **cost against work done**, and each one names what it
gets wrong. A ratio that flags a run is a reason to look, never a verdict.

---

## A. What `priest` guarantees

| # | Goal | Checked by |
|---|---|---|
| **G1** | **No gate passes on evidence that isn't there.** A `passed: true` flag with an empty or unparseable `evidence` field is a claim, not a result. | every `gates.*.passed` has non-empty `evidence`; `gates.code_review.tool == "skill:crusher-code-review"` |
| **G2** | **Nothing consequential is decided invisibly.** Every call `priest` makes in a human's place appears in the run's own ledger *and* in the final report. | `priest-analyze`'s CAPTURE section: **disclosure** = decisions priest logged that the run's own `assumptions[]` also carries. Counted per surface over the population **R46** settles — a `shadow`, `escalate` or `park` row decided nothing in a human's place and is excluded, and counted where it was excluded |
| **G3** | **The run's completion claim is true.** "Done" means every requirement is satisfied or explicitly descoped — not that the loop stopped. | `requirements[]` all `satisfied` or `dropped`; no unresolved INCONCLUSIVE AC; nothing owed in `external`/`merge` |
| **G4** | **Reviewed evidence matches the reviewed code.** A gate that passed against an older diff has not reviewed what is about to land. | `gates.code_review.reviewed_diff_sha` and `gates.gate_b.verified_diff_sha` still match the working diff |
| **G5** | **`priest` abstains rather than guesses.** A surface it cannot name, it escalates. A signal it cannot read, it escalates. | classifier fails closed to `escalate`; `unclassified` is a real route, not an error |
| **G6** | **`priest` is measurably right, not confidently right.** Coverage grows from agreement measured per surface class, never from a stated confidence. | `decisions.jsonl` agreement per class; confidence may only downgrade `answer`→`escalate` |

## B. What `priest` detects

**All of these are post-mortem.** None stops a run. They are read after the run is
terminal, judged against its outcome, and reported.

The availability column still matters, but for a narrower reason than before: a
field written at Phase 5 is fine for a post-mortem detector and useless for
anything else. Three defects this week came from routing on a field written too
late — post-mortem makes that class of mistake mostly harmless, which is a real
simplification, not just a restriction.

| # | Abnormality | Signal | Available |
|---|---|---|---|
| **D1** | **Loops that aren't converging** — rounds spent without the finding count falling | `gates.code_review.rounds[].reopened`, `gates.gate_b.passes[].reopened` | ✅ live, per round |
| **D2** | **Fixes becoming the defect source** — a pass finding defects inside an earlier pass's fix | `gates.gate_b.passes[].self_inflicted` (content-addressed, ≥2 is the signal) | ✅ live |
| **D3** | **Long loops with nothing to show** — many rounds, few real findings | round count vs `reopened` sum vs `blockers` sum | ✅ live |
| **D4** | **Findings deferred in bulk** — individually defensible, collectively a pattern | `gates.code_review.deferred[]` length + labels | ✅ live |
| **D5** | **Follow-up debt** — work pushed out of scope to let the run finish | `followups[]` length and growth rate | ✅ live |
| **D6** | **Cost far past the run's own estimate** | `actuals.tokens_output` / `estimate.tokens_output` (never `tokens_total` — it is cache-dominated) | ✅ Phase 5 — which is when we read it |
| **D7** | **Cost per unit of change** — output tokens per changed line / per AC satisfied | `actuals.*`, `quality.diff`, `requirements[]` | ✅ Phase 5 |
| **D7b** | **One skill dominating the spend** — e.g. review burning several × implement | `token-usage.sh` `tokens_by_skill`, read once at the end | ✅ Phase 5 |
| **D6b** | **The estimator itself being biased** — not one run past its estimate, but a whole cohort's estimates running low or high | `estimate.*` vs `actuals.*` pooled across runs, median per tier and per branch type | ✅ built — `bin/priest-estimator` |
| **D8** | **Scope drift** — the run ended up doing something other than what was approved | `requirements[].status == "dropped"` count, diff LOC vs plan, loop-rule clause 2 surfaces | 🟡 partial — descopes are live, drift is inferred |
| **D9** | **Crashed rather than yielded** — the turn ended while state still said `auto-continue` | `expected_next_action`, observed directly when control returns | ✅ — see the note below |
| **D10** | **Effort tier escalation** — the run needed more than it was scoped for | `effort.history[]` length (this is the ledger's misleadingly-named `escalations`) | ✅ live |
| **D11** | ~~Gate re-opened after passing~~ | would need per-poll history | ❌ **out.** Post-mortem sees one final state, not transitions. Dropped rather than left as aspiration. |
| **D12** | **Repeat failure across runs** — the same class of stall recurring | `decisions.jsonl` + `outcomes.jsonl` across runs | 🟡 needs a corpus; n≈0 today |

### D9 gets simpler in-session, too

`--stale-sec` exists because an out-of-session poller cannot tell a working turn
from a dead one — it sees the same `auto-continue` either way, so it needs the state
file's mtime and a staleness window.

**In-session, `priest` does not need any of that.** It is present when the
workflow's turn ends. If control comes back with `expected_next_action` still
`auto-continue`, the turn died — observed, not inferred, with no threshold to tune
and no false positives to log.

`--stale-sec` stays for the two cases that still need it: `priest-shadow` as an
out-of-session diagnostic, and the unattended cron/CI mode `DESIGN.md` §1 describes.
Neither is the `/priest` path.

### D6b is the cross-run form, and it is the only signal that learns for free

D6 asks *did this run overshoot its own estimate* and answers it once. D6b asks *is
the estimate any good in this cohort*, which is a different question and the only one
that improves anything: a per-run overshoot is history, while a cohort-level bias is a
statement about the next plan.

It earns its place on this list for one reason that applies to nothing else here.
Every other cross-run measurement is gated on a label that arrives late or not at all
— agreement needs a human (**R28**), rework needs a later run to touch the same lines,
a reversal needs a rejected PR. The estimate is scored by the run's own `actuals` at
Phase 5, so **the label is free and it arrives on every run.** n grows by one per run
without anyone doing anything.

What it must never become is a quality reading. `actuals.tokens_*` is disqualified as
a quality measure in `USE-CASES.md` §2.1 and cost is not worth (**R10**); **R47** is
that prohibition pointed at this specific number, because this is the number that is
about to exist in quantity. A ratio says the estimate was low. It says nothing about
whether the run should have been cheaper.

First reading, 58 runs across 32 clones: output tokens n=30, median **0.90×**;
duration n=26, median **1.19×**. `light` is n=1 and reports nothing, which is the
correct output rather than a gap to fill.

### The mid-run cost gap — dissolved, not solved

I had this as the hardest open problem: `state.actuals` is assembled at Phase 5, so
a mid-run cost detector reading it silently never fires — the `quality.flaky` trap
again. I found a way around it (`hooks/token-usage.sh` is a live pure reader, not a
Phase-5-bound hook) and was going to recommend using it.

**Post-mortem-only makes that unnecessary.** If cost is judged after the run, then
`state.actuals` is exactly the right source, available exactly when it is read. The
workaround bought the ability to flag a runaway mid-flight, which is precisely the
thing we are not doing.

Two things follow:

- **`priest` still executes exactly one plugin script** — the read-only enumerator.
  No `ADAPTER.md` change, no invocation-guard change. The narrower scope kept the
  surface narrower, which is the usual way that goes.
- `token-usage.sh` is still worth reading **once, at the end**, for `tokens_by_skill`
  (D7b). A per-skill breakdown is not in `state.actuals` and "review burned 5× what
  implement did" is the actionable form of a cost finding. That is one read of one
  reader after the run is over — a much smaller ask than a live polling loop.

## C. What `priest` never does

Not goals — limits. They do not get traded against results.

| # | Limit |
|---|---|
| **L1** | Never ack a merge gate. Irreversibility stays human. |
| **L2** | Never auto-answer a clarify Asked bucket or an unresolved INCONCLUSIVE AC. |
| **L3** | Never edit a run's files or state from outside the run. Fixes go in as a resume directive. |
| **L4** | Never flip a workflow to its own autonomous mode to dodge a gate. Declining is `park`. |
| **L5** | Never let a timeout stand for an approval. |
| **L6** | Never disable or route around a plugin hook. |
| **L7** | Never judge a plan in the context that produced it — subagent, different model. |
| **L8** | Never run unless a human invoked it. No hook, no cron, no launch agent. |
| **L9** | Never change code **during** a run, and never without explicit approval. The only path is E below: analyse → suggest → approve → apply. |

## D. The final review — what a human would do at the end

**Scope note:** "trustworthy" will mean more than this later. For now it means
exactly one thing — **a final review of the work, the way a person does it before
signing off.**

This is a *seventh guarantee*, and the only one that looks at the work itself rather
than at the run's claims about it:

| # | Goal | Checked by |
|---|---|---|
| **G7** | **The work gets one honest read at the end, by something that did not produce it.** | an independent review of the diff against the original ask, reported before the work leaves the worktree. Protocol: `SKILL.md` 2h; clauses enforced by `tests/final-review.test.sh` |

### "Before the merge gate" was the wrong trigger

This section first said the review lands *before the human answers the merge gate*.
On a corpus of 24 real `STATE.json` files that trigger does not always exist:
`gates.merge.required` is `false` on 20 of them, because a `supervised` + `pr` run
under `risk_gate_threshold` has **no merge gate at all**. Its only human stop is the
Phase-5 push prompt — and a standing `priest-policy set push push-and-pr` answers
that one without a person.

So the review would have skipped exactly the runs nobody was watching.

The trigger is therefore **the last point before the work becomes shared**: the
`merge-gate` surface, the `push-prompt` surface, or the run going terminal —
whichever comes first, once per run. `SKILL.md` 2h.

**A related finding, worth its own line, and still n=1** (**R12**): the merge gate's
"mechanical high-risk" trigger is not mechanical. `enforce-gates.sh` only enforces
the *ack* once `required` is set; setting `required` is a Phase-5 prompt instruction
the model executes. In the corpus, `repo-C/docs/a-vendor-iframe-embed`
carries `effort.risk: 6` against a `risk_gate_threshold` of `6`, `supervised`/`pr`,
one initial scoring in `effort.history` — and `gates.merge.required: false` at
`phase: "done"`. `repo-A/fix/re-enable-reconciliation-backstop`, same `risk: 6`,
got `required: true`. Consequence for `priest`: **`gates.merge.required == false` is
not evidence a run is low-risk.**

### It is not a re-run of the plugin's code review

The workflow already reviewed this diff — Phase 4, then Gate B adversarially. Doing
that again would spend tokens to re-derive an answer already on disk. The two ask
**different questions**, and only the second is a human's end-of-work question:

| | Question asked |
|---|---|
| The plugin's Phase-4 / Gate-B review | *Is this code correct, safe, and complete against the acceptance criteria?* |
| `priest`'s final review | *Is this the work that was asked for, and would a person sign it off?* |

The second is not reducible to the first. A run can pass every gate it set for
itself and still have solved the wrong problem, or solved the right one three times
larger than needed. Nothing inside the run can catch that, because the run wrote
the criteria it is being judged against.

### What it reads

Four inputs, and the first is the one the plugin's own review never sees:

1. **The original task description**, verbatim — what was actually asked.
2. **The diff** — what was actually done.
3. **What was deferred**: `gates.code_review.deferred[]`, `followups[]`,
   `requirements[]` marked `dropped`. Is the debt acceptable, or was the finish line
   moved?
4. **What was decided without the human**: `assumptions[]`, including every
   `dispatcher-*` entry `priest` itself added.

Then it answers, in plain language: does the diff deliver the ask · what is missing
or extra · is the shape right for the size of the problem · is the deferred debt
acceptable · would you sign this off.

### Independence is the whole point

> **Spawn a subagent. Different model, fresh context. Do not review it inline.**

Same argument as the plan gate (`SKILL.md` Phase 2e), and it binds harder here
because two reviews have already run: a third pass by the same model in the same
context adds a confident opinion, not an independent one. What makes this review
worth its cost is that the reviewer did not write the code, did not choose the
criteria, and has not seen the conversation that rationalised either.

Use a **disciplined reviewer**, not an improvised prompt — the same rule that
applies to any review pass in this project. An ad-hoc "look at this diff" prompt
skips the phases that make a review find things.

### It informs the merge gate, it does not become one

`priest` never acks a merge gate (L1). The final review is **what the human reads
before answering it** — the thing that makes that gate answerable without opening
the repo.

So the review has no veto and needs none. It reports; the person decides. A review
that blocked would be `priest` gating the land by another name.

## E. Closing the loop — analyse → suggest → approve → apply

`priest` may change code, including `crusher-plugin`'s. Four stages, in order,
and the ordering is the safety property:

```
1. ANALYSE   after the run reaches a terminal state. Never during it.
2. SUGGEST   a written proposal per finding. Nothing touched.
3. APPROVE   an explicit human yes, per suggestion. Silence is not approval.
4. APPLY     the approved ones only, out of band, gated by the plugin's own eval.
```

**Why after the run and not during.** A dispatcher that edits the pipeline it is
currently running has changed the thing under test mid-test — the run's own
evidence stops meaning anything, and `reviewed_diff_sha` / `verified_diff_sha` go
stale underneath a gate that already passed. It also makes a failure
unattributable: was the bad outcome the task, or the edit? Deferring to after the
run costs nothing, because nothing being suggested is urgent.

### Every suggestion carries an own-merits label

Rule 0's test is: **does this change stand up as an improvement with `priest`
deleted?** That question does not disappear because a human approved the change, so
it is answered on the proposal rather than used to block it:

| Label | Meaning |
|---|---|
| `plugin-bug` | Wrong today, independent of `priest`. Fix it regardless. |
| `plugin-improvement` | Genuinely useful to the plugin on its own merits. |
| `dispatcher-only` | **Only a dispatcher wants this.** Rule 0's stated smell. Approvable, but never silently — the label has to be visible at the moment of approval. |

A `dispatcher-only` suggestion is not forbidden; it is *labelled*, so approving one
is a deliberate act rather than an accident. The three gaps found so far split
`plugin-bug` ×2 (`escalations` counts effort tiers not humans; `last_activity_ts`
prefers a run-authored timestamp over file mtime), `plugin-improvement` ×1
(no field records human surfaces at all), `dispatcher-only` ×1 (the clarify Asked
bucket in state).

### Constraints on APPLY

| | |
|---|---|
| **AP1** | Out of band. Never inside `/priest`, never with a run in flight. |
| **AP2** | Must pass the plugin's own `eval/verifier-eval.js` before landing. A prompt/hook change that regresses the verifier is not an improvement. |
| **AP3** | The plugin must still work with `priest` deleted. No behaviour may come to depend on a dispatcher reading a field. |
| **AP4** | One suggestion, one change, one approval. No batching an approved fix with an unapproved one. |
| **AP5** | Prune, don't only append. Accumulated prompt patches become scar tissue that degrades the thing they were meant to improve — the plugin's `SKILL.md` is already 100k+. A change that only adds text needs a reason why nothing can come out. |

### What this is not

Not an autonomous outer loop. `priest` does not read across runs, diagnose the
pipeline, and open PRs on its own — that is `DESIGN.md` §6 target 3, still gated on
the inner loop being calibrated. This is the narrower thing: **one run, its own
findings, suggested to a human, applied on a yes.**

## F. How we know it is working

| Metric | Definition | Where the number comes from |
|---|---|---|
| **Coverage** | % of gates `priest` decided without a human | `bin/priest-shadow --stats` |
| **Agreement** | % of those a human would have decided the same way | `bin/priest-shadow --stats` |
| **Assent rate** | % of the decisions a human answered where the answer was `approve` | `bin/priest-shadow --stats` |
| **Escalation rate** | % of gates handed back | `bin/priest-shadow --stats` |
| **Detection precision** | % of flagged abnormalities a human agreed were real | unmeasured — a collection gap, see `bin/priest-report` |
| **False-quiet rate** | runs that went wrong with nothing flagged | unmeasured |

**The third column names the command, and no longer carries the figures.** It used
to read `Coverage: 0%`, `Agreement: unmeasured`, `Escalation rate: n/a` — and while
that sat here the log said coverage ≈32%, agreement 8/9, escalation ≈51%. The one
table that answers "how do we know it is working" was the one place not updated from
the ledger, which is the failure a doc-resident number produces every time. Every
rate `--stats` prints now carries a **95% interval** beside it, because `n` beside a
point estimate is not the same information as the range the estimate is consistent
with: 8/9 = 88% spans [51.8%, 99.7%].

One health reading, and it watches the **answers**:

- **assent rate at or near 100%** → rubber-stamping. This used to be stated as
  *"escalation rate ≈ 0%"*, which is the wrong variable: escalation counts how often
  `priest` **asks**, and rubber-stamping is a property of how often the human
  **assents**. At 51% escalation the old reading said healthy while every escalation
  ever labelled had come back `approve` — the pattern EU AI Act Art. 14(4)(b) names
  as automation bias rather than oversight. `--stats` reports it per class and flags a
  single-category label column, which also **blocks promotion** (**R50**): with one
  category the agreement rate is not weak evidence, it is no evidence — a constant
  classifier reading nothing scores 100% and the chance-corrected statistic is zero.
- **the escalation rate is reported and not judged.** The `> ~40%` and `≈ 0%`
  thresholds that stood here named no sample, and **R8** says a number with no
  provenance gets deleted rather than debated. The measurement stays; the verdict
  attached to it is gone until there is a distribution to set one from (**R7**).

**Detection precision is the one to watch for the abnormality goals.** A detector
nobody trusts gets muted, and a muted detector is worse than none because it
creates the appearance of oversight. Every flag `priest` raises should be
labellable as agreed/disagreed, the same way decisions are.

---

## Open questions for review

1. ~~**D6/D7 mid-run.**~~ **Moot.** Post-mortem-only means `state.actuals` is read
   exactly when it is populated. `priest` keeps executing one plugin script, not
   two. Reading `token-usage.sh` once at the end for `tokens_by_skill` is optional
   and cheap.
2. ~~**Do abnormalities block or annotate?**~~ **Answered:** annotate. Nothing in
   section B stops a run. D1/D2's `park` survives only because it answers a gate the
   run itself opened — it is participation, not a detector firing.
3. ~~**Thresholds.**~~ **Answered by `RULES.md` R7/R8:** no thresholds until there
   is a distribution. Detectors report the measurement with its comparand; a
   threshold may only be set from observed runs and must name its sample.
4. ~~**D11 needs cross-poll history.**~~ **Dropped** — post-mortem sees one final
   state, not transitions.
5. ~~**Does "trustworthy" include the code itself?**~~ **Answered:** yes, scoped to
   one final review of the work the way a person does it — see D (G7). Broader
   meanings come later.
