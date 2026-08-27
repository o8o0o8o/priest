# priest — the flow, end to end

What happens between a human typing `/priest <task>` and the report at the end:
every phase, every branch, every artifact written, and every point where the run
stops and waits for a person.

**This document is a map, not an authority.** It is the fifth rendering of a flow
that already lives in four places, and a standalone flow doc was tried in this
repo once before and removed — it restated the phases, the routes, the rules and
the baselines, which put a second copy of every published rate somewhere no test
could hold it. So this one is written under three constraints, and they are the
reason it is allowed to exist:

1. **It publishes no rate, baseline, threshold or n.** Every measured number
   stays in the doc that owns it (`USE-CASES.md`, `BLIND-SPOTS.md`, `RULES.md`,
   `RETROSPECTIVE.md`, `COST.md`). Where a number would go, this doc names the
   command that prints it.
2. **It restates no rule.** Rules appear as bare references — **R14**, DESIGN
   §48 — never as a paraphrase that can drift from the sentence it paraphrases.
3. **The one table it does copy — surface → route — is bound by a test.**
   `tests/flow-drift.test.sh` extracts the table from this file and from
   `adapters/crusher/classify.jq` and fails if they disagree, and asserts both
   extractions non-empty first. A copy with a test on it is a cache; a copy
   without one is drift waiting to happen.

Authorities, when this document and one of them disagree: the phases are
[`DESIGN.md`](DESIGN.md), the routes are `adapters/crusher/classify.jq`, the
behaviour is [`RULES.md`](RULES.md), the baselines are
[`USE-CASES.md`](USE-CASES.md), and the protocol as executed is
[`skills/priest/SKILL.md`](../skills/priest/SKILL.md). **They win, every time.**

---

## The one-sentence version

priest is a supervisor with no hands: it invokes an adapter's workflow, stands at
each point that workflow would wait for a person, answers only the classes policy
permits, escalates the rest, records both halves of every decision so agreement
can be measured later, and reads the work itself once before it leaves the
worktree.

It **never** runs except when a human runs it — no hook, no poller, no cron
(enforced by `tests/no-silent-invocation.test.sh`), and it **never** writes into a
run: fixes are applied by resuming the run with a directive.

---

## Pipeline diagram

```mermaid
flowchart TD
    Start(["/priest &lt;task&gt;"]) --> P0[Phase 0 — Resolve the adapter<br/>resolve PRIEST_HOME from the priest-shadow symlink<br/>read adapters/&lt;name&gt;/ADAPTER.md — the five obligations<br/>default adapter: crusher]
    P0 --> P0Chk[Four pre-flight checks, once<br/>priest-pending · priest-check-version<br/>priest-update --auto · priest-contract-drift --loaded --scan]
    P0Chk --> P0Gate{exit 3 on a FIELD check?<br/>gate on exit 3 and nothing else}
    P0Gate -- "pin-only drift" --> P0Repin[--repin, commit both files, carry on<br/>not a question]
    P0Gate -- "warn / exit 0" --> P0b
    P0Gate -- "field drift · blocked run · auto_update=ask" --> P0b
    P0Repin --> P0b

    P0b[Phase 0b — The one prompt<br/>every answerable ask, once, or not at all<br/>11 candidate items, each included ONLY if unresolved<br/>resolve against priest-config / priest-policy first]
    P0b --> P0bAll{every row resolves?}
    P0bAll -- yes --> P0c[no prompt at all — the silence is the deliverable]
    P0bAll -- no --> P0bAsk[one message, one numbered list, defaults marked<br/>name the command that stops each recurring<br/>then WAIT — a timeout degrades to the conservative option]
    P0bAsk --> P0c
    P0b -.- P0bNever["MAY NEVER ENTER IT: the merge gate · a clarify Asked bucket ·<br/>an unresolved INCONCLUSIVE AC · ripper's split ·<br/>a destructive-op confirmation · any escalation<br/>— none of their subjects exists yet"]

    P0c{Phase 0c — optional stages<br/>OFF by default}
    P0c -- "neither asked" --> P1
    P0c -- "lurker on/asked" --> Lurk[priest-route-sources → skill:lurker<br/>priest-context --validate --require-profile<br/>bundle informs the task TEXT only<br/>never sent · never committed · R45]
    Lurk --> P0c2{ripper?}
    P0c -- "ripper on/asked" --> P0c2
    P0c2 -- no --> P1
    P0c2 -- yes --> Rip[skill:ripper → priest-decompose --check<br/>exit 0 = well-formed, NOT approved]
    Rip --> RipGate{{HUMAN GATE — the split<br/>no exception rule · no confidence threshold<br/>no timeout path · never classified<br/>a bad split fails GREEN downstream}}
    RipGate -- approved --> RipEach[each child = its own Phase 1→2 pass, in dependency order<br/>independent children may run in parallel]
    RipGate -- not approved --> StopUser([stop / wait])
    RipEach --> P1

    P1[Phase 1 — Hand the task over<br/>invoke the adapter's workflow with the task VERBATIM, synchronously<br/>no pre-planning · no rewriting · no hints about the plan<br/>the workflow's own clarifying questions go to the USER, not to priest]
    P1 --> L2a

    subgraph LOOP["Phase 2 — the loop, once per yield point"]
      L2a["2a. Read STRUCTURED state<br/>expected_next_action · gates.* · iteration.* · assumptions[]<br/>never the transcript, never a summary"]
      L2a --> L2b[2b. Classify<br/>priest-shadow --dry-run --json wraps it<br/>→ surface · outcome · reason · evidence · cause]
      L2b --> L2c{2c. Route on SURFACE<br/>never on a confidence number<br/>never on your own read over the classifier's}
      L2c -- "landing surface: merge-gate / push-prompt" --> L2h
      L2c -- answer --> L2Ans[resume with the decision<br/>apply the run-wide caps]
      L2c -- policy --> L2Pol[priest-policy get &lt;key&gt;<br/>ask → the Phase 0b answer<br/>escalate only if never asked]
      L2c -- judge --> L2e
      L2c -- escalate --> L2f
      L2c -- park --> L2Park[stop this run, block nobody, say why]
      L2c -- none --> L2a

      L2Ans --> L2f
      L2Pol --> L2f

      L2e{2e. The plan gate<br/>FIRST: may you judge it at all?}
      L2e -- plan-approval-exception --> L2Exc[ESCALATE. No judge is spawned.<br/>clauses read values the RUN wrote:<br/>risk-disclaimer-declared ·<br/>risk-at-or-over-merge-gate-threshold · tier-heavy<br/>never a confidence number DESIGN §101<br/>never the judge's verdict DESIGN §48<br/>payload branches on evidence.disclaimer.rung, not on empty arrays]
      L2Exc --> L2f
      L2e -- plan-approval --> L2Log[["ORDER IS A PRECONDITION:<br/>1 classify → 2 LOG priest-decide → 3 judge/escalate<br/>a gate you have left cannot be logged"]]
      L2Log --> L2Judge[spawn a JUDGE subagent — never judge it inline<br/>DIFFERENT model · fresh context<br/>sees: the plan, the workflow's critique, the risk block,<br/>the repo's invariants — and NOT the conversation<br/>brief's first line = the classifier's verdict, verbatim<br/>+ the design check: git ls-files over CLAUDE/AGENTS/<br/>ARCHITECTURE/docs invariants, passed WHOLE]
      L2Judge --> L2V{verdict × design}
      L2V -- "approve, no reservation, conforms/not-assessable" --> L2Ans
      L2V -- "approve WITH a named reservation" --> L2f
      L2V -- "reject · unsure" --> L2f
      L2V -- "design: contradicts — quotes the invariant" --> L2f
      L2V -.- L2One["ONE-WAY ONLY: a quoted contradiction or a reservation<br/>downgrades an approve; nothing promotes a reject.<br/>not-assessable changes no routing and is reported anyway"]

      L2f["2f. Record the decision — TWICE, before resuming<br/>a. into the RUN's ledger, via the resume directive:<br/>assumptions[] kind=dispatcher-&lt;surface&gt;<br/>&lt;surface&gt; from decisions.schema.json's enum, nothing else<br/>b. into priest's own: bin/priest-decide<br/>--verdict required on judge AND escalate<br/>--snapshot PLAN.md as it stands NOW<br/>--cause when the classifier could not know<br/>quote the receipt's state_sig in the escalation and the directive"]
      L2f --> L2g{2g. terminal, parked or escalated?}
      L2g -- no --> L2a
    end

    L2f -.- L2Cap["CAPS, counted across the whole run — the classifier emits<br/>the class default and cannot count:<br/>crash → resume twice, then park<br/>loop-budget-ack → grant once, then park<br/>gate-b-self-inflicted · convergence → park immediately<br/>(read the loop-budget reason first)"]
    L2f -.- L2Esc["2d. ESCALATION PAYLOAD: forward what the run wrote,<br/>add exactly three things — recommendation,<br/>the evidence used, what each option does.<br/>Answerable from a phone, or it is a bug in the escalation."]

    L2g -- yes --> L2h[2h. THE FINAL REVIEW — G7<br/>once per run, at the FIRST of: merge-gate · push-prompt · terminal<br/>the last point before the work leaves the worktree]
    L2h --> L2hIn[spawn a REVIEWER subagent — different model, fresh context<br/>follows the code-review skill's phases<br/>reads FOUR inputs: the ask VERBATIM R14 · the diff hashed<br/>exactly as the gates hashed it · what was deferred ·<br/>what was decided without the user<br/>never PLAN.md — that is Gate A's question<br/>+ returns 2i's three judgment fields in a separate block]
    L2hIn --> L2hRec["bin/priest-final-review --verdict delivers|shortfall|unsure<br/>closed vocabulary — out-of-vocabulary is REFUSED, not stored<br/>mapped from the reviewer's answer, never from your reading R24<br/>recorded whatever the surface does next"]
    L2hRec --> L2hRoute{the surface it fired on}
    L2hRoute -- merge-gate --> L2hEsc[goes IN the escalation payload<br/>this is what makes that gate answerable remotely]
    L2hRoute -- "push-prompt + standing policy" --> L2hPol[reported, and the policy is STILL honoured<br/>pushing is reversible; the human still holds the merge<br/>the one thing you may not do is soften it]
    L2hRoute -- terminal --> L2i
    L2hEsc --> L2i
    L2hPol --> L2i
    L2h -.- L2hNoVeto["It has NO VETO and needs none.<br/>It is the only pass that reads the work<br/>rather than the run's claims about it."]

    L2i[2i. The retrospective<br/>once per run, right after 2h — or at the loop-budget cap<br/>reads counts already recorded + 2h's verdict<br/>NEVER re-reads the diff — a third read is a third review<br/>bin/priest-retro: 3 fields judged by the 2h reviewer,<br/>3 derived · refuses a count with no cause R41<br/>· refuses a gap with no quoted finding R42<br/>· no route change, no policy key R43<br/>· never a work type guessed from the branch name R44]
    L2i --> P3

    P3[Phase 3 — Analysis: SUGGEST ONLY<br/>bin/priest-analyze --repo --run]
    P3 --> P3Rep[Report, in this order:<br/>1 outcome · 2 the G7 verdict · 3 DECIDED WITHOUT THE USER —<br/>never omitted, prints none when empty R4 · 4 where it stalled ·<br/>5 the retrospective · 6 the quality readings, each with its n ·<br/>7 plugin-level observations, each naming the failure it prevents R20 ·<br/>8 NOT CHECKED — priest-analyze still does not read the diff]
    P3Rep --> P3Off["Then OFFER them — do not stop at the report<br/>one approvable block each: change · prevents · scope · evidence<br/>own-merits label: plugin-bug | plugin-improvement | dispatcher-only"]
    P3Off --> P3Ap{apply_suggestions}
    P3Ap -- never --> P3Send
    P3Ap -- "ask (yes in 0b) / per-run" --> P3Which[ask WHICH now — the list did not exist in 0b<br/>offer none as a real option and mean it<br/>no `always` value exists: without an explicit yes, apply nothing]
    P3Which --> P3Send
    P3Send{send}
    P3Send -- never --> P3Close
    P3Send -- "ask / per-run / always" --> P3Do[show the payload first — --dry-run, every path<br/>pseudonymous at the send boundary; human free text KEPT R28<br/>NOT fail-open: a person typed it, so a failure surfaces<br/>decision rows cannot be rebuilt — those had to be logged at 2f]
    P3Do --> P3Close[Close with the OPEN decisions only<br/>then name the command that stops any repeat ask<br/>Nothing else. Do not re-summarise the run.]
    P3Close --> Done([done])

    %% global exits
    L2c -.-> HandBack([HAND BACK: clarify Asked bucket · unresolved INCONCLUSIVE AC ·<br/>merge gate · destructive-op confirmation · judge said reject/unsure ·<br/>a park class · unclassified · a cap ran out · the contract drifted])
    L2e -.-> HandBack
```

---

## Phases at a glance

| Phase | What priest does | Writes | Exit condition | Failure routing |
|---|---|---|---|---|
| **0** Resolve | resolve `PRIEST_HOME`, read `ADAPTER.md`, four pre-flight checks | `error_log` on a failure | checks done | field-level drift → the 0b prompt; everything else → the report |
| **0b** One prompt | ask every *answerable* item, once — or nothing | nothing | answered, or no item was unresolved | unanswered ⇒ the conservative option, every item |
| **0c** Stages | `lurker` (context) and/or `ripper` (split), both off by default | a bundle / a decomposition, both gitignored | bundle validated · split **approved by a human** | profile mismatch (exit 3) ⇒ re-gather, never override |
| **1** Handover | invoke the adapter's workflow, task verbatim, synchronously | nothing | the workflow returns | corrupting its input is the failure to avoid |
| **2a–2g** The loop | read state → classify → route → **log** → resume | `decisions.jsonl` + the run's `assumptions[]` via the directive | run terminal, parked, or escalated | a cap, a park class, or `unclassified` ⇒ hand back |
| **2h** Final review (G7) | one independent read of the **work** | `final-review.jsonl` | a verdict in the closed vocabulary | it has no veto; a `shortfall` is recorded and reported anyway |
| **2i** Retrospective | why the loop ran as long as it did | `retro.jsonl` | a row with a cause | no cause ⇒ refused, not guessed |
| **3** Analysis | report, then offer approvable suggestions; offer to send | `operations.jsonl` for operator actions | the open-decisions block | without an explicit yes, apply nothing |

**Nothing in this table commits, pushes, edits a file in a run, or writes a run's
state.** The adapter's workflow does all of that; priest answers at its gates.

---

## Surface → route

The **only** table copied out of code here, and `tests/flow-drift.test.sh` binds
it to `adapters/crusher/classify.jq`. The classifier is one adapter's; the
`surface` vocabulary is shared and pinned by `lib/schema/decisions.schema.json`.

| Surface | Route | Why it routes there |
|---|---|---|
| `terminal` | `none` | nothing to decide |
| `live-turn` | `none` | a turn in flight, not a surface |
| `awaiting-agent` | `none` | a subagent is working |
| `crash` | `answer` | resumable — capped at two per run |
| `flakiness` | `answer` | re-run, not a decision about the work |
| `loop-budget-ack` | `answer` | granted at most once per run |
| `push-prompt` | `policy` | pushing is reversible, so it is policy-able |
| `docs-ask` | `policy` | a standing answer exists |
| `release-ask` | `policy` | a standing answer exists |
| `plan-approval` | `judge` | the one judgment call priest auto-decides — in a **separate context, different model** |
| `plan-approval-exception` | `escalate` | a clause the run itself wrote fired; no judge is spawned |
| `merge-gate` | `escalate` | irreversible. No key, no prompt, no pre-answer, ever |
| `clarify-forwarded` | `escalate` | the Asked bucket is the user's, always |
| `inconclusive-ac` | `escalate` | an unresolved INCONCLUSIVE AC is never auto-answered |
| `phase1-preapproval` | `escalate` | not *provably* plan approval ⇒ fail closed |
| `gate-b-self-inflicted` | `park` | defects inside the last round's fixes ⇒ simplify or descope |
| `convergence` | `park` | the count stopped falling |
| `external-handoff` | `park` | blocked on something outside the run |
| `release-failure` | `park` | surfaced for manual resolution |
| `unclassified` | `escalate` | **the fail-closed fallback.** A surface priest cannot name is one it must not answer |

`unparseable` is in the vocabulary but is not a classifier verdict: it is written
by `bin/priest-shadow` for a run whose state is missing or truncated, routes
`park`, and is excluded from every count it would otherwise distort.

`escalate` ≠ `park`: escalate blocks a human **now**, park blocks nobody.
Conflating them produces a pager everyone mutes.

---

## The four stores, and why there are four

Each exists because the row it holds cannot be scored the way the others can.
Merging any two inflates a published rate.

| File | Holds | Written by | Sent? |
|---|---|---|---|
| `decisions.jsonl` | one row per **decision made in a human's place**, with the verdict and the gate-time snapshot | `priest-decide` (at the surface), `priest-shadow` (sampling) — **and nothing else** | yes, pseudonymised |
| `final-review.jsonl` | G7's verdict — hindsight, formed after reading the finished diff | `priest-final-review` | yes |
| `retro.jsonl` | one row per run: why the loop ran as long as it did | `priest-retro` | ids only; the quoted findings stay local |
| `operations.jsonl` | **operator actions** — an amendment directive emitted, a hold recorded. No absent human, no counterfactual answer, so unscoreable | `priest-amend`, `priest-withhold` | **never** — a test asserts `priest-send` cannot learn to read it |

Plus: `error_log` (local capture, transmitted only by `priest-send --errors`),
context bundles and decompositions (gitignored, identified, never sent).

**A stage writes no decision row at all.** `lurker`, `ripper` and `gleaner` decide
nothing in a human's place, and rows that were never decisions inflate every
agreement rate priest publishes — including Step 1's own exit criterion (**R49**).

---

## The three yields no configuration can remove

Everything else in the flow has a setting, a policy key, or an exception rule.
These do not, and the absence is asserted by `tests/one-prompt.test.sh` key by
key:

1. **The merge gate.** Irreversibility stays human. Not a later step; never.
2. **A non-empty clarify Asked bucket, or an unresolved INCONCLUSIVE AC.** These
   survive even the plugin's own autonomous mode — they are what makes optional
   plan-approval defensible at all.
3. **`ripper`'s split.** Whether to *run* ripper is configurable; whether to
   accept the split it produced is not, and `bin/priest-decompose` ships no
   `--approve` flag on purpose.

And one that is a mechanism rather than a yield: **priest never edits a run's
source files or its `STATE.json`.** Fixes are applied by resuming the run with a
directive. `tests/lifecycle-skills.test.sh` enforces it with a static sweep,
because two commands had already broken it behind a confirmation prompt — and a
confirmation prompt is not a mechanism for doing forbidden things, it only moves
the blame.

---

## Where each number in a report comes from

This doc publishes none of them on purpose. The commands that do:

| Reading | Command | Owner doc |
|---|---|---|
| one run, plus the capture reading (H0) | `bin/priest-analyze --repo … --run …` | `RULES.md` **R46** |
| Step 1's progress and exit criterion | `bin/priest-shadow --stats` | `ROADMAP.md` |
| Q1 — rework | `bin/priest-rework --repo …` | `USE-CASES.md` §Q1 |
| Q3 — the G7 negative rate | `bin/priest-final-review --tally` | `USE-CASES.md` §6.2 |
| Q4 — the verification floor, with its readability rate | `bin/priest-void-floor --corpus …` | `USE-CASES.md` §6.2, **R39** |
| estimate vs actual, per tier and branch type | `bin/priest-estimator` | **R47** |
| what earlier runs already parked about these files | `bin/priest-prior-art` | **R45** |
| every issue and insight one run recorded, one row per item | `bin/priest-report` | `lib/schema/report.schema.json` |
| what is blocked on a human right now | `bin/priest-pending` | — |

Below their n-thresholds these print `not reported` rather than a number
(**R8**). Report a refusal as a refusal, report each n beside its rate, and do
not average them, combine them into a score, or read a two-run movement as a
trend (**R12**).

---

## Related files

- [`skills/priest/SKILL.md`](../skills/priest/SKILL.md) — the protocol as executed
- [`DESIGN.md`](DESIGN.md) — the loop, the decision function, escalation, calibration
- [`RULES.md`](RULES.md) — R1–R28, R33, R34, R41+
- [`PIPELINE.md`](PIPELINE.md) — stage vs adapter: the two contracts
- [`adapters/crusher/ADAPTER.md`](../adapters/crusher/ADAPTER.md) — the five obligations
- [`adapters/crusher/classify.jq`](../adapters/crusher/classify.jq) — the routes, authoritative
- [`GOALS.md`](GOALS.md) · [`USE-CASES.md`](USE-CASES.md) · [`ROADMAP.md`](ROADMAP.md)
- `plugins/crusher/skills/crusher/ARCHITECTURE.md` — the same treatment for the workflow priest supervises
