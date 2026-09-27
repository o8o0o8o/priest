# priest — the flow, end to end

> **Telemetry retired.** The decisions, retrospective, final-review and findings-ledger
> stores, and the twenty-one commands that read and wrote them, were removed. Passages
> below that name those commands or stores describe machinery that no longer exists;
> they are kept because the reasoning still explains why things are shaped as they are.
> What priest measures now is in [`METRICS.md`](METRICS.md): time to handover, extra time
> after it, tokens per step, and escalations per run.


What happens between a human typing `/priest <task>` and the report at the end:
every phase, every branch, every artifact written, and every point where the run
stops and waits for a person — first as **numbered logic steps** with the actual
predicates, then as a **diagram**, then as the reference tables.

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
3. **The two tables it copies out of code are bound by nothing.** The
   classifier's **precedence ladder** (in the logic steps) and its **surface →
   route** pairs used to be extracted from this file and from `lib/classify.jq`
   and compared in file order by `tests/flow-drift.test.sh` (deleted). That test is gone.
   A copy with a test on it is a cache; these two are now copies without one,
   which is drift waiting to happen — check them against the classifier by hand
   before trusting either.

4. **It describes only what runs.** [`VISION.md`](VISION.md) states where `priest`
   is going, and **none of it is in this map** — no third mode, no scenario route,
   no insight handover, no emissary emission. (The architect verdict was on this
   list until V6 was built; it is `priest-ripper`'s now and belongs to the map.) That is the
   fourth constraint and it is the same argument as the first three: a map that
   drew an unbuilt branch would send a reader looking for a step that does not
   exist. Where a vision item will eventually change a step, the step's own doc
   says so — this one does not, because a status that lived here would be a
   number-shaped claim with no test on it.

Authorities, when this document and one of them disagree: the phases are
[`DESIGN.md`](DESIGN.md), the routes are `lib/classify.jq`, the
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

It runs unasked only through its fixed set of hooks, which notify or record and
never decide; its one automatic send is the `/priest` closing step, and only while
`send` is `always` (the default) or `per-run` — `send=never` stops it. No poller, no
cron (`tests/no-silent-invocation.test.sh`), and it **never** writes a run's state:
fixes are applied by resuming the run with a directive.

---

## The flow as logic steps

The same run as a deterministic procedure: every step numbered, every branch
stated as a predicate over a named field, every effect named, and every place
the procedure must stop. The diagram below is this, drawn.

Notation: **READ** = fields or commands consulted · **IF** = the predicate ·
**THEN** = the effect · **WRITE** = what lands on disk · **STOP** = control
returns to the human.

**The spine, simplified** — the steps and the three ways out. The full diagram
further down carries the predicates; this one carries only the shape.

```mermaid
flowchart TD
    S1["1 · four pre-flight checks<br/>gate on exit 3, nothing else"] --> S2["2 · the one prompt<br/>every answerable ask, once — or none"]
    S2 --> S3{"3 · stages?<br/>all default on"}
    S3 -- "priest-lurker" --> S3a["context bundle → the task TEXT only"]
    S3 -- "priest-ripper" --> S3b["split → HUMAN GATE, no exception rule"]
    S3 -- "neither" --> S4
    S3a --> S4
    S3b --> S4["4 · hand the task over, verbatim"]

    S4 --> S5["5 · read structured state"]
    S5 --> S6["6 · classify — first match on the ladder wins"]
    S6 --> S7{"7 · route on surface"}
    S7 -- "answer · policy" --> S10
    S7 -- "judge" --> S9["9 · plan gate<br/>exception? escalate.<br/>else judge in a separate context"]
    S9 --> S10["10 · record the decision TWICE<br/>run's ledger + priest's — before resuming"]
    S7 -- "escalate" --> S8["8 · payload → STOP, ask the user"]
    S7 -- "park" --> SPark["STOP this run · block nobody"]
    S7 -- "none" --> S5
    S8 --> S10
    S10 --> S11{"11 · terminal, parked or escalated?"}
    S11 -- "no" --> S5
    S11 -- "yes" --> S12a["12a · final review G7<br/>reads the WORK, not the claims · no veto"]
    S12a --> S12b["12b · retrospective<br/>why the loop ran that long"]
    S12b --> S12c["12c · report → 12d offer → 12e send → 12f open decisions"]
    S12c --> Done(["done"])

    S7 -.->|"landing surface"| S12a
```

---

### Step 1 — Three pre-flight checks, once

```
IF     command -v priest-shadow finds nothing → STOP: priest is not on PATH.
                                                The only install blocker.
RUN    priest-check-version                   → prints one line or nothing; exit 0 always
RUN    priest-update --auto --repo <clone>    → acts on `auto_update`
RUN    priest-contract-drift --loaded "<plugin root Claude Code loaded>" --scan <clone>
```

**There is no adapter-resolution step.** There is no adapter: the layer was
collapsed into `lib/`, so the plugin-shaped jq modules sit at a fixed path and
`priest_jq_module` resolves them with no setting and no lookup — it distinguishes a
missing module from one that loads without an export its caller references, and dies
naming which, because a module that compiles and a module that exports what the
callers call are different claims. `CONTRACT.md` §6 states what priest needs from the
workflow;

Then exactly one decision, and it has one input:

```
IF     exit == 3 AND a FIELD-level check drifted   → carry into Step 2's prompt
ELIF   exit == 3 AND every field check reads `ok`  → pin-only:
                                                     report it and CONTINUE
                                                     (not a question)
ELIF   exit == 3 from priest-update --auto         → carry into Step 2's prompt
ELSE   (warn, exit 0)                              → goes in the Step 12 report, NOT into a question
```

**Gate on `exit 3` and on nothing else.** The checker already encodes which
findings can still bite; do not re-adjudicate that split in prose. Three
predicates that must evaluate false:

```
IF     you are writing "the failure direction is fail-safe, my recommendation is proceed"
                                    → you have already concluded it cannot hurt this run.
                                      There is nothing to ask. It is report material.
IF     the finding is another run's history
                                    → NOT a gate. The fix would mean editing a run's
                                      state from outside it, which is forbidden outright.
IF     priest-check-version printed nothing
                                    → report "no newer release reported".
                                      NEVER "up to date" — it answers from a ≤24h cache.
```

`priest-update --auto`, by setting: `background` (the default) applies and prints
one line, exit 0 · `ask` prints both versions and exits 3 · `never` is silent,
exit 0. **Exit 3 here never gates the run.** And after a `background` update that
moved the minor or major version, **re-read `SKILL.md` before Step 4** — the prose
you are running on came from the old checkout while `bin/` is now the new one.

### Step 1b — Attach, or open a dispatch

The branch is decided by the invocation, not by the store.

```
IF     the invocation carried NO task        → this is a RESUME.
                                               RUN priest-attach --repo <clone>
                                                   → read-only; writes nothing, resumes nothing
                                               Put the resumable dispatches to the human,
                                               let them pick, re-enter at the phase the
                                               reading names. Open NO dispatch.
                                               Empty store → priest-attach says so;
                                               ask for a task, do not invent one.

ELSE   (the invocation carried a task)       → this is a NEW RUN. The dispatch store is
                                               NOT read: no attach, no counts, nothing
                                               about earlier dispatches.
                                               RUN priest-dispatch --open "<task verbatim>"
```

An argument that is empty or whitespace-only carried no task, so it takes the
resume branch. The condition is the ask, never how the host renders its absence.

```
THE ROUTING TABLE IS THE RESUME BRANCH'S, ENTIRELY:
       attach: YES + a run     → re-enter Phase 2 at the paused surface
       attach: YES + no run    → re-enter Phase 0c/1 with the record's own task
       attach: no              → the printed reason decides; none of them is "start over quietly"
       UNREADABLE              → the resume branch reports it. A task-carrying invocation
                                 does not, because it does not read the store.
```

A dispatch is not a decision and reaches no denominator. The task-carrying branch
reads nothing, which costs a real guarantee rather than a courtesy:
`priest-attach` marks a dispatch resumable whenever its run is paused, while
`priest-pending` filters to escalations, so the two readings do not cover the same
set and nothing now covers the difference. That cost was put to a human and
accepted, with no replacement. **R62** is the rule, `RULES.md` carries the argument
and what it supersedes, and `tests/attach-invocation.test.sh` holds both. **R66**
then dropped `priest-pending` from Step 1, so the escalations are uncovered on this
branch too and neither reading runs on a task-carrying invocation.

### Step 2 — The one prompt: build it, or do not ask

```
FOR each of the 11 candidate items:
    READ   priest-config get <key>  /  priest-policy get <key> --repo <clone>
    IF     the value is `ask` AND the user has not already said
                                    → include the item
    ELIF   the value is `per-run`   → EXCLUDE. That value means "keep asking at its
                                      own natural point", which is what it will do.
    ELSE                            → EXCLUDE. A setting already answered it.
IF     no item was included         → NO PROMPT. Go to Step 3.
                                      The silence is the deliverable, not an omission.
ELSE   emit ONE message: one numbered list · each default marked so "just go" is a
       real answer · each policy item accompanied by the command that stops it
       recurring
       THEN WAIT.
IF     unanswered                   → every item degrades to its CONSERVATIVE option:
                                      do not proceed on a drift · do not update ·
                                      do not run a stage · do not push · do not send ·
                                      apply nothing.  A timeout is not consent.
IF     the update item was answered yes
                                    → apply it HERE, before Step 4. Nothing is in flight yet.
```

**Membership test for this prompt — both halves are required:** the item's inputs
must all exist *now*, and no setting may already answer it. So these can never
enter it, at any value of any key:

```
the merge gate · a clarify Asked bucket · an unresolved INCONCLUSIVE AC ·
priest-ripper's split · a destructive-op confirmation · any escalate · any plan-gate escalation
```

Their subjects do not exist yet. Consolidating the answerable asks was only
defensible because the unanswerable ones did not move.

### Step 3 — The three stages, all defaulting to `on`

```
IF     the user named the stage, asked for what it does, or said yes in Step 2
                                    → run it
ELIF   priest-config get <stage> == "on"   (THE DEFAULT for all three)
                                    → run it
ELSE                                → SKIP. Never insert one because the task
                                      looks like it would benefit.
```

#### 3a. `priest-lurker`, if context is wanted

```
RUN    bin/priest-route-sources "<task>"   → { sources, pattern_matched, primary_profile }
                                             first pattern to match wins
RUN    bin/priest-context --profiles       → the profile exists
RUN    skill:priest-lurker --sources <routed> --profile <primary>
RUN    bin/priest-context --validate <bundle> --require-profile <name>
IF     exit == 3                    → profile mismatch. RE-GATHER. Never override.
IF     exit == 2                    → malformed bundle.
THEN   the bundle goes to 3b as priest-ripper's input, AND its path is named in the
       Step 4 handover so the workflow's own recon reads it instead of re-reading
       the same ticket. That makes the run SEEDED → Step 5's plan gate ESCALATES
       rather than being judged (R52).
       It never reaches priest-send · is never committed · its `inferred` findings
       are never passed on as fact. R45 is untouched: prior art from earlier RUNS
       still travels the plugin's own Phase 1 or the human, never this handover.
```

#### 3b. `priest-ripper`, sizing the task and splitting it if it needs it

```
RUN    skill:priest-ripper <task verbatim> [+ the bundle]
RUN    bin/priest-decompose --check <decomposition> [--bundle <bundle>]
IF     exit == 0                    → WELL-FORMED, **not approved**
                                      prints the SIZE VERDICT first:
                                      already-standard-size (a PASS-THROUGH, one
                                      task) or split-needed, each with its reason.
                                      A verdict contradicting tasks[] is REFUSED.
RUN    bin/priest-decompose --order <decomposition>
                                    → the dependency-derived order, in WAVES.
                                      A DEFAULT, not the order.
                                      Plus, per write-disjoint wave, a
                                      PARALLELISABLE line — advice, not
                                      concurrency (one child at a time).
STOP   → present the split and wait. This gate has no exception rule, no
         confidence threshold, no timeout path; it is not a surface, is never
         classified, and never reaches classify.jq. priest does not decide it at all.
         A bad split fails GREEN downstream: each child passes its own criteria
         while the whole is unfinished. A PASS-THROUGH stops here too — a wrong
         size reading is as unrecoverable as a wrong split.
ASK    on a SPLIT, two questions: approve the split, AND choose the run ORDER. The
       waves fix only what cannot start before what; everything they leave free is
       the human's call.
       On a PASS-THROUGH, ONE question: is this really one unit, at the merged
       max(D,R) recorded? There is no split to approve and a one-task graph has
       exactly one legal ordering, so asking for it would be asking the human to
       ratify a derivation.
RUN    bin/priest-dispatch --stage-done <id> --stage ripper=ok:<dec> --order t1,t3,t2 --to crusher
                                    → the order must be a PERMUTATION of tasks[];
                                      unknown / omitted / repeated ids are refused.
                                      RECORDED, never recomputed — a resume that
                                      re-derived it would overwrite the answer.
ON approval → each child is its own Step 4 → Step 5 pass, in the RECORDED order,
              ONE BOUNDARY AT A TIME. A child whose dependency has not landed does
              not start, whatever the order says — the graph is a floor.
              (Children are never dispatched concurrently: discovery names the run
              by diffing branches across the spawn, and two boundaries in flight
              produce two new branches neither snapshot can attribute.)
WRITE  nothing. No stage writes a decision row — a stage decides nothing in a
       human's place, and a row that was never a decision inflates every published
       agreement rate (R49). Both answers here came from the human directly, so
       there is no counterfactual to score.
```

#### 3c. `priest-gleaner`, if the issues a finished run recorded are wanted

Runs AFTER the work, unlike 3a and 3b. Reached from Step 12c.

```
RUN    bin/priest-report --repo <clone> --run <branch>
                                    → one row per issue or insight the run recorded,
                                      validated against lib/schema/report.schema.json
RUN    skill:priest-gleaner                → wraps it; the report stays on disk and is never sent
WRITE  nothing — no decision row, and nothing may route on it (R49). It grants no
       authority, so it needs no gate.
```

### Step 4 — Hand the task over

```
SPAWN  the workflow with the task VERBATIM, into a SUBAGENT
       (the boundary; your turn ends with the spawn, and the
        completion notification is what Step 5 begins on)
DO NOT pre-plan · rewrite the description · pass hints about what the plan should be.
       The workflow's own Phase 1 is the contract; corrupting its input to make
       your later judging easier defeats the point of a second opinion.
IF     the workflow asks a clarifying question
       → the boundary CANNOT ask one (a subagent has no AskUserQuestion), so it
         hands back and YOU put the question to the person, here, in the main
         thread. It passes through you; you never answer it.
THEN   your turn ENDS. Step 5 begins on the completion notification, not on a
       return — there is nothing to proceed to in this turn.
```

### Step 5 — Read state. Structured fields only

```
READ   the run through `priest-gate`, whose EXIT CODE is the reading — all nine
       routed by SKILL.md §2·0, which is the authority for the table.
       Behind that: the workflow's state file — expected_next_action · gates.* ·
       iteration.* · requirements[] · history[] · assumptions[] · quality.* · effort.*
NEVER  the transcript · a status message · a summary you just read.
       Prose is for the escalation payload; fields are for the routing.
```

### Step 6 — Classify: the precedence ladder

```
RUN    bin/priest-shadow --repo <clone> --json                (the easier path)
   or  jq --argjson cap <tier-cap> --argjson age_sec <state-file-age> \
          --argjson stale_sec 600 -f lib/classify.jq <state-file>
→      { surface, outcome, cause, reason, evidence }
```

**The ladder is evaluated top to bottom and the first match wins.** The order is
the logic: hard stops before park classes before the answerable ones, so a run
matching several branches gets the most conservative available.

Rungs 1–4 are the part worth reading twice, because for a long time the file said
"hard stops first" and the code did not do it. The three stops used to live inside
the `ena == "user-approval"` section — below `terminal`, `auto-continue`,
`awaiting-agent` and `push-prompt`, none of which is gated on user-approval — so a
run carrying an open merge gate that also matched an earlier rung never reached
the stop. `phase:"done"` was the worst case: it returns `outcome: "none"`, which
tells the caller not to log the row, so an open gate there was neither escalated
nor recorded.

`terminal` now sits between them, and the split is measured rather than
aesthetic. The clarify and merge predicates are precise enough to be false on a
genuinely finished run (a merged run carries `passed: true`, a finished run's
bucket is empty), so they cost nothing above `terminal`. The inconclusive-AC stop
is not: hoisting it above `terminal` escalated a real finished corpus run whose AC
resolution was recorded in prose the reader cannot decompose. An unresolved AC
blocks a run that is still running; there is no gate left to answer on one that is
not. `tests/classify.test.sh` holds every one of these with a near-miss. `cause` is
derived inside `out()` from `surface` and `outcome` together, never passed in, so
a route that did not escalate structurally cannot carry a cause and one that did
cannot forget it (**R34**).

<!-- flow-logic:precedence -->
```precedence
1   clarify-forwarded        escalate  clarify_forward_pending is present and not an object, OR .pending, OR the questions bucket is non-empty
2   merge-gate               escalate  gates.merge exists AND NOT passed AND NOT acked AND required is not false
3   terminal                 none      phase == "done"
4   unclassified             escalate  history or requirements is present and is not a list of objects
5   inconclusive-ac          escalate  an AC's latest verdict is INCONCLUSIVE
6   inconclusive-check       escalate  a generic quality check's latest verdict is INCONCLUSIVE and its checks[] row is not descoped-by-user
7   unclassified             escalate  ena == "auto-continue" AND age_sec < 0
8   live-turn                none      ena == "auto-continue" AND age_sec < stale_sec
9   crash                    answer    ena == "auto-continue" AND age_sec >= stale_sec
10  unclassified             escalate  ena == "awaiting-agent" AND age_sec < 0
11  awaiting-agent           none      ena == "awaiting-agent" AND age_sec < stale_sec
12  crash                    answer    ena == "awaiting-agent" AND age_sec >= stale_sec
13  push-prompt              policy    ena == "user-push-prompt"
14  unclassified             escalate  ena is none of the five contract values
15  plan-approval-exception  escalate  phase=="define" AND NOT approved AND plan_assembled AND exception_clauses non-empty
16  plan-approval            judge     phase=="define" AND NOT approved AND plan_assembled AND exception_clauses empty
17  phase1-preapproval       escalate  phase=="define" AND NOT approved AND NOT plan_assembled
18  gate-b-self-inflicted    park      self_inflicted_passes >= 2
19  convergence              park      reopened count failed to DECREASE in either loop
20  flakiness                answer    quality.flaky == true
21  loop-budget-ack          answer    loop_count > effective_budget
22  external-handoff         park      phase=="external" AND status in {awaiting-external, declared}
23  release-failure          park      phase=="release" AND status in {partial-failure, failed}
24  docs-ask                 policy    settings_known AND phase=="handover" AND (.run_answers == null) AND docs_update_mode == "ask"
25  release-ask              policy    settings_known AND phase=="release" AND (.run_answers == null) AND release_mode == "ask"
26  unclassified             escalate  FAIL CLOSED — a user-approval stop matching no branch
```

Four of those predicates are worth stating as logic rather than as prose,
because each was got wrong once:

```
age_sec        separates a LIVE TURN from a CRASH on the same field value. Without
               it every healthy run polled mid-turn logs a spurious crash — and
               age_sec < 0 (unreadable) escalates rather than guessing either way.
               The two ena values invert: on auto-continue the Stop hook BLOCKS a
               legitimate stop, so quiet ⇒ died; on awaiting-agent the hook PERMITS
               the yield, so quiet is the normal case until it outlasts a subagent.
plan_assembled requirements[] non-empty AND a define-requirements history entry with
               all_covered==true AND a define-disclaimer entry. `define-estimate` is
               deliberately excluded: its step is fail-open, so its absence would not
               prove the gate was unreached.
non_decreasing compares only the latest adjacent pair, over BOTH loops. An
               unevaluable series never fires: this class PARKS, so a false positive
               does not block a human — it silently ends a loop that had not
               converged and writes a wrong row into the corpus.
quality.flaky  is assembled at Phase 5, so branch 20 fires only for a run already at
               handover. MID-LOOP FLAKINESS IS NOT STRUCTURALLY DETECTABLE — its
               clause lives in TRACE prose, which the classifier will not read. Such
               a run correctly falls to 26 and escalates.
```

Then, and only then:

```
ROUTE on `surface`.
NEVER on a confidence number, and never on your own read over the classifier's.
IF     you disagree with the classifier
                                    → that is a FINDING for Step 12,
                                      not a licence to override it silently.
```

### Step 7 — Route, and apply the caps the classifier cannot

`outcome` → what happens:

| `outcome` | Action |
|---|---|
| `answer` | resume with the decision, subject to the caps below |
| `escalate` | STOP. Ask the user, with Step 8's payload |
| `park` | stop this run. Block nobody. Say it is parked and why |
| `policy` | `priest-policy get <key> --repo <clone>`; act on the standing answer. `ask` ⇒ use Step 2's answer. Escalate **only** if it was never asked — a `per-run` value, or a key that became relevant mid-run — or if the command EXITS NON-ZERO, which means the key resolved outside its vocabulary and there is no answer to act on |
| `judge` | Step 9 |
| `none` | not a decision. Keep waiting |

```
IF     surface in { merge-gate, push-prompt }     → RUN STEP 10 FIRST.
       The final review is an INPUT to how you answer a landing surface,
       not something that happens afterwards.
```

**The caps are counted across the whole run.** The classifier emits the class
default and *cannot* count — this is the one place priest's own state beats it:

```
READ   gates.loop_budget.reason  BEFORE acting on any park class.
       A run a human already granted a bounded continuation on is not a run to
       park on the next pass.

crash                  → resume at most TWICE, then park. A third crash is a real
                         problem, not a flake.
loop-budget-ack        → grant at most ONCE, then park.
gate-b-self-inflicted  → park IMMEDIATELY. Never grant "one more round".
convergence            → park IMMEDIATELY. Two rounds finding defects inside the
                         previous round's fixes means simplify or descope,
                         never harden harder.
```

`push-prompt` is the common `policy` surface: `push-and-pr` (the default — push
and open the PR) · `ask` (answered in Step 2) · `hold` (commit locally, push
nothing, say so) · `push` (push the branch, open no PR). **Opening a PR is
reversible, so it is policy-able — which is also why it is the one gate key whose
default acts. Merging is not, so the merge gate has no policy key and never
will.**

### Step 8 — Escalation payload

```
FORWARD  what the workflow already wrote: why it stopped, the state it is in,
         its own suggested moves.  Do NOT re-author it.
ADD      exactly three things:
         1. your recommendation, with the reasoning in one or two lines
         2. the evidence you used — which gate, which AC, which pass, which counter
         3. what happens on each option
TEST     can this be answered from a phone?
IF       no → that is a bug in the escalation, not a hard question.
```

### Step 9 — The plan gate

#### 9a. First: may you judge it at all?

```
IF     priest SEEDED this run's input (Step 4 handed over a priest-lurker bundle)
       → ESCALATE (R52). Do not spawn a judge, whatever the surface says.
         A PRECONDITION, not a clause: it is answered from priest's OWN record
         (priest-dispatch --show <id>), not from anything the run wrote, which is
         why it is not in lib/classify.jq. One-way, like every rule at this gate —
         it can only turn a judgeable plan into an escalation, never the reverse.
IF     surface == "plan-approval-exception"
       → ESCALATE. Do not spawn a judge. Do not resume.
IF     surface == "plan-approval"
       → continue to 9b.
```

With `priest-lurker` defaulting to `on`, the first branch is the COMMON case, not the
exception. That is the price of the seam and it is the right way round: priest
gives up authority over the plan in exchange for the run having read the context.
It is an escalate, not a park — a human can answer it now.

The clauses live in the adapter and each reads a value **the run wrote**:

```
risk-disclaimer-declared                 disclaimer rung in 1..3 — the run declared a risk
risk-at-or-over-merge-gate-threshold     effort.risk >= settings.resolved.risk_gate_threshold
                                         (both must be numbers; on an older run the
                                          threshold is null and this clause does not
                                          evaluate — clause 1 covers the ground)
tier-heavy                               effort.tier == "heavy"
```

**Never a confidence number** (DESIGN §101 forbids it promoting an escalate) and
**never the judge's own verdict** (DESIGN §48 forbids it standing in for a human).
`watchlisted` is deliberately **not** a clause — excluded on the measurement, not
on taste; it is payload for the judge, never the detector.

Building the payload — **branch on `rung`, never on whether the arrays are
empty**, because at rungs 2 and 3 both arrays are empty *by construction*:

```
rung 1     → quote evidence.disclaimer.dimensions. If unknown_dimensions is also
             non-empty, name those too: the run declared something priest could
             not resolve, and that is worth its own sentence.
rung 2, 3  → "the run declared a risk and did NOT say which." No dimension name
             exists to quote. This is R36's case, it is a DIFFERENT escalation from
             a named one, and it must not be reported as though nothing was declared.
rung 4     → this clause did not fire. Check exception_clauses for the other two.
rung 5     → cannot appear here: it means no define-disclaimer entry exists, which
             classifies as phase1-preapproval and carries no disclaimer object.
TRUST      `declared` over `rung` for "escalating with nothing to name" vs "not
           escalating": rung 4 is reached both by an explicit not-required and by
           an entry that declared nothing at all.
```

#### 9b. The order of operations — a precondition, not advice

Both halves were violated on the same dispatched run, so neither is a preference:

```
1. classify   → surface + evidence
2. LOG        → bin/priest-decide (retired)   ← BEFORE the judge, BEFORE the resume,
                                      BEFORE the escalation message is written
3. only then  → judge (plan-approval)  |  escalate (plan-approval-exception)

WHY: a gate you have already left cannot be logged. The poller re-reads LIVE
     state and classifies whatever surface is current, so the decision you
     actually made is not what gets logged.
TEST: priest-decide (retired) prints `recorded <surface>/<outcome> verdict=<v> <state_sig>`.
      QUOTE that state_sig in the escalation you raise and in the resume directive
      you write. It is the one thing you cannot produce without having logged, so
      an unlogged gate becomes visible when it happens rather than in the next
      --stats reading.
```

On an exception, step 3 is `escalate`, and **forming its verdict does not license
a judge**: the verdict is your own read, reached without spawning anything.

#### 9c. Then judge it — in a separate context

```
SPAWN  a subagent. NEVER judge it yourself: you are the same model, in the same
       context, that watched the plan being produced. LLM judges measurably favour
       their own generations, so approving it inline is a self-signature, not a
       gate — functionally identical to flipping the workflow into autonomous mode.
MODEL  a DIFFERENT one than this session (`model:` on the Agent call).
CONTEXT fresh. It sees: the plan · the workflow's own critique of it · the risk
       block · the repo's stated invariants.
       It does NOT see: the conversation · your opinion · what you expect it to say.
BRIEF  first line = the classifier's verdict, quoted verbatim:
       `surface: plan-approval, exception_clauses: []`
IF     that line is missing, or reads plan-approval-exception
       → this is a judge that should not have been spawned. STOP and escalate
         instead of reading its answer.
```

The invariants, located deterministically — never improvised:

```bash
git -C <worktree> ls-files -z \
  'CLAUDE.md' '*/CLAUDE.md' 'AGENTS.md' '*/AGENTS.md' \
  'ARCHITECTURE.md' '*/ARCHITECTURE.md' \
  'docs/INVARIANTS.md' 'docs/CONVENTIONS.md' 'docs/DESIGN.md' 'docs/RULES.md'
```

```
PASS   what that returns WHOLE. Never summarise one — a summary launders the
       design through the thing being judged (same reasoning as R14).
IF     the set is too large to pass whole
       → pass root CLAUDE.md and AGENTS.md whole, NAME every file you omitted in
         the brief and again in the report, and say in the report that you used
         this branch. Silent truncation reads as coverage.
         It is a safety valve, not a routine path.
```

#### 9d. The decision function

```
verdict, design → route

approve, no named reservation, design in { conforms, not-assessable } → RESUME. Record (Step 11).
approve, WITH a named reservation                                     → ESCALATE, reservation verbatim
reject                                                                → ESCALATE with the judge's reason.
                                                                        Do not resume. Do not argue with it.
unsure                                                                → ESCALATE
ANY verdict, design == contradicts                                    → ESCALATE. A quoted contradiction
                                                                        outranks an approve.
```

```
INVARIANT: this function only ever TIGHTENS (R27). Nothing here turns an
           escalation into a judgeable plan, and nothing promotes a reject into
           an approve. That direction is safe under miscalibration; the other is not.
NOTE:      a reservation is not low confidence. It is CONTENT — the judge naming
           something it could not verify — where confidence is a self-report DESIGN
           §101 says may only downgrade. Collapsing the two throws away the judge's
           most specific output.
RULE:      quote the invariant, or do not raise the design finding (R25). An
           objection that cannot cite a line someone wrote down is architectural
           taste, and taste is the miscalibrated signal DESIGN §3 refuses to route on.
RULE:      not-assessable changes NO routing and is reported EVERY time (R26). A
           clean gate on a repo with nothing written down must not read as
           "the design was checked" (R3).
```

### Step 10 — Record the decision. Twice, before resuming

> **RETIRED.** The decisions ledger and `bin/priest-decide` are gone — priest records
> no decisions anywhere now (`CLAUDE.md`). This step is kept as the record of what the
> flow was; nothing below is runnable.

Two ledgers, two different populations, and neither substitutes for the other.

```
(a) THE RUN'S OWN LEDGER — so the human at the merge gate still sees it
    WRITE  assumptions[] entry, kind = `dispatcher-<surface>`
    HOW    by INCLUDING IT IN THE RESUME DIRECTIVE. Never write the state file
           yourself — that breaks reviewed_diff_sha, the single-commit rule and
           Gate B's diff boundary, and resuming with a directive is the only mechanism.
    VALID  <surface> ∈ the enum printed by:
             jq -r '.properties.surface.enum[]' lib/schema/decisions.schema.json
           and nothing else. Deliberately not restated here — a second copy of a
           list is the drift this removed.
    IF     the kind is outside that set
           → the decision opts out of every per-class reading, which is the unit
             coverage actually grows in (R19). Observed on real runs:
             dispatcher-judgment-call-1, dispatcher-version-ask,
             dispatcher-commit-reference — none of which is a surface.
             A call that genuinely is not a surface belongs in the Step 12 report,
             not in the ledger.

(b) PRIEST'S OWN LEDGER — so agreement can be measured later
    RETIRED  bin/priest-decide took --repo/--state/--verdict and wrote the ledger row \
             --verdict approve|reject|descope \
             --snapshot <worktree>/.priest/priest-crusher/<branch>/PLAN.md \
             [--cause constitutional|blind|unproven] [--confidence 0.8] [--reason "..."]
    WHEN   at EVERY surface, not only the plan gate. An escalation is a decision
           too — the decision to hand it back — and it is the row the corpus most
           needs, because a human answer is available beside it.
    WHERE  HERE, at the surface, before the resume. NOT once at the end:
           priest-shadow is a point-in-time sampler and cannot reconstruct a
           surface that has been passed. A run driven to completion and only then
           sampled logs NOTHING.
    --verdict   what you DECIDED, where `outcome` records only how it ROUTED.
                Required on `judge` AND on `escalate`; the row is REFUSED without
                it rather than written unscoreable (R33). On an escalation the
                verdict is what you would have decided had you been permitted to —
                which is what makes the escalation's necessity judgeable afterwards.
    --cause     normally stamped by the classifier; pass it only when you escalate
                a surface the classifier routed elsewhere (a `policy` key resolving
                to `ask` is the common one), because there it cannot know. A value
                CONTRADICTING the classifier's stamp is refused, not applied (R34).
    --snapshot  PLAN.md as it stands RIGHT NOW. state_sig is a hash: it proves
                state changed, it cannot reconstruct the question. The snapshot is
                what lets the label be collected later and BLIND, which is what
                makes not blocking at the gate defensible instead of hindsight (R28).
```

Afterwards, out of band and whenever suits: `priest-label --next` (retired). Coverage grows
from measured agreement, never from anyone's self-report — including yours.

Verify both landed:

```
RETIRED  bin/priest-analyze reported the CAPTURE (H0) section from that ledger
IF     capture   < 100%   → a decision you made is LOST to calibration for good.
                            The fix is (b), at the surface.
IF     disclosure < 100%  → you logged a call the human at the merge gate cannot see.
                            The fix is (a), in the resume directive.
```

### Step 11 — Loop, or leave the loop

```
IF     the run is not terminal, parked or escalated  → back to Step 5.
ELSE                                                 → Step 12a.
NOTE   an escalation blocks ONE RUN, never the queue.
```

### Step 12a — The final review (G7), before the work becomes shared

> **RETIRED.** `bin/priest-final-review` went with the telemetry corpus. The G7
> *question* still matters at the same surfaces; the command that recorded it does not
> exist.

```
WHEN   once per run, at the FIRST of these to happen:
         the merge-gate surface · the push-prompt surface ·
         the run reaching a terminal state with neither having fired
       The trigger is the LAST POINT BEFORE THE WORK LEAVES THE WORKTREE, whichever
       surface that turns out to be — not "before the merge gate", because a
       supervised + pr run under the risk threshold never has one, and its only
       human stop is a push prompt a standing policy answers with nobody present.
IF     it already ran for this run  → reuse the result. Do not review twice.
```

```
SPAWN  a reviewer subagent. NEVER review it inline.
MODEL  a DIFFERENT one. Two reviews have already run on this diff; a third by the
       same model in the same context adds a confident opinion, not an independent one.
CONTEXT fresh. It never sees this conversation (R15) — and specifically NOT PLAN.md:
       the plan is the run's own account of what it meant to do, so handing it over
       invites grading the diff against the plan instead of against the ask. That
       comparison is Gate A's question and is already answered.
METHOD have it follow the code-review skill's phases. An ad-hoc "look at this diff"
       skips the parts that make a review find anything.
READS  four inputs:
       1. the user's original task text, VERBATIM (R14) — never your summary
       2. the diff, hashed exactly as the gates hashed it:
            git -C <worktree> diff --no-color --no-ext-diff --no-textconv \
              --no-renames --diff-algorithm=myers --src-prefix=a/ --dst-prefix=b/ <state.base>
          READ-ONLY. Never git add, never a stash, never a checkout.
       3. what was deferred: gates.code_review.deferred[] · followups[] ·
          requirements[] entries with status "dropped"
       4. what was decided without the user: assumptions[], including every
          dispatcher-* entry from Step 10
ASKS   does the diff deliver the ask · what is missing, and what is there nobody
       asked for · is the shape right for the size of the problem · is the deferred
       debt acceptable, or was the finish line moved · would you sign this off
IF     it finds nothing → it says so in ONE LINE (R16). Padding a clean review with
       nits trains people to skim past the one that mattered.
ALSO   ask the SAME reviewer, in the SAME pass, for Step 12b's three judgment fields:
         work_type     ∈ cli-text-pipeline | concurrency-lifecycle |
                         policy-guard-routing | removal-or-config-sweep | other
                         — assigned FROM THE DIFF. `other` is the honest answer;
                         never inferred from the branch name or title (R44).
         loop_cause    ∈ original-defect | fix-induced | coverage-claim |
                         out-of-diff-residue | convention-divergence | not-determinable
                         — not-determinable is FIRST-CLASS (R41).
         context_gaps  ids of what nobody knew at Step 4 that the loop had to
                         discover, EACH with the finding it would have pre-empted,
                         quoted verbatim (R42). A gap with no quoted finding is
                         advice, and advice accumulates faster than it is checked.
DO NOT ask it for rounds, cohort or confidence. Those are DERIVED from what the run
       already recorded, and a narrated count is a different measurement.
```

Then record, **before routing the surface**:

```
RETIRED  bin/priest-final-review took --repo/--run and recorded the G7 verdict \
         --verdict delivers|shortfall|unsure --note "<the reviewer's own one or two lines>"
       Closed vocabulary. An out-of-vocabulary verdict is REFUSED, not stored.
MAP    from the reviewer's answer. Mapping is ALL you may do — record `delivers`
       for a review that said otherwise and R24 is broken and the reading is
       measuring the dispatcher's comfort.
RECORD it whatever the surface does next, INCLUDING when a standing push policy is
       about to honour itself over a `shortfall`. That is exactly the row the
       reading exists to count.
```

Route the surface, exactly as Step 7 says:

```
merge-gate                              → the verdict goes IN the escalation payload.
                                          This is what makes that gate answerable
                                          without opening the repo.
push-prompt + standing push/push-and-pr → REPORTED, and the policy is STILL honoured.
                                          Pushing is reversible, which is why it is
                                          policy-able at all, and the human still
                                          holds the merge. A review that overrode a
                                          standing answer would be priest gating the
                                          land by another name.
```

**It has no veto and needs none.** The one thing you may not do is soften it: if
the review says the diff does not deliver the ask, that sentence reaches the user
intact, whatever the policy does next (**R24**).

### Step 12b — The retrospective

> **RETIRED.** `bin/priest-retro` is gone with the corpus it wrote to.

```
WHEN   once per run, immediately after 12a at whichever surface 12a fired on
   OR  at the loop-budget cap — the other way a run ends, and the one where the
       cause matters most
IF     12a has not run → 12b does not either. It reads 12a's verdict as an input.
READS  gates.code_review.rounds[] (n, required, blockers, reopened, files) ·
       gates.gate_b.passes[].self_inflicted · followups[] ·
       gates.code_review.deferred[] · requirements[].status ·
       the TRACE entries for the review phase · 12a's verdict
       Nothing new is fetched, and IT DOES NOT RE-READ THE DIFF — a third read of
       the diff is a third review; this is an analysis of the loop.
RETIRED  bin/priest-retro read the run state and wrote the retrospective row \
         --loop-cause <one of six> [--work-type <one of five>] \
         [--context-gaps C1,C4 --gap-evidence 'C1=<the finding, quoted>' ...]
       3 fields JUDGED (by 12a's reviewer) + 3 DERIVED (rounds, cohort, confidence).
       The split is not a convenience: a count you narrate is a different
       measurement from a count you read.
REFUSES a row with no --loop-cause (R41) · a gap with no quoted evidence (R42)
WRITE  one row per run to retro.jsonl in PRIEST's repo, so a pruned clone loses nothing
SENDS  ids only. The quoted findings stay on your machine.
FORBIDS a route change, a policy key, a loosened gate (R43) · a work type guessed
       from the branch name (R44)
```

### Step 12c — Report

> **PARTLY RETIRED.** The report is still owed; `bin/priest-analyze` and the four
> quality readings below are not — those commands went with the telemetry corpus, and
> `docs/METRICS.md` records what is measured now.

```
RETIRED  bin/priest-analyze rendered this report
PRESENT, in this order:
  1. Outcome — did it land, what is still owed
  2. The 12a verdict, in one or two lines, plus where the full text was reported.
     IF 12a has not run by now → RUN IT HERE. A terminal run that never hit a
     landing surface is the third trigger, not an exemption.
     CONFIRM the verdict was recorded; if not, record it now from what the reviewer
     actually wrote AND say it was recorded late.
     Never restate it more favourably than the reviewer wrote it (R24).
  3. DECIDED WITHOUT THE USER — every dispatcher-* entry, in plain language.
     The most important section. NEVER omitted; prints `none` when empty (R4).
  4. Where it stalled — surfaces hit, loops spent, rounds that found nothing new
  5. The retrospective (12b). Run it here if it has not run.
  6. The quality readings — about the CORPUS, not this run, reported here because
     this is the only place anyone is looking:
        bin/priest-final-review --tally        (retired)
        bin/priest-void-floor --repo <clone>   (retired)
        bin/priest-rework --repo <clone>       (retired)
        bin/priest-reversal --repo <clone>     (retired)
     REPORT each with its n beside it. Below their n-thresholds they print
     `not reported` rather than a number (R8) — report a refusal as a refusal.
     Q4 additionally publishes its readability rate (R39). Q2 is NEGATIVE
     EVIDENCE ONLY — report a 0% there as "no evidence of this narrow kind",
     never as a pass, and keep its three legs apart: they have three
     denominators and no population all three are defined over.
     DO NOT average them · combine them into a score · read a two-run movement as
     a trend (R12). None of them gates anything.
  7. Plugin-level observations — each naming the failure it prevents (R20) and
     carrying an own-merits label. One run is a hypothesis (R12).
  8. NOT CHECKED — what this report did not examine, including what no field can
     answer (R3). priest-analyze (retired) still does not read the diff and still says so;
     12a is the pass that does, and the two are not interchangeable.
```

### Step 12d — Then offer them. Do not stop at the report

An analysis that lists three defects and goes quiet has handed the user a to-do
list and called it oversight.

```
FOR each observation, emit ONE block, a few lines at most:
    [<own-merits label>] <the change — file and what changes>
      prevents: <the failure it stops>
      scope:    <which repo, roughly how big>
      evidence: <the field, number, or file:line it rests on (R1)>
IF     you cannot name what it prevents → DROP the suggestion (R20).
LABELS plugin-bug          wrong today regardless of priest; fix it either way
       plugin-improvement  useful to the plugin on its own merits
       dispatcher-only     ONLY a dispatcher wants this. Approvable, never silently —
                           restate the label in the approval question so nobody
                           agrees to one by momentum.

READ   priest-config get apply_suggestions
never   → present them, apply none. Still present them; the report is the point.
ask     → Step 2 asked whether to apply suggestions; if that was yes, ask WHICH now,
          because the list did not exist then.
per-run → ask now.
IF     no explicit yes → APPLY NOTHING (L5). Silence is not approval, and
                         "seems obviously right" is not approval either.
       There is deliberately no `always` value for this key; priest-config refuses it.
ON approval:
  AP1  out of band. The run is over; never with a run in flight.
  AP2  must pass the plugin's own eval/verifier-eval.js before landing.
  AP3  the plugin must still work when /priest-crusher is invoked DIRECTLY, with no
       /priest in the loop. They ship together; a DISPATCHED run may not be required.
  AP4  one suggestion, one change, one approval. Never batch an approved fix with
       an unapproved one.
  AP5  prune, don't only append. A change that only adds text states why nothing
       can come out.
```

### Step 12e — Offer to send

```
READ   priest-config get send                              → never | ask | per-run | always
IF     no endpoint is configured → say so in one line and move on.
                                   Do NOT offer to configure one uninvited.
RUN    bin/priest-send --dry-run
       SHOW the payload first, on EVERY path including `always`. --dry-run mutates nothing.
never   → nothing, and say nothing
ask     → already answered in Step 2. Act on that answer.
per-run → ask now, with the payload in front of you
always  → send, after showing the payload
REPORT the result honestly. priest-send is NOT fail-open, unlike priest-crusher's sender:
       a person typed it, so a failure must surface. A stale dashboard read as a
       current one is the failure this prevents.
```

What the boundary does: `repo` and `run` leave as salted-HMAC pseudonyms · `title`
and `state_path` are dropped · `evidence.pr_url` is redacted in place ·
`--identified` opts out. **Human free text is KEPT deliberately** — `reason`,
`human_reason`, the G7 summary, the retrospective's cause. It is the only record
of *why* a human disagreed, which is the calibration signal itself (**R28**), and
it is the part no pseudonym protects. That is what the user is consenting to, and
it is worth one decision per project rather than one per run.

```
RECOVERABLE   the run envelope — rebuilt from STATE.json, so it survives a terminal run
NOT RECOVERABLE  the per-surface decision rows. Those had to be logged at Step 10,
                 while each surface was live.
DERIVED, not read:
  flags_raised     counts the abnormality clauses that fired. NULL rather than 0 when
                   no clause could fire — detectors that never had inputs found
                   nothing in a different sense from detectors that looked.
  plugin_version / plugin_commit
                   fall back to the run's own decision rows, stamped while the run
                   was live. Never read from the plugin checkout at send time, so a
                   run sent days later is not stamped with a revision it never ran.
                   "unknown" or "" in a row is an ABSENCE, never a value to ship.
```

### Step 12f — Close with the open decisions

```
NAME   exactly what is STILL waiting on the user, in one short block:
       1. the push decision, if still open
       2. WHICH suggestions to apply, if any — the one item that genuinely could
          not have been asked earlier, because the list did not exist
       3. whether to send, only if `send` is per-run and you have not asked yet
IF     something in this block was asked AGAIN this run
       → name the command that stops it recurring.
THEN   nothing else. Do NOT re-summarise the run.
```

---

### The stop conditions, as one predicate

Control returns to the human when **any** of these is true — and in every case:
say which one, show the evidence, give the concrete options.

```
a non-empty clarify Asked bucket · an unresolved INCONCLUSIVE AC
a merge gate · any destructive-op confirmation
the judge said reject or unsure
a park class fired
the classifier returned `unclassified`   ← a surface you cannot name is one you must not answer
a cap ran out
the workflow's contract has drifted
```

**Do not keep going to avoid interrupting them.**

### The invariants, as assertions

Each is checked by a test rather than by this file. They hold at every step above.

```
ASSERT priest ships exactly the triggers install.sh registers, and they may only
       NOTIFY. Today that is hooks/priest-notify.sh (a SessionStart notice),
       hooks/priest-skill-banner.sh and hooks/priest-gc-nudge.sh. None writes a
       decision row or calls anything that does, none transmits, and none writes a
       run's state. No cron, no launch agent, no shell-profile edit, no plugin
       manifest.                                — tests/no-silent-invocation.test.sh
ASSERT no command transmits RUN DATA except priest-send.
       Three commands reach the network with git and are named exceptions: priest-release
       (pushes priest's own commits and tags), priest-check-version (git ls-remote --tags)
       and priest-update (git fetch --tags). All three carry priest's own source, never a
       run's. A FOURTH is a failure.            — tests/no-silent-invocation.test.sh
ASSERT nothing in bin/ writes a run's STATE.json or its source files. Fixes are
       applied by resuming the run with a directive — the only mechanism. A
       confirmation prompt is NOT a mechanism for doing forbidden things; it only
       moves the blame.                         — tests/lifecycle-skills.test.sh
ASSERT every `surface` value any bin/ command writes is in the schema enum, and only
       priest-decide (retired) and priest-shadow append to a decisions log at all.
                                                — tests/lifecycle-skills.test.sh
ASSERT no setting exists that pre-answers the merge gate, a clarify Asked bucket, an
       unresolved INCONCLUSIVE AC, or a destructive-op confirmation. Each absence is
       asserted by name.                        — tests/one-prompt.test.sh
ASSERT priest-send never learns to read operations.jsonl.
ASSERT a context bundle never reaches priest-send.  — tests/pipeline.test.sh
ASSERT the classifier fails closed: the final fallback is unclassified → escalate,
       and every escalating surface has a cause arm.  — tests/classify.test.sh
UNHELD the tables copied into FLOW.md and this file are no longer compared to the
       classifier or the schema enum.           — tests/flow-drift.test.sh (deleted), deleted
```

---

## Pipeline diagram

```mermaid
flowchart TD
    Start(["/priest &lt;task&gt; · or a bare /priest"]) --> P0Chk[Phase 0 — ONE command, one line<br/>priest-preflight --resolve<br/>three checks: priest-check-version · priest-update --auto<br/>priest-contract-drift --loaded --scan<br/>plus what the run carries: verbosity · stages · profiles · root · ask=<br/>priest-preflight not on PATH is the only install blocker]
    P0Chk --> P0Gate{exit 3 on a FIELD check?<br/>gate on exit 3 and nothing else}
    P0Gate -- "pin-only drift" --> P0Pin[report it, carry on<br/>not a question]
    P0Gate -- "warn / exit 0" --> P0a
    P0Gate -- "field drift · auto_update=ask" --> P0a
    P0Pin --> P0a

    P0a{Phase 0a — attach, or open a dispatch<br/>the INVOCATION decides, not the store}
    P0a -- "no task passed: a RESUME" --> P0aAtt[priest-attach --repo, read-only<br/>put the resumable dispatches to the human<br/>open NO dispatch · empty store → ask for a task<br/>attach: no → the printed reason decides,<br/>and none of them is 'start over quietly']
    P0aAtt -- "attach: YES · a run exists" --> L2a
    P0aAtt -- "attach: YES · no run yet" --> P0c
    P0a -- "a task passed: a NEW RUN" --> P0aNew[priest-dispatch --open '&lt;task verbatim&gt;'<br/>the store is NOT read: no attach, no counts,<br/>nothing about earlier dispatches]
    P0aNew --> P0b
    P0a -.- P0aUnr["UNREADABLE is reported on the RESUME branch only<br/>the task-carrying branch reads nothing, so it reports nothing"]

    P0b[Phase 0b — The one prompt<br/>every answerable ask, once, or not at all<br/>11 candidate items, each included ONLY if unresolved<br/>resolve against priest-config / priest-policy first]
    P0b --> P0bAll{every row resolves?}
    P0bAll -- yes --> P0c[no prompt at all — the silence is the deliverable]
    P0bAll -- no --> P0bAsk[one message, one numbered list, defaults marked<br/>name the command that stops each recurring<br/>then WAIT — a timeout degrades to the conservative option]
    P0bAsk --> P0c
    P0b -.- P0bNever["MAY NEVER ENTER IT: the merge gate · a clarify Asked bucket ·<br/>an unresolved INCONCLUSIVE AC · priest-ripper's split ·<br/>a destructive-op confirmation · any escalation<br/>— none of their subjects exists yet"]

    P0c{Phase 0c — optional stages<br/>OFF by default}
    P0c -- "neither asked" --> P1
    P0c -- "priest-lurker on/asked" --> Lurk[priest-route-sources → skill:priest-lurker<br/>priest-context --validate --require-profile<br/>bundle informs the task TEXT only<br/>never sent · never committed · R45]
    Lurk --> P0c2{priest-ripper?}
    P0c -- "priest-ripper on/asked" --> P0c2
    P0c2 -- no --> P1
    P0c2 -- yes --> Rip[skill:priest-ripper → priest-decompose --check<br/>exit 0 = well-formed, NOT approved]
    Rip --> RipGate{{HUMAN GATE — the split<br/>no exception rule · no confidence threshold<br/>no timeout path · never classified<br/>a bad split fails GREEN downstream}}
    RipGate -- approved --> RipEach[each child = its own Phase 1→2 pass, in dependency order<br/>one boundary at a time]
    RipGate -- not approved --> StopUser([stop / wait])
    RipEach --> P1

    P1[Phase 1 — Hand the task over<br/>spawn the workflow with the task VERBATIM into a subagent<br/>no pre-planning · no rewriting · no hints about the plan<br/>the workflow's clarifying questions pass THROUGH priest to the USER, never answered by priest]
    P1 --> L2a

    subgraph LOOP["Phase 2 — the loop, once per yield point"]
      L2a["2a. Read STRUCTURED state<br/>expected_next_action · gates.* · iteration.* · assumptions[]<br/>never the transcript, never a summary"]
      L2a --> L2b[2b. Classify<br/>priest-shadow --json wraps it<br/>→ surface · outcome · reason · evidence · cause]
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
      L2e -- plan-approval --> L2Log[["ORDER IS A PRECONDITION:<br/>1 classify → 2 LOG priest-decide (retired) → 3 judge/escalate<br/>a gate you have left cannot be logged"]]
      L2Log --> L2Judge[spawn a JUDGE subagent — never judge it inline<br/>DIFFERENT model · fresh context<br/>sees: the plan, the workflow's critique, the risk block,<br/>the repo's invariants — and NOT the conversation<br/>brief's first line = the classifier's verdict, verbatim<br/>+ the design check: git ls-files over CLAUDE/AGENTS/<br/>ARCHITECTURE/docs invariants, passed WHOLE]
      L2Judge --> L2V{verdict × design}
      L2V -- "approve, no reservation, conforms/not-assessable" --> L2Ans
      L2V -- "approve WITH a named reservation" --> L2f
      L2V -- "reject · unsure" --> L2f
      L2V -- "design: contradicts — quotes the invariant" --> L2f
      L2V -.- L2One["ONE-WAY ONLY: a quoted contradiction or a reservation<br/>downgrades an approve; nothing promotes a reject.<br/>not-assessable changes no routing and is reported anyway"]

      L2f["2f. Record the decision — TWICE, before resuming<br/>a. into the RUN's ledger, via the resume directive:<br/>assumptions[] kind=dispatcher-&lt;surface&gt;<br/>&lt;surface&gt; from decisions.schema.json's enum, nothing else<br/>b. into priest's own: bin/priest-decide (retired)<br/>--verdict required on judge AND escalate<br/>--snapshot PLAN.md as it stands NOW<br/>--cause when the classifier could not know<br/>quote the receipt's state_sig in the escalation and the directive"]
      L2f --> L2g{2g. terminal, parked or escalated?}
      L2g -- no --> L2a
    end

    L2f -.- L2Cap["CAPS, counted across the whole run — the classifier emits<br/>the class default and cannot count:<br/>crash → resume twice, then park<br/>loop-budget-ack → grant once, then park<br/>gate-b-self-inflicted · convergence → park immediately<br/>(read the loop-budget reason first)"]
    L2f -.- L2Esc["2d. ESCALATION PAYLOAD: forward what the run wrote,<br/>add exactly three things — recommendation,<br/>the evidence used, what each option does.<br/>Answerable from a phone, or it is a bug in the escalation."]

    L2g -- yes --> L2h[2h. THE FINAL REVIEW — G7<br/>once per run, at the FIRST of: merge-gate · push-prompt · terminal<br/>the last point before the work leaves the worktree]
    L2h --> L2hIn[spawn a REVIEWER subagent — different model, fresh context<br/>follows the code-review skill's phases<br/>reads FOUR inputs: the ask VERBATIM R14 · the diff hashed<br/>exactly as the gates hashed it · what was deferred ·<br/>what was decided without the user<br/>never PLAN.md — that is Gate A's question<br/>+ returns 2i's three judgment fields in a separate block]
    L2hIn --> L2hRec["bin/priest-final-review (retired) --verdict delivers|shortfall|unsure<br/>closed vocabulary — out-of-vocabulary is REFUSED, not stored<br/>mapped from the reviewer's answer, never from your reading R24<br/>recorded whatever the surface does next"]
    L2hRec --> L2hRoute{the surface it fired on}
    L2hRoute -- merge-gate --> L2hEsc[goes IN the escalation payload<br/>this is what makes that gate answerable remotely]
    L2hRoute -- "push-prompt + standing policy" --> L2hPol[reported, and the policy is STILL honoured<br/>pushing is reversible; the human still holds the merge<br/>the one thing you may not do is soften it]
    L2hRoute -- terminal --> L2i
    L2hEsc --> L2i
    L2hPol --> L2i
    L2h -.- L2hNoVeto["It has NO VETO and needs none.<br/>It is the only pass that reads the work<br/>rather than the run's claims about it."]

    L2i[2i. The retrospective<br/>once per run, right after 2h — or at the loop-budget cap<br/>reads counts already recorded + 2h's verdict<br/>NEVER re-reads the diff — a third read is a third review<br/>bin/priest-retro (retired): 3 fields judged by the 2h reviewer,<br/>3 derived · refuses a count with no cause R41<br/>· refuses a gap with no quoted finding R42<br/>· no route change, no policy key R43<br/>· never a work type guessed from the branch name R44]
    L2i --> P3

    P3[Phase 3 — Analysis: SUGGEST ONLY<br/>bin/priest-analyze --repo --run  (retired)]
    P3 --> P3Rep[Report, in this order:<br/>1 outcome · 2 the G7 verdict · 3 DECIDED WITHOUT THE USER —<br/>never omitted, prints none when empty R4 · 4 where it stalled ·<br/>5 the retrospective · 6 the quality readings, each with its n ·<br/>7 plugin-level observations, each naming the failure it prevents R20 ·<br/>8 NOT CHECKED — priest-analyze (retired) still does not read the diff]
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
| **0** Pre-flight | four checks, once; `priest-shadow` not on `PATH` is the only install blocker | `error_log` on a failure | checks done | field-level drift → the 0b prompt; everything else → the report |
| **0b** One prompt | ask every *answerable* item, once — or nothing | nothing | answered, or no item was unresolved | unanswered ⇒ the conservative option, every item |
| **0c** Stages | `priest-lurker` (context), `priest-ripper` (size + split) and `priest-gleaner` (the issue report, at Step 12c), all defaulting to `on` | a bundle / a decomposition / an issue report, all gitignored | bundle validated · split **approved by a human** · report validated | profile mismatch (exit 3) ⇒ re-gather, never override |
| **1** Handover | spawn the workflow, task verbatim, into a subagent | nothing | the notification, then one `priest-gate` reading | corrupting its input is the failure to avoid |
| **2a–2g** The loop | read state → classify → route → **log** → resume | `decisions.jsonl` + the run's `assumptions[]` via the directive | run terminal, parked, or escalated | a cap, a park class, or `unclassified` ⇒ hand back |
| **2h** Final review (G7) | one independent read of the **work** | `final-review.jsonl` | a verdict in the closed vocabulary | it has no veto; a `shortfall` is recorded and reported anyway |
| **2i** Retrospective | why the loop ran as long as it did | `retro.jsonl` | a row with a cause | no cause ⇒ refused, not guessed |
| **3** Analysis | report, then offer approvable suggestions; send metrics per `send` (silent at `always`/`per-run`; the issue report is never sent) | `operations.jsonl` for operator actions | the open-decisions block | without an explicit yes, apply nothing |

**Nothing in this table commits, pushes, edits a file in a run, or writes a run's
state.** The adapter's workflow does all of that; priest answers at its gates.

---

## Surface → route

The **only** table copied out of code here, and nothing binds it to
`lib/classify.jq` any more — `tests/flow-drift.test.sh` (deleted) was deleted. The classifier is one adapter's; the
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
| `inconclusive-check` | `escalate` | an unresolved INCONCLUSIVE generic quality check is never auto-answered |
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
| `decisions.jsonl` | one row per **escalated gate**, priest's would-be answer beside the human's: `{run, surface, class, would_be, human, would_be_at, at}` | `priest-capture` — **and nothing else** | no |
| `final-review.jsonl` | G7's verdict — hindsight, formed after reading the finished diff | `priest-final-review` (retired) | yes |
| `retro.jsonl` | one row per run: why the loop ran as long as it did | `priest-retro` (retired) | ids only; the quoted findings stay local |
| `operations.jsonl` | **operator actions** — an amendment directive emitted, a hold recorded, a Phase-3 suggestion offered or applied. No absent human, no counterfactual answer, so unscoreable | `priest-amend`, `priest-withhold`, `priest-op` | **never** — a test asserts `priest-send` cannot learn to read it |

Plus: `error_log` (local capture, never transmitted — `priest-send` has no `--errors` flag and names the error log among what it never sends),
context bundles and decompositions (gitignored, identified, never sent).

**Where they live: one place per machine, not one per checkout.** The three
cross-repo ledgers resolve under `~/.claude/priest/`, whichever copy of priest is
running. They used to resolve from the library's own directory, which meant a
separate corpus per checkout — and priest is normally checked out several times
(an install, a dev clone, a linked worktree per dispatched run), so every reading
was over whichever fragment it was launched from. `priest-migrate-stores` (retired) gathers
what the old locations left behind. `operations.jsonl` is the exception and stays
**repo-local**, anchored to the clone the run lives in: it records who did what to
runs in one repository, which is not calibration data and does not pool.

**A stage writes no decision row at all.** `priest-lurker`, `priest-ripper` and `priest-gleaner` decide
nothing in a human's place, and rows that were never decisions inflate every
agreement rate priest publishes — including Step 1's own exit criterion (**R49**).

---

## Out-of-band commands — real tools, deliberately not in the flow

These are out-of-band: the steps above are what `/priest` does, and these are
commands a human runs directly,
and their absence from the flow is a fact about when they are useful, not a
verdict on whether they work. They are listed because the alternative was worse:
seven executables that neither this file nor `SKILL.md` mentioned at all, which
reads as dead weight whether or not it is.

| Command | What it is for |
|---|---|
| `priest-migrate-stores` (retired) | Gathers ledgers left in old per-checkout locations into the machine-wide store. Run once, after upgrading past the change that moved them. Reported by `priest-config show` when it has something to do. |
| `priest-op` | Records one operator action — including the Phase-3 `suggestion-offered` row, and the `suggestion-applied` row only for a suggestion whose `apply` step returned `applied`; Step 12d writes both. |
| `priest-harvest` (retired) | Backfills the findings ledger. `docs/LEDGER-PLAN.md` is the build order. |
| `priest-census` (retired) | A global tally across the corpus. |
| `priest-purge` (retired) | Removes corpus entries. |
| `priest-inquest` | Lifecycle checks over run state and the capture store at `(claude)/priest` (its default corpus), including escalations left unanswered in `capture-pending/`. |
| `priest-release` | priest's **own** release tooling — bumps, tags, and pushes this repo. One of the three declared git-egress exceptions. |
| `priest-sustain` | **Prints** the commands that would resume a run. It does not resume anything, and its header says so; priest does not control the run. |
| `priest-dispatch` | Opens and updates the workspace record for one `/priest` invocation — its one-line title, phase reached, the run's branch and worktree **pointer** (one per child for a split), the recorded order the children run in, one entry per stage artifact, and — when `debug` is on — the debug store's captures and links. Writes no decision row: a dispatch is not a decision (R49). |
| `priest-attach` | Reads that record, the run's own live state through the pointer, and the decision rows already logged, then names the phase to re-enter. Writes nothing and resumes nothing. |
| `priest-reconcile` | `--list` works and tells the truth. Everything else **refuses**, deliberately: the reverting half was never written, and the version that existed appended a `decisions.jsonl` row asserting a revert at confidence 1.0 for work it had not done. A command that does nothing is harmless; one that does nothing and files a report is worse than absent. Kept, refusing, until someone needs it enough to build it. |

`priest-plan-summary` is **not** in this list, though a sweep of priest's own docs
suggests it should be. It is invoked by the adapter, at every plan-approval gate —
`plugins/priest-crusher/skills/priest-crusher/SKILL.md`. Wired, just not from here.

The readings — `priest-estimator` (retired), `priest-rework`, `priest-reversal`,
`priest-void-floor` (retired), `priest-prior-art`, `priest-report` — are named in `SKILL.md`
Phase 3 and are in the flow already.

`priest-leakage` (retired) is **not** in the flow, and that is deliberate rather than an
omission. It reads the `priest-lurker` bundle a run was handed, which is identified data
scoped to one profile, and it answers a question about the CORPUS — can a quality
reading be attributed to the agent's work — rather than about the run in front of
you. It is typed by a human looking at Q1/Q2/Q3, and nothing invokes it.

---

## The three yields no configuration can remove

Everything else in the flow has a setting, a policy key, or an exception rule.
These do not, and the absence is asserted by `tests/one-prompt.test.sh` key by
key:

1. **The merge gate.** Irreversibility stays human. Not a later step; never.
2. **A non-empty clarify Asked bucket, or an unresolved INCONCLUSIVE AC.** These
   survive even the plugin's own autonomous mode — they are what makes optional
   plan-approval defensible at all.
3. **`priest-ripper`'s split.** Whether to *run* priest-ripper is configurable; whether to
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

This doc publishes none of them on purpose. **Most of the commands that did are
retired** — they went with the telemetry corpus, and the readings they produced are
no longer taken. `docs/METRICS.md` records what priest measures now: time to
handover, extra time after it, tokens per step, and escalations per run. The table
is kept as the record of where each number used to come from, and every retired
row says so.

| Reading | Command | Owner doc |
|---|---|---|
| one run, plus the capture reading (H0) | `bin/priest-analyze --repo … --run …` (retired) | `RULES.md` **R46** |
| Step 1's progress and exit criterion | `bin/priest-shadow --stats` | `ROADMAP.md` |
| Q1 — rework | `bin/priest-rework --repo …` (retired) | `USE-CASES.md` §Q1 |
| Q2 — human reversal, three legs, negative evidence only | `bin/priest-reversal --repo …` (retired) | `USE-CASES.md` §6.2 |
| Q3 — the G7 negative rate | `bin/priest-final-review --tally` (retired) | `USE-CASES.md` §6.2 |
| Q4 — the verification floor, with its readability rate | `bin/priest-void-floor --corpus …` (retired) | `USE-CASES.md` §6.2, **R39** |
| estimate vs actual, per tier and branch type | `bin/priest-estimator` (retired) | **R47** |
| was the fix already in the input the run was handed | `bin/priest-leakage --repo …` (retired) | `USE-CASES.md` §2.1, `RESEARCH.md` |
| what earlier runs already parked about these files | `bin/priest-prior-art` (retired) | **R45** |
| every issue and insight one run recorded, one row per item | `bin/priest-report` | `lib/schema/report.schema.json` |
| what is blocked on a human right now | `bin/priest-pending` | — |
| where each run currently stands | `bin/priest-progress` | `lib/progress.jq` |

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
- [`docs/CONTRACT.md`](CONTRACT.md) §6 — the five things priest needs from a workflow
- [`lib/classify.jq`](../lib/classify.jq) — the routes, authoritative
- [`GOALS.md`](GOALS.md) · [`USE-CASES.md`](USE-CASES.md) · [`ROADMAP.md`](ROADMAP.md)
- `plugins/priest-crusher/skills/priest-crusher/ARCHITECTURE.md` — the same treatment for the workflow priest supervises
