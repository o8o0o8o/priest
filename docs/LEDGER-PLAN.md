# LEDGER-PLAN — the build ladder

High-level steps only. **Why** each one exists is in
[`findings-ledger.html`](findings-ledger.html); **how** to build it is in
[`LEDGER-SPEC.md`](LEDGER-SPEC.md). This file is the order and the exit criteria,
nothing else.

Read the two rules that set the order before the steps:

- **The taxonomy is frozen before anything is collected.** A category added after
  collection starts can be retrofitted to make any pattern appear. That is why Step 1 is
  a table and some tests, not code.
- **Nothing is served before it can be measured.** Serving without a feedback path
  produces a store that rots invisibly behind a healthy-looking outcome.

---

| # | Step | Blocked on | Exit criterion |
|---|---|---|---|
| **0** | **Freeze the corpus** | — | ✅ **done** — 60 runs, sha256-verified, outside every repo |
| **1** | Freeze the taxonomy and routing table | 0 | **7** kinds and their phases committed as data, with a near-miss test per kind |
| **2** | Backfill from the frozen corpus | 1 | `entries.jsonl` + `raw.jsonl` built from 423 findings; funnel counts published |
| **3** | Health readings | 2 | `--health` reports anchor resolution, duplicates, age; baseline recorded |
| **4** | Serving + feedback in one step | 1, 2, 3 | a serving prints ≤3 tagged, scoped entries and the withheld count; every serving is recordable as acted / not-useful / already-fixed. **Caller supplies the file list** — see spec §4.3 |
| **5** | Propose `findings.jsonl` to the plugin | 1 | proposal opened on the plugin's own merits; **start in parallel with 2–4** |
| **6** | Delivery beyond plan time | 4, 5 | a phase other than plan receives its tagged entries via `UserPromptSubmit` |
| **7** | Correct the routing table from measurement | 4 + volume | not-useful rate reported per `(kind, phase)`; at least one cell changed or confirmed on evidence |

---

## Step 0 — Freeze the corpus ✅

Done. `~/.claude/priest/corpus/` holds 60 verbatim `STATE.json` copies and an index
(seq, repo, branch, phase, branch-tip epoch, source path, sha256), outside every
repository so no `auto-task-gc` run can reach it.

Two findings from doing it: one run's branch ref is already gone, and the corpus is 12
repos rather than 13 — a path-stripping rule that handled `.auto-task/` and not
`.auto-task-archived/`.

## Step 1 — Freeze the taxonomy and routing table

Seven kinds — `defect`, `doc-drift`, `test-gap`, `perf`, `hazard`, `security`, `drift` —
and the phases each is served at. Committed as data, not prose, so a change is a diff.

Revised from an earlier five after classifying the real corpus: `perf` (23) and `doc-drift`
(33) had nowhere to go, `security` needed to rank above `defect` under a cap, and
`convention` was dropped for having no observed population. See spec §3.1.

No code beyond the table and its tests. An eighth kind requires a near-miss fixture
arguing for it.

**Exit:** the table is committed, and each kind has one fixture that matches it and one
near-miss that must not. The near-miss is the test that matters.

## Step 2 — Backfill from the frozen corpus

One-time. Read the 60 frozen state files, distil each finding once, anchor it, tag it,
append to `entries.jsonl` with its evidence in `raw.jsonl`.

This is the only harvest that ever runs. Continuous collection is Step 5's job.

**Exit:** the store exists and its funnel is published — how many findings in, how many
named a path, how many anchored exactly, how many refused. Refused entries are counted,
never silently dropped.

## Step 3 — Health readings

Before anything is served, the store must be able to report its own condition: anchor
resolution rate, duplicate rate, age distribution against the decay curve.

**Exit:** `--health` runs against the backfilled store and its numbers are recorded as
the baseline. A later reading is only meaningful against this one.

## Step 4 — Serving and feedback, together

Deliberately one step. A serving path without a feedback path is how a store becomes
unmeasurable, and the primary metric works from the first served item.

Repoint `priest-prior-art` at the ledger. Filter by tag, scope and blast radius; cap the
output; print what was withheld and the health readings alongside.

**Exit:** a serving shows ≤3 entries with the withheld count, and each shown entry can be
marked acted / not-useful / already-fixed.

## Step 5 — Propose `findings.jsonl` to the plugin

The write side. Argued entirely on the plugin's own merits: its outcome ledger already
records how many findings a run parked and discards which. Same `Stop` hook, same
clone-wide path, same opt-in gate, same fail-open policy.

Long-lead, because it is a change to a sibling repo. **Start it alongside Steps 2–4** —
the backfill gives the read side something to work against while this lands.

**Exit:** the proposal is opened. Acceptance is not ours to schedule.

## Step 6 — Delivery beyond plan time

Until this exists, plan is the only reachable moment and the routing table's `when` does
no work. Follow `inject-history-reminder.sh`: opt-in, settings-gated, off by default,
stdout injected into context.

**Exit:** a non-plan phase receives its tagged entries, and the opt-in default is off.

## Step 7 — Correct the routing table

The table is a first cut. Nothing in the research says a test-gap is best surfaced at
plan rather than verify. The not-useful rate per `(kind, phase)` cell is what corrects it.

**Exit:** the breakdown is reported, and at least one cell is changed or explicitly
confirmed against evidence. A table never revisited has become folklore.

---

## Not on this ladder

- **Anything that decides.** No finding routes, approves or blocks. The ledger is advisory
  by construction, because priest ships no hook and prose carries no compliance guarantee.
- **Cross-user sharing.** Path-keyed knowledge does not travel; the store ships empty.
- **Self-modification.** Changing behaviour from outcomes is roadmap `A4` and gated on
  evidence this system does not yet have.
- **A backlog UI.** If one is built it is for us, and must be labelled that way.

## Stop conditions

Stop and reconsider rather than pressing on if any of these appear:

- Step 2's funnel refuses more than it stores, and the refusals are not explicable.
- Step 3's baseline anchor-resolution rate is below roughly half.
- Step 4's not-useful rate exceeds 25% once there are enough judged items to mean
  anything — that is the retire threshold, and it applies to us too.
- Step 7 cannot be run because nothing was ever judged. An unjudged store is not a
  measured one.
