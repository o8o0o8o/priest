# Roadmap

Each step is gated on **evidence** from the previous one, not on the previous one merely existing. The dangerous capability (deciding in a human's place) arrives only after the data says the policy is right.

Ship as a script plus a rubric prompt in this repo. **Do not package it as a Claude Code plugin** until the policy stops changing — a plugin buys distribution, and there is nothing to distribute yet. (A locally-linked `/priest` skill is not distribution; `install.sh` links one, and the line still holds.)

> **Restructured 2026-08-06.** The original plan assumed `priest` was a headless poller that resumed runs found across worktrees. It is not: it is a **front door** you type — `/priest <task>` — that drives a plugin workflow in your session and stands at its gates. It is also **plugin-neutral**, with `auto-task` as adapter #1.
>
> What that changed:
> - `DESIGN.md` §1's external `claude -p` supervisor loop is **no longer the primary design**. In-session means no headless supervisor, no worktree polling, no resume loop.
> - Steps below are re-read as *what policy priest may apply at a gate*, not *what daemon exists*. The evidence gating still stands: shadow first, mechanical classes next, judgment last.
> - The self-preference problem got sharper, not softer. In-session, `priest` and the workflow share a model and a context, so the plan gate is judged by a **subagent on a different model** — see `skills/priest/SKILL.md` Phase 2e. Without that, `/priest` approving a plan is `autonomy: autonomous` with extra steps.
> - `priest-label`'s hex-sig labelling is largely obsolete: in-session, disagreement is what you say out loud when `priest` proposes something, not something you type afterwards.

---

## Step 1 — Shadow mode (read-only) — **BUILT**

**Built:** a poller over `.auto-task/<branch>/STATE.json` across a target clone (shells out to `auto-task-plugin/hooks/auto-task-resume-list.sh` — read-only, enumerates every worktree). For every run sitting at a `user-approval` / `user-push-prompt` / `auto-continue` state, it classifies the surface, computes what `priest` *would* answer, and appends to `decisions.jsonl`. Then does nothing.

```
lib/classify.jq       the classifier — pure, fails closed to escalate
bin/priest-shadow     poll, classify, log, act on nothing
bin/priest-label      record the human's answer as the label
tests/run-all.sh      58 tests + the contract drift check
```

Two things learned in the building that were not in the design:

- **The enumerator is cwd-relative.** It scans the clone it is *invoked from*, so a target is always explicit (`--repo`). Polling from `priest`'s own directory finds zero runs and reports it as "nothing pending" — the wrong kind of silence.
- **Run identity is `(repo, branch)`, not `branch`.** `priest` polls other repositories; a branch name is not unique across clones.

You keep answering the gates yourself. During shadow, **you are the escalation path** — no notification channel is needed, which is why this step is cheap.

**Exit criterion:** ≥20 logged decisions across ≥3 surface classes, with your actual answers recorded alongside (`bin/priest-shadow --stats` reports progress). Enough to compute a first agreement rate.

**Added to the exit criterion:** the sample must include the classes Step 2 is about to *act* on — specifically `gate-b-self-inflicted` and `convergence`. Both are listed in DESIGN §3 as needing no judgment, and neither has been shadowed. The very first real classification this poller produced was a `gate-b-self-inflicted` park on a run whose human had explicitly granted a bounded continuation — a disagreement, on n=1. A class Step 2 promotes to acting without shadow evidence is not a mechanical class, it is an unmeasured one.

**Risk:** none, and it is tested rather than asserted: `tests/shadow.test.sh` checksums a fixture clone before and after a poll and fails if a single byte moved.

---

## Parallel track — the final review (G7) — **BUILT**, and deliberately ungated

Not a step. It sits beside the ladder rather than on it, and it was built while
Step 1's exit criterion was still unmet (`bin/priest-shadow --stats`: 5 decisions
of 20). That needs justifying rather than assuming, because `CLAUDE.md` gates
"Step 2 onward" on that criterion.

**The gate protects one thing: `priest` deciding in a human's place before
agreement has been measured.** Every step below adds deciding power — that is what
makes them dangerous and what the evidence is for. The final review adds none:

| | |
|---|---|
| Decides anything | no — explicit no-veto, `SKILL.md` 2h |
| Promotes a surface class | no |
| Consumes the calibration corpus | no — it writes no `decisions.jsonl` row |
| Writes to the run | no — read-only diff, same flags the gates hash with |
| Produces | a report a human reads before the work becomes shared |

So it is the one capability that is *safer built early*: until it exists, `priest`
can report that every gate passed on a diff nobody independently read. The ladder
below is unchanged, and Step 2 is still blocked on Step 1's criterion.

**Where it fires** is not where GOALS first said — see GOALS §D, "Before the merge
gate was the wrong trigger". 20 of 24 real runs have no merge gate.

---

## Step 2 — Act on the mechanical classes only

**Build:** the resume loop (DESIGN §1) wired to act on the classes that need no judgment:

- crash resume (`crash`), ≤2
- fix-loop budget ack (`loop-budget-ack`), ≤1 then park
- second-`self_inflicted` park (`gate-b-self-inflicted`)
- convergence park (`convergence`)

All deterministic, all reversible, no LLM in the path. Plus `flock`, `timeout`, resume cap, cost cap.

**Flakiness retry is struck from this list.** It was listed as mechanical, but the signal is not there when it is needed: `state.quality` is *assembled at Phase 5* (`phase-5-handover.md:131`), so `quality.flaky` is still its initialised `false` while a mid-loop clause-4 surface is happening. Mid-loop, the clause exists only in the TRACE `auto-task:surfaced` summary — prose, which `priest` does not read. A mid-loop flakiness surface therefore lands in `unclassified` and escalates, which is correct. `lib/classify.jq` keeps a `flakiness` branch, but it only fires for a run already at handover.

Reviving it as an acting class needs a structured mid-loop signal that does not exist today, and Rule 0 forbids asking the plugin for one.

The classifier already emits all five. What Step 2 adds is the **caps**, which shadow mode deliberately does not apply: "≤2", "×1", "≤1 then park" are counted across invocations, so they need `decisions.jsonl` as state, not just as a log. `lib/classify.jq` emits the class default and says so.

Two corrections to carry in from Step 1:

- Read `gates.loop_budget.reason` before acting on a park class. A run a human explicitly granted a bounded continuation on is not a run to park on the next pass.
- Convergence must read **both** loops. `gates.gate_b.passes[]` is the Gate-B loop; `gates.code_review.rounds[]` is the Phase-4 loop and is usually the longer one. The classifier does; a hand-rolled check would likely not.

**Exit criterion:** a week of runs where every intervention was correct and no run was lost or corrupted.

---

## Step 3 — The escalation channel

**Build:** the notifier for the always-escalate classes only (Asked bucket, INCONCLUSIVE AC, destructive op, merge gate, loop-rule clauses 1–3). Bidirectional, bot-token auth. Payload = the Surfacing protocol's status + recommendation + reasoning + resume command.

Still zero auto-decisions on judgment classes. This step exists so escalation is proven before anything depends on it as a fallback.

**Exit criterion:** escalations reach you, are answerable from a phone, and resolve the run on reply.

---

## Step 4 — Hand it the Phase-1 plan gate

**Build:** the LLM judge — separate process, **different model**, reading PLAN.md + critique + risk block. Three-way output. Confidence used only as a one-way downgrade to `escalate`.

Records every decision to `assumptions[]` with a `dispatcher-*` kind so the human at the merge gate sees what was decided in their absence.

**Entry criterion:** shadow-mode agreement on `plan-approval` is high enough to justify it — a measured number from Step 1's log, not a feeling.

---

## Step 5 — Promote further classes on evidence

Only classes where the calibration log shows sustained agreement. One at a time. Each promotion is a config change plus a note in the log recording the agreement rate that justified it.

---

## Never

**The merge gate.** Irreversibility stays human. This is not a later step.

---

## Out of scope until the inner loop is calibrated

The **outer loop** — reading `outcomes.jsonl` across runs, diagnosing pipeline-level failure patterns, proposing changes to `auto-task-plugin` itself, proving them against `eval/verifier-eval.js`, opening a PR.

It is a genuinely good idea and it is *not* next. A dispatcher that has not yet demonstrated it can answer a plan gate correctly has no business rewriting the pipeline's prompts. When it does start: patches must pass the eval before landing, and prompt memory must be pruned as well as appended, or SKILL.md accretes into scar tissue that degrades the thing it was meant to improve.

---

## Open questions

- **Task intake — and one blocker inside it.** `priest` currently assumes runs exist; it resumes, it does not spawn. Where runs come from is still open, but the option this document used to name is gone: **`auto-task-plugin` has no `AUTONOMOUS-MODE.md`**, in `main` or in deleted history, so there is no board adapter to reuse. Intake is unbuilt on both sides.

  The blocker to solve first is not the adapter, it is Phase 1. The plugin fails open on every headless prompt — first-run setup, telemetry, visual assets, the Phase-5 docs ask, the Phase-9 release ask — **except** the clarify router (`phase-1-preamble.md:241`, "ALWAYS FIRST, MANDATORY"). Both of its branches are the only writers of `clarify_forward_pending`, so a headless run that reaches it produces neither the router nor the marker, and the questions survive only in the model's context. CONTRACT §3.1's fail-closed inference detects *that a stop happened*; it cannot recover *what was asked*. Per Rule 0 this may not be fixed by adding a plugin field.

  The escalation-rate health signal (>40% = intake problem) only becomes actionable once intake is owned.
- **Which model judges.** Different family is the textbook answer for self-preference bias; different-model-same-family is the practical floor. Needs a decision before Step 4.
- **Queue policy.** One run at a time, or N in parallel across worktrees? Affects the cost cap and the `flock` granularity. Note that `--repo` is repeatable, so the poller is already multi-clone; only the *acting* loop needs the decision.
- ~~**Where the calibration log lives.**~~ **Settled:** in this repo, uncommitted, at `decisions.jsonl`, shaped by `lib/schema/decisions.schema.json`. It is per-dispatcher, not per-clone — and it is also the outer loop's only corpus, because the plugin's ledger records no human surfaces at all (DESIGN §5).
