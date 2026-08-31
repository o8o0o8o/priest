# Research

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
`suppressed`, and `superseded_by` with a writer (`priest-ledger --supersede`). And shaped
the discipline that a retire path nothing has used is a claim rather than a mechanism —
`priest-ledger --metric` reports retirements beside the not-useful rate for that reason.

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
