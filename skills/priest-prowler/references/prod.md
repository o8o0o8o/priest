# The prod rung — read-only by default, re-entered after merge

The local and preview rungs run while the change is still a branch. The **prod**
rung runs after it has merged and deployed, so it cannot be a step of the same
pass: the stage would have to wait for a deploy, and waiting is polling, which
priest does not do. This file defines how the rung is armed, how it is re-entered,
what it may touch, and the one question it asks. `bin/priest-config`,
`bin/priest-pending` and `tests/prowler-prod.test.sh` hold the parts a command
can hold; where they and this file disagree, the command is right.

## What the rung may touch

**Default: public, logged out, strictly read-only.** No sign-in, no form submit,
no upload, no record created, no setting changed. Only what an anonymous visitor
can see, by reading it.

**A check that needs a login or a write is `not-assessable`, with the reason
`needs test account`.** It is never skipped silently, never passed on a proxy,
and never run with somebody's real credentials. Its mode's `reason` reads
`not-assessable: needs test account`, so a reader can tell a check that was not
possible from one that was not attempted.

**A configured test account unlocks reversible actions only**, and each one under
the full discipline of `SKILL.md` — tag with `prowler-<run-id>`, ledger at the
moment of creation, evidence before teardown, reverse teardown, verified teardown
(a leftover is a finding and the rung cannot pass). An irreversible flow stays
`not-assessable` with an account exactly as without one: a payment, a message that
leaves the system, a deletion nothing restores.

## The test account — asked once per repo

The answer lives in the `prowler_prod_account` setting, **per repo**: written with
`--repo <primary checkout>`, where the primary checkout is the directory holding
the clone's git common dir (`dirname "$(git rev-parse --path-format=absolute
--git-common-dir)"`), so every worktree of one clone shares one answer.

| Value | Meaning | What the rung does |
|---|---|---|
| `ask` (default) | nobody has been asked in this repo | ask once, then record the answer |
| `declined` | asked, and declined | do not ask; run read-only |
| `env:<VAR>` | the credentials are in environment variable `<VAR>` | read `$<VAR>` at run time |
| `keychain:<service>` | the credentials are in the OS keychain under `<service>` | read the keychain entry at run time |

**Ask only while the value is `ask`.** Read it with `priest-config get
prowler_prod_account --repo <primary checkout>`. On `ask`, put one question to the
human: *"Prod checks that need a login are skipped. Is there a test account for
prod? Give an environment-variable name or a keychain service name — never the
password itself."* Record the answer before the rung runs:

- a reference → `priest-config set prowler_prod_account env:<VAR> --repo <primary checkout>` (or `keychain:<service>`);
- a decline, or no answer → `priest-config set prowler_prod_account declined --repo <primary checkout>`.

**A decline is recorded and is not re-asked.** It is asked again only after a
human runs `priest-config set prowler_prod_account ask --repo <primary checkout>`
(or `unset`, which falls back to the `ask` default). No run clears it on its own.
An unanswered question records `declined`, never a guess — silence is not
consent.

**Credentials are stored only as a reference, never as the value.** `priest-config
set` refuses any value that is not `ask`, `declined`, `env:<NAME>` or
`keychain:<NAME>`, so a pasted password cannot be written; `tests/prowler-prod.test.sh`
asserts it. The resolved secret is read at run time, used, and never written to
the report, the evidence, a ledger `id`, a log, or any file. A reference that does
not resolve — the variable is unset, the keychain entry is missing — makes every
login check `not-assessable: needs test account`, with the reference named in the
reason and the value never.

A value read back from a hand-edited `.priest.json` that does not match the four
shapes is treated as no account at all, and the rung says so; it is never used as
a credential.

## Arming the rung, and re-entering it — nothing polls

**Arming.** When a prowl finishes its local/preview rungs for a change that will
land, it writes one record in its own store, in the primary checkout:
`.priest/prowler/<run-id>/prod.json` —

```json
{ "schema_version": 1, "run_id": "<run-id>", "branch": "<branch>",
  "commit": "<40-hex sha of the change>", "prod_url": "<url or null>",
  "status": "pending", "armed_at": "<ISO-8601 UTC>" }
```

That is the stage's own artifact, like the report: gitignored, `identified`, never
sent, and never a write to a run's state.

**Noticing.** `priest-pending` reads these records. A `pending` record whose
`commit` is an ancestor of the local default branch is reported as
`merged, prod not verified` — in its text output, and so in the `SessionStart`
notice (`hooks/priest-notify.sh` runs `priest-pending --quiet`), and as rows of
`priest-pending --prod-json`. "Merged" is read from local git only: no fetch, no
network, no deploy probe. An unmerged record and a `done` record are not
reported. No new trigger exists for this; the notice only speaks, and nothing runs
on a timer.

**Re-entering.** `/priest-resume` lists those rows and, on the human's pick,
invokes `priest-prowler` for the **prod** rung only, with the record's `run_id`,
`commit` and `prod_url` (asked for once when it is `null`). The rung compares
against the regression baseline stored under `.priest/dispatch/<dispatch-id>/`
when one exists.

**Closing.** When the prod rung has run — whatever its verdict — the stage
rewrites its own record with `"status": "done"`, the `report` path and
`"verified_at"`. A `not-assessable` rung is still `done`: the question the notice
asks is whether prod was looked at, and the report says what could not be.
