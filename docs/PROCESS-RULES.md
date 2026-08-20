# PROCESS RULES — what recurring failures taught about *how* to work

Six rules harvested from **61 auto-task runs across 11 clones**. Each is here
because it recurred in **several** clones, not because it happened once — the
recurrence count and clone spread are stated with every rule, and they are the
only reason it earns a reader's attention.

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

- **A test a mutation does not fail is not a test.** *(22 entries, 6 of 11
  clones.)* Measured failures: an assertion that "passes vacuously when BOTH
  extractions are empty", a `P4_DEFER` constant whose garbage-mutation left the
  suite at 235/0, a `--` whose removal left the suite green. When you add or
  change an assertion, break the thing it guards and confirm the test goes red.
  If it stays green, you wrote a comment with syntax.

- **First-match anchors and grep-anywhere checks break the day a second match
  appears.** *(19 entries.)* `^### Step 0 —` awk anchors became order-dependent
  when a second such heading arrived; a presence check that greps a whole file for
  a token passes on any occurrence, including the one inside a comment. Anchor on
  something unique, or assert the count.

- **A fix in round N is the most likely cause of the round N+1 finding.**
  *(8 entries, 6 of 11 clones.)* Recorded as "half-applied", "regression from my
  own round-2 fix", "reintroduced", "4 required, all self-inflicted by earlier
  fixes in this run". Before re-running a gate, re-verify the delta you just
  wrote — not the original defect, which is the thing you are already looking at.

- **Doc and test figures go stale the moment the tree they were measured on is
  superseded.** *(7 entries, 3 clones.)* Counts in a README, an assertion tally, a
  comment quoting a threshold: re-measure against the final tree at the end, never
  trust the number you wrote mid-run.

- **A "weakly-satisfied" verdict almost always means no fixture discriminates the
  criterion.** *(13 entries, 5 clones.)* Do not argue the verdict — add the
  fixture that would fail if the behaviour regressed, and re-run.

- **Evidence not written down is evidence a verifier will re-derive, and may
  contradict.** *(2 entries.)* A live-method check with no persisted artifact read
  as a recording failure rather than a pass. Save the artifact at the moment you
  observe it.

---

## Provenance

Harvested by a `jq` sweep over `.auto-task/*/STATE.json` across clones, filtering
`history[]` on `result` ∈ fail/drift/reopened, plus `gates.code_review.deferred[]`
— 70 unique entries plus 16, classified by hand. `followups[]` is deliberately not
a source: 436 entries exist and a sample found 18 of 20 to be file-and-line
specific deferred defects, which `bin/priest-prior-art` already serves keyed by
path. See [`LESSONS.md`](LESSONS.md) for the full classification and the two other
negative results.
