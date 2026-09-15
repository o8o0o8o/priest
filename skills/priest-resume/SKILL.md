---
name: priest-resume
description: Pick up work that stopped — a dispatched run part-way through priest's pipeline, or a crusher run in some other git worktree. Shows where each one stopped, lets you choose, and re-enters at the right point. Use when asked to "resume", "continue where I left off", "what's in flight", "which runs are open", "pick up that run", or when `claude --resume` landed you back in a conversation rather than a run. Also the phrasings its users already type: "resume priest-crusher", "priest-crusher resume", "which priest-crusher runs are open".
---

# priest-resume

Work stops in two different places, and they need different answers.

A **dispatch** stops somewhere in priest's own pipeline — gathering context, splitting
the task, waiting at the split gate, part-way through one child, or short of the final
report. A **crusher run** stops inside a single worktree, and the problem is finding it:
`claude --resume` resumes a *conversation*, not a run, and a bare `/priest-crusher` only
sees the branch you happen to be on.

This skill handles both, as two branches. **Which branch you are in is decided by the
data, never by asking the user to classify their own problem** — they know work stopped;
they should not have to know which of priest's two records holds it.

**Both branches read a command's output and neither re-derives it.** That is the rule
this skill exists to keep: `priest-attach` and `priest-run-list` already compute where
something should be picked up, and a second computation here would be a second answer
nobody reconciles.

---

## Which branch

**When a caller named the branch, that answer decides what goes on the list — not whether
to ask.** `/priest-crusher` with no arguments computes `priest-run-list --resume-mode` and
invokes this skill only on the **`picker`** verdict, meaning it has already established that
the current worktree holds no resumable run of its own while other worktrees do. So on that
route the list is built from the **run reading alone**: the caller asked for runs, and
offering it a dispatch would answer a question it did not ask.

**Then it joins the same path as everything else — one list, one question.** The verdict
narrows the input; it never skips *Then ask*. That distinction is the whole of this
paragraph, and getting it wrong is how the selection step went missing on exactly the route
`/priest-crusher` uses: the caller's own contract says this skill *"lists every run, **lets
the user choose**, positions the session into the chosen worktree, and hands back"*, and the
skill this one replaces kept its question inside the picker for the same reason.

That is not a courtesy to the caller. The workflow's hand-off only terminates because the
picker **positions the session into the chosen worktree** and hands back, where
`--resume-mode` then answers `direct`; Branch A enters no worktree, so a resume that
silently took it would return the caller to the same `picker` verdict it started from.
And it is the AP3 path — a human typing `/priest-crusher` with no dispatcher anywhere in
the loop — which is exactly the case where being handed priest's dispatch reading instead
of a run picker is least expected and least useful.

**When nobody named a branch** — a bare `/priest-resume`, or `/priest` reaching its resume
step — the list is built from **both** readings instead of one:

```bash
priest-attach --repo <clone> --json
```

**Take both readings. Always.** Not one or the other:

```bash
priest-run-list --json       # the machine view of every run on the clone
```

**They are also scoped differently, and the join is only valid where the scopes agree.**
`priest-attach` takes `--repo`; `priest-run-list` does not — it always enumerates the
clone it is invoked in. So run both **from the clone you mean**, and where that is not
possible, say the two readings could not be joined rather than joining them anyway: a
`covers` reduction computed across two different repos covers nothing, and every recorded
child comes back as a bare worktree row.

**The two shapes differ, and every field path below is relative to a row rather than to
the document.** `priest-attach --json` prints an object — `{store, dispatches: [...]}` —
so a dispatch row is `.dispatches[]` and `.next` means `.dispatches[N].next`.
`priest-run-list --json` prints a bare array, so a run row is `.[]`.

They answer different questions, and a rule that picks between them gets the second one
wrong. `priest-attach` reports **dispatches**; `priest-run-list` reports **runs**. A run
with no dispatch record is exactly what the picker exists for, and it is invisible to the
first reading — so choosing the dispatch reading *because a dispatch exists* hides every
orphan behind any one open dispatch. This clone is the demonstration: four resumable
dispatches, and a resumable run no record knows about.

**What goes on the list:**

- **Any dispatch with `resumable: true`** — rendered as *Branch A* below.
- **A dispatch that is `resumable: false` but whose `.next` still names gleaner** — also
  Branch A. This one is easy to miss and it is why the rule is not simply `resumable`: a
  finished run owes no phase, so `priest-attach` reports it unresumable — and it can still
  owe its issue report. A nine-way split whose children all finished and whose gleaner
  never ran reads exactly that way.
- **Any run `priest-run-list` offers that no dispatch on the list already covers** —
  rendered as *Branch B* below. A run is **covered** when its `branch` equals a dispatch
  row's `.run`, or any `.children[].run`. Offering a covered run as a bare worktree would
  hand the user a piece of something priest is already tracking as a whole, so it is
  dropped rather than listed twice.

  **`children[]` is not the same set as `.order`, and the gap is the dangerous one.** A
  child only enters `children[]` when someone recorded it (`priest-dispatch --record <id>
  --child <t> --run <branch>`). A child that was *started* without that record is an id in
  `.order` with no entry — so its run is **not covered**, gets its own row, and the sibling
  dispatch row will be saying `hand over child <t> — its Phase 1`. Two rows, one piece of
  work, and one of them re-plans a run that is half done. When a run's branch looks like a
  child of a dispatch on the list, **prefer the run row and say the record is stale**; the
  fix is to record the child, not to re-plan it.

  **One more reading is on the list that `resumable` alone would hide**: a split whose
  children are recorded with **no order** reads `resumable: false` with `.next` =
  *"recover the order: priest-decompose --order <decomposition>"*. That is actionable, so
  it is a row. Without it the dispatch is invisible while its children's runs surface as
  bare worktrees with nothing explaining them.

  **And `.next` names only the FIRST paused child.** A second paused child is on no row
  until the first is dealt with — that defers rather than strands, and it is worth saying
  out loud rather than leaving a reader to wonder where the other one went.
- **A record that is present but unreadable** is **reported, never offered.** It carries
  `readable: false`, `next: null` and no `.task` — there is nothing to re-enter, so it
  cannot be a row on a list of things to resume, and putting it there would make it
  selectable and then dead-end. Name it beside the list, from `.id` and `.reason`, because
  it is not the same fact as no record: a user told *nothing to attach to* will not go
  looking for the file that would not parse.

### Then ask — one list, one question

**The human picks. This skill never picks for them, and there is no exception for a list
of one.** An `AskUserQuestion` (header chip: `Resume`) with one option per row — dispatches
first, because a dispatched run is the larger unit. Then act on the chosen row and only
that row.

**Each row kind is labelled from its own fields, because the two shapes share none.** The
label and the where-it-stopped line come from the row, never from a field invented to make
them uniform:

| Row kind | Label | Where it stopped |
|---|---|---|
| a dispatch (`.dispatches[]`) | `.task` | `.next` — **verbatim** |
| a run (`priest-run-list`) | `.title` | `.phase`, with `· orphan` when `worktree_present` is false |

**Cap at about four**, most-recent activity first — `.updated_at` for a dispatch,
`.last_activity_ts` for a run. Beyond four, add a *Show all / pick by number* option,
reprint the whole list as a numbered table, and take a typed number. This is Branch B's own
rule and it applies here now: the unified list is by construction longer than either branch
alone, so the question that replaced them needs the overflow path more than they did.
Silently truncating drops rows the human never sees, which is the same failure as not
asking.

The confirmation is not a courtesy. Every row re-enters real work: a dispatch row's `.next`
may read *"hand over child t5 — its Phase 1"*, which starts a child. Picking that for
someone because it sorted first is the failure this whole skill exists to avoid — priest
puts the choice in front of the human, which is what `skills/priest/SKILL.md` promises on
priest's own bare branch and what this skill's description promises its users.

**Nothing on the list** → say so plainly, name any `done` or current run for context, and
suggest starting something new with `/priest <task>` or `/priest-crusher <description>`.
Stop.

---

## Branch A — a dispatch

**This is how a dispatch row is rendered and re-entered, for the row the human chose
above.** It is not a route: the choosing happened on the one list, and what follows acts
on a single dispatch.

### What to show

One block per dispatch on the list, and **every field comes from the JSON**:

| What the user sees | Where it comes from |
|---|---|
| the task, in their own words | `.task` |
| where it stopped | `.next` — **verbatim**, not re-worded |
| why it stopped there | `.reason` |
| how far it got | `.phase`, and `.children` when it is a split |
| the order its children run in | `.order` |
| what is already done | `.stages` |

**`.next` is printed as it arrives.** It is the one sentence that says where to pick up,
and `bin/priest-attach` computes it over the whole pipeline — a lurker or ripper stage
recorded but broken, a decomposition waiting at its split gate, a recorded order with no
child started, a child paused mid-run, a finished run that never wrote its report.
Re-phrasing it here would put a second reading of the same record in front of the user,
and the two would drift.

### The order is READ, never recomputed

`.order` is what a human chose at the split gate. The dependency graph offers a default;
the human may pick any order the graph allows, and the record holds their answer.

**So a resume re-reads `.order` and acts on it.** Re-deriving the order here would replace
the user's choice with the default they chose instead of — silently, and only visible to
someone who remembered what they picked. This is the same rule `priest-dispatch --order`
enforces when it refuses a permutation that violates `depends_on`: the graph is a floor,
the recorded order is the answer.

### Then re-enter

Act on the chosen row's `.next` — the one the human picked, never a row you ranked first.
It names a position, and each position has one re-entry:

- **a stage that has not run, or ran and failed** — `lurker` or `ripper`, and `.next` names
  which — → run that stage, writing to the path
  `bin/priest-dispatch --path <id> --repo <clone> --artifact <name>` gives.
- **the split gate** → put the decomposition in front of the user. That gate has no
  exception rule and no timeout path; it is theirs to answer.
- **an unstarted child** → its own Phase 1, carrying the `acceptance[]` the split gate
  approved, **verbatim**. Not a paraphrase and not a starting point the run refines.
- **a paused child, or a paused single run** → **Phase 2**, at the surface it is actually
  paused at. `priest-sustain <run>` locates it. Re-opening Phase 1 here would re-plan work
  that is half done, which is why priest's own Phase 0a forbids it in the same words.
- **a split whose children are recorded with no order** → `.next` names the command:
  `priest-decompose --order <decomposition>`. The order is the human's answer at the split
  gate, so recovering it is a question for them, never a default re-derived here.
- **a dispatch that never reached handover** — `.next` reads *"re-enter Phase 0c/1 with the
  task verbatim"*, or names the steps still owed and ends *"— then Phase 1 handover"* → do
  exactly that. This is the shape every freshly opened dispatch has, and `.next` is written
  to be acted on as it stands. **Where it names more than one step, all of them are owed
  and none is ranked** — `priest-attach` reports every unresolved position deliberately, so
  do not pick one and call the rest done.
- **gleaner** → the report over the finished run. Reached through a dispatch the reading
  calls **unresumable**, per the entry rule above — the run is over and the report is what
  is left. `priest-progress` is what the reading names for confirming it really finished.

**A paused child and an unstarted one are different positions, and `.next` already tells
them apart.** It was one bullet here for a round, which made this list a second reading of
the record rather than a rendering of it — and the reading it collapsed to was the wrong
one for the commoner case, since a nine-way split spends most of its life with a child
paused mid-run.

**This skill does not re-implement any of them.** It discovers the position and hands
over; the phases live where they live.

### When the worktree is gone

A dispatch record outlives the worktree its run lived in, and `priest-attach` reports it
missing rather than pretending. **It reports it two different ways, and only one of them
arrives here.**

- **A whole dispatch whose worktree is gone** reads `resumable: false` with
  `.next` — *"the run cannot be read; nothing to resume through this record"*. By the
  entry rule that is not a Branch A record at all: it routes to **Branch B**, which is
  where the recovery lives, and the `.next` is accurate — there is nothing to re-enter
  *through the record*. Recovering the run is still possible; re-entering this dispatch
  is not.
- **One child of a live split** stays in Branch A, because the other children are still
  resumable. Here `.worktree` is the **dispatch's**, which is `null` for a split — the
  lost path is `.children.<id>.state.worktree`, and `.unreadable_children` is the list
  naming which. Report the child by name; the split is not blocked by it.

**Recovery is the picker branch's** either way, and it is not copied here: same problem,
same steps, and two copies would drift. Follow *Recovering an orphan* below. For a child,
come back and re-enter at `.next`; for a whole dispatch there is no coming back, and the
recovered run is picked up as a run.

---

## Branch B — the picker

For crusher runs no dispatch record knows about: started by hand, or dispatched by a
session whose record is gone.

### What it shows

One row per run, from `priest-run-list` — which finds them by scanning every
`git worktree list` path plus the main tree for a `STATE.json`. **A worktree with no
state file is never a run.** Each row shows the state (`●` resumable, `○` done, `⚠`
unparseable), the title, the effort tier, a relative age, and markers for `· current` and
`· orphan`.

```bash
priest-run-list              # the table, already formatted — present it verbatim
priest-run-list --json       # the machine view
```

If `priest-run-list` is not on `PATH`, say the enumerator could not be located — priest
may not be fully installed — and stop.

### Which runs reach the list

```bash
priest-run-list --json | jq -c '[.[] | select(.resumable == true and (.is_current | not))]'
```

**Exactly that set, and it is taken from the JSON rather than judged here.** A `done` run
and the run you are already in both stay in the table for context and are **never**
offered as a resume target — the first has nothing to resume, and the second is where you
already are. What survives this filter then has the **covers** reduction applied and joins
the one list above — and on the `picker` route, where the list is runs only, that reduction
has nothing to reduce and is simply a no-op.

**The asking already happened.** Like Branch A, this is a rendering and not a route: the
choice was made on the one list under *Then ask*, so do **not** ask a second question here
and do **not** re-derive the offerable set from this filter alone — that would put back the
covered rows the one list deliberately removed. A run row's description says where it
stopped in ordinary words — "stopped waiting for your approval", "stopped part-way through
the code review" — then the branch, how long ago it moved, and any orphan note.

**Nothing on the list at all** is handled once, under *Then ask*. It is not repeated here,
because two terminations drift.

### Positioning, then handing off

From the chosen run read `branch`, `worktree`, `worktree_present` and `state_path`:

- **`worktree_present: true`** → enter it with `EnterWorktree`, passing `path: "<worktree>"`.
  If that tool is unavailable, tell the user to `cd "<worktree>"` themselves and carry on.
- **`worktree_present: false`** → *Recovering an orphan*, below.

Then hand off: invoke the `priest-crusher` skill **with no arguments**. It reads the state
for the now-current branch and continues from its recorded phase.

**This skill does not resume the run itself.** It discovers and positions. The phase
machine belongs to the workflow, and a second copy here would be a second answer to
"what happens next".

### Recovering an orphan

The state survived — in the main tree, or wherever the run last wrote — and the worktree
was pruned. This is the one place this skill can change anything on disk, so **ask
first**, then:

1. Recreate the worktree from the surviving branch:
   `git worktree add ".claude/worktrees/<type>-<slug>" "<branch>"`, deriving the directory
   from the branch with `/` replaced by `-`. **If the branch ref is gone too, the run
   cannot be recovered** — say so and stop.
2. **Relocate the run's state into it. This step is not optional, and step 1 must have
   succeeded first.** That ordering is the only thing keeping `<branch>` inside the run
   root: it goes into `mkdir -p` and `cp -R` below with its slashes intact, and what makes
   that safe is that `git worktree add` already refused anything `git check-ref-format`
   rejects — no `..`, no component starting with `.`. Run step 2 against a branch step 1
   did not accept and the write lands outside the tree. `priest_dispatch_dir` states the
   same rule for a dispatch id one directory over; here it is an ordering rather than a
   check, so it is written down rather than left to be inferred.

   `.priest/priest-crusher/` is gitignored and per-worktree, so the new worktree comes up
   with an *empty* one while the orphan's `STATE.json` still sits at the `state_path` the
   enumerator reported:

   ```bash
   mkdir -p "<newwt>/.priest/priest-crusher/$(dirname "<branch>")"
   cp -R "<dirname of state_path>" "<newwt>/.priest/priest-crusher/<branch>"
   ```

   A bare branch with no slash makes that `dirname` a harmless `.`. Then **check
   `<newwt>/.priest/priest-crusher/<branch>/STATE.json` exists.** Skip this and the resume
   finds nothing and reports a clean empty result — indistinguishable from a run that never
   existed.
3. `EnterWorktree` into it, then hand off as above.

---

## Rules

- **Read, do not re-derive.** Every position, order and verdict comes from
  `priest-attach --json` or `priest-run-list --json`, and none of them is recomputed here.
  **What this skill does assemble is the one list**: the union of the two readings, the
  `covers` reduction, and the ranking. That is a derivation, it is the only one, and it is
  held by prose rather than by a command — which is a real weakness, recorded as a
  follow-up rather than hidden: a grep can check that a sentence is present and cannot
  execute it.
- **Never offer a done or current run.** The offerable set is
  `resumable && !is_current` from the JSON, minus the runs a dispatch on the list already
  covers.
- **Confirm before entering, always** — including when there is one candidate.
- **Delegate, do not duplicate.** Re-entering means positioning and invoking; the stages
  and the phase machine stay where they are.
- **Read-only except for one confirmed act.** Nothing here writes a run's state, commits,
  or removes a worktree. The single exception is the orphan recovery above, and only after
  the user agrees.
- No `--force`, no `--no-verify`, no settings changes.
