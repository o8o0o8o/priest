# COST — where a run's time and tokens actually go, and what is worth changing

**Read on demand.** Not loaded at session start, and not a rule file: nothing here
binds behaviour. It is a *reading*, with the same discipline the other readings
carry — n stated beside every number, no statistic below n=5 (**R8**), and an
absence counted rather than read as a zero (**R9**/**R11**).

## The admission bar, and what this file is not

**Cost is not quality, and this file may never be read as a quality signal.**
`USE-CASES.md` §2.1 disqualifies `actuals.tokens_*` as a quality measure outright,
and **R10** requires diff-derived ratios to be rendered undirected. A run at 3× its
estimate is not a worse run; it is a run whose estimate was low. A small diff is not
a worse diff. Everything below is about *where the spend went*, never about whether
the spend bought anything.

**One run is a hypothesis (R12).** The breakdown in §1 is a single dispatched run.
It is recorded because a per-spawn token accounting had never been written down
before, not because n=1 supports a trend.

---

## 1. Where the spend went — one HEAVY run, measured

Run: the A3 quality-instrument build (`feat/quality-instrument-q3-q4`, HEAVY, D=7 R=1),
14 files, +1731/−10, terminal and released as v0.11.0.

| | Estimate | Actual | Ratio |
|---|---|---|---|
| Duration | 221 min | **159 min** | 0.72 |
| Output tokens | 826,000 | **587,355** | 0.71 |

Output-vs-output deliberately. `tokens_total` for this run is **224.9M**, of which
**220.8M is `cache_read`** — comparing the two `tokens_total`-shaped numbers is a
unit error worth two to three orders of magnitude, which is why `estimate.sh` emits
an output figure only.

**Main-loop spend by skill:**

| Bucket | Output tokens |
|---|---|
| `base` — the orchestrator's own context | 250,193 |
| `auto-task-implement` | 180,958 |
| `auto-task` | 109,402 |
| `auto-task-docs` | 24,212 |
| `priest` | 22,590 |

**Subagents were the larger half and were not in that table at all: ≈911,000 tokens
across 14 spawns.** That is the headline finding. A run's cost is dominated by the
passes it spawns, and the main loop's own figure understates the total by roughly
1.5×. Counting only `actuals` reads a run as cheaper than it was.

| Pass | Spawns | Note |
|---|---|---|
| Phase-1 critique | 2 | round 2 returned `No issues found.` |
| Gate A | 2 | first found 12/13, second 13/13 |
| Phase-4 review | 6 | `reopened` 0, 0, 1, 0, 0, 0 — all `via: subagent` |
| Gate B | 4 | `main` reopened 2, 1, 0; plus one `regate:docs` |
| G7 final review | 1 | verdict `delivers` |

## 2. The avoidable third

**Five of the fourteen spawns existed only because two fixes were half-applied.**

- Phase-4 round 3 found the `--repo` half of a fix whose `--corpus` half was done.
- Gate B pass 2 found the `--json` half of a fix whose renderer half was done.

Each cost its own finding pass *and* the re-review pass that followed it. Removing
both at write time removes rounds 3–6 and Gate B passes 2–3: **≈330,000 tokens and
50–60 minutes of a 159-minute run.**

**The countermeasure is already written down and costs one `grep`.**
`PROCESS-RULES.md`: *when a fix touches something that exists twice — two output
modes, two input paths, two copies of a rule — the second one is where the next
finding comes from.* This run is where that sharper form came from, and it is the
highest-leverage item on this page precisely because it needs no new tooling.

A sixth defect belongs here too, and it is the cheapest of all to avoid: a fix was
written for a cause that was **never reproduced** — the empty output being diagnosed
came from the inspection command's own `grep` filter, not from the code. See
`PITFALLS.md`, "filtering a test's output can hide the lines you are inspecting".

## 3. Two mechanical costs, no judgment required

1. **Complex shell commands rejected under worktree isolation** — roughly seven, each
   forcing a scratch-script detour and turning one tool call into two or three. Write
   a script first for anything carrying `&&`, `;`, a loop or a redirect chain.
2. **`base` at 250k is the largest single main-loop bucket**, mostly the plugin's
   MANDATORY-READ references (546 + 391 + 397 lines). Part was read twice, because
   large `Bash` output is persisted to a file and then re-fetched. Read long
   references with `Read` and an offset rather than paging them through `Bash`.

## 4. Quality — the instrument exists; the constraint is supply

The A3 build means Q1, Q3 and Q4 are now commands with baselines. What is missing is
not accuracy. It is rows.

**`priest-estimator` cannot calibrate anything yet**, and it says so rather than
printing a mean:

```
── output tokens — 3 of 7 runs carry both an estimate and an actual
     no statistic: n=3, below the n>=5 floor (R8)
── duration (min) — 2 of 7 runs carry both an estimate and an actual
     no statistic: n=2, below the n>=5 floor (R8)
     excluded (counted, never filtered away — R9/R11)
       4 run(s) wrote no actual — not terminal, or the figure was never written
```

**The blocker is that most runs never record their own cost — 4 of 7.** Two more
terminal runs that write `actuals` takes duration to n=5 and produces the first real
calibration reading. Whether the estimator is *good* is not yet answerable, and
nothing on this page claims it is.

**Step 1's gate is the same shape.** `priest-shadow --stats` at v0.11.0: **15
decisions, 7 surface classes, agreement 6/7 (85%)**, against a criterion of ≥20
across ≥3 classes with human answers recorded. Five more decisions clears the gate
that blocks Steps 2–5 *and* A4 — and only dispatched runs produce them, because
`priest-shadow` writes `snapshot: null` and **R28** makes an unsnapshotted row
unscorable. Polling cannot close it. Q3's corpus (n=1) has the identical shape.

## 5. Two defects with evidence, both small

- **`dispatcher-only`** — the classifier misroutes a Gate-B reopen as
  `docs-ask`/`policy`: no clause fires on a *first* `self_inflicted` pass, so the
  surface falls through to the Phase-5 procedural branch. It is already visible in
  the corpus — `--stats` shows `docs-ask: 1 (escalate)`, which is that misroute
  sitting in the calibration data as a mislabelled row. Prevents: reading a push
  policy while a code-quality surface is live.
- **`plugin-improvement`** — `priest-contract-drift`'s sibling-plugin assertion
  silently skips in a git worktree, because it resolves `../auto-task-plugin` from
  the repo root. Every auto-task run lives in a worktree, so that claim is
  effectively unverified for all of them. Prevents: a drift check reporting clean on
  something it never tested.

## 6. Ranked, with the reason each is ranked there

1. **Apply the sibling-grep rule.** Free, already written down, and it was a third of
   this run's cost.
2. **Fix the classifier misroute.** Small, evidenced, and it is currently putting a
   mislabelled row into the corpus that Step 1's agreement rate is computed from.
3. **Diagnose why 4 of 7 runs wrote no actual.** Deliberately *third*, and
   deliberately a diagnosis rather than a patch — guessing at the cause is how this
   run produced its half-applied fixes.
4. **Drive runs.** The only thing that moves Step 1's 15→20, the estimator's n, and
   Q3's corpus. Nothing else on this list unblocks the ladder.

## Not checked

- Whether any of §1's proportions hold on a second run. n=1.
- Whether the 14 spawns were the *right* 14. Every one returned a real finding or a
  clean verdict, but this page does not judge whether a cheaper gate arrangement
  would have caught the same defects — that needs a control group (§3 of
  `USE-CASES.md`), which does not exist.
- Whether the subagent figure is complete. It is summed from per-spawn reports;
  nothing in `actuals` records it, so there is no independent source to check it
  against. That gap is itself the §1 finding.
- Anything about value. Cost is not value, and `GOALS.md` is explicit that value is
  not measurable from run state.
