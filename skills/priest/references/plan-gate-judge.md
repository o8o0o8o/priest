# The plan gate — judging a plan that is yours to judge

Phase 2e's judging half. The main protocol, `../SKILL.md` §2e, sends you here **only when the plan is yours to judge** — the surface is `plan-approval` and you did not seed the run (R52). An escalated plan never reaches this file.

#### Then: judge it in a separate context

The plan-approval gate is the **one** judgment call you auto-decide. It has a hard
requirement:

> **Spawn a subagent to judge it. Do not judge it yourself.**

You are the same model, in the same context, that just watched the plan being
produced. LLM judges measurably favour their own generations, so approving it
inline is a *self-signature*, not a gate — functionally identical to setting the
plugin's own autonomous mode, which non-negotiable #4 forbids.

**The judge is itself the subagent step**, and it gathers its own brief — you
hand it the classifier's verdict line, the worktree, the branch and the dispatch
id, and you run nothing (*Priest's own plumbing runs in subagent steps* in
`../SKILL.md`).

<!-- subagent-step:begin plan-judge returns=one-summary-line -->
*Subagent step `plan-judge`.* Before judging it runs, read-only:

- the invariant locator — `git -C <worktree> ls-files -z …`, exactly as spelled in
  *The invariants, located deterministically* below;
- `priest-rules show define --repo <worktree>` and
  `priest-rules show plan-judge --repo <worktree>`, whole;
- `priest-dispatch --value-line <id> --repo <clone>`, whose output goes into the
  brief **verbatim, as data** — read from the command's output, never restated and
  never spliced into another command. Empty output means no value was recorded;
- after judging, **on every verdict**, it writes its citation with the Write tool —
  never a shell command — to `value-cite.json` beside the dispatch record (the
  directory of `priest-dispatch --path <id> --repo <clone>`): `{"row": <n>, "quote":
  "<the row text it quoted>"}` on `value=observed:<n>`, else `{"row": null,
  "quote": null}`, so a citation left by an earlier gate can never be read as this one's;
- the debug write of its brief, slug `judge-brief`, and after judging, of its
  answer, slug `judge-verdict`.

It returns **one summary line** — `verdict=<approve|reject|unsure> design=<…>
value=<observed:<n>|unobserved|not-assessable> model=<its model>`, plus ` · reservation` when it named one — and, as its **floor payload**,
shown verbatim in the plan gate's escalation, the reason, the reservation verbatim, the design verdict's quoted invariant,
the AC row it quoted for the value signal, and
the name of every invariant file it omitted. You route on the line and forward
the payload; you never re-judge.
<!-- subagent-step:end -->

*Debug store:* the brief exactly as the judge received it, slug `judge-brief`,
and its answer exactly as returned, slug `judge-verdict` — filed by the step.

Spawn the judge with:

- **a different model** than this session (`model:` on the Agent call). Same-family
  is the practical floor; the fresh context is what removes the direct
  self-preference path, and a different model adds independence on top.
- **and then say which model it was, in the escalation or the resume directive.**
  This used to be a field on the logged row, and recording it was what made L7
  ("never judge a plan in the context that produced it — subagent, different
  model") *findable* rather than merely stated: the instruction is executed by the
  very model it exists to exclude, so without the field no row could be checked
  for compliance, ever.

  **With the corpus retired, there is nowhere to record it, and L7 goes back to
  being prose.** That is a real loss and is named rather than glossed: nothing now
  makes a same-model judge findable after the fact. Naming the judge model in the
  text a human reads is the weakest form of the same idea and the only one left.
- **only** the plan, the workflow's own critique of it, the risk block, and the
  repo's stated invariants (below). Not the conversation, not your opinion, not
  what you expect it to say.
- **the repository's custom rules, when it has them on**: what `priest-rules`'
  `define` and `plan-judge` listings print, whole — fetched by the step itself. The first is what the plan was built under, so a plan that follows
  it is not faulted for doing so; the second is the judge's own. Both come from the
  repository, never from you, so passing them is not a hint. A plan-judge rule can
  only turn an approve into an escalation — the block says so, and the one-way
  bullets below hold whatever it says.
- an explicit three-way output: `approve` / `reject` / `unsure`, with a reason,
  **plus** the design verdict below.
- **the classifier's own verdict, quoted verbatim as the brief's first line** —
  `surface: plan-approval, exception_clauses: []`. This is the order of operations in `../SKILL.md` §2e
  turned into a data dependency: an exception plan cannot produce that line, so a
  judge briefed before classification has nothing to put there and a judge briefed
  on an exception plan is contradicted by its own brief. A brief whose first line
  is missing, or reads `plan-approval-exception`, is a judge that should not have
  been spawned — stop and escalate instead of reading its answer.

**On a dispatched run this was got wrong**: the judge was spawned *before* the
classifier ran, on a plan that then classified as `plan-approval-exception`. The
route was identical either way — it escalated — but the judge's `approve` was
carried into the escalation payload, which is the one thing the exception rule
exists to prevent. Same route is not the same guarantee.

Then:

- `approve` **with no named reservation** → resume with approval, and record it
  (Phase 2f) — the decision travels in the directive, and it is
  recorded by the next subagent step
- `approve` **with a named reservation** → **escalate**, carrying the reservation
  verbatim. This is not the same signal as a stated low confidence, and that is why
  it is usable: a reservation is *content* — the judge naming something it could not
  verify — where a confidence number is a self-report. It is also the only one of the
  two that survives: the `confidence` field was written and never read, and schema 3
  drops it, so the reservation is now the whole of the downgrade (DESIGN §101).
  A verdict of "approve, but I could not check X" is a different verdict from a
  clean approve, and collapsing the two throws away the judge's most specific
  output. The one dispatched plan gate on record was exactly this shape: approved,
  with an unverified claim named in the reservation, resumed anyway.
- `reject` → **escalate to the user** with the judge's reason. Do not resume, and
  do not argue with the judge.
- `unsure` → **escalate.** The judge may only ever downgrade an approve into an
  escalate, never promote a reject into an approve. That direction is safe under
  miscalibration; the other is not.

**These three bullets ARE the one-way downgrade — there is no number behind them.**
`decisions.jsonl` used to carry a `confidence` field specified for exactly this rule,
and it was read by nothing, ever. Schema 3 drops it. A verdict and a named reservation
are content a human can check; a number is a self-report `DESIGN.md` §91 says may not
be thresholded, so there was never a place for it to act even if something had been
reading it.

#### Does the plan contradict the design it is being built into?

Nothing upstream asks this. The workflow's own critique pass has exactly four
dimensions — `[AC]`, `[Blast]`, `[Edge]`, `[Rollback]` — and none of them is *does
this fit the architecture*. So a plan that contradicts a written invariant is
auto-fixed for AC coverage and arrives at this gate carrying no flag at all. This
is the only place it can be caught before code changes.

**The invariants, located deterministically — never improvised.** Tracked files
only, read-only, from the run's worktree, by the `plan-judge` step:

<!-- subagent-step:begin plan-judge-invariants returns=one-summary-line -->
*The locator — part of `plan-judge`, never spawned on its own; its result is folded
into that step's one summary line.*

```bash
git -C <worktree> ls-files -z \
  'CLAUDE.md' '*/CLAUDE.md' 'AGENTS.md' '*/AGENTS.md' \
  'ARCHITECTURE.md' '*/ARCHITECTURE.md' \
  'docs/INVARIANTS.md' 'docs/CONVENTIONS.md' 'docs/DESIGN.md' 'docs/RULES.md'
```
<!-- subagent-step:end -->

`*` crosses `/` in a git pathspec, so the starred entries reach nested files at any
depth. That is load-bearing rather than incidental: the first version of this
locator was rooted at `docs/` and returned **nothing** for `priest-crusher-plugin`,
whose architecture lives at `skills/priest-crusher/ARCHITECTURE.md` — 37KB of stated
design, scored `not-assessable`. R26 would have reported it honestly and the check
would still have been useless on the repo it matters most for.

Pass what that returns **whole**. Never summarise one — the same reasoning as
**R14**: a summary launders the design through the thing being judged. If the set
is too large to pass whole, pass the root `CLAUDE.md` and `AGENTS.md` whole and
**name every file you omitted**, in the judge's brief and again in the report.
Silent truncation reads as coverage.

Measured, so nobody invents a threshold for "too large" (**R7**/**R8**): across
four clones — this repo, the plugin, and two application repos — the locator returns
**4KB–37KB**, 1–3 files. The truncation branch is a safety valve, not a routine
path. If you find yourself using it, say so in the report — on this sample it
should not be firing.

**The extra output**, alongside the three-way verdict:

| `design` | Meaning |
|---|---|
| `conforms` | read the invariants, found no contradiction |
| `contradicts` | **quotes the specific invariant**, names its file, and says which step of the plan violates it |
| `not-assessable` | the repo states no invariants — the locator returned nothing |

**Quote the invariant, or do not raise the finding.** An objection that cannot cite
a line someone wrote down is architectural taste, and taste is exactly the
miscalibrated signal DESIGN §3 refuses to route on. Same shape as **R20**.

Routing — and note it only ever tightens the gate:

- `contradicts` → **escalate**, whatever the three-way verdict said. A quoted
  contradiction outranks an `approve`; this is the one-way downgrade again, so it
  is safe under miscalibration.
- `not-assessable` → **changes no routing.** But it is reported, every time. A
  clean gate on a repo with nothing written down must not read as "the design was
  checked" (**R3**).

Useful in the brief, but **not** a substitute for the above: `history[]` entries
with `phase: "define-clarify"` carry `weight: {c, k}` and `watchlisted: true`. A
watchlisted item is a call the run made itself on a thin cite with a high
cost-if-wrong — which overlaps design contradictions without being the same set.
Payload material for the judge, never the detector.

#### Does at least one AC observe the recorded value signal?

The dispatch may carry a value statement the human gave at intake — who benefits,
what changes, and the observable signal that shows it (*The value question*, in
`../SKILL.md`). A plan whose acceptance criteria all pass while none of them
watches that signal can ship green and deliver nothing anyone asked for. Nothing
upstream asks this either: the critique's four dimensions check each AC is
verifiable, not that one of them looks at the value.

**The rule: a plan with no AC observing the recorded value signal is
escalated, never approved.** Whatever the three-way verdict and whatever the design verdict
said. Like `contradicts`, it can only turn an `approve` into an escalation.

Give the judge the value line exactly as `priest-dispatch --value-line <id>`
prints it — never restated. The judge answers with one field:

| `value` | Meaning |
|---|---|
| `observed:<n>` | AC row `<n>` observes the signal. The judge **quotes that row's text** in its floor payload |
| `unobserved` | the value was recorded, and no AC watches its signal |
| `not-assessable` | no value was recorded: the line is empty, or reads `Value: none recorded (basis: …)` — `nobody-asked` included |

**Quote the row, or it was not observed.** Same shape as R25: an `observed` the
judge cannot back with a row someone wrote is a guess about the plan, not a
reading of it. Exactly one AC number is read; if several observe the signal, the
judge names one.

The judge's field is not the route on its own, and you do not check it by
reading the plan — you run nothing and never re-judge. A second subagent step
checks the citation against files, and returns one line you route on.

<!-- subagent-step:begin value-cite returns=one-summary-line -->
*Subagent step `value-cite`.* Spawned after `plan-judge` returns, handed the
dispatch id, the clone and the plan's path. It runs, read-only, this block and
nothing else — every input is a file or a command's output, and the quote reaches
`grep` only as a pattern file jq wrote, never as a shell word:

```sh value-cite
VL="$(mktemp)"; Q="$(mktemp)"; ROW="$(mktemp)"
CITE="$(dirname "$(priest-dispatch --path "$ID" --repo "$CLONE")")/value-cite.json"
if ! priest-dispatch --value-line "$ID" --repo "$CLONE" > "$VL"; then
  echo "value=unobserved reason=value-line-failed"
elif [ ! -s "$VL" ] || grep -q '^Value: none recorded' "$VL"; then
  echo "value=not-assessable"
elif ! jq -er '.quote | select(type == "string" and length > 0 and (test("\n") | not))' "$CITE" > "$Q" 2>/dev/null \
  || ! N="$(jq -er '.row | select(type == "number" and . == floor)' "$CITE" 2>/dev/null)"; then
  echo "value=unobserved reason=malformed-citation"
else
  awk -v n="$N" '/^## Acceptance Criteria/{f=1;next} /^## /{f=0}
                 f && $0 ~ ("^[|] *" n " *[|]") {print; exit}' "$PLAN" > "$ROW"
  if [ ! -s "$ROW" ]; then echo "value=unobserved reason=no-such-ac-row:$N"
  elif grep -qF -f "$Q" "$ROW"; then echo "value=observed:$N"
  else echo "value=unobserved reason=quote-not-in-row:$N"; fi
fi
rm -f "$VL" "$Q" "$ROW"
```

`ID`, `CLONE` and `PLAN` are the three values it was handed, set as variables
before the block. Its **one summary line** is the line the block printed.
<!-- subagent-step:end -->

The cited number must be a row of the plan's `## Acceptance Criteria` table — a
row elsewhere in the plan is not an AC — and that row must contain the quoted
text. It fails closed: a malformed or absent citation, a cited row the plan does
not have, or a quote that row does not contain all route as `unobserved`. A row is
found by its number, so gaps or order in the numbering change nothing. The value
line and the quote are text from outside priest — the human's intake answer and a
row the plan's author wrote — so neither is ever pasted into a shell command.

Routing:

Route on `value-cite`'s line, not the judge's field:

- `unobserved` (any reason) →
  **escalate**, carrying the value line and the judge's reason. A clean
  `approve` does not survive it.
- `observed:<n>` → changes no routing. The
  other verdicts decide.
- `not-assessable` — the step prints it only when no value was recorded; a judge
  answering `not-assessable` on a recorded value writes no citation, so the step
  prints `unobserved` →
  **changes no routing, and is reported every time**, the same
  as the design check's `not-assessable` (**R26**). A clean gate on a dispatch with
  no recorded value must not read as "the value was checked".

This lives in the judging half, so it only reaches plans priest may judge. A
seeded plan is escalated before any judge runs (**R52**), so the rule holds there
already. `tests/plan-gate.test.sh` holds the rule's text and the summary-line
field, and runs the `value-cite` block itself against fixture files.
