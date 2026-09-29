# The pipeline — workflows, stages, and what `priest` may wire together

> **Telemetry retired.** The decisions, retrospective, final-review and findings-ledger
> stores, and the twenty-one commands that read and wrote them, were removed. Passages
> below that name those commands or stores describe machinery that no longer exists;
> they are kept because the reasoning still explains why things are shaped as they are.
> What priest measures now is in [`METRICS.md`](METRICS.md): time to handover, extra time
> after it, tokens per step, and escalations per run.


`priest` began as a dispatcher for **one** gated workflow. `priest-lurker` and `priest-ripper`
are not that shape, and pretending they are is the design smell this document
exists to prevent.

[`VISION.md`](VISION.md) adds two things to this document's job. **V5** wants a
component that *writes* to a source it read, which neither existing contract
covers — so there is a **third shape** below, the emissary, specified and
unbuilt. A **fourth**, the spike (**R64**), is specified below too, for work whose
output is knowledge rather than a change; it is not a stage, and the section says
which mechanisms it must not reuse. **V8** asks whether components should be able
to call each other at all, which this document records as an open question and
deliberately does not answer — and the two specified stages below note that
adding to a flat list answers it in practice. *What a boundary around the
workflow must satisfy*, below, answers V8's three constraints **against a
different question** and leaves V8 itself open; it says so in its own words, and
this pointer exists so a reader meeting the constraints twice knows why.

## Two contracts today, and two that are specified

|  | **Workflow** | **Stage** | **Emissary** — R54 | **Spike** — R64 |
|---|---|---|---|---|
| Example | `priest-crusher` (`lib/*.jq` + `plugins/priest-crusher/`) | `priest-lurker`, `priest-ripper`, `priest-gleaner` | none yet. A posting `priest-lurker` (V5) is the first | none yet |
| Shape | a long-running workflow that **yields** and waits | a bounded producer that **runs to completion** | a producer that also **emits** to a system outside this machine | work that **runs code to answer a question** and is then discarded |
| priest's job | stand at its gates, answer or escalate | invoke it, validate its artifact, carry it forward | validate the artifact, then **gate the emission** | invoke it, validate its finding, and never route on it |
| Contract | the five rows of [`CONTRACT.md`](CONTRACT.md) §6 | the four in *Stage obligations* below | the four, plus the three in *Emissary obligations* below | the three in *Spike obligations* below, and **not** the stage's four — a spike is not a stage |
| Writes a `decisions.jsonl` row | yes — one per gate | **no** — see *Why a stage logs nothing* | **yes**, at the emission gate — it is answered in a human's place | **no** — it decides nothing in a human's place |
| Can be resumed | yes, `(repo, branch)` | no; re-run it | **no, and it must not be** — a re-run would post twice | no; re-run it, or discard the question |
| Status | **built** | **built** | **specified, unbuilt.** Gated by V7 — nothing posts externally for now | **specified, unbuilt.** Nothing is a spike today |

A workflow has gates because code that edits your repository over an hour
has moments where a human must be able to say no. A stage has none because it
produces a document, and the moment to say no about a document is when you read
it. Giving a stage gates would manufacture yield points that exist only so priest
has something to stand at.

## What a boundary around the workflow must satisfy — the gate relay

**Nothing holds anything in this section.** No test reads it; the doc-consistency
suites that would have were deleted. Every claim below is checkable against the
file it cites and is held by a reader doing that, which is the weaker of the two
things `CLAUDE.md` permits — naming the test, or saying plainly that there is
none. This is the second, and the section is deliberately short for that reason:
what survives is the requirement and the arguments that were checked against the
files they cite. The mechanism reasoning that used to sit here was cut, and the
subsection below says why.

[`VISION.md`](VISION.md) **V10**. The *requirement* below is **`built`**, and so
is the mechanism — both were `decided, unbuilt` and `open` until the boundary
landed. **`skills/priest/SKILL.md` is the authority for what happens today**, and
it now spawns the workflow into a subagent, reads the run's own state with
`bin/priest-gate`, asks the gate question in the main thread, and re-enters by
resuming the run. This section is the contract that change was built against;
where the two disagree, the skill wins and this is stale.

**Two sentences here were false the moment it landed and are corrected rather
than deleted**, because what they got wrong is worth keeping: this section used
to say Phase 0c *"invokes the workflow inline and synchronously"* and that
`skills/priest/SKILL.md` was *"untouched and owned by another task, so its
justification still reads as written"*. Both were true when written. The second
is the more instructive: a doc that records another file's staleness is itself a
claim with a shelf life, and nothing was watching this one.

**Why anyone wants one.** The workflow is most of what a dispatched run puts in
front of a human, and almost none of it is addressed to them. Over one dispatch,
`bin/priest-transcript` read priest's half at 15 blocks against a workflow half
**above 98%** of main-thread blocks. Re-count with
`priest-transcript --repo <clone>`. One dispatch is not a rate, and the figure is
quoted as the reading it is.

**The absolute workflow count used to be published here and is not any more.**
It read 302, and a re-count with the command named one line above gave four times
that — transcript directories keep being appended to, so the count rises while
anyone reads it, and priest's own half is stable only because priest stopped
writing to that session. `VISION.md` withdrew the same pair for the same reason;
this was the second copy, and it survived the withdrawal because the sweep that
found it looked in one file. A ratio is what reproduces.

**The requirement, and it is the whole of what is decided.** A gate reaches the
human through **state the caller reads**, never through the boundary's account of
itself. The boundary's permitted move at a gate is to **stop being in the way** —
to hand back, so the caller can put the question to a person. **It may not answer
one.**

**That mechanism, and no other, clears AP3.** `skills/priest/SKILL.md` Phase 0c
**used to give** two reasons for inline invocation, and they needed separate
answers; it now runs the workflow behind the boundary and gives none. The second
reason was that *"a yield-and-return mode added to `priest-crusher` so a dispatcher
could drive it quietly is a field the direct-invocation path never reads"* — the
design smell `CLAUDE.md` names under **AP3**, whose permission is stated in
[`GOALS.md`](GOALS.md). The run's own state is **not a dispatcher field**: a human
typing `/priest-crusher` with no dispatcher anywhere has `expected_next_action`
written and read on every turn by the plugin's own hook. A boundary that reads it
therefore adds **nothing** to the plugin, which is what separates it from the mode
Phase 0c refuses. Any other mechanism would have to add something.

**And AP3's last clause is the sharpest form of that objection, so answer it
directly.** [`GOALS.md`](GOALS.md) AP3 ends: *"Requiring a dispatched run is still
not allowed, and no behaviour may come to depend on a dispatcher reading a
field."* A gate relay does not spend that, because the dependency runs the other
way. The plugin writes its state and acts on it identically whether or not
anything outside the run ever opens the file; nothing the plugin does is
conditioned on the read. What depends on the read is the **caller's** behaviour,
which is where a dependency is allowed to live. The test for any future mechanism
is that one: *if no one is reading, does the run behave differently?*

**Phase 0c's first reason was checked by running a spike, and it is wrong in the
safe direction.** That paragraph has since been **rewritten in
`skills/priest/SKILL.md` itself**, so this is no longer the only record of the
correction and a reader arriving from that file now finds it there. What it used
to say was *"the failure mode is not that it stalls; it is that it answers."* A subagent **cannot** answer: `AskUserQuestion` is not in its tool
list, so it has no channel to a human at all. The requirement's *"may not answer
a gate"* is therefore satisfied by construction rather than by discipline, which
is a stronger guarantee than it asked for.

**The real hazard is the one that sentence dismisses.** A subagent's only move is
to stop — and stopping is indistinguishable from finishing. The harness records
the same completed status with the partial text as the final message either way,
and there is no "awaiting" state a subagent can occupy. So the failure is a
**silent truncation that looks like success**, which is worse than an auto-answer
in one specific way: an auto-answer at least leaves a decision in the record.

**And the anti-stall hook does not fire inside a boundary at all.** A subagent's
turn-end is a `SubagentStop`; `plugins/priest-crusher/hooks/hooks.json` registers
`PreToolUse`, `Stop` and `UserPromptSubmit`, and nothing on `SubagentStop`. The
hook's own logic is sound — run directly against a fixture it returns
`decision: "block"` as designed — so the gap is routing, not logic. **Across
`bin/`, `lib/`, `tests/`, `plugins/` and `skills/`, `SubagentStop` appears on
exactly one line: `tests/no-silent-invocation.test.sh`, asserting its absence.**
(Scoped deliberately — this section now names the event several times, so an
unscoped repo-wide claim would be falsified by the paragraph making it.) Any fix
therefore changes that test in the same commit,
per this repo's own amendment rule, and is blocked on a question nobody has
answered: the harness documents `SubagentStop`'s output as `additionalContext`,
not `decision`, so the existing hook may not work there unmodified.

**Every harness-derived claim above is version-bound** — read from Claude Code
`2.1.278` on one machine. That is the limitation most likely to expire quietly,
because nothing here will start failing when it does.

**Two more the spike named, and they are not in this repo**, because its finding
lives in a run directory under `.priest/`, which is gitignored: the
**separate-session shape was never tested**, and the hook was exercised against a
**hand-built `.git` skeleton** rather than a real repository. The headline
omission is repeated here for the same reason: **no live `Stop` or `SubagentStop`
was observed firing** — the routing claims are read from the harness binary and
from static registration, and the decisive self-test was refused on purpose, since
arming it needed a write into a tracked worktree and could have blocked the
calling session for up to 25 turn-ends.

### The mechanism is `open`, and prose is the wrong instrument for it

**This section used to carry about 180 lines specifying how a boundary would
detect a gate** — which state fields to read, which classifier outcomes to return
on, which Stop-hook release valves leave markers. All of it was cut, and the
reason is worth recording because it is the useful finding here.

Three adversarial passes and eight review rounds went at that specification. Each
of the three passes found a blocker, and the last one was decisive: the whole
argument rested on the anti-stall hook governing turn-end inside the boundary,
and **the plugin registers that hook on `Stop` only — `plugins/priest-crusher/hooks/hooks.json`
carries `PreToolUse`, `Stop` and `UserPromptSubmit`, and no `SubagentStop`
anywhere.** The two boundary shapes that matter are subagent shapes, so inside
either one the hook never runs: the stated reason was false exactly where the
boundary would run, and the markers the specification told a caller to read are
never written there.

**Eleven expert passes over the prose did not find that. One `grep` did.** The
specification was reasoning about runtime behaviour nobody had run, and each round
refined the reasoning rather than testing the premise. So the mechanism half of
V10 stays `open`, and what settles it is named:

> **A spike** ([*Spike obligations*](#spike-obligations--r64-specified-and-unbuilt)):
> run one boundary once, observe what actually happens at a gate, and write the
> mechanism from the observation. Its output is a finding, not a diff.

**That spike has now run**, and what it settled is above: a subagent cannot answer
a gate, its turn-end is a `SubagentStop` the plugin does not register, and the
failure mode is silent truncation rather than auto-answer. It **did not** settle
the mechanism, and the remaining shapes are unchanged:

| Shape | What is still unanswered |
|---|---|
| **Run-to-completion** — one invocation, returns at the end | Still ruled out by the requirement rather than by evidence. A run stops at gates by asking; a boundary that returns only at the end has nothing to relay until it is too late |
| **Re-entered per yield** — hands back mid-run, caller re-enters | The re-entry mechanism exists (`SendMessage` resumes a subagent from its transcript, and it is the *caller's* action). What is unbuilt is the caller-side discipline that makes a hand-back distinguishable from a completion — which is now the load-bearing problem, not gate detection |
| **A separate session** | Untested by the spike, which only observed its own in-conversation position. Whether a detached session receives `Stop` rather than `SubagentStop` is unchecked |

### V8's three constraints, answered by name

V8 is `open` and **this section does not answer it.** A boundary changes the
mechanism of a call `priest` already makes; it adds no peer and gives no component
a new caller. But the section above warns that adding to a flat list answers V8 in
practice, so declining to check would be the same move from the other side:

| Constraint | Does a boundary spend it? | Why |
|---|---|---|
| **The plan gate's independence** | **No** | The boundary governs where the workflow's *output* goes, not what `priest` hands it. Seeding is **R52**'s subject and is unchanged: a run handed a `priest-lurker` bundle still escalates its plan gate rather than having it judged. The plan the boundary relays is the same plan, judged or escalated by the same rule |
| **The denominator of every published rate** | **No — and this is what dictates the design** | A component reachable mid-run *at a gate* becomes a decider, and rows that were never decisions inflate every rate (**R49**). That is exactly why the requirement forbids the boundary from answering: a relay that may only return writes no decision row, because it decides nothing. A boundary permitted to answer would spend this constraint immediately, which is the strongest argument for stating the prohibition in terms of a field a caller can check rather than an instruction a boundary is asked to follow |
| **Resumability** | **No, conditionally** | A workflow resumes on `(repo, branch)` and that does not move: the run's state stays in its own worktree and `bin/priest-attach` still locates it. The condition is that a re-entering boundary must use the workflow's **own** resume path rather than inventing a second one — a boundary with private re-entry state would leave `priest-attach` pointing at something that is no longer the whole story |

### The half a boundary does not fix

A boundary moves the workflow's share of the main thread. It does not touch
priest's own, and priest's own has a structural cause: a dispatcher that may not
end its turn mid-pipeline, and is forbidden to run a command whose output it does
not read, has **no quiet way to wait**. It therefore spends turns marking time,
and those turns are noise in exactly the place this section is about. Any answer
that stops at the boundary moves the noise rather than removing it. Nothing here
fixes that, and nothing should be read as if it did.

## Stage obligations

Four, and a stage that needs a fifth is a change to this interface rather than a
special case:

| # | Obligation | Why |
|---|---|---|
| 1 | **Invoke** — how to start it | Same as row 1 of [`CONTRACT.md`](CONTRACT.md) §6 |
| 2 | **Emit** — one artifact, matching a schema in `lib/schema/` | An artifact priest cannot validate is prose, and prose is what `CLAUDE.md` forbids routing on |
| 3 | **Declare provenance** — every claim carries where it came from | A stage reads things priest cannot re-read. An unattributed claim cannot be checked, and cannot be withdrawn when its source turns out to be wrong |
| 4 | **Declare sensitivity** — what in the artifact is identified | Determines what may be committed, what may be sent, and what must stay on the machine |

## Invoking a priest-owned skill — what a caller owes is **open**

`GOALS.md` **AP3** permits the plugin to invoke an installed priest-owned skill.
What that invocation must do when the skill **cannot be reached** is not settled,
and this section records the question rather than answering it.

**A skill can be unreachable in five ways**, each verified against a file rather
than supposed: the skill loop runs after the command loop and exits on a missing
source or on a `~/.claude/skills/<name>` it does not own; `SKILL_DIR` and
`BIN_DIR` resolve from different variables; a freshly linked skill is not live
until the session restarts; `RETIRED_SKILLS` exists because priest-owned skills
have been renamed, so a clone that has not re-run the installer holds one under a
name nobody invokes; and `plugins/priest-crusher/install.sh` is a standalone
installer that links the plugin's own skills and **none** of priest's. **So a
caller owes *something*.** The workflow's own
engine lookup is the nearest precedent — *"if the engine cannot be located or
errors, fall back to the original current-branch behavior … the picker is a
convenience, never a hard dependency"* — and it covers the **engine**, not an
invoked skill.

**Why the rule is not written here.** The obvious one — *fail open, degrade the
step, do not stop the run* — is wrong for two of the three **stages**, and
finding that out took four adversarial passes. Note the denominator: priest owns
seven skills (`priest`, `priest-resume`, `priest-gc`, `priest-lurker`,
`priest-ripper`, `priest-gleaner`, `priest-settings`), only three of which are
classified below.
**Nothing here classifies the other four** — the run picker and the worktree reclaimer among them — and a reader
must not infer that an unlisted skill is a convenience by omission.

- **`priest-ripper` carries a control.** Its output is always a human gate, with
  no exception rule. Failing open degrades to the no-split path, so the gate
  disappears.
- **`priest-lurker` carries one too, less obviously.** Handing over its bundle
  makes a run *seeded*, and under **R52** a seeded run's plan gate is one `priest`
  may not judge — it escalates. Failing open yields an unseeded run, so `priest`
  judges a gate that was the human's.
- **`priest-gleaner` genuinely is a convenience.** It runs after the work; there
  is no run left to stop.

Note the asymmetry that makes this more than a wording problem: a human who sets
`lurker off` has *chosen* an unseeded run. A stale symlink has not.

**What would settle it:** a per-skill classification of what depends on each
skill's output, and a rule with an arm for each answer. That is analysis of every
component's role, not a sentence — which is why an attempt to state it as one
kept producing a rule that was right about the skill in front of it and wrong
about the next.

## The three stages, as data

Each stage had its own `adapters/<name>/ADAPTER.md` until the adapter layer was
collapsed into `lib/`. Those three files were roughly four-fifths restatement of this document
— each opened by declaring *"a stage, not an adapter"*, which is a file explaining
that it is not the thing its directory means — so the compact part is here, once,
and the arguments stayed with the skills where a reader is already looking.

| | `priest-lurker` | `priest-ripper` | `priest-prowler` | `priest-gleaner` |
|---|---|---|---|---|
| invoke | `skill:priest-lurker` | `skill:priest-ripper` | `skill:priest-prowler` | `skill:priest-gleaner` |
| deterministic half | `bin/priest-context` | `bin/priest-decompose` | none — `bin/priest-smoke` holds its smoke list | `bin/priest-report` |
| artifact | context bundle | decomposition, carrying a size `assessment` | QA report, one entry per rung | issue report |
| schema | `lib/schema/context-bundle.schema.json` | `lib/schema/decomposition.schema.json` | `lib/schema/prowler-report.schema.json` | `lib/schema/report.schema.json` |
| validator | `priest-context --validate` | `priest-decompose --check` | the schema, by the skill as it writes | `priest-report` (validates as it writes) |
| provenance | `findings[].provenance`, cross-checked against `sources[].id` | `tasks[].context_refs` → `findings[].id`, cross-checked when `--bundle` is passed; `rejected[]` records the splits not taken and `fog[]` the decisions not yet phrasable | per observation: the build, the target and how it was reached | the field each row came from, plus `extracted` beside `seen` per source |
| sensitivity | `identified` unless every source is local | **inherited** from the bundle, never recomputed | `identified` | `identified`, with no second value available |
| scope | one profile per bundle | the bundle's | one child run | the run — or every child of a split, as one artifact (`--dispatch`) |
| gate | none | **ALWAYS HUMAN** — no exception rule, no `--approve` flag. Two questions: approve the split, and **choose the run order** | none — but **every reopen escalates**, and a fix is a directive resuming the `priest-crusher` run | none |
| position (`side`, column 8 of `PRIEST_STAGES`) | before the workflow | before the workflow | **after** it, at each child's landing surface — not a `PRIEST_STAGES` row; its key is `prowler_rungs`, and `off` skips it | **after** it |
| writes a decision row | no | no | no | no |
| egress | **NONE** — never committed, never sent. Its PATH is named in the workflow handover, which seeds the run (R52) | none | none | `priest-send` only |

**`position` is data now, and it is the one row code reads to decide something.**
`bin/priest-dispatch --to` derives its hand-off seams from it: every stage placed
`before` the workflow, in order, then the workflow, then the handover. That is why
`gleaner` is not a `--to` destination — it runs after the handover. The seams used
to be hand-written case arms a new stage would have had to find;
`tests/dispatch.test.sh` holds the column and the derivation.

Two cells are load-bearing rather than descriptive. `priest-ripper`'s gate has no
exception rule because it has been measured on nothing, and a bad split fails
**green** — every child passes its own acceptance criteria while the whole is
unfinished. And `priest-lurker`'s `egress NONE` is the current contract rather than a
placeholder: [`VISION.md`](VISION.md) V5 will make it an **emissary**, which is a
change of shape and not a relaxation of this row.

## Two things this section specified as stages — research, and QA

Both were written down as stages in the sense the table above defines: bounded
producers that run to completion, emit one validated artifact, and log no
`decisions.jsonl` row. **Research is still unbuilt. QA was built first as
stations inside the workflow, and is now a stage, `priest-prowler`** — its entry
below records both shapes and why it moved.

What follows is what each owes against the four obligations, written down so the
shape is argued with rather than invented at the moment someone wants one.

### Research — **specified, unbuilt**

A question the repository cannot answer about itself: prior art, an API's current
behaviour, what a library actually does versus what its README claims.

| # | Obligation | How it would be satisfied |
|---|---|---|
| 1 | **Invoke** | `/research <question>`, or as a step of a dispatched run. The QUESTION is the input, not a task — a research stage handed a task would silently become a planner |
| 2 | **Emit** | One `lib/schema/research.schema.json` artifact: the question, the findings, and per finding a claim with its source. The artifact is the deliverable, so a run that read widely and concluded nothing must still emit — an empty findings list with the question restated is a real answer |
| 3 | **Declare provenance** | Per claim, and this is the obligation research most needs: a URL, a file and line, or a command and its output. A synthesised claim with no source is the failure mode of the whole shape, because it is indistinguishable from a recollection |
| 4 | **Declare sensitivity** | Same three-value axis as a context bundle. External pages are `local-only` by default: a fetched page may carry identity that nobody consented to commit, and the bundle rule below is the precedent |

### QA — **built as stations, then moved to a stage**

Exercising a change the way a person would, rather than the way its tests do:
the running UI, the actual flow, the states the acceptance criteria did not name.

**This section used to specify a fourth stage. It was built as a pair of stations
inside the workflow instead, and the departure is the useful part of this entry.**
What shipped was the `priest-crusher-qa` skill plus two call sites in
`plugins/priest-crusher/`: one **pre-handover** (after Gate B, before the Phase-5
commit, against local dev) and one at **Phase 7** (against the deployed preview,
where a finding could still be fixed under an extra exception to the
single-commit rule). Both were opt-in behind a plugin setting that defaulted to
`off`.

**Both stations, the skill and their settings are now removed** (`docs/VISION.md`
V12). QA is the `priest-prowler` stage (`skills/priest-prowler/SKILL.md`), and its
rung setting is `prowler_rungs` in `bin/priest-config`, default `local`. The
workflow keeps its Phase 7 preview check of the acceptance criteria.

**How `/priest` runs it** is `skills/priest/references/stage-prowler.md`: after
the workflow and before `priest-gleaner`, once per child at its landing surface,
local then preview. `prowler_rungs off` skips it. It grades findings by the
(a)/(b)/(c) test and routes nothing; **every reopen escalates to the human**, and
nothing measures agreement that could license routing one without asking. A fix
is a directive that resumes the `priest-crusher` run, never a write to its state.
It is **not** a `PRIEST_STAGES` row — its key has four values rather than
`on/ask/off`, and it owns no `priest-dispatch` transition — so the cost table
below was paid only in part.

The rest of this entry is the history of the station build, kept for its
reasoning. Where it says QA adds no peer, that described the stations; the stage
does add one, and the V8 note below applies to it.

Three things that changed from the spec above, each with its reason:

- **It runs before handover, not after a finished run.** The spec's ordering was
  chosen when QA could only be a stage, and a stage cannot reach inside a run.
  Pre-handover is the one window where a regression costs a fix rather than a
  follow-up run, and that is worth more than the tidiness of the stage shape. The
  spec's other half survives intact: it is **never a substitute for
  `priest-crusher-verify`**, which is the run proving its own criteria. QA asks
  what else broke.
- **It is not a fourth peer, so none of the costs below were paid.** No
  `priest-config` key, no `SETTINGS.md` row, no extra question in the Phase 0b
  prompt, and no ordering statement in this repo became wrong. The settings live
  in the plugin, where the stations live.
- **There is no `lib/schema/qa-report.schema.json`.** Parked observations go to
  the run's existing `followups[]`, which `priest-gleaner` already reads — so the
  report reaches a human through machinery that already existed, and no second
  store holds the same rows.

Obligations 3 and 4 were kept verbatim and are enforced in the skill's own hard
rules: **provenance** — every observation names the build exercised and how it was
reached, because an irreproducible bug report costs more than no bug report; and
**sensitivity** — high by default, screenshots referenced by path under the run's
gitignored `artifacts/qa/` and never inlined, field values described rather than
transcribed. A QA pass touches real screens with real data in them.

**And it leaves V8 exactly where it was.** Adding a fourth peer would have answered
the hierarchy question in practice, as the section below warns. Two stations inside
an existing workflow answer nothing — which is the right outcome for a question
that is deliberately open.

### What a fourth stage costs, measured

Not a reason against research, and not a number to argue with — the point is that
the toll is paid in places the proposal does not mention. **It is also the bill QA
did not pay**, which is the clearest statement of what choosing a station over a
stage bought:

- **The name spreads.** `priest-gleaner` is named in **20 tracked files** as of this
  writing. That is what the third stage cost, and it is the honest estimate for a
  fourth. (The split that commissioned this section measured **21**; the
  difference is one file, `tests/settings-drift.test.sh` (deleted), deleted with the
  doc-consistency suites since. Recording both is cheaper than a reader
  discovering the figure moved and not knowing why.)
- **The settings registry.** Each stage is one key in `bin/priest-config` with
  the `off,ask,on` vocabulary and a default, one row in
  [`SETTINGS.md`](SETTINGS.md), and — because `ask` is one of the three values —
  one more question the Phase 0b prompt may have to carry. That prompt has a
  stated bound; a fourth and fifth stage spend it.
- **The pipeline prose.** Every ordering statement that today says
  `priest-lurker → priest-ripper → workflow → priest-gleaner` becomes wrong rather than incomplete.
- **What it no longer costs.** The dispatch schema names no stage — `stage_plan`
  and `stages` take any key, and `priest-dispatch` refuses one `PRIEST_STAGES`
  lacks — and the `--to` seams are derived from the registry's `side` column. So
  the code side of a fourth stage is one `PRIEST_STAGES` row, one settings key,
  one `artifact_file()` arm (held against the registry by `tests/dispatch.test.sh`)
  and the stage's own skill, deterministic half and artifact schema. A stage with
  behaviour of its own — `ripper`'s recorded order, `gleaner`'s place in the resume
  hints `bin/priest-attach` prints — still carries that behaviour by name, because
  a column cannot say it.

### And this is a decision taken under an open question

V8 — *hierarchy, or free calls between components?* — is `open`, and the section
below says so. **Adding stages to a flat list is an answer to it in practice**:
four peers that only `priest` may call is a one-level hierarchy, chosen by
default rather than decided. Whoever builds research as a stage should know they
are standing on V8 and not resolving it. Nothing here resolves it either.

**QA sidestepped this rather than answering it**, and that was a reason for the
shape as much as the cost table was: two stations inside a workflow that already
exists add no peer, so they take no position on how peers may call each other.

## One reader per question — where discovery lives

The stage/workflow split says what each component *owes*. This says what each one
is allowed to *read*, which is a different question and was for a long time
answered twice: `priest-lurker` read the ticket to build a bundle, and the workflow's own
Phase 1 reconnaissance read the same ticket to build a plan. Two API calls, two
readings that can disagree, and no record of which one the plan was built on.

The line is drawn by **what the question is about**, not by where the answer
happens to live:

| the question | who reads it |
|---|---|
| what the task **is** — the ticket, the Slack thread, the Notion page, the repo history, what earlier runs parked | **`priest-lurker`** |
| what the code **is** — the running UI, the baseline screenshot, a library's current API, live DOM and console | **the workflow's own recon** |

The second half needs a checkout, a browser, or an already-chosen approach, and it
is answered *while planning against a specific codebase*. `priest-lurker` has none of
those: it runs before a worktree exists, and a screenshot with no branch to compare
against is a picture rather than context.

**The workflow keeps its full recon when nothing dispatched it.** `/priest-crusher` typed
directly by a human is a supported path (**AP3**) and has no bundle, so its recon
reads external sources itself in that case. What a bundle buys is **deference, not
amputation** — when one is handed over, recon cites it for the task-side reading
and skips re-reading it, logging which sources it deferred on so a reviewer can see
which half was skipped and why. A bundle **gap** is not a deferral: `unconfigured`
/ `unreachable` / `denied` mean the source was never read, and only `empty` is
evidence, so recon still goes and looks.

## Why a stage logs nothing to `decisions.jsonl`

That ledger is the **calibration corpus**: rows where priest decided something in
a human's place, so agreement can be measured later against what the human would
have said. A stage decides nothing on a human's behalf. Writing stage rows into
it would inflate the denominator of every agreement rate priest publishes with
rows that were never decisions — the same defect `R28` guards from the other
direction, and it would move `ROADMAP` Step 1's exit criterion without producing
a single new judgment.

Stage output goes to its own artifact file. `priest-analyze` (retired) may read it; the
corpus does not.

**An emissary is the one exception, and the exception is the definition.** It
writes a row precisely because it *does* decide something in a human's place: it
decides that a message goes out. That is a counterfactual a human could have
answered differently, which makes it scoreable, which is the whole test **R49**
applies. So the emissary shape does not weaken the stage rule — it is what the
stage rule looks like when the thing being produced leaves the machine.

## Emissary obligations — R54, specified and unbuilt

Three, on top of the four a stage owes. They exist because
[`VISION.md`](VISION.md) V5 wants `priest-lurker` to post comments eventually, and the
worst way to ship that is to widen the stage contract until it fits.

| # | Obligation | Why |
|---|---|---|
| 5 | **Gate every emission.** One gate per destination, answered per emission, never once per run. `priest` may answer it only under a class licence it has actually earned (**R55**) | A comment in someone else's ticket is irreversible in the way the merge gate is irreversible. `PIPELINE`'s stage argument — *the moment to say no about a document is when you read it* — does not reach it |
| 6 | **Be idempotent, or be un-resumable.** Either the emission carries a key the destination dedups on, or the component may not be resumed at all | A stage is re-run on failure. Re-running a post is a second post, and the failure is invisible from here — the destination has it, this machine does not |
| 7 | **Record what left, verbatim, locally.** The text sent, the destination, the time, and who answered the gate | The one artefact that cannot be reconstructed. An emission with no local record is the only action in this system that is both irreversible and unauditable |

**None of this is live.** V7 holds: nothing posts to an external source today, and
the `egress` row of the stage table above reads **NONE**. The contract is written now so
that whoever builds V5 argues with a specification instead of inventing one at the
moment they need it.

## Spike obligations — R64, specified and unbuilt

Three, and unlike the emissary's they do **not** sit on top of the four a stage
owes — a spike is not a stage. A stage is read-only and produces a document; a
spike runs code, writes files, and its answer is what it learned. So it gets its
own numbering, and the relationship to the other shapes is stated rather than
implied.

They exist because a spike is the one kind of work the existing machinery makes
*harder* rather than safer, and the worst way to ship it is to run it as an
ordinary task and then argue about why the gates fired.

**The three mechanisms a spike contradicts, and none of them may be reused.**
Each assumes the work is meant to land, which is exactly what a spike is not:

| Mechanism | Why a spike contradicts it | Why reusing it is worse than not having it |
|---|---|---|
| **The single-commit rule** | A spike's value is often in the attempts it discarded. Squeezing it into one commit either hides the exploration or forces the author to pretend the last attempt was the plan | A tidy single commit of throwaway code reads exactly like a change someone intends to keep |
| **`gates.merge`** | There is nothing irreversible to approve, because nothing is meant to merge | A gate with nothing behind it is one everybody learns to wave through — and then the gate that *does* guard something gets waved through with it |
| **Phase 5 handover** | Handover produces a pull request. A spike's output is a finding | It invites review of code nobody should be reviewing, and spends a reviewer's attention on a branch whose whole purpose is to be deleted |

| # | Obligation | Why |
|---|---|---|
| 1 | **Land nothing, by construction.** The branch is created in order to be discarded, and the contract says so before the work starts rather than after | "We'll decide later whether to keep it" is how a spike becomes an unreviewed feature. Deciding at the end is deciding under sunk cost |
| 2 | **Emit a finding, not a diff.** One artifact, matching a schema in `lib/schema/`, whose content is the answer to the question the spike was run to answer | The diff is the apparatus, not the result. An artifact `priest` can validate is the only form in which a spike's answer survives the branch being deleted |
| 3 | **Name what was not verified.** Explicitly, in the artifact — every check an ordinary run would have made and this one did not | A spike skips the verification an ordinary run owes. Silence about that is what lets a spike's finding be quoted later as though it had been tested |

**None of this is live.** No component is a spike today, nothing in `bin/` or
`lib/` reads a spike artifact, and no schema for one exists in `lib/schema/`. The
contract is written now so that whoever builds it argues with a specification
instead of inventing one at the moment they need it — the same reason the
emissary contract above was written before anything posts.

## The order, and the one gate that is not optional

```
priest-lurker  ──►  priest-ripper  ──►  priest-crusher (×N)  ──►  priest-gleaner
context      decomposition    the gated workflow    issue report
bundle       + HUMAN GATE                           + send
```

`priest-gleaner` is the only stage that runs **after** the workflow, and that placement is
the whole reason it can exist without gates: it reads a finished run, so there is
nothing left to hold. It is also the only stage whose input is priest's own stores
as well as run state — the 2i context gaps and the G7 verdict are priest's
readings, not the plugin's, which is why the emitter adds those rows and the
workflow does not.

Every stage **defaults to `on`**, so the line above is what `/priest <task>` does
out of the box. Each remains a key: `priest-config set lurker off` removes that
step, and all three `off` is straight to the workflow, which is what the defaults
used to be.

That is still consistent with the property `CLAUDE.md` protects for priest itself
— *a thing nobody chose at the moment it acted is indistinguishable from a
dependency* — because the choosing did not disappear, it moved. (That sentence
used to end "has stopped being optional"; priest is no longer optional, and the
property it names is not about optionality but about consent at the moment of
action, which is why the wording moved and the rule did not.) A default a user can read in
`SETTINGS.md`, see named in the one prompt when it is `ask`, and override with one
command is a choice they make once. A step with **no key** would be the thing that
rule forbids, and none of these is that.

What the flip does not license, and this is the half worth guarding: **priest
still never inserts a stage on its own reading of the task.** The default-on
change moved *who set the standing instruction* — the shipped configuration rather
than each user individually — and changed nothing about priest deciding a task
looks like it would benefit.

**Two consequences, both paid rather than waived.** `priest-ripper` now runs on tasks
nobody called big, so it sizes the ask first and records the verdict in
`assessment` — a **pass-through** (one task, the ask restated with criteria) is a
legitimate answer, and manufacturing a split is the failure mode of a decompositor
that always splits. Three rules bound it, each refusing a different way the split
can be wrong. **R60** decides whether the ask was heavy enough to split at all:
`assessment.merged_max_dr` records what the whole ask would score as one task, and
the verdict is derived from it rather than argued beside it — `>= 6` splits, `<= 5`
passes through. **R59** refuses a decomposition whose dependency graph is fully
serial (wave count == task count), because width 1 throughout means the ask was
sequenced rather than split; it carries no exception, since R60 asks the same size
question of the parent and every legal split has already cleared it. **R61** refuses
two tasks with no dependency path between them whose declared `writes[]` intersect:
that pair claims it can run at once and cannot, and each child would verify green
before they collided.

The last two share one asymmetry, and it is the reason both are shaped as they are:
**the disclosure is never what gets refused.** R59 measures waves against tasks and
never the edge count — hub-and-spoke carries more edges than a chain and is the
better shape — because `depends_on` is the floor under the human's chosen order, and
a rule that penalised the edge would make omitting it the cheapest way to pass. R61
names *add the edge* as its first remedy and *merge them* as its second, for the same
reason from the other side: if merging were the only escape, under-declaring a path
would be cheaper than either, and an omission is silent where an added edge is one
line. And `priest-lurker`'s bundle is now handed to the workflow, which
makes the run **seeded**: under **R52** priest escalates that run's plan gate
instead of judging it, so escalation there becomes the common case. Priest gives
up authority in exchange for the run having read the context.

## Scenarios — one pipeline, several routes through the workflow

[`VISION.md`](VISION.md) **V3**: beyond the full task workflow there are narrower
routes — **code review only**, **docs**, **refactor**, and more. **Status:
`decided, unbuilt`.**

The shape is settled even though nothing implements it: a scenario is a **route
through the workflow**, not a new contract. It changes obligation 1 — *how to start
the workflow* — from one invocation into a named set of them, and touches none of
the other four. That matters, because the alternative reading is that each
scenario becomes its own workflow, which would multiply the four obligations that
have nothing to do with which route was taken.

Two constraints, both already rules:

- **The human names the route (R53).** `priest` does not infer that a task "looks
  like" a docs task until the scenario-naming class is licensed on measured
  agreement, and none is today. That is **R44** arriving from the other direction: the human
  names what is *chosen*, the diff names what is *observed*.
- **A route may not invent a gate, and may not remove one.** A review-only route
  still stops where the workflow stops. A route that skipped the plan gate because
  "it is only a review" would be `priest` deciding a scope question by choosing a
  route, which is what R53 forbids.

**No longer blocked on V3a**, which was the reason there was only one route: the
two rows of `CONTRACT.md` §6 that say how the workflow is *invoked* and where its
state *lives* were prose, read by nothing. They are data now — `PRIEST_WORKFLOW`
and `PRIEST_RUN_LAYOUTS` in `lib/priest-paths.sh`, row 1 printed by pre-flight as
`workflow=` and invoked by Phase 1 — so a route extends one declaration rather than
editing core. The route itself is still unbuilt.

### The route shape — **specified, unbuilt**

**A route toggles TAIL steps only: docs, push, release.** Those are the steps
after the code is written, reviewed and committed, and they are the only ones a
route may touch.

**Middle-skipping is refused, and it is refused mechanically rather than by
policy.** `hooks/enforce-gates.sh` early-exits unless `approved` is true
(`enforce-gates.sh:285`) and then refuses the commit unless
`gates.code_review.passed` is true (`hooks/lib/gates/review.sh`) — so a route cannot arrange for a run to reach
a commit with the review gate unset. That is the load-bearing half, and it holds
whatever a route does.

**Be precise about the second half, because it is weaker than it first reads.**
The staleness check binds the gate flag to actual code by comparing
`gates.code_review.reviewed_diff_sha` against a fresh `git diff <base>` — but it
is deliberately **skipped when `base` or `reviewed_diff_sha` is absent**, so that
it "can only ever add a block, never spuriously allow" (its own comment). It
therefore catches a review that went stale; it does **not** catch a gate flag set
with no sha recorded at all. What stops that is the flag being a claim a run makes
about itself, which the workflow's own phases are what make true — not the hook.

So the honest answer to *does adding routes cost quality*: the middle of the
pipeline is held by a hook for the case a route could plausibly cause — reaching
a commit without the gate — and by the workflow's own discipline for the case it
could not. A route has no mechanism for setting a gate flag; only a run does.

**Where the toggles live: nowhere. They are passed at invocation.** A route
supplies the tail steps as arguments when it starts the workflow, and stores no
setting anywhere. Three reasons, in order of force:

- It is obligation **1** and only obligation 1, which is what this section
  already says a route is allowed to change. A stored toggle would make a route a
  configuration change instead.
- [`SETTINGS.md`](SETTINGS.md) forbids the alternatives. Declaring
  `route_docs` / `route_release` as `priest` keys duplicates a default the plugin
  already owns, and that doc's own words for the shape are that "adding a proxy
  would be a second copy of a vocabulary". The plugin's own
  `docs_update_mode` / `release_mode` are gone (fog g1): the plugin reads
  priest-policy's `docs_update` / `release` instead, so there is no plugin key
  left to write.
- A route is not sticky, and should not be. **R53** says the human names it, and
  a remembered route is one nobody named this time.

**One overlap to resolve when it is built, not now.** `priest-policy` already
carries `docs_update` and `release` with the vocabulary `ask,skip,always`. Those
are now the only store for those two steps — the plugin reads them — and are not the same thing as a
route toggle: they say *what `priest` answers when the workflow asks*, whereas a
route says *whether the step is in this run at all*. They can still disagree — a
docs route against a `docs_update: skip` policy — and whichever loses should lose
by a written rule rather than by which code runs first.

**Status: unbuilt, and no longer blocked.** Row 1 of `CONTRACT.md` §6 is data
now — `PRIEST_WORKFLOW` in `lib/priest-paths.sh`, printed as pre-flight's
`workflow=` and invoked by Phase 1 — so a route is an extension of that one
declaration rather than an edit to core. That was the part routes needed from V3a,
and V3a is built.

The settings question this specification was commissioned with as *unresolved* is
resolved: **passed at invocation, stored nowhere**, decided by the human who owns
the settings rule. It is recorded here as an answer rather than an open question
so the next reader does not re-open it, and the reasoning is above so they can
disagree with it on the merits.

## Open — hierarchy, or calls between components?

[`VISION.md`](VISION.md) **V8**, and **`open` on purpose.** Recorded here because
this is the document the answer would change; not answered here, because it was
asked as a question and a default answer is the one outcome worth avoiding.

**Today:** a strict one-level hierarchy. `priest` invokes each component in the
order above. No component invokes another; the workflow cannot invoke a stage.

**Read that sentence with its qualification, further down this section.** It is
about *components* — things with a contract shape — and it is **silent**, not
prohibitive, on the workflow calling a priest-owned **command**. It makes two
such calls, and the permission for them is `GOALS.md` **AP3**, not this rule.
**How much it calls is measured, not remembered:** one executable reference in
the plugin's shell code, and it is a test, plus those two runtime calls — the
command that re-counts all three is published beside the figure in §6 of
`docs/CONTRACT.md`. Cite it with that command or not at all; an unaccompanied
number is what went stale here before.
*"Invoking a priest-owned skill"*, near the top of this file, sets out what a
caller owes when a priest-owned skill cannot be reached — a separate and still
open question. This pointer exists because a reader checking "may the plugin
call core?" stops at the rule above, and leaving them short of its qualification
is how a silence gets read as a ban.

**What any answer must satisfy** — the current shape is load-bearing rather than
conventional, which is what makes this a real question:

1. **The plan gate's independence.** Free calls restore the path where `priest`
   seeds a plan it later judges. **R52** pays for that path once, deliberately,
   in one direction, with an escalation. A general permission spends it everywhere
   and buys nothing back.
2. **The denominator of every published rate.** Only the workflow writes decision
   rows. A component reachable mid-run at a gate becomes a decider, and rows that
   were never decisions inflate every agreement rate and the count that opens
   `ROADMAP` Step 1's exit gate (**R49**). Three commands already made that
   mistake; `tests/lifecycle-skills.test.sh` exists because of it.
3. **Resumability.** A workflow resumes on `(repo, branch)`; a stage is re-run. A
   graph of mutually-calling components has neither rule, so `priest-attach` has
   nothing to re-enter — and V5's emissary shape makes a blind re-run a second
   post.

**The one peer call already sanctioned runs the other way**, and it is the useful
precedent: **R45**'s own resolution puts prior-run findings in the *plugin's* own
Phase 1, reading the plugin's own directory, proposed on the plugin's merits, with
`priest` not in the path. A component reaching a corpus directly costs `priest` no
independence, because `priest` never touched it. Any answer that generalises this
should generalise *that* — components reading shared corpora — rather than
components invoking each other.

**What would settle it:** a named case where the hierarchy actually blocks
something. Not an argument that a graph is more general; it is.

**One call this question does not govern, recorded so nobody has to re-derive
it.** The workflow's own no-args resume path reaches a run picker. Where that
picker is a **priest-owned skill**, the workflow invokes something of priest's.

**That is not an instance of the hierarchy blocking anything, and it must not be
counted as one.** The components this section governs are the ones with a
contract shape — workflow, stage, emissary, spike — and a run picker is none of
them: it produces no artifact for a successor and writes no decision row. (It
does ask the human which run to resume — what it does not do is decide anything
in their place. And it can run *inside* a dispatched pipeline, resuming one child
of a split, so "it runs before a pipeline exists" is not among the reasons.) So
"no component invokes another" is **silent** on this call rather than forbidding
it. What permits it is `GOALS.md` **AP3**, which is a different rule from this
one — read the permission there, not here. What a caller owes an unreachable
skill is a third question again, and this file records it as open above.

It is written down here for one reason: so a later reader does not mistake that
silence for a prohibition, and does not file this against the bar above. It also
spends none of the three costs the hierarchy exists to protect — it seeds no plan
`priest` later judges (1); it decides nothing in a human's place, so no
`decisions.jsonl` row and no published denominator moves (2); and it leaves a
resume something to re-enter rather than nothing (3) — which is all constraint 3
asks. It is not *the* resumability mechanism: `bin/priest-attach` is a locator,
and a resume is a human entering the worktree and starting the workflow.
**V8 is untouched by it**, and the bar above is unchanged.

**A second thing checked against these constraints, and also not an answer:** the
**gate relay** (`VISION.md` **V10**), specified in *What a boundary around the
workflow must satisfy* near the top of this file. It answers all three of the
constraints above by name — because that section would otherwise be doing what
this one warns against — and it changes the *mechanism* of a call `priest`
already makes rather than letting any component call another. The bar is
unchanged by it too. Recorded here so a reader who finds the constraints answered
in two places knows neither answer is V8's.

**Ripper's output is always a human gate, with no exception rule.** The plan gate
earned its exception clauses (`R27`) from six measured runs. Ripper has none, and
a decomposition is the highest-stakes artifact in the pipeline: a bad split is
not caught downstream, because each child run then verifies itself against the
wrong contract and passes. `n=0` is not evidence that a rule would be safe — it
is the absence of evidence, and `CLAUDE.md` gates deciding power on measurement.
Revisit when there is a labelled sample, not before.

## Sensitivity, and the rule that survives convenience

A stage's artifact is **identified data** unless its schema says otherwise.
`priest-lurker`'s is the most identified thing in this repository's orbit: third-party
message text, ticket titles, client names, the names of people who are not the
user. It therefore:

- is written outside the repo (`.priest/` is gitignored; the default lives under
  `~/.claude/priest/`, beside the corpus and for the same reason),
- **never** reaches `priest-send`'s envelope — not redacted, not summarised, not
  counted. The envelope's existing fields are the user's own runs; priest-lurker's are
  other people's messages, and no consent covers that,
- is scoped to **one profile**, so a bundle gathered for one client cannot be
  read into another's task. This is enforced structurally rather than carefully:
  the bundle records its profile and `priest-context --require-profile` refuses a
  mismatch.

`priest-ripper`'s artifact inherits the sensitivity of whatever priest-lurker fed it, which is
why it carries the field rather than recomputing it.

`priest-gleaner`'s artifact is `identified` with **no second value available**, and the
reason is worth stating because it looks like an oversight: an issue's text is a
reviewer's own prose about the run's own code and it routinely quotes a
repo-relative path. There is no redaction that leaves it useful. So the artifact is
written outside git, and exactly one thing may transform it — `bin/priest-send`,
which pseudonymises `repo` and `run` and strips ABSOLUTE paths.

It deliberately does **not** pseudonymise a repo-relative path, in the anchor or in
the text, and that limit is stated rather than quietly taken: pseudonymising
`anchor` while the same row quotes that path in `text` would read as a protection
while the mapping sat in the next field. A protection that is not one is worse than
a limit written down, because only the first gets relied upon. This is the same
position `reason` and `human_reason` already occupy — they ship verbatim and name
files (**R28**).

Unlike priest-lurker's bundle, priest-gleaner's artifact therefore **may** reach `priest-send`.
The distinction is whose words they are: priest-lurker carries other people's messages and
no consent covers that, while a priest-gleaner row carries the sender's own run.
