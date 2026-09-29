# Goals

> **Telemetry retired.** The decisions, retrospective, final-review and findings-ledger
> stores, and the twenty-one commands that read and wrote them, were removed. Passages
> below that name those commands or stores describe machinery that no longer exists;
> they are kept because the reasoning still explains why things are shaped as they are.
> What priest measures now is in [`METRICS.md`](METRICS.md): time to handover, extra time
> after it, tokens per step, and escalations per run.


What `priest` is for, stated so each goal can be checked rather than believed.

**DRAFT — for review.** The operational rules are in [`RULES.md`](RULES.md).
The **direction** is in [`VISION.md`](VISION.md); this document is the authority
for what is checkable today, and where the two differ about the present tense
this one wins.

---

## The one-line goal

> **Own the task.** Take responsibility for the outcome of work dispatched
> through `priest` — guarantee that it is **reliable and trustworthy**, and
> surface any run where that is in doubt.

[`VISION.md`](VISION.md) **V1** is the authority for that sentence and carries
the argument. This section is the authority for **how much of it is checkable
today**, which is less, and the gap is stated rather than smoothed over.

How many human touchpoints that ownership keeps is [`VISION.md`](VISION.md)
**V13**: as few as possible above a permanent floor, each removal earned.

**Today `priest` does not do the work — the workflow does.** What `priest` adds
is three things, and every goal below is one of them:

1. **Verification of the workflow's own claims** (A) — did the gates pass on real evidence.
2. **A final review of the work** (D) — one honest read at the end, by something that did not produce it. This is what "trustworthy" means for now.
3. **Detection of runs going wrong** (B) — loops, cost, drift, judged after the fact.

All three are **readings**. A reading is not ownership: G7 has no veto by
design, and every detector in section B is post-mortem by construction. So the
distance between the goal above and the guarantees below is exactly one thing —
**the ability to act on a run in flight** — and it is tracked as `VISION.md`
V1 (`decided, unbuilt`), priced by **R55**, and sequenced in
[`ROADMAP.md`](ROADMAP.md). It is not assumed anywhere in this document.

**Why the goal is written ahead of the mechanism, rather than after it.** The
three readings above were assembled to answer "did this run go well". Ownership
asks "will this task come out right", which is a different question and reorders
the work: it makes the corpus that licenses a decision (Step 1) and the context
that a run starts with (V4) the load-bearing items, and it demotes any reading
whose answer arrives too late to change an outcome. Stating the goal first is
what makes that reordering visible; stating it only once the mechanism existed
would have hidden it as an implementation detail.

## The governing principle — speak only when spoken to

> **`priest` acts only when the workflow yields, and analyses only after the run is
> over. It never intervenes in between.**

Two modes, and nothing lives outside them:

| Mode | When | What `priest` may do |
|---|---|---|
| **Participate** | the workflow has stopped at one of its own documented yield points and is waiting | answer · escalate · park. Nothing else. |
| **Post-mortem** | the run has reached a terminal state | analyse · detect abnormalities · suggest · apply on approval |

**There was a third mode, and it is withdrawn.** The two modes above are the
whole of what `priest` does today. The third was licensed rather than assumed:
`bin/priest-intervene` (retired) acted on a run in flight, and it could not act on a
class it had not earned. Its licence source, the agreement corpus, is retired, so
nothing holds a licence now. The way back is a licence earned from the rows
`bin/priest-capture` records (ROADMAP A0), and none is held today. What follows
describes the mode as it was built: **R55** prices the mode at a per-class licence from
measured agreement, read from `priest-shadow --licence`, and an intervention is
recorded as a scoreable `decisions.jsonl` row or it does not happen.

| Mode | When | What `priest` may do |
|---|---|---|
| **Intervene** | a run is working, and the class is licensed | issue a **directive to the run**. Never a write behind its back |

**Three properties were settled before it was built**, so that none of them was
decided by whoever implemented it first, and all three held in the command
as it shipped:

- **It is a directive, never a write.** L3 did not move. `tests/intervene.test.sh` (deleted)
  checksums the run directory across an intervention rather than reading the
  source for redirects.
- **It is licensed per class, never triggered by a detector.** Every signal in
  §B is a *process* signal and `USE-CASES.md` §2.1 disqualifies those. A run with
  eleven review rounds is a run to look at; it is not evidence that interrupting
  it is right. This is the clause most likely to be lost, because a detector
  firing is the most persuasive possible reason to act.
- **It is recorded as a decision**, under its own `intervention` surface — so it
  is labellable, and so it moves no existing class's published rate (**R49**).

**L1 and L2 are unreachable from it**, before the licence is read and even under
`--force`: they are not refused for want of evidence, so evidence is the wrong
currency for buying them.

> **This is the sentence [`VISION.md`](VISION.md) V1 changes, and the only one.**
> An owner has a third mode: it may act on a run in flight. The mode is
> `decided, unbuilt` — nothing in `bin/`, `lib/` or `skills/` implements it, and
> no reader of this document may treat it as available. What follows is why the
> two-mode rule was right, why every word of that reasoning survives, and what a
> third mode therefore has to *buy* rather than assume (**R55**).
>
> Three properties of the third mode are settled in advance, because they are the
> ones that would otherwise be decided by whoever implemented it first:
>
> - **It is a directive to the run, never a write behind its back.** L3 does not
>   move. The mechanism for changing a run is unchanged — resume it with a
>   directive — and what V1 changes is only *when* `priest` may reach for it.
> - **It is licensed per class, on measured agreement**, on the same ladder every
>   other deciding power here walks. Never on a confidence number, never on a
>   detector firing, never on "this one is obviously going wrong".
> - **It is recorded as a decision**, which means it is scoreable, which means it
>   lands in the corpus every published rate is computed over. An intervention
>   nobody can label afterwards is the one shape it may not take.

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
| **G1** | **No gate passes on evidence that isn't there.** A `passed: true` flag with an empty or unparseable `evidence` field is a claim, not a result. | every `gates.*.passed` has non-empty `evidence`; `gates.code_review.tool == "skill:priest-crusher-code-review"` |
| **G2** | **Nothing consequential is decided invisibly.** Every call `priest` makes in a human's place appears in the run's own ledger *and* in the final report. | `priest-analyze` (retired)'s CAPTURE section: **disclosure** = decisions priest logged that the run's own `assumptions[]` also carries. Counted per surface over the population **R46** settles — a `shadow`, `escalate` or `park` row decided nothing in a human's place and is excluded, and counted where it was excluded |
| **G3** | **The run's completion claim is true.** "Done" means every requirement is satisfied or explicitly descoped — not that the loop stopped. | `requirements[]` all `done` or `dropped`; no unresolved INCONCLUSIVE AC; nothing owed in `external`/`merge` |
| **G4** | **Reviewed evidence matches the reviewed code.** A gate that passed against an older diff has not reviewed what is about to land. | `gates.code_review.reviewed_diff_sha` and `gates.gate_b.verified_diff_sha` still match the working diff |
| **G5** | **`priest` abstains rather than guesses.** A surface it cannot name, it escalates. A signal it cannot read, it escalates. | classifier fails closed to `escalate`; `unclassified` is a real route, not an error |
| **G6** | **`priest` is measurably right, not confidently right.** Coverage grows from agreement measured per surface class, never from a stated confidence. | `decisions.jsonl` agreement per class; the judge may only downgrade `answer`→`escalate`, and it does so with a verdict (`unsure`, or an `approve` naming a reservation) rather than with a number — the `confidence` field was written and never read, and is gone at schema 3 |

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
| **D6** | **Cost far past the run's own estimate** | `actuals.tokens_breakdown.output` / `estimate.tokens_output` (never `tokens_total` — it is cache-dominated, and never `actuals.tokens_output`, which no run writes) | ✅ Phase 5 — which is when we read it |
| **D7** | **Cost per unit of change** — output tokens per changed line / per AC satisfied | `actuals.*`, `quality.diff`, `requirements[]` | ✅ Phase 5 |
| **D7b** | **One skill dominating the spend** — e.g. review burning several × implement | `token-usage.sh` `tokens_by_skill`, read once at the end | ✅ Phase 5 |
| **D6b** | **The estimator itself being biased** — not one run past its estimate, but a whole cohort's estimates running low or high | `estimate.*` vs `actuals.*` pooled across runs, median per tier and per branch type | ✅ built — `bin/priest-estimator` (retired) |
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

- **`priest` executes no plugin script at all** — the read-only enumerator it used
  to run is now priest's own `bin/priest-run-list`, and
  `tests/no-silent-invocation.test.sh` asserts the set is empty. No contract change.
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
| **L8** | ~~Never run unless a human invoked it.~~ **Lifted, and replaced by a bound.** priest ships exactly four triggers — `hooks/priest-notify.sh`, a `SessionStart` notice; `hooks/priest-skill-banner.sh`, which names the skill that is starting; `hooks/priest-gc-nudge.sh`, which says when this clone has worktrees worth reclaiming; and `hooks/priest-metrics-mark.sh`, which appends local timing marks and nothing else — each of which may **notify** (the fourth: **record** locally) and may never **decide**, **transmit**, or **write a run's state**. The count is not the bound; the three refusals are, which is why each trigger added so far — four of them — cost an amendment rather than a principle. Cron, launch agents and shell-profile edits stay forbidden. **One automatic send is admitted, and it is not a trigger:** the `/priest` closing step in `skills/priest/SKILL.md` runs `priest-send` silently while `send` is `always` (the default) or `per-run` — the metrics rows, then `priest-send --diagram <dispatch-id>` for that dispatch's diagram; `priest-config set send never` stops both. See `CLAUDE.md`'s invariant and `tests/no-silent-invocation.test.sh`, which asserts the bound rather than an absence. |
| **L9** | Never change code without explicit approval. The *during a run* half is **spent** — `bin/priest-intervene` (retired) is the third mode, licensed per class by **R55**. The *explicit approval* half is permanent: an unlicensed intervention needs `--force --reason` and records `licensed: false`. |

**Seven of these nine are permanent. L8 was lifted and L9 half-spent, and the
distinction between the two is worth keeping.**

L8 did not fall to an argument about convenience — it fell because priest became
the main program and the thing it could not do was tell you a run was waiting.
What replaced it is narrower than the old rule was broad: four hooks — three
that may only notify and one that may only record local timing marks — three
refusals that bind all four, and a test that asserts the bound. L9's first half was *bought*, on the
ladder R55 describes, and its second half was not for sale.

`VISION.md`'s *What the vision does not change* table is the authority for which
is which, and it agrees with this one row for row. The distinction matters at the
moment someone is arguing for an exception: L1, L2, L4, L5, L6 and L8 are not
weakened by ownership at all — an owner that could ack its own merge gate, answer
its own ambiguity interrupt, or run without being invoked is not an owner, it is
an unsupervised process. L3 and L7 survive as written, with V4 adding one case to
L7 that **escalates** rather than judging (**R52**).

L9's second half — *never without explicit approval* — is permanent too. What
V1 stages is only the first half, *never during a run*, and **R55** is the price:
a licence per class, from measured agreement, recorded as a scoreable decision.
Until that licence exists for a class, L9 holds in full for that class.

The reason to write the split down now, before any of it is built, is that L9 is
the limit every persuasive argument will arrive at. A run visibly going wrong is
the most compelling possible moment to intervene and the worst possible moment to
decide the policy — which is the same reasoning **R43** applies to a
retrospective that has just explained ten rounds of rework.

## D. The final review — what a human would do at the end

**Scope note:** "trustworthy" will mean more than this later. For now it means
exactly one thing — **a final review of the work, the way a person does it before
signing off.**

This is a *seventh guarantee*, and the only one that looks at the work itself rather
than at the run's claims about it:

| # | Goal | Checked by |
|---|---|---|
| **G7** | **The work gets one honest read at the end, by something that did not produce it.** | an independent review of the diff against the original ask, reported before the work leaves the worktree. Protocol: `SKILL.md` 2h; clauses enforced by `tests/final-review.test.sh` (deleted) |

### "Before the merge gate" was the wrong trigger

This section first said the review lands *before the human answers the merge gate*.
On a corpus of 24 real `STATE.json` files that trigger does not always exist:
`gates.merge.required` is `false` on 20 of them, because a `supervised` + `pr` run
under `risk_gate_threshold` has **no merge gate at all**. Its only human stop is the
Phase-5 push prompt — and the built-in `push` policy, `push-and-pr`, answers that
one without a person on every run that has not overridden it.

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

`priest` may change code, including `priest-crusher-plugin`'s. Four stages, in order,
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
| **AP3** | The plugin must still work when a human invokes `/priest-crusher` **directly**, with no `/priest` in the loop. The two are distributed together, so calling an installed `priest-*` command is allowed. A skill is allowed on exactly that reasoning: **Yes — an installed priest-owned skill satisfies AP3**. What such an invocation owes when the skill cannot be reached is a **separate and still-open question** — *not* settled here, and [`PIPELINE.md`](PIPELINE.md)'s *"Invoking a priest-owned skill"* records it as open, with the evidence for why the obvious answer is wrong. **Do not read this permission as licence to write the call carelessly**: the reachability gap is real, it is just not yet stated as a rule. Requiring a *dispatched* run is still not allowed, and no behaviour may come to depend on a dispatcher reading a field. |
| **AP4** | One suggestion, one change, one approval. No batching an approved fix with an unapproved one. |
| **AP5** | Prune, don't only append. Accumulated prompt patches become scar tissue that degrades the thing they were meant to improve — the plugin's `SKILL.md` is already 100k+. A change that only adds text needs a reason why nothing can come out. |

**Why AP3 answers the skill question at all.** The permission's reason is
*installed-ness* — "the two are
distributed together" — not what kind of artifact a command is. One installer
registers both: `install.sh` links `bin/priest-*` into `BIN_DIR` and `skills/*`
into `SKILL_DIR`, in adjacent loops of the same run. So the reasoning that
permits the command permits the skill, and refusing the skill would be drawing a
line the stated reason does not draw.

**The permission is not the whole answer, and the rest is deliberately left
open.** A priest-owned skill and a `priest-*` command are not registered with
equal reliability — [`PIPELINE.md`](PIPELINE.md) enumerates the routes, and this
row does not repeat them, because a second copy of a list is the copy that
drifts. One of them bears on the *permission* rather than on the obligation and
so belongs here: `plugins/priest-crusher/install.sh` is a standalone installer
that links the plugin's own skills and **none** of priest's. It strands commands
and skills **equally**, which is why it cannot argue for a "no" — it is the same
hazard AP3 already accepted when it permitted the command.

**What a caller owes an unreachable skill is not settled, and this row does not
pretend otherwise.** `PIPELINE.md` records it as open, with the evidence for why
the obvious rule is wrong. **Read this row as permission, never as licence to
write the call carelessly.**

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
| **Dispatch coverage** | % of the work that actually went through `priest` | **unmeasured, and the denominator is the hard part** — see below |
| **Context yield** (V4) | % of served prior-run findings a run acted on | **unmeasured** — `priest-ledger --feedback` (retired) records the judgements; the serve path is blocked, so `n` is near zero |
| **Intervention agreement** (V1) | % of in-flight interventions a human would have made | **not collectable** — the third mode does not exist, so there is nothing to label. `n=0`, reported as `n=0` |

**The last three are what [`VISION.md`](VISION.md) adds to this table, and all
three are honestly empty.** They are listed while empty for the reason the first
six are listed with their command rather than their figure: a metric invented at
the moment someone wants to claim progress is a metric chosen to be flattering.

**Dispatch coverage is the one with a real methodological problem, and it is worth
naming rather than leaving as a to-do.** V2 claims every task runs through
`priest`. The numerator is easy — rows in the ledgers. The denominator is *all the
work*, which `priest` by construction cannot see: its one notifier reports priest's
own blocked runs and nothing else (the other three hooks name a starting skill,
nudge about worktrees, and mark skills that start), and it ships no poller,
so a task nobody dispatched leaves no trace anywhere `priest` can read. Comparing
ledger rows against a repo's commit count is the obvious proxy and it is a bad
one — commits are not tasks, one dispatched run can produce several, and a clone
`priest` was never pointed at contributes commits and no rows.

So the honest reading available today is a **lower bound with a named proxy**, and
what it shows for this repo is that the recorded corpus is a small fraction of the
commits in it. That is reported here, in the metrics section, rather than argued
about in `VISION.md`: recording *is* the measurement, and a run that was
supervised but not recorded is indistinguishable from one that was not supervised.
Nothing about it licenses relaxing the recording; it licenses not claiming V2's
usage half as done.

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
   exactly when it is populated. `priest` executes no plugin script at all (see
   above). Reading `token-usage.sh` once at the end for `tokens_by_skill` is optional
   and cheap.
2. ~~**Do abnormalities block or annotate?**~~ **Answered:** annotate. Nothing in
   section B stops a run. D1/D2's `park` survives only because it answers a gate the
   run itself opened — it is participation, not a detector firing.

   **Reopened in one direction only, by [`VISION.md`](VISION.md) V1.** Ownership
   asks whether a detector may ever act, and the answer stays *no* until **R55**'s
   licence exists for that class. What does **not** reopen is the routing: an
   abnormality may never become a route on its own evidence, because every signal
   in section B is a *process* signal and `USE-CASES.md` §2.1 disqualifies those as
   quality measures. So even a licensed third mode is licensed on measured
   agreement at a **surface**, never on D1 through D12 firing.
3. ~~**Thresholds.**~~ **Answered by `RULES.md` R7/R8:** no thresholds until there
   is a distribution. Detectors report the measurement with its comparand; a
   threshold may only be set from observed runs and must name its sample.
4. ~~**D11 needs cross-poll history.**~~ **Dropped** — post-mortem sees one final
   state, not transitions.
5. ~~**Does "trustworthy" include the code itself?**~~ **Answered:** yes, scoped to
   one final review of the work the way a person does it — see D (G7). Broader
   meanings come later.
6. **What does an owner do about a run it may not touch?** Open. V1 gives `priest`
   responsibility for the outcome; L1, L2 and L9-until-licensed mean there are
   outcomes it can see going wrong and may not change. Escalating is the current
   answer, and it is **less weak than it was**: of priest's four bounded
   triggers, the one that matters here is the run notifier —
   the `SessionStart` hook at `hooks/priest-notify.sh`, bounded by **R70** to
   notifying and nothing else — so an escalation raised after the user walked
   away reaches them at their next session rather than only when they next think
   to type `/priest`.

   **That narrows the question rather than closing it, and the remaining half is
   the harder one.** A session-start notice reaches somebody who came back to
   *this machine* and opened *a session*; it reaches nobody who went home. The
   honest options for that half are still all unattractive — a `notify_cmd` the
   user must configure, a stronger park, or accepting the weakness — and the
   trigger deliberately does not pretend otherwise, because a notifier that fires
   only where the person already is cannot be called a pager.
   The honest options are all unattractive (a `notify_cmd` the user must configure,
   a stronger park, or accepting the weakness and saying so), which is why this is
   recorded rather than answered.
7. **Which of the three readings survives ownership unchanged?** Open. G7 reads the
   finished work and has no veto; a third mode makes "no veto" a choice rather than
   a limitation, and a reviewer whose finding could have stopped the run but did not
   is a different instrument from one that never could. Q3's numerator would then be
   measuring two things at once. Settle before V1 is built, not after.
