# Design

How `priest` decides, and when it hands back to a person.

Read [`CONTRACT.md`](CONTRACT.md) first — this document assumes the field names in it.

---

## 1. The loop

Headless `claude -p` is **single-turn and exits**. It is not a daemon. Anything that must survive across turns, crashes, or reboots needs an external supervisor. That supervisor is `priest`.

```bash
while :; do
  claude -p "$MSG" --output-format stream-json --permission-mode acceptEdits
  S=".auto-task/$BRANCH/STATE.json"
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

---

## 3. The decision function

```
decide(STATE.json) → answer(text) | escalate(payload) | park(reason)
```

| Outcome | Meaning | Human impact |
|---|---|---|
| `answer` | Resume with the decision; log it; append to `assumptions[]`. | none now; visible at the merge gate |
| `escalate` | A human is blocked-on **now**. Notify, keep warm, expect minutes-to-hours. | pages someone |
| `park` | Stop this run. It waits in the `auto-task-resume` list. | none |

Keeping `escalate` and `park` distinct is what stops the notification channel from becoming a muted pager. Abstention is a non-event; a blocked run is not.

### Route on surface class, not on a confidence score

RLHF-trained models are **systematically miscalibrated**: a stated "90% confident" corresponds to roughly 75% actual accuracy, and peak stated confidence often correlates with wrong answers. A rule shaped `if confidence < 0.8: escalate` calibrates on a number that does not mean what it says.

So the primary router is **deterministic on surface class**, reading fields the plugin already writes:

| Class | Route | Read from |
|---|---|---|
| Turn ended at `auto-continue` (crash) | auto-resume, ≤2 | `expected_next_action` + no `phase` delta |
| Test flakiness (Loop rule cl. 4) | auto-retry once, then park | TRACE `auto-task:surfaced` clause |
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
| Phase-5 docs ask | policy (`always`/`skip` is cheaper than asking) | `docs_update_mode` |
| Phase-5 push prompt | policy | `landing` |
| Phase-8 `awaiting-external`, Phase-9 `partial-failure`/`failed` | **park** — by design not auto-resumed | phase objects |

The LLM judge appears in exactly one row that auto-decides (plan approval), and its confidence is used only as a **one-way downgrade**: it may turn an `answer` into an `escalate`, never an `escalate` into an `answer`. That direction is safe under miscalibration; the other is not.

The second-`self_inflicted` rule is a scar, not a heuristic: two rounds finding a defect in the previous round's fix means simplify or park, never harden harder.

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
 "confidence":0.82,"human":"reject","reason":"missed the migration path","at":"..."}
```

That yields an empirical agreement rate **per surface class**. A class is promoted from *always-escalate* to *auto-decide* only when measured agreement justifies it — never because the model claims to feel confident. This is the selective-prediction tradeoff stated honestly: declining to answer raises accuracy on what you do answer, at the cost of resolving less automatically, and the tradeoff is only tunable if the uncertainty signal is real.

It also makes "no human in almost all cases" measurable rather than aspirational:

- **coverage** — % of surfaces auto-decided
- **agreement** — % of auto-decisions a human would have made the same way
- **latency** — escalation → resolution

### Two health signals, from day one

- **Escalation rate high (>~40%)** → the *task intake* is the problem, not the judge. Under-specified work should be bounced before a run is spent on it.
- **Escalation rate near zero** → rubber-stamping. Cross-check against outcomes: if auto-approved runs later produce merge-gate rejections or reverts, the judge is confidently wrong and the threshold moves the other way.

---

## 6. Applying fixes — three targets, kept separate

1. **Fixes to the task's code** → **always by resuming the run with a directive.** Never by `priest` editing files. Direct edits break `reviewed_diff_sha`, the single-commit rule, and Gate B's delta boundary.
2. **Fixes to the run** (wrong effort tier, wrong scope) → abandon and re-invoke with different parameters; record why.
3. **Fixes to `auto-task-plugin` itself** → out of band, never in the dispatcher's hot loop, and gated by the plugin's `eval/verifier-eval.js` regression suite before landing.

Target 3 is a separate outer loop (read `outcomes.jsonl` across runs, propose prompt/hook changes, prove them against the eval, open a PR). **It is explicitly out of scope until the inner loop is calibrated.** A self-modifying dispatcher that has not yet demonstrated it can answer a plan gate correctly is not a system, it is a drift generator.

---

## 7. Non-negotiables

- Never ack the merge gate.
- Never auto-answer a non-empty clarify Asked bucket or an unresolved INCONCLUSIVE AC.
- Never edit a run's source or `STATE.json` from outside the run.
- Never flip `autonomy` to dodge a gate.
- Never let a timeout stand in for an approval.
- Never disable or route around a plugin hook. If a hook blocks `priest`, the hook is right.
