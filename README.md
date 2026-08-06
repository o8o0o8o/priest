# priest

**An optional caller/dispatcher for [`auto-task-plugin`](../auto-task-plugin).** It invokes `/auto-task` runs headlessly, answers the gates a human would normally answer, and escalates to a real human only when its own policy says it must.

Status: **design only.** No implementation yet. Start at [`docs/ROADMAP.md`](docs/ROADMAP.md).

---

## What it is

`/auto-task` is a gated pipeline. Between plan-approval and the merge gate it runs unattended, but it still stops at a handful of documented **yield points** and waits for a human: approve this plan, grant another fix-loop round, this AC came back inconclusive, push or hold.

`priest` stands at those yield points. For each one it does one of three things:

```
decide(STATE.json) → answer(text) | escalate(payload) | park(reason)
```

- **answer** — resume the run with the decision, and record that it made it.
- **escalate** — a human is blocked-on now. Notify, keep the run warm, wait.
- **park** — stop this run, block nobody, leave it in the resume list.

It is **optional**: `/auto-task` works exactly as it does today with no dispatcher attached. `priest` is a caller, not a dependency. Nothing in `auto-task-plugin` may be made to require it.

## What it is not

- **Not a wrapper that re-implements the pipeline.** It reads the plugin's published state and resumes runs. It never edits the run's code itself.
- **Not a merge bot.** The merge gate is never auto-acked. Irreversibility stays human.
- **Not a plan-skipper.** Answering the Phase-1 gate from a separate process with a separate model is a *second opinion*. Setting `autonomy: autonomous` so the plugin approves its own plan is a *self-signature*. `priest` exists to be the former.

## Why it can work

The plugin already publishes a machine-readable interface built for exactly this — `expected_next_action` says *why* a run stopped, `assumptions[]` records every call made without a human, and the Surfacing protocol writes a decision-ready payload (why stopped · current state · suggested next move) at every stop. `priest` consumes that socket. It does not need the plugin to change.

The full field-level interface is in [`docs/CONTRACT.md`](docs/CONTRACT.md). It is the load-bearing document — read it before writing code.

## Docs

| File | What's in it |
|---|---|
| [`docs/CONTRACT.md`](docs/CONTRACT.md) | The `auto-task-plugin` interface: state fields, yield points, surface classes, artifacts. |
| [`docs/DESIGN.md`](docs/DESIGN.md) | The dispatcher loop, the decision function, the escalation ladder, calibration. |
| [`docs/ROADMAP.md`](docs/ROADMAP.md) | Build order. Each step gated on evidence from the previous one. |
| [`docs/RESEARCH.md`](docs/RESEARCH.md) | The prior art the design rests on, with the findings that shaped it. |

## The one-line summary

Escalations are not the failure mode — they are the training data. Every escalation logs what `priest` *would* have decided; the human's answer is the label. Coverage grows from measured agreement, never from a model's self-reported confidence.
