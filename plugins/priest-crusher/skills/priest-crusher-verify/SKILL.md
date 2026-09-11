---
name: priest-crusher-verify
description: Verify that planned tasks are actually implemented. Use when asked to "verify implementation", "check the plan", "validate changes", "are all tasks done", or "run verification".
license: MIT
metadata:
  author: ai-workflow
  version: "1.0"
---

# Verify

Post-implementation verification. Checks that each planned task is actually implemented and runs available quality checks.

> **Working directory.** Plan, state, and run history live under the gitignored `.priest/priest-crusher/<branch>/` root, where `<branch>` is the current git branch (`git branch --show-current`; if detached or not in a repo, fall back to a flat `.priest/priest-crusher/`). When invoked inside an `/priest-crusher` run, use the exact path the orchestrator references. **Never commit anything under `.priest/priest-crusher/`.**

> **Caller note (do not strip):** When invoked from an orchestration protocol (e.g. `/priest-crusher` Phase 3), the verification report is **INPUT returned to the caller**, not an end-of-turn. Do not address the user or suggest next commands (`/priest-crusher-implement`, `/priest-crusher-fix`) — the caller routes on the result (pass → advance; fail → fix-loop). When a human runs `/priest-crusher-verify` directly, the suggestions below are appropriate.

> **Read-before-review contract.** If `.priest/priest-crusher/<branch>/` exists for the current branch (`git branch --show-current`), read its history before verifying so you don't contradict settled decisions or miss a prior pass's open issue:
> 1. **`CONTEXT.md`** (if present) — the run summary + Human choices; don't report a regression against a behavior the user deliberately chose.
> 2. **`TRACE.md`** (if present) — prior verification/review outcomes; note (don't repeat) issues already recorded, and surface anything an earlier pass flagged but left open.
> 3. **`STATE.json`** (if needed) — gates, effort tier, parked follow-ups.
> 4. **On completion, append a `TRACE.md` entry** (operation slug `verify:standalone`) in the block format defined in the priest-crusher orchestrator SKILL.md → "Persistent history & trace contract" → "TRACE.md format". **Suppressed under orchestration** — when invoked from `/priest-crusher` Phase 3 (see the Caller note), the orchestrator owns TRACE.md writes; read, but do not append.

## Process

### 1. Load the plan

- Read `.priest/priest-crusher/<branch>/PLAN.md`. If it does not exist, tell the user there is no plan to verify and stop.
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

**Making a build runnable when it stopped at configuration load — the recipe, and its limit.**

The commonest INCONCLUSIVE cause above is an absent environment, and it is usually the cheapest to fix: a build that exits at configuration load has not yet looked at a single line of the code under review. Getting it past that point is often the difference between "no signal" and catching the defect. So try this before recording INCONCLUSIVE:

1. **Find the app's own committed example env file** — `env.example`, `.env.example`, `.env.sample` or whatever the project keeps under version control to declare which keys it needs. **Derive the key list from that file; never write one into a check.** The example file is maintained by the people who add the keys, so it is right the day a key is added and a list here would be wrong that day, silently.
2. **Fill only the keys that are client-exposed by declaration.** Many frameworks mark these with a prefix the file itself carries — `NEXT_PUBLIC_`, `VITE_`, `PUBLIC_`, `REACT_APP_`. Those values reach the browser, so a placeholder is not a secret being invented; it is a value whose real counterpart is public anyway.
   **A prefix match is a signal, not a proof, and the conflict case has its own answer.** `NEXT_PUBLIC_`, `VITE_` and `REACT_APP_` are enforced by their bundlers — a key carrying one *is* client-exposed, by construction. `PUBLIC_` is a weaker case: it is a real convention (SvelteKit, Astro) but nothing stops a project holding a `PUBLIC_WEBHOOK_SECRET` that matches the prefix and is plainly not public. So where a prefix-matched key **also reads as a secret**, you have a conflict between two signals and **you resolve it by stopping, not by choosing**: record INCONCLUSIVE naming the key. That is consistent with the rule below against deciding from a name — it does not ask you to judge from the name which keys are safe, it asks you to notice when the file's own marking and the key's own name disagree, and to decline rather than pick.

3. **Pass them in the process environment for one command. Do not write a file.** `env KEY=placeholder … <the build command>`. A `.env` you create can be left behind, picked up by a later command, or committed — and none of those is a thing a verification step should risk. Nothing on disk changes.
4. **Re-run the build and read how far it got.** If it now proceeds past configuration load into the later phases — where a framework does static analysis of source and collects page data — the check has become executable and its verdict is real. Record PASS or FAIL on what it says.

**The placeholder's value matters, because the build will use it.** A build does not merely read these keys and move on — it may fetch with them. In the run this recipe comes from, the build made a real network request with a dummy token and got an HTTP 401 back from a live API. So a value is not inert just because it is fake. **Use values that are obviously placeholders and cannot resolve to anything real** — a bare token like `placeholder`, and for a URL-shaped key a host that cannot exist (`https://placeholder.invalid`; `.invalid` is reserved for exactly this and never resolves). **Never fill a key with something that looks like a real endpoint or a real credential**, however convenient: a verification step that sends requests to somebody's live service, or authenticates against it, has done a thing no check is entitled to do. If the build then fails *because* the placeholder is unreachable, that is a legitimate FAIL to read and report — not a reason to substitute a working value.

**This buys reach, not trust, and the difference is the whole point.** Getting the build deeper does **not** make its verdict trustworthy on its own. A build that reaches the later phases and then fails on genuinely absent **server-side** secrets is **still not a pass** — it is a build that has not finished, and forcing it green here would reintroduce exactly the failure the four states above exist to prevent, one level down. **Never invent a value for a server-side secret** to get further: that is a security-shaped mistake as well as a verification one, and the honest record is that the check reached the later phases and stopped there.

**A build that goes GREEN under placeholders is the case to be most careful about, not the easy one.** The paragraph above covers a later *failure*; a later *success* has its own trap. A placeholder can change which code runs — a public feature flag read as falsy, a public config value that gates a branch — so a build can complete cleanly precisely **because** the injected value disabled the path the change under review touches. That green is about a configuration nobody ships.

So before recording PASS on a build that only ran because of injected keys, ask one question: **could any key you filled have changed which code paths executed?** If no — the keys are inert URLs and tokens the build merely passes through — record **PASS**; it is a real result. If yes, or you cannot tell, record **INCONCLUSIVE** naming the key you suspect, because a pass that depends on a value you invented is not a pass you observed. This is the same rule as the four states above, applied to the one case where the recipe itself is what makes the check runnable: the recipe must never be the reason a check went green.

**When the recipe does not apply, say so rather than improvising.** Three cases, each ending in INCONCLUSIVE with a stated reason rather than a guess:

- **No committed example file.** There is nothing to derive from, and guessing key names is how a check gets a placeholder for a key the app does not read while still missing one it does. Record INCONCLUSIVE naming the absent example file — that absence is itself useful to whoever owns the repo.
- **The file declares no client-exposed keys, or marks none by convention.** Step 2 depends on the file itself distinguishing public keys from secrets, usually by prefix. Where nothing distinguishes them, a run cannot tell which are safe, and **must not decide by reading the key's name for plausibility.** Record INCONCLUSIVE.
- **The build still stops at configuration load after the public keys are supplied.** Then something other than those keys is missing, and the recipe has been tried and has not worked. Record INCONCLUSIVE with what the build actually said — a recipe that was attempted and failed is a different fact from one that was never attempted.

**The measured case, so the sequence above is not theoretical.** In the run this recipe comes from, a Next.js build exited at configuration load with the public keys absent; supplied from the app's `env.example`, it proceeded to page-data collection and there reported `Invalid segment configuration export detected` — a hard failure that no typecheck, lint or unit run had caught, and the defect the whole check existed to find. It then stopped on three genuinely server-side keys, which is the case the paragraph above refuses to fill in. **That is one observation in one framework**, and the step-by-step sequence is written from it rather than from a general guarantee.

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
- If tasks are PARTIAL or NOT FOUND, suggest the user run `/priest-crusher-implement` to resume.
- If quality checks fail, suggest the user fix the issues or run `/priest-crusher-fix`.
- **Never upgrade an INCONCLUSIVE check to a PASS to make the report clean.** If a check could not run, that is the finding. Under an `/priest-crusher` run an INCONCLUSIVE check blocks the self-verify gate until a human resolves it (see the orchestrator's `references/phase-3-gates.md`); run directly by a human, it is simply the honest verdict and the suggestion is to make the check runnable.
- Be specific -- include file paths and line numbers where possible.
