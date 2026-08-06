# Adapter — `auto-task`

The first adapter, and currently the only one. It teaches `priest` how to drive
[`auto-task-plugin`](../../../auto-task-plugin).

`priest` itself knows nothing about `auto-task`. Everything plugin-specific lives
here, so a second adapter is a new directory rather than a rewrite.

---

## What an adapter owes `priest`

Five things. Nothing more — if `priest` needs a sixth, that is a change to the
adapter interface, not a special case for one plugin.

| # | Obligation | This adapter's answer |
|---|---|---|
| 1 | **Invoke** — how to start the workflow | Invoke the `auto-task` skill with the task description |
| 2 | **Locate state** — where a run's machine-readable state lives | `<worktree>/.auto-task/<branch>/STATE.json`; enumerate with the plugin's own read-only `hooks/auto-task-resume-list.sh --json` |
| 3 | **Detect a yield** — how to tell the workflow stopped and why | `expected_next_action` ∈ `auto-continue` \| `user-approval` \| `user-push-prompt` \| `null` |
| 4 | **Classify** — map a stop to a surface class and a route | [`classify.jq`](classify.jq) |
| 5 | **Record** — where a decision made in a human's place is surfaced back to them | `state.assumptions[]`, kind `dispatcher-*`, written **by the resumed run**, never from outside |

## Interface, as data

```
adapter          auto-task
plugin_repo      ../auto-task-plugin        (or $PRIEST_PLUGIN_ROOT)
invoke           skill:auto-task
state_glob       .auto-task/*/STATE.json
enumerator       hooks/auto-task-resume-list.sh --json   (read-only, exit 0 always)
yield_field      expected_next_action
classifier       adapters/auto-task/classify.jq
decision_ledger  state.assumptions[]
contract         docs/CONTRACT.md
health           bin/priest-contract-drift
```

## Contract

The field-level interface is [`docs/CONTRACT.md`](../../docs/CONTRACT.md). It is
**adapter-scoped** — every field in it is an `auto-task` field, and none of it is
`priest` core. It stays under `docs/` because it is long and heavily
cross-referenced, not because it is plugin-neutral.

`bin/priest-contract-drift` checks it against the installed plugin. Run it before
trusting a classification; a drifted contract means the classifier may be reading a
field that moved.

## Guardrails this adapter relies on

These are hooks **in the plugin**, and a hook returning `deny` blocks the tool even
under `bypassPermissions`. They are why it is safe for `priest` to drive a run at
all — the limits are mechanical, not conversational, so removing a human from the
conversation does not remove them.

- `enforce-gates.sh` — blocks the Phase-5 commit unless the gates genuinely passed;
  blocks a land while the merge gate is unacked; enforces the loop budget
- `guard-dangerous-ops.sh` — destructive-op interrupt
- `prevent-mid-protocol-stall.sh` — Stop hook; blocks turn-end on `auto-continue`
- `block-ai-attribution.sh` — no AI-attribution trailers

**`priest` must not disable, bypass, or route around any of them. If a hook blocks
`priest`, the hook is right.**

## Two stops this adapter never answers

- a non-empty clarify **Asked bucket**
- an **unresolved INCONCLUSIVE AC**

Neither is auto-approved by the plugin even in its own `autonomous` mode. They are
what makes optional plan-approval defensible, so `priest` forwards both to a human
without exception. See CONTRACT §3 and §3.1 — the second is detected structurally,
the first only by fail-closed inference.

## Writing a second adapter

Answer the five obligations in a new `adapters/<name>/` directory. If the plugin
publishes no machine-readable state, stop: `priest` routes on structured state and
never on transcript prose, so a workflow that only narrates its stops cannot be
driven safely, and inferring stops from prose is not a shortcut worth taking.
