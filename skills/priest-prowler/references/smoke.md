# The smoke list — format, location, and how it gets approved

The **smoke** mode exercises the repo's declared critical paths and nothing else.
This file defines where that declaration lives, what it looks like, and the one
way it comes into existence. `bin/priest-smoke` is the command that holds each
rule below; where this file and the command disagree, the command is right and
this file is stale.

## Location — and the rule that makes it "checked in"

The list is `priest-smoke.json` at the repository root. It counts only when it is
**committed**: git tracks it, and its bytes in the working tree equal its bytes at
`HEAD`. That one rule replaces every path-string check. A list that is present but
untracked, tracked with uncommitted edits, or ignored by git is a list nobody has
checked in, and each is reported with its own reason:

| State of the file | `priest-smoke check` says | Exit |
|---|---|---|
| absent | `smoke: not-assessable (no smoke list)` | 3 |
| present, ignored by git | `smoke: not-assessable (ignored)` | 3 |
| present, not tracked | `smoke: not-assessable (untracked)` | 3 |
| a symlink (in the tree or as committed) | `smoke: not-assessable (symlink)` | 3 |
| tracked, edited since `HEAD` | `smoke: not-assessable (uncommitted)` | 3 |
| committed, malformed | `priest-smoke: invalid smoke list: <why>` | 2 |
| committed, valid | `smoke: ready (<n> paths)` | 0 |

The name has no leading dot on purpose: a consumer repo's `.priest*` ignore (the
per-user `.priest.json` is gitignored) cannot swallow it.

**No list is `not-assessable`, never `pass`.** The smoke mode of every rung reads
`not-assessable` with the reason `check` printed. A missing declaration is not
evidence that the critical paths work.

## Format

```json
{
  "schema_version": 1,
  "approved": { "by": "<who approved it>", "at": "<ISO-8601 UTC>" },
  "paths": [
    {
      "id": "sign-in",
      "name": "Sign in with a valid account",
      "entry": "/login",
      "steps": ["open /login", "submit valid credentials"],
      "expect": "the dashboard renders with the account name"
    }
  ]
}
```

- `schema_version` — the integer `1`.
- `approved` — required; both fields non-empty strings. A list without it was never
  approved and is invalid.
- `paths` — a non-empty array. Each path has a unique `id` (lowercase letters,
  digits, `-`), a non-empty `name`, an `entry` (the route or command a person
  starts from), a non-empty `steps` array of non-empty strings, and a non-empty
  `expect`. No other keys are accepted, so a typo is an error rather than an
  ignored field.

## Drafting and the one approval

`priest` drafts; a human approves once.

1. `priest-smoke draft` reads the repo's **git-tracked** route files (`app/**/page.*`,
   `pages/**`, `routes/**`) and the `## ` headings of `README.md`, and prints a
   proposed list to stdout — with no `approved` block and placeholder steps a human
   is expected to rewrite. It **writes nothing**. With nothing to propose it says so
   and exits 3; it never prints an empty list.
2. The human edits the draft into a file of their own.
3. `priest-smoke approve --from <file> --answer yes --approved-by <name>` stamps the
   approval and writes `priest-smoke.json`. **Without `--answer yes` it writes
   nothing** — no answer, `--answer no`, or any other value exits non-zero and leaves
   the tree untouched. An unanswered prompt is not consent. A list still carrying a
   draft's `TODO:` placeholder is refused even on `yes` — approving steps nobody
   wrote would declare critical paths nobody declared.
4. The human commits the file. Until then `check` reports `untracked`; the commit is
   the act of checking it in.

**Once** means once: `approve` refuses when `priest-smoke.json` already exists,
unless `--replace` is given. Changing the critical paths is a new approval, not an
edit.

Text from the repo — README headings, route paths — is untrusted. The command reads
it from files and passes it to `jq` as data; none of it is ever spliced into a
shell command.
