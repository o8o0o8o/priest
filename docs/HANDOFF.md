# Handoff Envelope Specification

Every stage in the priest pipeline (priest-lurker → priest-ripper → priest-crusher) passes control and artifacts to the next via a **handoff envelope**. This document specifies what travels between stages, how readability is attested, and what metrics are tracked.

**Status — produced, and the corpus starts empty.** `bin/priest-handoff --record`
is the writer this spec went without: three *readers* (`bin/priest-census`,
`bin/priest-inquest`, `bin/priest-purge`) had been reading a file nothing appended
to. `skills/priest/SKILL.md` now calls it at each of the three transitions —
after `priest-lurker`, after `priest-ripper`, and after a run reaches `done`.

**A writer is not a corpus, and the difference matters for every number below.**
Rows accumulate one dispatched run at a time from here; until they do, every
reader still reports an absence, and that absence is still **not a zero**
(**R9**/**R11**). Nothing below has been measured against real data yet — check
`bin/priest-handoff --validate` for the row count before quoting any reading here,
and report `n=0` as `n=0`.

**The writer derives rather than declares, which is the one design decision worth
carrying forward.** The spec's original plan was for `SKILL.md` to append the row
directly. That is the shape that already failed one artifact over: nothing writes
`STATE.json` either — its shape is prose a model follows — and the corpus that
produced left the convergence detector unable to evaluate a single round. So the
profile, the counts, the tier split and `readable` are all read out of the artifact
by the command, and `readable` is attested by parsing the file rather than by the
caller promising it parsed. What a caller passes is only what no file can know: the
transition, and the cost.

**Load-bearing for row shape.** This spec is still the source of truth for what a
row must contain — the readers, `lib/schema/handoff.schema.json` and the writer were
all written from it, and `tests/handoff.test.sh` holds them to it.

Note on naming: `census`, `sustain`, `inquest` and `purge` are `bin/priest-*`
commands, not skills. `skills/` holds seven — `priest`, `priest-resume`, `priest-gc`, `priest-lurker`,
`priest-ripper`, `priest-gleaner` and `priest-settings`.

---

## 1. General Handoff Structure

Every handoff is one row in `handoff.jsonl`:

```json
{
  "schema": 1,
  "at": "2026-08-27T14:32:15Z",
  "run_id": "fix/auth-bug",
  "profile": "staging-a",
  "stage_from": "priest-lurker",
  "stage_to": "priest-ripper",
  "artifact_type": "context-bundle",
  "artifact_ref": "/path/to/context-bundle.json",
  "readable": true,
  "cost_tokens": 12400,
  "cost_tokens_breakdown": {
    "input": 2100,
    "cache_read": 0,
    "output": 10300
  },
  "cost_wall_clock_seconds": 42,
  "metadata": {
    "sources_checked": 7,
    "findings_count": 14,
    "gaps_count": 3,
    "readability_note": null
  }
}
```

**Required fields (all rows):**

| Field | Type | Meaning |
|-------|------|---------|
| `schema` | integer | Version `1`. Bump on any breaking shape change. |
| `at` | ISO 8601 datetime | When this handoff occurred. |
| `run_id` | string | The run's branch name (stable run identity). |
| `profile` | string | User profile this ran under. Matches context-bundle profile. |
| `stage_from` | enum | Source stage: `priest-lurker`, `priest-ripper`, `priest-crusher`. |
| `stage_to` | enum | Target stage: `priest-ripper`, `priest-crusher`, `done`. |
| `artifact_type` | string | Type of artifact being passed (see §2). |
| `artifact_ref` | string | Path to artifact (or ID if not a file). |
| `readable` | boolean | **Attestation:** Can the next stage parse this artifact? Must be `true` or the row is inquest-failing. |
| `cost_tokens` | integer / null | Total tokens consumed by this stage. `null` if unmeasured. |
| `cost_wall_clock_seconds` | integer / null | Wall-clock execution time. `null` if unmeasured. |
| `metadata` | object | Stage-specific annotations (optional, but highly recommended). |

**Optional fields:**

| Field | Type | Meaning |
|-------|------|---------|
| `cost_tokens_breakdown` | object | `{input, cache_read, output}` if available. |
| `readability_note` | string / null | Explanation if `readable: false`. |

### Every counter on this row is a diagnostic, and the label is load-bearing

`metadata` carries most of the numbers a reader would reach for first — `task_count`,
`commits_count`, `diff_lines_*`, `iterations.fix_loops`, `iterations.review_rounds`,
`gates_passed`, `test_results`, `ac_results`. **Every one of those is on
[`USE-CASES.md`](USE-CASES.md) §2.1's disqualified list**, for the reason §2.1 gives:
each moves in the flattering direction when autonomy rises, so a quality claim built
on them is Goodhart's law with a schema.

They are recorded for two things and no third. **Debugging a transition** — which
stage produced an artifact the next one could not read, and what it thought it was
handing over. And **telling an absence from a zero** (**R9**/**R11**): a row that
records `fix_loops: 0` says the loop ran zero times, where a missing row says nobody
measured, and those are different facts about the pipeline.

So: **no command may derive a quality reading from this row, and none does.** The four
survivor signals are §2.2's, they are collected by `bin/priest-rework` (Q1),
`bin/priest-reversal` (Q2), `bin/priest-final-review --tally` (Q3) and
`bin/priest-void-floor` (Q4), and not one of them reads `handoff.jsonl`. If that ever
stops being true, this paragraph is the thing that was violated.

**This is why the field count is not itself the finding.** A row carries ~50 declared
fields against readers that only validate the chain (`bin/priest-inquest`) and count it
(`bin/priest-census`). That looked like specification without a consumer; it is a
diagnostic set, and the honest fix was to say so rather than to trim it to whatever a
quality reader would have wanted — because a quality reader is exactly what must not
be written against these fields.

---

## 2. Artifact Types & Transitions

### 2.1 Lurker → Ripper: `context-bundle`

**What Lurker receives:**
- Task description (string)
- Profile ID
- Optional prior-art references (from priest-lurker-prior-art)

**What Lurker produces:**
- One `context-bundle.json` per task per profile

**Readability check (priest-lurker → priest-ripper):**
```bash
jq -e '.schema_version == 1 and .profile and .task and .findings and (.findings | all(.id; .source_id and .claim and .provenance))' context-bundle.json
```

**Metadata (priest-ripper reads):**
```json
{
  "sources_checked": 7,
  "sources_reached": 6,
  "sources_empty": 1,
  "findings_count": 14,
  "findings_quoted": 12,
  "findings_inferred": 2,
  "gaps_count": 3,
  "sensitivity": "identified"
}
```

---

### 2.2 Ripper → Crusher: `decomposition`

**What Ripper receives:**
- Context bundle (or `null` if ripped without context)
- Task description
- Estimated tier and risk from priest-crusher's prior phase

**What Ripper produces:**
- One `decomposition.json` per task

**Readability check (priest-ripper → priest-crusher):**
```bash
jq -e '.schema_version == 1 and .task and .tasks and (.tasks | all(.id; .title and .tier and .acceptance and (.acceptance | length > 0)))' decomposition.json
```

**Metadata (priest-crusher reads):**
```json
{
  "task_count": 5,
  "task_tiers": {
    "light": 2,
    "standard": 2,
    "heavy": 1
  },
  "coverage_claim": "complete",
  "unaddressed_count": 0,
  "rejected_splits_count": 3,
  "context_bundle_ref": "/path/to/context-bundle.json"
}
```

---

### 2.3 Crusher → Done: `diff`

**What Crusher receives:**
- One decomposed child task per priest-crusher run (or full task if not decomposed)
- Acceptance criteria per task
- Base commit

**What Crusher produces:**
- Git diff (or series of commits)
- `STATE.json` (terminal)
- `TRACE.md` (terminal)

**Readability check (priest-crusher → done):**
```bash
git diff --check HEAD~1.. 2>/dev/null && \
  jq -e '.phase == "done" and .expected_next_action == null' STATE.json
```

**Metadata (post-run metrics):**
```json
{
  "phase": "done",
  "terminal_state": "passed",
  "commits_count": 3,
  "diff_lines_added": 180,
  "diff_lines_removed": 24,
  "diff_lines_changed": 204,
  "test_results": "pass",
  "ac_results": {
    "ac_count": 4,
    "ac_passed": 4,
    "ac_failed": 0
  },
  "iterations": {
    "fix_loops": 2,
    "review_rounds": 1
  },
  "gates_passed": ["self_verify", "gate_a", "code_review", "gate_b"]
}
```

---

## 3. Handoff Failure Modes

When `readable: false`:

| Cause | Resolution | Who fixes? |
|-------|-----------|-----------|
| Schema version mismatch | Retry artifact production at newer schema | Source stage (or via `priest:amend` if data is recoverable) |
| Invalid JSON | Re-run source stage | Source stage |
| Missing required fields | Re-run source stage | Source stage |
| Artifact not found at `artifact_ref` | Investigate orphaned artifact | Operator (review logs) or `bin/priest-inquest` |
| Parse error in target stage | Check target-stage readability function | Target stage engineer |

**Inquest detection:**
- `bin/priest-inquest` reads every handoff row and validates that:
  - `readable: true` for all rows in a run's chain
  - `artifact_ref` points to an existing, readable file
  - Source/target stage match a valid transition
  - Metadata is non-empty (warning if empty, not a failure)

---

## 4. Cost Accounting

**Per-stage, always:**

| Field | When populated | When null |
|-------|---|---|
| `cost_tokens` | Measurable (agent ran to completion) | Timeout, API error, unmeasured |
| `cost_wall_clock_seconds` | Measurable (stage started and completed) | Stage never started, or time unmeasured |
| `cost_tokens_breakdown.input` | When input tokens are distinct from cache | Cache-dominant or unmeasured |
| `cost_tokens_breakdown.cache_read` | When cache reads occurred | No cache, or unmeasured |
| `cost_tokens_breakdown.output` | When output tokens are distinct from input | Unmeasured |

**Census (`bin/priest-census`) uses:**
```
total_tokens = SUM(handoff[*].cost_tokens where cost_tokens != null)
total_wall_clock = SUM(handoff[*].cost_wall_clock_seconds where cost_wall_clock_seconds != null)
cost_per_stage = GROUP_BY(stage_from).SUM(cost_tokens)
```

**Broken-out cost never reaches `priest:send` envelope** — cost is observed history, not a quality signal. [`USE-CASES.md`](USE-CASES.md) §2.1 disqualifies `actuals.tokens_*` and `duration_min` as quality measures, and [`COST.md`](COST.md) forbids reading cost as worth (**R10**). (This line cited `CLAUDE.md §2.1`, which has no §2.1 — the rule has always lived in `USE-CASES.md`.)

---

## 5. Handoff Chain Validation

A run's complete handoff chain looks like:

```
task input
   ↓ (priest-lurker → priest-ripper)
context-bundle.json
   ↓ (priest-ripper → priest-crusher)
decomposition.json (×N child tasks)
   ↓ (priest-crusher → done)
STATE.json (terminal)
```

**Inquest checks:**

1. **Chain continuity** — every row's `stage_to` matches the next row's `stage_from`
2. **No orphans** — every `artifact_ref` exists and is readable
3. **Version consistency** — all artifacts of the same type have the same schema version
4. **Metadata presence** — each stage provides its promised metadata
5. **Cost accounting** — no negative tokens or durations, no runaway outliers

---

## 6. Manual Audit

**To read a run's handoff chain:**

```bash
jq --slurpfile handoff_rows /path/to/handoff.jsonl \
  'map(select(.run_id == "fix/auth-bug")) | sort_by(.at)' \
  handoff_rows
```

**To validate readability:**

```bash
jq -r '.[] | "\(.stage_from) → \(.stage_to): \(.readable)"' handoff.jsonl | sort | uniq -c
```

**To detect orphaned artifacts:**

```bash
jq -r '.artifact_ref' handoff.jsonl | while read f; do
  [ -f "$f" ] || echo "ORPHAN: $f"
done
```

---

## 7. Examples

### Example 1: Clean Lurker → Ripper Handoff

```json
{
  "schema": 1,
  "at": "2026-08-27T14:32:15Z",
  "run_id": "fix/auth-bug",
  "profile": "staging-a",
  "stage_from": "priest-lurker",
  "stage_to": "priest-ripper",
  "artifact_type": "context-bundle",
  "artifact_ref": "/home/user/.clerk/priest/runs/fix-auth-bug/context.json",
  "readable": true,
  "cost_tokens": 12400,
  "cost_tokens_breakdown": {
    "input": 2100,
    "cache_read": 0,
    "output": 10300
  },
  "cost_wall_clock_seconds": 42,
  "metadata": {
    "sources_checked": 7,
    "sources_reached": 6,
    "findings_count": 14,
    "gaps_count": 3,
    "sensitivity": "identified"
  }
}
```

### Example 2: Readable Attestation Failure

```json
{
  "schema": 1,
  "at": "2026-08-27T14:35:02Z",
  "run_id": "feature/new-api",
  "profile": "prod-b",
  "stage_from": "priest-ripper",
  "stage_to": "priest-crusher",
  "artifact_type": "decomposition",
  "artifact_ref": "/home/user/.clerk/priest/runs/feature-new-api/decomp.json",
  "readable": false,
  "cost_tokens": 8900,
  "cost_wall_clock_seconds": 31,
  "readability_note": "Schema version 2 found; priest-ripper produced schema v1. Re-run priest-ripper.",
  "metadata": {
    "task_count": 0,
    "coverage_claim": null,
    "rejected_splits_count": null
  }
}
```

---

## 8. Future Extensions

Out of scope until the writer above exists — a second store is not worth
specifying while the first one has no producer:

- **Stage logs** — append rows to `stage-logs.jsonl` (one per log entry per stage)
- **Artifact lifecycle** — registry in `artifacts/MANIFEST.jsonl` (tracks creation, reads, archival)
- **Handoff timeline** — visualization tool reading this file to detect bottlenecks

