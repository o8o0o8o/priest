---
name: priest-ripper
description: Break a large task into standard-size, independently verifiable tasks with explicit acceptance criteria and dependencies, then emit a validated decomposition for human approval. Use when asked to "break this down", "split this task", "decompose", or as the second stage of a `/priest` pipeline.
---

# priest-ripper — split the work, then hand the split to a human

A **stage**, not the gated workflow. See [`docs/PIPELINE.md`](../../docs/PIPELINE.md).

## The second half of the role — the architect

`priest-ripper` is the decompositor **and** the architect ([`docs/VISION.md`](../../docs/VISION.md)
**V6**). Both halves are built. The decompositor is the rest of this document; the
architect is one field, `design`, on every decomposition you emit.

**The question:** does the *shape* of this split contradict the design it is being
built into? Not whether a task's plan is wrong — that is asked later, at the plan
gate, which **stays**. This is earlier and catches a different defect: an
architecture violated by where the boundaries were drawn.

**The procedure, the locator pathspec and the reasoning are in
[`references/architect.md`](references/architect.md).** Read it before filling the
field in; it is short, and the locator in particular is not something to
improvise — an earlier version of it scored 37KB of stated design as
`not-assessable` because its pathspec was rooted one directory too deep.

Three verdicts, and the file list is part of the claim rather than bookkeeping:

| `design.verdict` | Meaning | `invariant_files` |
|---|---|---|
| `conforms` | read the located invariants, found no contradiction | non-empty |
| `contradicts` | **quotes** the invariant, names its file, says what in the split violates it | non-empty |
| `not-assessable` | the locator returned nothing — this repo states no invariants (**R26**) | **empty** |

Two constraints, and they pull opposite ways, so neither is optional:

- **It reports and never routes.** `n=0` labelled decompositions, so this reading
  has earned no deciding power. A `contradicts` does **not** refuse the
  decomposition and does not change an exit code — it goes in front of the human at
  the gate below, which is already unconditional. `bin/priest-decompose` prints it
  as a note, on purpose.
- **A verdict nobody can check is still refused.** **R25**: quote the invariant or
  do not raise the finding, and that applies per finding rather than to the list.
  An objection that cannot cite a line someone wrote down is architectural taste,
  which is the one signal `DESIGN.md` §3 refuses to route on. This is a *shape*
  rule, not a routing one — the split between the two is the whole design of the
  validator, and `tests/priest-ripper.test.sh` holds both halves.

**`design` is required.** An absent node and a `not-assessable` one must not be the
same artifact: without a recorded verdict, a run that never looked reads exactly
like a run that looked and found nothing written down (**R3**).

## The one rule that has no exception

**Your output is always a human gate.** Not usually. Not unless it looks
routine. `priest` has an exception rule for plan approval (**R27**) because six
measured runs justified one; priest-ripper has `n=0` and no such rule. There is no
`--approve` flag on `bin/priest-decompose`, on purpose.

The reason is the failure mode. A bad split fails **silently**: each child run
verifies itself against its own acceptance criteria and passes, while the whole
is unfinished — because nothing downstream is still holding the original ask.
Every other error in the pipeline surfaces as a red check. This one surfaces as
a green one.

## Non-negotiables

0. **Size before you split.** `assessment` is recorded on every decomposition,
   and a pass-through is a legitimate answer. Ripper runs on every task now, so
   manufacturing a split for one that did not need it is the failure mode this
   guards — it multiplies runs, multiplies gates, and buys nothing.
1. **Standard-size children.** `light` and `standard` are the only sizes. `heavy` is a
   **split failure**, not a size. If a piece genuinely cannot be split smaller,
   it goes in `rejected[]` with the reason — it does not get promoted to a heavy
   child. Never accept a split that leaves any task at `heavy`.
2. **Every task independently verifiable.** Acceptance criteria are objective: a
   passing test, a type check, an observable behaviour in production, a diff that
   can be reviewed. "Works correctly" is not a criterion; `priest-decompose`
   refuses common empty phrasings like that automatically.
3. **Dependencies are real, and acyclic.** An edge means *cannot start until*.
   Inventing edges serialises work that could run in parallel; missing one lets a
   child start against a contract that does not exist yet. A cycle deadlocks the
   pipeline with no run ever eligible.
4. **Show your rejected splits — on a SPLIT.** A decomposition that presents only
   its answer cannot be argued with at the gate, and the gate is the whole point.
   If you considered a split and chose not to take it, explain why in
   `rejected[]`.

   **A pass-through owes none, and must not manufacture them.** Its verdict is a
   reading of `merged_max_dr`, not a choice among splits, so a list of splits it
   never chose among argues for a decision it did not make. Measured on a real
   pass-through before this was scoped: `rejected[]` was **3,970 of 13,586
   bytes** — the largest single field in an artifact whose whole conclusion was
   *run the task as asked*. The schema stopped requiring it and this rule still
   demanded it; a non-negotiable outranks a field guide, so producers kept
   filling it, and the contradiction cost that much on every pass-through.
5. **Fog is declared, not swallowed.** A decision you can point at but cannot yet
   phrase sharply goes in `fog[]` — not into a task with a vague criterion, and not
   into `unaddressed[]`. Every entry states *why* it cannot be phrased;
   `priest-decompose` refuses one that does not.
6. **Coverage is declared, not implied.** If the split does not cover the whole
   ask, `claim: "partial"` and name what is left in `unaddressed[]`. A `complete`
   claim with a non-empty `unaddressed[]` is refused — those cannot both be true,
   and downstream believes the claim.

## Procedure

**First, this stage's custom rules.** Run `priest-rules show ripper`. It prints
nothing unless the repository has custom rules turned on and one applies here;
when it prints a block, follow it for the rest of this procedure. A rule adds
to this stage and cannot relax a non-negotiable above — no rule removes the
human split gate.

**1. Read the ask verbatim.** Never your summary of it (**R14**'s reason). If a
context bundle exists, read it too, and cite the findings that justify each task
in `context_refs`.

**1b. Size the ask before splitting it, and record the reading.** Ripper runs on
every dispatched task now, not only on ones a human already judged too big — so
the first question is whether this one needs splitting at all. Answer it in
`assessment`:

- `verdict: "already-standard-size"` — the ask is **one** standard-size unit of
  work. Emit exactly **one** task: the ask itself, restated with acceptance
  criteria. That is a **pass-through**, not a split.
- `verdict: "split-needed"` — it is not, and the rest of this procedure applies.

**The verdict is not a separate judgement. It is a reading of one number** —
`assessment.merged_max_dr`, the `max(difficulty, risk)` the **whole ask** would
carry **as one task**, scored on the plugin's own D/R rubric exactly as you score a
child. **R60**, [`USE-CASES.md`](../../docs/USE-CASES.md) §10.5:

| `merged_max_dr` | what the ask is | verdict |
|---|---|---|
| **≥ 6** | a split failure as one task (**R56**) — too heavy to be one unit | `split-needed` |
| **≤ 5** | one standard-size unit | `already-standard-size` |

`priest-decompose` refuses both contradictions, so the verdict cannot disagree with
the number and the number cannot be left out. **Only a heavy ask is split.** A
decomposition that splits an ask which was one unit multiplies runs, multiplies
gates, and buys nothing — the children then share the parent's files with no
boundary between them, which is what §10.6 refuses from the other side.

`reason` says why in the ask's own terms — it is the argument for the *number* —
and `signals[]` carries the volume evidence it rests on: independent verification
boundaries counted, surfaces or layers touched, unrelated acceptance criteria. A
verdict with no reason is a size claim nobody can argue with at the gate, and
`priest-decompose` refuses one — the same discipline `why_unsharp` is held to, with
the same stated bound.

**Count verification boundaries, never files or line estimates.** The whole basis
of the split is "what can be checked on its own", so the size question has to be
asked in the same currency. Three files behind one criterion is one unit; one file
carrying three unrelated criteria is three.

**A pass-through still goes to the gate.** The gate is not a tax on large tasks
that a small one is exempt from — a wrong size reading is exactly as unrecoverable
downstream as a wrong split, and for the same reason: nothing after this point is
still holding the original ask. `priest-decompose` cross-checks the verdict
against `tasks[]` and refuses the two contradictions (`already-standard-size` with
several tasks, `split-needed` with one), but whether the reading is *right* is a
judgement about the ask, which is the human's.

**2. Split along verification boundaries, not along files.** The question is
"what can be checked on its own", not "what lives together". A task touching
three files with one clear criterion is a better child than three tasks sharing a
criterion between them.

**3. Size each child, on the axis the rule is stated on.** Give every child a
`difficulty` and a `risk` on the plugin's own 0–8 scale, and a `tier` that is the
**bucket of the larger of the two** (`0-2 light, 3-5 standard, 6-8 heavy`) — the
workflow's own vocabulary, so a child hands over without translation. The tier is
a *bucketing*, never an independent judgement, and `priest-decompose` refuses one
that disagrees with its own `max(D,R)`.

**One standard-size unit is defined, and it is not a matter of taste** —
[`USE-CASES.md`](../../docs/USE-CASES.md) §10.1, **R56**:

| | one standard-size unit |
|---|---|
| independent verification boundaries | exactly **1** |
| acceptance criteria | **1–4**, all checking that **same** boundary |
| `max(difficulty, risk)` | **3–5** |

`max(D,R) ≥ 6` is a **split failure**, not a size — split again, or say in
`rejected[]` why it cannot be split. `max(D,R) ≤ 2` with a single criterion is a
**pass-through or a merge**, never a child of a split: `priest-decompose` notes it
rather than refusing it, because whether a tiny child earns its own verification
boundary is a judgement about the ask and therefore the human's.

**And a child must be able to fail.** **R57**: never produce a child that cannot be
independently verified, and never move a *behavioural* criterion onto a child whose
work is not behavioural. A child whose only criterion a comment, a rename or a doc
line would satisfy — when the parent's criterion was behavioural — is not a task. It
is half of one, it will verify itself green having changed nothing, and its work
belongs to the sibling that owns the boundary. This is the concrete shape of "a bad
split fails green", and it is the one thing in §10 no command can check for you.

**3b. Check the SHAPE of the graph, not just each child.** A dependency edge is the
split conceding it did not fully separate the work. Measure it in **waves against
tasks** — `bin/priest-decompose --order` derives the waves, and a wave is a parallel
set:

- **Fully serial** (wave count == task count, width 1) is **refused** — **R59**,
  [`USE-CASES.md`](../../docs/USE-CASES.md) §10.4. Every child gated on the previous
  one is zero parallelism: the ask was *sequenced*, not split.
- **Hub-and-spoke is fine at any edge count.** Four tasks in two waves has *three*
  edges and is an excellent split; the two-task chain has *one* edge and bought
  nothing. Edge count is not the signal and must not be treated as one.

**Never omit an edge to pass this check.** `depends_on` is load-bearing — a child
whose dependency has not landed does not start, whatever order the human chose — so
the graph is the floor under that choice. The rule refuses the *shape*, never the
disclosure, and hiding an edge to get a greener gate starts a child on an unbuilt
foundation with nothing downstream able to notice.

**There is no exception.** A fully serial graph is refused outright — merge the
chain, or find the boundary that lets two of these children start independently.
This rule used to carry a size escape hatch (a per-chain merged-size justification),
and **R60** removed the need for it: the merged size is now the *entry condition*
for splitting at all, so every split that reaches this check has already cleared it.
An escape hatch nothing can fail is a second copy of a threshold, and two copies of
one number drift apart.

**3c. Declare what each child WRITES, and keep unordered children apart.** Every
task carries `writes[]` — the repo-relative paths or globs it will **modify**.
**R61**, [`USE-CASES.md`](../../docs/USE-CASES.md) §10.6:

> Two tasks with **no dependency path between them in either direction** may not
> declare intersecting write sets.

Such a pair is claiming it can run at once, and if both modify the same file that
claim is false in the way this whole stage exists to prevent: each child verifies
green against its own criteria, and then they land on the same lines with no edge to
order them. `priest-decompose` refuses it.

- **Writes, never reads.** A shared read is coordination-free. A list that included
  reads would fire on every pair in a repo with a shared library, and train you to
  declare less.
- **Entries are normalised, then compared as git pathspecs where `*` crosses `/`**,
  matched both ways — `bin/*` and `bin/priest-decompose` intersect, and so do `bin/*`
  and `bin/lib/x.sh`. Normalisation drops empty and `.` segments, resolves `..`,
  strips a trailing separator and removes invisible characters, so `./bin/x.sh` and
  `bin/x.sh` are one path and a zero-width space cannot make two identical-looking
  paths differ. **Whitespace is kept**, because a space is real path content. **Case
  is not folded**: whether `BIN/X.SH` is the same file depends on the filesystem the
  run lands on, which this gate cannot see.
- **Two ways out, and the cheap one is first: add the `depends_on` edge that is
  really there, or merge the two into one task.** Never clear it by dropping the
  path from `writes[]`. The collision does not go away when the declaration does —
  it just stops being visible, which is the same disclosure asymmetry the rule above
  argues from the other side.

**4. Check coverage against the original ask, deliberately.** Walk the ask
clause by clause and find the task that covers each. Anything left over goes in
`unaddressed[]` and the claim becomes `partial`. This is the step that catches
the silent failure, and it is the one easiest to skip because the split already
looks complete.

**4b. Name what stayed foggy.** Walk the decisions the split rests on and ask of
each: *could I write acceptance criteria for this today?* Where the answer is no
and you can still say what the decision is, that is fog — record it. This is the
step that keeps an unphrased decision from being smuggled into a child as a vague
criterion, which is the same silent-green failure as a bad split.

**5. Validate, then gate.**

```
bin/priest-decompose --check <decomposition.json> [--bundle <bundle.json>]
```

Exit 0 means **well-formed, not approved**. Then present to the human: the size
verdict and its reason, the task count, each title with its tier and criteria, the
dependency order, what was rejected and why (on a split — a pass-through has
none), the coverage claim, and **the fog —
every open decision, its reason, and the children it blocks**. The validator
prints fog and `coverage.unaddressed[]` adjacently under `STILL OPEN AT THIS
GATE`, in that order, so an item claimed by both is visible; carry that block
through to the human rather than summarising it.

**5b. Ask the human. How many questions depends on what you produced.**

**On a pass-through — ONE question.** There is no split to approve and no order to
choose: `tasks[]` holds a single task, and a one-task graph has exactly one legal
ordering. Asking a human to pick it is asking them to ratify a derivation, which
teaches them to answer this gate without reading it. Ask the one thing that is
genuinely theirs:

> *Read as one unit, merged max(D,R)=N — is that right?*

That is the whole gate on this path, and it is still unconditional. A wrong size
reading is exactly as unrecoverable downstream as a wrong split, for the same
reason: nothing after this point is still holding the original ask. The evidence
you put in front of them is `merged_max_dr`, the `reason` arguing it, and the one
task's criteria — `rejected[]` is optional here, because the verdict was a reading
of a number rather than a choice among splits, and demanding the alternatives you
never chose among asks you to justify a decision you did not make.

**On a split — approve the split, and choose the order when there is one to choose.**

```
bin/priest-decompose --order <decomposition.json>
```

prints the dependency-derived order in **waves** — each wave is the set of tasks
whose dependencies are all satisfied by earlier waves. Nothing inside one wave may
be reordered ahead of an earlier wave. A wave is what the graph leaves free to
**order**, not what runs at once — priest dispatches children one boundary at a
time, so a wave never buys concurrency.

That is a **default, not the order.** The graph fixes only what *cannot* start
before what; every ordering it leaves free is the human's, and they have reasons
the graph cannot hold — which piece unblocks someone else, which one they want to
see land before trusting the rest, which one they would rather drop if the first
two go badly. Present the waves and ask which order they want the children run in.
Accepting silence here would be choosing for them under the cover of a
derivation.

Below the waves, `--order` may print lines like *"t2, t3 could run in parallel: no
dependency path, disjoint writes"* — one per wave whose tasks all declare
`writes[]` and share no path. **Present each one with the waves, at the order
question**, followed by the qualifier line printed under it: it tells the human
which children are independent, so no ordering among them is forced by the work
itself. It does **not** change dispatch — priest still starts one child at a
time — so never present it as concurrency. A wave with no such line has one
task, shares a write path, or has a task whose writes the check could not compare
(none declared, any glob, a non-ASCII path); say nothing about it rather
than guess.

Under the waves `--order` prints one `order choice:` line. **Ask the order question
only on `order choice: multiple`** — some wave holds two or more tasks, so more than
one order respects `depends_on`. On `order choice: single` every wave holds one task
and exactly one legal order exists: show it, do not ask it, and record it as the
answer all the same (`--order t1` on a pass-through). A multi-task split with a
single order is refused as SEQUENCED before it reaches this gate, so in practice
`single` here is the pass-through; the line is what decides, not the task count.
This drops a question, never the gate: approval is still asked, every time.

Record the answer rather than recomputing it:

```
bin/priest-dispatch --stage-done <id> --repo <clone> --stage ripper=ok:<path> --order t1,t3,t2 --to crusher
```

The order must be a permutation of `tasks[]` — `priest-dispatch` refuses one that
names an unknown task, omits a known one, or repeats an id — and it must respect
`depends_on`: an order placing a task before one it depends on is refused as well,
with the offending edge named. It is stored because
it is an **answer**, and a resume that re-derived it would silently replace the
human's choice with the default they chose instead of.

There is no separate *proceed?* question after this. Approving the split is the
go-ahead; asking again would be a second question with the same answer, and the
one most likely to be clicked through.

**6. Never start a child run before that answer.** A timeout is not consent
(`CLAUDE.md`), and silence at this gate is the most expensive silence available.

## The value mapping

When the task arrives through a dispatch, the dispatch record may carry a
business-value statement. Read it with `priest-dispatch --value-line <id>` and copy
it into the decomposition's root `value` node **verbatim** — never paraphrased,
because `priest-decompose` sees only your copy and cannot tell a reworded statement
from the original. The line maps onto the node exactly:

- `Value: <statement> (basis: human)` → `{"basis": "human", "statement": "<statement>"}`
- `Value: none recorded (basis: nobody-asked)` → `{"basis": "nobody-asked"}`
- no output, or no dispatch id handed to you → leave `value` out.

Then give every task a `serves_value`: a short phrase naming which part of the
value that child delivers, or `null` when it delivers none. The field is required
on every task, and a blank string is refused — a child that serves none of the
value says `null`, openly. Do not stretch a phrase to avoid a null: a child mapped
to the value by a strained reading hides exactly what the gate wants to see.

`priest-decompose` names every `null` child in a note when a human-confirmed value
is recorded, and says *no value recorded* otherwise. Neither note refuses the split
or moves the exit code; whether a child that serves none of the value belongs in
it is the human's call at the gate. A pass-through gets the same treatment: its one
task is mapped like any other.

## When a piece is fog

A piece of the ask has four honest homes, and picking the wrong one is how an open
question disappears:

| where | what it means |
|---|---|
| `tasks[]` | you phrased it, and it carries objective acceptance criteria |
| `rejected[]` | you considered this split and **closed** it — a judgment, with its reason |
| `fog[]` | you can point at the decision but **cannot yet phrase it sharply** |
| `coverage.unaddressed[]` | **no task covers** this part of the ask — forces `claim: partial` |

The distinction that matters is the last two, because before `fog[]` existed there
was nowhere else for an unresolved question to go. They are different states:

- `unaddressed[]` is about **coverage** — is there a task for this part of the ask?
- `fog[]` is about **sharpness** — is a decision inside it still unphrased?

So **fog does not force `claim: "partial"`**, and a decomposition may legitimately
claim complete coverage while carrying fog. A split whose every part has a task,
with one open decision inside it, is exactly that.

**`rejected[]` versus `fog[]`** is the other easy confusion, and the test is whether
you are done thinking. `rejected[]` is closed — you looked and decided against it.
`fog[]` is open — you looked and could not yet say. An item you are tempted to
reject with the reason "not sure yet" is fog.

### Every fog entry states why it cannot be phrased

```json
{ "id": "g1",
  "area": "per-tenant vs global rate limits",
  "why_unsharp": "nobody has decided whether tenants share a quota",
  "blocks": ["t4"] }
```

`priest-decompose` **refuses** an entry whose `why_unsharp` is absent, empty, or one
of a pinned list of placeholders (`tbd`, `unclear`, `unknown`, `n/a`, `-`, …) — the
same discipline that made the retrospective writer refuse a row with no cause (**R41**) and a
context gap with no quoted finding (**R42**). An entry that names a worry and no
reason reads at the gate as having looked, without the content of having looked.

The check is whole-string, so a real reason that merely *contains* one of those
words is accepted: *"unclear until we know whether tenants share a quota"* is a
reason and passes. A reason in any script passes — the test is "does this contain
a letter or a digit", not "is this English".

**What the check does not do, stated so its silence is not read as coverage
(R3).** It refuses a non-reason: empty, blank, invisible, or punctuation-only. It
does **not** defend against a producer that deliberately constructs an invisible
string. Four bypasses of it were found in a single run — a scalar `fog` root, a
zero-width space, a BOM, Hangul fillers — each a different code-point family, and
a denylist of invisible characters cannot terminate. Enumerating them would be
the partial-enumeration defect `docs/COST.md` §5 records. The bound holds because
of who writes this field: a producer recording a lazy entry, not an attacker.
Against `""`, `"   "`, `"TBD"` and `"..."` it holds; against a crafted string it
does not, and the gate is where a human reads the reason anyway.

`blocks[]` is optional and names the children that cannot be fully specified until
this resolves. It is validated against `tasks[].id`, so it cannot become decorative.

**Fog decides nothing and nothing routes on it.** It is a field on a stage artifact:
it writes no `decisions.jsonl` row, adds no surface class, and creates no path around
the gate. What it does is make the gate honest — the human sees what the split could
not settle, instead of inferring it from a coverage hole that means something else.

## Implementation

Your output is a JSON file matching `lib/schema/decomposition.schema.json`.

**Write it where the caller told you to.** Under `/priest` that is the dispatch
store, and the path is printed by
`bin/priest-dispatch --path <id> --repo <clone> --artifact decomposition`. This section used to
name no location at all, and `bin/priest-decompose --check` takes whatever it is
handed — so a session that died between this stage and its human gate lost the
split, and the next one had nowhere to look for it. Invoked standalone with no
path given, write beside the repo as `decomposition.json` and say where you put
it.

Here is the structure and how to fill each field:

### Schema structure (required fields)

```json
{
  "schema_version": 1,
  "task": "the original ask, verbatim",
  "produced_at": "2026-08-27T12:34:56Z",
  "sensitivity": "identified | local-only",
  "context_bundle": "path/to/bundle.json or null",
  "profile": "profile name or null",
  "assessment": {
    "verdict": "split-needed | already-standard-size",
    "reason": "why, in the ask's own terms — the argument for the number below",
    "merged_max_dr": 7,
    "signals": [ /* the volume evidence: boundaries counted, layers touched */ ]
  },
  "value": { "basis": "human | nobody-asked", "statement": "only when basis is human" },
  "tasks": [ /* array of task objects, each with "serves_value": "phrase" or null */ ],
  "rejected": [ /* array of split attempts you chose not to take */ ],
  "coverage": {
    "claim": "complete | partial",
    "unaddressed": [ /* list of things the split does not cover */ ]
  },
  "fog": [ /* open decisions you cannot yet phrase — required, may be empty */ ]
}
```

### Filling each field

**`schema_version`**: Always `1`.

**`task`**: The user's task verbatim. Do not rewrite, do not summarize. If context
from a bundle is used to justify splitting, cite it in the task or document it in
`context_refs[]` for each task that relies on it.

**`produced_at`**: ISO 8601 timestamp (e.g., `2026-08-27T14:30:00Z`). Use the
current time in UTC.

**`sensitivity`**: Inherited from the context bundle if one exists (`"identified"` or
`"local-only"`). If no bundle, use `"local-only"` because you cannot claim
`"identified"` without external context. **Never recompute this.**

**`context_bundle`**: Path to the bundle if one was provided (relative to where
`priest-decompose --check` is run), or `null`. Only used for validation; does not
travel to the adapter.

**`profile`**: The profile name from the bundle (e.g., `"acme"`, `"client-x"`), or
`null` if no bundle. Matches the bundle's `profile` exactly or validation fails.

**`assessment`**: Your size reading of the ask, from step 1b. `merged_max_dr` is
the `max(difficulty, risk)` the **whole ask** would carry **as one task**, on the
plugin's own 0-8 rubric — and the `verdict` is a reading of it, not a claim beside
it: `>= 6` is `split-needed`, `<= 5` is `already-standard-size` (a **pass-through**
— exactly one task, the ask restated with criteria). `priest-decompose` refuses
both contradictions and refuses an absent, non-integer or out-of-range number,
because a verdict derived from a field that is not there is a size claim nobody at
the gate can check.

`reason` is required and must be an argument, not a label: `priest-decompose`
refuses a blank one and refuses the placeholders that occupy the slot without
filling it (`TBD`, `too big`, `unclear`, `obvious`, …), whole-string, so a real
reason that merely *contains* one of those words passes. `signals[]` is optional
and carries the volume evidence — count **verification boundaries**, never files or
lines. **On a pass-through keep it to the boundary count**, one line or none: the
argument there is the number and its `reason`, and volume evidence for a split
that did not happen is the same manufactured justification `rejected[]` would be.

The validator cross-checks the verdict against `tasks[]` too, and refuses both of
those contradictions: `already-standard-size` with more than one task,
`split-needed` with exactly one. `assessment` is optional **as a whole** only so
decompositions written before it existed still validate; when it is present it must
be complete. A decomposition written before `merged_max_dr` existed therefore stops
validating — that break is deliberate, and `--check` says so at the point of
refusal rather than leaving it to a changelog nobody is reading at that moment.

**`tasks[]`**: Array of child tasks. Each task object:

```json
{
  "id": "t1",  // id format: t + digits (t1, t2, ..., t99)
  "title": "...",  // one-liner task name
  "tier": "light | standard",  // never heavy; must AGREE with the max(D,R) bucket below
  "difficulty": 4,  // 0-8, the plugin's own scale
  "risk": 2,        // 0-8, the plugin's own scale
  "acceptance": [ "criterion 1", ... ],  // 1-4, objective, all checking the SAME boundary
  "depends_on": [ "t1", "t3" ],  // ids of tasks this cannot start until
  "writes": [ "src/limiter.ts", "tests/limiter.test.ts" ],  // paths/globs this child MODIFIES
  "serves_value": "admins stop getting throttled",  // required: the part of the value served, or null
  "context_refs": [ "f1", "f5" ]  // optional: bundle finding ids this task relies on
}
```

**Task ID format**: `t` followed by digits, starting at `t1`. No gaps (use `t1`,
`t2`, `t3`, never `t1`, `t2`, `t4`).

**Task title**: A short summary of what this child delivers. Examples:
- "Add rate limiting middleware"
- "Write token-bucket algorithm unit tests"
- "Document the API changes"

**Tier assignment**:
- `light`: A single, focused change. Examples: add a config option, update docs,
  write a single module's tests, add a small utility function. Usually ≤200 lines
  of code produced.
- `standard`: A typical feature or fix. Examples: add a feature with tests, refactor
  a module, fix a complex bug. Usually 200–2000 lines produced or ≤2 days of work.
- `heavy`: Reject this split. Never use it. If something seems too large for
  `standard`, split it again, or list it in `rejected[]` with the reason.

**Acceptance criteria** (required, at least one per task):
- Objective and verifiable: "integration tests pass" ✓, "linter shows no errors" ✓,
  "user can do X" ✓
- Not vague: "works correctly" ✗, "handles errors well" ✗, "no bugs" ✗,
  "is clean" ✗
- Concrete: Name the test file, the linter rule, the observable behavior
- Examples:
  - "Token bucket stores burst capacity and rate in state"
  - "Middleware returns 429 when limit exceeded, asserted in integration tests"
  - "All middleware tests pass with 100% coverage"
  - "API documentation updated with rate-limit response headers"

**Dependencies**:
- `depends_on` is an array of task IDs
- `"depends_on": ["t1"]` means "cannot start until t1 is done"
- No self-dependencies (`t1` depending on itself is refused)
- No cycles (t1→t2→t3→t1 is refused)
- If there are no dependencies, use an empty array: `"depends_on": []`

**`writes`** (required on every task when the verdict is `split-needed`):
- The repo-relative paths or globs this child will **MODIFY**. Not what it reads.
- Must be **non-empty**: a task carrying acceptance criteria that claims it changes
  no file is a claim no gate can act on.
- Two tasks with **no dependency path between them in either direction** may not
  declare intersecting sets (**R61**). Fix it by adding the `depends_on` edge that
  is really there, or by merging them — never by dropping the path.
- Entries are normalised (`./`, `//`, `..`, a trailing `/`) and then compared as git
  pathspecs, where `*` crosses `/`, matched both ways: `bin/*` intersects both
  `bin/priest-decompose` and `bin/lib/x.sh`, and `./bin/x.sh` is `bin/x.sh`. Case is
  not folded.
- Every entry must name a path: an empty string, whitespace, or an invisible
  character is refused the same way a blank `why_unsharp` is. A declaration that
  names nothing cannot collide with anything, which is the cheapest way to look
  isolated without being it.
- A **pass-through** owes none: one task has no sibling to collide with.

**context_refs** (optional):
- Array of bundle finding IDs this task relies on (e.g., `["f1", "f3"]`)
- Only fill if a context bundle was provided
- `priest-decompose` will refuse refs to findings that don't exist in the bundle

**`rejected[]`**: Splits you considered but didn't take. Each object:

```json
{
  "split": "short description of the split you considered",
  "reason": "why you chose not to use it"
}
```

Examples:
```json
{
  "split": "per-route rate limiting config",
  "reason": "duplicates the token bucket logic; centralised config is simpler"
},
{
  "split": "add metrics reporting",
  "reason": "not in the original ask; users didn't ask for observability"
}
```

**`coverage`**: Does the split cover the original ask?

- `"claim": "complete"` + `"unaddressed": []` means the split covers everything
  the user asked for
- `"claim": "partial"` + `"unaddressed": ["item1", "item2"]` means the split
  covers most of it but deliberately leaves some things out. Name each gap.

Walk the original ask step by step and find which task covers each part. If you
find something not covered by any task, list it in `unaddressed[]` and set claim
to `"partial"`.

### Example walkthrough

**Ask**: "Add request rate limiting with configurable burst, using a token bucket
algorithm. Must work with async handlers."

**Analysis**:
- User wants rate limiting → feature, split it
- Token bucket is a specific algorithm → separate from integration
- Async is a constraint, not a separate task
- Config is needed → separate from algorithm

**Proposed split**:

1. **t1**: Token bucket implementation (standard) — depends on nothing
   - AC: "Token bucket stores rate and burst capacity"
   - AC: "Refill occurs at correct rate, asserted in unit tests"
   - AC: "Burst capacity prevents more than N tokens immediately"

2. **t2**: Rate-limit middleware (standard) — depends on t1
   - AC: "Middleware uses the bucket from t1 to gate requests"
   - AC: "Returns 429 when rate limited, observable in integration tests"
   - AC: "Works with async handlers (async/await)"

3. **t3**: Configuration (light) — depends on nothing (could start in parallel)
   - AC: "Rate and burst read from config file"
   - AC: "Invalid config is rejected at startup"

**Rejected splits**:
- "Metrics reporting" → not in ask
- "Per-route configs" → complicates the design; centralised is simpler

**Coverage**: Complete. All three parts (algorithm, integration, config) are covered.

### Validation workflow

After building the decomposition JSON:

```bash
bin/priest-decompose --check decomposition.json [--bundle context.json]
```

- Exit 0 = well-formed (NOT approved)
- Exit 2 = malformed (fix the errors)
- Exit 1 = cannot check (e.g., file not found)

Common refusals:
- "max(difficulty,risk) >= 6 is a SPLIT FAILURE" → split that task further
- "difficulty/risk absent or out of range" → both are required integers 0-8
- "tier disagrees with max(difficulty,risk)" → the tier is a bucketing of that axis
  (`0-2 light, 3-5 standard, 6-8 heavy`), not a separate judgement — fix whichever is wrong
- "more than four acceptance criteria" → that is more than one verification boundary; split
- "fully serial: N tasks in N waves, width 1" → merge the chain, or find the
  boundary that lets two children start independently — never delete a `depends_on`
  edge to clear it, and there is no size exception any more
- "split-needed with merged_max_dr=N, which is INSIDE the standard-size band" → the
  ask is one unit; emit it as a pass-through
- "already-standard-size with merged_max_dr=N, which is a SPLIT FAILURE as one task"
  → the ask is heavy; split it, or say in `rejected[]` why it cannot be split
- "assessment.merged_max_dr is not an integer 0-8" → score the whole ask as one task
  on the D/R rubric and record the number
- "unordered tasks writing the same path" → add the `depends_on` edge, or merge the
  two; never drop the path from `writes[]`
- "split-needed, but these tasks declare no writes[]" → every child of a split
  declares what it modifies
- "`complete` with unaddressed" → change claim to `partial` or cover those items
- "no acceptance criteria" → add at least one objective criterion per task
- "dependency cycle" → reorder or remove edges
- "vague criterion like 'works correctly'" → state what specifically is checkable

### What to do when validation fails

Read the error message from `priest-decompose`. It names exactly what is wrong. Fix
it and re-validate. Do not proceed to the human gate until exit 0.
