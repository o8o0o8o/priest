# COST — where a run's time and tokens actually go, and what is worth changing

> **Telemetry retired.** The decisions, retrospective, final-review and findings-ledger
> stores, and the twenty-one commands that read and wrote them, were removed. Passages
> below that name those commands or stores describe machinery that no longer exists;
> they are kept because the reasoning still explains why things are shaped as they are.
> What priest measures now is in [`METRICS.md`](METRICS.md): time to handover, extra time
> after it, tokens per step, and escalations per run.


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

**Nothing here has external corroboration, and that is a measured absence rather
than an assumption.** A deep research pass put five questions; the one about token
and cost accounting — input vs output vs `cache_read` vs `cache_creation`,
attributing tokens to a unit of work, cost-per-outcome vs cost-per-run, wall-clock
against token count as the efficiency signal — **returned zero surviving claims**.
So `tokens_breakdown`, `tokens_total`, `cache_creation`, `cache_read`, `cost_tokens*`,
`cost_wall_clock_seconds` and `duration_min` are **unevaluated**, not confirmed. Read
this file as unrevised: every reading in it stands on local evidence alone, with the
n it names, and silence from a research pass is not endorsement
([`RESEARCH.md`](RESEARCH.md), "What a research pass did not answer").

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
| `priest-crusher-implement` | 180,958 |
| `priest-crusher` | 109,402 |
| `priest-crusher-docs` | 24,212 |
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

**`priest-estimator` (retired) cannot calibrate anything yet**, and it says so rather than
printing a mean:

Snapshot of `bin/priest-estimator --repo <clone>` (retired), taken 2026-08-25 over 8 runs.
**Re-run it rather than trusting this block** — the population moves every time a run
lands, so a pasted reading goes stale by design. Full capture:
`.priest/priest-crusher/fix/cost-md-ranked-followups/artifacts/estimator-snapshot.txt`.

```
── output tokens — 3 of 8 runs carry both an estimate and an actual
     no statistic: n=3, below the n>=5 floor (R8)

     excluded (counted, never filtered away — R9/R11)
       0 run(s) wrote no estimate
       5 run(s) wrote no actual — not terminal, or the figure was never written

── duration (min) — 2 of 8 runs carry both an estimate and an actual
     no statistic: n=2, below the n>=5 floor (R8)

     excluded (counted, never filtered away — R9/R11)
       0 run(s) wrote no estimate
       6 run(s) wrote no actual — not terminal, or the figure was never written
```

The two metrics differ by one run and the reason is worth keeping: duration excludes
six rather than five because `feat/decision-ledger-capture` recorded output tokens
but no `duration_min`. A single run can be measurable on one axis and not the other,
so the two excluded blocks are separate readings and must not be merged into one.

**The blocker is that most runs never record their own cost — 4 of the 7 terminal
runs.** Two more terminal runs that write `actuals` takes duration to n=5 and
produces the first real calibration reading. Whether the estimator is *good* is not
yet answerable, and nothing on this page claims it is.

Why those four wrote nothing is no longer open — see §7. It is not a tooling
failure, which is what makes it cheap to stop repeating.

**Step 1's gate is the same shape.** Reading of `bin/priest-shadow --stats`, taken
2026-08-25: **21 decisions, 9 surface classes, agreement 6/7 (85%), 7 of 19
scorable, `STATUS: not met`**. **Re-run these figures rather than trusting them** —
the decision count moves whenever a dispatched run records a decision.

What survives the drift is the shape. The raw decision count passed the criterion's
≥20 while the gate stayed **shut**, because it is bounded by *labelled* rows, not by
rows written. That gate blocks Steps 2–5 *and* A4. Polling cannot close it. Q3's
corpus has the same shape at n=2.

## 5. Two recorded defects, and what each turned out to be

- **`dispatcher-only` — DIAGNOSED, attempted, and descoped from this run.** The
  entry read: "no clause fires on a *first* `self_inflicted` pass, so the surface
  falls through to the Phase-5 procedural branch." True, but it describes one
  instance rather than the defect. The `docs-ask` and `release-ask` branches tested
  only their settings value and sat **above** the fail-closed `unclassified`
  branch, so in a repo whose mode is `ask` they captured *every* `user-approval`
  stop the classifier could not otherwise name — a loop-rule surface, a
  destructive-op confirmation, and a state carrying no `phase` at all, which
  reproduces identically. `CONTRACT.md` §271 had already stated each trigger as a
  conjunction (`"ask"` **and** a non-empty staleness report); only the settings half
  was implemented. The diagnosis above is the durable part of this entry and it
  holds; the fix did not ship here, and a later attempt shipped **half** of it —
  see *What the next attempt actually did* below, which is the record that stops
  this page arguing against the tree it describes.

  **Why it was descoped, because the attempt is the more useful record.** Adding
  the phase conjunct to both branches was implemented and reviewed clean. Gate B
  then found it admitted an interrupted release (`release.status: "in-progress"`)
  to an *answerable* class, and that the acceptance criterion's own fixture pinned
  that misroute as correct. Fixing that produced three further reachable defects in
  one round: `phase: "handover"` hosts **two** Gate-B re-gates and the conjunct
  closed only `regate:docs`, leaving `regate:merge`; a closed status allow-list
  omitted five values that reach a genuine ask; and widening the park branch turned
  a live `regate:release` gate surface into a `park`, which blocks nobody. Reopened
  counts went `0 → 3` and the convergence rule surfaced it. The user descoped it.

  **What that buys the next attempt.** The defect is not "the branches ignore the
  phase" but "phase-keyed branches enumerate a plugin vocabulary partially". The
  same shape is already visible at the `external` branch, which admits two of nine
  documented statuses. So the first change is not a conjunct, it is a test
  asserting that for every phase-keyed branch, **every** documented enum value
  routes somewhere named. Written first, that test fails on the current tree and
  keeps failing until the enumeration is complete — which is what four rounds of
  hand-grepping siblings did not achieve. Prevents: reading a push policy while a
  code-quality surface is live.

  **What the next attempt actually did, and why it is not the descoped one.** The
  conjunct shipped, on branch `fix/ask-arms-test-phase`. It is not a reversal of the
  descope, because it omits the part that caused it: this attempt adds the phase test
  to the two arms and **records every residual as a follow-up** rather than chasing
  them. The three defects that ended the first attempt all came from the chase —
  widening the park branch, closing `regate:docs` but not `regate:merge`, an
  allow-list short by five values — and none is attempted here.

  **The direction was checked against the base classifier, and no figure is published
  here — for a reason three drafts of this paragraph had to find.** Sweeping the phase
  vocabulary against both settings keys and classifying every cell under `10d46ad` and
  under this branch, the change only ever tightens: cells move from an answerable
  `policy` to the fail-closed `unclassified` / `escalate`, one moves sideways between
  two `policy` outcomes, and none moves toward being answerable.

  **Why the counts are not here.** The first draft published a tally transcribed from a
  matrix other than the one it named. The second withheld any tally, on the ground that
  a count depends on an enumeration nobody had stated. The third called that evasive,
  named the enumeration — the vocabulary and each key's values — and published a figure
  that a reader following its own *re-run this* instruction still could not reproduce,
  because the count also turns on state the sentence never mentioned: the sweep's
  fixture carried `approved: true`, without which a `define` branch intercepts before
  either arm and five cells vanish. **The provenance of a count here is the whole
  fixture, not the dimensions that varied**, and prose is a poor place to specify a
  fixture — which is exactly why this repo's rule is that a doc claim names the test
  that holds it. The enum-coverage test above is that home. Until it exists, the
  direction is what this page can state and hold; a number is not.

  The residual this page named is `handover` **with `docs_update_mode` at `ask`**, and
  that cell is unchanged for every value of `release_mode`: it still answers a merge
  re-gate from the docs setting. Say it at that precision or not at all — `handover`
  as a whole did change, and in the intended direction. With the docs setting anything
  but `ask` and the release setting at `ask`, the release arm used to capture a
  handover stop and now escalates. The `in-progress` release residual likewise still
  routes to an answerable class, and is **not** unchanged in every case: where
  `docs_update_mode` is also `ask` it moves from `docs-ask` to `release-ask`, which is
  the one sideways cell named above. Both residuals are recorded as follow-ups rather
  than silently closed.

  **The enumeration test above is still unbuilt, and is still the right next change.**
  Shipping the conjunct did not make it unnecessary; it made its subject smaller. That
  is why this paragraph exists rather than a rewrite of the one above it — the
  prescription was not wrong, it was not followed, and a page that quietly dropped it
  once the conjunct landed would be a decision with nothing left holding it true.

  **The mislabelled rows stay mislabelled.** `--stats` shows `docs-ask: 2`, and the
  two rows carry *different* outcomes — `escalate` at 2026-08-24T18:18:54Z and
  `policy` at 2026-08-25T06:59:40Z, the second written by the run that produced this
  page. The tally prints one outcome per surface, so the parenthesis names the first
  and is not a property of both. Neither row is rewritten: the tally reads the
  `surface` string stored at decision time and never re-classifies. That is
  deliberate — a row records what priest actually decided at that moment, not what
  the classifier would decide today, and rewriting it would falsify the calibration
  corpus in the one direction that flatters priest.

- **The `plugin-improvement` recorded here does not reproduce, and is withdrawn.**
  It claimed `priest-contract-drift`'s sibling-plugin assertion "silently skips in a
  git worktree", leaving the claim unverified for every run. Run from inside a
  worktree, it does not skip: `priest_plugin_root` (`lib/priest-lib.sh:178-187`)
  falls through three candidates, and when `../<sibling>` misses it resolves
  `~/.claude/plugins/marketplaces/priest-crusher-plugin` — a real clone, at the pinned
  commit `4715760`. Every field assertion ran and the command exited 0. This entry
  is the §2 lesson happening to this page: *a fix written for a cause that was never
  reproduced*. It was caught only because the fix attempt began with a reproduction.

  **What was real, and was a different bug — now FIXED:** `priest_repo_root`
  resolved to the checkout the executable lives in, so a priest command run from a
  worktree read and wrote `decisions.jsonl`, `retro.jsonl`, `final-review.jsonl`
  and `snapshots/` *beside the worktree*. Reproduced at the time:
  `bin/priest-shadow --stats` from a worktree reported `no rows yet` against a
  populated ledger in the main clone, while `ROADMAP.md` said the ledger is
  "per-dispatcher, not per-clone" — the intent was right and the implementation
  did not achieve it. Held out of the run that found it, and fixed by a later one:
  the three ledgers now resolve to one machine-wide location through
  `priest_store_root`, `snapshots/` travels beside its ledger, and
  `bin/priest-migrate-stores` (retired) gathers what the old per-checkout paths left.
  It turned out worse than recorded here — the corpus was split across the
  installed copy and the dev clone with zero rows in common, so Step 1's exit
  criterion was counted over half its own evidence.
  Prevented: a split calibration corpus that reads as an empty one.

## 6. Ranked, with the reason each is ranked there

Item 3 is **done** — struck through rather than deleted, because what it turned out
to be is the useful part. **Item 2 is not.** It was attempted by the run that
produced this page and descoped; a **later** run then shipped the phase conjunct
while leaving the general defect open. §5 records both, and what the attempt after
them should start with. It is left unstruck deliberately, so this list cannot be
read as finished.

1. **Apply the sibling-grep rule.** Free, already written down, and it was a third of
   the cost of the run that produced this page. Still first, and still the only item
   on this page that is a practice rather than a change — and that run is its own best
   evidence. It applied the rule by hand while attempting item 2 and still missed three
   siblings in one round: a second re-gate scope at the same phase, five statuses in one allow-list,
   and a gate surface converted to a `park`. A rule applied by hand at the moment of
   fixing is weaker than the same rule expressed as a test that fails.
2. **Fix the classifier misroute.** **Still open as the general defect; a conjunct
   has since shipped — see §5.**
   The cause recorded in §5 was the symptom; the defect is more general and is
   restated there. Start with the enum-coverage test, not with another conjunct.
3. ~~**Diagnose why 4 of 7 runs wrote no actual.**~~ **Done — see §7.** The
   diagnosis-not-a-patch instruction earned itself: the first plausible cause (the
   run's worktree has no session transcript under its own slug) is **wrong**, and
   the 2×2 refutes it in both directions. A patch written on it would have been the
   §2 defect again.
4. **Drive runs.** The only thing that moves Step 1's *labelled* rows, the
   estimator's n, and Q3's corpus. Nothing else on this list unblocks the ladder —
   and with §7 in hand
   each further run now costs one extra step to make countable.

## 7. Why four terminal runs recorded no cost — the diagnosis

**n=8 runs enumerated, 7 terminal.** Three carry `actuals.at`
(`feat/quality-instrument-q3-q4`, `feat/retro-block-and-persistence`,
`feat/decision-ledger-capture`); four do not (`chore/continue-roadmap`,
`feat/ledger-harvest-backfill`, `feat/ledger-taxonomy-routing-table`,
`fix/telemetry-envelope-gaps`). The eighth is the run that wrote this section.

**Established: the step ran, the input existed, and the field was still not
written.** Three facts, each checked rather than inferred:

1. **Handover ran on all seven; the metrics *sub-step* ran on exactly the three
   that recorded numbers.** The marker is `handover-metrics` in `state.history` —
   the plugin's own designated signal, and it correlates perfectly: present once on
   each of the three runs carrying `actuals`, absent on all four that carry none.
   **7/7.** `fix/telemetry-envelope-gaps` settles what that means: it logged eight
   *other* `handover-*` entries (`-commit`, `-push`, `-land`, `-merge-gate`,
   `-diagram`, `-docs`, `-artifacts`, `-highlights`) and no `handover-metrics`, so
   step 4 is a set of separately-followed sub-instructions and this one specifically
   was skipped while its siblings ran.

   Note what is *not* the evidence, because it was the first thing reached for and
   it does not support the claim: every terminal run also has a `CONTEXT.md`
   (6.1KB–10.9KB), but they are separate sub-steps of Phase 5 — the Actuals bullet is
   `phase-5-handover.md:148`, and the CONTEXT.md template block follows the guard at
   `:152` — so a rendered CONTEXT.md says nothing about whether the measurement ran.
   That guard does say outright *"Do not use `actuals.at` as the marker"*, naming the
   same run shape this section is about; the sub-step separation is structural rather
   than something `:152` states, and is cited that way here.
   CONTEXT.md proves handover happened, not that the measurement did.
2. **The transcripts the helper reads were present.** Pointed at the two failing
   runs that still have their session transcript, `hooks/token-usage.sh` returns
   real numbers today — 672,711 and 2,105,274 output tokens, over 926 and 1368
   messages. The helper works and the data survives.
3. **`tokens_by_skill` is `{}` on all four.** Not a partial write: nothing from the
   helper reached state at all.

So the omission is at the **write**, not the read. Nothing enforces it — the
pre-commit hook gates `gates.*`, the review-staleness hash and the loop budget, and
never an `actuals` field — so a run that skips the measurement still passes every
gate and reaches `done` looking complete.

**Refuted, and worth recording because it is the plausible answer.** The obvious
cause is that a run lives in a worktree, and `token-usage.sh` derived its transcript
directory from `$PWD`, so a worktree's slug would have no transcripts. The 2×2 kills
it in both directions:

| | transcript dir present | absent |
|---|---|---|
| **recorded actuals** | 1 | 2 |
| **recorded none** | 2 | 2 |

Two runs with a transcript dir wrote nothing; two without one wrote actuals anyway.
Uncorrelated. A patch built on this would have been §2's defect for the third time.

**The refutation holds for this population, and the hypothesis was not dead in
general — both halves matter.** A later run found the cwd mechanism to be real and
fixed it, but for a **different** set of runs than the four above. The population
here is *no `actuals` at all* — no `actuals.at`, `tokens_by_skill` `{}`, the
`handover-metrics` sub-step never run — and for that set the 2×2 stands: the step
was skipped, and where it goes looking is beside the point when it never looked.
The mechanism concerns a neighbouring set this section never separated out: **5**
runs that wrote `actuals.at` with **every token value null**, where the step *did*
run and the measurement came back empty.

**The mechanism is established; the attribution of those 5 runs to it is not.**
Keeping the two apart is this section's own discipline, so it applies here too.
*Established:* a run executes from a linked worktree while the transcripts sit under
the slug of the directory the session started in, and the helper derived its
directory from `$PWD` alone — reproduced A/B before the fix, `null` from the
worktree against real figures from the main tree over the identical `--since`
window. So there is a findable switch after all: cwd at invocation, and
`token-usage.sh` now tries the cwd's own slug dir first and the main worktree's
second. *Inferred:* that this is what happened to each of those 5. They were
identified by their `STATE.json` signature — `actuals.at` present, every token value
null — and nobody read their session transcripts to confirm the helper was invoked
from the worktree. The signature is consistent with the mechanism and with nothing
else anyone has proposed, which is a reason to believe it and not a reason to record
it as checked.

Read the refutation above as scoped to its four runs, not as a verdict on the
mechanism.

**Not established.** *Why* the sub-step was skipped on those four. The correlation
above says precisely which instruction went unexecuted; it does not say what made a
run skip it. Nothing separates the four from the three: `sealed` on the run clock
does not discriminate (`feat/ledger-harvest-backfill` is sealed with no actuals;
`feat/retro-block-and-persistence` is unsealed with them), and neither does the
presence of a `phase-5-handover` TRACE entry. The honest reading is a
model-compliance gap in a prose-instructed sub-step, not a mechanism with a findable
switch — which is also why the plugin already carries a terminal guard for it
(`phase-5-handover.md:152`), keyed on the history entry rather than on any output
artifact. That guard is the right shape and it did not hold on four of seven runs;
why *it* did not fire is the open question, and it belongs to the plugin, not here.

**What the numbers above are not.** They are proof the input existed, and nothing
more. They were produced with an unbounded `--since`, which sums a whole session
transcript rather than one run's window. Two things about the helper have since
changed and neither retroactively rescues these figures: it now accepts `--until`,
so a window can be bounded at both ends rather than only below; and it now reads
`<session>/subagents/agent-*.jsonl`, so sub-agent tokens are counted rather than
absent. Its header no longer calls sub-agent sidechains approximate — only
concurrent unrelated same-session work. Figures produced before that change carry
no `counting_rule` field, which is how they stay identifiable as main-loop-only. They must not be
back-filled into `actuals` as though measured — a plausible number nobody can source
is what §1 already warns about.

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
