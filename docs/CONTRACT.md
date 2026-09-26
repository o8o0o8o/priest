# Contract — the `priest-crusher-plugin` interface

> **Telemetry retired.** The decisions, retrospective, final-review and findings-ledger
> stores, and the twenty-one commands that read and wrote them, were removed. Passages
> below that name those commands or stores describe machinery that no longer exists;
> they are kept because the reasoning still explains why things are shaped as they are.
> What priest measures now is in [`METRICS.md`](METRICS.md): time to handover, extra time
> after it, tokens per step, and escalations per run.


Everything `priest` is allowed to read from, and write to, a run. **This is the load-bearing document.** If a field is not listed here, do not depend on it.

**Adapter-scoped, and that is about to matter more.** Every field here is a
`priest-crusher` field and none of it is `priest` core — the document sits under `docs/`
because it is long and cross-referenced, not because it is plugin-neutral.
[`VISION.md`](VISION.md) V3 adds more scenarios and V3a makes the adapter
interface real, so the rule to hold onto is: **a second adapter gets its own
contract document, and nothing from this one is promoted to core on the way.** A
field two plugins happen to share is still two adapters' fields.

Sibling repo: `../<sibling>` (branch `main`).

**Derived from — pinned:**

| | |
|---|---|
| Plugin version | `0.41.0` (`.claude-plugin/plugin.json`) |
| Commit | `4715760` |
| Verified | 2026-08-06 |

A version alone is not enough to detect drift — a plugin's `main` routinely moves past its newest tag, and it did here: this contract was first written against `1b16e0c`, two commits past `v0.29.0`, and every field below was re-verified against `1d49007` when the pin moved to `0.30.1`. Pin the commit and check it:

```bash
bin/priest-contract-drift          # exits 3 when the pin is stale
```

When the pin is stale, re-verify the field claims below against the plugin **before** trusting them. CLAUDE.md's rule stands: when the plugin and this document disagree, the plugin wins and this document is stale.

> **Rule 0 — the plugin does not need `priest` to be *driving*.** The two ship together — `priest-crusher` lives at `plugins/priest-crusher/` and is never distributed alone — so the plugin may call an installed `priest-*` command, and its Phase 1 does. **How much it does is a measured number rather than an impression:** two executable lines in the plugin's shell code that run — `hooks/settings.sh policy`, fail-open, reading priest-policy's docs/release keys — plus tests, and two runtime calls in the workflow's own `SKILL.md` — both re-counted by the one-line command published in §6 below, under *Coupling in the other direction*. Cite the figure with that command or not at all; a count without its re-count is what went stale here before. What it may never require is a **dispatched** run: `/priest-crusher` typed directly, with no `/priest` in the loop, must work end to end. So no change to `priest-crusher-plugin` may be required to make a `priest` feature work. If something is unreadable, the fix is either to read something else or to propose a *generally useful* addition to the plugin on its own merits. A field added "for the dispatcher" is a design smell.

---

## 1. Where a run lives

```
<worktree>/.priest/priest-crusher/<branch>/
  STATE.json          # machine-readable run state — the interface
  PLAN.md             # the approved contract: task breakdown + Acceptance Criteria table
  CONTEXT.md          # the task's gathered context
  TRACE.md            # append-only log of operations and their outcomes
  artifacts/          # test output, screenshots, evidence cited by gates
  recon/              # Phase-1 recon: screenshot-before/after.png, ac-<n>-baseline.*
  fixes/              # fix-loop working files
  .run-clock.json     # hook-stamped run clock — the source of actuals.duration_min
  .stall-block-count  # Stop-hook block counter
```

`<branch>` keeps its slashes literally: branch `fix/auth-bug` → `.priest/priest-crusher/fix/auth-bug/`. It must match `git branch --show-current` verbatim, because the hooks resolve state from it.

**The root moved, and the legacy one is still readable.** Runs used to live at
`<worktree>/.crusher/<branch>/`; they live under `.priest/priest-crusher/` now, because
`priest-crusher` is part of `priest` and is never distributed alone — one gitignored
directory holds both halves' state instead of two kept in sync. The root is
*resolved* in two places, one per side: `priest_crusher_run_root` in
`plugins/priest-crusher/hooks/lib/run-root.sh` and `priest_run_root` /
`priest_state_path` in `lib/priest-lib.sh`. Both prefer `.priest/priest-crusher/` and
fall back to `.crusher/` **only when a clone has the old directory and not the
new one** — that is for runs already on disk at the moment of the move, not a
supported second layout. Nothing migrates a run automatically; a run in flight
finishes where it started.

**Resolved in two places is not the same as named in two, and this paragraph used
to claim the stronger thing.** Twelve files under `bin/`, `lib/` and
`plugins/priest-crusher/hooks/` spell `.priest/priest-crusher` on a non-comment line. It is
published with the command that re-counts it, and `tests/leak-counts.test.sh` pins
the two figures derived from it here as well as this one:
`for f in $(find bin lib plugins/priest-crusher/hooks -type f); do [ "$(grep -v '^[[:space:]]*#' "$f" | grep -c '\.priest/priest-crusher')" -gt 0 ] && echo "$f"; done` (`grep -c`, not `grep -q`: under `pipefail` an early-exiting `grep -q` makes the pipeline fail on SIGPIPE and silently drops matching files — see `README.md`). Three of
them are where it belongs — `hooks/lib/run-root.sh`, `lib/priest-paths.sh`, and
`rrs_run_root` in `hooks/lib/resolve-run-state.sh`, which holds the fallback used
when `run-root.sh` itself fails to load. That leaves **nine** that merely
name it, seven of them code and two data (`lib/schema/dispatch.schema.json`,
`lib/schema/run-state.schema.json`). So only the consumers that actually *call* a
resolver honour the legacy layout. Which ones do is the useful fact, and it is
held by a test rather than by this sentence:
`tests/run-root.test.sh` pins the two resolvers' precedence, and
`tests/run-root-fallback.test.sh` pins the consumers — `enforce-gates.sh` and
`prevent-mid-protocol-stall.sh` — against both layouts, and `priest_run_root_of`
directly, now that `bin/priest-report` (its only caller) is retired.
The first three of those spelled the literal until they were fixed, and the two
hooks' version of the bug was a silent fail-open: no state found on a legacy
clone meant the gate allowed the commit and the anti-stall guard stayed off.
Every file not in that test is unmeasured, which is the honest status of the
rest.

### `.run-clock.json` — the sidecar's own field shape

```json
{ "created_at": "<ISO-8601 Z>", "updated_at": "<ISO-8601 Z>",
  "base": "<state.base — which RUN this clock describes>", "sealed": false }
```

Documented here because `bin/priest-progress` reads these fields **directly**, rather than reading the `actuals.duration_min` the plugin derives from them — and a field this repo depends on but does not document is one `bin/priest-contract-drift` cannot check, so a rename upstream would change a reading with nothing catching it.

- **`base` scopes the clock to a run, not to a branch.** A branch folder outlives the run that created it, so a second run in the same folder can find the first run's sealed clock. A reader that ignores `base` reports the previous run's span as this one's — a plausible number nothing downstream can detect.
- **`sealed`** is set by the first stamp that observes `phase: "done"`; every later stamp is a no-op.
- **A reader that does not stamp sees `updated_at` as of the last turn that *ended*.** The plugin's own consumers call `rc_stamp` before reading; `priest` may not, because stamping is a write inside a run. What `priest` computes from this file is therefore a **lower bound** on elapsed time, never the elapsed time.
- The plugin rejects a span that is negative or exceeds 12h to `null` when recording `actuals.duration_min`. That bound belongs to the *recorded measurement*; a live reading is not obliged to copy it, and `priest-progress` deliberately does not — an overnight run renders as a large overrun rather than as an absence.

Runs live in **per-branch git worktrees**. One clone can hold many in flight simultaneously.

The clone-wide terminal ledger is separate:

```
<clone>/.priest/priest-crusher/outcomes.jsonl   # append-only, one row per run that reached phase: "done"
```

It is **opt-in** — `hooks/record-outcome.sh` is a silent no-op unless the file already exists (`touch` to enable; `record-outcome.sh:88`). Multi-writer, lock-protected. It fires only at `phase: "done"`. Rows carry the run's terminal shape across 36 fields: `terminal_state`, `tier`/`tier_initial`, `fix_iterations`, `review_iterations`, `gate_b`, `defects_early`/`defects_late`, `first_pass_ac`, `flaky`, `test_integrity_fail`, `diff_loc`, `merge_gate_required`/`_acked`, `external_status`, `plugin_version`, est/act token+duration pairs.

> ⚠️ **`escalations` is not what the name suggests.** It is `(.effort.history // []) | length` (`record-outcome.sh:255`) — the count of **effort-tier** escalations (`light`→`standard`→`heavy`). It has nothing to do with a human being blocked. Reading it as "how often did this run need a person" gives a confidently wrong answer under a name that collides with `priest`'s core vocabulary.

**No ledger field records human surfaces at all** — there is no yield count, no acked-clause list, no surfaced-clause histogram. So "where do runs stall on a person" is *not* answerable from this file, and Rule 0 forbids adding it. That question is answerable only from `priest`'s own `decisions.jsonl`, which is why that log is specified as the outer loop's corpus and not merely as an agreement tally. See DESIGN §5.

### Enumerating runs

Do not hand-roll a worktree scan. **`bin/priest-run-list`** already enumerates every run on the clone (all worktrees plus the main tree) and is **read-only** — it never writes state, touches git history, or removes anything (`exit 0` always, fail-open). Run it with `--json`.

It is **priest's own command**, and it used to be the plugin's own read-only hook. Enumerating the runs on a clone is priest's question rather than the workflow's, and while that script lived in the plugin, priest had to resolve the plugin root and shell into it to answer its own question. Nothing in `lib/` or `bin/` executes a plugin script any more — `tests/no-silent-invocation.test.sh` asserts that set is **empty**, where it used to assert exactly one.

Each `--json` object carries, with explicit `null` when unknown:

```
phase title description branch worktree worktree_present is_current
resumable effort last_activity last_activity_ts pr_url state_path parse_ok
```

Sorted most-recent-first by `last_activity_ts`. `resumable = phase != "done" && parse_ok`.

> ⚠️ **`last_activity_ts` is not file freshness.** It is `(($lastat | fromdateiso8601?) // $mtime)` (`bin/priest-run-list`) — it *prefers* a timestamp the run wrote about itself and falls back to mtime only when that is unparseable. A run whose history entries are stamped at midnight reports `last_activity: "10h ago"` for a `STATE.json` written seconds earlier; this was observed on the first live poll. For "is this run moving right now", `stat` the state file. **Narrated activity is not observed activity** — the third field in this contract whose name promises more than it measures.

**It does not emit `expected_next_action`.** So enumeration is two hops: take `state_path` from the enumerator, then read the interrupt vector out of that `STATE.json` directly. Do not ask for the field to be added — that is a Rule-0 violation (a plugin change existing only for the dispatcher), and the second read is free.

A `parse_ok: false` row is a degraded row (truncated or unparseable state, all keys `null`). Treat it as **unclassifiable, never as terminal** — park it and surface the path; it is the one case where the enumerator's fail-open posture could otherwise read as "no runs pending."

---

## 2. `STATE.json` — fields `priest` reads

### The interrupt vector

| Field | Values | Meaning |
|---|---|---|
| `expected_next_action` | `auto-continue` | The run intends to keep going. A turn that ends here **crashed** (timeout, context limit, tool error) — it did not yield. |
| | `user-approval` | A legitimate human gate is pending. **This is the dispatcher's primary trigger.** |
| | `user-push-prompt` | The single Phase-5 push / PR / hold ask. |
| | `awaiting-agent` | A spawned agent is in flight and its report has not arrived. **Quiet is the normal case here, not a crash** — the Stop hook allows this yield, unlike `auto-continue`, so a turn that ended here ended legitimately. But the allowance is capped (`CRUSHER_AGENT_WAIT_LIMIT`, default 3 consecutive turn-ends in an unchanged state), so quiet that outlasts any plausible subagent is a crash after all, and `classify.jq` reads it as one past `stale_sec`. The two readings are separated by age, never by the value alone. |
| | `null` | Terminal, or pre-approval. |

This field is mandatory on every state write after `approved: true`, and mechanically enforced: the Stop hook `prevent-mid-protocol-stall.sh` **blocks the model's turn from ending** while the value is `auto-continue`. That is what makes `phase:auto-continue` a reliable crash signal rather than an ambiguous one.

### Position

| Field | Notes |
|---|---|
| `phase` | <!-- phase-vocabulary:begin --> `define` → `execute` → `self-verify` → `gate-a` → `review` → `gate-b` → `handover` → (`bot-review` / `preview` / `external` / `release`) → `done`. <!-- phase-vocabulary:end --> Written explicitly on entry to each phase; it is the resume anchor. |
| `approved` | `false` until the Phase-1 gate clears. |
| `title` | Cosmetic run label. **Never** branch on it — the plugin's own rule is that the label never changes control flow. |
| `effort.tier` | `light` \| `standard` \| `heavy`. Sets loop budgets. |
| `iteration.fix`, `iteration.review` | Loop counters. The budget gate keys on `max(fix, review)`. |
| `base` | Base commit; the staleness check reads it. |

**The `phase` chain above should match `_VOCABULARY` in `lib/progress.jq`**, the one authority for this vocabulary, but nothing checks that any more — `tests/phase-enum-ratchet.test.sh` (deleted) was deleted. Two rules the delimiters impose: exactly **one** marker pair per file (so this convention cannot be demonstrated inside a file that uses it — a second pair is refused, because it is what silently corrupted the region before the refusal existed), and only declaration tokens between them (a backticked aside inside the region reads as a phase not in the vocabulary). Reword freely inside the markers; if you rewrite the declaration across a wider span, move the end marker.


### Identity

| Field | Notes |
|---|---|
| `branch` | The resolved branch name; matches `git branch --show-current` and the state path. |
| `description` | The verbatim task input. Free text — never branch on it. |
| `pr_url` | `null` until Phase 5 opens one. |

### Policy snapshot (written at Phase 1, stable for the run)

| Field | Values |
|---|---|
| `autonomy` | `supervised` (default) \| `autonomous` |
| `landing` | `pr` (default) \| `direct` |

Both are Phase-1 snapshots of the resolved policy, deliberately pinned so the run's interaction model stays stable even if settings change mid-run. **Read these two, not their `settings.resolved` equivalents** (`autonomy`, `landing_model`), which are live-re-read values.

### `settings` — the resolved settings snapshot

Shape: `{ source, resolved: { … }, at }`. `source` is the `settings.sh` path, or `null` with a `note` when settings were unavailable (fail-open; the run proceeds on defaults). Refreshed on resume.

`settings.resolved` carries the merged `defaults ⊔ global ⊔ project` view. Keys observed on a real run:

```
autonomy  landing_model  docs_update_mode  release_mode  risk_gate_threshold
external_actions_mode  bot_review_autofix  has_preview_deployment
preview_autodetect  preview_wait_mode  preview_timeout_min
telemetry_enabled  telemetry_satisfaction_prompt  test_integrity_guard
budget_blowout_factor  visual_assets_enabled
```

**This object is load-bearing for routing, not informational.** Three yield surfaces in §3 are gated on it and cannot be classified without it:

| Surface | Gated on |
|---|---|
| Phase-5 docs-update ask (legacy runs only — no `run_answers`) | `docs_update_mode == "ask"` |
| Phase-9 release ask (legacy runs only — no `run_answers`) | `release_mode == "ask"` |
| Merge gate (risk path) | `risk_gate_threshold` |

Treat a missing key as **unknown, never as the default**: `settings.source == null` means the run itself could not resolve settings, so `priest` inferring a default there would be inventing the very value the run declined to assume.

### `checks[]` — the checks manifest, and NOT the INCONCLUSIVE signal

Entry shape: `{ name, category, command, gate, result, evidence, at }`.

| Sub-field | Notes |
|---|---|
| `gate` | Which gate the check is bound to — `self-verify` \| `gate-a`. |
| `result` | `pass` \| `fail` \| `info` \| `warn` \| `skip` (observed). `skip` is the fail-open value: `hooks/checks.sh` emits it for **every** row when it cannot inspect the diff, so all-`skip` records that the checks never ran rather than that they found nothing. **Nothing here gates anything** — see the note below. |
| `evidence` | Free-text measurement summary. Payload material, never a routing input. |

**This set is not the AC-verdict set, and the two are maintained separately.** `checks[].result` is the five values above; the AC verdict in `history[]` is `pass` \| `fail` \| `inconclusive` (below). They overlap on `pass` and `fail` and diverge everywhere else — neither contains the other, so widening one says nothing about the other. `info` and `inconclusive` are the pair that invites the mistake, and the note below is why.

> ⚠️ **An INCONCLUSIVE AC does not appear here as `inconclusive`.** It records **`result: "info"`** with the word flagged inside the free-text evidence note (SKILL.md:474). And `info` is *also* the value for ordinary informational checks — a live run carries `info` rows with no inconclusive AC anywhere. So `checks[]` cannot distinguish the two without parsing evidence prose, which is exactly what `priest` must not do. **`checks[]` is not the hard-stop signal.**

**And it gates nothing at all — it is a manifest, not a gate.** `enforce-gates.sh` reads no field of `state.checks[]`; where a commit is blocked for diff hygiene, the hook decides it by re-running `checks.sh` **live at commit time** and reading *that* output, so a recorded row here can neither cause a block nor clear one. The plugin is the authority and says the same: `references/state-schema.md` — *"They never gate a commit"*; `references/phase-3-gates.md` — *"is a manifest rather than a gate signal"*. Do not write a rule on `checks[].result`; it would have no teeth.

### Unresolved INCONCLUSIVE ACs — the actual structured read

The AC verdict is structured, and it lives in `history[]`:

```
{ phase: "self-verify-ac" | "gate-a-ac", ac, result: "pass" | "fail" | "inconclusive", evidence, at }
```

**That closed set applies to `*-ac` entries and to nothing else.** `result` on any other `history[]` entry is **free text** — `define-disclaimer` writes `not-required`, `execute-checkpoint` writes `drift`, and neither is an AC verdict. `lib/schema/run-state.schema.json:73` states both halves and `bin/priest-run-state` enforces exactly the closed half, leaving the free half alone. So there is no single "`history[]` result vocabulary" to widen: a value seen on a non-AC entry is not a candidate AC verdict, and the set above is not the `checks[].result` set.

`history[]` is **append-only**, so an `inconclusive` entry outlives its own resolution. Two corrections are mandatory or the detection escalates the same AC forever:

1. **Re-verification** — take only the *latest* verdict per `ac`. History is chronological, so the last entry for an `ac` is its current verdict.
2. **Descope** — the INCONCLUSIVE floor's other exit marks the covering requirement `status: "dropped"` (`phase-3-gates.md:86`). A dropped AC is no longer a criterion of this run, and is found via `requirements[].covered_by_acs[]`.

So the always-escalate rule *unresolved INCONCLUSIVE AC* is:

```
latest verdict per ac == "inconclusive"  AND  its requirement is not "dropped"
```

Corroborating (never a substitute): the gate the AC is bound to stays `false` while it is unresolved — `gates.self_verify.passed` cannot be `true` with a non-`pass` self-verify AC, and `gates.gate_a.passed` stays `false` until the floor resolves it (`phase-3-gates.md:52,76`). There is no "deferred-but-passing" state.

**This entry exists because getting it wrong is silent.** The first implementation of the classifier (then at `lib/classify.jq`; now per-adapter at `lib/classify.jq`) read `checks[].result == "inconclusive"` — a value the plugin never writes there — so the hard stop had no working detector. It failed *closed*, escalating as `unclassified`, so no invariant broke; but the class never reached the log, which puts a hole in the very per-class agreement rate that gates promotion. `bin/priest-contract-drift` now pins the real mechanism.

### `requirements[]` — the requirement ledger

Entry shape: `{ id, text, covered_by_acs: [<int>], status }`. Mirrored from PLAN.md's `## Requirements` (SKILL.md:414).

`status` is **declared** as `pending` \| `done` \| `dropped` (SKILL.md:179 and :398 declare it; `hooks/requirements-coverage.sh:14` documents the same shape) — **declared, not closed**: `requirements[]` has no entry in `lib/schema/run-state.schema.json`, and `requirements-coverage.sh` *selects* on the value rather than refusing an unknown one. Contrast the AC verdict above, which `bin/priest-run-state` really does refuse outside its set. `status: "dropped"` is the INCONCLUSIVE-floor descope target. **`done` is the only value that counts as complete** — `requirements-coverage.sh:16` defines completion as `status == "done"` exactly, so a synonym is counted incomplete rather than rejected, and the run reads as unfinished for a vocabulary reason. `hooks/requirements-coverage.sh <STATE.json>` reports `all_covered` (Phase 1) and `all_complete` (Phase 5) over it — shell out rather than re-deriving coverage.

Non-empty `requirements[]` is also a **plan-assembly marker** — see §3.1.

### `history[]` — the phase-transition log

Append-only. Every entry has `phase` and `at`; the rest varies by entry kind. Two uses:

1. **The crash test.** DESIGN §3's first router row needs "ended at `auto-continue` with no `phase` delta." `history[]` is where that delta is observable across invocations.
2. **Phase-1 sub-step position** — the basis of the §3.1 detection rule. The `define-*` ladder, in write order:

```
define-setup · define-telemetry-consent · define-visual-assets-consent
define-recon · define-clarify · define-clarify-forwarded · define-approach
define-requirements · define-preflight · define-critique · define-estimate
define-disclaimer  →  plan-approval gate
```

### `followups[]`

Entry shape: `{ source, note, at }`, `source ∈ code-review | gate-b | …`. Non-blocking observations a gate declined to act on. Payload material for an escalation; never a routing input.

`priest` **runs against `supervised`.** See DESIGN §2 for why — briefly, `autonomous` makes the plugin approve its own plan inside its own context, which is a self-signature, not a gate. A dispatcher answering a `supervised` gate from a separate process is a real second opinion.

### Gates

| Field | Notes |
|---|---|
| `gates.self_verify.passed` | Phase 3. Blocked by any `inconclusive` AC. |
| `gates.gate_a.passed` | Completeness verifier. |
| `gates.code_review.passed` | Phase 4. |
| `gates.code_review.tool` | Must be `"skill:priest-crusher-code-review"` — `enforce-gates.sh` blocks the Phase-5 commit otherwise. |
| `gates.code_review.reviewed_diff_sha` | Hook-checked staleness boundary. **Any edit `priest` makes outside a run invalidates this.** |
| `gates.code_review.clean_pass_after_last_fix` | Whether a review round has run clean since the most recent fix. |
| `gates.code_review.rounds[]` | Per-round records: `{ n, blockers, required, reopened, deferred, followups, batch, diff_sha, at }`. **This is the Phase-4 loop's clause-5 convergence data** — distinct from `gate_b.passes[]`, which covers the Gate-B loop. A convergence check that reads only `passes[]` is blind to the Phase-4 loop. |
| `gates.code_review.deferred[]` | `{ label, location, note, at }` — findings graded non-reopening and consciously not fixed. Payload material for an escalation. |
| `gates.gate_b.passed` | Adversarial verifier. |
| `gates.gate_b.verified_diff_sha` | Gate B's delta boundary. Same invalidation hazard as `reviewed_diff_sha`. |
| `gates.gate_b.passes[]` | Per-pass records — see below. |
| `gates.gate_b.allowance_acked` | `{ <scope>: <n> }`. **Per scope**, and a re-gate allowance is per site per run and is *not* renewed when a site executes again. |
| `gates.loop_budget.acked_through` | Read by `enforce-gates.sh` (commit block) and `prevent-mid-protocol-stall.sh`. |
| `gates.loop_budget.reason` | Free text recording *why* the budget was granted, including that a human granted it. Read it before parking a run a person already chose to continue. |
| `gates.loop_budget.park_non_blocking` | **The plugin already has a park concept in state.** `priest`'s `park` must interoperate with this flag, not run a parallel notion of parking beside it. |
| `gates.merge.required` / `.acked` | **The land gate.** `enforce-gates.sh` blocks `git push`, direct-to-main `git merge`, and `gh pr merge` while `required && !acked`. Also carries `.acked_at`, `.reason`, `.disclaimer`. |

**`gates.gate_b.passes[]` entries** — `{ n, scope, blockers, required, followups, reopened, self_inflicted, fixed_lines, diff_sha, at }`.

Two fields matter to `priest`:

- **`reopened`** — the convergence test's basis, and the only count compared across passes. `blockers`/`required` are raw label counts the test deliberately does not use.
- **`self_inflicted`** — true when a pass found a defect *inside a previous pass's fix*, attributed mechanically via content-addressed `fixed_lines` hashes (never line numbers). **The second such pass in a run is a stop signal**: the fixes have become the defect source. `priest` parks there rather than granting another round.

`scope` partitions the budgets: `main` for the ordinary Phase-4→Gate-B loop, or `regate:docs` / `regate:merge` / `regate:bot-fix` / `regate:release`. Counting is per scope.

### The decision record

| Field | Notes |
|---|---|
| `assumptions[]` | **Append-only ledger of every consequential call made without a human.** Existing kinds: `thin-cite-decision`, `risk-accepted`, `auto-approved-ambiguity`. Read by *no hook* — it exists purely to be surfaced to a human at the merge gate or in the PR body. This is `priest`'s primary review input, and where it must record its own decisions (kind `dispatcher-*`). |
| `clarify_forward_pending` | `{ pending, kind, questions[], at }` — the run is paused waiting for a task owner to answer forwarded questions. **Not a dispatcher-answerable state.** `kind ∈ clarify \| approach` (`clarify` = the Asked bucket was forwarded; `approach` = an approach-selection fold). `questions[]` is `[{ id, text }]` — exactly the phone-answerable payload DESIGN §4 requires, so forward it verbatim rather than re-deriving the questions from prose. |

### Run metrics (gate nothing — but see the `checks[]` caveat above)

`estimate`, `actuals`, `quality`. Token/time fields are `null` — never `0` — when a measurement could not be taken or was rejected, and **`quality.diff.files` / `.loc_added` / `.loc_removed` are on the same rule**: the plugin's state skeleton seeds all three `null`, so an unmeasured diff cannot be read as a measured empty one.

> ⚠️ **Output tokens are at `actuals.tokens_breakdown.output`, not `actuals.tokens_output`.** The latter is `null` on every real run. Compare output-vs-output against `estimate.tokens_output`; **never** use `actuals.tokens_total`, which is cache_read-dominated (520M of 533M on a sampled run) and has no estimate to divide against (`phase-5-handover.md:131`). `priest` reported a measured 394,286-token run as "not recorded" by reading the wrong one of these, and the drift check passed because the *name* exists — it just isn't at that path. **Treat `null` as "excluded", never as zero.** `actuals.duration_min` comes from the hook-stamped run clock (`.run-clock.json`), and spans that are negative or exceed 12h are rejected to `null`.

`quality` is a signals panel, not a composite score. `quality.satisfaction` / `.correctness` / `.comment` are the only human-sourced fields in it and are `null` on every run with telemetry off.

**`checks[]` is documented separately above and is not in this category.** It gates nothing for the hooks, which is why it is easy to file here — but it is `priest`'s only structured read of an INCONCLUSIVE AC. Filing it as informational is how a dispatcher ends up detecting a hard stop from transcript prose.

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
| Phase-5 docs-update ask — **retired**: asked once at Phase 1 (`run_answers.docs`); only a run with no `run_answers` can still stop here | `docs_update_mode == "ask"` **and** a non-empty staleness report |
| Phase-9 release ask — **retired**: asked once at Phase 1 (`run_answers.release`); only a run with no `run_answers` can still stop here | `release_mode == "ask"` **and** something to release |
| Phase-8 `awaiting-external` / `declared` | external change handed to a human |

And `user-push-prompt`: the single Phase-5 push / PR / hold ask.

### 3.1 Telling a Phase-1 stop apart — the Asked-bucket discriminator

Four different surfaces all present as the **same** state triple:

```
phase: "define"   approved: false   expected_next_action: "user-approval"
```

- the clarify **Asked bucket** router (`phase-1-preamble.md:241`) — **never auto-answerable**
- an **approach-selection fold** — never auto-answerable
- a **consent / first-run prompt** — should not be seen headless (all fail open), but must not be misread
- **plan approval** — the one class DESIGN §3 ever auto-decides

Getting this wrong in one direction violates a non-negotiable; in the other it costs a needless escalation. So the rule is **fail-closed**, and it never reads PLAN.md prose or a transcript.

**The Asked bucket itself is not in `STATE.json`.** It is a Phase-1 in-context bucket. Only its *forwarded* form persists, as `clarify_forward_pending`. There is therefore no field to test for "the Asked bucket is non-empty" — the discriminator has to run the other way, on **plan-assembly markers**: a stop is plan approval only if the plan is provably fully assembled, because every earlier surface stops before those markers exist.

**Markers, all mandatory on both branches, all written before the gate:**

| Marker | Guarantee |
|---|---|
| `requirements[]` non-empty | Requirements decomposition is `NON-NEGOTIABLE` and mirrored to state (SKILL.md:414). |
| `history[]` has `define-requirements` with `all_covered: true` | Required `BEFORE presenting the plan for approval` (SKILL.md:420). |
| `history[]` has `define-disclaimer` | Logged **either way** — a not-warranted disclaimer still writes `{ result: "not-required" }`, explicitly so the call is auditable (`phase-1-preamble.md:485`). This is the last mandatory write before the gate. |

**The rule:**

```
if clarify_forward_pending.pending          → clarify-forwarded   (escalate; kind + questions[])
elif NOT all three markers present          → phase1-preapproval  (escalate — assume Asked bucket)
else                                        → plan-approval       (the judgeable class)
```

`define-estimate` is deliberately **not** a marker: its step is fail-open ("record the estimate as unavailable and proceed", SKILL.md:508), so its absence does not prove the gate was not reached.

Two consequences to hold onto:

1. **`phase1-preapproval` is a real class, not an error class.** It means "a Phase-1 human surface that is not provably plan approval." It escalates. It is never answered, and it is never silently parked — parking it would drop an under-specified task on the floor.
2. **A headless spawn hits this immediately.** Step 4a is the one Phase-1 prompt with *no* headless degrade, unlike the telemetry (`:97`), visual-assets (`:105`), first-run-setup (`:89`), docs (`phase-5-handover.md:52`) and release (`phase-9-release.md:55`) asks, which all fail open explicitly. And because both of its branches are the only writers of `clarify_forward_pending`, a headless run that reaches it produces **neither** the router **nor** the marker. The questions exist only in the model's context and, partially, under PLAN.md's Unknowns. This is a genuine limit on unattended intake, not something to route around — and per Rule 0 it may not be fixed by adding a field to the plugin.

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
2. Appends a TRACE entry `operation: priest-crusher:surfaced`, `outcome: surfaced`, with the clause, the evidence, and links to artifacts.
3. Writes a status containing **why stopped** (clause + evidence) · **current state** (done / pending / failing) · **suggested next move** (one or two concrete options).

`priest` **forwards** this. It does not author it. Its own additions are the recommendation, the reasoning, and the resume command.

### Two hard stops that survive even `autonomous` mode

- a non-empty clarify **Asked bucket**
- an **unresolved INCONCLUSIVE AC**

Neither is ever auto-approved by the plugin. **`priest` never auto-answers either.** They are what makes optional plan-approval defensible in the first place; a dispatcher that answers them has removed the last thing holding the safety argument up.

Their detection is asymmetric, and worth stating plainly because the asymmetry is easy to miss:

| Hard stop | Detection |
|---|---|
| Unresolved INCONCLUSIVE AC | **Structural, but not where you would look.** Latest `history[]` `*-ac` verdict per AC, minus descoped requirements — *not* `checks[]`, which records it as `info`. See §2. |
| Clarify Asked bucket | **Not directly detectable.** Inferred fail-closed from absent plan-assembly markers. See §3.1. |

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
- `validate-pr-diagram.sh` — no unrenderable Mermaid in a PR body. The body is not in the diff, so this is the only pass that reads it.

`priest` must not disable, bypass, or work around any of them. If a hook blocks it, the hook is right.

---

## 6. How `priest` drives this plugin

Five things `priest` needs from a gated workflow. They lived in
`adapters/priest-crusher/ADAPTER.md` until that layer was collapsed into `lib/` — the layer
went, the obligations did not ([`VISION.md`](VISION.md) V3a) — and they are here now
because this is the document that owns the interface.

| # | What `priest` needs | This plugin's answer |
|---|---|---|
| 1 | **Invoke** — how to start the workflow | invoke the `priest-crusher` skill with the task description. **A V3 route changes this row and none of the other four** — it is a named invocation with the tail steps (docs, push, release) toggled, so it touches how the workflow starts and nothing about where its state lives, how a yield is detected, how a stop is classified, or what a gate means. Specified in `PIPELINE.md` → *The route shape*; unbuilt |
| 2 | **Locate state** — where a run's machine-readable state lives | `<worktree>/.priest/priest-crusher/<branch>/STATE.json`; enumerate with priest's own read-only `bin/priest-run-list --json` |
| 3 | **Detect a yield** — how to tell it stopped, and why | `expected_next_action` ∈ `auto-continue` \| `user-approval` \| `user-push-prompt` \| `awaiting-agent` \| `null`. See §1 for what separates `awaiting-agent` from `auto-continue` |
| 4 | **Classify** — map a stop to a surface class and a route | `lib/classify.jq` |
| 5 | **Record** — where a decision made in a human's place is surfaced back | `state.assumptions[]`, kind `dispatcher-*`, written **by the resumed run**, never from outside |

**Rows 1 and 2 are data now, each declared once and read by code** (`docs/VISION.md`
V3a). They were prose here, as they were prose before the adapter layer collapsed —
collapsing neither created that problem nor fixed it.

- **Row 1** is `PRIEST_WORKFLOW` in `lib/priest-paths.sh`. `bin/priest-preflight
  --resolve` prints it as the `workflow=` clause, and `skills/priest/SKILL.md` Phase 1
  invokes the skill that clause names rather than spelling it. The same name is what
  `priest_is_plugin_root` requires of the plugin's own manifest,
  `.claude-plugin/plugin.json` — it used to probe for a hook script priest was in the
  middle of taking over, so the probe was keyed to something on its way out.
  `tests/preflight-resolve.test.sh` holds the clause against the declaration.
- **Row 2** is `PRIEST_RUN_LAYOUTS` in the same file, read through `priest_run_root`,
  `priest_state_path` and `priest_run_find_args`.

Five commands still spell the row-2 path — down from sixteen when `priest_state_path`
arrived, and down again when the telemetry corpus took twenty-one commands with it —
and **all five spell it in comments only**: on a line that runs, `bin/` names no
layout. The **set** is still held by nothing — the ratchet that declared it was
deleted, so it can grow without anyone noticing — but the **figure** is inside
`tests/leak-counts.test.sh`, which re-counts it and fails if this sentence drifts from
what the command returns. It said *five* against a live six until that check existed,
which is the whole argument for the check.

### Coupling in the other direction — how much the plugin reaches into core

The sentence above measures core naming the plugin. The reverse — the plugin calling
core — was published once as a single figure, `69`, and a single figure is the wrong
shape for it: three different things were being added together, and only one of them
is a dependency in any sense that would break if core changed.

Re-count it from the repo root:

```sh
A="($(ls bin|awk '{print length,$0}'|sort -rn|cut -d' ' -f2-|paste -sd'|' -))"; S="(^|[^-A-Za-z0-9])$A([^-A-Za-z0-9]|$)"; H=$(grep -rhoE "$S" plugins/|grep -oE "$A"|sort); T=$(printf %s\\n "$H"|wc -l|tr -d ' '); R=$(find plugins -maxdepth 2 -type f -exec grep -hoE "$S" {} +|wc -l|tr -d ' '); printf 'denominator  %s of %s commands in bin/ are named under plugins/: %s\ntextual      %s mentions — root %s' "$(printf %s\\n "$H"|uniq|wc -l|tr -d ' ')" "$(ls bin|wc -l|tr -d ' ')" "$(printf %s\\n "$H"|uniq|paste -sd' ' -)" "$T" "$R"; s=$R; for d in plugins/priest-crusher/*/; do n=$(grep -rhoE "$S" "$d"|wc -l|tr -d ' '); s=$((s+n)); printf ', %s %s' "$(basename "$d")" "$n"; done; printf ', elsewhere %s\n' "$((T-s))"; printf 'executable   %s on non-comment lines of plugins/**/*.sh\nruntime      %s backticked with an argument under plugins/**/skills/ — prose a model executes\n' "$(find plugins -name '*.sh' -exec grep -hvE '^[[:space:]]*#' {} +|grep -coE "$S")" "$(grep -rhoE "\`$A [^\`]+\`" plugins/priest-crusher/skills|wc -l|tr -d ' ')"
```

**It prints its own denominator**, and that is the load-bearing part rather than a
courtesy. The set of core commands is not a constant to be quoted — it is `ls bin/`,
and it changes. A figure published without the set it was taken over cannot be checked
by anyone who reads it later, which is exactly how `69` survived.

**The `elsewhere` bucket closes the breakdown by subtraction, and it is there because
the first version was wrong.** The total sweeps `plugins/` at every depth; the per-area
loop is a shell glob over `plugins/priest-crusher/*/`, which skips dot-directories, and
`plugins/priest-crusher/.claude-plugin/` is a real tracked one. So a mention added there
was counted in the total and in no area, and the breakdown quietly stopped adding up —
which is the failure a breakdown has, because a reader who notices the columns do not
sum stops trusting all of them. Deriving the last bucket as the remainder means the sum
holds whatever the tree grows, and a non-zero `elsewhere` is a fact worth seeing rather
than an error.

The three populations, and why they are not one number:

| | what it counts | what it would mean if it grew |
|---|---|---|
| **textual** | every word-boundary mention of a core command anywhere under `plugins/`, by area | mostly nothing — docs naming a command a human types are not a call |
| **executable** | mentions on **non-comment** lines of the plugin's shell files | a real dependency: this code would break if the command moved |
| **runtime** | a backticked token starting with a core command and carrying an argument, under `plugins/**/skills/` — prose a model executes | a real dependency, of the kind AP3 governs: the plugin invoking core mid-run |

**129** textual, **14** executable and **2** runtime. Of the 14 executable lines, **2** are code the workflow runs: `hooks/settings.sh`'s `policy` subcommand, which checks that `priest-policy` is on `PATH` and then reads `docs_update` / `release` from it — the one call that makes priest-policy the only store for docs and release (fog g1). It is **fail-open by name**: absent, or dying on a value outside its vocabulary, it prints `skip` and says so on stderr, so `/priest-crusher` with no priest installed behaves as it did. The other **12** are tests — two in `release-step.test.sh`, one in `docs-step.test.sh`, and nine in `settings.test.sh`, which stubs `priest-policy` to hold that fail-open. The **2** runtime calls are both in the workflow's own `SKILL.md`. So the conflated `69` was, almost entirely, prose mentioning a name.

**All three of those numbers are inside `tests/leak-counts.test.sh`'s net**, re-counted by the same expressions the command above uses and compared against this paragraph. That is not belt-and-braces: publishing three new figures beside a command, in the section that exists because an unpinned figure went stale, would have reproduced the defect in the commit that removed it.

**One executable reference and two runtime calls is not the same claim as a clean
boundary**, and this section does not make that claim. `CLAUDE.md` records that the
plugin and priest ship together, which is why calling an installed `priest-*` command
is permitted at all; what stays forbidden is the plugin requiring a *dispatched* run.
The three figures let a reader check that distinction instead of taking it on trust.

### The required export set for `lib/observations.jq`

`priest-analyze` (retired) and `priest-send` each run `jq -L lib/ 'include "observations";'`,
which is a **compile** step — a missing or broken module fails before any state is
read. Both resolve it through `priest_jq_module`, which checks the file and that
the module loads and exports what the caller *references*, then dies naming which.

| export | called by |
|---|---|
| `gb_all`, `gb_readable`, `gb_broken` | `priest-analyze` (retired) — the Gate-B panel and its two `not_checked` lines |
| `gb_si_readable`, `gb_si_unreadable` | `priest-analyze` (retired) — whether the self-inflicted detector could run |
| `cr_all`, `cr_reopened`, `cr_unreadable` | `priest-analyze` (retired) — the Phase-4 round family |
| `observations` | `priest-analyze` (retired) — the rendered findings |
| `flags_raised` | `priest-send` — the envelope's count |
| `observations_evaluable` | not called directly; `flags_raised` resolves its body |

The check **references** these names rather than merely loading the module, and
that is the load-bearing detail: jq resolves a name only at a call site, so
wrapping the list in an uninvoked `def` compiles clean against a module missing
every one of them. Without the reference the guard was inert, and proved it by
passing a module with `flags_raised` deleted.

Each family comes in a readable/unreadable pair on purpose. "Recorded nothing" and
"recorded something this cannot read" are different facts about the plugin, and a
detector that silently skips the second reports a clean bill it never earned
(**R11**). Gate B got its pair after a real run wrote an off-contract shape; the
round family got its own after the convergence clause was found firing on entries
that never recorded a `reopened` at all.

The check is not decoration: with only a directory check, an absent module made
`priest-send` exit 1 printing nothing at all and `priest-analyze` (retired) exit 0 printing
`[]` for a clone holding thirteen real runs — an analysis of nothing, shaped
exactly like an analysis of a clean slate.
