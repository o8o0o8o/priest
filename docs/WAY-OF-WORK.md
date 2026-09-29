# The way of work

> **Telemetry retired.** The decisions, retrospective, final-review and findings-ledger
> stores, and the twenty-one commands that read and wrote them, were removed. Passages
> below that name those commands or stores describe machinery that no longer exists;
> they are kept because the reasoning still explains why things are shaped as they are.
> What priest measures now is in [`METRICS.md`](METRICS.md): time to handover, extra time
> after it, tokens per step, and escalations per run.


How to actually use this repository, and why each item is shaped the way it is.

**This document exists because of a measurement, not a preference.** As this
change was written (the first three figures re-counted since), the project holds 34 commands, 103 test files and roughly
16,500 lines of shell and jq, built over 91 releases — against a calibration
corpus holding **one decision row and zero labels**. The supervision apparatus
exceeds the volume of work being supervised by orders of magnitude.

Each of those figures is reproducible — `ls bin | wc -l`,
`ls tests/*.test.sh plugins/priest-crusher/tests/*.test.sh | wc -l`,
`cat bin/* lib/*.sh lib/*.jq | wc -l`, `priest-label --backlog` (retired) — and **nothing
holds them**, so re-run the command rather than trusting the number.

Nothing in `bin/`, `lib/` or `docs/` closes that. It closes by running work
through priest and labelling what comes back. So this file is about the practice,
and it is the one place in the repo where the answer to "what should I do next"
is a habit rather than a command.

**Nothing here is enforced.** No test asserts any of it, and no hook can — priest's
four triggers may only notify (three of them) or record local timing marks (the
fourth), never decide. It is held by a person reading it, which is
stated plainly rather than implied, in keeping with the rest of the repo.

---

## 1. `/priest` is the default path for real work

**The failure this addresses is bypass, not misuse.** `docs/VISION.md` V2 is
`built` for storage and `open` in practice, and the reason it is open is that
nobody routes work through it. The reason nobody routes work through it is that
the full pipeline — `priest-lurker` → `priest-ripper` → a human split gate →
`priest-crusher` → `priest-gleaner` — is heavy for a one-line fix, and a process
that is heavier than the work reliably loses.

**The lighter path already ships.** **R65** lets priest read the ask and
*propose* a stage set as the default of one question, with the human's answer
recorded and a mandatory `basis` distinguishing *asked and answered* from *nobody
was asked*. For most tasks that proposal is:

```
lurker off · ripper off · gleaner on
```

— which is straight to the workflow, with the issue report at the end.

That is most of what V3's scenarios would buy, available today, with **V3a
unblocked and V8 untouched**. It is not a substitute for V3: a scenario is a
route through `CONTRACT.md` §6 row 1 and a stage set is not, so this closes the
ergonomic half of the problem and leaves the architectural half open, which is
where it belongs while V8 is deliberately unanswered.

**What priest still may not do is apply a stage set nobody confirmed — until the stage-proposal class is licensed on measured agreement (`bin/priest-capture`), and none is today.** R65's
line is proposing, not applying, and a resume reads the recorded plan rather than
re-deriving it.

## 2. `priest-ripper` is `ask`, not `on`

```bash
priest-config set ripper ask
```

**Observed, on the run that produced this document.** The task *"now let's build
an intelligent way of work"* was dispatched with all three stages at their `on`
default. `priest-ripper` produced a well-formed four-task split whose own fog
entries said the split might not need to exist at all — that every task in it fell in
the class where *closing gaps* and *delivering value* pull apart, and that the
referent of the ask was inferred and unconfirmed. The split was rejected at the
gate.

That is the manufactured-gate failure `docs/PIPELINE.md` warns about, and it is
what running a decompositor by default produces: a gate that exists so priest has
somewhere to stand. `ask` puts the decision where R65 already says it belongs,
and lets priest propose ripper *up* when an ask is genuinely multi-boundary.

**`priest-lurker` and `priest-gleaner` stay `on`.** Lurker is read-only and its
bundle is what makes the workflow's recon defer rather than re-read; gleaner's
recording half runs unconditionally under **R67** regardless of the key. Neither
manufactures a gate, which is the property that made ripper different.

## 3. Label cold, in batch, on a delay

**This is the item everything else is downstream of.** ROADMAP Steps 1–5, A4's
promotion gate and V1's licence for `bin/priest-intervene` (retired) all report `not met`
for one reason, and it is not volume.

**Retired — `priest-label` went with the agreement corpus.** Kept as the record of
what the labelling loop was.

```bash
priest-label (retired) --backlog     # how much is waiting, and — the point — how many categories
priest-label (retired) --next        # serve one, blind
```

**The corpus currently holds zero labels**, so there is no rate at all — `n=0`,
not `0%`. The last corpus that had any held nine, and **every one of them was
`approve`**. `priest-shadow --stats` flagged that as RUBBER-STAMP and refused to
license anything on it, correctly: a constant classifier that reads none of its
inputs also scores nine out of nine, and the chance-corrected statistic is
exactly zero. **R50** therefore requires at least two distinct label categories,
and no amount of additional agreement supplies the second.

**So the habit is what produces the diversity, and the habit is delay.** R28
already requires the view to be blind — nothing priest concluded is shown. That
does not help if you label immediately after watching priest decide, because you
still remember. A batch of ten rows a week later, with no run in front of you, is
the only shape in which a genuine disagreement can occur.

**`abstain` is a real answer.** A blind view you cannot decide from is a fact
about the snapshot, not indecision to push through, and `priest-shadow` holds
abstentions out of the agreement arithmetic rather than scoring them against
priest. The live log once held one snapshot refused seven times over three days
for want of this value.

## 4. Back up before anything else can be lost

```bash
priest-backup              # to $HOME/.priest-backups/<UTC stamp>/
priest-backup --list
```

**Written on the day it was needed.** On 2026-09-11 this machine's
`~/.claude/priest/` lost 88 decision rows, 56 final-review verdicts, 187
findings-ledger entries and 31 snapshots. No command in `bin/` had ever copied
them; `priest-purge` (retired) was the only one that touched them, and it deletes.

The asymmetry is the argument. Code can be rewritten from the docs. A corpus of
decisions taken at real gates cannot be reconstructed at all, because each row is
a claim about what priest concluded *before* a human answered — and manufacturing
one is the corruption this repo forbids everywhere else.

These stores stay gitignored, because they are identified: repo paths, branch
names, other people's prose. That is correct and does not change. What changed is
that there is now a way to keep a copy.

## 5. Fix the instrument before trusting the reading

`bin/priest-contract-drift` filed a false `{"kind":"err"}` row on **every**
invocation for a release — exiting 0 while its own error log recorded a failure.
Two stacked causes: a cache probe naming a path the v0.61.0 rename moved, and a
`[ -n "$x" ] && warn` guard in tail position leaking status 1 into the ERR trap.
`tests/contract-drift.test.sh` holds both, and asserts the negative that matters:
**a clean run leaves the error log byte-identical.**

The general form, worth carrying: *an instrument that reports noise on every
healthy run is worse than no instrument*, because the real failure it exists to
catch becomes indistinguishable from its own output. That class is not
systematically swept — this is the second command found doing it, and nothing
looks for a third.

---

## What this does not claim

- **It does not measure value.** `docs/GOALS.md` states outright that value is
  not measurable from run state and that a detector for it would fire on exactly
  the wrong runs; `USE-CASES.md` §2.1 disqualifies process signals. Of the four
  surviving quality signals, Q1 and Q2 arrive weeks after the decision, Q3 has no
  persisted verdict on this machine (`n=0`, not `0%`) and Q4 is a property of a
  run rather than an outcome. Nothing here asserts value was delivered, and
  nothing could.
- **It does not close the classes that need decisions.** `docs/VISION.md` V5's
  per-source lift of V7, V8's hierarchy question and V9's unit of adjustment are
  human calls, not work. A practice cannot make them.
- **It is not a route, a scenario, or a policy key.** Nothing here changes
  `lib/classify.jq`, adds a gate, or pre-answers one. The four surfaces with no
  key and never will — the merge gate, a clarify Asked bucket, an unresolved
  INCONCLUSIVE AC, a destructive-op confirmation — are untouched.
