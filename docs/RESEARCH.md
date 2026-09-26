# Research

> **Telemetry retired.** The decisions, retrospective, final-review and findings-ledger
> stores, and the twenty-one commands that read and wrote them, were removed. Passages
> below that name those commands or stores describe machinery that no longer exists;
> they are kept because the reasoning still explains why things are shaped as they are.
> What priest measures now is in [`METRICS.md`](METRICS.md): time to handover, extra time
> after it, tokens per step, and escalations per run.


Prior art the design rests on, and the specific finding each one contributed. Gathered August 2026.

---

## Headless operation and supervision

**Claude Code headless is not a daemon.** Each `claude -p` invocation runs a single turn and exits. Anything that must stay alive across turns, crashes, or reboots needs an external supervisor. Teams typically start with tmux, migrate to systemd/launchd when they need crash recovery, and move to a control plane when running multiple agents.

→ Shaped DESIGN §1: `priest` *is* the supervisor; the loop is external, and per-invocation hygiene (`flock`, `timeout`, caps) is the supervisor's job.

- [Claude Code Headless Mode: The Complete Self-Hosting Guide (2026)](https://amux.io/guides/claude-code-headless/)
- [Loop Engineering: Who Tells Claude Code and Codex When to Stop?](https://medium.com/codetodeploy/loop-engineering-who-tells-claude-code-and-codex-when-to-stop-f43a78277b0c)
- [Loop Engineering: Build Agent Loops in Claude Code](https://www.kunalganglani.com/blog/loop-engineering-agent-loops)

---

## Enforcement: hooks beat prompts

A hook returning `permissionDecision: "deny"` blocks the tool **even in `bypassPermissions` mode or under `--dangerously-skip-permissions`**. A `PreToolUse` hook can block any tool call regardless of permission mode. The Stop event can block turn-end and force the agent to keep working.

→ Shaped CONTRACT §5: this is the entire reason `priest` can safely run non-interactive. The guardrails are mechanical, not conversational, so removing the human from the conversation does not remove them. It is also why "never route around a hook" is a non-negotiable rather than a preference.

- [Automate actions with hooks — Claude Code Docs](https://code.claude.com/docs/en/hooks-guide)
- [Subagents in the SDK — Claude API Docs](https://platform.claude.com/docs/en/agent-sdk/subagents) (`canUseTool` for session policy vs. hooks for universal invariants)

---

## Self-preference bias — the finding that picked `supervised` over `autonomous`

LLM judges systematically favor their own outputs. A model rates its own generations higher than equivalent text from other models or humans, while human annotators rate them equal. Models also show **family bias** — higher scores for other models in the same family. The consensus mitigation is a different model, ideally a different family, or at minimum a larger model in the same family.

→ Shaped DESIGN §2: self-approval inside the run is a signature, not a gate. A separate process with a fresh context and a different model is a real second opinion. **This is the strongest single argument for the dispatcher framing — and it is weaker than the "single load-bearing argument" it was recorded as here.** Two corrections, both from later work:

1. **The size of the effect is contested.** Recent work attributes roughly 90% of measured self-preference to *evaluator uncertainty* rather than to self-recognition, with capability-matched proxies collapsing the signal; and cross-family versus same-family judges have been reported agreeing at κ ≈ 0.89–0.97 — i.e. the different-model judge reached substantially the same verdicts. The **conclusion survives intact**: do not let a run approve its own plan. The *magnitude* attributed to the mitigation does not.
2. **A single different model is no longer the recommended mitigation.** A multi-family ensemble with majority vote is, with self-preference reported dropping by more than half. priest spawns one judge, and that is a deliberate cost decision rather than the state of the art — recorded here so it is a known gap and not an assumed best practice.

→ And shaped `lib/schema/decisions.schema.json`: **`judge_model`**. L7 was prose only. `SKILL.md` instructs the caller to pass `model:` on the Agent call, the instruction is executed by the very model it exists to exclude, and no field on a decision row recorded which model judged — so no row in the corpus could be checked for compliance, ever, and no test could assert it. The field does not make L7 enforceable; it makes non-compliance findable.

- [LLM Evaluators Recognize and Favor Their Own Generations (NeurIPS 2024)](https://proceedings.neurips.cc/paper_files/paper/2024/file/7f1f0218e45f5414c79c0679633e47bc-Paper-Conference.pdf)
- [Sanity Checking Self-Preference Evaluations](https://arxiv.org/pdf/2601.22548) (self-preference largely explained by evaluator uncertainty)
- [Beyond the Surface](https://arxiv.org/pdf/2506.02592) · [Judging the Judges](https://arxiv.org/pdf/2604.23178) (cross-family vs same-family judge agreement)
- [Quantifying and Mitigating Self-Preference Bias of LLM Judges](https://arxiv.org/html/2604.22891v4)
- [Should I Use the Same LLM for My Eval as My Agent? — Arize](https://arize.com/blog/should-i-use-the-same-llm-for-my-eval-as-my-agent-testing-self-evaluation-bias/)

---

## Confidence is miscalibrated — the finding that killed threshold routing

RLHF-trained models are systematically miscalibrated: their highest verbal confidence often correlates with *incorrect* outputs, with a stated 90% corresponding to roughly 75% actual accuracy. **The specific 0.9 → 0.75 mapping is dataset-specific and is quoted here as an illustration, not as a constant** — and the strongest primary source complicates the framing rather than supporting it: it finds *verbalized* confidence **better** calibrated than the model's own conditional probabilities (≈50% relative ECE reduction). The conclusion the repo draws survives — a stated confidence may not promote a route — but it rests on miscalibration being real and unquantified, not on a known deflation factor. Selective prediction formalizes the coverage/accuracy tradeoff — abstaining on low-confidence cases raises accuracy on the rest — but its usefulness depends entirely on the quality of the confidence estimate. The Bayes-optimal deferral rule is a cost-benefit calculation, not an ad-hoc threshold. Calibration is continuous, not a one-time setup.

→ Shaped DESIGN §3 and §5: route on **surface class** (deterministic, read from state the plugin already writes), use confidence only as a one-way downgrade, and grow coverage from *measured agreement* logged at escalation time rather than from stated confidence.

- [Confidence-Based Escalation in HITL](https://www.emergentmind.com/topics/confidence-based-escalation-hitl)
- [AI Confidence Thresholds: When to Escalate to a Human](https://myaskai.com/blog/ai-confidence-thresholds-handoff)
- [How to Build Human-in-the-Loop Oversight for AI Agents — Galileo](https://galileo.ai/blog/human-in-the-loop-agent-oversight)
- [HITL Escalation Design for AI Agents 2026](https://www.digitalapplied.com/blog/human-in-the-loop-escalation-design-ai-agents-2026)
- [Just Ask for Calibration — Tian et al., EMNLP 2023](https://aclanthology.org/2023.emnlp-main.330/) (verbalized confidence beats conditional probabilities)
- [Taming Overconfidence in LLMs](https://arxiv.org/abs/2410.09724)

---

## Evaluator-optimizer and adversarial review

The generator produces, the evaluator returns a **structured JSON verdict** (not prose) so the generator acts on precise feedback. Termination must be machine-checkable — tests provide it — with a hard round cap, typically 2–3, before escalating or returning best-effort. Adversarial variants add a challenger that tries to disprove the reviewer's findings, with an orchestrator arbitrating.

→ Confirms the shape `crusher-plugin` already has (Gate A completeness, Gate B adversarial, hook-enforced loop budget) and justifies `priest` treating structured state — never transcript prose — as its input.

- [Evaluator reflect-refine loop patterns — AWS Prescriptive Guidance](https://docs.aws.amazon.com/prescriptive-guidance/latest/agentic-ai-patterns/evaluator-reflect-refine-loop-patterns.html)
- [Evaluator-Optimizer Pattern — AgentPatterns.ai](https://www.agentpatterns.ai/agent-design/evaluator-optimizer/)
- [AI Code Review: A Multi-Agent, Adversarial Guide](https://heym.run/blog/ai-code-review)
- [SWE-Review: Closing the Loop on Issue Resolution with Agentic Code Review](https://arxiv.org/pdf/2607.06065)

---

## Experience memory across runs — what the findings ledger may claim

Improvement comes from **memory, not weight updates**: extract decision attribution from
trajectories, distil findings, inject the relevant ones into a later run.

**The Reflexion citation cannot carry the cross-run half of that, and it was previously
recorded here as if it could.** Reflexion's buffer is a **retry mechanism over the same
task**, with a verifier in the loop; nothing in the paper shows a note from task A helping
task B. Its HumanEval 80→91% is intra-task. The one thing it does license here is a design
choice — a small cap on how many reflections are carried — which is why
`LEDGER-SPEC.md` cites it for the cap of 3 and for nothing else.

The cross-run claim rests on smaller results, and the size of them is the finding:

| System | Injected | Measured delta |
|---|---|---|
| ExpeL (AAAI 2024) | cross-task insights + retrieved trajectories | ALFWorld 54→59%, HotpotQA 36→39%, WebShop 37→38% |
| MemGovern (2026) | experience cards per issue | +4.65 pp on SWE-bench |
| AWM (2024) | induced reusable workflows | +51% *relative* on WebArena, dropping to ~25% on the cross-website split |
| Dynamic Cheatsheet (EACL 2026) | running strategy/code cheatsheet | Game of 24 10→99% |

→ Shaped the expectation the ledger is built against: **single-digit percentage points, not
multiples.** Two readings carry that. The spectacular number in the table comes from caching
an **executable solver**, not a lesson, so expecting prose findings to behave like Dynamic
Cheatsheet misreads where the effect came from. And ExpeL's ablations show the **format must
match the domain** — insights carried reasoning-heavy HotpotQA, raw trajectories carried
action-heavy ALFWorld — so there is no general "notes help" effect to inherit.

- [Reflexion (Shinn et al., NeurIPS 2023)](https://arxiv.org/pdf/2303.11366) (intra-task; the cap, and nothing more)
- [ExpeL: LLM Agents Are Experiential Learners (AAAI 2024)](https://arxiv.org/html/2308.10144v2)
- [Agent Workflow Memory](https://arxiv.org/abs/2409.07429)
- [MemGovern](https://arxiv.org/pdf/2601.06789) · [Structurally Aligned Subtask-Level Memory](https://arxiv.org/pdf/2602.21611)
- [Dynamic Cheatsheet](https://arxiv.org/abs/2504.07952) · [EACL 2026](https://aclanthology.org/2026.eacl-long.333/)
- [Agentic Context Engineering](https://arxiv.org/abs/2510.04618) · [Voyager](https://arxiv.org/abs/2305.16291)

---

## Case-based reasoning — the frame, and the deletion requirement from 1995

The ledger is **case-based reasoning** with a language model as the adaptation step:
Aamodt & Plaza's *retrieve / reuse / revise / retain* cycle maps onto it, and onto every
modern agent-memory system, without residue. What CBR settled thirty years ago:

- **Index on the features that predict solution *reuse*, not surface similarity.** Retrieval
  keyed on resemblance returns cases whose solutions do not transfer.
- **The utility problem**, in two halves. **Swamping**: as the store grows, retrieval cost
  outgrows the benefit of what is retrieved — and for an agent that cost is context budget
  and attention, paid in the same resource as the reasoning, which is strictly worse than
  in classical CBR. **Harmful experience**: irrelevant, wrong or redundant cases actively
  degrade competence.
- **The remedy was deletion, not accumulation** — Smyth & Keane's competence-preserving
  deletion policy. **A store with an add path and no delete path is a known-broken design
  by 1995 standards.**

→ Shaped the lifecycle half of `LEDGER-SPEC.md`, which is the piece most agent-memory
systems lack: `retired_reason ∈ anchor-gone | resolved-upstream | not-useful | superseded`,
`suppressed`, and `superseded_by` with a writer (`priest-ledger --supersede` (retired)). And shaped
the discipline that a retire path nothing has used is a claim rather than a mechanism —
`priest-ledger --metric` (retired) reports retirements beside the not-useful rate for that reason.

- [Aamodt & Plaza — Case-Based Reasoning: Foundational Issues](https://www.iiia.csic.es/~enric/papers/AICom_ToC.pdf)
- [Remembering To Forget (Smyth & Keane, IJCAI 1995)](https://folk.idi.ntnu.no/agnar/CBR%20papers/Smyth_1995_Remembering.pdf)
- [The Utility Problem Analysed (Smyth & Cunningham)](https://link.springer.com/content/pdf/10.1007/3-540-59286-5_54.pdf)

---

## The retrieval key: file locality is validated, task type is not

- **Kim et al., ICSE 2007** (BugCache/FixCache): 73–95% hit rates at file level for a cache
  holding 10% of files; 46–95% accuracy at entity level across seven projects. The principle
  is **bug locality** — a fault found predicts more nearby.
- **Rahman et al., FSE 2011** ("BugCache for Inspections: Hit or Miss?") is the necessary
  correction: the hit-rate measure **overstates** the value when the purpose is targeting
  human attention, and **ranking files by number of closed bugs works almost as well as
  FixCache**. The machinery buys little over a trivial history baseline.
- **Task-type / run-category keying has no comparable validation.** No defect-prediction
  work validates it with reported hit rates, and **no study pits file-locality retrieval
  against task-type retrieval on the same corpus.**
- **Cross-project defect prediction succeeds in 21 of 622 project pairs — 3.4%.**

Rahman's exact hit-rate tables were not extracted; the qualitative conclusion — that a
trivial history baseline matches the machinery — is the well-attested half and the half
this repo relies on.

→ Shaped four decisions. The serving key is `(repo_key, files[], phase)` and nothing more
sophisticated, because Rahman says the sophistication would not pay. **A run-type axis is
not added** until the per-cell not-useful rate says file+phase is insufficient — measure the
axis with evidence before adding the axis with none. If one is ever added it must be keyed
on what exists **at retrieval time** (branch prefix, tier, risk band) and never on
`work_type` or `domain`, which are post-hoc by design (**R44**; `domain` is typed `null`).
And **cross-repo serving is not built** — 3.4% transferability, and it would have no
population to test against.

- [Predicting Faults from Cached History (Kim et al., ICSE 2007)](https://thomas-zimmermann.com/publications/files/kim-icse-2007.pdf)
- [BugCache for Inspections: Hit or Miss? (Rahman et al., FSE 2011)](https://earlbarr.com/publications/hitmiss.pdf)

---

## Delivery at the moment of change — and the negative result that says what to build

The positive evidence is about **timing**, not about notes. Infer at Meta went from ~0% fix
rate to >70% moving the same findings from a batch report to the change. Google's Tricorder
is the strongest observational case: findings surfaced as code-review comments, ~50,000
reviews analysed per day, ~3,000 automated fixes applied per day, "Not useful" clicked only
~250 times per day, effective false-positive rate just under 5%. **Absence worth naming:**
there is no controlled A/B of the *same* finding delivered at change time versus in a later
report, and Tricorder's checks were also *designed* for review-time delivery — so the
defensible claim is "findings delivered at the moment of change get acted on", not "timing
causes the fix rate".

**The closest analogue is a negative result.** Lewis et al. deployed a bug-prediction
algorithm across Google for three months and found **no identifiable change in developer
behaviour**. Their extracted requirements are the acceptance test for this whole feature:

1. **Actionable messages** — *"by far the most desired characteristic."* FixCache says "this
   file is bug-prone" and there is nothing a team can do to unflag it; FindBugs at Google
   had over 90% of users investigate high-priority warnings, because each names a fixable
   thing. Both prediction algorithms also *always* flag some percentage of files, so code
   can never be given a clean bill of health — "a revolving door of problems".
2. **Obvious reasoning** — *"the burden of proof is always on the tool to precisely
   elucidate why it has come to the conclusion it has."*
3. **Bias towards the new** — developers did not care about files they already knew carried
   debt.

→ This is the strongest argument for the ledger that exists, and it is an argument about
**what** is served: a parked followup is a concrete defect with a file, a line and a
reviewer's sentence, written by something that had just read that code. That is a **specific
finding someone already made**, not a statistical hotspot, and it passes all three
requirements by construction. It is also why serving is capped, why the withheld count is
printed by reason, and why the served row carries its origin run, label and `raw_ref`.

- [Does Bug Prediction Support Human Developers? (Lewis et al., ICSE 2013)](https://research.google.com/pubs/archive/41145.pdf)
- [Tricorder (Sadowski et al., ICSE 2015)](https://research.google.com/pubs/pub43322.html) · [Software Engineering at Google, ch. 20](https://abseil.io/resources/swe-book/html/ch20.html)

---

## When retrieved memory hurts — and the only operationalized threshold in existence

- **Context rot.** Chroma's 2025 study over 18 frontier models found **every model** degrades
  with input length, and degradation accelerates as distractors multiply and as
  needle–query semantic similarity falls. Both conditions describe an accumulated note store.
- **Add-all is measurably worse than a fixed baseline.** *How Memory Management Impacts LLM
  Agents* isolates the mechanism — **experience-following**: high input similarity produces
  highly similar output, making memory a **transmission channel for errors**. Add-all's curve
  is flat or declining; strict selective addition is the only strategy that improves over
  time; and executions that *succeeded* can still mislead as stored experience.
- **The dangerous item is the plausibly-related wrong note, not the irrelevant one.**
  Cuconasu et al. found the retriever's highest-scoring but answer-less documents the most
  damaging, with a single such distractor causing a sharp drop, while obviously-unrelated
  documents were far less harmful. Their normative rule is the usable one: **precision and
  reranking matter more than recall.**
- **Memory poisoning** is a measured attack class, and its mechanism is identical to an
  honest wrong note — nothing in a retrieval path distinguishes them, because retrieved
  memory carries no uncertainty signal.

**There is no published precision threshold** of the form "above X% irrelevant served items,
injection is net-negative versus serving nothing." That absence is itself the finding: any
threshold adopted is local calibration, not a citation. The nearest usable number is
**Tricorder's**: a check producing **more than 10% effective false positives is disabled**.
It measures *perceived usefulness*, which is the right variable — a check that is technically
correct but unactionable dies at the same threshold.

→ Shaped three things. `LEDGER-SPEC.md` §6.1 adopts Tricorder's rule verbatim
(`not_useful_rate` per `(kind, phase)` cell, 10% probation, 25% retire) and prints the
caveat that it is calibrated on Google's volume rather than ours, every time. Ranking is
hard on **how this query matched** before anchor confidence, because a right-filename /
wrong-file hit is the textbook damaging distractor and it was previously served first under
the most trustworthy label. And an **unclassified row is withheld rather than served at every
phase** — serving it would put a finding in front of a reader at a moment nobody established
it was actionable.

- [Context Rot (Chroma, 2025)](https://www.trychroma.com/research/context-rot)
- [How Memory Management Impacts LLM Agents (ACL 2026)](https://aclanthology.org/2026.acl-long.27.pdf)
- [The Power of Noise (Cuconasu et al., SIGIR 2024)](https://arxiv.org/pdf/2401.14887) · [contested](https://arxiv.org/html/2607.03615)
- [Retrieval as a Decision](https://arxiv.org/html/2511.09803) · [Adaptive Retrieval helps Reasoning — but mostly if it's not used](https://arxiv.org/abs/2602.07213)
- [AgentPoison](https://arxiv.org/pdf/2407.12784) · [MemSecBench](https://arxiv.org/abs/2607.27080) · [Memory Poisoning Attack and Defense](https://arxiv.org/abs/2601.05504)

---

## Learning to defer — the name for what this is

priest's problem has a name in the literature, and using someone else's name for it buys a y-axis and a list of known mistakes. It is **learning to defer** / **selective classification**: a predictor that may abstain, whose quality is not accuracy but the tradeoff between how much it answers and how well. The standard instrument is the **risk–coverage curve** and its summary **AURC** — which is exactly the coverage-versus-agreement tradeoff `priest-shadow --stats` reports one point of. There is also a literature specifically on how these evaluations go wrong (comparing systems at different coverage, reporting accuracy on the answered subset alone, single-point comparisons).

Two things this reframing costs the project honestly:

- A single (coverage, agreement) pair is one point on a curve, and a point is not a curve. `--stats` reports the point, per class, with its interval.
- The **deferral policy here is a lookup on surface class, not a learned rejector.** That is a deliberate consequence of DESIGN §3 — route on class, never on a confidence score — and it means the L2D machinery for *learning* the rejector does not apply. What does apply is how the result is measured and reported.

→ Shaped `docs/RULES.md` R50/R51 and the per-class gate in `priest-shadow --stats`: the count-based exit criterion is replaced by the interval on each class's own disagreement rate.

**Nearest published work on the specific move priest makes — widening a system's authority from measured human agreement — still finds nobody has done it.** The closest measures reviewer agreement as a *ceiling on a guard's accuracy* (and finds only moderate agreement over 125 hand-labelled actions); it does not use that measurement to grant the system more authority.

- [Selective prediction — the Geifman & El-Yaniv lineage](https://www.emergentmind.com/topics/selective-prediction)
- [Who Should Predict? Exact Algorithms For Learning to Defer — Mozannar et al.](https://proceedings.mlr.press/v206/mozannar23a/mozannar23a.pdf)
- [Overcoming Common Flaws in the Evaluation of Selective Classification — NeurIPS 2024](https://proceedings.neurips.cc/paper_files/paper/2024/file/047c84ec50bd8ea29349b996fc64af4b-Paper-Conference.pdf)
- [Oversight Has a Capacity](https://arxiv.org/html/2606.08919)

---

## Meaningful oversight is a regulatory requirement, not only a design preference

EU AI Act **Article 14** separates oversight that is meaningful from oversight that is formal, and **14(4)(b)** obliges providers to enable overseers to remain aware of **automation bias** — the tendency to over-rely on a system's output. A human who has approved 9 of 9 is the pattern the regulation names as *not* oversight.

→ Shaped two things that were previously argued from first principles alone. **GOALS.md §F**: the rubber-stamp reading watches the **assent rate** rather than the escalation rate, because assent is where automation bias is visible and "how often priest asks" is not. And the invariant **"never let a timeout stand in for an approval"**, which was defensible on its own and is also the regulatory position — silence is formal oversight, which Art. 14 is written to exclude.

- [EU AI Act Article 14 — Human oversight](https://artificialintelligenceact.eu/article/14/)
- [Automation Bias in the AI Act](https://arxiv.org/pdf/2502.10036)
- [Fink — on Art. 14 and meaningful oversight](https://papers.ssrn.com/sol3/papers.cfm?abstract_id=5147196)

---

## The kappa paradox — why percent agreement alone was not enough

High percent agreement can sit beside a near-zero chance-corrected coefficient when one category dominates. It is a property of **prevalence**, not of rater quality, and it is the exact shape of priest's own corpus: 8/9 agreement with Cohen κ = 0.000, because the human rater used one category and chance agreement therefore equals observed agreement by construction. The standard recommendation is to report percent agreement *with* a paradox-resistant coefficient such as Gwet AC1.

→ Shaped **R50**, and shaped it in a way the literature does not: **with zero variance in the labels no coefficient can extract signal**, so a better statistic is not the fix. The fix is to block promotion and say plainly that the corpus contains no example of the thing priest most needs to learn. `--stats` prints the one-category warning for that reason rather than printing an AC1 that would look like a measurement.

- [Zec et al. 2017 — the kappa paradoxes](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC5712640/)
- [Wongpakaran et al. — comparing kappa and AC1](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC3643869/)
- [Zapf et al. 2023 — the dissent](https://pubmed.ncbi.nlm.nih.gov/37234937/)

---

## Test-based validation is a floor, not proof — the numbers `USE-CASES.md` §2.1 cites

A green suite is weaker evidence than it reads as, and two independent measurements
put a size on it.

**Patches that pass and are wrong.** Of SWE-bench Verified patches counted as
resolved, **7.8% fail the repository's own developer tests**; extrapolated
incorrectness among plausible patches is **11.0%**, which inflates reported
resolution rates by **6.4 absolute points**. Running the *full* developer suite does
not close the gap: **50% (11/22) of manually confirmed-incorrect patches passed every
developer test**, and **82.7% of behaviourally divergent patches were invisible to the
full suite** — only newly generated differential tests exposed them.

**Outcome-only evaluation misranks, and the error does not cancel.** Across 1,136
passing SWE-bench Verified trajectories, **10.7% are "lucky passes"** — the right
outcome reached through regression cycles, blind retries or missing verification. The
rate ranges **0.5%–23.2% across model backends**, a 46× spread, and pass-rate rankings
disagree with process-quality rankings on **all eight** configurations tested, some
models moving five rank positions.

→ Shaped `USE-CASES.md` §2.1 twice. It **vindicates Q4's design** — coverage of the
lines the run touched, not a green suite — and it is why `gates.*.passed`,
`test_results`, `passes` and `terminal_state` stay diagnostics. It also **kills the
intuition that outcome-metric bias cancels** when two priest configurations are
compared against each other: a 46× spread between backends is not a constant offset.

**What it does not license.** It is not strong enough to adopt a process-quality
score as a fifth survivor signal — Q1–Q4 are unchanged. And the second source is an
**unreviewed preprint with no third-party replication**; both verifiers in the pass
that surfaced it had exhausted their search budget before the contradiction round, so
"no contradiction found" there is *untested*, not established.

**Domain transfer, labelled rather than assumed.** Both measure benchmark agents
solving GitHub issues, not this pipeline. What transfers is the *measurement-validity*
argument — a passing test is not a correct patch — not the rates.

- [Wang, Pradel & Liu — ICSE 2026](https://doi.org/10.1145/3744916.3764576) (7.8% / 11.0% / 6.4 points; 50% of confirmed-incorrect patches pass the full developer suite)
- [AgentLens — Sahoo et al., arXiv:2605.12925v3](https://arxiv.org/abs/2605.12925) (10.7% lucky passes, 0.5–23.2% across backends; preprint)

---

## Solution leakage — the field nothing records

**32.67%** of one leading agent's successful SWE-bench patches had the solution
supplied directly in the issue report or its comments. Filtering that leakage together
with weak tests dropped SWE-Agent+GPT-4 from **12.47% to 3.97%**; SWE-bench Verified
was not immune (**22.4% → 10.0%**).

→ Shaped `bin/priest-leakage` (retired). priest records input *plumbing* — `STATE.json input`,
the handoff row's `sources_checked` / `sources_reached` / `sources_empty` /
`artifact_ref`, `decomposition.context_refs` — and nothing recorded whether the ticket
text, thread or `lurker` bundle **already contained the fix**. Without that, a Q1/Q2/Q3
outcome cannot be attributed to the agent's work. It matters more here than for a
benchmark, because `lurker`'s whole job is to enrich the input and it runs by default;
**R52** already concedes that a seeded run is a different object *at the plan gate*,
and this is the same concession arriving at the *measurement* stage.

**Computed, never declared.** A boolean the run sets about itself is a self-report and
gameable in exactly the way §2.1 forbids. The overlap is therefore content-addressed
against the bundle, the way Q1's line provenance already is.

**Time-sensitivity.** The 32.67% figure is October 2024 and is stale as a statement
about current agent capability. The measurement-validity point it supports has
strengthened since; the rate has not been re-measured.

- [Aleithan et al. — SWE-Bench+, arXiv:2410.06992](https://arxiv.org/abs/2410.06992)

---

## Reverts are not a defect anchor — the refutation that shaped Q2

SZZ-style bug-inducing-commit labels are noisy: **"only about half of the commits
identified as bug-inducing being correct"**. That noise is *why* a revert looks like an
attractive anchor — a revert is an explicit human act rather than an inferred link.

**The anchor claim did not survive verification.** Reverts cover only **~13%** of the
defect pool, and the precision reported for revert-based labelling comes from added
message-based and LLM-assisted triage, not from the bare fact of a revert.

→ Shaped `bin/priest-reversal` (retired): **build Q2, and read it as negative evidence only.** A
low reversal rate is not evidence of quality — it is the absence of one narrow, noisy
kind of evidence against it. The command says so where it prints, and the existing
`n=0` discipline (**R9**/**R11**) is what does the real work.

- [ReDef — Nam, Kim, Ryu & Baik](https://doi.org/10.1145/3808179)
- [Herbold et al. — arXiv:1911.08938](https://arxiv.org/abs/1911.08938) (SZZ label noise)

---

## Churn carries two-directional instrument error — what Q1 must publish beside itself

Measured over 2,465 Windows Server 2003 binaries: overlapping edits inside one
check-out are **invisible** to churn, and a long-held checkout **inflates** it. The
literature's mitigation is cross-checking measures against each other, not repairing
the instrument.

→ Shaped Q1's reporting rather than its computation: keep the content-addressed
provenance, **publish the rate beside a second measure, and document what it cannot
see** — which `bin/priest-rework` (retired)'s NOT CHECKED block already does.

**The constructive companion was refuted 0-3.** A proposed churn-normalisation recipe
(a set of eight ratios) failed verification outright; do not import a ratio formula on
this evidence. And a 2005 pessimistic-checkout VCS has no direct git analogue — the
*direction* of the error transfers, the magnitude does not.

- [Nagappan & Ball — ICSE 2005, §5.5](https://doi.org/10.1109/ICSE.2005.1553571)

---

## No single metric captures productivity — why the survivor set is plural

SPACE states it directly: **"Activity metrics alone do not reveal which of these is
the case, so they should never be used in isolation either to reward or to penalize."**

Separately, the 2025 DORA report (~5,000 respondents) finds AI adoption in a
*positive* relationship with delivery throughput and product performance and a
*continued negative* relationship with delivery **stability** — acceleration that
exposes weaknesses downstream. Note the throughput sign **flipped between 2024 and
2025**; re-check it annually rather than quoting it as settled.

→ Two things, and the second is the one that binds. It justifies the **plural**
survivor set over a composite score. And it is the framework-level case for keeping Q1
and Q2 at all: **a telemetry set that records `duration_min`,
`cost_wall_clock_seconds` and token counts but no instability signal reads as pure
improvement by construction.**

**Our step is stronger than the source, and the gap is ours to carry.** SPACE says
*never in isolation*; it treats activity counts as legitimate waypoints inside a
combined measure. §2.1's move to **disqualified as a quality measure** rests on the
autonomy-Goodhart argument in §1 — a measure priest's own decisions move — which SPACE
does not supply. Both sources also measure **human developers and organizations**, not
agent runs.

**One unresolved tension, recorded rather than resolved.** SPACE's own criterion is
metrics from at least three dimensions with at least one *perceptual* measure. Q1–Q4
all sit in one dimension (outcome quality) and none is perceptual — no operator
satisfaction or trust rating exists anywhere in the inventory. The claim asserting this
as a gap was **refuted 0-3** (the quoted abstract does not contain the prescription),
so it is an observation here, not a finding. Unresolved either way.

- [SPACE — Forsgren, Storey, Maddila, Zimmermann, Houck & Butler, ACM Queue 19(1)](https://doi.org/10.1145/3454122.3454124)
- [DORA 2025 State of AI-assisted Software Development](https://cloud.google.com/blog/products/ai-machine-learning/announcing-the-2025-dora-report)

---

## What a research pass did not answer — silence is not endorsement

One pass put five questions and verified 25 extracted claims adversarially (three
votes each; two refutations kill a claim). **11 confirmed, 14 refuted.** The
confirmed half is in the sections above. This section is the other two thirds of the
result, recorded because an unanswered question and a settled one look identical
once the transcript is gone.

**Three of the five produced zero surviving claims.**

- **Token and cost accounting.** Nothing on input vs output vs `cache_read` vs
  `cache_creation`, on attributing tokens to a unit of work, on cost-per-outcome vs
  cost-per-run, or on wall-clock against token count as the efficiency signal.
  `tokens_breakdown`, `tokens_total`, `cache_creation`, `cache_read`, `cost_tokens*`,
  `cost_wall_clock_seconds` and `duration_min` are **unevaluated**. Treat
  [`COST.md`](COST.md) as unrevised rather than confirmed; its own admission bar now
  says so.
- **Data minimization and telemetry hygiene.** Nothing on retiring unused metrics,
  the cost of never-read fields, unqueried-telemetry rates, or GDPR/PII for
  developer-tool telemetry. The whole dead-weight-retirement question stands on local
  evidence — a field inventory against real corpora — and on nothing external.
- **Calibration and confidence.** Nothing on verbalized confidence against token
  probabilities, and nothing on turning logged decisions plus human labels into an
  agreement rate that can safely widen automation. This is the round that made
  removing `decisions.confidence` the honest move rather than a preference: the field
  had no reader, and no external case for keeping one either. The note above under
  *Confidence is miscalibrated* — that verbalized confidence may be **better**
  calibrated than conditional probabilities — was neither confirmed nor moved.

**The refutations cluster on the constructive half, and that is the useful finding.**
Every claim proposing a specific defensible *computation* failed verification — the
churn-normalisation recipe, reverts as a defect anchor, SPACE's
three-dimensions-plus-perceptual prescription, DORA's what-vs-why taxonomy — while
every claim establishing that an existing measure is *invalid* passed. **This kind of
round tells you what not to trust far more reliably than what to build**, and a
design that reads it the other way will build the thing the evidence refuted.

**Domain transfer is everywhere and is rarely labelled at the source.** SPACE and
DORA measure human developers and organizations, not agent runs. The self-preference
study is text summarization with 2023-era models. The churn study is a 2005
pessimistic-checkout VCS with no direct git analogue. Every section above that cites
them says so; any new doc citing them must keep the transfer labelled rather than
presenting it as a finding about this pipeline.
