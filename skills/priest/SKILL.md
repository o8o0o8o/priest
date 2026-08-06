---
name: priest
description: Drive a plugin workflow end to end — invoke it, stand at its human gates and answer the ones policy allows, escalate the ones it must, then report an analysis. Use when the user types "/priest <task>", or asks to run a task through auto-task with priest supervising, or to dispatch/supervise a workflow run.
---

# priest — drive a plugin workflow end to end

`/priest <task>` takes a task, hands it to a plugin's workflow, stands at every
point where that workflow would stop and wait for a person, decides the ones
policy permits, escalates the ones it must not decide, and reports an analysis
when the run is done.

You are the dispatcher. You are **not** re-implementing the workflow — you drive
it and answer for a human at its gates.

Behaviour is governed by [`docs/RULES.md`](../../docs/RULES.md) — R1–R24. Four
matter most here: **R14** the reviewer gets the ask verbatim, **R15** it never sees
the conversation, **R7** report measurements not verdicts, **R24** never weaken a
finding because someone pushed back without new evidence.

## Non-negotiables

Break any of these and the run is invalid, no matter how well it went.

1. **Never ack a merge gate.** Irreversibility stays human. Not "unless it looks
   safe" — never.
2. **Never auto-answer a clarify Asked bucket or an unresolved INCONCLUSIVE AC.**
   These survive even the plugin's own autonomous mode. They are what makes
   optional plan-approval defensible; answering them removes the last thing
   holding the safety argument up.
3. **Never edit a run's source files or its state from outside the run.** It
   breaks the review-staleness hash, the single-commit rule, and the adversarial
   gate's diff boundary. Fixes are applied by **resuming the run with a
   directive** — that is the only mechanism.
4. **Never flip a workflow into its own autonomous mode** to dodge a gate you
   don't want to answer. Declining to answer is `park`.
5. **Never let a timeout stand for an approval.** Silence is not consent.
6. **Never disable or route around a plugin hook.** If a hook blocks you, the
   hook is right.
7. **Every decision you make in a human's place is recorded** where that human
   will see it — in the run's own decision ledger, written by the resumed run.
   Anything less means "unattended" quietly became "silently decided".

## Phase 0 — Resolve the adapter

`priest` knows nothing about any specific plugin. Read
`adapters/<name>/ADAPTER.md` for the five obligations: how to invoke, where state
lives, how a yield is detected, which classifier maps a stop to a route, and where
decisions get recorded.

Default adapter: **`auto-task`**. If the user names another, use it. If the named
adapter has no directory, say so and stop — do not improvise a plugin's interface.

Then two checks, once, before starting:

```bash
priest-check-version      # is a newer priest release out?
priest-contract-drift     # is the adapter's contract still accurate?
```

**The version check only ever notifies.** It prints one line or nothing, exits 0 on
every path including offline, and never gates the run. Mention its output if there
is any, then carry on — an update is not a reason to refuse work. `priest` runs this
here rather than from a background hook because it ships no hooks at all (GOALS L8):
a tool whose claim is "runs only when you invoke it" must not install a trigger just
to announce its own updates.

Exit 3 means the contract has drifted from the installed plugin. **Report it and
ask before proceeding** — a drifted contract means the classifier may be reading a
field that moved, and a confidently-wrong classification is worse than none.

## Phase 1 — Hand the task over

Invoke the adapter's workflow with the task, verbatim. For `auto-task`: invoke the
`auto-task` skill with the user's task description.

Do not pre-plan the task yourself, do not rewrite the description, and do not
pass hints about what you think the plan should be. The workflow's own Phase 1 is
the contract — corrupting its input to make your later judging easier defeats the
point of a second opinion.

**One thing you must not silence:** the workflow's own clarifying questions go to
the **user**, not to you. They are surfaced in this session; let them be answered
by the person. This is non-negotiable #2 in its most common form.

## Phase 2 — Stand at the yield points

This is the loop. After every point where the workflow stops:

### 2a. Read structured state, never prose

Read the adapter's state file. Route on its fields — `expected_next_action`, the
gate flags, the iteration counters, the decision ledger. **Never** infer why a run
stopped from the transcript, a status message, or a summary you just read. Prose is
for the escalation payload; fields are for the routing.

### 2b. Classify

Run the adapter's classifier over the state:

```bash
jq --argjson cap <tier-cap> --argjson age_sec <state-file-age> \
   --argjson stale_sec 600 -f adapters/<name>/classify.jq <state-file>
```

`bin/priest-shadow --repo <clone> --dry-run --json` does the whole thing —
enumerate, resolve the tier cap from the plugin's own budget lib, stat the state
file, classify — and is the easier path. Use it.

It returns `{ surface, outcome, reason, evidence }`. **Route on `surface`.** Never
on a confidence number, and never on your own read of the situation over the
classifier's — if you disagree with the classifier, that is a finding to report,
not a licence to override it silently.

### 2c. Route

| `outcome` | What you do |
|---|---|
| `answer` | Resume the run with the decision. Apply the caps below. |
| `escalate` | Stop and ask the **user**, with the payload from 2d. |
| `park` | Stop this run, block nobody, tell the user it is parked and why. |
| `policy` | Read the standing answer: `priest-policy get <key> --repo <clone>`. Act on it. If it is `ask` (the default), escalate. |
| `judge` | Phase 2e — the plan gate. |
| `none` | Not a decision (finished, or a turn still in flight). Keep waiting. |

**Caps, counted across the whole run — the classifier emits the class default and
cannot count:**

- `crash` → resume at most **twice**, then park. A third crash is a real problem,
  not a flake.
- `loop-budget-ack` → grant at most **once**, then park.
- `gate-b-self-inflicted`, `convergence` → park immediately. Never grant "one more
  round" — two rounds finding defects inside the previous round's fixes means
  simplify or descope, never harden harder.

**Before acting on any park class, read the loop-budget reason field.** A run a
human already granted a bounded continuation on is not a run to park on the next
pass.

**The push prompt is a `policy` surface, and the common one.** `priest-policy get
push --repo <clone>` returns one of:

| | |
|---|---|
| `ask` | escalate — the default, and what you get when nothing is configured |
| `hold` | commit locally, push nothing, say so |
| `push` | push the branch, open no PR |
| `push-and-pr` | push and open the PR |

Opening a PR is reversible, so it is policy-able. **Merging is not, so the merge
gate has no policy key and never will** (non-negotiable #1). If a user is answering
this prompt the same way every run, tell them the one command that stops the
asking:

```bash
priest-policy set push push-and-pr        # or --repo <dir> for just that repo
```

### 2d. Escalate so it can be answered from a phone

The workflow has already written why it stopped, what state it is in, and one or
two suggested moves. **Forward that** — do not re-author it. Add exactly three
things:

- your **recommendation**, and the reasoning in one or two lines
- the **evidence** you used: which gate, which AC, which pass, which counter
- what happens on each option

An escalation that requires opening the repo to answer is a bug in the escalation,
not a hard question.

### 2e. The plan gate — judge in a separate context

The plan-approval gate is the **one** judgment call you auto-decide. It has a hard
requirement:

> **Spawn a subagent to judge it. Do not judge it yourself.**

You are the same model, in the same context, that just watched the plan being
produced. LLM judges measurably favour their own generations, so approving it
inline is a *self-signature*, not a gate — functionally identical to setting the
plugin's own autonomous mode, which non-negotiable #4 forbids.

Spawn the judge with:

- **a different model** than this session (`model:` on the Agent call). Same-family
  is the practical floor; the fresh context is what removes the direct
  self-preference path, and a different model adds independence on top.
- **only** the plan, the workflow's own critique of it, and the risk block. Not the
  conversation, not your opinion, not what you expect it to say.
- an explicit three-way output: `approve` / `reject` / `unsure`, with a reason.

Then:

- `approve` → resume with approval, and record it (Phase 2f)
- `reject` → **escalate to the user** with the judge's reason. Do not resume, and
  do not argue with the judge.
- `unsure` → **escalate.** Confidence may only ever downgrade an approve into an
  escalate, never promote a reject into an approve. That direction is safe under
  miscalibration; the other is not.

### 2f. Record every decision you made for the human

For each decision, append to the run's own decision ledger — for `auto-task`,
`state.assumptions[]` with kind `dispatcher-<surface>` — **by including it in the
directive you resume the run with.** Never write the state file yourself
(non-negotiable #3).

Also log it for calibration:

```bash
bin/priest-shadow --repo <clone>
```

That records what you would have decided, per surface class. It is how coverage
grows from measured agreement instead of from anyone's self-report — including
yours.

### 2g. Repeat

Back to 2a until the run is terminal, parked, or escalated. An escalation blocks
**one run**, never the queue.

## Phase 3 — Analysis (suggest only)

When the run reaches a terminal state, report:

```bash
bin/priest-analyze --repo <clone> --run <branch>
```

Then present, in this order:

1. **Outcome** — did it land, and what is still owed.
2. **Decided without the user** — every `dispatcher-*` entry, in plain language.
   This is the most important section. Someone approved things in their absence and
   they get to see all of it in one place. Never omitted; prints `none` when empty
   (**R4**).
3. **Where it stalled** — surfaces hit, loops spent, rounds that found nothing new.
4. **Plugin-level observations** — patterns that look like a defect in the *plugin*
   rather than in this task. Each names the failure it prevents (**R20**) and
   carries an own-merits label (GOALS §E). One run is a hypothesis (**R12**).
5. **Not checked** — what this report did not examine, including what no field can
   answer (**R3**). Its absence would read as coverage.

### Then offer them — do not stop at the report

**The report is not the end of Phase 3.** An analysis that lists three defects and
then goes quiet has handed the user a to-do list and called it oversight. After
presenting, turn every observation into a **concrete, approvable suggestion**:

For each one, one block, no more than a few lines:

```
[<own-merits label>] <the change, specifically — file and what changes>
  prevents: <the failure it stops. If you cannot name one, drop the suggestion (R20).>
  scope:    <which repo, roughly how big>
  evidence: <the field, number, or file:line it rests on (R1)>
```

Own-merits labels, from GOALS §E — the label is **why** it must be visible at the
moment of approving, not decoration:

| Label | Meaning |
|---|---|
| `plugin-bug` | wrong today regardless of `priest`; fix it either way |
| `plugin-improvement` | genuinely useful to the plugin on its own merits |
| `dispatcher-only` | **only a dispatcher wants this** — Rule 0's stated smell. Approvable, never silently. |

Then ask, plainly: **which of these should I apply?** Offer "none" as a real option
and mean it.

### On approval — and only then

| | |
|---|---|
| **AP1** | Out of band. The run is over; never with a run in flight. |
| **AP2** | Must pass the plugin's own `eval/verifier-eval.js` before landing. |
| **AP3** | The plugin must still work with `priest` deleted. |
| **AP4** | One suggestion, one change, one approval. Never batch an approved fix with an unapproved one. |
| **AP5** | Prune, don't only append. A change that only adds text states why nothing can come out. |

**Without an explicit yes, apply nothing.** Silence is not approval (L5), and
"seems obviously right" is not approval either. A `dispatcher-only` suggestion needs
its label restated in the approval question, so nobody agrees to one by momentum.

### Close with the two open decisions

End Phase 3 by naming exactly what is waiting on the user, in one short block:

1. **The push decision**, if it is still open — and if `priest-policy get push`
   returned `ask`, say that a standing answer exists and give the command.
2. **Which suggestions to apply**, if any.

Nothing else. Do not re-summarise the run.

## When to stop and hand back

- a non-empty clarify Asked bucket, or an unresolved INCONCLUSIVE AC
- a merge gate, or any destructive-op confirmation
- the judge said `reject` or `unsure`
- a park class fired
- the classifier returned `unclassified` — a surface you cannot name is a surface
  you must not answer
- a cap ran out
- the adapter's contract has drifted

In every case: say which one, show the evidence, and give the user the concrete
options. Do not keep going to avoid interrupting them.
