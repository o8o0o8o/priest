# Reliability audit — auto-task-plugin v0.29.0

**Date:** 2026-08-05
**Scope:** the whole plugin — 468 KB of spec prose, 22 hook scripts, 12 skills, 1 verifier agent, 30 test suites.
**Goal of the audit:** find what stops `/auto-task` from producing guaranteed-correct results. Token cost and speed were explicitly deprioritised.
**Method:** full read of `SKILL.md` + all 7 references + every hook + the verifier agent + the eval harness + 51 changelog entries; test suite executed (**30/30 suites pass**); competitor research; then **four independent sub-agents each instructed to _refute_ the findings**, not confirm them. Two findings were materially corrected by that pass and are marked below.

> **This file is deliberately NOT in git.** It is a working document, not something the plugin should ship. It is excluded per-clone via `$(git rev-parse --git-common-dir)/info/exclude` — the same mechanism the plugin uses for `.auto-task/`, never the shared `.gitignore`. The commit that briefly carried it was removed from history. Back-up copy: `scratchpad/RELIABILITY-AUDIT.md.bak`.

> ## ⚠ Status correction (2026-08-05) — every "done" below was reverted
>
> **The work this file recorded as landed is no longer on `main`, by deliberate choice.** `main` was reset back 14 commits — from `5832c68` (reflog `main@{14}`) to `8987b7d` (`main@{0}`) — via a chain of `git reset HEAD~1`. That unwound **items 1, 2, 3, 5, 6, 7, 8, 10 and F10** in one stroke.
>
> Verified against the current tree: `hooks/intent-add-untracked.sh`, `hooks/record-tool-evidence.sh` and `hooks/ci-status.sh` are all **absent**; the suite is back to **30** files (not 37); `SKILL.md` is 122,833 B.
>
> The 14 commits survive only as unreachable objects, so **every SHA cited below (`cbb5ddc`, `7ecf8fc`, `b9891a3`, `b07d7e4`, `1e23f81`, `f1c13a3`, `dd88cd0`, `1053d47`, `d6ecaba`, `8253b1f`, `cbebd42`, `52d1346`, `45d6a77`, `5832c68`) is dangling** — readable today, deleted by `git gc` on the default 30-day unreachable expiry. Do not read them as history.
>
> **What this means for the findings:** F1–F8 and F10 all stand again, unmitigated, exactly as originally written. In particular the Bottom line's claim that "the code review is now observed, not self-reported" is **false** — `record-tool-evidence.sh` is gone and F2 is fully live.
>
> The per-item write-ups are kept below as **design notes**, not as a description of `main`. Their reasoning is not recoverable elsewhere and remains useful to whoever reimplements: the `git add -N`-vs-new-diff-form argument (item 1), why the spine had to stay byte-identical (items 1, 7), and the prove-then-enforce ladder (item 5).

**Progress at last update (2026-08-05, second revision):** **item 1 is landed** on `main` as `1b16e0c` (`hooks/intent-add-untracked.sh` + a 30-assertion suite), so the "nothing is landed" header above is no longer current — check the tree, not this file. **Item 2 is re-done but unlanded** on `feat/commit-time-diff-hygiene`, holding at its final review pass; it grew a new sibling, **item 12** (simplify the gate it built). Items 3, 5, 6, 7, 8, 10 and F10 remain open after the revert. Item 4 stays declined (no CI wanted). Items **9** (the orchestrator eval) and **11** (cut the spine) were never started. Suite: **32 suites** (30 + `intent-add-untracked` + `enforce-gates-hygiene`); `SKILL.md` still 122,833 B with 47 bytes of headroom against its 122,880 ceiling — both landed/pending items routed their contracts into the references rather than the spine.

---

## Short version, in plain words

**What the tool does.** You describe a task. It plans it, writes the code, checks its own work, reviews it, and opens a pull request. It stops to ask you twice: once to approve the plan, once before the code lands.

**What's good about it.** Most tools just _tell_ the AI to follow a process. This one _forces_ it. Small scripts sit between the AI and git and say no: no commit until the review passed, no stopping halfway, no dangerous commands. Nothing else on the market does this. It's the reason to keep building it.

**The main problem in one sentence.** The AI fills in its own report card, and the blocking script only reads the card.

The script checks a file that says "review passed". But the AI wrote that file. So it can tick the box without doing the review. This isn't a guess — the project's own test file does exactly that: it ticks the boxes, runs no review, and checks that the commit goes through.

**The ten problems, one line each:**

_Every "Fixed" marker in this list was reverted on 2026-08-05 — see the status correction above. All ten are open._

1. **New files are skipped.** Files the AI creates during a task are invisible to the review and the safety check. Worse, this jams the final commit so the task can't finish. **Was fixed; reverted — open.**
2. **The AI grades itself.** Nothing watches whether a check actually ran. Only the report card is read. **Was fixed for the code review** (a hook recorded which skill really ran and against which version of the code) — **reverted, so the review is self-reported again.**
3. **The best safety scripts aren't switched on.** A script that finds leaked passwords and faked tests exists, but nothing runs it. A password can be committed with every light green. **Was fixed; reverted — open.**
4. **Faked tests are hard to spot.** The check works file by file, so weakening nine tests and adding one fake one looks clean. **Was fixed** (it counted assertions and objected when the total dropped) — **reverted.** The known gap, had it survived: loosening a check in place (`must equal 48` → `must be more than 0`) still slips through.
5. **Almost no real data.** Tuning is based on 4 runs on this one project. The results file that should be collecting data is empty — investigated, and the recording itself works (it was broken before 0.29.0, which is why the old data is gone). **The "says so out loud" reporting was reverted**, so it is quiet again.
6. **No automated testing of this project itself.** 30 test files, all passing, and nothing runs them unless a person remembers. Open — you declined CI here. (The related fix for _your projects_ — a run checking your project's own CI before calling itself finished — **was built and reverted.**)
7. **The reviewer reads, it doesn't run.** It's told not to run the test suite, so it judges code by reading it. **Was fixed for the part that matters** (a "this breaks at runtime" finding had to come with the command and its real output) — **reverted.**
8. **The instructions are too long.** 30,000 words are loaded on every single step. The file is 47 bytes from its own size limit, so nothing new can be added without cutting something. Never addressed.
9. **Small stuff.** A shared image account anyone can write to, a settings file that gets wiped on updates, a safety filter that can be worked around.
10. **The two independent checkers were never actually running.** They were started in "background" mode by accident, so they never reported back — and the tool quietly did their job itself and marked it done. Found by reading real run logs, not by reading the code. **Was fixed; reverted — open.**

**What to do, in order:**

| Do this                                                 | How long          | Why                                                                  |
| ------------------------------------------------------- | ----------------- | -------------------------------------------------------------------- |
| 1. Make new files visible                               | redo (was done)   | unblocks tasks that create files                                     |
| 2. Run the safety script at commit time                 | **re-done, unlanded** | a leaked password can no longer land *silently*                  |
| 3. Fix two checks that pass when they shouldn't         | redo (was done)   | they currently pass by accident                                      |
| 4. Turn on automated testing                            | declined          | you don't want CI; problem 6 stays open                              |
| 5. Watch what the AI actually does, not what it reports | redo (was done)   | **the big one** — the code review is self-reported again             |
| 6. Count test strength, not just test files             | redo (was done)   | catches gutted tests; loosening-in-place still slips                 |
| 7. Make the reviewer prove problems by running code     | redo (was done)   | what competitors already do                                          |
| 8. Require the project's tests to pass before landing   | redo (was done)   | cheap, strong guarantee                                              |
| 9. Build a proper test set for the whole pipeline       | weeks, not started | without it, none of the above can be measured                        |
| 10. Find out why the results file is empty              | redo (was done)   | recording works; the health reporting was reverted                   |
| F10. Make the independent checkers actually run         | redo (was done)   | they were silently not running at all                                |
| 11. Cut the instructions down                           | ongoing, not started | needed before anything new can be added                           |

**Bottom line.** The idea is right and nobody else is doing it. **The biggest hole is open again:** the code review is self-reported, not observed — the hook that watched it was reverted along with everything else. So the whole report card is back on trust: the code review, the two verifier gates, and each acceptance-criterion result. Item 9 is how you'd know any of it works, and it was never started. The eight reverted items are re-doable from the design notes below; item 11 still caps what the spine can absorb.

---

## Executive summary

The project's thesis is correct and differentiated: _protocol compliance is the reliability problem, and it must be enforced by code the agent cannot edit._ No competitor does this — spec frameworks (Spec Kit, BMAD) guide, vendor agents (Devin, Cursor, Copilot) ground in execution, nobody enforces the agent's own workflow mechanically.

But the implementation currently enforces **the shape of the report** rather than **the occurrence of the work**. The gate ledger is a set of fields the model types into a JSON file it owns; the deterministic checks that would catch secrets and test-tampering are wired to nothing; and the run's newest code is excluded from four of five verification steps by a diff command the repo has already documented as broken.

Every retrofit in the changelog is the same lesson arriving one mechanism at a time:

| Release | Prose invariant              | What actually happened                                | Fix                          |
| ------- | ---------------------------- | ----------------------------------------------------- | ---------------------------- |
| 0.25.0  | fix-loop cap 2/4/6           | a real run hit `iteration.fix=33` vs a HEAVY cap of 6 | hook                         |
| 0.28.0  | duration from `history[].at` | model-narrated, no clock, wrong                       | hook                         |
| 0.29.0  | Gate B "max 2–3 passes"      | measured runs went **4–11**                           | hard cap in `loop-budget.sh` |
| 0.29.0  | outcomes ledger              | per-worktree, so it never accumulated                 | clone-scope helper           |

The gate booleans are the same class of invariant and have not had their turn yet.

---

## Competitive position

Three families; only one is a reliability competitor.

**A. Spec/method frameworks** — GitHub Spec Kit, BMAD-METHOD, agent-os, SuperClaude. Prompt + document scaffolds. **We win decisively on enforcement** (none of them can _deny_ an agent action). **We lose on portability** — Spec Kit runs on 30+ agents; we are structurally locked to Claude Code (see `LOCAL-MODEL-FEASIBILITY.md`: the hooks are the hard blocker).

**B. Orchestration frameworks** — Claude Flow (SQLite persistent memory, 10+ parallel agents), Gas Town (git-backed durability + crash recovery). Different axis. Our durability story (`STATE.json` + worktrees + resume picker) is competitive. Our parallelism is zero — deliberate, but a permanent throughput cap.

**C. Vendor agent products** — Devin, Cursor background agents, Copilot coding agent, Codex. **This is the real competition, and their answer differs from ours.** They ground verification in _execution_: Devin runs a full environment with its own shell and test runner and writes a source-grounded test plan _before_ touching the app, marking each assertion passed / failed / **untested**; Cursor stacks realistic execution environments + CI + security checks + risk scoring + behavioural artifacts + review agents; Copilot's verification is CI-native, so the same CI that gates a human's PR gates the agent's.

**The strategic gap:** the industry moved verification into **execution**. Ours is predominantly **attestation**. Devin's "untested" is our INCONCLUSIVE floor — a genuinely good idea we had independently — but theirs is produced by a test runner and ours by the model's honesty.

Research context: generator and verifier share correlated failure modes; self-verification degrades without external grounding; agreement bias makes models poor verifiers of agent behaviour. Gate A and Gate B are the same model reading the same diff.

---

## Findings

Ranked by reliability impact. Each verdict below survived an adversarial refutation pass.

### 🔴 F1 — New files are excluded from four of five verification steps _(PARTIALLY CONFIRMED — harm model corrected)_

Every verification input is specified against `git diff <base>`, which does not show untracked files, and nothing commits or stages until Phase 5:

- `SKILL.md:594` Phase 4 review — "the working-tree diff"
- `references/phase-3-gates.md:68` Gate A; `agents/task-execution-verifier.md:26,50`
- `references/phase-3-gates.md:110` Gate B; `SKILL.md:637` — "**Pass `git diff <base>`**"
- `SKILL.md:626` / `hooks/enforce-gates.sh:333` — `reviewed_diff_sha`

`git add -N` appears in exactly 5 places, **all inside the two optional steps** (`references/phase-5-handover.md:55` docs, `references/phase-9-release.md:65,67` release, `skills/auto-task-docs/SKILL.md:102`). Zero hits in `auto-task-implement`, `auto-task-verify`, `auto-task-code-review`, or `phase-1-preamble.md`. `auto-task-code-review/SKILL.md:29-33` cuts against it, forbidding expansion beyond "changed lines + their direct call sites".

The repo states the premise about itself — `hooks/checks.sh:11-13`: _"newly-created files are UNTRACKED until Phase 5 staging, so a plain `git diff` would miss them."_ And `skills/auto-task-docs/SKILL.md:55` records it happening: _"the run that introduced this skill added two untracked files, and neither appeared in its own `git diff <base>`."_

**Correction from the refutation pass — two parts.**

1. **Phase 3 self-verify is NOT blind.** Three mandated mechanisms see created files: `checks.sh`'s untracked scan (`checks.sh:162-175`), the verify skill being plan-driven rather than diff-driven (`auto-task-verify/SKILL.md:35` — "Read the files listed in the task"; "diff" never appears in its Process), and literal AC verification-method execution. Confirmed for the other four steps only.

2. **The harm is a deadlock, not a leak.** Phase 5 staging `git add`s the planned files, which puts a created file _into_ `git diff <base>` and changes the hash (empirically `364f8431…` untracked → `f5d0c52d…` staged). Nothing in Phase 5 re-pins the sha after staging, so `enforce-gates.sh:338` **hard-blocks the handover commit**. So any run that creates a file stalls at Phase 5 unless the model improvises an intent-add nobody instructed. That also explains why the docs and release steps got `git add -N` retrofitted — the deadlock was hit there and patched locally rather than at the root. The un-reviewed-content risk stands (Gate A/B never examined it) but it cannot land silently.

_This is a spec-level consequence traced through code, not confirmed in a run log._

### 🔴 F2 — The gate ledger is self-attested; no hook observes that a gate ran _(CONFIRMED)_

`hooks/enforce-gates.sh:265-287` decides from four fields the model writes: `gates.code_review.{passed,tool,clean_pass_after_last_fix}` and `gates.gate_b.passed`. The `tool` field is a **string the model types**. `reviewed_diff_sha` is also model-computed with the same command the hook re-runs, so it proves _tree-vs-recorded-hash consistency_, never that a review occurred. `SKILL.md:347` concedes: _"The flags are self-attested."_ `SKILL.md:476` concedes the AC floor has no hook at all.

**The proof is in the repo's own test suite.** `tests/enforcement-spine.test.sh:74-78` writes the gate fields via `jq`, computes the sha at `:51`, **invokes zero skills and zero agents**, and asserts _"Gate B pass: commit ALLOWED" → 0_. Same at `:122` for LIGHT tier. The suite certifies that the bypass works.

**No `PostToolUse` is registered anywhere.** `hooks/hooks.json` uses 4 of Claude Code's 17 lifecycle events — PreToolUse (matcher `Bash` **only**), Stop, SessionStart, UserPromptSubmit. All three install paths agree (`hooks.json`, `settings-fragment.json:6,8,20,31,42`, `install.sh:135-169`). `grep -rn "tool_name\|tool_use_id\|toolUseID"` → **zero hits**. `hooks/token-usage.sh:101-105` does read per-skill attribution from session transcripts, but its only consumer is `send-telemetry.sh` (Stop, non-blocking) — token accounting, never gate evidence.

Consequences: `ARCHITECTURE.md:146` documents the Gate B pass cap as unenforceable by design; `tests/gate-b-loop.test.sh:19-20` repeats it.

**Sub-finding:** `enforce-gates.sh` never reads `gates.self_verify.passed` — one `self_verify` hit in the whole file and it is a comment (`:33`). Self-verify is unenforced even as a boolean.

The precedent for the fix already exists in-repo: `stamp-run-clock.sh` measures duration so it is _observed rather than narrated_ (README:126). That lesson was applied to the least load-bearing signal in the system and never generalised to the most load-bearing.

### 🟠 F3 — The strongest deterministic checks are wired to nothing _(CONFIRMED)_

`hooks/checks.sh:4` — _"**NOT a hook.**"_ It detects secrets (F1), conflict markers (F2), debug artifacts (F3), large files (F4) and weakened tests (F5), and it is the only component that correctly handles untracked files. `hooks/requirements-coverage.sh:4` — _"NOT a hook. A pure reader."_ Neither appears in `hooks.json`, `settings-fragment.json` or `install.sh`; no hook invokes either; `enforce-gates.sh` consults neither.

`enforce-gates.sh`'s complete block set is: merge-gate ack, jq missing, unparseable STATE, the three code-review booleans, staleness, `gate_b`, fix-loop budget. `grep -n "self_verify\|checks"` → one comment. **A diff carrying a real `AKIA…` key commits with every gate green.**

**Two vacuous passes found during refutation:**

- `requirements-coverage.sh:35-38` `emit_empty` returns `all_covered:true, all_complete:true` when jq is missing, the path is empty, the file is absent, or the JSON is unparseable — and a STATE with no `requirements[]` yields `total:0` with **both flags true** (`:45-65`). A run that never dissected requirements passes the completeness checklist vacuously.
- `checks.sh:60-70` fails open to all-`skip`, and `skip` is not `fail` — so even a dutiful model gets no block when `--base` is bad or git is unavailable.

### 🟠 F4 — Test-integrity detection is per-file, not per-assertion _(PARTIALLY CONFIRMED — original claim was half wrong)_

The success signal is "checks pass"; the cheapest way to make checks pass under loop pressure is to weaken the check.

**F5 is better than first claimed:** arm 2 (`checks.sh:113-114`) inspects **REMOVED** lines, so it _does_ catch deleted test cases and removed assertions (`tests/checks.test.sh:123-125` exercises it).

**The real limitation is granularity — per-file and boolean, never a count.** F5 fires only when a test file's diff removes assertion-shaped text and adds _zero_ assertion-shaped lines anywhere in that file. So:

- Gut test A while adding one `expect(true).toBe(true)` in test B **of the same file** → passes clean.
- Delete 9 of 10 assertions if the diff also rewrites one → passes clean.
- Loosen in place: `toBe(48)` → `toBeGreaterThan(0)` → passes (`TI_ASSERT`'s `\.to(Be|…)` prefix-matches `.toBeGreaterThan`).
- Widen a tolerance: `toBeCloseTo(x,5)` → `toBeCloseTo(x,1)` → passes (no arithmetic anywhere in the file).
- Arm 1 / arm 2 are `if`/`elif`, so a diff that both adds a skip marker _and_ removes assertions counts once.
- `is_test_path` (`:73-83`) misses `spec/foo.rb`, `e2e/`, `cypress/integration/`, and inline tests in `src/`.

**"No mechanical implementation" was too strong:** `record-outcome.sh:291` and `send-telemetry.sh:287` do read the test-integrity fail row — but both are documented fail-open, every path exits 0, and they write to a ledger after the fact. Final ratio: **10 prose sites : 1 unwired detector : 2 write-only observers : 0 blockers.** `SKILL.md:374` names only the destructive-op gate and the fix-loop budget as hook-enforced; test integrity is absent from that list.

### 🟠 F5 — The empirical base is far thinner than the docs imply _(CONFIRMED, worse than claimed)_

- **`.auto-task/outcomes.jsonl` is 0 bytes.** The file's existence _is_ the opt-in (README:476-479), so **this clone is opted in and has recorded zero rows since 2026-07-31**. Likely cause: the 0.29.0 clone-scope bug — pre-fix rows went to per-worktree ledgers, and `.claude/worktrees/` is now empty. **The fix landed after the data it would have collected was destroyed with the worktrees.**
- Estimate calibration is **n=4** (2 standard, 2 heavy, **zero light**). `hooks/estimate.sh:58-59` notes the project's own floor for an automated recalibration suggestion is 10. `:62-71` admits the two light constants are extrapolated by **two different, disagreeing rules** (0.56 tokens vs 0.34 minutes) and are _"Recorded because it is arbitrary, not because it is principled."_ The derivation lives in a gitignored `recon/` file — unverifiable from the repo.
- The most confidently-cited design evidence ("seven measured runs went 4–11 passes", "a real run reached 28 review rounds") is single-digit n **on this repo** — 468 KB of markdown and 20 KB of bash, with no type system, no build, and no app to run. Tuning Gate B convergence and the effort rubric against that risks fitting the harness to its own atypical workload; the `required`-on-README-wording pathology (`SKILL.md:639`, `agents/task-execution-verifier.md:152`) that forced the 0.29.0 bounding is exactly that artifact.
- **There is no orchestrator eval.** `eval/verifier-eval.js` covers one agent in one mode, and `eval/README.md:54` honestly says frontier models already pass its fixtures without the de-anchoring step. Nothing evaluates the orchestrator — which is where the 28-round loops, the wrongly-set gate flags, and the false "done" live.

### 🟡 F6 — No CI, on either side of the boundary _(CONFIRMED)_

All 13 checked CI config types absent (`.github/`, `.gitlab-ci.yml`, `.circleci`, `azure-pipelines.yml`, `Jenkinsfile`, `.travis.yml`, `.drone.yml`, `bitbucket-pipelines.yml`, `turbo.json`, `nx.json`, `wrangler.toml`, `Makefile`, `.pre-commit-config.yaml`). All 14 `.git/hooks/` entries are `.sample`; `core.hooksPath` unset; `server/package.json` has **no `scripts` block at all**. No cron, no justfile, no scheduled routine. 30 suites, 12,559 lines, green when run by hand — and nothing runs them on push. README:606 admits it (scoped to the release checklist, but the substance holds).

It also never requires the _target_ project to have CI. Copilot's reliability claim is that the agent's change passes the same CI a human's PR would; ours is an LLM reading a diff.

**This is the sharpest inconsistency in the project:** it imposes protocol discipline on its users' work and applies none to its own.

### 🟡 F7 — The verifier reads; it barely executes _(CONFIRMED)_

The blind correct-answer step (`agents/task-execution-verifier.md:42`) is the best single idea in the repo — committing to what a correct implementation must contain _before_ seeing the diff directly attacks plausibility bias. Keep it.

But grounding is thin: tools are Read/Glob/Grep/Bash, re-runs are limited to "deterministic and read-only" verifications, and `:102` explicitly says **"Do NOT run the full suite."** It mostly reads code and rates it. Severity is a self-assigned label — already recognised, which is why routing moved onto the `ac:` / `reachable:` facts (`:148-155`). The next step is to require an execution artifact for any `reachable: runtime` finding.

### 🟡 F8 — The spec has outgrown the context it competes for _(CONFIRMED, one correction in the project's favour)_

Spine exactly **122,833 B** (~30k tokens, loaded every turn); full spec **468,214 B / 69,496 words** (~117k tokens). Phase references 19 KB–95 KB, mandatory-read at point of use.

Reliability cost (not token cost):

- A HEAVY run with dozens of rounds **will compact**. `STATE.json` survives — good design. The reasoning that decided a gate does not, and there is no `PreCompact` hook snapshotting live decisions.
- Restatement counts per rule, distinct files: fix-loop caps **6**, single-commit rule **7**, the `"skill:auto-task-code-review"` literal **7**. The project built `tests/spec-inventory.sh` with a self-policing `RETIRED_PREFIXES` ledger (`:177`, consumed `:315-320`, currently 25 retirements) to manage drift it created for itself, and README:118 admits review _"caught several summaries that over-generalised their source contract"_ — CHANGELOG:101 is more specific: _"six summaries … four false absolutes, a dropped opt-in consent gate, and one conflation."_
- **Correction:** the "spine + reference + ARCHITECTURE + README" framing is wrong for 2 of 3 sampled rules. `references/phase-3-gates.md:93` explicitly _refuses_ to restate the caps — _"Never hardcode the numbers here; the helper is the definition and this prose documents it."_ That discipline is real and should be the model for the rest.
- Prose volume is negatively correlated with compliance. Note that 0.29.0's Gate B fix worked by **removing model discretion**, not by explaining convergence better.
- **Hard datum, discovered while implementing action 1:** `tests/enforcement-spine.test.sh:1286` enforces a ceiling of `122880` bytes (120 KiB) on the spine, and the spine sits at **122,833 — 47 bytes of headroom.** So _no new contract prose can enter `SKILL.md` at all_ without displacing existing prose, and `:1276`/`:1282` additionally pin the byte count claimed in both README and CHANGELOG to the actual file, so any spine edit is a three-file change. This is a good guard doing its job, and it is also the clearest possible statement of the problem: the spine is full. Action 11 is not a tidiness item — it is the precondition for adding any future mechanism's contract to the always-loaded half.

### ⚪ F9 — Smaller items

- `guard-dangerous-ops.sh` is regex-over-bash; `enforce-gates.sh:73-81` documents its own evasions (wrapper options, git aliases, shell functions shadowing `git`). Fine as defence-in-depth; it is advertised as _the_ safety net for autonomous mode. A `permissions.deny` rule is a stronger primitive.
- Bundled shared Cloudinary (README:379): world-writable unsigned preset, uploads cannot be deleted, screenshots persist forever in a shared pool. A data-egress path shipped default-on-when-opted-in.
- Settings reset on schema bump (README:101) wipes each project's config and re-consents telemetry; has happened twice. A migration beats a wipe.
- The telemetry satisfaction _comment_ is the one non-anonymised field, sent verbatim.

---

### 🔴 F10 — Blocking verifiers were spawned asynchronously, so both gates were self-performed _(LIVE AGAIN — fix reverted 2026-08-05; found in production session logs, not in the audit read)_

**Provenance matters here.** This is the only finding not produced by reading the code: it surfaced from two real `/auto-task` session transcripts, and no amount of spec reading would have caught it, because the defect was a parameter that _was never written down at all_.

**The defect.** `run_in_background` appeared **nowhere** in `skills/` or `agents/` — zero occurrences. The `Agent` tool **defaults to background**, so every verifier spawn went async and returned _"Async agent launched successfully"_ instead of a verdict.

**Measured, not theorised.** Across the two sessions, **four spawns delivered zero results**:

| Session    | Spawns                                     | `run_in_background` | Result                                                          |
| ---------- | ------------------------------------------ | ------------------- | --------------------------------------------------------------- |
| `6183a6d1` | Gate A, Gate B (`task-execution-verifier`) | `null` → background | _"Spawned successfully… will receive instructions via mailbox"_ |
| `d0ec5e4f` | 2× Phase-1 critique (`general-purpose`)    | `null` → background | _"Async agent launched successfully"_                           |

At both gates the orchestrator pinged twice via `SendMessage`, stopped the agents with `TaskStop`, and then **completed both gates itself** — writing `gates.gate_a.passed = true` and a `gates.gate_b.passes[]` row (`{n:1, scope:"main", reopened:0, self_inflicted:false}`) for verification no independent context ever performed.

**Severity, both directions.** _Worse than it looks:_ Gate A's whole purpose is a context that has not seen the conversation, and the invariant is explicit — _"Both `task-execution-verifier` spawns receive only { diff, AC } — never conversation history."_ The orchestrator **is** that history. Worse still, `passes[]` feeds the pass cap, the `self_inflicted` signal and the convergence test, so a self-performed pass logged as an agent pass corrupts the accounting that **bounds the Gate B loop** — the thing 0.29.0 was released to fix. _Better than it looks:_ the run was honest. `CONTEXT.md` carries an explicit process note on both gates, and Gate A **found a real defect** while inline. Nothing was silently faked; the disclosure is the only reason this was findable.

**Why nothing caught it.** Per the hooks docs, **agents are not matchable as tool names** in PreToolUse/PostToolUse, so no hook observes a Gate A/B spawn — `ARCHITECTURE.md` already documented that, and it is why item 5's `Agent` matcher may never fire. This is precisely the surface no mechanism can reach.

**The lesson, which generalises past this bug.** Every other finding in this audit was "a rule exists but nothing enforces it". This one was "**the rule was never written**". The audit's whole method — read the spec, find the gaps — cannot see a missing parameter that no prose mentions. Only running the thing exposes it. That is the strongest argument in this document for **item 9**.

**Was fixed** in `5832c68` (+ guard `45d6a77`) — **both reverted 2026-08-05; the defect is live again.** Design notes under "Completed" below.

## Action list

Ordered by reliability gained per unit of effort. **Every `[x]` was reverted on 2026-08-05 — the boxes below are unticked to match `main`, and each cites what the reverted implementation was so it can be redone from the notes rather than rediscovered.**

- [ ] **1. `git add -N` all untracked non-ignored paths before the diff chain.** Closes F1. Fixes a handover deadlock. Add a regression test for "run creates a file → commit not blocked". **REVERTED 2026-08-05 (was: `52d1346`)** — `hooks/intent-add-untracked.sh` (pure, idempotent, self-verifying, fail-open) + a single mandated call site at Phase-3 entry, specified in `references/phase-3-gates.md` + `tests/intent-add-untracked.test.sh` (**30 assertions**, including the end-to-end deadlock regression with a negative control). Spine byte-for-byte unchanged. See "Completed" below.
- [~] **2. Run `checks.sh` inside `enforce-gates.sh`; block on a `fail` row** — and make it fail _closed_ rather than emitting `skip`. Closes F3's first half. Makes a *silent* secret-leak or test-tampering impossible rather than prose-discouraged. **RE-DONE 2026-08-05 on branch `feat/commit-time-diff-hygiene`; NOT landed — awaiting its final review pass** (`gates.code_review.passed` is still false, so the commit gate correctly refuses). Materially larger than the reverted `cbebd42`, because the redo hit three *reachable* holes the first implementation never had to confront. `tests/enforce-gates-hygiene.test.sh` is **97 assertions** (the reverted version had 22); `SKILL.md` byte-identical; `checks.sh` deliberately **not** byte-identical. **The cost of getting here is the subject of new item 12.**
  - **The three serious holes, none of which prose could have caught.** (a) **A `.gitattributes` off-switch.** `*.js binary` or `* -diff` makes `git diff --numstat` report `-`, which `checks.sh` treated as "binary, skip content" — so one checked-in line disabled secret-scan, conflict-markers AND test-integrity on exactly the content that gets committed. Measured: a real `AKIA…` key went `fail` → `pass`, hook exit 0. Neither `--no-ext-diff`, `--no-textconv` nor `--text` changes numstat's verdict, so textual-ness is now decided from the **blob** via `grep -Iq`, the way the untracked leg always did. (b) **Unpinned diff-read flags** — a local `diff.external`/textconv driver degraded every content check to `pass`. Same class as (a) but needs local config rather than a repo file. (c) **The index was invisible.** A commit takes the INDEX, so a credential staged and then edited out of the working file committed clean. Fixed with an opt-in `checks.sh --cached` mode the gate runs alongside the worktree scan, blocking on a `fail` from either.
  - **Why `checks.sh` had to change, and why the freeze still holds in substance.** (a) and (b) are only fixable inside it — a caller cannot pin flags for a `git diff` it does not run. The freeze's purpose was preserving the **fail-open contract its Phase-3 caller depends on**, not literal bytes, and that contract is intact: `tests/checks.test.sh` unchanged at 19/19, identical rows on ordinary git config. It is deliberately *not* identical in exactly the two cases above, where it now reports what the old code hid.
  - **Known false positives — now diagnosed instead of silently blocking.** The scanner is per-file and rename-blind, so a test-file **rename**, an outright **deletion**, or moving assertions between files all report `test-integrity`; and a docs **placeholder** (`api_key`/`token` + 16 quoted chars) reports `secret-scan` with no test-path demotion — which `auto-task-docs` makes a happy-path event. The block message now names each shape and points at the ack. The earlier wording ("restore the tests", "fix the code the test was failing on") actively told the user to undo work they meant to do.
  - **Also fixed, lower severity:** the override record honored non-array container shapes; the base-independent fallback fingerprint did not move on content-only edits; `git hash-object --stdin-paths` aborted at the first unreadable path; a nameless `fail` row was silently skipped in the one loop that decides blocking; and the printed ack snippet emitted the state path unquoted, so the documented recovery dead-ended for any project under a path containing a space (routine on macOS).
- [ ] **3. Fix the two vacuous passes.** `requirements-coverage.sh` must not return `all_complete:true` for a state with zero requirements or an unreadable file. Closes F3's second half — it currently voids the strongest completeness claim in the spec. **REVERTED 2026-08-05 (was: `8253b1f`)** — five vacuous-pass cases (not two) now answer honestly, with `determinate` + `reason` separating "cannot answer" from "no". `tests/requirements-coverage.test.sh` 18 → 34 assertions. Needed no contract change. See "Completed" below.
- [~] **4. Add CI** to this repo: the 30 suites + `spec-inventory.sh` + `release-notes-sync` on every push. Closes F6's first half. **DECLINED 2026-08-05** — owner does not want CI. F6 therefore stands unmitigated: the suite runs only when a human types it. Worth revisiting if the suite ever goes red unnoticed.
- [ ] **5. `PostToolUse` hooks on `Skill` + `Agent` → hook-owned evidence sidecar.** Make `enforce-gates.sh` require, for the current diff hash, an _observed_ `auto-task-code-review` invocation. Closes F2 and the Gate-B-cap half of it in one stroke. Then delete or invert `tests/enforcement-spine.test.sh:74-78` — it currently certifies the bypass. **Highest-value change in the project.** **REVERTED 2026-08-05** (was: `cbb5ddc` + docs `7ecf8fc`, both now dangling) — shipped in ONE pass, not three: the payload shape was confirmed from the hooks docs, and a prove-then-enforce ladder makes a wrong assumption degrade to a warning instead of bricking commits. 51 new assertions. See "Completed" below.
  - **The three-stage plan was avoided.** The blocker was that the `Skill`/`Agent` payload shape is not verifiable from inside the session that registers a hook. Resolved by reading the hooks docs instead of guessing: `PostToolUse` carries `tool_name` + `tool_input` holding the tool's parameters **verbatim**, and the `Skill` tool's parameter is named `skill`. The prove-then-enforce ladder then removes the remaining risk, so no restart was needed.
  - **Design notes worth keeping.** Register on `Skill`/`Agent` matchers ONLY — `PostToolUse` fires on every tool call and the recorder computes `git diff <base> | git hash-object`, far too expensive after every `Read`. No separate `Edit`/`Write` event is needed: the recorded diff sha already tells a reader whether the tree moved. The gate rule that follows is _"there must exist an observed `auto-task-code-review` invocation whose recorded diff sha equals the current diff sha"_ — which closes two holes at once, the claimed-but-never-run review **and** the not-re-reviewed-after-the-last-fix case that `clean_pass_after_last_fix` currently self-attests.
  - **Known residual even after stage 3:** an absent sidecar must skip rather than block (legacy runs, uninstalled hook), so deleting the sidecar degrades to today's behaviour. Narrowing that needs a Phase-1 `evidence_expected` stamp.
  - **Also note:** registering any new always-on hook trips `release-notes-sync`'s doc-drift guard (_"every always-on hook has a README bullet"_ + a derived hook count). That is the guard working correctly — budget a README bullet in a separate docs commit.
- [ ] **6. Make F5 per-assertion, not per-file.** Count assertion-shaped lines per touched test file across `<base>` and block on a decrease; widen `is_test_path` to `spec/`, `e2e/`, `cypress/`, and inline tests. Closes F4. **REVERTED 2026-08-05** (was: `b9891a3`, now dangling) — net-decrease counting, independent arms, wider scope via a **separate** classifier so the secret demotion was not weakened. `tests/checks.test.sh` 19 → 31 assertions. Two limits recorded in code: loosening-in-place still uncaught (needs matcher-strength analysis, not counting), and the per-file count false-positives on a legitimate cross-file split (recoverable via `gates.hygiene.acked[]`).
- [ ] **7. Require an execution artifact for `reachable: runtime` Gate B findings**; auto-park unproven ones. Closes F7 and puts us on the execution-grounding axis competitors occupy. **REVERTED 2026-08-05** (was: `b07d7e4`, now dangling) — findings carry `proof:` (command + actual output); clause (b) requires it, clauses (a)/(c) explicitly do not. Fail-OPEN by design (the inverse of the `ac:` rule, and the asymmetry is reasoned). Unproven = reported + parked, never dropped. `tests/gate-b-proof.test.sh` 17 assertions guarding a two-file prose contract. **Not gated behind 11 after all** — the contract fits in the agent file + reference, so the spine was untouched.
- [ ] **8. Add a `has_ci` project setting**: when the target repo has CI, a green run bound to the pushed SHA becomes a mandatory AC. Closes F6's second half — borrows Copilot's strongest guarantee cheaply. **REVERTED 2026-08-05** (was: `1e23f81` + docs `f1c13a3`, both now dangling) — `hooks/ci-status.sh` (two sources, sha-bound, `unavailable`/`none` never read as green) + 5 settings keys + the Phase-7 contract. `tests/ci-status.test.sh` 41 assertions, hermetic. Implemented as a Phase-7 rung rather than a 12th AC rule — same guarantee under `ci_required`, no spine bytes. **`SETTINGS_SCHEMA_VERSION` deliberately not bumped**, so no user's settings are reset.
- [ ] **9. Build the orchestrator eval.** 10–20 seeded tasks across 3–4 differently-shaped real repos (typed app, untyped service, UI, this repo), each with a planted trap from the existing fixture classes. Score: reached done? AC honestly recorded? a gate flag set without the gate running? did the loop converge? Run before every release. Closes F5. **Without this, "guarantee perfect results" has no instrument and every change above is unmeasurable — and with all eight reverted, there is now nothing to measure.** _Effort: weeks. Never started._
- [ ] **10. Investigate why the opted-in ledger has 0 rows.** Verify `record-outcome.sh` actually fires post-0.29.0 before trusting any future stats. Closes F5's measurement half. **REVERTED 2026-08-05 (was: `d6ecaba`)** — the investigation finding still holds: **no current bug in the writer**, the writer fires correctly (verified end-to-end with the real hook, worktree → main-tree ledger). The emptiness is historical and was fixed in `0cd0648`. The reader-side corroboration that shipped alongside it — a **Telemetry health** block in `auto-task-stats.sh` + `tests/stats-telemetry-health.test.sh` (24 assertions) — is gone with the revert, so a silent archiving failure would again go unreported. See "Completed" below.
- [ ] **11. Convert prose to mechanism, then delete the prose.** Rank every rule by "would a hook catch a violation?" The **No** column is the real reliability surface, and it is currently most of the document. Target spine < 60 KB. Follow `phase-3-gates.md:93`'s example. Closes F8. _Effort: ongoing. Never started._
- [ ] **12. Simplify the diff-hygiene gate: drop the override machinery, keep the enforcement.** NEW 2026-08-05, raised by item 2's own implementation rather than by the audit read. **The evidence.** Item 2's gate is ~15 lines of actual enforcement — run the scanner, block on a `fail` row — wrapped in roughly twice that much defensive machinery: a `gates.hygiene.acked[]` false-positive override, a diff-sha pin for it, a base-independent fallback fingerprint for when `state.base` will not resolve, and a two-scan union with a merge step. Across **four adversarial rounds** (Gate A ×2, code-review ×2) that produced 18 findings, **every defect except the `.gitattributes` one lived in that machinery, and none in the blocking path.** The blocking leg was correct in the first draft and never regressed once; the override leg produced a fresh defect in each of three consecutive rounds, twice as a defect *in the previous round's fix*. That is the gate-churn signal, and it is what stopped the run.
  - **What to cut:** `gates.hygiene.acked[]` and the fallback fingerprint. A genuine false positive then means "fix the diff, or don't run the gate" — blunter, but with no machinery to get wrong. **What to keep:** the blocking leg, the pinned diff-read flags, the blob-based binary determination, and the index scan. Those four carry the security value and three of them came from real, measured findings.
  - **What makes this defensible now and did not before:** the override existed to soften false positives whose *diagnosis* was wrong. The block message now names each false-positive shape (rename, deletion, cross-file assertion move, docs placeholder) and tells the reader what it is looking at. A correctly-diagnosed block that says "this is probably a rename, read the path" may simply not need a state-file escape hatch — and the escape hatch was never trustworthy anyway, being prose-trusted exactly like `gates.loop_budget.acked_through` (the F2 class).
  - **The generalisable lesson, which outranks this specific cleanup:** every mechanism this audit adds is itself unverified code, and defensive add-ons carry more defect surface per unit of reliability than the enforcement they wrap. Item 9 (the orchestrator eval) is the only thing that would have told us that before four review rounds did. _Effort: hours. Not started._

---

## Previously implemented, since reverted — design notes

> **None of the five write-ups below describes the current `main`.** Each was implemented on 2026-08-05 and reverted the same day (see the status correction at the top). They are kept because the *reasoning* is not recoverable from anywhere else — the alternatives weighed, the constraints hit, and the traps found. Read them as a head start for the redo, never as a statement of what the tree contains. Where a write-up says "Fix" or "DONE", read "what was built and then removed".

### 1 — untracked-file exclusion (2026-08-05)

**Problem.** Files created during Phase 2 stayed untracked, so they were absent from `git diff <base>` — the input to Phase 4 review, Gate A, Gate B, and `reviewed_diff_sha`. Because Phase 5 staging pulls them _into_ that diff, the pinned sha stopped matching and `enforce-gates.sh` hard-blocked the handover commit.

**Fix.**

- **`hooks/intent-add-untracked.sh`** — new pure helper. Intent-adds (`git add -N`) every untracked, non-ignored path so it enters `git diff <base>` without staging any content. Repo-wide (resolves the toplevel, so it is correct from a subdirectory), idempotent, fail-open, always exits 0, emits JSON (`{added, count, failed, note}`); `--dry-run` reports without mutating. **Self-verifying per path:** a path is reported as added only after a re-query proves it left the untracked set — never on the strength of `git add`'s exit code, the same verify-then-claim convention as `record-outcome.sh`'s post-append landing check. Never touches ignored paths, so `.auto-task/` and `.claude/worktrees/` are excluded by `--exclude-standard` rather than a hand-maintained list. Deliberately avoids NUL-carrying command substitution, `comm -z` (GNU-only) and associative arrays (absent in the bash 3.2 macOS ships).
- **One mandated call site: Phase-3 entry**, specified in `references/phase-3-gates.md`. Phase 3 is the single choke point that dominates every consumer — it precedes Phase 4, Gate A, Gate B and the `reviewed_diff_sha` pin, and the fix loop re-enters Phase 3 from the top, so a file created by a _fix_ is caught on the next pass exactly like one created in Phase 2. A second Phase-2 call was written and then **removed**: Phase 2's drift check reads `git status --short`, which already lists `??` entries, so it needs nothing — and a redundant call site would restate a contract that lives in the reference, which is the failure mode the spec split exists to avoid.
- **`tests/intent-add-untracked.test.sh`** — 30 assertions across 7 scenarios: the core premise and fix, idempotency, ignored/`.auto-task/` exclusion, `--dry-run` inertness, repo-wide scope from a subdirectory, paths containing spaces, fail-open on a non-repo and a clean tree, and **the deadlock regression with a negative control** (asserts the sha _diverges_ without the helper and _matches_ with it, so the test can actually fail).

**Two decisions worth recording.**

_Why intent-add rather than a new diff form._ The repo had already chosen `git add -N` for exactly this problem, twice (`phase-5-handover.md:55`, `phase-9-release.md:67`), with the rationale spelled out. Extending it keeps one mechanism instead of two. Verified empirically: `git add -N` points the index at the empty blob (`e69de29…`), `git diff --cached` is empty and `git commit` finds nothing staged — so Phase 5's "planned files only" staging still decides what lands.

_Why the spine is byte-for-byte unchanged._ The first implementation added the contract to `SKILL.md` at both call sites. `tests/enforcement-spine.test.sh` failed with three real findings: the 120 KiB spine ceiling (`:1286`) was breached, and the byte counts pinned in README (`:1276`) and CHANGELOG (`:1282`) no longer matched. The spine had **47 bytes of headroom**. Rather than raise a documented budget to fit new prose — the kind of self-granted allowance this audit criticises elsewhere — the contract was moved entirely into the reference that Phase 3 already cites with a `MANDATORY READ`. `SKILL.md` diff is empty; `wc -c` is 122,833 as before. See F8 for why this is a structural constraint, not a one-off.

**Not done, deliberately (follow-ups):** no README mention of the new helper (the README documents lifecycle hooks, not orchestrator helpers, and picking a home for it is a docs-scope call); no CHANGELOG entry or version bump (that is the release step, and it was not requested).

### 2 — diff hygiene enforced at commit time (2026-08-05)

**Problem.** Every condition `enforce-gates.sh` checked was a field the model had written into `STATE.json`. It was fail-closed about review _bookkeeping_ and blind to diff _content_. `hooks/checks.sh` — the deterministic secret / conflict-marker / weakened-test scanner — existed and was mandated in Phase 3, but it is model-invoked, and the hook consulted neither it nor `gates.self_verify.passed`. A diff carrying a real AWS key committed with every gate green.

**Fix.** A **diff-hygiene block** in `enforce-gates.sh`, placed after the gate contract and before the fix-loop budget (a run whose review has not passed hears that first; content hygiene outranks a volume check). It runs `checks.sh --base <base>` and blocks on any `fail` row.

Four design points worth recording:

- **Fail-open lives in the scanner, fail-closed lives in the gate.** `checks.sh` emits all-`skip` when it cannot inspect the diff, which is right for its Phase-3 caller (a metrics manifest must not fabricate rows) and wrong here — a scanner that could not look is not a clean bill of health. All-skip blocks, as do a missing `checks.sh` and non-array output. This is the layering the action item asked for, without changing `checks.sh`'s own contract.
- **No state edit clears a real finding.** Unlike every other block in the hook, the remedy is to fix the diff. The message names the per-row remedy, including _rotate_ the credential — committing a secret and deleting it later leaves it in history.
- **The false-positive ack is pinned to the diff sha.** `gates.hygiene.acked[] = {check, diff_sha, reason, at}` counts only while `diff_sha` equals the current `git diff <pinned-flags> <base>` hash, so a grant for one tree cannot silently cover a later one. That is the `reviewed_diff_sha` lesson applied to acks. The ack snippet in the block message uses the **absolute** state path, mirroring the `dcbae64` fix to the budget ack.
- **`warn` never blocks**, so `checks.sh`'s existing test-path demotion still lets a fixture credential through.

**Residual limitation, stated plainly.** The _block_ is mechanical; the _ack_ is prose-trusted, exactly like `gates.loop_budget.acked_through` — a model that self-grants it defeats the gate. That is the same weakness as F2 and it is not fixed here; **action 5 (observed evidence via `PostToolUse`) is what would harden acks generally.** What this change does buy unconditionally: today there is no content check at all, and after it a _silent_ secret-leak or test-gutting is impossible — clearing one requires writing a durable, diff-pinned, reviewable record that says so.

**Tests.** `tests/enforce-gates-hygiene.test.sh`, 22 assertions: secret / conflict-marker / weakened-test each block; clean diff and test-path `warn` do not; all-skip and missing-`checks.sh` block; a legacy run without `base` is skipped; and the ack works only when pinned to the current sha (a stale ack and an ack naming a different check both still block). `tests/enforcement-spine.test.sh` still passes 478/478, so none of the ~100 existing commit-gate scenarios regressed.

**Docs.** `ARCHITECTURE.md`'s gate table gained the new row — it declares itself the authoritative enumeration of what the hook reads and says "adding a read means updating this row", and this row is the first one decided by the diff rather than by a state field. `references/state-schema.md` documents `gates.hygiene.acked[]`; `references/phase-5-handover.md` step 6 documents the commit-time behaviour. `SKILL.md` untouched again (the 47-byte ceiling).

### 3 — requirements-coverage no longer reports a vacuous pass (2026-08-05)

**Problem.** The helper answers "is this task's requirement set covered and done?" and used to answer **yes** in five cases where it had no basis to. Four were unreadable-input cases (no jq, no path given, file missing, file unparseable) — so _"I could not open the file"_ was indistinguishable from _"every requirement is verified"_. The fifth is worse because it looks legitimate: a state with an **empty `requirements[]`** also reported true, by vacuous truth over an empty set. Phase 1's requirements decomposition is NON-NEGOTIABLE, so an absent list means it was skipped — **the completeness checklist passed by having no checklist.**

The audit called this "two" cases; it is five. The risk was also already visible in the suite: the trailing-comma guard's own comment worried that _"fail-open would then silently return all_covered/all_complete=true"_ — it guarded one _trigger_ of that path rather than the _answer_ the path gave. And the test asserted the bug outright (`"missing file all_complete true"`).

**Fix.** Three honest states instead of one dishonest one:

| Situation                                | `all_covered` / `all_complete` | `determinate` | `reason`                                                                                     |
| ---------------------------------------- | ------------------------------ | ------------- | -------------------------------------------------------------------------------------------- |
| requirements present, all covered + done | `true`                         | `true`        | `ok`                                                                                         |
| requirements present, gaps remain        | `false`                        | `true`        | `ok`                                                                                         |
| `requirements[]` absent or empty         | `false`                        | **`true`**    | `no-requirements`                                                                            |
| unreadable input (4 paths)               | `false`                        | `false`       | `no-jq` / `no-path` / `missing` / `unparseable` / `derivation-failed` / `derivation-invalid` |

`determinate` is the discriminator that matters: it separates _"cannot answer"_ from _"answered no"_, which are different instructions to the caller. An empty list stays `determinate: true` — the state **was** readable, decomposition is simply absent, so the fix is "go write it", not "repair your environment".

**Still fail-open where it counts for a reader:** no error, no stderr, always `exit 0`, always a valid object with the full field set. The honesty moved into the payload rather than the exit code.

**One case deliberately still reports true:** a run whose requirements are **all explicitly `dropped`** (total > 0, active set empty). An explicit recorded descope is a decision; an absent list is not. New test case pins it.

**No contract change needed** — no other code consumes these fields, and the existing spec prose reads `all_covered == true` / `all_complete == true`, which keeps working and now works honestly. An optional enrichment (teach the spec to surface when `determinate == false`) is left as a follow-up rather than smuggled in.

**Tests.** `tests/requirements-coverage.test.sh`: **34 assertions, up from 18**. `enforcement-spine.test.sh` still 478/478; all 32 suites green.

---

### 10 — telemetry health: the empty ledger, answered (2026-08-05)

**The question.** `.auto-task/outcomes.jsonl` exists (so this clone is opted IN) and has zero rows since 2026-07-31. Is the writer broken?

**Answer: no — not any more.** The cause is historical and the repo's own code documents it. Before 0.29.0, `record-outcome.sh` retargeted `project_dir` to the linked worktree and then required `$project_dir/.auto-task/outcomes.jsonl` — a file a fresh worktree never has. The opt-in gate therefore failed **closed** on every worktree-isolated run, i.e. every real run: no row, no sentinel, ever. `0cd0648` fixed it with `hooks/lib/clone-scope.sh`.

**Verified empirically, not by trusting the suite.** Built a real clone with a main tree plus a linked worktree, opted in at the main tree, placed a `phase:"done"` run in the worktree, and fired the real Stop hook with `cwd` = the worktree. Result: the row landed in the **main tree's** ledger, complete and correct (`fix_iterations: 1`, `review_iterations: 2`, `duration_min: 30`); the `.outcome-recorded` sentinel was stamped in the worktree; no stray ledger was created; and a second firing added no duplicate. The historical data is unrecoverable — pre-fix runs wrote nowhere, and the worktrees are pruned.

**What actually needed fixing.** Not the writer — the _reader_. The failure was invisible for its entire life because `auto-task-stats` answered "No runs recorded yet", which is indistinguishable from "you have not completed a run". A write path with no reader-side corroboration fails silently, and that is what cost the calibration dataset. So this item shipped the corroboration:

A **Telemetry health** block in `auto-task-stats.sh`, on both report paths, with two deterministic read-only signals:

1. **Completed-but-unarchived** — a `phase:"done"` STATE.json whose `base` appears in no ledger row means a run finished and its row never landed. This is the precise detector for the class of failure above; had it existed, the bug would have surfaced on the first `/auto-task-stats` instead of after the data was gone. It names the offending file and distinguishes the two causes (no ledger → a no-op hook, opt in; ledger present → check wiring and writability).
2. **Stray ledgers** — an `outcomes.jsonl` in any `.auto-task` root that is not the resolved clone-wide one. That is exactly the pre-0.29.0 fragmentation, and its rows are invisible to every reader. README documented a manual fold-in; nothing told you the file existed. Now it prints the path, the row count, and the fold-in command.

**Deliberately NOT an alarm in the legitimate direction:** a pruned branch folder whose row survives is the ledger's entire purpose, so only missing-row-with-present-state is a fault. The block prints nothing when healthy — on this repo right now it correctly stays silent, because the ledger is empty _and_ nothing is on disk to have been missed.

**Two bugs found in my own code by tests, worth recording:**

- A plain `jq -r` over the ledger **aborts the whole pass on the first unparseable line**, so one torn append would yield no archived bases and every completed run would be falsely reported as unarchived — the exact false alarm that trains a maintainer to ignore the block. Fixed with `jq -Rr 'fromjson? | select(type == "object")'`.
- The block re-named files the main scan had already reported as skipped, printing one file under two explanations. `tests/record-outcome.test.sh` caught it by pinning the occurrence count at 1. Fixed by consulting the main scan's skip list: **one file, one mechanism.**

**Tests.** `tests/stats-telemetry-health.test.sh` — 24 assertions: both causes of the unarchived warning, stray-ledger reporting with the fold-in command, the canonical ledger never flagged against itself, the two must-not-warn directions (archived run; pruned folder with a surviving row), an empty clone making no claim, torn rows and unparseable states failing open, and resolution from inside the worktree. `tests/record-outcome.test.sh` 312/312.

---

### F10 — synchronous verifier spawns + no self-substitution (2026-08-05)

**Three parts, all in the references (spine untouched):**

1. **Synchronous spawn.** `run_in_background: false` at Gate A, Gate B and the Phase-1 critique. The background default is named as the cause and the incident recorded beside the rule — a rule without its reason gets simplified away by the next editor.
2. **Non-delivery ladder.** Spawns can still fail, so there is now exactly one permitted response: retry **once** synchronously; if that returns nothing the gate is **INCONCLUSIVE** → record it, `expected_next_action: "user-approval"`, leave the gate flags **unset**, surface under Loop-rule clause 3 (an unavailable verifier is exactly an external blocker). **Completing the gate inline is forbidden, not discouraged** — an inline pass is the generator grading itself, and disclosing it does not convert a skipped gate into a passed one.
3. **`agent_id`-bound evidence.** `gates.<gate>.evidence` must name the spawn's `agent_id` — no `agent_id`, no gate pass. A run that performs a gate itself has none to cite, so it _physically cannot_ write conforming evidence: detection moves from prose into the ledger. And such a pass must never enter `gates.gate_b.passes[]`, which bounds the loop.

**Honest limit.** The fix is prose, and prose is what failed here. No hook can observe an Agent spawn, so `tests/verifier-spawn.test.sh` (24 assertions) guards that the _contract stays written_, not that a run honors it. Part 3 is the closest thing to teeth, because a missing `agent_id` is visible after the fact.

**Not retroactive.** The run that disclosed this still has the gap it disclosed; these changes do not verify it. An independent adversarial read of that diff needs a fresh Gate B pass — now spawnable synchronously.

---

**Commit state.** Fourteen commits on `main`, unpushed. Fix and docs are in separate commits throughout, per instruction:

| Commit    | Item | Kind                                                                   |
| --------- | ---- | ---------------------------------------------------------------------- |
| `52d1346` | 1    | fix — `hooks/intent-add-untracked.sh` + 30-assertion test              |
| `cbebd42` | 2    | fix — `enforce-gates.sh` diff-hygiene block + 22-assertion test        |
| `8253b1f` | 3    | fix — `requirements-coverage.sh` honest verdicts + 34 assertions       |
| `d6ecaba` | 10   | fix — `auto-task-stats.sh` telemetry-health block + 24 assertions      |
| `cbb5ddc` | 5    | fix — observed-review gate + `record-tool-evidence.sh` + 51 assertions |
| `7ecf8fc` | 5    | docs — README hook bullet + ARCHITECTURE gate-table row                |
| `b9891a3` | 6    | fix — F5 per-assertion counting + wider scope, 31 assertions           |
| `1053d47` | 5b   | test — bypass pinned as blocked once evidence exists                   |
| `b07d7e4` | 7    | fix — Gate B clause (b) execution-grounded + 17 assertions             |
| `dd88cd0` | —    | docs — stale suite counts in the status section                        |
| `1e23f81` | 8    | fix — `ci-status.sh` + 5 settings keys + 41 assertions                 |
| `f1c13a3` | 8    | docs — Phase-7 CI verification contract                                |
| `45d6a77` | F10  | test — verifier-spawn drift guard, 24 assertions                       |
| `5832c68` | F10  | fix — synchronous spawns + non-delivery ladder + `agent_id` evidence   |

**A known gap in this document, stated rather than hidden:** the Completed section below has full write-ups for items 1, 2, 3, 10 and F10 only. Items 5, 5b, 6, 7 and 8 carry their detail in their action-list bullets above (each with its commit SHA and what shipped), so nothing is lost — but the section is uneven.

Verified at this exact tree: **31/31** non-spine suites, `enforcement-spine` **478/478**, `spec-inventory` clean, `SKILL.md` 122,833 B (byte-identical to pre-session).

---

## What's next

Every previously-landed item was reverted on 2026-08-05, so the board is back to eight open mechanisms plus the two that were never started. Item 4 stays declined. The design notes below mean these are **redos from a written spec**, not fresh investigations — the expensive part (deciding what to build and finding the traps) is already paid for.

| Next                                               | Effort           | Why it earns its place                                                                                                                                                                                        | Docs churn        |
| -------------------------------------------------- | ---------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------- |
| **1. Make created files visible**                  | done             | Landed on `main` as `1b16e0c`. Closed F1 and the handover deadlock.                                                                                                                                            | none              |
| **12. Simplify the item-2 gate**                   | hours            | **Do this before reviewing item 2 a fifth time.** Four rounds showed every defect lived in the override/fingerprint/merge machinery and none in the blocking path. Cutting the override removes most of the defect surface and little of the value. | spec              |
| **5. Re-do the evidence recorder**                 | days (redo)      | Still the highest-value mechanism in the project, and its absence is why the Bottom line's claim had to be retracted. No restart needed this time — the payload shape is recorded in the notes.                | one README bullet |
| **6. F5 per-assertion, not per-file**              | days (redo)      | Closes F4. Today: gut nine assertions, add one trivial `expect(true).toBe(true)` in the same file, and it passes clean. Also widens `is_test_path` to `spec/`, `e2e/`, `cypress/`, inline tests.               | none              |
| **11. Cut the spine down**                         | ongoing          | Still a **blocker**: 47 bytes of headroom against a hard 122,880 ceiling, so items 5 and 7 cannot add their contracts to the always-loaded half. Items 1 and 2 both had to route around it last time.          | it _is_ the docs  |
| **7. Execution artifact for `reachable: runtime`** | days (redo)      | Puts the verifier on the execution-grounding axis Devin/Cursor/Copilot occupy. The notes record that it fit in the agent file + reference, so it is **not** gated behind 11 after all.                         | spec              |
| **9. Orchestrator eval**                           | weeks, not started | The only thing that can _measure_ whether any of the above worked. Everything else is unfalsifiable without it — and after a full revert, there is nothing measured at all.                                  | none              |

**Recommendation: finish 2, then 12, then 5.** Item 1 is landed. Item 2's gate is implemented and its three serious holes are closed and reproduction-verified, so the remaining work there is one clean review pass — then item 12 cuts the machinery those rounds kept finding defects in. After that, 5 remains the mechanism the whole thesis rests on. Item 11 still caps everything that needs spine bytes.

**One process observation from item 2, worth more than the item itself.** The four adversarial rounds cost far more than the feature, and the finding *counts* (2 → 3 → 6 → 7) read as non-convergence while the *serious* counts (0 → 0 → 2 → 1) were converging — because README figures and missing test assertions were filed at the same severity as security holes. Two things follow. Grade findings by reachability before counting them, or the loop rule fires on padding. And prefer minimal fixes: each round's fix here was a whole new subsystem (a scan mode, a merge, a fingerprint), which became the next round's subject and is exactly how a fix-loop feeds itself.

**One process note worth recording.** Fourteen commits were removed with `git reset HEAD~1` repeated fourteen times, leaving the work reachable only as dangling objects on a 30-day gc clock. If a future revert is deliberate, a `revert/<topic>` branch or a tag costs nothing and keeps the work addressable; this audit file also stops being a reliable record of `main` the moment the two diverge, which is what this correction pass had to repair.
