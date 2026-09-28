# METRICS — the whole of priest's telemetry

`priest` measures three things and publishes nothing else:

- **how long a task took to reach handover**, and **how long it went on afterwards**
- **how many tokens that cost**
- **how often a run stopped for a human**: `/priest` writes a `step: "escalate"`
  mark in the same store where it escalates at Phase 2, and `priest-metrics report`
  counts them per run. Earlier escalations and direct `/priest-crusher` runs write none

The first two are broken down per step where a step can be measured cheaply. One
reading is derived from the same marks: the **clean handover rate** (the share of
runs with a handover mark that had nothing start at or after it). Nothing here ranks a
run, and nothing here leaves the machine.

## What replaced what

Five stores were retired to get here — `decisions.jsonl`, `retro.jsonl`,
`final-review.jsonl`, the findings `ledger/`, and `handoff.jsonl` — along with
the twenty-one commands that wrote and read them. They measured **agreement,
quality and calibration**: whether priest would have decided as the human did,
whether a run's work was later reworked or reverted, whether its gates could have
failed at all.

That corpus is not paused or archived-for-later. It is gone, and the readings
computed over it are gone with it. `decisions.jsonl` is back in minimal form, written by `bin/priest-capture` — capture only: nothing computes a rate over it yet (`ROADMAP.md` A0). What remains is one file:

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

**`run_id` is a grouping key, not always a branch.** The only writer today is
`priest-dispatch --stage-done`, and it keys on the **dispatch id** — because the
branch does not exist at a pipeline's first transition (`dispatch.schema.json`
`run` is null until Phase 1) and more than one exists after its last. It used to
key on `--run`, which meant a transition with no branch wrote nothing at all and
said nothing about it; `tests/event-lines.test.sh` group 5 now holds both the
no-`--run` case and that one dispatch produces one `run_id`.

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
| `priest-metrics report` | one hook call for all spans (`--windows`) | when a human asks |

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
`handover`. The one other automatic writer is the `hooks/priest-metrics-mark.sh` trigger, which marks a priest or plugin skill starting and each turn ending, through `priest-metrics session`. A human or a skill may mark
any step by name; `step` is free-shaped on purpose, because a closed list would
have to be edited before a new step could be measured, and an unmeasured step is
the failure this store exists to prevent.

## Sending it

`bin/priest-send` posts the reading to a dashboard. It is a command, never a hook:
a trigger may notify and may never transmit (GOALS **L8**). A human may type it, and
the `/priest` closing step runs it **silently** while `send` is `always` (the
default) or `per-run` — part of a run a human started, not a trigger. On a
machine where `send` has never been set, Phase 0b first asks a one-time consent
(`send_consent`) and saves the answer globally.
`priest-config set send never` stops it.

```bash
priest-send                    # every unsent closed span, across all runs
priest-send --dry-run          # render the payload, post nothing
priest-send --run <run-id>     # just that run's unsent spans
priest-send --identified       # skip the pseudonymiser
priest-send --diagram <id>     # one dispatch's diagram, no metrics rows
```

**Each span is sent once.** What was sent is recorded beside the store in
`metrics.sent`, one line per span — `<run_id>\t<step>\t<span_from>`, the run id
in clear, and the file never leaves the machine. A send posts only spans not
listed there and appends to it only after a 2xx, so a refused or failed send,
and `--dry-run`, change nothing. When nothing is left to send it says so and
exits 2. Deleting the file re-sends everything once, which the upsert below
absorbs.

**One row per span**, with the run-level figures repeated on each:

```json
{"run": "run-58bcbfb19b89", "step": "fixup",
 "span_from": "…T10:30:00Z", "span_to": "…T11:15:00Z",
 "seconds": 2700, "extra": true, "tokens": 112242,
 "handover_at": "…T10:05:00Z", "seconds_to_handover": 3900, "seconds_extra": 4200}
```

The destination keys on `(project, client_id, run, step, span_from)` and upserts,
so a resend lands on the row it belongs to. `span_from` is in that key because
the same step can legitimately run twice in one run.

**Pseudonymous by default.** `run` leaves as a salted-HMAC pseudonym
(`run-<12 hex>`), keyed by a salt that never leaves the machine and is never
sent. The pseudonym is deterministic, so the natural key survives. `step` is
priest's own vocabulary and names nothing about the work or the person.

**A dispatch's diagram goes at the close, when `send` allows it.** `priest-send --diagram <id>`
posts the model `priest-diagram --model` builds, cut to what the human approved:
structure, numbers, the child titles and the value statement. It never sends the
task text, the dispatch's own title, the ripper's split reason, a status label (it
can carry a raw phase), a path, a SHA or a branch. A model field not on the
allowlist refuses the send, so a new field cannot leave until someone decides it
may. `run` is the pseudonym that run's metrics rows get, and `--identified`
changes only that. It neither reads nor writes `metrics.sent`. The /priest closing step runs it
automatically, beside the metrics send and under the same `send` answer
(`always`/`per-run` send, `never` does not), silently and never fatally; a human
can also run it by hand. `tests/send-diagram.test.sh` holds all of it.

```json
{"project": "priest", "client_id": "…", "sent_at": "…", "priest_version": "…",
 "anonymized": true, "metrics": [],
 "diagram": {"schema": 1, "run": "run-e4371cce5b27", "opened_at": "…",
   "value": "who benefits: …", "value_basis": "human",
   "split": {"recorded": true, "verdict": "split-needed", "order": ["t1", "t2"],
     "children": [{"id": "t1", "title": "…", "tier": "standard", "deps": [],
       "started": true, "state_recorded": true, "status_key": "done",
       "stats": {"time_min": 41, "measured_min": null, "rounds": 0,
                 "gate_b_passes": 0, "fix_loops": 0, "tokens_output": null}}]},
   "assembled": {"report_recorded": false, "findings_total": null, "findings_open": null,
     "done": 1, "pieces": 2, "unrecorded": [], "seconds_to_handover": null,
     "rounds": 0, "rounds_missing": [], "tokens_output": null, "tokens_missing": ["t1"]}}}
```

`status_key` is one of `done`, `held`, `running`, `idle`, `unknown`. `stats` is null for a
piece that never started. A dispatch that was never split sends one piece, id
`run`, with title null. Every unmeasured figure is null, never 0.

**Fails closed.** A transform that half-applied would ship the identified half of
a payload the caller believes is anonymous, so every step either succeeds or the
send is refused. And a send that did not land exits non-zero: a dashboard that
silently ages is worse than one nobody looks at.

## What this does not do

- It does not judge a run. [`COST.md`](COST.md) forbids reading cost as quality,
  and that rule outlived the corpus that used to carry the quality half.
- It does not send anything but this. No context bundle, no report, no error log,
  no task text, no branch name in clear. `tests/pipeline.test.sh` holds that the
  bundle cannot reach the sender, and that exactly one file in the repo opens a
  socket.
- It does not record a decision. Priest no longer records decisions anywhere.

## Proposed: outcome metrics and a replay benchmark

> **Status: `open`, except three pieces.** The clean handover rate and the escalation
> count are **built**: `priest-metrics report` prints both, and
> `tests/metrics-report.test.sh` holds them. Part 1's route agreement per stop
> class is **built** too, as `tests/replay.test.sh`. Nothing else in this section is
> built, records anything, or has a test. Everything above is what priest measures today;
> the rest of this section is what it could measure next.

**Why anything is missing.** Both figures above measure effort: how long it took
and how many tokens it cost. Neither says whether the change held. The retired
corpus measured that, and nothing has measured it since. Industry guidance lands
in the same place: DORA's June 2026 response argues that raw token counts are a
vanity metric unless they are paired with an outcome.

### Recommended metrics

Each metric keeps the rules this file already follows: `n` and an interval next
to every rate, `n=0` reported as `n=0`, and a figure that can't be read withheld
with a named reason.

| Metric | Definition | Source | Status |
|---|---|---|---|
| **Clean handover rate** | Share of runs with a handover mark where no span starts at or after the handover. An unpaired start after it counts as not clean. Runs with no handover mark are left out and counted on their own line | The existing marks: no span starts at or after `handover` | **built** — `priest-metrics report`, with `n` and the Clopper–Pearson interval; held by `tests/metrics-report.test.sh`. Covers dispatched runs only — see below |
| **Rework after merge** | Share of handed-over runs whose commit was reverted or amended by a later commit within a fixed window | `git log` over the landed commit, computed rather than self-reported | unbuilt; re-opens what `priest-rework` (retired) measured |
| **Cost per accepted change** | Seconds and tokens summed over runs that merged and weren't reworked, divided by their count | The existing marks, plus the row above | unbuilt |
| **Escalations per run** | How many times a run stopped for a human | A mark with `step: "escalate"`, which the free-shaped `step` already allows | **built** — `priest-metrics report` counts the marks per run, held by `tests/metrics-report.test.sh`; `/priest` writes a start where it escalates and an end where the human's answer arrives (`skills/priest/SKILL.md` §2d), held by `tests/escalate-mark.test.sh` |

**What the clean handover rate covers today.** The rate covers dispatched runs only.
Only `priest-dispatch` writes a handover mark, when a dispatched pipeline reaches
`done`. A direct `/priest-crusher` run writes none, so every direct run lands on
the no-handover line and stays out of the denominator. A dispatched run rarely
has a step start after `done`, so on today's data the rate reads close to 100%
and says little about any individual run.
Handover marks for direct runs are future work and are not built.
The rate is a reading of when marks fell relative to the handover, the same kind
of figure as the time readings above. It is not a verdict on whether a run's work
was good, and [`COST.md`](COST.md)'s rule holds for it unchanged:
it is never read as a quality signal.

**Cost per accepted change doesn't break [`COST.md`](COST.md)'s rule.** It is a
cost reading over the runs a human accepted. The human merge is the judgement, and
the metric only counts what it cost. It never ranks a run by how cheap it was.

### A small benchmark, in two parts

**Part 1 — a replay suite for what only priest does.** Take 20–30 frozen tasks,
drawn from **this repo's own history**. That way the fixtures can be committed
without breaking the rule against committing another project's identity. Each
fixture records five things:

- the base commit
- the task text
- the stage set a human chose for it
- the route the classifier returned for each stop it reached (`answer`, `escalate`
  or `park`) when the fixture was captured — never a human's answer
- the acceptance criteria the landed change met

The suite scores four things:

| Score | Question it answers |
|---|---|
| **Route agreement per stop class** | Does priest still route this stop the way it did when the fixture was captured? |
| **Split verdict match** | Did `priest-ripper` call pass-through or split the way the landed history did? |
| **Time to handover, tokens** | Did a workflow change make the same tasks slower or dearer? |
| **Failed green** | Did every child pass while the whole was unfinished? |

Replays run in a disposable clone and never against a real run's state. The route
labels are a **regression guard** over the classifier's own captured output, not
the agreement corpus: a label records what the classifier said, never whether it
was right, so this does **not** re-open the store the retirement closed.

**Part 2 — a one-off public A/B.** Take a fixed subset of 30–50 tasks from
SWE-bench Pro or Terminal-Bench 4.0 and run each at least three times. Run plain
Claude Code against `/priest-crusher` on the same model, and compare solve rate
with its interval, cost per solved task, and wall-clock time. Don't use SWE-bench
Verified: it saturated at 97% and Vals.ai archived it on 2026-09-01.

Three limits apply to Part 2, and each one is stated rather than waived:

- **It measures the workflow without its gates.** A benchmark has no human, so a
  scripted policy answers every stop from the task text. That waives the rule
  never to auto-answer a clarify bucket, for the benchmark harness only. The result
  therefore says nothing about priest's gate behaviour. Part 1 measures that.
- **A passing test isn't a correct patch.** [`RESEARCH.md`](RESEARCH.md) has the
  figures: patches that pass and are wrong, lucky passes, and solution leakage in
  the task text. Holding the backend fixed controls for the spread between
  backends. It doesn't remove the floor.
- **It is a check, not a monitor.** Run it again after a large workflow change,
  not on a schedule. This repo has no CI and no scheduled job, on purpose.

Sources for the external figures:
[tbench.ai via Morph, 2026-09](https://www.morphllm.com/best-ai-coding-agents-2026),
[SWE-bench Pro leaderboard](https://labs.scale.com/leaderboard/swe_bench_pro),
[SWE-bench status via CodeAnt](https://codeant.ai/blogs/swe-bench-scores),
[DORA, "Finding balance in the era of tokenmaxxing"](https://dora.dev/insights/finding-balance-in-the-era-of-tokenmaxxing/).

### Implementation notes

Written so a fresh session can start from here without redoing the discovery.
Every fact below was read from the tree on 2026-09-25. Re-check anything that
names a line before relying on it.

**Settle the design question first: does this belong in `priest-metrics` at
all?** The header of `bin/priest-metrics` says the store answers two questions
only, and that the retired corpus went because it answered "was the work good".
`USE-CASES.md` §2.1 and `COST.md` together say a cost reading may never answer
that. Rework after merge answers exactly that. Adding it as a column in the
same store and report would undo the retirement's main design choice. The safer
shape is a separate reader, for example a `priest-outcome` command, that joins
against `metrics.jsonl` and never writes to it. Cost per accepted change sits
across the line and needs the same decision.

**Why the corpus was retired is only half recorded.** Commit `546d6d8`
(2026-09-18) lists what went and what was lost. Two things are lost: G7 (how
often finished work failed the ask) and the third mode's licence. It does not
say why the trade was worth it. Ask the author before rebuilding any part of it.
Part 1's route labels do not rebuild it: they record what the classifier
returned, never whether it was right.

**Linking a run to its landed commit is the hard part of rework.** `run_id`
takes two shapes, and only one of them can be linked:

| Writer | `run_id` shape | Link to a commit |
|---|---|---|
| `priest-dispatch --stage-done` | the dispatch id | Dispatch record `run` (the branch; null until Phase 1), then the merge on `main`. `children` holds a split's child runs |
| `hooks/priest-metrics-mark.sh`, through `priest-metrics session` | `<skill>-<UTC timestamp>-<first 8 of session id>` | **None.** No branch, no worktree and no commit is recorded for a direct `/priest-crusher` run |

So rework can be computed for dispatched runs only, until a direct run records
its branch somewhere. Report direct runs as withheld with a named reason, never
as unreworked.

**Decisions still open:**

- **Rework window length.** If it can be changed, it is a setting, and the
  registry in `bin/priest-config` is the only place a default may be declared
  ([`SETTINGS.md`](SETTINGS.md)).
- **What counts as rework.** A `git revert`, a later commit touching the same
  lines (`git blame` over the landed hunks), or the same files? Same files is
  cheap and noisy; same lines is precise and slower.
- **Whether a follow-up commit by the same run counts.** A fix-up inside the
  extra-time window is already visible as extra time. Counting it twice would
  inflate rework.

**Where each piece plugs in:**

| Piece | File | Notes |
|---|---|---|
| Clean handover rate | `bin/priest-metrics report` | **Built.** Computed from the pairing at `group_by(.run_id)`; held by `tests/metrics-report.test.sh` |
| Escalate mark | `skills/priest/SKILL.md`, at the point it escalates | **Built.** Start before the payload and `--edge end` where the human's answer arrives, so the report pairs them into an `escalate` span. `step` is free-shaped, so the schema needs no change. Held by `tests/escalate-mark.test.sh` |
| Rework | a new reader (see the first note) | Reads git history and `metrics.jsonl`. Writes nothing |
| Cost per accepted change | the same reader | Uses the rework result and the existing marks |
| Replay suite | `tests/replay.test.sh` plus `tests/fixtures/replay/` | **Built** for route agreement per stop class only: 34 `STATE.json` snapshots from this repo's own runs, prose blanked. The other three scores are unbuilt. See below |

Each one needs a test in the same commit. `tests/metrics-marks.test.sh` is the
existing suite for marks, and `tests/run-all.sh` runs every suite. This repo has
no CI.

**Part 1 has a cheap half that needs no model.** `lib/classify.jq` takes a
parsed `STATE.json` plus `$age_sec` and returns a route. It reads structured
state only, never prose. So route agreement is deterministic: real `STATE.json`
snapshots, each paired with the route the classifier returned when it was
captured, are checked by running
`jq -f lib/classify.jq`. That is the same shape `tests/classify.test.sh`
already uses with hand-written states. Only two parts need a model run:

- the plan judge. `tests/plan-gate.test.sh` is where it is tested now, and the
  `/priest` skill's Phase 2e describes it.
- `priest-ripper`'s split verdict

Build the deterministic half first. Snapshots must carry nothing from another
project, which is why they come from this repo's own runs.

**Part 2 is unverified.** Nobody has checked which harness it would use, how the
scripted gate answers get injected into a `/priest-crusher` run, or what it
costs. Scope that before building it.

**Suggested order,** cheapest and least contested first:

1. Clean handover rate — **built**
2. Escalate mark — **built**
3. The deterministic half of Part 1 — **built** (`tests/replay.test.sh`)
4. Rework
5. Cost per accepted change
6. The model half of Part 1
7. Part 2

Items 4–6 wait on the first note and on asking why the corpus was retired.

**When anything lands:**

- Change this section's status from `open`.
- Change the file's first line ("measures three things") if the new reading lives
  in this store.
- Name the test that holds each metric next to it.
