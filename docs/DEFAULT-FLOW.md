# The default flow, at a glance

What `/priest <task>` does with every stage at its default (`on`). One box per
stage; **orange boxes are where a human acts**. This is a picture, not an
authority — the logic, predicates and rules live in [`FLOW.md`](FLOW.md),
[`DESIGN.md`](DESIGN.md), [`RULES.md`](RULES.md) and `lib/classify.jq`.

```mermaid
flowchart TD
    classDef stage fill:#e8f0fe,stroke:#4a6fd6,color:#111
    classDef human fill:#fde2c8,stroke:#d9822b,color:#111,font-weight:bold
    classDef end1 fill:#dff5e1,stroke:#3a9d4a,color:#111

    T(["/priest &lt;task&gt;"]) --> P0

    P0["⓪ SET-UP<br/>pre-flight checks, then ONE prompt:<br/>which stages to run, per-run settings"]:::human

    P0 --> L["① priest-lurker · GATHER CONTEXT<br/>reads repo history, earlier runs, Slack/Jira…<br/>read-only → context bundle"]:::stage

    L --> R["② priest-ripper · SIZE &amp; SPLIT<br/>one task (pass-through) or several child tasks,<br/>each with acceptance criteria + dependencies"]:::stage

    R --> RG{{"👤 SPLIT GATE<br/>approve the split + pick the run order"}}:::human

    RG --> C

    subgraph C["③ priest-crusher · one run per child task, in the chosen order"]
        direction TB
        C1["Phase 1 · DEFINE<br/>clarifying questions + plan"]:::stage
        C1G{{"👤 PLAN GATE<br/>priest escalates it to you when the lurker seeded the run"}}:::human
        C2["Phase 2 · EXECUTE<br/>implement in a worktree"]:::stage
        C3["Phase 3 · VERIFY<br/>Gate A completeness · Gate B adversarial"]:::stage
        C4["Phase 4 · REVIEW<br/>code / security / QA passes"]:::stage
        C5["Phase 5 · HANDOVER<br/>commit + PR body"]:::stage
        C5G{{"👤 MERGE GATE<br/>always human, priest never approves it"}}:::human
        C1 --> C1G --> C2 --> C3 --> C4 --> C5 --> C5G
    end

    C --> G["④ priest-gleaner · COLLECT FINDINGS<br/>follow-ups, deferred issues, assumptions<br/>→ issue report"]:::stage

    G --> D(["📋 priest's final report"]):::end1
```

## Reading it

- **①, ② and ④ are stages** — bounded producers that run to completion and hand
  on an artifact. Each is a key: `priest-config set lurker off` (or `ripper`,
  `gleaner`) removes that box.
- **③ is the workflow** — gated, and priest stands at its stops, answering what
  policy allows and escalating the rest.
- **The split gate and the merge gate are always yours.** The plan gate is too
  whenever the lurker ran first (**R52**), which is the default.
