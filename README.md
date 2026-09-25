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

**The default flow, with every gate drawn** — orange boxes are where a human acts:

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

There is one route through the workflow today, and the variations are these:

| Variation | What changes |
|---|---|
| `lurker` off | Nothing seeds the run, so priest may judge the plan gate itself rather than escalate it (**R52**) |
| `ripper` off | No split gate; the task goes to a single `priest-crusher` run |
| `gleaner` off | The flow ends at the merge gate, with no issue report |
| All three off | `/priest` drives one `priest-crusher` run, which is what the defaults used to be |
| Ripper pass-through | The ask is one unit: one child task, and the split gate asks only whether that is right |
| `/priest-crusher` typed directly | No priest and no stages; every gate is yours (**AP3**) |
| A stage typed alone | `/priest-lurker`, `/priest-ripper` or `/priest-gleaner`, with no dispatcher in the loop |
| Resume | `/priest-resume`, or a bare `/priest`, re-enters a stopped run where it stopped |
| Scenario routes — **unbuilt** | Code-review-only, docs, refactor ([`docs/PIPELINE.md`](docs/PIPELINE.md), V3): you name the route (**R53**), and it may switch only the tail steps — docs, push, release |

Each stage key takes `on`, `off` or `ask`, and with `stage_proposal` on priest suggests a stage set in its one prompt for you to confirm (**R65**) — it never applies one on its own reading.

It drives **one** workflow, `priest-crusher`, and names it openly. Plugin-shaped logic lives in five `lib/*.jq` modules; the `adapters/<name>/` layer that used to wrap them was collapsed, because it charged a boundary's price for half a boundary's value. Core still knows the plugin by name in **seven** commands, and nothing holds that set — the ratchet that did was deleted, so it can grow quietly. It was fifteen, then fourteen, then sixteen as `bin/priest-run-list` and `bin/priest-gc` moved in from the plugin, and **halved to eight when the telemetry corpus was retired** — twenty-one commands went with it, and most of them named the plugin because reading a run's state is what they did. A count that falls by deletion is not the same achievement as one that falls by design, and that one was the first kind. The last move, from nine to seven, was the second: `bin/priest-pending` and `bin/priest-plan-summary` stopped spelling the run layout (V3a).

**The state-path leak went down rather than up in the rename, and the mechanism is worth more than the number.** Giving the run root an ordered *list* of layouts, instead of a current-plus-legacy pair, removed the last hand-rolled two-clause `-path A -o -path B` from `bin/priest-inquest` — so the set that spells the layout at all is **five**, and the set that spells it on a NON-COMMENT line, which is the only figure that measures the leak, is **zero** — `bin/priest-pending` reads every layout from `PRIEST_RUN_LAYOUTS`, and `bin/priest-plan-summary` no longer defaults to a path that never existed. The other five name it in prose. Each is published with the command that reproduces it, and `tests/leak-counts.test.sh` now pins every published copy to that command — so a figure that drifts fails the suite instead of waiting for a reader to notice. **What is still held by nobody is the SET**: the test compares numbers, never membership, so a new command that names the plugin raises the count without anyone declaring the file. That is the half V3a is about, and the half a test cannot honestly take over:

```bash
# by name, over bin/ — seven
for f in bin/*; do [ "$(grep -v '^[[:space:]]*#' "$f" | grep -c priest-crusher)" -gt 0 ] && echo "$f"; done | wc -l
# the layout, anywhere in bin/ — five
grep -rl -e '\.priest/priest-crusher' -e '\.crusher' bin/ | wc -l
# the layout, on a line that RUNS — zero. This is the one V3a is about.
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

These three figures are re-counted by the commands printed beside them, and `tests/leak-counts.test.sh` pins every published copy to its command. The third figure exists because "six files mention a path" and "two files depend on it" are different facts and only the second is a design smell. See [`docs/VISION.md`](docs/VISION.md) V3a.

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
priest-metrics report           # time to handover, extra time after it, tokens per step, clean handover rate, escalations
priest-metrics report --no-tokens   # ...the time half only, with no transcript rescan
priest-report --repo <clone> --out <dir>  # every issue a run recorded, one row per item
priest-shadow --repo <clone>    # classify pending surfaces without acting (diagnostic)
priest-send --dry-run           # the metrics payload, rendered but not posted
priest-send                     # post every span not sent before to the dashboard
priest-contract-drift --scan <clone>   # contract vs the plugin AND vs real run rows
priest-run-state --validate <STATE.json>  # does one run's state still carry the shape priest reads
bash tests/run-all.sh           # every suite + the contract drift check
```

**When something breaks, it says so locally.** Every command records an unhandled
failure — and every error path its author wrote — to `~/.claude/priest/errors.jsonl`.
No configuration and no socket: the error log is local, and `priest-send` carries
only the metrics store — never this file.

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

**`/priest-crusher` typed directly still works exactly as it does under a dispatcher (AP3), and that survives priest becoming the main program.** The two ship together — the workflow lives at `plugins/priest-crusher/` and is never distributed alone, so the plugin may call an installed `priest-*` command — but nothing in `priest-crusher-plugin` may be made to require a **dispatched** run. How much it calls is measured rather than guessed: one executable reference, a test, and two runtime calls, both fail-open. The re-count command is published beside the figure in §6 of `docs/CONTRACT.md`.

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
| [`docs/USE-CASES.md`](docs/USE-CASES.md) | **Task size** — what one standard-size unit is, and R56–R61, which `bin/priest-decompose` enforces. Its other nine sections specified the quality measurement priest no longer takes, and say so. |
| [`docs/METRICS.md`](docs/METRICS.md) | **The whole of priest's telemetry**: time to handover, extra time after it, tokens per step. What replaced the five retired stores, why a row is a mark rather than a span, and why tokens are derived at read time rather than recorded. |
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

## Code

| Path | What it is |
|---|---|
| `lib/classify.jq` | The surface classifier. A pure function of one `STATE.json`; fails closed to `escalate`. Carries the plan-gate exception rule (R27). |
| `lib/observations.jq` · `lib/progress.jq` · `lib/findings.jq` · `lib/tokens.jq` | The other four plugin-shaped modules — the abnormality clauses, the phase ladder, the issue-feed extraction, and the names a tokens reading needs. `void-floor.jq` was the fifth and is retired with the Q4 reading. With `classify.jq` they are the only place in `lib/` or `bin/` where plugin knowledge is supposed to live; nothing enforces that any more (`docs/VISION.md` V3a). |
| `lib/priest-lib.sh` | The shared helpers every command sources — the store and run-root resolvers, the settings chain, the error recorder, the enumerator. |
| `bin/priest-shadow` | Enumerate → classify → print. It logged to `decisions.jsonl` until that corpus was retired; it now writes nothing at all, and `bin/priest-pending` reads it to answer what is blocked. The name is stale and is kept deliberately — renaming it reaches the notify trigger, two suites and four places in the `/priest` skill. |
| `bin/priest-send` | Posts the metrics reading to a dashboard. A command, never a hook. One row per step per run — wall clock, the pre/post-handover split, and the token figure — and nothing else: no decisions, no issue text, no bundle. `run` leaves as a salted-HMAC pseudonym unless `--identified`; the salt never leaves the machine. Fails closed on the transform and non-zero on a send that did not land. |
| `bin/priest-metrics` | **The whole of priest's telemetry.** `mark` appends one row per instant a run passes — a step's `start` or `end`, or the Phase-5 `handover`; `report` pairs them into spans, splits everything after the handover out as **extra time**, and derives tokens per span. It also prints the **clean handover rate** (with `n` and its interval; dispatched runs only today) and each run's escalation count. Marking costs one clock read and spawns nothing; the token figures cost a transcript rescan and are therefore derived at read time, outside the run, and skipped entirely by `--no-tokens`. No figure is invented — an unreadable span is withheld with a named reason, never `0`. See [`docs/METRICS.md`](docs/METRICS.md). |
| `bin/priest-pending` | What is blocked on a human right now. Writes nothing, not even the log. |
| `bin/priest-gate` | **One** run, and an exit code that IS the answer, so a caller branches on a number rather than parsing a line: `0` at a gate somebody is blocked on, `14` at a parked one that blocks nobody, `10` running, `11` finished, `12` crashed, `13` the classifier declined to say, `2`/`3` malformed/absent, `1` usage or dependency error. **`10` is the only code that means keep going**, so a poller loops while `$?` is 10 and branches on whatever it stops at — capturing it as `rc=0; priest-gate … || rc=$?`, since a bare `cmd; rc=$?` dies under a caller's `set -e` before it reads the status, and `until priest-gate …` stops only on `0` and would spin on the finished, crashed and parked runs that `11`/`12`/`14` exist to catch. The command's own header carries the loop. The sibling above and `priest-shadow` are clone-wide reports that exit 0 whether or not there is work, which is right for a report and useless for a predicate. It exists so a caller driving a run from outside a boundary learns about a gate from the run's own state rather than from the boundary's account of itself ([`docs/PIPELINE.md`](docs/PIPELINE.md), the gate relay). Adds no routing: `lib/classify.jq` decides and this maps its `surface`. Writes nothing. |
| `bin/priest-transcript` | What a dispatched run wrote into the main thread — blocks, prose lines, wait lines and stall turns, per dispatch and split by author. Counts only; it never prints transcript content. The only check here that reads what a run actually wrote. |
| `bin/priest-preflight` | The three Phase 0a checks as **one** command and one line — a newer release, the standing answer about it, contract drift. Exit 3 when something needs the human. `--verbatim <file>` keeps every check's full reading for the debug store, so the reading is filed rather than discarded. Exists because four correct commands with four correct `--quiet` flags still got composed into `bash` blocks: a flag governs a call site, and what was missing was a call site for the *question*. It ran a fourth, `priest-pending`, until **R66** dropped it — a blocked run is prior state, and its reading landed in front of the gates of a run it was not about. |
| `bin/priest-progress` | Where each run currently stands — ladder position, loop counters, and an uncapped elapsed-vs-estimate bar that is withheld rather than zeroed when the run clock cannot be believed. Writes nothing. `watch -n 10 priest-progress --repo <clone> --line` gives a live board: the output is ordered by the enumerator and byte-identical while nothing changes, so the screen only moves when a run does. |
| `bin/priest-contract-drift` | Checks the plugin pin, the enumerator's fields, the tier caps, and the fields the classifier routes on. `--scan <clone>` adds the half that matters: the same claims against real run rows, which is the only way to catch a field priest reads and nothing writes. |
| `bin/priest-tokens` | How many tokens a run has spent so far, **scoped to that run**. The plugin's usage hook already measured this correctly; invoked bare it sums every session transcript on the machine, which is the same shape and units as a run reading and so looks like an answer. This scopes it to the run's own window and reports `tokens_breakdown.output`. The figure is "tokens in this run's window", not "this run's tokens" — a wall-clock window catches whatever else the session did inside it — and the renderer says so rather than rounding up to a cleaner claim. **Not** a quality measure ([`docs/COST.md`](docs/COST.md)). |
| `bin/priest-report` | Every issue and insight a run recorded, as one row per item rather than the five tallies the envelope carried. Publishes `extracted` beside `seen` per source, so a partial extraction cannot read as complete coverage. Validates on write; decides nothing. `--bundle` supplies the priest-lurker bundle the run was seeded with, so the context gaps — the one part of the report whose evidence lives outside the run — are stated against what the run was actually given. Its `retro` and `final_review` fields are now permanently null: both stores are retired, and the keys are kept because consumers branch on `!= null`. |
| `bin/priest-decompose` | Validates a `priest-ripper` decomposition — its size verdict against `tasks[]`, that the ask was heavy enough to split at all (**R60**), and that no two tasks free to run at once declare the same file (**R61**). `--order` prints the dependency-derived run order in waves, as the *default* the human at the gate chooses from. Ships no `--approve` flag on purpose. |
| `bin/priest-context` · `bin/priest-route-sources` | The `priest-lurker` context bundle and its source routing. |
| `bin/priest-run-state` | Does a run's `STATE.json` still carry the shape priest reads? Checks presence **and** the declared type of every required field, both read out of `lib/schema/run-state.schema.json` rather than restated. The type half is the load-bearing one: `has("reopened")` is true for an explicit `null`, and `classify.jq` then reads that null as a real `0`, so a presence-only check accepted the one shape whose whole problem is that it cannot be read. A **shape** schema, not a total description of `STATE.json` — it declares five of ~26 top-level keys and refuses no undeclared one. Read-only, and it never edits the state it is handed. |
| `bin/priest-backup` | Copies the stores that cannot be reconstructed — now just `metrics.jsonl`, the five it used to carry having been retired — to `$HOME/.priest-backups/<UTC stamp>/`, outside the store so it survives the event it exists for. Deliberately skips `config.json`: it is re-obtainable, which is exactly what a measurement taken while a run was in flight is not. `--dry-run` and `--list`; no restore mode, because `cp -R` says what it does and overwriting a live corpus is the one irreversible thing this could do. A command a human types — it transmits nothing, and there is nothing that could. |
| `bin/priest-inquest` · `bin/priest-sustain` | Lifecycle and hygiene over the local stores. `census`, `purge` and the `handoff.jsonl` they read are retired. `inquest` reports a run whose branch has merged while its own state never reached `done` — a shipped run every completion-rate reading counts as stalled. Reported, never repaired: the fix is to resume the run, since editing its state from outside is forbidden. |
| `bin/priest-dispatch` · `bin/priest-attach` | The workspace record for one `/priest` invocation, and the reading that says where it stands. `dispatch` writes it (phase reached, the run's branch and worktree pointer, one entry per stage artifact, and — when `debug` is on — the timestamped captures and the TRACE/CONTEXT links of the debug store); `attach` reads it, the run's own live state through that pointer, then names the phase to re-enter. **Not a ledger** — a dispatch is not a decision (R49), nothing sends it, and no published rate is computed over it. `attach` writes nothing and resumes nothing: a resume is a human entering the worktree. `--seam` reads the whole store and publishes how much of the forward link is actually recorded — how many decomposition tasks can be traced to the run that implemented them. A reading, never a gate. |
| `bin/priest-amend` · `bin/priest-withhold` · `bin/priest-op` | Operator actions against a run, and **none writes the run's `STATE.json`** — that invariant is the point of them. `amend` validates an amended state, names the fields it would change, and emits the directive for the run to apply itself; `withhold` records an operator's hold and states plainly that priest cannot enforce a pause on a run it does not control; `op` records any operator action in the closed vocabulary, including the `suggestion-offered` / `suggestion-applied` pair Phase 3 writes so that "were priest's suggestions any good" has data behind it. All log to `operations.jsonl`, anchored to the clone the run lives in. It is the only ledger priest still writes besides `metrics.jsonl`, and **R49** is why it was never merged into the decisions corpus: an operator action is not a decision taken in a human's place. |
| `bin/priest-reconcile` | **Not implemented — refuses.** Only `--list` works. Reverting a run to an earlier gate has no snapshot source to revert to: the approval-time snapshots it would have reverted to were written by a command that is now retired, and they held a decision's inputs rather than run state. An earlier version printed a plan that read as progress and filed a ledger row claiming a revert at confidence 1.0. |
| `bin/priest-config` | Every setting, resolved, with the level each value came from. One registry, one precedence chain, and a working default for all of them — see [`docs/SETTINGS.md`](docs/SETTINGS.md). |
| `bin/priest-policy` · `bin/priest-plan-summary` | The routing policy as data, and the plan-gate summary priest judges. |
| `bin/priest-sound` | The short sound `/priest` plays where it stops — `Hero.aiff` once a dispatch finishes, `Submarine.aiff` wherever it needs you. Output from a run a human started, never a trigger: nothing schedules it and it cannot fire while priest is not running, so it narrows the open notifier question at `GOALS.md` §6 without closing it. Guarded to exit 0 and print nothing when there is no player, the player fails, or the file is missing; `notify_sound off` ends it. |
| `bin/priest-update` · `bin/priest-check-version` · `bin/priest-release` | Install-side version management. |
| `lib/schema/*.json` | The row and artifact shapes, pinned and versioned. Seven: `metrics`, `operations`, `dispatch`, `report`, `run-state`, `context-bundle`, `decomposition`. It was eleven — `decisions`, `retro`, `final-review`, `ledger-feedback` and `handoff` are retired with the corpus they described. |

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
