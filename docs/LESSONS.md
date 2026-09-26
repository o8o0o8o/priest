# LESSONS — per-repo rules harvested from failed runs

> **Telemetry retired.** The decisions, retrospective, final-review and findings-ledger
> stores, and the twenty-one commands that read and wrote them, were removed. Passages
> below that name those commands or stores describe machinery that no longer exists;
> they are kept because the reasoning still explains why things are shaped as they are.
> What priest measures now is in [`METRICS.md`](METRICS.md): time to handover, extra time
> after it, tokens per step, and escalations per run.


**Read on demand, never loaded at session start.** Three files, three audiences:

| | Holds | Shareable |
|---|---|---|
| [`PROCESS-RULES.md`](PROCESS-RULES.md) | 6 cross-repo *process* rules, keyed to a phase or a round | **yes — anyone** |
| [`PITFALLS.md`](PITFALLS.md) | tool and language traps, each with a reproducer | **yes — anyone** |
| **this file** | rules keyed to a **path in a specific repo** | no — project-local |

Two tests separate them: **does the trigger name a phase, a tool, or a place?**
A phase or a tool is everyone's; a path is nobody else's business.

None of the three auto-loads. That is the deliberate trade for having them
versioned and reviewable in the repo rather than in a personal config file.

## How this file earns its place

Harvested from **61 priest-crusher runs across 11 clones** (largest four: 17, 9, 8 and
7 runs; the rest 5 or fewer). Of 70 unique `history[]` entries with `result` ∈ fail/drift/reopened,
plus 16 `gates.code_review.deferred[]`:

| Bucket | Count |
|---|---|
| Domain rule, mechanically triggerable — **this file** | ~16 |
| Process rule, recurrent across clones — [`PROCESS-RULES.md`](PROCESS-RULES.md) | ~6 |
| Task-specific defect, no reusable rule — stays in `followups[]`, keyed by file | ~45 |
| Already written down elsewhere | ~3 |

**Yield: roughly one rule per three runs.**

**`followups[]` is deliberately NOT a source.** 436 entries exist, and a 1-in-22
sample found 18 of 20 to be file-and-line-specific deferred defects
("this helper's reference-equality passthrough is not load-bearing",
"these CLI flags are unvalidated"). `bin/priest-prior-art` (retired) already serves those, keyed by file path.
Feeding them here would bury ~16 real rules under 400+ non-rules. The 436 is the
distractor, not the yield.

## Why prose and not a store

At ~16 entries the whole file is under 1.5k tokens — smaller than any sensible
retrieval budget, so filtering would cost more than loading. A JSONL store with
a schema, trigger predicates, specificity ranking and match-rate
disqualification solves a problem that starts at ~200 rules; at one rule per
three runs that is ~600 runs away. **Revisit when this file passes ~50 entries
and `grep` stops being enough** — not before, and not because the design was
already drafted.

Each entry is `TRIGGER` (mechanically checkable), the rule, and the evidence that
produced it. **No evidence, no entry** — same discipline as R25.

---

## priest-crusher-plugin

**Every path in this section is relative to `plugins/priest-crusher/`**, the vendored
plugin — not to this repo's root. The two tests named below are
`plugins/priest-crusher/tests/spec-inventory.sh` and
`plugins/priest-crusher/tests/enforcement-spine.test.sh`. **`enforcement-spine.test.sh`
is now run by `tests/run-all.sh`** — the runner gained a second loop over
`plugins/priest-crusher/tests/*.test.sh`, so the plugin's suite is no longer written and
never executed. **`spec-inventory.sh` still is not**, and the reason is the glob
rather than a decision: it is not a `*.test.sh` file, so nothing picks it up.
Written out because the bare `tests/…` form read as priest's own directory,
where no file of either name exists — so both triggers named an enforcer a reader
could not find, in the file whose whole discipline is "no evidence, no entry".

**TRIGGER — editing `plugins/priest-crusher/skills/priest-crusher/**/*.md`**
`plugins/priest-crusher/tests/spec-inventory.sh` is a **line-level conservation guard**: every non-blank
line of the pre-split spec must still exist somewhere, so the first legitimate
deletion or reword reports `MISSING` and reddens the suite. Fix it by adding the
line to `RETIRED_PREFIXES` with a per-line count — **not** by moving
`SPEC_BASE_REF`, which forgives every line the new base dropped, accidental ones
included. Counts matter: a heading that exists in both the CONTEXT.md and PR
templates is retired at 1 so the surviving copy stays under guard.
*Evidence: `execute-checkpoint` drift, "a FIFTH coupling surfaced only after the spec edits landed"; and `f3d74ad`, retired 83 → 90.*

**TRIGGER — editing `plugins/priest-crusher/CHANGELOG.md`, or anything that changes spine byte size**
`plugins/priest-crusher/tests/enforcement-spine.test.sh` pins three CHANGELOG figures against HEAD (the
spine byte size, the spine-guard assertion count, and the retired count). A
CHANGELOG edit is therefore never "docs-only", and a spec edit that moves the
spine forces a CHANGELOG edit that was not in the blast radius.
*Evidence: `execute-checkpoint` drift, "CHANGELOG.md was not in the plan's blast radius but had to change".*

**TRIGGER — editing `plugins/priest-crusher/skills/priest-crusher/SKILL.md`**
The spine has a hard byte ceiling (122,880 B; currently 122,499 with 381 B of
headroom). A section with no slack forces edits into lines the plan explicitly
said not to touch. Check `wc -c` before planning where the text goes.
Nothing holds the figure on the line above: `tests/spine-size-claims.test.sh` (deleted)
read it out of this file and compared it to the live `wc -c`, and it was deleted.
The figure had rotted to 122,842 while the file was 125,346 once already, so treat
it as stale until re-measured. The **cap itself** is still asserted, by
`plugins/priest-crusher/tests/enforcement-spine.test.sh`, which `tests/run-all.sh` now
runs — it is only the number quoted here that has no reader.
*Evidence: `execute-checkpoint` drift, "Plan task T2 said not to touch SKILL.md lines 604/608. Both were edited, for the byte ceiling".*

**TRIGGER — `git add` with a repo-wide pathspec, in a worktree**
A repo-wide intent-add makes the Phase-5 step-7 main-sync merge fail with
`Entry not uptodate`, exit 128. Reproduced with a negative control at RC=0.
*Evidence: `gate-b` reopened, 1 blocker.*

## priest

**TRIGGER — piping `priest-config show` into `grep`**
Its output is **indented**, so `show | grep '^send'` matches nothing and the
pipeline exits `1` — a working command read as a broken one. Read the block, or
use `priest-config get <key>`, which is the scripting form. This lived in
`skills/priest/SKILL.md` while Phase 0b resolved its table with `show`; that
phase now reads the `ask=` clause of `priest-preflight --resolve` and runs no
command, so the trap outlived its paragraph — the command is still there and the
`settings` skill still drives it.
*Evidence: a dispatched run piped `show` into `grep` and reported the setting as unset.*

**TRIGGER — editing `bin/priest-analyze` (retired) or `lib/*.jq`**
Fixtures that copy a **subset** of the tree (`bin/` + `lib/` only) break when the
command gains a module dependency: the adapter-module guard fails the command
before the behaviour under test is reached, so the fixture silently changes what
it pins. Copy `lib/*.jq` too, and record why.
*Evidence: 3 failures in `tests/analyze.test.sh` (deleted) at merge `3e8dfae`; the stub carried the stale comment "no adapters: analyze never classifies".*

**TRIGGER — `docs/CONTRACT.md` drift reported before a release**
The pin goes stale on every plugin release by construction. Do not fold the
update into a release commit: it records "verified against \<version\>" for a
contract nobody re-read, which is the laundering the drift check exists to
prevent. Update the pin as its own deliberate pass.
*Evidence: pin at plugin 0.32.0 while the plugin was at 0.39.0, every field check `ok`, during the v0.6.0 cut.*

**TRIGGER — writing a comment that begins "Measured:" anywhere under `tests/` or `bin/`**
State only what you actually ran. A comment asserting a *cause* is believed far
longer than the code around it, and a wrong one sends the next reader after the
wrong mechanism. The discipline that catches this is the one
[`PITFALLS.md`](PITFALLS.md) applies to itself: run the reproducer before shipping
the claim, and if it does not reproduce, the claim does not ship.
*Evidence: `tests/void-floor.test.sh` (deleted)'s drift block shipped `LC_ALL=C` on `comm` with the comment "Measured: mutating one alias produced exactly that empty diagnostic". Both halves were false. The empty output came from the inspection command — the suite was piped through `grep -E 'FAIL drift|only in'`, which matches the two header lines and not the indented table rows under them. Re-running the mutation with and without `LC_ALL=C` gives identical, correct output. The flag was kept as collation hygiene and the comment rewritten to say so; the general trap is now a `PITFALLS.md` entry.*

**TRIGGER — writing an `at` timestamp into `.priest/priest-crusher/<branch>/STATE.json` by hand**
Read it from `date -u` per write, or leave the field to the hook-stamped clock.
Hand-written ISO strings drift, and they drift *forward* — a plausible-looking
value that no longer measures anything. `lib/priest-lib.sh` already states the
principle for the enumerator's activity field: *"Narrated activity is not observed
activity."* The same trap applies one layer up, to the orchestrator's own writes.
*Evidence: a run whose history carried entries stamped 19:00Z–23:45Z, all written before the real 18:49Z. Order and content were correct; only the wall-clock values were invented. `actuals.duration_min` was taken from `.run-clock.json` (159 min) rather than from any narrated value, and nothing today reads history `at` — which is exactly why it went unnoticed.*

## Cross-repo — language and tool traps

**Moved.** These are properties of a *tool*, not of a place, so they are useful to
anyone and reveal nothing: they now live in [`PITFALLS.md`](PITFALLS.md) with a
runnable reproducer and a measured tool version for each — `jq`'s object-iterating
`[]`, `awk`'s silent over-scope and its UTF-8 abort, `perl`'s `alarm 0`, `sh -c`
word-splitting, and the eslint-in-a-nested-worktree recipe.

That split is the difference between the two files, and it is checkable: **if the
trigger names a path, it stays here; if it names a tool, it goes there.** One
candidate did not survive the move — the awk-interval rule failed its own
reproducer and was rewritten. See PITFALLS.md's admission bar.

## A front-end application repo

**TRIGGER — touching `.storybook/**`**
`.storybook/main.js` **rewrites** `.storybook/one-config.js` — a tracked,
generated file — at module load. Booting Storybook therefore dirties the tree,
which reads as self-inflicted drift.
*Evidence: `execute-checkpoint` drift, caught by Gate B rather than in-run.*

**TRIGGER — running `yarn lint --ci`**
Aborts on a duplicate eslint config rather than reporting, so a declared AC
verification method silently produces no result.
*Evidence: `gate-a` fail, AC9 weakly-satisfied.*

**TRIGGER — editing `package.json` resolutions**
An inherited `picomatch: 2.3.2` resolution conflicts with a `picomatch@^4.0.4`
requester via `eslint-config-next → eslint-import-resolver-typescript`.
*Evidence: parked followup.*

**TRIGGER — a recon `grep` for a vendor string, used to size the blast radius**
Files that consume the thing indirectly carry no literal marker, so the grep
cannot see them: the radius grew from 28 to 39+ files.
*Evidence: `execute-checkpoint` drift.*

## A Next.js marketing site

**TRIGGER — asserting on `<head>` element order, Next 16 / React 19**
The framework **hoists** `<link>` and `<script src>` above authored `preconnect`
/ `dns-prefetch` tags, so an authored-order assertion fails at a head offset
that looks arbitrary (5047 vs 2889/2968). Also: strip comments before any
element-position analysis — a `<script>` inside an `eslint-disable` comment
matched as an element.
*Evidence: `gate-a-ac` fail, d-head; and `self-verify` fail, iteration 1.*

## A Payload CMS application

**TRIGGER — importing into `src/pages/_page.js`**
It runs on the **client** too, so importing a `server/` module there pulls
server code into the browser bundle. The approved plan named it as the web-side
insertion point and it was not viable.
*Evidence: `execute-checkpoint` drift.*

## A PWA with lock-screen media

**TRIGGER — anything using a `data:` URL for media, or the Media Session API**
The CSP declares no `media-src`, so `default-src 'self'` blocks the silent MP3
that keeps the Media Session alive — which is the mechanism the lock-screen
feature depends on.
*Evidence: `execute-checkpoint` drift, "pre-existing CSP gap ... left unfixed, this run's PRIMARY lock-screen behaviour".*

---

## Maintenance

- **An entry with no evidence line gets deleted, not researched.**
- **A trigger that fires on everything is not a rule.** If you find yourself
  reading an entry on runs it does not apply to, narrow the trigger or drop it.
- Re-run the harvest before adding by hand — the same scan that produced this
  file is a `jq` pass over `.priest/priest-crusher/*/STATE.json` across clones, filtering
  `history[]` on `result` ∈ fail/drift/reopened.
- **Not every rule comes from a run.** Three of the sharpest entries here came
  from an ordinary session with no `STATE.json` at all, so a capture path wired
  only into priest-crusher's phases would have missed them.
