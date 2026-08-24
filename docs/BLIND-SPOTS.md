# BLIND-SPOTS — what the classifier cannot read, with the number that says so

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
plan-gate exception rule's clause 1 (`adapters/auto-task/classify.jq`,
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
       -f adapters/auto-task/classify.jq \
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
| `bin/priest-decide` | calls `priest_die` — the operator's command dies with it |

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
     -f adapters/auto-task/classify.jq
# now: {"surface":"plan-approval-exception","outcome":"escalate",…}
# before the guards: jq: error … number (5) cannot be matched, as it is not a string
```

**What is still blind here.** Only the fields this ladder reads are guarded. The
same class of assumption lives in every other clause in `classify.jq`, and no
test sweeps them; `history[]` entries that are not objects at all still throw on
`.phase`, which predates this work and is untouched by it.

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
