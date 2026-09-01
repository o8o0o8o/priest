---
name: crusher-verify
description: Verify that planned tasks are actually implemented. Use when asked to "verify implementation", "check the plan", "validate changes", "are all tasks done", or "run verification".
license: MIT
metadata:
  author: ai-workflow
  version: "1.0"
---

# Verify

Post-implementation verification. Checks that each planned task is actually implemented and runs available quality checks.

> **Working directory.** Plan, state, and run history live under the gitignored `.priest/crusher/<branch>/` root, where `<branch>` is the current git branch (`git branch --show-current`; if detached or not in a repo, fall back to a flat `.priest/crusher/`). When invoked inside an `/crusher` run, use the exact path the orchestrator references. **Never commit anything under `.priest/crusher/`.**

> **Caller note (do not strip):** When invoked from an orchestration protocol (e.g. `/crusher` Phase 3), the verification report is **INPUT returned to the caller**, not an end-of-turn. Do not address the user or suggest next commands (`/crusher-implement`, `/crusher-fix`) — the caller routes on the result (pass → advance; fail → fix-loop). When a human runs `/crusher-verify` directly, the suggestions below are appropriate.

> **Read-before-review contract.** If `.priest/crusher/<branch>/` exists for the current branch (`git branch --show-current`), read its history before verifying so you don't contradict settled decisions or miss a prior pass's open issue:
> 1. **`CONTEXT.md`** (if present) — the run summary + Human choices; don't report a regression against a behavior the user deliberately chose.
> 2. **`TRACE.md`** (if present) — prior verification/review outcomes; note (don't repeat) issues already recorded, and surface anything an earlier pass flagged but left open.
> 3. **`STATE.json`** (if needed) — gates, effort tier, parked follow-ups.
> 4. **On completion, append a `TRACE.md` entry** (operation slug `verify:standalone`) in the block format defined in the crusher orchestrator SKILL.md → "Persistent history & trace contract" → "TRACE.md format". **Suppressed under orchestration** — when invoked from `/crusher` Phase 3 (see the Caller note), the orchestrator owns TRACE.md writes; read, but do not append.

## Process

### 1. Load the plan

- Read `.priest/crusher/<branch>/PLAN.md`. If it does not exist, tell the user there is no plan to verify and stop.
- Parse all tasks (both checked and unchecked).

### 2. Verify each task

For each task in the plan:

- Read the files listed in the task.
- Use Grep and Glob to confirm the described change exists in the codebase.
- Assign a status:
  - **COMPLETE** -- the change is fully implemented as described.
  - **PARTIAL** -- some aspects are implemented, others are missing. Specify what's missing.
  - **NOT FOUND** -- no evidence of implementation.
  - **SKIPPED** -- task was intentionally skipped (noted in plan).

### 3. Run quality checks

- Read `CLAUDE.md` or `package.json` to find available commands.
- If a lint command exists (e.g., `yarn lint`, `npm run lint`, `go vet`), run it.
- If a build command exists (e.g., `yarn build`, `npm run build`, `go build`), run it.
- If a test command exists (e.g., `yarn test`, `npm test`, `go test ./...`), run it.
- Report each as **PASS**, **FAIL**, **INCONCLUSIVE**, or **NOT CONFIGURED** — four states, not two.

**The four states, and why the last two are opposites rather than neighbours.**

| state | meaning |
|---|---|
| **PASS** | the command ran to completion and reported success |
| **FAIL** | the command ran to completion and reported failure |
| **INCONCLUSIVE** | the command **exists and could not be executed here** — it stopped before doing the work it exists to do |
| **NOT CONFIGURED** | **no such command exists** in this project |

**NOT CONFIGURED** means there is nothing to run and therefore nothing to learn — an honest, permanent absence. **INCONCLUSIVE** means there IS something to run, it would have told you something, and you did not get to hear it. Recording the second as the first — or as a PASS — is the failure this vocabulary exists to prevent.

Typical INCONCLUSIVE causes, all of them *the check never reached the work*: required environment variables or credentials absent (common in a git worktree, which does not inherit an app's untracked `.env`); a service the check needs not running; a toolchain or dependency not installed; a workspace whose files the tool could not see.

**A command that exits early without doing work is NEVER a PASS, whatever its exit code.** Check what the run actually covered, not just the status — a formatter reporting `Checked 0 files`, a test runner that collected zero tests, a build that stopped at configuration load, a linter that matched no paths. Some tools are well behaved and exit non-zero on a no-op; many exit `0`. **A zero exit code from a check that inspected nothing is INCONCLUSIVE.**

**Say what could not run, why, and what would make it runnable.** `Build: INCONCLUSIVE` is a report nobody can act on. `Build: INCONCLUSIVE — the build stopped at configuration load because required public env keys are absent; runnable once they are supplied` is one a human resolves in a minute. The evidence must let a later reader tell **ran and failed** from **never ran** — those route differently, and after the fact the distinction is unrecoverable from a bare verdict.

### 4. Check for leftover issues

- Use Grep to search changed files for `TODO`, `FIXME`, `HACK`, `console.log` (in JS/TS projects).
- Report any findings.

### 5. Report

Output a verification report:

```
## Verification Report

| # | Task | Status |
|---|------|--------|
| 1 | Task description | COMPLETE |
| 2 | Task description | PARTIAL -- missing X |
| 3 | Task description | NOT FOUND |

## Quality Checks
- Lint: PASS / FAIL / INCONCLUSIVE / NOT CONFIGURED (summary)
- Build: PASS / FAIL / INCONCLUSIVE / NOT CONFIGURED (summary)
- Tests: PASS / FAIL / INCONCLUSIVE / NOT CONFIGURED (summary)

<!-- INCONCLUSIVE names the command that could not run, why, and what would make it runnable. -->

## Leftovers
- `file.js:42` -- TODO: handle edge case

## Summary
X/Y tasks complete. Next steps: [suggestions based on results]
```

## Rules

- Do not fix issues during verification. Report only.
- If tasks are PARTIAL or NOT FOUND, suggest the user run `/crusher-implement` to resume.
- If quality checks fail, suggest the user fix the issues or run `/crusher-fix`.
- **Never upgrade an INCONCLUSIVE check to a PASS to make the report clean.** If a check could not run, that is the finding. Under an `/crusher` run an INCONCLUSIVE check blocks the self-verify gate until a human resolves it (see the orchestrator's `references/phase-3-gates.md`); run directly by a human, it is simply the honest verdict and the suggestion is to make the check runnable.
- Be specific -- include file paths and line numbers where possible.
