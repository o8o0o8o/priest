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

## Reflexion / trajectory memory — for the deferred outer loop

Improvement comes from **memory, not weight updates**: extract decision attribution from trajectories, generate strategy tips from successes and recovery tips from failures, inject relevant learnings into future prompts.

→ Relevant only to the outer loop (ROADMAP "out of scope"). Noted with its failure mode: accumulated tips need **pruning**, or the prompt grows into scar tissue that degrades what it was meant to improve.

- [Agent Reflection: How AI Agents Self-Improve (2026)](https://stackviv.ai/blog/reflection-ai-agents-self-improvement)
- [Trajectory-Informed Memory Generation for Self-Improving Agent Systems](https://www.researchgate.net/publication/401834482_Trajectory-Informed_Memory_Generation_for_Self-Improving_Agent_Systems)
- [LLM Evaluation Framework: Trajectories vs. Outputs — LangChain](https://www.langchain.com/resources/llm-evaluation-framework)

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
