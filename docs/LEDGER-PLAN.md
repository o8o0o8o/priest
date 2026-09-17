# LEDGER-PLAN — the build ladder

High-level steps only. **How** to build it is in [`LEDGER-SPEC.md`](LEDGER-SPEC.md).
This file is the order and the exit criteria, nothing else. **Why** each step exists
is no longer written down anywhere in the repo — the page that carried it was deleted,
and the reasoning survives only in git history.

**This plan is now on [`VISION.md`](VISION.md)'s critical path, which it was not
before.** V4 — `priest` carries forward what earlier runs recorded — reads through
this ledger's serve path, so Step 6's blocker is V4's blocker: the servable
fraction is small because `kind` is unassigned on nearly every entry, and
`bin/priest-ledger --health` prints the current figure rather than this paragraph
quoting one.

Nothing about that changes the plan's own discipline, and it is worth saying
because a doc suddenly on the critical path is exactly where the pressure lands:
**manufacturing rows to clear Step 6 or Step 7 would corrupt the one corpus that
measures whether serving works at all.** V4 waits on distillation, and
distillation waits on judged entries. **R52** settles only the *design* of the
handover — that seeding a plan spends the right to judge it — and settles nothing
about when the channel has something to carry.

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
| **1** | **Freeze the taxonomy and routing table** | 0 | ✅ **done, shipped in v0.7.0** — `lib/consume-at.json` + `tests/ledger-taxonomy.test.sh`, 7 kinds, near-miss per kind, mutation-verified 7/7 by three independent parties |
| **2** | Backfill from the frozen corpus | 1 | `entries.jsonl` + `raw.jsonl` built from 423 findings; funnel counts published |
| **3** | Health readings | 2 | ✅ **done** — `--health` reports anchor resolution, collisions, age; baseline recorded below |
| **4** | Serving + feedback in one step | 1, 2, 3 | ✅ **done** (see below; the *tagged* half awaits distillation) — a serving prints ≤3 tagged, scoped entries and the withheld count; every serving is recordable as acted / not-useful / already-fixed. **Caller supplies the file list** — see spec §4.3 |
| **4b** | **Distillation** — assign `kind` and `claim` | 2 | ⏳ **instrument built, corpus 11/147** — `bin/priest-distil`. The step this ladder did not have; see below |
| **5** | **The continuous write side** (was: propose to the plugin) | 1 | ✅ **done, fork-local** — runs append their findings at `Stop`; `priest-harvest --from-findings` reads them. Premise changed: see below |
| **6** | Delivery beyond plan time | 4, 4b, 5 | ⛔ **blocked on 4b, not on effort** — a phase other than plan receives its tagged entries via `UserPromptSubmit`. Serving 11 rows to a second delivery point is a channel with nothing to carry |
| **7** | Correct the routing table from measurement | 4 + volume | ⛔ **blocked on volume** — not-useful rate reported per `(kind, phase)`; at least one cell changed or confirmed on evidence. **n=1 judgement today**; the R8 floor is 5 distinct entries per cell |

---

## Step 0 — Freeze the corpus ✅

Done. `~/.claude/priest/corpus/` holds 60 verbatim `STATE.json` copies and an index
(seq, repo, branch, phase, branch-tip epoch, source path, sha256), outside every
repository so no `priest-gc` run can reach it.

Two findings from doing it: one run's branch ref is already gone, and the corpus is 12
repos rather than 13 — a path-stripping rule that handled `.priest/priest-crusher/` and not
`.priest/priest-crusher-archived/`.

## Step 1 — Freeze the taxonomy and routing table ✅

**Done. Shipped in `v0.7.0` (`4f76270`), dispatched through `/priest`.**

`lib/consume-at.json` holds the seven kinds, their `consume_at` phase
sets, `table_version: 1`, and a declared `phase_vocabulary`.
`tests/ledger-taxonomy.test.sh` asserts it in both directions — 22 assertions.

What the gates cost and what they caught, because that is the part worth keeping:

- The suite's **first draft contained an assertion that could never fail** — a jq filter
  that could not reach `.phase_vocabulary`, with the error swallowed by `|| true`. Caught
  before any run. The exact defect this step's own near-miss requirement exists to
  detect, committed in the change that adds the check for it.
- The plan critique found that **a typo'd phase would have passed every criterion** —
  only the key set and non-emptiness were checked, never the values. Became AC 11.
- Its re-critique found **AC 10 asserted output `run-all.sh` never prints** ("16 suites
  reported"); split into a literal-string check plus a header count.
- **Gate B reopened the loop once**: a `LEDGER_TABLE` left exported redirects the suite,
  so the regression gate could print `all suites passed` having certified a scratch file.
  Fixed with a notice bracketing both output streams.
- The **final review closed the plan judge's reservation** by reading the off-branch spec
  and checking all seven cells against §3.1. Every one matched.
- Landing broke `tests/no-silent-invocation.test.sh`: it excluded prose by **extension**
  (`\.md$`) rather than by intent, so an HTML design page discussing the plugin's
  `UserPromptSubmit` hook tripped a guard whose own comment says prose cannot register
  one. Widened to `\.(md|html)$` and mutation-tested — a real `hooks.json` still fails it.

Calibration from the run: two decisions logged with verdicts **and** snapshots, both
labelled, **agreement 2/2**. `snapshots/` had been empty since the project began.

### Original step definition (kept for reference)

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

### Step 2 — measured (**done**, landed in v0.8.0 as `5455e0a`)

`bin/priest-harvest --from-corpus`, with `tests/harvest.test.sh` at 238 assertions — a count the suite itself enforces against this line, because it went stale twice while being maintained by hand.

| | |
|---|---|
| in | **492** |
| no-text | 6 — recorded, carries no text to anchor |
| unclaimable | 184 — names no resolvable path |
| anchor-gone | 28 — path named, not in the pinned tree |
| already-resolved | 1 — the run closed it itself |
| **stored** | **273** |
| pins | `frozen-ts` 59 · `state-base` 1 · `branch-head` 0 |
| kinds | 259 null (pending distillation) · 9 `drift` · 5 `test-gap` |
| confidence | 161 exact · 112 basename |

Two invariants, both printed every run, because one was not enough:

```
no-text + unclaimable + anchor-gone + already-resolved + stored + duplicate == in
raw_written + raw_already_present == in
```

The second is **not** `wc -l raw.jsonl == in`. `monorepo/fix/cdc-per-channel-resubscribe-liveness`
is frozen twice, so 492 emitted rows carry 488 distinct findings — collapsing those four is
correct, and a line count would have called it a bug. This forced the only amendment to an
approved acceptance criterion in the run; see the blockquote in that run's `PLAN.md`.

**The stop condition at the bottom of this file does not fire.** 273 stored against 219
refused, with 90.7% of the 301 claimable findings anchoring.

The refusal rate is *consistent with* the separately published path-regex reach, but the
two are **not the same measurement** and this is deliberately no longer stated as a
cross-check: the published figure is 259/423 = **61.229%** over the 423 parked followups,
while claimable here is 301/492 = **61.179%** over all 492 findings across all six source
arrays. Overlapping but distinct populations, agreeing to three significant figures by
coincidence of rounding. Consistency between them is mild supporting evidence, not
independent corroboration, and an earlier draft of this section claimed the stronger thing.

**`branch-head` is 0 and must stay 0.** It is the drifting pin route — an anchor keyed to a
ref that moves re-keys its own `content_key` and re-stores the same finding under a new id
every time anyone commits, which a funnel reports as a clean `duplicate: 0`. Spec §6.2
carries it as a target-0 health metric for that reason. The one `state-base` row is index
row 007, whose `branch_tip_ts` is empty.

## Step 3 — Health readings

Before anything is served, the store must be able to report its own condition: anchor
resolution rate, duplicate rate, age distribution against the decay curve.

**Exit:** `--health` runs against the backfilled store and its numbers are recorded as
the baseline. A later reading is only meaningful against this one.

### Step 3 — measured (**done**), baseline recorded

`bin/priest-ledger --health`, with `tests/ledger-serve.test.sh` covering the readings in
both directions. Reproduce with `priest-ledger --health` after
`priest-harvest --from-corpus`.

| Reading | Baseline |
|---|---|
| entries | **147** over **11** repo keys |
| anchor resolution (`live+moved / total`) | **147/147 = 100%** |
| exact-anchor share | **68/147 = 46%** (68 exact · 79 basename · 0 module · 0 none) |
| drifting anchors (`branch-head` pins) | **0** — the target, and it must stay 0 |
| anchor collisions | **21 rows across 10 groups**, and **10 of 10** hold distinct notes |
| pending distillation | **147/147 = 100%** |
| servable (non-empty `consume_at`) | **8/147 = 5%** at the time this baseline was taken — `drift` ×6, `test-gap` ×2. Now **11/147**, the difference being distillation (Step 4b), not a second harvest |
| phase normalisation | **47/147 = 31%** across **41** distinct `source_label` values |
| suppressed · retired | 0 · 0 |

Three of these need reading rather than quoting.

**The funnel differs from Step 2's published figures on this machine** — 313 offered and
147 stored here against 492 and 273 there — and **8 state files were unreadable**. Same
command, different corpus reachability. Neither figure is wrong; the population is
stated with each.

**The collision reading was renamed because its name was the defect.** §6.2 calls it
`duplicate rate` with target 0, and it reads 21. Every one of the 10 groups holds
findings with *distinct* `raw_ref`s and distinct verbatims — three separate notes about
`src/__tests__/_app.test.js`, for instance. They collide because they anchor to the same
lines and `kind` is null on every row, so the third element of the key cannot
discriminate. **They are not duplicates**; the content-addressed `id` is the real
duplicate guard and `priest-harvest` reports it as `duplicate: 0`. The target of 0
becomes meaningful only once distillation assigns `kind`.

**`servable: 8/147` is the finding that matters**, and it is why Step 4 can be built and
still serve almost nothing — see the note below. It is **11/147** as of this writing;
read the current figure with `priest-distil --status` rather than from this line, which
is a baseline and will keep going stale by design.

### Step 4b — distillation (the step this plan did not have)

Step 2 stores every row `pending_distillation: true`. Step 4 can only serve a row whose
`consume_at` is non-empty, and `consume_at` is derived from `tags.kind`. Nothing between
them assigns `kind`.

The 8 servable rows are servable only because their kind was **derivable** rather than
judged — `history[].result == "drift"` from a structured field, and `weakly-satisfied`
from a marker. The other 139 need `LEDGER-SPEC` §4.1, which specifies the contract and
the prompt in full and has no step number here.

That is not a missing exit criterion; it is a missing step, and it sits exactly where the
value is.

**The instrument now exists: `bin/priest-distil`.** It is the deterministic half of
§4.1 — it hands out one raw record at a time (`--next`, `--show`) and records the
judgement back (`--apply --kind --claim`, or `--refuse`). It does not judge; a model or a
human does, which is why the step is a command rather than a batch job.

`distil_hops` is 1 and stays 1, so `--apply` **refuses a row that already carries a
judgement**. Re-distilling is how a claim drifts from the finding it came from, and the
one-hop rule is the only thing standing between the two.

**Exit:** distillation is *not* a step that finishes, so its criterion is a rate rather
than a state — **servable ≥ 60% of live entries**, which is the point at which Step 6 has
something to deliver and Step 7 can reach the R8 floor of 5 distinct entries in more than
one `(kind, phase)` cell. **Today: 11/147 = 7%.** Read it with `priest-distil --status`.

A refusal is a first-class outcome here and is counted, never dropped: a raw record that
is not a claim about code (a status note, a question, a duplicate of the run's own
summary) is suppressed with its evidence kept. A distillation pass that could only ever
apply would report a clean rate over a population it had quietly filtered.

## Step 4 — Serving and feedback, together

Deliberately one step. A serving path without a feedback path is how a store becomes
unmeasurable, and the primary metric works from the first served item.

Repoint `priest-prior-art` at the ledger. Filter by tag, scope and blast radius; cap the
output; print what was withheld and the health readings alongside.

**Exit:** a serving shows ≤3 entries with the withheld count, and each shown entry can be
marked acted / not-useful / already-fixed.

### Step 4 — measured (**done**), with one criterion only partly met

`bin/priest-ledger --serve` and `--feedback`, plus `--metric` for §6.1's rate.
`tests/ledger-serve.test.sh`, 72 assertions, mutation-verified in six places.

**`priest-prior-art` was deliberately NOT repointed.** It reads *live* run state; the
ledger is built from the *frozen corpus*, and Step 5's continuous harvest does not exist.
Repointing today would make it show **fewer** current findings — a regression dressed as
progress. Two readers, two labelled sources, and the repoint becomes correct when Step 5
lands.

**"≤3 entries with the withheld count" — met.** The population closes as arithmetic:
served + over-cap + undistilled + wrong-phase + not-in-files + suppressed + retired +
unusable == the store, asserted rather than eyeballed. Each row lands in exactly one
bucket by construction, via one cascade — the first version computed the buckets
independently and a row that was both `suppressed` and `resolved-upstream` counted twice,
making a 1-entry store report a population of 2.

**"≤3 *tagged* entries" — only for the 8 servable rows.** The other 139 are withheld under
`undistilled` and the serving says so. Distillation is the gap; see Step 3.

**Two properties are load-bearing rather than decorative**, and both came out of the
review rather than the design:

- **Match quality is computed separately from anchor confidence, and outranks it.**
  `anchor.confidence` records how the anchor resolved *at harvest time* and says nothing
  about how it matched *this* query. Conflating them served an entry anchored at
  `src/a.ts` to a caller asking about `totally/other/a.ts`, ranked first under `[exact]` —
  the plausibly-related-wrong item wearing the most trustworthy label. Every path-match
  now sorts ahead of every basename-match, and a basename-only hit is flagged in the
  output. The first fix for this reintroduced the same defect from the other direction:
  `endswith("/" + path)` degenerates into a basename test for a *top-level* anchor, and
  the store holds 14 of those — `README.md` ×4, `package.json` ×3, `CLAUDE.md` ×2.
- **The R8 floor counts distinct entries, not judgement rows.** Five judgements of one
  finding is n=1 of information wearing n=5, and it was measured driving a cell to
  `100% not-useful — RETIRE`, which would retire a whole `(kind, phase)` routing cell on
  the strength of a single note. A repeat of the same judgement is refused unless
  `--again` is passed.

**Baseline: n=0.** The instrument exists and its feedback corpus is empty. Reported as
n=0, never as 0%.

## Step 5 — The continuous write side ✅

**Done.** The step's *premise* changed before its content did, and the change is worth
recording because it is the kind that silently strands a ladder rung forever.

### What changed, and why the original exit could never be met

This was written as **"propose `findings.jsonl` to the plugin"**, exit **"the proposal is
opened; acceptance is not ours to schedule"** — a long-lead change to a sibling repo,
argued on that repo's own merits with priest unmentioned.

**There is no longer a sibling to propose to.** The upstream was deprecated at the
commit the plugin was cut from and the sibling checkout was renamed away; the plugin
now ships as part of priest, with no separate version and no ancestry record. The exit criterion was not *unmet*; it had
become **unmeetable**, and a rung whose exit no input can satisfy reads exactly like a rung
nobody got to. That is the failure mode to watch for on 6 and 7 below, which are blocked on
inputs that *can* arrive.

So the work is the same and the venue is ours: it is built **in the fork**, and the parts
of the original argument that were about the plugin's own merits still hold, because we now
own both halves.

### The claim, unchanged

`outcomes.jsonl` records `"followups": 6` — how many findings a run parked — and discards
**which**. `priest-crusher-stats` can report a count it cannot explain. Measured on the test
fixture: the tally says **3**, the findings are **7**. The two numbers are not the same
measurement and never were, because one array is not the only place a run parks a finding.

### What was built

**Writer** — `plugins/priest-crusher/hooks/record-outcome.sh`, one append at the same `Stop`
event, resolved clone-wide through `hooks/lib/clone-scope.sh` (`cs_findings_path`). Same
fail-open policy, same write-once sentinel, no network. The row carries the finding's text,
its `kind` where the run *derived* one, its file, and the base commit — all of which the run
has at `Stop` and none of which needs a new field in `STATE.json`.

**Reader** — `priest-harvest --from-findings [--repo <path>]`, the ongoing counterpart to
`--from-corpus`. Any two sources are refused together: one funnel over two populations with
different refusal semantics is the unstated-population defect the funnel exists to prevent.

**And the opt-in gate that makes this side honest is also what kept it empty, which is why
a third source exists.** Measured: `findings.jsonl` exists on **zero** clones, so this
reader had produced **zero** rows since it shipped, reporting `opted_in: false` rather than
erroring — a never-enabled feature reading as a healthy one. Meanwhile the corpus froze at
`2026-08-21` and does not grow, so a finding parked in a run's own state had **no route into
the ledger at all**: 70 parked entries across 11 runs in one clone, none of them in the
ledger. `priest-harvest --from-runs` reads that population directly out of live run state,
and is specified in [`LEDGER-SPEC.md`](LEDGER-SPEC.md) beside the other two.

Four properties are load-bearing rather than incidental, and each was a defect first.

- **A second file, and therefore a second consent.** `outcomes.jsonl` holds tallies;
  this holds reviewer prose about someone's code. Consenting to run counts must not
  silently consent to that, so existence gates each file independently. The first version
  got this wrong in the most invisible possible way — the outcome ledger's opt-in gate
  `exit 0`s *above* where findings are written, so the whole feature was dead on any clone
  without `outcomes.jsonl` and reported nothing at all. Folding the text into
  `outcomes.jsonl` as an array would have been worse: it opts every existing user in
  retroactively, without anyone choosing it.
- **The pin is `record-base`, and it is the strongest of the four routes.** The run records
  the commit it was actually based on, so nothing is inferred from a branch tip and a
  timestamp. It is still validated as a resolvable 40-hex object before git interprets it —
  `rev-parse "<garbage>^{commit}"` is the call that made a published Step 2 measurement
  unable to fail. A base the clone can no longer resolve is counted `stale_base`, never
  quietly replaced with `HEAD`.
- **A torn final line is counted, not dropped.** A live log is written by a process that
  can be killed between two bytes, so an unterminated last line is its *normal* steady
  state rather than corruption. `while read` returns non-zero on such a line and
  **discards** it — measured here: the torn line the reader exists to count was itself lost
  and the funnel still closed, over a denominator that had silently shrunk by one.
- **The findings write is not a passenger on the outcome write**, and it took three
  separate fixes to actually mean that. The opt-in gate was shared (fixed first). Then the
  outcome row's *derivation* still gated it — `[ -n "$row" ] || exit 0` sat above the
  findings block, so any state shape the outcome pass could not read exited first and took
  every finding with it: measured, `effort`, `iteration`, `gates`, `quality` or `external`
  carrying the wrong type each lost the lot, on clones that never opted into outcome
  collection at all. And a **failed** findings append still stamped the write-once
  sentinel, so the next turn-end retried nothing — measured against a read-only log, the
  finding was unrecoverable. Each of the three was silent, and the suite passed on all
  three: the extraction was tested, the **ordering** was not.
- **One jq pass per source array, not one for all three.** jq aborts the whole program on a
  type error, so a single pass lets one malformed array destroy the others — measured,
  `"gates":"open"` beside a perfectly well-formed `followups[]` emitted `Cannot index
  string with string "code_review"` and lost the healthy findings too. The corpus reader
  already drained each array separately for exactly this reason; the advice in this file's
  own inherited-defects section says to materialise **each pass**, and only the totalising
  half of it was followed the first time.
- **Re-reading is idempotent.** The corpus is read once by construction; this log is
  re-read forever, and the writer can legitimately append a finding twice when an outcome
  append fails between the two. Identity is content-addressed, so a repeat collapses into
  `duplicate` and is **counted**. Withholding a finding is unrecoverable; repeating one is
  arithmetic.

**Opt-in is the first honest reading, and it is deliberately not pre-answered.** The gate
that makes this privacy-respecting is the same gate that makes it empty: a clone with no
`findings.jsonl` harvests nothing and reports `opted_in: false` rather than an error.
Nothing in priest creates that file — opting in is `: > .priest/priest-crusher/findings.jsonl`, typed by
a human, which is the same rule that keeps `telemetry_endpoint` unset.

**This ships no new hook and registers nothing.** It is one append inside a hook the
plugin already runs on an event it already handles, and it never invokes any `priest-*`
command — the write side must not become the trigger the dispatcher is forbidden to
install. `tests/no-silent-invocation.test.sh` still holds that in both directions.

Held by `tests/harvest.test.sh` (reader) and
`plugins/priest-crusher/tests/record-outcome.test.sh` (writer), each shape with its near-miss,
and mutation-verified in ten places — including the pair that only shows when **both**
guards are removed together, because per-array isolation and the type guards each cover
the malformed-array case alone. One of those near-misses was itself wrong and is
worth keeping as a warning: a `files[]` fixture using a **number** asserts nothing, because
`join` stringifies numbers happily — dropping the totalisation still passed it. Only an
**object** element reproduces the mid-array abort. The measurement note at the end of this
file said so already; the test was written anyway.

**Exit:** met. A run's findings reach the ledger without a human transcribing them.

### What Step 5 inherited from Step 2, and had to not repeat

Step 2 read a **frozen** corpus. Step 5 reads **live** state, so three defects Step 2 could
park became reachable there. Written down before the work because the reasoning was
expensive and would not have survived in anyone's head; **all three are now handled at the
point they arise, and each has a test that fails when the handling is removed.** Kept in
full, because the next reader of live foreign data inherits them again.

**1. `jq`'s truth table is not the one you expect, and this cost three defects.** Only
`false` and `null` are falsy — `""` and `0` are **truthy**. So:

```jq
if .resolved then …        # "" is RESOLVED. Almost never what you meant.
.note // .finding          # does NOT fall through when .note is ""
```

That second one was **parked, not fixed**, in `bin/priest-harvest`, and the live writer is
where it had to be fixed — it tests `(.note|length) > 0` explicitly and falls through to
`.finding` only then. It is unreachable there
only because the corpus is frozen and verified to hold **0** elements carrying both keys — an
argument that evaporates the moment a reader is live. An element with `note: ""` and a
populated `finding` yields empty text, is counted `no-text`, and the content is lost **from
`raw.jsonl` too**, which is the one file whose entire purpose is losing nothing. Step 5 must
test length explicitly, never `//` and never bare truthiness. A round-1 review note asserted
the opposite about `resolved: ""` and was believed until measured; measure it.

**2. `jq` truncates mid-array rather than dying.** On a type error it emits the records it
already produced and then aborts. Behind process substitution the exit status is invisible, so
later findings vanish **and the funnel still closes**. Totalise every concatenation and join
with `tostring`, materialise each pass and check its status, and count the failure. Note
`join` is not the hazard people assume — it stringifies numbers happily
(`["a.ts",7]|join(" ")` → `"a.ts 7"`) and errors only on an object or array element.

**3. Never carry a flag in a field that also carries user text.** Six code-review rounds
cleared Step 2; **Gate B** then found a sentinel — the resolved flag travelling as the literal
string `__RESOLVED__` in the same variable as the reviewer's free-text `location`. A note whose
location *was* that text had a live finding silently dropped while both invariants reported
clean. Those six rounds all attacked the input's **shape**; none attacked its **content**, and
a sentinel sharing a field with prose is indistinguishable from that prose by construction.
Carry flags out of band, and when reviewing a reader of foreign data, treat shape coverage and
content coverage as separate axes.

**And the meta-lesson, which applies to the measurements as much as the code:** two of Step
2's own published measurements could not fail. "All 60 rows resolve to a commit" — but
`git rev-list --before=<garbage>` exits 0 and returns the live head. "Claimable 61.2% matches
the published reach 61.2% exactly" — but those were two fractions over different populations
(259/423 vs 301/492) agreeing only by rounding, leaned on as an independent cross-check it
never was. Before quoting agreement as evidence, ask what input would make the check fail.

### The lifecycle, and the promotion ladder

Two things landed alongside Step 4 that the ladder has no step for, and both exist
because a store that only grows is a known-broken design rather than an incomplete one
(Smyth & Keane 1995; `docs/RESEARCH.md`).

- **`priest-ledger --supersede <old> --by <new>`** — the writer `superseded_by` never
  had. It sets `superseded_by` **and** `retired_reason: "superseded"`, because a
  forwarding address on a row that is still served is a delete path in name only. It
  refuses a target that does not exist, a self-reference, a cycle, a chain onto an
  already-superseded row, and the overwrite of an existing forwarding address. The serve
  cascade withholds on **any** non-null `retired_reason` — it previously named only
  `resolved-upstream`, so a row retired as `not-useful` or `superseded` fell through to
  `eligible` and was served again.
- **`priest-ledger --promote`** — the shells around `entries.jsonl` (`LESSONS.md` →
  `PITFALLS.md` → `PROCESS-RULES.md`) each carry a written admission bar, and promotion
  between them was entirely manual prose. This clusters near-identical **claims** across
  `repo_key` values and names which shell a recurrence could enter. It clusters on the
  distilled claim only — token overlap between two raw reviewer sentences measures shared
  boilerplate — so an undistilled row is unclusterable and **counted**, with the rate
  published (**R39**). It writes nothing, promotes nothing, and is **not** a retrieval
  path: serving stays flat on `(repo_key, files[], phase)` under a cap of 3.

Both are held by `tests/ledger-serve.test.sh`, in both directions — including the
near-miss that matters for `--promote`: a claim recurring inside **one** repo key
clusters but is not a candidate, because a path-anchored repo-local finding is already
where it belongs.

## Step 6 — Delivery beyond plan time ⛔ blocked on 4b

Until this exists, plan is the only reachable moment and the routing table's `when` does
no work. Follow `inject-history-reminder.sh` — which is in the fork, so this is now a
local change like Step 5: opt-in, settings-gated, off by default, stdout injected into
context.

**Blocked on distillation, not on effort.** A second delivery point is a channel, and
today there is almost nothing to put through it: 11 servable rows of 147, whose
`consume_at` sets are dominated by `plan` — the moment that is *already* reachable. Built
now, it would deliver approximately zero entries at approximately every phase, and the
first thing anyone measured about it would be a not-useful rate over n≈0. Step 4b's exit
rate is what unblocks it.

**Exit:** a non-plan phase receives its tagged entries, and the opt-in default is off.

## Step 7 — Correct the routing table ⛔ blocked on volume

The table is a first cut. Nothing in the research says a test-gap is best surfaced at
plan rather than verify. The not-useful rate per `(kind, phase)` cell is what corrects it.

**The instrument is built and its corpus is n=1.** `priest-ledger --metric` reports the
per-cell breakdown today, and today it reports one judgement in one cell (`drift / plan`),
suppressed under the **R8 floor of 5 distinct entries**. There is no code to write here.

**This is the one step no amount of work closes**, and that is worth stating plainly rather
than leaving as an absence: judgements arrive only from real servings that a human actually
read and marked. Manufacturing feedback rows to reach the floor would corrupt the single
corpus the metric reads, which is a strictly worse outcome than an honest n=1 — and the
floor exists precisely because five judgements of one finding is n=1 of information wearing
n=5.

Note also that this sits one judgement away from the fourth stop condition below. It is not
tripped — something *was* judged — but "1 row, no rate reportable" and "nothing was ever
judged" are close enough that the distinction should be re-read, not assumed, the next time
anyone looks.

**Exit:** the breakdown is reported, and at least one cell is changed or explicitly
confirmed against evidence. A table never revisited has become folklore.

---

## Not on this ladder

- **Anything that decides.** No finding routes, approves or blocks. The ledger is advisory
  by construction: no trigger priest ships may decide, and prose carries no compliance
  guarantee.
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
  measured one. **Nearest to firing**: one judgement exists, so it is technically not
  tripped — re-read it rather than assuming, and see Step 7.
- **The findings log's opt-in rate stays at zero.** Step 5 built the write side; a write
  side nobody opts into collects nothing, and the failure is silent by design because an
  absent log is not an error. It is the same shape as the 423 parked followups with 0
  reads, one layer further out, and the same thing fixes it: somebody has to take an
  action. Check with `priest-harvest --from-findings`.
