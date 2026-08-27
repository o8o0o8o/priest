# The pipeline — stages, adapters, and what `priest` may wire together

`priest` began as a dispatcher for **one** gated workflow. `lurker` and `ripper`
are not that shape, and pretending they are is the design smell this document
exists to prevent.

## Two contracts, not one

|  | **Adapter** | **Stage** |
|---|---|---|
| Example | `crusher` (`adapters/crusher/`) | `lurker`, `ripper`, `gleaner` |
| Shape | a long-running workflow that **yields** and waits | a bounded producer that **runs to completion** |
| priest's job | stand at its gates, answer or escalate | invoke it, validate its artifact, carry it forward |
| Contract | the five obligations in `adapters/<name>/ADAPTER.md` | the four in *Stage obligations* below |
| Writes a `decisions.jsonl` row | yes — one per gate | **no** — see *Why a stage logs nothing* |
| Can be resumed | yes, `(repo, branch)` | no; re-run it |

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
| 1 | **Invoke** — how to start it | Same as an adapter's obligation 1 |
| 2 | **Emit** — one artifact, matching a schema in `lib/schema/` | An artifact priest cannot validate is prose, and prose is what `CLAUDE.md` forbids routing on |
| 3 | **Declare provenance** — every claim carries where it came from | A stage reads things priest cannot re-read. An unattributed claim cannot be checked, and cannot be withdrawn when its source turns out to be wrong |
| 4 | **Declare sensitivity** — what in the artifact is identified | Determines what may be committed, what may be sent, and what must stay on the machine |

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

Every stage is **optional and off by default**. `/priest <task>` with no pipeline
configured behaves exactly as it does today — straight to the adapter. This is
the same property `CLAUDE.md` protects for priest itself: a thing nobody chose at
the moment it acted has stopped being optional.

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
