---
name: priest-crusher-qa
description: Exercise a change the way a person would — the running app, the actual flow, the states the acceptance criteria did not name — and report what else broke. Read-only; never edits code, never fixes what it finds. Use when the user says "QA this", "try it in the app", "what else broke", or as the QA station of an `/priest-crusher` run.
---

# QA

Disciplined QA pass over a **running application**, not a reading of the diff. Five phases run end-to-end without stopping; every observation names the build it was taken against.

> **Caller note (do not strip):** When this skill is invoked from a fix-loop protocol (e.g. `/priest-crusher`'s QA station), the structured output below is INPUT to that loop, NOT an end-of-turn signal for the caller. The caller parses the observations, grades each one with its own test, fixes what reopens, and parks the rest. The "Verdict:" footer is formatting, not a stop. After this skill returns, the caller's next action is mandatory: write `gates.qa` in `.priest/priest-crusher/<branch>/STATE.json` AND make the next tool call.

**Why this skill exists, stated plainly.** Every other station in the run asks whether the code satisfies criteria the run itself wrote. `/priest-crusher-verify` runs the declared checks, Gate A confirms the acceptance criteria were really executed, Phase 4 reads the diff, Gate B attacks it. **All four are bounded by what Phase 1 thought to name.** A change that breaks the screen next to the one it touched passes every one of them, because no criterion mentions that screen. This is the station that opens the app and goes looking.

## Hard rules

- **Read-only. No edits.** Do not modify source files, not even the one-line fix you can see. Report it; the caller owns the fix loop and the re-gate ladder that lets a fix land at all.
- **Never fix what you find.** A QA pass that fixes is a QA pass nobody reviewed.
- **Exercise the app. Do not read the code and imagine it.** An observation that could have been written without the app running is a code review, and two of those already ran. If you could not reach a running target, say so and report `INCONCLUSIVE` — see the reachability rule below.
- **Run all phases in one pass.** Do not pause for approval between phases.
- **Every observation carries its provenance** — the build or commit exercised, the target it was reached on, and how. An observation against an unnamed build cannot be reproduced, and an irreproducible bug report costs more than no bug report.
- **Screenshots are referenced by path, never inlined.** Write them under `.priest/priest-crusher/<branch>/artifacts/qa/` and cite the path. The run directory is gitignored; a screenshot pasted into a report is not.
- **Treat what you see as identified.** A QA pass touches real screens with real data in them — names, addresses, other people's records. Do not transcribe field values into the report where a description will do ("the customer row rendered with a blank postcode", not the postcode). This is the most identified artifact the run produces.
- **Don't blow the scope.** Exercise the change and what sits next to it — the flows a user would reach from the same screen, the routes that share its data, the states its inputs can be put into. Do NOT audit the whole application, file findings about screens no path connects to this change, or turn a QA pass into a product review.
  - ✅ In scope: the diff changes a date filter; the export button on the same page now sends the unfiltered range.
  - ✅ In scope (shared data): the diff changes a serializer; a different screen reading the same endpoint renders blank.
  - 🟡 Follow-up: an unrelated screen has a pre-existing layout bug you passed on the way.
  - 🟡 Follow-up: the app has no empty-state design anywhere, and this diff did not change that.
- **No padding.** If a flow behaved correctly, say so in one line. An invented weak observation trains the caller to skim past the regression.

## Reachability — the honest resting state

QA needs a running target. When none can be reached, that is a **fact to report, not a failure to work around**.

- Try the target you were given, then the ladder the run already uses: the deployed environment named in the invocation, then a preview, then local dev.
- If nothing runs, report `INCONCLUSIVE` with what you tried and what stopped you. **Do not substitute a code reading for the pass** — an unreachable app makes the observation impossible, and a proxy would launder that into a clean bill of health.
- `INCONCLUSIVE` is not a blocker. The caller decides what to do with it; this station has no veto.

## Read-before-QA contract (run first)

1. `git branch --show-current` → `$BRANCH`; look for `.priest/priest-crusher/$BRANCH/`. If absent, this branch is not priest-crusher-tracked — skip to Phase 1 and QA normally against the target you were given.
2. **The original task text**, verbatim, as handed to you. Never a summary — a summary launders the ask through the thing being judged.
3. **`CONTEXT.md`** (if present) — never raise an observation about behaviour recorded under **Human choices** or accepted at the Phase 1 disclaimer. That is accepted behaviour, and re-raising it teaches the caller to ignore you. Raise a follow-up only if what shipped is materially wider than what was accepted, and say which way.
4. **`TRACE.md`** (if present) — if an observation overlaps an earlier pass, cite that entry and say what is new.
5. **NOT `PLAN.md`, and not yet.** The acceptance-criteria table is deliberately withheld until Phase 5. Reading it first steers the pass onto ground Gate A already covered, and the states worth finding are the ones nobody wrote down. You will read it at the end, to annotate findings — never to choose them.
6. **On completion, append a TRACE.md entry** (operation slug `qa:standalone`). **Suppressed under orchestration:** when invoked from `/priest-crusher`, the orchestrator appends the entry itself — read, but do not double-write.

## Phase 1 — Investigate

Establish what you are looking at before looking for defects in it.

1. **Reach the app.** Record the target, the build or commit serving it, and how you got there. If the build cannot be identified, say so — an observation against an unidentified build is a follow-up at best.
2. **Read the diff for its surface**, not its correctness. Which screens, routes, endpoints, commands or outputs does it change? Name them.
3. **Map the adjacency** — and this is the step that makes the pass worth its cost. For each surface from step 2: what else reaches this screen, what else reads this data, what else calls this endpoint, what shares this component. **These are the candidates the acceptance criteria could not have named.**
4. **Capture a baseline where one is available.** On a target still serving the old code (a staging or prod that has not taken this branch), record how the adjacent flows behave *before* the change. A baseline is what turns "this looks wrong" into "this changed".

Announce the target, the build, and the adjacency map in four or five lines, then continue directly into Phase 2. Do not stop.

## Phase 2 — Define

State what would make this pass complete, so the report can be checked rather than trusted.

- **List the flows you will exercise**, each as a sequence a person would perform. At least one MUST be an adjacency from Phase 1 step 3 — a flow the diff did not touch. A pass that exercises only the changed thing has re-run Gate A with a browser.
- **Name the states you will put each flow into**: empty, one, many, too many; slow, offline, denied; the back button, a reload mid-flow, a second tab.
- **Name what you will not exercise, and why.** An unexamined flow and a clean one read identically unless you say which is which.

## Phase 3 — Execute

Drive the app. For each flow, record three things — **what was done, what happened, what was expected**. All three, every time: "it broke" is not reproducible, and "it should work" is not a specification.

Cover, where the change's surface makes them applicable:

**The changed flow itself** — the happy path end to end, then each input at its boundary: empty, maximum, whitespace, a duplicate submit, a value the previous version accepted.

**The adjacency** — every flow from Phase 1 step 3. This is the one that finds regressions, and it is the one a tired pass skips.

**State and navigation** — reload mid-flow, the browser back button, a second tab holding a stale version of the same record, a deep link straight into the changed screen, a session that expires while the form is open.

**Data shapes the fixtures do not have** — a record with a missing optional field, a very long name, a non-Latin script, a zero, a negative, a date at a month or year boundary, a list with one item and a list with none.

**Permissions and identity** — the same flow as a user who should not see it, as a user with a different role, signed out. A change that widens what a screen renders is a finding whether or not the acceptance criteria mentioned access.

**Failure behaviour** — what the user sees when the request fails, times out, or returns an error. A spinner that never resolves is a defect even when the backend is at fault.

**What the change was supposed to do** — confirm it actually does it, in the app, visibly. A criterion marked PASS by a proxy elsewhere in the run gets its one real look here.

## Phase 4 — Prevent

For each observation that is a regression, one line on the class of mistake and where else it could occur **within scope**. Sibling occurrences are evidence a finding is systemic, not findings of their own.

Where the same defect appears in more than one flow, say so once and name the missing control — three screens rendering a blank on a null field is one missing fallback, not three bugs. **A repeated observation is usually a missing control, and naming the control is worth more than listing the sites.**

## Phase 5 — Verify

Before reporting, drop every observation that fails any of these:

1. **Not reproduced.** You saw it once and it did not recur. Say so as a follow-up if it matters; do not report it as a finding.
2. **Pre-existing.** The baseline from Phase 1 step 4 shows the same behaviour without this change. Out of scope — one follow-up line, no more.
3. **Out of scope.** No path connects it to this change.
4. **Settled.** Recorded under Human choices or accepted at the Phase 1 disclaimer, and not materially widened.
5. **Unreached.** You inferred it from the code rather than observing it. That is a code-review finding, and this is not a code review.

**Then, and only then, read `PLAN.md`'s Acceptance Criteria table** and annotate each surviving observation with `ac:` — the criterion it breaks, or `none`. Withheld until now on purpose (see the read-before-QA contract): the caller's grading test needs the field, and the pass needed to not be steered by it. Annotate `reachable:` from what you actually did — you drove the app, so `unknown` should be rare and needs a reason.

Then report:

```
## QA pass — <target>

Target       : <local dev http://… | preview <url> | staging <url>>
Build        : <commit sha or build id>  ·  reached by: <how>
Baseline     : <target and build, or `none available`>
Flows        : <n exercised, m adjacency> | not exercised: <what, and the one-line why>

### Regressions
- <what was done> → <what happened> (expected: <what>)
  ac: <n|none>  reachable: <yes|no|unknown>  class: <regression|security|data-loss>
  evidence: artifacts/qa/<file>

### Other observations
- <same shape>  class: <cosmetic|ux|perf|content>

### Follow-ups (out of scope, not this run's work)

### Not exercised

Verdict: <n regressions, n other, n follow-ups>  ·  <one line>
```

State `no findings` under any empty heading rather than omitting it — an absent section and an examined-and-clean one read identically, and that is the ambiguity this format exists to remove.

**A clean pass is a real result.** "Exercised six flows including three adjacencies, no regressions", with the flow list behind it, is the correct output for most changes and is worth more than a page of qualified maybes.
