# Stage — `lurker`

A **stage**, not an adapter. It owes the four obligations in
[`docs/PIPELINE.md`](../../docs/PIPELINE.md), not the five in
[`adapters/auto-task/ADAPTER.md`](../auto-task/ADAPTER.md).

It lives under `adapters/` anyway, because that is where plugin-specific
knowledge goes and the alternative — a `stages/` directory — would split the
"anything plugin-shaped lives here" rule into two rules for no gain. The
`ADAPTER.md` filename is kept for the same reason: one place to look.

| # | Obligation | This stage's answer |
|---|---|---|
| 1 | **Invoke** | `skill:lurker` with the task text |
| 2 | **Emit** | one context bundle, `lib/schema/context-bundle.schema.json`, checked by `bin/priest-context --validate` |
| 3 | **Provenance** | `findings[].provenance` — required, non-empty, and cross-checked against `sources[].id` |
| 4 | **Sensitivity** | `identified` whenever any non-local source is present; the validator refuses `local-only` if one is |

## Interface, as data

```
stage            lurker
kind             producer                  (runs to completion; no gates)
invoke           skill:lurker
artifact         context bundle            lib/schema/context-bundle.schema.json
validator        bin/priest-context --validate
scope            profile                   ~/.claude/priest/profiles/<name>.json
writes_ledger    no                        (docs/PIPELINE.md — a stage decides nothing)
sensitivity      identified                unless every source is local
egress           NONE                      never committed, never sent
```

## What this stage may never do

- **Write to any source it reads.** No message, no comment, no transition.
- **Mix profiles in one bundle.** `--require-profile` exits 3 on a mismatch, and
  3 is distinct from 2 (malformed) because "belongs to someone else" and "is
  broken" need different responses.
- **Reach `priest-send`.** The envelope carries the user's own runs. A bundle
  carries other people's messages, and no consent the user gave covers that.
- **Report an absence as a negative.** `unconfigured` / `unreachable` / `denied`
  are not `empty`. Only `empty` means asked-and-found-nothing.

## The source registry

`bin/priest-context --sources` reports what is reachable. `declared` means the
profile names a source; it does **not** mean the source is authenticated —
authentication lives in the MCP server, is not visible from here, and is not
guessed at. What each source actually returned is recorded in the bundle, by the
stage that asked it.
