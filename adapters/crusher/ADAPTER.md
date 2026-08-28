# Adapter — `crusher`

The first adapter, and currently the only one. It teaches `priest` how to drive
[`crusher-plugin`](../../../crusher-plugin).

`priest` itself knows nothing about `crusher`. Everything plugin-specific lives
here, so a second adapter is a new directory rather than a rewrite.

---

## What an adapter owes `priest`

Five things. Nothing more — if `priest` needs a sixth, that is a change to the
adapter interface, not a special case for one plugin.

| # | Obligation | This adapter's answer |
|---|---|---|
| 1 | **Invoke** — how to start the workflow | Invoke the `crusher` skill with the task description |
| 2 | **Locate state** — where a run's machine-readable state lives | `<worktree>/.crusher/<branch>/STATE.json`; enumerate with the plugin's own read-only `hooks/crusher-resume-list.sh --json` |
| 3 | **Detect a yield** — how to tell the workflow stopped and why | `expected_next_action` ∈ `auto-continue` \| `user-approval` \| `user-push-prompt` \| `awaiting-agent` \| `null`. `awaiting-agent` was missing from this list until `progress.jq` came to depend on it; see `docs/CONTRACT.md` for what separates it from `auto-continue`. |
| 4 | **Classify** — map a stop to a surface class and a route | [`classify.jq`](classify.jq) |
| 5 | **Record** — where a decision made in a human's place is surfaced back to them | `state.assumptions[]`, kind `dispatcher-*`, written **by the resumed run**, never from outside |

`observations.jq` is listed in the interface block below but is **not a sixth
obligation** — it is a detail of how obligation 4's adapter answers a reporting
question. It holds this adapter's abnormality clauses, which read plugin-shaped
state and are therefore not allowed to live in `bin/` or `lib/`.

**Today both readers require the file, and each checks before it needs it.**
`priest-analyze` and `priest-send` each run `jq -L <adapter-dir> 'include
"observations";'`, which is a *compile* step — a missing or broken module fails
before any state is read. Both resolve it through `priest_adapter_module`, which
checks the directory, the file, and that the module loads and exports what the
caller references, then dies naming which of the three failed.

**Where** each checks differs, and deliberately. `priest-analyze` needs the module
for every invocation, so it checks at startup. `priest-send` needs it only to
build a run envelope, so it checks on that path alone — `priest-send
--decisions-only`, and a send with no `--repo`, ship the decision log without an
adapter at all. That is the flag a person reaches for *when* envelope building is
broken, and an earlier startup check made it die on the one job it could still do.

The check is not decoration: with only a directory check, an absent module made
`priest-send` exit 1 printing nothing at all and `priest-analyze` exit 0 printing
`[]` for a clone holding thirteen real runs — an analysis of nothing, shaped
exactly like an analysis of a clean slate.

**A second adapter must therefore ship an `observations.jq` that exports all eleven
definitions**, not just the one the count needs. The readers call them directly:

| export | called by |
|---|---|
| `gb_all`, `gb_readable`, `gb_broken` | `priest-analyze` — the Gate-B panel and its two `not_checked` lines |
| `gb_si_readable`, `gb_si_unreadable` | `priest-analyze` — whether the self-inflicted detector could run, and its own `not_checked` line |
| `cr_all`, `cr_reopened`, `cr_unreadable` | `priest-analyze` — the Phase-4 round family and its two `not_checked` lines |
| `observations` | `priest-analyze` — the rendered findings |
| `flags_raised` | `priest-send` — the envelope's count |
| `observations_evaluable` | not called directly; `flags_raised` uses it to decide null-versus-count |

Each family comes in a readable/unreadable pair on purpose. "Recorded nothing"
and "recorded something this cannot read" are different facts about the plugin,
and a detector that silently skips the second reports a clean bill it never
earned (R11). Gate B got its pair after a real run wrote an off-contract shape;
the round family got its own after the convergence clause was found firing on
entries that never recorded a `reopened` at all.

That check **references** these names — it does not merely load the module — so
the required set is a checked contract rather than a promise in this paragraph:
a module that loads but is missing one of them fails at the check instead of
dropping a single envelope out of the payload with nothing said. Each command
names the ones it calls (nine for `priest-analyze`, one for `priest-send`);
`observations_evaluable` is named by neither and does not need to be, because
resolving `flags_raised` resolves its body too, which is where the eleventh is
caught. Referencing rather than defining is the load-bearing detail — jq
resolves a name only at a call site, so wrapping the list in an uninvoked `def`
compiles clean against a module missing every one of them.

An adapter with no abnormalities named yet still ships all eleven: `observations`
returning `[]` and `observations_evaluable` returning `false` gives
`flags_raised: null`, which is the honest reading for a plugin whose failure
modes nobody has characterised — as opposed to `0`, which would claim someone
looked. Making an absent module degrade to that instead of failing is a plausible
future change, but it is not what happens today, and this paragraph describes
today.

## Interface, as data

```
adapter          crusher
plugin_repo      ../crusher-plugin        (or $PRIEST_PLUGIN_ROOT)
invoke           skill:crusher
state_glob       .crusher/*/STATE.json
enumerator       hooks/crusher-resume-list.sh --json   (read-only, exit 0 always)
yield_field      expected_next_action
classifier       adapters/crusher/classify.jq
detectors        adapters/crusher/observations.jq
decision_ledger  state.assumptions[]
contract         docs/CONTRACT.md
health           bin/priest-contract-drift
```

## Contract

The field-level interface is [`docs/CONTRACT.md`](../../docs/CONTRACT.md). It is
**adapter-scoped** — every field in it is an `crusher` field, and none of it is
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
