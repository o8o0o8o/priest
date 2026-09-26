# priest default flow: audit against industry practice

*2026-09-25 · repo at `c5eb60a` (main)*

This covers three things. It compares the default `/priest <task>` flow with published industry practice and research. It compares priest with two adjacent products, Tessl and HumanLayer. And it lists what is inconsistent, ineffective or risky in the repo today. Each issue says why it is an issue, not just what it is.

## The goal this audit is measured against

**priest should be as autonomous as possible.** Every human touchpoint is a cost that has to justify itself. The target is the smallest set of stops that cannot be removed safely.

"As possible" has a floor, and the repo already defines it (`docs/VISION.md`, *What the vision does not change*). These stops are **permanent**, and nothing below proposes removing them:

- **The merge gate** is never acked: irreversibility stays human.
- **A non-empty clarify Asked bucket** and **an unresolved INCONCLUSIVE AC** (and, per the plugin, an INCONCLUSIVE generic check) are never auto-answered.
- A timeout never stands in for an approval.
- No hook is bypassed.
- No autonomy flip is used to dodge a gate.
- Nothing runs unattended (no cron).

Everything above that floor is **removable in principle**, and the repo's own rule for removing it is *measured agreement per class, then a licence* (R55, ROADMAP A0–A4). So an issue ranks higher here when it:
1. adds a touchpoint above the floor, or
2. breaks the mechanism that would let a touchpoint be removed on evidence, or
3. makes an automated step unreliable enough that a human has to stay in the loop to compensate.

---

## 0. How this was produced, and how much to trust it

| Input | Method | Trust |
|---|---|---|
| Industry and research | The `deep-research` workflow: 5 search angles, 15 fetched sources, 3-vote adversarial verification per claim (2 of 3 refutes kill a claim), then synthesis | Academic claims: high to medium. **Product claims: mostly unverified** (see §2.3) |
| Tessl and HumanLayer | Their own sites, docs and blogs, read directly | Vendor self-description. Not adversarially verified. Their numbers are marketing figures |
| Repo issues | A read-only audit agent cited file:line for each claim. I then re-read the cited lines for most of them | Each issue in §5 is marked **re-checked** (I read the lines myself) or **audit-only** (cited by the agent, not re-read) |
| Docs and claims review (§8) | Three read-only reviewers, one per slice of docs. Each checked the docs against the autonomy goal and checked every cited file, flag and count by running `ls`, `grep` or the command itself. I spot-checked 17 of their findings, and all 17 held | Findings the reviewers verified by command are marked **verified**. The ones I spot-checked are marked **re-checked** |

Line numbers are for commit `c5eb60a`.

---

## 1. The flow under audit

With shipped defaults, `lurker`, `ripper` and `gleaner` are all `on`:

```
/priest <task>
  Phase 0   pre-flight
  Phase 0b  the one prompt (stages, push, docs, release, suggestions, first-run keys)
  Phase 0c  stages:
            priest-lurker   read-only context bundle (repo history, prior runs, optional Slack/Jira/…)
            priest-ripper   sizes the ask; pass-through or split; ALWAYS a human gate
                            (approve the split + choose the order)
  Phase 1   hand each child to priest-crusher:
              Phase 1  clarify (two-step router) + plan approval       ← human gate
              Phase 2  execute in a worktree, no commit
              Phase 3  self-verify
              Gate A   independent completeness verifier (subagent)
              Phase 4  code review + security review + bounded fix loop (effort tiers)
              Gate B   adversarial verifier (subagent)
              Phase 5  single commit, handover, PR
              Phase 6–9 optional: PR bot comments, preview, external changes, release
              merge gate                                                 ← never auto-acked
  Phase 2   priest stands at each yield point: classify on structured state → answer / escalate / park
            the plan gate may be judged in a separate context, unless the run was seeded (R52)
  Phase 3   priest-gleaner issue report, suggestions, send metrics (silent by default)
```

**What that costs a human** (shipped defaults, first-run keys already answered, no source profiles, no clarifying questions, no merge gate triggered by risk):

| | 1-task ask | 3-task ask |
|---|---|---|
| Phase 0b prompt | 1 | 1 |
| Split gate | 1 | 1 (2 questions: approve + order) |
| Plan gate (escalated under R52) | 1 | 3 |
| Phase 3 "which suggestions?" | 1 | 1 |
| **Minimum touchpoints** | **4** | **6** |
| Clarify, when asked | +2 | +2 per child |
| Agent spawns (approx.) | ~12 | ~30 |

**Size of what a model has to execute:** `skills/priest/SKILL.md` is 2469 lines, and 2959 with its references. The crusher skill is 782 lines, and 3160 with its references. `lib/classify.jq` is 908 lines, `bin/priest-dispatch` 1002, `bin/priest-decompose` 998.

### 1b. The autonomy budget: which touchpoints are floor, and which are removable

| Touchpoint | Floor? | What it costs today | What would remove it |
|---|---|---|---|
| Phase 0b prompt | No | 1 per run while any key is `ask` | Settings already can. The default values are what keep it firing (see M7, H3) |
| Split gate: approve | **No, but currently unbuyable** | 1 per dispatch, **including pass-throughs** | An exception rule for a pass-through verdict, then for small splits, licensed from measured agreement (A2) |
| Split gate: order | No | 1 question per multi-child split | Take the dependency-derived order as the default without asking. It is already computed (`priest-decompose --order`) |
| Plan gate | No | 1 per child: R52 escalates it because lurker is on | Narrow R52 (H4), and license the judge on measured agreement (A1) |
| Clarify router | No | +1 round-trip per clarify, when dispatched | Skip the router when dispatched (M6) |
| Clarify questions | **Yes** | Only when the Asked bucket is non-empty | Floor. Make them rarer by giving recon better evidence, never by answering them |
| Phase 3 "which suggestions?" | No | 1 per run | License the classes of suggestion (e.g. `plugin-bug`) the same way |
| Merge gate | **Yes** | Per PR | Floor |
| `/priest-resume` with one candidate | No | 1 confirmation, "including when there is one candidate" | Take it without asking and print the choice (§8.2) |
| `/priest-gc --prune --yes` | No | Asks again after a typed `--yes` | Treat a typed `--yes` as the confirmation (§8.2) |

**Floor for a configured user on a clear task: zero synchronous prompts, plus the merge of the PR.** Today's minimum is 4 (1 task) or 6 (3 tasks). Nearly all of that gap sits above the floor.

---

## 2. What the industry does

### 2.1 Research evidence (adversarially verified)

| # | Finding | Confidence | Sources |
|---|---|---|---|
| R-1 | Without an external signal, a model correcting its own answer is more likely to turn a correct answer wrong than to fix a wrong one. Models also rate their own output higher than humans do, and "harmful self-preference" is strongest where the model was itself wrong. | high (3-0 votes) | [Huang et al., ICLR 2024](https://arxiv.org/abs/2310.01798) · [Panickssery et al., NeurIPS 2024](https://arxiv.org/pdf/2404.13076) · [Chen et al. 2025](https://arxiv.org/abs/2504.03846) |
| R-2 | A verifier in a separate context is still correlated with the implementer if it is the same model family. Self-preference comes from recognising its own text, not from sharing a context. | medium (derived) | same as above, plus [Anthropic, Jan 2026](https://claude.com/blog/building-multi-agent-systems-when-and-how-to-use-them) |
| R-3 | LLM judges on code are about 80% accurate at best (CodeJudgeBench, 26 judges). Swapping the order of the responses moves accuracy by up to 14 points, and prompt cues that leave the code unchanged move it by 15–20+ points. | high (3-0 / 2-1) | [CodeJudgeBench](https://arxiv.org/abs/2507.10535) · [Bias in the Loop, Apr 2026](https://arxiv.org/html/2604.16790v1) |
| R-4 | The judge's measured reliability should decide when to trust it, when it should abstain, and when to fall back to executable checks. | medium (3-0) | [Bias in the Loop](https://arxiv.org/html/2604.16790v1) |
| R-5 | Verifiers do better when their criteria come from exploring the codebase (concrete files and methods). | medium (3-0 / 2-1) | [arXiv 2601.04171](https://arxiv.org/abs/2601.04171) |
| R-6 | Multi-agent systems fail often and gain little over simple baselines. About 44% of failures are specification or system design and about 32% are misalignment between agents. Verifiers often run shallow checks ("compiles", "no TODOs"). | medium (3-0) | [MAST, arXiv 2503.13657](https://arxiv.org/abs/2503.13657) |
| R-7 | Topology decides the outcome. On strictly sequential tasks every multi-agent variant was worse than a single agent. A central orchestrator contains error amplification. | medium (3-0 / 2-1) | [Google Research, scaling agent systems](https://research.google/blog/towards-a-science-of-scaling-agent-systems-when-and-why-agent-systems-work/) |
| R-8 | Split agents by **context**, not by **phase**. Phase handoffs cost coordination and play "telephone". Verification subagents are the named exception. | medium (3-0) | [Anthropic, Jan 2026](https://claude.com/blog/building-multi-agent-systems-when-and-how-to-use-them) |

**What this means for autonomy:** R-3 and R-4 are the key pair. An automated judge can replace a human only to the extent its agreement with humans has been *measured*. R-1 and R-2 say which automated checks deserve to replace human review: independent ones, from a different model family, grounded in tests. Self-review does not qualify.

### 2.2 Products (verified)

- **GitHub Copilot coding agent** requires a human to approve before Actions CI runs on its PRs, treating the agent "like an outside contributor". Since 2026-03-13 an admin can switch that off. This is a **security** gate, not a quality gate. The direction of travel is toward fewer gates. ([changelog](https://github.blog/changelog/2026-03-13-optionally-skip-approval-for-copilot-coding-agent-actions-workflows/))

### 2.3 What we could not establish

- Every claim about gate placement in **Devin, Codex, Cursor, Jules, OpenHands, Factory, Amp and Aider** was refuted or never confirmed. **"Industry puts gates at X" is unsupported** beyond Copilot's CI gate. Whether a plan gate on every task is normal or unusual in 2026 products is an open question.
- No research surfaced on **approval fatigue** or on the **token and latency overhead** of multi-stage coding pipelines.
- The academic evidence was mostly produced on other tasks: QA or summarisation, pairwise competitive programming, and multi-agent research frameworks. Reasoning-trained 2026 models may be less affected.

---

## 3. Two adjacent products

### 3.1 Tessl ([tessl.io](https://tessl.io/))

A platform for managing what agents know. Teams write their standards as **skills**, share them through a **registry** (10k+ library specs), and apply them with **loops**: scheduled automated review and security scanning. **"Factory"** is several coordinated loops that improve each other. Every skill change gets **before-and-after evals**. It is agent-agnostic (Claude Code, Cursor, Copilot, Gemini). It grew out of spec-driven development; the framework has been in closed beta for about nine months as of mid-2026. Vendor figures: code-review loop "74% of findings are real defects, up from 50%"; skill optimisation "94% task success, up from 67%".
Sources: [site](https://tessl.io/) · [launch post](https://tessl.io/blog/tessl-launches-spec-driven-framework-and-registry) · [SDD docs](https://docs.tessl.io/use/spec-driven-development-with-tessl) · [third-party review](https://codemyspec.com/blog/tessl-review)

### 3.2 HumanLayer ([humanlayer.dev](https://www.humanlayer.dev/))

It has had two products:
- **Before 2026, a human-in-the-loop SDK.** `require_approval` blocks a risky tool call until a human approves over Slack or email, and `human_as_tool` lets an agent ask a person for missing context. ([docs](https://www.humanlayer.dev/docs/channels/introduction), [2026 pivot](https://orako.io/compare/humanlayer-alternative))
- **Now, a multiplayer coding-agent IDE and cloud** built on **QRSPI**: Questions → Research → Design → Structure → Plan → Implement. The team, humans and agents together, comments on the design doc *before any code*. Each phase writes a compacted artifact that the next phase reads in a fresh context. They call this "frequent intentional compaction". ([ACE blog](https://www.humanlayer.dev/blog/advanced-context-engineering), [ACE-FCA](https://github.com/humanlayer/advanced-context-engineering-for-coding-agents/blob/main/ace-fca.md))

### 3.3 Side by side

| | priest | Tessl | HumanLayer |
|---|---|---|---|
| Core job | Supervise a gated run from task to PR | Manage and measure agent context | A structured, collaborative agent workflow |
| Stance on autonomy | **As autonomous as possible** above a fixed floor | Autonomous loops, governed by evals | Human-led: humans review research and design before any code |
| Where human effort goes today | Split, plan and merge gates | Writing skills once; evals do the checking | Before code: reviewing research and design |
| What stands in for human review | Gate A, Gate B, code review and security review | Evals and scored skills | Nothing. Human review is the product |
| Handoffs between phases | Artifacts (bundle, decomposition), checked by nothing automated | Specs in the repo as lasting memory | Compacted artifacts, each reviewed by people |
| How autonomy is earned | Measured agreement per class (R55, A0–A4). **The mechanism is broken today** (A1) | Before-and-after evals | Not applicable |
| Unattended runs | Forbidden by invariant | Scheduled loops | Cloud background agents |
| Agents | Claude Code plus one plugin | Agent-agnostic | Claude Code, Codex, Copilot and others |
| Merge irreversibility | Never auto-acked (invariant) | Not addressed | Not addressed |

**Which comparison matters more, given the goal:** Tessl is closer. Its model is to automate, and to let a measurement decide whether the automation is good enough. That is priest's own stated ladder, and priest currently lacks the measurement. HumanLayer takes the opposite stance. Its useful lesson is narrower: when a human *does* have to be asked, put the question where a mistake costs the most, which is the research and the plan. Don't spread it across gates.

---

## 4. Where priest stands

**Ahead, and exactly right for an autonomy goal:**
- **A hard floor that cannot be auto-answered**: the merge gate, the clarify Asked bucket, and the INCONCLUSIVE stops. Autonomy is safe to push only because this floor exists. Neither Tessl nor HumanLayer has one.
- **Routing on structured state, not model confidence** (R-3). A confidence score is the thing an autonomous system is most tempted to trust and should trust least.
- **Independent verifiers (Gates A and B) replace human review after the code**, the shape R-8 endorses. The plan judge already runs on a *different* model (`docs/ROADMAP.md:24`).
- **An autonomy ladder that is written down** (R55, ROADMAP A0–A4): a licence per class, from evidence, with demotion. Most products turn autonomy on with a toggle.

**Behind:**
- **The ladder has no working rungs** (A1). Every touchpoint above the floor is effectively permanent, because the evidence that would remove one is no longer collected.
- **One touchpoint cannot be removed even in principle**: the split gate (A2).
- **The automated checks that replace humans are not measured** (M8, M10). The research says an unmeasured check cannot justify removing a human.
- **Defaults add touchpoints**: R52 on every default run (H4), suggestions asked twice (M7), the clarify router (M6).

---

## 5. Issues

Each issue has five parts:
- **What**: the issue itself.
- **Evidence**: file:line.
- **Why it is an issue**: the consequence, and why that consequence matters.
- **Fix**: a suggested change.
- **Status**: re-checked or audit-only.

Severity:
- **Autonomy (A)**: it blocks the goal structurally.
- **High**: wrong behaviour on the default path, or a broken promise.
- **Medium**: wrong behaviour off the default path, or an avoidable touchpoint or waste on it.
- **Low**: documentation that misleads.

### Autonomy blockers

#### A1. The ladder that buys autonomy is broken, so no touchpoint can ever be removed on evidence
- **What:** The repo's only sanctioned way to take a human out of a gate is *measured agreement per class, then a licence* (R55; ROADMAP A0–A4; the Design principle "Coverage grows from measured agreement"). Every rung depends on things that are retired:
  - A0, capture, is defined as `priest-decide` at every surface, and `priest-decide` is retired.
  - A4, promotion, requires "Step 1's criterion met", which is read from the agreement corpus. The corpus is retired.
  - R55's licence was withdrawn for exactly that reason.
  - §2f of the priest skill now says "there is no would-be-decision log".
- **Evidence:** `docs/ROADMAP.md:149-168` (A0 cites `priest-decide` (retired), A4's entry criterion); `CLAUDE.md` (the corpus and R55 retired; Design principles "Log the would-be decision… Coverage grows from measured agreement"); `skills/priest/SKILL.md:2049`.
- **Why it is an issue:** Under an autonomy goal, this is the most important finding in the audit. It turns every touchpoint above the floor into a permanent one. The repo forbids growing autonomy by assertion ("never from a model's self-report"). It has also stopped collecting the evidence that is the only other way to grow it. So the system cannot become more autonomous, however well it performs. That is worse than being cautious: caution would be a setting, and this is a dead end. The research agrees on the mechanism (R-4: measured reliability is what should decide when to trust a judge), so the design is right. What's missing is the data feeding it. It is also a cheap thing to collect: under H4 the plan gate is escalated on nearly every run, so a human answer lands at that gate constantly and is thrown away.
- **Also found in the docs review (§8):** `bin/priest-shadow` survives but lost `--stats`, `--licence` and `--log` (`bin/priest-shadow:7-8`; `--stats` now fails with "unknown argument"). Yet RULES R19 and R50, and ten or more places across GOALS, ROADMAP, VISION, DESIGN and WAY-OF-WORK, still cite `priest-shadow --stats` as the instrument that grows coverage. The useful part of this: `priest-shadow` still **computes what priest would decide at a human surface and prints it**, so the capture half of the fix already exists and only needs somewhere to write.
- **Fix:** Bring back a minimal capture, just one local file. At every escalated gate, record `{surface, class, priest's would-be answer (judge verdict), human's answer, timestamp}`. That is what CLAUDE.md's surviving principle "log the would-be decision before escalating" describes, so **L1's fix is inverted**: restore the log rather than delete the sentences. Then re-point A0 and A4 at it, starting with one cell (plan gate, unseeded, small tier). Keep the permanent floor outside the ladder, as VISION already says.
- **Status:** re-checked (the ROADMAP rows, CLAUDE.md, the skill line).

#### A2. The split gate is a human touchpoint on every run, and by design it cannot be bought
- **What:** Ripper's output is "always a human gate, with no exception rule", and `bin/priest-decompose` deliberately ships no `--approve`. That includes a **pass-through**, a verdict of "one task, the ask restated with acceptance criteria". The gate also asks the human to choose the order even when the dependency graph fixes it.
- **Evidence:** `CLAUDE.md` ("Ripper's output is always a human gate, with no exception rule"); `bin/priest-decompose:71, 992`; `docs/PIPELINE.md`.
- **Why it is an issue:** It is a touchpoint on 100% of default runs, and it sits *outside* the ladder, so even a working A1 could never remove it. The reason given, "a bad split fails green", is sound for **multi-child splits**: each child passes its own criteria while the whole is unfinished. It is weak for a **pass-through**, which has no children to fail green. There, the only question left is "did the criteria restate the ask?", and crusher's plan gate asks the same question again straight afterwards (M8). The order question is weak too wherever `--order` yields a single wave-ordering. Under an autonomy goal, a gate that is correct for some cases should be licensable in the others, not unconditional.
- **Also found in the docs review:** the ripper skill asks up to **three** questions at this gate: approve, order, and then "Ask plainly whether to proceed" (`skills/priest-ripper/SKILL.md:283-291, 315-317, 332`). The third one repeats the first. USE-CASES §10.5 records 13 decompositions, 7 of them pass-throughs, with 1 override. That is a sample of 1, too small to license anything, but it shows the pass-through cell would fill quickly.
- **Fix:**
  - Split the gate by verdict. Multi-child splits stay human until measured.
  - Drop the separate "proceed?" question.
  - Pass-through becomes an ordinary cell on the ladder. It could even skip straight to the plan gate: one question covers the criteria and the plan.
  - Ask the order question only when the waves leave a real choice.
- **Status:** re-checked (the no-`--approve` text). The pass-through reasoning is design reading.

### High

#### H1. The R65 stage-plan record command uses names the registry refuses
- **What:** The skill tells priest to record the human's stage answer with `--stages priest-lurker=off,priest-ripper=off,priest-gleaner=on`. The stage registry's names are `lurker`, `ripper` and `gleaner`, and `priest_is_stage priest-lurker` fails.
- **Evidence:** `skills/priest/SKILL.md:1013`; `lib/priest-present.sh:101-103`; `bin/priest-dispatch:647-648`; `references/stage-ripper.md:104`.
- **Why it is an issue:** R65 lets priest *propose* a lighter stage set. That is an autonomy feature, since fewer stages means fewer gates. It was licensed on one condition: the answer is **recorded**, with a `basis`. If the record command is refused, that condition fails every time. A model following the skill verbatim either stops, breaking the run, or carries on unrecorded. On resume, an unrecorded stage set is re-derived, which violates the "record, never recompute" clause and could change which gates the run meets partway through.
- **Fix:** Use bare names in the example and in `stage-ripper.md:104`. Add a test that runs the literal command printed in the skill.
- **Status:** re-checked (both the skill text and the registry).

#### H2. A split's issue report covers only one child
- **What:** Gleaner runs once per dispatch, but `priest-report` takes a single `--run <branch>`. Phase 3 re-runs the same single-run command.
- **Evidence:** `references/stage-gleaner.md:25`; `skills/priest/SKILL.md:786-788, 2255`; `bin/priest-report:104, 494`.
- **Why it is an issue:** In an autonomous system, the closing report is *the* place a human learns what was decided without them: parked followups, deferred findings, standing assumptions. That is the other side of removing touchpoints. On a 3-child split, two children's items never reach it, and the report does not say it is partial. A clean-looking report on a partial read is the worst case: the human's only oversight channel looks healthy while missing what it exists to show. It also goes against the repo's rule that "not measured" must never look like zero.
- **Fix:** Add `priest-report --dispatch <id>`, which iterates the dispatch record's `children`, or loop over the children in the stage reference. Label each row with its child.
- **Status:** re-checked (single `--run` in the reference). The Phase 3 line is audit-only.

#### H3. Metrics go to a remote endpoint by default, and nobody is asked; the docs still say nothing does
- **What:** `send` defaults to `always`, and the `/priest` closing step sends silently. The crusher plugin removed its telemetry consent question because "exactly one command reaches the network and a human runs it". `CLAUDE.md` says "there is no sender at all now".
- **Evidence:** `bin/priest-config:71`; `skills/priest/SKILL.md:2359-2385`; `plugins/priest-crusher/skills/priest-crusher/references/phase-1-preamble.md:71`; `CLAUDE.md:145`.
- **Why it is an issue:** Silent sending fits the autonomy goal. The **missing consent** does not, and the **false documentation** is a separate problem.
  1. The consent question was removed on the premise that sending is a human's act. That premise no longer holds, so a new user's first run sends data without any prompt.
  2. `CLAUDE.md`'s "there is no sender at all" is a precise, security-flavoured claim, and it is false as written. It was written about the context bundle. The bundle guarantee itself holds by design: `bin/priest-send:36-37` excludes "a context bundle, or a report" from what it sends. The sentence gives the wrong reason for that. **The same false claim is repeated in six more places** (§8.3: README:167, 278; METRICS:110; the priest-settings and priest-gleaner skills), so a user checking any of them is told nothing is sent.
- **Fix (autonomy-compatible):** Keep `always` as the steady-state default, and ask **once, at first-run setup**, next to the plugin's other three first-run keys. That is one question for the lifetime of the install, not a per-run `ask`. Then scope the `CLAUDE.md` sentence to the bundle, and add a test that the payload cannot carry bundle fields.
- **Status:** re-checked (the default, the preamble and the CLAUDE.md line).

#### H4. R52 turns the plan gate into a human touchpoint on every default run
- **What:** Lurker is on by default and always hands over a bundle, so every run is "seeded". R52 then escalates the plan gate. The judge reference (152 lines) and the classifier's exception clauses are dead code in the default path. With no source profiles, which is a fresh install, the bundle is only `git log` and repo docs, which crusher's own recon reads anyway.
- **Evidence:** `skills/priest/SKILL.md:1229-1234, 1925-1928`; `skills/priest-lurker/SKILL.md:98-112`; `skills/priest/references/plan-gate-judge.md`; `docs/DESIGN.md:73-81` (argues priest answers the plan gate, without mentioning R52).
- **Why it is an issue:** It adds one human touchpoint **per child** on the default path: 1 of the 4 minimum on a 1-task ask, and 3 of the 6 on a 3-task ask. It is the biggest single contributor above the floor, and it fires for a reason that is usually absent. R52 exists because a plan built from input *priest chose* is a plan priest cannot judge impartially. A bundle of `git log` and repo docs gives priest no such influence, because recon reads the same material. The default setting (lurker on) and the rule (R52) combine into a result neither intended. It also means the judge, the component priest built to make the plan gate autonomous, never runs by default, so it never gets exercised and never produces the labels A1 needs.
- **Fix:** Mark a run seeded only when the bundle carries **external** or `quoted` findings, meaning material recon would not have read by itself. Record the provenance on the dispatch so the decision is auditable. Unseeded runs go to the judge, and every judge answer feeds A1's capture.
- **Status:** re-checked (the R52 text and the lurker default).

#### H5. The plan judge answers with no measured accuracy
- **What:** When the judge runs (lurker off, or unseeded after H4), it auto-answers `plan-approval` without an agreement rate, because the corpus that measured it is retired.
- **Evidence:** `CLAUDE.md` (the corpus retirement and R55's withdrawal); `skills/priest/references/plan-gate-judge.md`.
- **Why it is an issue:** Two reasons.
  1. **Principle.** R55's licence was withdrawn because its source (measured agreement) was gone. The plan judge lost the same source and kept its licence.
  2. **Evidence.** R-3 finds the best code judges about 80% accurate and highly sensitive to framing, and R-4 says the measured rate should decide trust. "May only downgrade" limits the harm of a wrong "unsure", not of a wrong "approve".

  For the autonomy goal this matters in a specific way. An unmeasured judge caps how far autonomy can safely go. The first bad plan that is auto-approved and then caught at merge will push people back toward manual approval of every plan, which is the opposite of the goal.
- **Fix:** Don't remove the judge. **Measure it** via A1. For each class, start in shadow mode, where the judge's verdict is recorded next to the human's while the human still answers. Promote the class once agreement clears a published threshold, then demote automatically on disagreement (A4's design).
- **Status:** research plus repo reading.

### Medium

#### M1. The handover metric is written in the wrong place, and never with gleaner off
- **What:** `mark --handover` fires only on `priest-dispatch --stage-done … --to done`, which is gleaner step 3. METRICS defines handover as the Phase 5 mark. With `gleaner=off`, R67 skips step 3, so no handover mark is written. The documented refusal ("refuses a state that is not at `phase: done`") is not implemented: `--to-artifact` is checked only for being non-empty and is never read.
- **Evidence:** `references/stage-gleaner.md:39-60`; `bin/priest-dispatch:222-229, 980-985`; `docs/METRICS.md:59`; `bin/priest-metrics:19`.
- **Why it is an issue:** "Time to handover" and "extra time after it" are the numbers that would show autonomy paying off: fewer gates should shorten time to handover. Marking handover after `phase: done` makes "extra time" come out near zero, and turning gleaner off makes it absent. Neither failure is visible. The unimplemented refusal is a guard the docs rely on ("never on priest's say-so"), and relying on a guard that doesn't exist is worse than having none.
- **Fix:** Write the handover mark when the run reaches Phase 5 or its merge gate, whether or not gleaner runs. Either implement the `phase == "done"` check, or delete the sentence.
- **Status:** re-checked.

#### M2. The lurker step hardcodes `--to ripper`
- **What:** Lurker's stage-done command is `--to ripper --next decomposition`, whatever the stage plan says.
- **Evidence:** `references/stage-lurker.md:57-61`; `bin/priest-dispatch:215-224`.
- **Why it is an issue:** Dropping ripper is the obvious way to shed the split gate on a small task (R65, A2). On exactly that path, this command records a hand-off to a stage that never runs, opens a ripper start mark that never closes, and never starts the crusher span. So the lighter, more autonomous configuration is the one with broken metrics. The references were written for the all-on default only.
- **Fix:** Derive `--to` and `--next` from the recorded stage plan (the next stage that is on, or `crusher`).
- **Status:** re-checked.

#### M3. Lurker's first command fails on most clones
- **What:** `priest-route-sources` exits 1 when `.claude/sources-manifest.json` is missing, and that refusal is deliberate. The lurker step inlines it as `--detail "$(priest-route-sources …)"` with no exit-1 handling.
- **Evidence:** `bin/priest-route-sources:50-56, 109-112`; `references/stage-lurker.md:18-26`.
- **Why it is an issue:** The manifest is optional, and most clones have none. So the first command of the default pipeline fails on the common case, and what happens next depends on how the model interprets a stderr line nobody told it about. An autonomous pipeline must not depend on the model improvising around a known error. Improvisation varies from run to run, and variation is what makes people add a human back in.
- **Fix:** Add an explicit branch: no manifest → local-only sources, with one named line in the detail.
- **Status:** re-checked.

#### M4. `release=apply` goes to every child of a split
- **What:** When Phase 0b answered "Cut a release", `Run answers: … release=apply` is appended to the task description handed to the workflow. Phase 1 runs once per child.
- **Evidence:** `skills/priest/SKILL.md:1382-1388`, and Phase 1 running per child (`:1483`, audit-only).
- **Why it is an issue:** One human answer becomes N releases: N version bumps, N tags, and the changelog split per child. These are outward-facing and hard to undo. Automation that multiplies a single approval is exactly what makes people distrust approvals, and it is the "one answer, many effects" shape the skill itself warns against in Phase 3.
- **Fix:** Hand `release=apply` only to the last child in the recorded order. Hand `release=decline` to the others.
- **Status:** re-checked for the append. That it runs per child is audit-only.

#### M5. The third hard stop has no classifier arm
- **What:** Crusher lists **three** stops that are never auto-approved: a non-empty Asked bucket, an unresolved INCONCLUSIVE AC, and an **unresolved INCONCLUSIVE generic quality check**. `lib/classify.jq` has arms for the first two and nothing for the third ("generic" does not appear). Such a stop reaches escalation only by falling through. When the loop count is over budget, the earlier `loop-budget-ack` arm routes `answer` first.
- **Evidence:** `plugins/priest-crusher/skills/priest-crusher/SKILL.md:319`; `references/phase-3-gates.md:106`; `lib/classify.jq:671-674` (AC arm), `:835-836` (loop-budget `answer`); `CLAUDE.md` invariants list only two.
- **Why it is an issue:** Pushing autonomy is safe only if the floor is enforced explicitly. Every answer arm added to raise autonomy is another arm that could catch a floor stop falling through. This one already exists: `loop-budget-ack` answers. So the more autonomous priest gets, the likelier this gap is to be hit. And because the priest side lists only two stops, a reviewer checking the invariants would not notice it missing.
- **Fix:** Add a hoisted `inconclusive-check` arm next to `inconclusive-ac`, plus a `classify.test.sh` case with loop count over budget. Add the third stop to the CLAUDE.md invariants. Do this **before** adding any new answer arms.
- **Status:** re-checked (the plugin text, the missing "generic", the arm order). The over-budget interaction has not been reproduced with a fixture.

#### M6. Clarify costs two round-trips when dispatched, and one branch pages without the question
- **What:** Crusher's clarify is a two-step router: first "answer here, or forward a comment?", then the questions. Under `/priest`, each step is a stop, an escalation, and a fresh subagent resume. On the answer-here branch the stop surfaces as `phase1-preapproval` **with no question text**.
- **Evidence:** `references/phase-1-preamble.md:222-236`; `skills/priest/SKILL.md:1600-1626`.
- **Why it is an issue:** The clarify questions are on the floor. The **router in front of them is not**, and under `/priest` it adds a full escalate-and-resume cycle, because the human already routed the task to themselves in Phase 0b. On the no-question-text branch the page can't be answered from where it arrives. That defeats the "answerable from a phone" design (§2d), which is what makes floor stops cheap in an autonomous system. (This session opened with exactly such a stop pending: `fix/pr-badges [phase1-preapproval]`.)
- **Fix:** When dispatched, skip the router (default: answer here) and write the Asked bucket into state so the questions travel with the stop.
- **Status:** re-checked.

#### M7. Suggestions are asked about twice
- **What:** With `apply_suggestions=ask`, Phase 0b asks "Apply Phase 3 suggestions?" before any exist, and Phase 3 then asks "which ones?".
- **Evidence:** `skills/priest/SKILL.md:901-904` (rule: "ask nothing the run has not produced yet"), the table row at `:975`, and `:2305-2318`.
- **Why it is an issue:** It is a touchpoint that carries almost no information. Phase 3 itself says the 0b answer "authorises the conversation, not its outcome". It also breaks the rule six lines above it. Questions with low-information answers train reflexive approval, which erodes the value of the floor stops that do need attention.
- **Fix:** Drop the 0b row. In Phase 3, go further: license suggestion classes on the ladder (e.g. auto-apply `plugin-bug` once agreement is measured) rather than asking every run.
- **Status:** re-checked.

#### M8. The checks that replace humans are correlated, and nobody has measured what they catch
- **What:** Per child, a diff goes through Phase 3 self-verify, Gate A, Phase 4 code review and security review, and Gate B, and then priest's final review. That is five or six model passes. All crusher passes run on the same model family as the implementer. On a pass-through, the split gate approves the acceptance criteria and the plan gate re-approves a plan built from them.
- **Evidence:** `plugins/priest-crusher/skills/priest-crusher/SKILL.md:510-590`; `skills/priest/SKILL.md:2094-2200`; `references/stage-ripper.md:54-57`. Research R-1, R-2, R-6.
- **Why it is an issue:** In an autonomous design these passes are **what replaces a human reviewer**, so their quality is the case for autonomy. R-1 says self-verify is the weakest of them and can make a correct result worse. R-2 says Gates A and B share blind spots with the implementer. R-6 says verifiers drift toward shallow checks. Without a catch rate per gate, there is no evidence that the stack is good enough to replace a human, and no evidence about which pass to strengthen. The pass-through double approval is a touchpoint spent on a decision already taken (see A2).
- **Fix:** Keep the independent gates, because under this goal they carry the weight. Then:
  1. Record which gate first caught each finding, which gives catch rates per gate.
  2. Run Gate B on a **different model family**, as the plan judge already does.
  3. Try replacing Phase 3 self-verify with test-only verification.
  4. Merge the pass-through approvals into one.
- **Status:** research plus repo reading. The catch rates are an open question, not a finding.

#### M9. Nothing automated checks the bundle and decomposition as they are handed on
- **What:** The lurker bundle reaches crusher and the ripper split reaches each child. Acceptance criteria are written by ripper *before* crusher's recon has explored the code, and Gates A and B then check against those criteria.
- **Evidence:** `skills/priest/SKILL.md` Phase 0c; `CLAUDE.md` ("recon defers on the task-side half"). Research R-5, R-8. HumanLayer §3.2.
- **Why it is an issue:** R-8 names phase handoffs as where information gets lost. R-5 finds verifiers do better when their criteria are grounded in explored code. HumanLayer's fix is a human at every handoff, which conflicts with the goal. Without something in its place, though, the verifiers that replace humans (M8) check against criteria that were never grounded in the code. The automated review is only as good as its specification, and R-6 finds specification is the largest single failure class (about 44%).
- **Fix (automated, not human):** Let crusher recon **amend the acceptance criteria** before Gate A. Record the diff between ripper's criteria and the amended ones in state, so the merge-gate human sees what changed. Flag an amendment that drops a criterion as a stop.
- **Status:** research plus design reading.

#### M10. Nothing measures whether a rule or skill change helps
- **What:** With the quality corpus retired, priest has no before-and-after measure for changes to its skills, its custom rules (`priest-rules`), or the plugin's prompts.
- **Evidence:** `CLAUDE.md` (retirement of USE-CASES §1–9 measurement); `docs/METRICS.md` (time and tokens only).
- **Why it is an issue:** In an autonomous system, a prompt change silently changes what gets approved without a human. The repo's changes are mostly exactly those: edits to 2,000-line skills. Without evals, each one is judged by reading it, which is the model self-report priest refuses as grounds for coverage. A1 measures *gates*; this measures the *system*. Tessl's product is exactly this piece.
- **Fix:** A small fixed task set with expected outcomes (touchpoint count, Gate B verdict, tokens, time to handover), run before and after any change to a skill or rule. Track touchpoints per task as the headline autonomy number.
- **Status:** design reading.

### Low (documentation that misleads)

Each is low on its own. As a class they matter: an autonomous system is steered by its skill text, and stale or contradictory instructions in executed files are behaviour, not just documentation.

| # | What | Evidence | Why it is an issue | Status |
|---|---|---|---|---|
| L1 | The priest skill contradicts itself on the decision log. §2e says "Log the would-be decision first, exactly as 2f requires", while §2f says "There is no would-be-decision log". CLAUDE.md Design principles still says "Log the would-be decision before escalating". `bin/priest-inquest` reads `decisions.jsonl` and exits if it is missing. | `skills/priest/SKILL.md:1941` vs `:2049`; `CLAUDE.md:469`; `bin/priest-inquest:82-86` | A model executing the skill gets opposite instructions on every escalated plan gate. **Resolve toward §2e, not §2f**: A1 needs that log back. Re-point `priest-inquest` at the restored log, or retire it. | re-checked |
| L2 | VISION V1 says "Status: **built**" and cites `bin/priest-intervene` (retired) as the mechanism, while CLAUDE.md says the third mode is withdrawn. RULES R55 is marked "**live** (V1 built)" and cites the same missing command. ROADMAP A0 is defined in terms of retired `priest-decide`. R33/R46/R47/R48 cite nonexistent `bin/priest-{decide,analyze,estimator,rework}`. R52 cites `handoff.jsonl`, which is no longer written. | `docs/VISION.md:80-83`; `docs/RULES.md:556` and `:187, 234, 283, 285, 553`; `docs/ROADMAP.md:164` | The docs that define the autonomy goal and its ladder describe a mechanism that doesn't exist, so anyone planning autonomy work starts from a false picture. | VISION, R55, A0 re-checked; others audit-only |
| L3 | FLOW Step 12e: "SHOW the payload first, on EVERY path including `always`" and "priest-send is NOT fail-open". The skill says send **silently** and "never fatal". | `docs/FLOW.md:925-938` vs `skills/priest/SKILL.md:2359-2383` | On the egress step, FLOW describes the opposite of current behaviour, and it would reassure the reader H3 is about. | re-checked |
| L4 | The Phase 0b table has no Send row, yet pre-flight emits `ask=send` and the skill says `send=ask` is asked in 0b. | `bin/priest-preflight:268`; `skills/priest/SKILL.md:960-978, 2384-2385` | A user who sets `send=ask` gets a question with no row to ask it. | fixed |
| L5 | The trigger count is stated as one, two, three and four across the docs. CLAUDE.md:15 says three; README:137 says "Three things run"; README:271 says "Exactly one thing"; VISION says "one `SessionStart` notice" and "two today"; GOALS:272, 489, 563, ROADMAP:587 and WAY-OF-WORK:30 say one or two. Four ship, and GOALS:264 says so. | as listed | The same fact stated with four different values. The invariant itself says the *set* is what matters, and README:271 is the section a new user reads to learn what runs without being typed. | fixed |
| L6 | Gleaner is described as collecting the G7 verdict and the 2i context gaps. Both inputs are permanently null. PIPELINE still shows "+ send" on gleaner. | `skills/priest-gleaner/SKILL.md:3, 29, 110`; `bin/priest-report:245-250`; `docs/PIPELINE.md:530-538` | An empty section reads as "nothing found" rather than "not collected", in the report that is the human's main oversight channel (H2). | audit-only |
| L7 | Deleted tests are described in the present tense ("`tests/prior-art.test.sh` (deleted) holds that…"). `cited-tests-exist` checks only that the marker is present. R45 is held by nothing. | `skills/priest/SKILL.md:1577-1579`; `references/stage-lurker.md:92-93` | "(deleted) holds" is self-contradictory. A skimming reader takes away "held". | fixed |
| L8 | CONTRACT §3.1's rule omits `plan-approval-exception`. Its line citations into crusher `SKILL.md` point to unrelated text. CONTRACT and DESIGN never mention R52. | `docs/CONTRACT.md:377-386` | The load-bearing interface doc misses the rule that decides the most common escalation (H4). | audit-only |
| L9 | Stage references still describe transitions that "derive task count…", record `readable:false`, and mention `decisions.jsonl`. R58 lives in RULES, while CLAUDE.md says R56–R61 live in USE-CASES. | `references/stage-ripper.md:110, 155`; `references/stage-lurker.md:65-68`; `references/stage-gleaner.md:64, 71, 81`; `docs/RULES.md:135` | Executed instructions that cost tokens and point the model at stores that don't exist. | audit-only |

---

## 6. Recommended order

The order follows the goal: first make the floor explicit, then restore the mechanism that removes touchpoints, then remove the ones that need no evidence, then earn the rest.

0. **Write the goal into VISION.md, and settle the four owner's calls** (§8.1, §8.4 step 2). Every later step's wording depends on it.
1. **Make the floor explicit before touching anything else:** M5 (the third hard-stop arm plus a test). Every later step adds automation, and this is what keeps it from reaching the floor.
2. **Fix correctness on the default path:** H1 (stage names), H2 (a report per child), M3 (no-manifest branch), M4 (one release). Each is small. H2 matters most, because the closing report is the human's oversight channel once gates are gone.
3. **Restore the ladder:** A1 (capture at every escalated gate), resolving L1 toward the log and updating L2. Nothing further up the list can be *earned* without this.
4. **Remove the touchpoints that need no evidence:**
   - H4 (narrow R52 to external or quoted bundles).
   - M6 (no router when dispatched).
   - M7 (no suggestions row in 0b).
   - A2's order question, asked only when there is a real choice.
   - H3's consent, moved to a one-time first-run question.
5. **Earn the rest on the ladder:**
   - H5 (the judge in shadow mode, then promoted per class).
   - A2 (pass-through as a cell).
   - M7's suggestion classes.
6. **Strengthen what replaces the human:**
   - M8 (catch rate per gate, a cross-family Gate B, self-verify replaced by tests).
   - M9 (recon amends the criteria).
   - M10 (evals, with touchpoints per task as the headline number).
7. **Make the metrics true:** M1 (handover mark), M2 (`--to` from the plan). Needed so time to handover can show that autonomy paid off.
8. **Doc sweep:** L2–L9 in one commit.

**Expected result after steps 1–4, with no new evidence needed:** the minimum drops from 4 to 1 for a 1-task ask (the split approval, until A2 is earned) and from 6 to 1 for a 3-task ask, plus the floor. After step 5 it reaches the floor: clarify only when genuinely ambiguous, and the merge.

## 7. Open questions

- Where do Devin, Codex, Cursor, Jules, OpenHands and Factory put gates by default? This needs their primary docs.
- What agreement threshold, and what minimum *n* per class, should promote a gate on the ladder? A4 describes the shape but no number.
- What does each verification pass catch, and at what token cost? That decides which one to strengthen as humans are removed.
- Should a multi-child split *ever* be licensable, given "a bad split fails green"? Or is it effectively floor, and should VISION say so?

---

## 8. Docs and claims review against the goal

Scope: every doc under `docs/`, plus `CLAUDE.md`, `README.md` and all `skills/*/SKILL.md`. Each doc was read for two things: does it support "as autonomous as possible", and are its factual claims true today? Items already covered in §5 are not repeated here.

**The overall result, in one sentence:** the goal is not written down anywhere, a dozen statements make above-floor touchpoints permanent, and a large layer of docs still describes the retired measurement machinery in the present tense. That third point matters most for the goal, because that machinery is the only mechanism the docs offer for earning autonomy.

### 8.1 The goal is not stated in any doc

- **What:** No doc says "as autonomous as possible". What they say instead:
  - GOALS:22: "**Own the task** … reliable and trustworthy".
  - VISION:77: "takes responsibility for the task's outcome".
  - ROADMAP:149 has a track called "buying autonomy without spending quality".
  - The closest to the goal is DESIGN:280, which calls "no human in almost all cases" something to make *measurable*. That frames it as a metric, not a goal.
- **Why it is an issue:** In this repo the docs are the design authority: a change of purpose is expected to land in VISION.md first, with a status. A goal that lives only in the owner's head gets argued case by case. Every reviewer, human or model, weighs a touchpoint against "reliable and trustworthy", and on that scale an extra human gate always looks safer. So the docs as written push the design *away* from the goal, one reasonable-looking decision at a time. This audit had to be corrected for exactly that reason.
- **Fix:** Add the goal to VISION.md as a new numbered statement, or amend V1: *priest is as autonomous as possible above the permanent floor; every other touchpoint is a cost, removable per class on measured agreement.* Give it a status (`decided, unbuilt`, since the ladder is broken; see A1). Put one line in CLAUDE.md's opening pointing to it, and one in GOALS.
- **Status:** verified (all five direction docs were read).

### 8.2 Statements that make an above-floor touchpoint permanent

Each item below is **above the floor**, but is written as unconditional ("always", "never", "no exception", "permanent"). The problem each time is the same. Under the goal, a touchpoint above the floor should be *human until licensed*. A statement that forbids the licence makes the touchpoint impossible to remove, even with perfect evidence, and it does so silently, because nobody re-reads a "never" once it's written.

| # | Statement | Where | Why it blocks the goal | Suggested wording |
|---|---|---|---|---|
| P1 | Ripper's output is "always a human gate, with no exception rule"; "the split gate has no exception" | CLAUDE.md:123 · PIPELINE:298 · SETTINGS:511 · ROADMAP:251 · `skills/priest-ripper/SKILL.md:55-58` | The single largest permanent touchpoint, and it fires on every default run (A2). PIPELINE:777 says "Revisit when there is a labelled sample", but nothing can produce labels (A1). The revisit clause can never trigger | "Human until the class (pass-through, then split) is licensed under R50" |
| P2 | R52: a seeded plan "escalates" and "can only ever *remove*" | RULES:553 · VISION:311-313 · ROADMAP:299 · CLAUDE.md:115 | A one-way rule on the default path (H4). It is written so it can never be relaxed, not even for a seeded-plan class with a good track record | "Escalates until the seeded-plan class earns its own licence", plus H4's narrowing |
| P3 | R65: priest "may never APPLY" a stage set nobody confirmed | RULES:658 · CLAUDE.md:95, 103 · WAY-OF-WORK:61 | Every run where the proposal would differ from settings costs a question, permanently | "…until the stage-proposal class is licensed" |
| P4 | R53: a scenario is "named by the human at intake, never inferred" | RULES:554 | When V3's scenarios ship, each run costs a naming question forever | Licensable per class, or settled by a setting |
| P5 | L5 / `apply_suggestions` has "no `always` value"; "an explicit human yes, per suggestion"; "the *explicit approval* half is permanent" | SETTINGS:514 · GOALS:265, 284, 396, 433, 461 · VISION:657 | A touchpoint on every run that produces suggestions (M7). It is labelled permanent in VISION's own floor table, but that is not in the owner's floor | **Owner's call:** join the floor, or become licensable per label (`plugin-bug` first) |
| P6 | Destructive-op confirmation: "escalate, always"; "No key, no prompt, no pre-answer"; "never will" | DESIGN:136 · SETTINGS:510 · CONTRACT:347 · WAY-OF-WORK:174-176 | Not in the owner's floor, nor VISION's table, but treated as permanent | **Owner's call.** It is irreversible, so it probably belongs in the floor. Then write it into VISION's table so it stops being an unlisted exception |
| P7 | An emissary "owes a gate" (R54) | RULES:555 | Every external post, when V5 ships, is a permanent touchpoint | **Owner's call:** same reasoning as P6 (outward-facing, irreversible). Floor it explicitly or make it licensable |
| P8 | An "approach-selection fold" is "never auto-answerable" | CONTRACT:365 | A separate class from the Asked bucket, but given the same permanence without being listed in the floor | Floor it explicitly, or allow a licence |
| P9 | "out of scope until the inner loop is calibrated" | DESIGN:299 · ROADMAP:653-657 | Calibration can no longer be measured (A1), so "until" means "never" | Name a measurement that still exists |
| P10 | GOALS says both "never intervenes in between … no third mode" and "There is a third mode now"; CLAUDE.md:3 and README:3 say priest "acts on a run in flight where it holds a licence (R55)" | GOALS:53-58 vs :65 · CLAUDE.md:3 · README:3 | The first sentence of both CLAUDE.md and README claims a capability that was withdrawn (CLAUDE.md:15). A reader learns priest can do something it can't | State the withdrawal, and the path back through A1 |
| P11 | `/priest-resume` confirms "including when there is one candidate"; re-asks the order "even when there is one legal order"; orphan recovery says "ask first" | `skills/priest-resume/SKILL.md:124-127, 211-212, 318-319, 486` | Questions whose answer is determined. They are pure cost, and they train reflexive approval | One candidate or one legal order: act, and print what was chosen. Orphan recovery (guarded, reversible, tested) is a licence candidate |
| P12 | `/priest-gc --prune --yes` still asks for confirmation | `skills/priest-gc/SKILL.md:25` vs `:48` | The user already confirmed by typing `--yes`. Asking again treats a typed instruction as unreliable | Treat a typed `--yes` as the confirmation |
| P13 | Lurker, with no profile configured and a task that needs external sources: "say so and stop" | `skills/priest-lurker/SKILL.md:92-94` | Stops the pipeline when it could continue with less context | Continue on local sources and record the missing profile in `gaps[]` |
| P14 | WAY-OF-WORK recommends `priest-config set ripper ask` | WAY-OF-WORK:68 | The recommended practice adds a question to every prompt | Recommend `stage_proposal=on` with ripper `on` |
| P15 | "a cron-driven or CI-driven `priest` … future work" | DESIGN:44 · GOALS:202 | The opposite problem: it plans something the floor forbids (no cron) | Mark it abandoned under the invariant |

**Items that are floor and correctly permanent** (no change needed): the merge gate and the Asked bucket / INCONCLUSIVE AC "nothing, ever" (CONTRACT:393, 421, R34); "may never flip a run to `autonomous`" (DESIGN:83).

### 8.3 False or stale factual claims

Grouped by cause. **Why these matter for the goal:** an autonomous system is steered by its docs and skill text. A model executing a skill does whatever the text says, including calling flags that no longer exist. And a human deciding whether to trust more autonomy reads the docs to learn what is enforced. Stale claims in both places make the system look more guarded than it is, which is the dangerous direction to be wrong in when removing human checks.

#### (a) The measurement layer is gone, and the docs still describe it

This is the largest cluster, and it is the one A1 depends on.

| Claim | Where | Reality | Status |
|---|---|---|---|
| `priest-shadow --stats` / `--licence` computes coverage, agreement, the Step 1 exit criterion | RULES:83 (R19), :287 (R50) · GOALS:470-473 · ROADMAP:48, 63, 566, 575 · VISION:126 · DESIGN:231, 288 · WAY-OF-WORK:103-121 · FLOW:1303 · COST:154 | The flags were removed (`bin/priest-shadow:7-8`), and `--stats` exits "unknown argument" | re-checked |
| `priest-shadow --dry-run --json` | FLOW:359, 1076 | `--dry-run` is refused | fixed |
| A3 "**BUILT**"; R0/R1/R2 "**BUILT**" | ROADMAP:106-108, 167, 173, 186 | They rest on retired `priest-rework`, `priest-void-floor`, `priest-retro` and `priest-prior-art`, and `lib/schema/retro.schema.json` is missing | re-checked (schema) |
| A4 entry "Step 1's criterion met"; Step 2 caps "need `decisions.jsonl` as state" | ROADMAP:168, 430 | The criterion can't be computed | verified |
| R45 "still the enforced behaviour … what the guard holds" | RULES:144, 176 | The guard test and `priest-prior-art` are gone. CLAUDE.md:16 says "nothing enforces it" | fixed |
| R17 (`decisions.jsonl` schema), R63 (abstain), R68 (`priest-reversal`), R69 (`priest-leakage`) | RULES:81, 654, 664, 666 | None exists, and none is marked retired | fixed |
| V4 "Built already … harvest, distil and serve"; `docs/LEDGER-PLAN.md`; `lib/findings-log.json`; "`priest-reversal` and `priest-leakage` are both in it" | VISION:153, 318-325, 683, 685 · ROADMAP:544 | All retired or missing | re-checked (LEDGER-PLAN) |
| G2 via `priest-analyze`; G6 and D12 via `decisions.jsonl`; D6b "✅ built — `bin/priest-estimator`" | GOALS:156, 160, 183, 188 | Retired, so these checks are unheld | verified |
| "Parking writes the same `decisions.jsonl` row"; `bin/priest-migrate-stores` | DESIGN:113, 276 · PIPELINE:36 | Store retired; command missing | verified |
| Four-stores table, including decisions.jsonl "Sent? yes, pseudonymised"; FLOW pinned "by `lib/schema/decisions.schema.json`" | FLOW:670, 1163-1165, 1194-1206, 1257-1259 | Retired stores described as live, and the schema file is absent | verified |
| Gleaner: "423… frozen corpus"; "Write no `decisions.jsonl` row"; "260+ values across the corpus" | `skills/priest-gleaner/SKILL.md:10, 25, 38-41, 116` | Present tense for retired stores, **in an executed skill** | fixed |
| BLIND-SPOTS R39 reproducers read `~/.claude/priest/corpus/state/*.STATE.json` | BLIND-SPOTS:35, 98, 165, 320 | Directory gone, so these reproducers can't run (the `classify.test.sh` ones still do) | verified |
| README: "Every escalation logs what `priest` _would_ have decided" | README:184, 267 | Nothing logs this now. This is the capture A1 wants back | verified |

**Why this cluster is worse than ordinary staleness:** it tells the reader the autonomy ladder is working ("coverage grows from measured agreement", "BUILT", "enforced"). Anyone deciding whether to remove a human touchpoint would conclude the evidence exists and just hasn't cleared the bar yet. In fact there is no instrument, so the bar can't be measured. It hides A1.

#### (b) Egress: several docs say nothing is sent

This is the documentation half of H3.

| Claim | Where | Reality | Status |
|---|---|---|---|
| "no default endpoint, no bundled token" | README:167 | The registry ships both | fixed |
| "It never calls `priest-send`; egress stays a command a human runs"; "a **command a human runs**" | README:278 · METRICS:110-111 | The `/priest` closing step runs it silently by default | fixed (README). METRICS:110-111 unchanged |
| "cannot send telemetry… neither exists any more" | `skills/priest-settings/SKILL.md:129-130` | False: `send` and `telemetry_*` exist, and `priest-send` calls curl | fixed |
| "nothing in this repo opens a socket"; "the `send` setting is retired"; "then send it"; "send is anonymous… Use `--dry-run`" | `skills/priest-gleaner/SKILL.md:3, 53-55, 120-129, 132` | Contradicts itself. The report is **never** sent (`priest-send:36-37`), and `priest-report --dry-run` is refused | fixed |
| gleaner egress "`priest-send` only" / "**may** reach `priest-send`" | PIPELINE:301, 803, 814 | The report is never sent | verified |
| "transmitted only by `priest-send --errors`" | FLOW:1211 | `--errors` is refused | fixed |
| `telemetry_token` ships a default *and* is in `PRIEST_SECRET_KEYS` | `bin/priest-config` · SETTINGS:84 | The same value is treated as both public and secret | verified |

**Why it matters:** these docs contradict each other in both directions. Some say nothing is sent; one says the report may be sent. The truth is metrics are sent silently by default and the report never is. A user can't learn the real behaviour from the docs, which is the minimum an autonomous sender owes them.

#### (c) Commands and flags in executed text that don't work

The same class as H1: text a model follows verbatim.

| Claim | Where | Reality | Status |
|---|---|---|---|
| Stages named `priest-lurker`, `priest-ripper`, `priest-gleaner` | `skills/priest-settings/SKILL.md:78` | Registry names are `lurker`, `ripper`, `gleaner`. A model running `priest-config set priest-lurker off` from this text gets "unknown key" | fixed. The same stage-key bug was also fixed at `docs/SETTINGS.md:735`, `skills/priest/SKILL.md:495/504`, `docs/RULES.md:662`, `skills/priest/references/stage-gleaner.md:79` and `tests/report.test.sh` (commits `8988b34` and `7c20a65`), and in the doc-fix sweep at `docs/WAY-OF-WORK.md:50`, the `tests/report.test.sh:408` comment and the `skills/priest/SKILL.md:495` preflight sample (now matching `bin/priest-preflight`: no space after the commas) |
| A `findings` setting: "`on` creates the log…" | SETTINGS:518-527 | `priest-config get findings` returns "unknown key". `cfg_findings_apply` (`bin/priest-config:198`) is dead code that depends on missing `lib/findings-log.json` | fixed |
| `promotion_max_disagreement` "documented in SETTINGS"; "Four numeric thresholds — … sample floor, promotion tolerance, rework file cap"; "**Which adapter** the run is driven through" | RULES:308 · SETTINGS:450, 454 | Those keys don't exist, and the adapter layer is gone | fixed |
| README: `gleaner` off means "no issue report" | README:64 | R67: `report.json` is always written. Off only skips the wrap-and-send | fixed |
| README: `--stale-sec` (default 600) … "every row records the age" | README:170 | The crash window is the `crash_stale_sec` setting, and `--stale-sec` means clock lag in `priest-progress`. No rows are written | fixed |
| "`bin/priest-report` (its only caller) is retired" | CONTRACT:88 | `bin/priest-report` exists and calls it | fixed |

**Checked and fine:** every other flag in the six stage skills; SETTINGS' 37 config keys and 3 policy keys match the registries exactly; CLAUDE.md's `priest_state_path` and `priest_run_root` recounts; `tests/leak-counts.test.sh` (19/19); the README install flags; five PITFALLS reproducers still reproduce.

#### (d) Other drift

| Claim | Where | Reality | Why it matters | Status |
|---|---|---|---|---|
| V5 lurker "Off by default" | VISION:343-346 | Default is `on` (`bin/priest-config:86`) | The vision doc misstates the default that drives H4 | fixed |
| "**Four** of the ten" statements carry `decided, unbuilt` | VISION:55-57 | V10 is built (VISION:534), so it's three | Status counts are what VISION exists to keep honest | fixed |
| V1 "`decided, unbuilt` — nothing in `bin/` implements it" vs "a third mode now" | GOALS:41, 94-99 vs :65 | Contradicts itself (the true state is withdrawn) | — | verified |
| "executes exactly one plugin script" | GOALS:243 | `priest-shadow:28-33` says it executes none | — | fixed |
| `priest-shadow:229,280` line refs | ROADMAP:205 | The file has 254 lines | — | fixed |
| "eight survive"; "`priest` never runs unless a human invoked it" | ROADMAP:648-649 | L8 was lifted | — | fixed |
| "47 commands, 107 test files" | WAY-OF-WORK:14 | The doc's own commands give 34 and 99 | A figure published next to a command that contradicts it | fixed |
| CLAUDE.md's relocation recount lists gc, report, paths | CLAUDE.md:271 | The published command also finds `bin/priest-pending` (1) | That paragraph exists to keep a count honest, and the count is off by one | fixed |
| R51 `$PRIEST_CI_JQ` "in `lib/priest-lib.sh`" | RULES:288 | Defined in `lib/priest-schema.sh:166`, and used nowhere | The "cite the file that holds the symbol" error CLAUDE.md warns about | fixed |
| "Nothing else writes marks automatically" | METRICS:102 vs :275 | `hooks/priest-metrics-mark.sh` does | — | fixed |
| FLOW lists "no architect verdict" as vision-only | FLOW:36-37 | V6 is built | — | fixed |
| FLOW: rung 19 predicate `quality.flaky == true` | FLOW ladder vs `lib/classify.jq:829` | The code also requires `$phase == "handover"` | FLOW's copy of the classifier (nothing binds it) has drifted. It is correct only when read with its prose note | verified |
| FLOW: rung 13 "ena is none of the five contract values" | vs `classify.jq:741` (`$ena != "user-approval"`) | Equivalent only because earlier rungs catch the rest | — | verified |
| FLOW route table: `docs-ask` / `release-ask` "a standing answer exists" | vs classifier (fires only when `.run_answers == null`) | Table omits the condition the ladder shows | — | verified |
| LESSONS / PROCESS-RULES present tense for retired `priest-prior-art`; LESSONS trigger keyed on retired `priest-analyze`; LESSONS "122,499 bytes, 381 B headroom" | LESSONS:43, 92, 122 · PROCESS-RULES:118 | Retired; can't match; now 122,559 bytes / 321 B | Harvest files are supposed to leave when a rule stops matching. These stayed | verified |

### 8.4 What to do with §8

1. **Write the goal down** (8.1). This comes first, because it decides the wording of everything else.
2. **Owner's calls:** P5 (suggestions), P6 (destructive ops), P7 (emissary posts), P8 (approach fold). For each, either add it to VISION's floor table or make it licensable. Right now each is permanent without being listed, which is the one state that is wrong either way.
3. **Rewrite P1–P4, P9 and P10 from "never" to "until licensed"** in the same commit as A1's capture. The new wording is only true once the ladder has an instrument.
4. **Fix the executed text now:** 8.3(c) and the gleaner and settings skill lines in 8.3(a) and (b). Models follow these literally.
5. **Sweep the rest** in one commit: mark the measurement layer retired (8.3a), unify the egress story (8.3b), and fix the drift (8.3d).
