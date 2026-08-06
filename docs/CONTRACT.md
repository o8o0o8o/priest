# Contract — the `auto-task-plugin` interface

Everything `priest` is allowed to read from, and write to, a run. **This is the load-bearing document.** If a field is not listed here, do not depend on it.

Sibling repo: `../auto-task-plugin` (branch `main`). Version this contract was derived from: **v0.29.0**.

> **Rule 0 — the plugin does not know `priest` exists.** No change to `auto-task-plugin` may be required to make a `priest` feature work. If something is unreadable, the fix is either to read something else or to propose a *generally useful* addition to the plugin on its own merits. A field added "for the dispatcher" is a design smell.

---

## 1. Where a run lives

```
<worktree>/.auto-task/<branch>/
  STATE.json      # machine-readable run state — the interface
  PLAN.md         # the approved contract: task breakdown + Acceptance Criteria table
  CONTEXT.md      # the task's gathered context
  TRACE.md        # append-only log of operations and their outcomes
  artifacts/      # test output, screenshots, evidence cited by gates
```

Runs live in **per-branch git worktrees**. One clone can hold many in flight simultaneously.

The clone-wide terminal ledger is separate:

```
<clone>/.auto-task/outcomes.jsonl   # append-only, one row per run that reached phase: "done"
```

It is **opt-in** — `hooks/record-outcome.sh` is a silent no-op unless the file already exists (`touch` to enable). Multi-writer, lock-protected. Rows carry the run's terminal shape: phase, effort tier, iteration counts, gate results, duration, `external.status`.

### Enumerating runs

Do not hand-roll a worktree scan. `auto-task-plugin/hooks/auto-task-resume-list.sh` already enumerates every run on the clone (all worktrees plus the main tree) and is **read-only** — it never writes state, touches git history, or removes anything. Shell out to it.

---

## 2. `STATE.json` — fields `priest` reads

### The interrupt vector

| Field | Values | Meaning |
|---|---|---|
| `expected_next_action` | `auto-continue` | The run intends to keep going. A turn that ends here **crashed** (timeout, context limit, tool error) — it did not yield. |
| | `user-approval` | A legitimate human gate is pending. **This is the dispatcher's primary trigger.** |
| | `user-push-prompt` | The single Phase-5 push / PR / hold ask. |
| | `null` | Terminal, or pre-approval. |

This field is mandatory on every state write after `approved: true`, and mechanically enforced: the Stop hook `prevent-mid-protocol-stall.sh` **blocks the model's turn from ending** while the value is `auto-continue`. That is what makes `phase:auto-continue` a reliable crash signal rather than an ambiguous one.

### Position

| Field | Notes |
|---|---|
| `phase` | `define` → `execute` → `self-verify` → `gate-a` → `review` → `gate-b` → `handover` → (`bot-review` / `preview` / `external` / `release`) → `done`. Written explicitly on entry to each phase; it is the resume anchor. |
| `approved` | `false` until the Phase-1 gate clears. |
| `title` | Cosmetic run label. **Never** branch on it — the plugin's own rule is that the label never changes control flow. |
| `effort.tier` | `light` \| `standard` \| `heavy`. Sets loop budgets. |
| `iteration.fix`, `iteration.review` | Loop counters. The budget gate keys on `max(fix, review)`. |
| `base` | Base commit; the staleness check reads it. |

### Policy snapshot (written at Phase 1, stable for the run)

| Field | Values |
|---|---|
| `autonomy` | `supervised` (default) \| `autonomous` |
| `landing` | `pr` (default) \| `direct` |

`priest` **runs against `supervised`.** See DESIGN §2 for why — briefly, `autonomous` makes the plugin approve its own plan inside its own context, which is a self-signature, not a gate. A dispatcher answering a `supervised` gate from a separate process is a real second opinion.

### Gates

| Field | Notes |
|---|---|
| `gates.self_verify.passed` | Phase 3. Blocked by any `inconclusive` AC. |
| `gates.gate_a.passed` | Completeness verifier. |
| `gates.code_review.passed` | Phase 4. |
| `gates.code_review.tool` | Must be `"skill:auto-task-code-review"` — `enforce-gates.sh` blocks the Phase-5 commit otherwise. |
| `gates.code_review.reviewed_diff_sha` | Hook-checked staleness boundary. **Any edit `priest` makes outside a run invalidates this.** |
| `gates.gate_b.passed` | Adversarial verifier. |
| `gates.gate_b.passes[]` | Per-pass records — see below. |
| `gates.loop_budget.acked_through` | Read by `enforce-gates.sh` (commit block) and `prevent-mid-protocol-stall.sh`. |
| `gates.merge.required` / `.acked` | **The land gate.** `enforce-gates.sh` blocks `git push`, direct-to-main `git merge`, and `gh pr merge` while `required && !acked`. |

**`gates.gate_b.passes[]` entries** — `{ n, scope, blockers, required, followups, reopened, self_inflicted, fixed_lines, diff_sha, at }`.

Two fields matter to `priest`:

- **`reopened`** — the convergence test's basis, and the only count compared across passes. `blockers`/`required` are raw label counts the test deliberately does not use.
- **`self_inflicted`** — true when a pass found a defect *inside a previous pass's fix*, attributed mechanically via content-addressed `fixed_lines` hashes (never line numbers). **The second such pass in a run is a stop signal**: the fixes have become the defect source. `priest` parks there rather than granting another round.

`scope` partitions the budgets: `main` for the ordinary Phase-4→Gate-B loop, or `regate:docs` / `regate:merge` / `regate:bot-fix` / `regate:release`. Counting is per scope.

### The decision record

| Field | Notes |
|---|---|
| `assumptions[]` | **Append-only ledger of every consequential call made without a human.** Existing kinds: `thin-cite-decision`, `risk-accepted`. Read by *no hook* — it exists purely to be surfaced to a human at the merge gate or in the PR body. This is `priest`'s primary review input, and where it must record its own decisions. |
| `clarify_forward_pending` | `{ pending, kind }` — the run is paused waiting for a task owner to answer forwarded questions. Not a dispatcher-answerable state. |

### Run metrics (informational; gate nothing)

`estimate`, `actuals`, `quality`, `checks[]`. Token/time fields are `null` — never `0` — when a measurement could not be taken or was rejected. **Treat `null` as "excluded", never as zero.** `actuals.duration_min` comes from the hook-stamped run clock, and spans that are negative or exceed 12h are rejected to `null`.

### Post-PR phase objects

`preview`, `bot_review`, `external`, `release`. Each is `null` when its phase never ran. Each has a canonical `status` enum documented in the plugin's `references/state-schema.md` — read it there rather than inferring from observed values, and note the explicit terminal-vs-in-flight rules (e.g. a Phase-7 `FAIL` is **done-with-a-negative-verdict**, not an open loop; a Phase-8 `awaiting-external` is genuinely in-flight and must not be recorded as done).

---

## 3. Yield points — where a run stops

The authoritative table lives in the plugin's SKILL.md ("Yield-point contract"). What produces a `user-approval` stop:

| Surface | Trigger |
|---|---|
| Phase-1 plan approval | `supervised` mode, unconditional |
| Loop-rule surface | any of the 5 clauses below fires |
| Clarify **Asked bucket** non-empty | a genuine ambiguity |
| Unresolved **INCONCLUSIVE** AC | an AC that could not be verified |
| Destructive-op confirmation | `guard-dangerous-ops.sh` |
| Fix-loop budget ack | `max(iteration.*)` over the tier budget |
| Merge gate (Phase 5 step 7b) | `autonomous`+`direct`, or `risk >= risk_gate_threshold` |
| Phase-5 docs-update ask | `docs_update_mode == "ask"` **and** a non-empty staleness report |
| Phase-9 release ask | `release_mode == "ask"` **and** something to release |
| Phase-8 `awaiting-external` / `declared` | external change handed to a human |

And `user-push-prompt`: the single Phase-5 push / PR / hold ask.

### The Loop rule (the only mid-pipeline exit conditions)

1. **Progress** — two consecutive iterations with no measurable progress → surface.
2. **In-scope** — a finding outside the approved ACs → surface.
3. **Unblocked** — external blocker (credentials, infra, an uncovered design decision) → surface.
4. **No test flakiness** — any non-reproducible failure → surface.
5. **Returns have not diminished** — a round whose blocker+required count fails to *decrease* → converged → surface. At Gate B, count only findings that **reopened**. One non-decreasing round fires it.

Clause 5 exists because clause 1 cannot catch a loop finding genuine-but-trivial defects forever — a real run reached 28 review rounds, every one finding something real.

### The Surfacing protocol — the escalation payload, pre-built

When the loop rule fires, the plugin already:

1. Sets `expected_next_action: "user-approval"`.
2. Appends a TRACE entry `operation: auto-task:surfaced`, `outcome: surfaced`, with the clause, the evidence, and links to artifacts.
3. Writes a status containing **why stopped** (clause + evidence) · **current state** (done / pending / failing) · **suggested next move** (one or two concrete options).

`priest` **forwards** this. It does not author it. Its own additions are the recommendation, the reasoning, and the resume command.

### Two hard stops that survive even `autonomous` mode

- a non-empty clarify **Asked bucket**
- an **unresolved INCONCLUSIVE AC**

Neither is ever auto-approved by the plugin. **`priest` never auto-answers either.** They are what makes optional plan-approval defensible in the first place; a dispatcher that answers them has removed the last thing holding the safety argument up.

---

## 4. What `priest` may write

| Target | Allowed? |
|---|---|
| Resume a run by invoking `claude -p` in its worktree | **Yes.** This is the only way it applies anything. |
| Append to `assumptions[]` (via the resumed run, kind `dispatcher-*`) | **Yes — required.** Every decision `priest` makes in a human's place must land here, so the human at the merge gate still sees everything decided without them. Anything less breaks the plugin's invariant that *optional plan-approval never means silently decided*. |
| Its own logs under `priest/`'s own directories | Yes. |
| Edit the run's source files directly | **Never.** It breaks `gates.code_review.reviewed_diff_sha` (staleness), the single-commit rule, and Gate B's `verified_diff_sha` delta boundary — creating exactly the unreviewed-diff condition the hooks exist to catch. |
| Write `STATE.json` directly | **Never.** State transitions are the run's, and flipping a gate flag from outside is the same contract violation as the model flipping one without running the gate. |
| Ack the merge gate | **Never.** |
| Set `autonomy: autonomous` to skip a gate it doesn't want to answer | **Never.** Not answering is `park`, not bypass. |

---

## 5. Guardrails that hold regardless

These are hooks in the plugin, and a hook returning `deny` blocks the tool **even under `bypassPermissions`**. This is what makes it safe for `priest` to run non-interactive:

- `enforce-gates.sh` — blocks the Phase-5 commit unless the gates are genuinely passed; blocks a land while the merge gate is unacked; enforces the loop budget.
- `guard-dangerous-ops.sh` — destructive-op interrupt.
- `prevent-mid-protocol-stall.sh` — Stop hook; blocks turn-end on `auto-continue`.
- `block-ai-attribution.sh` — no AI-attribution trailers in commits.

`priest` must not disable, bypass, or work around any of them. If a hook blocks it, the hook is right.
