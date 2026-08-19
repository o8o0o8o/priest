# Build plan — the retrospective (2i)

**DRAFT — for review.** Build order for [`RETROSPECTIVE.md`](RETROSPECTIVE.md).
Ordered by what unblocks what, not by ambition. Each step names an exit criterion
that is a *reading*, not a completed edit — "the code exists" is never an exit.

Read `RETROSPECTIVE.md` first; this file assumes its §1 measurement, its §5
context items and its §7 mechanism, and does not restate the argument for any of
them.

---

## Why this is a parallel track, not a ladder step

Same shape as the final review (`ROADMAP.md`, "Parallel track"), and it needs the
same justification, because `CLAUDE.md` gates "Step 2 onward" on Step 1's exit
criterion and that criterion is still unmet.

| | |
|---|---|
| Decides anything | no — reports a diagnosis after the run is over |
| Promotes a surface class | no — **R43** forbids it proposing one |
| Consumes the calibration corpus | no — writes no `decisions.jsonl` row (**R28** keeps that ledger blind; a retrospective is not) |
| Writes to the run | no — reads `STATE.json`, TRACE and 2h's verdict |
| Produces | a diagnosis a human reads, and evidence for a proposal to a *different* repo |

**It adds no deciding power**, which is what the gate protects. Steps R0–R3 below
are capture and instrument; R4 is a proposal to `auto-task-plugin` argued on its
own merits; R5 is a measurement. None of them changes a route.

The ladder is unchanged. Step 2 is still blocked on Step 1.

---

## R0 — 2i produces something · *blocks everything*

Today 2i is prose in `SKILL.md`. Make it emit.

- The 2h subagent's return gains a structured block: `work_type`, `loop_cause`,
  and `context_gaps` with the quoted finding each would have pre-empted
  (**R42**). No new agent — **R44** wants the work type from the pass that read
  the diff, and that pass already runs.
- Phase 3's report renders section 5 from that block joined to the envelope's
  round counts.
- `not-determinable` and `other` are wired as first-class values, not as
  fallbacks that print an empty section.

**Exit:** the next **three** dispatched runs each carry a non-null `work_type`
and a `loop_cause`, and any `not-determinable` names the field that was missing
(**R41**). Three runs is a smoke test of the mechanism, not evidence about the
corpus, and is labelled as one.

**Tests:** `tests/retro.test.sh` — a fixture per `loop_cause` value, both
directions; a fixture whose rounds carry counts and no prose must produce
`not-determinable`, and a fixture with a branch name that implies a work type but
a diff that does not must produce the diff's answer or `other` (**R44**'s
near-miss, and the one that matters).

---

## R1 — The rows persist · *depends on R0*

- `bin/priest-send`'s run envelope gains a nullable `retro` object holding the
  §6 fields. Additive; every existing envelope stays valid with `retro: null`.
- Local persistence alongside it, so a retrospective survives a run whose clone
  is later pruned. **Not** `decisions.jsonl`.
- Dashboard side: one nullable column group, no new table.

**Exit:** the three R0 runs have `retro` rows readable end to end, and
`tests/send.test.sh` passes with a pre-`retro` envelope fixture unchanged.

---

## R2 — `bin/priest-prior-art` · **BUILT**, exit criterion met

The one genuinely new reader. Read-only.

```
bin/priest-prior-art --repo <clone> --files <path>[,<path>…]
```

Globs `.auto-task/*/*/STATE.json` in the clone — archived and worktree copies
included — pulls `followups[]` and `gates.code_review.deferred[]`, extracts file
paths from the note prose by regex, and returns the entries keyed by path.

Two things it must do because the input is prose, not a schema:

- **Publish an extraction rate per repo** (**R39** shape). An entry whose path
  cannot be extracted is reported *unextracted*; it is never dropped, because a
  silently shrinking denominator is indistinguishable from a clean repo.
- **Be validated against a known case before it is trusted** (**R21**). The
  target is fixed in advance: run it over `monorepo` for
  `apps/sync/src/core/cdc/consumer.ts` and it must surface the parked epoch note
  from `fix/cdc-per-channel-resubscribe-liveness`. "The command ran without
  error" is not validation.

**Exit:** the `cdc` note is surfaced by the command, and the extraction rate is a
published number per repo rather than an assumption.

**Met.** `--repo ../monorepo --files apps/sync/src/core/cdc/consumer.ts` surfaces the
parked epoch note from `fix/cdc-per-channel-resubscribe-liveness` verbatim
(`drainPendingRecoveries' catch (consumer.ts:1526) delists the entity without
re-checking the transport epoch…`), alongside 21 others against that one file.

**The published rates, and they are the finding.** Two numbers per repo, because the
regex is generous and one would hide it — entries yielding a path-shaped token, and
entries yielding a token that names a file the repo actually tracks:

| repo | entries | token | resolvable | no path at all |
|---|---|---|---|---|
| `auto-task-plugin` | 147 | 83.0% | 67.3% | 25 |
| `monorepo` | 90 | 85.6% | 73.3% | 13 |
| `gym-tracker` | 71 | 50.7% | **43.7%** | 35 |
| `priest` | 12 | 75.0% | 58.3% | 3 |

`gym-tracker` is the number that matters: **fewer than half** its parked entries can
be keyed to a file at all. C1's usefulness is therefore repo-dependent, which is a
constraint on the R4 proposal rather than a defect in the reader — and it is exactly
what R39 exists to surface before anyone assumes a rate.

**Two things the build settled that the plan assumed away.** The plugin's enumerator
does **not** reach `.auto-task-archived/` (measured: 0 of the one archived run in
`gym-tracker`), so the glob is genuinely needed rather than belt-and-braces. And a
bare basename is **ambiguous**, not resolvable: `monorepo` holds three files named
`consumer.ts`, so 21 of the 22 hits above are marked ambiguous with the candidates
named. Promoting them would hand a planner a hazard from a different module and call
it prior art.

**Tests:** `tests/prior-art.test.sh` — a followup with a `path.ext:line`
reference, one with a bare path, one with no path at all (must count as
unextracted, not vanish), and one whose path resembles the query but is a
different file.

---

## R3 — The cell table becomes computable · *depends on R1*

`RETROSPECTIVE.md` §3 was computed by hand from a one-off jq sweep. Make it a
reading over stored rows.

- The `work_type × repo` table, statistic `required_after_r1` (§7.2), with **n
  printed beside every cell** and **no mean reported below n=5** (**R8**).
- Reported by `bin/priest-analyze` for one run and by a corpus-level flag for the
  aggregate.

**Exit:** the table reproduces from `retro` rows, and the cells that are
currently one-repo hypotheses print as hypotheses (**R12**).

---

## R4 — The proposal to `auto-task-plugin` · *depends on R2, not on R1/R3*

**This is the step that changes an outcome, and none of it is `priest` code.**

C1 belongs in the plugin's own Phase 1: `auto-task` reading its own
`.auto-task/` followups for the blast radius it just computed. Rule 0 clean, no
dependency on `priest` (non-negotiable #7), and delivered by **Route A**
(**R45**) rather than by a handover hint.

What `priest` contributes is the evidence: 354 parked entries across 50 runs, 0
reads, the `cdc` chain, and R2's demonstration that the read is mechanically
possible at the rate R2 measured. What it does not contribute is the
implementation, or an argument that the plugin should do this *for the
dispatcher*.

For C2–C5, 2i prints a paste-ready block and the human decides (**Route B**).

**Exit:** the proposal is filed against `auto-task-plugin` with its own merits
stated and its own evidence attached. Whether it is accepted is not this repo's
exit criterion, and must not be written as one.

---

## R5 — The falsification · *entry-gated, and the gate is time*

**Entry, all four:** R4 landed behind a flag · both arms inside **one** plugin
revision · **≥15 runs per arm** in a single `work_type` cell · R1 rows present
for all of them.

**Measure:** `required_after_r1`, within the cell, within the revision.

**The honest cost, restated so it is not rediscovered as a disappointment:** no
power calculation has been run and the variance does not invite one — 22 runs,
rounds spanning 1–12. At the observed rate of roughly 50 runs across 11 clones
over the corpus window, ≥15 per arm is a **quarter, not a week**.

**What falsifies it:** `required_after_r1` unchanged where C1 fired with the
prior-art block confirmed non-empty. `RETROSPECTIVE.md` §1 says what that would
mean — findings created by the *fixing* rather than missed in the *planning* are
untouched by any pre-run context, and the lever is inside the fix loop instead.
That outcome is reported, not re-explained.

---

## Never

- **2i never proposes a route change, a policy key or a loosened gate** (**R43**).
  A retrospective that has just explained ten rounds of rework is the most
  persuasive possible moment to argue for less gating, and it would be arguing
  from a process signal.
- **`priest` never injects the collected context into its own handover**
  (**R45**). Route C stays closed at every step above, including R4.
- **No step edits a run's files or `STATE.json`** — non-negotiable #3 is
  unaffected by any of this, and `bin/priest-prior-art` is read-only in the same
  sense `priest-pending` is.
- **No hook, ever.** R2 adds an executable to `PATH` and nothing else;
  `tests/no-silent-invocation.test.sh` is the check, not this bullet.

---

## Open questions

1. **Does `loop_cause` survive contact with a second labeller?** It is a
   judgment produced by one model reading one run. Nothing here measures whether
   two readers agree, and an unreliable cause field would make R3's table
   confident noise. The cheapest check is the same shape as `priest-label`:
   collect a human's cause on a handful of runs and compare. Not scheduled,
   because R0 must produce rows before there is anything to disagree about.
2. **Is `cli-text-pipeline` a work type or a repo?** n=7 over 2 clones, both of
   them ours. R3 answers it or keeps printing it as a hypothesis; no third
   option.
3. **Where does the paste-ready block for Route B actually live** so a human
   finds it a week later — the Phase 3 report only, or a file in the clone?
   Unresolved, and it decides whether C2–C5 are usable or merely printed.
