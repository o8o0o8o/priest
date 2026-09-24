# priest-lurker — running the stage

Stage 1 of the dispatched pipeline. The main protocol, `../SKILL.md` Phase 0c, sends you here **before summoning `priest-lurker`**, and only when the stage set says it runs.

### priest-lurker — if context is wanted

**Emit `summoning priest-lurker` before the spawn, and the recorded outcome after
step 4.** Those two lines are this stage's entire appearance in the main thread
— see *The transcript contract*.

At `normal`, the outcome line expands into the bundle's source list and its
`found` and `inferred` counts — read out of the validated bundle, never out of
the subagent's report.

**Step 1: Priest routes sources based on task.**

Priest inspects the task and routes it to relevant sources — repos, boards, and docs.
The routing is deterministic and policy-driven, living in
`.claude/sources-manifest.json`.

```bash
bin/priest-dispatch --stage-start lurker \
  --detail "$(bin/priest-route-sources "<task>" --quiet)"
```

`priest-route-sources` returns which sources are relevant (`main-repo`,
`feedback-issues`, etc.), why (`pattern_matched`), and which profile they belong
to (`primary_profile`). Routing happens in order — first pattern to match wins.

`--quiet` prints those three facts on **one** line, and `--stage-start` wraps
that line into the `summoning priest-lurker` event — so the routing a human reads
is the routing the command computed, with nothing retyped between the two. That
is §2i enforced by construction rather than by a rule: it reaches the transcript
through `$(…)` and never through your keyboard.

**It prints the event. Do not also write one.**

**Step 2: Invoke priest-lurker with the routed sources.**

1. `bin/priest-context --profiles --quiet` — ensure the profile is available.
   One line; the eight-line block that explains how to *create* a profile is for
   a human who ran it to find out, not for this step.
2. **Spawn a subagent** (per *Every stage runs in a subagent* in `../SKILL.md` Phase 0c) that
   invokes `skill:priest-lurker --sources <routed-sources> --profile <primary-profile>`,
   telling it where to write:
   `bin/priest-dispatch --path <id> --repo <clone> --artifact bundle` is the path, and it is the
   only one an attach can find. The bundle used to go to either of two places
   `skills/priest-lurker/SKILL.md` offered, which is why nothing could locate it.

   Have it report the bundle path and nothing else. Its prose is not an input —
   step 3 validates the file, and a bundle the agent describes as complete but
   which fails `--validate` is an `invalid` bundle, not a disagreement to settle.
3. `bin/priest-context --validate <bundle> --require-profile <name>`.
   Exit 3 is a profile mismatch — re-gather, never override.
4. Record the outcome, close the transition and emit the event — **one command**:

   ```bash
   bin/priest-dispatch --stage-done <id> --repo <clone> \
     --stage lurker=ok:<bundle> --to ripper --next decomposition --run <branch>
   ```

   The status is `lurker=ok:<bundle>` — or `lurker=invalid:<bundle>`,
   `lurker=skipped`, `lurker=failed`. An `invalid` bundle recorded as such is a
   state an attach can see; a missing entry is indistinguishable from a stage
   that never ran. Pass `--to ripper` even when the bundle is `invalid` — a
   transition that handed on an unreadable artifact is exactly the event the
   corpus exists to capture, and it records `readable: false` rather than
   refusing.

   **It prints the `lurker ok` event line. Do not retype it.** The counts in it
   are read out of the bundle by the command, which is the whole reason this is
   one command and not three — see *The transcript contract* in `../SKILL.md`.

   `--next decomposition` prints the path priest-ripper writes to, so asking for
   it is not a second block.

**Step 3: Use the context.**

The bundle goes to `priest-ripper` as its input, and its **path** is named in the Phase 1
handover so the workflow's own reconnaissance can read it instead of re-reading
the same ticket. It is **never transmitted**, is never committed, and
its `inferred` findings are not passed on as fact — the workflow is told to carry
those as assumptions.

**Handing it over makes the run seeded, and that costs the plan gate.** Under
**R52**, a plan whose input priest supplied is a plan priest may not judge: §2e
escalates it. Pay that; do not quietly withhold the bundle to keep the authority,
which would trade the run's context for priest's own convenience.

**R45 is untouched, because its subject is different.** What earlier *runs*
recorded reaches a run through the plugin's own Phase 1 or through the user —
never through this handover, and `tests/prior-art.test.sh` (deleted) sweeps this file to
hold that. A priest-lurker bundle is a different artifact with its own provenance
discipline; conflating the two would spend R45's guard on something it was not
built for.
