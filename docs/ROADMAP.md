# Roadmap

> **Telemetry retired.** The decisions, retrospective, final-review and findings-ledger
> stores, and the twenty-one commands that read and wrote them, were removed. Passages
> below that name those commands or stores describe machinery that no longer exists;
> they are kept because the reasoning still explains why things are shaped as they are.
> What priest measures now is in [`METRICS.md`](METRICS.md): time to handover, extra time
> after it, tokens per step, and escalations per run.


Each step is gated on **evidence** from the previous one, not on the previous one merely existing. The dangerous capability (deciding in a human's place) arrives only after the data says the policy is right.

Ship as a script plus a rubric prompt in this repo. **Do not package it as a Claude Code plugin** until the policy stops changing — a plugin buys distribution, and there is nothing to distribute yet. (A locally-linked `/priest` skill is not distribution; `install.sh` links one, and the line still holds.)

> **Direction: [`VISION.md`](VISION.md).** The vision track below carries its build
> order. Read `VISION.md` for *why* an item exists and this document for *what it
> waits on*.
>
> **Restructured 2026-08-06.** The original plan assumed `priest` was a headless poller that resumed runs found across worktrees. It is not: it is a **front door** you type — `/priest <task>` — that drives a plugin workflow in your session and stands at its gates. It drives **one** workflow, `priest-crusher`; the adapter layer that once wrapped it was collapsed into `lib/` (see V3a on the vision track).
>
> What that changed:
> - `DESIGN.md` §1's external `claude -p` supervisor loop is **no longer the primary design**. In-session means no headless supervisor, no worktree polling, no resume loop.
> - Steps below are re-read as *what policy priest may apply at a gate*, not *what daemon exists*. The evidence gating still stands: shadow first, mechanical classes next, judgment last.
> - The self-preference problem got sharper, not softer. In-session, `priest` and the workflow share a model and a context, so the plan gate is judged by a **subagent on a different model** — see `skills/priest/SKILL.md` Phase 2e. Without that, `/priest` approving a plan is `autonomy: autonomous` with extra steps.
> - `priest-label` (retired)'s hex-sig labelling is largely obsolete: in-session, disagreement is what you say out loud when `priest` proposes something, not something you type afterwards.

---

## Step 1 — Shadow mode (read-only) — **BUILT**

**Built:** a poller over `.priest/priest-crusher/<branch>/STATE.json` across a target clone (shells out to priest's own read-only `bin/priest-run-list`, which enumerates every worktree). For every run sitting at a `user-approval` / `user-push-prompt` / `auto-continue` state, it classifies the surface, computes what `priest` *would* answer, and appends to `decisions.jsonl`. Then does nothing.

```
lib/classify.jq   the classifier — pure, fails closed to escalate
                               (per-adapter, never lib/ — see PIPELINE.md)
bin/priest-shadow              poll, classify, log, act on nothing
bin/priest-label (retired)               record the human's answer as the label
tests/run-all.sh               every suite + the contract drift check
```

Two things learned in the building that were not in the design:

- **The enumerator is cwd-relative.** It scans the clone it is *invoked from*, so a target is always explicit (`--repo`). Polling from `priest`'s own directory finds zero runs and reports it as "nothing pending" — the wrong kind of silence.
- **Run identity is `(repo, branch)`, not `branch`.** `priest` polls other repositories; a branch name is not unique across clones.

You keep answering the gates yourself. During shadow, **you are the escalation path** — no notification channel is needed, which is why this step is cheap.

**Exit criterion — per class, stated as an interval (R50).** A surface class is licensed when the **95% one-sided upper bound on its own disagreement rate** is at or under `promotion_max_disagreement` (default 15%), over **≥3 classes**, with the aggregate floor of **≥20 logged decisions and ≥20 labels** retained. `bin/priest-shadow --stats` reports each class, its bound, and whether it is licensed.

It was `≥20 labelled rows in aggregate across ≥3 classes`, and that could not license what **R19** requires in either half. The unit was wrong — a class is what gets promoted, and 20 labels over three classes is ~7 each. And the number was wrong: a *perfect* run to 20 licenses only "the true disagreement rate is probably under 13.9%", across all classes at once. Stating a tolerance instead makes the required n a consequence of the arithmetic, and makes a class with observed disagreements pay for them in sample size.

**And there is a second condition the old criterion had no way to express: the labels must carry ≥2 categories.** Every human label in the corpus is `approve`, and at one category the agreement rate is not a weak reading — a constant classifier that reads none of its inputs scores 100%, and the chance-corrected statistic is exactly zero. `--stats` blocks promotion on it. It is not satisfied by accumulating more of the same: getting a rejection into the corpus is an action someone has to take, deliberately.

**Added to the exit criterion:** the sample must include the classes Step 2 is about to *act* on — specifically `gate-b-self-inflicted` and `convergence`. Both are listed in DESIGN §3 as needing no judgment, and neither has been shadowed. The very first real classification this poller produced was a `gate-b-self-inflicted` park on a run whose human had explicitly granted a bounded continuation — a disagreement, on n=1. A class Step 2 promotes to acting without shadow evidence is not a mechanical class, it is an unmeasured one.

**Risk:** none, and it is tested rather than asserted: `tests/shadow.test.sh` checksums a fixture clone before and after a poll and fails if a single byte moved.

---

## Parallel track — the final review (G7) — **BUILT**, and deliberately ungated

Not a step. It sits beside the ladder rather than on it, and it was built while
Step 1's exit criterion was still unmet (`bin/priest-shadow --stats`: 5 decisions
at the time, against an aggregate floor of 20 and, since R50, a per-class bound
none of the classes clears). That needs justifying rather than assuming, because `CLAUDE.md` gates
"Step 2 onward" on that criterion.

**The gate protects one thing: `priest` deciding in a human's place before
agreement has been measured.** Every step below adds deciding power — that is what
makes them dangerous and what the evidence is for. The final review adds none:

| | |
|---|---|
| Decides anything | no — explicit no-veto, `SKILL.md` 2h |
| Promotes a surface class | no |
| Consumes the calibration corpus | no — it writes no `decisions.jsonl` row |
| Writes to the run | no — read-only diff, same flags the gates hash with |
| Produces | a report a human reads before the work becomes shared |

So it is the one capability that is *safer built early*: until it exists, `priest`
can report that every gate passed on a diff nobody independently read. The ladder
below is unchanged, and Step 2 is still blocked on Step 1's criterion.

**Where it fires** is not where GOALS first said — see GOALS §D, "Before the merge
gate was the wrong trigger". 20 of 24 real runs have no merge gate.

---

## Parallel track — the retrospective (2i) — R0, R1, R2 **BUILT**; R3-R5 open

Also not a step, and ungated for the same reason G7 is: **none of R0–R5 adds
deciding power.** They add *reading*. `SKILL.md` 2i asks what nobody knew at the
start of a run that the run then paid for, and **R43** binds the answer — the
retrospective reports what a run should have been *given*, never what `priest`
should be allowed to *decide*. A pass that has just explained ten rounds of
rework is the most persuasive possible moment to argue for less gating, and it
would be arguing from a process signal. `docs/RULES.md:123` carries the rule and
its rationale; this track inherits it whole.

Evidence base: [`RETROSPECTIVE.md`](RETROSPECTIVE.md) — §1 the loop is finding
the *fixes* rather than the change, §3 the work-type table, §4 the 423 parked
entries with 0 reads.

| | Status |
|---|---|
| **R0** — 2i emits a structured block (`work_type`, `loop_cause`, `context_gaps`) instead of prose | **BUILT** — `lib/schema/retro.schema.json` pins the six fields; `SKILL.md` 2h asks the reviewer for the three judgments and 2i carries the literal block |
| **R1** — the rows persist: a nullable `retro` object on `priest-send`'s envelope, plus local persistence that survives a pruned clone (**not** `decisions.jsonl`) | **BUILT** — `bin/priest-retro` (retired) records one row per run to `retro.jsonl` in *this* repo, gitignored; `priest-send`'s envelope reads it as a nullable `retro`, ids only |
| **R2** — `bin/priest-prior-art` (retired) | **BUILT**, exit criterion met |
| **R3** — the cell table becomes computable | **open** · dependency on R1 now satisfied; blocked on rows accumulating, not on code |
| **R4** — the proposal to `priest-crusher-plugin` | **open** · depends on R2 only |
| **R5** — the falsification | **open** · entry-gated on time |

**R3 — the cell table.** `RETROSPECTIVE.md` §3 was computed by hand from a
one-off jq sweep. Make it a reading over stored rows: the `work_type × repo`
table, statistic `required_after_r1`, **n printed beside every cell** and **no
mean below n=5** (**R8**). *Exit:* the table reproduces from `retro` rows, and
cells that are currently one-repo hypotheses print as hypotheses (**R12**).

**R4 — the proposal, and none of it is `priest` code.** C1 belongs in the
plugin's own Phase 1: `priest-crusher` reading its own `.priest/priest-crusher/` followups for the
blast radius it just computed. Rule 0 clean — it needs no *dispatched* run — delivered
by **Route A** (**R45**) and never by a handover hint. What `priest` contributes
is the evidence — 354 parked entries across 50 runs, 0 reads, the `cdc` chain,
and R2's measured extraction rate proving the read is mechanically possible. What
it does not contribute is the implementation, or an argument that the plugin
should do this *for the dispatcher*. *Exit:* the proposal is filed with its own
merits stated and its own evidence attached. **Whether it is accepted is not this
repo's exit criterion and must not be written as one.**

**R5 — the falsification.** *Entry, all four:* R4 landed behind a flag · both
arms inside **one** plugin revision · **≥15 runs per arm** in a single
`work_type` cell · R1 rows present for all of them. *Measure:*
`required_after_r1`, within the cell, within the revision. **The honest cost,
stated so it is not rediscovered as a disappointment:** no power calculation has
been run and the variance does not invite one — 22 runs, rounds spanning 1–12. At
roughly 50 runs across 11 clones per corpus window, ≥15 per arm is a **quarter,
not a week**. *What falsifies it:* `required_after_r1` unchanged where C1 fired
with a confirmed non-empty prior-art block — which `RETROSPECTIVE.md` §1 already
interprets: findings created by the *fixing* rather than missed in the *planning*
are untouched by any pre-run context, and the lever is inside the fix loop
instead. That outcome is reported, not re-explained.

The track's own "Never" list is not restated here: R45, "no step edits a run's
files or `STATE.json`", and "no hook, ever" are `CLAUDE.md` invariants already,
and `tests/no-silent-invocation.test.sh` is the check for the last one.

---

## Parallel track — buying autonomy without spending quality (A0–A4)

The third ungated track, and the one whose steps are **renumbered A0–A4 here on
purpose**: `USE-CASES.md` §8 wrote them as "Step 0–4", which collides with the
numbered ladder below and has already been read as the same sequence. It is not.
A0–A3 add no deciding power — capture, free autonomy, cheap autonomy,
instrumentation — so none is gated on Step 1's exit criterion. **A4 is, and
hard.**

Full specification, including what is forbidden as a quality measure (§2.1), the
four surviving signals (§2.2), the control group (§3), and the cohort definition
(§5.5): [`USE-CASES.md`](USE-CASES.md), which also owns rules **R29–R40**.

| | | Gated on Step 1 |
|---|---|---|
| **A0** — capture: `bin/priest-capture` at **every** escalated surface, floor classes included — the would-be answer recorded before the escalation (`would-be`), joined with the human's answer (`human`) into one row `{run, surface, class, would_be, human, would_be_at, at}` in `(claude)/priest/decisions.jsonl`, outside every clone. Capture only: no rate, no licence. **BUILT** for the capture itself; the exit below is unmeasured | *Exit:* every escalation over three dispatched runs has its row — a pending record left in `capture-pending/` is a miss, and `priest-inquest` reports it per run | no |
| **A1** — free autonomy: the §5.2 read ladder, the normalised dimension vocabulary with escalating fall-through, a blind-spot ledger so each future one is a work item rather than a mood | **BUILT.** *Exit as written:* "the three fail-open runs escalate; H1 rises above 95% or the ladder is wrong." *Exit as measured:* **five bare-required runs escalate** (not three — that count was a 33-run reading and the frozen corpus is 60), and **H1 for the disclaimer field is 52/52 = 100%**, up from 47/52 = 90.3%. See [`BLIND-SPOTS.md`](BLIND-SPOTS.md) §1 | no |
| **A2** — cheap autonomy: audit which **reversible** surfaces still resolve to `ask` (`push` alone is one gate per run on 28 of 36). **No new policy key for any irreversible surface, ever.** | *Exit:* A1 is a real number | no |
| **A3** — the quality instrument: Q1 content-addressed from git, Q3 from the G7 verdict already produced, Q4 from `dimensions[]`; backfill over the corpus | **BUILT.** *Exit as written:* "Q1 reproduces the `cdc` cluster (**R21**); Q1/Q3/Q4 have baselines with named samples." *Exit as measured:* Q1 **16/45 = 35%** [21.9%, 51.2%], Q4 **10/45 = 22%** [11.2%, 37.1%] with readability **45/59**, Q3 **n=0** — see below | no |
| **A4** — promotion with the hold-out: `policy/gate-matrix.json`, versioned, per-cell route + hold-out fraction; every change records the n, the agreement and the ΔQ that justified it, read from the rows A0's `priest-capture` appends to `decisions.jsonl` (`would_be` against `human`, per `surface` and `class`); demotion automatic. Only `class: earnable` cells are candidates — `floor` rows are captured and never promoted | *Entry:* for the cell in question, a threshold and minimum n that nobody has decided yet (the owner left both open) **and** grade ≤ G1 · Q baseline exists · feedback latency < review interval · hold-out wired. Never a whole column at once | **yes** |

**A3's exit is met, and Q3's baseline is a zero sample rather than a zero rate.**
Two of the three readings were already latent in data nobody had queried, and the
third had no data at all — which is the distinction the exit criterion is easy to
blur. Q1 needed no detector change: `bin/priest-rework` (retired) already reproduces the
`cdc` disqualification on real state (`not-landed`, 0 measurable, and the report
names that cluster as §2.2's validation target itself), so its slice was recording
the baseline with its sample. Q4 needed a reading built on a field the classifier
already normalises — `10/45 measurable = 22%`, with a **published readability rate
of 45/59** because seven runs declare a risk that cannot be decomposed and seven
more wrote nothing, and neither may be counted clean. Q3 needed a **store**: the
verdict had only ever existed as a free-text argument to `priest-send`, so the
baseline is `n=0` and the tally says the corpus is empty rather than printing `0%`.
That is the same supply problem the sequencing note below describes for labels, in
a second place: the instrument is built, and only dispatched runs fill it.

One defect worth recording because a test caught it and prose would not have: the
first version of `priest-void-floor` (retired) applied the n≥5 refusal to the Q4 rate and
then printed a `100%` readability figure one line above it, on a three-run corpus.
A rate is a rate — **R8** binds both.

**A1's two numbers are not the same number, and the smaller one is the honest
headline.** Closing the disclaimer blind spot made **5** runs decomposable and
moved **2** from `judge` to `escalate`. The gap is not a shortfall — the other
three were already escalating for reasons the fix does not touch (`016` via
`clause_heavy`, `006`/`039` via the fail-closed `phase1-preapproval` branch).
Reporting only the 5 would claim a routing change that did not happen; reporting
only the 2 would hide that the field is now readable for every downstream reading
that needs it. An earlier draft of this work claimed **4** newly-escalating runs;
that came from a harness that forced `plan_assembled` true while rewriting corpus
states, which made two runs appear to sit at a gate they never reach. Recorded
because a rewrite that normalises away the thing being measured confirms whatever
it was built to find — and this one nearly did.

**The sequencing problem, said out loud — do not re-diagnose this as a design
gap.** `priest-shadow` writes `snapshot: null` on every row
(`priest-shadow:168,230`) and `priest-label --next` (retired) selects only rows carrying a
snapshot, because **R28** says a row with no gate-time snapshot has no blind view.
**Polling cannot produce labels.** Only dispatched runs calling
`priest-decide --snapshot` (retired) could. A0–A3 are worth doing regardless — they are about the rule and
the instrument, not the corpus — but A4 waits on runs actually being driven, and
`--stats` will read `not met` until they are. That is a **supply problem**.

---

## Parallel track — a local decision model, shadow first (L0–L3) — **proposed, unbuilt**

**What it is.** [Laya](https://huggingface.co/convaiinnovations/laya) (Apache-2.0,
421M, ModernBERT-large) takes a state plus typed questions and returns one answer
per question with a probability, in one forward pass. It generates no text and
plans nothing. It runs on this machine, as a library or as `laya-serve` (a local
HTTP endpoint), so a gate state never leaves the machine.

**Why this is a track and not a step.** It re-opens the agreement corpus that the
telemetry retirement closed, and nothing else on this page can supply that corpus
today. The sequencing problem above is still the whole problem: only real,
answered gates produce labels. This track produces them without changing a single
route.

**What its own card says, which sets the order:**

- The base checkpoints are **near chance** on typed decisions zero-shot (0.362
  against a 0.461 majority baseline). The 0.766 figure is after fine-tuning on the
  benchmark's own split. **Nothing here is worth anything before L2.**
- It ships **over-confident**. Its probabilities are unusable until a temperature
  is fitted per (question type, option count) on our own labels.
- Its act/escalate output carries **no signal** (AUROC 0.30). Never read it.
- Its `noul` (yes/no) type can follow its labels rather than the input. Ask every
  question as a two-option `choice`.
- A public field test, where it was used to play Doom, agrees on two points. One
  focused yes/no question works where the same option inside a long list never
  wins. And it stayed safe only with deterministic overrides on top, each one
  logged. It never found a level's exit, so it has no place anywhere that needs a
  plan.

**Where it is asked, all of it.** If this comes in, it earns its dependency by
answering at every point below, not one:

| Point | Question (one per call, two options) | Who decides |
|---|---|---|
| each gate priest stops at | could this be answered without a human? | the human, always, until L3 licenses that class |
| Phase 0b stage proposal (**R65**) | does this task need `priest-lurker` / `priest-ripper`? | the human confirms until the class is licensed (none is today), `basis` recorded |
| `priest-ripper` sizing | one task, or a split? | the human, since the split gate has no exception |
| `priest-lurker` | is this item relevant to the task? | not a gate. It filters, and the filter is logged |
| `priest-gleaner` | is this finding real or noise? | not a gate. It ranks, and drops nothing |
| a run in flight | does this run look stuck? | nobody. It can only produce a notice |

**The rule that bounds all six:** its output may only make priest **more**
careful. It can turn an `answer` into an `escalate`, never the reverse. The route
still comes from `lib/classify.jq`. The merge gate, a clarify Asked bucket and an
unresolved INCONCLUSIVE AC never reach it at all.

| | | Gated on |
|---|---|---|
| **L0** — shadow log: at each point above, ask, record the answer and `confidence` next to what the human did, act on nothing | *Exit:* rows at all six points, and ≥2 label categories at every gate class (the Step 1 condition, for the same reason) | nothing |
| **L1** — calibrate: fit one temperature per (type, option count) on L0's rows; report ECE with its n | *Exit:* ECE and n published per class. `n=0` is reported as `n=0` | L0 |
| **L2** — fine-tune on L0's rows; compare with the base checkpoint on held-out rows | *Exit:* beats the majority-class baseline per class, with an interval | L1 |
| **L3** — license a class to downgrade, by Step 1's rule (**R50**): the upper bound on disagreement ≤ `promotion_max_disagreement` | *Entry:* Step 1's criterion, for that class alone. Never a whole column at once | **Step 1** |

**Constraints paid rather than waived:**

- **The rows are identified.** They hold other people's ticket and message text,
  exactly like a context bundle. They are gitignored, local, and never sent.
- **`laya-serve` binds `0.0.0.0` with no auth by default.** Bind it to
  `127.0.0.1`, or don't run the server at all.
- **No trigger may call it.** Triggers only speak, and asking a model at a gate is
  deciding-shaped even in shadow. It runs inside `/priest` or a command a human
  types.
- **A Python runtime comes in with it.** That is the real cost for a shell-and-jq
  repo. It stays behind one command that fails open when the model is absent,
  so no path through priest *requires* it.

**What would kill it:** L0 runs for weeks and a gate class still has one label
category, or L2 does not beat the majority-class baseline. Either one means
deleting the track, not tuning it further.

### The notes loop — what the model is for beyond gates

Gate decisions teach the model *when to ask*. The larger payoff is speed and
quality across runs: what broke, what fixed it, which approach worked. **The
model cannot hold that knowledge.** It picks from options and writes nothing. So
the notes are text, written and read by the LLM, and the model's only job is to
**sort them and choose which ones to hand over**.

| Piece | Who | Where |
|---|---|---|
| write notes after a run (error → cause → fix, approach, cost) | `priest-gleaner` | the harvest files: `LESSONS.md` (per project), `PITFALLS.md`, `PROCESS-RULES.md` |
| tag each note (phase, kind, real or noise) | the model | on the note |
| pick the notes relevant to a new task | the model, one "relevant?" call per note | before Phase 1 |
| use them | the LLM, in the plan | the run |
| approve a plan built on them | **the human** (**R52**, seeded run), until the seeded-plan class is licensed — none is today | the plan gate |

**It fits V4, and it goes after the blocker V4 names.** V4 waits on notes being
servable, and `kind` is unassigned on nearly every entry. Tagging `kind` is a
fixed-option question, which is the one thing this model does in 30 ms. The tags
it writes are still proposals: measure them against a human's tags on a sample
before anything retrieves on them, for the same reason L0 comes before L3.

**An example.** Invented, to show the shape, not taken from a run.

*Run 1 — "Add CSV export to the reports page."* The fix loop took 3 rounds,
because date output differed between the CI timezone and the local one. Review
flagged a whole export being loaded into memory. 48 minutes to handover.
`priest-gleaner` writes:

```
note-1  tests fail on date output → cause: timezone → fix: TZ=UTC in test setup
note-2  large export loaded into memory → fix: stream rows
note-3  3 fix rounds, all caused by note-1
```

The model tags them:

```
note-1  phase=fix-loop  kind=env/test     real=yes
note-2  phase=review    kind=performance  real=yes
note-3  phase=fix-loop  kind=summary      real=yes
```

*Run 2, two weeks later — "Add PDF export with a generated-on date."* Before
Phase 1, the model asks "relevant to this task?" of every stored note:

```
note-1  timezone   → yes  0.91
note-2  streaming  → yes  0.84
note-47 Slack API  → no
…197 others        → no
```

Two notes reach the LLM instead of two hundred. The plan sets `TZ=UTC` and
streams from the start, so the fix loop that cost three rounds last time does not
happen. Because priest seeded the run, its plan goes to the human rather than to
priest's judge.

**What it measures itself by** is what `METRICS.md` already records: time to
handover and tokens per step, on seeded runs against unseeded ones. That is a
cost reading, never a quality verdict (`COST.md`). A note that stops matching
leaves its file, by the harvest files' own rule.

### Where the notes live — public, project, private

This repo is public, and a general note is worth most when everyone gets it. The
rule that decides the rest is already an invariant: **never commit another
project's identity.** A note written straight from a client run carries repo
names, paths and people, so it can never be published as written.

| Tier | What goes there | Visible to |
|---|---|---|
| **public** — `docs/notes/*.yaml` in this repo | lessons true in any project ("date tests break on timezone") | everyone |
| **project** — the project's own `LESSONS.md` | lessons tied to that project's files | whoever can see that project |
| **private** — a local, gitignored store | raw notes from runs, and every row L0–L2 train on | this machine only |

**A note moves up by hand, never on its own.** Raw note → a human strips names,
paths and client details → an ordinary commit to `docs/notes/`. The model may
*propose* "this looks general". Deciding to publish is the human's call, because
publishing is irreversible in the same way a merge is.

**One shape in every tier**, so the same checker and the same tagging work
everywhere:

```yaml
id: tz-date-tests
kind: env/test            # closed list, so the model can tag it
phase: fix-loop
applies_when: "tests compare formatted dates"
symptom: "tests pass locally, fail in CI on date output"
cause: "CI timezone differs from local"
fix: "set TZ=UTC in test setup"
evidence: "2 runs, repo-A and repo-B"   # neutral labels, never real names
scope: general            # general | project
added: 2026-09-23
still_true: 2026-09-23    # leaves the file when it stops matching
```

One file per note rather than entries in one long file. A file per note can be
validated alone, reviewed alone in a PR, and contributed by someone outside the
project. `PITFALLS.md` and `PROCESS-RULES.md` stay as the human-readable index
until the notes folder has earned replacing them.

**What stays private whatever else happens:**

- **The training rows.** They hold real ticket and message text.
- **The fine-tuned model.** A model can reproduce text it was trained on, so
  publishing one trained on private rows publishes the rows. A public model
  would have to be trained on public notes only.

**Unbuilt:** the folder, the schema file and its checker. The checker's first job
is refusing a note in the public tier that names a path outside this repo.

> **Note — no vector or graph database, and when that changes.** At tens to a
> few hundred notes, YAML files and `jq` are enough, and the model already does
> the retrieval: scoring 200 notes in one batch is about 1.5 s by its published
> per-question latency, and it reads the task and the note together rather than
> comparing embeddings. A database file also cannot be reviewed in a diff or
> scrubbed line by line, which the public tier needs, and it adds an install step
> a fresh clone should not have. Links between notes are fields (`supersedes:`,
> `related:`), not a graph store.
>
> **What would change it:** thousands of notes, where scoring every one takes
> minutes per task. Then a vector search picks the top few dozen and the model
> chooses among those. Even then, the index is a local, gitignored file rebuilt
> from the YAML by one command, and the YAML stays the source of truth. Deleting
> the index loses nothing.

---

## Step 2 — Act on the mechanical classes only

**Build:** the resume loop (DESIGN §1) wired to act on the classes that need no judgment:

- crash resume (`crash`), ≤2
- fix-loop budget ack (`loop-budget-ack`), ≤1 then park
- second-`self_inflicted` park (`gate-b-self-inflicted`)
- convergence park (`convergence`)

All deterministic, all reversible, no LLM in the path. Plus `flock`, `timeout`, resume cap, cost cap.

**Flakiness retry is struck from this list.** It was listed as mechanical, but the signal is not there when it is needed: `state.quality` is *assembled at Phase 5* (`phase-5-handover.md:131`), so `quality.flaky` is still its initialised `false` while a mid-loop clause-4 surface is happening. Mid-loop, the clause exists only in the TRACE `priest-crusher:surfaced` summary — prose, which `priest` does not read. A mid-loop flakiness surface therefore lands in `unclassified` and escalates, which is correct. `lib/classify.jq` keeps a `flakiness` branch, but it only fires for a run already at handover.

Reviving it as an acting class needs a structured mid-loop signal that does not exist today, and Rule 0 forbids asking the plugin for one.

The classifier already emits all five. What Step 2 adds is the **caps**, which shadow mode deliberately does not apply: "≤2", "×1", "≤1 then park" are counted across invocations, so they need `decisions.jsonl` as state, not just as a log. `lib/classify.jq` emits the class default and says so.

Two corrections to carry in from Step 1:

- Read `gates.loop_budget.reason` before acting on a park class. A run a human explicitly granted a bounded continuation on is not a run to park on the next pass.
- Convergence must read **both** loops. `gates.gate_b.passes[]` is the Gate-B loop; `gates.code_review.rounds[]` is the Phase-4 loop and is usually the longer one. The classifier does; a hand-rolled check would likely not.

**Exit criterion:** a week of runs where every intervention was correct and no run was lost or corrupted.

---

## Step 3 — The escalation channel

**Build:** the notifier for the always-escalate classes only (Asked bucket, INCONCLUSIVE AC, destructive op, merge gate, loop-rule clauses 1–3). Bidirectional, bot-token auth. Payload = the Surfacing protocol's status + recommendation + reasoning + resume command.

Still zero auto-decisions on judgment classes. This step exists so escalation is proven before anything depends on it as a fallback.

**Exit criterion:** escalations reach you, are answerable from a phone, and resolve the run on reply.

---

## Step 4 — Hand it the Phase-1 plan gate

**Build:** the LLM judge — separate process, **different model**, reading PLAN.md + critique + risk block. Three-way output. Confidence used only as a one-way downgrade to `escalate`.

Records every decision to `assumptions[]` with a `dispatcher-*` kind so the human at the merge gate sees what was decided in their absence.

**Entry criterion:** shadow-mode agreement on `plan-approval` is high enough to justify it — a measured number from Step 1's log, not a feeling.

---

## Step 5 — Promote further classes on evidence

Only classes where the calibration log shows sustained agreement. One at a time. Each promotion is a config change plus a note in the log recording the agreement rate that justified it.

---

## The vision track — [`VISION.md`](VISION.md), and what each item is really blocked on

Added because the direction changed, and because "not built yet" was hiding four
quite different reasons. Most items here are `decided, unbuilt`; none of them is
next-by-default, and the ordering below is by **what unblocks the most**, not by
enthusiasm. (It read "every item" until V10, and was already false: V1 and V6 are
stamped **Built** on this track and V3b is struck through, which is a
contradiction rather than a looseness. V10 carrying two statuses is only the
newest way the word was wrong.)

**V3a — shrink what core knows about the plugin.** *Built.* The `adapters/<name>/` layer was collapsed into `lib/` rather than
finished: it charged a boundary's price for half a boundary's value, and the half
it did not deliver — *invoke* and *locate state* as data — was the half it
advertised. Collapsing moved no logic and deleted the claim.

What remained was the actual leak, and each part of it is gone. Core resolved the
plugin root by a priest-crusher-named hook script and executed it to enumerate runs
— it now recognises the plugin's own manifest name and enumerates with
`bin/priest-run-list`. The state path was a literal in `bin/` commands; it is named
in five `bin/` commands, **in comments only** — the last two code literals, in
`bin/priest-pending` and `bin/priest-plan-summary`, went with this step. The history
of that figure: six — down from sixteen, since `priest_run_root` / `priest_state_path` in `lib/priest-lib.sh` now name the run root once and four commands ask them instead, and up by two again as capabilities moved in from the plugin: `bin/priest-run-list`, the run enumerator, spells the layout it enumerates, and `bin/priest-gc` names it in prose. **`priest-gc` names it in PROSE only** — it prunes the run directory of a worktree it removes and asks `priest_run_root` for the path, so it is in the state-path count without being in the leak the running figure measures. `CONTRACT.md` §6 rows 1 and 2 were prose; both are declared once in
`lib/priest-paths.sh` now, and row 1 is printed by `priest-preflight` as `workflow=`,
which Phase 1 invokes.

Exit, and how it was met: the literals go down, with a measurement re-established.
`tests/leak-counts.test.sh` re-counts the running figure — layout literals on a line
that runs — which is **zero**, and it only believes a zero after a probe shows the
counter still counts a planted line. What it does not hold is the SET: a new
command that names the layout raises the figure without declaring itself.

**V3b — remove the wrong-way dependency.** ~~*Ready to build now, and small.*~~
~~**Withdrawn — nothing to build.**~~ **Built, on the withdrawal's own premise
turning out to be false.**

It asked for a guard around the fork's unconditional `priest-*` call in Phase 1,
so that the plugin would work with `priest` off `PATH`. It was withdrawn on the
ground that `priest-crusher` is part of `priest` and is never distributed alone,
so the state could not occur and the guard would be dead code.

**That premise is false, and `docs/VISION.md` V3b says so.** The root installer
does ship both, but `plugins/priest-crusher/install.sh` is a checked-in
standalone installer that links the plugin's own skills and **none** of priest's
commands — so a build where the plugin is present and the command is absent is
reachable. VISION recorded the falsification and declined to re-decide V3b as a
side effect, asking instead for *"someone looking at V3b deliberately"*.

**That look happened, and this is its outcome.** Both calls the workflow makes
into priest are now fail-open by name: `priest-run-list` in the resume dispatch,
and `priest-plan-summary` at the plan gate, which is the one this entry was
about. The guard is not dead code, because the state it guards is reachable.

**AP3 is unchanged and is still the permission** — depending on an installed
command is allowed; depending on a run being *dispatched* is not. What this entry
no longer claims is that the dependency cannot fail.

**V3 — the scenarios themselves.** *Ready to build — V3a, which it waited on, is built.* Code-review-only, docs,
refactor. A scenario is a route through the adapter, so it changes obligation 1 and
none of the other four. **R53** already fixes the part that would otherwise get
decided by whoever built it: the human names the route until the scenario-naming class is licensed (none is today), so it belongs in the Phase
0b prompt and may never be inferred from the task text.

**V6 — the architect role.** *Built.* `design` on every decomposition: the same
three-way verdict the plan gate returns over a plan — `conforms` /
`contradicts` / `not-assessable`, under **R25** (quote it or drop it) and **R26**
(nothing written down is `not-assessable`, and that changes no routing) — run over
a *decomposition* instead. Locator, procedure and reasoning in
`skills/priest-ripper/references/architect.md`; shape validation in `bin/priest-decompose`;
15 cases in `tests/priest-ripper.test.sh`. Both things not to get wrong were held: it
reports and never routes (`priest-ripper` still has `n=0`), and the plan-gate half stayed.
`design` is required, so an absent verdict cannot read as `not-assessable` (**R3**).

**V4 — carry insights forward.** *Blocked on distillation, not on effort.* **R52**
settles the design: `priest` may hand a run what earlier runs recorded, and a plan
whose input it seeded escalates rather than being judged. The retrieval side is
already built in three pieces and wired into nothing. The blocker is the corpus —
`priest-ledger --health` (retired) reports the servable fraction and `kind` is unassigned on
nearly every entry, which is the same input `LEDGER-PLAN.md` Steps 6 and 7 wait on.
Manufacturing rows to clear it would corrupt the one corpus that measures it.

There was also a guard to change **deliberately**: `tests/prior-art.test.sh` (deleted) asserted
that no path in the protocol feeds prior art into a handover, until it was deleted
with the findings corpus. Nothing enforces that now. That is the intended sequence, not an oversight — its own comment
says the assertion has to be changed deliberately so that adding the route becomes
a decision about which route.

**V5 — the emissary shape.** *Blocked on V7 being lifted, which is a human's call,
not a build step.* `PIPELINE.md` now carries the three obligations on top of a
stage's four: gate every emission, be idempotent or be un-resumable, record what
left. Nothing posts externally today and nothing should until someone decides
otherwise, per source.

**V1 — the third mode.** ***Built.*** `bin/priest-intervene` (retired) acts on a run in
flight. It reached the front of this list rather than the back, which reverses
the ordering argument below, and the reversal is worth recording rather than
quietly correcting: V1 was last *because* it is the only item that adds a new
deciding power over the hardest place to measure a mistake. What changed is not
that the argument got weaker but that **R55's price was paid in the mechanism
instead of in the sequence**. The licence is checked per class at the moment of
use — `priest-shadow --licence <class>`, the same arithmetic `--stats` publishes
— so an unlicensed class refuses whatever any roadmap says, and `--force`
requires a written reason and records `licensed: false`.

That is a different safety property from "build it later", and in one respect a
better one: a gate in a document is satisfied once, by whoever decides the
moment has come, while a gate in the command is satisfied on every call. It is
worse in another, and the worse half should not be smoothed over — **the corpus
that licences are computed from is small, and every class is currently
unlicensed**. Run `priest-shadow --stats` for the numbers. What the third mode
does today, on this machine, is refuse; `--force` is the only way through, and
it is countable afterwards.

**What did not move with it.** L1 and L2 are refused *before* the licence is
read and *even under `--force`* — the merge gate, a clarify Asked bucket and an
unresolved INCONCLUSIVE AC are not refused for want of evidence, so no amount of
it buys them. L3 did not move: an intervention is a directive the run applies to
itself, proved by checksum in `tests/intervene.test.sh` (deleted) rather than by reading
the source.

**L8 was lifted in the same change**, which was not on this track at all and is
recorded here so the two are not confused. L8's lift admitted one `SessionStart`
notice, bounded to notifying — `RULES.md` **R70**; priest now ships four bounded
triggers (the notice, the skill banner and the worktree-cleanup nudge, which may
only speak, and the metrics-mark hook, which may only record local marks). That bought a notifier for
the escalations `GOALS.md` §6 said reached nobody; it bought no deciding power,
and the bound is what keeps those separate.

**V8 — hierarchy.** Not a build item. `open`, recorded in `PIPELINE.md`, and the
thing that would settle it is a named case where the one-level hierarchy actually
blocks something. **V10 is not that case** and does not move this entry: it
changes how `priest` invokes the workflow, not who may call whom, and its own
section answers V8's three constraints rather than V8.

**V10 — the workflow behind a boundary, the *gate relay*.** ***Built*** — requirement
and mechanism both, in `skills/priest/SKILL.md`. The name is the handle: work built on this
says `gate relay`, so a withdrawal can find its dependents. The requirement — a
gate reaches the human through state the caller reads, never through the
boundary's account of itself, and the boundary may not answer one — is settled
and written in `PIPELINE.md`. `skills/priest/SKILL.md` implements it: Phase 1
spawns the workflow into a subagent, identifies the run from priest's own
before/after snapshot of `priest-run-list`, and reads its state with
`bin/priest-gate`.

**A spike has already run, and it narrowed what remains.** An earlier draft of
`PIPELINE.md` specified how a boundary would detect a gate — which state to read,
which outcomes to hand back on, which Stop-hook release valves leave evidence. It
was cut after three adversarial passes each found a blocker in it, the last
decisively: the plugin registers its anti-stall hook on `Stop` only and **nowhere
on `SubagentStop`**, so inside a subagent boundary that hook never runs. Eleven
expert passes over the prose missed it; one `grep` of `hooks.json` settled it.

The spike then answered the question the specification was guessing at: **a
subagent cannot answer a gate**, so gate *detection* was never the hard part. Two
inputs are still missing, and they are narrower than "a demonstration":

1. Whether `decision: "block"` is honoured on `SubagentStop` at all — the harness
   documents that event's output as `additionalContext`. Settle this before
   designing a fix.
2. An observed hand-back at a real gate, which the spike deliberately did not
   attempt: arming it needed a write into a tracked worktree and could have
   blocked the calling session for 25 turn-ends.

And a fix is not one line: a `SubagentStop` registration changes
`tests/no-silent-invocation.test.sh`, which currently asserts that event's
absence, in the same commit.

And a boundary fixes only the workflow's share of the main thread: priest's own
share has a separate structural cause (no quiet way to wait), so this is not the
whole of the problem it was reached for.

**V9 — the flow's knobs.** Partly built; `SETTINGS.md` is the map. The open piece
is the *unit* of adjustment — one more flat key per knob, or a named profile that
sets several at once. If V3 lands, "code review only" is exactly such a profile,
so V3 and V9 should be decided together rather than in sequence.

**V11 — business value.** *Partly built.* **Built:** `priest-lurker` drafts, the
Phase 0b prompt proposes under **R65**, the dispatch record carries, and
`priest-ripper` maps each child to the value. **Decided, unbuilt, blocked on
nothing but the build:** the plan-gate check that an acceptance criterion
observes the value signal, and the final verdict — both were split out and
parked, not landed. The two limits are part of the decision, not later polish:
the in-run verdict is *capability delivered*, never *value realised*, and it is
report-only with no veto.

**V12 — `priest-prowler`, QA as a stage.** *Built.* The stage, the removal of the
QA station from `priest-crusher`, the smoke list, the prod rung and the pipeline
wiring (`skills/priest/references/stage-prowler.md`) have all landed. Two parts
wait on inputs **by design, at run time**: the prod rung runs only when a human
re-enters it through `/priest-resume` after a deploy, and anything past public
logged-out reads needs the repo to supply a test account. **Every reopen
escalates, and nothing measures agreement** — the corpus that would have is
retired — so there is no mechanism by which that changes, and none is promised.

---

## Never

**The merge gate.** Irreversibility stays human. This is not a later step.

**And two more the vision does not touch.** `VISION.md` V1 stages exactly one limit
(`GOALS.md` L9), and **L8** — `priest` never runs unless a human invoked it — has
been lifted: priest ships four bounded triggers that may only speak or record
(`CLAUDE.md`, the triggers invariant). The other seven (L1–L7) survive permanently —
among them, a clarify Asked bucket and an unresolved inconclusive AC are never
auto-answered. Cron and launch agents stay forbidden: an owner you did not invoke,
on a machine nobody is sitting at, is a poller.

---

## Out of scope until plan-gate agreement is measured

The **outer loop** — reading `outcomes.jsonl` across runs, diagnosing pipeline-level failure patterns, proposing changes to `priest-crusher-plugin` itself, proving them against `eval/verifier-eval.js`, opening a PR.

It is a genuinely good idea and it is *not* next. A dispatcher that has not yet demonstrated it can answer a plan gate correctly has no business rewriting the pipeline's prompts. When it does start: patches must pass the eval before landing, and prompt memory must be pruned as well as appended, or SKILL.md accretes into scar tissue that degrades the thing it was meant to improve.

---

## Open questions

- **Task intake — and one blocker inside it.** `priest` currently assumes runs exist; it resumes, it does not spawn. Where runs come from is still open, but the option this document used to name is gone: **`priest-crusher-plugin` has no `AUTONOMOUS-MODE.md`**, in `main` or in deleted history, so there is no board adapter to reuse. Intake is unbuilt on both sides.

  The blocker to solve first is not the adapter, it is Phase 1. The plugin fails open on every headless prompt — first-run setup, telemetry, visual assets, the Phase-5 docs ask, the Phase-9 release ask — **except** the clarify router (`phase-1-preamble.md:241`, "ALWAYS FIRST, MANDATORY"). Both of its branches are the only writers of `clarify_forward_pending`, so a headless run that reaches it produces neither the router nor the marker, and the questions survive only in the model's context. CONTRACT §3.1's fail-closed inference detects *that a stop happened*; it cannot recover *what was asked*. Per Rule 0 this may not be fixed by adding a plugin field.

  The escalation-rate health signal (>40% = intake problem) only becomes actionable once intake is owned.
- **Does `loop_cause` survive contact with a second labeller?** (retrospective track) It is a judgment produced by one model reading one run, and nothing measures whether two readers agree — an unreliable cause field would make R3's table confident noise. Cheapest check is `priest-label` (retired)'s own shape: collect a human's cause on a handful of runs and compare. Not scheduled, because R0 must produce rows before there is anything to disagree about.
- **Is `cli-text-pipeline` a work type or a repo?** (retrospective track) n=7 over 2 clones, both of them ours. R3 answers it or keeps printing it as a hypothesis; no third option.
- **Where does the paste-ready block for Route B live** so a human finds it a week later — the 2i report only, or a file in the clone? Unresolved, and it decides whether C2–C5 are usable or merely printed.
- **Which model judges.** Different family is the textbook answer for self-preference bias; different-model-same-family is the practical floor. Needs a decision before Step 4.
- **Queue policy.** One run at a time, or N in parallel across worktrees? Affects the cost cap and the `flock` granularity. Note that `--repo` is repeatable, so the poller is already multi-clone; only the *acting* loop needs the decision.
- ~~**Where the calibration log lives.**~~ **Settled:** uncommitted, at `(claude)/priest/decisions.jsonl`, shaped by `lib/schema/decisions.schema.json`. It is per-dispatcher, not per-clone — and for a while it was not: it defaulted to the *priest checkout*, so every checkout kept its own, and the corpus was split across the install and the dev clone with zero rows in common. The path is now machine-wide, which is what "per-dispatcher" always meant. It is also the outer loop's only corpus, because the plugin's ledger records no human surfaces at all (DESIGN §5).
