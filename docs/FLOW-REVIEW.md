# FLOW-REVIEW — is each step necessary, and is it doing its job?

A step-by-step audit of the flow in [`FLOW.md`](FLOW.md), asking three questions
of every step and answering each from evidence on this machine rather than from
the prose that specifies it:

1. **Do we need it?** — name the failure it prevents. If nothing can be named, it
   is a cut candidate (the repo's own **R20**, applied to itself).
2. **Is it doing the job?** — has it fired, on real runs, and did the artifact it
   promises exist afterwards?
3. **Is anything holding it up?** — a test, or only the paragraph that describes
   it.

**Status: verified, and nine of the ten ranked actions have now been applied.**
Every claim carries the command that produced it, so a disagreement can be
settled by re-running it rather than by argument.

| action | requirement | state |
|---|---|---|
| action 1 — `tests/run-all.sh` diverts `PRIEST_ERROR_LOG` suite-wide | R5 | landed |
| action 2 — the stores resolve per machine, not per checkout | R1 | landed |
| action 2 — `repo_store` anchors to the run's clone, not the CWD | R2 | landed |
| action 2 — `shadow`/`analyze`/`label` consult the `log` setting | R3 | landed |
| action 2 — the stranded ledgers are merged, originals kept | R4 | landed |
| action 3 — the suite checks the loaded plugin, or says it did not | R6 | landed |
| action 4 — `priest-analyze` reports the acting caps | R7 | landed |
| action 5 — `gleaner` is reachable from its one reader | R8 | landed |
| action 6 — 12b tells "no block returned" from "none found" | R9 | landed |
| action 7 — 12d leaves a trace in `operations.jsonl` | R10 | landed |
| action 8 — the egress claim matches what the test checks | R11 | landed |
| action 9 — the out-of-flow commands are documented | R12 | landed |
| action 10 — `kind=err` is not measuring what it claims | — | **deferred** |
| — this status block, true and machine-checkable | R13 | landed |
| — no regressions: the whole suite passes | R14 | landed |

The last two rows carry no ranked action because they are not ranked actions —
they are what the change itself owed: that this block be true, and that nothing
else broke. They are listed anyway so the table is the **complete** set of
requirements rather than a convenient subset, and so the check against it needs
no hand-written exclusion. An earlier version omitted them and the comparison
was made to pass by excluding one of them in the checking script; Gate A caught
that, correctly, as a proxied pass.

**Action 10 is deferred for this document's own stated reason**, quoted from its
ranked-action block: *"scope: unknown until the log is clean — which is why the
first action above comes first. Re-read the same query after one week of real use
before changing the recorder."* Action 1 has now landed, so the log stops filling
with test fixtures; the week of clean data it asks for starts from here.

**Three of this document's claims were corrected by the work**, and they are
corrected in place below rather than only here:

- **"priest's four stores"** — three are cross-repo ledgers; `repo_store` is
  repo-local by design and had a different defect (it resolved against the process
  working directory, so `cd docs && priest-withhold --list` reported no holds in a
  clone that had them).
- **The single-egress breach** — three commands, not one. `priest-release` pushes,
  `priest-check-version` runs `git ls-remote`, `priest-update` runs `git fetch`.
  The middle one runs on every dispatched run rather than only when typed.
- **"eight unwired commands"** — seven. `priest-plan-summary` is invoked by the
  adapter at every plan gate; the sweep looked only in priest's own docs.

And the store defect was **worse than measured here**: the corpus was split across
the installed copy (7 decisions) and the dev clone (25), with zero rows in common,
so Step 1's exit criterion was being counted over half its own evidence. A
`snapshots/` directory followed the code root too, which is why exporting
`PRIEST_LOG` — the workaround this document recommends — moved the row and left
its snapshot behind, producing rows that look labelable and are not.

**Verified 2026-08-27 against commit d566957**, by re-running the evidence behind
every claim rather than carrying any of it forward. 76 ledger rows: **47 hold, 13 are
obsolete** (true when written, since moved — every one of those moved because this
verification itself, or a concurrent session, changed the corpus it measures), and
**16 failed and are corrected in place** below. Nothing was unverifiable.

The ledger, the six checkers that hold it up, and the capture harness that produced
every observation live in `.crusher/docs/flow-review/artifacts/` — `claim-ledger.md`
is the readable rendering, `claim-ledger.jsonl` the machine one. Corrections are
struck through in the claim's own sentence rather than collected in an appendix, so a
reader who trusts a line does not have to scroll to find it retracted.

**Four of those sixteen failures were introduced by the verification pass
itself, and every one was caught by a reviewer rather than by the pass that made
them:** a pre-fix measurement quoted as current evidence for a brand-new ranked
action; a `grep` citation whose hit count had never actually been run (it said one
hit; there are four); a claim that the err-row *ordering* survives log rotation,
which a re-run falsified; and a self-inflicted write to the very error log an
acceptance criterion existed to protect. That is this document's own answer to its own question.
A review verified only by its author converges on being plausible rather than on
being true, and the three passes that found these — a fresh-context critique, an
independent verifier on a different model, and a checker that re-executes the
evidence — are the only reason they are not still in here.

**Originally measured 2026-08-27** against: `decisions.jsonl` (22 rows, 11 runs, 4
repos, 2026-08-06 → 2026-08-25), `final-review.jsonl` (3 rows), `retro.jsonl` (2
rows), `~/.claude/priest/errors.jsonl` (1000 rows), the 35 suites in `tests/`, and
the published readings in `ROADMAP.md`, `USE-CASES.md`, `COST.md` and
`BLIND-SPOTS.md`. Sample sizes are small and are printed everywhere they matter —
below the repo's own n-floor a reading is *not reported*, and this review does not
promote one to a verdict just because it is the only number available.

**A note on the moved numbers, because it is the review's central honesty problem.**
Thirteen claims are marked `obsolete` rather than `holds` or `fails`. Every one is a
count over a store this run wrote to: the decisions ledger gained rows (this run
logged two decisions and a label; a concurrent `/priest` session logged a third),
and the error log rotated. A count that moved is **not** the same as a claim that was
wrong, and collapsing the two in either direction would be the failure this document
is about. So each such row records the figure asserted at authoring **and** the
figure observed now, and says which is which.

## Does any of this move the goal?

**Asked late, and it reorders everything below.** A step-by-step audit answers "is
each step sound". It does not answer the question the repo is actually organised
around: **what is blocking Step 1's exit criterion**, which gates every step of the
ladder from Step 2 onward.

The criterion, from `ROADMAP.md`: *≥20 logged decisions across ≥3 surface classes,
with your actual answers recorded alongside* — plus a later addition that the
sample **must include `gate-b-self-inflicted` and `convergence`**, the two classes
Step 2 intends to act on without judgment.

| | measured | |
|---|---|---|
| ≥20 logged decisions | **25** | met |
| ≥3 surface classes | **10** | met |
| human answers recorded alongside | **9 of 23 scorable** | **not met** |
| the two act-classes labelled | 1 `gate-b-self-inflicted`, 3 `convergence`, **all unlabelled** | **not met** |

So the binding constraint is **labels**, and specifically labels on the two classes
Step 2 will act on. Nothing else in this document is on the critical path.

**And the label supply has exactly one source.** `priest-shadow` writes
`snapshot: null` on every row it polls (`priest-shadow:243,301`), while
`priest-label` selects only rows carrying a snapshot, because **R28** says a row
without a gate-time snapshot has no blind view. **Polling cannot produce a label.**
Only a dispatched run calling `priest-decide --snapshot` at a live surface can.
`COST.md` §6 ranks this bluntly: *"Drive runs. The only thing that moves Step 1's
labelled rows… Nothing else on this list unblocks the ladder."*

**Which is why one finding in this document outranks all the others, and it is not
the one that reads worst.** Almost every dispatched run happens in a **git
worktree**: `phase-1-preamble.md:152` calls the isolation "automatic,
unconditional". ~~Every dispatched run happens in a git worktree.~~ **Corrected —
that overstated its own source.** The same file documents a real exception at
`:174`: when `EnterWorktree` is unavailable (older harness, headless) or
`git worktree add` fails structurally, the run "skip[s] the worktree and run[s] in
place", and `:201` confirms such a run is "the ONLY run that operates in the shared
checkout". A run on that fallback path resolves its stores correctly and is not
affected at all. The categorical claim was reached by grepping one line and
stopping — the exact trap this document's own Method section warns about, committed
in the section arguing what matters most. And priest resolves its stores from
`lib/priest-lib.sh`'s own directory. So `priest-decide`, run from inside the
worktree where a dispatched run lives, appends to a `decisions.jsonl` **inside that
worktree** — gitignored, invisible to `--stats`, and destroyed when `crusher-gc`
reclaims the worktree.

**The one activity that can unblock Step 1 is therefore the activity most likely to
lose its own decision rows.** That is not a hygiene defect; it is a hole in the
supply line the entire roadmap is waiting on. Observed live while this review ran:
two other `/priest` sessions produced dozens of
`no log at …/worktrees/…/decisions.jsonl — run priest-shadow first` failures, and
this run only avoided the same fate because its dispatcher pinned `PRIEST_LOG` by
hand in Phase 0.

**Re-ranked by that question**, each of the ten ranked actions below carries a
`ladder:` line, and they fall out **1 / 1 / 8** — not the even spread a list of ten
findings invites you to assume:

- **On the critical path — 1:** the store-resolution defect. It is the only ranked
  action whose fix protects the label supply Step 1 is waiting on.
- **Becomes critical the moment Step 1 exits — 1:** the cap reading. The caps bound
  priest's *acting* authority, which is Step 2's subject; today they bound nothing
  that is happening.
- **Does not move the criterion — 8:** of which three serve a different published
  reading (the error log feeds a usability signal, not the corpus; 12b's context
  gaps; 12d's missing trace) and five are hygiene (the contract-drift invocation,
  `gleaner`, the unwired commands, the single-egress wording, the `kind=err`
  question).

~~Unblocks the ladder (2)… Serves a different published reading (3)… Hygiene
(5).~~ **Corrected:** that split described no actual tag. The real distribution is
1 `YES`, 1 `NOT YET`, 8 `NO`, and the second "unblocking" item it named — Step 10's
capture gap — **is not one of the ranked actions at all**. It is a verdict row and
its detail section, which carry no `ladder:` line. It does bear on the goal (capture
is the supply), and that is precisely why naming it as an eleventh action was
sloppy rather than harmless: a reader following the summary to find it would find
nothing to act on.

A reader with one afternoon should spend it on the first item, and on Step 10.

## Verdict vocabulary

| Verdict | Means |
|---|---|
| **KEEP · proven** | it has fired on real runs, the artifact exists, and something other than prose holds it up |
| **KEEP · unproven** | the argument for it is sound and it is load-bearing, but no evidence yet says it works. Names a supply gap, not a defect |
| **FIX** | the step is right; its implementation, its collection path, or its enforcement leaks |
| **MISSING** | the flow implies work that no step performs |
| **CUT candidate** | nothing names the failure it prevents, or nothing consumes its output |

Nothing in the flow scored **CUT candidate**. Of the eight built commands that sit
*outside* it, two are worse than unused — `priest-reconcile`, whose own header says
`NOT IMPLEMENTED; refuses`, and `priest-sustain`, whose header describes behaviour
it does not have. ~~Four commands *outside* the flow did.~~ **Corrected:** that
count was unsupported — the doc names eight unwired commands and singles out two,
and no four-item set appears anywhere in it.

---

## Summary — all steps

| Step | Verdict | One line |
|---|---|---|
| ~~0 · resolve root + adapter~~ **step removed** | ~~KEEP · proven~~ **moot** | **`FLOW.md` no longer has a Step 0.** Commit `91282d0` deleted it *during this run* and replaced it with "There is no adapter-resolution step, and its absence is deliberate" (`FLOW.md:107`); the file's headings now begin at Step 1. The audit below was true of the step as it stood — 34 assertions in `plugin-root.test.sh`, and the "missing `adapters/` is not a failure" clause came from a real misfire — and the deletion agrees with it rather than contradicting it. Caught by Phase 5's main-sync, not by any of the eight review passes that read the row |
| 1 · four pre-flight checks | **FIX** | the gate is sound; its invocation in the suite is not. Run bare — which is how `run-all.sh` calls it — the checker exits **0** while printing that the loaded version was **not** verified and "this is not a clean bill of health". The suite accepts that as a pass, and its own line says the data checks did not run |
| 2 · the one prompt | KEEP · proven, claim needs qualifying | the zero-prompt path is real but unreachable on defaults: **4 items** where no telemetry endpoint is configured, **5** where one is — this machine is the second case, which this doc originally got wrong |
| 3 · optional stages | **FIX + MISSING** | says "two stages"; there are three. `gleaner` has a config key that **nothing reads at run time** and 0 references in `SKILL.md` |
| 4 · hand over verbatim | KEEP · proven by construction | the risk (pre-planning, rewriting) is real and unenforceable by test — correctly left to review |
| 5 · structured state only | KEEP · proven | the classifier refuses prose at the source, so the rule is enforced where it is read |
| 6 · classify | KEEP · proven | the best-tested part of the repo (`classify.test.sh`, 53KB, both directions per class) |
| 7 · route + the caps | **FIX** | the caps exist **only in prose** (`SKILL.md:420`, `FLOW.md:358`). No counter, no store, no test — and the "cannot count" admission is in those two prose files, not in `classify.jq`'s comments as this doc first said |
| 8 · escalation payload | KEEP · unproven | 8 rows carry a human's own words (7 at authoring; this run's own label made the eighth), so the channel works; nothing measures whether a payload was answerable without opening the repo |
| 9 · the plan gate | KEEP · proven | 61 assertions; **3/3** agreement where labelled and **4/4** on exception escalations (~~2/2~~ at authoring). The plan gate has now run **4 judged / 4 escalated by the exception rule — 50%** (~~42%~~, and ~~40%~~ at authoring). The counts are given because the percentage is derived from them: the earlier 42% was computed from 3 escalations and survived a correction that updated its own sibling ratio to 4/4 in the same sentence — two figures from one pair of counts, disagreeing. The pass-through fear is disproved, not assumed |
| 10 · record twice | **FIX** | the step with the most measured failure history, and it still refuses unscoreable rows — but capture is worse than this doc first claimed. **11 of 22** rows carried a non-null verdict *and* snapshot when this was verified, and **14 of 25** by the time Gate A re-checked it — the ratio is the claim, not the pair of integers — ~~17 of 22~~ was the original figure, and it counted rows that merely *have* both keys; 5 `shadow` rows and 1 `act` row carry no verdict at all. Separately, the store resolves from `lib/priest-lib.sh`'s own directory, so the same command run from a worktree writes a different ledger — see ranked action 2 |
| 11 · loop | KEEP · proven | trivially, and it is where 2f being inside the loop is enforced |
| 12a · final review (G7) | KEEP · unproven | 3 rows / 2 runs, **all `delivers`** — the numerator has never been exercised. Cost is 1 spawn on the measured heavy run, against 6 for the Phase-4 review and 4 for Gate B — so removal cannot be argued on cost. (COST.md says 14 spawns while its own table sums to 15; the discrepancy is COST.md's, not this reading's.) |
| 12b · retrospective | **FIX** | 2 rows, `context_gaps: []` on **both**. The field carrying the step's whole purpose has never been populated |
| 12c · report | KEEP · proven | `analyze.test.sh` enforces R3/R4/R5/R9, including that section 3 prints `none` rather than vanishing |
| 12d · offer suggestions | KEEP · unproven | the step whose output is *changes to other repos* **leaves no trace at all**. No store, so no count of offered vs applied |
| 12e · offer to send | KEEP · proven live | `telemetry_endpoint` has no *default*, but it **is configured on this machine**, so the step is live rather than inert and the `send` item belongs in the Phase 0b prompt. The dispatched run that produced this correction wrongly omitted that prompt item by reading the registry default instead of the resolved value |
| 12f · close with open decisions | KEEP · proven | short, and the only thing it can get wrong (re-asking) is what it exists to report |
| stop conditions | KEEP · proven | eight, each mapping to a classifier branch or a non-negotiable |
| invariants | KEEP · **one gap** | the single-egress claim is asserted against `curl`/`wget`/`nc`/`socat`/`/dev/tcp` — and `bin/priest-release` runs `git push` |

**No step in the flow is redundant.** The removable weight is all *outside* it:
eight built commands that neither `SKILL.md` nor `FLOW.md` reference, one of them
`NOT IMPLEMENTED` and one whose header describes behaviour it does not have.

---

## Ranked actions

Ranked by leverage, in the repo's own suggestion format. Each names the failure it
prevents, because one that cannot is not worth approving.

```
[bug] tests/run-all.sh — export PRIEST_ERROR_LOG to a temp file for the whole suite
  prevents: the test suite destroying the only instrument that measures which
            refusals real people hit. ~/.claude/priest/errors.jsonl sits AT its
            1000-row cap (lib/priest-lib.sh:182), so every write evicts the oldest
            row. Measured directly during this verification: one bare full-suite
            run left the file at 1000 lines while its OLDEST timestamp advanced
            16:38:51 → 16:39:49, and the window has since rotated further. Top
            `die` messages are dominated by fixtures ("label must be one of…" x58,
            "unknown op 'not-a-real-op'" x25) alongside 56 rows of
            "decisions.jsonl not found", which this run's own worktree invocations
            produced.
  scope:    priest, one line. tests/error-capture.test.sh already sets the var
            per-invocation, so the pattern exists — it is simply not applied suite-wide.
  evidence: PRIEST_ERROR_LOG=<scratch> bash tests/run-all.sh   # → all suites passed,
            exit 0, real-log sha byte-identical, 85 rows diverted. The prescription
            works where the suite is runnable; verified twice.
            grep -rln 'PRIEST_ERROR_LOG' tests/     # → 1 file of 35
            AND the sharpest evidence of all, produced by this review against
            itself: **47 rows in the log right now carry this review's own worktree
            as their cwd**, in a single burst from 18:07:05Z to 18:08:24Z. That was
            one bare `tests/run-all.sh`, run during AC pre-flight to establish an
            honest baseline, before the redirect discipline was in force. A review
            whose stated acceptance criterion was "the real error log is neither
            written nor trimmed by this run" polluted it 47 rows deep in its second
            phase, and the criterion's own baseline was re-pinned afterwards, so the
            check could not see it. The Gate A verifier found it by reading the log
            instead of the claim. If the instrument is this easy to damage while
            actively trying not to, a one-line export in the suite is not optional.
  ladder:   NO — the error log feeds a usability reading (which refusals people hit),
            not the calibration corpus. Fix it to keep that instrument alive, not to
            move Step 1.

      ~~Original evidence: 1000 rows spanning 70 MINUTES (16:29–17:39 today).~~
      **Superseded, not withdrawn.** The mechanism holds and is now proven more
      cleanly (the line count stays pinned at the cap while the oldest timestamp
      advances). A fixed timestamp window was never a stable claim: it rotated
      three times during this run, partly because a concurrent `/priest` session
      writes to the same file. The die-message counts moved with it —
      45/37/12 → 58/25 plus the 56 worktree rows.

[bug] priest's four stores resolve from lib/priest-lib.sh's own directory, so any
      command run from a worktree reads and writes the wrong files
  prevents: silently losing decision rows — the failure Step 10 exists to prevent,
            arriving by a door the step does not watch. `priest_repo_root()`
            (lib/priest-lib.sh:21-23) resolves from the library's own path, and
            `log`, `retro_log`, `final_review_log` and `repo_store` all default to
            `(repo)/…`. So `priest-decide` run from a linked worktree appends to a
            NEW `decisions.jsonl` inside that worktree — gitignored, invisible to
            `--stats`, and deleted with the worktree. The dispatched run that
            verified this doc had to pin `PRIEST_LOG` by hand to avoid exactly that.
            It also takes 11 test assertions down: 10 in error-capture.test.sh and
            1 in lurker.test.sh fail in a worktree and pass in the main clone.
  scope:    priest. Either resolve the stores from the git common dir rather than
            the library path, or refuse to write when the two differ and say so.
            Not a one-liner, and the choice between those two is a real decision.
  evidence: main clone → `priest-send --decisions-only --dry-run` exits 0, 28383-byte payload
            worktree   → the same command exits 1: "no log at
            /Users/sergeylabut/project/priest-flow-review/decisions.jsonl — run priest-shadow first"
            56 rows of that same failure sit in the error log right now
            ~~bash tests/run-all.sh in a worktree → error-capture 10 failures,
            lurker 1; both suites green in the main clone.~~ **Superseded during
            this run, and the supersession is the strongest evidence yet.** While
            this review was being verified, an independent session landed
            **82fc688** ("fix(tests): make the suite pass in a fresh worktree"),
            after which the suite passes in a worktree — re-run here: `all suites
            passed`, exit 0. But read what that commit says it fixed: *"the commands
            under test resolve `decisions.jsonl` from the repo root, and that file
            is gitignored. Present with run history, absent everywhere else."* That
            is this finding, reached independently. It touched neither
            `lib/priest-lib.sh` nor `bin/priest-config`: the **tests** were made
            robust around the defect, and the defect is untouched. Re-verified after
            merging that commit — `priest-send --decisions-only --dry-run` still
            exits 1 in a worktree and returns a 33 KB payload in the main clone, and
            `priest_repo_root()` still resolves from the library's own directory.
            AND, observed live while this review was being verified: a SECOND,
            unrelated /priest run (branch fix/adapter-resolution-one-place, in its
            own worktree) wrote 35 rows into the same error log in one window, of
            which the majority are this exact failure — "no log at
            .../.claude/worktrees/fix-adapter-resolution-one-place/decisions.jsonl
            — run priest-shadow first". The defect is not hypothetical and not
            confined to this review's setup; it is happening to other runs now.
  ladder:   **YES — this is the critical path.** Every dispatched run lives in a
            worktree, and a decision logged there lands in a file that is invisible to
            --stats and dies with the worktree. Step 1's exit criterion waits on
            labelled decisions from dispatched runs; this is the hole they leak through.

[bug] tests/run-all.sh — invoke priest-contract-drift with --loaded, or say in one
      line why the suite cannot
  prevents: the suite passing a check that says, in its own words, that it is "not
            a clean bill of health". Run bare the checker verifies the vendored
            copy, exits 0, and prints that the LOADED version was not verified —
            so a genuine drift in the plugin this session actually runs would pass
            the suite silently. That is the failure `--loaded` exists to close, and
            the suite is the one caller that never passes it.
  scope:    priest, one line in tests/run-all.sh (or one NOTE), plus the doc that
            already says `--loaded` is "not optional in practice".
  evidence: bare        → exit 0, "in sync for <vendored path> — but the LOADED
                          version was not verified… Re-run with --loaded <path> to
                          close that gap." Plus the suite's own line: "NOTE: the
                          data checks did NOT run — only prose was compared to prose."
            --loaded X  → exit 0, "in sync", commit 4715760 matches the pin, 24 ok
                          / 0 warn (~~17/17 ok~~ — that figure was never counted at
                          any invocation: bare gives 19 ok / 4 warn, `--loaded`
                          gives 20 / 0, `--loaded --scan` gives 24 / 0. Found by the
                          Gate A verifier counting them.)
  ladder:   NO — hygiene. A drifted contract would mislead a classification, but
            nothing here blocks the label supply.

      ~~Original action: run `--repin`, then commit lib/priest-lib.sh +
      docs/CONTRACT.md.~~ ~~Second version: "the suite reports DRIFTED on a
      resolution gap", evidenced as "bare → exit 3, DRIFTED".~~ **Both withdrawn,
      and the second one is this review's own worst error.** The `--repin`
      prescription was wrong because the exit 3 came from a stale `VENDORED`
      tree_sha, which `--repin` refuses by design, and which the user had already
      fixed in **32654b5**. The second version then quoted that same pre-fix exit 3
      as *current* evidence for a brand-new action — but 32654b5 landed at
      17:38 UTC, before the verification pass began, and a bare invocation has
      returned exit 0 ever since. **Stale evidence presented as freshly measured,
      inside the document whose entire subject is unverified claims.** Caught by the
      Gate A verifier re-running the command rather than reading the doc. The
      surviving finding is the narrower one above: exit 0 with a self-disclaimed
      warning is still the wrong thing for a test suite to accept.

[improvement] A cap reading — Step 7's counts, derived from the log priest already writes
  prevents: the only place priest has ACTING authority being bounded by the
            dispatcher's memory. "crash → resume at most twice" and
            "loop-budget-ack → grant at most once" appear in SKILL.md:420/:422
            and FLOW.md:358/:360 and NOWHERE ELSE: no counter, no store, no test. The
            "cannot count" admission is in those two prose files too — not, as
            this doc first said, in classify.jq's own comments. A resumed session
            starts the count over at zero and nothing notices.
  scope:    priest. The data is already there: decisions.jsonl rows carry
            (repo, run, surface), so the count is one jq — a `bin/priest-caps
            --repo --run` reading, or a per-run block in priest-analyze.
  evidence: grep -rn 'by_surface' bin/   # → only priest-census:124, a GLOBAL tally;
            (four hits, all in that one file: :74, :85, :124, :136) — every one a
            GLOBAL tally; no per-run per-surface counter exists in bin/ or lib/
            jq per-surface counts: crash x1, convergence x3 (three DISTINCT runs),
            gate-b-self-inflicted x1, loop-budget-ack x0 — no violation yet, so this
            is an unrealised risk, not a live defect
  ladder:   NOT YET — the caps bound priest's ACTING authority, which is Step 2's
            subject. It becomes critical the moment Step 1 exits, and not before.

      ~~Original evidence: `grep -rn 'at most twice' bin/ lib/ tests/` → nothing.~~
      **Replaced.** That grep returns nothing because the source writes
      `resume at most **twice**` with bold markers, so it would report "nothing"
      even if the caps were fully implemented — it tested the phrasing, not the
      mechanism. The conclusion survives the corrected probe; the proof offered
      for it did not.

[bug] Decide what `gleaner` is, and make the docs and the key agree
  prevents: a built stage nobody can reach. skills/gleaner/SKILL.md, bin/priest-report,
            lib/schema/report.schema.json and a `gleaner` config key all exist;
            SKILL.md references gleaner ZERO times and FLOW.md Step 3 says "the two
            optional stages". So the key is unread at run time and stage 3 runs only
            if a human types the command.
  scope:    either wire it into Step 12c and the Step 2 prompt (it writes no decision
            row, so it grants no authority and needs no gate), or state that it is
            out-of-band and retire the key. Both are small; leaving it is the
            expensive option.
  evidence: grep -c gleaner skills/priest/SKILL.md   # → 0
            grep -rn gleaner bin/ | grep -v priest-report   # → the registry only
  ladder:   NO — a stage writes no decision row by design, so it cannot move the
            criterion in either direction.

[improvement] 12b — distinguish "the reviewer returned no gaps" from "there were none"
  prevents: the retrospective's whole purpose going unrecorded while reading as
            clean. Both rows on disk carry context_gaps: [], so the field that
            answers "what did nobody know at Phase 1" has never once been populated —
            and a null is indistinguishable from a genuine zero, which is the exact
            distinction this repo makes for flags_raised.
  scope:    priest-retro renders the two differently; 12a's brief makes the block
            mandatory rather than additional.
  evidence: jq -c '{run, context_gaps}' retro.jsonl   # → [] on both rows
  ladder:   NO — 2i is an ungated parallel track (ROADMAP R0-R2). Real, but it feeds
            the retrospective's own cell table, not Step 1.

[improvement] Give 12d a trace
  prevents: the one step whose output is a change to ANOTHER repo leaving no record
            of what was offered or accepted. Every other step in the flow writes
            somewhere; this one writes nowhere, so "were the suggestions any good"
            is unanswerable in principle.
  scope:    an `op` in operations.jsonl (the vocabulary is closed, so this is a
            schema + registry + test commit) — which is also the correct store:
            applying a suggestion is an operator action with no absent human, so it
            is unscoreable and must not touch decisions.jsonl (R49).
  evidence: operations.jsonl does not exist; priest-amend and priest-withhold have
            never been invoked
  ladder:   NO — suggestions are out-of-band by AP1 and never touch the corpus.

[improvement] Restate the single-egress invariant to match what the test checks
  prevents: a true claim being read as a wider one. bin/priest-release runs
            `git push origin HEAD` and `git push origin v<X>`;
            tests/no-silent-invocation.test.sh greps curl|wget|nc|telnet|ncat|socat
            and /dev/tcp, so a push passes it. The release tool pushing priest's OWN
            tags is defensible — the wording "the only command that can open a
            socket" is what is not.
  scope:    one sentence in CLAUDE.md and FLOW.md ("no command transmits RUN DATA
            except priest-send"), plus naming priest-release in the test as a
            deliberate exception.
  evidence: grep -n 'git push' bin/priest-release ; sed -n '215p' tests/no-silent-invocation.test.sh
  ladder:   NO — wording. Nothing measured changes either way.

[improvement] Retire or re-scope the eight unwired commands
  prevents: dead weight reading as capability. Neither SKILL.md nor FLOW.md mentions
            priest-census, priest-harvest, priest-inquest, priest-plan-summary,
            priest-purge, priest-reconcile, priest-release or priest-sustain.
            Two are worse than unused:
              · priest-reconcile — its own header says "NOT IMPLEMENTED; refuses."
              · priest-sustain — header says it "Resumes a run by invoking the
                plugin's own resume mechanism"; the code prints the commands and
                exits 0, --directive only echoes to stderr, and RESUME_AT /
                REPO_STORE are computed and never used. Its tests assert that it
                exists and has a --help.
            priest-inquest was the top producer of `err` rows — ~~414 of 694~~ at
            authoring, 176 of 481 at this run's self-verify. ~~The ordering is what
            holds, not the counts.~~ **That is now falsified too:** a Gate A re-run
            of the same command returned `173 priest-rework, 79 priest-void-floor,
            77 priest-inquest` — inquest is **third**. Nothing in this cluster
            survives except the direction: a large share of `err` rows is shell
            control flow rather than defects, and which command leads is an artefact
            of what ran most recently before the 1000-row window rotated.
  scope:    a short "out-of-band commands" section for the ones that are real tools
            (harvest, census, purge, report, estimator, prior-art, rework,
            void-floor), a header fix for sustain, and a decision on reconcile.
  evidence: the inFLOW/inSKILL/hasTEST sweep in "Method" below
  ladder:   NO — dead weight, not a blocker. Worth noting that priest-inquest is the
            top err-row producer, so retiring it also quiets the log.

[question] `kind=err` is not measuring what it claims
  prevents: nothing yet — this is a reading, not a fix, and it needs a decision.
            The design says `die` is a usability signal and `err` is "a defect,
            nobody was expecting this". ~~425 of 694~~ originally; on one reading of the
            log, 193 of 481 `err`
            rows are a bare `return 1` / `return 2`, and most of the rest are
            command substitutions that legitimately fail (`ROWS="$(collect | jq …)"`,
            jq calls carrying 2>/dev/null). So `err` is largely recording shell
            control flow.
  scope:    unknown until the log is clean — which is why the first action above
            comes first. Re-read the same query after one week of real use before
            changing the recorder.
            CAVEAT ON EVERY FIGURE IN THIS CLUSTER: the log is a 1000-row rotating
            window under active concurrent writes, so none of these counts is
            reproducible by a later reader — a Gate A re-run of this very query
            returned 95 of 415 within the hour. The DIRECTION (a large share of
            `err` is shell control flow) is the claim; the numbers are a snapshot
            and are marked obsolete in the ledger rather than presented as settled.
  evidence: jq -r '[.cmd,.kind]|@tsv' ~/.claude/priest/errors.jsonl | sort | uniq -c | sort -rn | head
  ladder:   NO — a reading about the recorder, and it cannot even be taken until the
            pollution above is stopped.
```

---

## Step-by-step detail

Only the steps whose verdict is not a clean **KEEP · proven** are argued below.
The rest are in the summary table with their evidence, and padding them out here
would train a reader to skim past the ones that matter (the repo's own **R16**,
applied to a review of itself).

### Step 1 — the four pre-flight checks · **FIX**

**Do we need it?** Yes, and the split it enforces is the valuable part: gate on
`exit 3` and on nothing else. Three specific traps are written down because each
was hit in a real session — a multi-option gate built from a finding that exits 0,
a gate on another run's history (unclearable, because the fix would mean editing a
run's state from outside it), and reading silence from the version check as
"up to date".

**Is it doing the job?** Partly, and the part that is not is live:

- ~~`bin/priest-contract-drift` exits **3** on this machine today, with every
  field-level check reading `ok`… **Action: `--repin`, commit both files.**~~
  **Retracted — and this bullet is the review's most stubborn error.** A bare
  invocation returns **exit 0** ("in sync … but the LOADED version was not
  verified"). The exit 3 came from before commit **32654b5**, which landed at
  17:38 UTC, before this verification began. The ranked action was corrected
  twice; *this* restatement of it survived seven review rounds, a Gate B pass and
  six checkers, because `known-false-check.sh` grepped for the literal phrase
  `repin, then commit` and this sentence words it differently. The checker now
  also flags any unstruck `exits **3**` near `contract-drift`. What survives is
  the narrower finding in ranked action 2: exit 0 with a self-disclaimed warning
  is still the wrong thing for a suite to accept.
- `tests/run-all.sh` invokes the checker with **no `--loaded` and no `--scan`**,
  and the checker says so itself: *"the data checks did NOT run — only prose was
  compared to prose."* The suite therefore cannot fail on the drift class that
  matters most. This is not obviously fixable in the suite (it has no clone to
  scan), but it should be stated once rather than discovered per reader.

**Anything holding it up?** `auto-update.test.sh` (63), `contract-repin.test.sh`
(38) and `plugin-root.test.sh` (34) — 135 assertions between them, all passing.
Strong on the mechanics.
Nothing tests the *gating rule* (that a `warn` does not become a question), which
is a judgement and correctly left to review.

### Step 2 — the one prompt · KEEP · proven, claim needs qualifying

**Do we need it?** Yes. The failure it prevents is documented in its own section:
six interruptions for one task, none needing anything the run produced.

**Is it doing the job?** The mechanism is right and well covered
(`one-prompt.test.sh`, 32 assertions, including that `apply_suggestions` refuses
`always` and that no key exists for any of the four hard stops). But the headline
claim — *"if every row resolves, there is no prompt"* — describes a **configured**
user only. On defaults, measured from the registry and from `priest-policy get`:

| Item | Default | In the prompt on a fresh install? |
|---|---|---|
| push | `ask` | **yes** |
| docs_update | `ask` | **yes** |
| release | `ask` | **yes** |
| apply_suggestions | `ask` | **yes** |
| send | `ask` | **yes on this machine** — the item is excluded only while `telemetry_endpoint` is unset. That is the *default*, but the resolved value here is a configured endpoint, so the fresh-install count is 4 and the count here is 5 |
| lurker / ripper / gleaner | `off` | no |
| auto_update | `background` | no |

So a first run prompts **four items**, and the zero-prompt path opens after four
`priest-policy` / `priest-config` commands. The step already names those commands
in the prompt, which is the right design. **Suggested wording change only:** say
"four on defaults, none once four keys are set" — a promise that reads as
unconditional and is not will be read as broken by the first user.

### Step 3 — the optional stages · **FIX + MISSING**

**`lurker` and `ripper` are fine.** Both have a validator that fails closed
(`--require-profile` exit 3 ⇒ re-gather; `--check` exit 0 means well-formed and
*not* approved), both are off by default, and `ripper`'s human gate has no
`--approve` flag to route around. `route-sources` passes 8 assertions.

**`gleaner` is the finding.** It is stage 3 in `PIPELINE.md` and in `CLAUDE.md`
("all three stages are off by default"), it has a skill, a validated artifact
schema, a deterministic half in `bin/priest-report` measured at 641 rows over the
60-run corpus — and:

- `skills/priest/SKILL.md` mentions it **zero times**;
- `FLOW.md` Step 3 is titled *"The two optional stages"*;
- the `gleaner` key in `bin/priest-config` is read by **nothing at run time**.

A key nobody reads is worse than a missing key: `priest-config set gleaner on`
succeeds, changes nothing, and reports success. Either wire it in — it writes no
decision row, so it grants no authority and needs no gate — or say it is
out-of-band and retire the key.

### Step 7 — route, and the caps · **FIX**

**Do we need the caps?** Yes, and more than any other line in Step 7: `answer` is
the *only* outcome where priest acts, and the caps are the entire bound on it.
"A third crash is a real problem, not a flake" is the failure being prevented.

**Is it doing the job?** Unknown, and structurally so. The caps live in exactly
two places — `SKILL.md` 2c and `FLOW.md` Step 7 — and:

- no counter is stored anywhere. ~~(`grep -rn 'at most twice' bin/ lib/ tests/` →
  nothing)~~ — **that probe was worthless**: the source writes
  `resume at most **twice**`, so the literal grep would return nothing even if the
  caps were fully implemented. The claim now rests on
  `grep -rn 'by_surface' bin/`, whose four hits are all in `priest-census`
  (`:74`, `:85`, `:124`, `:136`) and all **global** tallies that bound nothing per
  run;
- the classifier emits the class default and cannot count — stated in
  `SKILL.md:420` and `FLOW.md:358`, **not** in `classify.jq`'s own comments, which
  this doc originally mis-attributed;
- no test asserts any cap;
- a new session has no memory of the previous one's grants.

The corpus shows **no violation yet** — `crash` x1, `loop-budget-ack` x0, and the
three `convergence` rows are three *distinct* runs, each parked or escalated once.
So this is an unrealised risk, not a live defect. It is ranked third because the
data needed to close it is already on disk: rows carry `(repo, run, surface)`, so
the count is one `jq` away.

### Step 8 — the escalation payload · KEEP · unproven

The channel works: **8 rows carry a human's own words** in `human_reason` (7 when
this was written; the run that verified it recorded the eighth), and `--stats` reads
**7/8 agreement — 87%** over the labelled set. What is unmeasured is the
step's actual claim — that the payload is answerable from a phone. There is no
signal for that and probably should not be a metric; it stays a review property.
Worth noting only so the summary is not read as "verified".

### Step 10 — record twice · **FIX**

**Do we need it?** It is the only step that makes any later measurement possible.
Everything priest publishes about its own agreement rests on a row written at the
surface, and the run's own `assumptions[]` is what the human at the merge gate reads.

**Is it doing the job? Two ways, no.**

First, **capture is worse than this document originally claimed** — see the summary
row. The corrected figure is 11 of 22 rows carrying a non-null verdict *and*
snapshot at the time of verification, not 17 of 22. The original counted rows that
merely *have* both keys, which is a different question and a flattering one.

Second, and not visible from the ledger at all: **the store resolves from
`lib/priest-lib.sh`'s own directory** (`priest_repo_root()`, lines 21-23), so the
same `priest-decide` invocation writes to a different `decisions.jsonl` depending on
which working tree it runs in. From a linked worktree it appends to a file that is
gitignored, invisible to `--stats`, and deleted with the worktree. The run that
verified this document had to pin `PRIEST_LOG` by hand to avoid exactly that, and a
concurrent run on this machine was observed hitting it live. Ranked action 2 carries
the evidence.

**Anything holding it up?** `decide.test.sh` and `lifecycle-skills.test.sh` cover the
refusal rules — a `judge` or `escalate` row without a verdict is refused — and that
half works. Nothing tests which file the row lands in.

### Step 12a — the final review (G7) · KEEP · unproven

**Do we need it?** It is the only pass that reads the work rather than the run's
claims about it, and `ROADMAP.md` argues its ungating carefully: it decides
nothing, promotes no class, consumes no calibration corpus, writes nothing to the
run.

**Is it doing the job?** The plumbing is right — and better than the prose
promises. `bin/priest-final-review --tally` dedupes by `(repo, run)` and takes the
last row, so the three rows on disk correctly read as **2 runs**, and the recorder
warns when a run already has a verdict. That is 12a's "if it already ran, reuse the
result" enforced at the store rather than trusted to the dispatcher.

The unproven half: **all recorded verdicts are `delivers`**. Q3 is *"not reported —
n=2, below 5"*, which is the correct refusal, but it also means the negative path
has never been exercised: no `shortfall` has ever been recorded, so nothing
demonstrates the step can produce its own numerator, and nothing has tested the
hardest rule attached to it (that a `shortfall` is recorded and reported intact
while a standing `push` policy ships the branch anyway).

**Can it be removed on cost?** No, and this is worth stating because it is the
obvious objection. `COST.md`'s measured heavy run lists G7 at **1 spawn** against
6 for Phase-4 review and 4 for Gate B, in a run whose subagents totalled ≈911k
tokens. The final review is among the cheapest passes on the page.

### Step 12b — the retrospective · **FIX**

**Do we need it?** It answers the one question 12a does not: what nobody knew at
Phase 1 that the loop then discovered one round at a time. `RETROSPECTIVE.md`'s
own reading — that most required findings are `reopened` and most arrive after
round 1 — is the argument, and it is why the default hypothesis is *fix-induced*.

**Is it doing the job? Half.** Both rows on disk carry the derived arithmetic and a
`loop_cause` (`original-defect`, `coverage-claim`), which is the step working. Both
also carry **`context_gaps: []`** — so the field that holds the step's purpose is
empty on 100% of its rows. Two readings are available and the row cannot tell them
apart:

1. the 2h reviewer never returned the block (a collection defect), or
2. it returned gaps that **R42** dropped for want of a quoted finding (the rule
   working as designed).

The repo already makes exactly this distinction for `flags_raised` — null when no
clause could fire, rather than 0 — and the same treatment belongs here. Also worth
noting: both rows are `work_type: cli-text-pipeline`, so the cross-run cell table
`ROADMAP` R3 wants has n=1 cells and cannot yet be read.

### Step 12d — offer the suggestions · KEEP · unproven

**Do we need it?** Yes — the section's own argument is the right one: an analysis
that lists three defects and goes quiet has handed the user a to-do list and
called it oversight. The approval discipline around it (AP1–AP5, no `always`
value, the `dispatcher-only` label restated at the moment of approving) is the
most carefully specified part of Phase 3.

**Is it doing the job?** Unknowable as built. This is the only step in the flow
that **writes nothing**: no store records what was offered, what was labelled
`dispatcher-only`, or what the user accepted. So the question a reviewer would
most want to ask — were priest's suggestions any good — has no data behind it, and
`GOALS`' own "own-merits" discipline cannot be audited after the fact.

`operations.jsonl` is the right home (an applied suggestion is an operator action:
no absent human, no counterfactual answer, unscoreable, and therefore must not
touch `decisions.jsonl`), and it currently does not exist on this machine at all —
`priest-amend` and `priest-withhold` have never been invoked.

### Step 12e — offer to send · ~~KEEP · inert by default~~ → **KEEP · proven live**

Correct as specified. `telemetry_endpoint` has **no default**, which is the intended
design (no default endpoint, no bundled token, because pseudonymised is not
publishable) — so on a fresh install the step does resolve to *"say so in one line
and move on"* and the `send` item stays out of the Step 2 prompt.

~~And currently a no-op … worth recording so nobody reads "0 sends" as a defect
later.~~ **Corrected, and this is the review's sharpest self-inflicted error.**
`bin/priest-config get telemetry_endpoint` on this machine returns
`https://auto-task-plugin-admin.vercel.app/api/priest/ingest`. The endpoint **is**
configured, so Step 12e is live here, the `send` item **does** qualify for the Phase
0b prompt, and "0 sends" describes nothing. The mistake has a name worth keeping:
the original reading took the **registry default** for the **resolved value**, which
is exactly the two-column confusion the settings chain exists to prevent — and the
dispatched run that verified this doc repeated it, omitting the send question from
its own opening prompt.

One live consequence, restated honestly: `priest-send --errors` would today transmit
**1000 rows**, and the earlier claim that they are "test-suite fixtures" is only
partly right — the suite's deliberate failures are in there, but so are 56 rows of
`decisions.jsonl not found`, produced by this very run's worktree invocations. Fix
the first ranked action before anyone sends errors.

### The invariants — one gap

Seven of the eight assertions hold as stated. The gap:

> `ASSERT priest-send is the ONLY command in the repo that can open a socket.`

`tests/no-silent-invocation.test.sh` greps for `curl|wget|nc|telnet|ncat|socat`
and `/dev/tcp`. `bin/priest-release` runs `git push -q origin HEAD` and
`git push -q origin "v$NEXT"`. Both facts are fine; the sentence covering them is
not. It is priest's own release tooling, human-invoked, pushing priest's own tags —
so the fix is wording plus a named exception in the test, not a code change.

---

## Method, and how to re-run it

**The whole review re-runs in one command**, which is what the verification pass
added. It captures every observation afresh, so a reader never has to trust a
number in this document:

```bash
bash .crusher/docs/flow-review/artifacts/verify-all.sh      # capture everything
bash .crusher/docs/flow-review/artifacts/claim-ledger-check.sh      # AC1
bash .crusher/docs/flow-review/artifacts/claim-coverage.sh          # AC2
bash .crusher/docs/flow-review/artifacts/claim-correction-check.sh  # AC3
bash .crusher/docs/flow-review/artifacts/doc-discipline-check.sh    # AC9
```

**What the checkers still cannot do**, stated because a checker trusted past its
range is worse than no checker. The sharpest gap: **they cannot catch a stale
figure that survives as bare prose next to its own struck-through twin.** The
Phase-4 reviewer found exactly that — "the 12 surface classes absent" sitting one
line above "~~12 of 21~~ at authoring" — and proposed a guardrail asserting no
unstruck residue of a retracted value. It was built, and then removed: the residue
was the bare token `12` while the ledger's anchor is the phrase `12 of 21`, so the
check could never have matched the case that motivated it, and it raised ten false
positives against legitimate `at authoring` retractions on its first run. A check
that misses its own motivating instance and cries wolf at the honest ones is worse
than the gap it papers over, so the gap is recorded here instead and the class stays
a reader's job. `claim-coverage.sh` matches on the **deduplicated**
token set, so a figure accounted for once anywhere in the ledger counts as
accounted for everywhere in the doc — an uncorrected claim whose value happens to
coincide with a covered one would pass. Its exclusion rules are literal
enumerations of specific values under category labels, with overlapping lists,
rather than structural patterns that verify a token really belongs to its category
in context. ~~Neither gap is exploited today (the Gate A verifier re-derived the extraction by
hand and confirmed it).~~ **That assurance was itself too confident, and a later
reviewer falsified it from this document's own contents.** Step 9's cell asserted
`3/3` and `2/2` — figures carried from the original draft, never covered by any
ledger row, in the same sentence whose escalation *rate* was corrected. The
deduplicated-token coverage check reported them accounted for because the digits
`2` and `3` appear elsewhere in the ledger's prose. One of the two was stale
(`2/2` is now `4/4`). So the gap is not hypothetical: it was live, in this file,
while the file claimed it was not. Both gaps are the reason AC10 is judged by a
reader who did not write the claims rather than by the scripts alone — and that is
what caught this.

**Two traps the verification hit repeatedly, recorded because they cost real
time.** First, **a literal grep loses to the source's own formatting**, and in more
than one way. Searching for the plain phrase returns 0 against
`Four commands *outside* the flow` (markdown emphasis); `grep 'at most twice'`
returns 0 against `SKILL.md:420`'s `resume at most **twice**` for the same reason —
but it also returns 0 against `FLOW.md:358`, which writes `resume at most TWICE` in
**capitals**, a case difference and not emphasis at all. Three separate probes in
this document were wrong this way, each returned the answer the author expected,
and the first correction of one of them still got the cause half wrong. Second, **a resolved setting is not its
registry default** — reading the default for `telemetry_endpoint` produced the
single worst error in the original draft.

The individual commands, unchanged:

```bash
# the corpus
wc -l decisions.jsonl final-review.jsonl retro.jsonl
bin/priest-shadow --stats
bin/priest-final-review --tally
jq -c '{run, loop_cause, work_type, context_gaps}' retro.jsonl
jq -r '[.surface,.outcome,(.verdict//"-"),.mode]|@tsv' decisions.jsonl | sort | uniq -c

# the error recorder
jq -r '.kind' ~/.claude/priest/errors.jsonl | sort | uniq -c
jq -r '.ts'   ~/.claude/priest/errors.jsonl | sort | sed -n '1p;$p'
jq -r 'select(.kind=="die")|.message' ~/.claude/priest/errors.jsonl | sort | uniq -c | sort -rn | head
grep -rln 'PRIEST_ERROR_LOG' tests/

# the pre-flight
bin/priest-contract-drift; echo "exit=$?"

# defaults
sed -n "/^PRIEST_CONFIG_KEYS='/,/'\$/p" bin/priest-config | awk -F'|' 'NF>=4{print $1, $3}'
bin/priest-policy get push; bin/priest-policy get docs_update; bin/priest-policy get release

# is each built command in the flow, and is it tested?
for c in $(ls bin/); do
  printf '%-22s FLOW=%s SKILL=%s tests=%s\n' "$c" \
    "$(grep -c "$c" docs/FLOW.md)" "$(grep -c "$c" skills/priest/SKILL.md)" \
    "$(grep -rl "$c" tests/ | wc -l | tr -d ' ')"
done
```

## What this review did not check

Its absence would read as coverage, which is the same rule Phase 3's report
section 8 follows.

- **It did not read a diff.** Whether any step produced *good* work is 12a's
  question, and this review takes 12a's own verdicts at face value.
- **It did not drive a run.** Every claim about what a step does at a live surface
  comes from the rows it left behind, not from watching it.
- **It did not re-derive the published baselines** (Q1, Q4, A1's readability, the
  round arithmetic). Those are cited from `USE-CASES.md`, `ROADMAP.md` and
  `BLIND-SPOTS.md`, not recomputed, and where they are below the n-floor they are
  reported as refusals rather than as numbers.
- **It cannot separate "never fired" from "never needed"** for the surface
  classes absent from the corpus — **10 of 21**, since this run newly exercised
  `phase1-preapproval` and `plan-approval-exception` (~~12 of 21~~ at authoring). Their
  near-miss fixtures in
  `classify.test.sh` are the only evidence they behave, and that is a test, not a
  run.
- **It did not audit the adapter's own workflow** — only priest's supervision of
  it. `plugins/crusher/` has its own `RELIABILITY-AUDIT.md`.
- **`kind=err`'s real rate is unknown**, because the log it would be measured from
  is a 1000-row rotating window that this review, the test suite and a concurrent
  session were all writing to while it was being read. ~~It is currently 70 minutes
  of test output.~~ That framing is retracted above for the same reason the fixed
  timestamp window was: the span rotated three times during this run, and the log
  also carries 56 rows of this run's own worktree failures, so "test output" no
  longer describes it either. That is why the first action is to stop the pollution
  rather than to change the recorder.
