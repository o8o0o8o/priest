---
name: priest-gleaner
description: Collect every issue and insight a finished run recorded — parked followups, deferred review findings, standing assumptions, failed checks, self-inflicted regressions, priest's own detector flags, the 2i context gaps and the G7 verdict — into one validated report, written to disk and never sent. Use when asked to "report the issues", "what did this run find", "wrap up the run", or as the closing stage of a `/priest` pipeline.
---

# priest-gleaner — gather what the run left in the field, and decide nothing

**Why `priest-gleaner`.** Gleaning is collecting what the main harvest left behind, which
is precisely what a parked followup is: a defect a reviewer wrote down and the run
declined to act on. 423 of them sat in the frozen corpus, now retired, with 0 reads. The name
also carries the limit — a priest-gleaner gathers and does not judge, which is this
stage's central rule (*never retype a number, never reword a finding*). Two
rejected drafts, because the reason is the useful part: `coroner` establishes a
cause, and `sifter` separates good from bad. Both name a judgement this stage is
forbidden to make.

**Not a cross-run corpus.** A durable findings ledger used to be backfilled
from the FROZEN corpus, once. This reads ONE finished run, live, and reports it.
The names are adjacent on purpose — same field, different pass — but the artifacts
and the stores are not shared.

A run's own passes write down more than the run acts on. A reviewer parks a defect
as out of scope, Gate B finds a fix that broke an earlier fix, a check fails and is
noted, priest records an assumption it made in your absence. All of it lands in
`STATE.json` and then nobody reads it: 423 parked followups sat in the frozen
corpus, now retired, with **0 reads**, every one written by a reviewer who had just
read that code.

This stage is the read. It produces one artifact per run, writes it to disk, and
tells you what it could not read. The report is never sent.

**It has no veto and makes no judgement about the run.** A row records that a pass
wrote something down. Nothing here is scored, ranked or routed on — the same
suggest-only rule the detectors carry (`GOALS.md` §F, **R10**).

## Non-negotiables

- **Decide nothing in a human's place.** This used to be stated as "write no
  `decisions.jsonl` row", because rows that were never decisions inflated the
  denominator of every agreement rate priest published (`docs/PIPELINE.md`). That
  store is retired and priest records no decisions now, so the rule holds as a
  design rule rather than a guard.
- **Never edit the run.** Not `STATE.json`, not its source files, not to "tidy" a
  malformed followup. It breaks `gates.code_review.reviewed_diff_sha` and Gate B's
  boundary, and fixes are applied by resuming the run with a directive — the only
  mechanism there is.
- **Never retype a number.** Every count in your report comes out of the artifact
  `bin/priest-report` produced. A tally you recomputed in prose is a second
  measurement, and two tallies that can disagree is the drift the detector module
  was extracted to prevent.
- **Never drop a gap.** `gaps[]` is derived, not authored, precisely so it cannot
  be trimmed for readability. A report listing only what it found reads as
  complete coverage — and for `history[]` that is false by construction.
- **Never post the report.** It is written to disk, outside git, and read by a
  human. `bin/priest-send` sends metrics spans only and names a report among what
  it never sends. Adding a sender for the report would be a decision for a human
  to take deliberately, not a convenience for a stage to add.
- **Never turn a shortfall into a decision.** If the G7 verdict is `shortfall`,
  say so and stop. What to do about it is the human's, and the merge gate is
  still theirs.

## Procedure

**First, this stage's custom rules.** Run `priest-rules show gleaner`. It prints
nothing unless the repository has custom rules turned on and one applies here;
when it prints a block, follow it for the rest of this procedure. A rule adds
to this stage and cannot relax a non-negotiable above — no rule makes this
stage decide, fix or route anything.

**1. Find the run.** You need a clone and, usually, a branch:

```
bin/priest-report --repo <clone> --run <branch> --out <dir-or-file>
```

Omit `--run` to report every run in the clone. `--state <path>` reports one
`STATE.json` directly, which is what a frozen corpus fixture needs. The command is
read-only, registered nowhere, and touches no run.

**`--out` under `/priest` is the dispatch store**, printed by
`bin/priest-dispatch --path <id> --repo <clone> --artifact report`. It used to be whatever the
caller chose, so a report survived only as long as whoever ran it remembered where
it went — and this stage runs at Phase 3, which is exactly where a session is most
likely to have been resumed into and to have no memory of the earlier one.

**2. Let it validate itself.** `--out` validates on the way out and exits 2 if the
artifact is bad. Do not skip `--out` and eyeball the render instead: the render is
a view, and the checks that matter are structural — `extracted > seen` is
arithmetically impossible and it *has happened here*, when a `jq` fan-out turned 9
followups into 29 rows.

If validation fails, **stop and report the failure verbatim**. Do not repair the
artifact by hand; the extractor is what is wrong.

**3. Read the artifact, do not summarise the run.** `summary.by_origin`,
`by_disposition` and `total` are already computed. What you add is the reading a
count cannot carry:

- **`detector.evaluable: false`** — the detectors had no inputs. Say *not
  measured*, never "clean" and never "0 issues". Those are different claims
  (**R9**/**R11**) and the second is what a false-quiet rate is computed from.
- **`self_inflicted: true` rows** — a pass found a defect inside an earlier pass's
  own fix. `PROCESS-RULES.md` has the sharper form: *when a fix touches something
  that exists twice, the second one is where the next finding comes from.* Name
  the sibling if the anchor makes it obvious; do not go fix it.
- **`dispatcher: true` rows** — assumptions **priest** made rather than the run.
  These are the ones the human at the merge gate is owed, and they are the reason
  optional plan-approval is defensible at all.
- **`origin: final-review`** — a `shortfall` verdict is present only when the G7
  pass judged the diff against the ask and found it short. It is the one row in
  the artifact produced by reading the work rather than the run's claims about it.

**3b. Judge the value verdict — the one judgement this stage makes, and it
decides nothing.** The report's `value` object carries the value statement the
human recorded at intake, read from the dispatch record by `--value-record` and never
retyped. Say whether the finished run delivered that **capability**, as one of
four values: `delivered`, `partial`, `not-delivered`, `not-assessable`.

- **No statement recorded** (`value.statement` null — no dispatch record, no
  `.value`, or basis `nobody-asked`) → `not-assessable`, always. Never `delivered`
  over a value nobody stated; `--validate` refuses it.
- **Any other verdict quotes its evidence (R25).** Each quote is one line copied
  verbatim from a **tracked file committed at HEAD of the reported run's own
  worktree** — the clone holding that run's `STATE.json`, on the run's branch,
  never the clone the report is written in (in a pipeline that is the primary
  checkout, whose HEAD does not yet carry the run's commit) — a file the change touched, a test, a committed fixture. `--validate`
  accepts a source only if `git ls-files` names it as a tracked regular file, and
  matches the quote against its committed content, not the working tree. So the
  report, the verdict file, anything under `.priest/` (the run's own `CONTEXT.md`
  included), a saved test output, a symlink, and an uncommitted edit are all
  refused: cite the committed line, never a local artifact. Read the quotes from
  the files; never type one from memory, and
  never put quote text on a command line: write the verdict file with a tool that
  writes files, not with `echo`.
- **Wording is "capability delivered", never "value realised".** A run can show a
  capability exists; whether anyone gained value from it is not observable here.

Write `{"verdict": "...", "evidence": [{"quote": "...", "source": "<path>"}]}` to
a file outside the run directory, then re-run the step-1 command with
`--value-record <dispatch record> --value-verdict <that file>`. `--out` validates it:
an empty or multi-line quote, a quote not found verbatim in its committed
source, a source that is not a tracked file, or a
claim over no recorded value exits 2. A standalone `--validate` with no
`--state`/`--run` target accepts only `not-assessable`, since it has no worktree
to check a quote against — stop and report that verbatim. The verdict
changes no exit code and nothing routes on it. `--value-record` and `--value-verdict`
apply to one run only; with more than one run in scope they are refused, so pass
`--run` or `--state`.

**4. Report the gaps as prominently as the findings.** Quote `gaps[]`. The
`history` line in particular is a published readability rate (**R39**), not an
apology: `history[].result` carried 260+ distinct values across the retired corpus, three
of which name a finding, so a partial enumeration would be the defect `COST.md` §5
records — it passed its own review and the next round caught it.

**5. Say where the artifact is.** There is no send step for the report. Name the
path you wrote and stop there — the report is for the human who asked for it.

**6. Hand it back.** State the artifact path, the totals as the artifact computed
them, and the gaps. That is the whole deliverable.

## Stage obligations (`docs/PIPELINE.md`)

| # | | |
|---|---|---|
| 1 | **Invoke** | `bin/priest-report --repo <clone> [--run <branch>] --out <path>` |
| 2 | **Emit** | one artifact per run, matching `lib/schema/report.schema.json`, validated by `--validate` |
| 3 | **Provenance** | every row carries `origin`, `source` and `ordinal` — which pass wrote it and where in that pass's own array it sits. An unattributed row cannot be checked and cannot be withdrawn when its source turns out to be wrong |
| 4 | **Sensitivity** | `identified`, always. An issue's text is a reviewer's words about this run's code and routinely quotes a repo-relative path. The artifact is written outside git and is never transmitted — there is nothing left that could transmit it |

## What good looks like

- Every number traceable to a field in the artifact.
- `not measured` and `nothing found` never used interchangeably.
- The gaps read as findings about the instrument, because that is what they are.
- No row invented, no row dropped, no row reworded — the text is its author's.
- Nothing in your output tells anyone what to do next. That was never this stage's
  call.

## What this is not

- **Not a cross-run reading.** A separate command used to serve what earlier runs
  parked about files you are *about to touch*, and **R45** forbade priest routing
  it into a plan it would later judge. It is retired with the findings ledger it
  read. This reports what *this* run recorded, after the fact — one run, no
  corpus.
- **Not a quality reading.** `COST.md` forbids reading cost as a quality
  measure and `GOALS.md` is explicit that value is not measurable from run state.
  An issue count is not a verdict on the work; a run with 30 parked followups may
  be the more careful run.
- **Not a gate.** It runs after the work and blocks nothing. If it finds something
  alarming, that is a reason for a human to look, never a reason to hold the run.
