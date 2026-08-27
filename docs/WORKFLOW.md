# Priest Workflow Diagram

Complete workflow of the `priest` dispatcher — from `/priest <task>` invocation through decision routing, execution phases, verification gates, and telemetry.

## Quick Start: Entry Points

```
/priest <task> [--lurker] [--ripper]
       ↓
  Phase 0: Adapter Resolution & Pre-flight
       ↓
  Phase 0b: Optional Stages (if requested)
       ├─ lurker (read-only context gathering)
       └─ ripper (decomposition with human gate)
       ↓
  Phase 1: Plan Approval Gate
       ↓
  Phases 2-8: Execution Loop (with Mechanical Classes)
       ↓
  Parallel: Final Review (G7) & Retrospective (2i)
       ↓
  Phase 5: Final Gate & Merge Push
       ↓
  Telemetry: priest-send
```

---

## Phase 0: Adapter Resolution & Pre-flight Checks

**Purpose:** Validate the plugin adapter and check for contract drift.

```
┌─────────────────────────────────────┐
│  user: /priest <task>               │
│  (default adapter: crusher)         │
└──────────────┬──────────────────────┘
               │
        ┌──────▼───────┐
        │ Resolve       │
        │ adapter dir   │
        └──────┬────────┘
               │
     ┌─────────┼─────────┐
     │         │         │
  ┌──▼──┐  ┌──▼──┐  ┌───▼───┐
  │exit3 │  │exit0 │  │warn   │
  │drift │  │ok    │  │report │
  └──────┘  └──┬───┘  └────┬──┘
             (proceed)    (proceed)
               │            │
         ┌─────▴────────────┘
         │
    [Pre-flight checks]
    ├─ priest-pending --repo <clone>
    │  (Is anything already blocked?)
    │
    ├─ priest-check-version
    │  (Is a newer release available?)
    │
    └─ priest-contract-drift --loaded "<dir>"
       (Has the contract drifted?)
         │
    ┌────▼────────────────────────┐
    │ Non-negotiables Checkpoint: │
    ├────────────────────────────┤
    │ 1. Never ack merge gate    │
    │ 2. Never auto-answer       │
    │    clarify/INCONCLUSIVE    │
    │ 3. Never edit run files    │
    │    from outside            │
    │ 4. Never flip to autonomous│
    │    to dodge a gate         │
    │ 5. Never let timeout stand │
    │    for an approval         │
    │ 6. Never disable a hook    │
    │ 7. Every decision recorded │
    └────┬─────────────────────┘
         │
    ┌────▼──────────────────────┐
    │ Report blocked runs       │
    │ (if any escalations exist)│
    └────┬──────────────────────┘
         │
    (proceed to Phase 0b or Phase 1)
```

---

## Phase 0b: Optional Stages (Off by Default)

**Purpose:** Context gathering and task decomposition.

```
                    ┌─────────────────────┐
                    │ /priest <task>      │
                    │ --lurker --ripper   │
                    └──────────┬──────────┘
                               │
                    ┌──────────▼──────────┐
                    │  Stage 1: Lurker    │
                    │  (Read-only)        │
                    │                     │
                    │  Scope & Context    │
                    │  Gathering          │
                    └──────────┬──────────┘
                               │
                    ┌──────────▼──────────────────┐
                    │  Stage 2: Ripper             │
                    │  (Decomposition)            │
                    │                             │
                    │  Splits task into subtasks  │
                    │  ⬇ HUMAN GATE (always)     │
                    │  (no approval flag)         │
                    │                             │
                    │  Output: Decomposition      │
                    │  artifact                   │
                    └──────────┬──────────────────┘
                               │
                    (proceed to Phase 1)
```

**Key Points:**
- `lurker` is **read-only** context gathering
- `ripper` outputs always go through a **human gate** with no exception rule
- Both are **off by default** — explicit user request only
- Neither writes a `decisions.jsonl` row (stages don't decide, they produce artifacts)

---

## Phase 1: Plan Approval Gate

**Purpose:** Judge reads PLAN.md + critique + risk block against plugin's design invariants.

```
                    ┌──────────────────────┐
                    │ Phase 1:             │
                    │ Plan Assembled       │
                    └──────────┬───────────┘
                               │
                    ┌──────────▼────────────────────┐
                    │ Judge reads:                  │
                    │ ├─ PLAN.md verbatim          │
                    │ ├─ Critique block            │
                    │ │  ([AC], [Blast], [Edge],  │
                    │ │   [Rollback])              │
                    │ ├─ Risk disclaimer           │
                    │ ├─ Design invariants         │
                    │ │  (from git ls-files glob)  │
                    │ └─ Assumptions[]             │
                    │    (auto-decided gates)      │
                    └──────────┬───────────────────┘
                               │
              ┌────────────────┼────────────────┐
              │                │                │
           ┌──▼───┐       ┌────▼────┐    ┌────▼────┐
           │Conforms│      │Not Assess.│  │Contradicts
           └──┬────┘       └────┬────┘    └────┬────┘
              │                 │             │
        ┌─────▼─────────────────▼──────────────▼─────┐
        │ Judge Decision:                           │
        │ ├─ approve   (log, assume, resume)        │
        │ ├─ escalate  (blocks human now)           │
        │ └─ park      (stops run, waits in queue)  │
        └──────────────┬────────────────────────────┘
                       │
          ┌────────────┼────────────┐
          │            │            │
     ┌────▼───┐   ┌────▼──┐   ┌────▼────┐
     │approve  │   │escalate  │park     │
     │         │   │          │         │
     │log to   │   │Notify    │Log &    │
     │decisions│   │Queue if  │Park in  │
     │Resume   │   │necessary │queue    │
     └────┬────┘   └────┬─────┘   └────┬──┘
          │             │              │
    [Phases 2-8]  [HUMAN GATE]   [Resume list]
    Execution     (interrupt)
```

**Exception Rule (R27):** 
Plans that declare risk, score at/above merge-gate threshold, or are marked heavy tier escalate *before* judge runs.

**Recording (R28):**
Labels collected **blind** after escalation. Two fields:
- `verdict`: the decision (answer/escalate/park)
- `snapshot`: inputs at gate time (state_sig hash, PLAN.md copy)

---

## Phase 1 Route: Exception Check

```
     ┌─────────────────────────────────────┐
     │ Plan: Clauses & Risk Check (R27)    │
     └──────────────┬──────────────────────┘
                    │
        ┌───────────┴───────────┐
        │                       │
   ┌────▼──────────┐    ┌──────▼────┐
   │ Any clause?   │    │Any field?  │
   │ ├─ risk-dim  │    │├─risk>=5   │
   │ ├─ tier=heavy│    │├─tier=heavy│
   │ └─ score≥tok │    │└─risk-disc │
   └────┬──────────┘    └──────┬────┘
        │                       │
   [escalate]             [proceed to judge]
   (before judge)
```

---

## Phases 2-8: Execution Loop with Mechanical Decision Routes

**Purpose:** Execute plan, handle crashes/loops, gather outputs.

```
        ┌─────────────────────────────────┐
        │ Phase 2-8: Execution            │
        │ (Variable per plugin)           │
        └────────────┬────────────────────┘
                     │
           ┌─────────▼─────────┐
           │ Dispatch runs,    │
           │ Gather outputs    │
           │ Loop on findings  │
           │                   │
           │ (Phase 3: Review) │
           │ (Phase 4: Verify) │
           │ (Phase 5: Checks) │
           └────────┬──────────┘
                    │
     ┌──────────────┴──────────────┐
     │   Surfacing: Gates & Routes │
     │   (DESIGN.md §3)            │
     └──────────────┬──────────────┘
                    │
        ┌───────────┴──────────────────────────────────┐
        │ Classifier (lib/classify.jq)                 │
        │ Routes on SURFACE CLASS, not confidence      │
        └───────────┬────────────────────────────────┬─┘
                    │                                │
        ┌───────────▼──────────────────┐  ┌──────────▼────────────┐
        │ Mechanical Classes (auto)    │  │ Judgment Classes      │
        │ (DESIGN.md §3, row 1-10)     │  │ (require escalation)  │
        │                              │  │                       │
        │ ├─ crash resume (≤2)         │  │ ├─ No-progress [1]    │
        │ ├─ test flakiness retry (1)  │  │ ├─ Out-of-scope [2]   │
        │ ├─ budget ack (≤1)           │  │ ├─ External [3]       │
        │ ├─ 2nd self_inflicted park   │  │ ├─ Clarify Asked [never auto]
        │ ├─ convergence park          │  │ ├─ INCONCLUSIVE AC    │
        │ ├─ Phase-8+ park (by design) │  │ ├─ Destructive-op     │
        │ └─ [other mech. routes]      │  │ └─ Merge gate [always]
        │                              │  │                       │
        │ OUTCOME:                      │  │ OUTCOME:              │
        │ ├─ auto-resume/auto-grant    │  │ ├─ escalate (human)   │
        │ ├─ auto-park                 │  │ └─ park (queue)       │
        │ └─ pass through              │  │                       │
        └───────────┬──────────────────┘  └──────────┬────────────┘
                    │                                │
                    └────────────┬───────────────────┘
                                 │
                    ┌────────────▼──────────┐
                    │ Outcomes:             │
                    │ ├─ answer (auto)      │
                    │ ├─ escalate (notify)  │
                    │ └─ park (queue)       │
                    └──────────┬────────────┘
                               │
                    ┌──────────▼──────────┐
                    │ Log to:             │
                    │ decisions.jsonl     │
                    │ (all routes!)       │
                    └────────────────────┘
```

### Mechanical Classes: Auto-Decide Routes

| Class | Route | Read from | Auto-Action |
|-------|-------|-----------|------------|
| **Crash resume** (≤2) | auto-resume | `expected_next_action` + mtime age | Resume with `auto-continue` |
| **Test flakiness** (Phase 5 only) | **escalate mid-loop** — record first, retry only after human gate | `quality.flaky` | Escalate; single auto-retry recorded |
| **Fix-loop budget ack** | auto-grant ≤1, then park | `iteration.*`, `gates.loop_budget` | Grant once, park on 2nd |
| **2nd `self_inflicted` Gate-B** | park | `gates.gate_b.passes[].self_inflicted` | Park (simplify or descope) |
| **Convergence** | park | `passes[].reopened` not decreasing | Park (too many loops) |
| **Phase-8+ awaiting-external** | park | phase objects | By design not auto-resumed |

### Judgment Classes: Always Escalate

| Class | Route | Signal |
|-------|-------|--------|
| **No-progress** (Loop rule cl. 1) | escalate | Surfaced payload |
| **Out-of-scope** (Loop rule cl. 2) | escalate | Surfaced payload |
| **External blocker** (Loop rule cl. 3) | escalate | Surfaced payload |
| **Clarify: Asked bucket non-empty** | **escalate, always** | Never auto-answered |
| **Unresolved INCONCLUSIVE AC** | **escalate, always** | Never auto-answered |
| **Destructive-op confirmation** | **escalate, always** | `guard-dangerous-ops.sh` |
| **Merge gate** | **escalate, always** | `gates.merge.required` |

---

## Parallel Tracks: Ungated, No Deciding Power

### Final Review (G7) — Read-only pass before merge

```
┌───────────────────────────────────────┐
│ Parallel: Final Review (G7)           │
│ (Ungated, built during Phase 1)       │
└────────────────┬──────────────────────┘
                 │
    ┌────────────▼────────────────┐
    │ Independent subagent reads: │
    │ ├─ Original ask (verbatim)  │
    │ └─ Finished diff            │
    │                             │
    │ No veto power, no routing   │
    │ Verdict: delivers /         │
    │           shortfall / unsure│
    │                             │
    │ Output: Report only         │
    │ (human reads before merge)  │
    └─────────────────────────────┘
```

### Retrospective (2i) — Why did this take N rounds?

```
┌──────────────────────────────────────┐
│ Parallel: Retrospective (2i)         │
│ (Ungated, built after completion)    │
└─────────────┬────────────────────────┘
              │
   ┌──────────▼──────────────┐
   │ Reviewer reads:         │
   │ ├─ Original scope       │
   │ ├─ Every loop round     │
   │ ├─ Context gaps         │
   │ └─ Code changes         │
   │                         │
   │ Emit (work_type,        │
   │       loop_cause,       │
   │       context_gaps)     │
   │                         │
   │ Persist to: retro.jsonl │
   │ (in *this* repo, not    │
   │  the run's clone)       │
   └─────────────────────────┘
```

**R41:** Refuses a row with no cause  
**R42:** Refuses a context gap with no quoted finding  
**R43:** Tells what *should* have been given, not what priest should decide

---

## Gate-A: Completeness Check (Parallel)

```
┌──────────────────────────────────┐
│ Gate-A: Completeness             │
│ (After Phases 2-4)               │
└────────────┬─────────────────────┘
             │
  ┌──────────▼──────────┐
  │ Verifier reads:     │
  │ ├─ diff             │
  │ ├─ Acceptance       │
  │   Criteria          │
  │ └─ Prior TRACE      │
  │                     │
  │ Question:           │
  │ Does this deliver?  │
  │ (completeness)      │
  │                     │
  │ Verdict:            │
  │ ├─ yes              │
  │ ├─ no               │
  │ └─ partial          │
  └──────────┬──────────┘
             │
   (feeds to Phase 5 surface routing)
```

---

## Gate-B: Adversarial Review (Phase 4, Parallel)

```
┌──────────────────────────────────┐
│ Gate-B: Adversarial Review       │
│ (Phase 4, independent verifier)  │
└────────────┬─────────────────────┘
             │
  ┌──────────▼──────────────────┐
  │ Verifier reads:             │
  │ ├─ diff (full)              │
  │ ├─ Acceptance Criteria      │
  │ ├─ All prior TRACE entries  │
  │ └─ Design invariants        │
  │                             │
  │ Question:                   │
  │ Is this *actually* correct? │
  │ (adversarial mode)          │
  │                             │
  │ Verdict:                    │
  │ ├─ confirmed                │
  │ ├─ plausible                │
  │ ├─ self-inflicted (defect   │
  │ │  in previous round's fix)  │
  │ └─ reopen                   │
  └──────────┬───────────────────┘
             │
   (routes to Phase 5)
```

**Loop rule:** If Gate-B surfaces the same defect twice, park (simplify/descope).

---

## Phase 5: Final Gates & Merge

```
┌─────────────────────────────────┐
│ Phase 5: Final Checks           │
└────────────┬────────────────────┘
             │
  ┌──────────▼──────────────────────┐
  │ Routes on surface class:        │
  │                                 │
  │ From Gate-A/B:                  │
  │ ├─ Reopen (loop Phases 3-4)     │
  │ └─ Pass (proceed)               │
  │                                 │
  │ Docs check (policy):            │
  │ ├─ always ask                   │
  │ ├─ skip                         │
  │ └─ auto-update                  │
  │                                 │
  │ Push decision:                  │
  │ ├─ auto-push (policy)           │
  │ └─ ask human (push-prompt)      │
  └──────────┬───────────────────────┘
             │
  ┌──────────▼──────────────────────┐
  │ Merge Gate: ALWAYS ESCALATES    │
  │ (irreversibility stays human)   │
  │                                 │
  │ Non-negotiable #1               │
  │ Never ack the merge gate        │
  └─────────────────────────────────┘
```

---

## Phase 8-9: Terminal States

```
┌──────────────────────────────────┐
│ Phase 8: Awaiting External       │
│ (by design: not auto-resumed)    │
│                                  │
│ Park in queue                    │
│ (resume manually later)          │
└──────────────────────────────────┘

┌──────────────────────────────────┐
│ Phase 9: Partial/Complete        │
│                                  │
│ ├─ partial-failure               │
│ └─ failed                        │
│                                  │
│ Park in queue                    │
└──────────────────────────────────┘
```

---

## Escalation Payload (DESIGN.md §4)

Every escalation includes:

```json
{
  "run": "run-id",
  "surface": "class-name",
  "gate": "phase-1|phase-3|merge",
  "recommended": "approve|reject|park",
  "reasoning": "...",
  "evidence": "...",
  "resume_command": "priest-resume --run=... --answer=..."
}
```

**Rules:**
1. Non-blocking for the dispatcher (park it, move to next)
2. **Timeout never auto-decides** (degrades to park)
3. Bidirectional, headless-authable channel
4. Never escalate always-park classes; never park always-escalate classes

---

## Calibration: decisions.jsonl

Every decision (answer/escalate/park) writes a row:

```json
{
  "run": "fix-x",
  "surface": "plan-approval",
  "recommended": "approve",
  "confidence": 0.82,
  "human": "reject|approve|park",
  "reason": "...",
  "at": "2026-08-27T...",
  "plugin_version": "0.30.1",
  "plugin_commit": "abc123"
}
```

**Purpose:**
- Track agreement rate per surface class
- Detect trends (escalation rate, regression)
- Train the next policy iteration
- Measure coverage & latency

**Never silent:** Every stall is logged, including parks.

---

## Quality Instruments (A3)

### Q1: Did we rework the lines we wrote?

- **Detector:** `bin/priest-rework`
- **Read:** Git blame of parent commit
- **Metric:** % of runs where output was modified later
- **Baseline:** 16/45 = 35%

### Q3: Did the final review (G7) flag anything?

- **Detector:** `bin/priest-final-review`
- **Read:** Verdict from G7 pass
- **Vocab:** delivers / shortfall / unsure
- **Baseline:** n=0 (no runs completed yet)

### Q4: Void floor — were gates even possible?

- **Detector:** `bin/priest-void-floor`
- **Read:** Classifier dimensions
- **Closed set:** decomposable · undecomposable · clean · no-entry
- **Baseline:** 10/45 measurable = 22%

---

## Telemetry: priest-send

**Command:** `bin/priest-send [--check] [--post]`

Posts to dashboard (if configured):
- `decisions.jsonl` rows (all decisions)
- Per-run envelope with:
  - Gates passed/failed
  - Escalation rate
  - Spec drift (approved vs. delivered scope)
  - Regression (vs. trailing median)
  - Quality signals (Q1/Q3/Q4)
  - Flags raised
  - Plugin version & commit

**Measurements sent (never verdicts):**
- Coverage (% auto-decided)
- Agreement (% where human matched auto-decision)
- Latency (escalation → resolution time)
- Regression (rounds, cost vs. estimate, reopened findings)

**Explicitly NOT sent:**
- `actuals.tokens_*` (forbidden as quality signal by R2.1)
- Confidence scores (accuracy not predictive)
- Transcript prose (identified data)

---

## Full Sequence Diagram

```
User invokes
     │
     ▼
/priest <task> [--lurker] [--ripper]
     │
     ├─→ Phase 0: Adapter & pre-flight
     │        │
     │        └─→ contract-drift check
     │
     ├─→ Phase 0b (optional): Stages
     │        │
     │        ├─→ lurker (read-only context)
     │        │
     │        └─→ ripper (decomposition)
     │                  ⬇ HUMAN GATE
     │
     ├─→ Phase 1: Plan Approval
     │        │
     │        ├─→ Exception check (R27)
     │        │   (risk, tier, score)
     │        │
     │        └─→ Judge reads plan
     │            + critique
     │            + design invariants
     │                  ⬇ GATE
     │            answer/escalate/park
     │
     ├─→ Phases 2-8: Execution Loop
     │        │
     │        ├─→ Dispatch & execute
     │        │
     │        ├─→ Classify surface (auto)
     │        │   ├─ Mechanical classes
     │        │   │  (auto-decide)
     │        │   │
     │        │   └─ Judgment classes
     │        │      (escalate if needed)
     │        │
     │        ├─→ Gate-A: Completeness
     │        │   (parallel)
     │        │
     │        ├─→ Gate-B: Adversarial
     │        │   (parallel)
     │        │
     │        └─→ Phase 5: Final checks
     │            + Docs decision
     │            + Phase 5 route
     │            + Merge gate (always escalate!)
     │
     ├─→ Parallel: Final Review (G7)
     │        (read-only, no veto)
     │
     ├─→ Parallel: Retrospective (2i)
     │        (work_type, loop_cause)
     │
     ├─→ Quality readings
     │   ├─ Q1 (rework %)
     │   ├─ Q3 (G7 verdict)
     │   └─ Q4 (void floor)
     │
     └─→ Telemetry: priest-send
          (posts decisions.jsonl + envelope
           to dashboard, if configured)
          
Output: run complete, analysis report
```

---

## Decision Tree: Where Does My Surface Route?

```
Is this a crash or test flakiness?
  ├─ YES: auto-resume/auto-retry
  └─ NO: next

Is this a budget grant or 2nd self_inflicted?
  ├─ YES: auto-grant (once) / auto-park
  └─ NO: next

Is this convergence (too many loops)?
  ├─ YES: auto-park
  └─ NO: next

Is this a judgment class?
  (no-progress, out-of-scope, external,
   clarify, INCONCLUSIVE, destructive-op, merge)
  ├─ YES: escalate
  └─ NO: next

Is this Phase-8+ or Phase-9?
  ├─ YES: auto-park (by design)
  └─ NO: next

Does this pass Gate-A & Gate-B?
  ├─ NO: reopen loop
  └─ YES: Phase 5 final checks

Merge gate?
  └─ ALWAYS: escalate (irreversibility stays human)
```

---

## Invariants (Never Break These)

1. **Never ack the merge gate** — irreversibility stays human
2. **Never auto-answer clarify Asked or INCONCLUSIVE AC** — they survive autonomous mode
3. **Never edit source files from outside** — breaks review hash & single-commit rule
4. **Never flip to autonomous to dodge a gate** — declining is `park`
5. **Never let timeout stand for approval** — silence is not consent
6. **Never disable or route around a hook** — if it blocks you, it's right
7. **Every decision recorded** — in the run's own ledger

---

## Reference: Tools & Scripts

| Script | Purpose | Input | Output |
|--------|---------|-------|--------|
| `priest-shadow` | Poll, classify, log (Phase 1) | Clone path | `decisions.jsonl` |
| `priest-decide` | Record decision at gate | STATE.json | Decision row |
| `priest-label` | Record human's answer | decision row | Labeled row |
| `priest-pending` | Report blocked runs | Clone path | List of escalations |
| `priest-analyze` | Report one run | STATE.json | H0 capture rate |
| `priest-estimator` | Cost estimate accuracy | STATE.json | R47 metric |
| `priest-rework` | Did we modify our output? | Repo + parent | Q1 metric |
| `priest-final-review` | G7 verdict tallies | Runs + diff | Q3 metric |
| `priest-void-floor` | Gate possibility rate | STATE.json | Q4 metric |
| `priest-prior-art` | Parked followups | Runs | Routes & reads |
| `priest-retro` | Work type & loop cause | Runs | `retro.jsonl` |
| `priest-send` | Post to dashboard | decisions.jsonl | HTTP POST |

---

## Key Rules Referenced

| Rule | Subject |
|------|---------|
| **R1-R26** | Behavior (SKILL.md) |
| **R27** | Plan-approval exception |
| **R28** | Label capture (blind) |
| **R29-R40** | Autonomy buy (USE-CASES.md) |
| **R41-R50** | Quality & telemetry |
| **R7/R8** | Measurement vs. verdict |
| **R10** | Undirected quality ratios |
| **R17** | Detection precision unmeasured |
| **R25/R26** | Design contradiction signals |
| **R39** | Published readability rate |

---

## Phase Status

| Phase | Status | Gated on |
|-------|--------|----------|
| **Phase 0** | Built | – |
| **Phase 0b** | Built (lurker/ripper optional) | User request |
| **Phase 1** | Built (judge) | Step 1 exit ≥20 decisions over ≥3 classes |
| **Phase 2** | Built (mechanical routes) | Step 1 exit (crash, flakiness only) |
| **Step 2 onward** | Open | Phase 1 evidence + measured agreement |
| **G7 (Final Review)** | Built, parallel, ungated | — |
| **2i (Retrospective)** | Built, parallel, ungated | Run completion |
| **Autonomy (A0-A4)** | A0-A3 built, A4 open | A4 needs Step 1 + quality baseline |
| **Telemetry** | Built | — (command only, never automatic) |
