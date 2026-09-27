# priest-prowler — running the stage

The QA stage of the dispatched pipeline, after the workflow and before
`priest-gleaner`:

```
priest-lurker → priest-ripper → split gate → priest-crusher (per child) → priest-prowler (local → preview) → priest-gleaner
```

The main protocol, `../SKILL.md`, sends you here at a child run's **landing
surface** — `merge-gate` or `push-prompt` — after the final review (§2h) and
**before** you act on that surface. The stage itself is
`skills/priest-prowler/SKILL.md`; this file says only how `/priest` runs it and
what `/priest` does with what it returns. `/priest-prowler` typed alone needs none
of this (**AP3**).

## The key — `prowler_rungs`, and `off` skips the stage

The stage has one key, `prowler_rungs` in `bin/priest-config`, with four values:

| Value | What runs |
|---|---|
| `local` (default) | the local rung only |
| `preview` | the preview rung only |
| `both` | local, then preview |
| `off` | **nothing — the stage is skipped** and no prowler report is written |

Read it in the `prowler-start` step below, at each rung's point. It is **not** a
`PRIEST_STAGES` row: the registry's stages carry an `on/ask/off` key and a
`priest-dispatch` transition, and this one carries neither. So the stage does not
appear in Phase 0's `stages=` clause or in a recorded `stage_plan`, and it emits
no `priest-dispatch` event line — `--stage-start` refuses a name the registry
lacks. Priest's own `stopped at` line, and the escalation below, are what the
transcript shows of it.

## When it runs — once per child, at the landing surface

- **Local rung** — at the child run's **first** landing surface (`push-prompt`
  or `merge-gate`), and again at the first landing surface after a directed fix —
  never at a second surface of the same pass. The work is committed, nothing has
  landed, and the run is paused and still resumable, so a fix can still be a
  directive to it.
- **Preview rung** — at the **first stop the run reaches after the push**,
  whatever its surface, `terminal` included, before you act on that stop. With no
  reachable preview, the rung is recorded `reached: false` with every mode
  `not-assessable`, never skipped silently.
- **Prod rung** — not here. It runs after merge and deploy, re-entered through
  `/priest-resume` (`skills/priest-prowler/references/prod.md`). Nothing polls.

Run `prowler-start` once per rung, and hand the subagent only the rung it is at
and `prowler_rungs` allows: `local` runs the first, `preview` the second, `both`
each at its own point, `off` neither.

## Running it — a subagent, handed what the change must do and never the plan

<!-- subagent-step:begin prowler-start returns=one-summary-line -->
*Subagent step `prowler-start`.* Handed: the dispatch id, the clone, the child's
branch, and any record the previous gate left for it, which it runs first. It runs:

```bash
bin/priest-config get prowler_rungs
bin/priest-dispatch --value-line <id> --repo <clone>
bin/priest-smoke check --repo <clone>
```

It returns **one summary line** — `prowler rungs=<value> · value=<yes|none> ·
smoke=<ready|not-assessable>` — and, as its **hand-on payload**, the value line
verbatim and the report path `.priest/dispatch/<id>/prowler-<branch-slug>.json`.
With `rungs=off` it returns that line and nothing else, and you spawn nothing.
<!-- subagent-step:end -->

Then spawn a **general-purpose** subagent whose prompt invokes
`skill:priest-prowler` (per *Every stage runs in a subagent* in `../SKILL.md`
Phase 0c). Hand it:

- the child's **acceptance criteria**, verbatim, from the approved split or the
  handover — never from `PLAN.md`;
- the value line from `prowler-start`, when there is one;
- the rungs to run, the branch or commit under test, and the report path;
- the regression baseline's directory, `.priest/dispatch/<id>/`;
- a `run_id` of `<dispatch-id>-<branch-slug>`.

**Never hand it the plan**, the run's `CONTEXT.md` or its `TRACE.md`. The stage is
steered by what the change must do; that is its whole value over a check inside
the run.

## What comes back, and how priest routes it

The stage grades each finding by the (a)/(b)/(c) test and sets `reopen`. **It
routes nothing; priest does.**

- **No finding with `reopen: true`** → go on and act on the landing surface as
  §2c says. Parked findings stay in the report for `priest-gleaner`.
- **Every finding with `reopen: true` escalates to the human.** No class of
  reopen is answered by priest. **Nothing measures agreement between priest's
  would-be answer and the human's for these** — the agreement corpus is retired —
  so there is no measurement a licence to route one could come from, and no
  promise is made here that one will. Ask with the §2d payload: the finding, its
  (a)/(b)/(c) grade, the rung, and the evidence path.
- **A fix is a directive that resumes the `priest-crusher` run** — the human's
  answer travels verbatim in the Phase 2 re-entry, and the run applies it to
  itself and re-passes its own gates. **Never a write to the run's `STATE.json`,
  its files or its branch from here**, which would break `reviewed_diff_sha` and
  the single-commit rule (`CLAUDE.md`, the invariants). After the fixed run
  reaches its landing surface again, the local rung runs again.
- **A run that is already `done`** cannot be resumed. The escalation says so
  plainly: the fix needs a new run, and priest starts none unasked.

## What it does not do

It writes **no decision row**: a stage decides nothing in a human's place. It
answers no gate — the landing surface is still answered exactly as §2c says, and
the merge gate is still never acked. The report is `identified`, stays under
`.priest/dispatch/<id>/`, and is never sent.
