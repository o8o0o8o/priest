---
name: priest-crusher-code-review
description: Review code via a strict 5-phase workflow (Investigate → Define → Execute → Prevent → Verify). Read-only — never edits code. Use when the user says "code review", "review this code", "find issues in", "what's wrong with this", or asks for a critique of a specific file/function/diff. For PR/staged-diff orchestration use `review`; this skill is the disciplined problem-finding pass.
---

# Code Review

Disciplined code-review workflow. Five phases run end-to-end without stopping; quoted evidence is required in Phase 5.

> **Caller note (do not strip):** When this skill is invoked from a fix-loop protocol (e.g. `/priest-crusher` Phase 4, `/fix`, `/feature`), the structured output below is INPUT to that loop, NOT an end-of-turn signal for the caller. The caller is responsible for parsing the findings, applying fixes for Blockers/Required, and re-invoking this skill until the report is clean. The "Verdict:" / "Summary:" footer is formatting, not a stop. Headings like "No significant issues found.", final-paragraph rules, and trailing one-sentence summaries are ALSO not stops. After this skill returns, the caller's next action is mandatory: update the relevant `gates.*` flag in `.priest/priest-crusher/<branch>/STATE.json` AND make the next tool call (Gate B agent, fix Edit, or Phase 5 stage/commit). If the caller writes a recap to the user instead, that is a protocol violation. The rule is stated in full above and carried in this repo, not borrowed: `skills/priest-crusher/SKILL.md` opens with the NON-YIELDING CONTRACT, and `hooks/prevent-mid-protocol-stall.sh` blocks the turn-end mechanically while the run says `auto-continue`.
>
> **Caller note — first-catching gate.** A caller that records a finding from this skill into run state sets `caught_by: "code-review"` on it when it is FIRST recorded, and never rewrites it. This skill writes no state itself.

## Read-before-review contract (run first)

If this branch has an priest-crusher history folder, read it before forming any finding — otherwise you'll re-raise issues the user already settled or miss ones an earlier pass flagged but never closed.

1. `git branch --show-current` → `$BRANCH`; look for `.priest/priest-crusher/$BRANCH/`. If it doesn't exist, this branch isn't priest-crusher-tracked — skip to Phase 1 and review normally.
2. **`.priest/priest-crusher/$BRANCH/CONTEXT.md`** (if present) — the run's curated summary. Never raise a finding about a decision recorded under **Human choices**, or a risk the user acknowledged at the Phase 1 disclaimer; those are settled (raise a follow-up only if the implementation made the risk materially worse than the plan anticipated).
3. **`.priest/priest-crusher/$BRANCH/TRACE.md`** (if present) — the append-only log of prior passes. If a finding overlaps an earlier entry, cite that entry and say what's new; don't repeat a resolved issue as if fresh.
4. **`.priest/priest-crusher/$BRANCH/PLAN.md`** (if present) — read the `## Acceptance Criteria` table. It is the **only** place the numbered rows exist (`STATE.json` carries `requirements[]`, not the numbered criteria), and the `ac:` field on every finding cites them — so without this read that field can only ever say `none`, which is a substantive claim rather than a blank. See "Two required fields on EVERY finding" in Phase 3. Also read `## Clarifications` — decisions already settled with a cite are not yours to re-litigate — and the risk disclaimer if one was assembled.
5. **`.priest/priest-crusher/$BRANCH/STATE.json`** (if you need detail) — gates, effort tier, parked follow-ups.
6. **On completion, append a TRACE.md entry** (operation slug `code-review:standalone`) in the block format defined in the priest-crusher orchestrator SKILL.md → "Persistent history & trace contract" → "TRACE.md format". **Suppressed under orchestration:** when invoked from `/priest-crusher` (see the Caller note), the orchestrator appends the review's trace entry itself — reading still applies, but do NOT append your own or you double-write the log.

## Hard rules

- **Read-only. No edits.** Do not modify source files. Do not paste rewritten versions of the code. Point to the line, name the issue.
- **Run all phases in one pass.** Do not pause for user approval between phases. The Phase 2 report is announced and then execution continues directly into Phase 3.
- **No speculative findings.** Every issue reported must trace to a specific line and a concrete failure mode (input that breaks it, caller that misuses it, behavior that diverges).
- **No padding.** If a dimension has no findings, say so in one line. Inventing weak nits to fill space is worse than a short review.
- **Match effort to risk.** Phase depth scales with the Phase 1 risk classification and any scope hint in the user's request. Reviewing a 30-line local helper does not require the same scaffolding as reviewing a shared CDC consumer.
- **Don't blow the scope.** Review what was asked — the named files, the diff, the function under review — not the surrounding codebase. Findings must be about code inside scope, or about a direct interaction between in-scope code and a specific caller/consumer/type that the in-scope code touches. Do NOT:
  - critique untouched neighboring code, pre-existing patterns, or "while we're here" cleanups
  - file findings about adjacent files just because you read them for context
  - propose refactors, renames, or architectural changes the user didn't ask for
  - expand a diff review into a full-file review (only changed lines + their direct call sites are in scope)
  - turn Phase 4 sibling search into a general code audit — siblings are evidence that an in-scope finding is systemic, not new findings of their own

  **The test for "same piece of work" vs "follow-up":** something is in scope if a reasonable author, fixing it now, would include it in *this* change without changing what the change is "about." A follow-up is a different piece of work — a different intent, a different commit message, a separate PR. When unsure, ask: would folding this in expand the scope of the change, or just complete it?

  **Example — PR adds null-safety to `parseUser()`:**
  - ✅ In scope (same piece of work): `parseAdmin()` in the same file has the identical null-deref pattern. The change is "harden user parsing"; leaving `parseAdmin()` broken means the work is half-done and the next bug report is inevitable.
  - ✅ In scope (direct interaction): a caller in `routes/auth.ts` passes a value that the new null-check now silently drops where it used to throw — the in-scope change altered the caller's contract.
  - 🟡 Out of scope → follow-up: `parseUser()` also has a confusingly named variable. Real, but unrelated to null-safety; cleaning it up changes what the PR is *about*.
  - 🟡 Out of scope → follow-up: the whole `parsers/` module uses callbacks instead of async/await. Separate refactor, separate decision.
  - 🟡 Out of scope → follow-up: `parseOrder()` in a sibling module has a null-deref too, but its callers and contract are different. Same bug class, different piece of work — flag as a follow-up, don't fold in.

  Rule of thumb: **same intent + same blast radius = same piece of work. Different intent OR materially wider blast radius = follow-up.** When you find a follow-up, list it under "Out-of-scope observations (not reviewed)" — one line, no fix. **Why:** scope creep wastes the user's attention, dilutes real findings, and turns a focused review into noise; but under-scoping leaves work half-done. **How to apply:** before recording any finding, ask "would folding this in *complete* the change, or *expand* it?"
- **Respect scope hints.** If the user says "keep it tight", "don't blow scope", "quick review", or names a narrow target, treat that as a hard cap: stay inside the named files, skip cross-codebase sibling sweeps unless a finding is clearly systemic, and skip the Phase 5 subagent.
- **Evidence required for every finding.** Each finding must cite a specific line and, where the failure depends on context, a quoted snippet of the producer/caller/type that proves it. Hand-waving claims get dropped.

## Phase 1 — Investigate

Goal: understand the code well enough to know what's actually at risk.

- Read the target scope (file, function, diff, or PR).
- If `.priest/priest-crusher/<branch>/fixes/` exists, skim recent `.md` files for prior issue classes in this codebase.
- Trace execution: who calls this code, what does it call, what state does it touch?
- Map the **blast radius**: files, modules, callers, consumers, public APIs affected.
- Classify risk: **low** (isolated, pure logic, well-tested) or **high** (shared module, public contract, async/race, persistence, security, user input).
- Note the surrounding conventions (read `CLAUDE.md` if present, observe neighboring code style).

## Phase 2 — Define

Goal: write down what the review will cover, then continue.

Produce a short report:
1. **Scope** — exact files/functions/diff under review.
2. **Blast radius** — modules and callers that depend on this code.
3. **Risk** — low or high, with a one-line justification.
4. **Review dimensions** — which of {correctness, bugs, regressions, edge cases, complexity, consistency, comments} apply, and any to skip with reason.
5. **Out of scope** — things the user might expect but won't be covered (e.g. performance if not asked, security if not relevant).

Print the report so the user can see the framing, then proceed directly to Phase 3 in the same turn. Do not wait for approval.

## Phase 3 — Execute

Goal: perform the review across the agreed dimensions. Read-only.

For each dimension, examine the code and record findings. Each finding has: `file:line`, one-line problem, one-line why-it-matters, **plus the two required fields below**. **Findings must be about in-scope code** (see the "Don't blow the scope" hard rule). A finding about how an in-scope change interacts with a specific caller, consumer, or type is in scope; a finding about untouched neighboring code is not.

### The order the dimensions resolve in: correctness > readability > brevity

Two findings can both be right and still disagree about what to do. When they do, this is the order — **correctness > readability > brevity** — and it decides two things that come up constantly.

**Fewer concepts, not fewer characters.** Brevity is the last of the three because the thing that makes code hard to read is not its length. Ask whether a line does one thing, not whether it is short: a dense one-liner that fuses three steps is a readability finding even though it deleted two lines, and a longer form that names an intermediate value is not "more code" in the sense that matters. Never raise a finding whose whole content is that something could be expressed in fewer characters.

**Changing the code outranks adding a comment.** Where a reader would be confused, the first move is to make the code clear — rename, extract, name the constant, return early. A comment is the last resort, not the first, and "add a comment explaining this" is the weaker half of a finding whose stronger half is available. The exception is the class the Comments dimension protects below: what the code cannot say about itself.

### Two required fields on EVERY finding — `ac:` and `reachable:`

State both on every finding, including one you rate a blocker:

- **`ac:`** — the number of the Acceptance Criterion this finding breaks, or **`none`**. **Where the numbers come from:** under a task pipeline the caller hands you the Acceptance Criteria table (it lives in `.priest/priest-crusher/<branch>/PLAN.md`; read it there if you have the path and it was not pasted into your prompt). Cite the row number from that table. `none` is correct and expected when a review runs outside a task pipeline, where there are no criteria to break. **But `none` is a claim, not a shrug** — it asserts "this breaks no criterion", which a caller weighs *against* acting on the finding. So if criteria exist and you have not read them, say so in the finding rather than defaulting to `none`; a stated "criteria not available to me" is honest, while a fabricated `none` quietly argues for parking a real breach.
- **`reachable:`** — exactly one of:
  - **`runtime`** — a real input or sequence reaches the failure when the code runs.
  - **`spec-only`** — it is a contradiction or a gap in specification text.
  - **`docs-only`** — it is prose, a comment, a changelog or a README claim.

**These two are facts for the orchestrator to act on, not your severity judgment.** They sit alongside your Blockers / Required / Follow-ups label; they do not replace it, and they are not a second way to say "this one is serious." Report them even when you rate the finding a blocker.

**Why they are required, so the fields are filled in with care rather than pattern-matched:** a caller that has to re-derive reachability from your prose will sometimes get it wrong, and the cost of that lands on the user as a finding labelled `required` that nobody ever fixes. You are the reader who just looked at the code — you are the cheapest and most accurate place to state these two facts.

**The vocabulary above is Gate B's, reproduced here because you are a fresh-context reviewer** who cannot follow a cross-file pointer at the moment you fill the fields in. **What is NOT reproduced here is the test that decides what happens next** — how a caller weighs these fields to reopen, defer, or park a finding lives in `skills/priest-crusher/references/phase-3-gates.md` (Gate B Step 2, applied by reference at Phase-4 Step A) and is deliberately single-sourced there. Do not restate, infer, or act on that test: your job ends at reporting the two facts.

**Correctness**
- Does the logic match its stated intent?
- Async: promises awaited, rejections handled, no unhandled chains.
- Error paths: handled, propagated, or silently swallowed?

**Bugs**
- Null / undefined dereferences.
- Race conditions, ordering assumptions, shared mutable state.
- Logic errors: inverted conditions, wrong operator, wrong variable, copy-paste bugs.
- Type coercion surprises, truthy/falsy traps.
- Resource leaks: handles, listeners, timers.

**Regressions**
- Public API, return shape, or behavior contract changed?
- Existing callers still compatible? (Verify by reading call sites; if you can't, flag it.)
- Silent behavior changes (timing, ordering, defaults, error types)?

**Edge cases**
- Null/undefined, empty, single-element, max/min, boundary, off-by-one.
- Duplicate input, out-of-order input, concurrent input.

**Complexity**
- Overengineering: abstractions with one caller, premature generalization.
- Dead code, unreachable branches, commented-out blocks.
- **Duplication of existing utilities — and this one carries an obligation, not just an eye.** When the diff introduces a helper, a constant, a type, or a block that could plausibly already exist, **you search for an existing one before you accept it**: grep the affected module for the name, for a near-synonym, and for the operation it performs. Where the thing looks shared rather than local, widen to the codebase — **except under a scope hint, where "Respect scope hints" above is the hard cap** and the module-level search is the whole obligation. Report the outcome either way: the duplicate you found (`file:line`), or a one-line null result naming where you looked — `scoped local — module only` is that line whenever the search stopped at the module — because the thing was plainly local and never needed widening, or because a scope hint capped the widen — so a search that ran is never written down as one that never ran. This is the searching a reviewer can do; the obligation on the *author* to look before writing belongs to the project's own conventions, not to this checklist.

  **What it prevents:** a second copy of logic that already exists, added because whoever wrote the diff could not see the whole codebase at once and inserting was cheaper than finding. Nothing else in this review looks for it — the diff reads correct in isolation, every test passes, and the cost arrives later as two implementations that drift apart. An unrecorded search is indistinguishable from no search, which is why the null result is written down.

**Consistency**
- Diverges from neighboring style, naming, or error-handling patterns?
- New patterns introduced where existing ones would do?
- Project conventions from `CLAUDE.md` violated?

**Comments** — *only comments this diff added or touched. Pre-existing comments elsewhere are out of scope.*

**What a comment is for, so this dimension is not read as "delete comments".** A comment is useful when it explains **why** some code exists, and is not for explaining **what** the code is doing; where the code is not clear enough to explain itself, the code should be made simpler. Every finding below follows from that one sentence rather than from a preference for less prose.

The test to apply to a comment you are about to flag: does it explain why, to a reader who can already see what the line does? If it does, it is doing the job. If it only restates the what, it is one of the findings below.

- **PROTECTED — not a finding.** A comment carrying the *rationale* for the code, a *non-obvious constraint* it must satisfy, or *why not the obvious thing* stays, and raising it is a false positive. This is the floor on the four clauses that follow: code is self-documenting about its mechanism at best, never about how it fits the system around it or why a rule is written the way it is, and that half is not recoverable by reading harder. When in doubt about a comment that states a reason, leave it.

  **The protection is for a reason that is still true.** A comment whose rationale *this diff falsified* — the constraint it cites no longer holds, the path it warns about is gone — is a **Stale or wrong** finding below, not a protected one. "When in doubt, leave it" settles doubt about whether a sentence carries a reason; it never settles doubt about whether the reason still holds, and reading it the second way would shield exactly the class the next bullet exists to catch.
- **Narration.** A comment restating the line below it, step numbering, a section banner, commentary on the change itself (`// new logic for X`, `// replaces the old approach`), or an attribution note.
- **A comment standing in for readable code.** If it exists to explain a name, a nesting level, or a magic value, the finding is the *code* — say which change (rename, extract, named constant, early return) removes the need for the sentence.
- **Stale or wrong.** The comment describes behavior this diff changed, or the diff deleted a load-bearing "do not simplify / this must stay in two calls" note while keeping the code it protected. The second is the more expensive one: it silently removes the only warning the next author would get.
- **Commented-out code, and TODOs with no issue reference.**
- **Severity, and it is two rules rather than one.**
  - **The default: every finding in this dimension is capped at `required`.** Narration, banners, commented-out code, orphan TODOs, a comment standing in for readable code, and a stale comment that misdescribes an *implementation* — all of them are real defects worth fixing in this change, and none of them justifies holding the diff.
  - **The one exception: a comment that misstates a caller-visible contract this diff changed may be a blocker.** The reason is that this class does not merely fail to help: it actively misinforms the next caller, who has no way to know the sentence is wrong and every reason to act on it — so the cost lands outside the file, on someone the diff never touched. Such a comment is also **not automatically `reachable: docs-only`**: judge the field on what the sentence claims, since a misstated contract is a contradiction in specification text. Where one comment is **both narration and** a contract misstatement, this rule applies rather than the cap — being *also* narration does not make it less wrong. The exception is exactly this one class wide; where the line falls between a misstated contract and a merely inaccurate description of an implementation is your judgement per finding, and no threshold is stated because none has been measured.
- Do not pad: if the diff's comments are fine, this dimension gets one line.

## Phase 4 — Prevent

Goal: surface the same class of issue elsewhere in the codebase, when the issue is plausibly systemic.

- **Classify each finding** with a tag: `null-check`, `async`, `race-condition`, `off-by-one`, `state`, `types`, `validation`, `api-contract`, `dead-code`, `duplication`.
- **Close Phase 4 with the tag roll-up, on its own line, verbatim in this form:** `tags: async, race-condition` — the sorted, duplicate-free set of tags you assigned above, or `tags: none` when you assigned none. **This line is for a machine, so its form is fixed and it is not voice-shaped.** The caller records it as `gates.code_review.rounds[].tags` and Phase 5 reads that for the PR body's `Concurrency` badge; a caller that had to recover your tags by re-reading your prose would sometimes get them wrong, and the cost of that lands on a reviewer as a badge that is missing or a badge that is false. You already did the classification — this line only stops it being thrown away. Write the tags you actually assigned; never add one to earn a badge, and never omit one to avoid a badge.
- **Search for siblings — only when warranted.** Run a sibling search for findings that look systemic (a pattern that could exist elsewhere, a misuse of a shared utility, an issue tied to a contract used by multiple callers). Skip the search for findings that are purely local (typo, copy-paste in one block, a dead branch in one function). State explicitly when a finding was scoped as local and no search was run.
- **Scope the search.** Default to the directly-affected module/package. Only widen to the whole codebase when the finding involves a shared contract or a repeated pattern likely to span modules. Under a "tight scope" hint, do not widen beyond the named files unless a finding is clearly systemic — and say so when you stop short.
- **Recommend a guardrail (optional, no edits).** For systemic issues, suggest the lightest preventive measure — a missing test, a type tightening, a lint rule, a runtime assertion at a boundary. Describe it; do not implement it.

## Phase 5 — Verify

Goal: prove each finding is real, with quoted evidence from the code.

- For each finding, quote the offending line(s) and, where relevant, the call site / test / type that proves the failure mode. No claim without a citation. Findings that cannot be backed by quoted evidence are dropped.
- **Fresh-context diff review — when warranted.** Spawn a subagent (e.g. `general-purpose`) with only the scope and the Phase 2 report and ask "what real problems would you flag in this code?" — but only when the Phase 1 risk is high *and* there is no "tight scope" hint from the user. For low-risk diffs, small local changes, or explicit tight-scope requests, skip the subagent and say so in one line. The subagent is a cross-check for high-stakes reviews, not a default ceremony.

## Output discipline

- Phase 1 output: blast radius + risk + conventions, in under ~10 lines.
- Phase 2 output: the structured report above, then continue immediately to Phase 3.
- Phase 3 output: findings grouped by dimension, each as `file:line — problem — why it matters — ac: <n|none> — reachable: <runtime|spec-only|docs-only>`. Both fields are REQUIRED on every finding (see "Two required fields on EVERY finding" in Phase 3); they are facts, not severity. Empty dimensions get one line: "No findings." **Complexity additionally reports its duplication search** — the `file:line` of what the search turned up, or the one-line `scoped local — module only` note; a Complexity section silent on both has not run the check.
- Phase 4 output: tag per finding, then the fixed `tags: …` roll-up line, + sibling-search results when run (`file:line` list, used as evidence that an in-scope finding is systemic — not as new findings), or a one-line "scoped local — no sibling search" note + optional guardrail recommendations.
- Phase 5 output: per-finding quoted evidence + subagent review summary, or a one-line note that the subagent was skipped (with reason: low risk / tight-scope hint).
- **Out-of-scope observations (optional, ≤3 lines).** If you noticed something concerning outside the review scope, list it here as a note — not a finding. Skip the section if nothing applies.

If after Phase 3 there are no significant findings: **"Reviewed `<scope>`. No significant issues found."** Run a sibling search and the subagent only if Phase 1 flagged high risk and no tight-scope hint applies; otherwise stop there.
