---
name: ripper
description: Break a large task into standard-size, independently verifiable tasks with explicit acceptance criteria and dependencies, then emit a validated decomposition for human approval. Use when asked to "break this down", "split this task", "decompose", or as the second stage of a `/priest` pipeline.
---

# ripper — split the work, then hand the split to a human

A **stage**, not an adapter. See [`docs/PIPELINE.md`](../../docs/PIPELINE.md).

## The one rule that has no exception

**Your output is always a human gate.** Not usually. Not unless it looks
routine. `priest` has an exception rule for plan approval (**R27**) because six
measured runs justified one; ripper has `n=0` and no such rule. There is no
`--approve` flag on `bin/priest-decompose`, on purpose.

The reason is the failure mode. A bad split fails **silently**: each child run
verifies itself against its own acceptance criteria and passes, while the whole
is unfinished — because nothing downstream is still holding the original ask.
Every other error in the pipeline surfaces as a red check. This one surfaces as
a green one.

## Non-negotiables

1. **Standard-size children.** `light` and `standard` are the only sizes. `heavy` is a
   **split failure**, not a size. If a piece genuinely cannot be split smaller,
   it goes in `rejected[]` with the reason — it does not get promoted to a heavy
   child. Never accept a split that leaves any task at `heavy`.
2. **Every task independently verifiable.** Acceptance criteria are objective: a
   passing test, a type check, an observable behaviour in production, a diff that
   can be reviewed. "Works correctly" is not a criterion; `priest-decompose`
   refuses common empty phrasings like that automatically.
3. **Dependencies are real, and acyclic.** An edge means *cannot start until*.
   Inventing edges serialises work that could run in parallel; missing one lets a
   child start against a contract that does not exist yet. A cycle deadlocks the
   pipeline with no run ever eligible.
4. **Show your rejected splits.** A decomposition that presents only its answer
   cannot be argued with at the gate, and the gate is the whole point. If you
   considered a split and chose not to take it, explain why in `rejected[]`.
5. **Coverage is declared, not implied.** If the split does not cover the whole
   ask, `claim: "partial"` and name what is left in `unaddressed[]`. A `complete`
   claim with a non-empty `unaddressed[]` is refused — those cannot both be true,
   and downstream believes the claim.

## Procedure

**1. Read the ask verbatim.** Never your summary of it (**R14**'s reason). If a
context bundle exists, read it too, and cite the findings that justify each task
in `context_refs`.

**2. Split along verification boundaries, not along files.** The question is
"what can be checked on its own", not "what lives together". A task touching
three files with one clear criterion is a better child than three tasks sharing a
criterion between them.

**3. Size each child.** `light` / `standard` — the adapter's own vocabulary, so a
child hands over without translation. If you reach for `heavy`, split again.

**4. Check coverage against the original ask, deliberately.** Walk the ask
clause by clause and find the task that covers each. Anything left over goes in
`unaddressed[]` and the claim becomes `partial`. This is the step that catches
the silent failure, and it is the one easiest to skip because the split already
looks complete.

**5. Validate, then gate.**

```
bin/priest-decompose --check <decomposition.json> [--bundle <bundle.json>]
```

Exit 0 means **well-formed, not approved**. Then present to the human: the task
count, each title with its tier and criteria, the dependency order, what was
rejected and why, and the coverage claim. Ask plainly whether to proceed.

**6. Never start a child run before that answer.** A timeout is not consent
(`CLAUDE.md`), and silence at this gate is the most expensive silence available.

## Implementation

Your output is a JSON file matching `lib/schema/decomposition.schema.json`. Here is
the structure and how to fill each field:

### Schema structure (required fields)

```json
{
  "schema_version": 1,
  "task": "the original ask, verbatim",
  "produced_at": "2026-08-27T12:34:56Z",
  "sensitivity": "identified | local-only",
  "context_bundle": "path/to/bundle.json or null",
  "profile": "profile name or null",
  "tasks": [ /* array of task objects */ ],
  "rejected": [ /* array of split attempts you chose not to take */ ],
  "coverage": {
    "claim": "complete | partial",
    "unaddressed": [ /* list of things the split does not cover */ ]
  }
}
```

### Filling each field

**`schema_version`**: Always `1`.

**`task`**: The user's task verbatim. Do not rewrite, do not summarize. If context
from a bundle is used to justify splitting, cite it in the task or document it in
`context_refs[]` for each task that relies on it.

**`produced_at`**: ISO 8601 timestamp (e.g., `2026-08-27T14:30:00Z`). Use the
current time in UTC.

**`sensitivity`**: Inherited from the context bundle if one exists (`"identified"` or
`"local-only"`). If no bundle, use `"local-only"` because you cannot claim
`"identified"` without external context. **Never recompute this.**

**`context_bundle`**: Path to the bundle if one was provided (relative to where
`priest-decompose --check` is run), or `null`. Only used for validation; does not
travel to the adapter.

**`profile`**: The profile name from the bundle (e.g., `"acme"`, `"client-x"`), or
`null` if no bundle. Matches the bundle's `profile` exactly or validation fails.

**`tasks[]`**: Array of child tasks. Each task object:

```json
{
  "id": "t1",  // id format: t + digits (t1, t2, ..., t99)
  "title": "...",  // one-liner task name
  "tier": "light | standard",  // never heavy
  "acceptance": [ "criterion 1", "criterion 2", ... ],  // at least one, must be objective
  "depends_on": [ "t1", "t3" ],  // ids of tasks this cannot start until
  "context_refs": [ "f1", "f5" ]  // optional: bundle finding ids this task relies on
}
```

**Task ID format**: `t` followed by digits, starting at `t1`. No gaps (use `t1`,
`t2`, `t3`, never `t1`, `t2`, `t4`).

**Task title**: A short summary of what this child delivers. Examples:
- "Add rate limiting middleware"
- "Write token-bucket algorithm unit tests"
- "Document the API changes"

**Tier assignment**:
- `light`: A single, focused change. Examples: add a config option, update docs,
  write a single module's tests, add a small utility function. Usually ≤200 lines
  of code produced.
- `standard`: A typical feature or fix. Examples: add a feature with tests, refactor
  a module, fix a complex bug. Usually 200–2000 lines produced or ≤2 days of work.
- `heavy`: Reject this split. Never use it. If something seems too large for
  `standard`, split it again, or list it in `rejected[]` with the reason.

**Acceptance criteria** (required, at least one per task):
- Objective and verifiable: "integration tests pass" ✓, "linter shows no errors" ✓,
  "user can do X" ✓
- Not vague: "works correctly" ✗, "handles errors well" ✗, "no bugs" ✗,
  "is clean" ✗
- Concrete: Name the test file, the linter rule, the observable behavior
- Examples:
  - "Token bucket stores burst capacity and rate in state"
  - "Middleware returns 429 when limit exceeded, asserted in integration tests"
  - "All middleware tests pass with 100% coverage"
  - "API documentation updated with rate-limit response headers"

**Dependencies**:
- `depends_on` is an array of task IDs
- `"depends_on": ["t1"]` means "cannot start until t1 is done"
- No self-dependencies (`t1` depending on itself is refused)
- No cycles (t1→t2→t3→t1 is refused)
- If there are no dependencies, use an empty array: `"depends_on": []`

**context_refs** (optional):
- Array of bundle finding IDs this task relies on (e.g., `["f1", "f3"]`)
- Only fill if a context bundle was provided
- `priest-decompose` will refuse refs to findings that don't exist in the bundle

**`rejected[]`**: Splits you considered but didn't take. Each object:

```json
{
  "split": "short description of the split you considered",
  "reason": "why you chose not to use it"
}
```

Examples:
```json
{
  "split": "per-route rate limiting config",
  "reason": "duplicates the token bucket logic; centralised config is simpler"
},
{
  "split": "add metrics reporting",
  "reason": "not in the original ask; users didn't ask for observability"
}
```

**`coverage`**: Does the split cover the original ask?

- `"claim": "complete"` + `"unaddressed": []` means the split covers everything
  the user asked for
- `"claim": "partial"` + `"unaddressed": ["item1", "item2"]` means the split
  covers most of it but deliberately leaves some things out. Name each gap.

Walk the original ask step by step and find which task covers each part. If you
find something not covered by any task, list it in `unaddressed[]` and set claim
to `"partial"`.

### Example walkthrough

**Ask**: "Add request rate limiting with configurable burst, using a token bucket
algorithm. Must work with async handlers."

**Analysis**:
- User wants rate limiting → feature, split it
- Token bucket is a specific algorithm → separate from integration
- Async is a constraint, not a separate task
- Config is needed → separate from algorithm

**Proposed split**:

1. **t1**: Token bucket implementation (standard) — depends on nothing
   - AC: "Token bucket stores rate and burst capacity"
   - AC: "Refill occurs at correct rate, asserted in unit tests"
   - AC: "Burst capacity prevents more than N tokens immediately"

2. **t2**: Rate-limit middleware (standard) — depends on t1
   - AC: "Middleware uses the bucket from t1 to gate requests"
   - AC: "Returns 429 when rate limited, observable in integration tests"
   - AC: "Works with async handlers (async/await)"

3. **t3**: Configuration (light) — depends on nothing (could start in parallel)
   - AC: "Rate and burst read from config file"
   - AC: "Invalid config is rejected at startup"

**Rejected splits**:
- "Metrics reporting" → not in ask
- "Per-route configs" → complicates the design; centralised is simpler

**Coverage**: Complete. All three parts (algorithm, integration, config) are covered.

### Validation workflow

After building the decomposition JSON:

```bash
bin/priest-decompose --check decomposition.json [--bundle context.json]
```

- Exit 0 = well-formed (NOT approved)
- Exit 2 = malformed (fix the errors)
- Exit 1 = cannot check (e.g., file not found)

Common refusals:
- "`heavy` is a SPLIT FAILURE" → split that task further
- "`complete` with unaddressed" → change claim to `partial` or cover those items
- "no acceptance criteria" → add at least one objective criterion per task
- "dependency cycle" → reorder or remove edges
- "vague criterion like 'works correctly'" → state what specifically is checkable

### What to do when validation fails

Read the error message from `priest-decompose`. It names exactly what is wrong. Fix
it and re-validate. Do not proceed to the human gate until exit 0.
