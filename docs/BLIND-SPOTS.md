# BLIND-SPOTS — what the classifier cannot read, with the number that says so

> **Telemetry retired.** The decisions, retrospective, final-review and findings-ledger
> stores, and the twenty-one commands that read and wrote them, were removed. Passages
> below that name those commands or stores describe machinery that no longer exists;
> they are kept because the reasoning still explains why things are shaped as they are.
> What priest measures now is in [`METRICS.md`](METRICS.md): time to handover, extra time
> after it, tokens per step, and escalations per run.


A blind spot is a **field `priest` routes on that some runs write in a shape the
read cannot decompose.** It is not a bug report and not a wish list. Each entry
below carries the reading that found it, the `n` that reading rests on, and the
command that reproduces it — so the next person can check whether it is still
true instead of trusting this page.

**Entry and exit, the same rule the harvest files use.** A blind spot enters with
the evidence that produced it and leaves when it stops matching. An entry with no
number is not an entry; delete it rather than leaving it to age.

**Why this file exists at all.** `RULES.md` **R39** requires every field the
classifier routes on to have a published readability rate, and a rule whose field
drops below 95% to be reported as *degraded* before it is tuned — because a
detector that stopped firing is indistinguishable from a clean run unless
something counts the difference. Before this file there was nowhere to publish
that. `USE-CASES.md` §6.3 carries the H1 row; this is where the per-field working
lives.

**Scope note.** This is a sibling of [`PROCESS-RULES.md`](PROCESS-RULES.md),
[`PITFALLS.md`](PITFALLS.md) and [`LESSONS.md`](LESSONS.md) in discipline and not
in kind: those three route a harvested **rule** by its scope, and a blind spot is
not a rule. It is deliberately absent from their routing table.

**Corpus.** Every reading below is over the frozen snapshot at
`~/.claude/priest/corpus`, taken `20260821T053555Z` — 60 verbatim `STATE.json`
copies, read-only, outside every repository. It holds identified data (repo
paths, branch names, task titles, human free text) and is never committed or
transmitted. Quote the freeze id with any number you take from it: a rate without
its corpus is not reproducible.

---

## 1. `define-disclaimer` — the risk declaration · **closed, and worth keeping visible**

**The field.** `history[]` entries with `phase: "define-disclaimer"`, read by the
plan-gate exception rule's clause 1 (`lib/classify.jq`,
`clause_disclaimer`). It decides whether a plan is `priest`'s to judge or a
human's to answer.

**What was blind.** `phase-1-preamble.md:508` specifies one shape for this
record. Across the corpus it arrives as **four**, and the clause read exactly one
of them — `(.triggers // []) | length > 0`. A run that declared a disclaimer
**required** and recorded why in the `result` string fired no clause at all.

| shape | n | before | after |
|---|---|---|---|
| `dimensions[]` present | 26 | fires | fires (rung 1) |
| `triggers[]` only | 1 | fires | fires (rung 2) |
| `result: "required…"`, neither | **5** | **silent** | **fires (rung 3)** |
| `result: "not-required"` | 20 | correctly quiet | correctly quiet (rung 4) |
| no entry | 8 | `plan_assembled` owns it | unchanged (rung 5) |

**H1 (readability), disclaimer field:** **47/52 → 52/52** (90.3% → 100%).
Denominator is runs that *wrote* the field, per `USE-CASES.md` §6.3 — the 8 with
no entry are not part of it.

**Routing effect, which is smaller than the readability effect and is stated that
way on purpose.** Of the 5 unreadable runs, only **2** were actually being judged
by `priest` alone:

| run | before | after |
|---|---|---|
| `001 fix/payload-hostname-resolution` | `plan-approval` / **judge** | `plan-approval-exception` / escalate |
| `048 chore/review-pr-521` | `plan-approval` / **judge** | `plan-approval-exception` / escalate |
| `016 fix/hero-full-side-image-quality` | escalate — `clause_heavy` | unchanged |
| `006 fix-stale-workout-notifications` | escalate — `phase1-preapproval` | unchanged |
| `039 fix/widget-events-cache-key-per-origin` | escalate — `phase1-preapproval` | unchanged |

The first of those is the run `USE-CASES.md` §5.2 was written about: its result
reads `"required (external-integration=2, production-blast=2)"` — two dimensions
at maximum, including the one covering auth, payments, data integrity and
multi-tenancy.

> An earlier reading of this same corpus said **four** runs were silent. It was
> wrong, and the way it was wrong is the reusable part: the harness rewrote each
> state with `plan_assembled` forced true, so two runs that never reach the plan
> gate at all appeared to be sitting at it. Taking the states **whole** — every
> field as the run wrote it, only the three surface fields overridden — is what
> corrected it. A rewrite that normalises away the thing being measured will
> confirm whatever it was built to find.

**Reproduce it** (needs `jq`; run from a `priest` checkout):

```bash
# H1 for the disclaimer field: rung, read off the shipped classifier, with the
# entry isolated against a constant plan-assembled backdrop so the denominator
# stays "runs that wrote the field" rather than "runs that reach the plan gate".
for f in ~/.claude/priest/corpus/state/*.STATE.json; do
  jq -c '[ (.history // [])[] | select(.phase=="define-disclaimer") ] as $d
         | select(($d|length) > 0)
         | { phase:"define", approved:false, expected_next_action:"user-approval",
             effort:{tier:"standard",risk:0},
             settings:{source:"s",resolved:{risk_gate_threshold:6}},
             requirements:[{id:"R1",text:"x",covered_by_acs:[1],status:"pending"}],
             history: ([{phase:"define-requirements",all_covered:true}] + $d) }' "$f" \
  | jq -r --argjson cap 4 --argjson age_sec 9999 --argjson stale_sec 600 \
       -f lib/classify.jq \
  | jq -r '.evidence.disclaimer.rung // "none"'
done | sort | uniq -c
# expected at 20260821T053555Z:  26 rung 1 · 1 rung 2 · 5 rung 3 · 20 rung 4 · 0 rung 5
# readable = rungs 1-4 = 52/52 = 100%
```

**What is still blind here, and it is not nothing.** The rate says the ladder can
*place* every entry on a rung. It does not say the run's own risk scoring was
right. A run that scored `production-blast = 0` on a payments change writes a
perfectly readable `not-required` and stays judgeable; nothing in this field can
catch that, because the field records the run's own judgement rather than the
work. Detection **precision** — whether a fired clause fired for a true reason —
remains unmeasured (**R17**), and a count is not a corpus.

---

## 2. Dimension names — the vocabulary · **open, with a standing number**

**The field.** `define-disclaimer.dimensions[]`, normalised by
`dimension_canonical` in the same file, into four canonical risk dimensions
(`reversibility`, `external-integration`, `test-coverage`, `production-blast`),
the `rollback` critique trigger, and a `tier` pseudo-dimension that restates
`effort.tier` and names no risk.

**Why it is a blind spot even though it resolves all but one of them.** The names
are written by a model, so they cluster rather than enumerate: 44 occurrences,
**17 distinct strings as written, 14 once lowercased** — the normaliser
lowercases first, so 14 is the number it actually faces and the one the command
below prints. (Case alone accounts for three of them: `External integration`
beside `external integration`, and so on.) They include `Reversibility(data)`,
`test coverage of touched code` and `production blast (CDC data-integrity
surface)`. Resolution is an **alias table**, not the substring map
`USE-CASES.md` §5.2 originally named — because a substring test for
`reversibility` matches `reversibility-residue(additive column)`, the exact
string §5.2 calls out as the case guessing is worst on. Exact lookup after
lowercasing, one trailing-parenthetical strip, and whitespace collapse does not.

**The fall-through is the feature.** A name the table does not carry resolves to
`unknown`, is named in `evidence.disclaimer.unknown_dimensions`, and escalates
(**R36**). It is never dropped and never guessed at.

**Standing baseline: 1 unknown of the 14 lowercased strings** —
`reversibility-residue(additive column)`, which is correct: it is not a
dimension.

**The trigger this number exists to be, stated plainly because there is no
watcher.** Nothing monitors this. The normaliser's parenthetical strip is one
pass of one anchored pattern, so a future crop of names — nested parentheticals,
a new house style, a plugin release that renames the rubric rows — would stop
resolving and simply escalate more. That is the safe direction, and it is also
**invisible**: extra escalations look like busier runs, not like a degraded
instrument. The `unknown` count is what separates the two, and it only separates
them if someone re-runs it.

```bash
# The vocabulary, and how much of it the table still covers.
jq -r '[ (.history // [])[] | select(.phase=="define-disclaimer") | (.dimensions // [])[] ] | .[]' \
  ~/.claude/priest/corpus/state/*.STATE.json | tr 'A-Z' 'a-z' | sort | uniq -c | sort -rn \
| tee /dev/stderr | awk '{s+=$1} END {print "  occurrences:", s; print "  distinct:", NR}'
# 14 distinct / 44 occurrences at 20260821T053555Z; 1 of the 14 resolves to `unknown`.
# Drop the `tr` and you get 17 — the raw spellings, case variants included.
#
# The trailing awk is not decoration. An earlier draft of this file asserted 122
# occurrences, which is not a number this command has ever produced; it survived a
# clean review round and was caught only when a second reviewer ran the command
# and added up the column. A stated total that the quoted command does not print
# is a total nobody checks.
```

Re-read it when the plugin's disclaimer wording changes, or when an escalation
rate rises with no other explanation. If `unknown` climbs above 1, the table is
behind the vocabulary — extend the table, never loosen the match.

---

## 3. Field *types* — the read assumed shapes nothing enforces · **closed**

**The field.** Not one field: the assumption, shared by every read above, that
`define-disclaimer`'s `result` is a string and its `dimensions` and `triggers`
are arrays. `phase-1-preamble.md` describes those shapes in prose, and nothing
enforces them — the state schema does not constrain `history[]` entry bodies, so
every one of them arrives as whatever the run's model wrote.

**What was blind, and it is a different kind of blind from §1 and §2.** Those two
are about a value the read cannot *interpret*. This one is about a value that
stops the read from *happening*: `test()` refuses a non-string and `[]` refuses
to iterate one, so a `result: 5` or a `dimensions: "reversibility"` aborted the
whole jq filter and emitted **no JSON at all**.

That is worse than a wrong surface, and the asymmetry downstream is the reason:

| consumer | on an empty classification |
|---|---|
| `bin/priest-shadow` | degrades to `unclassified` / `escalate` — fail-closed, survivable |
| `bin/priest-decide` (retired) | calls `priest_die` — the operator's command dies with it |

A classifier that cannot answer is not failing closed. It is failing absent, and
only one of its two consumers notices.

**Found by the Gate-B adversarial pass**, by constructing malformed states and
running them rather than reasoning about them. Two of the three crashes were
regressions introduced by the §1 ladder itself; the third —
`triggers: true` — crashed the **previous** classifier too, so it had been
reachable for as long as that clause existed.

**Now coerced, never interpreted.** A non-list becomes a one-item list, a
non-string `result` becomes its `tostring`; both then meet the same alias table
and the same anchored patterns as any other value, so an unrecognisable one still
falls through to `unknown` and still escalates (**R36**). An *absent* value still
reads as "declared nothing" and stays judgeable — the coercion must not invent a
risk out of a `null`, or every plan that logs the marker escalates.

**Reproduce it.** The permanent copy lives in `tests/classify.test.sh` — nine
shapes, asserted on the deliberately weak bar of *some valid JSON surface*, since
the strong claim about which surface is asserted per-shape elsewhere and a crash
is the failure being prevented:

```bash
bash tests/classify.test.sh | grep 'malformed disclaimer shape'
```

To try one by hand, or to check which shapes an older revision survives, swap the
`-f` path for that revision's `classify.jq`:

```bash
printf '%s' '{"phase":"define","approved":false,"expected_next_action":"user-approval",
  "effort":{"tier":"standard","risk":2},
  "requirements":[{"id":"R1","covered_by_acs":[1],"status":"pending"}],
  "history":[{"phase":"define-requirements","all_covered":true},
             {"phase":"define-disclaimer","result":5}]}' \
| jq -c --argjson cap 4 --argjson age_sec 9999 --argjson stale_sec 600 \
     -f lib/classify.jq
# now: {"surface":"plan-approval-exception","outcome":"escalate",…}
# before the guards: jq: error … number (5) cannot be matched, as it is not a string
```

**What was still blind here, and where it went.** Only the fields this ladder
reads were guarded, and the same class of assumption lived in every other clause
in `classify.jq` — `history[]` entries that are not objects threw on `.phase`,
and the loop-counter containers threw on iteration. That is now **§5**, with its
own measurement. This paragraph is kept rather than deleted because the
*sequence* is the useful part: the first fix guarded the fields it touched and
said so, and the second one found the rest by sweeping instead of reasoning.

---

## 4. `watchlisted` — measured, and deliberately not read

Not a gap in the read: `history[]` entries with `watchlisted: true` are
**readable and excluded on the number**. Across the six real runs on hand the
flag fires on 4, including a risk-1 standard-tier test-timeout fix with a
`not-required` disclaimer — the clearest member of the bucket the exception rule
exists to leave alone. Promoting it takes the rule from 3-of-5 to 4-of-5 and
turns it into "ask every time" wearing a rule's clothes.

Recorded here so the exclusion stays visible rather than looking like an
oversight. `tests/classify.test.sh` holds it out, so a future promotion has to
argue with the measurement. `SKILL.md` 2e routes it where it belongs: payload for
the judge, never the detector.

---

## 5. Loop counters and the other containers — iteration, not interpretation · **open, with a standing number**

**The fields.** `gates.code_review.rounds`, `gates.gate_b.passes`, `history`,
`requirements`, and `clarify_forward_pending`. Every one is a container the
classifier iterates or indexes without asking what shape it is.

**What was blind.** The same kind as §3 rather than §1 or §2 — a value that stops
the read from happening. `jq` iterating a number is not a soft failure, it aborts
the program:

```
jq: error (at <stdin>:0): Cannot iterate over number (3)
jq: error (at <stdin>:0): Cannot check whether number has a string key
jq: error (at <stdin>:0): Cannot index string with string "pending"
```

Six shapes did it: either loop counter as a number, a scalar element inside
either series, `history` as a non-list, `requirements` as a non-list, and
`clarify_forward_pending` as a string. The criteria named five; `requirements`
was found by sweeping rather than by reading the list, and is asserted as an
eighth case in the test. The asymmetry §3 tabulates applies unchanged — `priest-shadow` degrades,
`priest-decide` (retired) dies with the operator's command.

**The measurement, over the frozen corpus (n=60 states, all parseable, all
objects at top level).** Counts, not rates, because four of the five cells are
whole numbers of states and a percentage would dress them up:

| field | array/object | absent | **off-shape** |
|---|---|---|---|
| `gates.code_review.rounds` | 36 | 23 | **1** |
| `gates.gate_b.passes` | 47 | 13 | 0 |
| `history` | 60 | 0 | 0 |
| `requirements` | 59 | 1 | 0 |
| `clarify_forward_pending` | 58 | 2 | 0 |

Element shapes inside the two series: 142 round entries and 92 pass entries, all
objects. No scalar element occurs in the corpus.

**The one off-shape row is real and it is `021.STATE.json`, which carries
`gates.code_review.rounds: 6`** — a count where the contract specifies a series.

**And the classifier aborts on 0 of those 60 states, before the fix as well as
after.** That number is the interesting one, and reporting it without the reason
would be misleading in both directions. 021 is `phase: "done"`, which routes to
`terminal` above the `$ena` dispatch and never reaches the iteration. The defect
is present in the corpus and latent: one route away, not zero occurrences away.
Forced onto the convergence route, the same state aborts the old classifier and
classifies under the new one:

```bash
S=~/.claude/priest/corpus/state/021.STATE.json
jq -c '.phase="implement" | .approved=true | .expected_next_action="user-approval"
       | del(.gates.merge) | del(.clarify_forward_pending)' "$S" \
| jq -c --argjson cap 4 --argjson age_sec 5 --argjson stale_sec 600 -f lib/classify.jq
# now:    {"surface":"unclassified","outcome":"escalate",…}
# before: jq: error (at <stdin>:0): Cannot iterate over number (6)
```

**Coerced, and the direction differs by field.** `as_list_or_empty` maps a
malformed container to empty — the name is not `as_list`, which is a
different def in the same file that wraps a scalar INTO a one-item list — because every caller reads a list to prove something is
*present* — so empty means "not proven" and the arm falls through to the
escalating side, which is where absent already went. `clarify_forward_pending`
goes the other way and fails **closed**: it is one of the two stops priest may
never answer, so an unreadable bucket must route like a full one. `reopened_of`
keeps its own third state, `null` for unevaluable, so a malformed loop counter
cannot read as a converged `[0,0]` — a fabricated series is the failure that
def already existed to prevent.

Two fields on the escalating rows now say *why* they are empty:
`container_type` on a clarify row and `history_type` on a pre-approval row are
`null` when the container was well-formed and carry its type when it was not. An
empty history and an unreadable one are different facts, and R39 is the rule
against rendering them alike.

**Reproduce it.**

```bash
bash tests/classify.test.sh | grep 'off-type container'
```

**What is still blind here, with the number.** The sweep covered the containers
this classifier *iterates*. It did not cover the parent objects it *indexes*, and
those still abort. Sweeping 29 paths × 6 shapes × 5 `expected_next_action`
values — **870 cases** — leaves **44 surviving aborts** across **seven paths**,
every one an intermediate object given as a number, string, boolean or array:

    .gates  .gates.code_review  .gates.gate_b  .gates.loop_budget
    .quality  .iteration  .settings

`.gates = 3` still produces `jq: error: Cannot index number with string "merge"`
and exit 5 at every route, and `priest-decide` (retired) still dies with the operator's
command on it.

**The path list is published because the count alone is not checkable.** An
earlier draft of this paragraph said 840 cases and 36 aborts over five paths;
the arithmetic did not close (5 × 29 × 6 is 870, not 840), the abort count was
low, and the two paths it omitted — `.gates.loop_budget` and `.settings` — feed
`effective_budget` and `settings_known`. A reader closing this entry against that
list would have left both unguarded without knowing it. Re-derive with:

```bash
for p in .gates .gates.code_review .gates.gate_b .gates.loop_budget \
         .quality .iteration .settings; do
  jq -cn "{phase:\"implement\",approved:true,expected_next_action:\"user-approval\"} | $p = 3" \
  | jq --argjson cap 4 --argjson age_sec 5 --argjson stale_sec 600 -f lib/classify.jq \
  >/dev/null 2>&1 || echo "aborts: $p"
done
``` That is
not a regression — the same states abort the previous classifier identically —
but this section's own opening sentence says "iterates **or indexes**", so the
scope named there is wider than what was fixed, and the entry stays **open**
rather than claiming a close it has not earned.

Two element-level holes were closed after the container-level ones, and the order
is the lesson rather than a footnote: guarding the container made the classifier
answer *more* confidently on a record with a hole in it, because
`select(type == "object")` silently drops an unreadable ROW — and the dropped row
may be the `gate-a-ac` entry carrying the INCONCLUSIVE verdict. Measured: two
readable history entries plus a bare `7` returned `plan-approval` / `judge` where
the old classifier aborted. `history` and `requirements` now fail closed on an
unreadable row as well as an unreadable container.

Also unmeasured: `bin/`'s other jq programs, which make the same assumptions
against the same states. `bin/priest-analyze` (retired) was fixed for its own subset
separately; the rest have no number.
