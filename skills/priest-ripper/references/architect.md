# The architect half — does the *shape* of this split contradict the design?

Read this when you are filling in `design` on a decomposition. `SKILL.md` states
the two constraints and the verdict vocabulary; this file is the procedure and the
reasoning, kept out of the always-loaded body because it is needed once per run.

**What this catches that nothing else does.** The plan gate asks the same question
of a *plan*, and keeps asking it — V6 was a move, and the plan-gate half stays,
because deleting it would remove the only place a plan is checked against written
design. What runs *here* is earlier and cheaper, and it catches a different defect:
an architecture violated by **where the boundaries were drawn** rather than by a
step of a plan. A split that puts two halves of one invariant in two tasks, that
makes a child write a file the design says one owner writes, or that orders work in
a way the architecture forbids, is wrong in a way no individual task's plan is.

Nothing upstream asks it either. The workflow's own critique pass has four
dimensions — `[AC]`, `[Blast]`, `[Edge]`, `[Rollback]` — and none is *does this fit
the architecture*.

## 1. Locate the invariants deterministically — never improvise them

Tracked files only, read-only, from the repo the split is for:

```bash
git -C <repo> ls-files -z \
  'CLAUDE.md' '*/CLAUDE.md' 'AGENTS.md' '*/AGENTS.md' \
  'ARCHITECTURE.md' '*/ARCHITECTURE.md' \
  'docs/INVARIANTS.md' 'docs/CONVENTIONS.md' 'docs/DESIGN.md' 'docs/RULES.md'
```

**`*` crosses `/` in a git pathspec, so the starred entries reach nested files at
any depth.** That is load-bearing rather than incidental, and the plan-gate half
learned it the expensive way: its first locator was rooted at `docs/` and returned
**nothing** for the `priest-crusher` plugin, whose architecture lives at
`skills/priest-crusher/ARCHITECTURE.md` — 37KB of stated design, scored
`not-assessable`. **R26** would have reported that honestly and the check would
still have been useless on the repo it matters most for. An honest verdict over the
wrong file set is not a working check.

Record every path the locator returned in `design.invariant_files`, repo-relative.
That list is what the verdict is *about*, and a reader at the gate cannot judge the
verdict without it.

## 2. Pass what it returns whole

**Never summarise an invariant file.** Same reasoning as **R14**: a summary
launders the design through the thing being judged. You are deciding whether a
split contradicts a document; a paraphrase you wrote is not that document.

If the set is genuinely too large to pass whole, pass the root `CLAUDE.md` and
`AGENTS.md` whole and **name every file you left out** in `design.omitted_files`.
Silent truncation reads as coverage.

Measured, so nobody invents a threshold for "too large" (**R7**/**R8**): across
four clones — this repo, the plugin, and two application repos — the locator
returns **4KB–37KB over 1–3 files**. The truncation branch is a safety valve, not
a routine path. A non-empty `omitted_files` on a repo of that size is worth
remarking on, and `priest-decompose` says so when it sees one.

## 3. Return one of three verdicts

| `design.verdict` | Meaning | `invariant_files` | `findings[]` |
|---|---|---|---|
| `conforms` | read the located invariants, found no contradiction | non-empty | empty |
| `contradicts` | quotes the invariant, names its file, says what in the split violates it | non-empty | non-empty |
| `not-assessable` | the locator returned nothing: this repo states no invariants | **empty** | empty |

The file-list column is not bookkeeping. `not-assessable` is licensed by **R26** to
change no routing *because* it means nothing was written down. A reader who looked
at three files and declined to reach a verdict has made a different claim and must
not borrow that licence — so a `not-assessable` naming files is refused as
malformed, and so is a `conforms` over an empty list, which is a claim about
nothing. `priest-decompose` enforces both directions.

## 4. Quote the invariant, or do not raise the finding (R25)

Every entry in `findings[]` carries three things, and each is refused if blank:

- **`file`** — where the invariant is written.
- **`quote`** — the invariant's own words, copied. Not a paraphrase.
- **`violated_by`** — what in the *split* violates it: a boundary in the wrong
  place, two tasks that must share a file, an ordering the design forbids. Add
  `task_ids` where the contradiction is local to particular tasks rather than to
  the shape as a whole.

**An objection that cannot cite a line someone wrote down is architectural taste**,
and taste is exactly the miscalibrated signal `DESIGN.md` §3 refuses to route on.
Same shape as **R20**. R25 applies **per finding**, not to the list: one quoted
finding does not license three unquoted ones travelling beside it.

## 5. Report it. Never route on it.

`priest-ripper` has **`n=0`** labelled decompositions. It has earned no deciding power,
and this reading gets none:

- A `contradicts` **does not refuse the decomposition** and does not change an exit
  code. It goes in front of the human at the gate, which is already unconditional —
  there is nothing for it to tighten. `priest-decompose` prints it as a `note`,
  deliberately, and prints the quote verbatim.
- A `not-assessable` **changes no routing** and is still reported every time. A
  clean gate on a repo with nothing written down must never read as "the design was
  checked" (**R3**).
- A `conforms` is your reading, not a measurement. Say so; the split is still the
  human's call.

The asymmetry with the plan gate is deliberate and worth understanding rather than
copying. There, a `contradicts` **escalates** — a one-way downgrade that is safe
under miscalibration because it only ever tightens. Here there is no gate to
tighten and no measured agreement to justify loosening one, so the verdict is
payload for a human and nothing else.

## Why `design` is required rather than optional

An **absent** `design` node and a `not-assessable` one must not be the same
artifact. That is **R3** at the point it bites: without a recorded verdict, a
decomposition produced by a run that never looked is indistinguishable from one
produced by a run that looked and found nothing written down.

Decompositions written before V6 therefore stop validating. That is the intended
break, and the same one `merged_max_dr` made: the affected artifacts are the
gitignored run artifacts under `.priest/dispatch/`, which are re-derivable rather
than data.
