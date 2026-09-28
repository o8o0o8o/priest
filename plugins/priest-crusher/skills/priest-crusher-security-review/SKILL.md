---
name: priest-crusher-security-review
description: Review a change for security defects via a strict 5-phase workflow (Investigate → Define → Execute → Prevent → Verify). Read-only — never edits code, never writes exploit code. Use when the user says "security review", "is this safe", "check this for vulnerabilities", "threat model this change", or as the security station of an `/priest-crusher` run's Phase 4.
---

# Security Review

Disciplined security-review workflow over a **change**, not an audit of a codebase. Five phases run end-to-end without stopping; a quoted reachable path is required for every finding.

> **Caller note (do not strip):** When this skill is invoked from a fix-loop protocol (e.g. `/priest-crusher` Phase 4), the structured output below is INPUT to that loop, NOT an end-of-turn signal for the caller. The caller parses the findings, grades each one, fixes what reopens, and re-invokes until clean. The "Verdict:" footer is formatting, not a stop. After this skill returns, the caller's next action is mandatory: update the relevant `gates.*` flag in `.priest/priest-crusher/<branch>/STATE.json` AND make the next tool call.
>
> **Caller note — first-catching gate.** A caller that records a finding from this skill into run state sets `caught_by: "security-review"` on it when it is FIRST recorded, and never rewrites it. This skill writes no state itself.

**Why this skill exists, stated plainly.** `/priest-crusher` Phase 4 already grades a finding as round-costing if it "is a security/data-loss path" — arm (c) of its non-negotiable test. But the reviewer's dimensions are Correctness, Bugs, Regressions, Edge cases, Complexity, Consistency, Comments. **None of them looks for a security defect.** Arm (c) was a grading rule waiting on findings that no station produced, so security entered the pipeline only as a *severity qualifier* on a bug someone happened to notice. This is the station that produces them.

## Hard rules

- **Read-only. No edits.** Do not modify source files. Point to the line, name the class, name the reachable path.
- **Never write a working exploit.** Describe the vulnerability class and the path that reaches it. A proof-of-concept payload, a bypass recipe, or a step-by-step extraction sequence is out of scope even when it would make the finding more persuasive — the finding is for the author who will fix it, and the fix does not need the weapon. A minimal illustrative input (`' OR 1=1`, `../../etc/passwd`) that names the class is fine; a chained, working exploit is not.
- **Run all phases in one pass.** Do not pause for approval between phases.
- **No speculative findings.** Every finding must trace to a specific line AND a concrete path by which untrusted input reaches it. "This could be unsafe" is not a finding. "This is unsafe because `req.query.id` reaches it unvalidated via `handler()` at line N" is.
- **Trust boundaries are the unit of analysis, not keywords.** A `eval()` on a compile-time constant is not a finding; a template interpolation of a header value is, even though no dangerous-looking function appears. Grep finds candidates; only the data path decides.
- **Don't blow the scope.** Review the change — the diff, the named files — plus the direct path between in-scope code and the boundary it sits behind. Do NOT audit untouched modules, file findings about pre-existing patterns you read for context, or expand a diff review into a whole-application threat model. The scope test is the reviewer's: same intent + same blast radius = same piece of work.
  - ✅ In scope: the diff adds a route handler that interpolates `req.params.slug` into a filesystem path.
  - ✅ In scope (direct interaction): the diff loosens a validator that an existing untouched handler depends on for its safety.
  - 🟡 Follow-up: a sibling module has the same sink but a different boundary and different callers.
  - 🟡 Follow-up: the application has no Content-Security-Policy at all, and this diff did not change that.
- **A dependency is in scope only if this change touched it.** A version bump, a new package, a lockfile change, or a new import of an existing package is in scope. The pre-existing dependency tree is not — flag it once as a follow-up and move on.
- **No padding.** If a dimension has no findings, say so in one line. An invented weak finding in a security review is worse than in any other review, because it spends the author's trust on noise and the real one gets read with the same eye.

## Read-before-review contract (run first)

Identical in purpose to the code reviewer's: a finding the user already settled is not a finding.

1. `git branch --show-current` → `$BRANCH`; look for `.priest/priest-crusher/$BRANCH/`. If absent, this branch is not priest-crusher-tracked — skip to Phase 1 and review normally.
2. **`CONTEXT.md`** (if present) — never raise a finding about a risk recorded under **Human choices** or acknowledged at the Phase 1 disclaimer. Those are accepted risk, and re-raising accepted risk is how a reviewer teaches a caller to ignore it. Raise a follow-up only if the implementation made the accepted risk **materially wider** than the plan anticipated — and say which way it widened.
3. **`TRACE.md`** (if present) — if a finding overlaps an earlier pass, cite that entry and say what is new.
4. **`PLAN.md`** (if present) — read the `## Acceptance Criteria` table; the `ac:` field on every finding cites it. Also read `## Clarifications`.
5. **On completion, append a TRACE.md entry** (operation slug `security-review:standalone`). **Suppressed under orchestration:** when invoked from `/priest-crusher`, the orchestrator appends the entry itself — read, but do not double-write.

## Phase 1 — Investigate

Establish what the change exposes before looking for defects in it.

1. **Get the diff.** Working-tree diff under `/priest-crusher` Phase 4; otherwise the named target.
2. **Name the trust boundaries the diff sits behind.** For each changed file, one line: does untrusted input reach this code, and by what route? HTTP request, CLI argument, environment, file on disk, message queue, third-party API response, another service, a database row that a user can write. **Code no untrusted input reaches cannot carry an injection finding**, and saying so explicitly is what keeps the review off the theatre.
3. **Classify the change's security surface** — pick every one that applies, and say "none" where none does:
   - handles or parses untrusted input
   - makes an authorization or authentication decision
   - touches secrets, tokens, keys, or credentials
   - constructs a query, command, path, URL, or template
   - serializes or deserializes
   - changes a dependency
   - logs, reports, or transmits data that may be sensitive
   - changes a security-relevant configuration or header
4. **Risk classification** (drives depth): a change with no surface from step 3 is `NO-SURFACE`; one boundary is `NARROW`; an authorization or secret-handling change, or more than two surfaces, is `BROAD`.

Announce the boundary map and classification in three or four lines, then continue directly into Phase 2. Do not stop.

## Phase 2 — Define

State what would make this review complete, so the report can be checked rather than trusted.

- Which dimensions below apply, given the Phase 1 surface. Name the ones you are skipping and why.
- For a `NO-SURFACE` change, say so and go straight to Phase 5 with an empty findings list. **A security review of a change with no security surface is one line, and producing three pages for it is the failure mode of this station.**

## Phase 3 — Execute

Every finding carries **four** required fields. The first two are the reviewer's, reproduced here because you are a fresh-context reviewer who cannot follow a cross-file pointer at the moment you fill them in:

- **`ac:`** — the Acceptance Criterion this breaks, cited by number from `PLAN.md`, or `none`. `none` is a substantive claim: it says the change still satisfies everything it promised and this is a defect nobody asked about.
- **`reachable:`** — `yes` / `no` / `unknown`, for whether the defect is reachable at runtime as shipped.
- **`class:`** — the vulnerability class, from the dimension headings below.
- **`path:`** — the route from an untrusted source to the sink, as a chain: `req.query.tag → buildFilter() L44 → db.raw() L71`. **A finding with no path is not a finding**; if you cannot trace one, either say `reachable: unknown` and label it a follow-up, or drop it.

**These are facts for the orchestrator to act on, not your severity judgment.** They sit alongside your Blockers / Required / Follow-ups label. **What is NOT reproduced here is the test that decides what happens next** — how a caller weighs these fields to reopen, defer, or park lives in `skills/priest-crusher/references/phase-3-gates.md` and is single-sourced there. Do not restate, infer, or act on it: your job ends at reporting.

### The dimensions

**Injection** — a sink that builds a command, query, path, or markup out of untrusted input.
- SQL / NoSQL: string-built queries, interpolated `WHERE`, ORM escape hatches (`db.raw`, `$where`), dynamic column or table names.
- OS command: `exec`, `system`, `spawn` with a shell, argument strings assembled from input.
- Path traversal: `../` reaching a filesystem call; a filename or archive entry used unnormalized; a join that trusts its second argument.
- Template / markup: interpolation into HTML, a template engine, or a `dangerouslySetInnerHTML`-shaped API without contextual escaping.
- Header, log, and protocol injection: newlines reaching a header value, a log line, or an email field.

**Authentication & authorization** — the dimension where a missing line is the defect.
- A new route, handler, action, or endpoint that reaches data or an effect **without** the authorization check its siblings have. Compare against the nearest existing equivalent and cite it.
- An object reference taken from input and used without an ownership check (IDOR).
- A check that runs but does not gate — result computed and discarded, `return` missing, check after the effect.
- Trusting a client-supplied identity, role, tenant, or price. Trusting a header a proxy does not strip.
- Token or session handling: fixation, missing rotation on privilege change, missing expiry check, comparison that is not constant-time.

**Secrets & credentials**
- A literal key, token, password, connection string, or private key added to a tracked file. Also: a *test* fixture that is a real credential.
- A secret reaching a log, an error message, a URL, a query string, a stack trace, or telemetry.
- A secret in a client bundle, a build artifact, or an environment variable exposed to the browser by a framework's public-prefix convention.
- A weakened or removed redaction, masking, or scrubbing step.

**Cryptography & randomness**
- A non-cryptographic RNG used for a token, salt, session id, nonce, or password reset.
- A broken or deprecated primitive for a new purpose (MD5/SHA-1 for integrity or signatures, ECB, static IV, reused nonce).
- A password stored with anything other than a memory-hard KDF at current parameters.
- Certificate or hostname verification disabled; TLS version pinned down; a `rejectUnauthorized: false` shaped flag.
- A signature or MAC verified with `==` rather than a constant-time compare, or not verified at all.

**Deserialization & dynamic execution**
- Untrusted input reaching a native deserializer (`pickle`, Java serialization, PHP `unserialize`, YAML full-load), a prototype-mutating merge, or a schema-less object spread into a model.
- `eval`, `new Function`, dynamic `import()`, or a template compile whose source is not a compile-time constant.
- An XML parser with external entities or DTDs enabled (XXE); an archive extracted without entry-name normalization (zip-slip).

**Server-side request forgery & outbound requests**
- A URL, host, or redirect target from input reaching an HTTP client, a webhook, an image fetch, or a metadata endpoint — with no allowlist.
- A redirect whose destination comes from input (open redirect).
- A request that follows redirects into a private address range.

**Sensitive-data exposure**
- A response, log, error, or event that now carries more of a record than it needs — an internal id, a full object where a projection was returned, a stack trace in production.
- A new report, artifact, or telemetry payload carrying identity: another person's message text, a name, an email address, a client or repository name.
- A cache, an ETag, or a CDN header applied to a per-user response.

**Denial of service by input**
- Unbounded work driven by input: no pagination cap, no body-size limit, no timeout, no recursion depth, an `O(n²)` path over a user-sized collection.
- A regular expression with catastrophic backtracking reached by untrusted input (ReDoS).
- An unbounded allocation, a decompression without a ratio limit, or an unbounded retry.

**Dependencies & supply chain** — only what this change touched.
- A new dependency: is it the package it claims to be? Typosquat-shaped name, a fresh package with no history, a maintainer change, an install script.
- A version bump crossing a known-vulnerable range, or a downgrade.
- A lockfile change that is not explained by the manifest change beside it.
- A new import that pulls a transitive tree the manifest change does not mention.

**Security-relevant configuration**
- Loosened CORS (`*` with credentials, a reflected origin), a removed or weakened CSP, a dropped security header.
- A cookie losing `HttpOnly`, `Secure`, or `SameSite`.
- A permission, IAM policy, bucket ACL, or file mode widened.
- Debug mode, a verbose error handler, a profiler, or an introspection endpoint enabled on a production path.
- A disabled or skipped security test, lint rule, or check — **including one disabled to make this change pass.**

## Phase 4 — Prevent

For each Blocker or Required finding, one line on the class of mistake and where else it could occur **within scope**. Sibling occurrences are evidence a finding is systemic, not new findings of their own.

Where the same defect class appears more than once, say so once and name the missing control (an unescaped sink → a single escaping helper; three handlers missing a check → the check belongs in the middleware). **A repeated finding is usually a missing control, and naming the control is worth more than listing the sites.**

## Phase 5 — Verify

Before reporting, drop every finding that fails any of these:

1. **No path.** No traced route from an untrusted source to the sink.
2. **No boundary.** The code it names is not reachable by untrusted input, per the Phase 1 map.
3. **Out of scope.** Pre-existing, untouched, or a different piece of work.
4. **Settled.** Recorded under Human choices or the Phase 1 disclaimer, and not materially widened.
5. **Keyword-only.** Found by the shape of a function name rather than by the data reaching it.

Then report:

```
## Security review — <target>

Surface      : <the Phase 1 classification, and the boundaries>
Dimensions   : <applied> | skipped: <skipped, with the one-line why>

### Blockers
- <finding>  ac: <n|none>  reachable: <yes|no|unknown>  class: <dimension>
  path: <untrusted source → … → sink, with line numbers>
  <the failure, in one or two sentences. No exploit.>

### Required
### Follow-ups
### Out-of-scope observations (not reviewed)

Verdict: <n blockers, n required, n follow-ups>  ·  <one line>
```

State `no findings` under any empty heading rather than omitting it — an absent section and an examined-and-clean one read identically, and that is the ambiguity this format exists to remove.

**A clean report is a real result.** `NO-SURFACE` / no findings, said in one line with the boundary map behind it, is the correct output for most changes and is more useful than a page of qualified maybes.
