# METRICS — the whole of priest's telemetry

`priest` measures two things and publishes nothing else:

- **how long a task took to reach handover**, and **how long it went on afterwards**
- **how many tokens that cost**

Both are broken down per step where a step can be measured cheaply. Nothing here
ranks a run, and nothing here leaves the machine.

## What replaced what

Five stores were retired to get here — `decisions.jsonl`, `retro.jsonl`,
`final-review.jsonl`, the findings `ledger/`, and `handoff.jsonl` — along with
the twenty-one commands that wrote and read them. They measured **agreement,
quality and calibration**: whether priest would have decided as the human did,
whether a run's work was later reworked or reverted, whether its gates could have
failed at all.

That corpus is not paused or archived-for-later. It is gone, and the readings
computed over it are gone with it. What remains is one file:

```
~/.claude/priest/metrics.jsonl
```

resolved through the `metrics_log` setting, machine-wide for the same reason its
predecessors were — priest is installed in one place and cloned in others, and a
per-checkout store splits a corpus that is supposed to be one.

## The row is a MARK, not a span

One row per **instant a run passed**. The schema is
[`lib/schema/metrics.schema.json`](../lib/schema/metrics.schema.json).

```json
{"schema":1,"at":"2026-09-18T10:04:30Z","run_id":"feat/x","step":"lurker","edge":"end","note":null}
```

`edge` is `start`, `end`, or `handover`. A step's span is the reader's job: it
pairs a `start` with the next `end` for that step, within one `run_id`.

**Why marks and not durations.** A duration requires the writer to remember when
it started — state a run carries and can lose across a resume. A mark is
append-only and costs one clock read. A `start` that is never closed is reported
as **unpaired**, never closed at `now`: closing it would invent the one number
this store exists to measure.

## Handover, and what "extra time" means

`--handover` is the **Phase 5 mark**. Every span that starts at or after it is
**extra time**, reported on its own line and never folded into the
time-to-handover figure.

That split is the point. A run that handed over in 20 minutes and then spent an
hour being fixed is not a 20-minute run, and it is not an 80-minute run either.
It is both numbers, and a single total hides exactly the thing worth seeing.

## The measurement must not change what it measures

This constraint shaped the design more than anything else, and it is the reason
tokens are absent from the row.

Reading tokens means rescanning **every session transcript on the machine** —
2.7s measured, and it grows with the machine's history rather than with the run.
Paying that at six stage boundaries would add twenty seconds to every run, to
report on runs taking minutes. So:

| | cost | when |
|---|---|---|
| `priest-metrics mark` | one appended line, one clock read | inside the run |
| `priest-metrics report` | one hook call per span (~2.7s each) | when a human asks |

`mark` spawns nothing and reads no transcript. `report` derives every token
figure from the span's own wall-clock window, off the run's clock, and
`--no-tokens` skips even that.

**A mark that cannot be written never fails the transition it describes.**
`bin/priest-dispatch` makes that trade deliberately: losing a timing row costs a
figure, failing the stage costs the run.

## Tokens are a window reading, not this run's tokens

The hook counts everything the machine did between two instants, so anything else
running in that window is counted too. `priest-metrics report` says so on every
invocation rather than rounding it up to a cleaner claim. The figure is
`tokens_breakdown.output`.

**No number is invented.** A span whose figure cannot be read is **withheld with
a named reason** — `—(no hook)`, `—(unreadable)`, `—(--no-tokens)` — and never
`0`. Zero is a measurement; this is its absence. `n=0` is reported as `n=0`.

## Who writes the marks

`bin/priest-dispatch --stage-done` writes two per transition: the outgoing stage's
`end`, and either the incoming stage's `start` or — for `--to done` — the
`handover`. Nothing else writes marks automatically. A human or a skill may mark
any step by name; `step` is free-shaped on purpose, because a closed list would
have to be edited before a new step could be measured, and an unmeasured step is
the failure this store exists to prevent.

## What this does not do

- It does not judge a run. [`COST.md`](COST.md) forbids reading cost as quality,
  and that rule outlived the corpus that used to carry the quality half.
- It does not leave the machine. There is no sender: nothing in `bin/`, `lib/`,
  `hooks/` or `plugins/` opens a socket, and `tests/no-silent-invocation.test.sh`
  asserts that set is **empty**.
- It does not record a decision. Priest no longer records decisions anywhere.
