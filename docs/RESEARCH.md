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

→ Shaped DESIGN §2: self-approval inside the run is a signature, not a gate. A separate process with a fresh context and a different model is a real second opinion. This is the single load-bearing argument for the whole dispatcher framing.

- [LLM Evaluators Recognize and Favor Their Own Generations (NeurIPS 2024)](https://proceedings.neurips.cc/paper_files/paper/2024/file/7f1f0218e45f5414c79c0679633e47bc-Paper-Conference.pdf)
- [Quantifying and Mitigating Self-Preference Bias of LLM Judges](https://arxiv.org/html/2604.22891v4)
- [Should I Use the Same LLM for My Eval as My Agent? — Arize](https://arize.com/blog/should-i-use-the-same-llm-for-my-eval-as-my-agent-testing-self-evaluation-bias/)

---

## Confidence is miscalibrated — the finding that killed threshold routing

RLHF-trained models are systematically miscalibrated: their highest verbal confidence often correlates with *incorrect* outputs, with a stated 90% corresponding to roughly 75% actual accuracy. Selective prediction formalizes the coverage/accuracy tradeoff — abstaining on low-confidence cases raises accuracy on the rest — but its usefulness depends entirely on the quality of the confidence estimate. The Bayes-optimal deferral rule is a cost-benefit calculation, not an ad-hoc threshold. Calibration is continuous, not a one-time setup.

→ Shaped DESIGN §3 and §5: route on **surface class** (deterministic, read from state the plugin already writes), use confidence only as a one-way downgrade, and grow coverage from *measured agreement* logged at escalation time rather than from stated confidence.

- [Confidence-Based Escalation in HITL](https://www.emergentmind.com/topics/confidence-based-escalation-hitl)
- [AI Confidence Thresholds: When to Escalate to a Human](https://myaskai.com/blog/ai-confidence-thresholds-handoff)
- [How to Build Human-in-the-Loop Oversight for AI Agents — Galileo](https://galileo.ai/blog/human-in-the-loop-agent-oversight)
- [HITL Escalation Design for AI Agents 2026](https://www.digitalapplied.com/blog/human-in-the-loop-escalation-design-ai-agents-2026)

---

## Evaluator-optimizer and adversarial review

The generator produces, the evaluator returns a **structured JSON verdict** (not prose) so the generator acts on precise feedback. Termination must be machine-checkable — tests provide it — with a hard round cap, typically 2–3, before escalating or returning best-effort. Adversarial variants add a challenger that tries to disprove the reviewer's findings, with an orchestrator arbitrating.

→ Confirms the shape `auto-task-plugin` already has (Gate A completeness, Gate B adversarial, hook-enforced loop budget) and justifies `priest` treating structured state — never transcript prose — as its input.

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
