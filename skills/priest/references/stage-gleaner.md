# priest-gleaner — running the stage

Stage 3 of the dispatched pipeline, after the handover. The main protocol, `../SKILL.md` Phase 0c, sends you here **before summoning `priest-gleaner`**, and only when the stage set says it runs.

### priest-gleaner — if the issues a finished run recorded are wanted

**Emit `summoning priest-gleaner` before the spawn** —

```bash
bin/priest-dispatch --stage-start gleaner --detail "over the finished run <branch>"
```

— **and the recorded outcome after step 3**, which step 3's own command prints.
The report itself is floor output, not an event.

At `normal`, the outcome line expands into the report's per-category counts, read
out of the validated report.

Stage 3, and the only one that runs **after** the work rather than before it. Its
deterministic half is `bin/priest-report`, which extracts every issue and insight
one run recorded as **one row per item** — the thing the run envelope could not
carry, because `followups: 12` tells a reader how many issues a run produced and
nothing about what any of them said.

1. `bin/priest-report --repo <clone> --run <branch> --out "$(priest-dispatch --path <id> --repo <clone> --artifact report)"`
   — one row per finding, validated against `lib/schema/report.schema.json` on the
   way out. **Pass `--bundle "$(priest-dispatch --path <id> --repo <clone> --artifact bundle)"` when
   `priest-lurker` ran.** The 2i context gaps are the one part of this report whose
   evidence lives outside the run, and without the bundle the report can only say
   that it could not see it. It cross-checks by count and never by matching gap
   text against finding text — two prose lists fuzzily matched would be a
   measurement priest invented rather than read. `--out` took whatever the caller chose before the dispatch store
   existed, so a report survived only as long as whoever ran it remembered where
   it went. **Step 1 is unconditional (R67)** — see below.
2. **Spawn a subagent** (per *Every stage runs in a subagent* in `../SKILL.md` Phase 0c) that invokes
   `skill:priest-gleaner` to wrap and send it, if the user wants it sent.
3. Record the outcome and close the run's transition — **one command**:

   ```bash
   bin/priest-dispatch --stage-done <id> --repo <clone> \
     --stage gleaner=ok:<report> --to done --to-artifact <STATE.json> --run <branch>
   ```

   **It prints the `gleaner ok` event line. Do not retype it.**

   `--to-artifact` is needed here and nowhere else: the crusher→done row carries
   the run's own `STATE.json`, which is not the artifact this stage produced.

   This is the third and last transition, and the only one whose artifact belongs
   to the plugin — so it is **read**, never written to, exactly as everywhere else.
   The command refuses a state that is not at `phase: "done"` rather than
   recording a run as finished on priest's say-so; a run that stalled short of it
   leaves no terminal row, which is the honest record of a run that did not
   terminate.

**Step 1 runs on every dispatched run; the `priest-gleaner` key governs steps 2 and 3
only (R67).** So read the key in Phase 0b like the other two — `on` (the default)
runs the stage at Phase 3 without asking, `ask` puts it in the one prompt, `off`
skips it — and read `off` as *do not wrap and send*, never as *do not record*.
With the key `off`, run step 1, record the artifact against the dispatch, and
spawn nothing. Whether the report is **sent** is the `send` key, not this one.

The asymmetry is not a carve-out for a favourite stage. It is what the two halves
cost: step 1 writes a gitignored file that no `decisions.jsonl` row and no route
depends on, so turning it off buys a person nothing and costs every later reader
the only durable record of what the run found. Steps 2 and 3 spawn an agent and
offer an outbound send, which is a thing a person can reasonably decline. `priest-lurker`
and `priest-ripper` have no such split — both halves of each are the work — which is why
`off` still means *skip entirely* for them.

It writes no `decisions.jsonl` row and nothing may route on it, so it grants no
authority and needs no gate — which is why `on` is a safe value here in a way it
would not be for a gated stage.

**This section is the whole reason the key works.** `SKILL.md` is the only reader
of the three stage keys — nothing in `bin/` or `lib/` consults them at run time —
so while this section did not exist, `priest-config set gleaner on` succeeded,
changed nothing, and reported success. A key nobody reads is worse than a missing
one.

Neither `priest-lurker` nor `priest-ripper` writes a `decisions.jsonl` row, and neither does
this — the defaults flipping to `on` changed nothing about that. A stage decides
nothing in a human's place, and rows that were never decisions would inflate the denominator
of every agreement rate priest publishes — including `ROADMAP` Step 1's exit
criterion, which would then be met by arithmetic rather than by judgment.
