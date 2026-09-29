# Design

> **Telemetry retired.** The decisions, retrospective, final-review and findings-ledger
> stores, and the twenty-one commands that read and wrote them, were removed. Passages
> below that name those commands or stores describe machinery that no longer exists;
> they are kept because the reasoning still explains why things are shaped as they are.
> One exception: `bin/priest-capture` writes a capture-only `decisions.jsonl` again; `priest-decide`
> and the schema this doc names stay retired.
> What priest measures now is in [`METRICS.md`](METRICS.md): time to handover, extra time
> after it, tokens per step, and escalations per run.


How `priest` decides, and when it hands back to a person.

Read [`CONTRACT.md`](CONTRACT.md) first — this document assumes the field names in it.

**This document describes the decision function that exists.**
[`VISION.md`](VISION.md) V1's **third mode** — acting on a run in flight — is now
**built**, and it did exactly what this paragraph predicted: it did not replace
§3, it added a caller.

**The third mode as a caller of §3, in one line.** `bin/priest-intervene` (retired) reads a
run that has *not* stopped, classifies it through the same `lib/classify.jq` §3
describes, and then — instead of routing on that surface — spends a **licence**
on a class named by the operator. The classified surface is recorded rather than
acted on, which is the distinction that keeps §3 intact: the classifier still
says what the run is doing, and nothing about a run's state authorises an
intervention by itself.

Two things in this document are what make that safe, and R55 quotes them rather
than restating them: **§3's refusal to route on a confidence score** — a licence
is a measured interval over labelled outcomes, not a self-report — and **the rule
that the judge's own approve may not stand in for a human**. A third follows from
them and is worth stating here because this is where a reader will look for it:
**no detector may authorise an intervention.** Every signal in `GOALS.md` §B is a
process signal, `USE-CASES.md` §2.1 disqualifies those as quality measures, and a
run visibly going wrong is the most compelling possible moment to intervene and
the worst possible moment to decide the policy.

---

## 1. The loop

> **Superseded as the primary design (2026-08-06).** `priest` is entered as `/priest <task>` and runs **in your session**, so there is no external supervisor, no worktree poller, and no `claude -p`. The orchestration protocol is `skills/priest/SKILL.md`.
>
> This section is kept because it is still the correct design for the *unattended* case — a cron-driven or CI-driven `priest` — and because the `phase:auto-continue` insight below survived intact and is now `lib/classify.jq`'s crash branch. Read it as future work, not as what runs today.

Headless `claude -p` is **single-turn and exits**. It is not a daemon. Anything that must survive across turns, crashes, or reboots needs an external supervisor. That supervisor is `priest`.

```bash
while :; do
  claude -p "$MSG" --output-format stream-json --permission-mode acceptEdits
  S=".priest/priest-crusher/$BRANCH/STATE.json"
  phase=$(jq -r .phase "$S")
  ena=$(jq -r .expected_next_action "$S")

  case "$phase:$ena" in
    done:*)             record_outcome; break ;;
    *:auto-continue)    MSG="continue"; (( crash++ )) ;;   # ended without yielding = crashed
    *:user-approval)    MSG=$(decide "$S")      || break ;;
    *:user-push-prompt) MSG=$(push_policy "$S") || break ;;
  esac
  (( crash > 2 || resumes++ > 12 )) && { park "runaway"; break; }
done
```

The `phase:auto-continue` case is the one a naive wrapper gets wrong. Because the Stop hook *blocks* turn-end while the field says `auto-continue`, a turn that ended anyway did not yield — it died. That distinction is free here and unrecoverable if you try to infer it from transcript prose.

**Per-invocation hygiene:** `flock` on the worktree, a wall-clock `timeout`, a resume cap per run, and a cost cap per run and per queue pass.

---

## 2. Why `supervised`, not `autonomous`

There are two ways to get past the Phase-1 plan gate without a person:

**(a) `autonomy: autonomous`** — the plugin auto-approves its own plan, in its own context, in the same turn that produced it. Fewer round-trips.

**(b) `supervised` + `priest` answers the gate** — a separate process, a fresh context, ideally a **different model**, reading PLAN.md, the critique, and the risk block, returning approve / escalate / park.

(b) is strictly better for a "no issues" goal, and it is the reason the dispatcher framing beats the autonomous-mode framing. LLM judges exhibit measured **self-preference bias** — a model rates its own output higher than equivalent output from elsewhere, plus family bias toward same-family models. Self-approval is a signature, not a gate.

`autonomous` mode is not wrong; it is the design for the case where there is *no* dispatcher. With one, use `supervised`.

**Corollary:** `priest` may never flip a run to `autonomous` to avoid answering something. Declining to answer is `park`.

**And the corollary survives ownership.** [`VISION.md`](VISION.md) V1 makes `priest` responsible for the outcome, which is the strongest possible argument for wanting fewer round-trips — and (a) is still a self-signature, so it is still not the way to get them. This is the one place the two framings could be confused: an *owner* that flipped a run to `autonomous` would have removed the second opinion that made it worth owning. `GOALS.md` §C keeps this limit as permanent, not staged.

The same reasoning fixes the shape of V1's third mode in advance: an intervention is a **directive to the run** (L3 does not move), it is **licensed per class from measured agreement** rather than from a confidence number, and it is **recorded as a decision** so it is scoreable. Three properties, all borrowed from (b), because (b) is the design that earned them.

---

## 3. The decision function

```
decide(STATE.json) → answer(text) | escalate(payload) | park(reason)
```

| Outcome | Meaning | Human impact |
|---|---|---|
| `answer` | Resume with the decision; log it; append to `assumptions[]`. | none now; visible at the merge gate |
| `escalate` | A human is blocked-on **now**. Notify, keep warm, expect minutes-to-hours. | pages someone |
| `park` | Stop this run. It waits in the `priest-resume` list. | none |

There is a fourth outcome, and it is deliberately not in `decide()`'s signature:
`intervene`. It is not reachable from a stop, because it is what happens when
there is **no** stop — `bin/priest-intervene` (retired) is invoked against a working run,
not returned by the function that reads one. Folding it into this table would
suggest the classifier can produce it, and it cannot.

Keeping `escalate` and `park` distinct is what stops the notification channel from becoming a muted pager. Abstention is a non-event; a blocked run is not.

**Park needs a reader.** The muted-pager failure has a mirror image: a park pile nobody opens. For three of the park classes — second-`self_inflicted`, convergence, Phase-8 `awaiting-external` — the *plugin's* intent was "ask a person," and `priest` is converting that into "tell nobody." That is defensible only because the run stays visible in the resume list, which means the resume list is load-bearing and needs an owner. So:

- Parking writes the same `decisions.jsonl` row an escalation does, with `outcome: "park"`. A park is logged evidence, not a silent drop.
- Park interoperates with `gates.loop_budget.park_non_blocking` rather than inventing a parallel notion of parking beside the plugin's own.
- A **park digest** — periodic, low-urgency, one line per parked run — is a Step-3 deliverable alongside the escalation channel. Not a pager; a list. Without it, "park blocks nobody" quietly becomes "park loses the run."

### Route on surface class, not on a confidence score

RLHF-trained models are **systematically miscalibrated**: a stated "90% confident" corresponds to roughly 75% actual accuracy, and peak stated confidence often correlates with wrong answers. A rule shaped `if confidence < 0.8: escalate` calibrates on a number that does not mean what it says.

So the primary router is **deterministic on surface class**, reading fields the plugin already writes:

| Class | Route | Read from |
|---|---|---|
| `auto-continue` **and quiet ≥ N** (crash) | auto-resume, ≤2 | `expected_next_action` + state-file mtime age |
| `auto-continue` **and recently written** | not a surface — a turn in flight | same |
| Test flakiness (Loop rule cl. 4) | **escalate mid-loop** — see note; auto-retry only once it is recorded at handover | `quality.flaky` (Phase 5 only) |
| Fix-loop budget ack | auto-grant ≤1, then **park** | `iteration.*`, `gates.loop_budget` |
| **Second** `self_inflicted` Gate-B pass | **park** — simplify or descope | `gates.gate_b.passes[].self_inflicted` |
| Convergence (Loop rule cl. 5) | **park** | `passes[].reopened` not decreasing |
| Phase-1 plan approval | judge → `answer` or `escalate` | PLAN.md + critique + risk block |
| No-progress / out-of-scope (cl. 1, 2) | **escalate** | Surfacing payload |
| External blocker (cl. 3) | **escalate** | Surfacing payload |
| Clarify **Asked bucket** non-empty | **escalate, always** | never auto-answered |
| Unresolved **INCONCLUSIVE** AC | **escalate, always** | never auto-answered |
| Destructive-op confirmation | **escalate, always** | `guard-dangerous-ops.sh` |
| Merge gate | **escalate, always** | `gates.merge.required` |
| Phase-5 docs ask (legacy runs only; now asked at Phase 1 into `run_answers`) | policy (`always`/`skip` is cheaper than asking) | `docs_update_mode` |
| Phase-5 push prompt | policy | `landing` |
| Phase-8 `awaiting-external`, Phase-9 `partial-failure`/`failed` | **park** — by design not auto-resumed | phase objects |

The LLM judge appears in exactly one row that auto-decides (plan approval), and what it says may only ever **downgrade**: it may turn an `answer` into an `escalate`, never an `escalate` into an `answer`. That direction is safe under miscalibration; the other is not.

**The downgrade is carried by the judge's verdict, not by a confidence number, and that is a correction to what this section used to say.** `decisions.jsonl` carried a `confidence` field for exactly this rule and **nothing ever read it** — `lib/classify.jq` does not mention the word, no command in `bin/` branches on it, and it was populated on 19 of 92 rows. A stored self-report next to an unimplemented rule is the shape §3 above warns about, so the field is gone as of schema 3. What replaces it was already the operative mechanism: an `unsure` escalates, and so does an `approve` that names a reservation (`skills/priest/SKILL.md` 2e). A reservation is **content** — the judge naming something it could not verify — where a number is a self-report §3 says may not be thresholded at all. The rule is unchanged; only the thing that carries it is honest now.

### The judge also answers a question nothing upstream asks

The plugin's Phase-1 critique pass runs on four dimensions — `[AC]`, `[Blast]`, `[Edge]`, `[Rollback]` (`phase-1-preamble.md:441-444`). None of them is *does this plan contradict the design it is being built into*. A plan that violates a written invariant is therefore auto-fixed for AC coverage and reaches the approval gate with nothing flagged, and this gate is the last point before code changes.

So the judge gets a fourth input — the repo's stated invariants, located by a fixed `git ls-files` glob rather than improvised — and returns `conforms` / `contradicts` / `not-assessable` alongside its verdict. See `skills/priest/SKILL.md` 2e.

**This is an input change, not a new mechanism, and it is deliberately not a detector.** "Against the design" is a comparison between prose and prose; no field can hold it, so a structured router cannot see it. Two rules keep it from becoming taste dressed as evidence: **R25** — quote the invariant or do not raise the finding; **R26** — a repo with nothing written down yields `not-assessable`, which changes no routing and is reported anyway.

Both directions are one-way. A quoted contradiction escalates a plan the judge otherwise approved; nothing here can promote a rejection.

**Two rows in this table looked structural and were not.** Both were caught by building the classifier rather than by reading the schema, which is the argument for having built Step 1 before Step 2:

- *Unresolved INCONCLUSIVE AC* — `checks[]` records it as `result: "info"`, indistinguishable there from an ordinary informational row. The real read is the latest `history[]` `*-ac` verdict per AC, minus descoped requirements. See CONTRACT §2.
- *Test flakiness* — `quality.flaky` is only assembled at Phase 5, so it is absent exactly when a mid-loop clause-4 surface fires. Mid-loop flakiness is prose-only and therefore escalates.

The pattern in both: a field's *existence* in the schema says nothing about *when it is written*. A router keyed on a field that is populated one phase too late is a router that silently never fires. Every future row added here needs its write-time checked, not just its name.

**And a third, found by running it rather than reading it.** The crash row read `expected_next_action == "auto-continue"` alone. That value means *the run intends to continue*, and the Stop hook blocks turn-end while it says so — hence "a turn that ended anyway crashed." But a poller cannot observe whether the turn ended: a healthy run mid-turn and a dead one present the identical field. On the first live poll that produced a false `crash` on a run whose state had been written five minutes earlier.

The separator is the state file's **mtime**, and specifically *not* the enumerator's `last_activity_ts`, which prefers a run-authored timestamp (see CONTRACT §1). So the crash row is now two-signal — the field plus a staleness window (`--stale-sec`, default 600) — and a run inside the window is not a surface at all.

Why this mattered more than a single wrong row: `crash` is a class ROADMAP Step 2 intends to *act* on, and the false positive fired on **every** healthy run polled mid-turn. A corpus accumulating those would have measured polling frequency, not agreement. The general lesson extends the two above: a field can be both present and current and still not answer the question you are asking of it.

The second-`self_inflicted` rule is a scar, not a heuristic: two rounds finding a defect in the previous round's fix means simplify or park, never harden harder.

**But it is not yet an evidenced rule, and the one live run available disagrees with it.** `fix/review-loop-too-many-rounds` in the plugin clone reached `self_inflicted: true` at Gate-B passes 2 *and* 3 — the second occurrence, the park trigger — and the human did the opposite: `gates.loop_budget.acked_through: 8`, with a `reason` recording an explicit grant at the round-5 surface, and the run continued to review round 9. n=1, and the policy may well be right. But it means this row is **not** in the same evidentiary position as crash-resume or flakiness-retry, and ROADMAP Step 2 promotes it to *acting* without ever having shadowed it (Step 1's exit criterion — ≥20 decisions over ≥3 classes — does not require covering this one).

Two consequences:

1. Before acting on this row, **read `gates.loop_budget.reason`**. A run a person explicitly chose to continue is not a run to park on the next pass.
2. Shadow this class specifically before Step 2 promotes it. See ROADMAP Step 1's exit criterion.

The same caution applies to the convergence row for a different reason: clause 5 has *two* loops, and `gates.gate_b.passes[]` covers only one of them. The Phase-4 loop's per-round data is `gates.code_review.rounds[]`. A convergence check that reads only `passes[]` is blind to the longer of the two loops.

---

## 4. Escalation

### The payload must be answerable from a phone

A human should not have to open the repo. The Surfacing protocol already writes *why stopped · current state · suggested next move*; `priest` appends:

- its **recommendation** and the reasoning behind it,
- the **evidence** it used (which gate, which AC, which pass),
- the exact **resume command**.

An escalation whose question requires reading the whole run is a bug in the escalation, not a hard question.

### Four rules

1. **Non-blocking for the dispatcher.** An escalation blocks *a run*, never the queue. Park it and move to the next. Otherwise one ambiguous card halts everything overnight.
2. **Timeout never auto-decides.** No "no reply in 4h → approve". A timed-out escalation degrades to `park`. The safety argument collapses the moment silence becomes consent.
3. **Bidirectional, headless-authable channel.** A Slack *incoming webhook* is one-way — fine for "notify", useless for "answer". Interactively-authed MCP servers are absent in headless runs entirely. The answer path needs bot-token auth (e.g. a Telegram bot). Keep a webhook for outcome notifications; use a bot channel for questions.
4. **Never escalate the always-park classes, never park the always-escalate classes.** They mean different things to the person on the other end.

---

## 5. Calibration — escalations are the training data

This is the mechanism that makes coverage grow safely, and it costs nothing to run.

Before escalating, log what `priest` **would** have decided. The human's answer is the label:

```json
{"run":"fix-x","surface":"plan-approval","recommended":"approve",
 "human":"reject","reason":"missed the migration path","at":"..."}
```

(This example carried a `confidence: 0.82` until schema 3. It is gone for the reason
§101 gives — the number was written and never read.)

That yields an empirical agreement rate **per surface class**.

**`abstain` is a label, and it is not a verdict.** A labeller shown a blind view
(**R28**) may be unable to reach any verdict from it. Before there was a value for
that, the row stayed `human: null` — indistinguishable from never having been
looked at, so `--next` served it again; the live log holds one snapshot refused
seven times over three days by a labeller reaching for a word the vocabulary did
not have. `priest-label <sig> abstain "why"` (retired) records it.

It is held **out** of the agreement arithmetic rather than scored, because
`.human == .rec` is false for it and the naive reading is therefore a
*disagreement*. That would charge `priest` for an inadequacy in the snapshot. So an
abstain is neither agreement nor disagreement: it leaves `labelled` — the
denominator every **R50** bound is computed over — untouched, and appears on its own
line in `priest-shadow --stats`. A rising abstain rate is a finding about the blind
view, and the fix for it is a better snapshot, never more autonomy.

### Run identity is `(repo, state_sig)` — the signature alone is not an identity

Moved here from `CLAUDE.md`, which was the only document that carried it while
being the one document loaded on every session regardless of relevance.

`priest_state_signature` fingerprints one `STATE.json`, and `STATE.json` carries no
repo — all 60 corpus files lack the field, and the value the ledger records is
derived by the caller from git. **At a plan gate nearly every field in the slice is
null or zero**, so the signature reduces to roughly `{branch, phase, approved, ena}`
and two clones on the same branch name hash to the same sixteen characters.

All three consumers compose the key through `priest_row_key` / `$PRIEST_ROW_KEY_JQ`
— one definition, so the separator cannot drift. The poller dedups on it,
`priest-decide` (retired) scopes the snapshot filename by a repo digest and **refuses to
overwrite** an existing one, and `priest-label` (retired) refuses an ambiguous signature and
asks for `--repo`.

Each of those three guards exists because of a distinct observed failure, and they
are worth naming separately because two of them are silent:

- one human answer was written onto a **second run's** decision, fabricating a
  disagreement nobody expressed — which corrupts the agreement rate in the
  flattering direction;
- a second clone's snapshot silently **replaced** the first, so the blind label
  collection in **R28** would have been run against the wrong plan;
- a second clone's decision was **dropped as already-seen**, so it never entered
  the corpus at all.

The first two are why identity is not a tidiness concern here: this ledger is the
calibration corpus, and a mis-keyed row does not merely go missing, it votes.

### `decisions.jsonl` is also the outer loop's only corpus

Not just the agreement tally. This matters for how the row is shaped, so it is settled here rather than at Step 5.

The plugin's `outcomes.jsonl` cannot answer the outer loop's central question. It has **no field recording human surfaces** — no yield count, no acked clauses, no surfaced-clause histogram — and its `escalations` field is a trap: it is `(.effort.history // []) | length`, the count of *effort-tier* escalations (`light`→`standard`→`heavy`), nothing to do with a person being blocked. Rule 0 forbids adding the missing field.

So "where do runs stall on a human" is answerable **only** from this log. Which means:

- **Every** decision writes a row — `answer`, `escalate`, and `park` alike. A park that goes unlogged is a stall that never happened, as far as any later analysis can tell.
- Rows carry the plugin version and commit, so a pipeline-level pattern can be attributed to a plugin revision rather than to noise.
- The schema is pinned (`lib/schema/decisions.schema.json`) and versioned. An outer loop reading a log whose shape drifted mid-corpus will find patterns that are artifacts of the schema change.
- The log lives at `(claude)/priest/decisions.jsonl`, uncommitted. It is per-dispatcher, not per-clone — which answers ROADMAP's open question 4, as `.gitignore` already assumed. It used to live in the priest checkout, which is not the same thing as per-dispatcher once priest is checked out more than once; `bin/priest-migrate-stores` gathers what those paths left behind.

The practical consequence for sequencing: **the outer loop's corpus does not start accumulating until Step 1 ships.** Today's `outcomes.jsonl` holds 2 rows. That pushes "analyze runs and patch the plugin" further out than "after the inner loop is calibrated" — it is gated on a corpus that does not exist yet, and Step 1 is what starts the clock. A class is promoted from *always-escalate* to *auto-decide* only when measured agreement justifies it — never because the model claims to feel confident. This is the selective-prediction tradeoff stated honestly: declining to answer raises accuracy on what you do answer, at the cost of resolving less automatically, and the tradeoff is only tunable if the uncertainty signal is real.

It also makes "no human in almost all cases" measurable rather than aspirational:

- **coverage** — % of surfaces auto-decided
- **agreement** — % of auto-decisions a human would have made the same way
- **latency** — escalation → resolution

### Two health signals, from day one

- **The escalation rate, reported and not judged.** It stood here as *"high (>~40%)* → the task intake is the problem, not the judge", and the `~40%` named no sample it came from. **R8** deletes a number with no provenance rather than debating it, so the number is gone and the measurement stays: `priest-shadow --stats` prints the rate with its 95% interval and attaches no verdict until there is a distribution to set one from (**R7**). The *reading* survives — under-specified work should be bounced before a run is spent on it — it just no longer claims to know where the line is.
- **The assent rate → rubber-stamping.** This was *"escalation rate near zero"*, which watches the wrong variable: escalation counts how often `priest` **asks**, and rubber-stamping is a property of how often the human **assents**. The two came apart on the live corpus — 51% escalation, and 9 of 9 labelled escalations answered `approve`. So the signal is `approve / labelled`, per class, with 100% as the alarm rather than the goal, and a single-category label column blocking promotion outright (**R50**). The cross-check against outcomes still holds and is still worth doing: auto-approved runs that later produce merge-gate rejections or reverts mean the judge is confidently wrong.

---

## 6. Applying fixes — three targets, kept separate

1. **Fixes to the task's code** → **always by resuming the run with a directive.** Never by `priest` editing files. Direct edits break `reviewed_diff_sha`, the single-commit rule, and Gate B's delta boundary.
2. **Fixes to the run** (wrong effort tier, wrong scope) → abandon and re-invoke with different parameters; record why.
3. **Fixes to `priest-crusher-plugin` itself** → out of band, never in the dispatcher's hot loop, and gated by the plugin's `eval/verifier-eval.js` regression suite before landing.

Target 3 is a separate outer loop (read `outcomes.jsonl` across runs, propose prompt/hook changes, prove them against the eval, open a PR). **It is explicitly out of scope until plan-gate agreement is measured** over the plan-gate rows `bin/priest-capture` writes — `would_be` beside `human` in `(claude)/priest/decisions.jsonl`. The rows exist; no rate is computed from them yet. A self-modifying dispatcher that has not yet demonstrated it can answer a plan gate correctly is not a system, it is a drift generator.

---

## 7. Non-negotiables

- Never ack the merge gate.
- Never auto-answer a non-empty clarify Asked bucket or an unresolved INCONCLUSIVE AC.
- Never edit a run's source or `STATE.json` from outside the run.
- Never flip `autonomy` to dodge a gate.
- Never let a timeout stand in for an approval.
- Never disable or route around a plugin hook. If a hook blocks `priest`, the hook is right.
