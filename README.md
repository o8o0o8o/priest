# priest

**The main program.** Work goes through `/priest <task>`. It hands the task to the workflow, stands at every point where that workflow would stop and wait for a person, answers the ones its policy permits, escalates the ones it must not answer, acts on a run in flight where it has earned the licence to, and reports an analysis at the end. Typed bare — `/priest`, with nothing after it — it starts nothing, and instead shows you the earlier invocations that can still be picked up.

**Every component is still callable on its own**, and that is a property rather than a leftover: `/priest-crusher`, `/priest-lurker`, `/priest-ripper`, `/priest-gleaner` each work typed directly, with no dispatcher in the loop. The front door is the default, not a requirement — a component that only works when something else calls it cannot be tested, reviewed or reasoned about alone. What changed is which way round the default runs, not whether the parts come apart.

**It used to call itself optional, and that word is gone deliberately.** It carried three unrelated meanings and only one of them has changed. *This* one — priest as a thing you might or might not put in front of your work — is now false: priest is where the work goes. The other two are untouched and are load-bearing: **optional plan-approval** is the plugin's own term for a plan gate that policy may answer, and **AP3** is the rule that the workflow must never come to require a dispatched run. Neither moved.

**The default shape of a run is a pipeline**, and every step of it is a setting you can turn off:

```
priest-lurker  ──►  priest-ripper  ──►  priest-crusher (×N)  ──►  priest-gleaner
context      size + split    the gated          issue
bundle       + HUMAN GATE    workflow           report
```

`priest-lurker` reads everything reachable about the task — the ticket, the thread, the history — and is the **only** component that does; the workflow's own reconnaissance defers to its bundle and reads the *code* instead. `priest-ripper` sizes the ask and splits it **only if it is heavy**, then stops at a human gate. On a split that gate asks two questions — approve the split, and **choose the order** the children run in; on a pass-through it asks one, whether the ask really is a single unit, because a one-task graph has only one legal ordering. `priest-gleaner` reports what the finished run recorded.

All three default to `on`. `priest-config set lurker off` removes a step; all three `off` is straight to the workflow, which is what the defaults used to be. Handing the bundle over makes the run *seeded*, and priest pays for that by escalating the run's plan gate rather than judging it (**R52**) — context bought with authority, in that direction only.

It drives **one** workflow, `priest-crusher`, and names it openly. Plugin-shaped logic lives in six `lib/*.jq` modules; the `adapters/<name>/` layer that used to wrap them was collapsed, because it charged a boundary's price for half a boundary's value. Core still knows the plugin by name in **sixteen** commands, and nothing holds that set — the ratchet that did was deleted, so it can grow quietly. It was fifteen, then fourteen, then fifteen again with `bin/priest-run-list`, and is sixteen now that `bin/priest-gc` has moved in too: `bin/priest-run-list` — the run enumerator, moved in from the plugin — names the plugin because enumerating its runs is what it does.

**The state-path leak went down rather than up in the rename, and the mechanism is worth more than the number.** Giving the run root an ordered *list* of layouts, instead of a current-plus-legacy pair, removed the last hand-rolled two-clause `-path A -o -path B` from `bin/priest-inquest` — so the set that spells the layout at all is **eleven**, and the set that spells it on a NON-COMMENT line, which is the only figure that measures the leak, is **two** (`bin/priest-pending`, `bin/priest-plan-summary`). The other nine name it in prose. Each is published with the command that reproduces it, and `tests/leak-counts.test.sh` now pins every published copy to that command — so a figure that drifts fails the suite instead of waiting for a reader to notice. **What is still held by nobody is the SET**: the test compares numbers, never membership, so a new command that names the plugin raises the count without anyone declaring the file. That is the half V3a is about, and the half a test cannot honestly take over:

```bash
# by name, over bin/ — sixteen
for f in bin/*; do [ "$(grep -v '^[[:space:]]*#' "$f" | grep -c priest-crusher)" -gt 0 ] && echo "$f"; done | wc -l
# the layout, anywhere in bin/ — eleven
grep -rl -e '\.priest/priest-crusher' -e '\.crusher' bin/ | wc -l
# the layout, on a line that RUNS — two. This is the one V3a is about.
for f in bin/*; do [ "$(grep -v '^[[:space:]]*#' "$f" | grep -cE '\.priest/priest-crusher|\.crusher')" -gt 0 ] && echo "$f"; done | wc -l
```

**`grep -c`, not `grep -q`, and that is not a style preference.** `grep -q` exits on
its first match; the upstream `grep -v` then dies of SIGPIPE, and under `set -o
pipefail` the pipeline reports failure, so the `&&` never fires and a **matching file
goes uncounted**. It is a race, so it under-counts by a varying amount — the earlier
form returned 14, 13 and 12 on three consecutive runs inside a `pipefail` shell while
returning 14 every time interactively. A figure published beside a command that
answers differently depending on who runs it is worse than one that is merely stale,
because the disagreement looks like a real decrement. `tests/leak-counts.test.sh`
now pins every published copy of these figures to these commands.

The previous wording published **nine** for the middle figure while its own command returned ten, and named `bin/priest-leakage` as outside the set when the command counted it. Both are true now, and the third figure is new — it exists because "nine files mention a path" and "two files depend on it" are different facts and only the second is a design smell. See [`docs/VISION.md`](docs/VISION.md) V3a.

**Where it is going:** `priest` **owns the task**, dispatches more than one kind of it (code review only, docs, refactor), and starts a run knowing what earlier runs found out. [`docs/VISION.md`](docs/VISION.md) is the one document that speaks about the future, and every statement in it carries a status — `built` / `decided, unbuilt` / `blocked` / `open` — so nothing there can be mistaken for something that works. What is described below is what works.

```bash
# install from the remote, pinned to the newest release tag
git clone git@github.com:o8o0o8o/priest.git && cd priest && ./install.sh --from-remote

/priest Fix the auth redirect bug          # ← the entry point
```

`--from-remote` maintains a clone at `~/.claude/priest/src`, checks out the newest
`vX.Y.Z` **tag** (never the branch tip — a tag is something someone chose to ship),
and links the commands out of it. `./install.sh` with no flags links the checkout
you are standing in, which is what you want for development.

Then, out of band:

```bash
priest-config show              # every setting, resolved, and where each value came from
priest-pending --repo <clone>   # what is blocked on you right now
priest-progress --repo <clone>  # where each run currently stands
watch -n 10 priest-progress --repo <clone> --line   # ...and watch it move
priest-tokens --repo <clone>    # tokens spent so far, scoped to one run's window
priest-analyze --repo <clone>   # what happened, and what was decided without you
priest-estimator --repo <clone> # how well each run's own cost estimate predicted itself
priest-rework --repo <clone>    # did a later change rewrite the lines a run added (Q1)
priest-reversal --repo <clone>  # did a person undo it — revert, changes-requested, gate reject (Q2)
priest-final-review --tally     # how often a final review found the diff missed the ask (Q3)
priest-void-floor --repo <clone>  # runs whose own gates could not have failed (Q4)
priest-leakage --repo <clone>   # was the fix already in the input the run was handed
priest-prior-art --repo <clone> --files <p>   # what earlier runs already parked about those files
priest-retro --repo <c> --run <br> --show   # why the loop ran as long as it did (2i)
priest-report --repo <clone> --out <dir>  # every issue a run recorded, one row per item
priest-shadow --repo <clone>    # classify pending surfaces without acting (diagnostic)
priest-shadow --licence <class> # is this surface class licensed for the third mode? (exit 3 = no)
priest-intervene --repo <c> --run <br> --class <surface> --directive <text>   # act on a run in flight
priest-label --next             # label one decision blind, from the inputs priest had
priest-contract-drift --scan <clone>   # contract vs the plugin AND vs real run rows
priest-run-state --validate <STATE.json>  # does one run's state still carry the shape priest reads
bash tests/run-all.sh           # every suite + the contract drift check
```

**When something breaks, it says so locally.** Every command records an unhandled
failure — and every error path its author wrote — to `~/.claude/priest/errors.jsonl`.
No configuration, no socket: `priest-send --errors` is the only way a row leaves the
machine, and a human runs that.

**Three things run without being typed, and they may only speak.** priest registers a `SessionStart` notice (`hooks/priest-notify.sh`) that surfaces runs blocked on you — the gap `GOALS.md` §6 named for weeks, where an escalation raised after you walked away reached nobody until you next typed `/priest`. It may notify and nothing else: no decision, no telemetry, no write to a run. The other two are a banner naming the skill that is starting and a nudge when worktrees look reclaimable. `install.sh --no-trigger` skips all three, each has its own off switch (`trigger`, `banner`, `worktree_cleanup_nudge`), and `--uninstall` removes them. Still no cron, no launch agent, no shell-profile edit — enforced by `tests/no-silent-invocation.test.sh`, not by this sentence.

**Updates.** `priest-check-version` prints one line when a newer release exists and
nothing otherwise; `priest-update` applies it. **There is still no background
check** — the one hook priest ships surfaces blocked runs and does not look for
releases, so `/priest` looks once at Phase 0 and otherwise only when asked. What *is* answered in the background is the update itself:
`auto_update` defaults to `background`, so a release found at Phase 0 is applied
without a prompt. Set it to `ask` to be asked each time, or `never` to be left
alone (`priest-config set auto_update never`). The setting changes whether you are
asked, never when priest looks — `background` means *the next time you run it*.
A release is an annotated `vX.Y.Z` tag, cut by `priest-release patch|minor|major`,
which refuses to tag a tree whose suite fails.

`install.sh --check` reports what is linked, `--uninstall` removes it, `--prefix <dir>` picks a different target. It symlinks rather than copies (a copy of a repo under active development goes stale silently) and refuses to overwrite anything it does not own. Deliberately **not** a Claude Code plugin — see ROADMAP.

**Running the workflow's current code.** `plugins/priest-crusher/` ships inside this repo and has no version of its own —
it is released with priest and never separately. Claude Code still installs it by *copying* the directory into a
cache path keyed by the resolved version, and with no version to resolve that key is the constant `unknown`, so the
copy never changes on its own and that copy is what an ordinary session runs. `claude plugin update` reports
`already at the latest version` and re-copies nothing. Two things do refresh it. For the **persistent** copy,
`claude plugin uninstall priest-crusher@priest-crusher-plugin -s <scope>` then `claude plugin install priest-crusher@priest-crusher-plugin -s
<scope>` re-copies the tree — pass the scope it is installed at on both, because an unscoped uninstall refuses
outright on a project-scope install and an unscoped install re-adds it at `user`. To run the checkout in place with
no copy at all, `claude --plugin-dir <this-repo>/plugins/priest-crusher`, which applies **for this session only** rather
than as a persistent setting. Measured on Claude Code 2.1.258.

**Settings need no setting up.** Every knob resolves a working default with nothing
configured; `priest-config show` lists them all and says where each value came from,
and `docs/SETTINGS.md` is the reference. `/priest-settings` walks the same two commands
(`priest-config`, `priest-policy`) with pickers, and writes nothing itself. The two telemetry credentials are the
deliberate exception — no default endpoint, no bundled token. Precedence is
`$PRIEST_<KEY>` → `<repo>/.priest.json` → `~/.claude/priest/config.json` → built-in.

One knob worth knowing: `--stale-sec` (default 600) is how quiet an `auto-continue` run must be before `priest` reads it as crashed rather than in flight. A poller cannot see whether a turn is still alive, so this window is the only thing separating the two — and every row records the age it judged on, so a call can be disputed after the fact.

---

## What it is

`/priest-crusher` is a gated pipeline. Between plan-approval and the merge gate it runs unattended, but it still stops at a handful of documented **yield points** and waits for a human: approve this plan, grant another fix-loop round, this AC came back inconclusive, push or hold.

`priest` stands at those yield points. For each one it does one of three things:

```
decide(STATE.json) → answer(text) | escalate(payload) | park(reason)
```

- **answer** — resume the run with the decision, and record that it made it.
- **escalate** — a human is blocked-on now. Notify, keep the run warm, wait.
- **park** — stop this run, block nobody, leave it in the resume list.

**`/priest-crusher` typed directly still works exactly as it does under a dispatcher (AP3), and that survives priest becoming the main program.** The two ship together — the workflow lives at `plugins/priest-crusher/` and is never distributed alone, so the plugin may call an installed `priest-*` command — but nothing in `priest-crusher-plugin` may be made to require a **dispatched** run.

The reason is not backward compatibility. A workflow that only runs under its dispatcher can only be debugged through its dispatcher, and every bug report then arrives with two programs in it. Being the default front door is a statement about where work *should* go; it is not a licence to make the parts inseparable.

## What it is not

- **Not an owner, yet.** The goal is ownership ([`docs/VISION.md`](docs/VISION.md) V1) and today `priest` only *reads*: it verifies the workflow's claims, reads the finished work once against the ask, and detects runs that went wrong after they went wrong. None of that changes an outcome — the final review has no veto by design, and every detector is post-mortem. The missing piece is the ability to act on a run in flight, which is one limit (`GOALS.md` L9) with a price (**R55**) nothing has paid.
- **Not a wrapper that re-implements the pipeline.** It reads the plugin's published state and resumes runs. It never edits the run's code itself.
- **Not a merge bot.** The merge gate is never auto-acked. Irreversibility stays human.
- **Not a plan-skipper.** Answering the Phase-1 gate from a separate process with a separate model is a *second opinion*. Setting `autonomy: autonomous` so the plugin approves its own plan is a *self-signature*. `priest` exists to be the former.

## Why it can work

The plugin already publishes a machine-readable interface built for exactly this — `expected_next_action` says *why* a run stopped, `assumptions[]` records every call made without a human, and the Surfacing protocol writes a decision-ready payload (why stopped · current state · suggested next move) at every stop. `priest` consumes that socket. It does not need the plugin to change.

The full field-level interface is in [`docs/CONTRACT.md`](docs/CONTRACT.md). It is the load-bearing document — read it before writing code.

## Docs

| File | What's in it |
|---|---|
| [`docs/VISION.md`](docs/VISION.md) | **The direction, and the only doc about the future.** Nine statements, each with a status. Never an authority for the present tense. |
| [`docs/CONTRACT.md`](docs/CONTRACT.md) | The `priest-crusher-plugin` interface: state fields, yield points, surface classes, artifacts. **Load-bearing.** |
| [`docs/GOALS.md`](docs/GOALS.md) | What `priest` is for: guarantees, detectors, limits, the final review. |
| [`docs/RULES.md`](docs/RULES.md) | How it behaves — R1–R28 and R41+, each one checkable, several test-enforced. |
| [`docs/USE-CASES.md`](docs/USE-CASES.md) | The quality constraint: what may not be used as a quality measure, and the four signals that survive. Cited by section number from the code. |
| [`docs/DESIGN.md`](docs/DESIGN.md) | The dispatcher loop, the decision function, the escalation ladder, calibration. |
| [`docs/ROADMAP.md`](docs/ROADMAP.md) | Build order. Each step gated on evidence from the previous one. |
| [`docs/PIPELINE.md`](docs/PIPELINE.md) | The four component shapes and the contract each owes — **workflow** and **stage**, both built; **emissary** (R54) for a component that writes to a system it read and **spike** (R64) for work whose output is knowledge rather than a change, both specified and unbuilt. Also why a stage has no gates, the scenario routes, and the open hierarchy question. |
| [`docs/SETTINGS.md`](docs/SETTINGS.md) | Every key, its default, the one precedence chain — plus what the *plugin* owns instead, and what is not configurable at all (split into deliberate and merely-unparameterised). |
| [`docs/RESEARCH.md`](docs/RESEARCH.md) | The prior art the design rests on, with the findings that shaped it. |

Read on demand, never at session start — each carries the evidence that produced
each entry, and drops entries that stop matching:

| File | What's in it |
|---|---|
| [`docs/PROCESS-RULES.md`](docs/PROCESS-RULES.md) | Cross-repo process rules, keyed to a phase or a round. Shareable with anyone. |
| [`docs/PITFALLS.md`](docs/PITFALLS.md) | Tool and language traps, each with a runnable reproducer. Shareable with anyone. |
| [`docs/LESSONS.md`](docs/LESSONS.md) | Rules keyed to a path in a specific repo. Project-local. |
| [`docs/BLIND-SPOTS.md`](docs/BLIND-SPOTS.md) | Fields the classifier routes on that some runs write unreadably — each with its readability rate, its n, and the reproducing command. |
| [`docs/RETROSPECTIVE.md`](docs/RETROSPECTIVE.md) | The evidence base the rules cite. |
| [`docs/COST.md`](docs/COST.md) | Where a run's time and tokens went. A reading, not a rule — and explicitly not a quality signal. |
| [`docs/LEDGER-PLAN.md`](docs/LEDGER-PLAN.md) · [`docs/LEDGER-SPEC.md`](docs/LEDGER-SPEC.md) | The findings ledger — the order and the implementation detail. Steps 0–2 built. |
| [`docs/HANDOFF.md`](docs/HANDOFF.md) | The `handoff.jsonl` row shape. Specified and produced — `bin/priest-handoff --record` writes one row per stage transition. The corpus starts empty. |

## Code

| Path | What it is |
|---|---|
| `lib/classify.jq` | The surface classifier. A pure function of one `STATE.json`; fails closed to `escalate`. Carries the plan-gate exception rule (R27). |
| `lib/observations.jq` · `lib/progress.jq` · `lib/void-floor.jq` · `lib/findings.jq` · `lib/tokens.jq` | The other five plugin-shaped modules — the abnormality clauses, the phase ladder, the Q4 dimensions, the issue-feed extraction, and the names a tokens reading needs. With `classify.jq` they are the only place in `lib/` or `bin/` where plugin knowledge is supposed to live; nothing enforces that any more (`docs/VISION.md` V3a). |
| `lib/priest-lib.sh` | The shared helpers every command sources — the store and run-root resolvers, the settings chain, the error recorder, the enumerator. |
| `lib/consume-at.json` · `lib/findings-log.json` | The two data files beside them. `consume-at.json` is the frozen findings taxonomy — seven kinds and the run phase each becomes actionable at (LEDGER-PLAN Step 1) — read by `priest-distil`, `priest-harvest` and `priest-ledger` rather than restated in any of them. `findings-log.json` declares where the plugin's runs write their findings side-ledger; `tests/harvest.test.sh` binds it to the writer's own copy so a rename on either side fails rather than silently harvesting nothing. |
| `bin/priest-shadow` | Step 1. Enumerate → classify → log → do nothing. |
| `bin/priest-intervene` | **The third mode** (VISION V1, priced by R55). Acts on a run that has *not* stopped. It is a **directive the run applies to itself** — it opens no write under a run root, and `tests/intervene.test.sh` proves that by checksumming the run directory rather than by reading the source. The licence is per surface class from measured agreement, asked of `priest-shadow --licence` rather than recomputed. `--force` needs `--reason` and records `licensed: false`, so an unlicensed intervention stays countable. The merge gate, a clarify Asked bucket and an unresolved INCONCLUSIVE AC are refused **before** the licence is read and **even under `--force`** — they are not refused for want of evidence, so evidence is the wrong currency. Logs under its own `intervention` surface, so no existing class's published rate moves. |
| `bin/priest-pending` | What is blocked on a human right now. Writes nothing, not even the log. |
| `bin/priest-transcript` | What a dispatched run wrote into the main thread — blocks, prose lines, wait lines and stall turns, per dispatch and split by author. Counts only; it never prints transcript content. The only check here that reads what a run actually wrote. |
| `bin/priest-preflight` | The three Phase 0a checks as **one** command and one line — a newer release, the standing answer about it, contract drift. Exit 3 when something needs the human. `--verbatim <file>` keeps every check's full reading for the debug store, so the reading is filed rather than discarded. Exists because four correct commands with four correct `--quiet` flags still got composed into `bash` blocks: a flag governs a call site, and what was missing was a call site for the *question*. It ran a fourth, `priest-pending`, until **R66** dropped it — a blocked run is prior state, and its reading landed in front of the gates of a run it was not about. |
| `bin/priest-progress` | Where each run currently stands — ladder position, loop counters, and an uncapped elapsed-vs-estimate bar that is withheld rather than zeroed when the run clock cannot be believed. Writes nothing. `watch -n 10 priest-progress --repo <clone> --line` gives a live board: the output is ordered by the enumerator and byte-identical while nothing changes, so the screen only moves when a run does. |
| `bin/priest-decide` | Record a decision **at** the gate, before the run is resumed — with the verdict and a snapshot of the inputs. |
| `bin/priest-label` | Record what the human actually did, **blind**. The label is the other half of shadow mode. |
| `bin/priest-contract-drift` | Checks the plugin pin, the enumerator's fields, the tier caps, and the fields the classifier routes on. `--scan <clone>` adds the half that matters: the same claims against real run rows, which is the only way to catch a field priest reads and nothing writes. |
| `bin/priest-analyze` | One run's reading, including the capture reading (H0) — whether each decision reached both ledgers. Never reads the diff, and says so. |
| `bin/priest-estimator` | How well each run's own cost estimate predicted its own cost. Self-supervised — the label is the run's `actuals`. |
| `bin/priest-tokens` | How many tokens a run has spent so far, **scoped to that run**. The plugin's usage hook already measured this correctly; invoked bare it sums every session transcript on the machine, which is the same shape and units as a run reading and so looks like an answer. This scopes it to the run's own window and reports `tokens_breakdown.output`. The figure is "tokens in this run's window", not "this run's tokens" — a wall-clock window catches whatever else the session did inside it — and the renderer says so rather than rounding up to a cleaner claim. **Not** a quality measure (`USE-CASES.md` §2.1). |
| `bin/priest-rework` | **Q1** — did a later change modify the lines a run added. Content-addressed via blame of the parent. |
| `bin/priest-reversal` | **Q2** — did a human undo the work: a revert of a landed commit, a `CHANGES_REQUESTED` review, a labelled merge-gate rejection. Three legs over three denominators, never pooled, and **negative evidence only** — a reversal absent is not evidence anything was right. |
| `bin/priest-leakage` | Was the fix already in the input. Content-addressed overlap between the lines a run added and the `priest-lurker` bundle it was handed — **computed, never declared**, because a boolean a run sets about itself is the self-report `USE-CASES.md` §2.1 disqualifies. Conditions a quality reading; is not one. |
| `bin/priest-final-review` | **Q3** — records and tallies the G7 verdict. Closed vocabulary; an out-of-vocabulary verdict is refused, not stored. |
| `bin/priest-void-floor` | **Q4** — the runs whose gates could not have failed. Asserts its own population sums. |
| `bin/priest-prior-art` | What earlier runs already parked about the files you are about to touch. Reaches a run through Phase 1 or through you, never through handover (R45). |
| `bin/priest-retro` | The 2i retrospective — one row per run in `retro.jsonl`. Refuses a row with no cause (R41). |
| `bin/priest-report` | Every issue and insight a run recorded, as one row per item rather than the five tallies the envelope carried. Publishes `extracted` beside `seen` per source, so a partial extraction cannot read as complete coverage. Validates on write; decides nothing. `--bundle` supplies the priest-lurker bundle the run was seeded with, so the 2i context gaps — the one part of the report whose evidence lives outside the run — are stated against what the run was actually given. Cross-checked by count, never by matching prose. |
| `bin/priest-harvest` | The findings-ledger harvest (LEDGER-PLAN Step 2). |
| `bin/priest-distil` | The deterministic half of LEDGER-SPEC 4.1 — hand out one raw record at a time and write back the judgement a model made about it. Writes only `entries.jsonl`, which is derived and rebuildable; never `raw.jsonl` or `feedback.jsonl`. One record at a time on purpose: the batch shape is what produced 808 duplicates from one false fact. |
| `bin/priest-ledger` | The ledger's health, its serving, and the one write that cannot be regenerated — a `feedback.jsonl` row saying whether a serving was useful (`--health`, `--serve`, `--feedback`, `--metric`, `--promote`, `--supersede`). Read-only toward every run and every plugin file. A repeat judgement on the same (entry, phase) is refused without `--again`, because the precision rate is computed over rows. |
| `bin/priest-send` | Telemetry. A command, never a hook. Anonymous by default: repo and branch leave as salted-HMAC pseudonyms, titles and state paths are dropped, human free text is kept. Off unless configured — no default endpoint, no bundled token. `--identified` opts out. |
| `bin/priest-decompose` | Validates a `priest-ripper` decomposition — its size verdict against `tasks[]`, that the ask was heavy enough to split at all (**R60**), and that no two tasks free to run at once declare the same file (**R61**). `--order` prints the dependency-derived run order in waves, as the *default* the human at the gate chooses from. Ships no `--approve` flag on purpose. |
| `bin/priest-context` · `bin/priest-route-sources` | The `priest-lurker` context bundle and its source routing. |
| `bin/priest-run-state` | Does a run's `STATE.json` still carry the shape priest reads? Checks presence **and** the declared type of every required field, both read out of `lib/schema/run-state.schema.json` rather than restated. The type half is the load-bearing one: `has("reopened")` is true for an explicit `null`, and `classify.jq` then reads that null as a real `0`, so a presence-only check accepted the one shape whose whole problem is that it cannot be read. A **shape** schema, not a total description of `STATE.json` — it declares five of ~26 top-level keys and refuses no undeclared one. Read-only, and it never edits the state it is handed. |
| `bin/priest-backup` | Copies the stores that cannot be reconstructed — `decisions.jsonl` and the blind `snapshots/` it points at, `retro.jsonl`, `final-review.jsonl`, `ledger/`, `corpus/` — to `$HOME/.priest-backups/<UTC stamp>/`, outside the store so it survives the event it exists for. Deliberately skips the two telemetry credentials and `config.json`: those are re-obtainable, which is exactly what a decision taken at a real gate is not. `--dry-run` and `--list`; no restore mode, because `cp -R` says what it does and overwriting a live corpus is the one irreversible thing this could do. A command a human types — it transmits nothing and `priest-send` does not read it. |
| `bin/priest-census` · `bin/priest-inquest` · `bin/priest-purge` · `bin/priest-sustain` | Lifecycle and hygiene over the local stores. The first three read `handoff.jsonl`, which `bin/priest-handoff` writes. `inquest` also reports a run whose branch has merged while its own state never reached `done` — a shipped run every completion-rate reading counts as stalled. Reported, never repaired: the fix is to resume the run, since editing its state from outside is forbidden. |
| `bin/priest-handoff` | Records one stage transition in `handoff.jsonl` — the writer those three readers went without. Derives the profile, the counts and the tier split from the artifact itself, and attests `readable` by parsing it, so the row is a measurement rather than the caller's claim. Refuses a transition the pipeline does not have, and a `priest-crusher → done` whose run never reached `done`. |
| `bin/priest-dispatch` · `bin/priest-attach` | The workspace record for one `/priest` invocation, and the reading that says where it stands. `dispatch` writes it (phase reached, the run's branch and worktree pointer, one entry per stage artifact, and — when `debug` is on — the timestamped captures and the TRACE/CONTEXT links of the debug store); `attach` reads it, the run's own live state through that pointer, and the decision rows already logged, then names the phase to re-enter. **Not a fifth ledger** — a dispatch is not a decision (R49), nothing sends it, and no published rate is computed over it. `attach` writes nothing and resumes nothing: a resume is a human entering the worktree. `--seam` reads the whole store and publishes how much of the forward link is actually recorded — how many decomposition tasks can be traced to the run that implemented them. A reading, never a gate. |
| `bin/priest-amend` · `bin/priest-withhold` · `bin/priest-op` | Operator actions against a run, and **none writes the run's `STATE.json`** — that invariant is the point of them. `amend` validates an amended state, names the fields it would change, and emits the directive for the run to apply itself; `withhold` records an operator's hold and states plainly that priest cannot enforce a pause on a run it does not control; `op` records any operator action in the closed vocabulary, including the `suggestion-offered` / `suggestion-applied` pair Phase 3 writes so that "were priest's suggestions any good" has data behind it. All log to `operations.jsonl` — anchored to the clone the run lives in — never to `decisions.jsonl` (**R49**). |
| `bin/priest-migrate-stores` | Gathers ledgers left in old per-checkout locations into the machine-wide store. Dry-run by default; nothing is deleted, sources are renamed `.bak`, the merge is crash-safe and skips any source a live run is still appending to. `priest-config show` names a legacy store when it finds one. |
| `bin/priest-reconcile` | **Not implemented — refuses.** Only `--list` works. Reverting a run to an earlier gate has no snapshot source to revert to: `priest-decide` writes `snapshots/<state_sig>` at the plan gate only, and those hold the decision's inputs, not run state. The previous version printed a plan that read as progress and filed a `decisions.jsonl` row claiming a revert at confidence 1.0. |
| `bin/priest-config` | Every setting, resolved, with the level each value came from. One registry, one precedence chain, and a working default for all of them — see [`docs/SETTINGS.md`](docs/SETTINGS.md). |
| `bin/priest-policy` · `bin/priest-plan-summary` | The routing policy as data, and the plan-gate summary priest judges. |
| `bin/priest-sound` | The short sound `/priest` plays where it stops — `Hero.aiff` once a dispatch finishes, `Submarine.aiff` wherever it needs you. Output from a run a human started, never a trigger: nothing schedules it and it cannot fire while priest is not running, so it narrows the open notifier question at `GOALS.md` §6 without closing it. Guarded to exit 0 and print nothing when there is no player, the player fails, or the file is missing; `notify_sound off` ends it. |
| `bin/priest-update` · `bin/priest-check-version` · `bin/priest-release` | Install-side version management. |
| `lib/schema/*.json` | The row and artifact shapes, pinned and versioned. Eleven: `decisions`, `retro`, `final-review`, `operations`, `dispatch`, `report`, `run-state`, `context-bundle`, `decomposition`, `ledger-feedback`, `handoff` — the last of these describing rows that three commands read and `bin/priest-handoff` writes, one per stage transition; its corpus starts empty, so an absent file is `n=0` rather than a zero (`docs/HANDOFF.md`). |

## The one-line summary

Escalations are not the failure mode — they are the training data. Every escalation logs what `priest` *would* have decided; the human's answer is the label. Coverage grows from measured agreement, never from a model's self-reported confidence.

## What runs without being typed, and what it may do

Exactly one thing: `hooks/priest-notify.sh`, a SessionStart hook that prints the runs blocked on you and prints nothing otherwise. Everything else in `priest` executes when you type it.

**The limit this replaces was real, and only half of it was lifted.** `GOALS.md` L8 said priest must never run unless a human invoked it, and the argument was never that hooks are bad — it was that *a thing nobody chose at the moment it acted is indistinguishable from a dependency*. That argument still holds, so what changed is not the rule's removal but its shape. The trigger is bounded rather than absent:

| A trigger may | A trigger may never |
|---|---|
| notify — surface a run that is waiting on you | **decide.** It writes no `decisions.jsonl` row and calls nothing that does |
| | **transmit.** It never calls `priest-send`; egress stays a command a human runs |
| | **write a run's state.** L3 did not move and was not in question |

Each refusal has its own reason, and none of them is style. A gate answered by a hook has no human in the loop at all, so its row would be unlabellable — **R28** needs a blind view taken at the moment someone was asked, and nobody was asked — while the row would still land in the denominator of every rate priest publishes (**R49**). A hook that sent would end the telemetry consent story silently. A hook that wrote would break `reviewed_diff_sha` under a gate that already passed.

**Cron, launch agents and shell-profile edits stay forbidden**, and that is not an oversight now that a hook is allowed. A SessionStart hook fires when a person starts a session — they are already here, and the notice is one line they can ignore. A crontab entry runs priest on a machine nobody is sitting at, which is the poller this project has refused from the start and the thing `--uninstall` could not reliably take back.

`install.sh --no-trigger` never registers it · `priest-config set trigger off` silences it without uninstalling · `install.sh --uninstall` removes it, merging the change back out of `settings.json` rather than rewriting the file.

Enforced by `tests/no-silent-invocation.test.sh` rather than by this paragraph — and that suite asserts the bound above, not an absence, so it keeps biting after the first hook lands.
