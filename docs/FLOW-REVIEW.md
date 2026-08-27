# FLOW-REVIEW — is each step necessary, and is it doing its job?

A step-by-step audit of the flow in [`FLOW.md`](FLOW.md), asking three questions
of every step and answering each from evidence on this machine rather than from
the prose that specifies it:

1. **Do we need it?** — name the failure it prevents. If nothing can be named, it
   is a cut candidate (the repo's own **R20**, applied to itself).
2. **Is it doing the job?** — has it fired, on real runs, and did the artifact it
   promises exist afterwards?
3. **Is anything holding it up?** — a test, or only the paragraph that describes
   it.

**Status: for review. Nothing in here has been applied.** Every claim carries the
command that produced it, so a disagreement can be settled by re-running it
rather than by argument.

**Measured 2026-08-27** against: `decisions.jsonl` (22 rows, 11 runs, 4 repos,
2026-08-06 → 2026-08-25), `final-review.jsonl` (3 rows), `retro.jsonl` (2 rows),
`~/.claude/priest/errors.jsonl` (1000 rows), the 35 suites in `tests/`, and the
published readings in `ROADMAP.md`, `USE-CASES.md`, `COST.md` and
`BLIND-SPOTS.md`. Sample sizes are small and are printed everywhere they matter —
below the repo's own n-floor a reading is *not reported*, and this review does not
promote one to a verdict just because it is the only number available.

## Verdict vocabulary

| Verdict | Means |
|---|---|
| **KEEP · proven** | it has fired on real runs, the artifact exists, and something other than prose holds it up |
| **KEEP · unproven** | the argument for it is sound and it is load-bearing, but no evidence yet says it works. Names a supply gap, not a defect |
| **FIX** | the step is right; its implementation, its collection path, or its enforcement leaks |
| **MISSING** | the flow implies work that no step performs |
| **CUT candidate** | nothing names the failure it prevents, or nothing consumes its output |

Nothing in the flow scored **CUT candidate**. Four commands *outside* the flow did.

---

## Summary — all steps

| Step | Verdict | One line |
|---|---|---|
| 0 · resolve root + adapter | KEEP · proven | 34 assertions in `plugin-root.test.sh`; the "missing `adapters/` is not a failure" clause came from a real misfire and prevents a blocked run |
| 1 · four pre-flight checks | **FIX** | the pin-only branch is firing **right now** (`exit 3`, every field check `ok`), and the suite's own drift line is prose-vs-prose by its own admission |
| 2 · the one prompt | KEEP · proven, claim needs qualifying | the zero-prompt path is real but unreachable on defaults: **4 items** prompt on a fresh install |
| 3 · optional stages | **FIX + MISSING** | says "two stages"; there are three. `gleaner` has a config key that **nothing reads at run time** and 0 references in `SKILL.md` |
| 4 · hand over verbatim | KEEP · proven by construction | the risk (pre-planning, rewriting) is real and unenforceable by test — correctly left to review |
| 5 · structured state only | KEEP · proven | the classifier refuses prose at the source, so the rule is enforced where it is read |
| 6 · classify | KEEP · proven | the best-tested part of the repo (`classify.test.sh`, 53KB, both directions per class) |
| 7 · route + the caps | **FIX** | the caps exist **only in prose**. No counter, no test, and the classifier says outright it cannot count |
| 8 · escalation payload | KEEP · unproven | 7 rows carry a human's own words, so the channel works; nothing measures whether a payload was answerable without opening the repo |
| 9 · the plan gate | KEEP · proven | 61 assertions; **3/3** agreement where labelled, **2/2** on exception escalations, and a measured 40% escalation rate — the pass-through fear is disproved, not assumed |
| 10 · record twice | KEEP · proven | the step with the most measured failure history, now refusing unscoreable rows. **17 of 22** rows carry verdict + snapshot; the 5 that do not are `shadow` rows, by design |
| 11 · loop | KEEP · proven | trivially, and it is where 2f being inside the loop is enforced |
| 12a · final review (G7) | KEEP · unproven | 3 rows / 2 runs, **all `delivers`** — the numerator has never been exercised. Cost is 1 spawn of ~15 on the measured heavy run, so removal cannot be argued on cost |
| 12b · retrospective | **FIX** | 2 rows, `context_gaps: []` on **both**. The field carrying the step's whole purpose has never been populated |
| 12c · report | KEEP · proven | `analyze.test.sh` enforces R3/R4/R5/R9, including that section 3 prints `none` rather than vanishing |
| 12d · offer suggestions | KEEP · unproven | the step whose output is *changes to other repos* **leaves no trace at all**. No store, so no count of offered vs applied |
| 12e · offer to send | KEEP · inert by default | `telemetry_endpoint` is unset out of the box, so this resolves to one line and moves on. `--errors` would currently ship 1000 test-suite rows |
| 12f · close with open decisions | KEEP · proven | short, and the only thing it can get wrong (re-asking) is what it exists to report |
| stop conditions | KEEP · proven | eight, each mapping to a classifier branch or a non-negotiable |
| invariants | KEEP · **one gap** | the single-egress claim is asserted against `curl`/`wget`/`nc`/`socat`/`/dev/tcp` — and `bin/priest-release` runs `git push` |

**No step in the flow is redundant.** The removable weight is all *outside* it:
eight built commands that neither `SKILL.md` nor `FLOW.md` reference, one of them
`NOT IMPLEMENTED` and one whose header describes behaviour it does not have.

---

## Ranked actions

Ranked by leverage, in the repo's own suggestion format. Each names the failure it
prevents, because one that cannot is not worth approving.

```
[bug] tests/run-all.sh — export PRIEST_ERROR_LOG to a temp file for the whole suite
  prevents: the test suite destroying the only instrument that measures which
            refusals real people hit. ~/.claude/priest/errors.jsonl currently holds
            1000 rows spanning 70 MINUTES (16:29–17:39 today) — the suite's own
            failure fixtures — and the 1000-row cap has already evicted whatever
            real history was there. Top `die` messages are fixtures:
            "label must be one of…" x45, "unknown op 'not-a-real-op'" x37,
            "no such adapter: no-such-adapter" x12.
  scope:    priest, one line. tests/error-capture.test.sh already sets the var
            per-invocation, so the pattern exists — it is simply not applied suite-wide.
  evidence: jq -r '.ts' ~/.claude/priest/errors.jsonl | sort | sed -n '1p;$p'
            grep -rln 'PRIEST_ERROR_LOG' tests/     # → 1 file of 35

[bug] bin/priest-contract-drift --repin, then commit lib/priest-lib.sh + docs/CONTRACT.md
  prevents: every run today taking Step 1's exit-3 path for a reason Step 1 says is
            not a question. Noise at a gate is how a real drift eventually gets
            waved through.
  scope:    priest, two files, one command.
  evidence: bin/priest-contract-drift; echo $?   # → 3, every field check `ok`,
            cache carries 0.41.0 against the pin

[improvement] A cap reading — Step 7's counts, derived from the log priest already writes
  prevents: the only place priest has ACTING authority being bounded by the
            dispatcher's memory. "crash → resume at most twice" and
            "loop-budget-ack → grant at most once" appear in SKILL.md and FLOW.md
            and NOWHERE ELSE: no counter, no store, no test — and classify.jq states
            in its own comments that it cannot count. A resumed session starts the
            count over at zero and nothing notices.
  scope:    priest. The data is already there: decisions.jsonl rows carry
            (repo, run, surface), so the count is one jq — a `bin/priest-caps
            --repo --run` reading, or a per-run block in priest-analyze.
  evidence: grep -rn 'at most twice' bin/ lib/ tests/    # → nothing
            jq per-surface counts: crash x1, convergence x3 (three DISTINCT runs),
            gate-b-self-inflicted x1, loop-budget-ack x0 — no violation yet, so this
            is an unrealised risk, not a live defect

[bug] Decide what `gleaner` is, and make the docs and the key agree
  prevents: a built stage nobody can reach. skills/gleaner/SKILL.md, bin/priest-report,
            lib/schema/report.schema.json and a `gleaner` config key all exist;
            SKILL.md references gleaner ZERO times and FLOW.md Step 3 says "the two
            optional stages". So the key is unread at run time and stage 3 runs only
            if a human types the command.
  scope:    either wire it into Step 12c and the Step 2 prompt (it writes no decision
            row, so it grants no authority and needs no gate), or state that it is
            out-of-band and retire the key. Both are small; leaving it is the
            expensive option.
  evidence: grep -c gleaner skills/priest/SKILL.md   # → 0
            grep -rn gleaner bin/ | grep -v priest-report   # → the registry only

[improvement] 12b — distinguish "the reviewer returned no gaps" from "there were none"
  prevents: the retrospective's whole purpose going unrecorded while reading as
            clean. Both rows on disk carry context_gaps: [], so the field that
            answers "what did nobody know at Phase 1" has never once been populated —
            and a null is indistinguishable from a genuine zero, which is the exact
            distinction this repo makes for flags_raised.
  scope:    priest-retro renders the two differently; 12a's brief makes the block
            mandatory rather than additional.
  evidence: jq -c '{run, context_gaps}' retro.jsonl   # → [] on both rows

[improvement] Give 12d a trace
  prevents: the one step whose output is a change to ANOTHER repo leaving no record
            of what was offered or accepted. Every other step in the flow writes
            somewhere; this one writes nowhere, so "were the suggestions any good"
            is unanswerable in principle.
  scope:    an `op` in operations.jsonl (the vocabulary is closed, so this is a
            schema + registry + test commit) — which is also the correct store:
            applying a suggestion is an operator action with no absent human, so it
            is unscoreable and must not touch decisions.jsonl (R49).
  evidence: operations.jsonl does not exist; priest-amend and priest-withhold have
            never been invoked

[improvement] Restate the single-egress invariant to match what the test checks
  prevents: a true claim being read as a wider one. bin/priest-release runs
            `git push origin HEAD` and `git push origin v<X>`;
            tests/no-silent-invocation.test.sh greps curl|wget|nc|telnet|ncat|socat
            and /dev/tcp, so a push passes it. The release tool pushing priest's OWN
            tags is defensible — the wording "the only command that can open a
            socket" is what is not.
  scope:    one sentence in CLAUDE.md and FLOW.md ("no command transmits RUN DATA
            except priest-send"), plus naming priest-release in the test as a
            deliberate exception.
  evidence: grep -n 'git push' bin/priest-release ; sed -n '215p' tests/no-silent-invocation.test.sh

[improvement] Retire or re-scope the eight unwired commands
  prevents: dead weight reading as capability. Neither SKILL.md nor FLOW.md mentions
            priest-census, priest-harvest, priest-inquest, priest-plan-summary,
            priest-purge, priest-reconcile, priest-release or priest-sustain.
            Two are worse than unused:
              · priest-reconcile — its own header says "NOT IMPLEMENTED; refuses."
              · priest-sustain — header says it "Resumes a run by invoking the
                plugin's own resume mechanism"; the code prints the commands and
                exits 0, --directive only echoes to stderr, and RESUME_AT /
                REPO_STORE are computed and never used. Its tests assert that it
                exists and has a --help.
            priest-inquest is also the top producer of `err` rows (414 of 694).
  scope:    a short "out-of-band commands" section for the ones that are real tools
            (harvest, census, purge, report, estimator, prior-art, rework,
            void-floor), a header fix for sustain, and a decision on reconcile.
  evidence: the inFLOW/inSKILL/hasTEST sweep in "Method" below

[question] `kind=err` is not measuring what it claims
  prevents: nothing yet — this is a reading, not a fix, and it needs a decision.
            The design says `die` is a usability signal and `err` is "a defect,
            nobody was expecting this". On the current 1000 rows, 425 of 694 `err`
            rows are a bare `return 1` / `return 2`, and most of the rest are
            command substitutions that legitimately fail (`ROWS="$(collect | jq …)"`,
            jq calls carrying 2>/dev/null). So `err` is largely recording shell
            control flow.
  scope:    unknown until the log is clean — which is why the first action above
            comes first. Re-read the same query after one week of real use before
            changing the recorder.
  evidence: jq -r '[.cmd,.kind]|@tsv' ~/.claude/priest/errors.jsonl | sort | uniq -c | sort -rn | head
```

---

## Step-by-step detail

Only the steps whose verdict is not a clean **KEEP · proven** are argued below.
The rest are in the summary table with their evidence, and padding them out here
would train a reader to skim past the ones that matter (the repo's own **R16**,
applied to a review of itself).

### Step 1 — the four pre-flight checks · **FIX**

**Do we need it?** Yes, and the split it enforces is the valuable part: gate on
`exit 3` and on nothing else. Three specific traps are written down because each
was hit in a real session — a multi-option gate built from a finding that exits 0,
a gate on another run's history (unclearable, because the fix would mean editing a
run's state from outside it), and reading silence from the version check as
"up to date".

**Is it doing the job?** Partly, and the part that is not is live:

- `bin/priest-contract-drift` exits **3** on this machine today, with **every
  field-level check reading `ok`** and the plugin cache carrying `0.41.0` against
  the pin. That is precisely the pin-only case the step says is *not* a question —
  so today, every `/priest` run takes the exit-3 path for a reason that resolves
  with one command. **Action: `--repin`, commit both files.**
- `tests/run-all.sh` invokes the checker with **no `--loaded` and no `--scan`**,
  and the checker says so itself: *"the data checks did NOT run — only prose was
  compared to prose."* The suite therefore cannot fail on the drift class that
  matters most. This is not obviously fixable in the suite (it has no clone to
  scan), but it should be stated once rather than discovered per reader.

**Anything holding it up?** `auto-update.test.sh` (63), `contract-repin.test.sh`
(38) and `plugin-root.test.sh` (34) — 135 assertions between them, all passing.
Strong on the mechanics.
Nothing tests the *gating rule* (that a `warn` does not become a question), which
is a judgement and correctly left to review.

### Step 2 — the one prompt · KEEP, with the claim qualified

**Do we need it?** Yes. The failure it prevents is documented in its own section:
six interruptions for one task, none needing anything the run produced.

**Is it doing the job?** The mechanism is right and well covered
(`one-prompt.test.sh`, 32 assertions, including that `apply_suggestions` refuses
`always` and that no key exists for any of the four hard stops). But the headline
claim — *"if every row resolves, there is no prompt"* — describes a **configured**
user only. On defaults, measured from the registry and from `priest-policy get`:

| Item | Default | In the prompt on a fresh install? |
|---|---|---|
| push | `ask` | **yes** |
| docs_update | `ask` | **yes** |
| release | `ask` | **yes** |
| apply_suggestions | `ask` | **yes** |
| send | `ask` | no — excluded while `telemetry_endpoint` is unset, which is the default |
| lurker / ripper / gleaner | `off` | no |
| auto_update | `background` | no |

So a first run prompts **four items**, and the zero-prompt path opens after four
`priest-policy` / `priest-config` commands. The step already names those commands
in the prompt, which is the right design. **Suggested wording change only:** say
"four on defaults, none once four keys are set" — a promise that reads as
unconditional and is not will be read as broken by the first user.

### Step 3 — the optional stages · **FIX + MISSING**

**`lurker` and `ripper` are fine.** Both have a validator that fails closed
(`--require-profile` exit 3 ⇒ re-gather; `--check` exit 0 means well-formed and
*not* approved), both are off by default, and `ripper`'s human gate has no
`--approve` flag to route around. `route-sources` passes 8 assertions.

**`gleaner` is the finding.** It is stage 3 in `PIPELINE.md` and in `CLAUDE.md`
("all three stages are off by default"), it has a skill, a validated artifact
schema, a deterministic half in `bin/priest-report` measured at 641 rows over the
60-run corpus — and:

- `skills/priest/SKILL.md` mentions it **zero times**;
- `FLOW.md` Step 3 is titled *"The two optional stages"*;
- the `gleaner` key in `bin/priest-config` is read by **nothing at run time**.

A key nobody reads is worse than a missing key: `priest-config set gleaner on`
succeeds, changes nothing, and reports success. Either wire it in — it writes no
decision row, so it grants no authority and needs no gate — or say it is
out-of-band and retire the key.

### Step 7 — route, and the caps · **FIX**

**Do we need the caps?** Yes, and more than any other line in Step 7: `answer` is
the *only* outcome where priest acts, and the caps are the entire bound on it.
"A third crash is a real problem, not a flake" is the failure being prevented.

**Is it doing the job?** Unknown, and structurally so. The caps live in exactly
two places — `SKILL.md` 2c and `FLOW.md` Step 7 — and:

- no counter is stored anywhere (`grep -rn 'at most twice' bin/ lib/ tests/` →
  nothing);
- `classify.jq` states in its own comments that it emits the class default and
  cannot count;
- no test asserts any cap;
- a new session has no memory of the previous one's grants.

The corpus shows **no violation yet** — `crash` x1, `loop-budget-ack` x0, and the
three `convergence` rows are three *distinct* runs, each parked or escalated once.
So this is an unrealised risk, not a live defect. It is ranked third because the
data needed to close it is already on disk: rows carry `(repo, run, surface)`, so
the count is one `jq` away.

### Step 8 — the escalation payload · KEEP · unproven

The channel works: **7 rows carry a human's own words** in `human_reason`, and
`--stats` reads **6/7 agreement** over the labelled set. What is unmeasured is the
step's actual claim — that the payload is answerable from a phone. There is no
signal for that and probably should not be a metric; it stays a review property.
Worth noting only so the summary is not read as "verified".

### Step 12a — the final review (G7) · KEEP · unproven

**Do we need it?** It is the only pass that reads the work rather than the run's
claims about it, and `ROADMAP.md` argues its ungating carefully: it decides
nothing, promotes no class, consumes no calibration corpus, writes nothing to the
run.

**Is it doing the job?** The plumbing is right — and better than the prose
promises. `bin/priest-final-review --tally` dedupes by `(repo, run)` and takes the
last row, so the three rows on disk correctly read as **2 runs**, and the recorder
warns when a run already has a verdict. That is 12a's "if it already ran, reuse the
result" enforced at the store rather than trusted to the dispatcher.

The unproven half: **all recorded verdicts are `delivers`**. Q3 is *"not reported —
n=2, below 5"*, which is the correct refusal, but it also means the negative path
has never been exercised: no `shortfall` has ever been recorded, so nothing
demonstrates the step can produce its own numerator, and nothing has tested the
hardest rule attached to it (that a `shortfall` is recorded and reported intact
while a standing `push` policy ships the branch anyway).

**Can it be removed on cost?** No, and this is worth stating because it is the
obvious objection. `COST.md`'s measured heavy run lists G7 at **1 spawn** against
6 for Phase-4 review and 4 for Gate B, in a run whose subagents totalled ≈911k
tokens. The final review is among the cheapest passes on the page.

### Step 12b — the retrospective · **FIX**

**Do we need it?** It answers the one question 12a does not: what nobody knew at
Phase 1 that the loop then discovered one round at a time. `RETROSPECTIVE.md`'s
own reading — that most required findings are `reopened` and most arrive after
round 1 — is the argument, and it is why the default hypothesis is *fix-induced*.

**Is it doing the job? Half.** Both rows on disk carry the derived arithmetic and a
`loop_cause` (`original-defect`, `coverage-claim`), which is the step working. Both
also carry **`context_gaps: []`** — so the field that holds the step's purpose is
empty on 100% of its rows. Two readings are available and the row cannot tell them
apart:

1. the 2h reviewer never returned the block (a collection defect), or
2. it returned gaps that **R42** dropped for want of a quoted finding (the rule
   working as designed).

The repo already makes exactly this distinction for `flags_raised` — null when no
clause could fire, rather than 0 — and the same treatment belongs here. Also worth
noting: both rows are `work_type: cli-text-pipeline`, so the cross-run cell table
`ROADMAP` R3 wants has n=1 cells and cannot yet be read.

### Step 12d — offer the suggestions · KEEP · unproven

**Do we need it?** Yes — the section's own argument is the right one: an analysis
that lists three defects and goes quiet has handed the user a to-do list and
called it oversight. The approval discipline around it (AP1–AP5, no `always`
value, the `dispatcher-only` label restated at the moment of approving) is the
most carefully specified part of Phase 3.

**Is it doing the job?** Unknowable as built. This is the only step in the flow
that **writes nothing**: no store records what was offered, what was labelled
`dispatcher-only`, or what the user accepted. So the question a reviewer would
most want to ask — were priest's suggestions any good — has no data behind it, and
`GOALS`' own "own-merits" discipline cannot be audited after the fact.

`operations.jsonl` is the right home (an applied suggestion is an operator action:
no absent human, no counterfactual answer, unscoreable, and therefore must not
touch `decisions.jsonl`), and it currently does not exist on this machine at all —
`priest-amend` and `priest-withhold` have never been invoked.

### Step 12e — offer to send · KEEP · inert by default

Correct as specified, and currently a no-op: `telemetry_endpoint` has **no
default**, so the step resolves to *"say so in one line and move on"* on any fresh
install, and the `send` key is unreachable from the Step 2 prompt for the same
reason. That is the intended design (no default endpoint, no bundled token, because
pseudonymised is not publishable) — worth recording so nobody reads "0 sends" as a
defect later.

One live consequence: `priest-send --errors` would today transmit **1000 rows of
test-suite fixtures**. Fix the first ranked action before anyone sends errors.

### The invariants — one gap

Seven of the eight assertions hold as stated. The gap:

> `ASSERT priest-send is the ONLY command in the repo that can open a socket.`

`tests/no-silent-invocation.test.sh` greps for `curl|wget|nc|telnet|ncat|socat`
and `/dev/tcp`. `bin/priest-release` runs `git push -q origin HEAD` and
`git push -q origin "v$NEXT"`. Both facts are fine; the sentence covering them is
not. It is priest's own release tooling, human-invoked, pushing priest's own tags —
so the fix is wording plus a named exception in the test, not a code change.

---

## Method, and how to re-run it

```bash
# the corpus
wc -l decisions.jsonl final-review.jsonl retro.jsonl
bin/priest-shadow --stats
bin/priest-final-review --tally
jq -c '{run, loop_cause, work_type, context_gaps}' retro.jsonl
jq -r '[.surface,.outcome,(.verdict//"-"),.mode]|@tsv' decisions.jsonl | sort | uniq -c

# the error recorder
jq -r '.kind' ~/.claude/priest/errors.jsonl | sort | uniq -c
jq -r '.ts'   ~/.claude/priest/errors.jsonl | sort | sed -n '1p;$p'
jq -r 'select(.kind=="die")|.message' ~/.claude/priest/errors.jsonl | sort | uniq -c | sort -rn | head
grep -rln 'PRIEST_ERROR_LOG' tests/

# the pre-flight
bin/priest-contract-drift; echo "exit=$?"

# defaults
sed -n "/^PRIEST_CONFIG_KEYS='/,/'\$/p" bin/priest-config | awk -F'|' 'NF>=4{print $1, $3}'
bin/priest-policy get push; bin/priest-policy get docs_update; bin/priest-policy get release

# is each built command in the flow, and is it tested?
for c in $(ls bin/); do
  printf '%-22s FLOW=%s SKILL=%s tests=%s\n' "$c" \
    "$(grep -c "$c" docs/FLOW.md)" "$(grep -c "$c" skills/priest/SKILL.md)" \
    "$(grep -rl "$c" tests/ | wc -l | tr -d ' ')"
done
```

## What this review did not check

Its absence would read as coverage, which is the same rule Phase 3's report
section 8 follows.

- **It did not read a diff.** Whether any step produced *good* work is 12a's
  question, and this review takes 12a's own verdicts at face value.
- **It did not drive a run.** Every claim about what a step does at a live surface
  comes from the rows it left behind, not from watching it.
- **It did not re-derive the published baselines** (Q1, Q4, A1's readability, the
  round arithmetic). Those are cited from `USE-CASES.md`, `ROADMAP.md` and
  `BLIND-SPOTS.md`, not recomputed, and where they are below the n-floor they are
  reported as refusals rather than as numbers.
- **It cannot separate "never fired" from "never needed"** for the 12 surface
  classes absent from the 22-row corpus. Their near-miss fixtures in
  `classify.test.sh` are the only evidence they behave, and that is a test, not a
  run.
- **It did not audit the adapter's own workflow** — only priest's supervision of
  it. `plugins/crusher/` has its own `RELIABILITY-AUDIT.md`.
- **`kind=err`'s real rate is unknown**, because the log it would be measured from
  is currently 70 minutes of test output. That is why the first action is to stop
  the pollution rather than to change the recorder.
