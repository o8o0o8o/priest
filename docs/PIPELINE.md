# The pipeline — stages, adapters, and what `priest` may wire together

`priest` began as a dispatcher for **one** gated workflow. `lurker` and `ripper`
are not that shape, and pretending they are is the design smell this document
exists to prevent.

[`VISION.md`](VISION.md) adds two things to this document's job. **V5** wants a
component that *writes* to a source it read, which neither existing contract
covers — so there is a **third shape** below, specified and unbuilt. **V8** asks
whether components should be able to call each other at all, which this document
records as an open question and deliberately does not answer.

## Two contracts today, and a third that is specified

|  | **Adapter** | **Stage** | **Emissary** — R54 |
|---|---|---|---|
| Example | `crusher` (`lib/*.jq` + `plugins/crusher/`) | `lurker`, `ripper`, `gleaner` | none yet. A posting `lurker` (V5) is the first |
| Shape | a long-running workflow that **yields** and waits | a bounded producer that **runs to completion** | a producer that also **emits** to a system outside this machine |
| priest's job | stand at its gates, answer or escalate | invoke it, validate its artifact, carry it forward | validate the artifact, then **gate the emission** |
| Contract | the five rows of [`CONTRACT.md`](CONTRACT.md) §6 | the four in *Stage obligations* below | the four, plus the three in *Emissary obligations* below |
| Writes a `decisions.jsonl` row | yes — one per gate | **no** — see *Why a stage logs nothing* | **yes**, at the emission gate — it is answered in a human's place |
| Can be resumed | yes, `(repo, branch)` | no; re-run it | **no, and it must not be** — a re-run would post twice |
| Status | **built** | **built** | **specified, unbuilt.** Gated by V7 — nothing posts externally for now |

An adapter has gates because a workflow that edits your repository over an hour
has moments where a human must be able to say no. A stage has none because it
produces a document, and the moment to say no about a document is when you read
it. Giving a stage gates would manufacture yield points that exist only so priest
has something to stand at.

## Stage obligations

Four, and a stage that needs a fifth is a change to this interface rather than a
special case:

| # | Obligation | Why |
|---|---|---|
| 1 | **Invoke** — how to start it | Same as row 1 of [`CONTRACT.md`](CONTRACT.md) §6 |
| 2 | **Emit** — one artifact, matching a schema in `lib/schema/` | An artifact priest cannot validate is prose, and prose is what `CLAUDE.md` forbids routing on |
| 3 | **Declare provenance** — every claim carries where it came from | A stage reads things priest cannot re-read. An unattributed claim cannot be checked, and cannot be withdrawn when its source turns out to be wrong |
| 4 | **Declare sensitivity** — what in the artifact is identified | Determines what may be committed, what may be sent, and what must stay on the machine |

## The three stages, as data

Each stage had its own `adapters/<name>/ADAPTER.md` until the adapter layer was
collapsed into `lib/`. Those three files were roughly four-fifths restatement of this document
— each opened by declaring *"a stage, not an adapter"*, which is a file explaining
that it is not the thing its directory means — so the compact part is here, once,
and the arguments stayed with the skills where a reader is already looking.

| | `lurker` | `ripper` | `gleaner` |
|---|---|---|---|
| invoke | `skill:lurker` | `skill:ripper` | `skill:gleaner` |
| deterministic half | `bin/priest-context` | `bin/priest-decompose` | `bin/priest-report` |
| artifact | context bundle | decomposition, carrying a size `assessment` | issue report |
| schema | `lib/schema/context-bundle.schema.json` | `lib/schema/decomposition.schema.json` | `lib/schema/report.schema.json` |
| validator | `priest-context --validate` | `priest-decompose --check` | `priest-report` (validates as it writes) |
| provenance | `findings[].provenance`, cross-checked against `sources[].id` | `tasks[].context_refs` → `findings[].id`, cross-checked when `--bundle` is passed; `rejected[]` records the splits not taken and `fog[]` the decisions not yet phrasable | the field each row came from, plus `extracted` beside `seen` per source |
| sensitivity | `identified` unless every source is local | **inherited** from the bundle, never recomputed | `identified`, with no second value available |
| scope | one profile per bundle | the bundle's | the run |
| gate | none | **ALWAYS HUMAN** — no exception rule, no `--approve` flag. Two questions: approve the split, and **choose the run order** | none |
| position | before the workflow | before the workflow | **after** it |
| writes a decision row | no | no | no |
| egress | **NONE** — never committed, never sent. Its PATH is named in the workflow handover, which seeds the run (R52) | none | `priest-send` only |

Two cells are load-bearing rather than descriptive. `ripper`'s gate has no
exception rule because it has been measured on nothing, and a bad split fails
**green** — every child passes its own acceptance criteria while the whole is
unfinished. And `lurker`'s `egress NONE` is the current contract rather than a
placeholder: [`VISION.md`](VISION.md) V5 will make it an **emissary**, which is a
change of shape and not a relaxation of this row.

## One reader per question — where discovery lives

The stage/workflow split says what each component *owes*. This says what each one
is allowed to *read*, which is a different question and was for a long time
answered twice: `lurker` read the ticket to build a bundle, and the workflow's own
Phase 1 reconnaissance read the same ticket to build a plan. Two API calls, two
readings that can disagree, and no record of which one the plan was built on.

The line is drawn by **what the question is about**, not by where the answer
happens to live:

| the question | who reads it |
|---|---|
| what the task **is** — the ticket, the Slack thread, the Notion page, the repo history, what earlier runs parked | **`lurker`** |
| what the code **is** — the running UI, the baseline screenshot, a library's current API, live DOM and console | **the workflow's own recon** |

The second half needs a checkout, a browser, or an already-chosen approach, and it
is answered *while planning against a specific codebase*. `lurker` has none of
those: it runs before a worktree exists, and a screenshot with no branch to compare
against is a picture rather than context.

**The workflow keeps its full recon when nothing dispatched it.** `/crusher` typed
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

Stage output goes to its own artifact file. `priest-analyze` may read it; the
corpus does not.

**An emissary is the one exception, and the exception is the definition.** It
writes a row precisely because it *does* decide something in a human's place: it
decides that a message goes out. That is a counterfactual a human could have
answered differently, which makes it scoreable, which is the whole test **R49**
applies. So the emissary shape does not weaken the stage rule — it is what the
stage rule looks like when the thing being produced leaves the machine.

## Emissary obligations — R54, specified and unbuilt

Three, on top of the four a stage owes. They exist because
[`VISION.md`](VISION.md) V5 wants `lurker` to post comments eventually, and the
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

## The order, and the one gate that is not optional

```
lurker  ──►  ripper  ──►  crusher (×N)  ──►  gleaner
context      decomposition    the gated workflow    issue report
bundle       + HUMAN GATE                           + send
```

`gleaner` is the only stage that runs **after** the adapter, and that placement is
the whole reason it can exist without gates: it reads a finished run, so there is
nothing left to hold. It is also the only stage whose input is priest's own stores
as well as run state — the 2i context gaps and the G7 verdict are priest's
readings, not the plugin's, which is why the emitter adds those rows and the
adapter does not.

Every stage **defaults to `on`**, so the line above is what `/priest <task>` does
out of the box. Each remains a key: `priest-config set lurker off` removes that
step, and all three `off` is straight to the adapter, which is what the defaults
used to be.

That is still consistent with the property `CLAUDE.md` protects for priest itself
— *a thing nobody chose at the moment it acted has stopped being optional* —
because the choosing did not disappear, it moved. A default a user can read in
`SETTINGS.md`, see named in the one prompt when it is `ask`, and override with one
command is a choice they make once. A step with **no key** would be the thing that
rule forbids, and none of these is that.

What the flip does not license, and this is the half worth guarding: **priest
still never inserts a stage on its own reading of the task.** The default-on
change moved *who set the standing instruction* — the shipped configuration rather
than each user individually — and changed nothing about priest deciding a task
looks like it would benefit.

**Two consequences, both paid rather than waived.** `ripper` now runs on tasks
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
line. And `lurker`'s bundle is now handed to the workflow, which
makes the run **seeded**: under **R52** priest escalates that run's plan gate
instead of judging it, so escalation there becomes the common case. Priest gives
up authority in exchange for the run having read the context.

## Scenarios — one pipeline, several routes through the adapter

[`VISION.md`](VISION.md) **V3**: beyond the full task workflow there are narrower
routes — **code review only**, **docs**, **refactor**, and more. **Status:
`decided, unbuilt`.**

The shape is settled even though nothing implements it: a scenario is a **route
through the adapter**, not a new contract. It changes obligation 1 — *how to start
the workflow* — from one invocation into a named set of them, and touches none of
the other four. That matters, because the alternative reading is that each
scenario becomes its own adapter, which would multiply the four obligations that
have nothing to do with which route was taken.

Two constraints, both already rules:

- **The human names the route (R53).** `priest` never infers that a task "looks
  like" a docs task. That is **R44** arriving from the other direction: the human
  names what is *chosen*, the diff names what is *observed*.
- **A route may not invent a gate, and may not remove one.** A review-only route
  still stops where the workflow stops. A route that skipped the plan gate because
  "it is only a review" would be `priest` deciding a scope question by choosing a
  route, which is what R53 forbids.

**Blocked on V3a**, which is the real reason there is only one adapter today:
the two rows of `CONTRACT.md` §6 that say how the workflow is *invoked* and where
its state *lives* are prose, read by nothing. Until they are read, a second route
is an edit to core rather than a table entry.

## Open — hierarchy, or calls between components?

[`VISION.md`](VISION.md) **V8**, and **`open` on purpose.** Recorded here because
this is the document the answer would change; not answered here, because it was
asked as a question and a default answer is the one outcome worth avoiding.

**Today:** a strict one-level hierarchy. `priest` invokes each component in the
order above. No component invokes another; the adapter cannot invoke a stage.

**What any answer must satisfy** — the current shape is load-bearing rather than
conventional, which is what makes this a real question:

1. **The plan gate's independence.** Free calls restore the path where `priest`
   seeds a plan it later judges. **R52** pays for that path once, deliberately,
   in one direction, with an escalation. A general permission spends it everywhere
   and buys nothing back.
2. **The denominator of every published rate.** Only the adapter writes decision
   rows. A component reachable mid-run at a gate becomes a decider, and rows that
   were never decisions inflate every agreement rate and the count that opens
   `ROADMAP` Step 1's exit gate (**R49**). Three commands already made that
   mistake; `tests/lifecycle-skills.test.sh` exists because of it.
3. **Resumability.** An adapter resumes on `(repo, branch)`; a stage is re-run. A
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

**Ripper's output is always a human gate, with no exception rule.** The plan gate
earned its exception clauses (`R27`) from six measured runs. Ripper has none, and
a decomposition is the highest-stakes artifact in the pipeline: a bad split is
not caught downstream, because each child run then verifies itself against the
wrong contract and passes. `n=0` is not evidence that a rule would be safe — it
is the absence of evidence, and `CLAUDE.md` gates deciding power on measurement.
Revisit when there is a labelled sample, not before.

## Sensitivity, and the rule that survives convenience

A stage's artifact is **identified data** unless its schema says otherwise.
`lurker`'s is the most identified thing in this repository's orbit: third-party
message text, ticket titles, client names, the names of people who are not the
user. It therefore:

- is written outside the repo (`.priest/` is gitignored; the default lives under
  `~/.claude/priest/`, beside the corpus and for the same reason),
- **never** reaches `priest-send`'s envelope — not redacted, not summarised, not
  counted. The envelope's existing fields are the user's own runs; lurker's are
  other people's messages, and no consent covers that,
- is scoped to **one profile**, so a bundle gathered for one client cannot be
  read into another's task. This is enforced structurally rather than carefully:
  the bundle records its profile and `priest-context --require-profile` refuses a
  mismatch.

`ripper`'s artifact inherits the sensitivity of whatever lurker fed it, which is
why it carries the field rather than recomputing it.

`gleaner`'s artifact is `identified` with **no second value available**, and the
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

Unlike lurker's bundle, gleaner's artifact therefore **may** reach `priest-send`.
The distinction is whose words they are: lurker carries other people's messages and
no consent covers that, while a gleaner row carries the sender's own run.
