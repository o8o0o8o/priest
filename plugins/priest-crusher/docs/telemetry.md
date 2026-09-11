# Telemetry & metrics

One local store, plus per-run metrics that always run. This plugin opens no socket.

| | Where it goes | Default | Controlled by |
|---|---|---|---|
| [Local run ledger](#local-run-ledger) | `.priest/priest-crusher/outcomes.jsonl` on your disk | **On** | `outcome_ledger` |
| [Remote telemetry](#remote-telemetry--retired-from-this-plugin) | Nowhere — this plugin sends nothing | — | retired; egress is `priest-send` |
| [Run metrics](#run-metrics--estimate-vs-actual) | The run's own summary and PR | Always on | — |

## Local run ledger

**On by default.** Every `/priest-crusher` run that reaches `phase: done` triggers the `record-outcome.sh` Stop hook, which appends **one JSON row** derived entirely from that run's `STATE.json`: tier, fix/review iterations, review rounds run, how many of those ran independently, effort escalations, Gate B outcome, follow-up count, duration.

It is **purely local** — no network, and no data beyond what `STATE.json` already stores on disk. A base-keyed sentinel (`.priest/priest-crusher/<branch>/.outcome-recorded`) makes it write exactly once per run. The ledger lives under the gitignored `.priest/priest-crusher/` and is never committed.

Opt out with `outcome_ledger: false` (see [settings](settings.md)). The hook never blocks a turn-end.

**It used to be opt-in by `touch`ing the ledger**, and that is why it is on now: a gate
whose failure is indistinguishable from "no runs yet" cannot be noticed from the reading
side. Measured on the machine this was written for, it had recorded **0 rows over 25
completed runs** — nobody had ever performed the `touch` — while every reader silently
fell back to deriving from live worktree `STATE.json`, which a landed run no longer has.
A default that has never once been exercised is not a default.

### One ledger per clone, not per worktree

Runs are isolated in linked worktrees, but the ledger's whole purpose is history that outlives any single branch folder. So its location resolves to the **main working tree** (`hooks/lib/clone-scope.sh`), and a run finishing in any worktree appends to that one file.

**This is why the `touch` belongs at the repo root.** A ledger created *inside* a worktree is not the one the hooks use. If you have a stray one from an earlier attempt, fold it in:

```sh
cat <worktree>/.priest/priest-crusher/outcomes.jsonl >> .priest/priest-crusher/outcomes.jsonl
```

then delete it.

### Concurrent-write safety

Because the ledger is clone-wide it has multiple writers, so the append is guarded three ways:

1. A bounded `mkdir` mutex.
2. A post-append check that the row actually landed.
3. The sentinel is stamped *only* after that check passes — so a torn write leaves the run retryable on the next turn-end instead of losing it.

Anything the reader nonetheless has to skip is **counted and named** rather than dropped in silence: both an unparseable ledger line, and a live `STATE.json` it could not read, could not derive a row from, or found somewhere other than where its own `branch` field says it lives.

The mutex is fail-open and **bounded, not free.** An uncontended append costs a fraction of a second. The worst case — another writer holding the lock, or a `.priest/priest-crusher/` it cannot write to — is a measured **~2 s** before it gives up and appends anyway. It never hangs and never blocks a turn-end, but "bounded" is the honest word rather than "instant".

### Reading the report

```
/priest-crusher:priest-crusher-stats            # marketplace install
/priest-crusher-stats                      # install.sh fallback
/priest-crusher-stats 14                   # override the stale-run threshold (days; default 7)
```

The reader merges the archived ledger with every live `.priest/priest-crusher/*/STATE.json` **across every worktree of the clone**, de-duplicating on branch+base — so in-flight and stalled runs, which never reach the ledger, are still counted wherever they live. Run it from the main tree or any worktree; both see the same picture.

Sample output:

```
priest-crusher run stats  (stale threshold: 7d)
====================================================
5 runs on record — 3 done, 1 stalled, 1 in-flight
Completion rate    75%  (3/4 terminal; in-flight excluded)

Where stalled runs died
  feat/stalled @ phase=review — stuck on flaky test

By tier
  tier       #done     med fix     med review     med rounds        indep   escalated
  heavy          1           4              3              6            4          0%
  light          1           0              1              1            -          0%
  standard       1           2              2              4            2        100%

Gate B coverage        ran on 2/2 standard+heavy runs (0 skipped)
Effort mis-scoring     33% of completed runs escalated tier mid-run
Follow-up debt         1.3 parked follow-ups per completed run (avg)

Run metrics (estimate vs actual, quality signals)
Estimate accuracy      output tokens: actual/est median 1.15x (n=3)
                       time:          actual/est median 0.9x (n=3)
Late-defect rate       33% of completed runs had a late (Gate-B) defect
Flakiness rate         0% of completed runs hit a flaky test
Tests-added rate       100% of completed runs touched a test file
```

**Reading the columns:**

- **stalled vs in-flight** — a live, approved, non-`done` run whose newest history entry is older than the stale threshold is **stalled**; newer than it, **in-flight**.
- **Gate B coverage** — how many STANDARD/HEAVY runs actually ran the adversarial gate to a pass, versus were skipped. Derived from the recorded `gate_b` outcome.
- **`indep`** — the median number of review rounds that ran in a fresh-context reviewer rather than inline, read from each round's `via`. It is a median like `med rounds`, not a share of it: the two are computed independently, so **subtracting them is not any run's inline-round count.** It prints `-` when no run in that tier records the field, and appends `(n=K)` when its median covers a different set of runs than `med rounds` does.

> **Not reported: a per-run "did Gate B catch a bug" count.** The orchestrator doesn't record a Gate B bounce as a distinct `STATE.json` signal, only as a review-loop iteration — so it can't be reconstructed after the fact without changing pipeline behavior.

## Remote telemetry — retired from this plugin

**This plugin sends nothing.** `hooks/send-telemetry.sh` and its three settings
(`telemetry_enabled`, `telemetry_endpoint`, `telemetry_ingest_token`) are gone, along
with the reference ingest server under `server/`.

It was a `Stop` hook that POSTed, and priest states the opposite as an invariant:
**exactly one command reaches the network, and a human runs it.** That command is
`bin/priest-send`, which pseudonymises repo and run before anything leaves the
machine. The contradiction survived as long as it did because the guard that checks
the invariant swept `bin/` and `lib/` only — so it asserted "exactly one" over a set
this hook could not appear in. Widening that sweep to the whole repo turned the claim
into a measurement, and the measurement said two.

**Nothing measured was lost.** Every metric that payload carried is written by
`hooks/record-outcome.sh` to the [local ledger](#local-run-ledger) above — which is
now on by default and outlives the worktree it describes — and `priest-send` reads
that ledger, so the same run rows still reach a dashboard when you send. They arrive
richer than before: joined to the G7 verdict and the 2i retrospective, which the old
payload never carried.

### Satisfaction prompt

The single existing Phase-5 push prompt gains one extra question — *"Did this run give
you what you wanted?"* (Yes / Mostly / No / Rather not say) — plus an **optional
free-text comment**. So no new interruption point is introduced.

Set `telemetry_satisfaction_prompt: false` to skip it.

The answers land on the local ledger row as `satisfaction` and `correctness`, and the
comment in `state.quality`. This is the one human quality signal either project
collects, which is why the prompt outlived the sender that used to carry its answers.
Nothing here leaves the machine until you run `priest-send`.
## Run metrics — estimate vs actual

Every run measures itself and reports it in the final summary, and (if telemetry is opted in) as cross-run trends above.

### Estimate before execution

At the Phase-1 approval gate the plan carries an `## Estimate` of wall-clock time and **output** token usage, computed by `hooks/estimate.sh` from the scored tier/difficulty/risk, the Acceptance-Criteria count, and the blast-radius file count.

It is a simple tier-based heuristic, now **calibrated against measured actuals** rather than guessed — n=4 runs, fit 0.71x–1.25x, median 1.01x by the mean-of-middle convention and 0.845x by the lower-median convention `priest-crusher-stats` uses. But with 2 standard and 2 heavy runs and **zero** light-tier runs, **the light tier is extrapolated, not fitted.** Read it as a trend input, not a promise.

**It estimates output tokens only.** Measured `input` is ~1k per run and measured `cache_read` swings 189x–467x of output, so neither is predictable. The estimate-vs-actual comparison is therefore output-vs-output — comparing an estimate against the cache-inflated `tokens_total` is a unit error, and was one (66x–434x across the four measured runs) until this was corrected.

### Actual measurement

At handover, `hooks/token-usage.sh` sums `message.usage` from the session transcript(s) under `~/.claude/projects/<slug>/`, **run-scoped** by `--since <run-start>`. It sums across multiple transcripts, so a resumed, new-session, or post-compaction run isn't undercounted.

**Which `<slug>` — the CWD's is tried first, the main worktree's second.** The projects directory is named after the directory the *session* started in, but a run executes from its own linked worktree, so a slug derived from `$PWD` alone named a directory that was never created and the measurement returned `null` for the entire run. Both callers hit it, since neither passes an explicit path. The helper now tries the CWD's own slug first — unchanged, so a session genuinely started in that directory resolves exactly as before — and falls back to the **main worktree's** slug only when the CWD is a linked worktree of the same repo and its own directory is absent or empty. A candidate must hold at least one transcript to win, so an empty directory falls through instead of summing to `0`. The reach stops at the main worktree: never a sibling worktree, never a nested repo, because a wrong target would bill one run for another repo's tokens and nothing downstream could tell that figure from a correct one. Git reports paths with symlinks resolved while the slug is built from the logical path, so both forms are tried.

**Wall-clock is measured, not narrated.** It comes from the hook-stamped run clock: `hooks/stamp-run-clock.sh` writes `created_at`/`updated_at` from `date -u`, and `hooks/lib/run-clock.sh` derives the span. This replaced a figure computed from the model-written `state.history[].at` timestamps — the model has no clock, so those numbers were guesses.

A negative or over-12h span is **rejected to `null`**. A run paused overnight — forwarded questions, an awaiting-external handoff, a next-day resume — has a wall-clock that is not a meaningful "how long did this take", so it is excluded rather than reported. That's a deliberate accuracy-over-coverage trade: multi-day runs report no duration at all. A rejection stays distinguishable from an absent clock, which still falls back to the old history formula so runs predating this keep reporting.

**Caveat:** sub-agent sidechain tokens ARE counted — `token-usage.sh` reads `<session>/subagents/agent-*.jsonl` alongside the session transcript, and each emission carries a `counting_rule` naming which rule produced it (absent = an older, main-loop-only figure). What remains approximate is any concurrent unrelated work in the same session. A failed measurement is recorded as `null`, never a fabricated `0`.

**These three sections are local + telemetry only — they are not in the PR body.** `## Estimate vs actual`, `## Checks performed` and `## Quality signals` (and `## Test plan` with them) render into `.priest/priest-crusher/<branch>/CONTEXT.md` and into `state`, which is what the payload below reads. They are deliberately kept out of the PR because they measure *the run*, while a reviewer is deciding about *the change* — and because they are self-reported, so they are the part of a PR body a reader can least check and most reliably learns to skim. Trends across runs, not one run's figures, are where these numbers read as signal, and that is here rather than on a pull request.

### Estimate vs actual

`CONTEXT.md` carries an `## Estimate vs actual` table (estimated · actual · Δ · ratio) for time and **output** tokens. The measured grand total (`tokens_total`, cache_read-dominated) is listed for the record but carries **no ratio** — nothing estimates it.

### Checks manifest

`## Checks performed` enumerates *every* verification the run executed, each with a pass/fail/warn result: typecheck, lint, build, unit, e2e/playwright, each AC bound-check, the universal `hooks/checks.sh` hygiene checks (secret-scan, conflict-markers, debug-artifacts, large-files, test-integrity, diff-size, tests-added), and the Gate A/B findings.

`checks.sh` runs in self-verify, where a real secret or leftover conflict marker outside test/fixture paths fails the run. It runs **again at commit time**, inside `enforce-gates.sh` — the self-verify pass is model-invoked, so the commit-time pass is what stops a secret leak or a gutted test from landing *silently*. Clearing one requires writing a durable, diff-pinned, reviewable `gates.hygiene.acked[]` record that says so.

It is not a claim of completeness: the scanner is regex-based, so a credential shape it doesn't recognize still passes, and the ack itself is prose-trusted.

### Quality signals — not a score

`## Quality signals` is a panel: defects caught early vs. late, delivery reliability (estimate accuracy + loop count), scope discipline, completeness, and a maintainability read **reused from the code-review verdict** — with an explicit note of what a single run *cannot* measure (business impact, collaboration, long-term maintainability).

There is deliberately **no composite 0–100 score.** A single number invites optimizing to the metric and hides those blind spots. Quality is best read as *signals plus trends over time*, which is what the telemetry sections above provide.

---

The measurement helpers are pure, deterministic, and fail-open — they never break a run — and each has a focused test under `tests/`.
