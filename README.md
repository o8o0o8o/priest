# priest

**An optional dispatcher for plugin workflows.** You type `/priest <task>`. It hands the task to a plugin's workflow, stands at every point where that workflow would stop and wait for a person, answers the ones its policy permits, escalates the ones it must not answer, and reports an analysis at the end.

`auto-task` is **adapter #1**, not the subject. `priest` core knows nothing about any specific plugin; everything plugin-specific lives in `adapters/<name>/`.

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
priest-pending --repo <clone>   # what is blocked on you right now
priest-analyze --repo <clone>   # what happened, and what was decided without you
priest-estimator --repo <clone> # how well each run's own cost estimate predicted itself
priest-rework --repo <clone>    # did a later change rewrite the lines a run added (Q1)
priest-final-review --tally     # how often a final review found the diff missed the ask (Q3)
priest-void-floor --repo <clone>  # runs whose own gates could not have failed (Q4)
priest-prior-art --repo <clone> --files <p>   # what earlier runs already parked about those files
priest-retro --repo <c> --run <br> --show   # why the loop ran as long as it did (2i)
priest-shadow --repo <clone>    # classify pending surfaces without acting (diagnostic)
priest-label --next             # label one decision blind, from the inputs priest had
priest-contract-drift --scan <clone>   # contract vs the plugin AND vs real run rows
bash tests/run-all.sh           # 1117 assertions across 19 suites + the drift check
```

**It never runs on its own.** `/priest` is a skill: it fires when you type it and at no other time. No hook, no cron, no launch agent — enforced by `tests/no-silent-invocation.test.sh`, not by this sentence.

**Updates.** `priest-check-version` prints one line when a newer release exists and
nothing otherwise; `priest-update` applies it. There is no background check — `priest`
ships no hooks, so `/priest` checks once at Phase 0 and otherwise only when asked.
A release is an annotated `vX.Y.Z` tag, cut by `priest-release patch|minor|major`,
which refuses to tag a tree whose suite fails.

`install.sh --check` reports what is linked, `--uninstall` removes it, `--prefix <dir>` picks a different target. It symlinks rather than copies (a copy of a repo under active development goes stale silently) and refuses to overwrite anything it does not own. Deliberately **not** a Claude Code plugin — see ROADMAP.

One knob worth knowing: `--stale-sec` (default 600) is how quiet an `auto-continue` run must be before `priest` reads it as crashed rather than in flight. A poller cannot see whether a turn is still alive, so this window is the only thing separating the two — and every row records the age it judged on, so a call can be disputed after the fact.

---

## What it is

`/auto-task` is a gated pipeline. Between plan-approval and the merge gate it runs unattended, but it still stops at a handful of documented **yield points** and waits for a human: approve this plan, grant another fix-loop round, this AC came back inconclusive, push or hold.

`priest` stands at those yield points. For each one it does one of three things:

```
decide(STATE.json) → answer(text) | escalate(payload) | park(reason)
```

- **answer** — resume the run with the decision, and record that it made it.
- **escalate** — a human is blocked-on now. Notify, keep the run warm, wait.
- **park** — stop this run, block nobody, leave it in the resume list.

It is **optional**: `/auto-task` works exactly as it does today with no dispatcher attached. `priest` is a caller, not a dependency. Nothing in `auto-task-plugin` may be made to require it.

## What it is not

- **Not a wrapper that re-implements the pipeline.** It reads the plugin's published state and resumes runs. It never edits the run's code itself.
- **Not a merge bot.** The merge gate is never auto-acked. Irreversibility stays human.
- **Not a plan-skipper.** Answering the Phase-1 gate from a separate process with a separate model is a *second opinion*. Setting `autonomy: autonomous` so the plugin approves its own plan is a *self-signature*. `priest` exists to be the former.

## Why it can work

The plugin already publishes a machine-readable interface built for exactly this — `expected_next_action` says *why* a run stopped, `assumptions[]` records every call made without a human, and the Surfacing protocol writes a decision-ready payload (why stopped · current state · suggested next move) at every stop. `priest` consumes that socket. It does not need the plugin to change.

The full field-level interface is in [`docs/CONTRACT.md`](docs/CONTRACT.md). It is the load-bearing document — read it before writing code.

## Docs

| File | What's in it |
|---|---|
| [`docs/CONTRACT.md`](docs/CONTRACT.md) | The `auto-task-plugin` interface: state fields, yield points, surface classes, artifacts. |
| [`docs/DESIGN.md`](docs/DESIGN.md) | The dispatcher loop, the decision function, the escalation ladder, calibration. |
| [`docs/ROADMAP.md`](docs/ROADMAP.md) | Build order. Each step gated on evidence from the previous one. |
| [`docs/RESEARCH.md`](docs/RESEARCH.md) | The prior art the design rests on, with the findings that shaped it. |

## Code

| Path | What it is |
|---|---|
| `adapters/auto-task/classify.jq` | The surface classifier. A pure function of one `STATE.json`; fails closed to `escalate`. Carries the plan-gate exception rule (R27). |
| `bin/priest-shadow` | Step 1. Enumerate → classify → log → do nothing. |
| `bin/priest-pending` | What is blocked on a human right now. Writes nothing, not even the log. |
| `bin/priest-decide` | Record a decision **at** the gate, before the run is resumed — with the verdict and a snapshot of the inputs. |
| `bin/priest-label` | Record what the human actually did, **blind**. The label is the other half of shadow mode. |
| `bin/priest-contract-drift` | Checks the plugin pin, the enumerator's fields, the tier caps, and the fields the classifier routes on. `--scan <clone>` adds the half that matters: the same claims against real run rows, which is the only way to catch a field priest reads and nothing writes. |
| `lib/schema/decisions.schema.json` | The `decisions.jsonl` row, pinned and versioned. |

## The one-line summary

Escalations are not the failure mode — they are the training data. Every escalation logs what `priest` *would* have decided; the human's answer is the label. Coverage grows from measured agreement, never from a model's self-reported confidence.

## It never runs on its own

`priest` executes when you type one of its commands, and at no other time. It ships no hook, no `hooks.json`, no settings fragment, no cron entry, no launch agent, and no shell-profile edit; `install.sh` only places executables on `PATH`. It is never invoked from inside an `/auto-task` run.

This is the other half of "optional", and the half that is easy to lose. A dispatcher that installs a trigger has stopped being optional whatever its README claims, because nobody chose it at the moment it acted — an automatic poll is indistinguishable from a dependency to the person whose run it touched.

Enforced by `tests/no-silent-invocation.test.sh` rather than by this paragraph.
