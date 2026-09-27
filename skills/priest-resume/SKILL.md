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
  work, and one of them re-plans a run that is half done.

  **A run linked to a listed split by name is folded under it instead** — the second
  way a run is covered, and the human's answer to how an unrecorded child is shown. Only
  a split folds: a dispatch with no `child_status` has no children to fold, and hiding a
  run under a leaf would send the human to a `.next` that restarts the task. A leaf
  still takes part in the title match below — when it wins, the run keeps its own row
  rather than folding under the shorter-titled split that lost. The
  link is the dispatch's `.title` carried in the run's own name, which is how a child
  handed over as `<parent title> · <child title>` is named: the run's `.title` contains
  `<parent title> · `, or its branch slug (after `<type>/`, lower-cased, every run of
  non-alphanumerics as `-`) starts with the parent title normalised the same way and at
  least 12 characters long — shorter titles are too generic to fold on. A recorded link
  wins over a name link, **whichever dispatch holds it**: a run recorded under a dispatch
  that is not on the list keeps its own row rather than being folded under another one by
  name. A run name-linked to two listed dispatches folds under the longer title, and on a
  tie is not folded at all. A folded run is not its own row: it
  appears in the parent row's `folded[]` with a warning, because the record still does not
  know it, and when it looks like the very child `.next` would hand over, acting on
  `.next` would re-plan it — the warning names the `priest-dispatch --record … --child …
  --run …` that fixes the record first. Which child it looks like is read from the part of
  the run's title after `<parent title> · `: the child whose title that remainder *is*,
  or failing that the longest child title of at least 12 characters it contains — never
  the first title that happens to be a substring, which is how `auth` would claim a run
  named for `auth tests`. Two equally long candidates name no child at all, and the
  warning then asks for the child id rather than guessing one.

  **With neither link, the run keeps its own row.** When a run's branch looks like a
  child of a dispatch on the list — its title is, or contains, one of that dispatch's
  child titles by the same rule, that child is still unrecorded, the run is not
  recorded under some other dispatch, and no other dispatch won its title match —
  **prefer the run row and say the record is stale**; the fix is to record the
  child, not to re-plan it. The program below flags exactly that case as
  `stale_record: true`.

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
| a dispatch (`.dispatches[]`) | `.title` — its one-line name, never `.task` | `.next` — **verbatim**, then `.child_status` as one word per child, then each `folded[]` warning |
| a run (`priest-run-list`) | `.title` | `.phase`, with `· orphan` when `worktree_present` is false |
| a prod rung (`priest-pending --prod-json`) | `.branch` | `merged, prod not verified` — then `.run_id` and the first twelve characters of `.commit` |

**Prod rungs join the list only when nobody named a branch.** On the `picker` route the
caller asked for runs, so none are added there. Otherwise read them alongside the two
readings above and append them after the run rows — they are not computed by the program
below and it does not see them:

```bash
priest-pending --repo <clone> --prod-json
```

A failing call, or an empty array, adds no rows and is not an error: the notice is a
convenience, and the list of runs does not depend on it. Choosing a prod row is
*Branch C*, below.

### The one list, as a program

The union, the `covers` reduction and the name-link fold are one jq program, so the
list a human is shown is computed rather than assembled by reading this page. Run it
from the clone you mean, with both readings — on the `picker` route pass
`{"dispatches": []}` as `$attach`, since that route lists runs only:

```bash
jq -n --argjson attach "$(priest-attach --repo <clone> --json)" \
      --argjson runs "$(priest-run-list --json)" -f <this block, saved>
```

```jq picker
def norm: ascii_downcase | gsub("[^a-z0-9]+"; "-") | sub("^-+"; "") | sub("-+$"; "");
def recorded_in($d; $r):
  $d.run == $r.branch or ([(($d.children // {})[]) | .run] | index($r.branch) != null);
def link_len($d; $r):
  ($d.title // "") as $t
  | if ($t | length) == 0 then 0
    elif (($r.title // "") | contains($t + " · ")) then ($t | length)
    elif ($t | norm | length) >= 12
         and (($r.branch // "") | sub("^[^/]*/"; "") | norm | startswith($t | norm))
      then ($t | length)
    else 0 end;
def child_of($d; $r):
  (($r.title // "") | if contains(($d.title // "") + " · ") and (($d.title // "") | length) > 0
                        then split(($d.title) + " · ")[1:] | join(($d.title) + " · ")
                      else . end) as $rest
  | [($d.child_status // [])[] | .title as $ct
     | select($ct != null and ($rest == $ct or (($ct | length) >= 12 and ($rest | contains($ct)))))]
  | sort_by(.title | length)
  | if length > 1 and (.[-1].title | length) == (.[-2].title | length) then null else last end;
[$attach.dispatches[]? | select(.readable)] as $readable
| [$readable[] | select(.resumable
                        or ((.next // "") | test("gleaner"))
                        or ((.next // "") | startswith("recover the order")))] as $listed
| [$runs[] | select(.resumable == true and (.is_current | not))] as $offerable
| [$offerable[] | . as $r
   | select([$listed[] | select(recorded_in(.; $r))] | length == 0)
   | ([$readable[] | select(recorded_in(.; $r))] | length > 0) as $recorded_elsewhere
   | ([$listed[] | {id, split: (.child_status != null), len: link_len(.; $r)}
       | select(.len > 0)]) as $m
   | ([$m[].len] | max) as $top
   | ([$m[] | select(.len == $top)]) as $won
   | (if ($won | length) == 1 then $won[0].id else null end) as $winner
   | if $winner != null and ($recorded_elsewhere | not) and $won[0].split
       then {fold: $winner, run: $r, recorded: false, winner: $winner}
     else {fold: null, run: $r, recorded: $recorded_elsewhere, winner: $winner} end
  ] as $placed
| [ $listed[] | . as $d
    | [$placed[] | select(.fold == $d.id) | .run] as $mine
    | {kind: "dispatch", id: $d.id, label: $d.title, next: $d.next, reason: $d.reason,
       updated_at: $d.updated_at, child_status: $d.child_status,
       folded: [$mine[] | . as $r | child_of($d; $r) as $c
                | {branch: $r.branch, title: $r.title, child: ($c.id // null),
                   warning: ("run \($r.branch) is linked to this dispatch by name only"
                     + (if $c != null and $c.state == "unstarted"
                          then ", and looks like child \($c.id), which the record calls unstarted: record it first with `priest-dispatch --repo \($d.repo // "<clone>") --record \($d.id) --child \($c.id) --run \($r.branch)`, or `.next` re-plans work that is half done"
                        else "; record it with `priest-dispatch --repo \($d.repo // "<clone>") --record \($d.id) --child <id> --run \($r.branch)`" end))}]} ]
  + [ $placed[] | select(.fold == null) | .recorded as $recorded | .winner as $winner | .run as $r
      | (if $recorded then null
         else [$listed[] | select($winner == null or .id == $winner)
               | . as $d | child_of($d; $r) | select(. != null and .state == "unstarted")
               | {dispatch: $d.id, child: .id}][0] // null end) as $s
      | {kind: "run", branch: $r.branch, label: $r.title, phase: $r.phase,
         worktree_present: $r.worktree_present, last_activity_ts: $r.last_activity_ts,
         stale_record: ($s != null),
         warning: (if $s != null
                     then "looks like child \($s.child) of \($s.dispatch), but the dispatch record does not link it — the record is stale; record it rather than re-plan it"
                   else null end)} ]
```

It emits dispatch rows first, then run rows, each with `kind`, `label` and the field its
row kind is described by below. It **ranks and caps nothing** — that is the next
paragraph's — and it **does not rewrite `.next`**: a dispatch row's `next` is the
string `priest-attach` computed, byte for byte.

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
| what the dispatch is, in one line | `.title` |
| the task, in their own words, when they ask for it | `.task` |
| where each child stands | `.child_status` — one of `unstarted`, `running`, `paused`, `done`, or `unknown` when its state could not be read; `running` means started, not paused and not written done, which a crashed run also reads as |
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

1. **Check the branch name before you use it anywhere.** It is the orphan's own
   `.branch` string and nothing has validated it; reject anything that is not
   `^[A-Za-z0-9._/-]+$` and stop, saying why. This comes first because **step 1 already
   interpolates it** — a name that is both a valid ref and a command substitution runs
   there, not only at step 2 — and because a value pasted into a script cannot be checked
   by that same script.

   Recreate the worktree from the surviving branch:
   `git worktree add ".claude/worktrees/<type>-<slug>" "<branch>"`, deriving the directory
   from the branch with `/` replaced by `-`. **If the branch ref is gone too, the run
   cannot be recovered** — say so and stop.
2. **Relocate the run's state into it. This step is not optional, and step 1 must have
   succeeded first.** That ordering is the only thing keeping `<branch>` inside the run
   root: it goes into `mkdir -p` and `mv` below with its slashes intact, and what makes
   that safe is that `git worktree add` already refused anything `git check-ref-format`
   rejects — no `..`, no component starting with `.`. Run step 2 against a branch step 1
   did not accept and the write lands outside the tree. `priest_dispatch_dir` states the
   same rule for a dispatch id one directory over. **And the ordering is now a check**: the
   block refuses unless `<newwt>` is checked out on `$br`, because `git worktree add`
   failing — a gone ref, a locked one, a path already taken — used to leave the rest of the
   block running happily, and `mkdir -p` would materialise the destination as a plain
   untracked directory that nothing enumerates or prunes. **Asking whether a `.git` is
   there is not the same question** and was the first version of this line: the directory
   name is the branch with `/` replaced by `-`, which is lossy — `fix/lost` and `fix-lost`
   derive the same slug — so an occupied path fails step 1 while the occupant's `.git`
   passes the check, and the run lands inside a worktree on somebody else's branch. The
   positive question answers all three cases at once, because a gone ref creates nothing
   and an occupied path is normally on a different branch. Where it is not — a real worktree
   already at the slug and already on `$br` — both guards pass and the relocation proceeds
   into a worktree that genuinely holds this run's branch, which is the right place for it;
   the destination refusal below is what stops that case clobbering anything.

   **And it is asked of the path, not of whatever encloses it.** `git -C <dir>` walks up:
   run against a plain leftover directory at the slug — the worktree's directory surviving
   while its `.git` is lost, which is one of the ordinary ways a run becomes an orphan — it
   answers for the main checkout, and if `$br` happens to be checked out there while this
   skill is waiting for its "ask first", the branch matches and step 1's failure goes
   unnoticed. So the first line requires that `<newwt>` have a `.git` of its own — a plain
   directory has none, and asking `git` about the path instead would have answered for the
   checkout above it. (`rev-parse --show-toplevel` was tried here and is wrong twice over:
   it resolves symlinks, so a correct worktree under a `/var` path is refused, and it
   reports the enclosing root rather than the path asked about.) The `case` rejects an
   empty branch for the same reason: `bin/priest-run-list`
   emits `""` verbatim when a state file carries one, and with `$br` empty the pattern
   matched nothing and an absent `git` made both sides of the comparison equal. When the step below was a `cp -R` that was merely
   untidy; as a `mv` it is the run's only state, gone.

   **And the ordering bounds the path, not the parse.** `git check-ref-format` rejects
   every traversal form (`..`, a leading `.`, a `.lock` suffix, control characters), which
   is what keeps the write inside the run root. It *accepts* `$`, `(`, `)`, `;`, `&`, `|`
   and `'`. `<branch>` does not come from git here: it is the `.branch` string out of the
   orphan's own `STATE.json`, unvalidated, pasted into a line a shell then evaluates — so a
   name that is both a valid ref and a command substitution satisfies step 1 and runs.

   **That is what step 1's check is for, and it is why the `case` below is not enough on
   its own.** The first version of this put the `case` in the block and nothing else, and the driven test
   showed the payload firing anyway — `case "fix/$(…)" in` expands the substitution to
   build the word it is about to match. A value pasted into a script cannot be validated by
   that same script. The `br='…'` binding is what makes the `case` reach it at all: single
   quotes expand nothing, so the check runs before the characters mean anything. The one
   character that binding cannot survive is `'` itself, and that is the pre-check's to
   catch — which is why the pre-check is the control and the block is the backstop.

   The run store is gitignored and per-worktree, so the new worktree comes up with an
   *empty* one while the orphan's `STATE.json` still sits at the `state_path` the
   enumerator reported:

   ```bash
   br='<branch>'
   case "$br" in ""|*[!A-Za-z0-9._/-]*) echo "unsafe branch name; stopping" >&2; exit 1;; esac
   [ -e "<newwt>/.git" ] || { echo "<newwt> is not a worktree; stopping" >&2; exit 1; }
   [ "$(git -C "<newwt>" rev-parse --abbrev-ref HEAD 2>/dev/null)" = "$br" ] || { echo "step 1 did not put <newwt> on $br; stopping" >&2; exit 1; }
   dest="<newwt>/.priest/priest-crusher/$br"
   [ -e "$dest" ] && { echo "a run already sits at the destination; stopping" >&2; exit 1; }
   mkdir -p "$(dirname "$dest")"
   mv "<dirname of state_path>" "$dest"
   ```

   **`mv`, not `cp -R` — the original must not survive.** A copy leaves the orphan's
   directory where it was, and the recovery has just recreated the worktree above it: the
   leftover's `worktree_present` flips to `true`, so the enumerator stops calling it an
   orphan and starts offering it as a second resumable row, which resumes the run in the
   checkout it was rescued from. The two then diverge at the next state write. It is also
   what makes the paragraph below true rather than aspirational — the act is told apart
   from the one the invariant forbids by whether the original is still there, and after a
   copy it is. Keeping a backup is the tempting alternative and it is the failure: an
   orphan that is still findable is an orphan that will be found.

   **The literal, not `priest_run_root` — because a skill cannot call it.** The resolver is
   a shell function in `lib/priest-lib.sh`; every `bin/` command that uses it sources that
   file first, and a skill has no sourcing step and is symlinked out of the repo, so the
   library is not even at a knowable relative path. Written as `$(priest_run_root …)` this
   block expands to nothing, `dest` becomes `/<branch>`, and the `mv` below aims at the
   filesystem root. A skill calls `bin/priest-*` executables or spells the path; it does not
   reach into `lib/`.

   **And on this path the literal is what the resolver would have returned anyway.** Step 1
   recreates the worktree *empty* and the store is gitignored, so no older layout can be
   present and `priest_run_root` would fall through to the head of its list — which is this
   literal. Nothing is lost by spelling it; a legacy layout is a property of the *orphan's*
   old location, which is the source side, and that path comes from the enumerator.

   `dirname "$dest"` is the run root when `<branch>` is bare and the root plus one directory
   when it has a slash — either way it is the parent that must exist before the move, which
   is the whole reason it is computed rather than written out. Then **check
   `$dest/STATE.json` exists**: skip it and the resume finds nothing and reports a clean
   empty result, indistinguishable from a run that never existed.

   **This relocation and the invariant.** `CLAUDE.md` says a run's state is never written
   from outside the run, and this moves a run's whole directory — so it is worth being
   exact about why that is not a breach and what does hold it.

   *`lib/priest-lib.sh` says nothing migrates a run, and that is not in tension with this.*
   Its subject is stated in its own first clause — **a run in flight finishes where it
   started**. That premise is exactly what an orphan lacks: where it started no longer
   exists, which is what makes it an orphan. Moving a live run's directory out from under
   it is the write L3 forbids; giving a run back the worktree it lost is not the same act,
   and the two are told apart by whether the original is still there. Neither sentence
   needs weakening for both to hold.

   *It is a relocation, not an edit.* The invariant's subject is **writing** state: the
   mechanism it protects is that a change to a run is made by resuming the run with a
   directive, so that `gates.code_review.reviewed_diff_sha`, the single-commit rule and
   Gate B's diff boundary all keep meaning. Moving a directory changes no byte of any of
   them. The run that re-enters reads exactly what it wrote.

   *The run cannot do it itself, and that is a fact rather than a preference.* The workflow
   reads its `STATE.json` from the worktree it is standing in. An orphan's worktree is
   gone; step 1 recreates it empty. So the workflow would have to run in order to relocate
   the state it needs in order to run.

   *What holds it is a static sweep, and only in part.*
   `tests/lifecycle-skills.test.sh` sees a `cp`/`mv` of a run directory now, not only a
   write whose target is a `STATE.json` — **including the spelling used above**, where the
   destination is computed one line earlier: its extraction collects the variables assigned
   from a run path and follows them, because a guard a one-line hoist walks past guards
   nothing. So a **command** that did this is caught in the shapes that sweep knows — one
   level of hoist, one line, and the spellings its own alternation carries —
   the three run layouts, the two resolvers, the two constants that hold them, and
   `$run_dir`/`$RUN_DIR` — and the `cp` in that arm must be recursive, because a
   single-file copy out of a run is a read.
   That sweep reads `bin/` and
   `lib/`. **It does not read this file.** What holds the block instead is
   `tests/resume.test.sh`, which lifts these eight lines out of this file, refuses to run
   them unless they are exactly this block in this order, and then runs them against four
   real fixtures — a recoverable orphan, a worktree never created, a slug collision and a
   plain directory — so the commands are held, and the *prose* around them is still held by
   review. Saying which is which is the point: a floor claimed to be a ceiling is worse
   than no floor.
3. `EnterWorktree` into it, then hand off as above.

---

## Branch C — a prod rung

A prowl that finished its local and preview rungs for a change that would land arms its
**prod** rung; once that commit is on the default branch, `priest-pending` reports it as
`merged, prod not verified` — at session start through the notice, and here as a row.
Nothing ran it, because nothing polls: this is where a human starts it.

From the chosen row read `run_id`, `commit`, `branch`, `prod_url` and `repo`. Then invoke
`priest-prowler` for the **prod** rung only, passing the prowl's `run_id`, the `commit`
as the change under test and `prod_url` as the target — asked for once when it is
`null`. The rung's contract is `skills/priest-prowler/references/prod.md`: read-only and
logged out unless the repo has a test account reference, the once-per-repo account
question, and the record the stage rewrites to `done` when it has run.

**This skill does not run the rung itself.** It picks, and hands the inputs over. The row's
fields came from a file on disk, so pass them as data — never splice one into a shell
command. `priest-pending` has already refused any record whose fields are not the shapes
it expects, and that refusal is the reason those fields can be trusted as values; it does
not make them safe as code.

---

## Rules

- **Read, do not re-derive.** Every position, order and verdict comes from
  `priest-attach --json` or `priest-run-list --json`, and none of them is recomputed here.
  **What this skill does assemble is the one list**: the union of the two readings, the
  `covers` reduction with its name-link fold, and the ranking. That is a derivation, it
  is the only one, and all of it but the ranking is the `jq picker` program above —
  which `tests/resume.test.sh` lifts out of this file and runs over real readings. The
  ranking and the cap are still held by prose.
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
