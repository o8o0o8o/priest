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

1. **Standard-size children.** `heavy` is a split failure, not a size. If a piece
   genuinely cannot be split, it goes in `rejected[]` with the reason — it does
   not get promoted to a heavy child.
2. **Every task independently verifiable.** Acceptance criteria are objective: a
   passing test, a type check, an observable behaviour. "Works correctly" is not
   a criterion; `priest-decompose` refuses a list of them.
3. **Dependencies are real, and acyclic.** An edge means *cannot start until*.
   Inventing edges serialises work that could run in parallel; missing one lets a
   child start against a contract that does not exist yet.
4. **Show your rejected splits.** A decomposition that presents only its answer
   cannot be argued with at the gate, and the gate is the whole point.
5. **Coverage is declared, not implied.** If the split does not cover the whole
   ask, `claim: "partial"` and name what is left. A `complete` claim with a
   non-empty `unaddressed[]` is refused — those cannot both be true, and
   downstream believes the claim.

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
