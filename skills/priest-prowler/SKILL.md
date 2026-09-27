---
name: priest-prowler
description: Exercise a finished change the way a person would — on local dev, then the preview — in three modes (delivery, regression, smoke), clean up every item it created and prove the cleanup, and emit one validated report that grades each finding by the (a)/(b)/(c) test. Read-only over code and run state; never fixes what it finds. Use when asked to "QA this", "prowl this change", "what else broke", "smoke test the preview", or as the QA stage of a `/priest` pipeline.
---

# priest-prowler — walk the running app, touch nothing you cannot put back

A **stage**, not a workflow: it runs to completion and hands on one artifact
(`docs/PIPELINE.md`, the four stage obligations). It has no gates, records no
decision, and has no veto. It replaced the plugin's former QA skill,
whose five-phase method it carries below. The crusher's QA station is removed,
so `priest-crusher` neither calls this stage nor depends on it: a direct
`/priest-crusher` still runs every phase, and its Phase 7 preview check of the
acceptance criteria is unchanged.

**Callable alone.** `/priest-prowler` typed by a human, with no `/priest` in the
loop, runs every step below (**AP3**). Nothing here reads a dispatch record or
assumes one exists. What a dispatcher adds is only the inputs, already gathered.

**Why this stage exists.** Every station inside a run asks whether the code
satisfies criteria the run itself wrote. A change that breaks the screen next to
the one it touched passes all of them, because no criterion names that screen.
This stage opens the app and goes looking — and, unlike a QA pass inside the run,
it does so with fresh context and without the plan.

## Inputs — and the one it must never read

| Input | Used by | If it is missing |
|---|---|---|
| the **acceptance criteria**, verbatim | delivery | delivery is `not-assessable` |
| the confirmed **value statement** (who benefits, what changes, observable signal) | delivery | the value-signal half of delivery is `not-assessable` |
| the **smoke list** — the repo's checked-in critical paths | smoke | smoke is `not-assessable`, **never `pass`** |
| the **regression baseline** — captured on prod at run start, stored under `.priest/dispatch/<dispatch-id>/` | regression | see *Regression* below |
| the target(s) and the change under test (branch or commit) | every mode | ask the caller once; with no target, every rung is `not-assessable` |

**Never read the plan.** Not `PLAN.md`, not a decomposition's approach notes, not
the run's `CONTEXT.md` narrative of how it was built. The stage is steered by what
the change must *do*, never by how the run meant to *build* it — reading the plan
steers the pass onto ground the run's own gates already covered, and the states
worth finding are the ones nobody wrote down. The acceptance criteria are an input
in their own right; take them from the caller or the task text, not from the plan
file that also holds them.

## Rungs

Two rungs, in order: **local** (local dev, or a disposable render of the branch),
then **preview** (the branch's deployed preview or staging). Each rung is its own
entry in the report. A rung that cannot be reached is still recorded, with
`reached: false` and every mode `not-assessable` — an absent rung and an unreached
one must read differently. Never substitute a code reading for an unreachable
target; a proxy would launder "not observed" into a clean bill of health.

A third rung, **prod**, is not part of this pass: it runs after the change has
merged, re-entered through `/priest-resume`, and without a test account it is
public, logged out and read-only. Its contract — what it may touch, the
once-per-repo account question, and how it is armed and re-entered — is
[`references/prod.md`](references/prod.md). Never exercise prod outside it.

## Three modes, per rung

- **Delivery** — do the acceptance criteria hold in the running app, visibly, and
  does the value statement's observable signal appear? A criterion marked PASS by a
  proxy elsewhere gets its one real look here.
- **Regression** — do the flows adjacent to the change still behave as the
  baseline did? Map the adjacency first (what else reaches this screen, reads this
  data, calls this endpoint, shares this component). Compare against the prod
  baseline when one was handed in. Without one, a rung counts as a baseline **only
  when its identified build is the base, not the change**; if the build cannot be
  identified, regression is `not-assessable` — never a comparison of the new code
  against itself.
- **Smoke** — do the declared critical paths in the smoke list still work, end to
  end? Only paths on the list; no list means `not-assessable`, never `pass`.
  The list's format, where it lives, and how it is drafted and approved once are
  [`references/smoke.md`](references/smoke.md); `priest-smoke check` says whether a committed list exists.

Every mode ends in exactly one of `pass`, `fail`, `not-assessable`, and a
`not-assessable` always says why.

## Clean tests without losing quality

A prowl creates things — records, uploads, accounts, files, processes. Every one
of them is put back, and the putting-back is proved. These are rules, not advice:

1. **Tag everything you create** with `prowler-<run-id>` — in a name, a title, a
   field, a filename. `<run-id>` is the caller's, or `<branch-slug>-<UTC stamp>`
   when typed alone. An untagged creation cannot be found again, so do not make one.
2. **Keep a creation ledger.** Append each item to the rung's `ledger` at the
   moment it is created: its id, kind, tag and time. The ledger is written before
   the next action, not reconstructed afterwards.
3. **Capture evidence before teardown.** Screenshots, responses and logs are taken
   and written under the prowl's own directory first; teardown destroys the state
   they describe.
4. **Tear down in reverse** creation order, so dependents go before what they
   depend on.
5. **Verify the teardown.** Search the target for the tag. `verified` is true only
   when that search ran and found nothing. **A leftover is a finding** (class
   `leftover`) **and the rung cannot pass.** If the search itself cannot run — the
   ledger is unreadable, the probe errors — the teardown is unverified and the rung
   is `fail`, with a `leftover` finding whose `reachable` is `unknown`.
6. **No mocks for tidiness.** Do not swap in fake data or a stubbed backend to
   avoid cleaning up; a mock proves the mock. Prefer what makes cleanup real
   instead: a sandbox account, a transaction you roll back, a disposable database
   locally.
7. **Irreversible flows are `not-assessable`.** A payment, an email or message that
   leaves the system, a deletion nothing can restore, an external write — do not
   perform it to test it. Record the flow as `not-assessable` with the reason.
8. **Leave nothing running.** Stop every server you started and close every browser
   you opened, and record `processes_stopped`.

## Method — five phases, one pass, no pauses

This is the method the plugin's former QA skill defined, unchanged in substance.

1. **Investigate.** Reach the target; record the URL, the build it serves and how
   you got there. Read the diff for its *surface* (screens, routes, endpoints,
   outputs), not its correctness. Map the adjacency. Capture a baseline where a
   target still serves the old build.
2. **Define.** List the flows per mode, each as a sequence a person would perform —
   at least one regression flow the diff did not touch. Name the states: empty,
   one, many; slow, offline, denied; back button, reload mid-flow, a second tab.
   Name what you will not exercise, and why.
3. **Execute.** Drive the app. For every flow record what was done, what happened,
   what was expected. Cover boundaries, navigation, data shapes the fixtures lack,
   permissions (signed out, another role), and failure behaviour.
4. **Prevent.** One line per regression on the class of mistake and where else it
   could occur within scope. Repeated observations are usually one missing control.
5. **Verify.** Drop what was not reproduced, what the baseline shows pre-existing,
   what no path connects to this change, and what was inferred rather than
   observed. Then grade what survives.

**Every observation carries provenance** — the build, the target, how it was
reached. **Treat what you see as identified**: describe field values rather than
transcribing them.

## Grading — the (a)/(b)/(c) test, and nothing else

Grade each finding by the test at
`plugins/priest-crusher/skills/priest-crusher/SKILL.md` (the Gate B rule): it
**reopens** only if it (a) breaks an approved acceptance criterion, (b) is a
runtime-reachable regression or bypass, or (c) is a security or data-loss path.
Everything else is recorded with `abc: none` and `reopen: false`, whatever its
class. **Fail closed on doubt, not on absence:** a finding that touches a
criterion's behaviour but where you cannot tell *whether* it breaks it grades `a`.
A finding that plainly concerns no criterion is not in doubt, and grades by (b)
and (c) alone — `none` when neither applies. There is no second severity path.

Grading is not routing. The stage writes the grade; what happens next is the
caller's. Under `/priest`, every reopen escalates to a human — nothing measures
agreement that could license routing one without asking — and a fix is a
directive that resumes the workflow run, never an edit made from here.

## What it writes — one artifact, and nothing else

**Read-only over the code and over every run.** Never edit a source file, never
write a run's `STATE.json`, `TRACE.md` or any other file under a run directory, and
never fix what you find — not even the one-line fix you can see.

The stage writes exactly one artifact: a report conforming to
`lib/schema/prowler-report.schema.json`, at the path the caller names, or
`.priest/prowler/<run-id>/report.json` when typed alone, with its evidence beside
it under `.priest/prowler/<run-id>/evidence/`. Both are gitignored. The report is
`identified` and is never sent. The items it creates on a target are not writes of
the stage's: they are borrowed, tagged, ledgered and returned.

A rung's `verdict` is `pass` only when all three modes are `pass` **and** the
teardown is verified with zero leftovers.

State `no findings` under any empty heading of a human-readable summary rather
than omitting it. **A clean prowl is a real result**, and an invented weak
observation trains the reader to skim past the regression.
