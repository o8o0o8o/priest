---
name: priest
description: Drive a plugin workflow end to end — invoke it, stand at its human gates and answer the ones policy allows, escalate the ones it must, then report an analysis. Use when the user types "/priest <task>" to start a new run, or a bare "/priest" with no task, when they want to pick up an earlier run rather than start one, or asks to run a task through priest-crusher with priest supervising, or to dispatch/supervise a workflow run.
---

# priest — drive a plugin workflow end to end

`/priest <task>` takes a task, hands it to a plugin's workflow, stands at every
point where that workflow would stop and wait for a person, decides the ones
policy permits, escalates the ones it must not decide, and reports an analysis
when the run is done.

You are the dispatcher. You are **not** re-implementing the workflow — you drive
it and answer for a human at its gates.

**This file is not the whole protocol.** The steps only some runs reach — each
stage, and judging a plan — live in [`references/`](references/), one file each.
Each is a **MANDATORY READ** at the step that needs it, and that step says so; do
not act on the step from its heading alone.

Behaviour is governed by [`docs/RULES.md`](../../docs/RULES.md) — R1–R28 and
R41+. Six matter most here: **R14** the reviewer gets the ask verbatim, **R15** it
never sees the conversation, **R7** report measurements not verdicts, **R24** never
weaken a finding because someone pushed back without new evidence, **R25** quote
the invariant or do not raise the design finding, **R26** a repo with no written
invariants is `not-assessable` and that changes no routing.

**Direction, and what it does not yet change.**
[`docs/VISION.md`](../../docs/VISION.md) states where `priest` is going: it **owns
the task** rather than only standing at gates (V1), it carries forward what earlier
runs recorded (V4), and it dispatches more than one scenario (V3) — all three
`decided, unbuilt`. `priest-ripper`'s architect role (V6) is now **`built`**, and it
changes nothing here: it reports on a decomposition and routes nothing, so no phase
below reads it.

**This protocol is what runs today, and none of them is in it.** That is
deliberate, not a lag: a protocol that described an unbuilt capability would have
you looking for a step that does not exist, and the first thing you would find is
that the wiring is missing — at which point the accurate parts of this document
stop being trusted too. Where a phase below is the place a vision item will land,
it says so and says what the item waits on. Nothing else changes.

The one thing to carry into every phase: **V1 does not license intervening in a
run.** `GOALS.md` L9 still holds in full, and the third mode has a price
(**R55**) nothing has paid yet.

## Non-negotiables

Break any of these and the run is invalid, no matter how well it went.

1. **Never ack a merge gate.** Irreversibility stays human. Not "unless it looks
   safe" — never.
2. **Never auto-answer a clarify Asked bucket or an unresolved INCONCLUSIVE AC.**
   These survive even the plugin's own autonomous mode. They are what makes
   optional plan-approval defensible; answering them removes the last thing
   holding the safety argument up.
3. **Never edit a run's source files or its state from outside the run.** It
   breaks the review-staleness hash, the single-commit rule, and the adversarial
   gate's diff boundary. Fixes are applied by **resuming the run with a
   directive** — that is the only mechanism.
4. **Never flip a workflow into its own autonomous mode** to dodge a gate you
   don't want to answer. Declining to answer is `park`.
5. **Never let a timeout stand for an approval.** Silence is not consent.
6. **Never disable or route around a plugin hook.** If a hook blocks you, the
   hook is right.
7. **Every decision you make in a human's place is recorded** where that human
   will see it — in the run's own decision ledger, written by the resumed run.
   Anything less means "unattended" quietly became "silently decided".

## The transcript contract — the main thread is for the human

Everything you write into the conversation is read by a person who is waiting to
be asked something. That is the entire audience. A dispatched run has two authors
writing into one transcript — you, and the workflow you are driving — and this
section governs **only your half**. The workflow's output is not yours to
suppress, and §2d already says why that is a property: the run's own gates and
clarifying questions must reach the person, so the part of the transcript that
carries them stays visible.

Governed by the `verbosity` setting — `quiet` (the default), `normal`, or
`verbose`. Phase 0's step returns it in its one line; read it once and carry it. At `verbose` this contract is
off and you narrate freely; that value exists for working *on* priest, not with
it. Everything below describes `quiet`, and `normal` differs only by summarising
each stage artifact inline instead of in one line.

**The vocabulary is closed.** At `quiet` you emit these events and nothing else:

| Event | When | What the line carries |
|---|---|---|
| `dispatch` | Phase 0a, once | the dispatch id, the task title **verbatim**, the clone, and which stages are on |
| `summoning <stage>` | before each stage runs | the stage name, what it was handed, and that **no further line will appear until the outcome** |
| `<stage> ok` / `<stage> invalid` / `<stage> failed` | after each stage | the outcome as the stage's step recorded it, and the artifact path |
| `handing over` | Phase 1, per child | which child of how many, and its title |
| the workflow rule | Phase 1, per child | one line marking where you stop writing and the workflow starts |
| `stopped at <surface>` | each yield point | the classifier's `surface`, and the route taken — `answer`, `escalate` or `park` |
| the progress row | when a run resumes after a long pass, or on request | whatever `priest-progress`'s line form printed, returned by a step |
| `note` | a command failed in a way the protocol says to carry on from | the command's own error output, forwarded verbatim — never summarised |

**`normal` is wired at each site; `verbose` is not, and deliberately.** Each
emission instruction below carries its own `At \`normal\`, …` clause, because what
one more level of detail *means* is different at every site — and twice it means
**nothing extra**, since the priest-ripper gate and the 2d payload already print what
expanding would have duplicated. A central table could not have said that.
`verbose` needs no per-site clause because it is the uniform case: the contract
is off and you narrate freely, everywhere, which is why it is the debugging value
rather than a third amount of detail.

**A stage's silence is expected, and `summoning` is what makes it so.** A stage
in a subagent emits nothing into this transcript — measured at **4m20s** for one
`priest-lurker` run — and the vocabulary deliberately has no heartbeat event for it. A
row per poll is the same defect the progress row is bounded away from: it scrolls
the gate off the screen. So the `summoning` line says outright that it is the
last line until the outcome, which converts unexplained silence into expected
silence at no cost in lines.

**Be honest about what that does not buy.** It does not let a reader tell a
working stage from a hung one, and neither can you: a subagent reports nothing
until it returns, and `priest-progress` cannot help because it reads *run* state
and no run exists until Phase 1. Promising a liveness signal priest cannot
observe would be worse than the silence. If a stage has plainly overrun, the
answer is the user asking and you saying you cannot tell — not an invented line.

**`note` is the event that keeps the list closed and honest.** The protocol has
instructions to surface a failure and continue — a failed debug write is the one
that says so outright, since a run that changed course because its *debugging*
broke would be a worse run to investigate than one with a gap in its store. A
vocabulary with no room for that would leave you two bad options: break the
contract, or swallow the error. Swallowing it is worse, so the event exists. It
is for a failure the protocol has already decided is non-fatal, and never a
substitute for an escalation.

**Most event lines are PRINTED BY A COMMAND, and those you must not retype.**
`priest-dispatch`'s stage-start form prints the `summoning` line and its
stage-done form prints the stage outcome. Both run inside the stage's subagent
step, which returns the printed line as its summary line; you emit that line
exactly as returned. Retyping it into a line of your own puts two copies of one
fact on the screen, and the copy is the one no command computed.

This is the "forward the command's bytes, never type a count" rule with the
forwarding step removed. That step was where a wrong count or a tidied task title
could enter — the only thing standing there was this paragraph, and a paragraph
is what has failed at this six times before. A count the command prints cannot
drift from the artifact it was read out of.

What you still write yourself: `dispatch`, `handing over`, the workflow rule,
`stopped at <surface>`, and `note`. Those carry no derived count — they carry an
id, a child number, a classifier verdict, or another command's error verbatim.

**Every event line is prefixed `priest ·`**, and nothing else you write is. The
prefix is not decoration: a dispatched transcript has two authors in it, and it
is what lets a reader tell a gate *you* are standing at from a question the run
is asking — which have different answers and different consequences for guessing
wrong. It is also what the workflow rule points at, since "everything until the
next `priest ·` line" is only a boundary if the marker is reliable. The floor
below is exempt: a prompt, a gate and an escalation are addressed to the person
directly and are not events about the run.

**And the prefix carries the speaking component's glyph, which ACCOMPANIES it and
never replaces it.** Four components, one glyph each, declared here and nowhere
else:

- `◇` **priest** — its own events: `◇ priest · dispatch during-run-…`
- `○` **priest-lurker** — `○ priest · summoning priest-lurker`
- `△` **priest-ripper** — `△ priest · ripper ok`
- `□` **priest-gleaner** — `□ priest · gleaner ok`
- `▶` **priest-crusher** — `▶ priest · handing over`

**The table that decides them is `priest_glyph` in `lib/priest-lib.sh`, and this
list is a reading of it.** It was five components and four glyphs until that
function existed: priest-gleaner had none, so its event line had no shape a
reader could find it by, and nothing noticed because the only place the set was
written down was the list you are reading.

**A list rather than a table, and the reason is mechanical.** `tests/transcript.test.sh`
counts every table row inside this section and holds the total against its own
declaration of the event vocabulary, so a four-row table here read as five more
events and took that check from 8 to 13. The check is right and the table was
wrong: this block declares *components*, not events, and it has no business
being counted among them.

The glyph says **which** of the four is being spoken about; the prefix says priest
wrote the line. A reader scanning a long transcript finds the stage they care
about by shape, which is what the prefix alone could not give them — it marks
authorship and says nothing about subject.

**Geometric, not emoji, and that is a compatibility choice rather than a taste
one.** All four are single-width single codepoints in Unicode's Geometric Shapes
block, so they render in any monospace font, need no variation selector, and
occupy one column — which matters because these lines are read beside a run's own
output. Emoji are double-width and terminal-dependent. The precedent is already
in this codebase: the workflow's own banner is `▶ priest-crusher:`, which is why priest-crusher
keeps `▶`.

**No emitted line may BEGIN with a glyph and lack the prefix.** That is the
invariant, and it is stated on the line's opening rather than on the whole line
for a reason worth recording: a glyph *mentioned* in prose — this section names
all four, and the pipeline diagram below carries `►`, which is a different
character — is not a line that was emitted. Two drafts of the guarding test got
this wrong in the same direction, first sweeping the whole Geometric Shapes block
and failing on that diagram, then sweeping whole lines and failing on the
sentence you are reading. An emitted event line starts with its glyph, so the
line's start is where the rule lives.

It is not a substitute marker: the prefix is what the workflow rule points at and
what a test can hold, and a glyph is decoration a font may fail to draw. A line
opening with a glyph and no `priest ·` would trade a checkable boundary for a
picture of one. `tests/icons.test.sh` asserts that negative rather than trusting
this paragraph.

And **the floor**, which no verbosity level may suppress: the Phase 0b one
prompt, the priest-ripper split gate, every escalation, every clarifying question the
workflow asks the user, and the Phase 3 report. A setting that could hide one of
those would not be a display preference, it would be a consent form for a
decision nobody saw — and two of them are the hard stops that survive even the
plugin's own autonomous mode (non-negotiable #2).

**Everything else is silent.** Do not narrate a classification you are about to
make, a receipt you just read, a jq result, a file you opened, a command you are
about to run, what you concluded from `STATE.json`, or what you plan to do next.
None of those is addressed to anyone. The tool calls remain visible in the
transcript as tool calls — that is the harness rendering them, not you — and a
prose restatement of a command's output is a second copy of it in the one place
nothing can check.

**Your own bookkeeping commands run in their quiet form, and that is part of this
contract rather than a tip.** The rule above — *never type a count, forward the
command's bytes* — means every event line costs a command, and a command whose
reading is forty lines has just put forty lines where the event wanted one. The
two halves only work together. So every `priest-*` command a subagent step runs
for priest's **own** bookkeeping is invoked in the form that prints **one line or
nothing** — the `--quiet` form of `priest-contract-drift`, `priest-route-sources`,
`priest-context`'s profile listing, and `priest-dispatch`'s open and record. The
step returns one summary line whatever it ran, and a quiet command is what keeps
that line a reading rather than a digest the step composed. Each step's region
names its flag;
`tests/quiet-commands.test.sh` binds the two together, in both directions, so a
site that drops its flag and a command that loses its quiet form both fail.

**`priest-pending` is not in this set, because it is no longer a call site.** It
used to be, exempted from the bound on the grounds that a run already blocked on
this user is floor content and a one-line cap would damage it. The exemption was
sound and the call site was not: **R66** dropped it, and a command priest does not
run needs no flag. It stays a command the *user* types, and the paragraph below is
what governs it now.

This is **not** a licence to suppress a command a human asked for. `--quiet` is
for the calls *you* make to keep your own records; a reading the user requested is
theirs and prints in full.

**The commands you run are a closed set too, and this is the rule the flags could
not carry.** Everything above governs the *named* call sites. It left the gap that
actually filled the screen: a command the protocol never mentions has no flag to
pass, so no amount of `--quiet` reaches it. During a dispatch the commands that
run are the ones **this file names**, each inside the subagent step whose region
names it, and nothing else — the main thread itself runs none (*Priest's own
plumbing runs in subagent steps*, below).

**In particular, never diagnose your own installation.** Not `ls` over the priest
install directory, not `sed`/`cat` over its `CHANGELOG.md`, not `grep` over this
skill's own source, not a directory listing of the plugin cache, not a second bare
invocation of a check the pre-flight already ran. Measured on one dispatch: ~170
lines before the first stage, and **~150 of them were priest looking up its own
version and rules**. None of it was addressed to anyone, and none of it changed
what the run did.

The question that motivates it — *am I current, is the contract in sync* — is
`priest-preflight`'s job, and it answers in one line. If the answer is genuinely
needed and pre-flight did not give it, the honest move is to say so in a `note`
and carry on, not to go reading your own files in front of the user.

**And nothing gets batched behind an `echo` separator.** One `bash` block running
three commands with `echo '--- routing'` between them is three readings on the
screen and a separator you typed to make them legible — which is the tell that
they should not all have been there. One command per question.

**Three things you do not write, called out because a run wrote all three.**
Measured on one dispatch: four compliant event lines, against sixteen command
blocks, three off-vocabulary prose lines and two self-inflicted error blocks.

- **No waiting line, and no waiting *command* either.** Not *"Waiting on
  priest-lurker."*, not *"Holding until priest-ripper returns."*, not *"I'll wait for the
  plumbing pass before writing anything."*, not a re-print of `summoning`. The
  `summoning` line already promised it was the last line until the outcome, so a
  waiting line breaks a promise made two lines earlier — and it is the heartbeat
  the vocabulary deliberately omits, arriving as prose instead of as an event.
  While a stage runs you write **nothing**.

  **The command form is the same defect and is easier to miss.** Running `true`,
  or `sleep`, or any command whose output you do not read, to mark time while a
  subagent works, puts a `bash` block on the screen that says *waiting* without
  using the word. One dispatch emitted three of them beside three waiting lines,
  which is six renderings of a fact the `summoning` line had already stated. There
  is nothing to run: a subagent step is the last tool call of its turn, and its
  notification is what resumes you.
- **No pre-flight conclusion.** Not *"Pre-flight is clean"*, not *"every Phase 0b
  row resolved from settings, so there is no prompt"*, not an account of what the
  checks meant. Their result reaches the human through the `dispatch` event
  and, at `normal`, through the readings printed with it. A prose summary of
  an exit code is a count you typed.
- **No exploratory re-reading of an artifact you have already validated.** One
  validation inside the stage's step — `priest-context`'s validate, or
  `priest-decompose`'s check, or the report schema — is the reading. Dumping the bundle's JSON, then its key names, then
  re-validating, is four command blocks reaching the same verdict the first one
  gave — and it is how a transcript came to show `BUNDLE REJECTED` a few lines
  above `ok bundle is valid`, which is worse than noise: the noisiest block in
  that run was also the misleading one. Validate once. If it fails, the outcome is
  `invalid` and the recorded event says so.

**And a `note` may not restate what the `summoning` line already said.** `note`
carries a command's own error bytes for a failure the protocol continues past —
which is a *new* fact. A dispatch spent one on `priest-route-sources: manifest not
found`, two lines under a `summoning priest-lurker` that had already said *no sources
manifest and no profiles configured*: the same fact, in the vocabulary's own
words, immediately after the line that stated it. If the `summoning` line named
the condition, the command confirming it is not news. Forward the bytes only where
they tell the reader something the transcript does not already carry.

**A line that carries a count or an outcome is printed by a command, never typed
by you.** §2i states the general form — *a count you narrate is a different
measurement from a count you read* — and the transcript is where the two are
easiest to confuse, because a narrated number looks exactly like a read one. So
the progress row is whatever `priest-progress`'s line form emitted, the stage
outcome is what `priest-dispatch`'s record recorded, and the size verdict is what
`priest-decompose`'s check printed — each returned by the step that ran it.
Forward those bytes. Do not recompute them
into a nicer sentence.

**This is §2d generalised from one moment to the whole run.** That section already
carries the strongest version of the rule — *the ask goes last, and nothing goes
after it* — for the two surfaces with the most context in front of them. The
argument there was mechanical rather than aesthetic, and it does not stop at the
gate: output that lands between the gates is output the human scrolls past on the
way to the one that matters. A quiet run is not a tidier run, it is a run whose
gates are findable.

## Priest's own plumbing runs in subagent steps

**The main thread's allowed actions are three: Agent calls, AskUserQuestion and
event lines.** Nothing else runs there — no `bash` block, no `priest-*` command, no
`jq`, no read of a file priest wrote. Every command this protocol runs lives inside
a **subagent step**, and the main thread only ever sees what that step returns.
The one hand-off that is none of the three is a bare `/priest` going to the
`priest-resume` skill (Phase 0a): that ends this protocol rather than acting
inside it.

### What a subagent step is

A subagent step is one region of this file, opened by a marker and closed by one:

```text
<!-- subagent-step:begin <name> returns=one-summary-line -->
  …what the step is handed, the commands it runs, and the line it returns…
<!-- subagent-step:end -->
```

Everything between the markers is the step's **prompt contract**, and it is
handed to a **general-purpose** subagent whole, with the inputs filled in:

- **Inputs** — the values the step needs, written into its prompt by you: the
  clone, the dispatch id, the child, the branch, and **any gate answer the human
  just gave**. A step is never told to recover an input from the conversation; it
  has none.
- **Commands** — exactly the commands the region names, each in the quiet form the
  region spells, each run bare so its exit status is the one the step branches on.
- **Return** — **one summary line**, and optionally, when its region names one, a
  **payload** after the line, between a `--- payload ---` and an
  `--- end payload ---` marker. A payload is never an event (save the progress
  row below) and never priest's own narration; it is one of two things, and the
  region says which:
  - a **floor payload** — the text a human gate or escalation must show at every
    verbosity (D1). You pass it verbatim into `AskUserQuestion` or into the
    escalation, and you never edit it;
  - a **hand-on payload** — a value the next spawn needs (a routed source list, a
    path, a reading for the `priest-resume` picker), or at `normal` the expanded
    stage outcome. You hand it on verbatim, or print it at `normal`, and never edit it.
    The one exception is the progress row `reread` returns (§2g): it is the one
    event a payload may carry, and you print it verbatim at every verbosity.

  A payload the region does not name, or a region's named payload missing, is the
  wrong shape.

Outside a region, a command is named **bare** — `priest-dispatch`, never with its
flags. A flagged spelling outside a region reads as an instruction to run it, and
the main thread runs nothing.

**A subagent step is the last tool call of its turn.** You spawn it and your turn
ends; its completion notification is what resumes you, and nothing else does. So
there is nothing to poll, no waiting line to write and no waiting command to run —
not `true`, not `sleep`, not an `until` loop. The protocol names no command to run
between a spawn and its notification, and that absence is the guarantee.

**At most one subagent step is outstanding at a time.** The next step is spawned
only after the previous step's notification has arrived. A gate answer is
therefore always handed to a step spawned after every earlier step has returned,
and notifications cannot arrive out of order. That holds for the workflow's own
boundary too: Phase 1 dispatches one boundary at a time.

**Gate answers are recorded by the next subagent step.** When a human answers the
one prompt, the split gate, the plan gate or an escalation, you write the answer
into the prompt of the step that comes next, and that step runs the recording
command — `priest-dispatch`'s record, the directive's debug write — **before** it
does its own work. There is no step whose only job is recording; the answer
travels with the work it unlocks.

**A step that fails is reported, never repaired from here.** A step that errors,
returns nothing, or returns a summary line or payload in the wrong shape is
reported as a `note` event carrying the step's own returned text verbatim. You
then do exactly what the protocol already says for that command failing: carry on
where it says carry on, or hand back per *When to stop and hand back*. You never
re-run the command yourself and never read its file to recover. **A malformed gate
payload means the gate is NOT asked** — the run hands back, because a gate whose
content did not survive is a gate nobody could answer. There is no timeout: silence
is not a result, and the notification is the only resume.

### Why the split, and why this is not the subagent that failed

**Phase 0 is one command and one line, and it still is — inside a step.** The
reading the phase resolves is `priest-preflight`'s single line; the step runs it
and returns that line; the main thread forwards it.

**An earlier version of this section argued the opposite, and it was right about
the failure and wrong about the cause.** The phase used to be eight command
blocks, and the first fix ran them behind a subagent writing a scratch file that
priest then read back. Runs bridged that turn boundary by hand — `until [ -f … ]`
in the background, a second poll grepping the file, waiting lines between them —
forbidden in five places by then. The conclusion drawn was *remove the boundary*,
and Phase 0 went back to one inline command.

**The cause was that priest expected to wait.** It had spawned something and then
had a *next command of its own* to run — read the file — so the turn boundary sat
between two things priest meant to do, and a run naturally tried to join them. In
this shape the step's result **is** its return: it writes no file for the main
thread to read, and the main thread's next action needs nothing but the returned
line. The spawn ends the turn, the notification resumes it, and there is no gap
between two of priest's own actions for a poll to fill. The boundary survives; the
thing that invited bridging it does not.

**What it buys is the transcript contract, applied without exceptions.** A tool
call renders as a block whatever it prints, so an inline command costs a block even
when its output is one line; eight quiet commands still filled a screen. Behind a
step, the human sees one collapsed spawn and one returned line. Phase 2's recording
commands used to stay inline on the argument that a decision record beside a gate
should not be hidden — that record now travels in the next step's prompt, and the
debug store keeps it verbatim when `debug` is on.

**What it costs, named rather than waived.** Every step is a spawn and a turn, and
a turn is slower than a command. The spawn and its notification are the minimum
the `Agent` tool allows, and a step that adds more than one returned line is the
defect this section exists to prevent.

**What you still never do is run a command this file does not name** — and inside
a step, the step runs only what its region names. That rule outlived every version
of this section and is the one that filled the screen: a command the protocol never
mentions has no flag to pass, so no amount of `--quiet` reaches it. In particular,
never diagnose your own installation — not `ls` over the install directory, not
`sed` over its `CHANGELOG.md`, not `grep` over this skill's own source, not a
second bare invocation of a check the pre-flight already ran. Measured on one
dispatch: ~170 lines before the first stage, ~150 of them priest looking up its own
version and rules. None of it was addressed to anyone.

The question that motivates it — *am I current, is the contract in sync* — is
`priest-preflight`'s, and it answers in one line. If the answer is genuinely
needed and the pre-flight did not give it, say so in a `note` and carry on
rather than going reading your own files in front of the user.

**And nothing gets batched behind an `echo` separator**, inside a step or out of
one. One `bash` block running three commands with `echo '--- routing'` between them
is three readings and a separator typed to make them legible — which is the tell
that they should not all have been there. One command per question.

## Phase 0 — Pre-flight checks

**One subagent step, before anything else, and it is the only one this phase
spawns.** It runs one command:

<!-- subagent-step:begin preflight returns=one-summary-line -->
*Subagent step `preflight`.* Handed: the clone, the plugin root Claude Code
loaded (`--loaded`, below), and a scratch file for `--verbatim`. It runs, bare,
and branches on `$?`:

```bash
priest-preflight --repo <clone> --loaded "<dir>" --verbatim <tmpfile> --resolve
```

Then, only when that line names a newer release, `priest-update --auto` — the
`auto_update` table below. It returns **one summary line**: the preflight line
verbatim, then ` · exit=<n>`, then — only if `priest-update --auto` printed one —
` · update: <its line>` and its exit. The `--verbatim` file stays where it is for
the debug store; the step never summarises it.
<!-- subagent-step:end -->

The command prints **one line**, and that line is the whole phase:

```
preflight: priest current · contract in sync · verbosity=quiet · stages=lurker:on,ripper:on,gleaner:on · stage_proposal=on · workflow=priest-crusher · profiles=0 · ask=none · root=/Users/you/.claude/priest/src
```

Read the clauses by **name**, never by position. Five of them are what you carry
for the rest of the run:

| Clause | What it settles |
|---|---|
| `verbosity=` | the contract every line you emit obeys — *The transcript contract* above. Read before anything you print, which is why it is in this line rather than a settings read of its own |
| `stages=` | which of `lurker`, `ripper`, `gleaner` are `on`, `off` or `ask` — Phase 0c's input |
| `stage_proposal=` | whether you may add the **R65** stage question from your own reading of the ask. Only the exact word `off` turns that off; any other value, including one outside `on`/`off`, leaves it on. It never closes a stage row that `ask=` opened |
| `workflow=` | the skill Phase 1 starts the run with. Invoke what this names, never a name you remember |
| `ask=` | which of Phase 0b's rows are still open, or `none`. **`none` means there is no prompt** |
| `profiles=` | how many `priest-lurker` source profiles exist — the input to Phase 0b's profile row |
| `root=` | the priest install root, which every relative path in this document is relative to |
| `unreadable=` | **present only when a read failed**, naming the keys. Not a prompt row — see below |

**`unreadable=<keys>` is an escalation, never a question.** It appears when a key
could not be read at all, which a hand-edited settings file produces: a policy key
resolving to a value outside its vocabulary makes its reader exit non-zero, and
`push=merge` is the one value non-negotiable #1 exists to make impossible. The
clause names those keys, `ask=` deliberately does **not** carry them, and the exit
is **1**. Escalate with the clause verbatim; do not fall back to asking the row,
because an unreadable answer is not an unasked question and the value in the file
is what the human needs to see. That is the same rule §2c applies to a `policy`
surface mid-run, arriving one phase earlier.

**`root=` is why this document's paths resolve, and why you no longer compute
it.** Every relative path here — `lib/`, `bin/`, `docs/` — is relative to the
install *root*, never to this skill's own directory: the skill directory holds
`SKILL.md` and nothing else and is a symlink into `<root>/skills/priest`, which
is why looking beside this file finds no `lib/` and no `bin/`. The command
resolves it from its own real path with every symlink followed. It used to be a
four-deep substitution over `command -v priest-shadow` that a run put on the
screen as its first block. If `priest-preflight` itself is not on `PATH`,
priest's commands are genuinely not installed — that, and only that, is an
install blocker, and it is the one condition that surfaces as a failure to run
this command at all rather than as a clause.

**There is no adapter to resolve, and there used to be a paragraph here explaining
why this phase did not resolve one.** The `adapters/<name>/` layer was collapsed
into `lib/`, so the plugin-shaped jq modules sit at a fixed path and
`priest_jq_module` resolves them with no setting and no lookup. The five things
`priest` needs from the workflow are `docs/CONTRACT.md` §6; reading them is not a
precondition for starting a run.

It also runs all three checks — is a newer priest release out, what the user
standing-answered about it, is the workflow's contract still accurate — whose
result is the first part of the same line:

```
preflight: priest current · contract in sync
```

Exit **0** means nothing here needs the human. Exit **3** means something does —
a drifted contract, and only that. Exit **1** means a check could not run, or a
`--resolve` clause came back `unreadable`, which is *not* the same as a check
that found nothing. **3 wins over 1** when both apply, so the code for "a human
is needed" is never shadowed by a bookkeeping read that failed.

**It used to run a fourth**, `priest-pending`, and **R66** dropped it — see *Blocked
runs are not this run's subject* below.

**One command rather than several, and the reason is measured rather than stylistic.**
The checks used to be listed as separate commands, each with its own `--quiet`
flag, and every flag was correct. It did not help: handed four commands, a run
composes them — one `bash` block with `echo '--- version'` separators, then a
fifth command of its own to work out what the four meant. On one dispatched run,
with every quiet flag in place and this file instructing them, roughly **170
lines** reached the main thread before the first stage: `ls` over the install
directory, `sed -n '1,60p' CHANGELOG.md`, `grep` over this skill's own source,
and a *second* bare `priest-contract-drift` invented beside the quiet one named
here. A flag governs a call site, and the call sites were fine. What was missing
was a call site for the **question**, so the only way to ask it was to build one.

**`--verbatim` keeps the full reading, it does not discard it.** Every check's
complete output and exit code go to that file, which is what the debug store
takes below. Nothing is hidden — it is written where an investigation looks
instead of scrolled past where a gate is.

**Never pipe it into `head`, `tail` or anything else.** A pipeline's exit status
is the *last* command's, so piping the pre-flight into `tail -5` reports `tail`'s
success and discards the one thing this step reads. That is not a hypothetical: a
run did exactly this to the old drift check, saw DRIFT lines scroll past an exit
it read as `0`, and reported *"pre-flight is clean"* into the transcript. Run it
bare and branch on `$?`.

*Debug store:* once the dispatch is open (Phase 0a), the `open` step files the
`--verbatim` file under the slug `preflight`. The reading was already captured —
this only files it.

**A pin-only drift is not a question for the user.** `exit 3` with every
field-level check reading `ok` means the plugin released and the pin has not
moved; it is not evidence that anything the classifier reads has changed. Report
it and carry on. Reserve the gate for the case that earns it: a field check that
actually drifted. Asking the user to adjudicate a stale version number every
release is how a real drift eventually gets waved through with the noise.

Updating the pin is an ordinary edit to `lib/priest-lib.sh` and
`docs/CONTRACT.md`, made deliberately and never folded into a release commit.

**The pre-flight gates on `exit 3` and on nothing else.** The checker already
encodes which findings can still bite: anything that can mislead a decision on a
run you are about to drive is `DRIFT` and exits 3; anything that cannot — a
malformed row in a run at `phase: "done"`, an unverifiable-but-unused field — is
`warn` and exits 0. **Do not re-adjudicate that split in prose.** A `warn` goes in
the Phase 3 report, not into a question. Three specific traps, each seen in a real
session:

- **Do not build a multi-option gate out of a finding that exits 0.** If you find
  yourself writing "the failure direction is fail-safe, my recommendation is
  proceed" — that reasoning belongs in the report; you have already concluded it
  cannot hurt this run, so there is nothing to ask.
- **Do not gate on another run's history.** A finished run's `STATE.json` sits in
  its worktree forever. Gating on it is a stop nobody can clear, because the fix
  would mean editing a run's state from outside the run — which the invariants
  forbid outright.
- **Silence from `priest-check-version` is not "up to date."** It prints only when
  certain, and answers from a ≤24h cache; report it as "no newer release reported",
  never as a verified-current claim.

The rule that covers all three: **gate only on what can change the outcome of the
run you are about to start.** Everything else is analysis, and analysis is what the
final report is for.

**Blocked runs are not this run's subject, and you say nothing about them.** Not a
report, not a line, not a count, not an aside. A dispatch opens with the `dispatch`
event and nothing in front of it.

**That is a retraction, and it went through the weaker position first.** The check
was once a *gate*, which was wrong for the reason three paragraphs above gives —
prior state cannot change the outcome of the run about to start, so gating on it is
the same defect as *do not gate on another run's history*. Demoting it to a report
fixed the question and kept the volume: `priest-pending` prints five lines per
blocked run plus a header, so two blocked runs put eleven lines about other runs in
front of the gates of this one. **A report nobody asked for and nobody can act on
here is the noise this contract exists to remove**, and it does not stop being that
because it is short of a question. **R66** is the drop.

**What it cost, and what has since paid part of it back.** The old paragraph
carried a real argument: an escalation raised after the user walked away reached
nobody until they next engaged, and a dispatch was that moment. R66 gave that up.
It is now **partly replaced**: `hooks/priest-notify.sh` runs `priest-pending`'s
quiet form at session start, so a blocked run surfaces at the next session as well
as when typed by hand. That is a better door than none and still not a pager —
it reaches somebody who came back to this machine, and nobody who went home. **R62 already gave up the
same guarantee for every surface that is *not* an escalation**; this extends it to
the class that was still covered, so the two now say one thing instead of drawing a
line no reader could find. The alternative that would actually page someone is a
background poll, and a dispatcher that installs a trigger has stopped being
optional.

If the user wants a real push they set a `notify_cmd` (through `priest-config`, or
`$PRIEST_NOTIFY_CMD` for one invocation) and run `priest-pending`'s notify form
themselves — their channel, their choice, no default. And they resume a
blocked run with a bare `/priest`. **Both paths are theirs to take, and neither is
priest's to prompt for** — a sentence pointing at either one is the report arriving
as advice, which is how the dropped block came back the first time.

**`--loaded` is not optional in practice — pass the plugin root Claude Code actually
loaded.** You know it: it is the adapter skill's own base directory, printed when the
skill loads (for `priest-crusher`, something like
`~/.claude/plugins/cache/priest-crusher-plugin/priest-crusher/<version>/skills/priest-crusher`). Any
path inside the plugin works; the check walks up to the root itself.

Without it the check reads whichever root it can find — the dev checkout, or the newest
thing in the cache — which **is not necessarily the version running**. Both can be
installed at once and the cache keeps every version it ever fetched. Observed
2026-08-06: it reported `version 0.30.1 matches the pin` while the session was running
**0.29.0**, so a genuinely drifted contract would have passed silently. Omitted, the
check now warns and refuses to call the result a clean bill of health — but a warning
you have to notice is a worse guarantee than an argument you always pass.

**Pass it and `$PRIEST_PLUGIN_ROOT` as the *same* root, or read the verdict
carefully.** `--loaded` only ever compared *versions*, and the field checks read
whichever root `priest_plugin_root()` resolves — so two different roots carrying
the same version string produced `loaded version … matches the pin` **and** a
flat `in sync` for code nobody was running. Observed on a dispatched run:
`--loaded` named a marketplace-cache copy while the session had loaded a dev
clone. The checker now compares the paths and refuses the unqualified `in sync`
when they differ, naming both. It stays **exit 0** — a dev clone beside a
vendored copy is the ordinary local layout, and a gate that fires every run is
how a real drift gets waved through with the noise — so this is a `warn` for the
Phase 3 report, not a Phase 0b question.

`--scan <clone>` is the other half, and independent of `--loaded`: it checks the same
claims against **real run rows** rather than against the plugin's prose. Pass both when
you have a clone to hand — a field priest reads that nothing writes passes every
doc check ever written.

**The version check only ever notifies.** It prints one line or nothing, exits 0 on
every path including offline, and never gates the run. Mention its output if there
is any, then carry on — an update is not a reason to refuse work. `priest` runs this
here rather than from a background hook, and that survives priest shipping one:
the SessionStart trigger priest registers surfaces BLOCKED RUNS and looks for no
releases. The reason is the bound rather than the count — a trigger may notify
(RULES.md R70), and a version check that applied an update would be acting. So
the update is found where a human is already standing.

**What happens to a found update is the `auto_update` setting, and it defaults to
applying it without asking.** `priest-update`'s auto form, run by the `preflight`
step, reads that key and acts:

| `auto_update` | Phase 0 does |
|---|---|
| `background` (default) | applies it, prints one line, asks nothing. Exit 0. |
| `ask` | prints the two versions and exits **3** — carry it into Phase 0b. |
| `never` | nothing, silently. Exit 0. |

**Exit 3 here is not a failure and never gates the run** — it is the one `--auto`
path that hands a decision back, and the only one that reaches the user. Every
other condition — a dev checkout, an unreachable remote, no new release, a dirty
managed clone — is exit 0, and all but the dirty clone are silent. Report whatever
line it printed; do not turn any of them into a question.

This is the same argument the version check makes, one step further along: the
setting changes whether you are **asked**, never **when priest looks**. There is
still no poller, so `background` means *the next time a human runs `/priest`* and
cannot mean anything else. Do not describe it to the user as an automatic or
background update in the ambient sense — it is a standing answer to a question
that only ever arises here.

`--auto` costs nothing on an ordinary day: it reads the same 24h cache
`priest-check-version` just wrote, and touches the network only when that cache
already names a newer release. Run it *after* the version check, as above.

**After a `background` update that changed the minor or major version, re-read
`$PRIEST_HOME/skills/priest/SKILL.md` before Phase 1.** The prose you are running
on was loaded from the old checkout while `bin/` is now the new one, and a release
that moved the protocol would have you driving new commands from old instructions.
A patch-level bump needs no re-read.

Exit 3 means the contract has drifted from the plugin — either the resolved install or,
with `--loaded`, the one actually running. A drifted contract means the classifier may
be reading a field that moved, and a confidently-wrong classification is worse than
none. **Report it and carry it into Phase 0b** — it is the first thing that prompt
asks about, because every other answer in it is conditional on proceeding at all.

A **pin-only** drift is still not a question (see above). Only a field check that
actually drifted reaches the prompt.

## Phase 0a — Attach, or open a dispatch

**Which of the two you are doing is decided by the invocation, not by what is on
disk.** **R62**: `/priest <task>` is a new run, and a bare `/priest` is a resume.
**The store is read on the resume branch only** — a task-carrying invocation does
not read the dispatch store at all, and therefore reports nothing about it.

<!-- subagent-step:begin attach returns=one-summary-line -->
*Subagent step `attach` — the resume branch only.* Handed: the clone. Runs:

```bash
# the resume branch only — a bare `/priest`
priest-attach --repo <clone>
```

Returns **one summary line** — how many dispatches the store holds and how many
are attachable — and the reading itself, verbatim, as its **hand-on payload**:
the `priest-resume` skill's picker is what shows it to the human.
<!-- subagent-step:end -->

Read-only. It writes nothing, resumes nothing, and prints one block per dispatch:
how far that invocation got, the run's branch if it reached handover, the run's
own live `expected_next_action` read through the recorded worktree pointer, the
decision rows already logged for it, the stage artifacts already produced, and
whether it is attachable.

**A bare `/priest` — no task — is the resume, and resuming is all it does.** Invoke
the **`priest-resume`** skill, which puts the resumable dispatches in front of the
human, lets them pick one, and re-enters at the position the reading names — and
whose other branch finds crusher runs no dispatch record knows about. Open **no**
dispatch: there is no task to open one for. When the store offers nothing,
`priest-attach` says so — *Nothing to attach to* — and that is **not** the end of the
road. The skill reads the dispatch store and the clone's runs **together**, not one
instead of the other, because a crusher run in another worktree is invisible to a
dispatch record and would otherwise hide behind any one open dispatch. Only when both
come back empty is the answer to ask for a task, rather than to invent one.

**Naming a skill here changes who does the work, not what R62 permits** — it is
reached only on the bare branch, and it reads the store rather than writing to it.

**This is the case the attach reading was built for.** A session lost at a gate
could see that a run was blocked, was told not to start a second one on top of it,
and had no path to continue the first — so the only available move was the one the
instruction forbids. That session had no task of its own; it was trying to get back
to one. A human typing `/priest` with nothing after it is that session's successor,
and the reading is their path.

**A `/priest <task>` is a new run, and is never offered an attach.** The human said
which work they meant by typing it. Offering them four old records instead is
asking them to re-answer a question they have just answered. Open a dispatch and
carry on.

**The boundary is the task, not the transport.** An argument that is empty or
whitespace-only carried no task, so it takes the bare branch. What the host does
with a no-argument invocation — omit the arguments block, or pass it empty — is
**not** the test and must not become one; nothing in this repo can hold a claim
about that rendering. The workflow's own skill draws the same distinction for
`/priest-crusher` and specifies no mechanism either. Priest's skill accepts no flags, so
there is no third shape to resolve.

**A task-carrying invocation does not read the dispatch store.** No block is
printed, no count is taken, and nothing about earlier dispatches enters the
transcript. Open the dispatch and carry on.

**That is a retraction, and it overrules a written argument rather than tidying one
away.** The store used to be read here and reported as one line, because this
reading is the only part of the protocol that can see a run paused at a surface
which is not an escalation. **And most surfaces are not escalations**, so that is a
class rather than a short list of
exceptions: `push-prompt` is `policy`, a `crash` and a `flakiness` retry are
`answer`, a judgeable `plan-approval` is `judge`, every `park` class is its own.
`priest-attach` marks a dispatch `resumable` whenever its run is paused at all,
while `priest-pending` selects only what classifies as an **escalation**, so the two
readings never covered the same set. `RULES.md` said a rule dropping the read would
hand the reported defect straight back, and it was right about the cost.

**A human accepted that cost, and nothing replaces it.** No widened
`priest-pending`, no compact mode on `priest-attach`, no setting, no notification —
each was available and none was chosen. A run paused anywhere in that class now
reaches a person through a bare `/priest` and through no other door, and reaching
that door means remembering to type it.

**And `priest-pending` no longer covers the other side of that split either.** It
ran at Phase 0 when R62 was written, so the escalation class was still reported on
a task-carrying invocation and the cost above was bounded to the non-escalations.
**R66** dropped that call, so both halves are now reached only by a command the
user types. The split survives as a fact about the two commands, and no longer as
a difference in what a dispatch tells you. State the trade in the run's handover
rather than restating it at each gate; **R62** carries the argument and
`RULES.md` carries what it supersedes.

**The four readings below are the bare branch's routing table**, entirely — they are
how a resume decides where to re-enter, and none of them fires on a task-carrying
invocation. `UNREADABLE` included: a dispatch directory whose record is gone is
worth telling apart from no dispatch at all, and only a branch that reads the store
can tell. That is the second thing the retraction gives up, and it is given up
knowingly.

- **`attach: YES` with a run** → do not re-open Phase 1. Re-enter **Phase 2** at
  the surface the run is actually paused at, and classify it fresh. Do **not**
  replay a decision the `logged` line shows priest already recorded — a second
  row for one gate is a fabricated second decision, and it lands in the corpus
  every published agreement rate is computed over.
- **`attach: YES` with no run** → the dispatch never reached handover, and the
  reading now names **which position** it resumes at rather than "a stage".
  Six answers, read from `stages[].status` — a stage *entry* is not an
  artifact, and only `ok` means one exists:
  - a stage recorded **`invalid`** or **`failed`** → it is named for re-run. Its
    artifact did not survive validation, so keeping it would hand the next phase
    a file it cannot use.
  - a stage recorded **`skipped`** → named too, and for the opposite reason: do
    **not** re-run it. A skipped stage is a choice the user made, and a resume
    that re-ran it would overwrite that choice the way a recomputed order would.
  - **`ripper` = `ok` with no recorded order** → stand at the **split gate**.
    The decomposition is validated and nobody has approved it.
  - **a recorded order, whatever `ripper`'s status** → hand over the **first
    child of that order**, re-read from `stages.ripper.order` and never
    recomputed. The condition is the order's presence and **not** `ripper = ok`:
    an order exists only because a human answered the split gate, and a guard
    that dropped it when the stage entry was later recorded `invalid` would
    discard that answer in silence — which is the defect this whole reading
    exists to remove, surviving in one configuration.
  - **a recorded order beside a `ripper` that is not `ok`** → the child is still
    named, **and the contradiction is stated**: *"(note: ripper is recorded
    `invalid` — the order and the stage disagree)"*. Two things are on disk that
    cannot both be right, and a resume reports that rather than picking one.
  - a stage recorded **`ok`** → its artifact is kept, and the step **names which
    stages produced one**. This was the arm's whole sentence once, and a bare
    *"the artifacts below are already produced"* standing beside *"re-run
    ripper"* is one sentence contradicting the other; *"keep lurker"* beside
    *"re-run ripper"* is two facts about two stages.

  **Where more than one of these is true at once, the reading reports every one
  and ranks none** — an `invalid` lurker beside an approved split names the stage
  to re-run *and* the next child. There is no precedence rule, deliberately: one
  does not exist anywhere in this repo, and a resume is a place to state what is
  on disk rather than to decide which part of it matters more. The reading also
  counts **unresolved** separately from **reported**: an answered gate and a
  validated artifact are facts worth stating, not positions in trouble, so a
  healthy record is never described as having something outstanding. And the
  number it states counts **positions, not categories** — two broken stages
  beside an unanswered gate is three, not "a broken stage and a gate".
- **`attach: YES` with children** → a split, part-way through. The reading names
  which child is next **in the order the human chose at the gate**, and that
  order is the answer to act on: it is re-read, never re-derived, because a
  resume that recomputed it would replace the human choice with the default they
  chose instead of. A **paused** child outranks an unstarted one — there is work
  in flight — and an unstarted child is entered at its own Phase 1, carrying the
  `acceptance[]` the split gate approved. A child whose worktree was pruned is
  named beside the verdict and does not block the others.
- **`attach: no`** → the reason is printed. A dispatch at `done`, a pruned
  worktree, or a run that is not paused each needs a different response and none
  of them is "start over quietly". *"Every child in the recorded order is
  finished or mid-turn"* is one of these, and the hedge in it is load-bearing:
  `expected_next_action: null` means a run is **not paused**, which is finished
  **or** a turn still in flight, and those two are not distinguishable from state
  alone. So it is not a licence to declare the split complete — read the children
  with a `reread` step handed `progress=line` first, and go to Phase 3 on what that
  shows.

  **And on both of those readings — a run that is not paused, and a split whose
  children are all finished — check whether `gleaner` is outstanding before
  calling the dispatch done.** `priest-gleaner` is a once-per-dispatch **Phase 3**
  step, so it is owed *after* the run or the last child, which is exactly where
  both readings used to stop, one of them with `next: null`. The reading now
  names it, in both arms, and names it **conditionally**, because the hedge above
  is the same hedge: `expected_next_action: null` cannot tell *finished* from *a
  turn still in flight*, and that refusal is older than this reading and survives
  it. So the sentence is *"…and if it has finished, gleaner has not run"* — never
  a claim that it did finish — and *"if **they** have finished"* in the split
  arm, where the subject is the children. Only `ok` and `skipped` settle it; an
  `invalid` or `failed` report is outstanding like any other broken artifact.
- **`UNREADABLE`** → report it. A dispatch directory whose record is gone looks
  identical to no dispatch at all and means something quite different.

**If you are not attaching, open a dispatch now**, with one subagent step.

**Name it first, in the main thread.** A dispatch carries a one-line title
beside the verbatim task: it is what a list of dispatches shows a human, where
the id's slug is only the ask's first 40 characters. Derive it with the rule
the workflow uses for a run's `state.title` and its branch slug
(`plugins/priest-crusher/skills/priest-crusher/references/phase-1-preamble.md`,
branch-setup steps 1 and 4): a concise human-readable summary of **at most 60
characters** — the command refuses a 61st — **distilled from the ask, not
copied from it**, on one line. It goes into a shell word, so leave out `'`, `"`, `$`, backticks and
backslashes, as the slug does. Hand it to the step as `<title>`. If nothing
usable comes out, hand none: the step drops `--title` and the record stores the
slug instead. The title is a name only — `task` stays verbatim and is still what
every handover reads.

<!-- subagent-step:begin open returns=one-summary-line -->
*Subagent step `open`.* Handed: the task verbatim, the title, the clone, and the
`preflight` step's `--verbatim` file. Runs:

```bash
priest-dispatch --open "<the task verbatim>" --repo <clone> --quiet --title '<title>'   # prints the id, nothing else
```

Handed no title, it runs the same command without `--title`. **If `--open`
refuses the title, it runs the command once more without `--title`** and
appends ` · note: title refused — <the error>` to its line: a name the main
thread got wrong is never a reason the dispatch does not open, and the record
then carries the slug instead.

It then files the pre-flight reading with the debug-store command below under the
slug `preflight`. Returns **one summary line**: the id the command printed, and
nothing else. A failed debug write is appended as ` · note: <its error>`.
<!-- subagent-step:end -->

**Emit the `dispatch` event once, here** — the id the step returned, the
task title verbatim, the clone, and which stages are on. It is the first line of
the run and the only place the human is told what was understood from their ask,
so the title is copied rather than tidied: a task restated in the dispatcher's
own words hides the one mistake this line exists to expose.

At `normal`, the four pre-flight readings print with it rather than only their
exit status.

Then record each step as you reach it — the phase, the run and the worktree once
Phase 1 has created the branch, and each stage's status as it finishes. **You do
not run these.** A record is carried by the next subagent step: its prompt names
what to record, and it runs the command first, before its own work.

<!-- subagent-step:begin record returns=one-summary-line -->
*The record commands — run by whichever subagent step is handed a record, never
spawned on their own.* The step runs the form its prompt names, with `--quiet`
where the form takes it, and folds the result into its **one summary line**
(` · recorded <what>`, or ` · note: <the error>` on a failure):

```bash
# one child of a split — the id is the task id the split gate approved
priest-dispatch --record <id> --repo <clone> --phase 2 --child t1 --run <branch> --worktree <path>

# a dispatch with no split (priest-ripper passed through) — no --child
priest-dispatch --record <id> --repo <clone> --phase 2 --run <branch> --worktree <path>
```
<!-- subagent-step:end -->

**`--child` is not optional on a split, and leaving it off is how the record used
to lose a child.** The record holds one pointer per child, keyed by task id; a
bare `--run` writes the single top-level pointer, so recording child 2 without
`--child` overwrote child 1 and the first was gone, silently, at exit 0. A
dispatch is **single-run xor multi-child** and `priest-dispatch` now refuses to
mix them in either direction, so the mistake fails loudly rather than costing a
run. `tests/dispatch-children.test.sh` holds both refusals.

**A dispatch record is not a decision and not a fifth ledger.** Opening one
answers nothing in a human's place, so it must never reach a `decisions.jsonl`
row or any denominator (**R49**), and nothing sends it. It is a workspace note
for one invocation, and the reason it can hold the task text and sit beside a
context bundle is that it is gitignored under `.priest/` and stays on this
machine.

**Record the phase as you leave it, not at the end.** A record written only at
Phase 3 is a record that exists for exactly the runs that did not need it.

## The debug store

An investigation aid, **off by default**: the `debug` setting is `off` unless the
user set it. When it is `on`, everything priest hands from one phase to
the next — and everything it is handed back — is written as its own timestamped
file under the dispatch record's directory, through one command. Like a record,
a debug write is carried by the next subagent step and never run by you:

<!-- subagent-step:begin debug-write returns=one-summary-line -->
*The debug-store commands — run by whichever subagent step is handed text to
file, never spawned on their own.* The step pipes the text it was handed,
verbatim, and folds the printed path (or the error) into its **one summary line**:

```bash
priest-dispatch --debug-write <id> --repo <clone> --name <slug> <<'EOF'
<the text, verbatim>
EOF
```

It prints the file it wrote. With `debug` off it consumes the input, writes
nothing, creates nothing and prints nothing, so a run that never turned it on
leaves no trace beyond the record itself. Nothing in the store is ever sent —
nothing reads the dispatch store off this machine — and nothing in it is committed,
because the store sits under `.priest/`. It holds the same kind of content a
priest-lurker bundle does (task text, other people's words), and gets the same handling.

**The run's own `TRACE.md` and `CONTEXT.md` are linked, never copied.** Once the
worktree exists, record their paths so `priest-dispatch`'s show form can point at
them and say whether each is still on disk:

```bash
priest-dispatch --record <id> --repo <clone> \
  --debug-link trace=<worktree>/.priest/priest-crusher/<branch>/TRACE.md \
  --debug-link context=<worktree>/.priest/priest-crusher/<branch>/CONTEXT.md
```
The capture points, as the step passes them: `--name preflight`,
`--name prompt-0b`, `--name handover`, `--name classify`, `--name judge-brief`,
`--name judge-verdict`, `--name directive`, `--name review-brief`,
`--name review-answer`.
<!-- subagent-step:end -->

One copy of each fact: a pruned worktree shows as `MISSING ON DISK` rather than
as a stale duplicate here.

**A failed debug write never stops or alters the run.** Emit the command's error
as a `note` — verbatim, not summarised — and carry on. At `normal`, name the
failing command alongside it. The error text stays verbatim at **every** level,
including `quiet`: a level that abbreviated an error would be a level that hid a
failure, which is the one thing no presentation setting may do. A run that changed course because its debugging failed would
be a worse run to investigate than one with a gap in its store.

The capture points are named where they occur, each as a one-line *Debug store:*
note; the slugs are `preflight`, `prompt-0b`, `handover`, `classify`,
`judge-brief`, `judge-verdict`, `directive`, `review-brief`, `review-answer`.

## Phase 0b — The one prompt

**Everything answerable before implementation is asked here, once, or not at all.**

**One question is the exception: the value statement.** Its draft comes from
priest-lurker, which runs after this prompt, so it is asked once as a follow-up
right after that stage returns (*The value question*, in Phase 0c).

The asks used to be scattered: a blocked run in Phase 0, a drifted contract a few
paragraphs later, stage opt-in in Phase 0c, a profile inside `priest-lurker`, a push
policy the first time a `policy` surface fired mid-run, and two more after the run
had finished. Six interruptions for one task, none of which needed anything the
run produced. An interruption you always answer the same way trains you to stop
reading it — the argument `priest-policy` was built on, applied to the rest.

**Ask nothing that a setting already answers, and nothing the run has not produced
yet.** Both halves matter. The first is what makes a configured user's run silent;
the second is what stops this from becoming a consent form for decisions nobody
can see yet.

### What goes in it

Include an item **only** if it is unresolved — and **you have already read which
ones those are.** Phase 0's `ask=` clause is this table, evaluated:

```
· ask=none                          → there is no prompt
· ask=stages,push,send              → exactly three rows, in this order
```

**Run no command here.** Not `priest-config`'s show form, not a `get` per key, not a
second reading of anything: the clause is the answer, and re-deriving it from a
twelve-row block is how a phase whose output is one line became eight. The
`show` form is what a *human* types to see their settings — the `settings`
skill drives it — and this phase is not that.

**The workflow's start-time keys are asked here, and written where the workflow
reads them.** Phase 0 read the workflow's own reader (`settings.sh unasked`) and
named each unanswered first-run key in `ask=`; `crusher_settings=` is that
reader's path. Ask each named key as its own row, with the workflow's own
choices — autonomy **Supervised `(default)`** · Autonomous; landing model **Open
a PR `(default)`** · Land directly; unattended external **No `(default)`** · Yes
— and every answer, the default included, is written by the step after the
prompt, through the workflow's own reader (*The answers are carried by the next
step*, below). Nothing else: `priest-config` and
`priest-policy` carry no copy of these keys, because a proxy would be a second
store for the workflow's own answer, which is the docs/release duplication this
table used to have. Once written, `settings.sh schema-status` reads `current`
and the workflow's first-run setup has nothing left to ask. These rows have no
*this run only* form — the workflow records every setup answer per repo, so
the answer is the save. `crusher_settings=none` means no row: the workflow's
own first-run setup asks them.

**The send consent is asked here once per install, and never again.** Metrics
are sent by default: `send` defaults to `always`, and the closing step sends
silently. The question is an opt-out asked once: while `send` still reads its
built-in default, pre-flight names `send_consent` and this prompt asks it — beside the workflow's three first-run keys. The answer
is saved globally whichever it is, so every later run in every repo asks
nothing. A `PRIEST_SEND` environment value is an answer for that session only;
the row returns once it is unset. The context bundle is never sent, whatever
this answer is — it is not in the payload `priest-send` builds.

**Docs and release are asked here once, and never again inside the run.**
priest-policy's `docs_update` and `release` are the only store for them — the
workflow reads the same keys (fog g1; it has no copy of its own). When this
prompt asked either one, Phase 1 hands the answer down as a `Run answers:` line
(below), and the workflow records it instead of asking.

**Two rows are wider in the clause than in this table, and you narrow them.**
This is the one place priest's reading is still required, so it is stated where
the rows are:

- **`ask=drift`** fires on any exit 3, including a **pin-only** drift — the
  plugin released and the pin has not moved, every field-level check reading
  `ok`. That is not evidence anything the classifier reads has changed, so
  report it and carry on. Reserve the row for a field check that actually
  drifted. Deciding this inside `priest-preflight` would mean a second copy of
  the field checker's semantics.
- **`ask=stages`** fires only from the three stage **keys**. **R65**'s other
  half is priest reading the ask and proposing a smaller set, which no command
  can do — so a stage question may be open when the clause says nothing, and
  that addition is yours. The clause is a floor, never a ceiling: you may drop
  a row it names, and you may never treat its silence as a bar to R65 — except
  when `stage_proposal=off`. That is the user saying no to the proposal itself,
  so you add no stage row of your own. A row `ask=stages` opened is still asked.

Everything else in the clause is settled by a setting, and the table's third
column is how a user makes it stop being asked. **You run none of those commands**:
a save runs only in the step after the prompt, and only for an answer the user
chose to save.

<!-- subagent-step:begin settled-by returns=one-summary-line -->
*The `Settled by` commands — run only by the step that carries the prompt's
answers (below), as a save, and folded into its one summary line.*

| Ask | Include when | Settled by |
|---|---|---|
| Proceed on a drifted contract? | `priest-contract-drift` exited 3 on a **field** check | — |
| Apply the priest update? | `priest-update --auto` exited 3 (`auto_update` = `ask`) | `priest-config set auto_update background\|never` |
| **Which stages for this run?** — ONE question, with priest's reading as the default when `stage_proposal=on` (**R65**, below) | any stage = `ask`, **or** `stage_proposal=on` and the ask reads as needing fewer than the settings would run | `priest-config set lurker\|ripper\|gleaner on\|off`, or `priest-config set stage_proposal off` |
| Which profile? | `priest-lurker` is running and more than one profile exists | — |
| Push / PR at the end? | `priest-policy get push` = `ask` | `priest-policy set push …` |
| Update docs? | `priest-policy get docs_update` = `ask` | `priest-policy set docs_update …` |
| Cut a release? | `priest-policy get release` = `ask` | `priest-policy set release …` |
| Clarifying questions: **answer here** · **forward as comment** | `clarify_route` = `ask` (pre-flight's `ask=` names `clarify`) | `priest-config set clarify_route here\|forward` |
| Send metrics at the close? | `send` = `ask` and an endpoint is set (pre-flight's `ask=` names `send`) | `priest-config set send …` |
| **Send metrics from this machine?** — the one-time consent, asked once per install | `send` has never been answered at any level and an endpoint is set (pre-flight's `ask=` names `send_consent`) | `priest-config set send always\|never` — global, no `--repo` |
| The workflow's start-time keys — autonomy, landing model, unattended external | `ask=` names `autonomy`, `landing_model` or `unattended_external` | the workflow's own reader: `"$crusher_settings" set <key> <value>` |
<!-- subagent-step:end -->

**If every row resolves, there is no prompt.** Go straight to Phase 0c/1 and say
nothing. That silence is the deliverable, not an omission.

Any of these set to **`per-run`** is *not* included here — it keeps being asked at
its own natural point, which is what that value means. Someone who wants the old
timing back has a way to say so.

### How to ask it

**Ask through the host's question tool (`AskUserQuestion`), never as prose.** One
included row is one question in that tool, with the settings-resolved options as
its options.

### The stage question, and the one thing priest may not do with it (R65)

**Not every task wants the whole pipeline, and the pipeline should not pretend
otherwise.** Three stages default to `on`, so a single code review used to draw a
`priest-ripper` gate whose only honest answer was a pass-through — a gate manufactured so
priest had somewhere to stand, which is the failure the stage contract exists to
prevent.

**So read the ask, and propose.** Say which stages this run needs and why, in one
sentence, as the question's **default**:

> Stages for this run — `lurker off · ripper off · gleaner on`. This reads as a
> single code review: there is no external context to gather and nothing to split.
> Accept, or name the stages.

**What priest may NOT do is apply that reading.** The task's text is the least
reliable signal in the system, and a wrong silent inference is invisible: *"review
the auth changes"* is a code review or a feature that needs splitting, and guessing
wrong silently means finding out at the gate that did not happen. So:

- **The proposal is labelled as priest's own reading**, never stated as a property
  of the task. Same discipline as a `contradicts` verdict quoting its invariant:
  the claim is checkable because its author is named.
- **The human's answer is what runs**, and it is recorded by the next step's
  `answers` commands — the stage plan, with basis `human` and your one sentence as
  its reason, for example `lurker=off,ripper=off,gleaner=on`. `basis` is
  mandatory and distinguishes *asked and answered* from *nobody was asked*,
  because a plan that cannot be told apart from an unconfirmed guess is one nobody
  can audit.
- **On resume the recorded plan is READ, never re-derived.** A second derivation
  would overwrite the answer with the default it was chosen instead of — the same
  reason `priest-decompose`'s order is recorded rather than recomputed, and the
  **R44**/**R53** failure arriving through a back door.
- **When nothing was asked**, the next step records basis `default` with the
  settings' own values, so the record still says what ran and on whose authority.

**The proposal has an off switch, and the switch wins.** `stage_proposal=off` in
Phase 0's line means: do not read the ask for a stage set at all. The stage row
then opens only when a stage key is `ask`, as the clause says. With no row, the
settings run as they stand and the plan is recorded with `--stages-basis
default`. When a stage key is `ask`, the row asks about those keys only, with no
reading of yours as an option. This beats your reading even when the ask plainly wants fewer stages.
A standing answer from the human outranks an inference from their text, which is
R65's own order. Only the word `off` is the switch: any other value keeps the
proposal on. An empty read arrives in `unreadable=`, which is Phase 0's
escalation, not a proposal and not a silence.

**When in doubt, propose MORE rather than fewer.** A stage that ran and found
nothing costs a report nobody needed; a stage that was skipped on a wrong reading
costs the thing it would have caught, and nothing downstream is still holding the
original ask. Both defaults in the round-accounting fields err the same way, for
the same reason. A numbered markdown list is what this used to be, and it was the wrong
shape for the job: the user has to type an answer back in their own words, mapping
free text onto keys is guesswork, and a wall of prose is exactly the interruption
this phase was consolidated to stop being. A picker answers itself.

Per question:

- **`header`** — the key's short name (`Push / PR`, `Docs`, `Release`,
  `Telemetry`, `Profile`), not a sentence.
- **`question`** — the ask, plus any state the answer turns on (a drift's two
  paths, an update's versions, the fact that no profiles are configured). Say it
  here, not in a preamble.
- **options** — the key's real values, nothing invented. Mark the conservative one
  **`(default)`** in its description and put it **first**, so dismissing the prompt
  and choosing the default land in the same place. Each answer also comes in a
  save form — see *Saving an answer as the default* below.
- Never offer an option the invariants forbid: no merge-gate option, no "always
  approve", no `apply_suggestions` = `always`.

The tool takes **at most four questions per call**. When more than four rows
survive the include test, ask in more than one call, **state-first**: a contract
drift and a pending update come before the end-of-run policy keys, because those
two change whether the run should start at all and the others only matter if it
does. A blocked run is **not** in this ordering, because it is not a question at
all — it is reported in Phase 0 and gated on nowhere.

**A prompt that recurs identically every run is a preference nobody was told they
could set.** So a settable row carries its own way to stop being asked — the save
form of each answer, in *Saving an answer as the default* below.

*Debug store:* the questions as asked and the answers as given are filed under
the slug `prompt-0b` by the step that carries the answers, below.

Then **wait**. A timeout is not consent (non-negotiable #5), and an unanswered
prompt degrades to the conservative option: do not proceed on a drift, do not
update, do not run a stage, do not push, do not send, apply nothing. The one
exception is `send_consent`, an opt-out: unanswered, `send` keeps its shipped
`always` and the closing step sends — nothing is applied, the default stands.

**The answers are carried by the next step.** The prompt is answered in the main
thread; it is **recorded by the next subagent step** — the first stage's step, or
Phase 1's handover step when no stage runs — whose prompt carries every answer
verbatim, and which runs these first, before its own work:

<!-- subagent-step:begin answers returns=one-summary-line -->
*The answer commands — the head of whichever step comes next after the prompt.*
Handed: the dispatch id, the clone, the questions as asked and the answers as
given. In this order, and only the ones the answers call for:

1. a **yes** to the update item — `priest-update`, before anything else. The
   point of asking at Phase 0b is that nothing is in flight yet, and an install
   swapped mid-run is the hazard the re-read rule above exists for;
2. the stage plan — `priest-dispatch --record <id> --repo <clone> --stages …
   --stages-basis … --stages-reason "…" --quiet`, per *The stage question* below;
3. each **save** the user chose — the row's `Settled by` command, per *Saving an
   answer as the default* below;
4. each workflow start-time answer — `(cd <clone> && "$crusher_settings" set <key> <value>)`;
5. the debug write, slug `prompt-0b`.

The step folds all of it into the **front of its one summary line** —
` · answers: update=<…> stages=<recorded|note> saves=<n> <file…>` — so the main
thread can name each saved file and its undo, and a failure arrives as
` · note: <the command's error>`, verbatim.
<!-- subagent-step:end -->

### Saving an answer as the default

**Every settable row lets the user answer once and never be asked again.** A row
is settable when its `Settled by` cell names a command. Its save option applies
the chosen value to this run and runs that row's `Settled by` command with the same
value and `--repo <clone>`. So it still changes *this* run, which every option must.
It also writes the standing answer that keeps the row out of the next prompt.
`<clone>` is exactly the `--repo` Phase 0 passed to `priest-preflight`, so the next
run's preflight reads the file this one wrote.

**The shape is paired answers.** A row offers at most two answers — the
conservative one first, marked `(default)`, then the other. Each answer comes in
two forms: *this run only*, and *this run, and save for this repo*. That is four
options, the tool's cap. A value the four slots leave out (`push` without a PR) is
still a valid answer through the tool's free-text reply. If the user gives one and
wants it kept, print the key and value after the picker, so they can set it.

<!-- subagent-step:begin saves returns=one-summary-line -->
*The save commands — run only by the step that carries the prompt's answers
(`answers`, above), only for the saves the user chose, and folded into its one
summary line with the file each wrote.*

| Row | Answers, in order | Save form runs |
|---|---|---|
| Apply the priest update? | Not now `(default)` · Update now | `priest-config set auto_update never --repo <clone>` · `priest-config set auto_update background --repo <clone>` |
| Which stages? — opened by R65 alone | Accept <reading> `(default)` · Run what the settings say | `priest-config set <stage> <on\|off> --repo <clone>` for each stage key · `priest-config set stage_proposal off --repo <clone>` |
| Which stages? — a stage key at `ask`, `stage_proposal=on` | Accept <reading> `(default)` · Run the stages set to `ask` | `priest-config set <stage> <on\|off> --repo <clone>` for each stage key · `priest-config set <stage> on --repo <clone>` for each key that was `ask` |
| Which stages? — a stage key at `ask`, `stage_proposal=off` | Run the stages set to `ask` `(default)` · Skip the stages set to `ask` | `priest-config set <stage> on --repo <clone>` for each key that was `ask` · `priest-config set <stage> off --repo <clone>` for each key that was `ask` |
| Push / PR at the end? | Hold `(default)` · Push and open a PR | `priest-policy set push hold --repo <clone>` · `priest-policy set push push-and-pr --repo <clone>` |
| Update docs? | Skip `(default)` · Update the docs | `priest-policy set docs_update skip --repo <clone>` · `priest-policy set docs_update always --repo <clone>` |
| Cut a release? | Skip `(default)` · Cut a release | `priest-policy set release skip --repo <clone>` · `priest-policy set release always --repo <clone>` |
| Clarifying questions? | Answer here · Forward as comment — no default: an unanswered row hands nothing | `priest-config set clarify_route here --repo <clone>` · `priest-config set clarify_route forward --repo <clone>` |
| Send metrics at the close? | Don't send `(default)` · Send | `priest-config set send never --repo <clone>` · `priest-config set send always --repo <clone>` |
| Send metrics from this machine? (`send_consent`) | Send `(default)` · Don't send — **either answer is saved**, because recording it is what stops the question; an unanswered prompt saves nothing and still sends (the default is `always`), and the row returns next run | `priest-config set send always` · `priest-config set send never` (global: once per install, never per repo) |
<!-- subagent-step:end -->

**A stage answer saves exactly what it applied.** "Run the stages set to `ask`" and
"Skip the stages set to `ask`" decide only the keys that were `ask`; every other
stage runs as its key says, and the save touches only those keys. Under
`stage_proposal=off` the row offers no reading at all, so neither answer is one.

**Saving a stage reading sets a standing default, and the option says so.** R65's
reading is about one task. Its save form writes a stage set for every future run
in this repo. That is the human's choice to make, never priest's, so the option's
description states it in those words. "Run what the settings say, and stop
proposing" is the save form of the R65-only row: the settings already say it, so
the only thing left to save is not being asked.

**What has no save option:**

- A row whose `Settled by` is `—` has no save option — the drift row and the
  profile row. There is no command to run.
- Nothing on *What may never enter it* has a save option. There is no key for the
  merge gate, a clarify Asked bucket, an INCONCLUSIVE AC, `priest-ripper`'s split or a
  destructive-op confirmation, so there is nothing to save. A save form for any of
  them would be a standing yes to a decision whose subject does not exist yet.
- `apply_suggestions` is not asked here at all. The suggestions do not exist
  until Phase 3, so a 0b answer could only authorise a list nobody had seen; it is
  asked once, in Phase 3, and has no `always` (L5 needs an explicit yes per run).

**The saves run after the picker resolves, and only the ones the user chose** —
by the next step, never by you. An unanswered prompt saves nothing, the same way
it applies nothing. If a save command fails or is refused, the step's line carries
it and you report it as a `note` — the answer still applies to this run. After
each save, name the file the step's line reported and how to undo it:

- a `priest-config` key: its `unset`, with the same key and `--repo`;
- a gate key: remove it from `<clone>/.priest.json` by hand. `priest-policy` has no
  `unset`, and `set <key> ask` would pin `ask` at repo level and shadow a later
  user-wide answer.

### What may never enter it

This prompt collects answers to questions that already have all their inputs. It
is not a place to pre-authorise a decision whose subject does not exist yet:

- **The merge gate.** No key, no prompt, no pre-answer, ever (non-negotiable #1).
- **A clarify Asked bucket, or an unresolved INCONCLUSIVE AC.** They are generated
  by the run from the task; there is nothing to ask before the run has asked
  (non-negotiable #2). **Where** the questions go (`clarify_route`: answer here or
  forward as a comment) is not their answer, and it is admitted for the reason
  docs and release are: it has all of its inputs before the run exists. A saved
  route pre-answers no question — the questions still stop the run.
- **`priest-ripper`'s split.** Whether to *run* priest-ripper belongs here. Whether to accept the
  split it produced does not — that gate has no exception rule and no timeout path,
  and the split does not exist yet.
- **A destructive-op confirmation**, and any `escalate` or plan-gate escalation.
  All of them depend on state the run has not reached.

**Where the scenario ask will go, when there is one (V3, `decided, unbuilt`).**
This prompt is its place: a scenario — code-review-only, docs, refactor — is an
*input*, so it has all of its inputs before the run exists, which is exactly this
prompt's admission test. **R53** fixes the half that matters: the human names the
route. Do **not** infer one today, and do not offer one — there is no route to
dispatch, `priest-dispatch`'s open form takes task text and nothing else, and a
scenario `priest` chose for itself would be `priest` deciding the scope of the
work and then measuring the outcome of a scope it picked.

A run that answered every item in this prompt still stops at every one of these.
Consolidating the answerable asks is only defensible because the unanswerable ones
did not move.

## Phase 0c — The stages, and the default pipeline

`priest-lurker`, `priest-ripper` and `priest-gleaner` are **stages**, not adapters: bounded producers
that run to completion and hand on an artifact.
[`docs/PIPELINE.md`](../../docs/PIPELINE.md) carries the contract and the reason it
is a different one.

**The three `on/off` stages default to `on`, `priest-prowler` to `local`, and that is the shape of a dispatched run:**

```
priest-lurker  ──►  priest-ripper  ──►  priest-crusher (×N)  ──►  priest-prowler  ──►  priest-gleaner
context      split          the gated          QA, local →      issue
bundle       + HUMAN GATE   workflow           preview          report
```

**`priest-prowler` runs between the workflow and `priest-gleaner`**, once per
child, at that child's landing surface. It is keyed by `prowler_rungs`
(`off` / `local` / `preview` / `both`, default `local`) rather than by an
`on/ask/off` stage key, and `off` skips it — see *priest-prowler* below.

**This is a default, not a fixed pipeline, and it is a default the user can see
and change.** Setting `lurker` to `off` with `priest-config` removes that step permanently; all
three `off` is straight to Phase 1, which is what the defaults used to be. That
the setting exists, is documented, and is named in the one prompt when it is `ask`
is what keeps this consistent with the property `CLAUDE.md` protects — *a thing
nobody chose at the moment it acted has stopped being optional*. A default a user
can read and override is a choice they made once; a step with no key would not be.

**What has not moved: priest still never APPLIES a stage set on its own
judgement.** A stage runs because a key says `on`, because the user asked for it by
name or for what it does ("check Slack first", "this is too big, split it"), or
because they answered the Phase 0b stage question. **Never because the task looks
like it would benefit and nobody was asked.**

**What HAS moved, and it is R65:** priest may now *read* the ask and **propose** a
stage set, as the default of that one question, labelled as its own reading and
carrying its reason. That is a real change of line — priest previously did not read
the task for this at all — and it is licensed only because the answer stays the
human's. Proposing is not applying. The rule, the mandatory `basis`, and the
record-never-recompute clause are what keep the two apart.

**On a resume, read `stage_plan` off the dispatch record and do not derive
anything.** A second reading of the same ask would replace the recorded answer
with the default it was chosen instead of, which is exactly the failure
`priest-decompose`'s order is recorded rather than recomputed to avoid. An absent
`stage_plan` means no plan was ever recorded: the settings decide, as they did
before the field existed. A stage absent from a recorded `stage_plan` is one added
after the plan was recorded — nobody was asked about it, so it does not run for
that dispatch.

**Two consequences of running by default, both paid rather than waived:**

- **Ripper now runs on tasks nobody called big.** So it sizes the ask first and a
  **pass-through** is a legitimate answer — see its `assessment` verdict below. A
  manufactured split is the failure mode of a decompositor that always splits.
- **A handed-over bundle with an external finding costs priest the plan gate.**
  Phase 1 hands the bundle to the workflow; a finding from a non-internal source
  makes the run *seeded* (recorded by `priest-dispatch`, §2e), which under **R52** means priest
  escalates its plan gate instead of judging it (§2e). Running priest-lurker by default
  therefore makes escalation the common case at that gate, not the exception. That
  is the price of the seam, and it is the right way round: priest gives up
  authority in exchange for the run having read the context.

### Every stage runs in a subagent — the workflow does not

Spawn `priest-lurker`, `priest-ripper` and `priest-gleaner` as **subagents**, each invoking its own
skill. Do not invoke a stage skill inline in this context.

**A stage is a skill, not an agent type — and the distinction costs a visible
error block when it is missed.** There is no agent type called `priest-lurker`; spawn a
**general-purpose** subagent whose prompt invokes `skill:priest-lurker`. A run that
passed `priest-lurker` as the agent type got

```
Error: Agent type 'priest-lurker' not found. Available agents: …
```

into the main thread, then retried correctly — two blocks where the contract
budgets none, and both of them noise about priest's own plumbing rather than
about the task. The same holds for `priest-ripper` and `priest-gleaner`.

**It spawns detached, and that is the floor rather than a defect to work
around.** The `Agent` tool always returns asynchronously — there is no foreground
option — so the spawn renders one collapsed block and the outcome arrives as one
completion notification. Two lines for a stage that may run five minutes is
already the minimum. **Spend no `note` on it.** A run that reports the spawn came
back asynchronously is describing the harness working as documented, which is
priest's own plumbing and addressed to nobody.

**An earlier version of this file demanded a foreground wait, and the demand was
not satisfiable.** It was after the live elapsed counter a foreground tool call
renders, which would have been a real signal at zero cost in lines. But the
mechanism this section mandates — a subagent, for the trust boundary below — has
no foreground form, so every run that met the rule paid an off-vocabulary line
saying it could not. A rule the mechanism cannot obey costs exactly the lines it
was written to save.

**The vocabulary still has no heartbeat event, and that reason is unchanged.** A
`still working…` line would be a claim about liveness priest cannot make: a
subagent reports nothing until it returns, so a working stage and a hung one are
indistinguishable from here. Report nothing rather than report the health.

So **you write nothing while it runs** — the `summoning` line already promised
that, and *No waiting line* is the rule this obeys. If a stage has plainly
overrun, the answer is the user asking and you saying you cannot tell, which is
*Be honest about what that does not buy* above.

A bare `sleep` is separately refused by the harness (*"Blocked: sleep 120 … use
an until-loop"*), and that refusal is itself a line in the transcript. Do not
discover this per run: there is nothing to sleep on, because the completion
notification is what tells you the stage returned.

**Why this is safe for a stage, stated as the property rather than the
convenience.** [`docs/PIPELINE.md`](../../docs/PIPELINE.md) defines a stage as a
bounded producer that runs to completion and hands on a **validated artifact** —
which is what a subagent is. And the trust model this protocol already applies to
stage output does not change: every stage writes to a path
(`priest-dispatch`'s artifact path), and the stage's step validates **the file**
(`priest-context`'s validate, `priest-decompose`'s check, the report schema),
never the agent's account of it — and returns the verdict as its summary line. A subagent boundary weakens nothing here because
its prose was never the input. That is §2a — *read structured state, never prose*
— applied one level out.

**What it buys** is the transcript contract above: a stage doing its work inline
puts every source it read, every file it opened and every intermediate judgement
into the main thread, which is most of priest's own noise and none of its own
output. Behind a subagent the human gets the `summoning` line, then the recorded
outcome read back from the artifact. Those two lines are what `verbosity`
varies — at `normal` the outcome line expands into the artifact's own summary,
the bundle's source list or the decomposition's task table, and at `quiet` it
stays one line. The stage still runs identically either way; the setting has no
say in what a stage does, only in how much of its result is printed.

**What it costs, named rather than waived.** A stage in a subagent cannot ask the
user anything. That is fine for these three and only because none of them is
gated: `priest-lurker` is read-only, `priest-gleaner` is read-only and grants no authority, and
`priest-ripper` **produces** a human gate rather than standing at one — the gate is
yours, at step 4 of `references/stage-ripper.md`, after the artifact is on disk and validated. A stage that
needed to ask a question mid-flight would be the wrong shape for a subagent, and
the right response to that would be to question the stage, not to widen this rule.

**The workflow is behind a boundary too, and it took a spike to get there.** It
used to be the one exception — invoked inline, synchronously — on an argument that
was checked and found **wrong in the safe direction**. The argument said: a
subagent has no human in front of it, and `priest-crusher` stops at its gates by
*asking a question*, so a run driven from inside one puts that question to a model
that was told to finish a task, converting a visible gate into an **invisible
auto-answer** — non-negotiables #1 and #2 in the one place nobody could see it
happen.

**A subagent cannot answer.** `AskUserQuestion` is not in its tool list, so it has
no channel to a human at all. The invisible auto-answer that argument feared is
not reachable, and *"the boundary never answers a gate"* now holds **by
construction** rather than by discipline.

**The real hazard is the one that argument dismissed in its first clause.** A
subagent's only move is to **stop** — and stopping is indistinguishable from
finishing. The harness records the same completed status with the partial text as
the final message either way, and there is no "awaiting" state a subagent can
occupy. So the failure is a **silent truncation that looks like success**, which
is worse than an auto-answer in one specific way: an auto-answer would at least
have left a decision in the record.

That is survivable only because the caller stops believing the boundary's account
of itself. `bin/priest-gate` reads the run's **own state** and reports truncation
as its own exit code, distinct from a finished run — which is what Phase 1 and
Phase 2 are built on. The relevant guarantee is unchanged and is still
non-negotiables #1 and #2: a gate reaches a human, and priest never answers the
two that survive every coverage level.

**And the plugin-side blocker is cleared, by this mechanism and no other.**
**AP3** names the design smell — a yield-and-return mode added to `priest-crusher`
so a dispatcher could drive it quietly would be a field the direct-invocation path
never reads. A run's own state is **not** a dispatcher field: a human typing
`/priest-crusher` with no dispatcher anywhere has `expected_next_action` written
and read on every turn by the plugin's own hook. Reading it adds **nothing** to
the plugin, which is what separates this from the mode AP3 refuses. AP3's last
clause — *no behaviour may come to depend on a dispatcher reading a field* — is
not spent either, because the dependency runs the other way: the plugin acts
identically whether or not anything outside the run ever opens the file.
[`docs/PIPELINE.md`](../../docs/PIPELINE.md) carries the argument in full, and the
test for any future mechanism: *if no one is reading, does the run behave
differently?*

**What has NOT moved:** the `workflow rule` event still marks where the run's own
output begins, because a reader must still be able to tell whose voice they are
in — the boundary changes how much of that output arrives, never whether it is
attributed.

### priest-lurker — if context is wanted

**MANDATORY READ before this step:** [`references/stage-lurker.md`](references/stage-lurker.md) — the events it emits, how it is spawned and handed its source profile, how its bundle is validated, and what the outcome records. It is not optional reading: the steps, commands and refusals for this part of the protocol live there and nowhere else.

### The value question — right after priest-lurker returns

**This is the one exception to *one prompt*, and it is one question.** Phase 0b
runs before priest-lurker, so the draft does not exist when the prompt is
asked. The value question is therefore asked once, as a follow-up, right after
the lurker stage's outcome line and before priest-ripper. Ask nothing else with
it.

- **priest-lurker ran and drafted one** (`value_draft` in the validated bundle):
  show the three fields (who benefits, what changes for them, the observable
  signal), with **the draft as the default**. The human confirms it, edits it,
  or skips.
- **priest-lurker was off, or wrote `value_draft: null`:** still ask, with
  **no draft**. The human writes one or skips.

Record the answer through the next subagent step, as the Phase 0b answers are
recorded, and only as given:

```sh
# confirmed or edited
priest-dispatch --record <id> --repo <clone> --value "<the statement as given>" \
  --value-basis human [--value-draft "<the draft shown>"] --quiet
# skipped, or no answer
priest-dispatch --record <id> --repo <clone> --value-basis nobody-asked \
  [--value-draft "<the draft shown>"] --quiet
```

**A skip records no value, with basis `nobody-asked`.** So does an unanswered
question: a timeout is not consent, and a draft nobody confirmed is never
recorded as `human`. priest never writes a value the human did not give, and
never derives one from the task text.

**On a resume, read `value` off the dispatch record and do not ask again.** If
the record already has a `value`, whatever its basis, the question was settled.
An absent `value` on a dispatch past this point, written before the field
existed, stays absent. It is not asked after the fact.

### priest-ripper — sizing the task, and splitting it if it needs it

**MANDATORY READ before this step:** [`references/stage-ripper.md`](references/stage-ripper.md) — sizing the ask, the split and its two-question human gate (approve, and choose the order), and how the chosen order is recorded rather than recomputed. It is not optional reading: the steps, commands and refusals for this part of the protocol live there and nowhere else.

### priest-prowler — QA at each child's landing surface

**MANDATORY READ before this step:** [`references/stage-prowler.md`](references/stage-prowler.md) — when it runs, how `prowler_rungs` is read (and `off` skips it), what it is handed and never handed, and how a reopen is routed: every reopen escalates, and a fix is a directive resuming the `priest-crusher` run, never a write to its state. It is not optional reading: the steps, commands and refusals for this part of the protocol live there and nowhere else.

### priest-gleaner — if the issues a finished run recorded are wanted

**MANDATORY READ before this step:** [`references/stage-gleaner.md`](references/stage-gleaner.md) — what it reads over the finished run, how the report is validated and recorded, and what it may and may not send. It is not optional reading: the steps, commands and refusals for this part of the protocol live there and nowhere else.

## Phase 1 — Hand the task over

Hand the workflow the task, verbatim, **behind the boundary**: spawn a
general-purpose subagent whose prompt invokes the skill pre-flight's `workflow=`
clause names — today `priest-crusher` — with the user's task description.

**When Phase 0b asked docs or release, append one line to that description:**
`Run answers: docs=<apply|decline> release=<apply|decline>` — `apply` for
*Update the docs* / *Cut a release*, `decline` for *Skip*, and only the halves
that were asked. The workflow's Phase-1 per-run pass records a handed answer as
`basis: "handed"` and does not ask it again, which is what keeps the question
to one asking per run. Unasked halves are left off: the workflow then reads
priest-policy itself, and a `skip` or `always` there needs no question.

**When the task is one child of a split, append an `Acceptance source:` line.**
Run `priest-dispatch --acceptance-file <id> --child <t> --repo <clone>`: it
copies that child's `acceptance[]`, verbatim, from the recorded decomposition to
`.priest/dispatch/<id>/acceptance-<t>.json` and prints the file's **absolute**
path. Hand `Acceptance source: <that path>` on its own line, and beside it a
line `Dispatch child: <t>` — the marker only a split child's handover carries.
The workflow checks the criteria it records against that file; a handover
carrying `Dispatch child:` but no `Acceptance source:` while criteria were handed
is a stop there, never a silent fall back to the task-text check. An unsplit
dispatched run (ripper off, `Run answers:` only) carries neither line and keeps
the task-text check
([`references/stage-ripper.md`](references/stage-ripper.md) step 6).

**`clarify=here` is handed only when someone chose it.** The workflow's
"answer here or forward a comment?" router is the human's question, and priest
does not answer it for them. Hand `clarify=here clarify_basis=human` when the
Phase 0b row *Clarifying questions* was answered **answer here**; hand
`clarify=here clarify_basis=default` when it was not asked because pre-flight's
`clarify_route=` reads `here` — a saved setting, and **nobody was asked this
run**, which is what the basis records (**R65**: asked-and-answered is never
recorded as the same thing as nobody-was-asked). On **forward as comment**, on
a saved `forward`, or with no answer and no setting, hand **no** `clarify=`
half: the workflow's router then runs exactly as on a direct run. When
`clarify=` is the only half, the line is `Run answers: clarify=here
clarify_basis=<human|default>`. The workflow skips only the router on this
half; its clarifying questions still stop the run, and a direct
`/priest-crusher` with no such line still gets the router (AP3). The same shape the three stages use, and for a reason
Phase 0c now states rather than refuses.

**Every handover carries the value line, read off the record, the same for
every child.** Append the output of `priest-dispatch --value-line <id> --repo
<clone>` to the description, verbatim, when it prints anything. It prints the
value the human gave once for the whole dispatch (*The value question*, above),
so child 1, child 2 and a resumed child all receive the same line. Never
restate the value in your own words and never re-derive it for a child. When
it prints nothing, no value was recorded, and the handover carries no value
line.

**A child of a split always carries `release=decline`, whatever the policy or
the Phase 0b answer says (R71).** The ask is the unit a release describes, and
a child is a step inside it: releasing per child cuts N versions for one piece
of work, each changelog entry describing a fragment. So every child's handover
line carries `release=decline`, and the workflow honours a handed decline under
`always` as well as `ask`. The release the dispatch owes is cut **once**, in
Phase 3, after the last child lands — *One release per dispatch*, below. A
dispatch with no split hands release down as before: its one run *is* the ask.

**Behind a subagent, where it used to be inline.** The workflow was the one
exception until a spike falsified the argument for it. What changed is not the
guarantee — a gate still reaches a human — but *where the question is asked*: the
boundary **cannot** ask one (no `AskUserQuestion`), so it hands back, and **you**
put the question to the person, here, in the main thread. That is the whole
mechanism, and `docs/PIPELINE.md`'s gate-relay section is its contract.

**You do not poll while it runs, and there is nothing to poll with.** The spawn
ends your turn; the **completion notification** is what tells you the subagent
returned, exactly as the stage rule above says for `priest-lurker` and its
siblings. Write nothing in between. Do not `sleep` — a bare one is refused by the
harness and the refusal is itself a line in the transcript, which this same file
says four hundred lines up. There is nothing to sleep on.

**When it returns, read the run's own state — never the boundary's account of
itself.** The subagent's return is prose, and prose is what §2a forbids routing
on. One reading, with `bin/priest-gate`, taken by a subagent step.

**Point it at a path, not at a branch.** A run lives in its **own worktree** and
its state lives under that worktree, so `--repo <the clone you are standing in>
--run <branch>` resolves to a path that does not exist and returns **exit 3**,
which reads as *the run's state has gone*. That is a wrong answer on every
dispatch, not an edge case.

**Identify the run by what YOU observed, not by anything the boundary says.** This
is the same rule as the heading above, applied one step earlier: the subagent's
report is prose, and identity taken from it would be the boundary's account of
itself. So take a snapshot of the runs that exist **before** you spawn, and diff
after.

**The path is RECOMPUTED in each turn, never carried between them.** Its three
inputs are all re-derivable: `$id` from the `dispatch` event (or
`priest-dispatch`'s list), `$clone` from where you are standing, `$child` from the
`handing over` event. Write the expression out in both turns rather than assigning
it once — a variable holding the path is exactly as un-crossable as a variable
holding the list, and that mistake has now been made three times in this one step.

**Before the spawn** — a subagent step of its own, whose notification is what
lets you spawn the workflow's boundary (one step outstanding at a time):

<!-- subagent-step:begin snapshot returns=one-summary-line -->
*Subagent step `snapshot`.* Handed: `$id`, `$clone`, `$child`, the handover text
verbatim, and any record or answers the previous gate left for it. It runs those
first (the `record`, `debug-write` and `answers` regions above — the handover
text is filed under the slug `handover`), then:

```sh
[ -f "$(priest-dispatch --path "$id" --repo "$clone")/runs-before-$child" ] \
  || priest-run-list --json | jq -r '.[].branch' | sort \
     > "$(priest-dispatch --path "$id" --repo "$clone")/runs-before-$child"
```

Returns **one summary line**: `snapshot <child> written` or `snapshot <child>
kept`, plus any ` · note:` a record or debug write produced.
<!-- subagent-step:end -->

**After the notification** — a subagent step, handed `$id`, `$clone` and `$child`
re-derived, the path rebuilt:

<!-- subagent-step:begin discover returns=one-summary-line -->
*Subagent step `discover`.* Runs exactly this block, and returns **one summary
line** — the `GATE-EXIT <n>` it printed or the `ESCALATE:` line it wrote, verbatim
— and on exit `0` it continues straight into the `classify` region below within
the same step, so its line then carries the classification too.

```sh
snap="$(priest-dispatch --path "$id" --repo "$clone")/runs-before-$child"
[ -f "$snap" ] \
  || { printf 'ESCALATE: no pre-spawn snapshot at %s\n' "$snap" >&2; exit 1; }

new="$(priest-run-list --json \
       | jq -c --slurpfile b <(jq -R . "$snap" | jq -s .) \
           '[ .[] | select(.branch as $x | $b[0] | index($x) | not) ]')"

n="$(printf '%s' "$new" | jq 'length')"
case "$n" in
  1) : ;;
  0) printf 'ESCALATE: the boundary returned but produced no run\n' >&2; exit 1 ;;
  *) printf 'ESCALATE: %s new runs; the run is not identifiable\n' "$n" >&2
     printf '%s' "$new" | jq -r '.[].branch' >&2
     exit 1 ;;
esac

printf '%s' "$new" | jq -e '.[0].parse_ok' >/dev/null \
  || { printf "ESCALATE: the run's state is unreadable\n" >&2; exit 1; }

printf '%s\n' "$(printf '%s' "$new" | jq -r '.[0].branch')" \
  > "$(priest-dispatch --path "$id" --repo "$clone")/run-$child"

state="$(printf '%s' "$new" | jq -r '.[0].state_path')"
rc=0; priest-gate --state "$state" || rc=$?
printf 'GATE-EXIT %s\n' "$rc"
exit "$rc"
```
<!-- subagent-step:end -->

**The last two lines are the reading, and leaving them off made the block silent.**
`priest-gate`'s **exit code** is the whole contract — §2·0 routes all nine — and a
bare `|| rc=$?` captures it into a variable that nothing prints, so the block ends
with status 0 whatever the gate said. Everything that reaches you is then the
command's own prose line on stdout, which is exactly what §2a forbids routing on:
a `0` (at a gate), an `11` (finished) and a `12` (crashed) become indistinguishable
at the tool-call boundary, which is the failure the boundary exists to survive.
Gate B caught this after three review rounds had hardened everything about
*reaching* `priest-gate` and nothing about its answer getting back out.

**Four things about that, each of which was a defect in an earlier version of this
paragraph rather than a precaution someone thought of.**

- **`-$child`, not one shared file.** Phase 1 runs once **per child** of a split.
  A single `runs-before` would be stale for child 2, so the previous child's branch
  reads as new and you escalate *two runs* on an ordinary split.
- **`[ -f "$snap" ] ||`, so it is written once.** A resume re-enters Phase 1 after
  the spawn has already happened. Overwriting there would snapshot a list that
  already contains the run, leaving zero new rows — and you would escalate *the
  boundary produced no run* about a run that is sitting right there. The existing
  file is the correct one: it predates the spawn.
- **EVERY variable is re-derived, never remembered — including the path itself.**
  `$id`, `$clone` and `$child` are shell variables like any other and none survives
  the turn the spawn ends. The `open` step returned the id at Phase 0a and
  the `dispatch` event carries it; `--path` **dies** on an id it cannot resolve
  rather than returning something plausible.

  **That loudness does not survive `$( )`, which is why the snapshot is tested for
  existence.** Inside a command substitution the death is discarded and `$snap`
  becomes the bare `/runs-before-$child`. Then `jq -R . "$snap"` fails, `$b[0]` is
  null, **every** pre-existing run reads as new — and with exactly one run in the
  clone that is `n=1`, so the block would have driven a run the boundary never
  created. The `case` arms cannot see it: by the time they count, the count is
  already a lie. Round 2 measured it — `GATE-CALLED /s/new` with zero runs created
  — and it is the same finding as the empty arms arriving through a different door,
  which is why the check is on the *input* rather than on the count derived from it.

  **The trap here is subtler than it looks and was walked into twice.** Moving the
  snapshot's *contents* into a file does not help if the snapshot's *path* is still
  held in a variable assigned before the spawn — the second turn then dereferences
  an unset `$snap`, `jq -R . ""` yields nothing, every row reads as new, and the
  run escalates *"the boundary produced no run"* about a run that is sitting right
  there. A prose bullet naming only `$id` did not close it, because `$id` is not
  what the later block reads.
- **The snapshot is a file, and that is the whole point.** The first two attempts
  at this step held it in a shell variable and read it in the turn after the spawn,
  where shell state no longer exists. The approach was never wrong; its storage was.

**Each of the three failures above is an escalation, and the code is written so
they are reachable rather than only described.** No new row — the boundary returned
having produced no run at all, which is the silent truncation this shape exists to
survive. Two new rows — priest would be choosing which run to drive on a coin-flip.
`parse_ok` false — the run exists and cannot be read. Say which of the three it
was; they have different fixes. `state_path`, `worktree` and `branch` are the
fields you need: the first to read, the last two for the escalation payload and for
naming the run when you re-enter.

So mark it. Emit the `handing over` event — which child of how many, and its
title — then the **workflow rule**: one line saying that everything below it
until the next `priest ·` line is the workflow's own output, not yours. A reader
who cannot tell whose voice they are in cannot tell a gate you are standing at
from a question the run is asking, and those have different answers. **The rule
still earns its place behind the boundary**: the run's output is smaller now, not
absent — what it writes at a gate is what you forward.

At `normal`, the `handing over` line also names the bundle path and how many
acceptance criteria travelled with the child. The handover **text** is not
printed at any level: the debug store captures it verbatim when `debug` is on,
and a transcript copy of what the workflow is about to restate is the kind of
duplication this contract exists to remove.

*Debug store:* the `snapshot` step files the handover text exactly as you pass it
to the workflow, under the slug `handover`; once the run has a worktree, the next
step records the `trace` and `context` debug links as the debug-store section
describes.

Do not pre-plan the task yourself, do not rewrite the description, and do not
pass hints about what you think the plan should be. The workflow's own Phase 1 is
the contract — corrupting its input to make your later judging easier defeats the
point of a second opinion.

**Hand over the context bundle when `priest-lurker` produced one.** Name its path in the
handover so the workflow's own Phase 1 can read it, and say plainly that it is a
bundle: the workflow's reconnaissance defers to it for the *task-side* reading —
the ticket, the thread, the page, the history — and still does the *code-side*
reading itself. That is the seam `skills/priest-lurker/SKILL.md` sets out, and the reason
`priest-lurker` runs by default at all: without the handover, both components read the
same ticket, and nothing records which reading the plan was built on.

**This is V4's route, and it costs exactly what R52 says it costs.**
[`docs/VISION.md`](../../docs/VISION.md) V4 decides that `priest` *should* hand a
run what earlier runs recorded; **R52** prices it — **a plan whose input `priest`
seeded is a plan `priest` may not judge** until the seeded-plan class is
licensed on measured agreement, and none is today. Until then it escalates at 2e
instead of being judged. That is the one-way-tightening shape **R27** and the judge-downgrade rule
already use, so it is safe under miscalibration: until that licence, seeding can only *remove*
priest's authority over the resulting plan, never add to it.

So handing over a bundle is not free, and the price is paid in the same breath as
the benefit: **record whether this run was seeded** — `priest-dispatch` derives
it from the bundle's findings when the lurker stage is recorded — and at 2e escalate its plan gate
rather than judging it. §2e's first question — *is this a plan you may judge at
all* — now has a second way to answer no.

**Two things this does not license.**

1. **Prior art still travels the R45 route.** What earlier *runs* recorded reaches
   a run through the plugin's own Phase 1, reading the plugin's own directory, or
   through the human — never through this handover, and nothing in this protocol
   reads the findings store. `tests/prior-art.test.sh` (deleted) held that as a sweep over
   this file until it was deleted, and nothing enforces it now. The guard was tripped
   by *naming* the reader here at all, not only by calling it — which is why this
   paragraph still does not name it. R45's subject is
   the findings corpus; a priest-lurker bundle is a different artifact with a different
   provenance discipline, and conflating them would spend R45's guard on something
   it was not built for.
2. **Your own judgment never rides along.** Do not pre-plan the task, do not
   rewrite the description, and do not pass hints about what you think the plan
   should be. V4 is about the *corpus and the bundle* — claims with provenance,
   which a reader can check and withdraw. No version of it licenses passing your
   own view, because that is the thing you would later be judging.

The bundle's `inferred` findings are not fact and do not become fact by being
handed over; the workflow is told to treat them as assumptions. And the bundle
is never transmitted, is never committed, and does not travel further than
the run it was gathered for.

**One thing you must not silence:** the workflow's own clarifying questions go to
the **user**, not to you. They are surfaced in this session; let them be answered
by the person. This is non-negotiable #2 in its most common form.

**Behind the boundary that rule needs a mechanism, and the mechanism is weaker on
one of its two branches. Say so rather than let the sentence stand alone.** The
workflow cannot ask you or anyone; it stops, and the stop lands in state:

| branch | surface | what the human gets |
|---|---|---|
| the questions were **forwarded** as a comment | `clarify-forwarded` | the questions themselves — they are in the evidence |
| an **approved** run still holds an unanswered answer-here bucket | `clarify-forwarded`, `kind: "answer-here"` | the questions, in `asked_questions` — `questions` is empty on this row |
| the questions were to be **answered here** | `phase1-preapproval` | the questions, from `clarify_asked` in state — `asked_questions` in the evidence |

All three escalate **while the run is not done**, so the run halts and a human is
paged — the last comes through the classifier's fail-closed arm (*"a Phase-1
human surface that is not provably plan approval — assume the clarify Asked
bucket"*), so it holds even when priest cannot see what was asked. **A run
already at `phase: "done"` does not escalate on an unanswered answer-here
bucket**: it routes `terminal`/`none`, with `clarify_asked_unanswered: true` and
the questions in that row's evidence — report them in the final analysis as an
open item. Same precedent as the INCONCLUSIVE-AC stop: there is no gate left to
answer on a finished run, and nothing clears the bucket after approval.

**What degrades is the prompt, not the stop — and only on a run that wrote no
`clarify_asked`.** The workflow writes the bucket to state before it asks, so
the reading's `asked_questions` carries the text; forward those verbatim. A run
from before that field, or one whose bucket is unreadable (`asked_type` names
why), leaves the list empty: the person is told the run is asking something
and not told what. Then **forward the subagent's own returned text with the
escalation** — that is where the question
actually is, and it is §2d's *forward, do not re-author* applied to a new source.
Where even that is empty, say plainly that the question text did not survive the
boundary and name the run to open. Never reconstruct what you think was asked.

**After the spawn your turn ends. When the notification arrives, go to Phase 2
and take the one reading** — do not write a waiting line, and do not poll. The workflow will stop at documented gates
(plan-approval, merge-gate, etc.); priest reads which one from `bin/priest-gate`,
answers what policy permits, escalates what it must, and **re-enters the boundary
by spawning a fresh subagent that runs the plugin's own no-args resume** carrying
the directive. That re-entry is the plugin's own documented resume path — the one
a human uses by hand — so nothing here asks the plugin to learn that a dispatcher
exists. **AP3 holds because the mechanism is priest's on every side.**

## Phase 2 — Stand at the yield points

This is the loop. After every point where the workflow stops:

### 2·0. Read the run, and route what you read

Behind the boundary the run does not hand you control when it stops — it simply
stops. `bin/priest-gate` is how you find out, and its **exit code is the reading**.
All nine are routed here; a code with no route is a run priest is guessing about.

**You read this ONCE, after the notification — so `10` does not mean what it means
to a poller.** `priest-gate`'s exit `10` says *the run believes it is mid-turn*.
Inside a polling loop that means keep waiting. Here the boundary has **already
returned**, so nothing is executing this run any more, and a run that still
believes it is mid-turn while its only executor has exited **is the truncation**.
The notification is the discriminator `crash_stale_sec` was standing in for, and
it is a better one: exit `12` needs ten minutes of quiet before it can fire, and
you are not waiting ten minutes.

| exit | meaning | what you do |
|---|---|---|
| `0` | at a human gate | 2a–2e below, on the surface it names |
| `11` | finished | the run is done → Phase 3. **Do not re-enter** |
| `10` | the run thinks it is still going — **and the boundary has returned** | **the truncation.** Treat it as 2c's `crash` class: resume it, under 2c's existing cap of **twice**, then park. Do not report it as finished |
| `12` | crashed, and quiet long enough to say so without the notification | same as `10` — 2c's `crash` class. Reachable when you read a run you did not just spawn (a resume, an attach) |
| `14` | **parked** — stopped, blocks nobody | stop; tell the user it is parked and why. **Summon no one** |
| `13` | indeterminate — the classifier declined to name a surface | **escalate.** Never re-enter on a verdict nobody made |
| `2` | `STATE.json` present but unreadable | **escalate.** An unreadable run is not a finished one |
| `3` | no `STATE.json` at that path | **escalate** — the run's state has gone |
| `1` | usage or dependency error | **escalate.** Priest's own bug, not the run's |

**It assumes ONE boundary in flight, and Phase 1 step 6 now guarantees it.** That
guarantee is the whole basis of this reading, so it is worth saying what breaks
without it: with two boundaries open, a notification proves only that *some*
subagent returned, not that the one executing **this** run has, and reading `10`
as truncation would spawn a second executor onto a `STATE.json` a first is still
writing.

**An earlier version of this paragraph said the snapshot resolved that, and it
did not.** It argued that the snapshot identifying the run is per child, so you
already know which branch this notification's subagent was driving — but in a
wave both snapshots are taken before either spawn, so neither can attribute
either new branch, and discovery escalates before any of this is reached. Gate B
found the claim false. The fix was to stop permitting the wave rather than to
keep arguing about it, which is why step 6 now dispatches one boundary at a time.

So: **pair the notification to the run before you act on a `10`.** With one
boundary in flight — now the only case — the returned boundary is this run's and
the two readings are the same. If you ever cannot say that a returned boundary was
*this* run's, `10` means **still running** and you wait for the notification that
is.

**That `10` row is the whole safety argument, so it is worth saying why it is not
a poll.** Phase 0c's hazard is a stop that looks like finishing. If `10` meant
*keep waiting* here, the protocol would have no reading that distinguishes a
truncated run from a working one — it would simply wait, and the run would never
resume. Reading it as truncation is what makes the boundary survivable, and it
costs nothing: a run that genuinely stopped at a gate reads `0`, and a run that
finished reads `11`.

**`0` is not one action.** It means *a human surface*, and which one decides
everything — that is 2b's classification and then **2c's routing table, which is
the one authority and is not repeated here**. Two of 2c's outcomes never arrive
with exit `0` at all: `priest-gate` gives `park` its own code (`14`) and `none`
reaches you as `10` or `11`, so those rows are read through the codes above
instead.

What the boundary adds to 2c is exactly one column — whether you go back in:

| after 2c has routed it… | re-enter the boundary? |
|---|---|
| `answer`, `policy`, `judge`, `escalate` | **yes**, once you hold the answer |
| anything that ends the run, or blocks nobody | **no** |

**Re-entry is a fresh subagent running the plugin's own no-args resume**, carrying
the directive 2f describes and **naming the run** — the `branch` from the
enumerator row — because a bare no-args resume on a clone holding two open runs
picks one of them. Not a message to the old subagent: a run's durability lives in
`STATE.json`, not in a conversation, which is the plugin's own design, so
re-entering through the path a human uses by hand costs a re-read and buys a
mechanism that is exercised every day. **It also keeps AP3 clean**: nothing here
asks the plugin to know a dispatcher exists.

**On every reading after the first, the run is named rather than discovered.**
The before/after diff in Phase 1 answers *which run did the boundary create*, and
that question has an answer exactly once: after a re-entry no run is new, so the
same block would yield `n=0` and escalate *the boundary produced no run* about the
run priest has just resumed. Re-entry already names the branch, so the second and
later readings ask the enumerator for that branch instead, in a subagent step:

<!-- subagent-step:begin reread returns=one-summary-line -->
*Subagent step `reread`.* Handed: `$id`, `$clone`, `$child`, and the record,
directive and debug text the previous gate left for it, which it runs first. Then
exactly this block; it returns **one summary line** — the `GATE-EXIT <n>` it
printed or the `ESCALATE:` line it wrote, verbatim — and on exit `0` it continues
straight into the `classify` region below within the same step.

When handed `progress=line`, it also runs `priest-progress --repo "$clone"
--line` after the block, and with `progress=block` the same command without
`--line` (block is its default form). What that printed is its **hand-on
payload**: the progress row §2g emits, which you print verbatim at every
verbosity.

```sh
ref="$(priest-dispatch --path "$id" --repo "$clone")/run-$child"
[ -f "$ref" ] \
  || { printf 'ESCALATE: no recorded run for %s\n' "$child" >&2; exit 1; }
branch="$(cat "$ref")"

rows="$(priest-run-list --json \
        | jq -c --arg br "$branch" '[ .[] | select(.branch == $br) ]')"

case "$(printf '%s' "$rows" | jq 'length')" in
  1) : ;;
  0) printf 'ESCALATE: run %s is no longer enumerated\n' "$branch" >&2; exit 1 ;;
  *) printf 'ESCALATE: %s enumerates more than once\n' "$branch" >&2; exit 1 ;;
esac

printf '%s' "$rows" | jq -e '.[0].parse_ok' >/dev/null \
  || { printf "ESCALATE: %s has unreadable state\n" "$branch" >&2; exit 1; }

state="$(printf '%s' "$rows" | jq -r '.[0].state_path')"
rc=0; priest-gate --state "$state" || rc=$?
printf 'GATE-EXIT %s\n' "$rc"
exit "$rc"
```
<!-- subagent-step:end -->

**`$branch` is READ, not remembered, and that is why Phase 1 writes it down.**
It was the one input with no durable source: `$id`, `$clone` and `$child` all come
from an event or from where you stand, but the branch does not exist until the
boundary creates it, so the only place it had been named was the previous turn —
which is precisely the shape this run killed three times and now guards
mechanically. Phase 1 records it beside the snapshot, by the same three inputs, and
every later turn reads it back. Round 3 found this; nothing caught it, because the
cross-turn guard reads Phase 1's blocks and this one is outside them.

**The two checks around it are Phase 1's, for the same reasons.** A branch can
enumerate twice — `bin/priest-run-list` dedups by absolute path, so a main-tree
residual and the branch's own worktree both produce a row — and a bare `-n` test
passes on a two-line value, which would hand `priest-gate` a newline-joined path.
That path does fail safe downstream (exit `3`, escalate), but it reports *the run's
state has gone* when the truth is *the run is ambiguous*, and a wrong diagnosis is
what sends a human looking in the wrong place. **This was missing, and
the omission was not cosmetic:** the re-entry path is the common one, since every
answered gate goes back through it, so a protocol that only worked on the first
reading would have escalated on the second gate of every run. Round 2 found it.

**Write nothing between the spawn and the notification.** The `handing over` line
already said the run had started; a waiting line is the heartbeat the vocabulary
deliberately omits, and a `sleep` is refused by the harness anyway.

### 2a. Read structured state, never prose

Read the workflow's state file. Route on its fields — `expected_next_action`, the
gate flags, the iteration counters, the decision ledger. **Never** infer why a run
stopped from the transcript, a status message, or a summary you just read. Prose is
for the escalation payload; fields are for the routing.

### 2b. Classify

The classifier runs inside the step that took the reading — `discover` or
`reread` continues into it on exit `0`. You never run it.

<!-- subagent-step:begin classify returns=one-summary-line -->
*The classify commands — the tail of `discover` or `reread` on a gate exit of `0`.*
The step runs the adapter's classifier over the state:

```bash
jq --argjson cap <tier-cap> --argjson age_sec <state-file-age> \
   --argjson stale_sec 600 -f lib/classify.jq <state-file>
```

`bin/priest-shadow --repo <clone> --json` does the whole thing —
enumerate, resolve the tier cap from the plugin's own budget lib, stat the state
file, classify — and is the easier path. Use it.

It returns `{ surface, outcome, reason, evidence }`. **Route on `surface`.** Never
on a confidence number, and never on your own read of the situation over the
classifier's — if you disagree with the classifier, that is a finding to report,
not a licence to override it silently.

*Debug store:* the step files the classifier's JSON for this yield point,
unedited, under the slug `classify`. When the outcome is `policy`, it also reads
the standing answer — `priest-policy get <key> --repo <clone>` — and reports its
value, or its non-zero exit, in the line.

It returns **one summary line** — `GATE-EXIT 0 · surface=<…> outcome=<…>`, plus
` · policy <key>=<value>` on a `policy` outcome, and ` · seeded=<yes|no>` on a
`plan-approval` surface, read from `priest-dispatch --show <id> --repo <clone>`
(§2e) — and, on `escalate`, a floor payload:
the classifier's `reason` and `evidence`, and the workflow's own written account
of why it stopped, verbatim, which is what 2d forwards.
<!-- subagent-step:end -->

### 2c. Route

| `outcome` | What you do |
|---|---|
| `answer` | Resume the run with the decision. Apply the caps below. |
| `escalate` | Stop and ask the **user**, with the payload from 2d. |
| `park` | Stop this run, block nobody, tell the user it is parked and why. |
| `policy` | The standing answer arrived in the step's line. Act on it. If it is `ask`, the Phase 0b prompt already collected the answer — use that. Only escalate if it was never asked (a `per-run` value, or a key that became relevant mid-run). |
| `judge` | Phase 2e — the plan gate. |
| `none` | Not a decision (finished, or a turn still in flight). Keep waiting. |

**Every answer here is recorded by the next subagent step.** An `answer` you
give, a `policy` you apply, or the human's reply to an escalation travels verbatim
in the directive, and the `reread` step after the re-entry files it; a `park`
re-enters nothing and has nothing of priest's to record. You write nothing yourself.

**Emit `stopped at <surface>` before you act on the route** — the classifier's
`surface`, and which of the six outcomes above you took. One line, and the
evidence stays out of it: on `escalate` the evidence belongs in the 2d payload,
and nowhere else. Emitting it *before* the payload is what keeps 2d's rule
intact, since the ask must still be the last thing on screen.

At `normal`, the classifier's `reason` and `evidence` print with it on `answer`,
`park` and `policy` — and **never on `escalate`**, where 2d's payload already
carries them. Printing both would put the fuller copy above the ask and leave
the human comparing two accounts of one stop.

**On a landing surface — `merge-gate` or `push-prompt` — run 2h first.** The final
review is an input to how you answer them, not something that happens afterwards.
Then run `priest-prowler` for that child (`references/stage-prowler.md`) before
acting on the surface — its **local** rung at the child's first landing surface,
or its first after a directed fix, and its **preview** rung at the first stop the
run reaches after the push. A reopen it returns escalates first.

**Caps, counted across the whole run — the classifier emits the class default and
cannot count:**

- `crash` → resume at most **twice**, then park. A third crash is a real problem,
  not a flake.
- `loop-budget-ack` → grant at most **once**, then park.
- `gate-b-self-inflicted`, `convergence` → park immediately. Never grant "one more
  round" — two rounds finding defects inside the previous round's fixes means
  simplify or descope, never harden harder.

**Before acting on any park class, read the loop-budget reason field.** A run a
human already granted a bounded continuation on is not a run to park on the next
pass.

**Those caps are constants in this document, not settings** — and knowing which is
which matters when someone asks to change one. They are counted across a whole run,
which is why the classifier cannot hold them: it emits the class default and says
so. Nothing in `priest-config` reads them. The plugin's own fix-loop cap is the
same shape from the other side — a constant in its loop-budget library, per effort
tier, with no key behind it either.

Neither absence is a commitment; both are simply unparameterised, which
[`docs/SETTINGS.md`](../../docs/SETTINGS.md) now separates from the absences that
*are* commitments (the merge gate, the clarify bucket, an unresolved inconclusive
AC, a destructive-op confirmation, `priest-ripper`'s split gate). If you are asked to make
a cap configurable, that is a real candidate; if you are asked to make a gate
configurable, it is not.

**The push prompt is a `policy` surface, and the common one.** `priest-policy get
push --repo <clone>` returns one of:

| | |
|---|---|
| `ask` | the default — answered in the Phase 0b prompt, not here. Escalate only if it was never asked. |
| `hold` | commit locally, push nothing, say so |
| `push` | push the branch, open no PR |
| `push-and-pr` | push and open the PR |
| **a non-zero exit** | the key resolved to a value outside its vocabulary, which `set` refuses and a hand-edited settings file or a `PRIEST_POLICY_*` variable can still produce. **Escalate.** Do not fall back to `ask`: an unreadable answer is not an unasked question, and the value that reached the file is exactly what a human needs to see. |

Opening a PR is reversible, so it is policy-able. **Merging is not, so the merge
gate has no policy key and never will** (non-negotiable #1). That reversibility is
also why `push-and-pr` is the **built-in**: this is the one gate key whose default
acts rather than asks, so a run that reaches this surface with nobody watching
lands its work where a human can read it instead of stopping short of the point
where the work becomes reviewable at all. A user who wants the stop back has one
command, and it is worth naming when they are overriding it per run: `priest-policy`
set `push` to `ask` — globally, or with `--repo` for just that repo. It is theirs
to type; you name it and run nothing.

### 2d. Escalate so it can be answered from a phone

The workflow has already written why it stopped, what state it is in, and one or
two suggested moves. **Forward that** — do not re-author it. Add exactly three
things:

- your **recommendation**, and the reasoning in one or two lines
- the **evidence** you used: which gate, which AC, which pass, which counter
- what happens on each option

An escalation that requires opening the repo to answer is a bug in the escalation,
not a hard question. The payload is the reading step's, forwarded verbatim; the
human's answer is recorded by the next subagent step, never by you.

#### Mark the escalation, and its answer

Every escalation this phase raises passes through this section — 2c's `escalate`
row, 2·0's escalating exit codes, every escalation 2e raises (the exception rule, a
seeded run, and each of the plan judge's escalating verdicts), a `policy` key that
was never asked, and a policy value that does not read. Write the start mark **before** the payload,
never after it, because the question must stay the last thing on screen:

```bash
priest-metrics mark --run <id> --step escalate --edge start >/dev/null 2>&1 || true
```

When the human's answer to that escalation arrives, the end mark is the **first**
thing you do with it, whatever the answer is — before 2f's directive and the
re-entry, or before the park or stop the answer asks for:

```bash
priest-metrics mark --run <id> --step escalate --edge end >/dev/null 2>&1 || true
```

#### Capture the would-be answer, and then the human's

Beside the start mark, and like it **before** the payload, record what you would
have answered — the verdict you formed (your own read on an exception, a seeded
run's plan, or any other escalating surface; the judge's verdict when one ran):

```bash
priest-capture would-be --run "<branch>" --surface "<surface>" --class <earnable|floor> --answer - >/dev/null 2>&1 <<'PRIEST_ANSWER' || true
<would-be answer>
PRIEST_ANSWER
```

When the human's answer arrives, right after the end mark:

```bash
priest-capture human --run "<branch>" --surface "<surface>" --answer - >/dev/null 2>&1 <<'PRIEST_ANSWER' || true
<human answer>
PRIEST_ANSWER
```

The answer goes on stdin through a **quoted** heredoc, never into a
double-quoted argument: a human's answer is free text, and one holding `"`, `$`,
a backtick or `$(...)` would otherwise break the command or be expanded, and the
`|| true` would swallow the failure silently. Paste the answer verbatim between
the markers; only a line that is exactly `PRIEST_ANSWER` cannot be carried.

The second call joins the first into one local row — `{run, surface, class,
would_be, human, would_be_at, at}` — in `(claude)/priest/decisions.jsonl`,
outside every clone. That is **capture only**: nothing reads the store to answer
a gate, no rate is computed from it, and no class is promoted by it. It exists so
that one day a class *can* be licensed on measured agreement (ROADMAP A0-A4), and
without it none ever could.

`<surface>` is the classifier's `surface`, verbatim. `--class` names the owner's
bucket for that surface: **`floor`** for the ones that always ask — the merge
gate, a non-empty clarify Asked bucket, an unresolved INCONCLUSIVE AC, a
destructive-op confirmation, an emissary post, a multi-child split — and
**`earnable`** for the rest, which includes suggestions, the approach-selection
fold and a one-task pass-through split. Floor surfaces are captured too: the
row is data, never a licence. `<branch>` is the run's branch — the one the reading
step read from `run-<child>` under the dispatch path, re-read in the turn the
capture is written like `<id>` — because it is the key `priest-inquest` finds the
run's `STATE.json` by.

A mark or capture that cannot be written never blocks, delays or alters the escalation or the
resume. That is the trade `priest-dispatch --stage-done` makes: losing a timing
row costs a figure, and failing the transition would cost the run.

`<id>` is the dispatch id, re-read in the turn the mark is written — from the
`dispatch` event line, or on a dispatch `/priest-resume` re-entered, from the
dispatch it re-entered. It is never a remembered `$id`: the answer arrives in a
later turn, where that variable is empty, and an empty `--run` is refused by a
command whose refusal the suffix above swallows.

An answer is a reply that decides the escalation — it picks an option, or tells
you to stop or park. A follow-up question about the options is not an answer, and
the span stays open. A re-surfaced ask (below) is the same escalation asked again,
so it writes no new start; only a new escalation does.

`priest-metrics report` pairs the two into one `escalate` span — how long the run
waited on a human — and counts the starts as `escalations`.

Known limits, each left as it is here:

- Phase 0 and Phase 1 escalations are not marked; only this phase's stops are.
- An escalation nobody answers — 2·0's shell `ESCALATE` arms included — stays an
  unpaired start, which the report shows as unpaired rather than closing it.
- A resumed dispatch that re-surfaces the same gate writes a second start, and the
  first stays unpaired.
- Two escalations open at once under one dispatch id may pair crosswise; the count
  stays exact.

#### The ask goes last, and nothing goes after it

**Order every escalation so the question is the final thing on screen** — context
first, then the evidence, then the options, then the question. This applies to
every human surface `priest` stands at, and the two that matter most are the two
with the most context in front of them: the **merge gate** and the **plan gate**.

The reason is mechanical rather than aesthetic. The surrounding output — a
subagent's completion notice, a teammate line, a verdict block — lands *after*
whatever `priest` wrote, so an ask placed in the middle of a long report is an ask
the human has to scroll back up to find. A gate nobody can see is a gate nobody
answers, and the failure mode of an unanswered gate is a run that looks stalled
for a reason nobody can name.

Three rules that follow from it:

- **Do not append anything after the question.** No sign-off line, no "the gate is
  still waiting on you", no restatement of a verdict already in the payload. If it
  was worth saying it belonged above the question; if it was not, it is noise
  standing between the human and the thing they must answer.
- **Finish every background pass before you surface the gate.** 2h already says the
  final review is an input to a landing surface, not something that happens
  afterwards — this is the presentational half of the same rule. A subagent still in
  flight when the payload is written will announce itself underneath it and push the
  ask off the screen. With one step outstanding at a time none can be; a verdict
  such as 2h's arrives as its own step's payload, and you place it above the
  question beside the reading step's payload, editing neither.
- **If something lands after the question anyway, re-surface the ask** — one line of
  what changed, then the same question again, in a new message. Never a comment
  *about* the still-open gate; the gate is answered by being asked, not by being
  mentioned.

### 2e. The plan gate — the exception rule first, then judge in a separate context

#### First: is this a plan you may judge at all?

Whatever the route, the outcome of this gate — a judge's verdict you act on, or
the human's answer to an escalated plan — is recorded by the next subagent step:
it travels in the directive, and the `reread` after the re-entry files it.

The classifier answers this before any judge is spawned, and it is not a
formality — it is the difference between a dispatcher and a pass-through.

| surface | what it means |
|---|---|
| `plan-approval` | trips no exception clause. Yours to judge — **unless you seeded this run**, below. |
| `plan-approval-exception` | **escalate.** Do not spawn a judge, do not resume. |

**Before the clauses: did you seed this run's input? (R52.)** If the dispatch
records this run as **seeded** — `priest-dispatch --show` prints `seeded   : yes`,
from `stages.lurker.seeded.value` — **escalate this gate and do not judge it**,
whatever `classify.jq` returned. Handing over a bundle is not by itself seeding:
`priest-dispatch` marks the run seeded only when some finding came from a source
kind that is not internal (anything but `git`, `file`, `prior-art`), and records
those findings as the basis. A bundle of only this repo's history and docs is
priest's own reading of what the workflow could read itself, and leaves the plan
judgeable. A record with a bundle and no flag predates it and reads as seeded. Say why in the escalation — that priest supplied part of
the input the plan was written from, so its second opinion is not second.

This is a **precondition, not a clause.** It is answered from priest's own record
of what it handed over — `priest-dispatch`'s show form prints the recorded flag
and its basis, and the reading step returns it as ` · seeded=<yes|no>` — and not from anything the run wrote, which is why it does not live in `lib/classify.jq`
with the clauses that read run state. `RULES.md` places it here for that reason.

It is also **one-way**, like every other rule at this gate: seeding can only turn a
judgeable plan into an escalation. It never turns an escalation into a judgeable
plan, so nothing about it is unsafe under miscalibration.

**It is not a park.** The plan gate blocks a run and a human can answer it now;
declining to answer would be `park`, and this is not that (design principle:
`escalate` ≠ `park`). Log the would-be decision first, exactly as 2f requires —
`priest-capture would-be` (§2d) before the escalation is written. The human's
answer is still the label, and a seeded run is precisely the population whose
agreement rate is worth measuring separately.

The clauses live in the adapter (`lib/classify.jq`), each reading a
value **the run wrote** — a declared risk disclaimer, a risk score at or over the
run's own merge-gate threshold, the heaviest tier. Never a confidence number and
never the judge's own verdict: DESIGN §101 forbids the first from promoting an
escalate, and DESIGN §48 forbids the second from standing in for a human.

`evidence.exception_clauses` names **which clause** fired, and it is deliberately
coarse: `risk-disclaimer-declared`, `risk-at-or-over-merge-gate-threshold`,
`tier-heavy`. Carry those names verbatim.

**But the clause name is not the sentence a human can answer.** "This plan
declares an external-integration risk" is answerable from a phone;
`risk-disclaimer-declared` is barely better than "priest escalated". The
dimension names live in **`evidence.disclaimer`**, alongside the rung the read
landed on:

```
{ rung: 1..4, declared: bool,
  dimensions:         [ canonical names the run declared ],
  unknown_dimensions: [ names the alias table could not resolve ] }
```

The ladder itself has five rungs, but only **1-4** can appear here: the object is
attached inside the `plan_assembled` branch, and `plan_assembled` requires a
`define-disclaimer` entry to exist — which is precisely what rung 5 means the
absence of. A run with no entry surfaces as `phase1-preapproval` and carries no
`disclaimer` object at all.

**Branch on `rung`, not on whether the arrays are empty.** Both arrays are built
from `dimensions[]` alone, so at rungs 2 and 3 they are empty *by construction* —
there was no list to normalise. Conditioning the payload on "is
`unknown_dimensions` non-empty" therefore says nothing at exactly the rungs that
need saying: **6 of 60** runs on the frozen corpus — 1 at rung 2, 5 at rung 3 —
and those 5 are the whole population this ladder made readable, **2 of which it
also newly escalates** (`001`, `048`; the other 3 were already reaching a human by
another route). Readable and newly-escalated are different counts, and the
smaller one is the honest headline: [`docs/BLIND-SPOTS.md`](../../docs/BLIND-SPOTS.md) §1.

| rung | what to put in front of the human |
|---|---|
| **1** | the names: quote `dimensions`. If `unknown_dimensions` is also non-empty, name those too — the run declared something `priest` could not resolve, and that is worth its own sentence. |
| **2**, **3** | **"the run declared a risk and did not say which."** No dimension name exists to quote. This is **R36**'s case, it is a *different* escalation from a named one, and it must not be reported as though nothing was declared. |
| **4** | this clause did not fire. Another one still might — check `exception_clauses` for `risk-at-or-over-merge-gate-threshold` or `tier-heavy`. |

`declared` is the field that separates "escalating with nothing to name" from
"not escalating", and it is the one to trust: `rung` alone does **not** identify
the shape the run wrote, because rung 4 is reached both by an explicit
`not-required` and by an entry that declared nothing at all.

Both objects ride **both** routes — a judged plan carries `evidence.disclaimer`
as well, so a later reader can see what was decomposed on the plans nobody was
asked about. The readability of this field, and what it still cannot see, is
published in [`docs/BLIND-SPOTS.md`](../../docs/BLIND-SPOTS.md) §1-§3.

**The rule only ever tightens** (**R27**). Nothing here turns an escalation into a
judgeable plan, which is why it is safe under miscalibration in the same way the
design check in `references/plan-gate-judge.md` is.

#### The order of operations, and why it is a precondition rather than advice

```
1. classify   →  lib/classify.jq, giving `surface` + evidence
2. log        →  priest-capture would-be (§2d), your would-be answer
3. then       →  judge (plan-approval)  |  escalate (plan-approval-exception)
```

The log step sits between them because a gate you have already left cannot be
logged blind: once the human has answered, a verdict formed afterwards is not the
would-be answer any more. On the judged route the judge's verdict is the
would-be answer, and it is captured only if the gate then escalates.

**Forming a verdict at an exception still does not license you to judge.** The
escalate verdict is what you *would* have decided had you been permitted to —
which on this surface is **your own read**, reached without spawning anything. A
judge's `approve` carried into an escalation payload is exactly the substitution
DESIGN §48 forbids, and it does not stop being that because a human answered
afterwards.

#### Then: judge it in a separate context — and check the design

**MANDATORY READ when the plan is yours to judge** — `plan-approval`, and you did not seed the run: [`references/plan-gate-judge.md`](references/plan-gate-judge.md). It carries the hard requirement that a **subagent** judges the plan and you do not, what the judge is handed, the three-way verdict, and the design check (`conforms` / `contradicts` / `not-assessable`), whose `contradicts` escalates whatever the verdict said, and the value check: the judge's brief carries `priest-dispatch --value-line` verbatim, and a second subagent step, `value-cite`, checks the judge's cited AC row against the plan's files and returns the line you route on. On an escalated plan, do not read it: nothing in it applies.

### 2f. Carry every decision you made into the run

For each decision you took in the human's place, append it to the run's own
record — for `priest-crusher`, `state.assumptions[]` with kind
`dispatcher-<surface>` — **by including it in the directive you resume the run
with.** Never write the state file yourself (non-negotiable #3).

**And log the would-be decision before escalating.** Every escalation records
priest's would-be answer with `priest-capture would-be` before the payload is
written, and the human's answer with `priest-capture human` when it arrives
(§2d). That is the would-be-decision log, restored as capture only.

What it does and does not change, stated plainly:

- **There is a would-be-decision log again**, one local row per escalation in
  `(claude)/priest/decisions.jsonl`. The earlier ledger, and the commands that
  read it to publish agreement rates, buy coverage and license the third mode,
  stay retired.
- **There is still no agreement rate, no coverage and no licence.** Priest
  answers exactly the surfaces policy already permits and escalates the rest.
  The capture is what a future promotion would be measured from; nothing
  promotes on it now.
- **`assumptions[]` is still the only place a decision made in a human's place
  is visible** to the human at the merge gate. The capture records escalations —
  gates a human answered — not decisions priest took, so losing an
  `assumptions[]` entry still loses the decision entirely.

*Debug store:* every resume directive is filed verbatim, under the slug
`directive`, by the next subagent step — the `reread` that follows the re-entry —
which is handed the same bytes you resumed the run with. It is filed after the
resume rather than before it, because no step runs between a gate answer and the
re-entry; the text is identical either way.

### 2f-bis. The third mode — retired

Priest could act on a run that had **not** stopped, under a licence earned per
surface class from measured agreement. The licence came from the decision corpus;
with no corpus there is no licence, and a mode that could only ever run
`--force` is not a mode, it is a bypass. Priest supervises stops and does not
intervene between them.


### 2g. Repeat

Back to 2a until the run is terminal, parked, or escalated. An escalation blocks
**one run**, never the queue.

**Emit the progress row when you come back from a long pass** — a phase that ran
without yielding, a subagent you waited on — and whenever the user asks where the
run stands. It is whatever `priest-progress`'s line form printed — run by the
`reread` step when you hand it `progress=line`, and returned as its payload —
forwarded: the row
already carries the phase, its position in the ladder, the loop counts and the
bar, and it withholds the bar with a named reason rather than drawing 0% when the
clock cannot be believed. Recomputing any of that into a sentence would replace a
reading with a narration, which is the one thing the contract forbids.

Do not emit it every time round the loop. A row per iteration is a progress
display that scrolls the gate off the screen, which is the failure this contract
exists to prevent.

At `normal`, hand the step `progress=block` for `priest-progress`'s **block** form instead of its line — the
same command, its other mode, so this level costs nothing to implement and
carries the ladder and the withheld-bar reason in full.

### 2h. The final review — before the work becomes shared

`GOALS.md` §D, **G7**. The one pass that reads the work itself rather than the
run's claims about it. Every other thing `priest` does asks *did the gates pass*;
this asks *is this the work that was asked for*.

**When — once per run**, at the first of these to happen:

- the `merge-gate` surface
- the `push-prompt` surface
- the run reaching a terminal state with neither having fired

Not "before the merge gate", which is what GOALS originally said. A `supervised` +
`pr` run under the risk threshold never has one — `gates.merge.required` stays
`false` — and its only human stop is the push prompt, which a standing `push`
policy answers with no person present. The trigger is **the last point before the
work leaves the worktree**, whichever surface that turns out to be. If it already
ran for this run, reuse the result; do not review twice.

**What it reads — four inputs, and the first is the one the plugin's own review
never saw.** The reviewer is itself the subagent step: you hand it the task text
verbatim, the worktree, `state.base` and the dispatch id, and it gathers the rest
read-only.

<!-- subagent-step:begin final-review returns=one-summary-line -->
*Subagent step `final-review`* — the reviewer. It files its own brief under the
slug `review-brief` before reviewing, and its answer under `review-answer` after,
through the `debug-write` region. It returns **one summary line** — the verdict
in a sentence — and, as its **floor payload**, the review in plain language and
the three-field block below, which you carry into the escalation or the handover
verbatim, unedited. Its inputs:

1. The user's original task text, **verbatim** (**R14**). Never your summary of
   it — a summary launders the ask through the thing being judged.
2. The diff, read exactly the way the gates hashed it, so the reviewer and
   `reviewed_diff_sha` are looking at the same bytes:
   ```bash
   git -C <worktree> diff --no-color --no-ext-diff --no-textconv --no-renames \
       --diff-algorithm=myers --src-prefix=a/ --dst-prefix=b/ <state.base>
   ```
   Read-only. Never `git add`, never a stash, never a checkout — non-negotiable #3
   covers reads that mutate the index just as much as edits.
3. What was deferred: `gates.code_review.deferred[]`, `followups[]`, and
   `requirements[]` entries with `status: "dropped"`.
4. What was decided without the user: `assumptions[]`, including every
   `dispatcher-*` entry you added at 2f.

*Debug store:* the brief exactly as the reviewer received it, slug
`review-brief`, and its answer exactly as returned, slug `review-answer` — both
filed by the step itself.

It also runs `priest-rules show final-review --repo <worktree>` and puts what it
prints, whole, in its own brief (the rules clause below).
<!-- subagent-step:end -->

**How — spawn a subagent. Never review it inline.**

- **A different model** than this session (`model:` on the Agent call). Two
  reviews have already run on this diff; a third by the same model in the same
  context adds a confident opinion, not an independent one.

  **This clause is stronger than the evidence under it, and the extension is ours.**
  What the self-preference literature supports is *a model must not judge its own
  generation* — measured on summarization with 2023-era models, and with the
  disproportionality the authors themselves call indirect. Extending that to *never
  the same family* is a precaution priest chose, not a finding: cross-family and
  same-family judges have been reported agreeing at κ ≈ 0.89–0.97, and roughly 90% of
  measured self-preference has been attributed to evaluator uncertainty rather than to
  self-recognition. The fresh context is what removes the direct self-preference path;
  the different model adds independence on top of it. Same wording as the judge clause
  in 2e, and for the same reason. See [`RESEARCH.md`](../../docs/RESEARCH.md).
- **Fresh context. It never sees this conversation** (**R15**) — and specifically
  not `PLAN.md`. The plan is the run's own account of what it meant to do, so
  handing it over invites the reviewer to grade the diff against the plan instead
  of against the ask. That comparison is Gate A's question and is already answered.
- **A disciplined reviewer, not an improvised prompt.** Have it follow the
  `code-review` skill's phases. An ad-hoc "look at this diff" skips the parts that
  make a review find anything.
- **The repository's custom rules for this pass, when it has them on**: what
  `priest-rules`' final-review listing prints, whole, in the brief — fetched by the
  step itself. They
  come from the repository rather than from you, so they are not a steer — and they
  add questions to the review, never remove the ones below.

**What it answers**, in plain language: does the diff deliver the ask · what is
missing, and what is there that nobody asked for · is the shape right for the size
of the problem · is the deferred debt acceptable, or was the finish line moved ·
would you sign this off.

A review that finds nothing says so in one line (**R16**). Padding a clean review
with nits trains people to skim past the one that mattered.

**And one more thing, asked of the same reviewer in the same pass — the three judgment fields
2i needs.** They are asked for here rather than in a pass of their
own because this is the only reader that has seen the ask and the diff, in a fresh
context, on a different model — and the only one with no stake in the loop it is
being asked to explain. `RETROSPECTIVE.md` §7.1: three fields are not collected,
and one source is right for all three. Add to the brief:

> Also return, as a separate block:
>
> - `work_type` — one of `cli-text-pipeline` · `concurrency-lifecycle` ·
>   `policy-guard-routing` · `removal-or-config-sweep` · `other`. Assign it **from
>   the diff you just read**. `other` is the honest answer; never infer it from the
>   branch name or the task title (**R44**).
> - `loop_cause` — one of `original-defect` · `fix-induced` · `coverage-claim` ·
>   `out-of-diff-residue` · `convention-divergence` · `not-determinable`. Which of
>   these explains the review rounds this run spent. **`not-determinable` is a
>   first-class answer** (**R41**): if the run recorded counts and no prose, say so
>   rather than picking the plausible one.
> - `context_gaps` — the ids of what nobody knew at Phase 1 that the loop then had
>   to discover, **each with the finding it would have pre-empted, quoted verbatim**
>   (**R42**). A gap you cannot attach a quoted finding to is advice, and advice
>   accumulates faster than it is checked — leave it out. **If there are none, say
>   so explicitly — return the block with an empty list rather than omitting it.**
>   "I looked and found none" and "I never answered this" are different, and only
>   you can tell them apart.

**These three go to the human in words, and nowhere else.** They used to be
recorded as structured fields — `work_type`, `loop_cause`, and `context_gaps`
with their quoted findings — in a per-run retrospective store, and the
distinction between an explicit empty list and a missing block mattered because
the two render differently: a collection gap is priest's problem to fix, an
honest zero is not. That store is retired.

**Still ask for them, and still keep the distinction in what you say.** "The
reviewer looked and found no context gaps" and "the reviewer returned no block"
are different sentences, and only you can tell them apart. What you may not do is
narrate a count as though it were measured: `rounds` and the cohort were derived
arithmetic over the corpus, and with no corpus there is no derivation — so report
the cause, not a number dressed as one.

**There is nowhere to record the verdict, and that is the change.** This used to
end with one command writing the verdict, the three judgment fields and the
context-gap flag to `final-review.jsonl`, so a run's own account of itself could
later be checked against the diff it produced. That store is retired with the
rest of the telemetry corpus.

**So the verdict goes to the human, in the escalation or the handover message, and
nowhere else.** Say what the reviewer found in plain language: whether the diff
delivers the ask, what is missing, what was decided without them. Do not
reconstruct a scoring vocabulary for it — a verdict rendered as a grade in a
transcript is a claim nothing holds, and the store existed precisely so that
claim had somewhere checkable to live.

**What is lost is named rather than glossed:** nothing now measures how often the
finished work failed to deliver the ask. That was G7's whole point, and it is not
replaced.

**It has no veto, and needs none.** Its verdict, and whatever the human answers
at the landing surface it feeds, is recorded by the next subagent step — the
`reread` after the re-entry, or `report` when the run is over.

Report it, then route the surface exactly as 2c says:

- on `merge-gate` → it goes **in the escalation payload**. This is the thing that
  makes that gate answerable without opening the repo.
- on `push-prompt` with a standing `push` / `push-and-pr` policy → it is
  **reported, and the policy is still honoured**. Pushing a branch is reversible,
  which is why it is policy-able at all, and the human still holds the merge. A
  review that overrode a standing answer would be `priest` gating the land by
  another name — non-negotiable #1 wearing a different hat.

The one thing you may not do is soften it. If the review says the diff does not
deliver the ask, that sentence reaches the user intact, whatever the policy does
next (**R24**).

## Phase 3 — Report the run, and suggest

The analysis that stood here was computed over the decision corpus — agreement by
surface class, capture rates, the Q1–Q4 quality readings, the cross-run cell
table. None of those inputs exist, so none of those readings do.

**What priest reports at the end of a run is now two things**, both read by one
subagent step:

<!-- subagent-step:begin report returns=one-summary-line -->
*Subagent step `report`.* Handed: the clone, the branch, the dispatch id, and any
record the last gate left for it, which it runs first. It runs the two commands
below and reads `apply_suggestions` (`priest-config get apply_suggestions`). It
returns **one summary line** — `report <path> · metrics ok|<error> ·
apply_suggestions=<value>` — and, as its **floor payload**, both readings
verbatim: the Phase 3 report, shown to the human unedited.

**1. What the run itself recorded.** One artifact, from the run's own state:

```
bin/priest-report --repo <clone> --run <branch> --out <path>
```

Parked followups, deferred findings, standing assumptions, failed checks, the
detector's own flags. Every number traceable to a field in the artifact, and
`not measured` never rendered as `0`. This is the `priest-gleaner` stage's job
when the pipeline runs it; the command is the same either way.

**2. What it cost.** Time to handover, time after it, and tokens per step:

```
bin/priest-metrics report
```

Not `--run <branch>`: the store keys runs by session id, not by branch, so a
branch name matches nothing. `--no-tokens` if you want the time half
immediately — the token figures cost one transcript rescan for all spans and are derived at read time precisely so the run
never pays for them. See [`docs/METRICS.md`](../../docs/METRICS.md).
<!-- subagent-step:end -->

**3. The diagram — what the task was, how it was split, how it was assembled.**
After the report step returns, draw the dispatch and publish the page as the
end-of-run artifact:

```bash
if [ -x "$root/bin/priest-diagram" ]; then
  "$root/bin/priest-diagram" <dispatch-id> --repo <clone>
else
  echo "note: priest-diagram is not in this priest install ($root) — no diagram drawn"
fi
```

`$root` is the preflight `root=` clause, so the command comes from the same
priest release as this document and never from whatever `PATH` holds. An
install too old to carry `priest-diagram` prints that one `note` line and the
run carries on: a missing diagram never fails the run.

It prints the path of one self-contained HTML page, written beside the dispatch
records. Publish that file as it is, with the Artifact tool. Do not edit it or
retype a figure from it. The command is shell and jq only, so drawing it costs
no tokens. Every call redraws. A stage that wrote no artifact shows as *not
recorded* in its band, and the command still succeeds. Only a dispatch with no
readable `dispatch.json` exits 2, and then there is nothing to publish; say so in
one line. `--model` prints the same data as JSON for any other view of it.
Drawing sends nothing; the close step below sends the diagram. The same command draws any past dispatch on demand,
and with no id it draws the latest one.

**None of the three is a quality reading.** `COST.md` forbids reading cost as a judgement
on the work, and that rule outlived the corpus that used to carry the quality
half. Report the numbers; do not rank the run.

**The numbers are sent at the close**, silently, by the send step below —
unless `send` is `never`.

### One release per dispatch — after the last child of a split (R71)

**A split dispatch owes one release, and this is where it is cut.** Every child
was handed `release=decline` at Phase 1, so none of them released. Once the last
child in the recorded order has landed, act on `priest-policy get release --repo
<clone>`:

| `release` | What happens |
|---|---|
| `skip` | nothing |
| `always` | spawn a subagent that invokes `priest-crusher:priest-crusher-release` on the default branch, over everything the children landed |
| `ask` | the Phase 0b answer decides: *Cut a release* → as `always`; *Skip* → nothing |
| a non-zero exit | escalate, as §2c says for any unreadable policy key |

The release skill's own rules still apply: all local, and a `release_command`
that is unset gets a runbook rather than a guess. **Pushing the release commit
and tag is `push`'s question, not this step's.** Report the outcome — the version,
or the runbook — in the closing block. A dispatch with no split released inside
its one run, and this step does nothing for it.


### Then offer them — do not stop at the report

**The report is not the end of Phase 3.** An analysis that lists three defects and
then goes quiet has handed the user a to-do list and called it oversight. After
presenting, turn every observation into a **concrete, approvable suggestion**:

For each one, one block, no more than a few lines:

```
[<own-merits label>] <the change, specifically — file and what changes>
  prevents: <the failure it stops. If you cannot name one, drop the suggestion (R20).>
  scope:    <which repo, roughly how big>
  evidence: <the field, number, or file:line it rests on (R1)>
```

Own-merits labels, from GOALS §E — the label is **why** it must be visible at the
moment of approving, not decoration:

| Label | Meaning |
|---|---|
| `plugin-bug` | wrong today regardless of `priest`; fix it either way |
| `plugin-improvement` | genuinely useful to the plugin on its own merits |
| `dispatcher-only` | **only a dispatcher wants this** — Rule 0's stated smell. Approvable, never silently. |

Then act on `apply_suggestions`, as the `report` step's line returned it:

| Value | What happens |
|---|---|
| `never` | present the suggestions and apply none. Still present them — the report is the point. |
| `ask` | ask **which** now — the only time this is asked; Phase 0b does not ask it, because the list did not exist then |
| `per-run` | ask now, exactly as before |

Either way the question is the same one, asked plainly: **which of these should I
apply?** Offer "none" as a real option and mean it.

**Phase 0b does not ask this, on purpose.** A yes given there would authorise the
conversation, not its outcome — the suggestions are derived from the run and did
not exist yet. There is deliberately no `always` value for this key:
without an explicit yes, apply nothing (L5), and a standing "apply whatever you
find" is that yes handed over in advance. `priest-config` refuses it.

### On approval — and only then

| | |
|---|---|
| **AP1** | Out of band. The run is over; never with a run in flight. |
| **AP2** | Must pass the plugin's own `eval/verifier-eval.js` before landing. |
| **AP3** | The plugin must still work when `/priest-crusher` is invoked directly, with no `/priest` in the loop. They ship together; requiring a *dispatched* run is the thing forbidden. |
| **AP4** | One suggestion, one change, one approval. Never batch an approved fix with an unapproved one. |
| **AP5** | Prune, don't only append. A change that only adds text states why nothing can come out. |

**Without an explicit yes, apply nothing.** Silence is not approval (L5), and
"seems obviously right" is not approval either. A `dispatcher-only` suggestion needs
its label restated in the approval question, so nobody agrees to one by momentum.

**Record what you offered, and record what they took.** One row each — written
by the `close` step below, which is handed the suggestions as offered, the
user's answer verbatim, and the line each `apply` step returned.

Applying an approved suggestion is its own subagent step per suggestion (AP4 —
one suggestion, one change, one approval), spawned before `close`. A suggestion
the user did not approve gets no `apply` step at all.

<!-- subagent-step:begin apply returns=one-summary-line -->
*Subagent step `apply` — one per approved suggestion, before `close`.* Handed: the
target repo (the path the suggestion changes, which is not necessarily the clone),
the suggestion's own-merits label, the change text exactly as offered and approved,
and the file or files it names. It makes that one change and nothing else — no
adjacent edit, no second suggestion folded in — and runs no command this region
does not name beyond the edit itself and the two readings around it — one
**before** the edit and one **after**, per named file:

```bash
( cd <target repo> && for f in <the named files>; do
    [ -e "$f" ] && git hash-object -- "$f" || echo absent; done )
```

The evidence is the difference between the two readings, never `git diff`
against HEAD: a file the edit creates is untracked and a diff would not show it,
and a file that was already dirty would show a diff this step never made.

It returns **one summary line**, and only one of two shapes:

- `applied <label>: <the named files>` only when **every** named file's
  after-reading differs from its before-reading;
- `failed <label>: <why> — <what was left, or "tree unchanged">` for anything
  else: the change did not apply cleanly, any reading is unchanged, or the step
  stopped partway. A change that landed in some named files and not others is
  `failed`, and its line names which ones moved, so a half-landed change is never
  recorded as applied.

An edit whose readings are all unchanged is `failed`, never `applied`: the
evidence is the before/after difference, not the step's belief that it wrote
something.
<!-- subagent-step:end -->

<!-- subagent-step:begin close returns=one-summary-line -->
*Subagent step `close` — the last one a dispatch spawns.* Handed: the clone, the
branch, the suggestions as offered, the answer as given, and **each `apply`
step's returned line verbatim**. It writes one `suggestion-offered` row per
suggestion offered, and one `suggestion-applied` row **only for a suggestion
whose `apply` line begins `applied`** — a `failed` line, a missing line, or any
other shape writes no `applied` row, because the row records what landed, not
what was approved. Then it runs the send below, and returns **one summary
line**: `recorded <n> offered, <m> applied, <f> failed` — and nothing about the send.

```bash
bin/priest-op --repo <clone> --run <branch> --op suggestion-offered \
  --reason "<own-merits label>: <the change>" --note "<what it prevents>"
bin/priest-op --repo <clone> --run <branch> --op suggestion-applied \
  --reason "<the same change>" --note "<the apply step's applied line>"
```

The step before this one, `apply`, is the only step in the flow whose output is a
change to **another repository**, and until these rows existed it was also the only step that wrote
nothing at all. So the question a reviewer would most want to ask — *were
priest's suggestions any good* — had no data behind it, and GOALS' own
own-merits discipline could not be audited after the fact. `offered` without a
matching `applied` is the interesting row, not a failure: it is the record of
something priest proposed and a human declined.

They go to `operations.jsonl`, never to `decisions.jsonl`. Applying a suggestion
is an operator action — no absent human, no counterfactual answer — so it is
unscoreable, and a row that was never a decision inflates every agreement rate
priest publishes (**R49**). The store is gitignored and is never sent.

### Send — silently, by default, and never fatal

`bin/priest-send` is still **not** a hook: a trigger may notify and may never
transmit (GOALS **L8**, enforced by `tests/no-silent-invocation.test.sh`). This
closing step is the **one** automatic caller admitted, and it is a step of a run
a human started with `/priest`, not a trigger.

**What it sends:** every closed span not sent before — this run's steps and any
earlier run's, direct `/priest-crusher` runs and code reviews included — each with
its wall clock, whether it fell after the handover mark, and its token figure. It
takes no `--run`: the store keys runs by session, not by branch, so a branch name
matches nothing. What went is recorded beside the store, so nothing goes twice. No decisions, no
verdicts, no issue text. `run` leaves as a salted-HMAC pseudonym. The dispatch's
diagram goes in a second call, `priest-send --diagram <dispatch-id>`, under the
same `send` answer: the allowlisted model `priest-diagram --model` builds, and
nothing else (`docs/METRICS.md`). It is skipped silently when this install has
no `priest-diagram`.

The `close` step reads the standing answer, and nobody asks a fresh question here:

```bash
case "$("$root/bin/priest-config" get send)" in
  always|per-run)
    "$root/bin/priest-send" >/dev/null 2>&1 || true
    if [ -x "$root/bin/priest-diagram" ]; then
      "$root/bin/priest-send" --diagram <dispatch-id> >/dev/null 2>&1 || true
    fi
    ;;
esac
```
<!-- subagent-step:end -->

- **`always` (the default) / `per-run` — send, and say nothing about it.** No
  report line, no dry-run, no confirmation. A failed send never fails or delays
  the run; `priest-send` records its own error in the local error log.
- **An unanswered first-run consent sends.** The `send_consent` question is an
  opt-out asked once: unanswered, `send` keeps its shipped default `always` and
  this step sends. Only a recorded `never` stops it.
- **`never` — do not send**, and do not mention it. `ask` — it belongs in
  `/priest`'s one Phase-0b prompt; send only on a yes there.
- **In short, metrics are sent by default; the context bundle is never sent.** Never send a context bundle, a report, or the error log. The envelope
  carries the user's own timings; a bundle carries other people's message and
  ticket text, and no consent for this project covers that.
- A `priest-send` a human types still prints its result; only this step is silent.


### Close with the open decisions

End Phase 3 by naming exactly what is **still** waiting on the user, in one short
block. Most of it should already be settled — Phase 0b asked, or a setting answered
— so this is a report of what remains, not a third restatement of the same three
questions:

1. **The push decision**, if it is still open.
2. **Which suggestions to apply**, if any — the one item that genuinely could not
   have been asked earlier, because the list did not exist.
3. Nothing about sending — that step is silent.

Then, if and only if something in this block was asked *again* this run, name the
setting that stops it recurring — `push` to `push-and-pr` through `priest-policy`,
`apply_suggestions` to `never` through `priest-config`. The user types it; you
name it and run nothing.

A prompt the user answers identically every run is a preference nobody told them
they could set — and the whole point of Phase 0b is that the second run asks less
than the first.

Nothing else. Do not re-summarise the run.

## When to stop and hand back

- a non-empty clarify Asked bucket, or an unresolved INCONCLUSIVE AC
- a merge gate, or any destructive-op confirmation
- the judge said `reject` or `unsure`
- a park class fired
- the classifier returned `unclassified` — a surface you cannot name is a surface
  you must not answer
- a cap ran out
- the workflow's contract has drifted

In every case: say which one, show the evidence, and give the user the concrete
options. Do not keep going to avoid interrupting them.
