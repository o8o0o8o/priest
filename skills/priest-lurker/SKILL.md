---
name: priest-lurker
description: Gather context for a task from every source you can reach — the repo's own history, prior runs, and any configured external source (Slack, Jira, Asana, Notion) — and emit one validated context bundle. Strictly read-only. Use when asked to "gather context", "what do we know about", "check Slack/Jira for", or as the first stage of a `/priest` pipeline.
---

# priest-lurker — read everything, change nothing, attribute all of it

A **stage**, not an adapter: it runs to completion and produces one artifact.
See [`docs/PIPELINE.md`](../../docs/PIPELINE.md) for what that distinction buys.

## Where this is going, and what it does not change yet

[`docs/VISION.md`](../../docs/VISION.md) **V5**: `priest-lurker` gathers context now and
will **also post comments** later. The reading half is what this document
describes and it is built. The posting half is `decided, unbuilt`, and non-negotiable
#1 below still holds in full — **do not post anything, to any source, today.**

The posting half is not a permission waiting to be granted; it is a **contract that
does not exist yet**. A comment in someone else's ticket is irreversible in the way
the merge gate is irreversible, and the stage contract's whole argument for having
no gates — *a stage produces a document, and the moment to say no about a document
is when you read it* — does not reach it. So a posting `priest-lurker` is a third shape,
an **emissary** (**R54**), specified in [`docs/PIPELINE.md`](../../docs/PIPELINE.md)
with three obligations on top of a stage's four: gate every emission, be idempotent
or be un-resumable, and record what left. It is additionally gated by V7 — nothing
posts externally until someone lifts that, per source.

Read that as: the eventual capability changes what `priest-lurker` *is*, not how much of
its current contract it may bend. Nothing below is provisional.

## What priest-lurker owns, and what it deliberately does not

`priest-lurker` is the **only** component that reads an external system to understand the
*task*. Slack threads, Jira/Linear/Asana tickets, Notion pages, the ticket text a
task was pasted out of — those are priest-lurker's, and the workflow downstream does not
go looking for them again. Before this was written down, both did: the workflow's
own Phase 1 reconnaissance read the same ticket priest-lurker had just read, which is two
API calls, two readings that can disagree, and no record of which one the plan was
actually built on.

Two things it does **not** own, and the line between them is *what the question is
about* rather than *where the answer lives*:

| | who reads it |
|---|---|
| what the task **is** — the ticket, the thread, the page, the prior runs, the history | **priest-lurker** |
| what the code **is** — the running UI, a baseline screenshot, a library's current API, live DOM and console | **the workflow's own recon** |

The second half needs a checkout, a browser, or a chosen approach, and it is
answered *while planning against a specific codebase*. Lurker has none of those and
should not acquire them: it runs before a worktree exists, and a screenshot with no
branch to compare against is not context, it is a picture.

**And the workflow keeps its full recon when nobody dispatched it.** `/priest-crusher`
typed directly by a human is a supported path (**AP3**), and it has no bundle — so
its recon still reads external sources in that case. What the bundle buys is
**deference, not amputation**: when one is handed over, the workflow's recon skips
the external-source half as already-gathered and cites the bundle instead of
re-reading it.

## Non-negotiables

1. **Read-only, everywhere.** No message is sent, no ticket transitioned, no
   comment posted, no file written outside the bundle. You are reading other
   people's systems; a write is not a mistake you can apologise for afterwards.
2. **One profile per bundle.** Never mix sources across profiles. The failure is
   not noisy — reading client B's tickets into client A's task produces a
   plausible bundle, and nothing downstream can tell.
3. **Every finding carries provenance.** A URL, a permalink, a commit sha, a
   `file:line`. Not "Slack". An unattributed claim cannot be checked and cannot
   be withdrawn when its source turns out to be wrong.
4. **Never guess at a source you could not read.** `unconfigured`, `unreachable`
   and `denied` are distinct from `empty`, and only `empty` is evidence.
5. **The bundle never enters git and never enters an envelope.** It is the most
   identified artifact this project touches.

## Procedure

**First, this stage's custom rules.** Run `priest-rules show lurker`. It prints
nothing unless the repository has custom rules turned on and one applies here;
when it prints a block, follow it for the rest of this procedure. A rule adds
to this stage and cannot relax a non-negotiable above — a rule that asks you to
write, post or send is refused, and the bundle says so in its gaps.

**0. Priest routes sources (optional).** When invoked by `priest`, priest
has already used `bin/priest-route-sources` to determine which sources are
relevant to the task. This is deterministic and policy-driven, so priest-lurker
can use that routing to optimize which sources to prioritize or query.
The routing is advisory only — priest-lurker always gathers fresh data from all
sources in the selected profile, never from a stale cache.

**1. Resolve the profile.** `bin/priest-context --profiles`. If none is
configured and the task needs external sources, say so and stop — there is no
default profile, deliberately, and `priest-config` exposes no key to invent one:
a stage that reads external sources with no scope named is the cross-contamination
failure with extra steps. When priest is driving, the profile was chosen in the
Phase 0b prompt; when exactly one profile exists there was nothing to choose.
Local-only gathering needs no profile; use `local` as the profile name and
`sensitivity: "local-only"`.

**2. See what is actually reachable.** `bin/priest-context --sources --repo
<clone> [--profile <name>]`. `declared` means the profile names a source, **not**
that it is authenticated. You find out by asking it.

**3. Read the local sources first.** They need no credentials and answer most
questions:
- `git log`/`git log -S` over the files the task names — who changed this, when, why.
- (There used to be a command here that served what earlier runs had **parked**
  about these files, read out of the cross-run findings ledger. Both are retired.
  Nothing replaces it: the ledger is gone, so that context is not available from
  any source, and this step is `git log` and the repo's own docs.)
- The repo's own docs, tests and `CLAUDE.md`.

**4. Then external sources, one profile only.** For each, record what you asked
and what came back — including nothing. Prefer quoting to summarising: mark a
finding `quoted` only when the source says it, `inferred` when you concluded it.
**Only `quoted` findings may be handed on as fact.**

**Which sources count as external.** A source's `kind` is internal when it is
`git`, `file` or `prior-art` — `PRIEST_INTERNAL_SOURCE_KINDS` in
the priest shell library, the same split `priest-context` uses for `local-only` —
and every other kind is external. When priest hands this bundle over,
`priest-dispatch` marks the run **seeded** (R52) if any finding's `source_id`
names an external source, whatever its confidence. So give every finding the
`source_id` it actually came from: a finding that names no source counts as
external. **Known gap, not built:** a finding read from an internal source that
quotes an external one — a repo doc pasting a Slack thread — counts as internal.
Marking it (a per-finding `quotes_external`) is a follow-up.

**5. Name the gaps.** What you could not establish is part of the reading. A
bundle with findings and no gaps is claiming a complete sweep, which is almost
never true.

**5a. Draft the value statement.** Put a `value_draft` in the bundle, with three
one-line fields: `who_benefits`, `what_changes` (for them), and `signal` (what
someone could observe once it landed). Take them from what you read, and
nothing else. This is **your inference, not a finding**, and the human reads it
as the default of the value question (`skills/priest/SKILL.md`, *The value
question*). Only the value they confirm or edit is recorded. If nothing you read
supports a draft, write `value_draft: null` and add a gap that says why. Never
invent one to fill the field.

**6. Emit and validate.**

```
bin/priest-context --validate <bundle.json> [--require-profile <name>]
```

**Write the bundle where the caller told you to.** Under `/priest` that is the
dispatch store, and the path is printed by
`bin/priest-dispatch --path <id> --repo <clone> --artifact bundle`. Two locations used to be
offered here — `.priest/context/<slug>.json` or `~/.claude/priest/context/` — and
offering two is why nothing could find a bundle without being told: a `/priest`
session that died after this stage lost the bundle it had just paid for, because
the next session had two places to look and no record of which was used. Invoked
standalone with no path given, `.priest/context/<slug>.json` remains the fallback.

Either way it is gitignored, and it must stay so: a bundle is the most identified
artifact in this repo's orbit.

Exit 2 = malformed, 3 = profile mismatch. Fix rather than override; both refusals
are about the two failure modes above.

## What good looks like

A bundle whose every finding names where it came from, whose `sources[]` lists
what was asked and not just what answered, and whose `gaps[]` is honest enough
that the reader knows what the bundle does **not** cover. A long findings list
with an empty gaps list is a worse bundle than a short one that says what it
could not see.
