# Roadmap

Each step is gated on **evidence** from the previous one, not on the previous one merely existing. The dangerous capability (deciding in a human's place) arrives only after the data says the policy is right.

Ship as a script plus a rubric prompt in this repo. **Do not package it as a Claude Code plugin** until the policy stops changing — a plugin buys distribution, and there is nothing to distribute yet.

---

## Step 1 — Shadow mode (read-only)

**Build:** a poller over `.auto-task/<branch>/STATE.json` across the clone (shell out to `auto-task-plugin/hooks/auto-task-resume-list.sh` — it is read-only and already enumerates every worktree). For every run sitting at a `user-approval` / `user-push-prompt` yield, classify the surface, compute what `priest` *would* answer, and append to `decisions.jsonl`. Then do nothing.

You keep answering the gates yourself. During shadow, **you are the escalation path** — no notification channel is needed, which is why this step is cheap.

**Exit criterion:** ≥20 logged decisions across ≥3 surface classes, with your actual answers recorded alongside. Enough to compute a first agreement rate.

**Risk:** none. It cannot affect a run even when its decisions are wrong.

---

## Step 2 — Act on the mechanical classes only

**Build:** the resume loop (DESIGN §1) wired to act on the classes that need no judgment:

- crash resume (`phase:auto-continue`), ≤2
- flakiness retry, ×1
- fix-loop budget ack, ≤1 then park
- second-`self_inflicted` park
- convergence park

All deterministic, all reversible, no LLM in the path. Plus `flock`, `timeout`, resume cap, cost cap.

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

- **Task intake.** `priest` currently assumes runs exist. Where do they come from — manual invocation, or the board adapter from `auto-task-plugin`'s `AUTONOMOUS-MODE.md` Phase A? The escalation-rate health signal (>40% = intake problem) only becomes actionable once intake is owned.
- **Which model judges.** Different family is the textbook answer for self-preference bias; different-model-same-family is the practical floor. Needs a decision before Step 4.
- **Queue policy.** One run at a time, or N in parallel across worktrees? Affects the cost cap and the `flock` granularity.
- **Where the calibration log lives.** In this repo, or next to the clone-wide `outcomes.jsonl`? It is per-dispatcher, not per-clone, which argues for here.
