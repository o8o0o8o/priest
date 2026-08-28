# Stage — `ripper`

A **stage**, not an adapter — [`docs/PIPELINE.md`](../../docs/PIPELINE.md).

| # | Obligation | This stage's answer |
|---|---|---|
| 1 | **Invoke** | `skill:ripper` with the task text, and the bundle if one exists |
| 2 | **Emit** | one decomposition, `lib/schema/decomposition.schema.json`, checked by `bin/priest-decompose --check` |
| 3 | **Provenance** | `tasks[].context_refs` → `findings[].id`, cross-checked when `--bundle` is passed; `rejected[]` records the splits not taken, `fog[]` the decisions not yet phrasable |
| 4 | **Sensitivity** | **inherited** from the bundle, never recomputed — the validator refuses a mismatch |

## Interface, as data

```
stage            ripper
kind             producer                  (runs to completion; no gates of its own)
invoke           skill:ripper
artifact         decomposition             lib/schema/decomposition.schema.json
validator        bin/priest-decompose --check
gate             ALWAYS HUMAN              no exception rule, no --approve flag
writes_ledger    no
sensitivity      inherited from the bundle
```

## Why this stage has no exception rule

`plan-approval` splits into judged and escalated cases because six real runs were
measured and the split held (**R27**). Ripper has been measured on nothing. An
exception rule built now would be a policy justified by its author's confidence,
which is the thing `CLAUDE.md` gates every deciding power against.

It is also the worst place in the pipeline to be wrong. A bad split fails green:
every child run passes its own acceptance criteria while the whole is unfinished,
because after the split nothing is still holding the original ask. Compare a bad
plan, which the run itself keeps re-reading and the gates keep testing against.

**Revisit when there is a labelled sample** — decompositions proposed, the
human's answer recorded beside them, agreement computed. That is the same ladder
Step 1 walks for the gates, and it has not been started here.

## The checks that are not the model's to run

`bin/priest-decompose` deliberately holds the checks a producer cannot be trusted
to run on itself: coverage-claim consistency, `heavy` as a split failure,
dependency cycles, unverifiable acceptance criteria. Each corresponds to a way a
split can look finished and not be.
