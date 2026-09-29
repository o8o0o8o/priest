# Vision — what `priest` is becoming

> **Telemetry retired.** The decisions, retrospective, final-review and findings-ledger
> stores, and the twenty-one commands that read and wrote them, were removed. Passages
> below that name those commands or stores describe machinery that no longer exists;
> they are kept because the reasoning still explains why things are shaped as they are.
> What priest measures now is in [`METRICS.md`](METRICS.md): time to handover, extra time
> after it, tokens per step, and escalations per run.


The direction, stated once, so that no other document has to guess at it.

This document is **the authority for intent**. It is not an authority for
anything that is built: what runs today is `GOALS.md` (guarantees), `RULES.md`
(behaviour), `DESIGN.md` (the decision function), `USE-CASES.md` (the quality
constraint) and `lib/classify.jq` (the routes). Where this document
and one of those disagree about the **present tense**, the other one wins and
this one is describing a destination.

That split is the only thing that makes a vision document safe in this repo. The
discipline everywhere else — a rate carries its `n`, `n=0` is reported as `n=0`
and never as `0%`, a doc claim names the test that holds it — exists because a
confident sentence outlives the evidence for it. A vision is the most confident
kind of sentence there is. So every statement below carries a **status**, and a
statement with no status is a defect in this file.

## The status vocabulary — closed, four values

| Status | Means |
|---|---|
| **built** | exists, is tested, and another doc owns the details |
| **decided, unbuilt** | the direction is settled and nothing implements it. No code may be read as if it does |
| **blocked** | cannot be built until a named input exists. The input is named, not gestured at |
| **open** | not decided. The question is recorded and the constraints an answer must satisfy are recorded. An answer is not |

Out-of-vocabulary status is refused the same way `priest-final-review` (retired) refuses an
out-of-vocabulary verdict, and for the same reason: the free-text version is
exactly why the thing could not be counted.

**A statement may carry more than one status, if it names what each one is for.**
**This paragraph describes practice that was already established and unwritten** —
three statements carried split statuses before V10 existed: V2 (*"`built`, for
the storage half. `open` in practice, for the usage half"*), V5 (*"reading is
`built`. Writing is `decided, unbuilt`"*) and V9 (*"partly `built`, and the
interesting half is `open`"*). The first two already name their subjects, which
is the discipline this paragraph writes down; V9's does not, which is what makes
it worth writing down. V10 is the occasion, not the origin: its *requirement* is
`decided, unbuilt` and its *mechanism* is `open`, and one status over both would
have been false either way — `decided, unbuilt` claims a mechanism nobody has
run, `open` throws away a requirement that is settled. **The rule this does not
relax:** a status with no subject, or a subject with no status, is still a
defect. Splitting is for a statement whose parts genuinely have different
answers, never a way to avoid picking one.

**`open` is a first-class value, not an omission.** **Four** of the thirteen statements
below rest on a genuinely undecided question — V2's usage half, V8 entirely,
V9's unit of adjustment, and V13's promotion threshold (V10's *mechanism* was the fourth until V10 was built) — and writing a decision into any
of them to make this document look finished would be the worst available outcome.
V8 in particular was *asked* as a question, and a default answer is the one result
worth avoiding. (This said "two of the nine" before V10, and **it was already
wrong by one**: V2's usage half has been `open` in practice throughout. Derive the
number from the status lines rather than from this sentence — `grep '^\*\*Status'`
over this file is the whole check.)

**The count moved from "two of the nine" when V10 arrived.** The split-status
argument is above and is not repeated here; what is worth recording is the
alternative that was rejected. Recording V10 *inside* V8 would have put a second
status under a heading stamped `open` — a stronger act than the precedent inside
V8 licenses, which records a **non**-decision — and close to the one thing this
document says it must not do. A statement of its own was the cheaper mistake to
make and the easier one to see.

---

## V1 — `priest` owns the task

> `priest` is the orchestrator. It takes responsibility for the task's outcome,
> not only for standing at the workflow's gates.

**Status: `built`.** This was a change of purpose, and it is the statement the
other seven follow from. `bin/priest-intervene` (retired) is the third mode;
`priest-shadow --licence <class>` is the licence reading that R55 requires;
`tests/intervene.test.sh` (deleted) held the four things it may not become until it was
deleted, and nothing enforces them now.

**It left this document's `decided, unbuilt` column by being built, not by being
re-scoped**, so per the exit rule below this section keeps one line pointing at
the mechanism rather than a second copy of the argument: `GOALS.md` §C owns the
limits it spends, `RULES.md` **R55** owns the price, and the command's own
header owns the reasoning. The three properties settled in advance all held —
directive not write, licence not detector, recorded as a decision.

What is built today is narrower, and `GOALS.md` says so in its own first
paragraph: *"`priest` does not do the work — the workflow does."* Today `priest`
verifies the workflow's claims (G1–G6), reads the finished work once against the
ask (G7), and detects runs that went wrong after they went wrong (D1–D12). All
three are **readings**. None of them is ownership, because none of them changes
an outcome — G7 is explicit that it has no veto, and every detector in `GOALS.md`
§B is post-mortem by construction.

**What ownership adds is a third mode.** `GOALS.md`'s governing principle
currently reads *"acts only when the workflow yields, and analyses only after the
run is over. It never intervenes in between. **There is no third mode.**"* An
owner has a third mode: it may act on a run in flight. That sentence is therefore
the precise thing this statement changes, and `GOALS.md` now records it as staged
rather than as settled-forever.

**What must not break on the way.** The argument the "no third mode" rule rests on
is still correct and does not become wrong because the goal changed — `GOALS.md`'s
governing principle states all three reasons (evidence, attributability, urgency)
and they are not restated here.

So the third mode is not "the limits are lifted". It is a mode that has to be
*bought*, on the same ladder every other deciding power in this repo walks:
measured agreement per class, then a licence. **R55** is the rule that holds
that, and `ROADMAP.md` carries the build order.

**What it was blocked on, and what that became.** This read *blocked on Step 1's
exit criterion* — `priest-shadow --stats` reporting `STATUS: not met`, with every
human label in the corpus `approve` and therefore flagged `RUBBER-STAMP`. That
argument was right and is now **enforced by the mechanism instead of by the
roadmap**: the licence is checked per class at the moment of use, so an
unlicensed class refuses whatever the roadmap says. A dispatcher that cannot be
shown to answer a class the way a human would still cannot steer a run of that
class — the difference is that the check now lives in the command rather than in
a document, and `--force --reason` makes the exception countable instead of
invisible. Run `priest-shadow --stats` for the numbers; they are not copied here.

---

## V2 — every task runs through `priest`, and every artefact lands under it

> `/priest <task>` is the front door for the work. Everything the run produces
> that is `priest`'s to keep lives in `priest`'s own stores.

**Status: `built`**, for the storage half. **`open` in practice**, for the usage
half.

The storage half is real and is one of the more finished things in the repo: one
registry (`bin/priest-config`), one precedence chain (`$PRIEST_<KEY>` →
`<repo>/.priest.json` → `~/.claude/priest/config.json` → built-in, resolved only
by `priest_setting`), four append-only ledgers plus the frozen corpus and the
findings ledger under `~/.claude/priest/`, and the per-clone operator store and
dispatch record under `<clone>/.priest/`. `docs/SETTINGS.md` is the map, and nothing binds it to the
registry or the call sites since `tests/settings-drift.test.sh` (deleted) was deleted.

**Two things deliberately stay outside, and neither is an exception to be
tidied away:**

- The run's own state stays at the adapter's path and is reached through a
  **pointer**. Copying it under `.priest/` would make the plugin depend on
  `priest` wearing a cache's clothes — see the invariant in `CLAUDE.md`.
- The findings side-log stays where the plugin writes it, declared in
  `lib/findings-log.json`. It is the plugin's file; `priest-harvest` (retired)
  reads it.

**The usage half is where the claim outruns the record.** "All work runs through
`priest`" is a statement about behaviour, and the only evidence for it is what
got recorded. Compare this repo's own commit count against its retrospective row
count and the gap is most of it. That is not a reason to relax the recording —
recording *is* the measurement, and a run that was supervised but not recorded is
indistinguishable from one that was not supervised. It is a reason to say
plainly that the corpus under-represents the work, which is what `GOALS.md` §F
now does.

**Owed, and small:** ledgers left behind in per-checkout locations are read by
nothing. `priest-config show` names them; `priest-migrate-stores --apply` (retired) gathers
them without deleting anything.

---

## V3 — more than one scenario

> Beyond the full task workflow: **code review only**, **docs**, **refactor**,
> and more. Each is a route `priest` can dispatch.

**Status: `decided, unbuilt`.** It waited on V3a below, which is built: §6 row 1 — the row a route changes — is now data a command prints and Phase 1 reads, so a route has one place to change.

The scenarios are not speculative — the plugin already ships the skills for most
of them (`priest-crusher-code-review`, `priest-crusher-docs`, `priest-crusher-fix`, `priest-crusher-plan`,
`priest-crusher-implement`, `priest-crusher-verify`, `priest-crusher-release`). What is missing is any
way for `priest` to ask for one. The adapter's obligation 1 is a single
invocation of the whole workflow, and `priest-dispatch --open` takes task text
and nothing else. There is no scenario, mode or route concept at intake anywhere
in the repo.

**A scenario is chosen, not inferred until that class is licensed — R53.** This is the same rule as **R44**
arriving from the other direction. `work_type` is assigned post-hoc, from the
diff, by the pass that read it, because a type guessed from a branch name or a
task title is reading `title` by another route. A *scenario* is the opposite
shape: it is an input, so it is named by the human at intake, and a `priest` that
sniffed "this looks like a docs task" would be deciding the shape of the work
before anyone had agreed there was work to shape.

### V3a — shrink what core knows about the plugin · **built**

**Status: `built`. It was `decided, unbuilt`, and the framing changed once already.** This was
*"make the adapter interface real"*. There is no adapter interface any more — the
layer was collapsed into `lib/` rather than finished — so what is left is the
underlying problem the layer was claiming to have solved.

**What the collapse settled.** The `adapters/<name>/` layer bought one thing that
measurably worked: a swappable directory a *stub* could be dropped into, which is
how the progress driver was proved to carry no plugin assumption. It advertised one
thing that was never true: that *how to invoke the workflow* and *where its state
lives* were data. They were prose, and nothing read them. Since collapsing removed
no logic — the five jq modules are the same files at a shorter path — the layer was
charging a boundary's price for half a boundary's value, and the advertisement was
the worse half: a reader trusting it would badly underestimate what a second
workflow costs.

**What was left, and where each item went:**

- ~~`lib/priest-lib.sh` resolves the plugin root by looking for a **named priest-crusher
  hook script**, and `priest_enumerate_runs` executes that script.~~ The root is
  recognised by the plugin's own manifest name, and runs are enumerated by priest's
  own `bin/priest-run-list`.
- ~~The state path is hardcoded as a literal in `bin/` commands.~~ It is named in
  **five** `bin/` commands — sixteen before `priest_run_root` / `priest_state_path`
  gave the run root one name — and **in comments only**: the last two that spelled it
  in code, `bin/priest-pending` and `bin/priest-plan-summary`, stopped.
- ~~The two rows of `CONTRACT.md` §6 are prose, read by nothing.~~ Both are declared
  once in `lib/priest-paths.sh` — `PRIEST_WORKFLOW` and `PRIEST_RUN_LAYOUTS` — and
  row 1 is printed by `priest-preflight` as `workflow=`, which Phase 1 invokes.

**What now holds the line: nothing.** `tests/plugin-knowledge.test.sh` (deleted) was a
ratchet declaring every file in `bin/` and `lib/` that spells a plugin literal,
failing in **both** directions so the set could neither grow silently nor go stale.
It was deleted, and no check replaced it. For the record of what it measured at the
moment of the adapter collapse: the one command with a stub test held zero literals,
and the thirteen without one held
thirteen.

Note what the ratchet does *not* flag, because that is the design: the five jq
modules trip nothing. They read plugin-shaped **field names** and never spell a
plugin **path**. So the instrument measures exactly the leak worth measuring — shell
files that hardcode the layout instead of asking a module — and V3a is now a number
that should go down, carried in prose and asserted nowhere (**R7**/**R8**). Nothing
prints it: the ratchet that did is the thing that was deleted.

**Why it still matters with one workflow forever.** V3's scenarios are routes
through `CONTRACT.md` §6 row 1, so making that row readable is the prerequisite for
code-review-only, docs and refactor — independent of any second plugin. That is the
argument the old "prepare for adapter #2" framing obscured.

### V3b — the dependency that ran the wrong way · **built**

**Withdrawn, then built.** The withdrawal below is kept in full rather than
rewritten, because the reason it was reversed is the caveat it already carried:
its premise was false. What the withdrawal said, and why, first —

**Withdrawn, not built and not deferred**, because its premise was retired
rather than satisfied. It read: the vendored fork's Phase 1 invokes a `priest-*`
command unconditionally, with no guard, so with `priest` uninstalled that step
has nothing to run — fix it before V3's routes multiply the places the mistake
can be made.

The premise was *`priest` uninstalled*. `priest-crusher` is part of `priest` and is
never distributed alone: the fork lives at `plugins/priest-crusher/` in this repo and
ships with it, so there is no build in which the command is absent. A guard
against a state that cannot occur is dead code that reads like a safety net.

**What the withdrawal does not license.** The rule it was serving survives, one
step narrower, and is written in `CLAUDE.md` and `GOALS.md` **AP3** — read it
there. This paragraph used to restate its content, and the restatement went stale
the first time AP3 moved, which is the argument against a second copy rather than
a hypothetical about one. What is worth saying *here* is only what V3b's
withdrawal is and is not: the packaging claim is gone, and the properties the old
statement was protecting are not. `/priest-crusher` typed directly by a human,
with no `/priest` in the loop, must work end to end, and a run's state stays the
plugin's, read by `priest` through a pointer.

**One caveat this section should carry, because it is about packaging and this is
the packaging statement.** The withdrawal rests on "there is no build in which the
command is absent". That is true of the root `install.sh`, and
`plugins/priest-crusher/install.sh` is a checked-in standalone installer that
links the plugin's own skills and **none** of priest's — so a build where the
plugin is present and priest's commands are not is reachable.

**That falsifies the premise this withdrawal was argued on, and nothing here
replaces it.** The paragraph above retires V3b because the state *cannot occur*,
which is what makes a guard against it dead code. The state can occur.

That paragraph declined to re-open V3b, on the ground that re-deciding it as a
side effect of settling AP3 would be the move this file's discipline exists to
prevent. It asked instead for *"someone looking at V3b deliberately"*.

**That look happened, and V3b is built.** A human was shown both horns with the
falsification above as evidence, at a gate whose only question was which one to
take, and chose to guard the call rather than record it as a permitted hard
dependency. So the guard exists: both calls the workflow makes into priest are
fail-open by name. `ROADMAP.md`'s entry carries the decision and what it rests
on; this section keeps the withdrawal intact above it, because the reason for
the reversal is the caveat the withdrawal already carried.

**What did not change.** `CLAUDE.md`'s dispatched-dependency invariant and
`GOALS.md` **AP3** are untouched: depending on an installed command is still
permitted, depending on a *dispatched* run is still not. The falsification
narrowed what the packaging claim could carry; it never widened the permission.

---

## V4 — `priest` carries forward what earlier runs learned

> A run should begin knowing what earlier runs already found out. `priest` passes
> the insights and hints it has gathered.

**Status: `decided, unbuilt`. Partly blocked.**

**This reverses a rule, and the reversal is the substantive change in this
document.** **R45** routes recorded context through the plugin's own Phase 1 or
through the human, *never* through priest's handover. **R52** replaces it and keeps
its argument by **pricing** it: a plan whose input `priest` seeded is a plan
`priest` may not judge until the seeded-plan class is licensed on measured agreement — until then it escalates, and no class is licensed today. `RULES.md` R52 carries the full argument,
including why that direction is safe under miscalibration and the two limits on what
may be handed over (recorded findings with provenance only; never a `priest-lurker`
bundle).

**Built already, and unwired:** the retrieval side exists in three pieces — the
prior-art reader over parked followups, and the findings ledger's harvest,
distil and serve commands. None of them is named in the `priest` protocol at all.
The ledger's serve path is additionally **blocked**: `priest-ledger --health` (retired)
reports how many of its entries are servable, and the answer is a small fraction,
because `kind` is unassigned on nearly all of them. `docs/LEDGER-PLAN.md` Steps 6
and 7 are blocked on exactly that, and manufacturing rows to clear it would
corrupt the one corpus that measures it.

**The gate that was to be changed deliberately:** `tests/prior-art.test.sh` (deleted) asserted
that the `priest` protocol does **not** reference the prior-art reader, and its own
comment said the assertion had to be changed deliberately when the route was
decided. That assertion was the mechanism behind R45 until it was deleted, and
nothing enforces R45 now. The intent stands until V4 is built — a rule reversed in prose while its guard still held the old
behaviour was the honest intermediate state, and it is why V4 reads `decided,
unbuilt` rather than `built`.

---

## V5 — `priest-lurker` gathers context now, and posts later

> `priest-lurker` reads every source it can reach. Later it will also post comments.

**Status: reading is `built`. Writing is `decided, unbuilt`, and gated by V7.**

The reading half is close to finished: the skill, the stage descriptor, the bundle
schema, the validator with a distinct exit code for a profile mismatch, the
deterministic source router, and two test suites. On by default, one profile per
bundle, provenance required on every finding, and `unconfigured` / `unreachable` /
`denied` kept distinct from `empty` — because only `empty` is evidence.

**Posting collides with three written contracts at once, and that is the work.**
Not a permission to loosen — a contract that does not exist yet:

1. The skill's own non-negotiable #1, *read-only everywhere*, whose stated reason
   is that a write to someone else's system is not a mistake you can apologise
   for afterwards.
2. `PIPELINE.md`'s stage table, whose `egress` row for `priest-lurker` reads **NONE** and
   which forbids writing to any source it reads.
3. The **stage** contract itself. `docs/PIPELINE.md` gives a stage no gates,
   because a stage produces a document and the moment to say no about a document
   is when you read it. That argument does not extend to a comment posted in
   someone else's ticket, which is irreversible in the way the merge gate is
   irreversible.

So a posting `priest-lurker` is a **third shape**, not a bigger stage — **R54**, and
`docs/PIPELINE.md` now carries the shape.

---

## V6 — `priest-ripper` decomposes *and* architects · **built, and left**

> `priest-ripper` is the decompositor and the architect.

**Status: `built`, both halves — so this statement has left**, per the exit rule
below. The argument for it, the locator, the three-way verdict and the two
constraints that make it safe now live where the mechanism does:
[`skills/priest-ripper/references/architect.md`](../skills/priest-ripper/references/architect.md),
with the short form in [`skills/priest-ripper/SKILL.md`](../skills/priest-ripper/SKILL.md) and the
shape validation in `bin/priest-decompose`. Held by `tests/priest-ripper.test.sh`.

One line rather than a section, deliberately: a second copy of the argument here
would be the copy no test holds, and this file is the one most likely to become a
museum. The two things it was important not to get wrong were both kept — it
reports and never routes, because `priest-ripper` still has `n=0`, and the plan-gate half
stayed, because it is the only place a *plan* is checked against written design.

---

## V7 — nothing posts to an external source, for now

> For now, do not post to external sources.

**Status: `built`**, in the sense that it is what the code does, enforced in
several places at once and by more than prose.

An explicit hold rather than an absence: `priest-lurker` is read-only by contract, the
context bundle never reaches the telemetry envelope, telemetry itself is a command
with no default endpoint and no bundled token, and
`tests/no-silent-invocation.test.sh` asserts that no command transmits run data
except the sender — naming the three git-reaching commands as declared exceptions,
so a fourth is a failure rather than a surprise.

V7 is what makes V5's writing half a **future** contract rather than a missing
feature. It is lifted deliberately, per source, or not at all.

---

## V8 — hierarchy, or free calls between components?

> Do we need a hierarchy, or should the components be able to call each other at
> any time?

**Status: `open`.** Deliberately. This is the question that was asked as a
question, and answering it here by default would be the one genuinely damaging
thing this document could do.

**What is true today.** A strict one-level hierarchy: `priest` calls each
component, in one order — context, then decomposition, then the gated workflow
once per child, then the issue report. No component calls another. The workflow
cannot call the context gatherer.

**What any answer has to satisfy.** The shape is load-bearing, which is what makes
this a real question rather than a preference:

- **The independence of the plan gate.** Free calls put back the path where
  `priest` seeds the plan it later judges. V4 already pays for that path once, in
  the one direction it was worth buying, with an escalation. A general
  peer-call permission spends it everywhere and buys nothing back.
- **The denominator of every published rate.** Only the adapter writes decision
  rows, because a decision is a thing decided in a human's place. A component
  reachable mid-run, at a gate, becomes a decider — and rows that were never
  decisions inflate every agreement rate and the count that opens Step 1's exit
  gate (**R49**). This is not hypothetical: three commands had already made that
  mistake and `tests/lifecycle-skills.test.sh` exists because of it.
- **Resumability.** An adapter can be resumed by `(repo, branch)`; a stage cannot
  and is re-run. A graph of components calling each other has no such rule, so
  `priest-attach` has nothing to re-enter.

**The one peer call the repo already sanctions runs the other way**, and it is a
useful precedent: R45's own resolution says prior-run findings belong in the
*plugin's* Phase 1, reading the plugin's own directory, proposed on the plugin's
own merits — with `priest` not in the path at all. That is a component reaching a
corpus directly, which costs `priest` no independence because `priest` never
touched it.

**What would settle it.** A named case where the hierarchy actually blocks
something, rather than an argument that a graph is more general. `docs/PIPELINE.md`
records the question; nothing routes on it, and nothing should until it is
answered.

**A candidate arrived and *did not meet that bar*, because the bar was never
engaged.** The workflow's own no-args resume
path reaches a run picker that is becoming a **priest-owned skill**: a call from
the workflow to something of priest's.

It is not a case of the hierarchy blocking anything. The components this question
is about are the ones with a contract shape — workflow, stage, emissary, spike —
and a run picker has none: it produces no artifact for a successor and writes no
decision row. It does ask the human which run to resume; what it does not do is
decide in their place. It can also run *inside* a dispatched pipeline, resuming
one child of a split, so "it runs before a pipeline exists" is not a reason to
reach for. "No component
calls another" is therefore **silent** on the call, not prohibitive. What permits
it is `GOALS.md` **AP3**, which is a different rule — read the permission there.
What a caller owes an unreachable skill is a third question, recorded as open in
`PIPELINE.md`.

It also spends none of the three costs listed above — no plan `priest` later
judges is seeded, no decision row is written so no published denominator moves,
and it leaves a resume something to re-enter rather than nothing — which is what
constraint 3 asks. It is not *the* resumability mechanism; `bin/priest-attach` is
a locator, and a resume is a human entering the worktree and starting the run.

Recorded so nobody later reads that silence as a prohibition, or files this
against the bar. Neither the bar nor this statement's status moves.

---

## V9 — the flow is a default, and the knobs are declared

> The usual flow is `priest → priest-lurker → priest-ripper → tasks → priest-crusher`. Settings adjust
> it: how many review rounds, whether work runs in the main thread or in agents,
> and more.

**Status: partly `built`, and the interesting half is `open`.**
[`SETTINGS.md`](SETTINGS.md) carries the full map — what is adjustable here, what
the plugin owns, and what is not adjustable at all. This statement is only the
*principle* behind that map.

**The principle: a default flow with declared knobs, never a fixed pipeline and
never an open-ended one.** Two failure modes sit either side of it, and the repo
has an argument against each already:

- **A fixed pipeline** makes every deviation a code change, which is how a
  dispatcher acquires forks of itself.
- **An open-ended one** — a knob for everything — makes the gates negotiable.
  `SETTINGS.md` already refuses a key that would pre-answer the merge gate, a
  clarify bucket, an unresolved inconclusive AC or a destructive-op confirmation,
  and `tests/one-prompt.test.sh` asserts each absence by name. V9 does not
  reopen any of those; **adding a key that pre-answers a gate stays the design
  smell it already is.**

**The inventory is `SETTINGS.md`'s**, and is not copied here. Two facts from it are
worth carrying, because both were assumed wrong at the time this was written:
**`review_in_subagent` already exists** — the plugin's own "agents or main thread"
knob — and the **fix-loop cap does not**, being a per-tier constant in the plugin's
loop-budget library with no key behind it. `SETTINGS.md` separates absences that are
*commitments* from ones that are *merely unparameterised*; the cap is the second
kind, as are priest's own resume caps.

**One asymmetry to settle before anyone builds the "agents or main thread" knob on
`priest`'s side.** `priest` spawns two subagents of its own — the plan-gate judge
and the final reviewer — and for those two the main thread is not a slower option
but a forbidden one: L7 says never judge a plan in the context that produced it,
and a same-context approval is a self-signature rather than a gate. So the
same-sounding knob has opposite answers on the two sides, and a key that let
`priest`'s judge run inline would quietly delete the gate it exists to be.

**Open, and worth deciding before more keys are added:** what the unit of
adjustment is. Today it is a flat key namespace with a four-level precedence chain,
which suits *policy* — a standing answer to a recurring question. A flow, by
contrast, is a *shape*: which stages, in what order, with which caps, for this kind
of task. If V3's scenarios land, "code review only" is exactly a named bundle of
those answers, and the choice is between one more flat key per knob and a named
profile that sets several at once. That is a real fork and nothing should be built
past it by accident.

---

## V10 — the workflow's output leaves the main thread, and its gates do not

> Most of what a human reads during a dispatched run is the workflow's own
> output, and almost none of it is addressed to them. Can the workflow run behind
> a boundary while its gates still arrive in front of a person?

**Status: `built`**, requirement and mechanism both. They were stamped separately
— `decided, unbuilt` and `open` — for as long as that was true, which was the
point of splitting them; the split retired when the boundary landed rather than
being kept for tidiness.

**Call it the gate relay.** The name is load-bearing rather than decorative: two
later tasks are built against this statement, and a decision with no findable
name cannot have its dependents located by `grep` when someone wants to withdraw
it. Anything built on V10 should say `gate relay` somewhere a search will find.

**What is true today.** `skills/priest/SKILL.md` spawns the workflow into a
subagent, reads the run's own state with `bin/priest-gate`, asks the gate question
in the main thread, and re-enters by resuming the run — and that file, not this
one, is the authority for present-tense behaviour.

**What was NOT measured, and it is the half this statement is about.** The
*before* figure is **a ratio, not a count, and the word *pinned* has been dropped
from it twice.** Over session `d7351c3e`, priest's half was 15 blocks against a
workflow half above **98%** of main-thread blocks. Re-count with
`priest-transcript --repo <clone>` and read that session's row.

**The absolute counts are deliberately not published, and that is the finding
rather than a hedge.** They were printed here twice — first as an aggregate, then
scoped to this one finished session — and re-counting falsified both within the
hour: the workflow half read 1163, then 1188, then 1228 across three runs of the
named command, because transcript directories keep being appended to while anyone
reads them. The *ratio* is what survives: 98.7%, 98.7%, 98.8% over those same three
readings. So the claim is stated to the precision the measurement actually
supports. priest's own half (15 blocks) is stable because priest stopped writing
to that session; the workflow half is not, and a number that moves is not evidence
of the thing it was quoted for. The *after*
was **explicitly descoped by the human** when the boundary was built: measuring it
needs a dispatch driven by the changed protocol, which needs a separately launched
`claude` with `CLAUDE_CONFIG_DIR` pointed at a throwaway install. So the reduction
this statement predicts is **argued, not observed** — and one dispatch would
settle it.

**The requirement, which is what is decided.** A boundary is admissible only if a
gate reaches the human through **state the caller can read**, and **never**
through the boundary's account of itself. The boundary may **not answer** a gate;
it may only stop being in the way of one.

**Which state, `docs/PIPELINE.md` owns, and this document deliberately does not
say.** It carries the terms, the reading of what escalates today, and V8's three
constraints answered against it. **Build against that file, not against this
paragraph.**

The omission is the point. Successive drafts restated the rule here as one field,
then three, then four, then two terms of three — each wrong by a different
margin, and the last of those dropped the liveness term that an adversarial pass
had just called a blocker. Four separate rounds caught a restatement in this file
disagreeing with `PIPELINE.md`. `ROADMAP.md` has never had the defect, because it
never enumerated. **Only `PIPELINE.md` states the terms; everything else points at
it** — that is the rule this statement now follows.

**Why that mechanism and no other.** Phase 0c **gave** two reasons for inline
invocation, needing different answers; it gives none now that the workflow runs
behind the boundary. The second was — *"a yield-and-return
mode added to `priest-crusher` so a dispatcher could drive it quietly is a field
the direct-invocation path never reads"*, the design smell `CLAUDE.md` names
under **AP3** (the permission itself is `GOALS.md`'s) — is cleared, and only by
this mechanism: `expected_next_action` is
**not a dispatcher field**. A human typing `/priest-crusher` with no dispatcher
anywhere has it written and read on every turn. A boundary that reads it adds
nothing to the plugin. Any other mechanism would have to add something, and would
trip AP3.

**The first reason was settled by running a spike, and it fell the safe way.** It
held that a gate put to a subagent gets *answered* rather than surfaced. A
subagent **cannot** answer — it has no tool with which to ask a human — so the
requirement's "may not answer" holds by construction. The hazard is the opposite
one: its only move is to stop, and stopping is indistinguishable from finishing.
`docs/PIPELINE.md` carries the finding and its limits.

**Why the mechanism is still `open`.** What the spike settled was the *hazard*,
not the *shape*:

- **Run-to-completion** — one invocation, returns when the run ends. Ruled out by
  the requirement rather than by evidence: a boundary that returns only at the end
  has nothing to relay until it is too late.
- **Re-entered per yield** — the caller re-enters through the workflow's own
  resume, which exists. What is unbuilt is the caller-side discipline that makes a
  hand-back distinguishable from a completion — now the load-bearing problem,
  since gate *detection* turned out not to be one.
- **A separate session** — no boundary inside one conversation at all. Untested:
  the spike observed only its own in-conversation position. Settled by whether a
  second session can be driven and read back without a poller, which this project
  refuses elsewhere.

**And a second source the boundary does not address.** The workflow's blocks are
not all of it. A dispatcher that cannot end its turn mid-pipeline, and is
forbidden to run a command whose output it does not read, has no quiet way to
wait — so it spends turns marking time, and those turns are main-thread noise
from priest's own half rather than the workflow's. A boundary moves the
workflow's share out and leaves this untouched. Any answer that stops at the
boundary will move the noise rather than remove it.

**This does not answer V8**, which stays `open` above and is not amended by this
statement. V8 is about whether components may call **each other**; a boundary
changes the *mechanism* of a call `priest` already makes, adds no peer, and gives
no component a new caller. `docs/PIPELINE.md` answers V8's three constraints
against it anyway rather than asserting irrelevance — because that document warns
that adding to a flat list answers V8 in practice, and a decision that declined to
check would be doing the same thing from the other side.

---

## V11 — every task carries the business value it is for

> A run can pass every gate and still not be what anyone wanted. The value a task
> is meant to deliver should be written down once, confirmed by a human, and
> checked against at the end.

**Status, split by subject:**

- **Intake and the split mapping — `built`.** The draft, the question, the record
  with its `basis`, the line every child is handed, and `priest-ripper`'s mapping
  of each child to the value (`skills/priest-ripper/SKILL.md`, *The value mapping*).
- **The plan-gate check and the verdict — `decided, unbuilt`.** Both were split
  out and parked, not landed. No code may be read as if they exist.

**What is decided.** At intake `priest-lurker` drafts a **value statement** — who
benefits, what changes for them, and the observable signal that would show it.
`priest` proposes it as one follow-up question right after `priest-lurker`
returns, since the draft does not exist at Phase 0b, and the human confirms or edits it,
the **R65** pattern: proposing is not applying, and the answer is recorded with a
`basis` that tells *asked and answered* apart from *nobody was asked*. It is not
inferred from the task text, for the reason **R53** gives for a route — and, like R53, only until that class is licensed on measured agreement; none is today. The
confirmed statement rides the dispatch record to every child. `priest-ripper`
maps each child to it and flags a child that serves none. The plan gate checks
that at least one acceptance criterion observes the value signal.

**The verdict, and the two limits on it.** At the end of the run the value is
graded `delivered` / `partial` / `not-delivered` / `not-assessable`, each with
quoted evidence under **R25**.

- **The in-run verdict is "capability delivered", never "value realised".** A
  run can show that the thing now exists and behaves as the signal says. Whether
  anyone benefits is observed after release, by people, over time — no run is
  in a position to see it, and a verdict that claimed it would be the most
  confident sentence priest could write with the least evidence behind it.
- **The verdict is report-only, with no veto.** It routes nothing, blocks no gate
  and reopens no child. A value check that could stop a run would be a new
  deciding power over the least measurable judgement in the pipeline, which is
  the ordering argument V1 was built against.

---

## V12 — QA is a stage of its own, `priest-prowler`

> Exercising the change the way a person would should not live inside the
> workflow that wrote it. It is a separate stage, with fresh eyes.

**Status: `built`.** `skills/priest-prowler/SKILL.md` is the stage, the QA
station is gone from `priest-crusher`, the prod rung is
`skills/priest-prowler/references/prod.md`, and `/priest` runs the stage between
the workflow and `priest-gleaner` (`skills/priest/references/stage-prowler.md`,
held by `tests/pipeline.test.sh`). **Every reopen escalates, and nothing
measures agreement** — the agreement corpus is retired — so nothing is built that
would ever let one route without asking, and none is promised.

**What is decided.** The pipeline becomes `priest-lurker` → `priest-ripper` →
split gate → `priest-crusher` per child → `priest-prowler` → `priest-gleaner`.
The stage runs **local**, then **preview/staging**; the **prod** rung is
re-entered after merge and deploy through `/priest-resume` — a `SessionStart`
notice may say *merged, prod not verified*, and nothing polls. It runs in a fresh
context that sees the acceptance criteria, the value statement (V11) and the
smoke list, and **never the plan**. Each rung runs three modes: **delivery** (the
ACs and the value signal), **regression** (adjacent flows against a baseline
captured on prod at run start, stored under `.priest/dispatch/<dispatch-id>/`),
and **smoke** (the critical paths in a checked-in list, drafted by `priest` and
approved once by a human — no list is `not-assessable`, never a pass).

**It is a stage, so it decides nothing.** It is a read-only producer: it grades
each finding by the same (a)/(b)/(c) test the workflow uses
(`plugins/priest-crusher/skills/priest-crusher/SKILL.md`, the Gate B
non-negotiables) and `priest` routes. Every reopen escalates — nothing measures
agreement that could license anything else; a fix is a directive that resumes the `priest-crusher` run, never an
edit from outside it.

**Clean tests without losing quality.** Everything it creates is tagged
`prowler-<run-id>` and written to a ledger; evidence is captured before teardown;
teardown runs in reverse and is verified, and a leftover is a finding that stops
the rung from passing. No mocks for tidiness. Locally it prefers a sandbox,
rollback or disposable database; an irreversible flow is `not-assessable`.
Servers are stopped and browsers closed.

**Prod is read-only by default.** Public and logged out; a check needing a login
or a write is `not-assessable: needs test account`. `priest` asks once per repo
for a test account and records a decline (`priest-config set prowler_prod_account
ask` re-asks). A configured account unlocks reversible actions only, under the
full tag / ledger / teardown / verify discipline, and its credentials are stored
only as an env-var or keychain reference.

**What leaves the workflow.** The QA station — the local station, the Phase 7
carve-out, `gates.qa`, Exception 4, `qa_mode`, `qa_fix_cycles` — is removed from
`priest-crusher`, and its settings move to the stage (default `local`). The
workflow keeps its Phase 7 preview AC verification. `/priest-prowler` stays
callable alone, as every component is (**AP3**).

---

## V13 — as autonomous as possible, above a permanent floor

> Every human touchpoint `priest` keeps should be one that must stay human, or one
> nobody has yet earned the right to remove. Which is which?

**Status, split by subject:**

- **The floor — `built`.** These stay human permanently and are already enforced
  or stated elsewhere: the merge gate (`gates.merge`), a non-empty clarify Asked
  bucket, an unresolved INCONCLUSIVE AC, no timeout standing in for an approval,
  no route around a plugin hook, no cron or unattended trigger. Two owner
  decisions add to it: **destructive-op confirmation** and **every emissary
  post** (V5's writing half) stay human. So does approving a **multi-child
  split** from `priest-ripper`.
- **The earnable classes — `decided, unbuilt`.** Clarify *suggestions*, the
  approach-selection fold on a close call, and a **one-task pass-through
  split** may each move from human to `priest`, one class at a time, on measured
  agreement between `priest`'s would-be answer and the human's. Nothing measures
  that agreement today — the corpus is retired — so no class has moved.
  **The pass-through split reverses a rule and says so:** today `priest-ripper`'s
  output is always a human gate with no exception rule, and `bin/priest-decompose`
  ships no `--approve` flag, because a bad split fails *green*. That argument is
  about a split into children, each verifying itself while the whole is
  unfinished; a pass-through has one child whose criteria are the ask's own, so
  there is no whole for it to leave unfinished. The rule stands until a class is
  earned, and the multi-child split is floor.
- **The promotion threshold — `open`.** How much agreement, over how many rows,
  earns a class is undecided. No number is written here on purpose; a
  default would be the decision this vocabulary exists to stop being made
  silently.

Above the floor the goal is fewer touchpoints; the floor itself is not traded
against that goal, and a class earned is never one listed as floor.

---

## What the vision does not change

Ownership is a bigger goal, not a smaller set of limits. Nine of the limits in
`GOALS.md` §C are stated there as things that "do not get traded against
results", and V1 is exactly the pressure that would trade them. So, explicitly:

| Limit | Survives V1 |
|---|---|
| Never ack a merge gate | **yes, permanently.** Irreversibility stays human. An owner that could merge its own work is not an owner, it is unsupervised |
| Never auto-answer a clarify Asked bucket or an unresolved inconclusive AC | **yes, permanently.** These are what make an optional plan gate defensible |
| Never edit a run's files or state from outside the run | **yes.** V1's third mode is a *directive to the run*, never a write behind its back — the mechanism does not change, only when it may be used |
| Never flip a workflow to its own autonomous mode to dodge a gate | **yes, permanently** |
| Never let a timeout stand for an approval | **yes, permanently** |
| Never disable or route around a plugin hook | **yes, permanently** |
| Never judge a plan in the context that produced it | **yes** — and V4 adds a case that escalates rather than judging |
| Never run unless a human invoked it | **lifted, and bounded.** priest ships four triggers — three that may only NOTIFY (the `SessionStart` notice, the skill banner, the worktree-cleanup nudge) and one that may only RECORD local timing marks (`hooks/priest-metrics-mark.sh`) — and none may decide, transmit, or write a run. Cron and launch agents stay forbidden: an owner you did not invoke *on a machine nobody is sitting at* is still a poller, and that is the half the bound keeps |
| Never change code during a run, and never without explicit approval | **half spent.** *During a run* is what V1 bought, at R55's price. *Without explicit approval* is permanent — an unlicensed intervention needs `--force --reason` and is recorded as unlicensed |

**Two rows moved, and they moved for different reasons — that difference is the
thing to carry away.** L9's first half was *bought*, on the ladder R55 describes:
measured agreement per class, then a licence, checked at the moment of use. L8
was *lifted*, because it was answering a question priest no longer asks — it
assumed priest was something you might not run, and the whole of V1 is that work
goes through it. What replaced L8 is not a weaker version of it but a different
shape: a bounded set of triggers — four today: three that may only speak and one that may only record local marks — and three refusals, asserted rather than promised. The refusals are the bound; the count is not, which is why adding one costs an amendment to the invariant and its guard rather than a principle.

The seven other rows did not move, and `bin/priest-intervene` (retired) enforces the two
that would otherwise have been easiest to lose — it refuses the merge gate and
the two never-answerable stops *before* reading a licence, and *even under
`--force`*, because they are not refused for want of evidence.

---

## Where each decision is recorded

This document is the intent. The mechanisms live where they are checked:

| Statement | Recorded in |
|---|---|
| V1 ownership, and the third mode | `GOALS.md` (goal + governing principle), `RULES.md` **R55**, `ROADMAP.md` |
| V2 storage | `SETTINGS.md`, `bin/priest-config` |
| V3 scenarios | `RULES.md` **R53**, `PIPELINE.md`, `ROADMAP.md` |
| V3a plugin-knowledge leak | Every doc publishing a count, since the ratchet that measured it was deleted — and **three different counts** are published over three different denominators, so a decrement must name which. The STATE-PATH subset of `bin/`, now five: `CLAUDE.md`, `ROADMAP.md`, this file. The wider BY-NAME set over `bin/`, now seven — `priest-reversal` and `priest-leakage` are both in it and neither is in the state-path set: `README.md`, whose own line records the moves that produced it, now including `bin/priest-gc`. The widest — `.priest/priest-crusher` on a non-comment line across `bin/`, `lib/` and `plugins/priest-crusher/hooks/` — now twelve: `CONTRACT.md`. It went DOWN for the first time when `priest-crusher-gc.sh` left the plugin's hooks to become `bin/priest-gc`, which is what a capability moving to priest looks like in this figure. `tests/leak-counts.test.sh` now checks all three against the commands that produce them — it was written after six of the published copies were found stale — but it compares numbers only, so *which* files leak is still held by review alone, and that is what this item is about |
| V3b the wrong-way dependency — **built** | withdrawn, then **built when the withdrawal's premise turned out false** — `plugins/priest-crusher/install.sh` makes "no build in which the command is absent" reachable, so the guard is not dead code. Both calls the workflow makes into priest are now fail-open by name; `ROADMAP.md`'s entry records the decision. What survives unchanged is `CLAUDE.md`'s dispatched-dependency invariant and `GOALS.md` **AP3** |
| V4 carrying insights forward | `RULES.md` **R52**, `LEDGER-PLAN.md`, `skills/priest/SKILL.md` |
| V5 priest-lurker writing | `RULES.md` **R54**, `PIPELINE.md` (the emissary obligations), `skills/priest-lurker/SKILL.md` |
| V6 priest-ripper as architect | `skills/priest-ripper/SKILL.md`, `skills/priest-ripper/references/architect.md`, `lib/schema/decomposition.schema.json`, `bin/priest-decompose`, `tests/priest-ripper.test.sh` |
| V7 the posting hold | `PIPELINE.md`, `tests/no-silent-invocation.test.sh` |
| V8 hierarchy | `PIPELINE.md` — as an open question, and only as that |
| V9 the flow and its knobs | `SETTINGS.md`, `bin/priest-config`, `bin/priest-policy`, and the plugin's own `hooks/settings.sh` |
| V10 the gate relay | `PIPELINE.md` owns the requirement and the spike's finding. `skills/priest/SKILL.md` owns the mechanism and implements it — Phase 1 spawns the workflow into a subagent, reads the run's state with `bin/priest-gate`, and asks the gate question in the main thread. This row said the opposite until the boundary landed, **inside the same file whose status block had already been corrected**, which is the cheapest possible demonstration of why a status and a table that restates it both need moving. Held, and the row says which: `tests/transcript.test.sh` asserts each of the three mechanism claims — the spawn, the `priest-gate` state read, and the gate question asked in the main thread — and `tests/pipeline.test.sh` **executes** the discovery block rather than reading it, on all four inputs its escalation arms exist for. This row said *nothing holds any of it* until the boundary landed, and the same commit that made the claim false left it standing — the identical failure, one paragraph later, as the one the sentence before it describes |
| V11 business value | The intake half: `skills/priest/SKILL.md` (*The value question*), `bin/priest-dispatch` (`--value`, `--value-line`), `lib/schema/dispatch.schema.json` and `lib/schema/context-bundle.schema.json`, held by `tests/value-intake.test.sh`. The split mapping: `skills/priest-ripper/SKILL.md` and `lib/schema/decomposition.schema.json`. The plan-gate check and the verdict are in `ROADMAP.md` only, under **R65** and **R53**, and nothing holds them yet |
| V12 `priest-prowler` | `skills/priest-prowler/SKILL.md` and its references, `lib/schema/prowler-report.schema.json`, `bin/priest-smoke`, `bin/priest-config` (`prowler_rungs`, `prowler_prod_account`); the pipeline wiring in `skills/priest/references/stage-prowler.md`; `PIPELINE.md` owns the stage table row. Held by `tests/prowler.test.sh`, `tests/prowler-smoke.test.sh`, `tests/prowler-prod.test.sh` and `tests/pipeline.test.sh` |

## How this document stays honest

The same entry-and-exit rule the harvest files carry, because a vision document
is the one most likely to become a museum:

- A statement **enters** with a status and the doc that owns its mechanism.
- A statement also **leaves** when its premise is withdrawn rather than met, and
  the withdrawal keeps a line saying which premise died and what survived it. A
  silently deleted statement and a satisfied one read identically a year later,
  which is the whole failure this file exists to avoid. **V3b was the example and
  is now a better one:** it was withdrawn on a premise, the premise was later
  found false, the section recorded that without re-deciding anything, and a human
  then took the decision deliberately at a gate. Withdrawn, then built — and every
  step of that is still readable here, which is what keeping the withdrawal intact
  above the reversal buys.
- A statement **leaves** when it is `built` and its owning doc says so — at which
  point this file keeps one line pointing there, not a second copy of the
  argument. Two copies of a rule drift, and the copy here would be the one no test
  holds.
- A statement that has been `decided, unbuilt` for long enough to stop being a
  plan is **reported as such**, not quietly re-scoped. `docs/LEDGER-PLAN.md`
  already does this for its two blocked steps, and the reason is the same: a rung
  whose exit no input can satisfy reads exactly like a rung nobody got to.
