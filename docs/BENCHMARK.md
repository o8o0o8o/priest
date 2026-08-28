# BENCHMARK — is priest achieving its goal, and how does it compare?

An external evaluation: what the repo is for, how well the evidence says it is doing
that job, how it sits against off-the-shelf alternatives and the published
literature, and which of its claims can hold at all.

**Status: for review. Nothing here has been applied.** Every internal figure was
computed from this machine and the command is given; every external claim carries its
source.

**Measured 2026-08-28** against `~/.claude/priest/decisions.jsonl` (35 rows, 33
decisions, 9 labelled), the frozen 60-run corpus, and `docs/GOALS.md` §A–§F,
`docs/RULES.md` R7/R8/R19, `docs/DESIGN.md` §2/§5, `docs/RESEARCH.md`.

---

## 1. The goal, as the repo states it

> "Guarantee that work driven through a plugin workflow is **reliable and
> trustworthy**, and surface any run where that is in doubt." — `GOALS.md`

Three mechanisms deliver it: verification of the workflow's own claims (G1–G6), one
independent read of the finished work (G7), and post-mortem detection of runs going
wrong (D1–D12). Nine limits (L1–L9) are declared non-tradeable, and one rule governs
growth: **R19 — coverage grows only on measured agreement per class.**

So the project is a **learning-to-defer system**: it decides some gates itself,
defers the rest to a human, records what it would have decided, and widens its own
authority only as measured agreement licenses it. Judging it means judging that
measurement.

---

## 2. Verdict

**The architecture is sound and in places ahead of the field. The central
instrument currently reads zero, and its own exit gate cannot license what its own
rule requires.**

| | |
|---|---|
| Design discipline | **strong** — separations most systems never make (see §6) |
| Honesty of reporting | **strong** — publishes the unmeasurable population beside the measured one |
| The agreement measurement | **not informative yet** — see B1; Cohen's κ = 0.000 |
| The promotion gate | **mis-specified** — aggregate n for a per-class rule (B2) |
| Self-diagnostics | **watching the wrong variable** (B3), and stating thresholds its own rules forbid (B4) |
| The load-bearing bias argument | **unauditable, and the literature has moved** (B5) |

---

## 3. Findings

### B1 · The agreement metric currently carries no information

Every human label in the corpus is `approve`.

```
labelled rows: 9
human labels : approve×9
priest rec   : approve×8, reject×1
agreement    : 8/9
```

Consequences, computed:

| | |
|---|---|
| Raw agreement | 8/9 = **88.9%** |
| Trivial baseline — "always approve", ignoring every input | 9/9 = **100%** |
| Cohen's κ | `po = 0.889`, `pe = (9/9)(8/9) = 0.889` → **κ = 0.000** |
| 95% CI on 8/9 (Clopper–Pearson) | **[51.8%, 99.7%]** |

**priest scores below a constant classifier that reads nothing.** κ is exactly zero
because the human rater used one category, so chance agreement equals observed
agreement by construction.

This is the **kappa paradox** in its extreme form — high percent agreement with a
near-zero chance-corrected statistic, caused by prevalence rather than by rater
quality ([Zec et al. 2017](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC5712640/);
[Feinstein & Cicchetti](https://pubmed.ncbi.nlm.nih.gov/29238424/)). The standard
recommendation is to report percent agreement *with* a paradox-resistant coefficient
such as Gwet's AC1 ([Wongpakaran et
al.](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC3643869/); note the dissent in
[Zapf et al. 2023](https://pubmed.ncbi.nlm.nih.gov/37234937/)).

**But the fix here is not a better statistic.** With zero variance in the labels, no
coefficient can extract signal. The corpus contains **no example of the thing priest
most needs to learn** — a plan a human would reject. Labels are collected only on
cases priest deferred, and on every one of those the human said go. That is a
missing-not-at-random sample of one class.

### B2 · The exit criterion cannot license what R19 requires

**R19:** *"Coverage grows only on measured agreement **per class**."*
**The gate in `priest-shadow --stats`:** `≥20` labelled rows **in aggregate**, across
`≥3` classes.

Per-class reality today:

```
plan-approval:            n=3   agree=3   humans=approve×3
plan-approval-exception:  n=4   agree=4   humans=approve×4
push-prompt:              n=2   agree=1   humans=approve×2
```

What a clean run to the gate would actually license (95% upper bound on the true
disagreement rate, zero observed disagreements):

| labelled | upper bound on disagreement |
|---|---|
| 9/9 | **28.3%** |
| 20/20 | **13.9%** |
| 30/30 | 9.5% |
| 50/50 | 5.8% |
| 100/100 | 3.0% |
| 300/300 | 1.0% |

So a *perfect* run to the stated exit criterion licenses only "disagreement is
probably under 14%" — in aggregate, not per class. Split across even three classes it
licenses nothing per class.

And to observe rejections at all:

| if humans reject | labels before 5 rejections appear |
|---|---|
| 30% of plans | ~16 |
| 10% of plans | ~50 |
| 3% of plans | ~166 |

The upper 95% bound on the reject rate from 0-in-9 is **28.3%**, so the true rate is
unknown within an order of magnitude. **20 is the wrong number, and aggregate is the
wrong unit.**

### B3 · The rubber-stamp detector watches the wrong variable

`GOALS.md` §F declares two health readings:

> - escalation rate > ~40% → the *task intake* is the problem, not the judge.
> - escalation rate ≈ 0% → **rubber-stamping.**

Live figures:

```
decisions: 31   outcomes: answer×2, escalate×17, judge×3, park×4, policy×5
escalation rate: 17/31 = 55%
approval rate among labelled escalations: 9/9 = 100%
```

Two problems.

**(a) The rubber-stamp signal cannot fire.** It watches how often priest *asks*. The
failure mode is how often the human *assents*. At 55% escalation the instrument reads
"healthy" while every single escalation that was ever labelled came back `approve`.

This matters beyond methodology. EU AI Act **Article 14** explicitly separates
meaningful human oversight from rubber-stamping, and **14(4)(b)** obliges providers
to enable overseers to remain aware of automation bias — over-relying on the system's
output ([Article 14](https://artificialintelligenceact.eu/article/14/);
[Fink](https://papers.ssrn.com/sol3/papers.cfm?abstract_id=5147196); [Automation Bias
in the AI Act](https://arxiv.org/pdf/2502.10036)). A human who has approved 9 of 9 is
the pattern that regulation names as *not* oversight. priest's own §F names it too —
and then measures something else.

**(b) The 40% threshold is tripped and unreported.** 55% > ~40%, which by the repo's
own reading means the intake is the problem. `--stats` prints the plan-gate
escalation rate (60%) but never compares the overall rate to the threshold.

### B4 · R7 and R8 forbid the thresholds §F and DESIGN §5 both state

```
R7  A detector reports the measurement, not a verdict, until there is a
    distribution to judge against. No thresholds on run one.
R8  A threshold may only be set from observed runs, and the report names the
    sample it came from. A number with no provenance gets deleted, not debated.
RULES.md:484  "No rule setting a specific threshold. That is R7's whole point."
```

`GOALS.md` §F and `DESIGN.md` §5 each state `~40%` and `≈0%` with no sample named.
By R8 these get deleted, not debated. This is the repo's own rule applied to itself —
the same move `FLOW-REVIEW.md` makes with R20.

Related: **no published rate anywhere carries an interval.** Computed:

| published baseline | 95% CI | width |
|---|---|---|
| Q1 rework 16/45 = 35% | [21.9%, 51.2%] | 29 pts |
| Q4 void floor 10/45 = 22% | [11.2%, 37.1%] | 25 pts |
| Q3 final review 0/5 negative | [0.0%, 52.2%] | 52 pts |
| plan-gate escalation 6/10 = 60% | [26.2%, 87.8%] | 61 pts |
| agreement 8/9 = 88% | [51.8%, 99.7%] | 47 pts |

The repo is scrupulous about printing `n` (R8) and never prints an interval, so a
point estimate reads as precise when it spans 30 points. Note also that `n_floor = 5`
is weaker than it looks: the distribution-free CI for a median at n=5 is the whole
sample range.

### B5 · The self-preference mitigation is unauditable, and the literature has moved

**L7:** *"Never judge a plan in the context that produced it — subagent, different
model."* `RESEARCH.md` calls this *"the single load-bearing argument for the whole
dispatcher framing."*

**It is prose only.** `skills/priest/SKILL.md:583` instructs "a different model than
this session (`model:` on the Agent call)". Three problems:

1. The instruction is executed by the very model it exists to exclude.
2. **No field records which model judged.** `decisions.schema.json` has `confidence`,
   `verdict`, `priest_version`, `plugin_version` — and nothing for the judge's model.
   So no row in the corpus can be checked for L7 compliance, ever.
3. No test asserts it, and none can.

**And the 2025–26 literature complicates the argument itself.** Recent work attributes
roughly 90% of measured self-preference to *evaluator uncertainty* rather than
self-recognition, with capability-matched proxies collapsing the signal; and
cross-family versus same-family judges have been reported agreeing at κ ≈ 0.89–0.97 —
i.e. the different-model judge reached essentially the same verdicts. The mitigation
now recommended is a **multi-family ensemble with majority vote** (self-preference
dropping by >50%), not a single different model. See [Sanity Checking Self-Preference
Evaluations](https://arxiv.org/pdf/2601.22548), [Quantifying and Mitigating
Self-Preference Bias](https://arxiv.org/html/2604.22891v4), [Beyond the
Surface](https://arxiv.org/pdf/2506.02592), [Judging the
Judges](https://arxiv.org/pdf/2604.23178).

`RESEARCH.md` cites only the NeurIPS 2024 paper. The conclusion — don't let a run
approve its own plan — survives. The strength attributed to it does not.

### B6 · The §F scoreboard is stale

`GOALS.md` §F reports `Coverage: 0%`, `Agreement: unmeasured`, `Escalation rate: n/a`.
Actual: coverage **10/31 ≈ 32%** decided without a human (`answer` + `policy` +
`judge`), agreement **8/9**, escalation **55%**. The table that answers "how do we
know it is working" is the one place not updated from the log.

### B7 · No CI

There is no `.github/workflows`. `bash tests/run-all.sh` passes (rc=0) — but every
"enforced by `tests/X`" claim in `CLAUDE.md` depends on a human remembering to run it.
The sharper half of this — two sections of the invariant suite whose failures could not
fail the run even when it *was* executed, because the exit gate sat above them — was
found by the code-review reading and has been fixed; the gate is now the last line of
`tests/no-silent-invocation.test.sh`. What remains is the part no fix inside the repo
can reach: nothing runs the suite unless a person does.

---

## 4. Are the claims achievable?

| Claim | Verdict | Basis |
|---|---|---|
| "A stated 0.9 is worth roughly 0.75" | **conclusion supported, number overstated** | RLHF models are verbally overconfident, but the strongest primary source finds verbalized confidence *better* calibrated than the model's own conditional probabilities (≈50% relative ECE reduction) — the opposite of how the framing reads. The specific 0.9→0.75 mapping is dataset-specific, not a constant. [Tian et al. 2023](https://aclanthology.org/2023.emnlp-main.330/), [Taming Overconfidence](https://arxiv.org/abs/2410.09724) |
| "Value is not measurable from run state" | **supported** | Consistent with DORA/SPACE practice: outcomes and flow are measurable, value is not. The repo's refusal to proxy it (R10) is stronger than industry norm. |
| "Rework is a valid independent quality signal" | **supported, but the unit is not comparable** | Established as *code churn*. GitClear measures % of **lines** revised within **two weeks** — 3.3% pre-AI → 5.7% (2024) → 7.1% (2025). priest measures % of **runs** whose lines were **ever** touched again, so 35% cannot be read against any published baseline. Add a time box and a line denominator. [GitClear 2025](https://www.gitclear.com/ai_assistant_code_quality_2025_research), [Maintainability Gap 2026](https://www.gitclear.com/the_ai_code_quality_maintainability_gap) |
| "Detection precision is unmeasurable without per-flag ids" | **was overstated; now retired** | It was a consequence of a design choice, not a structural limit — as the repo now concedes by adding ids. Standard practice for expensive ground truth is stratified sampling plus active labelling, not declaring the quantity unmeasurable. |
| "A timeout must never stand for an approval" | **supported, and under-cited** | Regulatory grounding exists and is absent from `RESEARCH.md`: EU AI Act Art. 14 requires oversight that is meaningful rather than formal, and 14(4)(b) names automation bias explicitly. |
| "A dispatcher that installs a trigger has stopped being optional" | **sound, enforcement holed** | Defensible as stated; the guard has the F2 gap. |
| "Nobody has bootstrapped autonomy from measured human agreement" | **confirmed — nobody has published it** | Nearest published work measures reviewer agreement as a *ceiling on a guard's accuracy* (and finds only moderate agreement over 125 hand-labelled actions); it does not widen a system's authority from that measurement. [Oversight Has a Capacity](https://arxiv.org/html/2606.08919) |

**One claim I could not find support for either way:** the `~40%` and `≈0%` escalation
thresholds. They appear to be invented, which is what B4 says the repo's own R8
requires be done about them.

---

## 5. How it compares — what is off the shelf

| Capability | Off-the-shelf today | priest | Read |
|---|---|---|---|
| **Durable, resumable approval gates** | LangGraph `interrupt()` + checkpointer; Temporal signals; Step Functions `waitForTaskToken` (waits up to a year) | polls `STATE.json`, hand-rolls durability | **behind** on plumbing; the classification layer above it is legitimately its own |
| **Annotation queues** | LangSmith (richest), Langfuse, Braintrust | `priest-label` | roughly par |
| **Pre-registered prediction + blind review** | **none ships this as a first-class feature**; kappa-style multi-annotator stats appear only as a differentiator (Galileo) | `verdict` + `snapshot`, and `--show` withholds priest's answer until yours is recorded | **ahead** — a real gap filled |
| **Irreversible action requires a human** | GitHub rulesets, required reviewers, deployment protection rules incl. custom rules via Apps; OPA as a general decision engine | L1 as a non-configurable invariant | mechanism is standard; the *no-exception* policy semantics are bespoke and reasonable |
| **Content guardrails** | Guardrails AI, NeMo Guardrails | not attempted | correctly out of scope |
| **Autonomy widened from measured per-gate agreement** | **nothing published** | the whole design | **novel** |

**Two things the field has that this repo should borrow by name.** Its problem is
formally *learning to defer* / selective classification, whose standard instrument is
the **risk–coverage curve** and **AURC** — exactly priest's coverage-versus-agreement
tradeoff, with a literature on its evaluation pitfalls
([Geifman & El-Yaniv lineage](https://www.emergentmind.com/topics/selective-prediction);
[Mozannar et al., Who Should Predict?](https://proceedings.mlr.press/v206/mozannar23a/mozannar23a.pdf);
[Overcoming Common Flaws in the Evaluation of Selective Classification](https://proceedings.neurips.cc/paper_files/paper/2024/file/047c84ec50bd8ea29349b996fc64af4b-Paper-Conference.pdf)).
Adopting the vocabulary would give the project a comparable y-axis and a known set of
mistakes to avoid.

---

## 6. Where it is genuinely ahead

Stated plainly, because the findings above are critical and the balance matters:

1. **Blind labelling with a pre-registered verdict.** No annotation product ships
   this as a guarantee. It is the right instrument for the job.
2. **The `cause` taxonomy** — `constitutional` / `blind` / `unproven`, stamped at
   escalation time. It separates "a human must decide", "priest could not read it",
   and "priest has not earned it" — three states with opposite fixes that look
   identical to the person interrupted. I found nothing equivalent in the literature
   or in any product.
3. **Publishing the unmeasurable population beside the measured one** — `extracted`
   beside `seen`, closed population sums, `null` meaning *not measured* rather than
   zero. This is better than most published evaluation practice.
4. **Refusing to print a statistic below its own floor.** Rare and correct.
5. **Correct instinct on ordering** — log the counterfactual *before* acting, which
   is exactly what off-policy evaluation requires.

---

## 7. Ranked recommendations

1. **Get rejections into the corpus.** Nothing else matters until the label has
   variance — every statistic is dead while it does not. Deliberately label plans you
   *would* reject, or seed the corpus with adversarial plans and label those. This is
   the single highest-value action available.
2. **Change the rubber-stamp detector to watch the approval rate**, not the escalation
   rate. Report `approve / labelled` per class, and treat 100% as the alarm.
3. **Re-specify the promotion gate per class**, with a target interval rather than a
   count — e.g. "a class is promoted when the 95% upper bound on its disagreement rate
   is below X%", which makes the required n fall out of the arithmetic instead of being
   guessed.
4. **Publish an interval beside every rate.** R8's spirit demands it; 35% is [22%, 51%].
5. **Record the judge's model in the decision row.** One field makes L7 auditable, and
   consider the multi-family ensemble the current literature recommends.
6. **Delete or source the 40% / ≈0% thresholds**, per R8.
7. **Adopt risk–coverage / AURC** as the reporting frame, and cite the L2D literature
   in `RESEARCH.md` alongside "Oversight Has a Capacity".
8. **Add a CI runner.** Every "enforced by test" claim currently depends on a human
   remembering. The post-gate-sections defect it used to depend on as well is fixed.
9. **Re-unit Q1** to lines-within-a-window so the number can be read against GitClear's
   published baselines.

---

## 8. How to reproduce the internal figures

```bash
# B1 — label distribution, agreement, per class
jq -s -r 'map(select(.surface!="terminal" and .surface!="unparseable"))
  | map(. + {rec: (if .outcome=="judge" or .outcome=="escalate" then .verdict else .outcome end)})
  | map(select(.rec != null and .human != null)) as $l
  | "human labels : \($l|map(.human)|group_by(.)|map("\(.[0])×\(length)")|join(", "))",
    "agreement    : \($l|map(select(.human==.rec))|length)/\($l|length)",
    ($l|group_by(.surface)[] | "  \(.[0].surface): n=\(length) agree=\(map(select(.human==.rec))|length)")' \
  ~/.claude/priest/decisions.jsonl

# B3/B6 — coverage and escalation rate
jq -s -r 'map(select(.surface!="terminal" and .surface!="unparseable" and .outcome!="none")) as $d
  | "decisions: \($d|length)",
    "outcomes: \($d|map(.outcome)|group_by(.)|map("\(.[0])×\(length)")|join(", "))"' \
  ~/.claude/priest/decisions.jsonl

# B2/B4 — bounds and intervals (Clopper-Pearson, exact)
python3 -c '
from math import comb
def upper(k,n,a=0.05):
    lo,hi=0.0,1.0
    for _ in range(200):
        m=(lo+hi)/2
        if sum(comb(n,i)*m**i*(1-m)**(n-i) for i in range(k+1))>a/2: lo=m
        else: hi=m
    return (lo+hi)/2
for n in (9,20,30,50,100,300): print(n, round(upper(0,n)*100,1))'

# B5 — no field records the judge's model
jq -r '.properties | keys | join(", ")' lib/schema/decisions.schema.json

# B7 — no CI
ls .github/workflows
```
