# LEDGER-SPEC — implementation detail

Companion to [`LEDGER-PLAN.md`](LEDGER-PLAN.md) (the order) and
[`findings-ledger.html`](findings-ledger.html) (the reasoning and the evidence). This file
is what a person needs to build it: paths, formats, algorithms, CLIs, failure policy, tests.

Where a rule here has evidence behind it, the evidence is named in one clause and not
re-argued. Where it does not, it says so.

---

## 0. Context an implementer needs

Self-contained on purpose: everything below is enough to build from without reading the
design page.

**The problem.** 60 finished priest-crusher runs across 12 repos wrote **423 defect findings**
(407 `followups[]` + 16 `gates.code_review.deferred[]`) and parked them as out of scope.
**No run has ever read one.** Three runs reworked the same file in seven days with each
one's notes sitting unread in `.priest/priest-crusher/`.

**Why they went unread — the load-bearing finding.** Not storage, not search. The findings
were on disk, structured, keyed by branch. The failure is *timing*. Meta deployed Infer with
the same analysis and the same sub-20% false-positive rate, first as a nightly whole-codebase
report and then as a bot comment on the diff at submission: fix rate went from **~0% to
>70%**. Semgrep reproduced it across 50,000+ repos — **4.8 days** to fix at PR time versus
**43 days** for the same finding types in batch. Our 423 were filed where nobody was standing.

**Two corollaries that constrain the build.** Google states its analysis dashboards were
*"only useful for analysis writers"*, not for driving fixes — so **no browsable backlog**
for the consumer. And surfacing is necessary but not sufficient: proactively resurfacing
obsolete TODOs *with the fix already written* got 9 merged of 18 PRs, so **~50% uptake is
the ceiling** even done well.

**Why storage is dedicated rather than harvested.** The corpus lives inside the worktrees
`priest-crusher-gc` reclaims — merged-and-clean always, 7 days for chore/docs, 14 for fix, 30 for
feat. One run's branch ref is already gone. But the plugin already solved this for a
different record: `hooks/record-outcome.sh` is a `Stop` hook writing a **clone-wide**
append-only ledger resolved through `hooks/lib/clone-scope.sh` to the *main* working tree,
which exists precisely because a cross-run ledger resolved per-worktree *"fragments into
nothing"*. gc prunes branch *folders* and never that file. **And `outcomes.jsonl` already
records `"followups": 6` — the count. It keeps the number and discards the findings.** That
one field is the whole gap.

**Why serving is capped.** Reflexion bounds retrieved memory to 1–3 items explicitly to fit
context. Performance degrades monotonically with input length even on trivial tasks across 18
models tested, and a single irrelevant item measurably hurts accuracy. Separately, agents
invoked available stored workflows in only **18.5%** of tasks, and that system's action-F1
came out *below* its no-memory baseline — a served item can make things worse.

**Why exactly one distillation hop.** A written-out lesson beats replaying the raw trajectory
by +8 points, and removing the reflection step erases the gain entirely. But an agent at
**100% accuracy fell to 52.6%** on the same solved set after ten consolidation rounds, with
the update step isolated as the cause. And one hallucinated fact self-amplified to **808
duplicate entries** in a production store that was **97.8% junk** on audit — a pipeline
topology bug, not a model-quality one, since upgrading the extraction model did not help.

**Why the metric is per-item usefulness.** Tricorder's *effective false positive* is *"any
report where a user chooses not to take action"* — thresholds ≥10% probation, 25% retire,
best analyzers 0–3%. Of several hundred hand-coded real suppressions only 4–5% were true
false positives; 61% were *unactionable*. It measures actionability, which is what we want.
Do **not** use self-report: in a randomised trial developers perceived a +20% speedup while
measured **19% slower** — wrong sign, and more observations cannot fix a validity problem.

**Why the store ships empty.** Cross-project defect prediction succeeds in **21 of 622**
project pairs — 3.4%. Ship the process and pitfall tiers as content; ship the path tier empty.

**Binding invariants.** priest never makes the plugin depend on it; priest ships no hook and
runs only when a human runs it; prior art reaches a run via the plugin's Phase 1 or a human,
never priest's handover; never edit a run's files from outside the run; never commit another
project's identity; route on class, never a confidence score.

**The consequence of the no-hook rule.** An instruction file carries *"no guarantee of strict
compliance"*, and hard enforcement needs a hook priest may not ship. So **anything that must
never be skipped cannot live in this ledger** — it belongs in the plugin as a gate. The
ledger is advisory by construction.

---

## 1. Storage

### 1.1 Locations

| Path | Owner | Lifetime | In git |
|---|---|---|---|
| `<main-tree>/.priest/priest-crusher/findings.jsonl` | **plugin** (proposed) | clone-lifetime; `gc` does not touch it | no |
| `<main-tree>/.priest/priest-crusher/outcomes.jsonl` | plugin (exists) | clone-lifetime | no |
| `~/.claude/priest/corpus/` | priest | permanent; the frozen backfill source | no |
| `~/.claude/priest/ledger/entries.jsonl` | priest | derived, rebuildable | no |
| `~/.claude/priest/ledger/raw.jsonl` | priest | derived, rebuildable | no |
| `~/.claude/priest/ledger/feedback.jsonl` | priest | **not** rebuildable — the only irreplaceable file | no |
| `~/.claude/priest/ledger/state.json` | priest | derived | no |
| `~/.claude/priest/ledger/schema.json` | priest | versioned with the code | — |

Honour `CLAUDE_CONFIG_DIR` if set, falling back to `$HOME/.claude`, matching
`bin/priest-policy`. The plugin's own equivalent is `CRUSHER_HOME`.

`feedback.jsonl` is the one file that cannot be regenerated: entries and raw records can
be rebuilt from their sources — the frozen corpus, `findings.jsonl`, and **live run state**
— but a human's judgement that an item was useless exists nowhere else. Back it up; never
truncate it on a rebuild.

**And "rebuilt from their sources" is weaker than it sounds, which matters because the one
thing this file calls irreplaceable is not the only thing a rebuild loses.** Live run state
is not frozen: `priest-crusher-gc` reclaims merged worktrees, so a run harvested today may be gone
tomorrow and its findings unrebuildable from anything. Distillation is also lost — `claim`
and `kind` are a judgement, `distil_hops` is pinned at 1 so re-deriving is forbidden, and a
rebuild drops them. So a rebuild recovers the rows it can still see, not the store.

### 1.2 Why the read side is disposable

`entries.jsonl` is a *derivation* of its three sources — `findings.jsonl`, the frozen
corpus, and live run state. Any change to distillation, anchoring or tagging is a full
rebuild, not a migration. This is what
makes it safe to change our minds — and it is why `table_version` and `schema` travel on
every row.

### 1.3 Format rules

- One JSON object per line, UTF-8, no trailing comma, newline-terminated.
- Append-only. Never rewrite a line in place; a status change appends a new row and the
  reader takes the last row per `id`.
- Every row carries `schema` (integer). A reader encountering a `schema` it does not know
  **skips the row and counts it**, never guesses.
- Writes go through a temp file + `mv` where a whole-file rewrite is unavoidable, so a
  crash cannot leave a half-line.

---

## 2. The entry schema

```jsonc
{
  "schema": 1,
  "id": "f_9c41e2a8",          // sha256(repo_key + anchor.content_key + claim)[0:8], prefixed
  "status": "live",            // live | moved | invalidated

  "repo_key": "a9564a6e6a44",  // the plugin's project_key hash ONLY — no basename, no path
  "anchor": {
    "path": "src/models/app-config.js",
    "glob": null,              // set INSTEAD of path for cross-cutting findings
    "module": "src/models",    // coarse fallback when the file is renamed away
    "line_hint": 83,           // hint only; never matched on
    "blame_sha": "1b16e0c",
    "blame_pin": "frozen-ts",  // frozen-ts | state-base | branch-head | record-base — §4.2
    "content_key": "a4f1c39e…",// sha256 of the normalised anchored lines
    "confidence": "exact"      // exact | basename | module | none
  },

  "claim": "findByHostname() returns the first match without asserting uniqueness.",
  "raw_ref": "r_4471",         // → raw.jsonl; MANDATORY
  "distil_hops": 1,            // MUST equal 1
  "distilled_by": "claude-opus-5",

  "tags": {
    "kind": "test-gap",        // the single judgement
    "scope": "repo",           // repo | tool | process — fails closed to repo
    "consume_at": ["plan", "verify"],   // DERIVED from kind, never authored
    "table_version": 1
  },

  "origin": {
    "run_branch": "fix/event-schema-location",
    "source_array": "gates.code_review.deferred",
    "source_label": "code-review-r3",   // raw, unnormalised
    "phase": "code-review",             // normalised, or "other"
    "at": "2026-08-07T00:00:00Z",       // as found; often day-resolution
    "run_tip_epoch": 1754582614         // orders same-day findings
  },

  "first_seen": "2026-08-21T05:36:09Z",
  "last_confirmed": "2026-08-21T05:36:09Z",
  "invalid_at": null,
  "retired_reason": null,      // anchor-gone | resolved-upstream | not-useful | superseded
  "superseded_by": null,       // id, when a later finding replaces this one;
                               // written by `priest-ledger --supersede <old> --by <new>`

  "served_count": 0,
  "acted_count": 0,
  "suppressed": false
}
```

### 2.1 Field constraints

| Field | Type | Constraint |
|---|---|---|
| `schema` | int | required; `1` |
| `id` | string | `^f_[0-9a-f]{8}$`; collision → extend to 12 chars, never overwrite |
| `status` | enum | `live` `moved` `invalidated` |
| `repo_key` | string | 12 hex; the hash half of the plugin's `project_key` — **never a path, never the basename** — see §7.1 |
| `anchor.path` | string\|null | repo-relative, POSIX separators; null iff `glob` set |
| `anchor.glob` | string\|null | null iff `path` set; exactly one of the two is non-null |
| `anchor.line_hint` | int\|null | informational; a reader that matches on it is a bug |
| `anchor.content_key` | string\|null | null only when `confidence` is `none` |
| `anchor.blame_pin` | `frozen-ts` \| `state-base` \| `branch-head` \| `record-base` | which route produced `blame_sha` (§4.2). A `branch-head` row is anchored to a **drifting** ref and its `content_key` will re-key when that branch moves; a store carrying any is not reproducible. `record-base` is the live path's route and is the **strongest** of the four: the run recorded the commit it was actually based on, so nothing is inferred from a tip and a timestamp. It is still validated as a resolvable 40-hex object before use — a base the clone can no longer resolve is counted `stale_base`, never guessed around |
| `anchor.confidence` | enum | `exact` `basename` `module` `none` |
| `claim` | string | 1–400 chars; a single assertion, present tense |
| `raw_ref` | string | required, non-null; an entry without evidence is not storable |
| `distil_hops` | int | **must be 1**; any other value is a rejected row |
| `tags.kind` | enum | the five in §3.1; no sixth without a fixture |
| `tags.scope` | enum | `repo` `tool` `process`; absent/unclear ⇒ `repo` |
| `tags.consume_at` | array | derived; a writer setting it directly is a bug |
| `served_count` | int | ≥ `acted_count` |

### 2.2 `raw.jsonl`

```jsonc
{ "schema": 1, "id": "r_4471", "run_branch": "…", "source_array": "gates.code_review.deferred",
  "verbatim": "findByHostname() returns the first match…",  // the finding's TEXT
  "source_element": { … },     // the whole array element, unchanged
  "harvested_at": "2026-08-21T05:36:09Z" }
```

Write once, never rewrite. **Two fields, not one**, and the split is load-bearing:

- `verbatim` is the finding's **text** — the note, or the bare string for the four
  bare-string followups, which are stored as strings rather than coerced. This is what a
  distiller reads and what the fidelity tests pin. It survives tab, newline, CR and
  backslash intact (carried out of `jq` as base64, never through a delimited format).
  Two limits, stated rather than claimed away: it reaches the shell through a command
  substitution, so **trailing newlines are stripped** and a **NUL cannot be carried**. The
  corpus contains no note of either shape.
- `source_element` is the **whole array element**, unchanged. It exists because §4.1 makes
  the raw record the distiller's only input, and a distiller that cannot see `location`
  cannot do §3.4's phase normalisation. Storing only the text silently dropped `at`,
  `source`, `label`, `location`, `grade` and `resolved` from the store — recoverable only
  because the corpus is frozen and permanent.

Deduped by `id`, which is content-addressed over `(repo, branch, source_array, text)`. So
the invariant is **`raw_written + raw_already_present == in`**, *not* `wc -l raw.jsonl == in`:
the two differ whenever the corpus holds the same finding twice, and it does —
`monorepo/fix/cdc-per-channel-resubscribe-liveness` is frozen twice, so 492 emitted rows
carry 488 distinct findings. Collapsing those four is correct: one finding, one run, two
snapshots.

### 2.3 `feedback.jsonl`

```jsonc
{ "schema": 1, "at": "…", "entry_id": "f_9c41e2a8", "run_branch": "…",
  "phase": "plan", "outcome": "acted", "note": null }
```

`outcome` ∈ `acted` | `not-useful` | `already-fixed`. `phase` is required — the primary
metric is per `(kind, phase)` cell and cannot be computed without it.

`already-fixed` is deliberately distinct from `not-useful`: it means the finding was real
and has since been resolved, which should retire the entry rather than count against the
source's precision.

---

## 3. Tagging

### 3.1 The kinds — revised against the corpus

My first cut was five kinds. Classifying the real 407 notes broke it in three places, so the
taxonomy below is the revision. Counts are **keyword-derived, overlapping and indicative** —
they establish that a population exists, not its exact size.

| kind | observed | `consume_at` | why that moment |
|---|---|---|---|
| `defect` | the plurality | `plan`, `code-review` | scope decision; reviewer should know it is known |
| `doc-drift` | **33** | `docs` | nothing to decide; it is a docs-phase edit |
| `test-gap` | **32** | `plan`, `verify` | the fixture gets written at verify |
| `perf` | **23** | `implement`, `code-review` | **not** `plan` — usually already accepted at approval |
| `hazard` | **18** | `plan`, `implement` | a named trigger condition; actionable while writing |
| `security` | **15** | `plan`, `code-review` | same route as defect, ranked above it |
| `drift` | ~10, from `history[]` | `plan` | a scoping warning; nothing to do later |

**Three corrections to my first cut, each forced by the data:**

- **`perf` and `doc-drift` were missing** — together roughly 14% of the corpus, with nowhere
  to go. Folding them into `hazard` would have lost the routing distinction that is the
  point of the tag: a perf note belongs at implement, a doc-drift note at docs, and neither
  is a planning decision.
- **`security` split out of `defect`** — same phases, but it must rank above defect in a
  capped serving. With a cap of 3, ranking is what decides what a reader sees.
- **`convention` is dropped.** Zero instances in a 20-note hand classification and no
  keyword population. It was a kind I invented; the corpus does not contain it.

`drift` is the one kind that never appears in `followups[]` — it comes only from `history[]`
entries with `result: drift`, a population of roughly 10. Its source is different from every
other kind's, and a reader that looks for it in followups will find none and conclude wrongly.

### 3.2 The routing table

Committed as data (`lib/consume-at.json`), read by both the tagger and the
server so they cannot drift — the lesson `plugins/priest-crusher/hooks/lib/clone-scope.sh`
records. (Spelled in full, because there is no `lib/clone-scope.sh`; the two other
references in this file, in §1 and §10, already give the path correctly.)

`table_version` increments on any change, and a change re-derives `consume_at` on every row.
Rows are never left on an old table silently.

**Still unvalidated.** The kinds are now evidence-backed; their *phases* are not. Nothing
measured says a test-gap is best surfaced at plan rather than verify. Step 7 corrects this
from the per-cell not-useful rate.

### 3.3 Deriving `scope`

```
if claim or anchor names a repo-specific identifier   → repo
elif kind == convention and the claim names a tool/language, not a module → tool
elif kind is process-shaped and names no code at all  → process
else                                                  → repo        # fails closed
```

`repo` is the safe default because cross-project transfer succeeds in 3.4% of project
pairs. A `repo`-scoped entry must be *unable* to serve elsewhere — enforce by requiring
`repo_key` equality, not by filtering at render time.

**Settled by investigation: `repo` is very nearly the only populated scope.** Sampling the
notes that name no file path at all — the obvious candidates for a portable lesson — they
are still repo-specific: they name functions (`getDocumentByHostname`), collections, feature
flags (`PAYLOAD_HOSTNAMES`), components (`PackageListItem.propTypes`). Lacking a path is not
the same as being portable.

The exception is real but small: roughly **15 of 407** are portability or shell/tool traps
("relies on `sed` matching `\t` — true on macOS/GNU, not guaranteed on every BSD `sed`").
Those are genuinely `tool`-scoped, and they are exactly what `PITFALLS.md` is for.

So the two-mechanisms problem resolves as follows, and this removes work rather than adding
it:

| scope | population | mechanism |
|---|---|---|
| `repo` | ~all 407 | the ledger |
| `tool` | ~15 | **`PITFALLS.md`** — stays markdown, with its reproducer |
| `process` | 0 in this corpus | **`PROCESS-RULES.md`** — stays markdown |

**The cross-repo glob-serving path is therefore not built.** The `scope` field stays as the
safety assertion (fails closed to `repo`, enforced by `repo_key` equality), but no code
serves an entry into a repository it did not come from. Untested code that crosses repo
boundaries is precisely the 3.4% risk, and it would have zero population to test against.
A `tool`-scoped finding is promoted by a human into `PITFALLS.md`, with the reproducer that
file requires — which is a higher bar than the ledger could enforce anyway.

### 3.4 Normalising `origin.phase`

`followups[].source` has 72 distinct raw values in the corpus and does not reduce cleanly.
Map to the closed set `plan · critique · define · execute · implement · verify ·
code-review · gate-a · gate-b · docs · final-review · handover · release`, and everything
else to `other`.

**Publish the `other` rate.** A normaliser that buckets unknowns into the nearest match
turns a phase-keyed reading into fiction.

---

## 4. Algorithms

### 4.1 Distillation

Input: one `raw.jsonl` record. Output: `claim`, `kind`. Nothing else.

**`kind` is priest's judgement, not the plugin's.** Investigated and settled: the plugin has
no kind-like vocabulary to reuse. What it has is *severity* — `deferred[].label` ∈
{`required` ×10, `follow-up` ×2}, and `quality.defects.by_severity` with 24 distinct values
dominated by `required` ×33, `followup` ×27, `blocker` ×21. That is disposition, not type.
Asking the plugin to emit `defect`/`perf`/`doc-drift` would be inventing a taxonomy for the
dispatcher's benefit — a Rule 0 smell. So the plugin persists the finding verbatim plus the
severity it already has; priest assigns `kind` on harvest.

One partial exception worth wiring: severity `weakly-satisfied` (4 occurrences) maps to
`test-gap` deterministically, because the process rule already states that a weakly-satisfied
verdict means no fixture discriminates the criterion. A derivable mapping beats a judgement
wherever one exists.

Contract:

1. Exactly one call per raw record. `distil_hops` is 1 and stays 1.
2. **Input is the raw record only.** Never another entry, never a previous claim, never
   anything the ledger has served. This is the loop that produced 808 duplicates from one
   false fact.
3. Restate as a **property of the code**, not a process decision. A note saying
   "required-labelled but non-reopening" becomes "the two orderings are covered only by
   enumeration; an ordering regression would not fail the suite."
4. A strong model. Extraction quality is the bottleneck, not retrieval.
5. Refuse rather than invent: if the note does not support a claim about code, emit
   `kind: null` and the entry is not stored — counted as `unclaimable`.

**What the distiller actually faces, measured over the 407 notes.** The notes are well
written; the problem is that they are addressed to *the run that wrote them*.

- **45 open with a run-local identifier** — `F3:`, `F6:`, `GB3`, `F13-2 (ac:2,3 …)`. These
  are per-run finding numbers and are meaningless to any later reader. Strip them.
- **Process framing must go too**: "the round-2 batch", "the Phase-4 batch", "Gate B pass 4",
  "recorded at the site". A future planner cannot act on a reference to a batch that no
  longer exists.
- **150 already carry `file.ext:line`.** Do not paraphrase these away — they are the anchor
  input, and the anchor step reads them.
- **20 carry a `PARKED` marker** and 2 `TRACKED FOLLOW-UP`. Both mean deliberately deferred,
  which is storable. Keep the fact, drop the ceremony.

So distillation is mostly **de-contextualising**, not summarising. The single test: could a
reader who has never seen this run act on the claim?

**Prompt contract** (the operative instruction, not the whole prompt):

> You are given one finding written by a reviewer during a past automated run, plus the file
> it concerns. Restate it as a single present-tense claim about the code that a future
> engineer touching that file could act on.
> Strip run-local identifiers (F3, GB6, round-2 batch, Gate B pass 4) and all process
> framing. Keep any `file.ext:line` reference verbatim. Do not add consequences, severity,
> or advice the note does not contain. If the note does not support a claim about code —
> it is purely procedural, or a decision record — return `kind: null` and no claim.
> Then classify: defect · doc-drift · test-gap · perf · hazard · security · drift.

### 4.2 Anchoring

**Both halves must be pinned, and `blame` is only one half.** An anchor is a function of a
specific tree, so *path resolution* and *blame* must read the same one. Resolving paths
against a repo's live index while blaming a pinned commit means the same corpus rebuilds a
different ledger the moment someone deletes or renames a cited file — six of the twelve
origin repos carry uncommitted work, so this is a matter of when. Resolve against
`ls-tree -r --name-only <pin>`, never `ls-files`.

**Establishing the pin, in descending order of trust.** The route taken is recorded as
`anchor.blame_pin`, because a pinned row and a fallback row are otherwise indistinguishable:

| route | source | stable? |
|---|---|---|
| `frozen-ts` | the commit the branch pointed at when the corpus was frozen | yes |
| `state-base` | a full SHA the run itself recorded in `state.base` | yes, though an **earlier** tree |
| `branch-head` | the branch's current head | **no — drifts** |

`state-base` deliberately outranks `branch-head`. An earlier tree refuses findings about
code that did not exist yet, and a refusal is counted and visible; a drifting head instead
re-keys `content_key`, so the same finding is stored again under a new `id` every time
anyone commits — corruption a funnel reports as a clean `duplicate: 0`.

> **`git rev-list --before=<x>` succeeding is NOT evidence of a pin.** git's approxidate
> never rejects: `--before=0` and `--before=<garbage>` both exit 0 and return the branch's
> **live head**. So the timestamp must be validated as a plausible epoch *before* git sees
> it, and the resolved commit must then be **verified** by reading its own committer date
> back and comparing it to the freeze time. Any check of the form "every row resolved to a
> commit" is unfalsifiable and will pass while the pin is degrading — one was written, and
> it did pass, and it was wrong. Measured on the real corpus: `frozen-ts` 59,
> `state-base` 1 (row 007 carries an **empty** `branch_tip_ts`), `branch-head` 0.

A line hint is a hint. `blame -L` clamps a range whose *end* is past EOF but is **fatal**
when the *start* is, which is the ordinary case for a stale hint against a file that has
shrunk — fall back to the headless anchor and **null the hint**, so `line_hint` and
`content_key` never disagree about what was hashed. Normalise the digits where they are
extracted: `$(( 08 > 3 ))` is a shell octal error, and it aborts the anchor before any
fallback can run.


```
1. candidates ← paths from the source
      deferred[].location            structured, preferred
      history[].files[]              structured, preferred
      regex over note text           fallback
2. for each candidate:
      n ← count of tracked files matching the basename
      n == 0                → confidence: none        (refuse; count as anchor-gone)
      n == 1 and path exact → confidence: exact
      n == 1 basename only  → confidence: basename
      n  > 1                → confidence: basename, record ALL candidates
3. content_key ← sha256 of the normalised anchored lines, located via
      git blame of the PARENT commit of origin.run_tip
   normalise: strip leading/trailing whitespace, collapse internal runs, drop blank lines
4. no line_hint → anchor the smallest enclosing declaration; if none, confidence: module
```

Reuse `bin/priest-rework`'s blame mechanism rather than writing a second one.

**Re-confirmation**, on every later health run: recompute the anchor.

```
content_key still found      → status live,        last_confirmed ← now
found at a different path    → status moved,       path ← new, last_confirmed ← now
not found, file exists       → status invalidated, retired_reason ← anchor-gone
file gone                    → status invalidated, retired_reason ← anchor-gone
```

Never delete. An invalidated row keeps its history so "what was this run told" stays
answerable — the audit trail every measurement in §6 rests on.

### 4.3 Serving

**Precondition — `files[]` must be supplied; priest cannot derive it.**

The blast-radius file list lives in **`PLAN.md`**, as prose ("Diff the remaining list
against PLAN.md's Blast Radius file list", `priest-crusher/SKILL.md:553`). It is **not** in
`STATE.json`: across all 60 frozen runs the only arrays present are `followups`,
`history`, `checks`, `requirements`, `assumptions` and `human_choices` — there is no
pre-work file list field at all.

So priest has no structured source for it, and parsing `PLAN.md` is ruled out twice over:
the invariant is *structured state in, never transcript prose*, and `PLAN.md` is rewritten
mid-run by the run itself.

The consequence is a hard one and it is worth stating plainly: **serving can only happen
where the file list is already in hand.**

| caller | has `files[]`? | how |
|---|---|---|
| plugin Phase 1 (Route A) | yes | it just computed the blast radius |
| a human (Route B) | yes | they know what they are about to touch |
| priest, unprompted | **no** | and it must not guess |

R45 already permitted only Routes A and B, for independence reasons. This is a second,
unrelated constraint arriving at the same answer — which is reassuring, but it also means
priest can never decide *on its own* that a serving is due. It is always handed the scope.

```
INPUT: repo_key, files[] (the blast radius — SUPPLIED, never derived), phase, cap (default 3)

1. candidates ← entries where
     repo_key matches                             (scope repo)
     OR scope ∈ {tool, process} and glob matches  (cross-repo tiers)
2. filter: status == live OR moved
3. filter: phase ∈ tags.consume_at
4. filter: anchor.path ∈ files[]  OR  anchor.glob matches any of files[]
5. filter: NOT suppressed
6. filter: retired_reason == null                (ANY retirement withholds, not
                                                   only resolved-upstream — a
                                                   delete path that served
                                                   `not-useful` rows again is an
                                                   add path wearing one's clothes)
7. rank:  match quality of THIS query: whole path > basename only
          then confidence exact > basename > module
          then last_confirmed descending          (fresher first)
          then acted_count descending             (has helped before)
   NEVER rank by a model confidence score.
8. take cap; count the remainder by reason (over-cap / invalidated / suppressed)
9. render each with: confidence, kind, phase-of-origin, age, claim, raw_ref, entry id
   render ambiguous entries WITH their full candidate list, never one picked
10. print the withheld counts and the health readings
```

Rank order is deliberate: how this query matched is observed, anchor confidence is
an observed property, freshness is observed, and prior usefulness is observed. None
of the four is a self-report. **Match quality leads confidence** because an `exact`
anchor that matched this query only by basename is a different file with the same
name — the plausibly-related-wrong hit, and ranking it first put the least
trustworthy result under the most trustworthy label.

### 4.4 Backfill (Step 2, runs once)

```
for each of the 60 frozen STATE.json:
  for each element of followups[], gates.code_review.deferred[],
      and history[] where result ∈ {fail, drift, reopened}:
    skip if the element is RESOLVED BY VALUE             → count as already-resolved
      resolved == true, or a non-empty string. NOT mere presence of the key:
      `resolved: false` is explicitly not resolved, and `resolved: ""` is not a
      resolution. This matters because jq's truth table is not the expected one —
      only `false` and `null` are falsy there, so a bare `if .resolved` treats
      `""` and `0` as resolved. `resolved_at` is not read at all; it never
      appears without `resolved` in the corpus.
    write raw.jsonl record
    distil                                              → may refuse (unclaimable)
    anchor                                              → may refuse (anchor-gone)
    derive scope, look up consume_at
    append entries.jsonl
publish the funnel:
  in / no-text / unclaimable / anchor-gone / already-resolved / stored / duplicate
  plus disclosures: unreadable_state_files, unreadable_source_arrays,
                    entry_write_errors, raw_already_present, raw_written
  plus pins: frozen-ts / state-base / branch-head
  TWO invariants, both printed:
    no-text + unclaimable + anchor-gone + already-resolved + stored + duplicate == in
    raw_written + raw_already_present == in
```

Handle all six input shapes from the corpus, including the 4 bare-string followups (no
`at`, no `source` → `phase: other`, `at` from `run_tip_epoch`).

**Never carry a flag in a field that also carries user text.** The resolved flag
was smuggled through the same variable as the reviewer's free-text `location` (and
`history[].files`) as the literal string `__RESOLVED__`, so a note whose location
happened to be that text had a live finding silently reclassified as resolved and
dropped — while both published invariants still reported closing. Six code-review
rounds missed it because every one of them attacked the SHAPE of the input and
none attacked its CONTENT; a sentinel sharing a field with prose is
indistinguishable from that prose by construction. Carry flags out of band.

**Type-check every array before iterating.** `gates.code_review.rounds` is an array in 36
runs, `null` in 23, and **a bare number in 1**. A reader that assumes array iterates a
number and dies — which is exactly how this was found. The same caution applies to
`followups[]`, whose elements are objects 403 times and bare strings 4 times.

**A `jq` type error mid-array does not die — it TRUNCATES.** `jq` streams, so on a type
error it emits the records it already produced and then aborts. Behind process
substitution the exit status is never seen, so every later finding in that file vanishes
**and the funnel still closes**. Totalise every concatenation and join with `tostring`,
materialise each pass to a file and **check its status**, and count the failure. Note that
`join` is not the hazard people expect: it stringifies numbers happily
(`["a.ts",7]|join(" ")` → `"a.ts 7"`) and errors only on an object or array element.

**Every refusal is counted, and a shrinking denominator is the failure mode to design
against.** Two real examples from Step 2, both of which printed a cleanly-closing funnel
while wrong: BSD `tr` does not understand `\x1f` (it maps tab to the letter `x`), which
skipped all 492 findings and reported a closed funnel of **zero**; and an empty-text guard
placed outside the counter dropped six real findings, closing at 486 of 492.

---

## 5. Commands

All read-only except `priest-harvest` and `priest-ledger --feedback`. **No hooks, no cron,
no shell-profile edits** — enforced by `tests/no-silent-invocation.test.sh`.

### `priest-freeze` — specified, unbuilt
```
priest-freeze [--dest <dir>]
```
Would copy run state out of the worktrees; write `state/NNN.STATE.json` and a
`meta/index-<stamp>.tsv`; verify every copy by sha256; exit 0 always.

**No such command exists, and none ever has** — `git log --all -- bin/priest-freeze`
is empty, and neither `install.sh` nor `tests/run-all.sh` names it. It carried the
annotation "built" for as long as this section has existed, which made it the one
entry in §5 a reader had no reason to check. The corpus it would write is the one
`priest-harvest --from-corpus` reads, so today that corpus is assembled by hand.

### `priest-harvest`
```
priest-harvest --from-corpus                   [--dry-run] [--json]
priest-harvest --from-findings [--repo <path>] [--dry-run] [--json]   # continuous — built
priest-harvest --from-runs     [--repo <path>] [--dry-run] [--json]   # live run state — built
```
Appends to `entries.jsonl` and `raw.jsonl`. `--dry-run` prints the funnel and writes
nothing. Idempotent: re-running produces no duplicate `id`.

The sources are **refused together**, any two of them: one funnel over two populations
with different refusal semantics is the unstated-population defect the funnel exists to
prevent. The check counts the sources rather than enumerating the pairs, because a
pairwise list is what silently admits the third combination when a fourth source lands.

`--from-runs` is the source that reaches a **live run**, which neither of the others can:
the frozen corpus does not grow, and the findings log is gated on an opt-in. It walks the
clone's run state across the current, legacy and archived layouts, harvests only runs at
`phase: "done"` — an unfinished run can still reword or drop a note, and the ledger has no
update path — and reports the count it skipped rather than narrowing the denominator
silently. It carries two funnel readings of its own: `stored_under_drifted_path`, for a
finding already present under a different resolved path (the two sources pin a run to
different commits, so a file renamed between those pins legitimately carries two anchors —
the row is stored and the ambiguity published, because no key can decide it without either
double-counting or deleting evidence), and `runs_skipped_unfinished`.
`--from-findings` reads the log the plugin's `Stop` hook appends to, resolved **clone-wide**
(the main working tree, never the linked worktree the command happens to run in) at the path
the adapter declares. An absent log is the opt-in gate, not an error: it reports
`opted_in: false` and exits 0.

Two funnel classes exist only on the **`--from-findings`** path, and both sit **outside**
the funnel's closure — they are rows refused before a finding was ever counted `in`, the
same class as an unreadable state file. (The qualifier is load-bearing now that a second
source also reads live state: `--from-runs` has its own disjoint pair, named above, and
this table does not cover them.)

| class | what it is |
|---|---|
| `unreadable_rows` | a torn or malformed log line. **Normal on the LAST line** of a log a `Stop` hook is still writing, and therefore not corruption |
| `stale_base` | the run recorded a commit this clone can no longer resolve (history rewritten, objects gone). Counted, never replaced with `HEAD` |

### `priest-prior-art` — exists, to be repointed
```
priest-prior-art --repo <dir> --files <p>[,<p>…] [--phase <phase>] [--cap N] [--all] [--json]
```
Currently reads live state; Step 4 repoints it at the ledger. `--phase` defaults to `plan`.
Exit 0 always — a report, not a gate.

### `priest-ledger`
```
priest-ledger --health [--json]
priest-ledger --feedback <entry_id> --outcome acted|not-useful|already-fixed
              --phase <phase> [--note <text>]
priest-ledger --rebuild            # UNBUILT — re-derive entries from raw + corpus; never touches feedback
```

### Output conventions

Match the existing commands: readings carry their `n`, absent measurements print
`n/a — <why>` and never `0`, and every count that was excluded is named with its reason.

---

## 6. Measurement

### 6.1 The primary metric

```
not_useful_rate(cell) = not-useful / (acted + not-useful)
```

`already-fixed` is excluded from both — it is not a precision failure.

Cells are `(kind, phase)`. Thresholds, adopted from Tricorder and **calibrated on
Google's volume, not ours**: ≥10% ⇒ probation, ≥25% ⇒ retire that cell. Report no rate
below n=5 in a cell, consistent with R8.

### 6.2 Store health

| Reading | Formula | Baseline (backfill) |
|---|---|---|
| anchor resolution | `live+moved / total` | record at Step 3 |
| exact-anchor share | `confidence==exact / total` | record at Step 3 |
| duplicate rate | rows sharing `(repo_key, content_key, kind)` / total | target 0 |
| drifting anchors | rows whose `anchor.blame_pin` is `branch-head` / total | target 0 — any is a store that will re-key itself (§4.2) |
| age distribution | percentiles of `now − first_seen` | against the 90–180 day decay curve |
| `other`-phase rate | `phase=="other" / total` | the normaliser's honesty check |
| unclaimable rate | refused at distillation / offered | the distiller's honesty check |

### 6.3 Not measured, and why

- **Whether a served finding improved an outcome.** Decision-level attribution is unsolved;
  do not report a causal claim.
- **Self-reported usefulness.** Perception has been measured with the wrong sign.
- **Any recurrence *rate*** below roughly n=100. Report counts against the frozen taxonomy.
- **Volume ratios as quality.** Carried undirected if carried at all, per R10.

---

## 7. Privacy and safety

### 7.1 Identified data

Rows contain repo paths, branch names, task titles and human free text. Therefore:

- Store `repo_key` (a hash), not the path, in `entries.jsonl`. Keep the path→key mapping in
  `state.json`, which is local and never shipped.
- Local-first. No default endpoint, no bundled token, nothing transmitted without an
  explicit act.
- Gitignore the ledger. Never commit another project's identity — the same rule that keeps
  `decisions.jsonl` and `snapshots/` out of git.
- If sharing is ever added: redact before transmission, not after.

### 7.2 Injection

The store ingests text written while a run read repository content, so a repo carrying
crafted text can shape what a later run is told. Mitigations, all already in the design:

- `raw_ref` mandatory — every claim traces to a source.
- Never re-extract from served content — breaks amplification.
- Cap the serving — bounds blast radius.
- Invalidate, never delete — a poisoned entry's history survives its retirement.
- `distil_hops == 1` enforced at write, not assumed.

### 7.3 Consent

Opt-in by file existence, matching `record-outcome.sh`: the ledger is a no-op unless it
already exists. Creating it opts in; deleting it opts out. The default is off — the default
is what gets punished.

---

## 8. Failure policy

**Fail open, always.** Every command exits 0. A missing `jq`, an unreadable state file, a
write error: skip and report, never break a session. `set -e` is deliberately omitted in
the plugin's own hooks for this reason.

Specific refusals, each counted rather than silent:

| Condition | Action |
|---|---|
| `distil_hops != 1` | reject the row, count `malformed` |
| `raw_ref` missing | reject, count `no-evidence` |
| anchor `confidence: none` | do not store, count `anchor-gone` |
| source carries `resolved` / `resolved_at` | do not store, count `already-resolved` |
| note text matches `RESOLVED IN THIS RUN` / `fixed in the Phase-N` / `already fixed` | do not store, count `already-resolved` |
| unknown `schema` on read | skip, count `unknown-schema` |
| unknown `kind` on read | skip, count `unknown-kind` — never coerce to the nearest |

A silently shrinking denominator is indistinguishable from a clean repo. Every refusal
appears in the funnel.

---

## 9. Tests

Mirroring `tests/classify.test.sh`'s discipline — **both directions, and the near-miss is
the test that matters.**

Required before Step 2 ships:

- One fixture per `kind` that matches, and one near-miss per `kind` that must not.
- A fixture per input shape from the corpus — all six, including bare-string followups and
  the already-resolved deferred entry.
- Anchor tests: exact hit, basename collision (a repo with 3 same-named files), file
  deleted, file renamed (must resolve to `moved`, not `invalidated`).
- `distil_hops: 2` is rejected.
- An entry with no `raw_ref` is rejected.
- Serving respects the cap, and the withheld count equals what was withheld.
- A `repo`-scoped entry does not serve against a different `repo_key`.
- Changing `table_version` re-derives `consume_at` on every row.
- `--rebuild` does not modify `feedback.jsonl`.
- `tests/no-silent-invocation.test.sh` still passes — no new trigger of any kind.

Mutation check, per the process rule: break the thing each assertion guards and confirm the
test goes red. A test a mutation does not fail is not a test.

---

## 10. The continuous write side (Step 5) — **built, fork-local**

**This section was written as a proposal to a sibling repo, and that framing is now
wrong.** The plugin is no longer a fork of anything: its upstream was deprecated, its
sibling checkout renamed away, and it now ships as part of priest with no separate
version or ancestry record. So there is no third party whose merits had to be argued
to and no acceptance to schedule. The design below is
unchanged and is what was built; only the venue moved. The original framing is kept
visible rather than edited away, because "argued on the plugin's own merits, priest
unmentioned" is still the right discipline for the *content* of a plugin-side change —
owning both halves is exactly when that discipline stops being enforced by anyone else.

> **Before writing the reader, read `docs/LEDGER-PLAN.md` §"What Step 5 inherits from Step
> 2".** Step 2 read a frozen corpus; Step 5 reads live state, so three defects Step 2 was
> able to park become reachable. In particular `.note // .finding` is parked in
> `bin/priest-harvest` **only** because the corpus is frozen and verified to hold 0 elements
> carrying both keys — in jq an empty string is truthy, so `//` does not fall through, and the
> text is lost from `raw.jsonl` as well as from the entry. Test length explicitly.

**Claim:** `outcomes.jsonl` records `"followups": 6` — how many findings a run parked — and
discards which. `priest-crusher-stats` can report a count it cannot explain.

**Change surface** (as built):

- `hooks/record-outcome.sh` — one additional append, to `findings.jsonl`, resolved through
  the existing `hooks/lib/clone-scope.sh` (`cs_findings_path`).
- Same `Stop` event, same fail-open policy, same write-once sentinel, no network.
- Row shape: the finding's text, its `kind` if the run knows it, the file and commit — all
  of which the run has at `Stop` and none of which needs a new field in `STATE.json`.

**Its own opt-in gate, NOT the outcome ledger's.** `outcomes.jsonl` holds tallies; this
holds reviewer prose about someone's code, which is categorically more identified. Each
file's existence gates only itself. Sharing one gate — or worse, carrying the text as an
array inside `outcomes.jsonl` — opts every existing outcomes user in retroactively without
anyone choosing it. The first implementation shared the gate by accident, since the outcome
ledger's gate returns above the point findings are written, and the feature was silently
dead on every clone without `outcomes.jsonl`.

**Ordering, and why a duplicate is the acceptable failure.** The findings append runs
*before* the outcome append, and the one write-once sentinel is stamped only after the
outcome row lands — so a failure there replays the findings block and can append a finding
twice. That is the correct trade in this direction only: the consumer is content-addressed
and reports a `duplicate` count, so a repeat collapses and is counted, whereas a withheld
finding is unrecoverable.

**What this buys the plugin**, independent of priest: exact anchors at zero cost (the run
knows its own diff), real timestamps, one shape instead of six, and upstream resolution
recorded by the run that resolved it.

**Adoption reality:** 8 outcome rows exist, in 1 of 13 repos. The opt-in gate that makes
this privacy-respecting is the same gate that makes it empty, so the first honest reading of
any new ledger is its opt-in rate.

---

## 11. Delivery point 3 — rejected

Claude Code loads a subdirectory `CLAUDE.md` **lazily**, only when a file in that directory
is read. Proximity in the tree is the glob: no hook, no plugin change, and it fires at
exactly the moment the code is touched. It is the most elegant delivery mechanism available
and it should not be used.

**The decisive objection is that it is unmeasurable by construction.** There is no way to
know a nested `CLAUDE.md` was read, which entry was read, or whether anyone acted on it. E9
makes the per-item not-useful rate the primary metric and requires it from the first served
item; E11 requires the store to be measurable independently of outcomes. Anything delivered
this way is invisible to both. A channel that cannot report its own precision is
indistinguishable from a noisy one — and the whole point of the ledger is not to become the
423 again in a new location.

Three further objections, none of them individually fatal:

- **It cannot be capped.** A file on disk loads whole. The cap of 3 is a serving-time
  decision and there is no serving time.
- **It writes generated content into the working tree.** Not a run's source file, so not a
  literal I4 breach, but it permanently changes what every future session in that repo reads
  without anyone opting in per entry.
- **Gitignore is a trap either way.** Committed, it pollutes the repo for everyone;
  gitignored, it is invisible to teammates and gone on a fresh clone.

Delivery is therefore points 1 and 2 only: the plugin's Phase 1 at plan time, and
`UserPromptSubmit` injection for later phases — both of which pass through code that can
count what it served.

---

## 12. Questions settled by investigation

Recorded so they are not re-opened without new evidence.

| Question | Answer | How it was settled |
|---|---|---|
| Who assigns `kind`? | **priest, on harvest** | The plugin has severity (`required`/`follow-up`/`blocker`), not type. Asking it for a kind vocabulary is a Rule 0 smell. §4.1 |
| Are the 5 kinds right? | **No — 7, and `convention` dropped** | `perf` 23 and `doc-drift` 33 had nowhere to go; `convention` had zero population. §3.1 |
| How do `tool`/`process` scopes enter? | **They do not** — they stay in `PITFALLS.md` / `PROCESS-RULES.md` | ~15 of 407 are tool-shaped, 0 process-shaped. The cross-repo serving path is not built. §3.3 |
| How is `repo_key` derived? | **The hash half of the plugin's `project_key()`** | It hashes the common-dir parent, so every worktree of one clone shares it. Drop the basename — it is an identity. §7.1 |
| Can priest derive the blast radius? | **No** | It lives in `PLAN.md` as prose; no such array exists in any of 60 runs. The caller always supplies it. §4.3 |
| Nested `CLAUDE.md` for delivery? | **Rejected** | Unmeasurable by construction; defeats E9 and E11. §11 |
| Where does the live findings log live? | **The adapter declares it** | Plugin-specific knowledge, so `lib/findings-log.json`, never `bin/` or `lib/`. The writer's copy is `CS_FINDINGS_BASENAME`; a test binds the two, because a rename on either side harvests nothing and reports a clean `opted_in: false` |
| Is there a third requirement? | **No** | Confirmed. |

### Still genuinely open

- **The routing table's *phases*.** The kinds are now evidence-backed; which phase each is
  best served at is not. Only the per-cell not-useful rate can settle it — Step 7.
- ~~**Whether the plugin accepts the write side.** Not ours to schedule.~~ **Settled by
  circumstance, not by agreement**: the plugin is a fork with a deprecated upstream, so
  there is nobody to accept it and it was built locally. §10.
- **Two ratified thresholds worth revisiting**: Tricorder's 10%/25% are calibrated on
  Google's volume, and the one-hop distillation rule rests substantially on a single ablation.
