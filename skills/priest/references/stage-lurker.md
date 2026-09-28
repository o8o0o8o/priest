# priest-lurker — running the stage

Stage 1 of the dispatched pipeline. The main protocol, `../SKILL.md` Phase 0c, sends you here **before summoning `priest-lurker`**, and only when the stage set says it runs.

### priest-lurker — if context is wanted

**After the outcome line, the value question follows** (`../SKILL.md`, *The value question*): the bundle's `value_draft` is its default. It is the one follow-up this stage adds to the main thread.

**Emit `summoning priest-lurker` before the spawn, and the recorded outcome after
step 4.** Those two lines are this stage's entire appearance in the main thread
— see *The transcript contract*. Both are returned to you by a subagent step:
this stage is three spawns, one outstanding at a time — the `lurker-start` step,
the stage itself, and the `lurker-finish` step — and you run none of the
commands below.

The main thread's allowed actions here are Agent calls, AskUserQuestion and event
lines, as everywhere (*Priest's own plumbing runs in subagent steps* in
`../SKILL.md`).

At `normal`, the outcome line expands into the bundle's source list and its
`found` and `inferred` counts — read out of the validated bundle, never out of
the subagent's report.

**Step 1: Priest routes sources based on task.**

Priest inspects the task and routes it to relevant sources — repos, boards, and docs.
The routing is deterministic and policy-driven, living in
`.claude/sources-manifest.json`.

<!-- subagent-step:begin lurker-start returns=one-summary-line -->
*Subagent step `lurker-start`.* Handed: the dispatch id, the clone, the task
verbatim, and any record or answers the previous gate left for it (the Phase 0b
answers, when this is the first step after the prompt), which it runs first. Then:

```bash
err="$(mktemp)"
if ! detail="$(bin/priest-route-sources "<task>" --quiet 2>"$err")"; then
  if grep -q 'manifest not found' "$err"; then
    detail="sources: local-only (no sources manifest in this clone)"
  else
    cat "$err" >&2; rm -f "$err"; exit 1
  fi
fi
rm -f "$err"
bin/priest-dispatch --stage-start lurker --detail "$detail"
```

In a clone with no `.claude/sources-manifest.json` the router refuses — non-zero
exit, empty stdout — rather than answer with priest's own sources, so the step
names local-only sources instead of handing `--detail` an empty string. Any other
router failure (a malformed manifest, a routing error) is not a missing manifest:
the step prints the router's own error and stops rather than claim local-only.

then `bin/priest-context --profiles --quiet` (step 2.1 below). It returns **one
summary line**: the `summoning priest-lurker` line `--stage-start` printed,
verbatim. The profile line and the routed sources and primary profile follow as
its **hand-on payload**, which you hand to the stage and do not print.
<!-- subagent-step:end -->

`priest-route-sources` returns which sources are relevant (`main-repo`,
`feedback-issues`, etc.), why (`pattern_matched`), and which profile they belong
to (`primary_profile`). Routing happens in order — first pattern to match wins.

`--quiet` prints those three facts on **one** line, and `--stage-start` wraps
that line into the `summoning priest-lurker` event — so the routing a human reads
is the routing the command computed, with nothing retyped between the two. That
is §2i enforced by construction rather than by a rule: it reaches the transcript
through `$(…)` and never through your keyboard.

**It prints the event, the step returns it, and you emit it exactly as returned.
Do not also write one.**

**Step 2: Spawn priest-lurker with the routed sources.**

1. The profile listing, run by `lurker-start` — ensure the profile is available.
   One line; the eight-line block that explains how to *create* a profile is for
   a human who ran it to find out, not for this step.
2. **Spawn a subagent** (per *Every stage runs in a subagent* in `../SKILL.md` Phase 0c) that
   invokes `skill:priest-lurker --sources <routed-sources> --profile <primary-profile>`,
   telling it where to write: `priest-dispatch`'s bundle artifact path, which the
   stage resolves itself with the dispatch id and clone you hand it. It is the
   only one an attach can find. The bundle used to go to either of two places
   `skills/priest-lurker/SKILL.md` offered, which is why nothing could locate it.

   Have it report the bundle path and nothing else. Its prose is not an input —
   step 3 validates the file, and a bundle the agent describes as complete but
   which fails validation is an `invalid` bundle, not a disagreement to settle.

   Steps 3 and 4 are one subagent step, spawned after the stage's notification:

   <!-- subagent-step:begin lurker-finish returns=one-summary-line -->
   *Subagent step `lurker-finish`.* Handed: the dispatch id, the clone, the
   profile name, and the branch when there is one.
3. `bin/priest-context --validate <bundle> --require-profile <name>`, resolving
   `<bundle>` from the dispatch's artifact path — never from the stage's report.
   Exit 3 is a profile mismatch — re-gather, never override.
4. Record the outcome, close the transition and emit the event — **one command**:

   ```bash
   bin/priest-dispatch --stage-done <id> --repo <clone> \
     --stage lurker=ok:<bundle> --to next --run <branch>
   ```

   It returns **one summary line**: the `lurker ok` (or `invalid` / `failed`)
   line `--stage-done` printed, verbatim; at `normal`, the bundle's source list
   and counts as its **hand-on payload** (the expanded stage outcome, printed
   verbatim).
   <!-- subagent-step:end -->

   The status is `lurker=ok:<bundle>` — or `lurker=invalid:<bundle>`,
   `lurker=skipped`, `lurker=failed`. An `invalid` bundle recorded as such is a
   state an attach can see; a missing entry is indistinguishable from a stage
   that never ran. Pass `--to next` even when the bundle is `invalid`: the
   transition still happened, and the next step is read off the recorded stage
   plan — `priest-ripper`, or the workflow when the plan turned ripper `off`, so
   no ripper span is opened on a run that never runs it. Naming ripper as the
   destination on such a run is refused.

   **It prints the `lurker ok` event line, the step returns it, and you emit it as
   returned. Do not retype it.** The counts in it
   are read out of the bundle by the command, which is the whole reason this is
   one command and not three — see *The transcript contract* in `../SKILL.md`.

   With ripper on, `--to next` also prints the path priest-ripper writes to, so
   asking for it is not a second block.

**Step 3: Use the context.**

The bundle goes to `priest-ripper` as its input, and its **path** is named in the Phase 1
handover so the workflow's own reconnaissance can read it instead of re-reading
the same ticket. It is **never transmitted**, is never committed, and
its `inferred` findings are not passed on as fact — the workflow is told to carry
those as assumptions.

**Handing it over makes the run seeded when any finding is external, and that
costs the plan gate.** `priest-dispatch --record … --stage lurker=ok:<bundle>`
records the flag and the findings that set it. Under **R52**, a plan whose input
priest supplied is a plan priest may not judge: §2e escalates it. Pay that; do not quietly withhold the bundle to keep the authority,
which would trade the run's context for priest's own convenience.

**R45 is untouched, because its subject is different.** What earlier *runs*
recorded reaches a run through the plugin's own Phase 1 or through the user —
never through this handover, and `tests/prior-art.test.sh` (deleted) sweeps this file to
hold that. A priest-lurker bundle is a different artifact with its own provenance
discipline; conflating the two would spend R45's guard on something it was not
built for.
