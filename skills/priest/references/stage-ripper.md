# priest-ripper — running the stage

Stage 2 of the dispatched pipeline. The main protocol, `../SKILL.md` Phase 0c, sends you here **before summoning `priest-ripper`**, and only when the stage set says it runs. Its output is always a human gate.

### priest-ripper — sizing the task, and splitting it if it needs it

**Emit `summoning priest-ripper` before the spawn, and the recorded outcome after
step 5.** Both are returned to you by subagent steps. This stage is four spawns,
one outstanding at a time — `ripper-start`, the stage itself, `ripper-gate`, and
after the human has answered, `ripper-finish` — and you run none of the commands
below (*Priest's own plumbing runs in subagent steps* in `../SKILL.md`).

<!-- subagent-step:begin ripper-start returns=one-summary-line -->
*Subagent step `ripper-start`.* Handed: the dispatch id, the clone, and any record
or answers the previous gate left for it, which it runs first. Runs:

```bash
bin/priest-dispatch --stage-start ripper --detail "handed the task verbatim plus the validated bundle"
```

and returns **one summary line**: the `summoning priest-ripper` line, verbatim.
With `priest-lurker` off, the decomposition path — `bin/priest-dispatch --path <id>
--repo <clone> --artifact decomposition` — follows as its **hand-on payload**, for the stage.
<!-- subagent-step:end -->

The split itself is not an event: it goes to the human as the gate at step 3,
which is floor output and shown at every verbosity level.

At `normal`, the outcome line expands into the size verdict and the reason it
rests on — and **not** into the task table. The gate at step 3 already prints
that verbatim at every level, so expanding it here would put two copies of the
split in front of the human, and the gate's copy is the one they answer.

Ripper runs on **every** dispatched task now, not only on ones already judged too
big, so its first job is to decide whether this one needs splitting at all.

1. **Spawn a subagent** (per *Every stage runs in a subagent* in `../SKILL.md` Phase 0c) that invokes
   `skill:priest-ripper` with the task verbatim, and the bundle if there is one,
   writing to the decomposition path — which `--next decomposition` already
   printed when priest-lurker finished, so there is nothing to ask for here. With
   priest-lurker off, `ripper-start`'s payload is where it comes from. The
   split it produces is an artifact, not an answer — the gate at step 3 is yours
   and comes after the file is on disk, so nothing about the subagent boundary
   moves that decision. Before
   the dispatch store existed, a decomposition had no prescribed location at all
   — the skill said "your output is a JSON file" and `--check` took whatever you
   handed it, so an interrupted session lost the split entirely.
2. **The gate is prepared by a subagent step**, spawned after the stage's
   notification:

   <!-- subagent-step:begin ripper-gate returns=one-summary-line -->
   *Subagent step `ripper-gate`.* Handed: the decomposition path, and the bundle
   path when there is one. Runs `bin/priest-decompose --gate <decomposition> [--bundle <bundle>]`,
   bare. It returns **one summary line** — the size verdict and its exit, verbatim
   — and, as its **floor payload** between `--- payload ---` and `--- end payload ---`,
   everything step 3 puts in front of the human, exactly as the command printed it.
   A step whose payload is missing or malformed means the gate is not asked: hand
   back (*A step that fails* in `../SKILL.md`).
   <!-- subagent-step:end -->

   Exit 0 means **well-formed, not approved**. It prints the **size verdict**
   first: `already-standard-size` (a pass-through — one task, the ask restated
   with criteria) or `split-needed`, each with the reason it rests on. The
   validator refuses a verdict that contradicts `tasks[]`; whether the reading is
   *right* is the gate's question.

   Then, in the same block, the dependency-derived order in **waves**.
   A wave says what the graph leaves free to order, **not what runs at once**:
   nothing in a wave may be reordered ahead of an earlier wave, and children are
   dispatched one boundary at a time whatever wave they sit in (step 6). Say that
   at the gate rather than letting *wave* imply concurrency — the human is
   approving an ORDER, and telling them it buys parallelism the runner will not
   deliver makes their answer rest on a property that is not true. `--gate` is `--check` and `--order` in one
   invocation because the gate needs both to be answerable, and two commands put
   two blocks on the screen to compose one question. Neither reading is relaxed
   by running them together; `--check` and `--order` still exist and still mean
   what they meant.
3. **Present the split to the user and wait.** This gate has no exception rule,
   no confidence threshold and no timeout path. It is not a surface class, it is
   not classified, and it never reaches `classify.jq` — priest does not decide it
   at all. A bad split fails green downstream: each child passes its own
   acceptance criteria while the whole is unfinished.

   Put in front of them — `ripper-gate`'s payload, verbatim: the size verdict and its reason, the task count, each
   title with its tier and criteria, the waves, what was rejected and why, the
   coverage claim, and the whole `STILL OPEN AT THIS GATE` block verbatim.

   The waves can be followed by a line saying which children
   `could run in parallel: no dependency path, disjoint writes`. **That
   suggestion is advisory, not concurrent.** It marks children that are
   independent, so the human can weigh them when choosing the order. It does not
   start them together: children still run one at a time (step 6), whatever the
   suggestion says.

   **A pass-through goes to this gate too.** The gate is not a tax on big tasks
   that a small one is exempt from — a wrong size reading is exactly as
   unrecoverable downstream as a wrong split, and for the same reason: nothing
   after this point is still holding the original ask.
4. **Ask with `AskUserQuestion`. Approval always; the order only when there is an
   order to choose.** Approving the split is the first question; **which order to
   run the children in** is the second, and it is the user's — but a
   **pass-through has one task in one wave and therefore exactly one
   permutation**, so asking it there manufactures a choice that does not exist.
   Ask the order question only when `ripper-gate`'s payload carries
   `order choice: multiple` — some wave holds two or more tasks, so more than one
   legal order exists — and on `order choice: single` (every wave holds one task,
   exactly one legal order; in practice the pass-through, since R59 refuses a
   multi-task chain before this gate) ask approval alone and record the one order. This is an exception to the *question*, never
   to the gate: a pass-through still goes to the human, still shows everything
   below, and is still recorded with `--order t1`. Ripper now runs on every
   dispatched task, so the pass-through is the common case rather than the rare
   one, and a vacuous second question every time is how a real ordering choice
   later gets clicked through without being read. The evidence above is
   prose — it has to be, it is a table and a verbatim block — but the two decisions
   are a picker, for the reason Phase 0b gives: an answer the user selects cannot be
   misread, and an answer they type can. The order question's first option is the
   wave default; approval offers no "approve with changes", because a change is a
   new decomposition, not an answer to this gate. The waves are a
   default: the graph fixes only what *cannot* start before what, and everything
   it leaves free is a judgement the graph cannot make — which piece unblocks
   someone else, which one they want to see land before trusting the rest, which
   they would drop if the first two go badly. Offer the derived order as the
   default and let them reorder within what the dependencies allow.
5. **The answer is recorded by the next subagent step.** You hand both answers —
   approval and the order — verbatim into `ripper-finish`, which records the
   outcome, the order and the transition in **one command**:

   <!-- subagent-step:begin ripper-finish returns=one-summary-line -->
   *Subagent step `ripper-finish`.* Handed: the dispatch id, the clone, the
   decomposition path, and the human's two answers verbatim. Runs:

   ```bash
   bin/priest-dispatch --stage-done <id> --repo <clone> \
     --stage ripper=ok:<decomposition> --order t1,t3,t2 --to crusher --run <branch>
   ```

   and returns **one summary line**: the `ripper ok` line it printed, verbatim, or
   the refusal it printed.
   <!-- subagent-step:end -->

   **It prints the `ripper ok` event line, the step returns it, and you emit it as
   returned. Do not retype it.**

   The order must be a permutation of `tasks[]` — an unknown id, an omitted task
   or a repeat is refused — and it must also **respect `depends_on`**: an order
   placing a child before one it depends on is refused too, naming the edge, so
   the floor below cannot be dug under by the order recorded here rather than only
   by the scheduling that reads it. Recording `priest-ripper=ok:<path>` additionally
   refuses a path naming no file, since `ok` claims a validator accepted one.
   The order is stored rather than recomputed because it is an
   **answer**: a resume that re-derived it would replace the user's choice with
   the default they chose instead of. `priest-dispatch`'s show form reads it back.
   The transition record, as after `priest-lurker`,
   derives the task count, the tier split, the coverage claim and the bundle
   this was decomposed from, so the corpus can answer *what crossed this seam*
   without re-reading the artifact.
6. On approval, each child is its own Phase 1 → Phase 2 pass, **in the recorded
   order**, and **one boundary at a time**. A child whose dependency has not
   landed does not start, whatever the order says: the dependency graph is a
   floor the chosen order cannot dig under.

   **Children that could run in parallel still do not, and the reason is
   discovery rather than caution.** Phase 1 identifies the run a boundary created
   by diffing the set of run branches across the spawn. That difference only names
   one run if only one was created while it was open — two boundaries in flight
   produce two new branches, and neither child's snapshot can say which is
   whose, because both snapshots were taken before either spawn. The escalation
   arm fires correctly (*the run is not identifiable*) and an ordinary approved
   split stops dead. Gate B found this: §2·0 claimed a per-child snapshot
   attributed the run in exactly the parallel case it was written for, and it
   does not — per-child snapshots fix **staleness across sequential children**,
   which is a different problem that happens to use the same file.

   So the sequencing is load-bearing, not a default. Lifting it needs an
   identifier the boundary reports back and priest can check against state it
   reads itself — which is the gate-relay problem over again, and is not solved
   here.

   **The child's `acceptance[]` IS the run's Acceptance Criteria, verbatim** — not a
   starting point the run refines, and not a paraphrase. It is handed over with the
   child's `title`, `tier`, `difficulty` and `risk`, and the run's Phase 1 records it
   as its AC contract rather than authoring one from the title. **R58.**

   **Where the amendment is recorded.** The run keeps the handed criteria and
   whatever it adds to them side by side in its own `STATE.json`: the child's
   `acceptance[]` goes to `state.acceptance.handed[]` word for word, and every
   criterion recon adds before Gate A goes to `state.acceptance.amendment.added[]`
   with the reason recon gave (`plugins/priest-crusher/skills/priest-crusher/references/state-schema.md`,
   the `acceptance` object). **The source file.** The handover names the child's
   decomposition entry — the child's `id` and `acceptance[]`, written verbatim by
   `priest-dispatch --acceptance-file <id> --child <t> --repo <clone>` to
   `.priest/dispatch/<id>/acceptance-<t>.json`, whose absolute path it prints —
   on a line `Acceptance source: <path>`, beside a line `Dispatch child: <t>`
   that only a split child's handover carries; the run
   records it as `state.acceptance.source`, and the checker compares `handed[]`
   against that file's `.acceptance[]` so a criterion weakened on its first write
   is a stop, and so is a `Dispatch child:` handover with no source. A direct run,
   or an unsplit dispatched one, has neither line and is compared against its task text. The merge-gate summary lists the added ones. A drop
   or a rewording is never recorded there, because it is never made:
   `plugins/priest-crusher/hooks/ac-amendment.sh` finds it at the end of Phase 1
   and again at Gate A, and the run stops for the human instead. priest reads
   that object through the run's pointer and never writes it.

   **The child's name carries its parent's.** The handover's first line names
   the run, with the child title passed as `<parent .title> · <child title>`:

   ```
   Run title: <parent .title> · <child title>
   ```

   `<parent .title>` is the dispatch record's one-line title as
   `priest-dispatch --show <id>` prints it on its `title` line — the id's slug
   for a record written before the field existed, which is also what
   `priest-attach` reads, so both sides use the same string. The separator is
   ` · ` (a space, a middle dot, a space). This applies at every child's Phase 1,
   including an unstarted child entered on resume.

   Crusher derives its `state.title` and its `<type>/<slug>` branch slug from
   the task description it is handed
   (`plugins/priest-crusher/skills/priest-crusher/references/phase-1-preamble.md`,
   branch-setup steps 1 and 4), and step 4 keeps a handed `Run title:` line
   verbatim as `state.title` instead of distilling one
   (`plugins/priest-crusher/hooks/run-title.sh`). A description that opens with
   the name gives the child run label and branch the parent reference. The
   handover adds no field: none to `STATE.json`, none to `plugins/priest-crusher`. It requires nothing of a
   direct `/priest-crusher` run, which has no parent and simply names itself from
   its own task (**AP3**). The link is text, and it is priest's to write.

   **Keep the `<parent .title> · ` prefix whole.** The combined name can run past
   the workflow's ~60-character title target, and the workflow does not shorten a
   handed title for it. The prefix is the link `priest-resume` reads: its
   picker folds a run under a split when the run's title contains
   `<parent title> · ` (`skills/priest-resume/SKILL.md`). The branch half is only
   best-effort. The slug drops stop words and cuts at about 40 characters, so a
   branch starts with the parent title only when that title is short and has no
   stop words. When a run does not keep the prefix, it is not folded. It keeps
   its own row, which is flagged as a stale record when its title still contains
   the child title. It is never folded under the wrong parent.

   This is stated because its absence was a live defect rather than a gap in the
   prose. `priest-decompose` validates `acceptance[]` hard — at least one criterion,
   1–4 of them on one boundary, none of the trivially-unverifiable phrasings, and it
   refuses the whole decomposition otherwise. The human then approves *those*
   criteria at the gate. If the run reaches Phase 1 holding only a title, it writes
   its own AC, and Gate A and Gate B verify the diff against criteria **the run
   authored itself** — so the criteria the gate approved never reach the verifier,
   and the blocklist that would have refused a hollow one is checked and then
   discarded. The observed failure is a child committing a comment and passing green.

   A run may **add** criteria (its own recon will find things the split could not
   see) and may never **drop or weaken** one. A criterion the run believes wrong is
   an escalation, not an edit: nothing downstream is still holding the ask, so a run
   that silently re-scopes its own contract cannot be caught by anything after it.

**This gate writes no `decisions.jsonl` row, and the order does not make it one.**
Both answers came from the human directly — nothing was decided in their place, so
there is no counterfactual to score, and a row here would inflate the denominator
of every agreement rate priest publishes (**R49**).
