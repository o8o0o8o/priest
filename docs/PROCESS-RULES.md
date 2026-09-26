# PROCESS RULES — what recurring failures taught about *how* to work

> **Telemetry retired.** The decisions, retrospective, final-review and findings-ledger
> stores, and the twenty-one commands that read and wrote them, were removed. Passages
> below that name those commands or stores describe machinery that no longer exists;
> they are kept because the reasoning still explains why things are shaped as they are.
> What priest measures now is in [`METRICS.md`](METRICS.md): time to handover, extra time
> after it, tokens per step, and escalations per run.


Six rules harvested from **62 priest-crusher runs across 11 clones**. Each is here
because it recurred in **several** clones, not because it happened once — the
recurrence count and clone spread are stated with every rule, and they are the
only reason it earns a reader's attention.

**No rule was added by the 62nd run**, deliberately. It produced six findings that
would each have made a plausible-sounding rule, and every one of them was a fresh
instance of a rule already here. Adding them as new entries would have inflated the
file while telling a reader nothing new; the evidence went onto the existing rules
instead, and one of them got a sharper statement out of it. A harvest that only
grows is not being read.

These are the *process* half of the harvest. They are keyed to a **phase or a
round**, not to a path or a tool, which is what separates them from the other two
files:

| File | Keyed to | Shareable |
|---|---|---|
| **this file** | a phase, a round, a verdict — *how* you work | yes |
| [`PITFALLS.md`](PITFALLS.md) | a tool or language, with a reproducer | yes |
| [`LESSONS.md`](LESSONS.md) | a path in a specific repo | no — project-local |

**They do not auto-load.** They live in the repo so they are versioned,
reviewable and shareable — which is the trade: a file in `priest` is read when
someone reads it, where the same text in a personal `~/.claude/CLAUDE.md` loaded
in every session in every project. If you want them to bind everywhere, copy them
there yourself; that is a personal-configuration decision and not this repo's to
make for you.

**A rule that stops matching should be deleted, not kept out of politeness.**

---

- **A test a mutation does not fail is not a test.** *(23 entries, 6 of 11
  clones — the newest from `priest` itself.)* Measured failures: an assertion that
  "passes vacuously when BOTH extractions are empty", a `P4_DEFER` constant whose
  garbage-mutation left the suite at 235/0, a `--` whose removal left the suite
  green. When you add or change an assertion, break the thing it guards and
  confirm the test goes red. If it stays green, you wrote a comment with syntax.

  **A test that SKIPS is the same failure wearing a politer face, and it needs a
  convention rather than vigilance.** 26 files in `tests/` could not run without
  `jq`, `git` or `shasum` and each said so — then `exit 0`, which the runner cannot
  tell from a pass. On a machine without `jq` the suite printed `all suites passed`
  while a third of its assertions were never attempted. Nothing had gone red,
  because nothing had run. **The convention in this repo: a skip exits `77`** —
  Automake's code, chosen over `3` because the suite already spends that on
  contract drift. `tests/run-all.sh` still reports any skip as `INCOMPLETE` and
  names the files rather than printing `all suites passed`, which is the half that
  matters; `tests/skip-convention.test.sh` checks that each file honours the
  convention. It was deleted with the doc-consistency suites and then written
  again, for the reason its own header gives; this sentence said "was deleted"
  for the whole of the window in between and past the end of it.

  The general form, which is what makes this a
  process rule and not a repo detail: **when a test declines to run, the mechanism
  that reports it must have somewhere to put that answer other than "passed".**

- **First-match anchors and grep-anywhere checks break the day a second match
  appears.** *(19 entries.)* `^### Step 0 —` awk anchors became order-dependent
  when a second such heading arrived; a presence check that greps a whole file for
  a token passes on any occurrence, including the one inside a comment. Anchor on
  something unique, or assert the count.

- **A fix in round N is the most likely cause of the round N+1 finding.**
  *(12 entries, 6 of 11 clones — the four newest from one run, so the clone spread
  was not recomputed and is stated as it was.)* Recorded as "half-applied",
  "regression from my own round-2 fix", "reintroduced", "4 required, all
  self-inflicted by earlier fixes in this run". Before re-running a gate,
  re-verify the delta you just wrote — not the original defect, which is the thing
  you are already looking at.

  **The four newest are one run, and they share a shape worth naming: a fix
  applied to one of two symmetric paths.** A rate gated in the renderer but not in
  the structured output. A file-population fix applied to one of two input flags.
  A guard computed over already-filtered data, so it could not fail. A fix whose
  stated cause was never reproduced at all. Every one passed its own review round
  and was caught by the *next* one. So the sharper form of this rule: **when a fix
  touches something that exists twice — two output modes, two input paths, two
  copies of a rule — the second one is where the finding will come from.** Grep
  for the sibling before declaring the fix complete.

- **Doc and test figures go stale the moment the tree they were measured on is
  superseded.** *(9 entries, 3 clones.)* Counts in a README, an assertion tally, a
  comment quoting a threshold: re-measure against the final tree at the end, never
  trust the number you wrote mid-run. The two newest are from one run that wrote an
  assertion count into `CLAUDE.md` at its midpoint and had to correct it at
  handover, because its own later review rounds added the tests — the number was
  right when written and wrong by the time it shipped.

- **A "weakly-satisfied" verdict almost always means no fixture discriminates the
  criterion.** *(13 entries, 5 clones.)* Do not argue the verdict — add the
  fixture that would fail if the behaviour regressed, and re-run.

- **Evidence not written down is evidence a verifier will re-derive, and may
  contradict.** *(2 entries.)* A live-method check with no persisted artifact read
  as a recording failure rather than a pass. Save the artifact at the moment you
  observe it.

---

## Provenance

Harvested by a `jq` sweep over `.priest/priest-crusher/*/STATE.json` across clones, filtering
`history[]` on `result` ∈ fail/drift/reopened, plus `gates.code_review.deferred[]`
— 70 unique entries plus 16, classified by hand. `followups[]` is deliberately not
a source: 436 entries exist and a sample found 18 of 20 to be file-and-line
specific deferred defects, which `bin/priest-prior-art` (retired) already serves keyed by
path. See [`LESSONS.md`](LESSONS.md) for the full classification and the two other
negative results.
