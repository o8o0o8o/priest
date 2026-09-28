# priest-gleaner — running the stage

Stage 3 of the dispatched pipeline, after the handover. The main protocol, `../SKILL.md` Phase 0c, sends you here **before summoning `priest-gleaner`**, and only when the stage set says it runs.

### priest-gleaner — if the issues a finished run recorded are wanted

**Emit `summoning priest-gleaner` before the spawn, and the recorded outcome after
step 3.** Both are returned to you by subagent steps, one outstanding at a time —
`gleaner-start`, the stage itself, then `gleaner-finish` — and you run none of the
commands below (*Priest's own plumbing runs in subagent steps* in `../SKILL.md`).
The report itself is floor output, not an event.

<!-- subagent-step:begin gleaner-start returns=one-summary-line -->
*Subagent step `gleaner-start`.* Handed: the dispatch id, the clone, the branch,
whether `priest-lurker` ran, and any record the previous gate left for it, which it
runs first. It runs step 1 below — unconditionally (R67) — as
`bin/priest-report --repo <clone> --run <branch> --out <the report path>
--value-record <the dispatch record>`, with `--bundle <the bundle path>` when
`priest-lurker` ran — the record from `bin/priest-dispatch --path <id> --repo <clone>`,
the other paths from the dispatch's artifact paths. `--value-record` puts the
recorded value statement in the report, so the verdict at this point is
`not-assessable`. **When the dispatch is a split** — its record carries
`children` — it runs `bin/priest-report --dispatch <id> --repo <clone> --out <the
report path>` instead (plus `--bundle` as above), which writes ONE report over
every child, each row naming its child and branch, and carries no value verdict,
which describes one run; then:

```bash
bin/priest-dispatch --stage-start gleaner --detail "over the finished run <branch>"
```

It returns **one summary line**: the `summoning priest-gleaner` line, verbatim —
or, with the key `off`, the line printed by the command that closes the
transition in the stage's place (below) and no summoning. The report
path follows as its **hand-on payload**, for the next step.
<!-- subagent-step:end -->

At `normal`, the outcome line expands into the report's per-category counts, read
out of the validated report.

Stage 3, and the only one that runs **after** the work rather than before it. Its
deterministic half is `bin/priest-report`, which extracts every issue and insight
one run recorded as **one row per item** — the thing the run envelope could not
carry, because `followups: 12` tells a reader how many issues a run produced and
nothing about what any of them said.

1. `priest-report` over the run, written to the dispatch's `report` artifact path —
   run by `gleaner-start`, whose region above is where the command lives — one row per finding, validated against `lib/schema/report.schema.json` on the
   way out. **The step passes the dispatch's `bundle` artifact path as `--bundle`
   when `priest-lurker` ran.** The 2i context gaps are the one part of this report whose
   evidence lives outside the run, and without the bundle the report can only say
   that it could not see it. It cross-checks by count and never by matching gap
   text against finding text — two prose lists fuzzily matched would be a
   measurement priest invented rather than read. `--out` took whatever the caller chose before the dispatch store
   existed, so a report survived only as long as whoever ran it remembered where
   it went. **Step 1 is unconditional (R67)** — see below.
2. **Spawn a subagent** (per *Every stage runs in a subagent* in `../SKILL.md` Phase 0c) that invokes
   `skill:priest-gleaner` to wrap it. Hand it the dispatch record path as well as
   the report path: its value-verdict step re-runs the same command with
   `--value-record <the dispatch record> --value-verdict <its verdict file>`, and
   `--out` validates the verdict on the way out. Without both flags the verdict
   never reaches the pipeline's report. The report stays on disk; nothing sends it.
3. Record the outcome and close the run's transition — **one command**, run by a
   subagent step after the stage's notification:

   <!-- subagent-step:begin gleaner-finish returns=one-summary-line -->
   *Subagent step `gleaner-finish`.* Handed: the dispatch id, the clone, the
   branch and the run's `STATE.json` path. Runs:

   ```bash
   bin/priest-dispatch --stage-done <id> --repo <clone> \
     --stage gleaner=ok:<report> --to done --to-artifact <STATE.json> --run <branch>
   ```

   and returns **one summary line**: the `gleaner ok` line it printed, verbatim.
   <!-- subagent-step:end -->

   **It prints the `gleaner ok` event line, the step returns it, and you emit it as
   returned. Do not retype it.**

   `--to-artifact` is needed on this transition and no other: the crusher→done row carries
   the run's own `STATE.json`, which is not the artifact this stage produced.

   This is the third and last transition, and the only one whose artifact belongs
   to the plugin — so it is **read**, never written to, exactly as everywhere else.

**Step 1 runs on every dispatched run; the `gleaner` key governs steps 2 and 3
only (R67).** So read the key in Phase 0b like the other two — `on` (the default)
runs the stage at Phase 3 without asking, `ask` puts it in the one prompt, `off`
skips it — and read `off` as *do not wrap*, never as *do not record*.
With the key `off`, run step 1, then close the transition exactly as step 3
does — `bin/priest-dispatch --stage-done <id> --repo <clone> --stage
gleaner=ok:<report> --to done --to-artifact <STATE.json> --run <branch>` — in
`gleaner-start`, and spawn nothing. That is what writes the handover mark, so a
dispatch with the key `off` still has exactly one. No key sends the report: `send` governs metrics spans only.

The asymmetry is not a carve-out for a favourite stage. It is what the two halves
cost: step 1 writes a gitignored file that no `decisions.jsonl` row and no route
depends on, so turning it off buys a person nothing and costs every later reader
the only durable record of what the run found. Steps 2 and 3 are different: step 2
spends a whole agent only to present a report that is already on disk, and step 3
closes the dispatch's crusher→done transition, which is also where
`priest-dispatch` writes the handover mark. So declining them saves an agent's
tokens and time, and `gleaner-start` closes the transition in step 3's place, so
the handover mark is kept either way. `priest-lurker`
and `priest-ripper` have no such split — both halves of each are the work — which is why
`off` still means *skip entirely* for them.

It writes no `decisions.jsonl` row and nothing may route on it, so it grants no
authority and needs no gate — which is why `on` is a safe value here in a way it
would not be for a gated stage.

**This section is the whole reason the key works.** `SKILL.md` is the only reader
of the three stage keys — nothing in `bin/` or `lib/` consults them at run time —
so while this section did not exist, setting `gleaner` to `on` succeeded,
changed nothing, and reported success. A key nobody reads is worse than a missing
one.

Neither `priest-lurker` nor `priest-ripper` writes a `decisions.jsonl` row, and neither does
this — the defaults flipping to `on` changed nothing about that. A stage decides
nothing in a human's place, and rows that were never decisions would inflate the denominator
of every agreement rate priest publishes — including `ROADMAP` Step 1's exit
criterion, which would then be met by arithmetic rather than by judgment.
