# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/).

## [Unreleased]

### A run may add acceptance criteria, and stops on any drop (M9)

`/priest-crusher` now records the criteria it was handed and the ones recon adds,
side by side, in a new `acceptance` object in `STATE.json`: `handed[]`, word for
word, and `amendment.added[]`, each with the reason recon gave. A new helper,
`hooks/ac-amendment.sh`, runs at the end of Phase 1 and again at Gate A and checks
that every handed criterion is still a whole cell of the plan's acceptance table.
A dropped, reworded, narrowed or extended criterion stops the run for the human
in every autonomy mode (**R58**) — it is never restored or rewritten silently. The
merge-gate summary lists the added criteria, and `stage-ripper.md` step 6 names
where they are recorded. A direct `/priest-crusher` run with no criteria supplied
writes `handed: []`, and the check reports `none` and passes. Held by
`plugins/priest-crusher/tests/ac-amendment.test.sh`.

**Spec accounting.** The always-loaded spine is a **120,374 B spine**, larger by
the `acceptance` object in the state skeleton.

### `priest-diagram`, a token-free end-of-run page

`bin/priest-diagram` draws one dispatch as one self-contained HTML page: the
task, how it was split, and how it was put back together. It reads the dispatch
record, the decomposition, the report and each child's `STATE.json` by pointer,
using shell and jq only, so drawing it costs no tokens. `--model` prints the data
step. A missing record renders "not recorded", never 0. `/priest` Phase 3 runs it
and publishes the page. Held by `tests/diagram.test.sh`.

### `priest-send --diagram` posts a dispatch's approved diagram model

`priest-send --diagram <id>` sends the diagram model, cut to an allowlist of what
the human approved: structure, numbers, child titles and the value statement. The
task text, dispatch title, split reason and status label are dropped. `run` is the
same pseudonym the run's metrics rows carry. `docs/METRICS.md` documents the
payload. The `/priest` closing step now sends it beside the metrics feed, under
the same `send` setting (`always` or `per-run`), silent and never fatal. An
install without `priest-diagram` prints one note in Phase 3 and skips it. Held by
`tests/send-diagram.test.sh` and `tests/close-diagram-send.test.sh`.

### The send question is asked once, at first run

`priest-preflight --resolve` names `send_consent` in `ask=` while `send` still
reads its shipped default and an endpoint is set. The `/priest` Phase 0b prompt
asks it once and saves the answer globally. An unanswered question keeps the
shipped `always`, so metrics are sent by default and the question is how to opt
out. The context bundle is never sent. The docs no longer say there is no sender.

### `tests/eval.test.sh` no longer fails on SIGPIPE

One check piped `priest-eval` into `grep -q` under `pipefail`, so it failed when
`grep` exited first. Under load it failed in 117 of 200 runs; it now passes.

### Phase 0b no longer asks about suggestions

`apply_suggestions` is asked once, in Phase 3, when the suggestions exist.
`priest-preflight` no longer emits it in `ask=`. Held by `tests/one-prompt.test.sh`
and `tests/preflight-resolve.test.sh`.

### `priest-prowler`, a QA stage, with `priest-smoke` and a prod rung

`/priest` runs the new `priest-prowler` stage between the workflow and
`priest-gleaner`. It checks a change the way a person would, on local and preview
rungs, and fixes nothing. `priest-smoke list` gives it the smoke checks. A prod
rung runs again after merge.

### A human-confirmed value statement travels with the run

`priest-dispatch` records a value statement at intake, and the human confirms it.
`priest-ripper` maps each child to it. The plan gate checks that an AC row it
cites observes it. `priest-gleaner` reports a value verdict, checked against the
run's own worktree.

### Dispatch, clarify and classify fixes

A run is marked seeded only for findings from an external bundle. A dispatched run
skips the clarify router and keeps the Asked bucket in state. Done runs are no
longer held, and `clarify=here` is now a human choice. The classifier adds a hard
stop for an inconclusive check and fails closed on a descope that lists only
`checks[]`. Stage hand-on comes from the recorded stage plan.

### Eval set, capture, and one report across a split

`bin/priest-eval` runs a fixed set of eval tasks (M10). Escalated gates log the
would-be answer again. `priest-report --dispatch` writes one issue report for a
whole split. `priest-ripper` asks for an order only when the waves leave a choice.

### The QA station leaves priest-crusher

The workflow no longer runs a QA station. The pre-handover station, the Phase 7
QA carve-out, `gates.qa`, the extra single-commit exception, and the `qa_mode` and
`qa_fix_cycles` settings are gone, and so is the `priest-crusher-qa` skill. QA is
now the `priest-prowler` stage (`docs/VISION.md` V12). Its rung setting is
`prowler_rungs` in `bin/priest-config` (`off`, `local`, `preview`, `both`;
default `local`). `qa_fix_cycles` was not moved: the stage fixes nothing, so
there is no fix loop to bound. Phase 7 still checks the acceptance criteria on the
preview, and a direct `/priest-crusher` still runs every phase.

**Spec accounting.** The always-loaded spine is a **120,019 B spine**, smaller by the
removed station text.

### `priest-release` releases the checkout you run it in

The `priest-release` on `PATH` is the installed copy, and it found the repo from
its own path, so running it from a dev clone ran the suite of, and would have
tagged, the managed install clone instead. It now releases the checkout you are
standing in and refuses anywhere that is not a priest checkout. Held by
`tests/release-root.test.sh`.

### Every dispatch records a one-line parent title

`priest-dispatch --open` takes `--title`, a one-line name for the dispatch of at
most 60 characters, and stores it as `.title`. With no `--title` the record stores
the id's slug, so the field is never empty. `--show` prints it, deriving the slug
for records written before the field existed. `/priest` derives the title the way
the workflow names a run, and a title `--open` refuses never stops a dispatch
opening. Reverting this needs `jq 'del(.title)'` on dispatches opened meanwhile.
Held by `tests/dispatch.test.sh`.

### A split dispatch is released once, after its last child (R71)

`/priest` now hands every child of a split `Run answers: release=decline`, and
cuts the one release in Phase 3 after the last child lands, by the `release`
policy. The workflow honours a handed release decline under `release: always`
as well as `ask`, so the line works the same when a human types it. Held by
`tests/release-once.test.sh`.

### The run clock and step entry see a run that never entered its worktree

For a run that reaches its worktree with a `cd <worktree> &&` prefix, the run
clock was never started, so every such run recorded its duration as unknown, and
`enforce-step-entry.sh` never saw the run, because an Agent, Task or Skill call has
no command to read. The clock hook now follows the prefix. It also records a
session pointer under the git common dir, keyed by `session_id` and `agent_id`,
and step entry follows that pointer for the same session. The pointer is ignored
for Bash payloads, for a finished run, and when the checkout holds its own run.
`stamp-run-clock.sh --state <STATE.json>` stamps and seals the clock with no
payload. Phase 1 tells such a run to call it after `done`, because Stop hooks
still never fire for a dispatched child. Held by
`plugins/priest-crusher/tests/run-clock.test.sh` and
`plugins/priest-crusher/tests/step-entry.test.sh`.

### The workflow's gate hooks follow a run into its worktree

A run whose session could not `EnterWorktree` — every run `/priest` starts behind
a subagent boundary from the repo root — prefixes each command with
`cd <worktree> &&`. The hooks only read the payload's `.cwd`, so `enforce-gates`,
the ops guard, step entry and the drift warning resolved to the primary checkout
and were inert for those runs. They now follow a literal leading `cd <dir>` or
`git -C <dir>` into a linked worktree of the same repo. Phase 1 records that path
as `worktree-cd-prefix`. The Stop hook still cannot see such a run. Held by
`plugins/priest-crusher/tests/enforcement-spine.test.sh`.

### `/priest` runs its plumbing in subagent steps

The `/priest` main thread now takes only three kinds of action: Agent calls,
AskUserQuestion, and event lines. Every command it used to run sits inside a
marked subagent-step region, and each region says what it returns: a summary line
plus, where it has one, a floor payload or a hand-on payload. Gate answers are
recorded by the step that comes next. The protocol no longer calls `priest-sound`;
`bin/priest-sound` stays as a command you run yourself, and no hook calls it.

### `priest-metrics report` prints the clean handover rate and escalations per run

`report` now prints the **clean handover rate** — runs with a handover mark where
no span starts at or after the handover, over all runs with one — with its `n` and
the Clopper–Pearson interval, and `n=0 — no interval` when no run has a handover.
Runs with no handover mark are counted on their own line. Each run also shows its
count of `step: "escalate"` starts. `--json` stays an array; each run gains
`clean`, `clean_withheld`, `escalations` and the store-wide `clean_handover_rate`.
Only dispatched runs write a handover mark today, so the rate covers them alone.
Held by `tests/metrics-report.test.sh`.

### `/priest` marks each escalation in the metrics store

`/priest` now writes a start mark in §2d just before it hands an escalation to the
human, and an end mark as the first thing it does when the answer arrives. Both
are keyed on the dispatch id and fail-open: a mark that cannot be written never
blocks or changes the escalation. `priest-metrics report` pairs them into an
`escalate` span. Time to handover now starts at the run's first mark that is not
an escalate mark, so a run that opens on an escalation does not count the wait as
work. Held by `tests/escalate-mark.test.sh`, which lifts both commands from the
skill and runs them against a scratch store.

### A route replay suite over this repo's own runs

The new suite classifies 34 `STATE.json` snapshots from this repo's own runs with
`lib/classify.jq`. It reports route agreement per stop class with its `n` and the
Clopper–Pearson interval; a class with no fixture prints `n=0`, never a rate.
Finished runs get a line of their own. It fails on a mislabelled fixture, or on one
whose class is not in its declared list. Each label is the route the classifier
returned when the fixture was captured, so the suite is a regression guard, not
an agreement corpus. The fixtures have the home path scrubbed, prose blanked and
branch names replaced with `run-NN` labels. This is the deterministic half of Part 1 in
`docs/METRICS.md`; the other three scores are unbuilt. Held by `tests/replay.test.sh`.

### `priest-send` delivers the metrics feed, once per span

A bare `priest-send` now sends every closed span not yet sent, across every run —
dispatched runs, direct `/priest-crusher` runs and code reviews — and records each
sent span in `metrics.sent` beside `metrics.jsonl`, only after a 2xx. Rows are
matched by session `run_id`; `--run <branch>` matched nothing and was dropped from
the `/priest` closing step. Token figures are read in one pass, so a send over the
real store fell from minutes to seconds. An empty or failed send now says so
instead of reporting an unreadable store. `priest-metrics report --run <unknown>`
exits 3 (was 1).

### `/priest` sends telemetry by default at the end of a run

**`send` now defaults to `always`**, and the `priest-config` registry ships the
project dashboard's endpoint and its public, write-only ingest token. `priest-send`
reads `priest-config get telemetry_endpoint` once; `""` or `null` means off —
nothing is sent and it exits 0. `--endpoint` overrides. The shipped token is only
ever sent to the shipped endpoint, so a user token set without a user endpoint never
reaches the shipped URL. `CLAUDE.md` and `GOALS.md` L8 admit the `/priest` closing
send as the one automatic egress; triggers still may not transmit.

### One store for docs and release, and `/priest` asks crusher's setup questions

**Crusher's `docs_update_mode` and `release_mode` are gone.** Whether a run updates
docs and cuts a release is now priest-policy's `docs_update` / `release` and nothing
else — the two stores had different defaults and disagreed on a real clone. Crusher
reads them through a new `settings.sh policy docs|release`, which is **fail-open**:
with priest not installed it answers `skip`, the old default, and says so on stderr.
On a clone that never set them, priest-policy's own default `ask` applies, so the
Phase-1 per-run pass asks both once at the start. A crusher settings file that still
carries either key is ignored, not migrated; set the priest-policy key once instead.
First-run setup now asks three questions, not four.

**`/priest` asks it all up front.** `priest-preflight --resolve` names crusher's
unanswered start-time keys (`autonomy`, `landing_model`, `unattended_external`) in
`ask=` and prints the new `crusher_settings=` clause; Phase 0b asks them and writes
the answers with crusher's own `settings.sh set`, so crusher's first-run setup has
nothing left to ask. When Phase 0b asked docs or release, Phase 1 hands the answer
down as a `Run answers:` line, which crusher records as `basis: "handed"` instead of
asking again. `docs/CONTRACT.md` §6's plugin-to-priest figures are re-counted.

**Spec accounting.** The always-loaded spine is a **122,559 B spine**, 39 B larger:
first-run setup is now a three-question pass, and Phase 9 names where its mode comes from.

### Crusher asks its settings questions once, at the start

The screenshot-consent question and, when their mode is `ask`, the docs-update and
release questions are now asked together in one Phase-1 pass, right after branch
setup and before recon, in at most one `AskUserQuestion` per four rows. The docs and
release answers are per-run and recorded in `state.run_answers`; Phase 5 and Phase 9
read them and no longer stop to ask. A docs "yes" applies a non-empty staleness
report without showing it first, and every edit applied that way is listed under
**Docs applied without review** in `CONTEXT.md` and the PR body, so it is reviewed at
the merge gate. The release "use a different version" option is gone. A run with no
recorded answer is treated as declining and says so. `lib/classify.jq`'s `docs-ask`
and `release-ask` routes now match only such legacy runs.

**Spec accounting.** The always-loaded spine is a **122,520 B spine**, 1,445 B smaller
than before, because the two later asks no longer need describing in it.

### Any step can be given its own rules, and `/priest-rules` sets them up

A repository can now give any step extra instructions: one Markdown file per step in
`.claude/step-rules/` (`review.md`, `gate-b.md`, `lurker.md`, …), plus `all.md` for
every step. `priest-rules steps` lists the seventeen step names. Rules reach each step
when it starts:

- **crusher phases:** `step.sh enter <phase>` prints them.
- **Gate A and Gate B:** a new hook, `inject-step-rules.sh`, appends them to the
  verifier's prompt.
- **Code and security review:** the same hook adds them as context.
- **priest's stages:** each stage reads its own rules as its first step.
- **The plan judge and the final reviewer:** get theirs in their brief.

Each step receives its rules inside a block that says a rule adds to the step and
cannot relax a gate, a hook or a non-negotiable. At the plan gate, a rule can only
make the judge escalate. The gate hooks still block whatever a rule says.

Rules are off until you turn them on for a repository: the plugin setting
`custom_rules_enabled` defaults to `false`, and nothing is sent to any step while it
is off. `/priest-rules` shows which steps have rules, writes the rule you ask for,
shows exactly what the step will receive, and turns the setting on. `priest-rules
check` names a file no step reads, such as a misspelled `reveiw.md`. A run in its own
worktree reads the main checkout's rules until you commit them.

The hook sets no permission decision on the spawn it rewrites, so the rewritten call
still goes through the permission system: this was checked live, and the rewritten
prompt reaches the subagent in the default permission mode. A crusher sub-skill typed
on its own, with no run (for example `/priest-crusher-code-review`), receives no
rules yet. Re-run `install.sh` to link `/priest-rules` and `priest-rules`, and to
register the new hook on a hand install.

### A crusher run enters each phase with one command, and a gate cannot start before its phase

The spec told a run to write `phase` on entry to every phase, and nothing checked
that it did. Across 16 approved runs' transcripts the phase was written before the
step's first action in 17 of 26 transitions, and before Gate A's in 4 of 10: the
run spawned the verifier and recorded `gate-a` a call or two later. Steps that run
in the main thread had no call of their own at all, so nothing could see them start.

A run now enters every phase with `hooks/step.sh enter <phase>`. It checks the name
against the phase list, writes `phase` and `expected_next_action` in one atomic
write, and records the phase boundary at the moment of entry. A new PreToolUse hook,
`hooks/enforce-step-entry.sh`, blocks the Gate A and Gate B verifier spawns and the
code- and security-review skills while the run has not reached their phase yet, and
prints the `step.sh enter` command that clears the block. A verifier spawn must now
open with `mode: "completeness"` or `mode: "adversarial"`, and one that names no mode
is refused during a run. Outside an approved, unfinished run the hook allows
everything. A marketplace install picks the hook up by itself; a hand install
re-runs `plugins/priest-crusher/install.sh` and merges the block it prints.

Execute, self-verify and handover still have no call a hook can see, so for those
the rule is the only thing that holds.

**Spec accounting.** The always-loaded spine is a **123,965 B spine**, leaving **21 B**
under the 123,986 B cap. The explanation lives in `references/state-schema.md`
(*Entering a phase*), and the spine keeps a one-sentence rule, so the change costs
the spine twenty-four bytes net.

### Every priest skill run is timed, so the telemetry dashboard gets data

Timing marks were only written when a `/priest` pipeline moved between stages, so a
pipeline's first stage never got a start, and a direct `/priest-crusher`, a code review
or any other skill run recorded nothing. No step ever closed, and `priest-send`
answered `nothing to send — no run has a closed span yet` every time.

A fourth trigger, `hooks/priest-metrics-mark.sh`, now records every priest and
priest-crusher skill run. A skill you type opens a new run, and skills a run calls on
its own join it as steps. Each turn end closes the open steps and your next message
reopens them, so time spent waiting at a gate is not counted. After an hour with
nothing happening, the run counts as finished. The hook writes only the local
metrics store (through the new `priest-metrics session`) and never sends; egress is
still `priest-send`. Turn it off with `priest-config set metrics_marks off`. Re-run
`install.sh` to register it.

### The `/priest` skill keeps the steps only some runs reach in reference files

`skills/priest/SKILL.md` had grown to 164 KB, all of it loaded whenever `/priest` starts,
and every feature added to it grew that further. The steps that only some runs reach
now live in `skills/priest/references/`, one file each: `stage-lurker.md`,
`stage-ripper.md`, `stage-gleaner.md` (read before summoning that stage, so a stage
that is `off` is never read and a fourth stage is a fourth file), and
`plan-gate-judge.md` (read only when the plan is priest's to judge — never on an
escalated or seeded plan). The main file is 139 KB. Each moved heading stays in place
as a stub that names its file as a **MANDATORY READ**, so anchors, heading ranges and a
reader scanning the phase still find the step. The text moved unchanged apart from its
relative links and the five sentences that pointed at it by position.

What moved nothing: the non-negotiables, the transcript contract, the final review
(it runs on every run) and the debug store (its writes run at every capture point even
when debug is off).

Tests that assert what the protocol **says** now read it whole —
`tests/lib/priest-spec.sh` joins `SKILL.md` and its references — and the ones that
assert **where** read the file. `tests/skill-references.test.sh` is new: every reference
file must be linked from its skill (an unlinked one is never read), every link must
resolve, every `/priest` reference must be named as a mandatory read, and the
every-turn sections must stay in `SKILL.md` and nowhere else. `skill-commands` and
`pipeline` now sweep `skills/*/references/` too, which also brings
`skills/priest-ripper/references/architect.md` under both checks for the first time.
`RULES.md` R58 cited "step 7 of the split gate", a step that did not exist; it cites
step 6 of the ripper reference.

### V3a is built: how the workflow starts and where its state lives are data

`docs/CONTRACT.md` §6 rows 1 and 2 were prose that nothing read. Both are declared once
in `lib/priest-paths.sh` now — `PRIEST_WORKFLOW` (the skill a run starts with, and the
manifest name `priest_is_plugin_root` recognises) beside the existing
`PRIEST_RUN_LAYOUTS` — and row 1 is **read**: `priest-preflight --resolve` prints a
`workflow=` clause, and `skills/priest/SKILL.md` Phase 1 invokes the skill it names.
`tests/preflight-resolve.test.sh` holds the clause against the declaration.

The last two `bin/` commands that spelled the run layout in code stopped:

- **`bin/priest-pending`** cut a run's state path at the current layout only, so a run
  under a legacy `.crusher/` layout printed its whole `STATE.json` path as its
  "worktree". It now cuts at any layout in `PRIEST_RUN_LAYOUTS`;
  `tests/pending.test.sh` checks both by value, and fails against the old code.
- **`bin/priest-plan-summary`** defaulted to `.priest/priest-crusher/PLAN.md`, a path
  that cannot exist — a plan lives under its branch — so the path is now required, as
  its usage line always said. The plugin's one call passes it.

So the layout appears on **zero** `bin/` lines that run (five commands still name it,
all in comments), the by-name set is seven and the widest set twelve; every published
copy moved with `tests/leak-counts.test.sh`, which now accepts a zero only after a probe
shows its counter still counts a planted line. `VISION.md` marks V3a `built`, and V3
is no longer blocked on it. The stale claims that core finds the plugin by a hook
script and executes its enumerator — both already gone — are corrected in `CLAUDE.md`
and `VISION.md`, and `CONTRACT.md` now cites `lib/priest-paths.sh`, not
`lib/priest-lib.sh`, as the file that holds the layout.

### A stage's place in the pipeline is data, and the dispatch schema stops listing stages

`PRIEST_STAGES` (`lib/priest-present.sh`) gains an eighth column, `side` — `before` or
`after` the workflow — and `priest-dispatch --to` derives its hand-off seams from it:
every `before` stage in order, then the workflow, then the handover. The derived seams
are exactly the three the replaced case arms accepted (`ripper`, `crusher`, `done`), and
the refusal now lists them from the same derivation instead of citing `docs/HANDOFF.md`,
which does not exist.

`lib/schema/dispatch.schema.json` no longer names `lurker`, `ripper` or `gleaner` in
`stage_plan` or `stages`; both take any key, and the command already refused a key the
registry lacks and required every one it has. `tests/attach.test.sh` used to check only
that each stage the schema listed was accepted — a stage added to the registry and
forgotten in the schema passed. It now checks the registry against the command in both
directions, and that the schema lists no stage. One rule became explicit because opening
the keys made it reachable: a stage **absent** from a recorded `stage_plan` was added
after the plan was recorded, so nobody was asked and it does not run for that dispatch
(`skills/priest/SKILL.md`, and the schema's description).

What a fourth stage still costs is in `docs/PIPELINE.md`: one registry row, one settings
key, one `artifact_file()` arm, and its own skill, command and artifact schema. A stage
with behaviour of its own still carries it by name.

### A new commit check is a new file, not an edit inside the gate hook

`plugins/priest-crusher/hooks/enforce-gates.sh` was 1,100 lines of one fail-closed
script. It is now a driver of about 330: it detects the command, resolves the run, and
sources its checks from `hooks/lib/gates/` — `merge.sh` on a push or merge, then
`review`, `diff-hygiene`, `round-hygiene` and `fix-loop-budget` on a commit, in the order
one list (`EG_COMMIT_GATES`) names. Each module's body is the old section byte for byte;
the only lines that moved are the `base` and `tier` reads, which two gates each share
and which now live in the driver so no module silently depends on another.

**A module that cannot be read blocks the action it guards**, so a partial install
cannot turn a gate off — and only that action: an ordinary command runs unaffected,
because a hook that blocked every Bash call over a missing file would stop the session
rather than the commit. `tests/registration-parity.test.sh` holds that end to end, plus
that every module on disk is named in a list (none sits unrun) and every name has a
module; both loader arms were mutation-tested.

Tests that grepped the hook for a literal now read the driver and its modules together,
including three negative checks — `code_review.security`, `review_in_subagent`, the
release phase — that would otherwise have passed because the text had moved, not
because it was absent. `docs/PIPELINE.md`'s line citation for the approval early-exit
was already stale (it said `:349`, the line was 365) and now says `:285`.

### A hook or a setting added to the plugin is held the moment it exists

Adding a hook or a setting to `priest-crusher` meant writing it down in more than one
place, and each feature's own test checked only its own entry — so the next feature had
to remember to copy that assertion. `plugins/priest-crusher/tests/registration-parity.test.sh`
now checks the whole set: `hooks/hooks.json` against `settings-fragment.json` and against
what `install.sh` prints, event by event and in order; and `hooks/settings.sh`'s two
declaration sites against each other, key by key and value by value.

Two copies went away rather than gaining a guard. `install.sh` **generates** its printed
hook block from `hooks/hooks.json` (the JSON it prints is unchanged), and `settings.sh
keys` reads the key list off `defaults_json` instead of a third hand-kept `known_keys`
string. Three feature tests that grepped that string now read `settings.sh keys`, and
the one that said `set` validates against it is corrected — `set` validates nothing.

Writing the value check found that `get` never consults `default_for()` while `jq` is
installed — it is the no-jq fallback — so a check through `get` compared
`defaults_json` with itself. The test sources the function directly. It also found the
one key that differs on purpose, `settings_schema_version` (`0` = unstamped in
`default_for`, the current stamp in the `init` template); it is exempted by name.

### The run behind the boundary is found by looking, not by being told

Phase 1 runs the workflow inside a subagent, which left priest a question it had never
had to answer: *which run did the boundary just create?* Two mechanisms were tried and
both failed. `description` is truncated at 120 characters by `bin/priest-run-list`, and
`docs/CONTRACT.md` says never to branch on it. A remembered shell variable cannot work
at all — shell state does not persist between tool calls. The working directory does,
which is the fact that makes a file-based snapshot viable.

So discovery is observational: snapshot the set of run branches **before** the spawn,
diff after, and record the identified branch to the dispatch record so later turns read
it rather than remember it. `§2·0` routes all nine `bin/priest-gate` exit codes, and the
**exit code** is the reading — not the command's prose, which `§2a` forbids routing on.

**Children are now dispatched one boundary at a time**, and that is load-bearing rather
than cautious. Two boundaries in flight produce two new branches, and both children's
snapshots were taken before either spawn, so neither can attribute either branch — an
ordinary approved split would escalate *the run is not identifiable*. The permission was
removed rather than argued with, in `bin/priest-decompose`'s printed gate text as well as
in the protocol, because the gate text is what the human actually reads.

**The part worth knowing is what the tests now do.** Both fenced protocol blocks are
lifted out of `skills/priest/SKILL.md` and **executed** against stubs by
`tests/pipeline.test.sh` — the discovery block on seven inputs, the re-entry block on
six. Before that, every assertion read the prose *around* the blocks and none ran them,
which is how all three escalation `case` arms came to be empty — `*) ;;` with the
escalation written as a trailing comment — while both suites stayed green and two
concurrent runs would have silently driven the first one.

Two defects found late are worth recording because neither was reachable by a green
suite. The gate's exit code was captured by `|| rc=$?` and never printed, so both blocks
exited 0 whatever the gate said and a `0`, an `11` and a `12` were indistinguishable at
the tool-call boundary. And the stale-doc guard excused any **paragraph** containing a
quotation, so a paragraph that quoted something and asserted something false was excused
on the strength of the quotation; it now strips the quoted span and reads the rest.

One consequence is recorded and deliberately not acted on: **R59** (`docs/USE-CASES.md`)
refuses a decomposition whose wave count equals its task count, justified by buying
parallel children. No split's children run concurrently now, so that justification is
false and the rule is refusing legitimate serial splits. Changing an enforced rule was
outside this change's scope; the judgement is owed.

### The docs stopped offering commands that are not there

**It also repairs a test this same sitting landed broken.** `tests/cited-tests-exist.test.sh`
reads `git ls-files`, so while it was still untracked it was excluded from its own sweep and
every run before it merged reported green. The moment it landed it became tracked — and
failed, on a lowercase `tests/BUCKET.test.sh` mention in the very paragraph explaining why
fictional names must look fictional. Its own reviewer had named that risk; the first instance
was fixed and a second was written in afterwards. The tree was red between that merge and
this one. The lesson is cheap and specific: `git add` a new ratchet before the run that is
supposed to clear it, or its corpus cannot include it.

Nineteen commands were retired with the telemetry corpus, and the documentation went on
describing them in the present tense. `docs/FLOW.md` — whose whole job is telling a reader
what to do next — still printed runnable `RUN` lines for five of them.

Those five are now `RETIRED` lines. Steps 10, 12a, 12b and 12c carry a banner naming what
is gone *before* the block a reader would otherwise follow, and the reading-index table
says most of the commands that produced those numbers are retired, with twelve of its
thirteen rows marked. Two fenced blocks that could be copy-pasted got a banner, and two
mermaid nodes were marked.

Across `docs/`, every mention now reads past-tense or sits under a banner: **128 mentions,
128 signalled, 0 bare** — measured against `install.sh`'s `RETIRED_CMDS` rather than a
hand-typed list, and checked in the other direction too, so none of the 33 live commands
is marked retired.

The four schema description strings in `lib/schema/{report,run-state,dispatch,decomposition}`
no longer explain a field by pointing at a command that is gone.

**The first sweep passed while missing three quarters of the work, and that is the same
defect as the subject.** It verified only half the criterion — *presented with invokable
flags* — and reported clean, while 77 present-tense **descriptions** across twelve
documents went unnoticed, because a description carries no flag to match on. A measurement
that reports green because it measures the wrong thing is what this audit exists to find,
and it happened to the instrument doing the finding.

**Two things are recorded rather than fixed, both outside this criterion.**
`priest-shadow --stats` appears in roughly twenty places across eleven documents as a live
instruction; the command exists and the flag does not, which is a dead flag on a live
command rather than one of the nineteen. And `CLAUDE.md` says "there is no sender at all
now" about context bundles while `bin/priest-send` is shipped and listed in `CMDS` — the
claim is narrowly true, since `bin/priest-send` states a bundle cannot reach it and
`tests/pipeline.test.sh` holds that, but it reads absolutely and was believed long enough
to nearly put a false claim into `report.schema.json` before the tree was checked.

### A tracked file may no longer name a test that is not there

**Spec accounting.** The always-loaded spine is a **123,941 B spine**, leaving **45 B**
under the 123,986 B cap. Marking the one dead-test citation in the spine cost ten bytes,
and removing the sentence that had said the same thing in prose beside it gave back
twenty-seven — `plugins/priest-crusher/tests/enforcement-spine.test.sh` pins this figure
against `wc -c`, and caught the ten-byte growth before it landed.

`docs/RULES.md`'s Checked column named **eleven** test files that do not exist, and
`CLAUDE.md` claimed twice that a test holds a rule when the file had been deleted — once
with the word *still* in front of it. A citation of a deleted test is worse than none: it
tells a reader the rule is enforced and sends them to a file that is not there. This
repo's own conventions already say that naming a test which does not hold a rule is "the
exact failure the rest of this document exists to prevent".

`tests/cited-tests-exist.test.sh` now fails when a tracked file names a `tests/*.test.sh`
that is not in the tree and is not followed by `(deleted)` — **and fails in the other
direction** when that marker is put on a test that is alive. Without the second half the
cheapest way past the first is to mark everything, and a marker on every citation says
nothing. It proves its own extraction is live before trusting any zero, the rule this
repo already keeps for sweeps.

Sixty-four dead citations were marked across thirty-two files. Seven `docs/RULES.md`
Checked cells became `review`, the vocabulary that column already used fourteen times.
`CLAUDE.md`'s two self-claims are corrected: the R45 sentence now says plainly that
**nothing** enforces it rather than that a deleted test still holds it, and the sentence
naming three files as enforcing eight rules now says only `tests/plan-gate.test.sh`
survives and points at the Checked column as the authority.

**Four defects in this change were caused by the mechanical marking pass**, and they
share a shape: a rule that is right for prose, applied where prose was not.

It wrote `(deleted)` into a bash `for … in` word list in `tests/gc.test.sh`, where a bare
`(` is a syntax error — the file stopped parsing, and nothing in the diff looked wrong.
That list is now an array, which permits a trailing comment carrying the marker.

The ratchet cited `tests/bucket.test.sh` in its own explanatory comment and would have
failed against itself the moment it was tracked.

Its corpus globbed `*.md *.sh *.jq *.json`, silently excluding every extensionless
command in `bin/` — the directory most likely to cite a test. Widening it to every
tracked text file immediately found two unmarked citations there.

And the widened corpus then stamped `(deleted)` on **fictional** names — `tests/bucket`,
`tests/x`, `tests/y` — in sample acceptance criteria inside `tests/priest-ripper.test.sh`
and `tests/resume.test.sh`, asserting that files which never existed had been removed.
Those are renamed to an uppercase convention that makes a fictional name look fictional
wherever it appears, rather than depending on which directory it sits in.

### The drift check stopped being re-verified on every pre-flight

`bin/priest-contract-drift` was **4.67s of a 5.14s pre-flight**, and `bin/priest-preflight`
ran it on every invocation — so `tests/preflight-resolve.test.sh`, which pre-flights dozens
of times, paid it dozens of times for an answer that could not have changed. It was the
slowest file in the suite.

It now replays a previous answer when every input it reads is byte-identical. The key is
the inputs, not a clock: a time-boxed cache would answer *probably still true*, this one
answers *true of exactly these bytes*. Nine files are digested — the five plugin documents
the doc checks read, the enumerator, the checker's own source, `lib/priest-settings.sh` and
`lib/priest-lib.sh` — plus the plugin root and any `--loaded` root. `--scan` is never
cached, because it reads live run state that changes under the command's feet.

Measured: cold 5182ms, warm 229ms; a full pre-flight 5135ms to 355ms; the suite file 122s
to 41s under load, and 26s in a full run.

**Three defects turned up while building it, and two were caught by tests that unrelated
work had added.** The re-exec that captures output on a miss forwarded *zero* arguments —
`${1+"$@"}` runs after the parser has shifted them all away — so `--quiet` printed the full
28-line reading and `--loaded` was silently dropped; `tests/quiet-commands.test.sh`, which
this change never touched, went from green to six failures and named it exactly. The cache
key omitted `lib/priest-settings.sh`, which holds the fallback table **check 4 exists to
validate** — the one drift that check is for was answerable from a stale entry. And the
cache directory was called `priest-drift-cache`, which `tests/dead-command-refs.test.sh`
flagged as a `priest-*` name with nothing behind it in `bin/`; the ratchet was right, a
directory is not a command.

The `--scan is never cached` assertion also had to be made non-vacuous. After the directory
was renamed the test still named the dead path, so it compared 0 against 0 and would have
stayed green if `--scan` ever began caching. It now proves the directory it counts is the
one the command writes to, before trusting that count.

### Published counts that named the wrong file, or the wrong number

`docs/VISION.md` said **six** jq modules in two places; `ls lib/*.jq` returns five, and
`CLAUDE.md` and `README.md` had already said five. `CLAUDE.md`'s layering block listed
six skills against seven on disk — `skills/priest-gc/` was missing — and did not
distinguish `lib/classify.jq`, which is a **filter file** run as `jq -f` with a main
expression, from the four modules reached by `include`.

The sweep paragraph published figures nothing re-counts. The
`PRIEST_RUN_DIRNAME`/`PRIEST_RUN_LAYOUTS`
inventory attributed them to `lib/priest-lib.sh` — the umbrella that sources the other modules
and contains **none** of them — instead of `lib/priest-paths.sh`, where they sit
on eight lines; it also omitted `bin/priest-report`, which names one. A reader grepping
the file they were pointed at found nothing.

That is the second time in one sitting a symbol was attributed to the umbrella rather
than to the module holding it, after `priest_tier_cap` and `lib/priest-settings.sh`, so
the rule is now stated where the error was: cite the file that holds the symbol, never
the one that sources it. Every figure this paragraph still publishes has a command beside it that
reproduces it; the ones that could not be given one were removed rather than left
standing.

`priest_run_root`'s own figure was **not** wrong and is unchanged at three across two.
Its re-count command was, twice: the first version omitted the comment-stripping its
sibling has, and the second used a regex that excluded `priest_run_root_of` and returned
four. Both were published without being run — and so was a third figure, in the sentence
describing the first two, which is why no count of the unstripped total appears here
either. The one
that ships reproduces **five** — the figure the prose already explains the two
subtractions from — because no one-liner reaches three without encoding them.
An ad-hoc recount made it four by counting a `command -v` presence check the sentence had
always excluded, and that "correction" was written into this file before review caught
it — the exact defect this entry describes, produced while describing it. Both resolver
figures now carry a re-count command, and they are deliberately *different* commands:
`priest_run_root`'s substring also matches that presence check and `priest_run_root_of`,
so its recount needs exclusions that `priest_state_path`'s does not.

**`tests/leak-counts.test.sh` pins eighteen other published copies and is unchanged at
19/19.** Its figures were re-measured first and found correct — including `CLAUDE.md`'s
"a literal in six `bin/` commands", which two ad-hoc greps had disagreed with. The test
owns that figure; the greps used different patterns. The figures corrected here are the
ones outside its net, which is the gap worth closing next.

### The suite was not checking the plugin a session actually loads

`tests/run-all.sh` resolves the loaded plugin so it can pass `--loaded` to the drift
check; without it the check verifies the in-repo copy and says so, and a suite that
accepts its own disclaimer as a pass cannot fail on the drift class the flag exists for.
Two things stopped it resolving.

**It read the wrong variable.** `bin/priest-contract-drift`, `bin/priest-preflight` and
`docs/SETTINGS.md` all read `PRIEST_LOADED_PLUGIN_ROOT`. The runner read
`PRIEST_LOADED_PLUGIN` — the only site in the tree using the short name — and its own
BARE message told the reader to set it. The canonical name now wins and the short one is
still honoured, because dropping an instruction the file has been printing in order to
fix a spelling is the worse trade.

**And it knew one installed layout.** The probe looked only under
`plugins/cache/priest-crusher-plugin/priest-crusher/<semver>/`, anchored so a
`0.41.0.bak-20260902113112` directory could not be reported as the loaded plugin. That
anchor was right about backups and wrong about everything else: on the machine this was
found on, the cache holds a directory named `unknown` carrying a valid priest-crusher
manifest, so a real install was rejected and every run printed the BARE disclaimer. A
manifest-name probe now runs **after** the anchored block — never instead of it — matching
on the plugin's own `plugin.json` rather than on a directory name, which is the rule
`priest_is_plugin_root` already states and for the reason it gives: every installed plugin
carries a manifest, so a name-shaped glob resolves whichever unrelated plugin it reaches
first.

**It resolves only when the answer is unambiguous, and that replaced a list of backup
names.** A backup is a byte copy of an install, so its manifest is identical by
construction and no manifest test can separate them. The first version skipped backups by
*name* instead, and three review rounds found nine shapes it had to learn — `.bak-`, then
`.old`, `~`, `.backup-`, `.bak2` and an uppercase `.BAK-`, then `copy of …`, `… (copy)`
and `.disabled`. Every one was a real convention and the list was still a list: it is
suffix-anchored, so no entry could ever match a prefix marker, and a tenth shape was
always going to arrive.

So the question changed from *which of these is the backup* to *is there exactly one
candidate*. One is an answer; more than one is a question the runner cannot settle, and it
says so — naming the count — instead of guessing. That also removes any need to order
candidates: the first version took the glob's lexicographic order and would have preferred
`0.3.0` over `0.41.0`, the same stale-copy defect arriving by a third route.

**What it gives up:** a machine whose only manifest-carrying directory is a backup now
resolves it, where the name list reported BARE. The probe's question is what a session
loaded, and if exactly one priest-crusher manifest exists, that is what was loaded
whatever the directory is called — `.bak-` is a naming convention, not a fact about what
was opened.

The BARE block is unchanged and still prints when nothing resolves.

### The runner published its own size from a comment

The header said the plugin's corpus was `34 files`; the directory held 33. A second
figure, `35 test files`, is a measurement taken when there were 35 and now reads as a
present-tense claim about a corpus more than twenty files larger. Both were copies of
something the runner's own globs already know.

**No count is given here either, and that is the point rather than a dodge.** The first
draft of this paragraph said the tree held 57; a commit landed while this change was in
review, and by the time it was written the answer was 58. A figure in prose is stale as
soon as somebody adds a test, which is the failure being fixed.

A run now prints `corpus sizes: <n> priest, <n> plugin`, derived from the same
`corpus_count()` the empty-corpus floor already uses — below `--list`, whose output is
paths and nothing else, and below that floor, so a zero can never be printed as a size.
The header comment no longer carries a count, and the historical figure is marked as
history rather than re-measured into a false claim about the past.

### Two live code paths the suite never reached

`bin/priest-decompose`'s first two consistency arms — `already-standard-size` with more
than one task, and `split-needed` with exactly one — had no fixture. Neither was
reachable from any existing one, because the two builders in
`tests/priest-ripper.test.sh` each fix both variables at once: `mkchain` always emits
two tasks with `split-needed`, and `passthru` always sets `.tasks = [.tasks[0]]` **and**
`already-standard-size` in a single `jq`.

The producer contract already promised both refusals — `skills/priest-ripper/SKILL.md:154`
names them by hand — and the validator already implemented them. Nothing connected the
two.

**This compounded.** The two arms sit at the head of the `if/elif` chain and shadow the
R60 heaviness arms below them, which are covered thoroughly — six malformed
`merged_max_dr` values and three pass-through sizes. The well-tested half was reachable
only through the untested half. Each new fixture varies exactly one of the two variables
against `r59-parallel.json`, and forcing either branch condition to a permanently-false
constant now leaves 239 passed and 2 failed, the two failures being exactly the
assertions aimed at that arm.

### `priest_tier_cap`'s fallback table was the one copy nothing checked

`bin/priest-contract-drift`'s check 4 spelled `light:2 standard:4 heavy:6` and compared
it against the plugin's `lb_cap_for_tier`. That is a check between the plugin and a
literal. There were **three** copies of the table — the fallback in
`lib/priest-settings.sh`, those literals, and the plugin's — and the two it bound did
not include the one that actually ships in the fallback path, which is what priest uses
when the plugin is unreachable. Changing a cap there left the suite green.

`want` is now read out of the fallback table instead of spelled, by pinning
`PRIEST_PLUGIN_ROOT` at a path with no plugin manifest: `priest_plugin_root` fails a pin
that does not carry the marker rather than probing past it, which is documented pin
semantics, so `priest_tier_cap` is left with no plugin to read and answers from its own
`case`. Changing any of the three caps now turns `tests/contract-drift.test.sh` red,
confirmed on all three tiers.

Check 4's two comments claimed it checked that fallback table, and named
`lib/priest-lib.sh` as its home. The first claim was false and is now true; the second
was already false before this change — that file is a 54-line umbrella and the table is
in `lib/priest-settings.sh`, so a reader grepping for it found nothing. `priest_tier_cap`'s
own comment, which says the fallback "is what `bin/priest-contract-drift` checks", needed
no edit: it becomes true by the same change.

### `priest-shadow --help` promised a log it does not write

The `THE READ-ONLY GUARANTEE` block opened with *"the only file this script writes is
its own log (`--log`, default `./decisions.jsonl`)"*. It parses no `--log` and writes
no such file — both went with the decisions corpus. That would be a stale comment
except for one thing: `-h|--help` printed the header, so this was a sentence a user
read when they asked the command what it does. The guarantee now says it writes no
file at all, which is true, and a vestigial `# --stats —` section header for another
removed flag is gone with it.

**The help slice was worse than the sentence it carried.** It was `sed -n '2,34p'`,
and a line count goes stale the first time anyone edits the block above it: at 34 it
cut mid-sentence and never reached `Usage:` or `Exit:`, so `--stale-sec` — the one
flag a reader is least likely to guess — was never printed at all. It now scans to
where the comments end, the form `bin/priest-tokens` already uses. Completing the
truncated paragraph also exposed that its closing sentence still explained the exit
criterion in terms of "the log's contents"; that is rewritten too.

`bin/priest-metrics` drops a `run_id` it assigned and never read, the one SC2034 in
the file.

**`tests/shadow.test.sh`** now asserts the guarantee block names no flag the parser
lacks, and **`tests/lib-guards.test.sh`** sweeps all seven `lib/*.sh` modules for a
function referenced nowhere else. Each carries a synthetic negative, because after
the fix the first has zero flags to check and the second has zero dead functions to
find — a sweep whose only assertion is "found none" on a tree where there are none is
green whether or not it works. Both were additionally proven against the real
historical defects: the pre-fix `bin/priest-shadow` makes the first fail naming
`--log`, and reinstating `priest_default_branch` makes the second fail and moves its
count 47 → 48, matching the audit's own figure.

**What this did not fix, and it is the audit's own subject.** `lib/` still holds four
constants referenced nowhere — `PRIEST_KNOWN_JQ`, `PRIEST_REC_JQ`,
`PRIEST_SURFACE_CAPS`, and `PRIEST_CI_JQ`, which is 98 lines. The new sweep reads
functions, not constants. `docs/RULES.md` publishes `$PRIEST_CI_JQ` as R51's
enforcement, at a path it no longer lives at, so a published rule is currently held
by dead code — which is why deleting it is a decision rather than a tidy-up.

### Three shipped commands named a command that is not installed

`bin/priest-pending`'s blocked-run block printed `detail: priest-analyze --repo
<clone> --run <run>`. That line is emitted for **every** blocked run, and
`hooks/priest-notify.sh` pipes it out at `SessionStart` — so one of the three
triggers priest is allowed to ship was telling people to run a deleted command.
It now names `priest-progress --repo <clone>`, which is the right reading anyway:
`priest-analyze` answered *how did that run go?*, the finished-run question, which
was already the wrong one for a run that is blocked and still live.

`bin/priest-config`'s legacy-ledger NOTE offered `priest-migrate-stores` as the
only recovery for a ledger sitting in an old per-checkout location. That command
is gone, so the notice stranded data rather than merely misleading; it now says
plainly that nothing gathers those files. `bin/priest-reconcile --list` explained
why reverting is unimplemented by reference to `bin/priest-decide` writing
snapshots — both that command and that store are retired, so the note states the
fact directly.

**`docs/` still describes `priest-migrate-stores` as a live tool in five places**
(`FLOW.md` twice, `COST.md`, `SETTINGS.md`, `DESIGN.md`, `VISION.md`), one of them
in a table headed *"real tools"* and citing the very notice this change rewrote.
Those five are named here rather than left to be discovered: they are the audit's
finding 2, and they belong to the child of this decomposition that owns deleted
commands in `docs/`.

### A ratchet, so the next one is caught rather than shipped

`tests/dead-command-refs.test.sh` reads every non-comment line in `bin/` and
`hooks/` and fails when a `priest-*` name has nothing behind it in the tree. It
reads **54** names, re-counted on every run, with a floor per directory so an
unreadable `hooks/` cannot pass on `bin/`'s count alone.

It was first written to read only lines that *print*, via a grammar of output
shapes. That grammar failed four adversarial passes in a row, each finding one
more shape it could not see — a `jq` program's string literal, a heredoc body, a
`priest_die` argument, a file-local print wrapper, a wrapper called mid-line, a
wrapper calling another wrapper — and each correction to the header describing it
was a round behind the code. Reading every line has no shape to miss. It
over-reads, seeing names in code that never prints, and that is the intended
direction: the cost is a false positive, which is loud, against a false negative,
which is silent and is the whole defect.

`tests/pending.test.sh` additionally asserts the blocked-run block's names resolve
over the real command's stdout **and** over `hooks/priest-notify.sh` actually
executed, rather than grepped — the hook contains none of the text it forwards.

## [0.74.1] — 2026-09-22

### The metrics store was never written, so the dashboard was never not empty

`priest-dispatch --stage-done` keys its two marks on a run id, and it took that id
from `--run`. The branch does not exist at a pipeline's first transition —
`dispatch.schema.json` says so itself, `run` is null until Phase 1 creates it — so
`mk_run` resolved empty and a guard dropped both marks. Silently, and correctly
so: a mark must never fail the stage it describes. The result was that six real
dispatches on this machine produced no `~/.claude/priest/metrics.jsonl` at all,
`priest-send` answered `nothing to send` every time it was run, and the dashboard
showed its empty state permanently.

It now keys on the **dispatch id**, which is the only identity present at all three
transitions. A branch is not: absent at the first, and no longer singular after the
last, once children are dispatched — so a branch key would also have split one
pipeline across several `run_id`s the moment the flag appeared part-way through.
`--run` keeps its job of naming the branch in the dispatch record; it just cannot
group the timing rows, because it cannot group all of them.

The fallback `${RUN:-${ID:-}}` could never have resolved either way: `ID` is
assigned only on the show/validate and open paths, and `--stage-done` is neither.

**The test wanted the branch, which is why the defect survived.**
`tests/event-lines.test.sh` group 5 passed `--run b9` at every call, so the one
shape that occurs in every real pipeline — no `--run` — was never exercised. It now
asserts the dispatch id, adds the no-`--run` case, and adds a two-transition case
that pins one dispatch to one `run_id`. Mutation-tested: restoring the old
expression fails four assertions. The count of marks is asserted alongside the key,
because a store that wrote only the second transition also shows exactly one
distinct key.

`lib/schema/metrics.schema.json` described `run_id` as "the run's branch", which the
change makes wrong; it now describes a grouping key and names which writer uses
which. `docs/METRICS.md` and the `--run <branch>` usage lines in `bin/priest-metrics`
and `bin/priest-send` follow.

## [0.74.0] — 2026-09-21

### Five dead functions go, and the dead set was re-derived rather than trusted

`priest_surface_cap`, `priest_outcomes_ledger`, `priest_default_branch`,
`priest_pr_number` and `priest_landed_commits` had zero call sites anywhere in the
tree. The last three were the landed-commit resolution serving `bin/priest-rework` and
`bin/priest-reversal`; both commands went at `546d6d8` and took the only callers with
them. Each function is removed together with the comment block that existed only to
describe it.

**Three lists of this set existed before the sweep ran, each naming four, and each
wrong in a different place** — two named `priest_outcomes_ledger` and missed
`priest_landed_commits`, one did the reverse. A definition-versus-reference sweep
returns five. It strips comments before counting, because a name in prose is not a
call, and it reports comment mentions separately rather than counting them, which is
what keeps `CHANGELOG.md` out of the reckoning: a changelog records what happened and
is not edited backwards.

Three comment blocks are rewritten rather than deleted, because each explains a guard
that is still live. One of them was wrong in a way worth naming: the acting-caps block
claimed `tests/analyze.test.sh` binds its table to two prose sites, and that test does
not exist — it went at `546d6d8` with the reading it served. The binding disappeared
because the measurement was retired, not because a sweep took it, and the block now
says nothing reads the table and review alone keeps the numbers in step.

### `priest-lib.sh` becomes six flat modules behind an umbrella

It held 43 functions in 2076 lines. It is now a 55-line umbrella that defines nothing
and sources six modules named for the seams the function names already showed: errors,
settings, git, paths, schema, present. **Every function body moved byte-for-byte and no
call site changed** — the umbrella stays at its old path, so all 31 `bin/` bootstraps
and their `# shellcheck source=` directives are untouched, which is what let the
modules exist at all.

**Flat under `lib/` rather than nested**, and that is a guard rather than a taste:
several sweeps in `tests/` glob `lib/*.sh` non-recursively, so a module in a
subdirectory would take the relocated code out of those guards silently — no suite
would go red and the guard would simply stop covering it.

Three tests read the library's text rather than sourcing it, and were retargeted rather
than weakened: each was shown to fail under a mutation of the invariant it asserts and
to pass again on revert. Two now count across `lib/*.sh`, which also catches a second
copy appearing in a sibling module that a single-file grep could not have seen.

The one ordering rule the split has to respect lives inside a module rather than
between them: `lib/priest-paths.sh` assigns `PRIEST_RUN_DIRNAME` from
`PRIEST_RUN_LAYOUTS` at source time, so those two lines stay together and in that
order. Reversing them on a copy aborts under `set -u`, which every bootstrap uses.

### The plugin-core coupling figure is re-counted, and prints its own denominator

One figure — **69** — was published for how much the plugin reaches into core, and a
single number could not be checked, because it added three unrelated things together.
`docs/CONTRACT.md` now carries a one-line command that re-counts it and prints the
denominator it used: 11 of the 32 commands in `bin/` are named under `plugins/`; 68
textual mentions; **one** executable reference, which is a test at
`plugins/priest-crusher/tests/release-step.test.sh:902`; and two runtime calls, both in
the workflow's own `SKILL.md`.

So the 69 was, almost entirely, prose mentioning a name. Whether what remains is a
boundary or an organizational split is the next entry's question; this one only makes
it answerable.

**The denominator is discovered rather than written in**, which is the point rather
than a flourish: a figure baked into the command would be exactly the kind nobody
re-counts that this change exists to stop shipping. Adding a core command that
`plugins/` mentions moves the reported set, and that is tested.

### The second core call is guarded, and the docs stop appearing to forbid what they permit

Horn A, chosen by a human at the plan gate: `priest-plan-summary` gets the same
explicit fail-open its sibling `priest-run-list` already had, rather than being
recorded in `CONTRACT.md` as a permitted hard dependency. Both calls the workflow makes
into priest are now guarded by name.

**The task assumed the docs forbid something the call graph does, and they do not.** A
sweep of the four named files found no plugin-to-core prohibition — it found five places
that already permit the call, none of which cited a number. One sentence read as a ban
only because of where it sat: `PIPELINE.md` stated the hierarchy rule flatly and its own
qualification, that the rule is *silent* on the workflow calling a priest-owned command,
arrived forty lines later. So the work was the other half. The qualification now sits on
the same screen, and all five permissions cite the figure the entry above measured
together with the command that re-counts it.

**V3b is built**, and as the deliberate look `VISION.md` asked for rather than a side
effect of one. `ROADMAP.md` had withdrawn V3b on the premise that the plugin never ships
without priest, so the guarded state could not occur;
`plugins/priest-crusher/install.sh` is a standalone installer that links the plugin's
skills and none of priest's commands, so the state is reachable and the premise was
false.

### The three stages are declared once, and a fourth stage's cost is measured rather than estimated

`lurker`, `ripper` and `gleaner` were spelled out at every site that walked the set:
`priest_glyph` and `priest_stage_fullname`, three loops in `bin/priest-preflight`
including the `stages=` clause the `/priest` protocol parses by name, two allow-lists and
the `--stages` plan parser in `bin/priest-dispatch`, three in-program jq literals in
`bin/priest-attach`, and three arms of the session banner's glyph table. Adding a stage
meant finding all of them.

They now read **`PRIEST_STAGES`** in `lib/priest-present.sh` — a newline-delimited
`name|order|artifact|config_key|glyph|emoji|note` string with four awk accessors, shaped
like `PRIEST_CONFIG_KEYS` because that registry already had three independent consumers
reading it as data. **The two glyph columns are not a duplicate**: one is the Geometric
Shapes mark a transcript line carries, the other is what the banner prints, and the banner
is an allow-list whose own rule is that a skill not in it produces no output — one column
would have silently unbannered a stage.

**What it does not buy is a one-line fourth stage, and `docs/SETTINGS.md` now publishes the
measurement instead of the impression.** A fourth stage was added end to end on a scratch
copy and measured with `git diff --no-index --stat`: **eleven files, 39 insertions, 29
deletions** — three of them test files, each breaking for a different reason and none of
them a stage enumeration the registry could absorb. The figure was published wrong three
times before this one: twice because the fixture was not run against the suite it had just
mutated, and once because the copy in this entry was left behind when the copy in
`docs/SETTINGS.md` was re-taken. The method is named above because it is load-bearing — a
plain recursive diff reports **ten** files, since the fixture *creates* the fourth stage's
skill file and a created file carries no diff header. Five sites the registry provably cannot collapse are named individually —
the schema's two closed property lists, the `--to` handoff graph, the ripper-only `--order`
semantics, the last-stage resume logic, and the lurker-only profile row that was not in the
original list of four.

**`tests/dispatch.test.sh` holds the registry against `PRIEST_CONFIG_KEYS` in both
directions**, and holds four of its seven columns row-wise, as identity checks rather than
vocabulary ones: columns 3 and 4 — which no code reads yet — against `artifact_file()` and
the settings rows, and columns 6 and 7 — the banner's emoji and note, which
`hooks/priest-skill-banner.sh` does read — against a hand-written expectation. That last
one is a deliberate second declaration, and the test says why: those two columns had no
witness anywhere in the tree, so a row-wise swap of either left the whole suite green and
two stages traded the marks a reader scans a transcript by. Six mutation cases are checked
in rather than performed once: two disagreements over the stage set and four row-wise
column swaps. The one blind spot that survives is named in the test.

**Two claims about the banner hook are retired here, and both were wrong before this
commit rather than because of it.** Its published bound said it *shells out to nothing* and
that *its whole input is the hook payload on stdin*. Neither was ever true — the hook has
always run `command -v`, `priest-config get banner` and up to three `jq`, and its own cost
comment said so. The entry below on the banner's two event registrations repeats both
clauses and is **superseded on that point**; a changelog records what was claimed at the
time, so it is corrected here rather than rewritten there. What survives is the half that
is load-bearing and checkable by reading the file: **the hook opens no run**, so it can
report on none.

**One behaviour changed, and it was a regression this work introduced and then caught.**
Reading the stage out of the skill name with `${skill#priest-}` strips an *optional*
prefix, so a skill named plainly `lurker` — or `anyone:ripper`, since a plugin-qualified
name is already reduced to its bare form — got a banner where the hand-written table sent
it to `exit 0`. Three of those are this repo's own retired skill names. The prefix is
required now, and `tests/skill-banner.test.sh` holds it with cases that were themselves
shown to fail against a reverted fix.

## [0.73.0] — 2026-09-18

### The spine defers its post-PR state objects, and the cap stops being the binding constraint

The always-loaded spine carried the full `STATE.json` skeleton, including four objects no
run reads until after a PR exists: `bot_review` (Phase 6), `preview` (Phase 7), `external`
(Phase 8) and `release` (Phase 9). Every one of those phases already opens with a MANDATORY
READ of its own reference before acting, so the objects were being paid for on every turn of
every run and read on almost none.

They now live in `references/state-schema.md`, which the `## State file` section already
declared a MANDATORY READ for. **Nothing was reworded** — the block is the skeleton's own
bytes, moved — which matters because `spec_count` sums occurrences across the spine and the
references, so a move is invisible to the suite and a copy would not be.

The test applied is the spine's own, quoted from the guard block it protects: *read on every
turn of every run, or the mechanism that stops a run from stalling or committing ungated —
none of it is deferrable.* These four are deferrable by that sentence, so they defer. What
stays is what fails it.

**Spec accounting.** This change took the always-loaded spine from **123,913 B** to
**121,158 B**, a reduction of 2,755 B, and raised headroom under the 123,986 B cap from
73 B to 2,828 B. (The live total is published once, in the entry below, because two
published totals in one release is the drift this figure is pinned to prevent.) **The cap was
not raised**, and this is the distinction the previous entry's own warning turns on: the last
time the byte figure moved it was because the cap moved, and the comment in
`enforcement-spine.test.sh` records that raising a budget to fit your own change is a goalpost
move. This figure moved the other way. The two published copies were resynced because the
spine genuinely shrank, and the relocation was checked against the three guards that exist to
catch exactly this edit being done dishonestly: the section manifest (heading still present),
the body-line floor (87 non-blank lines retained against a floor of 62), and the 118
spine-only string guards (none of which names a line that moved).

**The headroom is deliberate slack, not drift.** It exists so the next feature is not forced
to choose between shipping and a goalpost move, which is the position the QA station landed in
and the reason this change was separated out and landed first.
### QA arrives as two stations, and does not become a fourth stage

Every station in a run is bounded by what Phase 1 thought to name. `/priest-crusher-verify`
runs the checks the plan declared, Gate A confirms they were really executed, Phase 4 reads
the diff, Gate B attacks it. A change that breaks the screen *next to* the one it touched
passes all four, because no criterion mentions that screen — and the run reports green.

`priest-crusher-qa` is the pass that opens the application and goes looking. It runs at two
points, and the two are not the same job. **Pre-handover**, after Gate B and before the
Phase-5 commit, against local dev: the one window in the run where a regression costs a fix
rather than a follow-up run, because nothing is committed yet. **At Phase 7**, against the
deployed preview: the first target that serves the actual change on a real environment, with
whatever differs there — real data shapes, the CDN, the environment's own configuration.

The skill is handed the original task text verbatim, the diff, and the target — and **not
`PLAN.md`**. It reads the acceptance criteria itself, in its own last phase, to annotate
findings with the criterion they break. Withholding the table until then is the whole reason
the station finds anything Gate A did not: handed the criteria up front, a pass re-treads
ground that is already covered, and the states worth finding are precisely the ones nobody
wrote down.

Findings are graded with the **same (a)/(b)/(c) test** Phase 4 and Gate B already apply, and
the clause is reproduced verbatim in all three places rather than paraphrased. A fourth
severity vocabulary is a fourth thing to drift, and the measured cost of a drifting rule here
is four review rounds over one marker grammar living in three files. The first draft of the
Phase-7 contract paraphrased it; the test caught that before it landed.

A Phase-7 QA finding may be **fixed in the same run**, which makes its commit **Exception 4**
to the single-commit rule — permitted on exactly the terms Exception 2 is, by re-passing the
full ladder first: re-verify, re-`priest-crusher-code-review` to a clean pass, refresh
`reviewed_diff_sha`, and on STANDARD/HEAVY reset `gates.gate_b.passed` and re-run Gate B. The
protection was never Phase 7's silence; it was the ladder. Bounded by `qa_fix_cycles`, because
this is the only loop in the run whose iterations wait on somebody else's CI.

The asymmetry with a preview **verdict** FAIL — still reported, still never auto-fixed — is
deliberate and is written down as unsettled rather than smoothed over: a verdict FAIL names a
criterion a follow-up run can be scoped from, and a QA regression by construction names
nothing. That is enough for the carve-out and not enough to settle the general question.

**It is off by default** (`qa_mode`: `off` · `local` · `preview` · `both`), and an
unrecognized value reads as `off` — the inverse of `settings.sh`'s fail-open default for an
unknown *key*, because a typo must never switch on a station that drives a real application.

**And it is not a stage.** `docs/PIPELINE.md` specified QA as a fourth peer alongside lurker,
ripper and gleaner, running after a finished run. Built as two stations inside the workflow
instead, it pays none of the costs that section prices — no `priest-config` key, no extra
question in the Phase 0b prompt, no ordering statement made wrong, and no `CONTRACT.md`
change, since parked observations go to the `followups[]` that `priest-gleaner` already reads.
It also leaves **V8** exactly where it was: adding a fourth peer would have answered the
hierarchy question in practice, and two stations inside an existing workflow answer nothing.

**Spec accounting.** The always-loaded spine is a **123,958 B spine**, leaving **28 B**
under the 123,986 B cap. The station is two pointer lines in the spine — a bullet inside Gate
B and one sentence in Phase 7 — with both contracts in the references those phases already
declare a MANDATORY READ for. That is the spine's own criterion applied to this feature: a
station gated behind `qa_mode` is not read on every turn, so it is deferrable, so it defers.
The bullet keeps exactly one thing inline that the criterion would have let go — the verbatim
(a)/(b)/(c) grading clause — because that clause existing in three places identically is what
stops a fourth severity vocabulary appearing, and a pointer cannot hold that.

What holds it: `plugins/priest-crusher/tests/qa-station.test.sh`, 35 assertions, each
mutation-checked. What does **not** hold it, said plainly — these are grep ratchets over spec
prose. They hold that the words are present, never that a run obeys them. No test here reads a
transcript, so green says nothing about whether a station actually drove an app.


## [0.72.0] — 2026-09-18

**No notes were written for this release, and this line says so rather than leaving a
gap.** It carries two changes, named here from the commits rather than reconstructed
into prose nobody wrote at the time: `546d6d8` retired the measurement corpus for time
and tokens, a breaking change, and `719b9b5` restored egress carrying the metrics
schema. Anyone who needs the detail should read those two commits; a summary written
three days late by someone who did not make the change would be a worse record than
this pointer.

## [0.71.0] — 2026-09-18

### The PR body gets rules about what two sentences may say to each other

A PR came out of a run satisfying every structural rule this skeleton has — a diagram,
a coverage line, the sections present and well-formed — and told its reviewer four
incompatible stories anyway: a rendering-only bug that also moved money, a total both
unaffected and corrected, a data layer both untouched and repointed, and a change both
extensively verified and never once run. Ten findings, and not one of them was a missing
section.

Every rule the skeleton had asks whether a section is *present and well-formed*, and
each of those sections was. Nothing asked whether two sections agree, because a body
assembled section by section is consistent nowhere: each section is written against its
own source and nothing reads two of them together.

So five claim rules join the three layout rules, governing what the body may assert
rather than what it may look like. A claim that something is unaffected names what it
does not cover in the same sentence — an unbounded negative is the sentence a reviewer
stops checking after. Old behaviour and new behaviour are never asserted in the same
voice. A conditional the change introduces states its trigger, and writes down the edge
it does not decide. Every figure carries the population it counts, and the second figure
over the same noun reconciles with the first where it appears — the rate-carries-its-
interval rule applied to counts, since a bare count is a rate with the denominator
hidden. And a limit sits with the claim it limits, never in a later section that quietly
withdraws it: a confident `Verification` section followed by a `Known gaps` retraction
misleads by ordering alone.

A sweep before `gh pr create` reads the assembled body once as a whole — the only pass
in the phase that does — and writes a `handover-consistency` row on every path, three
values: `clean`, `reconciled`, and `unreconciled` for a disagreement the run cannot
settle, which is carried into the body as a stated open question rather than smoothed
into `clean`.

**Nothing mechanical holds any of it, and the step says so.** A Mermaid parse error is
decidable, which is why it earned a hook; a contradiction between two individually true
sentences is not decidable by anything short of reading. The row is the checkable half:
its presence is evidence someone looked, never evidence the body is consistent — its
absence is evidence nobody did.

### The plain-language rule now covers the PR body

`user-facing-voice` says what a human-facing string has to read like: plain words,
short sentences, no term that only exists inside this plugin, and nothing dropped
to make it shorter. It listed the surfaces it binds — prompts, gates, the plan
presentation — and the PR body was not among them.

The only rule pointing at the PR body was `comment-voice`, which picks a tone from
a `VOICE.md` and resolves to nothing when there isn't one. So the longest thing a
person reads from a run had no clarity floor at all. A body full of plugin
vocabulary is as unusable as a prompt full of it.

Five of the rules now bind a PR body's free prose — its title, lede, `## Assumptions`
bullets and `## Run notes`. The rest are about prompts and don't apply. Tone can
still resolve to nothing; readability can't.

One of the five is new. Rule 4 capped sentence length; nothing capped the text. So
rule 12 says it once and stops — cut restatement and the sentence that explains the
one before it. Rule 9 outranks it: cut words, never a constraint the reader needs.

### PR bodies say why the change matters, and who says so

A new `## Why this matters`, always present, two labelled lines.

**Stated** quotes the reason a human gave, verbatim, with its source named — a
ticket, a thread, or the ask itself. When nobody gave one it says so and quotes the
ask instead, because an absent section and a forgotten one read identically.

**Derived** is the run's own reading of what the change is worth. It is labelled
that way because the danger was never that a reason is inferred — it is that a
reader can't tell an inference from a stakeholder's words. The same reason the
dispatch record carries a `basis`.

Three bounds keep the derived line printable next to the stated one. It may not
restate the stated line; two authorities agreeing is worth nothing when one copied
the other. It may not assert an outcome the run did not measure — a measured figure
may be quoted with its population, an inferred one is not printed at all. And it
never argues for merging: the section says what the change is for, not why it
deserves to land. That last one is why `## Estimate vs actual` was cut from this
body, and a money figure makes it worse rather than better.

No reliability claim is made for either line, because there is nothing to claim it
from. Nothing labels a value statement right or wrong, so there is no base rate.
The quoted line can earn one the way everything else here does — ship it, let the
merge gate correct it, measure agreement. The derived line cannot, and saying so is
the point of printing them apart.

## [0.70.0] — 2026-09-14

### The event line is printed by a command now, not typed by the model that ran one

The transcript contract closes the vocabulary of lines priest may write and then
tells it to "forward the command's bytes, never type a count". Those two rules only
ever met in the model's hands: priest read a command's output and re-typed the event
underneath it. That retyping was the one place a wrong count or a tidied task title
could enter, and the only thing standing there was a paragraph — the shape that has
failed at this six times in this repo, base rate 0/5.

So the commands print their own events. `priest-dispatch --stage-start` prints the
`summoning` line; `--stage-done` records the stage, closes the transition, prints the
outcome with the artifact's own counts, and names the next artifact's path. The count
is now verbatim by construction: there is nothing to forward, because nothing was
read back out and retyped.

It also collapses the main thread. A stage used to cost three blocks and a typed line
— `--record`, `priest-handoff --record`, then the event — where it now costs one
block whose output *is* the event. `priest-decompose --gate` does the same for the
split gate, which needed `--check` and `--order` as two commands to ask one question.

**What did not change, deliberately:** `--stage-done` is `--record` with the
transition and the line attached, taking the same path through the same validator, so
every refusal `--record` made it still makes. The split gate is still floor output
with no `--approve` flag, and `--gate` adds no check and relaxes none.

### `--stage priest-lurker=…` was an instruction that gets refused

`skills/priest/SKILL.md` spelled the three stages `priest-lurker`, `priest-ripper`
and `priest-gleaner` in `--stage` arguments. `priest-dispatch` accepts only the bare
`lurker|ripper|gleaner` and exits non-zero with `unknown stage 'priest-lurker'`.

Four call sites carried it — `skills/priest/SKILL.md` twice,
`skills/priest-ripper/SKILL.md`, and `docs/FLOW.md`. It never surfaced as a failure
because the model silently corrected it on the way to the shell, which is the worst
way for an instruction to be wrong: it works until it doesn't, and nothing records
that a correction happened. `tests/event-lines.test.sh` now sweeps for the spelling.

### priest-gleaner had no glyph, and the reason was that the set lived in one list

The transcript contract declared four glyphs for five components. `priest-gleaner`
was the one without, so its event line had no shape a reader could find it by.

The hole was structural rather than an oversight: the only place the set was written
down was a hand-written bullet list in a skill, and a hand-written list forgets a
member. It is now `priest_glyph` in `lib/priest-lib.sh`, and the doc list is a
reading of it. `tests/icons.test.sh` binds the two BY CONTENT — every declared row
must carry the glyph the function returns — which is the check that would have caught
the `◆ priest-gleaner` line Gate B once planted and the suite missed.

`□` is priest-gleaner's, chosen on the same constraint as the other four: one
codepoint in Geometric Shapes, no variation selector, one column beside a run's own
output.

### priest-transcript stated a verdict over an empty denominator

`priest-transcript` excludes dispatches that never reached a handover from its rates,
then printed `priest half: clean — 0 off-vocabulary lines` from the aggregate that
exclusion leaves behind. A reading taken mid-run has every dispatch still open, which
is exactly when someone asks — so the false clean bill was the default answer rather
than an edge case, and it reported a session as clean while its transcript was being
called noisy.

Its rate helper one line above already rendered `n=0` correctly. The verdict block
now does too, and grades neither half when there is nothing to grade.

### `priest-decompose --help` stopped pinning a line number

The help window was a fixed `sed -n '2,84p'` range, and the comment above it had
already recorded moving the number once (71 → 84) when a new paragraph pushed the
`Exit` line out. This release pushed it out again. The number is gone rather than
moved a third time: the window ends at the `Exit` line, which is what every edit so
far was trying to restore by hand.

## [0.69.0] — 2026-09-12

### An allowlist of path roots was the anonymizer, and it leaked everything not on it

`priest-send`'s `deabs` redacted absolute paths by listing the roots one lives
under — `/Users`, `/home`, `/Volumes`, `/srv`, `/opt`, `/root` — and shipped
everything else verbatim. A payload sent from `/tmp/ACME-probe/wt` carried that
path into a boundary this project documents as **anonymous by default**.

**The list was not short through neglect.** It grew one leak at a time, and every
entry was correct when added. That is the tell: an allowlist of roots has no last
entry. The ones it had not reached yet were `/tmp` and `/var/folders` — where every
`mktemp -d` on macOS lands, carrying a per-user hash — `/private`, and the CI roots
`/github/workspace`, `/builds` and `/workspace`, where a clone is named after the
account that owns it.

So the direction is inverted. **Every absolute path is redacted**, and the exemption
is a short list of system roots that cannot name a person: `/usr`, `/bin`, `/sbin`,
`/lib`, `/lib64`, `/etc`, `/dev`, `/proc`, `/sys`. Those are kept deliberately —
`argv` and `cmd` are diagnostics, and a row that cannot say it ran `/usr/bin/git`
against `/dev/null` has been protected into uselessness.

Two things did **not** change, both deliberately: a repo-relative path still ships,
which is the limit `deabs`'s own preamble argues for rather than an oversight; and a
URL's path is still untouched, because the old pattern could not match one either.
Whether a GitHub URL should survive the repo pseudonym is a real question and a
separate one from this leak.

**Nothing re-sends or retracts a payload already delivered with a path in it.**

### The test's control asserted the false premise that caused the leak

`tests/error-capture.test.sh` required `/tmp/x` to **survive** `deabs`, on the stated
grounds that `/tmp` names nobody. That premise is precisely what the leak cost:
`/tmp/ACME-probe/wt` names something, and it shipped. The control still asks its
original question — does anything survive, or is this a blanket delete that leaves
published rows saying nothing — but now asks it of `/usr/bin/git`, `/dev/null`,
`/etc/hosts`, `/bin/sh` and a repo-relative path. Eleven new prefix assertions cover
the roots that were leaking; the suite goes 87 to 98.

Mutation-tested: with `deabs` reverted to the allowlist, the suite fails on all seven
roots it used to leak.

### Two route probes asserted on where they ran, not on what ran

`tests/send.test.sh` proves a `--route` value never reaches the error log by grepping
the row for the value. The row carries `cwd`, so the assertions also matched the
checkout's own path — and failed on any clone under a directory containing the token,
**with the scrub working perfectly**. A run on a branch named `docs/drop-findings-ledger`
hit exactly that.

That is the opposite of a false green and just as damaging: a probe nobody can run
everywhere is one somebody eventually deletes, taking a real guard with it.

Both the short-route probe and its `ACME` sibling now exclude `cwd` alone, so the
search stays broad over everything the row *reports* and a field added later is
searched by default. Narrowing to `grep route=docs` was the obvious fix and was
rejected: it would stop catching a leak that arrives as a bare value rather than an
`=`-joined one, which is the shape the original sixth leak took.

The `ACME` payload half needed the exclusion too — which was not expected, and is how
the `deabs` leak above was found.

## [0.68.0] — 2026-09-12

### The findings-ledger page is gone, and the docs that cited it now say what is missing

`docs/findings-ledger.html` is deleted at the user's request — 2080 lines carrying the
reasoning behind the findings ledger's shape. Four places pointed at it and all four are
rewritten: the read-on-demand row in `CLAUDE.md`, the ledger row in `README.md`, and the
companion clauses opening `LEDGER-SPEC.md` and `LEDGER-PLAN.md`.

**`LEDGER-PLAN.md` says the absence out loud rather than dropping the sentence.** It used
to promise that **why** each step exists was in the deleted page. It now states that the
why is no longer written down anywhere in this repo and survives only in git history
(`git show 6a7c3b9:docs/findings-ledger.html`). Quietly deleting the clause would have
left a reader assuming the reasoning was somewhere; naming the gap is the same discipline
`BLIND-SPOTS.md` applies to a detector's silence.

**The dispatcher escalated rather than deciding this.** `priest` would have approved the
plan — the change is correct and minimal — but the page was the only written record of a
design two other docs cite as authoritative, and nothing downstream would have raised it
again. The user was offered delete-as-asked, distil-the-reasoning-first, or keep, and
chose the first.

**`tests/no-silent-invocation.test.sh` keeps its `.html` filter and only past-tenses the
comment.** That filter exists because this very page once tripped the guard by discussing
a `UserPromptSubmit` hook it merely described. There are now zero tracked `.html` files,
so the branch is untested — but the comment's own instruction is to widen the list rather
than reword the doc, and re-learning the rule from a second failure is the waste it
prevents. No assertion moved.

Left untouched on purpose: `bin/priest-backup`, `docs/WAY-OF-WORK.md`, `lib/consume-at.json`
and `README.md`'s command table name the *ledger*, not the file.

### Found on the way, not fixed

`tests/send.test.sh`'s short-route probe asserts `grep -c 'docs' == 0` over an error log
that records absolute paths, so it fails on any checkout whose path contains `docs` — the
run hit it on a branch named `docs/drop-findings-ledger` and was relocated rather than
patched. The scrub under test is correct; the probe is over-broad. The fix is to grep
`route=docs`, as the sibling assertion two lines below already does.

## [0.67.0] — 2026-09-12

### Six of eleven published leak counts were wrong, and the command that checked them was worse

`CLAUDE.md` predicted this in as many words — *"None of the three is checked, so each
is only as good as the last person to count."* Counted on 2026-09-12: of the eleven
published copies of the three plugin-knowledge figures, **six were wrong**.
`CONTRACT.md` said seventeen where its own command returned sixteen, and carried two
figures derived from it down with it (fourteen→thirteen, twelve→eleven).
`CLAUDE.md`'s two cross-references were each a revision behind the docs they cite.
`VISION.md` still said fifteen for a set `README.md` had already recorded moving down
to fourteen. No figure was wrong when written; each rotted when the code moved under it.

**README's three figures were right**, which is worth stating because the first pass
of this audit reported them stale on the strength of a sloppier grep that did not
exclude comment lines. The published command is the authority; an approximation of it
is not.

**The commands themselves were the worse defect.** Every one was built as
`grep -v '^#' "$f" | grep -q <pat> && echo "$f"`. `grep -q` exits on its first match,
the upstream `grep -v` dies of SIGPIPE, and under `set -o pipefail` the pipeline
reports failure — so the `&&` never fires and a **matching file goes uncounted**. It
is a race, so it under-counts by a varying amount: measured over eight consecutive
runs in a `pipefail` shell, the old form returned `13 12 12 12 13 12 12 12` while
returning 14 every time interactively. A figure published beside a command that
answers differently depending on who runs it is worse than one that is merely stale,
because the disagreement reads as a real decrement. Rewritten to `grep -c`, which
reads its input to the end: `14 14 14 14 14 14 14 14`.

**And they are checked now.** `tests/leak-counts.test.sh` pins all eleven published
copies to the four live commands — repeats are compared against the **command**, never
against the owning doc's prose, so a stale owner cannot certify a stale copy. It
declares no file list, so a legitimate new command that names the plugin never needs
an edit here; it fails only when a doc and the tree disagree. That is narrower than
the `plugin-knowledge.test.sh` ratchet whose deletion opened this gap — *which* files
leak stays a review question — but *whether a published figure is true* is arithmetic,
and arithmetic should not be left to the last person who counted.

- **Fixed** six stale figures in `docs/CONTRACT.md`, `CLAUDE.md`, `docs/VISION.md`.
- **Fixed** the published re-count commands in `README.md` and `docs/CONTRACT.md`.
- **Added** `tests/leak-counts.test.sh` (15 assertions, mutation-tested, with a
  vacuity guard that refuses to certify the docs against a zero count).
- **Fixed** the four docs that said these counts were unchecked, which the test
  itself made false. The correction keeps a distinction the sloppy version would
  have lost: the **numbers** are now held, the **set** is not. The test compares
  figures, never membership, so a new command naming the plugin still raises the
  count with nobody declaring the file — which is exactly what V3a is about, and
  the half no arithmetic check can honestly take over.

### The main thread had two authors and only one of them had a contract

The ask was *"main thread is still too noisy — is this an exception or a rule?"*
The honest answer turned out to be neither of the two available guesses. priest's
own half was **clean**: measured over the three most recent dispatches it wrote
1–6 blocks and **zero** off-vocabulary prose lines, which is the Phase-0 collapse
(`f621106`) holding. Every line the ask was about came from the *workflow's* half,
which `skills/priest/SKILL.md` explicitly does not govern (*"this section governs
only your half"*) and which **carried** no transcript rule of its own and still
has no closed vocabulary — `verbosity` reaches nothing under
`plugins/priest-crusher/`, so `priest-config set verbosity quiet` could not quiet
it at any level, and still cannot. What it has now is one turn-boundary rule,
below.

**What the flood actually is.** Not chattiness, and not the async-spawn narration
it looks like: of 20 Agent spawns in the corpus, **20 were already synchronous**,
exactly as the "Agent spawns" rule requires. The defect is a turn whose *entire
content* is an announcement that work is about to happen — *"Waiting on the Phase
1 plan critique."*, *"Gate A is in flight."* — with **no tool call in it at all**.
The Stop hook blocks the yield, re-prompts, the run continues, and the only thing
that survives is a line in the human's transcript. The existing NON-YIELDING
CONTRACT forbids *stopping*, and the runs obey it; it never said what you may
**write** while continuing, so an announcement satisfied it. That corollary is now
stated, and the anti-stall hook's `reason` names the form when it fires.

**And the part that makes this different from the six previous attempts.** The
same fix has been written as prose six times (`59d93e4`, `b7a045e`, `2355522`,
`94fa74c`, `7f0a16b`, `fa6bb25`) at a base rate of 0 for 5, always for one
mechanical reason: **no test in this repo read a transcript**, so a flooded run
could not turn the suite red — `tests/transcript.test.sh` was green *during* the
flood it exists to prevent. `bin/priest-transcript` is the missing reader. It
reports, per dispatch and split by author, blocks · prose lines · wait lines ·
**stall turns** (a prose-only turn carrying a wait line — the exact form now
forbidden), and counts a gate question as prose-only but *not* as a stall, since
a required question is not a defect.

It grades only priest's half, where the vocabulary is closed and a prose line
therefore *is* a violation. The workflow's volume is reported and not graded:
inventing a verdict against a contract that does not exist is how a measurement
becomes an opinion. It emits **counts only** — never a line of transcript content
— because the corpus it reads is the most identified thing on the machine, and it
writes nothing, including no decision row, for the reason `priest-pending` does
not: the corpus would count how often you looked.

Rates are computed over sessions whose **every** dispatch closed. A dispatch that
never reached a handover has no closing boundary, so the session's later work is
still attributed to priest — the confound that made one abandoned dispatch read as
a 100-block flood in the hand count that started this. Such rows are printed and
marked, never silently dropped and never silently counted.

- **Added** `bin/priest-transcript`, and `tests/transcript-audit.test.sh` (36
  assertions over built fixtures, mutation-tested; every fixture is assembled in
  the test, since a checked-in real transcript would commit identity).
- **Added** the turn-boundary corollary to the priest-crusher NON-YIELDING
  CONTRACT, and the matching sentence to `prevent-mid-protocol-stall.sh`'s reason.
- **Unchanged, and stated because it is the interesting half:** priest's own
  transcript contract, which the measurement says is already being met.

**Spec accounting.** The always-loaded spine is a **123,913 B spine**, leaving **73 B**
under the 123,986 B cap. **The cap was not raised.** `enforcement-spine.test.sh`
caught a first draft that overran it by 2,134 B — five paragraphs of argument in the
one document every turn loads — and the argument came out rather than the budget
going up. It was not moved to a new reference either: `bin/priest-transcript`'s own
header already carries the measurement rationale and this entry carries the
narrative, so a third copy would have been the thing that drifts. What is left in the
spine is the rule and the name of the command that checks it.

## [0.66.0] — 2026-09-11

### A trigger that names the skill that is starting, and what it cost to get one

The ask was *"generate icons for the main skills, so we can show them in the main
thread when the skill is active."* There is no icon field for a skill — the
shipped CLI's known-frontmatter-key set has none, and an unknown key is silently
dropped and logged as `tengu_frontmatter_shadow_unknown_key`, so `icon: 📿` would
have looked like it worked and rendered nothing. What exists instead is
`systemMessage`, documented in the binary as *"Display a message to the user"*.
So this release is a hook, not an asset.

**The design that was approved did not work, and finding that out cost one
experiment rather than one release.** A `PreToolUse` hook matching `Skill` was
the obvious mechanism and it is silent on the only path that matters: typing
`/priest <task>` expands the slash command **before the model runs**, so no
`Skill` tool call is ever made. Measured against a live session with a match-all
matcher — the same run logged a `Bash` call and no `Skill` call. `UserPromptSubmit`
fires there and carries the prompt verbatim, so the banner takes **two event
registrations**, and either one alone is silent on half its job.

**The count moved from one trigger to two; the three refusals did not move.** A
trigger may notify and may never **decide**, **transmit**, or **write a run's
state** — the bound **R70** states and `hooks/priest-notify.sh` already carried.
The banner is *further* bounded than the notice rather than equally: it reads no
run and shells out to nothing, its whole input being the hook payload on stdin.
It cannot report on a run because it never looks at one. `L8` is untouched by
this; what changed is a number the bound never depended on.

`tests/no-silent-invocation.test.sh` moves from *exactly one trigger* to
**exactly this SET of triggers**, which is the assertion that survives its own
success: *one* would have had to be deleted the moment a second was wanted, which
is precisely when a guard is load-bearing. Two files are now excluded from its
sweep rather than one, and the cost is stated in the file — neither is installed,
`install.sh` reaching `tests/` at no point, so neither being swept is affordable.

`tests/skill-banner.test.sh` holds the behaviour a sweep cannot reach: both
routes, silence for anybody else's skill and on junk input, and **exit 0 on every
path** — a non-zero hook there would deny the tool call or block the prompt it
was decorating, which is the one failure a cosmetic feature must not be able to
cause. Its real ratchet is coverage: the glyph table must name **every skill the
repo ships**, because skills are directories and the table is hand-written, so a
skill added without a glyph would otherwise ship silently unbannered and the
person adding it would be the last to notice. Mutation-tested four ways.

**Two defects the review caught before this landed.** `sed` applies its
expression to every line, so a pasted document whose *fifth* line began
`/priest-gleaner` announced a run nobody had started — the false positive that
teaches a reader to ignore the true ones. And six tracked docs still asserted
*exactly one trigger* in the present tense: **R70** itself, `GOALS.md` **L8**,
`FLOW.md`'s `ASSERT`, `WAY-OF-WORK.md`, `VISION.md` and `skills/priest/SKILL.md`.
Shipping R70 claiming *one* against code shipping *two* is the exact defect this
repo's doc discipline exists to prevent. `CHANGELOG.md` was deliberately left
alone: it is a record of what was true at each release, not a claim about now.

**What it costs, stated rather than glossed.** The CLI hardcodes a
`` `${hookName} says: ` `` prefix on any hook message — there is no way to
suppress it — so the line renders as `UserPromptSubmit says: 📿 priest — driving
the run`, and the prefix is longer than the payload. Every glyph is a single
codepoint with emoji presentation and **no `U+FE0F`**: a variation-selector
sequence renders at an inconsistent width across terminals and corrupts the
alignment of the line it sits in, which is why the obvious bin and scissors
glyphs are absent rather than unconsidered. `priest-config set banner off`
silences it; `install.sh --no-trigger` never registers it.

`install.sh`'s trigger machinery is generalized from one hardcoded `SessionStart`
source to a table of `event|matcher|source` rows, so registration, `--uninstall`
and `--check` are one code path rather than three copies. Verified against a
`settings.json` holding a stranger's hook and a permissions block: install,
re-install and uninstall leave both intact.

## [0.65.0] — 2026-09-11

### The analyzer layer now catches comments a rename left behind

A deep research pass over the empirical comment literature produced exactly one
finding with a mechanical detector behind it, and this is it. Across 1,500 Java
systems and 3.3M commits, identifier renames are the change class **least** likely
to carry a comment update — statistically significantly so, with the documented
inconsistencies surviving 20 days in one case and a full year in another. Roughly
80% of code changes leave their comments untouched, which is the size of the window
the failure hides in rather than a measure of the rot itself.

**`hooks/analyzer-delta.sh` grows a second, independent layer emitting
`rename_comments`.** It reports an identifier this run removed from the code, which
a comment in a touched file still names, and which no longer appears in that file's
code. All three conditions are required, and the third is the one that earns its
keep: it separates a rename whose comment is now wrong from a deletion whose comment
still describes code in the same file.

**It runs BEFORE analyzer discovery, and that placement is the whole feature.** A
repo with no resolvable linter still renames identifiers, so `status: "skip"` at the
top level routinely accompanies `rename_comments.status: "ok"`. Placed after, the
layer would silently not exist for exactly those repos, and the emitted status would
have read perfectly fine while it did.

**It is deliberately not merged into `introduced`.** That array's `severity` and
`code` come from the analyzer's own output, and the consumer is told so. A finding
with no tool behind it wearing that field set would misreport its own provenance.

**Why a parser and not a prompt.** The same research pass found that prompting
strategy alone does not shift test smells — five strategies across four models, and
assertion roulette stays above 90% at method level. A rule that lives only in prose
has no hold on what gets written; a check does. That is the argument for spending a
helper on this rather than a paragraph in a skill.

**Bounded on input, and truncation is reported rather than silent.** The inner loop
is files × identifiers × comments, and a large refactor drives all three at once.
It cannot use `run_bounded` — the call site precedes that function's definition — so
the caps are on the input (500 identifiers, 200 files, both overridable). A cap that
quietly returned less would weaken the check exactly as the diff grew, which is when
it is worth most.

**The limit is stated where it is read.** The code test is file-local: an identifier
surviving in a file this diff did not touch still produces an entry. That entry is
not noise — a comment describing a call the file no longer makes has come loose from
its code — but it is a weaker claim than *this name is gone*, and `phase-3-gates.md`
says so rather than letting a reviewer over-grade it. `count` is stale **names**,
not stale comments: one entry per file-and-identifier.

**One test-harness bug was fixed, not worked around.** `jstr()` in the suite read the
LAST occurrence of a key through a greedy `.*`, which after a nested object became
the inner layer's `status` — 12 assertions flipped from skip to ok with the analyzer
logic untouched. A single sed strip is not enough at two levels of nesting and was
tried; it is a depth-aware reader now.

**And one thing is recorded as NOT covered.** The per-line `p` reset in the comment
splitter is a guard no test holds. The mutation was run: deleting it leaves the whole
suite green, because every path setting `inblock` also zeroes `p` on the same line,
so the hazard is unreachable by construction. It stays against a future edit to that
branch, and both the source and the suite say outright that nothing pins it — a
fixture cannot hold an unreachable branch, and claiming one did would be the false
coverage the suite exists to avoid.

### The collapsed half of the PR body, made readable too

0.64.0 moved the details out of the reader's way and stopped there — it added the
two-zone split and the `<details>` wrappers without touching a sentence inside
them. This is the other half of the same ask.

**`## Task breakdown` drops from four columns to three: `| # | Planned | Outcome |`.**
`Status` and `Done in fact` were separate columns, so every row read twice — take a
marker from one, go hunting in the next for what it meant. Merged, a row is one
marker and one sentence.

**The load-bearing rule is not the column count: no table cell runs to a second
sentence.** A four-column table of short cells reads fine and a three-column table
of paragraphs does not, so the cell is what a reader actually hits. Anything needing
a paragraph goes to `## Run notes` and the cell links to it.

**`## Run notes` is bounded per line, never per count.** One line per bullet, no
second sentence. A run that drifted six times still says so six times — truncating
that would hide what the section exists to report.

**The plan critique stops pasting its repaired half.** It quoted both `Auto-fixed`
and `For your judgment` verbatim, and `Auto-fixed` was the single most unbounded
thing in the body: a critique with a dozen repairs pasted a dozen paragraphs into
the PR. A reviewer can act on a concern left open and cannot act on one already
repaired, so the repaired half becomes a count — `plan critique auto-fixed 3 issues
before approval` — which keeps the signal a reviewer would actually draw a
conclusion from.

**And the rule the collapse made easy to forget is now stated once:** a `<details>`
hides a section from the reader who did not want it and does nothing for the reader
who opened it — and that reader is the one who needed it. Collapsed sections are
still written to be read.


## [0.64.0] — 2026-09-11

### The PR body a reviewer can actually read

The ask was *"ideal PR description: human readable, concise and strictly on
matter — deliver important info, don't drown the reader in details."* A deep
research pass over 24 sources (119 claims extracted, 25 adversarially verified,
16 confirmed / 9 killed) is what decided which parts changed and which did not.

**`## Review this first` is repealed.** It was the section this repo had invested
most in, and it is the one the only available measurement runs against: MSR '26
(Pirouzkhah, Wurzel Gonçalves & Bacchelli, arXiv:2602.14611 — 80K PRs, 156
projects) finds author-authored reading-order guidance in 6.10% of descriptions,
rated *least important* of eight elements by developers, with a merge odds ratio
of **0.351** controlled and the largest latency coefficients in the model. The
claim that would have supported it — that developers respond better and faster
when an author supplies context and direction — was **refuted 0-3** against its
cited source (Bacchelli & Bird, ICSE 2013). The section's two real signals were
kept and re-homed rather than lost: risk classes became the badge line, and "where
this run fought" moved to `## Run notes`, which is the sole consumer of
`rounds[].files` and says so.

**`## Assumptions` replaces it, and is deliberately unbounded.**
`state.assumptions[]` had **no home in this body at all** — step 7b instructed
`autonomous`+`pr` runs to include the merge-gate ledger in the PR body and named
no place to put it, so in `pr` mode, where the PR *is* the merge gate, the ledger
reached nobody. Every other list in the body has a cap; this one does not, because
a cap would mean a run that decided twelve things in a human's absence shows some
and silently drops the rest, which is the failure `CLAUDE.md`'s invariant exists to
prevent. This is also the one element the research supports on measured effect
size: framing the feedback you want is associated with **64–72% higher merge
likelihood**, the only large effect among eight elements, and it is present in just
16.20% of PRs. *Associational, unreplicated, and not an effect an author can be
told they cause — the study's own threats section concedes residual confounding.*

**The issue line is mandatory, with no omitted form.** It had none at all: zero
hits for `issue`, `ticket` or `Closes #` across the entire Phase-5 spec. Three
shapes — `Closes #n`, `Refs #n`, or `No linked issue — task given directly: "…"`.
The third is why it is mandatory rather than conditional: an omitted line is
indistinguishable from a forgotten one, and "there is no ticket" tells a reviewer
the PR body is the whole of the context.

**Badges: a closed seven-value vocabulary, one mechanical rule each.** `Security`,
`UI regression`, `API contract`, `Data migration`, `Weakened checks`, `Untested`,
`Concurrency`. No badge is inferred from prose — the discipline `lib/findings.jq`
states in its own header. Five are emitted by `hooks/review-highlights.sh`, which
gains a `badges` key; two are read from state. `Performance`, `Accessibility`,
`Breaking change` and `Data loss` were **considered and refused** with the reason
recorded: none has a field to read, and adding them would mean reading intent out
of prose.

**One documented refusal was deliberately reversed.** The helper's header listed "a
security-surface keyword list" among signals combed out for false-positive rate.
That refusal stands for `candidates` — a line-level finding sends a reviewer to a
coordinate, where a false positive costs a wasted trip — and is lifted for `badges`
only, where being wrong costs one scanned word. The class matches **path components
only**, never file contents, and `tests/review-highlights.test.sh` pins that with a
fixture whose content mentions a password in a non-security path.

**The reversal was then measured, and the first version of it failed.** Run against
this repo's 307 tracked files, the basename class flagged **7 — all 7 false**, every
one of them `*token*` matching LLM-token *accounting* (`lib/tokens.jq`,
`bin/priest-tokens`, `hooks/phase-tokens.sh`). `*token*` and `*session*` were
removed from the basename arm and survive as path components, where a whole
directory named for the concept is real evidence; the measurement is now **0 of
307**, and two regression tests pin both halves. `*auth*` is kept with its known
`author.ts` collision **stated rather than hidden** — it cannot be excluded, because
`authorization` contains `author`.

**The body now has two zones.** Always-read top: badge line, issue line, lede,
external-changes banner, assumptions, a one-line AC verdict. Everything else keeps
its full content inside `<details>`, with its headline number in the `<summary>` so
a reader can decide whether to open it without opening it. Three rules govern the
top zone — no tables, no nested bullets, and every line earns its place by changing
a decision. **Collapsing is not the same as the cut that exiled the four
run-metrics sections**: those measure the run and stay cut; these are evidence about
the change and are merely not first.

**`gates.code_review.rounds[].tags` is new** — presentational and inert to control
flow, on the same terms as `files`. The reviewer already computes a Phase-4
classification and threw it away at the end of every round; it now closes with a
fixed `tags: …` roll-up line and the round records it. It feeds the `Concurrency`
badge and is the only persisted axis a future badge can derive from without
inferring one from prose.

**What the research did NOT support, recorded so nobody cites it later.** Nothing
in the verified corpus measures defect escape or review quality as a function of
description content — every quantitative outcome is merge probability, latency,
first response, comment count or iterations. Nothing survived on whether reviewers
use screenshots, test output, diagrams or sample log lines, so `## Visual changes`
and `## New surfaces` are unevidenced and unrefuted, and were collapsed rather than
cut on that basis. Nothing survived on whether boilerplate, checklists or
section proliferation measurably hurt. Three quantitative Google-2018 size claims
were refuted 0-3 and must not be quoted.


## [0.63.0] — 2026-09-11

### The way of work, and the three things that were blocking it

The ask was *"build an intelligent way of work — close the gaps, but the main goal
is to deliver value."* `priest-ripper` sized it and produced a well-formed
four-task hygiene split whose own fog entries said the split might not need to
exist: every task in it fell in the class where closing gaps and delivering value
pull apart, and the referent of *"the gaps"* was inferred and unconfirmed. **The
split was rejected at the gate.** This release is what replaced it.

**The measurement behind all of it.** 47 commands, 107 test files and roughly
23,500 lines of shell and jq, built over 91 releases — against a calibration
corpus holding **one decision row and zero labels**. The supervision apparatus
exceeds the volume of work being supervised by orders of magnitude, and no repo
edit closes that. It closes by running work through priest and labelling what
comes back, which is a practice rather than a command. So the practice is now
written down in `docs/WAY-OF-WORK.md`, and the three things blocking it are fixed.

**`bin/priest-contract-drift` filed a false `{"kind":"err"}` row on EVERY
invocation** while exiting 0 and reporting itself healthy. Two stacked causes. The
cache probe named `plugins/cache/priest-crusher-plugin/priest-crusher`, a path the
v0.61.0 rename moved, so it matched nothing on any install predating it. And
`find` exits 1 on a path it cannot read, which under `set -o pipefail` fails the
whole pipeline and trips the ERR trap. The guard was additionally
`[ -n "$cached" ] && warn` in **tail position**, where a false test is status 1
that the enclosing `if` inherits — an idiom that is correct everywhere except last
in a branch, which is where it is easiest to write and hardest to see. `find` is
now only ever handed directories that exist, both cache layouts are probed, and
both guards are `if`s.

`tests/contract-drift.test.sh` asserts the negative that matters: **a clean run
leaves the error log byte-identical.** It cannot take `tests/run-all.sh`'s usual
`/dev/null` diversion, because a log that discards everything would pass the
central assertion without testing it; it gets a real file in its own scratch dir
instead. Nothing else in the suite holds that property for any command, and this
is the second command found doing it — the class is not swept.

**`bin/priest-backup` copies what cannot be reconstructed** — `decisions.jsonl`
and the blind `snapshots/` it points at, `retro.jsonl`, `final-review.jsonl`,
`ledger/`, `corpus/` — to `$HOME/.priest-backups/<UTC stamp>/`, outside the store
so it survives the event it exists for. On 2026-09-11 this machine's
`~/.claude/priest/` lost 88 decision rows, 56 final-review verdicts, 187 ledger
entries and 31 snapshots; nothing in `bin/` had ever copied them, and
`priest-purge` was the only command that touched them at all.

The two telemetry credentials and `config.json` are deliberately skipped: they are
re-obtainable, which is exactly what a decision taken at a real gate is not. There
is **no restore mode** — overwriting a live corpus is the one irreversible thing
this command could do, and `cp -R` says what it does with no flag to misread. It
is a command a human types: it transmits nothing, and `priest-send` does not read
the directory.

**`priest-label --backlog`** reports how much is waiting and — the actual point —
**how many distinct label categories exist**. **R50** needs at least two before any
class can be licensed, and volume cannot supply the second: a corpus of a thousand
`approve` rows scores a perfect agreement rate carrying no information, because a
constant classifier reading none of its inputs scores the same. The reading says so
outright when only one category is present.

**`docs/WAY-OF-WORK.md`** records the practice — why `/priest` is the default path
at the lightest honest stage set (**R65** proposes, the human answers), why
`priest-ripper` moves to `ask`, why labelling has to be cold and batched, and what
the whole thing does not claim. It is explicit that **nothing enforces it**: no
test asserts any of it and no hook can, since **R70** bounds the one trigger to
notifying.

**What is deliberately NOT in this release.** Re-adding
`tests/plugin-knowledge.test.sh` and driving the running-line layout literal count
to zero. Both are defensible, neither produces a corpus row, and the second half of
V3a is blocked on **V8**, which is `open` on purpose.

## [0.62.0] — 2026-09-11

### Telemetry: measure it, keep it, show it — and send it from one place

An audit of every telemetry store found the same defect four times: a reading was
*specified*, its writer existed, and nothing had ever exercised it. The counts are
from this machine and each names the command that reproduces it.

**The local outcome ledger had recorded 0 rows over 25 completed runs.**
`hooks/record-outcome.sh` no-opped unless `outcomes.jsonl` already existed — an
opt-in by `touch` that reads as consent and behaved as an off switch nobody knew
they were holding down. Every reader fell back to deriving from live worktree
`STATE.json`, which a landed run no longer has. It is now on by default behind a new
`outcome_ledger` setting, and a ledger path that cannot be created is treated as a
WRITE FAILURE — sentinel unstamped, retried next turn-end — rather than as an
opt-out, which is what the old branch silently did.

**Half of all finished runs recorded no cost at all.** Output tokens were present on
10 of 20 terminal runs, and the `handover-metrics` entry that `phase-5-handover.md`
calls "an OBLIGATION, not best-effort" on 8 of 20. Restricted to the current state
layout it was 6 of 12 — a live failure, not a migration artifact. The writer was a
prose step a model may simply not run, and a run's cost is unrecoverable once the
transcript window moves on. `record-outcome.sh` now measures tokens itself via
`token-usage.sh`, exactly as it already derives duration from the hook-stamped run
clock, and records the model alongside them because a token count is not comparable
across models. State stays the fallback per field; a null measurement never erases a
figure the orchestrator did write.

**Quality never joined to cost, and the join rate was exactly zero.** Run envelopes
were built by walking LIVE worktrees while `retro.jsonl` and `final-review.jsonl` are
durable, so the two described disjoint runs: 3 envelopes against 56 retro runs and 56
final-review runs, 0 in common. Every `runs[]` row shipped `retro: null` and
`final_review_verdict: null` — not because the reading was missing but because the run
row it belonged to had been deleted with its worktree. `bin/priest-send` gains an
ARCHIVED envelope built from the durable ledger, and rows carry `source: "live" |
"archived"` so a reader can tell "the detectors found nothing" from "the detectors
could not be consulted".

**`priest-analyze` printed 149 lines for three runs and said nothing about quality.**
29 of them were NOT-CHECKED bullets, near-identical between runs. It gains a `QUALITY`
section (G7 verdict, 2i loop cause, defects, checks) and a `SPEED & COST` section
(duration, output tokens, model, diff) — neither derivable from run state, which is
why both rendered nowhere. The caveat list collapses to a count plus `--caveats`;
**R3 is still satisfied**, because the rule is "state what was not checked", not
"print eleven bullets per run". The shape note stays inline unconditionally, since it
conditions every line under it.

**`hooks/send-telemetry.sh` is retired, and the guard that should have caught it is
widened.** priest states that exactly one command reaches the network and a human
runs it. Two did. The guard asserting that invariant swept `bin/` and `lib/` only, so
it declared "exactly one" over a set the plugin's Stop-hook sender could not appear
in; widening it repo-wide turned the claim into a measurement, and the measurement
said two. Widening also needed one real fix — the pattern matched awk's `nc = 0` and
Python's `nc = collections.Counter(...)` as network calls, so a command name must now
be followed by a non-`=` token.

Retiring it took its three settings (`telemetry_enabled`, `telemetry_endpoint`,
`telemetry_ingest_token`), the bundled collector endpoint and write-only ingest token,
the `server/` reference ingest, and the Phase-1 telemetry consent question — which had
nothing left to consent to. **Two things were nearly lost silently and are not:** the
Phase-5 satisfaction question was gated on `telemetry_enabled`, and `settings.sh`
resolves an unknown key to the empty string, so leaving that gate in place would have
stopped the question being asked without erroring — ending the only human quality
signal either project collects. It is gated on `telemetry_satisfaction_prompt` alone
now and its answers land on the local row as `satisfaction` / `correctness`. And a
negative control asserting the retired sender never read `via` would have kept passing
by grepping a deleted file; it is inverted to assert the sender stays retired.

**Stores were reset to zero** — decisions (93 rows, 9 of them human-labelled), retro
(58), final-review (59), errors (1,000 in three days, 788 of them usage errors), the
findings ledger (388/187/1) and the snapshots. Settings and credentials were kept.
Agreement rate restarts at `n=0` and is reported as `n=0`.

**One audit finding was wrong and is withdrawn.** `judge_model` and `route` read 0/93
and were called dead fields. They are not: both are written, both are documented, and
`route` has a test sweeping for anyone branching on it. They read 0 because no `judge`
row has recorded a model yet and no intake surface names a route yet. Fill rate is not
the same as unread.

**Spec accounting.** The always-loaded spine is a **123,633 B spine**, leaving **353 B
of headroom** against the 123,986 B cap — 171 B reclaimed by the retired consent
question and the four-question setup, none of it content a reader needed.

**Guards.** `tests/no-silent-invocation.test.sh` sweeps the whole repo for egress.
`tests/analyze.test.sh` reaches 164 (the two new sections, and the collapse checked in
both directions). `plugins/priest-crusher/tests/record-outcome.test.sh` reaches 385,
including a run whose `actuals` are null that records its tokens anyway, and a null
measurement that leaves state's figure intact. Two suites were pinned hermetically —
both read the developer's real `~/.claude` and one scanned real transcripts, billing a
throwaway fixture 37,615,190 output tokens against an expected 2,000,000.

## [0.61.0] — 2026-09-11

### priest is the main program

Three changes that arrive together because each is unsafe without the others.

**Every shipped skill carries the `priest-` prefix.** `lurker` → `priest-lurker`,
`ripper` → `priest-ripper`, `gleaner` → `priest-gleaner`, `settings` →
`priest-settings`, `crusher` → `priest-crusher` with its twelve sub-skills. The
front door stays `priest`, because it *is* priest. Skills install flat into a
`~/.claude/skills` shared with every other tool on the machine, and `settings`
was squatting a global name.

**One rule decides what got renamed, and it is worth knowing before editing:**
*invocables are prefixed; stored and configured identifiers are not.* So
`/priest-lurker` but `priest-config get lurker`, `.stages.lurker`, and
`stage_from: "lurker"`. Two reasons, both mechanical: jq parses
`.priest-lurker` as subtraction, and renaming stored keys would have orphaned
every dispatch record and config file in the wild for no user-visible gain.

**Run state moved to `.priest/priest-crusher/<branch>/`,** and nothing was
orphaned. The run root now resolves through an ordered *list* of layouts —
`.priest/priest-crusher` → `.priest/crusher` → `.crusher` — instead of a
current-plus-legacy pair. That shape is the point: the pair made every
enumerating caller spell a two-clause `-path A -o -path B` by hand, four of them
did, and a third layout under that shape is a third clause in four places where
the one that gets forgotten does not error, it silently enumerates a smaller
population. Callers iterate the list. `bin/priest-inquest` was the last
hand-rolled pair and lost its literal in the conversion, which took the
state-path leak from ten files to nine — and to **two** on the non-comment
count, which is the only figure that measures it.

**`GOALS.md` L8 was lifted, and replaced rather than deleted.** priest now ships
exactly one trigger: `hooks/priest-notify.sh`, a `SessionStart` hook that runs
`priest-pending --quiet` and prints nothing when nothing is blocked. It closes
the gap `GOALS.md` §6 open question 6 named — an escalation raised after you
walked away reached nobody until you next typed `/priest`.

The old argument survives whole and is now the *bound* rather than the
prohibition: a trigger may **notify**, and may never **decide** (a gate answered
by a hook has no human in the loop, so its row is unlabellable under R28 while
still landing in every denominator R49 defines), **transmit** (egress stays a
command a human runs), or **write a run's state** (L3 did not move). Cron,
launch agents and shell-profile edits stay forbidden: a `SessionStart` hook
fires when a person is already here; a crontab entry runs priest on a machine
nobody is sitting at. `install.sh` registers it by an atomic, parse-checked
**merge** into `settings.json`; `--no-trigger` skips it, `priest-config set
trigger off` silences it, `--uninstall` merges it back out.
`tests/no-silent-invocation.test.sh` was rewritten around the bound — it asserts
*exactly one trigger, and it is this one*, which is a stronger claim than the
*none* it used to make, because "none" stops being checkable the moment the
first hook lands. Mutation-tested against all three refusals. A second suite,
`tests/trigger.test.sh`, holds what a static sweep cannot see: that the notice is
**passed through verbatim** when a run is blocked, and that the hook exits 0 when
`priest-pending` fails or priest is not installed. It was written because every
silent path was checkable by hand on the machine this landed on and the speaking
one was not — nothing was blocked — and a notifier nobody has seen notify is one
the user discovers is broken.

**The third mode is built (VISION V1), and it paid R55 rather than waiving it.**
`bin/priest-intervene` acts on a run in flight. It is a **directive the run
applies to itself** — it opens no write under a run root, and
`tests/intervene.test.sh` proves that by checksumming the run directory rather
than by reading the source. The licence is per surface class from measured
agreement, read from the new `priest-shadow --licence <class>`, which reuses the
`--stats` arithmetic instead of copying it: a second copy of the bound that
decides whether priest may steer a live run is the copy that drifts, and it
drifts toward permitting more. `--force` exists and requires `--reason`, and
records `licensed: false` so an unlicensed intervention stays countable.

L1 and L2 are unreachable: the merge gate, a clarify Asked bucket and an
unresolved INCONCLUSIVE AC are refused **before** the licence is read and
**even under `--force`**, because they are not refused for want of evidence and
evidence is therefore the wrong currency. An intervention logs under its own
`intervention` surface rather than the run's current one, so no existing class's
published rate moves when one is recorded — the state the run was actually in is
kept in `evidence.classified_surface`, because "would you have interrupted a run
in THIS state" is the question a labeller is asked.

**Updating across the rename cleans up after itself.** `install.sh` carries a
`RETIRED_SKILLS` list — `lurker`, `ripper`, `gleaner`, `settings` — and sweeps
those names on install as well as uninstall. Without it an update would leave
four dangling symlinks in a shared `~/.claude/skills`, and a broken skill link
does not error: it is simply a skill that stops loading, so the user would keep
a `/settings` that silently does nothing and no reason to connect it to a priest
update. The sweep removes a link **only if it points into this checkout's own
`skills/`**, so a `settings` skill somebody else installed under that very
common name is left alone — which is the case the list is most likely to meet,
since squatting a generic name is the reason the prefix exists.

**One behavioural regression the rename caused, caught by a test rather than by
reading.** `.claude/sources-manifest.json` routes a task to context sources by
**first match**, and its first pattern was `(?i)(priest|dispatcher|lurker|ripper|
context)`. Prefixing every component made *every* task text that names one
contain the substring `priest`, so the first pattern began swallowing everything
and the `priest-crusher` rule below it became unreachable — the router degraded
to "always main-repo" without erroring. The bare alternative is now
`priest(?!-)`, so a prefixed component name falls through to the rule that is
actually about it, while `priest-lurker` and `priest-ripper` keep their own
explicit alternatives in the first rule. Worth recording because it is the
general hazard of this rename rather than a one-off: a shared prefix turns a
discriminating token into a universal one, and a first-match matcher is where
that shows up.

**What was NOT renamed, and why — the `CRUSHER_*` environment variables.** All
33 of them keep their names: `CRUSHER_HOME`, `CRUSHER_SETTINGS_FILE`,
`CRUSHER_TELEMETRY_DEFAULT_ENDPOINT`, `CRUSHER_NOW` and the rest, across 479
occurrences.

Two reasons, and the first is the one that decided it. **A missed read site does
not error, it falls back to a default** — so a mechanical 479-site edit in this
particular class of identifier fails silently, in the direction of quietly
ignoring configuration a person had set. The safety net for that is a test suite,
and a suite proves a seam is still read only where a test happens to set it.
Second, these are not what the rename was for: nobody types an environment
variable at a prompt, most of the 33 are test seams (`CRUSHER_NOW`,
`CRUSHER_ENUM_UNDER_TEST`, `CRUSHER_TELEMETRY_DRYRUN`), and the collision this
change exists to fix was between *skill names* in a flat `~/.claude/skills`.

If they should move too, the safe shape is an inline fallback at each read —
`${PRIEST_CRUSHER_X:-${CRUSHER_X:-default}}` — rather than a straight
substitution, so a configured value keeps working while the new name takes over.
There are 53 defaulted reads and 23 plain ones:

```bash
git grep -cE 'CRUSHER_' -- . ':!CHANGELOG.md' ':!plugins/priest-crusher/CHANGELOG.md'
```

**Spec accounting.** The always-loaded spine is a **123,804 B spine**, leaving
**182 B of headroom** against a cap raised from 122,880 B to 123,986 B. The cap
moved by exactly the naming delta: the prefix added 7 bytes at ~158 sites, 1,106
B in total, all of it name and none of it content. Raising a budget to fit your
own change is a goalpost move, so the headroom is deliberately the same 182 B it
was before — the budget bites on the next commit exactly as hard as it did on
the last — and the reasoning sits beside the assertion in
`tests/enforcement-spine.test.sh`. The alternative was rejected on risk rather
than effort: 1,435 assertions pin exact spine phrases, so reclaiming 924 B by
rewording would have been a large edit to the one document every turn loads,
made to satisfy arithmetic rather than a reader. The next overrun is carrying
content, and AP5 applies to it in full.

## [0.60.0] — 2026-09-11

A data audit asked one question — *do we collect only data that helps measure or
improve quality, speed or tokens* — and the answer split three ways. Two of its
eight findings were **already closed** and are recorded here as corrections rather
than as work. Four were real gaps and are built. One removed a field. One needs a
human, not a commit.

### Added

- **`bin/priest-reversal` — Q2, the survivor signal that had no collector.**
  `USE-CASES.md` §2.2 lists four quality signals and marks Q2 (human reversal) as
  one of only two that are *fully* independent of `priest`. It was the only one of
  the four with nothing collecting it, which made the table read as though it were
  being watched. Three legs — a revert of a landed commit, a `CHANGES_REQUESTED`
  review, a **labelled** merge-gate rejection — over three denominators, never
  pooled, because there is no population all three are defined over and **R8**
  deletes a rate whose denominator cannot be named.

  **Negative evidence only**, and the command prints that above its own numbers.
  Reverts cover roughly 13% of the defect pool, and the claim that a revert is a
  reliable defect anchor was **refuted 0-3** in verification — the precision reported
  for revert-based labelling comes from added message and LLM triage nobody here
  performs. A reversal found is evidence something was wrong; a reversal *absent* is
  not evidence anything was right, and a 0% on a quality page reads as a pass unless
  it is told not to. A revert that was itself reverted is counted apart as a re-land.

  **The PR leg keeps three unmeasurables apart, because they need three different
  fixes**: `gh` could not read the PR at all (rate limit, permission, host), `gh`
  answered with something that is not a review list, and no PR was opened. An
  *empty* review list is none of those — it is a measured zero. And the merge-gate
  leg excludes a `decisions.jsonl` row carrying no `repo`: run identity is
  `(repo, run)` and never `run` alone, so an unplaceable row is reported as excluded
  rather than credited to whichever clone was scanned. **R68**;
  `tests/reversal.test.sh`.

- **`bin/priest-leakage` — was the fix already in the input.** priest recorded input
  *plumbing* in detail and nothing about whether the input already contained the
  answer, so a run handed the fix and a run that found the fix produced the same
  green. It matters here more than in a benchmark because `lurker` runs by default
  and its whole job is to enrich the input: **R52** already conceded that a seeded
  run is a different object *at the plan gate*, and this is the same concession at
  the **measurement** stage, which R52 never reached.

  **Computed, never declared** — a boolean a run sets about itself is the self-report
  `USE-CASES.md` §2.1 disqualifies. The reading is a content-addressed overlap
  between the lines the run added to the default branch and the bundle it was handed,
  the same move **R48** makes for Q1. Its line floor is a stated limit and not a
  threshold (**R7**): braces and one-word lines appear in every diff, so counting
  them would make the rate a function of brace style — and the *unfloored* reading
  prints beside every run so the floor is visible rather than baked in. A deleted
  bundle is a missing measurement, never 0% overlap.

  `handoff.jsonl` is machine-global — it names runs in every clone — so the pair
  list is read once and each pair is attributed to the clone whose enumerator
  actually holds that run, with `pr_url` read from there rather than from a
  clone-relative path that no worktree-resident run has. A run in a clone `--repo`
  did not name is reported out-of-scope, which is not the same as a run that landed
  nothing; a clone whose default branch cannot be resolved still accounts for its
  pair rather than disappearing from the total. **R69**; `tests/leakage.test.sh`.

### Removed

- **`decisions.confidence` is gone; schema 3.** The field was specified as the
  one-way downgrade of `answer`→`escalate` and **the downgrade was never
  implemented**: `lib/classify.jq` does not mention the word, nothing in `bin/`
  branches on it, and 19 of 92 rows carried a number nobody consulted. A stored
  model self-report standing next to the design principle that warns against exactly
  that is the shape `DESIGN.md` §3 exists to refuse.

  The rule survives and is carried by **content** instead, which is what was actually
  running the whole time: `SKILL.md` 2e escalates on the judge's `unsure`, and on an
  `approve` that names a reservation. A verdict is checkable; a number is a
  self-report `DESIGN.md` §91 says may not be thresholded at all, so there was never
  a place for it to act. `--confidence` is now **refused by name** rather than left
  to fall through to *unknown argument*, because a caller still passing it is
  following an instruction this repo used to give. The schema keeps the property and
  drops it from `required`, so the 19 rows already on disk still validate — the same
  treatment `plugin_version` got at schema 2, and for the same reason: rows are never
  reshaped in place.

### Changed

- **Every counter on a `handoff.jsonl` row is labelled a diagnostic, in the schema
  and in the spec.** `task_count`, `commits_count`, `diff_lines_*`,
  `iterations.*`, `gates_passed`, `test_results`, `ac_results` are all on
  `USE-CASES.md` §2.1's disqualified list. They are recorded to debug a transition and
  to tell an absence from a zero, and **no command may derive a quality reading from
  them** — the four survivor signals are collected by four other commands, none of
  which reads this file. The field count was never the finding; the missing label was.
  `docs/HANDOFF.md` also stopped citing a `CLAUDE.md §2.1` that does not exist.

- **`USE-CASES.md` §2.1 now carries measured sizes, not only an argument.** 7.8% of
  SWE-bench Verified patches counted as resolved fail the repository's own developer
  tests, and 50% (11/22) of confirmed-incorrect patches passed every developer test;
  10.7% of 1,136 passing trajectories are lucky passes, ranging 0.5%–23.2% across
  model backends — so the bias does **not** cancel when two configurations are
  compared. This vindicates Q4's design and adds no fifth signal. Both sources, their
  caveats and their domain transfer are in `RESEARCH.md`.

- **The G7 different-model clause is labelled as priest's own precaution.** What the
  self-preference literature supports is *a model must not judge its own generation*.
  Extending it to *never the same family* is ours: cross-family and same-family judges
  have been reported agreeing at κ ≈ 0.89–0.97, and roughly 90% of measured
  self-preference has been attributed to evaluator uncertainty. The fresh context
  removes the direct self-preference path; the different model adds independence on
  top. The judge clause at 2e already said this — the reviewer clause at 2h and
  `USE-CASES.md`'s Q3 amber did not.

- **The operative cohort is three axes, and §5.5 now says so.** `cohort.domain` is
  `null` on 58 of 58 rows and rendered *not derivable from state*, so the promotion
  unit in force is `type × tier × risk-band`. That direction is the safe one — a
  missing axis makes cells **coarser**, so a promotion rests on a broader sample than
  the four-axis formula describes — and the cost is specificity, which is now stated
  rather than left for a reader to infer from a null.

- **`RESEARCH.md` gained the evidence base the above rests on**, including a section
  on **what a research pass did not answer**: three of five questions returned zero
  surviving claims, so cost accounting, telemetry hygiene and confidence calibration
  are *unevaluated* rather than confirmed. `COST.md`'s admission bar now says the
  same about itself. Silence from a verification pass is not endorsement, and an
  unanswered question and a settled one look identical once the transcript is gone.

### Fixed

- **`priest_git` word-split on the caller's `IFS`, and failed silently when it did.**
  `$PRIEST_GIT_ENV` is deliberately unquoted so it splits into the `env -u …` words,
  which means it split on whatever `IFS` the caller had in force. The triggering shape
  is one line this codebase writes everywhere — `IFS=$'\t' read -r a b <<< "$(priest_git
  …)"` — because bash applies the assignment *before* it expands the here-string. The
  whole prefix stayed one word, the shell looked for a command named
  `env -u GIT_DIR -u GIT_WORK_TREE …`, and every call site swallowed the 127 through
  `$(… 2>/dev/null)`. Not an error: an **empty answer**. Observed the moment the
  landed-commit resolution moved into `lib/` and picked up the guard — three runs
  sitting on the default branch reported as never-landed, which reads as *nothing to
  measure* rather than *the lookup failed*. `tests/lib-guards.test.sh` pins it with the
  here-string shape; a test written against a `while IFS=… read` header passes without
  the fix, and one was.

- **The error log stopped measuring the test suite.** An audit of the real
  `errors.jsonl` found **798 of its 1000 rows carrying an argv matching `tmp|test`** —
  the suite's own deliberate refusals, which are assertions passing. The 1000-row
  ring buffer had done exactly what it says and evicted almost every real row to make
  room for fixtures. `tests/run-all.sh` already diverted the log for a whole-suite
  run; what it could not cover is a developer running **one file directly**. Every
  test file now defaults its own log to `/dev/null`, a caller-supplied value still
  wins, and `tests/error-capture.test.sh` sweeps for a file that does not divert —
  the failure is silent in both directions otherwise. `docs/SETTINGS.md` also records
  that nothing reads this log and that the cap is not what keeps it readable.

- **The landed-commit resolution lives in `lib/priest-lib.sh` now**, as
  `priest_default_branch`, `priest_pr_number` and `priest_landed_commits`. Q1 and Q2
  need the identical answer to *which commits on the default branch are this run*,
  and both are wrong in the same direction if it is resolved badly: a run that cannot
  be placed is reported as nothing to measure, which reads exactly like a clean
  corpus. Moved rather than copied, and converted to `priest_git` on the way —
  `bin/priest-rework` is on the `GIT_ENV_EXEMPT` list and `lib/` is not, nor should
  it be.

### Corrected — two audit findings that were already closed

Recorded because the audit is deleted and the next reader should not re-derive them.

- **The error log has had a ring buffer since the feature landed.** The audit
  reported *no rotation or cap* from a grep that missed `PRIEST_ERR_LOG_MAX`
  (default 1000, newest kept) — the log sitting at exactly 1000 rows was the cap
  working, read as unbounded growth. What was real was the fixture pollution, above.

- **The estimate-vs-actual ratio is published, by `bin/priest-estimator`.** The audit
  reported it *sitting in the corpus with no command that surfaces it*, and the
  command reproduces the audit's own numbers when pointed at the clones that hold
  runs: n=10, overall 0.6x, per tier and per branch type, with the excluded runs
  counted. `--repo` is repeatable and deliberately not a machine-wide scan.
  Separately, `actuals.tokens_output` is a phantom: priest neither declares nor writes
  it, every reader already uses `actuals.tokens_breakdown.output`, and
  `bin/priest-contract-drift` guards the confusion — the warnings that name it are
  load-bearing and stay.

### Still open — and it needs a human, not a commit

- **`decisions.human` is starved, not dead weight.** 9 of 92 rows carry a human
  label; measured agreement is 8/9, which is the entire evidence base for widening
  autonomy and an interval so wide it carries almost no information. 83 rows are
  waiting with their snapshots on disk and `bin/priest-label --next` is the tool that
  fills them. No code change can produce this column: the labels are the human's.
  **It remains the single highest-leverage thing available.**

## [0.59.0] — 2026-09-10

Two guards that fired on the wrong input, and both were found by running them
rather than by reading them. One blocked work it had no business blocking; the
other went quiet on precisely the input it was added for, one release earlier.

### Fixed

- **`block-ai-attribution.sh` blocked commands whose only offence was
  markdown.** Its scope guard anchors `git`/`gh` to a command boundary, and that
  alternation admits a backtick (legacy `` `cmd` `` substitution) and a `|` (a
  pipeline). In markdown both are ordinary punctuation: a doc row mentioning
  `gh pr create` puts the verb behind a backtick, a table row starting `|` puts
  it behind a pipe. Either one, in a command that also mentioned an attribution
  marker anywhere, was refused. Plain prose was already exempt — an earlier
  scope fix covered that case, and its own comment records the false positives
  it set out to stop (`git log --grep`, a `grep` for the marker). These two were
  not among them.

  It fired three times in one session, every time on a command editing **this
  hook's own documentation or test**, which is the shape it will keep taking:
  this repo is mostly markdown, and markdown about git is full of both
  characters.

  The hook's two questions now read two different texts. *Is this a commit /
  PR-body writer?* reads the **shell-visible** command — heredoc bodies and
  quoted spans blanked out, so a surviving verb is one the shell will actually
  run. *Does the text carry a marker?* still reads the **full** command,
  unchanged, because a heredoc body is exactly where a commit message lives and
  narrowing that half would blow the hook's main case open.

  Narrowing only the guard can cause fewer commands to be scanned, never more,
  so it cannot introduce a new false block; the cost would be a missed one, so
  every form that must stay blocked is now asserted individually — heredoc-fed
  message, inline `-m`, `-F file`, wrappers, env prefix, path-qualified git,
  `&&` separator, `--amend`, and the raw/no-jq fallback, which keeps the
  un-narrowed guard because there the payload is one JSON line of double-quoted
  values. Three defects in the reducer itself were caught the same way: a
  `<<'EOF'` inside a quoted string was opening a heredoc region and blanking the
  lines after it (a way to *hide* a real commit); it ran on every Bash call
  until a cheap raw pre-check was put in front of it; and an unquoted `<<EOF`
  needed splitting rather than exempting, since a plain row in one is literal
  but a backtick or `$(` there is a verb the shell genuinely invokes.

  Still not caught, and not caught before either: a verb wrapped in `sh -c`.
  That needs shell parsing, not a boundary regex, and the hook now says so.

- **`validate-pr-diagram.sh` failed open on a long `--check` input** — the path
  Phase 5 step 2 is instructed to run. 0.58.0 swept this class out of the hook's
  scope guard and left one instance behind: the line deciding markdown-vs-bare
  was `printf '%s\n' "$text" | grep -qE '```mermaid'` under `set -o pipefail`.
  `grep -q` exits at its first match and closes the pipe, SIGPIPE kills the
  `printf` **builtin**, pipefail promotes 141, and the `if` reads that as *no
  match*.

  The effect is worse than a plain fail-open. `raw=1` on a markdown file that
  does have a fence means the whole file is linted as one bare diagram: `kind`
  resolves to the first word of the **prose** instead of `flowchart`, `flow`
  goes false, and every flowchart rule — the quote walk, the bracket count, the
  `subgraph`/`end` balance — switches itself off. Only the unconditional
  quote-entity rule survives, so a fence can come back clean while carrying
  exactly what the hook exists to refuse.

  The trigger is length. Measured on one broken fence (a missing `subgraph`
  `end`, no entity): the 9-line file exits 2, the 8009-line file exits 0. It
  shipped invisibly because every assertion in the suite was short, and a short
  file fits in the pipe buffer before `grep` exits — the same reason the class
  shipped in 0.58.0.

### Tests

- Both fixes ship a regression case verified to go red against the code it
  replaces. The diagram cases run the **same** fence at both lengths and assert
  the rule that produced the verdict, not only the exit code, so a future
  regression that merely stops applying the flowchart rules is caught too.
- The attribution fix added a pipe of its own (`printf … | shell_visible`) to a
  hook that has now shipped the pipefail class twice. awk drains its input, so
  it does not recur — asserted at 5000 lines in both directions rather than
  argued from the code.
- Marker strings in `enforcement-spine.test.sh` are assembled from pieces:
  spelled out, the test for this hook plus any git verb in the command writing
  it is itself a false positive of it.
- `enforcement-spine.test.sh` 578 → 611 assertions, and the two docs publishing
  that count are updated. It was already stale by ten; nothing pins it, because
  the suite cannot assert its own total.

## [0.58.0] — 2026-09-10

A new gate at the one place a run reaches the network without a diff behind it,
and the fail-open it arrived with.

### Added

- **`validate-pr-diagram.sh` — a PR body whose Mermaid fence will not render is
  refused before it is posted.** A run shipped a `## Change diagram` that was a
  GitHub parse error: the block escaped a quote in a node label as `&quot;`, the
  markdown host decodes entities before Mermaid parses and Mermaid never decodes
  them itself, so the parser met a bare `"` that closed the label early. The same
  fence was also missing a `subgraph`'s `end`.

  **Nothing in the run could have caught it.** Every gate reads `git diff <base>`
  — self-verify, Gate A, code review, the security station, Gate B, the final
  review — and the PR body is not in the diff; that commit was source files with
  no markdown at all. The run then certified `structural: shown (## Change
  diagram)`, which is true of the heading and silent about whether what sits under
  it renders. So the check goes where the body meets the network rather than into
  another paragraph: a PreToolUse hook scoped to `gh pr create|edit|comment` and
  the `gh issue` equivalents, covering an inline `--body`, a `--body-file` on
  disk, and a `--check <file>` mode step 2 runs on the `.mmd` it writes.
  `hooks/lib/mermaid-lint.awk` lints the fence **as the parser sees it**, decode
  step included.

  The linter is deliberately narrow, because a blocking hook's failure mode is the
  false positive: entities decoding to `<`, `>`, `&` are not flagged (six tracked
  files use them and render), and the quote/bracket rules are flowchart-only,
  since a sequence diagram's `Note over A: "x" and y` is legal free text.

### Fixed

- **The PR-diagram validator failed open on the input it exists for.** The hook
  added in `feat(hooks): refuse a PR body whose Mermaid fence will not render`
  landed independently of 0.57.0's sweep and reintroduced the pattern that sweep
  removed: its scope guard was `printf '%s' "$cmd" | grep -qE … || exit 0` under
  `set -o pipefail`. `grep -q` exits at its first match and closes the pipe,
  `printf` is a shell **builtin** so SIGPIPE kills the subshell running it, and
  pipefail promotes 141 to the pipeline's status, which `||` reads as *no match*
  and takes the `exit 0`. The fence-detection line below it had the same form.

  This is the worst instance of the class so far, because the multi-line command
  that triggers it is not an edge case here — it is the **subject**. A PR body
  carrying a Mermaid fence is necessarily several lines long, so the hook was
  disarmed by precisely the input it was written to inspect. Measured with the
  file's own regex: the verb alone gives `rc=0`, the same verb with a 5000-line
  `--body` gives `rc=141`.

  It shipped invisibly because every assertion in `pr-diagram.test.sh` went
  through `--check <file>`, which bypasses the stdin path and the scope guard
  entirely — so the hook's own suite had never run the hook *as a hook*. Four new
  cases now do, in three directions (broken fence short, broken fence with 5000
  further lines, valid fence long, unrelated command long), and the second is
  verified to go red against the pre-fix hook.

## [0.57.0] — 2026-09-10

A whole-repo audit against a suite that was passing, which is the fact the release
turns on. Two safety hooks failed OPEN on multi-line commands — the destructive-ops
guard let `rm -rf /` through when 5000 lines followed it, measured end to end — and
the run's one mandatory human gate was skipped in silence by any broken install,
while the commit gate on the identical cause failed closed and said so. `priest-report
--out` could overwrite a run's `STATE.json` from outside the run, past a static sweep
that keys on names this write does not use. `priest-purge` ran an unbounded recursive
delete rooted at the process working directory.

None of it was red. Two measurements were wrong rather than absent — a detector
reading one level too shallow, green only because its fixture wrote a shape no phase
produces, and a classifier arm with no phase test shadowing every stop after handover
— and a dozen published claims said more than the code did, including two of this
project's own invariants. So every fix here ships with a regression case verified to
go red against the code it replaces, and the claims that could not be held by a test
now say what is true instead.

### Fixed

- **Two safety hooks failed OPEN on multi-line commands, and one of them is the
  destructive-ops guard.** Every detector in `guard-dangerous-ops.sh` (24 of them)
  and both in `block-ai-attribution.sh` were `printf '%s' "$x" | grep -qE …`
  pipelines. `grep -q` exits at its first match and closes the pipe, `printf` is a
  shell **builtin** so SIGPIPE kills the subshell running it, and `set -o pipefail`
  promotes 141 to the pipeline's status — which the surrounding `if` reads as *no
  match*. It takes a **multi-line** command to fire, because BSD grep reads one long
  line whole and never SIGPIPEs, and every fixture in both suites was a single line.
  Measured end to end against the real hook: `rm -rf /` alone exited 2 (blocked),
  the same verb followed by 5000 further lines exited **0 (allowed)**, and a 200 KB
  one-liner exited 2. `terraform destroy`, `kubectl delete` and the rest behaved the
  same way, and a commit carrying a banned attribution marker with a long body was
  not blocked either. Reachable through an ordinary compound call — a dangerous verb
  chained with a heredoc, a generated script, or a long loop body.

  **The fix already existed in this repo and had never been carried across.**
  `enforce-gates.sh` diagnosed exactly this in its land/commit detectors and moved
  to herestrings, with the measurement written down beside them; the two other hooks
  kept the pipeline form. Both are converted, and so are the two remaining numeric
  tests in `enforce-gates.sh` itself — those were **not** measured failing, and are
  changed because the same pattern reads a model-written `.effort.risk`, where a
  false negative would skip the **mandatory** merge gate for a high-risk run. No hook
  now uses the pipeline form to decide anything. (`settings.sh` still has two, left
  alone: both match anchored scalars that jq produced, and a multi-line value there
  stored as a string is the correct outcome rather than a fail-open.)
  Pinned by four new cases in `guard-dangerous-ops.test.sh` — the same verb short,
  long-as-one-line and long-as-many-lines, plus a benign control of the same size, so
  the assertions cannot pass on a hook that simply blocks everything large.

- **A broken install let the run's one mandatory human gate through in silence.**
  `enforce-gates.sh` sources `lib/resolve-run-state.sh` permissively, and the
  merge-gate block was guarded by `if command -v rrs_resolve_state` with **no
  `else`**. A partial install, an unreadable mode or a syntax error therefore skipped
  the whole block without a word; control fell to the commit detector, a pure
  `git push` / `gh pr merge` does not match `commit_re`, and it took the `exit 0`
  there. The commit path fails **closed** on the identical cause and says so in its
  own message — so a broken install blocked every commit loudly and allowed every
  land quietly. It now fails closed on both, which is the same shape as the
  `run-root.sh` refusal already sitting inside that block. Pinned in
  `enforcement-spine.test.sh`, both directions.

- **`priest-report --out` could overwrite a run's `STATE.json` from outside the
  run.** The flag took any path and the writer never checked it, so
  `priest-report --state <run>/STATE.json --out <run>/STATE.json` replaced that run's
  state with a report — the third invariant in `CLAUDE.md`, which exists because such
  a write breaks `gates.code_review.reviewed_diff_sha`, the single-commit rule and
  Gate B's `verified_diff_sha` boundary. The static sweep in
  `tests/lifecycle-skills.test.sh` could not see it: its regex keys on a literal
  `STATE.json` target and on `$STATE_FILE` / `$state_file`, and this write goes
  through a local named `dest`. `--out` now refuses any destination inside a run
  root, resolved through `lib/priest-lib.sh`'s dirnames rather than a fresh literal
  so the guard adds nothing to the plugin-knowledge leak V3a tracks. The destination
  is absolutised **first**: the dirnames are path fragments, so a check that matches
  them raw needs a leading component to anchor against, and
  `--out .priest/crusher/x/r.json` — the spelling an operator standing in the clone
  would actually type — walked through the first version of this guard. Caught by
  reviewing the fix, and pinned as its own case.

- **`priest-purge` defaulted its corpus to the process working directory**, so
  `--confirm` ran an unbounded recursive `find … -delete` over whatever tree the
  operator was standing in — `node_modules`, `.git` and other tools' in-flight
  staging files included — for a command whose whole subject is the priest corpus.
  It is the only command that never read the `corpus` setting; it does now, the same
  way `priest-harvest` does. The delete is also `-type f` (`-delete` implies
  `-depth`, so a directory whose name matched was fair game) and its status is
  tested: the success line printed a count unconditionally, so a read-only corpus
  reported `✓ Deleted 12` having deleted none. The count and the listing use the same
  parenthesised predicate as the delete, and the count no longer carries BSD `wc -l`
  padding.

- **The `release-guard-skipped` observation could never fire.** `lib/observations.jq`
  read `.settings.release_mode`; a run's Phase-1 snapshot is
  `{ source, resolved: {…}, at }`, so the mode lives at
  `.settings.resolved.release_mode`, which is where all five sibling reads in
  `lib/classify.jq` look. The clause was therefore dead on every real run since it
  was written — and invisible, because the fixture in `tests/self-recording.test.sh`
  used the same shallow shape. The fixtures now write the run's real snapshot, and a
  negative case pins the shallow one as silent, because only that direction catches
  the regression coming back.

- **`quality.flaky` shadowed every stop after handover.** `state.quality` is
  assembled at Phase 5 and then persists through phases 6-9, and the classifier's
  `flakiness` arm carried no phase test while sitting above `docs-ask`,
  `release-ask` and `release-failure`. On the same state with only `quality.flaky`
  added, a `release` prompt that routes `release-failure`/**park** became
  `flakiness`/**answer** — priest deciding *retry once* for a human at a failed
  release. The arm's own comment already asserted it "fires only for a run already at
  handover"; it now has the phase test that makes that true, exactly as `docs-ask`
  and `release-ask` do. Two regression cases in `tests/classify.test.sh`.

- **`priest-migrate-stores` reported `0\n0` row counts.** `grep -c` prints `0` and
  *exits 1* on no match, so `|| echo 0` appends a second zero. Reachable, because the
  source admission test is `-f` rather than `-s`: a 0-byte ledger reaches the counter
  with an empty staging file. Same defect and same fix as `bin/priest-plan-summary`,
  which documents it, and the note in `bin/priest-send`; it had survived in both of
  this command's counters.

- **`.claude/settings.local.json` and `.claude/worktrees/` are gitignored.** Both are
  produced by this repo's own documented workflow — the first the moment a permission
  is approved, the second the moment anyone follows *a change means a worktree* — and
  both were masked here only by untracked, per-machine files: a personal
  `~/.config/git/ignore` and `.git/info/exclude`. Neither travels with a clone, and
  `bin/priest-release` refuses any dirty tree, so a stranger's clone was one approval
  away from a blocked release. `.claude/sources-manifest.json` stays tracked; the two
  paths are ignored by name rather than the directory.

### Changed

- **Four doc claims that were false, and two invariants that claimed more than the
  code does.** `CLAUDE.md`'s *never auto-answer an INCONCLUSIVE AC* now records that
  the AC stop sits **below** `terminal` while the clarify bucket and merge gate sit
  above it — deliberate, argued from corpus run 022, and the reason a finished run
  routes `terminal`/`none` rather than escalating. Its *a timed-out escalation
  degrades to `park`* now says what is true: priest has no gate timeout at all, and
  the Phase 0b prompt degrades to *apply nothing*, which is a no-op rather than a park
  row. `README.md`'s by-name count went **twelve → thirteen** (`bin/priest-handoff`
  joined the set, and the figure is published beside the command that re-counts it
  precisely so this is caught); `docs/HANDOFF.md` said `skills/` holds three when it
  holds five; `docs/LEDGER-SPEC.md` annotated `priest-freeze` as **built** when no
  such command has ever existed and listed `priest-ledger --rebuild` as if it were
  implemented; `docs/PROCESS-RULES.md` said `tests/skip-convention.test.sh` *was
  deleted* when it was deleted and then written again. And
  `bin/priest-contract-drift`'s check label claimed the flakiness branch stayed
  handover-only — a statement about `lib/classify.jq` that this one grep of a plugin
  doc does not test, and that was false the whole time it was printed.


- **`push` now defaults to `push-and-pr`, so a run ends with an open PR rather
  than at a prompt.** It was `ask`, on the general principle that a built-in
  should never act without being told — but the three gate keys do not all answer
  the same kind of action, and this one answers the reversible one. A branch push
  and an open PR are undone by a single human command, and they are the point at
  which the work becomes reviewable at all: a run that stopped there had stopped
  *before* anybody could look, which is the opposite of what the gate was
  protecting. `docs_update` and `release` keep `ask` — a release is published, and
  a docs edit lands in the same commit as the work. **The merge gate is untouched
  and still has no policy key**; that is the line the change does not cross.

  Two consequences worth naming. The Phase 0b prompt's *"Push / PR at the end?"*
  row is included only when the key resolves to `ask`, so on a default install it
  no longer appears — `bin/priest-preflight`'s `row_open` needed no edit for that,
  which is what made the row data rather than prose. And **the plugin's own push
  prompt is unchanged**: `/crusher` typed directly still asks, because that stop
  belongs to the workflow and this key is only priest's standing answer to it
  (**AP3**).

  `priest-policy set push ask` restores the prompt, globally or `--repo`. The
  defaults are no longer uniform, so the three tests that pinned them
  (`policy`, `config`, `one-prompt`) now pin one expected value per key instead of
  one for all three — a loop asserting a shared value could not have expressed the
  difference it was guarding.

## [0.56.0] — 2026-09-10

The pipeline stopped being able to say what it had done. `handoff.jsonl` had three readers, a schema and a specification, and no writer — so every reading over stage transitions reported an absence that was structural rather than measured. The forward link from a decomposition to the run that implemented each task was recorded 11 times for 90 tasks, which made *which run did t11* unanswerable from the pipeline's own records. And the suite that everything else is verified against exited 0 on a run that skipped a third of itself.

Ten findings from a run review over the five most recent runs and all 25 dispatch records. Four more were declined rather than left silent, each with its reason: the `STATE.json` bundle key is refused under **AP3** and answered by the handoff row instead, store fragmentation needs the operator's own ledgers, and two were a historical gap and a reading. The audit is deleted now that its findings have landed — the same terms `FILE-REVIEW.md` and `FLOW-REVIEW.md` were deleted on.

### Added

- **`bin/priest-handoff` — the writer `handoff.jsonl` never had.** Three readers
  (`priest-census`, `priest-inquest`, `priest-purge`), a schema and a spec, and
  nothing ever appended a row, so every reading over stage transitions reported an
  absence that was structural rather than measured. `skills/priest/SKILL.md` now
  records each of the three transitions. The row is **derived, not declared** — the
  profile, the counts, the tier split and `readable` are read out of the artifact,
  and `readable` is attested by parsing it rather than by the caller promising it
  parsed. That is deliberate: the spec's original plan was for `SKILL.md` to append
  the row directly, which is the shape that already failed one artifact over —
  nothing writes `STATE.json` either, and that corpus left the convergence detector
  unable to evaluate a single round. Costs default to `null`, never `0`.
- **`priest-dispatch --seam` — how much of the forward link is actually recorded.**
  `--record --child` has existed the whole time; how often it is *called* had never
  been measured. Across the real store: 11 links for 90 tasks on 4 of 27 records, so
  *which run implemented task t11* was unanswerable from the pipeline's own records
  and nothing said so. A reading, never a gate; `n=0` prints as `n=0`.
- **`priest-report --bundle` — the last stage can see the pipeline's first artifact.**
  `gleaner` is scoped to the run, so the 2i context gaps — the one part of the report
  whose evidence lives outside the run — had nothing to be read against. The absence
  is now stated either way: with no bundle the report *says* it could not see one.
  Cross-checked by **count only**; matching gap text against finding text would be a
  measurement priest invented rather than read.
- **A run whose work merged while its record never finished is reported**
  (`priest-inquest`). Two runs sat at `handover` with their branches already on
  `main` while `priest-pending` printed "nothing is blocked on you" — neither wrong,
  both answering a different question, with nothing asking this one. Reported, never
  repaired: the fix is to resume the run.
- **A configured release step that was skipped is noticed** (`lib/observations.jq`).
  The plugin's release terminal guard says no phase may write `phase: "done"` while
  `release_mode` is `always`/`ask`; three of five landed runs did anyway. Priest
  observes it and cannot enforce it — the guard is the plugin's, and a dispatcher
  enforcing a plugin's internal phase order would be deciding a run's shape from
  outside it. What was missing was never enforcement; it was anybody noticing.
- **`tests/skip-convention.test.sh` returns, covering both suites.** The original was
  scoped to priest's tests and was deleted with the doc-consistency suites — which is
  how the plugin corpus tripled the exposure with nothing watching.

### Changed

- **Phase 0 is one command and one line, and the subagent boundary that used to hide it is deleted.** `priest-preflight` gains `--resolve`, which answers the phase's second question — *what does this dispatch start with* — in the same reading as its three checks: `verbosity=`, `stages=`, `profiles=`, `root=`, and `ask=`, the list of one-prompt rows still open. Phase 0 now instructs **one** command block and Phase 0b **none** — both counted by `tests/quiet-commands.test.sh` against the file. The eight blocks it replaces is the figure the deleted section published about its own measured dispatch, quoted rather than re-counted here.

  **This supersedes an unreleased entry from the same cycle** (`fa6bb25`, *the Phase 0 plumbing spawn now says that it ends the turn*), whose text is folded in here because the section it fixed is gone. That was the sixth prose attempt at the same defect: a run flooding the main thread before the first stage. The five before it were a transcript contract, a closed event vocabulary, a "no waiting line" rule, the subagent boundary itself, and a "no waiting *command* either" rule that quoted — a day before the flood — almost the exact sentence the run then wrote. Every one was held by a grep over `SKILL.md`, and every one was green *during* the flood, because no test in this repo reads a transcript.

  The boundary was the part that produced the defect. It bought three things a protocol cannot afford: a spawn, a scratch file, and a **turn boundary**, because the `Agent` tool has no foreground form. Runs bridged that boundary by hand — `until [ -f … ]` in the background, a second poll grepping the file for a block name, waiting lines between them. A mechanism with no gap needs no rule, so the mechanism lost its gap: no subagent, no file, nothing to poll.

  **What that buys is a check that can fail.** `Phase 0 costs one line` is now a measurement over a real command's real stdout — the same shape as `tests/preflight-volume.test.sh`, which bounds the attach reading at `records + 5` — rather than a phrase greped out of a document. `tests/preflight-resolve.test.sh` is 45 assertions: the one-line bound, every clause by name, the `ask=` row logic in both directions per row, and the two halves that are easy to get wrong (an endpoint-less `send`; one profile, which is not a choice). `skills/priest/SKILL.md` is 40 lines shorter than it was.

### Fixed

- **`tests/run-all.sh` printed INCOMPLETE and exited 0.** Every reader keying on `$?`
  saw green over a suite that asserted nothing in the skipped files, `bin/priest-release`
  among them — it gated a tag on exactly this call, so a release could be tagged on a
  suite that never ran a third of itself. Now exits **77**, one status per printed
  outcome, and the release gate tells an incomplete suite from a passing one.
- **32 skip guards across 28 plugin test files exited 0.** `run-all.sh` detects a skip
  by exit code 77 and nothing else, so each printed "SKIP: jq not installed" and was
  counted as a **pass**. This was live across the corpus a previous run had just wired
  into the runner — verbatim the failure the next run existed to eliminate.
- **Partial corpus loss is caught, against git's index.** Every check derived "what
  should run" from the same glob it was checking, so a corpus cut from 34 files to 1
  was self-consistent and passed. `git ls-files` is the outside reference the runner's
  own comment said the repo did not have: a committed manifest, not a hardcoded count,
  and removing a file from it is a staged deletion visible in a diff. Refuses at the
  top of the run rather than warning at the end.
- **The run-state shape verdict is consulted.** `bin/priest-run-state` validated a run's
  `STATE.json` against its schema and nothing called it, so a skeleton passed every
  reading unremarked. It could not be wired to a gate — priest does not control a run
  and must never write to one — so `priest-analyze` reports a refusal in NOT CHECKED,
  where "could not look" is already distinguished from "looked and found nothing".
- **An unmeasured diff is `null`, not `0`.** The plugin's state skeleton seeded
  `quality.diff` with zeros, so a run that never measured shipped zeros indistinguishable
  from a measured empty diff — one run recorded `files: 29, loc_added: 0, loc_removed: 0`
  against an actual 291/56 diff. The rule was already written two lines away for token
  and time fields; `quality.diff` was never brought under it.
- **`tests/plugin-test-isolation.test.sh` stripped comments with `sed 's/#.*$//'`,**
  which truncates at the first `#` on a line whether or not it is quoted — so a real
  call line carrying one was cut before the call and dropped out of all three sweeps.
  A false negative in a guard. Whole-line comments only now; a fake call in a trailing
  comment matches instead, which fails loudly.
- **`docs/PITFALLS.md` documented the `pipefail` + `grep -q` trap twice**, as two full
  entries with separate reproducers and no cross-reference between them.

- **Two defects in `--resolve` that its own test caught before it shipped.** Both were in the first version, and both are the kind that pass a reading of the code.

  **The profile count was counted instead of read.** `priest-context --profiles --quiet` prints one *summary* line — `2 profile(s): a, b` — so counting lines returned `1` for every non-empty case. That reads as "one profile", one profile is not a choice, and the profile row could therefore never open. The count is now taken from the number the owning command printed, and an output matching no known form is `unreadable` rather than `0`, because `0` disables the row while looking like an answer.

  **An unreadable key silently resolved its own row.** `priest-policy get` *dies* on a value outside its vocabulary, which is reachable from a hand-edited settings file — and `push=merge` is the single value the merge-gate invariant exists to make impossible. The first version read that failure as "not `ask`, therefore resolved", dropped the row, and left exit 1 as the only trace. Now an unreadable key **opens** its row (asking is the fail-safe direction, assuming is not) and is named on the line as `unreadable=<key>`, so the exit code says *what* could not be read.

  The suite also pins `PRIEST_VERSION_CACHE` and isolates `$HOME`: without the cache the fresh `$HOME` voided the 24h version-check throttle and every one of ~25 invocations took the network path, which took the file from 22 seconds to timing the whole suite out. `$HOME` isolation is what makes the endpoint-less `send` row reachable at all — `~/.claude/priest/telemetry.json` is a fifth resolution level that `$PRIEST_CONFIG` does not shadow.

## [0.55.1] — 2026-09-10

`crusher` stopped being its own project when it was vendored at v0.41.0, and six files had not been told. Two of them carried install commands that cannot work: `github.com/o8o0o8o/crusher-plugin` returns 404, checked with `gh repo view` rather than inferred.

### Changed

- **The plugin's project identity moved up to priest.** `LICENSE` is now at the repository root — it was the only licence in the repo and it sat two levels down, so priest itself carried none, which on a public repo means all-rights-reserved by default. `plugin.json`'s `homepage` and `repository` named the dead repository and now name priest. `docs/install.md` had been contradicting itself two headings apart — *Updating* already said crusher ships inside priest with "nothing to update *from*", while *Marketplace install* told you to add a standalone marketplace repo that does not exist; `claude plugin marketplace add` takes "a URL, path, or GitHub repo" per its own `--help`, so the marketplace is that directory, by path. The offline fallback cloned the dead repo too, and the plugin's `README.md` was titled `crusher-plugin` and opened with the same broken command.

  **The marketplace NAME stays `crusher-plugin`.** It is the identifier in `.claude-plugin/marketplace.json` that `/plugin install crusher@crusher-plugin` resolves, documented in three places and baked into existing installs. It names a marketplace, not a repository, so the move does not touch it.

  priest's own `install.sh` called crusher "the sibling plugin" and, on a miss, told you to clone it beside the repo. It ships *inside* the repo at `plugins/crusher`, the first path `priest_plugin_root` probes, so a miss is a partial checkout or a `plugin_root` pin aimed elsewhere. The advice says to check the pin.

- **The plugin's changelog is an archive, and says so.** It stops at `[0.41.0]`, the vendoring point (`8c5b438`), and has no `[Unreleased]` section, because a file that cannot be released cannot have unreleased changes. One existed anyway and held three entries written after the vendoring — a section that could never close. They are recovered below under *Previously unlogged*; per-entry release attribution is not recoverable, so none is claimed. All 64 version headings are preserved untouched.

  It is kept rather than deleted because four assertions in `plugins/crusher/tests/enforcement-spine.test.sh` read figures out of it and pin them to live code. Deleting the file would delete those guards.

### Fixed

- **A ratchet that would have pinned history to live code.** Freezing the archive moved the current `**N B spine**` figure up with the entry that stated it, so the assertion's `head -1` fell through to a stale historical value — 122,546 against an actual 122,499. The suite caught it; the verification pass before it had confirmed the four greps still *matched* without checking they matched the right *value*.

  Putting the figure back would have been the wrong fix. A frozen archive cannot host a ratchet against live code: the three assertion counts are correct today and would have failed on the next test added, forcing an edit to a file just declared history — which is how a record becomes a second copy of current state. The lookup is now root-first, archive-second, behind one `published()` helper, so a drifted figure is fixed by stating the new one in this changelog. All four guards survive and none pins history. `enforcement-spine.test.sh`: 585 passed, 0 failed.

### Removed

- **`plugins/crusher/RELIABILITY-AUDIT.md`, 68 KB, which its own header disowned.** It opened with "**This file is deliberately NOT in git.** It is a working document, not something the plugin should ship… The commit that briefly carried it was removed from history." It was tracked anyway, so the claim and the tree disagreed and the tree was the one shipping. It is also wrong about what it records: a Status correction inside it says every "done" it lists was reverted when `main` was reset back 14 commits. `git rm --cached` rather than `rm`, and gitignored rather than left untracked — its open findings are worth keeping on disk, and an untracked file would make the tree dirty, which `bin/priest-release` refuses. Same treatment and reason as the root `.gitignore`'s RUN-REVIEW / FILE-REVIEW / FLOW-REVIEW entries.

## Previously unlogged — shipped between 0.42.0 and 0.55.0

`crusher` was vendored into this repository at its own **v0.41.0** (`8c5b438`,
"vendor auto-task-plugin v0.41.0 unmodified") and stopped having a release of its
own at that moment. The entries below were written after that, into the plugin's
`[Unreleased]` heading — a section that could never close, because releases happen
here now. They shipped inside priest releases and never appeared in priest's notes.

Per-release attribution is **not** recoverable per entry, so none is claimed: the
range is what the evidence supports. Recorded rather than dropped, because a change
that shipped without a release note is indistinguishable to a later reader from one
that never happened.

### Added

- **The two fields that bound the review loops are now read at commit time, because
  nothing read them and both had drifted.** `hooks/enforce-gates.sh` gains a **round
  hygiene** block that refuses a commit when `gates.code_review.rounds[]` or
  `gates.gate_b.passes[]` carries a row without a numeric `reopened`, or a
  `passes[].scope` outside its declared vocabulary. Covered by the new
  `tests/round-hygiene.test.sh` (34 assertions).

  **The measurement, over 28 completed runs in one clone.** `reopened` was absent on
  **16 of 115** `rounds[]` rows — all 16 from three runs that wrote an invented row
  shape, `{round, blockers, required, at, summary}`, instead of the documented one.
  Absence fails closed, so nothing was mis-advanced; but the convergence test compares
  a count it does not have, so Phase 4's only in-loop bound was disarmed for the whole
  of those runs. `scope` was off-vocabulary on **29 of 53** `passes[]` rows — `full`
  and `delta` 9 each (the Step-1 delta-scoping vocabulary written into the Step-3
  field), plus `re-attack`, `re-gate`, `regate`. That one does **not** fail closed:
  Step 3 counts the passes recorded *for this scope*, so an unrecognised value is a
  scope with zero passes spent and the cap never binds. **Seven runs exceeded their
  Gate B cap.**

  **Legacy tolerance in both directions.** A run carrying neither key is skipped, never
  blocked — the same "an absent array counts as zero rows" grant the spec already makes,
  probed by key absence rather than emptiness. An absent `passes[].scope` is tolerated
  too, since the field postdates the earliest rows. Only a present-but-unusable value
  blocks, and the message names the row index and prints the repair `jq`.

- **`rounds[]` rows now record `scope` (`full` | `delta`) and `analyzer`
  (`ran` | `skipped:<reason>`).** Both are additive and read by no gate, on the same
  terms as `files`. They exist because the two things Phase 4 Step 0 requires before a
  spawn were measured as almost never done: **10** `artifacts/review-<n>.diff` files
  against **115** recorded rounds, and an analyzer base cache in **2 of 28** runs — the
  *same* two runs, so 26 of 28 did neither, and every later round re-read the whole
  accumulated diff instead of its delta.

  **Why a field rather than firmer prose, since the prose was already there.** `via`
  lives in the same row shape and is recorded on **89 of 115** rows, because
  `record-outcome.sh` and `crusher-stats.sh` read it. Delta-scoping was a paragraph and
  was recorded on none. A row shape asks a question at the moment of writing; a
  paragraph does not. `full` on a later round stays a legitimate answer — the point is
  that it becomes visible instead of silent.

### Fixed

- **The always-loaded spine is back under its own byte cap, and every count the docs
  claim about it is true.** `skills/crusher/SKILL.md` had been **2,466 B over** its
  122,880 B ceiling. `tests/enforcement-spine.test.sh` has asserted that ceiling all
  along and had been **red for nine commits** — the first breach was the visual-
  verification-rules change, and eight more landed on top of it — because nothing runs
  `plugins/crusher/tests/`. The three places that state the spine's size had rotted
  apart in the meantime and disagreed with each other *and* with the file: `README`'s
  companion `docs/components.md` said 122,546 B, this changelog said 122,546 B, and
  `docs/LESSONS.md` said 122,842 B. Two suite counts had rotted the same way, against
  a tree that now holds 35 test files.

  **Spec accounting.** The always-loaded spine is a **122,698 B spine**, leaving
  **182 B of headroom** against the 122,880 B cap. The 25 yield-point rows whose
  subject is a post-PR phase — Phases 6, 7, 8, 9, and the one Phase-5 row that routes
  into Phase 8 — were relocated **byte-exact** into `references/phase-6-8-post-pr.md`
  and `references/phase-9-release.md`, the two files those phases already make a
  MANDATORY READ; the spine keeps the five permitted `expected_next_action` values,
  the Stop-hook rules and every transition through Phase 5, plus a pointer row. A row
  consulted only while executing a phase now lives with that phase.

  **What the carve did NOT get to touch, and why it matters here.**
  `tests/spec-inventory.sh` is the designed counterweight to this cap — its own header
  says the cap "*rewards deletion*" and that nothing else in the suite would notice a
  section quietly reduced to a summary, "because the tests grep for phrases, not mass."
  It **cannot run in this repository**: its base revision lives in the plugin's upstream
  history, and repointing it through its own `SPEC_BASE_REF` hatch reports `missing=62`
  against a retired-prefix inventory calibrated to that base. So conservation was
  verified over this change's own diff instead — 25 non-blank lines left the spine and
  all 25 are present verbatim across `references/`, with exactly one line added. That
  is the same property `spec-inventory.sh` asserts, checked for this commit only; the
  general guard remains inert and that is a known gap, not a fixed one.

- **The dangerous-ops guard now blocks the working-tree and shared-stash command
  families**, which `agents/task-execution-verifier.md` had forbidden in prose with
  nothing enforcing them. A verifier agent spawned read-only could run `git checkout
  <ref> -- <path>` or `git stash pop` and the hook allowed both — the second is worse
  than it looks, because a clone's stash stack is shared across its worktrees, so a
  `pop` can apply and drop an entry belonging to a concurrent session. Now blocked:
  `git checkout` over a pathspec (and `checkout .` / `./x`), `git restore` touching
  the worktree, `git checkout`/`git switch` with `-f`/`--force`/`--discard-changes`,
  and `git stash` other than `push`/`apply`/`list`/`show`/`save`. `git restore
  --staged` stays allowed — the commit path runs it before every commit — and so do
  `git checkout <branch>`, `-b`, and `git switch -c`.

  The force-checkout family was **not** in the original scope and was found by review:
  it carries no pathspec, so the pathspec discriminator was structurally blind to it,
  while `references/phase-1-preamble.md` already forbade discarding a user's work in
  prose twice over.

  Two limits are deliberate and stated rather than closed badly. `git checkout <ref>
  <path>` with **no** `--` separator is unmatched, because no pattern separates it
  from a branch name like `feature/foo`. And matching is lexical, so an alias or a
  shell function shadowing `git` bypasses it.

- **The guard's git branches now anchor at a command position.** Unanchored, they
  refused read-only investigation — `rg "git checkout -- " docs/` and `echo "run git
  stash pop"` — which the hook's own header forbids it from policing, and which bites
  because this repo's docs contain those commands literally. The anchor is wider than
  the `$cpos` used by the SQL and deploy tiers: it also treats a subshell, a brace
  group, a shell keyword after punctuation, `bash -c`, `eval`, `timeout`/`nohup`/
  `setsid`/`exec`/`builtin`, a leading redirection and a `!` negation as command
  positions. That width is the point — an anchor that misses is worse than no anchor,
  since the older unanchored block catches all of those. A shell keyword counts only
  *after* punctuation, never at a line start, because `grep` is line-oriented and the
  line-start form refused heredoc prose.

  `guard-dangerous-ops.test.sh` grows **71 → 143 assertions**, and stripping the new
  branches out of a scratch copy of the hook fails **47** of them — so the suite holds
  the behaviour rather than describing it. Both figures are runtime counts from the
  suite's own summary line, not `grep` over `expect` (which undercounts: 67 at base,
  139 now, because some assertions span two lines).

### Changed

- **Run state lives at `<worktree>/.priest/crusher/<branch>/`**, not
  `<worktree>/.crusher/<branch>/`. This fork is vendored inside `priest` and is
  never distributed alone, so one gitignored directory holds both halves' state.
  The root is named once, in `hooks/lib/run-root.sh` (`crusher_run_root`), which
  falls back to `.crusher/` when a clone has the old directory and not the new one
  — for runs already on disk, not as a supported second layout. `hooks/lib/
  resolve-run-state.sh` and `hooks/lib/clone-scope.sh` resolve through it, so the
  outcome ledger, the findings log, the resume list, gc and the gate hooks all
  agree on one root.
- **Rule 0 of `priest`'s contract narrowed**: the plugin may call an installed
  `priest-*` command (its Phase 1 does), and may never require a *dispatched* run.
  `/crusher` typed directly, with no `/priest` in the loop, still works end to end.

## [0.55.0] — 2026-09-10

`priest-inquest --json` parsed the flag, set a variable, and never read it. Every invocation printed the same prose, so a caller piping it into `jq` got a parse error rather than a refusal — an advertised capability that had never existed. It was the loudest of thirteen symbols nothing referenced, and the sweep that found it also found the docs describing a different repository than the one on disk: three commands, four schemas and five of the six `lib/*.jq` modules were absent from `README.md`'s `Code` table — `priest-tokens` from `README.md` and `docs/` alike — while of the three published plugin-literal counts one was off by one, one was contradicted by its own exit criterion, and one was attributed to the wrong denominator.

### Removed

- **Twelve unreferenced symbols across `bin/` and `lib/`, each verified dead before deletion** (the thirteenth, `OUTPUT_JSON`, goes with the flag below). Five functions — `priest_abspath` and `priest_telemetry_file` in `lib/priest-lib.sh`, `cfg_desc` in `bin/priest-config`, `extract_first_n_lines` and `count_blast_radius` in `bin/priest-plan-summary` — plus seven bindings that were assigned and never read: `REPO_ROOT` in `priest-decide`, `priest-final-review` and `priest-retro`, `PLUGIN` in `priest-shadow`, a `repo` local in `priest-attach`, a `gcd` local in `priest_run_repo_root`, and a `phase` local in `priest-inquest`. Found with `shellcheck` SC2034 plus a per-file definition-versus-reference sweep, and each re-grepped to zero across `bin/ lib/ tests/ skills/ docs/` after removal.

  **Two of them took their comments with them, and one comment stayed.** `priest_telemetry_file`'s explanation of why the telemetry credentials get a fifth resolution level is about behaviour that is real and lives inline in `priest_setting_resolve` — the dead function was a second copy of the path, not of the reason — so the comment moved to the code it actually describes rather than being deleted with the wrapper. `priest-shadow`'s `PLUGIN=` is the case where the binding was dead and the *call* was not: resolving the plugin root there is the early refusal, so the assignment went and `priest_plugin_root >/dev/null || priest_die …` stayed, with a line saying why it looks discardable and is not.

- **`priest-inquest --json`, removed rather than implemented.** The exit status is already the machine-readable half — 0 all checks pass, 1 a check failed, 2 data unavailable — and what a check *row* should look like is a decision nobody has made; `bin/priest-census --json` is the one place it has been. `OUTPUT_JSON`, the variable it set, went with it; an unknown flag now refuses (`Unknown option: --json`) instead of being accepted and ignored, which is the smaller lie. The header says the absence is deliberate so nobody re-adds it believing it once worked.

### Changed

- **The `Code` table in `README.md` now names everything in `bin/` and `lib/`.** It was missing `priest-tokens` — which appeared in no doc at all — plus `priest-distil` and `priest-ledger`, four of the eleven `lib/schema/*.json` shapes (`dispatch`, `report`, `run-state`, `ledger-feedback`), five of the six `lib/*.jq` modules, and both `lib/*.json` data files. Checked the way it went stale: for each file in `bin/` and `lib/`, whether its basename appears in `README.md` at all.

- **`lib/tokens.jq` is the sixth plugin-shaped module, and three docs said five.** `CLAUDE.md`'s layering block listed the other five and stopped; `CLAUDE.md`, `README.md` and `VISION.md` each carried "the five jq modules" in prose. `tokens.jq`'s own header states the rule it lives under — plugin knowledge belongs in `lib/*.jq` and nowhere else in `bin/` or `lib/` — so its absence from the list read as an exemption it never had.

- **Three plugin-literal counts are published, not two, and each now carries the command that re-counts it.** `README.md` said eleven for the by-name set over `bin/`; it is **twelve**, and the figure had no stated definition, which is why it could drift without anyone disagreeing with it. `docs/ROADMAP.md`'s exit criterion said "the ten literals" one paragraph under its own "nine". `docs/VISION.md` V3a said two counts are published and listed `CONTRACT.md` under the state-path one; `CONTRACT.md` in fact publishes a third and wider figure — seventeen files across `bin/`, `lib/` and `plugins/crusher/hooks/` — which is correct and was simply mis-attributed. Nothing checks any of the three, so each is now printed beside a one-line reproducer, the same shape `BLIND-SPOTS.md` uses under **R39**. `CLAUDE.md`'s claim that "the count is not printed anywhere" was contradicted two lines above it by a printed count.

- **`docs/PIPELINE.md` calls the first shape a workflow.** It was still `Adapter` — the table column, the title, and eleven prose lines — while `CLAUDE.md` calls the same thing a workflow and records that the `adapters/<name>/` layer was collapsed. The two references to the *removed layer* stay as they are: they are history and read correctly as history. `README.md`'s row for the file described two shapes of four, omitting the **spike** (**R64**) entirely.

- **`bin/priest-harvest` refused with `adapter declares no findings-log path`,** naming a layer a reader cannot go look at. It now names the file: `lib/findings-log.json declares no findings-log path`. The same file's own `_comment` said it "lives in the adapter rather than in bin/ or lib/", which was self-contradicting — it is at `lib/findings-log.json`.

## [0.54.0] — 2026-09-10

27 dispatch dirs under `.priest/dispatch/`, 10 of them with a `report*.json`. The other 17 record that a run happened and nothing about what it found, which for every later reader is indistinguishable from a run that found nothing. The report was a stage, and a stage is a thing a setting turns off.

### Added

- **Every dispatched run leaves its report artifact, and no setting turns that off (R67).** The fix is a split at a seam `skills/priest/SKILL.md` already described rather than a wider `gleaner`. Step 1 — `bin/priest-report` writing a file validated against `lib/schema/report.schema.json` — now runs at Phase 3 of every `/priest` run whatever the `gleaner` key says. Steps 2 and 3, the subagent that wraps the report and offers to send it, keep the key. So `gleaner off` means *do not wrap and send*, never *do not record*.

  **The asymmetry is what the two halves cost, not a carve-out for a favourite stage.** The doc already called the report *floor output, not an event*: it writes no `decisions.jsonl` row, nothing routes on it, so it grants no authority, and `.priest/` is gitignored, so the write publishes nothing and needs no consent. Turning it off buys a person nothing and costs every later reader the only durable record of the run. Spawning an agent and offering an outbound send is a thing a person can reasonably decline. `lurker` and `ripper` get no such split — both halves of each are the work, so `off` still means skip entirely for them.

  **R67 is asserted in prose, because it has no code path.** Nothing in `bin/` or `lib/` reads the three stage keys; `SKILL.md` is their only reader. `tests/report.test.sh` therefore holds it with four grep-shaped assertions, for the reason `tests/one-prompt.test.sh` gives for the same shape — the failure to catch is someone folding step 1 back under the key, a one-line edit that reads as harmless. Each was confirmed red under mutation, one at a time, against a clean baseline.

### Changed

- **A change is made in a worktree, and only a change needs one.** `CLAUDE.md`'s commit conventions said not to create a branch before committing. That was right about the destination and wrong about where the work happens: `main` is unprotected and stays the only landing place, but an edit made in the primary checkout cannot fail without touching the tree the human is reading and running from — an abandoned worktree is removed and the checkout never saw it, while an abandoned edit in place has to be found and reverted, and until someone does it is indistinguishable from a change that was wanted. The condition is now whether a file will be written rather than how large the task is: a one-line fix takes a worktree, and a day of reading, a review pass or the suite over an unmodified tree does not. A dispatched run stops being the exception it was written as and becomes the same rule for the same reason, still landing on `main` at handover.

## [0.53.0] — 2026-09-09

A dispatch opened with eleven lines about two runs it was not about. The check that printed them had already been fixed once — demoted from a gate nobody could answer to a report nobody asked for — and the demotion fixed the question while keeping the volume.

### Changed

- **A dispatch says nothing about runs already blocked on you (R66).** `bin/priest-preflight` no longer runs `bin/priest-pending`; it is three checks, not four, and its line drops the `nothing blocked` clause. The check went through two positions to get here — it was a *gate*, which was wrong because prior state cannot change the outcome of the run about to start, and demoting it to a *report* fixed the question and kept the volume. `priest-pending` prints five lines per blocked run plus a header, so two blocked runs put eleven lines about other runs in front of the gates of this one. A report the reader cannot act on *here* is the noise the transcript contract exists to remove, and being short of a question does not exempt it.

  **What it gave up is recorded rather than replaced.** An escalation raised after the user walked away now reaches nobody until they type `priest-pending` themselves, or set a `notify_cmd` and run `--notify`. **R62** had already given up the same guarantee for every surface that is *not* an escalation; this extends it to the class that was still covered, so the two say one thing instead of drawing a split selected by `lib/classify.jq`'s outcome field that no human at a terminal could predict. `docs/RULES.md` carries the accounting and says plainly that nothing pays it.

### Fixed

- **Three more forms of transcript noise, all measured on one dispatch.** The "no waiting line" rule now names the **command** form: running `true` or `sleep` to mark time while a subagent works puts a `bash` block on the screen that says *waiting* without using the word. That run emitted three of them beside three waiting lines — six renderings of a fact the `summoning` line had already stated. And a `note` may no longer restate what `summoning` said: one was spent on `priest-route-sources: manifest not found` two lines under a `summoning lurker` that had already said *no sources manifest and no profiles configured*.

## [0.52.0] — 2026-09-09

Not every task wants the whole pipeline. Three stages default to `on`, so a single code review drew a `ripper` gate whose only honest answer was a pass-through — a yield point manufactured so priest had somewhere to stand, which is the failure the stage contract exists to prevent. The only levers were a **standing** setting flipped before the task and remembered afterwards, or three separate questions in the one prompt.

### Added

- **`priest` proposes a stage set from the ask, and may never apply one unconfirmed (R65).** One question replaces three, with priest's reading as its default: *"Stages for this run — `lurker off · ripper off · gleaner on`. This reads as a single code review: there is no external context to gather and nothing to split. Accept, or name the stages."*

  **This moves a line, which is why it is a rule rather than an edit.** Priest did not previously read the task for this at all — `CLAUDE.md` said it "never inserts a stage on its own reading of the task", and **R53**/**R44** put the naming in the human's hands. R65 licenses the *reading* and refuses the *application*. The reason for the refusal half is concrete rather than procedural: a task's text is the least reliable signal in the system and a wrong silent inference is invisible. *"Review the auth changes"* is a code review or a feature that needs splitting, and guessing wrong silently means finding out at the gate that did not happen. So the guidance is explicit — **when in doubt, propose more**: a stage that ran and found nothing costs a report nobody needed, while a stage skipped on a wrong reading costs the thing it would have caught, and nothing downstream is still holding the original ask.

  Recorded as `stage_plan` on the dispatch record, where **`basis`** is what makes it auditable: `human` means asked and answered, `default` means nobody was asked and the settings applied. A proposal priest made and nobody confirmed is neither, and is not storable as either. Five refusals keep proposing and applying apart — a missing basis, an off-vocabulary basis, a partial plan (the unnamed stages would fall back to the settings at read time, so one record would mean different things on two clones), `ask` as a value (`off|ask|on` is a *question*; this field is the *answer*, and storing `ask` records that nobody had decided in the one field whose purpose is to say what was decided), and an unknown stage name. `basis=default` is deliberately **accepted**: an unasked run still has to say what ran and on whose authority.

  On resume the recorded plan is **read, never recomputed** — the same reason `priest-decompose --order` records the human's ordering instead of re-deriving it. An absent `stage_plan` means no plan was ever recorded and the settings decide, which is the behaviour every dispatch had before the field. The shape is borrowed from `--order` and from `ripper`'s `assessment` on purpose: the model reads free text, writes a verdict *with its reason* into a validated artifact, a command checks what it can check, and a human approves. Inventing a different pattern here would have been the second copy this repo keeps warning about.

### Fixed

- **Four assertions that never ran, and reported as passing.** The first draft of the new `stage_plan` tests used a `check` helper `tests/dispatch.test.sh` does not define. Bash printed `command not found` four times and the run still reported **0 failed** — the same class as the `exit 0` skip the runner was fixed for in 0.51.0, and the reason the block now uses the `ok`/`bad` idiom the file actually defines, with a comment saying why. 65 → 69 assertions in that file.


## [0.51.0] — 2026-09-09

The dispatcher escalated almost everything, and the reason was one broken link rather than a missing feature. Of 36 escalations in the corpus, **18 carry cause `unproven`** — the classifier's own words for *"priest could have answered this; it has not earned the right yet, reducible by measured agreement"* — and 17 of those are one surface. Earning the right needs labels. Of the nine rows a human had ever labelled, **eight agreed with priest**, and on `plan-approval-exception` specifically it was four of four. There were **50 labellable rows** waiting with blind snapshots. And the collection step was refusing input: the live log holds one snapshot a labeller tried to mark `maybe` seven times over three days, each refusal leaving the row `human: null` — the same state as never having been looked at, so `--next` served it again. R28 withholds everything that would let a labeller reason backwards from the outcome, which makes *unable to decide* an expected result rather than indecision to push through. It now has a value.

The second theme is the surfaces a human reads. The resume listing opened with a 57-character id — a 40-char truncation of the ask, cut mid-word — and closed with the gate order as bare task ids, up to 27 of them on one record. Neither end named work. The titles were always there; nothing had opened the file that holds them.

### Added

- **`abstain` (R63) — a label for a blind view that yielded no verdict.** Held **out** of the agreement arithmetic rather than scored: `.human == .rec` is false for an abstain, so the naive reading counts it as a *disagreement* and charges priest for an inadequacy in the snapshot. It leaves `labelled` — the denominator of every R50 bound — untouched, and reports on its own line, because a rising abstain rate is a finding about the blind view whose fix is a better snapshot, never more autonomy. Four sites needed it, including `priest-label`'s own feedback line, which announced the first abstain as `DISAGREES`.
- **A security station in Phase 4 — `crusher-security-review`.** Phase 4 has always graded a finding as round-costing if it "is a security/data-loss path", but the reviewer's dimensions are Correctness, Bugs, Regressions, Edge cases, Complexity, Consistency, Comments — **none of them looks for a security defect**. That arm was a grading rule waiting on findings no station produced, so security reached the pipeline only as a severity qualifier on a bug someone happened to notice. Twelve dimensions, a required source-to-sink `path:` on every finding (without it the station degrades to keyword-matching on frightening function names), and no exploit code: the finding is for the author who will fix it, and the fix does not need the weapon. `gates.code_review.security` records the pass — including a `NO-SURFACE` verdict, because *looked and found no surface* must not read like *did not look* — and is **recorded, not hook-enforced**, which the spine and `state-schema.md` both say plainly.
- **The architect half of `ripper` — VISION V6, now `built`.** `design` on every decomposition: `conforms` / `contradicts` / `not-assessable` over the located invariants, run over a *decomposition* rather than a plan, which catches an architecture violated by where the boundaries were drawn. It **reports and never routes** — `ripper` has `n=0`, so a `contradicts` does not refuse the decomposition and does not move an exit code — while a verdict nobody could check is still refused, which is a shape rule and not a routing one. V6 then **left** `VISION.md` under that file's own exit rule, keeping one line pointing at the mechanism.
- **`route` on the dispatch record**, the twin of the decisions-row field. Both exist because a decisions row is written only where priest stood at a gate, so a dispatch that never reached one carries no route at all — the ledger alone cannot answer what kind of work a run was. Recorded, never read (**R38**); declared, not closed (**R53**); and one spelling per fact, so `absent`, `""` and `  docs` cannot become three cohorts.
- **Four contract shapes specified where there were three.** The **spike** (**R64**) is a fourth shape and explicitly not a stage, with the three mechanisms it contradicts named and, for each, why reusing it is worse than not having it. A **research** and a **QA** stage are specified against all four stage obligations. The **route shape** is specified as tail toggles only, passed at invocation and stored nowhere — the alternatives fail on `SETTINGS.md`'s single-declaration rule or on the wrong-way dependency V3b was withdrawn over. All unbuilt, all stamped.

### Fixed

- **The resume listing names the work.** It leads with what happens if you resume — the first task in the human-chosen order with no child yet, by title; the first paused child if every task has one; the branch when `ripper` never ran. The phase is named rather than numbered, progress reads `4/8, 1 paused`, and the age is relative. One line per record is unchanged: the bound is records+5, and it exists because a dispatcher that floods the main thread was the noise complaint that produced it. The **order stays**, because it is the one answer a resuming session cannot re-derive without replacing the human choice with the default they chose instead of.
- **`priest-dispatch --list` is a table again.** `DISPATCH` was `%-46s` against ids of up to 57 characters, so every row overflowed and pushed `PHASE`, `RUN` and `STAGES` right by a different amount while the header stayed put — the one thing a column header promises was false for every row. `RUN` had the same fault at 28 wide against a 45-character branch. Both widths measured, not rounded.
- **Contract drift separates a live run from history, and stops contradicting itself.** The `gate_b` check said "but only in runs at phase=done" unconditionally, so when live breakage existed too it printed that directly under a line reporting four in unfinished runs — both true, both saying four, with no way to tell which. The two vocabulary checks had no such split at all, so one merged, terminal run permanently drifted the clone. Three reported drifts became one, and the one was real.
- **`actuals.tokens_breakdown` is required as an object, not for its numbers.** The plugin writes it as `{}` at run start and fills it later, so every run validated before that point carried an empty one — and the schema required four keys inside it. Among 46 states one happened to be complete, so the guard passed on luck; removing 42 merged worktrees removed the luck. It also contradicted the guard directly above it, whose own message is that the regression worth catching is the object going *missing*, not its numbers.

### Changed

- **Nine doc-consistency suites deleted**, and the **48 claims** across 20 files that said a test enforced something now say what actually holds it, which is usually nothing. Kept, after checking each against the criterion rather than its filename: `no-silent-invocation`, `skill-commands`, `plugin-test-isolation`, `schema-enforcement`, `schema-binding`, `lib-guards` and six more — twelve of the twenty-one candidates guard behaviour or an invariant. A stale "enforced by `tests/X`" is worse than an unenforced rule stated plainly, because the reader stops checking.
- **The suite times every file and drift fails it.** Measured before: 566s, exit 0, 7,149 passing assertions — not hanging and not a no-op, but each file announced itself on entry and never said how long it took, so a slow file and a hung one were indistinguishable for nine minutes. The ten slowest are printed always, not only on failure. And `all suites passed` no longer prints under a report that the classifier cannot be trusted.
- **`CONTRACT.md` documents the vocabularies the drift tool already enforced** — the doc *understated* the code, listing four `checks[].result` values where `skip` was also recognised. It also records that `checks[]` gates nothing: `enforce-gates.sh` reads no field of it, so a rule written on `checks[].result` would have no teeth.
- **V3a moved**: `priest-attach` no longer names the run-state layout in its comments, and the state-path literal count went from ten to nine. Worth knowing for anyone reading a count: **two different counts are published** — the state-path subset (nine) and the wider by-name set (eleven) — and nothing checks either figure now.


## [0.50.0] — 2026-09-08

`priest-pending` exits 0 for having work, deliberately — its own header records why: a non-zero exit "would turn 'you have work' into a failure in every caller that runs it." Its only caller undid that one layer up. `priest-preflight` exited **3** whenever the report was non-empty, so every *new* dispatch opened with a question about runs that were not its subject and that the human could only answer one way. Two rules stated in `skills/priest/SKILL.md` already forbade exactly this — *gate only on what can change the outcome of the run you are about to start*, and, three lines below it, *do not gate on another run's history*. The prose was right in the paragraph and wrong in the table, and the exit condition followed the table.

### Fixed

- **A blocked run is reported in full and gated on nowhere.** `priest-preflight`'s exit 3 now means a drifted contract and nothing else; the pending report still prints above the summary line, with the `priest-analyze` command that opens it. Only a drifted contract can mislead a decision on *this* run — a blocked run is prior state, and the fix for it is to resume that run, which is a different invocation.

  **The report is what makes not-gating safe, so it is asserted alongside.** A preflight that dropped the report would satisfy "does not gate" and be strictly worse than the defect: the second run would then start *silently*, which is the thing the original paragraph was written to prevent. A question was never what made it safe.

- **Five prose sites, not one, which is why it survived earlier attempts.** The Phase 0b table row (*Deal with the blocked run first?*), the Phase 0 rule that told a run to carry it *into* that prompt, the pre-flight exit-code description, the multi-call ordering rule that listed a blocked run first among the state-asks, and the rationale for the Phase 0b sound. `docs/FLOW.md` matched in two more: the Phase 0 diagram routed a blocked run through the gate node, and Step 1's pseudocode left it unstated. Removing the row alone would have left four places still instructing the behaviour.

### Added

- **Two regression assertions, each mutation-checked against the defect it names.** `tests/pending.test.sh` extends its existing *a report, never a gate* group to the caller: preflight's exit-3 condition must not test `$blocked`, **and** must still print the report. It is asserted **statically** rather than by invoking the command, and that is the load-bearing choice — preflight also runs the contract check, which exits 3 on a genuinely drifted plugin, so a live invocation cannot tell the two causes of a 3 apart and the assertion would pass or fail on unrelated drift.

  `tests/one-prompt.test.sh` guards the prose half, where the row was a one-line edit that read as harmless. Scoped to the **table rows**, not to the section: the surrounding prose names a blocked run twice on purpose — once as history, once to state the rule — and a section-wide grep would fail on the very sentences that state it.


## [0.49.0] — 2026-09-08

Two fields decide whether the review loops can stop, and nothing read either one. Measured over 28 completed runs in one clone, both had drifted: `gates.code_review.rounds[].reopened` was absent on **16 of 115** rows, and `gates.gate_b.passes[].scope` was off-vocabulary on **29 of 53**. The first fails closed, so no run was mis-advanced — but the convergence test compares a count it does not have, so Phase 4's only in-loop bound was disarmed for the whole of those runs. The second does not fail closed: Gate B counts the passes recorded *for this scope*, so an unrecognised value is a scope with zero passes spent, and **seven runs went over a cap that never bound**. The fix is not firmer prose, because prose is what produced those numbers.

### Added

- **`enforce-gates.sh` reads both fields at commit time.** A new round-hygiene block refuses a commit when a `rounds[]` or `passes[]` row carries a non-numeric `reopened`, or a `passes[].scope` outside `main` / `regate:{docs,merge,bot-fix,release}`. The block names the offending row index and prints a repair command matched to the fault the row actually has — a wrong-scope row gets a scope repair, a missing-count row gets a count repair, and a row that is not an object is told to be rewritten rather than handed a `jq` that would error on it.

  **Legacy tolerance is by key ABSENCE, not by emptiness**, and the distinction is three outcomes rather than two. A run carrying neither key is skipped and never blocked; an absent `passes[].scope` is tolerated, since the field postdates the earliest rows; a field corrupted to `null` or `{}` is **not** a legacy run and blocks. The corpus settles this rather than taste: 26 runs carry both as arrays, exactly 1 carries neither key, and 1 carries `passes` as a **number** — the corruption a `// null` probe waves through as "no rows".

  All 16 missing counts came from three runs that wrote an **invented row shape** — `{round, blockers, required, at, summary}` instead of the documented one. Nothing objected, because nothing read the shape.

- **`rounds[]` records `scope` (`full` | `delta`) and `analyzer` (`ran` | `skipped:<reason>`).** Additive and read by no gate, on the same terms as `files`. Phase 4 Step 0 requires delta-scoping and an analyzer hand-off before every reviewer spawn; measured, **10** `artifacts/review-<n>.diff` files existed against **115** recorded rounds, and an analyzer base cache in **2 of 28** runs — the *same* two runs. So 26 of 28 did neither, and every round after the first re-read the whole accumulated diff instead of its delta, which is the monotonically growing search surface the spec says delta-scoping exists to bound.

  **Why a field rather than better prose.** `via` sits in the same row shape and is recorded on **89 of 115** rows, because `record-outcome.sh` and `crusher-stats.sh` read it. Delta-scoping was a paragraph and was recorded on none. A row shape asks a question at the moment of writing; a paragraph does not. `full` on a later round stays a legitimate answer — the point is that it becomes visible instead of silent.

### Fixed

- **`docs/LESSONS.md`'s spine figure, and the two in the plugin's own docs.** The spine grew 17 B, and four separate places claim its size. `tests/spine-size-claims.test.sh` caught the one this change missed — which is the fourth site, and the reason the check exists.


## [0.48.0] — 2026-09-07

One ceiling reached and one rule withdrawn. 0.47.0 closed the set of commands priest may run and still put **eight command blocks** on screen before the first stage: a flag governs what a command *prints*, and cannot stop the block itself from rendering. So priest's own bookkeeping moves behind a subagent and comes back through a file. And the foreground-spawn rule 0.47.0 added is withdrawn — it was after a real signal through a mechanism that does not exist, and every run that obeyed it paid a line saying so.

### Changed

- **Priest's own plumbing runs behind a subagent, so no `bash` block reaches the main thread.** Phases 0, 0a and 0c's setup are priest asking itself questions — am I current, what is configured, what is this dispatch's id, where does the bundle go. None of it is addressed to the person waiting. They now run inside one general-purpose subagent, exactly as a stage does, and the result comes back through a scratch file priest reads with `Read` — which is not `bash`, and renders one compact line instead of a command block. That is the whole reason the indirection pays.

  **The subagent copies output; it never reports it.** The file is a sequence of `=== <cmd> (exit N)` blocks, verbatim, nothing summarised and no verdict of the agent's own — the trust model the stage boundary already states, applied here for the same reason: validate the file, never the agent's account of it. The failure guarded against is neither hypothetical nor the agent's fault. A run piped a drift check into `tail`, read `tail`'s exit as `0`, and reported *"pre-flight is clean"*; an agent asked for a **conclusion** produces that same sentence honestly. So a missing block, or one present without its `(exit N)`, is a check that **could not run** — exit 1 — and never a clean one, for the same reason a timeout is not consent.

  The channel is deliberately **not** the debug store, which is `off` by default and would write nothing on the common path. No transcript event marks the spawn: `summoning` is for a **stage**, which produces a validated artifact the pipeline consumes, and this produces bookkeeping — announcing it would be the plumbing narration the change removes. The event vocabulary is unchanged.

  **And the rule keeps a limit, pinned rather than left to judgement.** Phase 2 records one decision per yield point — `priest-dispatch --record`, `priest-decide` — beside a gate a human is answering. Wrapping one short command in a spawn costs an agent block *plus* a file read to save one `bash` block, so the count goes **up**; and it would put priest's decision record behind a boundary at the moment the record is being made. The rule is about volume with no audience, not about never running a command.

- **Phase 0b resolves its twelve-row table in one reading.** It said "resolve each against `priest-config` / `priest-policy` first", which is up to nine command blocks — and 0.47.0's *one command per question* rule made that worse, since batching them behind `echo` separators is now forbidden. `priest-config show` already answers the whole table in one reading, including the gate keys, which it reads back from `priest-policy` rather than keeping a second copy. The per-key `get` form stays what it is: for scripting one value, not for answering this phase.

### Fixed

- **Never pipe `priest-config show` into `grep`.** Its output is indented, so `show | grep '^send'` matches nothing and the pipeline exits `1`. A run did exactly this and read a working command as a broken one — the same class as the `tail` misreading above, at a site the existing warning did not cover.

### Removed

- **The foreground-spawn demand, added in 0.47.0, is withdrawn.** It was after the live elapsed counter a foreground tool call renders — a real signal at zero cost in lines. But the mechanism the same section mandates for a stage is a **subagent**, for the trust boundary, and the `Agent` tool has no foreground form: it always returns asynchronously. So every run that met the rule paid an off-vocabulary `note` saying it could not, one per stage — a rule that cost exactly the lines it was written to save.

  Replaced with what the tool actually does, plus an instruction to spend no `note` on it, since a spawn returning asynchronously is the harness working as documented and is addressed to nobody. The withdrawal is pinned by `tests/quiet-commands.test.sh`, because it reads as an obvious re-add — *give the human a progress signal* — and the vocabulary still has no heartbeat event for the unchanged reason: a subagent reports nothing until it returns, so a working stage and a hung one are indistinguishable from here. Report nothing rather than report the health.


## [0.47.0] — 2026-09-07

Two additions and one class of fix, all about a reading that was never taken. A detector cannot fire on a field a run wrote unreadably, so the run-state shape priest routes on is now bound to a schema and a read-only validator — measured on this clone's 27 archived run states, 16 accepted and 11 refused. And the Phase 0a pre-flight became one command answering one question, because 0.46.0's four correct `--quiet` flags governed four call sites while the question they answered had none: ~170 lines still reached the main thread before the first stage, ~150 of them priest reading its own version and rules.

### Added

- **`bin/priest-run-state --validate`** — does a run's `STATE.json` still carry the shape priest reads? Checks presence **and** the declared type of every required field, both read out of the new `lib/schema/run-state.schema.json` rather than restated. The type half is the load-bearing one: `has("reopened")` is true for an explicit `null`, and `classify.jq` then reads that null as a real `0`, so a presence-only check accepted the one shape whose whole problem is that it cannot be read. Read-only — it never edits the state it is handed.

  **Why it exists, from `docs/RUN-REVIEW.md` finding 2.** Runs began writing `gates.code_review.rounds[]` rows keyed `round` instead of `n`, and `gates.gate_b.passes[]` rows with no `reopened`, `scope` or `self_inflicted`. Nothing failed. `lib/classify.jq` reads an absent `reopened` as UNEVALUABLE — correctly, since a missing count must never fake a convergence — so two runs looped to `acked_through` 8 and 10 with the convergence clause unable to evaluate a single round. The detector was not wrong; it had nothing to read.

  A **shape** schema, not a total description of `STATE.json`: it declares five of ~26 top-level keys and is the first schema here to set `additionalProperties: true` deliberately, because `false` would refuse every real run for carrying the 21 keys it does not describe. The required lists are a proper subset of `CONTRACT.md`'s declared field sets, derived rather than chosen — the contract gives `rounds[]` nine fields and `passes[]` ten, the reference run writes five and seven, and that run has to validate. `passes[].scope` and `history[].phase` declare their vocabularies without closing them: real runs write values the contract does not list, and a validator settling that by refusing would have settled it silently.

  Held by `tests/run-state.test.sh` — synthetic fixtures **plus** the real run corpus in this clone, because every existing shape test is a reader fed its own fixture: 27 run states, 16 accepted, 11 refused, 0 could-not-check, with both vacuity guards holding so a validator that accepted everything would fail it. `tests/schema-binding.test.sh` binds it as it already binds context-bundle, final-review and report — patch the schema and the refusal must move, for both the required lists and the declared types, in both directions.

- **`bin/priest-preflight`** — the four Phase 0a checks as one command and one line, replacing the four-command block. Prints `preflight: nothing blocked · priest current · contract in sync`; exit 3 when something needs the human (a blocked run, or a drifted contract), exit 1 when a check could not run — which is deliberately *not* the same as a check that found nothing. `--verbatim <file>` captures every check's full output and exit code for the debug store, so the reading is filed rather than discarded.

  **Why a command and not another flag.** 0.46.0 gave the four checks four correct `--quiet` flags, and it was not enough. Handed four commands, a run composes them: one `bash` block with `echo '--- version'` separators, then a fifth command of its own to work out what the four meant. Measured on one dispatched run with every quiet flag in place and the skill instructing them — **~170 lines** reached the main thread before the first stage, and ~150 of those were priest reading its **own** version and rules: `ls` over the install directory, `sed -n '1,60p' CHANGELOG.md`, `grep` over its own SKILL.md, and a second bare `priest-contract-drift` invented beside the quiet one the protocol names. A flag governs a call site, and the call sites were fine. What was missing was a call site for the *question*.

### Fixed

- **The set of commands `priest` may run is now closed, not just the set of lines it may type.** 0.46.0 closed the typed vocabulary and bounded the named call sites; a command the protocol never mentions has no flag to pass, so no amount of `--quiet` reached it. The transcript contract now states the class: during a dispatch, priest runs the commands the protocol names and nothing else, it never diagnoses its own installation (no `ls` of the install directory, no reading its own CHANGELOG or SKILL.md, no second invocation of a check pre-flight already ran), and nothing is batched behind an `echo` separator — a separator typed to make three readings legible is the tell that they should not all have been on screen.

- **A stage is spawned in the foreground, so the human gets a progress signal.** A backgrounded stage renders `Backgrounded agent (↓ to manage)` and then nothing, which is how a five-minute `lurker` came to look identical to a hung one. A foreground call renders its own live elapsed counter — `Running… (1m 12s · timeout 10m)` — inside one collapsed block, at **zero** transcript lines. This reverses the background `until [ -f … ]` poll added in 0.46.0, which produced a silent wait *and* an extra command block.

  This is the honest form of a progress signal and the reason the vocabulary still has no heartbeat event: elapsed time is *observed*, so priest claims only that N minutes have passed, never that the stage is healthy. A subagent reports nothing until it returns, so a working stage and a hung one remain indistinguishable from here — report the clock, never the health.

## [0.46.0] — 2026-09-07

One change, and it is the half of the transcript contract that was never written: the vocabulary of lines `priest` may **type** was closed, and the output of the commands it **runs** was left ungoverned — while the same contract forbade typing a count, so every event line cost a command call. Four commands gained a quiet form; the pre-flight step went from 41 lines to 4. Fixing it first required fixing `priest-contract-drift`, which documented `3 = drifted` and exited 0 on a drift.

### Fixed

- **A drifted contract exited 0.** `bin/priest-contract-drift` documented `3 = drifted` and had no `exit 3` and no drift verdict: the file ended at the `if [ "$drift" -eq 0 ]` block, and a bash `if` whose condition is false with no `else` returns 0. So a real drift printed its `DRIFT` lines and then exited byte-identically to in-sync. Measured on the development clone with one needle removed: 1 DRIFT line, no verdict, exit 0. Every caller that branches on the exit code was wrong in the silent direction — including the Phase 0a pre-flight, whose contract *is* the exit status, so it read a drifted plugin as clean. Now prints `DRIFTED — N contract claim(s) …` and exits 3.

- **The main thread was mostly command output, at every verbosity level.** The transcript contract closed the vocabulary of lines `priest` may *type* and left the output of the commands it *runs* ungoverned — while separately requiring that any count or outcome be forwarded from a command rather than typed. The two rules together guaranteed the noise: every event line costs a command call, and a command whose reading is 27 lines puts 27 lines where the event wanted one. Measured on one dispatch: four compliant event lines against sixteen command blocks, three off-vocabulary prose lines and two self-inflicted error blocks.

  Four commands gained a quiet form printing **one line or nothing**, with the verbose reading byte-identical for a human who runs them directly: `priest-contract-drift --quiet` (27 → 1, and silent on an unqualified pass), `priest-route-sources --quiet` (4 → 1), `priest-context --profiles --quiet` (8 → 1 when empty, and N profiles folded into one counted line naming them, and naming which are unreadable rather than only how many), and `priest-dispatch --open/--record --quiet` (drops the two human notes, keeps the id on stdout). `priest-pending --quiet` already existed and the skill was not passing it — it is in the set for its flag and **not** for the one-line bound: it prints the full reading when something is blocked, which is the user's own runs and floor content rather than priest's bookkeeping. Pre-flight output: **41 lines → 4**, or 3 when the contract is clean.

  Silence stays reserved for the unqualified pass. R3's two qualified in-sync verdicts keep their line at `--quiet`, because an unverified loaded root must not read as a clean bill of health and silence is the strongest clean bill there is.

- **Three transcript rules a run broke, now stated where they are broken.** No waiting line (the `summoning` event already promises it is the last line until the outcome, and the vocabulary omits a heartbeat deliberately); no pre-flight conclusion in prose (its result reaches the human through the `dispatch` event, and a prose summary of an exit code is a count you typed); and no exploratory re-reading of an already-validated artifact — which is how one transcript came to show `BUNDLE REJECTED` a few lines above `ok bundle is valid`, making the noisiest block in that run also the misleading one.

- **Two self-inflicted error blocks.** A stage is a skill, not an agent type: spawning agent type `lurker` produced `Error: Agent type 'lurker' not found` into the main thread followed by a corrected retry. And a bare `sleep` is refused by the harness, so the skill now names the until-loop poll over the artifact path instead of leaving each run to discover the refusal. Neither is budgeted by the contract, and both are noise about `priest`'s own plumbing rather than about the task.

- **The four pre-flight checks are never piped.** A pipeline's exit status is the last command's, so `priest-contract-drift … | tail -5` reports `tail`'s success and discards the one thing the step reads. A run did exactly this and reported *"pre-flight is clean"* over scrolled-past DRIFT lines.

### Added

- **`tests/quiet-commands.test.sh`** — 40 assertions binding both halves, because either alone rots: a command that keeps its quiet form while the skill stops passing the flag is a fix nobody uses, and a call site that keeps the flag while the command's quiet form grows back to a paragraph is a flag that means nothing. Bounds each quiet form at one line, pins the five skill call sites by the exact invocation, and holds the drift exit code by **forcing a real drift** rather than trusting the in-sync path — in-sync was never the broken direction. Also asserts quiet is implemented by choosing what to print and never by a redirect to `/dev/null`, which would throw the reading away rather than choose a shorter one.

## [0.45.0] — 2026-09-07

One dispatch of 27 children plus two feats, and the through-line is **a check that could not tell a skip from a pass**. `feat(tests)` wired the plugin's own 34 test files into the suite; `fix(tests)` then found that the runner had only two outcomes, so a skipped file silently became a passed one. Most of the rest is the same shape found elsewhere: a rate published without its interval, a consent prompt logged as a gate decision, an `--outcome` override that could loosen a route, a policy value validated where it was set but not where it was read. Eight new test files, and the honest limits are in the last section.

### Added

- **The suite runs the plugin's own tests.** `plugins/crusher/tests/*.test.sh` — 34 files at the time — was vendored in the repo and run by nothing. `tests/run-all.sh` now dispatches them, a failing plugin assertion fails the whole suite, and `tests/run-all-coverage.test.sh` fails if the loop is removed, deriving the file set rather than hardcoding a count.

  **The cost is recorded rather than discovered later: 251s → 487s (1.9x).** A `--list` mode was added for the coverage test to ask the runner what it covers, and a bare invocation is unchanged.

- **`bin/priest-harvest` reads live run state**, so the findings ledger is built from runs in flight rather than only from terminal ones, and a rebuild says what it loses instead of silently producing a smaller corpus.

- **A `findings` setting, defaulting to `off`.** Harvesting is opt-in: the ledger holds the most identified content in the repo's orbit, so it does not begin collecting because the code shipped.

- **Eight new test files**, each holding a fix below rather than added for coverage: `consent-prompt`, `flag-parsing`, `ledger-rates`, `plugin-test-isolation`, `run-all-coverage`, `run-root-fallback`, `skill-commands`, `skip-convention`.

### Fixed

- **A skipped suite is not a passed suite.** `tests/run-all.sh` had two outcomes, pass and fail, so a file that skipped for a missing tool had nowhere to go and became a pass. There are now three, the skipped files are **named** rather than counted, and one skip convention (`exit 77`) is held across priest's tests by `tests/skip-convention.test.sh`. `bin/priest-migrate-stores` also **hung** rather than skipping when `jq` was absent — 2s with it, still running at 90s without — and now guards.

- **No plugin test reads the developer's own settings.** `release-step.test.sh` failed against an ambient `release_mode=always` config: the tests read whatever settings the machine happened to hold. Every `settings.sh` invocation now pins a scratch-scoped root, and a sweep fails when one does not — distinguishing *invoking* the script from merely grepping it.

- **`priest-decide --outcome` may only tighten a route, never loosen it.** An override could turn an `escalate` into an `answer`, which is the one direction a manual override must not have.

- **A consent prompt is not a gate decision.** The once-per-repo telemetry prompt was writing a `decisions.jsonl` row, inflating the denominator of every agreement rate with a row that was never a decision in a human's place.

- **The precision rate carries its interval** (`priest-ledger`), and **`priest-census` reads the ledger the registry names** rather than a literal path, so rows in a per-checkout store stop being invisible. `priest-census` also now counts runs that are blocked.

- **`priest-route-sources` reports the profile that was actually chosen**, not the one it was asked for.

- **A trailing flag with no argument exits with usage instead of spinning.** `shift 2` past the end of the argument list shifts nothing, so `$1` stayed the flag, the case re-matched, and the loop span forever on a terminal nobody could interrupt.

- **Argv secrets are redacted at write time** in the error log, and the path scrub was widened.

- **A policy value is validated where it is read**, not only where it is set — a hand-edited config no longer reaches the classifier unchecked.

- **`lib/classify.jq` coerces off-type containers** instead of aborting on them, so one malformed field in one run no longer empties a whole report. `priest-analyze`'s outstanding-work reading now **agrees with the classifier** rather than deriving the same verdict a second way.

- **Every run-root consumer honours the legacy layout**, resolving through the resolver instead of a hardcoded path, and a re-record **keeps the human's chosen order** across a resume rather than recomputing the dependency-derived default they chose instead of.

- **The settings ratchet declares `verbosity`.** The no-literal-reader set in `tests/settings-drift.test.sh` listed five keys and omitted the sixth, so the assertion failed against a tree where nothing was wrong — caught by `priest-release`'s own pre-tag suite run, which is what that gate is for.

- **A command a skill names must exist and be spelled as the code takes it** (`tests/skill-commands.test.sh`) — a skill citing a flag the command never had is a deadlock at the moment it is followed.

### Known limits

Recorded because they are the parts this release does **not** fix:

- **The plugin's 34 test files still `exit 0` when they skip.** The runner detects a skip by exit code 77, and the skip convention landed in priest's tests only — so a skipping plugin test is still counted as a pass. 26 of 34 files carry such a guard.
- **`tests/run-all.sh` exits 0 on the INCOMPLETE path.** The summary says INCOMPLETE; the exit status does not, so anything reading `$?` sees green.
- **Partial plugin-corpus loss is caught by nothing** — the coverage floor is `-eq 0`, so a corpus cut from 34 files to 1 passes.

## [0.44.0] — 2026-09-04

Four children of one dispatch, answering one ask: *the main thread is too noisy during a run, and can we see a progress bar, elapsed time, total tokens, and an icon per component.* Each child was verified against its own criteria and landed separately; the ask itself is only partly answered, and the last section says which part is not.

### Added

- **`bin/priest-tokens` — how many tokens a run has spent so far, scoped to that run.** The measurement already existed and was already correct; nothing called it in a way that meant anything. The plugin's usage hook invoked bare sums EVERY session transcript on the machine — measured at 9,444,767,871 tokens over 461 transcripts on the development machine, which is not a useless number but a harmful one: same shape, same units, so it looks like an answer. Given the run's own earliest recorded timestamp as a window start, the same hook returns a figure worth printing.

  The figure is `tokens_breakdown.output`, and that was not the run's choice — it was answered by a human at a decomposition gate. `tokens_total` is dominated by cache reads (220.8M of 224.9M on one heavy run), so it tracks context size rather than work; `tokens_by_phase` only exists after the final phase, so it is blank for exactly the period somebody watching a live run cares about. Two things it is NOT, both stated in the command's own header because both are easy to assume: not this run's tokens (the window is wall-clock, so anything else the session did inside it is counted — on a dispatched child that measurably included two upstream stages), and not a quality measure (`USE-CASES.md` §2.1 disqualifies token counts as one).

  No number is invented: when a figure cannot be read the row is withheld with one of five named reasons, never `0`. Zero is a measurement; this is its absence.

  **Its final review returned `shortfall` and the verdict is recorded unsoftened.** The first version took 49 seconds by default against an ask for something readable during a run — eight review rounds and two adversarial passes had every one of them measuring correctness and none measuring cost. Fixed to 13s by not re-reading finished runs, whose figures are final; `--all` is the opt-in. That verdict is why the next child measured cost *before* it was planned.

- **One glyph per component on priest's transcript lines** — `◇ priest`, `○ lurker`, `△ ripper`, `▶ crusher`. Geometric rather than emoji, following `crusher`'s own `▶ crusher:` precedent, and chosen by a human at the gate. A dispatched transcript has two authors writing into it, and the prefix is what lets a reader tell a gate priest is standing at from a question the run is asking — the glyph makes that distinction visible at a glance instead of on a re-read.

  The declaration is a **list and not a table**, which is not a formatting preference: a table in that section broke `tests/transcript.test.sh`'s row counter, which read 8 events as 13. Converted rather than working around the test.

### Changed

- **`priest-progress --line` now carries elapsed time and a token slot.** The row had phase, loop counters, a bar and a status; it carried no elapsed figure at all — that lived only in the block renderer — and no token figure anywhere.

  Elapsed reuses the block form's `at least Nm elapsed` wording verbatim, because the run clock advances only when a turn ends and this command will not stamp it: the figure is a lower bound, and two phrasings of one hedge is how a hedge gets dropped. **`elapsed_is_lower_bound` had to change meaning to be usable.** It read `_elapsed_min != null`, which is *a span exists* rather than *a span is this run's* — and the two come apart. Keyed on the bar instead, a run with no estimate loses the only figure it has; keyed on mere non-nullness, a folder holding an earlier run's sidecar reports **that** run's 500 minutes as this row's lower bound, and a backwards clock reports `at least -30m`. `_elapsed_is_bound` now shares `_bar`'s identity and sign tests, so the two cannot disagree. Both wrong answers were real: the first was written, reviewed, and caught by the adversarial gate.

  **The token slot is withheld by default and `--tokens` opts in, and the reason is a measurement rather than a preference.** The board renders 24 runs in ~1.2s; one token reading costs ~4s, because the measuring hook rescans every transcript on the machine — ~87s for a command this repo's README tells people to leave running under `watch -n 10`. That cost was measured before the plan was written, put to a human as the design question it is, and answered: the row always says a figure exists and how to get it, which is strictly more than it said before, at no cost to the board.

  Three withheld states, not two, because they are three different facts: nothing was read, the reader could not be run, and the reader answered with a reason of its own. The third is forwarded verbatim — `priest-tokens` owns that vocabulary, and a second copy of it here is the copy that goes stale. The first two are the only strings this change authors. An earlier version collapsed the first two into one and told a user who had just passed `--tokens` to pass `--tokens`.

- **`bin/priest-attach` with no dispatch id prints a bounded summary** — 5 chrome lines plus exactly one line per record, measured at 30 lines / 2,710 bytes against 353 lines / 96,152 bytes before. The bulk was one field, `task`, at ~2,000 characters per record. Called WITH an id, and on `--json`, the output is byte-identical: the `--json` branch returns before the render.

  The paused-at-a-gate count is derived independently of `resumable` — they read 0 and 7 on the clone this was measured on — and branches the way `read_one` branches rather than OR-ing, so the summary cannot contradict the by-id reading. **v0.43.7 retracted the task-carrying invocation's read of this store entirely**, so this bound now serves the bare `/priest` resume branch, which still reads it.

### Fixed

- **`priest_dispatch_id()` minted an id containing a literal newline for a multi-line task.** `sed` and `cut` are line-oriented, so the store then enumerated one dispatch as TWO records — which broke the line bound above and inflated every count taken over it. Newlines are flattened before slugifying. Found because the bound could not be made correct without it, and fixed at the minting helper so `priest-dispatch --list` gets it too.

### Testing

Four new suites and 296 lines added to an existing one, and the shape of the assertions is the substance of this section rather than the count. **The dominant defect of this dispatch was a check that passed without checking** — eight-plus instances, at least three of them inside a fix for an earlier instance of the same class:

- A record counter used `find | wc -l`, counting lines rather than directories, so a bound test passed 24/0 over a **violated** bound. Now counted NUL-safely.
- An assertion read a name through `tr '\0' '\n' | head -1`, truncating at the very character under test.
- A `hash_or_absent` fix only **renamed** the sentinel: `UNHASHABLE == UNHASHABLE` passed exactly as `"" == ""` had. Closed by declaring `shasum` as a dependency scoped to the one group needing it, plus a self-check that each operand is a real hash.
- `renderers-emit`, written specifically to catch a renderer that silently emits nothing, counted block-mode **label lines** — which `printf` emits whatever the substitution returns. The adversarial gate broke the renderer and watched the guard report `ok`. It now counts non-empty cells and goes red on that exact mutation.

The load-bearing assertion for the token slot is a **count of reader invocations** against a stubbed copy of the command, not a string match: a row saying *withheld* reads identically whether the reader was called or not. Every one of the new groups was mutated red before being trusted.

`tests/icons.test.sh`'s own load-bearing assertion is the **negative** one — a glyph appearing on a line that is not a `priest ·` event line — anchored at the line's opening, admitting markdown markers, and shipped with a discriminator that plants every shape it claims to catch. Its byte-range check is bounded at both ends (`e296[ab]?|e297[89ab]?`, exactly U+25A0–U+25FF) because the obvious wider range also covers Block Elements.

### Not delivered

Two parts of the original ask, recorded rather than quietly dropped:

- **"no additional words."** priest's own transcript is bounded by the contract in `skills/priest/SKILL.md`; the *workflow's* output is not, and §2d requires that half stay visible so a run's gates and clarifying questions reach the person waiting for them. Nothing here narrows that, and no line was drawn for it.
- **A live in-place progress bar.** The existing row shown more often was chosen instead, so nothing redraws in place.

And one cost now visible rather than hidden: `priest-progress --tokens` takes ~87s for a full board. The per-run cost is the measuring hook's transcript scan and is parked as a follow-up on `priest-tokens`, not solved here.

## [0.43.7] — 2026-09-04

### Changed

- **`/priest <task>` no longer reads the dispatch store at all.** The pre-flight ran `bin/priest-attach` on every invocation and reported a one-line summary of earlier dispatches before the task's own work began; on the clone this was measured against, that read is 337 lines / 94834 bytes of output. A bare `/priest` already exists for resuming, so the read is now scoped to that branch alone and the `prior dispatches` event is deleted from the transcript contract's closed vocabulary — its only call site was the branch being retracted. **R62** now covers the read as well as the offer.

  **The cost is accepted, not solved, and it is the substance of this entry.** That reading was the only part of the protocol that could see a run paused at a surface which is not an escalation — a class rather than a short list: `push-prompt` routes as `policy`, a `crash` or `flakiness` retry as `answer`, a judgeable `plan-approval` as `judge`, every `park` class its own. `bin/priest-pending` selects rows whose outcome is `escalate` and nothing else, so it never covered them. A run stopped anywhere in that class now reaches a person through a bare `/priest` and through no other door, and reaching that door means remembering to type it.

  A second thing goes with it. `UNREADABLE` — a dispatch directory whose record has vanished — was reported on both branches *because the read happened either way*; a task-carrying invocation reads nothing, so it reports nothing, and a corrupted record now looks like no record. That consequence was not among the questions the human was asked; the run raised it against itself and it was accepted at the plan gate with all three costs named.

  **Nothing replaces either.** A counts-only mode on `bin/priest-attach` and widening `bin/priest-pending` past `escalate` were both put to a human and refused by name; a lightweight `UNREADABLE`-only check was ruled out by the run rather than by the human, and `docs/RULES.md` says which is which. `bin/priest-attach` itself is unmodified. `docs/RULES.md` argued against this in writing — *"A rule that dropped the read as well would hand the reported defect straight back"* — and is overruled rather than deleted, keeping its cost passage because the gap it documents is real in the code.

  How often the retracted line mattered is unmeasured and unmeasurable from any clone: every reading taken during the change reported `run paused at a gate: 0`, and no history of that count is kept. The retraction rests on a recorded argument against an unquantified frequency.

  **Four of the guarding test's assertions were found not to discriminate, and two of them were disarmed by prose this same change added** — a pattern that also matched a `priest-send` sentence inside the extracted range, a bare `priest-pending` token that stopped discriminating once the retraction's own prose added a second occurrence, a bare adverb over a 190-line span, and a fragment occurring twice in `docs/RULES.md`. Each was re-anchored to its subject. `tests/attach-invocation.test.sh` now sweeps `docs/RULES.md` and `docs/FLOW.md` in both directions and carries two more file-under-test overrides so the negative case is runnable; demonstrated fail-to-pass at 26 passed / 25 failed against the pre-change tree and 51 / 0 after.

## [0.43.6] — 2026-09-04

### Fixed

- **`priest-config get telemetry_token` printed the bearer token in cleartext, and so did the `unset` receipt.** `show` had masked it from the start; `get` did not, and the rationale comment said so deliberately — *"that path is for scripts, not for screens."* No script used it: `bin/priest-send` reads the token through `priest_setting` itself, and the only caller of `priest-config get telemetry_token` anywhere in the repo was the test that asserted the cleartext. The justification described a consumer that did not exist while the leak was real, on the one path whose output lands in logs, CI output and command substitutions.

  The `unset` receipt was worse and was found during the run rather than named in the ask: it re-resolves the key and prints the value that now applies, so `priest-config unset telemetry_token --repo <dir>` printed the token **underneath** — one the operator never typed for that repo and may not know exists. `priest-config set` is deliberately unchanged; its receipt echoes a value the operator typed a moment earlier, a materially weaker exposure.

  One secret-key list (`PRIEST_SECRET_KEYS`) and one predicate (`cfg_is_secret`), consulted by all three read-back sites, rather than a `case` arm per site — three copies of a key list is three chances for a later secret key to be masked in some arms and leak from another with nothing failing. Two renderings split by audience: `show` keeps `(set, N chars — hidden)` for one person on one screen; `get` and the `unset` receipt answer `(set)`/`(unset)`, because a length on a machine-readable path is disclosure at scale. A script can still branch on presence, and the exit status stays 0 either way. `telemetry_endpoint` is not in the set: it is a URL `show` prints in full, and only the token is a bearer credential.

  **The run's own first attempt at the replacement test was vacuous, and the adversarial gate caught it.** The assertion proving `telemetry.json`'s place in the resolution chain globbed the whole `show` output for `*"telemetry_token"*"telemetry.json"*` — which matched with no token planted at all, because `telemetry_token` always prints and `telemetry_project`, planted by the same fixture, printed on a later line and supplied the second half. It is now line-scoped and two-sided, and was verified by fault injection: deleting the token from the resolver's `telemetry.json` level turns it red. `PRIEST_TELEMETRY_TOKEN` joins the suite's env-clearing list, since three of the new assertions would otherwise pass from the environment on a machine configured the way `bin/priest-send`'s own instructions describe.

  Prose corrected at every site stating the superseded contract, including the `--help` line, which is the only specification of `get` inside the executable. Filed rather than fixed: `cfg_meta` (`awk -v`, which expands backslash escapes) and `cfg_is_secret` (a literal match) disagree about what string "the key" is, so `set 'telemetry\_token' V` validates and `get` returns `V` in cleartext — pre-existing leniency, and nothing resolves that spelling.

  This was the first task driven end to end by `/priest` under the transcript contract, with `lurker` and `ripper` in subagents and every gate escalated to the human: the clarify Asked bucket, the plan gate under **R52** (a run priest seeded with a bundle is a run priest may not judge), the scope widening, and the land. `assumptions[]` is empty. The G7 final review returned `delivers` on a different model after probing all three read-back paths by hand.

## [0.43.5] — 2026-09-03

### Fixed

- **`enforce-gates.sh` had one message for a review-staleness block, and it named the likelier cause rather than the one that fired.** It said *"Code was modified after gates.code_review went clean"* and prescribed re-reviewing and refreshing `reviewed_diff_sha`. That is wrong for one real cause, and wrong in the direction that costs something: `git diff <base>` cannot see an untracked file, so a file a run **creates** is absent from the diff when the sha is pinned, and Phase 5 staging then pulls it in and moves the hash. Nothing was modified — the diff **gained a path** — and the review never covered that file at all. An operator told that code was modified refreshes the sha and thereby accepts bytes no review has read; the single message made the wrong response look like the instructed one.

  `hooks/intent-add-untracked.sh` already prevents this and `references/phase-3-gates.md` mandates running it on entry to Phase 3 and before every recomputation of a diff-pinned hash. The block message named neither, which is the gap the fix closes: that same reference concedes a deadlocked operator has *"no path forward except an intent-add nobody instructed"*, and the block is the one place the instruction can arrive.

  **The new message fires only when the cause is proven.** The probe recomputes the diff with the added paths excluded and requires that to reproduce `reviewed_diff_sha` exactly, so a gained path *alongside* a real edit does not qualify and correctly falls back to the generic wording. With `--no-renames` pinned a rename surfaces as D+A and only the A half is excluded, so that fails safe the same way. It runs on the block path only, so an ordinary commit pays nothing.

  The merge-in-progress branch is deliberately unchanged: by the time a conflict finalize runs, Phase 5 has released the run's intent-added entries with `--undo` and committed them, so a path gained in a merge diff comes from the merged-in upstream — a different cause whose remedy that message already names.

  `tests/intent-add-untracked.test.sh` gains 15 assertions beside the deadlock regression it already held, including **three negative controls**: an ordinary edit must keep the generic message, a gained path alongside a real edit must fall back, and the plural branch must never render the awkward `path(s)`. Without those a hook that merely reworded its one message would still pass.

## [0.43.4] — 2026-09-03

### Fixed

Three gaps in the transcript contract, all found by **running a dispatched `/priest` end to end** rather than by reading it. Each had passed every test in `tests/transcript.test.sh`, because the suite checked that declared events were instructed and never that the vocabulary was *complete*.

- **A stage in a subagent went silent for 4m20s with nothing saying that was expected.** The `summoning` event fires before the spawn and the outcome event after it, so a long stage leaves a gap the reader cannot interpret. The fix is **not** a heartbeat event — a row per poll is the same defect the progress row is already bounded away from, scrolling the gate off the screen. Instead `summoning` now states outright that no further line appears until the outcome, which converts unexplained silence into expected silence at no cost in lines.

  **And the contract now admits what that does not buy:** it does not let a reader tell a working stage from a hung one, and neither can priest — a subagent reports nothing until it returns, and `priest-progress` cannot fill the gap because it reads *run* state and no run exists until Phase 1. Promising a liveness signal priest cannot observe would be worse than the silence, so the honest answer to "is it stuck" is that priest cannot tell.

- **Phase 0a mandates reporting the resumable dispatch set, and the closed vocabulary had no line for it.** On the observed run that was 20 records, 4 attachable, 0 paused at a gate — reported by folding it into the `dispatch` line, which the contract does not sanction. Either it is an event or the vocabulary is not closed, so it is now the `prior dispatches` event, emitted before `dispatch` and carrying all three counts. The paused-at-a-gate count is not optional: that is the population which reaches a human here or nowhere, since most classifier surfaces are not escalations and `priest-pending` reports only escalations.

- **The split gate asked a vacuous ordering question on a pass-through.** One task in one wave has exactly one permutation, so the second question offered a choice that did not exist — and since ripper now runs on *every* dispatched task, the pass-through is the common case rather than the rare one. A vacuous question asked every run is how a real ordering choice later gets clicked through without being read. The order question is now asked only when `tasks[]` holds more than one task; the exception is scoped to the **question** and never to the gate, which still surfaces everything and is still recorded with `--order`.

- **The ratchet now counts the table, so an incomplete vocabulary fails.** Adding an event requires a declaration, a call site and a level clause, and the counts are compared in both directions. Verified against the previous revision: **8 failures**, including the row-count mismatch and the three unwired halves of the new event.

## [0.43.3] — 2026-09-03

### Changed

- **`verbosity`'s `normal` level is now wired at each of the eight emission sites rather than described once in the contract.** 0.43.2 left it central on the argument that a level modifies an instruction already present, unlike an event which needed a site of its own. Wiring it per-site disproves that in the useful direction: **what one more level of detail means is different at every site, and twice it means nothing extra.** At the ripper outcome, `normal` expands into the size verdict and its reason and explicitly **not** the task table — the gate already prints that verbatim at every level, so expanding would put two copies of the split in front of the human and the gate's copy is the one they answer. At the yield point, the classifier's `reason` and `evidence` print on `answer`, `park` and `policy` and **never on `escalate`**, where 2d's payload already carries them; printing both would put the fuller copy above the ask and leave the reader comparing two accounts of one stop. A central table could not have expressed either exclusion.

  Elsewhere the clauses are ordinary: the pre-flight readings join the `dispatch` line, the stage outcomes expand into the bundle's source list and the report's per-category counts read from the validated artifacts, the handover line names the bundle path and the criteria count while the handover **text** stays unprinted at every level because the debug store already captures it, and the progress row switches to `priest-progress`'s block form — the same command's other mode, so the level costs nothing to implement.

  **`verbose` is deliberately not wired per-site.** It is the uniform case — the contract is off and the dispatcher narrates freely everywhere — so eight copies of one sentence would be the drift this contract argues against. `tests/transcript.test.sh` asserts that it has **zero** per-site clauses, and that the contract says why.

  The error text of a `note` stays verbatim at every level including `quiet`. A level that abbreviated an error would be a level that hid a failure, which is the one thing a presentation setting may not do.

- **The event ratchet now checks the level at the same site as the event.** Each declared row carries the phrase proving its `normal` clause exists where the event is emitted, and the clause count is asserted against the event count — because the per-phrase checks alone would pass with all eight clauses piled into one section. Verified in both directions: removing a single site's clause fails on the count, and adding a per-site `verbose` clause fails on the prohibition.

  Two of the declared phrases had to be chosen apostrophe-free, and the level phrases are matched against a whitespace-flattened copy. Both are the same traps this work has hit before — the declaration list is a single-quoted shell string, where one apostrophe ends it, and prose wraps, so a phrase can sit across a line break with no word of it changing.

## [0.43.2] — 2026-09-03

### Fixed

- **Three more transcript events were defined and never instructed — 0.43.1 fixed four of eight and stopped there.** `dispatch`, the progress row and `note` sat in the contract's event table with a "when" column and no site anywhere emitting them. So the first line of a run did not exist, no yield point reported where the run stood, and the debug store's *print the error and carry on* instruction had no event to print under. Each is now wired where the step performs it: `dispatch` at the `priest-dispatch --open` that creates the id, the progress row at 2g, and `note` at the debug failure path that the event was created for in the first place.

  **The progress row is explicitly bounded away from a per-iteration display.** A row every time round the loop is a progress readout that scrolls the gate off the screen, which is the exact failure the contract exists to prevent — so it fires when a long pass ends or when the user asks, and not otherwise.

- **The test that was supposed to catch this asserted a hand-listed subset, so it tested the author's recall rather than the document.** That is why 0.43.1 shipped three unwired events under a green suite. `tests/transcript.test.sh` now drives the check off the table itself: every row must be declared with the literal phrase proving its call site, and the counts must agree in **both** directions — add a row to the contract and it fails until you say where it is emitted, delete one and it fails until the declaration goes with it.

  The declared phrases are literal and distinctive rather than derived from the first column, and that is not incidental: a generic sweep would grep for `dispatch`, `note` and `ok`, words this document uses constantly for other things, and report agreement it never checked. Verified in both directions — four failures against the previous revision, and a count failure against a table row added without a declaration.

  The `normal` and `verbose` levels are **not** wired per-site, deliberately. Unlike an event, they modify an instruction that is already there, so the stage rule names the expansion point — at `normal` the outcome line becomes the artifact's own summary — and the setting is stated to have no say in what a stage does, only in how much of its result is printed.

## [0.43.1] — 2026-09-03

### Fixed

- **The transcript contract specified two of its events and instructed neither, so the curated log it describes was not produced.** `summoning <stage>` and `stopped at <surface>` were declared in the event table with a "when" column — *before each stage runs*, *each yield point* — and no section anywhere told the dispatcher to emit them. A run following the `lurker` section step by step reached the end of it having printed nothing, and every yield point in Phase 2 was silent in practice. The setting worked, the vocabulary was closed, and the thing a human was supposed to read did not exist.

  **The reasoning that produced the gap is worth naming, because it is a shape that recurs.** A single cross-cutting section is the right home for the Non-negotiables, which is what the contract was modelled on — but those are **prohibitions**, and "never do X" needs no call site to be complete. These are **procedures**, and a procedure absent from the step that performs it is the defect the `gleaner` section already argues about its own key: *a key nobody reads is worse than a missing one*. The two cases do not generalise to each other.

  Wired at four sites — the three stage sections emit the summoning line before the spawn and the recorded outcome after it, and 2c emits the yield event before it acts on the route. **That ordering is load-bearing rather than tidy:** on `escalate` the 2d payload follows immediately, and 2d requires the ask be the last thing on screen, so the event goes first and carries no evidence at all. Evidence belongs in the payload or nowhere.

  `tests/transcript.test.sh` now asserts each site individually rather than checking the table, which is what let this through: the original assertions confirmed the vocabulary *existed* and never that it was *instructed*. All five new assertions fail against the previous revision.

## [0.43.0] — 2026-09-03

### Added

- **priest's half of the main thread is a closed vocabulary now, and a new `verbosity` setting selects how much of it is shown.** A dispatched run narrated every step it took, so the gate a human had to answer arrived buried in the dispatcher's own bookkeeping. §2d already made the mechanical case for the two surfaces with the most context in front of them — *the ask goes last, and nothing goes after it*, because output landing after a question pushes it off the screen and a gate nobody can see is a gate nobody answers. That argument does not stop at the gate: output between the gates is output the human scrolls past on the way to the one that matters. `skills/priest/SKILL.md` now carries a transcript contract — a closed event list, every line prefixed `priest ·` so a reader can tell a gate priest is standing at from a question the run is asking, and silence everywhere else. A line carrying a count or an outcome is **printed by a command** rather than typed, because a narrated number looks exactly like a read one (**R7**/**R8**): the progress row is whatever `priest-progress --line` emitted, and the stage outcome is what `priest-dispatch --record` recorded.

  **`verbosity` is `quiet` | `normal` | `verbose`, defaults to `quiet`, and may not hide a gate.** Five things are emitted at every level — the Phase 0b one prompt, the ripper split gate, every escalation, every clarifying question the workflow asks, and the Phase 3 report — and two of those are the hard stops that survive even the plugin's own autonomous mode. A level able to suppress one would not be a display preference, it would be a consent form for a decision nobody saw, so there is deliberately no value meaning *say nothing*: `tests/transcript.test.sh` asserts that `off`, `silent`, `none`, `no` and `never` are all refused, and checks the floor **item by item** rather than with one "the floor still applies" grep that would pass while an item had quietly left the list. The key is presentation only — it changes what a human reads, never what priest decides, records or escalates.

  **`lurker`, `ripper` and `gleaner` moved behind a subagent boundary; `crusher` did not.** The three stages are bounded producers handing on a validated artifact, and priest already validated the **file** rather than the stage's account of it, so the boundary weakens nothing and removes most of priest's own noise — it is §2a, *read structured state, never prose*, one level out. The workflow is the exception and not an oversight: a subagent has no human in front of it, and `crusher` stops at its gates by asking a question, so the failure mode of driving a run from inside one is not that it stalls but that it **answers** — turning a visible gate into an invisible auto-answer, which is non-negotiables #1 and #2 in the one place nobody could see it happen. **AP3** blocks the plugin-side alternative, since a yield-and-return mode added so a dispatcher could drive `crusher` quietly is a field the direct-invocation path never reads. The run stays loud and a marker line says where its output begins. The suite asserts the split in **both** directions, because a later change that moved `crusher` too would be a safety regression wearing a consistency argument.

- **A `debug` setting, off by default, that persists the context `/priest` hands between phases.** When it is on, `priest-dispatch --debug-write <id> --repo <clone> --name <slug>` writes what it is fed to a timestamped file under the dispatch record's `debug/` directory; when off it consumes the input and writes nothing, creates nothing and prints nothing, so a run that never turned it on is unchanged. The protocol captures at seven points — the pre-flight outputs, the one prompt and its answers, the verbatim handover, the classifier JSON at every yield point, the judge brief and raw verdict, the final-review brief and raw answer, and every resume directive. The run's own `TRACE.md` and `CONTEXT.md` are linked **by path** (`--record --debug-link`) rather than copied, and `--show` names the directory and says whether each link is still on disk.

  The store sits under the dispatch store, which nothing sends and nothing commits: it holds the same kind of content a lurker bundle does — task text, other people's words — and gets the same handling. `tests/debug-store.test.sh` ratchets both halves, that `priest-send` never learns a debug path and that a debug-off run writes nothing.

  A failed debug write never stops or alters the run — the error is surfaced and the run carries on, because a run that changed course because its *debugging* broke would be a worse run to investigate than one with a gap in its store. That instruction is what the transcript contract's `note` event exists for: a closed vocabulary with no room for a non-fatal failure would force either a broken contract or a swallowed error.

- **A `/settings` skill over `priest-config` and `priest-policy`.** It shows every setting and gate key through the two existing commands and edits one through pickers that end in `set`/`unset`. It writes no config file itself and offers no value the commands refuse: the key and value pickers are built from `priest-config keys` and `priest-policy keys` **at run time**, never from a list kept in the skill, so a key added later is picked up without editing it — `verbosity` above is the first proof of that. The crusher plugin's own keys are pointed at rather than mirrored, because a proxy key is a second copy of the plugin's vocabulary. `telemetry_token` is handled as a secret: only `show` reads it back, and the set/unset receipt for that key prints the file and never the value.

### Fixed

- **`/priest` offered to resume an old dispatch on every invocation, including one that had just been handed a task.** `bin/priest-attach` and the dispatch store arrived to fix a session lost at a gate: it could see that a run was blocked, was told not to start a second one on top of it, and had no path to continue the first — so the only move available was the one the instruction forbids. **That session had no task of its own.** What shipped with it was a stronger sentence than the defect needed — *if a dispatch is attachable, attaching is the default and starting fresh is the exception*, with no condition on it — so a human who had just typed a task was offered the old records instead of being taken at their word. **R62** conditions it on the invocation: `/priest <task>` is a new run and is never offered an attach, a bare `/priest` is the resume and opens no dispatch.

  **Scoping the offer alone would have fixed nothing, and that is the half worth naming.** The four `attach:` outcome bullets are routing instructions — "`attach: YES` with a run → re-enter Phase 2" — so an invocation carrying a task that read the store would still have been told to continue the old run. They are now the resume branch's table, with `UNREADABLE` the one of the four that stays on both, because the read still happens and a record whose contents are gone must not look identical to no record.

  **Retracting the offer costs something, and the one-line report is what pays for it.** The comfortable argument — that a dispatch only this reading can see has no run, so nobody is waiting on it, with `priest-pending` covering the rest — is **false**, and the first draft of this change shipped it in all three documents before Gate B caught it. `bin/priest-attach` derives `resumable` from `expected_next_action` being non-null, so it holds for *any* paused run; `bin/priest-pending` selects only rows whose outcome is `escalate`; and most of `lib/classify.jq`'s surfaces are not escalations — `push-prompt` is `policy`, `crash` and `flakiness` are `answer`, `plan-approval` is `judge`, every `park` class is its own. A paused run whose surface is not an escalation reaches a human through the attach reading or through no part of the protocol.

  So the reading still **runs** on a task-carrying invocation and its non-empty result is **reported** — how many, the command, and which of them hold a paused run. What R62 forbids is turning that into a question, not looking. A rule that dropped the read as well would have handed the reported defect straight back.

  The condition is phrased on the ask rather than on the transport: an argument that is empty or whitespace-only carried no task. Whether a no-argument invocation reaches the model as an absent arguments block or an empty one is a claim about the host that nothing here can hold, and the workflow's own skill draws the same distinction for `/crusher` without specifying a mechanism either.

  Phase 0a also stopped deferring the choice to Phase 0b, whose admission table never had a row for it — nothing is carried on either branch, so the sentence went rather than the table growing a row for a question that is not asked there.

  **`tests/attach-invocation.test.sh`** is new and is the first assertion of any kind over Phase 0a's prose: a sweep of `tests/` for the attach-default sentence previously returned nothing, and `skills/priest/SKILL.md` is the only reader of this behaviour — nothing in `bin/` or `lib/` consults it. It fails on the pre-change prose and aborts rather than passing vacuously when its section extraction stops matching. `docs/FLOW.md` gains the Step 1b it was missing entirely; its logic steps previously jumped from the pre-flight checks to the one prompt with Phase 0a rendered nowhere.

- **`priest-send --repo <clone>` shipped every other clone's decision rows.** `decisions.jsonl` is one log per **machine** rather than one per clone, so `--repo` scoped the run envelopes and not the decision rows: a send asked for one project carried every project's gate history, its surfaces, and the free text a human typed there — which no consent for this project covers. Measured on the real store at 63 decision rows across 6 clones, 47 of them belonging to the clone that was asked for. The pseudonyms made the other 16 **unattributable rather than absent**, and anonymising a row you were never asked to send is the wrong question asked well.

  Every payload section carrying a repo field is now filtered to the requested clone before the anonymiser runs, and the comparison is **filesystem identity** rather than a path string. That distinction is the half worth naming: `priest_run_repo_root` returns the path as spelled, so one clone reached through a symlink or with its case flipped resolved to a different string, and a string compare read the operator's own rows as another project's and dropped them — symmetrically, whichever spelling `--repo` used. The run reports how many rows it kept and how many did not resolve to the requested clone, and an empty result is reported rather than sent as nothing.

  Two limits are stated in the header rather than left implied: with no `--repo` the whole log still goes, because there is no clone to scope to; and `--errors` rows are not scoped, because they carry no repo field at all — only `cwd` and `argv` — so scoping them would need heuristic path matching rather than resolving a key.

## [0.42.3] — 2026-09-03

### Fixed

- **A G7 verdict recorded inside a run was stored under a key no reader would look for, so `--show` reported the review as never having happened.** `--repo` is half the run identity `(repo, run)`, and the read paths resolve it to the clone via `--git-common-dir` — deliberately, since every crusher run works in its own linked worktree and resolving to the worktree would make one clone look like a dozen repositories. The write path used `cd && pwd`, which yields an absolute *path*: the clone only when you are standing in the main working tree. So a verdict written from inside a run went under the worktree key while `--show` and `--tally` looked under the clone key, and the reader answered "no verdict recorded" over a row that was sitting right there. That is the exact misreading the comment above `normalise_repo` describes, and it is the half the earlier read-side fix left behind — that comment already claimed the write path resolved to a clone root, and it did not.

  Four rows in a local store were found keyed to `.claude/worktrees/...` paths and are unreadable by a clone-scoped read. They are **not** migrated: `bin/priest-migrate-stores` is where that belongs, and rewriting historical rows is a separate decision from stopping new ones being written wrong.

- **`tests/final-review.test.sh` and `tests/retro.test.sh` could not see any of it, because they conflated the checkout with the clone.** `$REPO` was both "the directory this test lives in", used to locate the binary under test, and "the repo key", passed to `--repo` and written into fixture rows. Those coincide only in the main working tree. Run from a linked worktree the suites reported 58/5 and 76/4 — and their assertion *counts* dropped too, so they were quietly running fewer checks than they appeared to, which is how this read as somebody else's breakage. `REPO_KEY` now resolves the clone with git, independent of the resolver under test, while `$REPO` keeps locating binaries. Both suites now report identical counts from the main tree and from a linked worktree.

  A new case writes a verdict from inside a linked worktree of a throwaway repo and asserts the stored key is the clone and that both spellings read it back. It fails 3/3 against the pre-fix binary; none of the existing assertions could have caught the defect, since from the main tree the two resolutions coincide.

## [0.42.2] — 2026-09-03

### Fixed

- **`ripper` accepted a duplicate task id, and a pass-through was charged for a split it never chose among.** Three readings key on `.id` and each collapsed repeats into one task: the cycle check indexes by id, `--order`'s Kahn recursion schedules by id, and R61's write-set reachability builds `from_entries` on id, where a later entry replaces an earlier one rather than colliding. That last one is what made it a defect rather than a tidiness note — a pair sharing a write was then read as ordered, and a real collision was reported as isolation. It failed green, which is the one outcome `priest-decompose` exists to prevent. The id is made unique once, so all three readings inherit it.

  Separately, `rejected[]` is no longer owed on a pass-through. v0.42.0 made the field optional in the schema and left non-negotiable 4 demanding it unconditionally; a non-negotiable outranks a field guide, so producers kept filling it. Measured on a real pass-through, `rejected[]` was 3,970 of 13,586 bytes — the largest single field in an artifact whose whole conclusion was "run the task as asked". Its verdict is a reading of `merged_max_dr`, not a choice among splits, so a list of splits it never chose among argued for a decision it did not make. End to end, per pass-through: 13,920 → 9,789 bytes, about 1,030 tokens.

- **`priest-progress` inferred a phase's state key from its name, and told a run that review had already happened.** `lib/progress.jq` resolved a post-PR phase's state object as `$s[(gsub("-"; "_"))]`. That was never a rule — the core ladder's `review` phase is recorded under `gates.code_review` — and it held for the four post-PR phases only by coincidence, which made the phase vocabulary un-renameable: rename one and the lookup missed silently, the tail stopped being detected, and the ladder length stopped varying. The pairing is now stated in `_TAIL_MAP`, with `_TAIL` derived from it.

  The second half was worse than un-renameable. `progress_row` passed `"review"` and `"gate-b"` to `_loop` as bare literals, so a rung off the ladder made `_idx` return null — and because `$h <= null` is false for every number in jq, the read fell through to `not-recorded`. A run sitting at `execute` was told review had already run and recorded nothing: a false claim about the past, and the exact confusion the module's own header says it refuses to make. The rungs now come from `_LADDER_CORE[4]` and `[5]`.

  Output is byte-identical at the shipped vocabulary — the change only bites under a rename, which is what makes the vocabulary movable at all. `tests/progress.test.sh` gains a case that builds the pre-change module by reversal rather than reading it from a ref, with a self-check that reports a vacuous comparison instead of passing quietly.

## [0.42.1] — 2026-09-03

### Fixed

- **`priest-report` said why a Gate B pass yielded no row, and named the wrong reason.** The gap line gave one cause — that the pass does not carry `self_inflicted` — when `lib/findings.jq`'s `f_gate_b` skips for two, and the other is the common one: it selects entries that carry the field **and** whose value is `true`. A pass carrying `false` is a genuine no, not a measurement gap.

  So a run whose Gate B found nothing self-inflicted reported `0 of 4 elements decomposed into rows` with a reason pointing at malformed data. Observed on a run whose four passes all carried the field: the reader went looking for a missing field that was present, and read a healthy result as contract drift. The line now gives both cases and says which is which.

## [0.42.0] — 2026-09-03

### Fixed

- **`--repo` is now resolved the same way on every side of a ledger key.** `repo` is half of run identity — every row is keyed `(repo, run)` — and four commands disagreed about how to canonicalise it. None failed loudly, because a row keyed on a value nobody queries is indistinguishable from a row that was never written.

  `priest-final-review` normalised on **write** and compared the caller's raw string on **read**, so a row written with `--repo .` could not be read back with `--repo .`. `priest-retro` normalised on **neither**, storing the literal `.`. `priest-report` did not normalise at all, and turned the resulting empty match into a claim — *"no G7 final review recorded for this run"* — over a run that had one. `priest-send` used `cd && pwd`, which is absolute but worktree-blind, and every run lives in a worktree.

  Measured when the bug was found: **18 of 36 rows** in this machine's `retro.jsonl` carried `.` — half the retrospective corpus, invisible to its own readers. The `final-review` half had been logged as a defect twice before anyone diagnosed it, both times as "a G7 verdict that was recorded reading as never recorded".

  All four now route `--repo` through `priest_run_repo_root`, the hardened resolver already in `lib/priest-lib.sh`: it accepts a directory or a file path, resolves a worktree to its clone, and treats an unresolvable hint as an error rather than falling back to `$PWD`. The refusal names the condition it actually tests — *cannot be resolved to a directory* — because the resolver's third rung returns a non-clone directory as itself, so a message about clones would name a check that does not exist.

  **Rows already written are not repaired**, and are now strictly harder to reach: a raw `.` used to match them by accident. `priest-retro` carries the one-off `jq` an operator can run and says why it is not automated — guessing which clone a `.` meant would put a real row under a *wrong* key, which is worse than an unusable one.

- **The code-review checklist ratchet pinned dimension names and only printed clause counts**, so a dimension that kept its heading and lost every bullet passed while showing a printed zero — the defect the ratchet exists to catch, one level down. It now asserts a bullet floor, and its two extractors are made to agree.

### Added

- **The code-review checklist states its precedence, protects why-comments, and obliges a duplication search.** Its Phase 3 Comments section had six bullets, every one of them negative, so the review was structurally biased toward deleting comments and had nothing to say about when one should exist. Duplication was a single bullet with no obligation behind it.

- **A ratchet over the code-review checklist's Phase 3 dimensions.** `enforce-gates.sh` blocks a run's commit unless `gates.code_review.tool == "skill:crusher-code-review"` — that checks *which* skill ran, and nothing had ever checked *what that skill checked*.

### Documentation

- **`CLAUDE.md` states the author-side code-quality rules.** They existed only in the review checklist, which fires after the code is written — so an author met them at the point where following them is remedial rather than preventive.

## [0.41.1] — 2026-09-03

### Fixed

- **No rule that governs `priest` or `crusher` may live in machine-global config.** This is a public repo, so the test is blunt: a fresh clone on a machine with an empty `~/.claude` must behave exactly as it does here.

  The failure mode is silent, which is why this is an invariant rather than a preference. A clone missing a rule that lives in one person's home directory looks complete — nothing errors, the behaviour is just quietly different, and the person who has the file is the last one able to notice. It also goes stale invisibly: this project renamed its plugin, and a global file still naming the old reviewer skill and the old gate token pointed every run at a value `enforce-gates.sh` rejects, deadlocking the run at handover. A checked-in rule moves with the rename in the same commit; a global one cannot, because the commit cannot reach it.

  Five tracked files deferred to `~/.claude/CLAUDE.md` and no longer do. `crusher-gc`'s destructive-action confirmation now cites the harness; `phase-5-handover` states the AI-attribution ban as the plugin's own rule and names `hooks/block-ai-attribution.sh` plus the path that hook cannot see (`--body-file`, or an editor); `ARCHITECTURE.md`'s "Global rules referenced from `~/.claude/CLAUDE.md`" becomes "Cross-cutting rules the pipeline enforces itself", each naming its in-repo hook, gate or phase contract. The references that survive are deliberate — they say what the pipeline must **not** depend on, which is the rule itself rather than a dependency on it.

  `tests/no-global-config.test.sh` checks two different things, because only one is machine-independent: the repo's self-containment always, and this machine's global config when there is one to read.

## [0.41.0] — 2026-09-03

### Added

- **Token usage is now measured per phase, not only per run.** The question *"how much did each phase cost"* had no answer in this repo: per-phase tokens were recorded nowhere, and per-phase time existed only as model-authored `history[].at` timestamps, which narrate 118 minutes against 41 real — **3.0×** — and return `null` for five of six phases when you try to drive a split from them. Five changes make the measured version possible.

  **A bounded window.** `hooks/token-usage.sh` had a lower bound only; a per-phase split needs an upper one. `--until` adds it, half-open `[since, until)`, resolved by the same `epoch` def that already resolved `--since`. The `until` key is echoed only when the flag was given, because `send-telemetry.sh` relies on byte-identical output. A malformed `--until` emits the null shape rather than falling back to an unbounded sum — a caller that asked for a window and silently got everything is the defect this exists to prevent. Deliberately asymmetric with `--since`, whose behaviour is unchanged.

  **The sub-agent transcripts, which were 7.7% of output.** The reader globbed the main loop only. It now also reads `*/subagents/agent-*.jsonl`, and every emission carries a `counting_rule` marker (`explicit-transcript` or `main-loop+subagents`) so a figure can never be compared against one counted a different way without that being visible.

  **Measured phase boundaries.** `hooks/lib/run-clock.sh` appends a row to a separate `.run-phases.jsonl` on each phase transition — separate and append-only, so a concurrent writer cannot interleave into the clock. Atomicity rests on `O_APPEND` on a local filesystem (**not** `PIPE_BUF`, which bounds pipes and FIFOs and was the wrong justification the first time this was written down). The append is anchored below every `return 0`, the clock write included, so a run that fails to stamp abandons the row rather than orphaning it. `done` is recorded as a phase row.

  **The reader over those boundaries.** New `hooks/phase-tokens.sh` emits `tokens_by_phase`, `residual`, `counting_rule`, `windows` and `dropped_rows`. It collapses consecutive duplicate rows, drops rows whose `at` will not parse, and groups a re-entered phase by **summing** — `from_entries` silently dropped one, reading `execute` as 400 where it was 600 and reconciling 850 against 1050. An unmeasured whole is `null`, never `0`: `// 0` fabricated a negative residual. `--since` is required and must parse unless `--transcript` already bounds the read, because an unbounded whole-run scan was masked by every test passing `--transcript`.

  Demonstrated end to end on a real transcript: four contiguous windows summing to 527,779 output tokens over 372 messages, **residual 0**.

- **A ratchet so a new phase cannot be added in one place and missed in the others.** `lib/progress.jq` gains `_VOCABULARY`, **derived** from the ladder already in that file (`_LADDER_CORE + _TAIL + ["done"]`) rather than declared beside it — a second list would be one more thing to keep in sync, which is the defect restated as its own fix. Because it is derived, a phase that exists is necessarily one `priest-progress` can report; there is nowhere else to add one.

  `tests/phase-enum-ratchet.test.sh` binds four prose declarations and the five phase literals that **route** (`lib/classify.jq` ×4, plus `RC_SEED_PHASE`) to it, failing in both directions and naming the offending phase. Every extraction is asserted non-empty before it is compared, following `tests/flow-drift.test.sh` — three of the four are regexes over English prose, so a reworded sentence turning the check silently green is likelier than the drift it hunts.

  **Scope is narrowed and stated:** ~70 phase literals exist repo-wide; the uncovered ones are terminal `== "done"` tests, which a new phase does not force an edit to. The count is printed, never asserted.

### Changed

- **`ripper` splits only tasks that are heavy, and only into children that are actually isolated.** Two rules, one deletion, and a smaller gate on the common path. The measurement that motivated all of it, over the 13 decompositions in this clone's dispatch store: **7 of 13 were pass-throughs** whose entire ~2,100-token artifact resolved to *run the task as asked*, with `rejected[]` running to 26,420 characters across the corpus against `tasks[]`'s 27,135 — the justification for splits **not** taken was as large as the splits themselves; and **4 of the 6 splits** declared a pair of tasks with no dependency path between them that named the same file in their own acceptance criteria.

  **`R60` — the heaviness gate.** `assessment.merged_max_dr` is now a required integer 0-8 recording what the **whole ask** would score as a single task on the plugin's own D/R rubric, and the verdict is **derived** from it rather than asserted beside it: `>= 6` is a split failure as one task (`R56`), so the ask is heavy and `split-needed`; `<= 5` is one standard-size unit, so `already-standard-size`. `bin/priest-decompose --check` refuses both contradictions and refuses an absent, non-integer or out-of-range value. Until now `standard-size` was a closed-vocabulary verdict with a required `reason` and no quantity — the verdict was an argument, and the gate's only recourse was to find the argument unconvincing. The one decomposition a human has overridden at this gate was overridden in the **over-split** direction, and at `max(D,R)=5` — exactly what this threshold now concludes without them. `n=1`, reported as a data point rather than a rate.

  **`R61` — the isolation gate.** Every task of a `split-needed` decomposition declares `tasks[].writes`, the repo-relative paths or globs it will **modify**, and two tasks with no dependency path between them **in either direction** may not declare intersecting sets. Entries are normalised — `./`, `//`, `..`, a trailing separator and invisible characters all resolve, so `./bin/x.sh` and `bin/x.sh` are one path and a zero-width space cannot make two identical-looking paths differ, while a real space stays content — and then compared as git pathspecs where `*` crosses `/`, matched both ways, so `bin/*` intersects both `bin/priest-decompose` and `bin/lib/x.sh`. Case is deliberately **not** folded, because whether two spellings are one file depends on the filesystem the run lands on. Every entry must also name a path: an empty or invisible entry is refused, since a declaration that names nothing cannot collide with anything and is the cheapest way to look isolated without being it — both of those were found by the adversarial gate rather than by the rule's own tests. The refusal names **`add the depends_on edge`** first and **merge them** second, and says outright that dropping the path does not clear it — the same disclosure asymmetry `R59` already argues, seen from the other side: if merging were the only escape, under-declaring a write would be cheaper than either remedy, and an omission is silent where an added edge is one line. The failure it prevents is not hypothetical. A 7-task decomposition with **zero** `depends_on` edges reached execution, and its dispatch note records a child being re-based onto its sibling's tip by hand because both edited the same test file; that run stalled at the third of seven children.

  **`R59` loses its exception, and `assessment.serial_justification` is deleted.** The field carried a per-chain merged size claiming the chain was forced. `R60` asks that same question of the *parent* and makes it the entry condition for splitting at all, so every split reaching `R59` has already cleared it — an escape hatch nothing can fail is a second copy of a threshold, and two copies of one number drift apart. A fully serial graph (wave count == task count, width 1) is now refused outright. What `R60` cannot see is the shape, so `R59` keeps its whole job and gives up only the arm that had stopped being reachable.

  **The pass-through got smaller.** `rejected[]` is no longer required when the verdict is `already-standard-size` — the argument there is `merged_max_dr` plus its `reason`, a reading of a number rather than a choice among splits, so demanding the alternatives it never chose among asked it to justify a decision it did not make. And `skills/ripper/SKILL.md` step 5b now asks **one** question on that path — *read as one unit, merged max(D,R)=N, is that right?* — instead of "approve the split" plus "choose the order" of a single task, whose graph has exactly one legal ordering. The gate itself is unchanged and still unconditional: a wrong size reading is as unrecoverable downstream as a wrong split, and `bin/priest-decompose` still ships no `--approve` flag.

  Documented at `docs/USE-CASES.md` §10.5 and §10.6, with §10.4 rewritten for the unconditional `R59`; the numbering notes in `§10` and `docs/RULES.md` name both new rules. Held by 54 net-new passing assertions in `tests/ripper.test.sh` — 214, from 160 at the branch point, including the remedy **order**, `*` crossing `/`, a dot in a path staying literal rather than acting as a regex wildcard, transitive dependency paths counting as ordering, and every vacuous or invisible spelling that made an entry look like a declaration without being one.

### Removed

- **`assessment.serial_justification`** — the object, its schema block, its validator branch and its documentation. See `R59` above for why its replacement is an entry condition rather than an exception. **This is a breaking change to the decomposition contract**, and it is stated here as well as at the point of refusal: a decomposition written before `merged_max_dr` existed carries an `assessment` without it and **stops validating**. The artifacts affected are the gitignored run artifacts under `.priest/dispatch/`, which are re-derivable rather than data, and `bin/priest-decompose --check` names the field and the break in its own output — the person meeting the refusal is running `--check` on an artifact they did not write, which is not where a producer contract reaches them.

### Fixed

- **The `phase` enum in `plugins/crusher/skills/crusher/ARCHITECTURE.md` was missing `external` and `release`** — real drift, present in the tree, found by looking rather than by any check. It is the same JSON construct as `SKILL.md`'s, one directory away. Abridging a JSON block means showing fewer *fields*; truncating an enum's values while keeping the field is a wrong list. Fixing it was made a precondition of shipping the ratchet, because a ratchet whose first act is to certify the drift it was built to catch has negative value.

## [0.40.2] — 2026-09-03

### Fixed

- **`token-usage.sh` measured nothing for a run that executed in its own worktree**, which is every dispatched run. It derived the transcript directory from `$PWD` and nothing else, while Claude Code names that directory after the path the *session* started in — so a run working inside a linked worktree pointed the helper at a directory that had never been created, and the measurement returned its null shape for the whole run. Measured over the 27 runs on this clone: 22 reached `done` and 6 carried real token figures, while 5 wrote `actuals.at` with every token value null, which is this defect's signature. Both callers hit it — the Phase-5 handover and `send-telemetry.sh`'s phase-done measurement — because neither passes an explicit path.

  Resolution is now an ordered candidate list. The cwd's own slug directory comes first and is unchanged, so nothing that already resolved can move; the main worktree's comes second, and only when the cwd is a linked worktree of the same repo. A candidate must exist **and hold at least one transcript** to win, so an existing-but-empty directory falls through rather than summing to a `0` where the contract requires `null`. The reach stops at the main worktree — never a sibling worktree, never a nested repo, because a wrong target would bill one run for another repository's tokens and nothing downstream could tell that figure from a correct one.

  The symlink case is why the first attempt still failed its own test: git reports every path with symlinks resolved, while the projects directory is named from the logical path — on macOS `/var` against `/private/var`. `logicalise()` recovers the prefix substitution `$PWD` and `pwd -P` differ by and applies it to each candidate.

- **The same topology probe could be redirected by the environment.** `GIT_DIR` and `GIT_COMMON_DIR` override repository discovery, and the probe asked git without neutralising them — so with either exported it answered for whatever repo they named: a directory that is no worktree at all could pass the linked-worktree test, and the main worktree it then named could belong to an unrelated repository whose transcripts were summed and reported as this run's cost. Reproduced rather than argued: with `GIT_DIR` pointing at an unrelated repo's linked worktree, the helper returned that repo's decoy total instead of the one belonging to the tree it was invoked from. The topology calls now drop both variables; only discovery is affected, and a missing `git` still degrades to the null shape.

- **`docs/COST.md` §7's diagnosis is corrected rather than left standing.** It had described the `$PWD` derivation in the present tense and framed the worktree hypothesis as refuted without qualification. The refutation holds for its own population — four runs that wrote no `actuals` at all, where the `handover-metrics` sub-step never ran — and that scope is now stated. The mechanism is recorded as **established** for the neighbouring five-run set the section never separated out, while the attribution of those five to it stays **inferred**: they were identified by their `STATE.json` signature, and nobody read their session transcripts to confirm it. Keeping the two apart is that section's own discipline.

  `tests/token-usage.test.sh` goes from 22 assertions to **35**, covering the worktree fallback, the cwd's-own-directory precedence, the main-tree pass-through, sibling-worktree exclusion, the empty-target-directory `null`, and both environment variables. Eleven of them fail against the previous helper.

## [0.40.1] — 2026-09-03

### Fixed

- **`priest-sustain` had never completed a single non-dry-run invocation.** It is the command five others name as your next step — `priest-attach`, `priest-withhold`, `priest-amend`, `priest-reconcile`, and `priest-dispatch`'s own header — and all five pointed at a command that died before printing anything. Three defects, all present since the file's first commit:

  It recovered the run's worktree with `dirname "$(dirname "$STATE_FILE")"`. State lives at `<worktree>/<run-root>/<run-id>/STATE.json`, where the root is one or two path components and a run id is a branch name that usually carries a slash — so the strip is three to five deep and was always two. It landed inside the run store every time, the `.git` check failed, and the final echo block that is the command's entire purpose was unreachable. The derivation is **deleted rather than corrected**: the worktree is already known at both sites where the state path is resolved, so there is no level count to get wrong the next time the root moves — it moved once already, from `.crusher` to `.priest/crusher`, and both `dirname`s were migrated through that move verbatim.

  The lookup searched only the invoking directory, so a run in a sibling worktree reported "not found" on a clone holding dozens. It now searches every worktree of the invoking clone through `git worktree list --porcelain` and `priest_state_path`, which stays the one place the run-root layout is named.

  And `--dry-run` returned before any validation, so the single path that reported success printed a directory that did not exist and exited 0. Validation now precedes it.

- **The refusal for an ambiguous run id discriminates by branch.** A worktree can hold state for a run it is not on — a pruned or re-pointed checkout leaves the directory behind — and such a residual holder could beat a live one, because the tie-break was a bare path comparison. Standing inside the residual holder selected it and died on the branch check while a live candidate sat in the same set; and from neither, one live plus one residual was reported as an ambiguity and refused, offering a `--worktree` choice in which one option could not work.

  Candidates are now ranked: a holder on the run's own branch outranks one that is not, and the invoking worktree only breaks ties among equally live ones. A genuine ambiguity still refuses — **`git worktree add --force` really does put two worktrees on one branch**, so that case is reachable rather than theoretical, and the comment claiming otherwise is gone.

  **Rank, never filter.** The branch check decides *which* candidate, never *whether* one exists, and nothing is removed from the set. Filtering is the obvious implementation and loses information: with only a residual holder the set empties, and `Branch mismatch: expected X, got Y` — which says the state exists and where — becomes a bare `Run not found`.

  Root detection asks git rather than inferring. `git -C` walks up to the enclosing repository, so a directory that merely sits inside a worktree reports that worktree's branch, and the invoking directory is not guaranteed to be a root. Testing for `.git` looked like the fix and was half of one — an empty directory of that name passes it while git walks straight past, which resolved a non-worktree instead of refusing. Requiring `rev-parse --show-toplevel` to *be* the candidate settles the class at once.

- **Every path the refusal prints is shell-quoted.** It is the second string this command tells a human to paste and it was raw, so a path containing a space or an apostrophe made the instruction unusable — the argument parser absorbed the fragment as a new run id and the command died naming a path nobody typed. `shell_quote` already existed for the `cd` line; the earlier change had fixed its reproducer rather than the class.

- **A successful lookup no longer files defect candidates against itself.** Probing a worktree that does not hold the run returned non-zero from a bare assignment, which tripped the `ERR` trap: one `err` row per non-matching worktree, **25 per successful invocation** on a 26-worktree clone against **0** before the search existed, in a log `priest-send --errors` ships with `cwd` and `argv` attached.

- **The command's own header and `--help` describe the rules it applies.** Both still stated the resolution order the ranking replaced, one of them in output a user reads, and the header documented an exit code 2 that `priest_die` has never returned.

### Added

- **`tests/sustain.test.sh` — the first behavioural coverage this command has ever had**, 88 assertions. The previous tests asserted only that the file is executable and that `--help` exits 0, which is how three defects survived every release. Its fixtures are real linked worktrees on slashed branches under both run roots, built from the layout rather than from what the code looks for, and it reads paths back out of the command's own output instead of recomputing them — the trap `331342b` recorded, where a suite agreed with the bug because test and code shared one misconception.

  Covered: both run roots; a forced pair on one branch; the residual-loses cases from outside and from inside the residual; candidates at paths containing a space and an apostrophe, each round-tripped through `eval`; a lone residual holder; a plain directory carrying an empty `.git`; that a successful lookup writes no rows to the error log while a genuine refusal still writes one; and that the emitted `cd` line parses and resolves. One assertion is deliberately reversed, with the reason recorded beside it, because the behaviour it pinned is the behaviour this corrects.

### Known

- Three pre-existing paths can still drop a candidate before the ranking runs, each verified byte-identical to `0.40.0`: a `seen` dedup key matched at a space boundary, a worktree path containing a newline defeating the porcelain parse, and an invocation from outside any git repo never enumerating the clone at all. The rung-4 refusal heading also counts on-branch candidates while its sentence says "worktrees".

## [0.40.0] — 2026-09-03

### Removed

- **`crusher` no longer has a release identity of its own.** It ships as part of `priest` and is never distributed alone, so its `version` field, its upstream update check and its release-notes pipeline all answered a question with no subject left: *"is there a newer crusher upstream, and what did it contain?"* The upstream is deprecated and the sibling checkout renamed away, so the check polled for a release that does not describe these bytes.

  Gone, with what each was for: `hooks/check-version.sh` and `hooks/apply-update.sh` (the SessionStart update notice and the Phase-1 auto-apply — `bin/priest-check-version` is the one updater in the pair and already covers the plugin); `hooks/release-notes.sh`, `hooks/lib/release-notes-render.sh`, `hooks/lib/changelog-notes.sh`, `scripts/build-release-notes.sh` and the generated `.claude-plugin/release-notes.json` (the "what's new" notice); `plugins/crusher/VENDORED` and `tests/contract-repin.test.sh` (the fork-ancestry record and its upstream-pin check); and `version` from `plugin.json` and `marketplace.json`. Net **−4008 lines**.

  **Re-keying release-notes onto priest's CHANGELOG was considered and rejected.** It would render priest's changes under a crusher-branded notice, and it would put the release pipeline's own rework inside the release that ships it. The plugin's `CHANGELOG.md` is kept as history — its versioned headings record the releases it had while it was published separately, and are deliberately not re-keyed.

  **`plugin_version` survives on telemetry rows and now resolves to `"unknown"`, which is the contract rather than a degradation.** `crusher-stats` already excludes `"unknown"` from its version-pair comparison, so rows written before the absorption stay comparable among themselves instead of being retro-blanked. `tests/send-telemetry.test.sh` asserts that value directly rather than asserting the field is merely non-empty, which is what would have let it silently become absent.

### Changed

- **`lib/schema/decisions.schema.json` goes to schema 2**, dropping `plugin_version` and `plugin_commit`. A schema-1 row must still carry both and a schema-2 row must not — an `allOf`/`if-then` pair enforces each direction, so rows already written stay valid and are never reshaped in place. The legacy properties remain declared, marked LEGACY, solely so those rows validate.

- **Ten cross-references used `check-version.sh` as the exemplar for the three-probe locate pattern** and are re-anchored to `settings.sh`, which survives and is now the first thing Phase 1 does.

### Fixed

- **The Phase-5 visual-evidence section is owed to captured pixels, not to the diagram row.** A run whose fix forwarded a missing prop correctly picked a `flowchart` and shipped a PR with no `## Visual changes` section, no coverage line and no `handover-visual` history row — while a before/after pair, an overlay, a zoom and a `visual-diff.png` measuring a **12.39% delta** sat unused in `recon/`. Every setting was right and the upload worked on the first manual try; the section was never reached, because reaching it had been made a consequence of picking the visual Mermaid row.

  Four of the five PR evidence categories are read off the changed lines; `visual` is not, and that asymmetry is where it got missed. A cascade bug fixed in JavaScript moves every pixel on the page, and a CSS diff can move none. The visual step now runs on every path and branches on the evidence the run captured. Input resolution is a three-rung ladder — manifest, canonical names, then whatever `recon/` actually holds per the Phase-3 TRACE line — so a task-specific filename is a naming deviation to note, never a reason to ship a PR without pictures. A logging floor makes `handover-visual` write a row on all six result paths, `not-applicable` included: a missing row is indistinguishable from the step never having run, which is exactly how this shipped. `tests/visual-diff.test.sh` 96 → 112 assertions.

- **`priest-attach` joins the run id into the state path**, so a run is findable at all.

- **The guard blocks working-tree and shared-stash git commands.** New `hooks/guard-dangerous-ops.sh` with 167 assertions of cover.

- **The resume enumerator resolves legacy run roots and blocks Phase-1 stalls.** The Stop hook's `approved !== true → allow` guard was an unconditional pre-approval exemption, which left Phase 1 — the phase with the most sub-skill returns — with no anti-stall protection at all. It now allows `null`/unset and the two user-gate values only; `auto-continue` and any unrecognized value block on that side of approval too.

### Known

- **The always-loaded spine is over its own cap and was already over it before this release.** `enforcement-spine.test.sh` reports the spine at **124,482 B** against a 122,880 B budget, while `README.md` and the plugin `CHANGELOG.md` both still claim **122,546 B**. This release moved the number (the retired version-check spec removed bytes, the visual-evidence and Stop-hook corrections added more) but did not close the gap. Three assertions fail on it. Fixing it means either carving the spine or re-stating the cap, and neither is a changelog's business.
- Four plugin suites fail on this tree and failed identically before it: `ac-preflight-polarity` (1), `enforcement-spine` (4, three of them the spine-size item above), `local-dev-verify` (2), `release-step` (2). None is touched by this release's changes.
- `README.md` and `docs/FLOW.md` still assert `install.sh` *"only place(s) executables on `PATH`"*, which the plugin symlink falsifies. Carried from v0.38.0.

## [0.39.0] — 2026-09-02

### Added

- **`install.sh --check` now reports the plugin link, and `--uninstall` removes it.** v0.38.0 added the link and left it the one thing the installer placed that neither mode knew about — so `--check`'s standing claim to report *"what is linked"* was over-stated, and `--uninstall` walked past a link priest itself had created. This closes the `### Known` item v0.38.0 recorded against itself.

  Both modes handle **every** candidate the locator returns rather than the first: it walks the `marketplaces` tree and the `cache` tree, and a machine can hold an owned link in each. `--check` prints the target for each link resolving to this checkout, names what a foreign symlink or a stray directory actually is, and prints its not-installed line **only** when none of them was ours — so that line can never appear beside an `ok`. `--uninstall` removes only a symlink that resolves to this checkout's `plugins/crusher`, counts it in the existing *Removed N link(s)* total, says plainly that the link is gone and **nothing was restored in its place**, and names **every** `.bak-*` still on disk rather than an arbitrary one of several — the install step appends `-2`, `-3` … on collision, so more than one backup for a path is ordinary.

  **Neither mode uses `priest_plugin_install_is_ours`, and that is deliberate.** `--uninstall` sits at `install.sh:118` and `--check` at `:175`, both *before* the `jq` dependency check at `:237` — while that predicate opens `command -v jq >/dev/null 2>&1 || return 1`. On a machine without `jq` it would therefore answer *"not ours"* about a link priest placed: `--check` would report our own link as foreign and `--uninstall` would refuse to remove it. Both modes ask a strictly narrower question — *is this a symlink resolving to `$SELF/plugins/crusher`* — which `readlink` answers with no dependency. The locator is still reused; no second ownership predicate was added.

### Fixed

- **The `mv`-failure guard added in v0.38.0 now has regression cover.** It shipped correct and untested: mutating `if ! mv …; then exit 1; fi` into a bare `mv … 2>/dev/null` left the suite entirely green. Two new cases make an unwritable parent force the failure and assert the install exits non-zero **and** leaves the stale copy intact. Mutation-verified — restoring the bare `mv` now drops the suite to `113 passed, 1 failed`.

  Worth recording alongside it: v0.38.0's comment calls the fall-through *"the one sequence that would destroy the copy"*, and tracing the mutation shows that is **overstated**. `mv` fails, `$cand` survives as a directory, so `ln -s` creates `$cand/crusher` inside it and succeeds — the install then reports `relinked` and exits 0. The demonstrated damage is a **false success**, not destruction. The comment is unchanged and the correction is recorded here.

- `tests/install.test.sh` is at **115 assertions** (was 105), each new case building its own `CLAUDE_CONFIG_DIR` under `mktemp`. The read-only case takes its baseline from a **fresh** fixture: a baseline captured from a tree an earlier case had already run `--check` against would be taken *after* any idempotent write, matching afterwards and passing while `--check` was not read-only at all. Its manifest also hashes regular files by content, because one covering only links and directories cannot see a stray file write.

### Known

- `README.md` and `docs/FLOW.md` still assert `install.sh` *"only place(s) executables on `PATH`"*, which the plugin symlink falsifies; `CLAUDE.md` carries the same sentence. Carried from v0.38.0 and still open: the sentence is half of the *never runs on its own* invariant, and widening an invariant is not a changelog's business. The guarantee itself is unaffected — a symlink triggers nothing.
- **A README paragraph documenting the two modes was attempted and dropped.** Three separate false claims surfaced in two sentences — an unconditional backup clause, then two overclaims about which code path prints what, then a claim that `--check` tells you which checkout a *session* will load when it only reads a symlink. Each was caught by review or the adversarial gate; the third was introduced by the fix for the second. It was descoped rather than reworded a fourth time. `README.md`'s existing summary of `--check`/`--uninstall` covers the useful half and is now accurate.
- Whether Claude Code re-copies over the symlink on its next plugin refresh remains untested, so it is still unknown whether the link is a permanent fix or a repair to re-run.

## [0.38.0] — 2026-09-02

### Added

- **`install.sh` now links the plugin install instead of leaving the copy Claude
  Code made.** The one thing the installer did not cover was also the one thing
  that went stale *invisibly*. Claude Code installs a `directory`-source
  marketplace by **copying** the tree into
  `~/.claude/plugins/cache/<marketplace>/<plugin>/<version>/`, and re-copies only
  on an explicit update — and `plugin.json`'s version keys that path, so a plugin
  whose version never moves is never refreshed and never gets a new directory
  either. Measured on one clone: the installed copy sat **8 days and ~40 files
  behind** the checkout, with `hooks/lib/run-root.sh`, `hooks/lib/visual-diff.py`
  and `hooks/visual-diff.sh` absent from it outright, while every session executed
  it. The only visible symptom was `priest-contract-drift --loaded` failing a
  field check on a function the snapshot predated, which reads as a drifted
  contract rather than as a stale install.

  `install.sh:17` already states the reason the commands and skills are symlinked
  — *"a copy would go stale silently"* — so this is that discipline extended, not
  a new policy. **A symlink is passive**: it runs nothing and schedules nothing,
  which is why it is admissible where a background refresh job would not be
  (`tests/no-silent-invocation.test.sh`).

  It **repairs an existing install and never creates one**, and branches on what
  the path actually *is* before mutating anything: already the right link → no-op,
  which is what makes a re-install idempotent; a link **elsewhere** → left alone,
  target never rewritten, because a link is someone's deliberate act and `mv` on
  one behaves unlike `mv` on a directory; a directory the registration attributes
  to this checkout → moved to `<path>.bak-<timestamp>` and linked, with the undo
  command printed; a directory it does not → left alone. **Nothing is ever
  deleted**, a failed move **aborts** rather than falling through to create the
  link — the one sequence that would destroy the copy the step exists to preserve
  — and a taken `.bak-` name is never overwritten, which matters because one
  invocation may move several candidates inside the same second.

- **`priest_plugin_install_is_ours`** in `lib/priest-lib.sh` — the predicate that
  decides whether a path may be touched. It reads the user's own
  `known_marketplaces.json` (`source.source == "directory"` whose `source.path`
  resolves into this checkout) against `installed_plugins.json`'s `installPath`,
  and **fails closed** on a missing file, an unreadable one, malformed JSON, an
  absent key, a non-directory source, or a path that will not resolve.

  It reads a registration rather than diffing trees, and that is the load-bearing
  choice: **a stale copy differs from its source — that is the entire defect — so
  a predicate requiring the two to match would never fire on the one case it
  exists to catch**, and would false-positive on any unrelated plugin that
  happened to be similar. A marketplace installed from github carries source
  `github` and can never satisfy it, so *leave it alone* is decided by data
  instead of by heuristic. It sits beside `priest_plugin_root` and
  `priest_plugin_is_vendored` because that is where this repo already keeps its
  knowledge of the plugin-install layout; `tests/plugin-knowledge.test.sh`'s
  ceiling did not move.

- **`tests/install.test.sh` gains four cases** (105 assertions, was 99), each
  building its own `CLAUDE_CONFIG_DIR` under `mktemp` so the developer's real
  plugin tree is never touched. The stale-copy case asserts the **preserved
  copy's bytes**, not merely that a path exists; the foreign-install case pairs
  *left untouched* with *zero backups taken*, closing the relink-then-restore
  loophole; and the foreign-symlink case registers the path as owned on purpose,
  so the symlink branch is forced rather than passing incidentally because
  ownership also said no.

### Known

- `README.md` and `docs/FLOW.md` still assert that `install.sh` *"only places
  executables on `PATH`"*, which the plugin symlink falsifies; `CLAUDE.md`
  carries the same sentence. Reported rather than reworded in this release: the
  sentence is half of the *never runs on its own* invariant, and widening an
  invariant is not a docs edit. The guarantee itself is unaffected — a symlink
  triggers nothing.
- The `mv`-failure guard has **no regression test**. Mutating it to swallow the
  failure leaves the suite at 105 passed, so a later edit to that block could
  remove the guard unnoticed. The guard is verified correct as shipped.
- `install.sh --check` does not yet report the plugin link and `--uninstall` does
  not yet remove it; both remain to do.

## [0.37.0] — 2026-09-02

### Added

- **A build that died on missing environment configuration now has a way past the
  block v0.35.0 gave it.** v0.35.0 made a check that could not be executed
  INCONCLUSIVE and made that block the self-verify gate — correct, and on its own
  a stall: a build that exits at configuration load because a git worktree does
  not inherit the app's untracked `.env` stopped the run with no route onward.
  This is that route, and it sits in `crusher-verify/SKILL.md` §3 where the
  four-state vocabulary already ends on *"say what would make it runnable"*.

  **Derive** the required client-exposed keys from the app's **own committed
  example env file** — never a key list written into the check, which would be
  wrong the day a key is added, and wrong silently. **Fill only prefix-marked
  keys**, treating a prefix match as a **signal, not a proof**: `NEXT_PUBLIC_`,
  `VITE_` and `REACT_APP_` are enforced by their bundlers, `PUBLIC_` is a weaker
  convention, and where the file's marking and a key's own name disagree — a
  `PUBLIC_WEBHOOK_SECRET` — the run **stops rather than choosing**. **Pass them in
  the process environment for one command; never write a file**, because a `.env`
  can be left behind, picked up by a later command, or committed.

  Values must be **obviously fake and unable to resolve** (`placeholder`,
  `https://placeholder.invalid`), never resembling a real endpoint or credential
  — because the build *uses* them. In the run this came from, the build made a
  real network request with a dummy token and got a live HTTP 401 back. A fake
  value is not an inert one.

- **Three refusals, which are the load-bearing half of the recipe.**
  **Reach, not trust** — a build that reaches the later phases and then fails on
  genuinely absent server-side secrets is **still not a pass**, and a server-side
  secret is never invented.
  **A green under placeholders is the careful case** — a placeholder can disable
  the very branch under review, so before recording PASS: *could any key you
  filled have changed which code paths executed?* If yes, or you cannot tell,
  INCONCLUSIVE. **The recipe must never be the reason a check went green.**
  **Three cases end INCONCLUSIVE with a stated reason rather than a guess** — no
  committed example file, no key marked client-exposed, or the build still
  stopping after the public keys are supplied.

- **`tests/env-recipe.test.sh`** — 43 assertions, in priest's own runner because
  `plugins/crusher/tests/` is executed by nothing. Each shown non-vacuous by **27
  mutations across three rounds, all red**. One block is genuinely behavioural
  rather than a grep: the derivation runs on a fixture holding both a
  prefix-marked public key and three unmarked server-shaped ones, and proves the
  secrets are left unset — the half with security consequences if wrong.

### Known limitations, recorded rather than omitted

- A placeholder-caused build failure is **indistinguishable in the report** from a
  real regression: a non-resolving host yields a generic DNS error. The four
  states separate *ran and failed* from *never ran*; this is a third state
  neither covers — *failed because of the recipe*.
- Placeholder shape is specified for a bare token and a URL, and **for nothing
  else** — a boolean, a JSON blob, a numeric port get no guidance.
- The **framework-specific claim is not tested and not claimed**: that
  `next build` moves from configuration load to page-data collection rests on one
  observation in another clone.

### Fixed

- **The v0.36.0 changelog heading, which was missing.** That release bumped
  `VERSION` only and left its feature documented under `[Unreleased]`, so the
  changelog had no `[0.36.0]` section and a shipped feature read as unreleased.
  The heading now sits over the content that actually shipped in it. No content
  was rewritten — only labelled.

## [0.36.0] — 2026-09-01

### Added

- **`/priest` now says out loud which way it stopped.** It stops in two quite
  different ways — finished, and waiting on you — and until now said so only in
  text, so a run that had landed and a run blocked on an answer looked identical
  to someone who had walked away from the terminal.

  Three call sites in `skills/priest/SKILL.md`, two sounds. Phase 3, once the
  report and the open decisions are printed: **`Hero.aiff`**. The Phase 0b prompt
  and every hand-back — an escalation, a park, a spent cap, a drifted contract:
  **`Submarine.aiff`**. The finished sound fires **once per dispatch, never once
  per child**, so a task `ripper` split three ways ends with one `Hero.aiff`
  rather than three.

  The guard lives in **`bin/priest-sound`** rather than being copied into each
  site, for a reason that is checkable rather than tidy: `tests/settings-drift.test.sh`
  extracts call sites from `bin/` and `lib/` only, so a key read solely by
  `SKILL.md` lands in its *registered with no literal reader* branch — a note, not
  a failure — and the setting would have been bound to its doc row and nothing
  else. One command makes the three-way agreement real and gives the guard a
  single definition.

  It **exits 0 and prints nothing** whenever the sound cannot be played: no
  player, a player that fails, a missing file. A notification that can fail the
  run it announces is worse than no notification. A usage error is the deliberate
  exception and exits **2** — that is a typo in the caller, not a condition of the
  host, and swallowing it would make a broken instruction undetectable. Playback
  is backgrounded and detached, so a synchronous player cannot stall the terminal
  and one with no audio device behind it cannot hang it.

  **`notify_sound`** (`off,on`, default `on`) is the switch, and `docs/SETTINGS.md`
  states the thing a user would otherwise discover by ear: a Claude Code **Stop
  hook fires on the same turn end** and priest can neither see nor suppress it, so
  **both sounds play**.

  This is **output from a run a human started, not a trigger** — priest still
  ships no hook, no cron and no launch agent, and `tests/no-silent-invocation.test.sh`
  stays green. It also cannot reach anyone about a run that is *already* blocked
  and unattended, so it **narrows the open question at `GOALS.md` §6 without
  closing it**, and that section is deliberately left as it was.

  **Guard:** `tests/sound.test.sh` (new, **26 assertions**). The probe player
  records the file path it is handed rather than the fact of being called, which
  is what makes the state→sound mapping testable at all: an earlier version
  recorded only "called", and swapping the two case arms so `done` played
  Submarine passed every assertion. Gate B found that by mutation. The suite now
  pins three environment-failure shapes separately (absent player, player exiting
  non-zero, missing file), asserts the mapping in **both** directions so a swap
  fails loudly, counts the call sites exactly, checks each insertion is in **its
  own section** rather than merely present somewhere in the file, and times a
  five-second sleeping player to catch a reintroduced blocking call.

## [0.35.0] — 2026-09-01

### Added

- **A check that could not run now blocks the self-verify gate instead of clearing it.**
  The generic quality checks had a two-value vocabulary — `Report pass/fail for each.`
  — so there was no value meaning *the command exists and I could not run it*. A state
  with no defined blocking semantics inherits none, which is how a build check that
  died on missing environment variables in a worktree was recorded ad hoc as
  "inconclusive-environmental", treated as non-blocking, and let the defect it would
  have caught ship past typecheck, lint, unit tests and three review passes.

  `plugins/crusher/skills/crusher-verify/SKILL.md` now reports four states — **PASS /
  FAIL / INCONCLUSIVE / NOT CONFIGURED** — with the last two stated as **opposites
  rather than neighbours**: NOT CONFIGURED means there is nothing to run and therefore
  nothing to learn, INCONCLUSIVE means the check exists and never reached the work.
  Plus the trap that motivated it: **a command exiting early without doing work is
  never a PASS, whatever its exit code**, and a zero exit from a check that inspected
  nothing is INCONCLUSIVE. The evidence must distinguish *ran and failed* from *never
  ran*, because after the fact that distinction is unrecoverable from a bare verdict.

  `references/phase-3-gates.md` carries the blocking clause, and it is worded on the
  **gate flag** rather than on `checks[].result`. That is not a stylistic choice: the
  literal reading is pinned shut. `bin/priest-contract-drift` asserts `result: "info"`
  survives in the plugin spec precisely to keep `checks[]` unusable as a signal —
  `lib/classify.jq` once read `checks[].result == "inconclusive"`, a value the plugin
  never writes, and it was a **dead detector** — and `hooks/enforce-gates.sh` reads no
  field of `checks[]` at all, so a rule written there would have no teeth. An
  inconclusive check therefore still records `info` with a flagged evidence note, and
  `gates.self_verify.passed` does the blocking.

  Two things are stated rather than left to inference. A generic check has no
  `requirements[]` row to mark `dropped`, so an explicit user descope is recorded in
  CONTEXT.md plus the check's own evidence note, and the gate precondition is written
  positively to say what clears it. And **a check the effort tier never asked for is
  out of scope, not inconclusive** — `build` is only in HEAVY's scope, so without that
  carve-out the definition would have blocked the gate on every run below HEAVY, which
  is worse than the failure it fixes. The motivating case was a HEAVY run where `build`
  was in scope and genuinely could not execute; that still blocks.

- **A third hard stop surviving unattended mode** (`skills/crusher/SKILL.md`, +53 bytes).
  An unresolved INCONCLUSIVE generic quality check now sits alongside a non-empty
  clarify Asked bucket and an unresolved INCONCLUSIVE AC. An unattended run may decide
  a great deal in a human's place; it may not decide that an unrun check counts as a
  clean one.

- **`tests/generic-check-floor.test.sh`** — 38 assertions, in priest's own runner
  because `tests/run-all.sh:41` globs only that directory and the plugin's 36 test
  files are executed by nothing (measured at this change's base: 32 pass, 4 fail,
  reported by no automated path). Each assertion is shown non-vacuous by a **16/16
  mutation proof** across two rounds. The file states what it cannot prove: every
  assertion is a grep over spec prose, so it shows the contract is *written*, not that
  a run obeys it — the floor has no mechanical enforcement, and the plugin says so.

  Two of those assertions exist because review found the first attempt wrong. The
  negative guard on *nothing routes blocking through `checks[].result`* was
  order-sensitive, so a clause phrased the other way round would have violated the
  contract and still passed — proved by injection. Replacing it then showed the
  replacement is **still incomplete**: two further phrasings were measured slipping
  through, because a denylist of phrasings cannot terminate. The test now states that
  reach instead of implying completeness.

### Known limitation

- An inconclusive check is **invisible to two consumers**, disclosed rather than
  hidden: `checks_failed` counts only `fail`, and `hooks/record-outcome.sh` filters
  `history[]` to `fail`/`drift`/`reopened`. Both cost measurement, not safety — the
  gate still blocks.

## [0.34.0] — 2026-09-01

### Added

- **`docs/USE-CASES.md` §10 — what one standard-size unit is (`R56`/`R57`).**
  `standard-size` was a closed-vocabulary verdict with no definition: an enum value
  in `decomposition.schema.json`, a validated contradiction in `priest-decompose`, a
  `FLOW.md` branch and the first line of `ripper`'s own description — and nothing
  said what size it was. Ripper carried the unit of measure ("count verification
  boundaries, never files or line estimates") and no quantity, so a size reading
  could be unargued but never *wrong*.

  **R56** — one unit is exactly **1** independent verification boundary, **1–4**
  criteria on that same boundary, `max(difficulty, risk)` **3–5**. Stated on
  `max(D,R)` rather than on `tier` because the tier is a **lossy bucketing** of
  that axis — the plugin derives it as `0-2 light, 3-5 standard, 6-8 heavy` — so
  the rule catches every case the old `tier=heavy` check caught plus the ones the
  bucketing hid. `>= 6` is a split failure; `<= 2` with one criterion is a
  pass-through or a merge, and that one is **noted rather than refused**, because
  whether a tiny child earns its own boundary is a judgement about the ask.

  **R57** — a split may never produce a child that cannot be independently
  verified, and may never move a **behavioural** criterion onto a child whose work
  is not behavioural. That child verifies itself green having changed nothing,
  which is the concrete shape of "a bad split fails green" and the failure that
  prompted all of this.

- **`R59` — a serial chain is not a split.** A decomposition of two or more tasks
  whose **wave count equals its task count** is refused: width 1 throughout means
  the ask was *sequenced*, not split.

  Measured in **waves against tasks** and never in edge count, and the distinction
  is the whole rule. A 4-task hub-and-spoke carries **three** edges in 2 waves (an
  excellent split); a 2-task chain carries **one** edge in 2 waves and bought
  nothing. A rule keyed to *has dependencies* would refuse the better shape, so the
  test battery pins the inversion: the accepted shape must hold more edges than the
  refused one.

  **It punishes the shape and never the disclosure.** `depends_on` is the floor
  under the human's chosen run order — a child whose dependency has not landed does
  not start, whatever order was recorded — so a rule penalising a *declared* edge
  would make omitting one the cheapest way to pass, and the omission is silent. The
  exception is size and it is **computed rather than asserted**:
  `assessment.serial_justification.merged_max_dr` must be `>= 6` (a split failure
  as one task, by R56), and is refused as **surplus** on a non-serial graph so a
  justification cannot outlive the shape it was written for.

- **`R59`'s wave count is bound to `--order`'s.** The two are separate recursions —
  one builds the wave list a human reads at the gate, the other counts waves to
  refuse — so a test asserts they agree across four shapes. Proven non-vacuous by
  mutation: collapsing `--order`'s wave list alone is invisible to every other
  assertion in the suite and fails only here.

- **`R58` — a child's approved `acceptance[]` is the run's Acceptance Criteria,
  verbatim.** `priest-decompose` validates those criteria hard and the human
  approves *those words* at the split gate; the handover then said only **when**
  each child runs and never under what contract, so the run authored its own AC at
  Phase 1 and Gate A/Gate B verified against **those**. The criteria the gate
  approved never reached a verifier, and the blocklist that would have refused a
  hollow one was spent upstream and discarded. Observed failure: a child committing
  a comment and passing every gate green.

  A run may **ADD** criteria — recon legitimately finds what the split could not
  see — and may never **drop or weaken** one; a criterion it believes wrong is an
  escalation, not an edit. The plugin's half is written for supplied criteria
  generally, so a human typing `/crusher` with criteria of their own gets the same
  rule (**AP3**).

- **`docs/PITFALLS.md` — `grep -q` under `pipefail` turns a match into a failure.**
  Cost a false test failure here. `grep -q` exits on first match and closes the
  pipe; a still-writing producer takes `SIGPIPE` and exits 141, which `pipefail`
  then reports as the pipeline's status. The entry's first draft named "capture to
  a variable first" as the fix and **its own reproducer refuted it** — capture only
  moves the producer to `printf`, which still loses the race past ~24 KB. Ships
  with the safe idioms instead, plus a note on checking what `grep` actually
  resolves to, since a shell-function wrapper made an earlier version of the entry
  name a program that never ran.

### Changed

- **BREAKING — `tasks[]` now requires `difficulty` and `risk`** (integers 0–8, the
  plugin's own scale). The size rule is stated on `max(difficulty, risk)` and a
  threshold cannot be checked against a field that is not there; `priest-decompose`
  refuses an absent or out-of-range pair explicitly rather than leaving it to the
  schema file it does not load — jq's `[null, null] | max` is `null` and
  `null >= 6` is false, so an absent pair would otherwise sail through the oversize
  check reporting nothing wrong. Any decomposition file written before this release
  is invalid; there is no shipped corpus to migrate.

- **The fix-loop cap and the estimate bases interpolate on `max(D,R)`** —
  `2 2 2 3 4 4 5 6 6` across 0–8 — instead of stepping three times.
  `lb_cap_for_effort` is the new cap authority; `lb_cap_for_tier` survives as its
  fallback for a legacy run and for a `/crusher` invoked with no dispatcher.

  **This adds no fitted constant**, which is why it is the change and more tiers is
  not: it agrees with the tier table at every bucket centre, while `estimate.sh`
  records its own sample as **n=4 with zero light-tier runs** and both light
  constants extrapolated by two rules that disagree (0.56 for tokens, 0.34 for
  minutes). Five tiers would have needed five base pairs from those same four runs
  and multiplied §5.5's cohort cells by 1.67, dividing per-cohort *n* by the same
  factor. Two values move, both downward: `max(D,R)=3` goes 4→3 and `=6` goes 6→5.

  **`lb_gate_b_cap` is deliberately NOT interpolated.** Its `light = 1` is an
  argued decision with a measurement behind it — "Gate B's first pass found in one
  pass what six Phase-4 rounds had missed" — not a point on a curve, and a test
  fails if anyone routes it through the D/R axis.

  Two pairs defer to the tier rather than interpolating, both found by review:
  **`0`/`0`**, because the state skeleton initialises `effort.difficulty` and
  `effort.risk` to literal `0` and interpolating that would cut a `standard` run's
  budget 4→2; and **out-of-range**, because `lb_is_number` accepts `9` and
  delegating it would have tightened `heavy` 6→4 and *loosened* `light` 2→4 —
  granting two extra fix rounds on the tier whose purpose is being the fast path.

- **`plugins/crusher/VENDORED`'s `tree_sha` is re-recorded** (`f172fc1b…` →
  `9e3da9c9…`), because the fork was edited. `priest-contract-drift --repin`
  refuses this deliberately: an edited vendored tree is a **field** drift, not a
  stale pin, and routing it away from `--repin` is what stops a local fork
  describing itself as verified against bytes nobody re-read.

- **`tests/pipeline.test.sh`'s "well-formed split" fixture was itself the serial
  chain** and started failing the moment R59 landed. It is now hub-shaped — the
  clearest evidence the rule bites on something real rather than on a case
  constructed for it.

## [0.33.0] — 2026-09-01

### Added

- **`bin/priest-decide --surface <name>`** — the caller names the gate it believes
  it is standing at, and a row live state contradicts is refused rather than
  written. The gap is narrower than it looks: every contradiction the classifier
  can see it already resolves, since `merge_gate_open` and `clarify_open` sit
  above the `$ena` dispatch precisely so a stale `expected_next_action` cannot
  outrank an open gate flag. What no filter can see is a gate **the run has not
  written down yet** — observed on a dispatched run, where a merge-gate decision
  logged as `awaiting-agent` became `merge-gate` only after the gate state was
  written. A decision recorded one step early lands under the wrong surface with
  no warning, which is unlabellable later and corrupts the per-class agreement
  rate that is the unit coverage grows in (**R19**).

  Opt-in, and staying that way: a required flag would be the same model guessing
  the same question twice and recording it as evidence. The vocabulary is read
  from `lib/schema/decisions.schema.json`, never restated — the single-source rule
  `SKILL.md` §2f already applies to that list. The refusal names both surfaces and
  points at resuming the run, since editing a run's `STATE.json` to make it pass
  is forbidden outright.

- **`bin/priest-contract-drift` check 2c** — the field checks must have read the
  root `--loaded` names, or the verdict drops the unqualified *in sync*. Check 2b
  compares **versions**, and the gap between the two is where a clean bill of
  health was issued for code nobody was running: `--loaded` named a
  marketplace-cache copy whose version matched the pin, so 2b reported `ok`, while
  the session had loaded a dev clone and every check from 3 down read a third
  root. Two roots can carry the same version string — a dev clone and the release
  it was cut from, a vendored fork and its ancestor — so the version check cannot
  stand in for this one.

  It does **not** set `drift`. Exit 3 is reserved for a finding that can mislead a
  decision on the run about to be driven, and a dev clone beside a vendored copy
  is the ordinary local layout; gating on it would stop every run, which is how a
  real drift eventually gets waved through with the noise. What it removes is only
  the sentence that was wrong.

### Note

- `v0.32.1` and `v0.32.2` were released in `VERSION` and this file but never
  tagged, so `install.sh --from-remote` — which checks out the newest release
  **tag** — could not see them. This tag makes both installable as ancestors.

## [0.32.2] — 2026-09-01

### Fixed

- **`plugins/crusher/VENDORED`'s `tree_sha` re-recorded**, so
  `bin/priest-contract-drift` reads *in sync* again. Check 1b compares the
  vendored fork's tracked bytes against that field and routes a mismatch to
  **field** drift rather than pin drift on purpose: an edited fork is a local
  divergence whose contract was verified against different bytes, not a stale pin
  `--repin` may paper over. So the fix is to re-record the hash, exactly as
  `VENDORED`'s own note says it goes stale on any edit — "which is the point".

  The record was two releases behind. Recomputing per commit: `ae8f80728ec8ffef`
  at v0.31.0, `37a59e44d0ec6f19` at v0.32.0, `f172fc1b0ad1cee8` after v0.32.1's
  edit to two `references/*.md` files — against a recorded `31e011334b562913`
  that predated all three. Both pin checks (commit `4715760`, version `0.41.0`)
  and every field check read `ok` throughout, so `CONTRACT.md`'s prose never
  stopped matching the plugin; only the provenance record was stale.

  Ancestry fields are untouched: still a fork of upstream `0.41.0` / `4715760`.

  **Not closed:** the checker verifies the tree at `plugins/crusher`, not the
  plugin a given session has loaded. `--loaded <path>` closes that; the cache
  holds only `0.41.0`, so they are very likely the same bytes — and "likely" is
  not the check.

## [0.32.1] — 2026-09-01

### Changed

- **The question at a human gate is now the last thing on screen, and nothing may
  follow it.** The specs said what the merge gate and the plan gate must *contain*
  — the risk disclaimer, the assumptions ledger, the AC results, the Estimate —
  and `skills/priest/SKILL.md` 2h already required the final review to run *before*
  a landing surface is routed rather than after it. Neither said where in the
  message the ask goes, so a long report could carry it in the middle, and anything
  arriving afterwards — a review subagent's completion notice, a trailing
  sign-off line — pushed it off the screen. A question the user has to scroll
  back up to find is one that does not get answered, and the run then looks stalled
  for a reason nobody can name.

  Stated once as **rule 11** of `user-facing-voice`
  (`plugins/crusher/skills/crusher/references/phase-1-preamble.md`): context, then
  evidence, then the options, then the question — no recap, no verdict restatement,
  no "this is still waiting on you" underneath. Two consequences are spelled out
  because both were got wrong in a real run: finish every background pass **before**
  writing the surface, since its completion notice lands beneath whatever was
  written; and if something lands after the question anyway, **re-ask** — one line
  of what changed plus the same question again, in a new message. Commenting on an
  open gate is not asking it.

  Pointed at from the three places that compose such a message:
  `plan-approval-presentation` (its closing "what to type" line now ends the
  message), `references/phase-5-handover.md` step 7b (the merge gate's
  **Land it** / **Hold** question ends the message), and `skills/priest/SKILL.md`
  2d, which needs its own copy rather than a pointer — `priest` authors its own
  escalation payloads and inherits nothing from the plugin's voice rule.

  Presentation only: no new gate, no new yield, no change to
  `expected_next_action`, and nothing dropped for brevity (rule 9 still governs
  every constraint the user is agreeing to).

## [0.32.0] — 2026-09-01

### Changed

- **All three stages now default to `on`, and the pipeline is what a dispatched
  run does.** `lurker` → `ripper` → the human split gate → `crusher` per child →
  `gleaner`. Previously all three defaulted to `off`, so `/priest <task>` went
  straight to the workflow and every user who wanted context gathering had to ask
  for it by name, every time.

  The *optional* property this repo protects is preserved rather than waived, and
  the distinction is worth stating because it is the whole argument: a default a
  user can read in `SETTINGS.md`, see named in the one prompt when the key is
  `ask`, and override with one command is a choice they make once. A step with
  **no key** would be the thing the rule forbids, and none of these is that.
  `priest-config set lurker off` removes a step; all three `off` is the old
  behaviour exactly.

  What did **not** change is the half worth guarding: **priest still never inserts
  a stage on its own reading of the task.** The flip moved *who set the standing
  instruction* — the shipped configuration rather than each user individually —
  and changed nothing about priest deciding that a task looks like it would
  benefit from one.

- **`lurker` is now the only component that reads an external system to learn what
  the task is.** The line is drawn by what the question is *about*, not by where
  the answer lives: the ticket, the thread, the page and the repo history are
  lurker's; the running UI, the baseline screenshot and a library's current API
  are the workflow's own reconnaissance, because they need a checkout or a browser
  that lurker does not have and cannot get — it runs before a worktree exists.

  Both used to read the same ticket. That is two API calls, two readings that can
  disagree, and no record of which one the plan was actually built on.

  The plugin's Phase 1 recon now **defers** to a handed-over bundle for the
  task-side half and logs which sources it deferred on, so a reviewer can see
  which half was skipped. A bundle *gap* is not a deferral: `unconfigured` /
  `unreachable` / `denied` mean the source was never read, and only `empty` is
  evidence, so recon still goes and looks. **AP3 holds** — `/crusher` typed
  directly has no bundle and does the whole job. Deference, never amputation.

### Added

- **`ripper` sizes the ask before splitting it.** New optional `assessment` on the
  decomposition schema: `verdict` (`split-needed` | `already-standard-size`), a
  required `reason`, and optional `signals[]` carrying the volume evidence —
  verification boundaries counted, not files or lines.

  This is the price of ripper running by default. A decompositor invoked only on
  tasks a human already called big can always split; one invoked on everything
  will manufacture splits, and a **pass-through** — one task, the ask restated
  with acceptance criteria — had no way to be expressed distinctly from a split
  that happened to produce one child. Those look identical in `tasks[]` and mean
  different things.

  `priest-decompose --check` refuses both contradictions (`already-standard-size`
  with several tasks, `split-needed` with exactly one), refuses a blank reason, and
  refuses the placeholders that occupy the reason slot without filling it (`TBD`,
  `too big`, `obvious`, …) — whole-string and case-insensitive, so a real reason
  that merely *contains* one of those words passes. Same discipline, and the same
  stated bound, as `fog[].why_unsharp`. The field is optional so decompositions
  written before it still validate; when it is absent that is reported as a note,
  because the gate then cannot tell the two cases apart.

  **A pass-through still goes to the human gate.** The gate is not a tax on large
  tasks that a small one is exempt from — a wrong size reading is exactly as
  unrecoverable downstream as a wrong split, and for the same reason: nothing
  after that point is still holding the original ask.

- **The split gate now asks two questions: approve the split, and choose the
  order.** `bin/priest-decompose --order <file>` prints the dependency-derived
  order in **waves** — each wave the set of tasks whose dependencies are satisfied
  by earlier waves, so everything inside one may run in parallel and nothing in it
  may be reordered ahead of an earlier wave. A cycle is reported as
  `UNSCHEDULABLE` and exits 2 rather than printing a partial order that reads as
  complete.

  It is a **default, not the order.** The graph fixes only what *cannot* start
  before what; every ordering it leaves free is a judgement the graph cannot make
  — which piece unblocks someone else, which one they want to see land before
  trusting the rest, which they would drop if the first two go badly.

  The answer is recorded, not recomputed:
  `priest-dispatch --record <id> --stage ripper=ok:<path> --order t1,t3,t2` writes
  a new `stages.ripper.order`, validated as a **permutation** of `tasks[]` — an
  unknown id, an omitted task or a repeat is refused, because an order that is not
  a permutation starts the wrong set and nothing downstream is still holding the
  split. `--order` is refused on `lurker` and `gleaner`, which have no such
  answer. A resume that re-derived the order would replace the human's choice with
  the default they chose instead of, which is why it is stored.

  The dependency graph remains a **floor** the chosen order cannot dig under: a
  child whose dependency has not landed does not start, whatever the order says.
  Neither answer writes a `decisions.jsonl` row — both came from the human
  directly, so there is no counterfactual to score (**R49**).

- **R52's bundle route is live, and it is paid for.** Phase 1 now names the
  bundle's path in the handover, which is what lets the workflow defer instead of
  re-reading. That makes the run **seeded**, and `SKILL.md` §2e now escalates a
  seeded run's plan gate instead of judging it.

  It is a **precondition, not a clause**: answered from priest's own record
  (`priest-dispatch --show`), never from anything the run wrote, which is why it
  does not live in `lib/classify.jq` beside the clauses that read run state. It is
  **one-way**, like every other rule at that gate — seeding can only turn a
  judgeable plan into an escalation, never the reverse — so it is safe under
  miscalibration. With `lurker` on by default this makes escalation the common
  case there, and that is the right way round: priest gives up authority over the
  plan in exchange for the run having read the context.

  **R45 is untouched.** Its subject is the findings corpus, not a lurker bundle;
  `tests/prior-art.test.sh` still holds that reader out of the handover, and the
  sweep is over `skills/priest/SKILL.md` by substring — so the new prose cannot
  name the command even to say it stays unwired. It was reworded rather than the
  guard loosened, and the file says so at the point it declines to name it.

## [0.31.0] — 2026-09-01

### Added

- **The G7 verdict now records which model produced it.**
  `bin/priest-final-review --reviewer-model <id>` writes a nullable
  `reviewer_model` onto the `final-review.jsonl` row. `USE-CASES.md` §2.2 marked
  Q3 amber — *same model family, fresh context* — as **prose attached to no row**:
  every verdict inherited the caveat whether the review was spawned separately or
  produced by the dispatcher session talking to itself, and no row in the corpus
  could be checked either way, for any run, ever.

  **Recorded, never asserted.** Nothing inside a row can prove the spawn honoured
  `SKILL.md` 2h's different-model clause, so this does not make G7 independence
  enforceable and the amber mark stays. It makes a breach **findable**, which is
  the difference between an unmeasured invariant and an unmeasurable one — the
  identical argument, and the identical limit, that `judge_model` carries for
  **L7**.

  The null is loud: absent, `null` and `""` all read `unaudited` in `--show`, and
  the writer says so at the moment of the write, where the operator who could
  still fix it is standing.

- **`--tally` counts the independence coverage**, as `reviewer recorded` /
  `unaudited`, printed above the Q3 rate. A field is only half of a fix and the
  other half is a reader: `judge_model` is announced at write time and
  **aggregated nowhere**, so its coverage is invisible until someone greps the
  store by hand. The counts are never a share, at any n — the reading this field
  supports is null-vs-not-null per row, and a percentage would invite the **R8**
  floor and an interval for something that is not an outcome rate.

  **Q3's arithmetic is unchanged.** An unaudited verdict is still a verdict:
  folding it into the numerator, or dropping it from the denominator, would
  compute the G7 negative rate over a silently smaller corpus — the substitution
  **R9**/**R11** forbid, arriving by a new route.

- **The envelope carries `final_review_reviewer_model`**, so a fleet reading can
  stratify Q3 by whether the review was independently spawned. It is inherited
  only alongside a *stored* verdict — a `--final-review` flag override ships
  `null` rather than borrowing the reviewer of the row it overrode.

### Fixed

- **`--help` rendered source as documentation.** `usage()` prints the header by
  line range and the bound had gone stale, so `set -uo pipefail` appeared in the
  help text. The bound is corrected and `tests/final-review.test.sh` now asserts
  the *bound* rather than one leaked line: `--help` must stop at the header's
  `Exit:` line.

## [0.30.0] — 2026-08-31

### Changed

- **`crusher` is part of `priest` and is never distributed alone**, and three
  documents said otherwise. `GOALS.md` **AP3** required the plugin to work with
  `priest` *deleted*; `CONTRACT.md` Rule 0 said the plugin does not know `priest`
  exists; `CLAUDE.md` forbade any dependency at all. All three now hold the
  narrower thing that is actually true: the plugin may call an installed
  `priest-*` command, and may never require a **dispatched** run — `/crusher`
  typed directly, with no `/priest` in the loop, must work end to end.
- **Run state moved from `<worktree>/.crusher/<branch>/` to
  `<worktree>/.priest/crusher/<branch>/`**, so one gitignored directory holds
  both halves' state instead of two that have to be kept in sync. The root is now
  named in exactly two places, one per side — `crusher_run_root`
  (`plugins/crusher/hooks/lib/run-root.sh`) and `priest_run_root` /
  `priest_state_path` (`lib/priest-lib.sh`) — and both fall back to `.crusher/`
  when a clone has the old directory and not the new one, so a run already on
  disk stays readable. The fallback is for existing runs, not a supported second
  layout; nothing migrates a run automatically.
- **The plugin-knowledge leak shrank from 17 declared files to 13** (`VISION.md`
  V3a): `priest-amend`, `priest-reconcile`, `priest-sustain` and `priest-withhold`
  ask the resolver instead of spelling the state path, and their entries in
  `tests/plugin-knowledge.test.sh` are pruned.

### Removed

- **`VISION.md` V3b — withdrawn, not built.** It asked for a guard around the
  fork's unconditional `priest-*` call in Phase 1 so the plugin would work with
  `priest` off `PATH`. That state cannot occur, so the guard would be dead code.
  `VISION.md` records the withdrawal and what survived it; `ROADMAP.md`'s vision
  track no longer carries it as work.

- **The adapter layer.** `adapters/<name>/` is gone; its five jq modules moved to
  `lib/` unchanged. Also removed: the `adapter` setting, five `--adapter` flags,
  `priest_adapter_dir` / `priest_adapter_module` (31 lines, replaced by a 15-line
  `priest_jq_module`), a whole error class — *no such adapter* — and four
  `ADAPTER.md` files that were four-fifths restatement.

  **The layer was removed rather than finished, and the reason is what it charged
  against what it delivered.** It bought one thing that measurably worked: a
  swappable directory a *stub* could be dropped into, which is how
  `tests/progress.test.sh` proved the progress driver carried no plugin assumption.
  It advertised one thing that was never true — that *how to invoke the workflow*
  and *where its state lives* were data. They were prose, and nothing read them:
  `grep -rn state_glob bin/ lib/ tests/` returned nothing at all. Meanwhile core
  resolved the plugin root by a crusher-named hook script and sixteen commands
  spelled the state path out as a literal, so "a second adapter is a new directory
  rather than a rewrite" was an estimate off by a lot. Since collapsing removes no
  logic, the layer was charging a boundary's price for half a boundary's value, and
  the advertisement was the worse half: a reader trusting it would badly
  underestimate what a second workflow costs.

  **Breaking, narrowly.** If you set `adapter`, unset it — `priest-config` now
  refuses the key. Nothing else changes: there was one adapter, so no value other
  than `crusher` ever did anything.

  Two fields deliberately survive as constants rather than being dropped:
  `report.schema.json` requires `adapter`, and the run envelope transmits it
  (`priest_runs.adapter`). Both are provenance on a wire format that already has
  rows, and a report that did not name its extraction could not be reproduced.

### Added

- **`tests/run-root.test.sh` — the run root's precedence, in both resolvers.** It
  pins the two ways a rename-with-a-fallback fails quietly: the fallback becoming
  the answer (a clone with both directories keeps reading the old one, and the bug
  surfaces later as a run that "lost" its state), and the fallback disappearing (a
  run in flight stops being findable, reported as "run not found" — indistinguishable
  from a typo'd id). Fourteen checks over `priest_run_root`, `priest_state_path` and
  `crusher_run_root`, including the both-present and legacy-only cases.
- **`plugins/crusher/hooks/lib/run-root.sh`** — the one place the plugin names its
  run root, now that the root has two spellings for as long as legacy runs exist.
- **`tests/plugin-knowledge.test.sh` — a ratchet on how much core knows about the
  plugin.** It replaces the stub-adapter seam, which could not survive the collapse
  because a swappable directory is the only thing a stub can be swapped into. Every
  file in `bin/` and `lib/` that spells a plugin literal is declared with a reason,
  and the check fails in **both** directions: an undeclared file means the leak grew,
  a declared file with no literal means the leak shrank and the entry is stale. An
  allowlist nobody prunes becomes a list of permissions, and a list of permissions
  cannot tell you the leak is closing.

  The seam was worth replacing rather than mourning, and the measurement is why: at
  the moment of the collapse, the one command with a stub test held **zero** plugin
  literals and the thirteen without one held **thirteen**. One command on the clean
  side is a hypothesis rather than a proof (**R12**), but the mechanism is not
  mysterious — a failing test is what stops the cheaper shortcut. The old seam
  covered one command; the sweep covers all 38. What was given up is the positive
  demonstration, and that trade is recorded in the suite's own header.

  It caught something on its first run: the five jq modules trip **nothing**. They
  read plugin-shaped *field names* and never spell a plugin *path*, so the
  instrument measures exactly the leak worth measuring — shell files that hardcode
  the layout instead of asking a module. The first draft declared all five as
  exemptions and direction 2 rejected them.

- **`docs/VISION.md` — the direction, stated once, and the only doc that speaks
  about the future.** Nine statements, each carrying a status from a closed
  four-value vocabulary (`built` / `decided, unbuilt` / `blocked` / `open`). It is
  explicitly **not** an authority for the present tense: where it and `GOALS.md`,
  `RULES.md`, `DESIGN.md`, `USE-CASES.md` or `lib/classify.jq` disagree about what is
  true today, those win. That quarantine is what makes a vision doc safe in a repo
  whose whole discipline is that a claim can be checked.

  `open` is a first-class value: V8 (hierarchy, or free calls between components)
  was asked as a question and is recorded with the three constraints any answer must
  satisfy, not answered.

- **`RULES.md` R52–R55.** R52 replaces **R45** by *pricing* its argument instead of
  dropping it: `priest` may hand a run what earlier runs recorded, and a plan whose
  input `priest` seeded is a plan `priest` may not judge — it escalates. R53: a
  scenario is named by the human, never inferred. R54: a component that writes to a
  system it read owes a gate. R55: the third mode is licensed per class from measured
  agreement, never from a detector.

  R45 remains the **enforced** behaviour and `tests/prior-art.test.sh` still holds
  it. A rule reversed in prose while its guard holds the old behaviour is the honest
  intermediate state.

- **`PIPELINE.md`: the emissary contract** (R54) — three obligations on top of a
  stage's four, for a component that writes to a system it read. Specified, unbuilt,
  and gated by V7. Plus a stage table replacing the three per-stage descriptors, the
  scenario routes, and the open hierarchy question.
- **`CONTRACT.md` §6** — what `priest` needs from the workflow, and the required
  export set for `lib/observations.jq`.
- **`SETTINGS.md`: the default flow and which parts of it are adjustable** — what
  `priest` owns, what the plugin owns instead (including `review_in_subagent`, which
  is already the "agents or main thread" knob), and what is not configurable at all,
  split into *deliberate commitments* and *merely unparameterised*. The fix-loop cap
  — "max code review rounds" — is in the second group: a per-tier constant in the
  plugin's loop-budget library with no key behind it.

### Changed

- **`CLAUDE.md`: 788 → 249 lines.** 461 of them were a `Status` narrative publishing
  **32 rate-shaped numbers**, none of which any test held — while
  `tests/flow-drift.test.sh` forbids exactly that in `docs/FLOW.md`, for the reason
  it gives: *a second copy of every published rate sits somewhere no test can hold
  it.* `Status` is now an inventory naming the command that prints each number. One
  number survives, and it is the rule `n=0` is reported as `n=0`.
- **`GOALS.md`: the one-line goal is now ownership**, with the gap to what is
  checkable stated rather than smoothed over. Its governing principle marks the
  third mode as staged, and §C separates the eight permanent limits from the one
  (L9) that V1 stages.
- **`DESIGN.md`** gains the run-identity argument — `(repo, state_sig)`, and the
  three observed failures behind it, two of which were silent. It was doc-unique to
  `CLAUDE.md`, which is the one file loaded on every session regardless of relevance.

### Fixed

- **`SETTINGS.md` said `err` means "a defect".** It means a defect **candidate**: no
  command sets `set -e`, so the trap fires on every unguarded non-zero status, and
  the class is dominated by `X="$(collect | jq …)"` over an absent store. Counting
  `err` rows as defects is the misreading. The correction existed only in
  `CLAUDE.md`.
- **`SETTINGS.md` claimed `priest-send` is the only command that can reach the
  network.** Three reach it with git — `priest-release`, `priest-check-version`,
  `priest-update` — and all three are declared exceptions in
  `tests/no-silent-invocation.test.sh`, so a fourth is a failure rather than a
  surprise. The invariant is about *transmission*, not sockets.
- **A flaky test, and it was blocking the release rather than merely annoying.**
  `tests/attach.test.sh` asserted that re-opening a colliding dispatch is refused.
  A dispatch id is `<slug>-<UTC second>`, so the two `--open` calls collide only
  when both land inside the same wall-clock second — under a full suite run they
  routinely do not, and the case then asserted a refusal that correctly never
  happened. Observed pass/fail/fail across three consecutive `run-all.sh` runs,
  which is also why earlier "suite green" readings in this work were partly luck.

  Fixed by pinning `date` on `PATH` for that case alone, so the collision is
  certain rather than lucky. Deliberately **test-only**: a production clock seam
  would be a new public surface added for one assertion, and the stub answers only
  the two UTC forms `priest-dispatch` asks for, delegating everything else to the
  real `date`. The colliding pair also gets its own task text, so it cannot disturb
  the dispatch whose untouched phase later cases assert.

  The same class does not exist elsewhere: every other collision guard in the repo
  keys on content (`state_sig`, `repo_key`) rather than on time.
- `lib/consume-at.json` claimed `LEDGER-SPEC.md` was untracked. It is tracked; the
  reason it is still cited by name rather than by path is now stated.
- A stale link to a sibling checkout that has been renamed away.
- `tests/report.test.sh`'s missing-module case always printed `skip`, because the env
  override it used never existed. It now asserts something real.


## [0.29.0] — 2026-08-31

### Added

- **A `/priest` invocation is resumable.** The protocol was resumable in exactly one
  of its two halves: the crusher run could always be resumed — `priest-sustain`
  locates it and prints the commands, and the plugin owns the resume — while
  priest's own position in Phase 0 → 2i lived only in the session driving it. A
  session lost at a gate left the next `/priest` able to see a blocked run,
  instructed by `SKILL.md` not to start a second one on top of it, and with **no
  path to continue the first**. That instruction had no mechanism behind it; the
  only available move was the one it forbids.
  - **`bin/priest-dispatch`** writes one workspace record per invocation under
    `dispatch_store` (new setting, default `<clone>/.priest/dispatch/<id>/`): the
    phase reached, the run's branch and worktree **pointer**, and one entry per
    stage artifact. Pinned by `lib/schema/dispatch.schema.json`, with both
    vocabularies closed and the required list read out of the schema rather than
    restated in bash.
  - **`bin/priest-attach`** reads that record, the run's own live
    `expected_next_action` through the pointer, and the decision rows already
    logged for the run, then names the phase to re-enter. It **writes nothing at
    all** and resumes nothing — a resume is a human entering the worktree, which is
    `priest-sustain`'s own reading of why that command is a locator.
  - **`skills/priest/SKILL.md` gains Phase 0a**, ahead of the one prompt: attaching
    is the default where a dispatch is attachable, with a distinct response per
    verdict and an explicit ban on replaying a decision already logged — a second
    row for one gate is a fabricated decision in the corpus every published
    agreement rate is computed over.
  - **The three stage artifacts now have one canonical location, and that was the
    actual blocker.** A lurker bundle could go to either of two places
    `skills/lurker/SKILL.md` offered, a ripper decomposition had no prescribed
    location at all, and a gleaner report went wherever `--out` pointed — so none of
    the three was discoverable without being told, which is why a resume could not
    be built rather than merely had not been.
    `priest-dispatch --path <id> --artifact bundle|decomposition|report` is the
    path, and each stage records its own outcome including `invalid`: a stage that
    produced a bad artifact and a stage that never ran are different claims.

  Three properties are load-bearing. The key is a **dispatch id**, not
  `(repo, state_sig)`, because `lurker` and `ripper` run at Phase 0c *before*
  handover, so no branch and no `STATE.json` exist when their artifacts do.
  Resumability is **derived** at read time and never stored — a stored flag is a
  claim about a run priest does not control, made at a moment that has passed — and
  the four negative answers stay distinct: a pruned worktree, a truncated
  `STATE.json`, a `done` dispatch, and a run that is not paused, where
  `expected_next_action: null` means *finished* or *a turn still in flight* and the
  two are not guessed apart. And the run's state is reached through a **pointer**:
  `.crusher/STATE.json` stays where the plugin puts it, because copying it under
  `.priest/` would be `crusher-plugin` depending on priest wearing a cache's
  clothes.

  **It is not a fifth ledger, and that is what makes it safe to add.** The four
  stores are append-only records of things that happened, read back as corpora every
  published rate is computed over; a dispatch is a mutable note for one invocation.
  Opening one answers nothing in a human's place, so it reaches no denominator
  (**R49**). `tests/attach.test.sh` (55 assertions) holds both directions: neither
  command contains an append to a decisions log, and `priest-send` never learns to
  read this store.

### Changed

The findings of `docs/LEDGER-READINESS.md`, applied; the document is deleted, on the
same rule that removed `docs/BENCHMARK.md`, `docs/FILE-REVIEW.md`,
`docs/FLOW-REVIEW.md` and `docs/CODE-REVIEW.md` — a review whose findings have landed
is a second copy of the code with nothing holding it true.

- **`superseded_by` has a writer: `priest-ledger --supersede <old> --by <new>`.** The
  field shipped as a declaration with no way to set it, so the store could record that
  a finding was retired but never that a *later finding replaced it* — the one
  retirement that leaves a forwarding address. The write lands on `superseded_by` **and**
  `retired_reason` together, because a forwarding address on a row that is still served
  is a delete path in name only. Refused: a `--by` naming no entry (a reader following a
  dangling address cannot tell it from a typo), a self-reference, a cycle, a chain onto
  an already-superseded row, and the overwrite of an existing address.
- **The serve cascade withholds on any retirement, not on one named value.** It tested
  `retired_reason == "resolved-upstream"` out of a four-value vocabulary, so a row
  retired as `not-useful` or `superseded` fell through to `eligible` and was served
  again. An add-path-only store wearing a delete path as clothes.
- **`priest-ledger --promote` computes the promotion ladder.** `entries.jsonl` →
  `LESSONS.md` → `PITFALLS.md` → `PROCESS-RULES.md` each carry a written admission bar,
  and promotion between them was entirely manual prose: nothing computed "this claim has
  appeared in four repositories, it belongs one shell inward." It clusters
  near-identical **claims** across `repo_key` values and names the shell a recurrence
  could enter, with the bar it still has to clear printed beside it. It clusters on the
  distilled claim only — token overlap between two raw reviewer sentences measures
  shared boilerplate, so it would manufacture cross-repo clusters out of "code review
  round 3" — and an undistilled row is unclusterable and **counted**, rate published
  (**R39**). It writes nothing and nothing routes on it. It is deliberately **not** a
  second retrieval path: serving stays flat on `(repo_key, files[], phase)` under a cap
  of 3, because at this store size a score-and-rank beats a traversal and the traversal
  would be paid in the same resource as the reasoning.
- **`priest-harvest` emits `superseded_by: null` on every row**, which the schema
  declared and the writer omitted.
- **`docs/RESEARCH.md` — four corrections and four additions, all from the reading.**
  The **Reflexion citation was doing work it cannot bear**: it was recorded as evidence
  that distilled memory transfers across runs, and its buffer is a retry mechanism over
  the *same* task with a verifier in the loop — nothing in the paper shows a note from
  task A helping task B. The cross-run claim now rests on ExpeL / AWM / MemGovern, with
  their measured single-digit deltas, and Reflexion is cited only for the cap it
  actually licenses. Added: the **case-based-reasoning frame** (Aamodt & Plaza's cycle,
  the utility problem, and Smyth & Keane on competence-preserving deletion — which is
  why the lifecycle above is a defect rather than a missing feature); **Kim et al.
  (ICSE 2007)** and **Rahman et al. (FSE 2011)** as the validation *and* the refutation
  of the retrieval key in use, together with cross-project defect prediction succeeding
  in 21 of 622 project pairs; **Lewis et al. (ICSE 2013)**, the negative result that is
  the closest analogue — three months of bug prediction across Google with no
  identifiable change in developer behaviour — whose three extracted requirements
  (actionable message, obvious reasoning, bias toward the new) are the acceptance test
  for this whole feature; and **Tricorder's 10% effective-false-positive rule**, the
  only operationalized threshold that exists, which `LEDGER-SPEC.md` §6.1 had already
  adopted without citing.
- **A run-type retrieval axis is still not added, and now says why in one place.** File
  locality has two decades of validation; task-type keying has none, and no study pits
  the two on the same corpus. If one is ever added it must key on what exists at
  retrieval time — branch prefix, tier, risk band — and never on `work_type` or
  `domain`, both post-hoc by design (**R44**; `domain` is typed `null`).
- `tests/ledger-serve.test.sh` covers both new modes in both directions, including the
  near-miss for `--promote`: a claim recurring inside **one** repo key clusters but is
  **not** a candidate, and the population still closes after a supersede.
- **The serve ranking now explains itself the way it actually ranks.** `docs/RESEARCH.md`
  records that ranking is hard on *how this query matched* before anchor confidence —
  the code has done that since the demotion landed (`_mrank` sorts ahead of `_rank`) —
  but the rank-order line `--serve` prints named only three properties and left the
  leading one out. A reader was told the store ranks by anchor confidence when a
  right-filename / wrong-file hit was in fact already being demoted. That is the
  *obvious reasoning* requirement (Lewis et al. #2, "the burden of proof is always on
  the tool to elucidate why") failing on the one line anyone reads.
- **`LEDGER-SPEC.md` §4.3 was the stale side of two spec-vs-code divergences.** Step 7
  omitted the match-quality key, and step 6 still read `retired_reason !=
  resolved-upstream` — one value out of four — while the serve cascade has withheld on
  **any** retirement since that fix. A spec the code cites may not describe a filter the
  code stopped using.

### Not applied, and why

- **Steps 5–7 of `docs/LEDGER-PLAN.md` stay open**, as the reading expected. Step 5 is
  the plugin's write side and is not ours to schedule; Step 6 is delivery beyond plan
  time; Step 7 corrects the routing table from the per-cell not-useful rate, which needs
  judgements to exist first. `consume-at.json` still states for itself that its kinds
  are evidence-backed and its **phases are a first cut and not validated**.
- **The file list is still supplied, never derived.** The blast radius lives in
  `PLAN.md` as prose and appears in no state field across 60 runs; **R45** forbids
  priest injecting it through the handover. That is a property of the design, not a gap
  to close.

## [0.28.0] — 2026-08-31

### Changed

The findings of `docs/BENCHMARK.md`, applied; the document is deleted, on the same
rule that removed `docs/FILE-REVIEW.md`, `docs/FLOW-REVIEW.md` and
`docs/CODE-REVIEW.md` — an audit whose findings have landed is a second copy of the
code with nothing holding it true.

- **Step 1 exits per class, on an interval rather than a count (R50).** A surface
  class is licensed when the 95% one-sided upper bound on its own disagreement rate
  is at or under `promotion_max_disagreement` (new setting, default 15%, a declared
  tolerance rather than a measured threshold). The old gate — 20 labelled rows in
  aggregate across 3 classes — could not license what R19 requires in either half:
  aggregate is the wrong unit, and a *perfect* run to 20 licenses only "disagreement
  is probably under 13.9%" across every class at once. The counts survive as a floor.
- **Promotion is blocked while every human label is one category (R50).** At one
  category the agreement rate is not weak evidence: a constant classifier reading
  none of its inputs scores 100%, and the chance-corrected statistic is exactly
  zero. `--stats` names it and refuses to license anything on it.
- **The rubber-stamp reading watches the assent rate, not the escalation rate.**
  Escalation counts how often priest *asks*; rubber-stamping is a property of how
  often the human *assents*. The two came apart on the live corpus — 51% escalation
  with 9 of 9 labelled escalations answered `approve`.
- **Every published proportion carries a 95% exact-binomial interval (R51).** One
  implementation, `$PRIEST_CI_JQ` in `lib/priest-lib.sh`; Clopper–Pearson rather
  than Wilson because the readings that matter sit at the edges. Applied in
  `priest-shadow`, `priest-rework`, `priest-void-floor`, `priest-final-review`,
  `priest-analyze` and `priest-ledger`. `priest-estimator` deliberately gets none —
  it publishes cost ratios, not proportions.
- **The `~40%` / `≈0%` escalation thresholds are deleted from `GOALS.md` §F and
  `DESIGN.md` §5**, per R8: they named no sample. The measurement is still printed,
  with no verdict attached (R7).
- **`GOALS.md` §F no longer carries figures.** Its third column names the command.
  It had read `Coverage: 0%` / `Agreement: unmeasured` while the log said ≈32% / 8-9.
- **`decisions.jsonl` records `judge_model`.** L7 was prose only — the instruction to
  use a different model is executed by the very model it excludes, and no row could
  be checked. The field makes non-compliance findable, not L7 enforceable.
- **`docs/RESEARCH.md`**: the self-preference argument is downgraded from "the single
  load-bearing argument" with the 2025–26 work that complicates it; the `0.9 → 0.75`
  confidence figure is marked dataset-specific rather than a constant; and two
  sections are added — learning-to-defer / risk–coverage as the name for what priest
  does, and EU AI Act Art. 14 automation bias as the grounding for the assent reading
  and for "a timeout is not an approval".
- **`docs/USE-CASES.md` §Q1**: Q1 is not comparable to any published churn baseline —
  runs-ever versus GitClear's lines-in-two-weeks is three differences at once. Stated
  as a limit rather than re-united, because re-uniting invalidates the baseline.

### Added

- **`.github/workflows/tests.yml`** — the suite runs in CI. Twenty-odd "enforced by
  `tests/X`" claims depended on a human remembering to run it. It runs the tests
  only; `tests/no-silent-invocation.test.sh` now asserts by content that no workflow
  carries a `schedule:` trigger or invokes a priest command, because a CI job that
  ran priest against a clone would be the poller nobody chose.

### Fixed

The nineteen findings of `docs/CODE-REVIEW.md`, applied; the document is deleted,
because a verdicts-only audit that has been acted on is a second copy of the code's
own state with nothing to hold it true — the same reason `FLOW-REVIEW.md`'s
per-file sibling was deleted after its nine findings landed. Each fix below was
reproduced before and after.

**Three blockers.**

- **Run identity is `(repo, state_sig)`.** The signature is repo-blind by
  construction, and at a plan gate two clones on the same branch name collide.
  `priest-label` rewrote *every* matching row, writing one human's answer onto a
  second run's decision and fabricating a disagreement nobody expressed;
  `priest-decide` overwrote one run's snapshot with another's, so the blind label
  was formed against the wrong plan (**R28**); `priest-shadow` dropped the second
  run's decision as already-seen. One composite-key definition
  (`priest_row_key` / `$PRIEST_ROW_KEY_JQ`), a repo-scoped snapshot filename that
  refuses to clobber, and a `--repo` disambiguator that refuses an ambiguous
  signature rather than guessing.
- **`tests/no-silent-invocation.test.sh` ran two of its six sections after the exit
  gate.** Their failures printed FAIL and could not change the exit status, and
  `tests/run-all.sh` keys entirely off exit status — so the invariant with the most
  emphatic prose in `CLAUDE.md` was, for those two checks, guarded by the prose.
  The gate is now the last line of the file, and says why nothing may follow it.
- **`priest-purge` ran invalid jq and then `mv`d the empty result over the store.**
  `-f $ref` is shell test syntax inside a jq program — a compile error on every
  input — and four more jq calls in the same command used `map` on JSONL, which is
  fatal on any non-empty ledger. The `--confirm` path therefore replaced
  `handoff.jsonl` with a zero-byte file. Every call slurps, every write is guarded,
  the archive is written before the removal, and the age test is a comparison
  rather than a `startswith` that only ever matched the cutoff day.

**Six required.**

- `--stats` counted rows that are not decisions. The filter now keys on
  `outcome != "none"` — the documented marker — rather than on a blocklist of
  surface names that had already fallen behind two live `mode:"act"` rows, and
  `priest-decide` refuses such a row outright. The exit-gate count drops 35 → 33,
  which is the honest number (**R49**).
- `by surface` labelled each group from its first row, reporting one outcome for a
  mixed group; four of ten groups in the live corpus are mixed. Every outcome is
  tallied.
- `priest-inquest` reported `✗ Corruption detected` and exited 1 on a healthy repo:
  `check_result` routed its four `"skip"` call sites to the failure arm, and the
  required-fields check tested truthiness, so every **terminal** run — the
  commonest state in the corpus, `expected_next_action: null` by contract — read as
  corrupt. The non-zero exit then tripped the ERR trap, so each invocation
  manufactured a `kind:"err"` row, which `lib/priest-lib.sh` defines as a defect
  and `priest-send --errors` would have transmitted.
- Four unchecked truncate-then-copy rewrites. A guarded `jq` followed by an
  unguarded `cat "$tmp" > "$target"` truncates before a byte is written and, with
  no `set -e`, reports success on a partial write. One `priest_replace_file`
  helper (atomic `mv`, mode restored, guarded), and `priest-policy` gains the
  `jq empty` pre-flight it lacked — without it a hand-edited `.priest.json` lost
  its gate keys, and a policy reverting to a default is a change in what priest is
  authorised to do, reported as a successful `set`.
- `tests/settings-drift.test.sh` grepped for `^push\|` in a file of bare key names
  containing no pipe character, so all three iterations printed `ok` unconditionally.
  Now `grep -qxF`, behind a non-empty self-check. Verified: the mutation the check
  exists to catch is now caught.
- `tests/lifecycle-skills.test.sh` had a registered test that was `return 0` — which
  is why the `priest-inquest` defect above went unnoticed — and an append guard whose
  pattern matched **zero files**, because both real writers use a variable. The
  first now asserts exit status, output and the terminal-run false positive in both
  directions; the second resolves the ledger variable **per file** (a fixed name list
  fired on `priest-retro` and `priest-final-review`, where `$LOG` names a different
  store) and is itself guarded by a test that the two known writers are positively
  detected. `priest-purge` is a named exception, with a second test that it prunes
  and never appends.

**Classifier — four fail-open routes, all latent, all closed.**

The three hard stops were hoisted above the `expected_next_action` dispatch, where
the section's own "Hard stops first" comment already claimed they were. Both
predicates now fail closed on an **absent** discriminator, and the clarify stop
reads the bucket the invariant names rather than the run's summary flag.
`terminal` sits between them, because hoisting the inconclusive-AC stop above it
escalated a real finished corpus run whose AC resolution was recorded in prose the
reader cannot decompose — a finished run turned into a permanent gate. **Over the
frozen 60-run corpus the restructuring changes the route of zero runs.**
`tests/classify.test.sh` gains ten cases, each hard stop paired with a near-miss
whose discriminating field is absent rather than false, and `docs/FLOW.md`'s
precedence ladder is re-derived (`tests/flow-drift.test.sh` caught the drift).

**Vacuous guards, and doc-vs-code drift.**

- `tests/flow-drift.test.sh`'s rate guard required a trailing space after `%` and
  one of three exact words after a fraction, so `47/62 clones, an agreement rate of
  71%.` passed. This is the single check that makes a rendering of the flow safe.
- `tests/handoff.test.sh` degraded to `jq empty` without `ajv` — asserting only that
  jq had emitted valid JSON, for fixtures jq itself built — and printed the result as
  PASS. There is now a dependency-free validator for the schema subset the fixtures
  exercise (`required`, `enum`, `type`, `additionalProperties`), a negative enum
  case, and a real SKIP outcome for the one check that genuinely needs `ajv`.
  Verified: deleting `required` and every `enum` from the schema now fails the suite.
- `tests/install.test.sh`'s catch-all arm passed on empty output, so a command that
  died quietly was reported as resolving `lib/` correctly — the exact regression the
  file exists to catch. Output must be non-empty and the status zero.
- The egress sweep now covers `ssh`, `scp`, `sftp`, `rsync`, `openssl` and
  `/dev/udp`. `git` stays out of it deliberately: its three call sites are held by
  the adjacent check as declared exceptions, because they carry priest's own commits
  and tags rather than run data.
- `docs/LESSONS.md` named two enforcers as `tests/…` that live in
  `plugins/crusher/tests/` and are not run by `tests/run-all.sh` — so both triggers
  named a file a reader could not find, in the file whose discipline is "no
  evidence, no entry".

**Sibling findings from the same sweeps.**

- `adapters/crusher/findings.jq` anchored a finding to `3.5x` out of prose, because
  the path regex allowed an extension starting with a digit; and `test("weakly-satisfied")`
  fired on *"this is not weakly-satisfied at all"*, filing a denied gap as a
  `test-gap`. The 60-run corpus still yields 641 rows and 60/60 valid artifacts.
- `adapters/crusher/observations.jq` coerced a malformed container to `[]` before its
  own readability test, making "could not read it" byte-identical to "looked and
  found nothing" — the R9/R11 split the module exists for. A `_malformed` term now
  carries the fact the coercion destroys.
- `bin/priest-release` created the commit and annotated tag before `git push`, so a
  network failure left both on disk and the command's own guard then refused every
  retry. A tag already at HEAD is now a resume; a tag pointing elsewhere is still
  the original error.

## [0.27.0] — 2026-08-28

### Fixed

- **Fourteen `bin/` commands and `skills/gleaner` were unreachable after install.** `install.sh` linked 20 of the 36 executables in `bin/` and three of the four skills, so working code that `README.md` documents and `CLAUDE.md` names as instruments the project's own readings depend on could not be invoked once installed. There is no repo-only tier, so `CMDS` now lists every command and `SKILLS` all four; `tests/install.test.sh` asserts the two set comparisons, which makes a command added to `bin/` without an installer line a test failure rather than a silent omission
- **Four commands could not load their own library once installed.** `bin/priest-context`, `bin/priest-decompose`, `bin/priest-report` and `bin/priest-route-sources` located `lib/` with a naive `dirname "${BASH_SOURCE[0]}"`, which points at the *symlink's* directory — so an installed copy sourced `~/.local/lib/priest-lib.sh`, which does not exist. They run under `set -uo pipefail` with no `-e`, so the failed source did not stop them: they carried on with none of the library loaded. All four now use the inline symlink-safe `priest_self` resolver the other 32 already had. Two of the four were newly linked by the entry above, which is what surfaced it
- **`tests/install.test.sh` ran its symlink check over a hardcoded eleven-name subset**, so the suite that exists for exactly this regression never executed the other twenty-five and passed while four installed commands were broken. It now reads `CMDS` out of `install.sh`, covering all 36 — verified by negative control: restoring the naive `dirname` in one command fails the suite by name

- **`bin/priest-plan-summary` crashed on a real plan.** `count_tasks` ended `grep -c … || echo "0"` and `grep -c` already prints `0` when nothing matches — it only exits 1 — so an empty Tasks section produced `0\n0` and every arithmetic use of it died with `[[: 0\n0: syntax error in expression`. It is called at the plan-approval gate by the vendored fork, and it had no test; `tests/plan-summary.test.sh` is new and covers both output modes, the crash, and the argument paths
- **Three commands did not answer `--help`.** `priest-census` rejected the flag, `priest-plan-summary` read it as a plan path, and `priest-label` fell through to normal operation and exited 1 on a checkout with no decisions log. All 36 commands now exit 0 on `--help`

### Removed

- **`lib/route-sources.jq` — dead.** `bin/priest-route-sources:26` assigned `FILTER` to it and never read the variable; line 81 routes with an inline filter instead, and the two are not interchangeable (the file takes `{manifest, task}` on stdin, the live filter takes the manifest with `--arg task`), so it was a superseded generation rather than a spare. The dead assignment goes with it
- **`docs/FILE-REVIEW.md`** — its nine findings are applied by this entry, and a verdicts-only audit that has been acted on is a second copy of the code's own state with nothing holding it true. `CLAUDE.md` now points at `docs/FLOW-REVIEW.md` in the slot it occupied, which is the one document the audit found that nothing referenced

### Changed

- **The three unbound schemas are bound.** `context-bundle`, `final-review` and `report` were opened by no test, and `bin/priest-report:76` carried a comment claiming `tests/report.test.sh` binds the two when that test never opened the schema — a comment claiming a safety net is worse than none, because it stops the next reader looking. `bin/priest-context` and `bin/priest-report` now read their required-field list **out of** the schema rather than restating it in bash beside a `SCHEMA=` variable neither ever opened (which also gives `bin/priest-context:41` its missing use), and `tests/schema-binding.test.sh` holds the binding from the other side: it drops each required field in turn and requires a refusal, adds a field to a patched copy of the schema and requires the refusal set to move with it, and — for `final-review`, which has no `--validate` — checks the emitted row against the schema's required list and its closed verdict vocabulary
- **`.claude/SOURCES.md` folded into `docs/SETTINGS.md`** beside the `sources_manifest` row. The content — how to declare sources, write routing patterns, and configure profiles — was needed and nothing referenced it: not `CLAUDE.md`, not `README.md`, not `SETTINGS.md`, which gave the setting one table row and no instructions

## [0.26.0] — 2026-08-28

### Added

- **`bin/priest-distil` — the findings ledger's missing middle (LEDGER-PLAN Step 3).** Step 2 stored every row `pending_distillation: true` with `claim` and `tags.kind` null, while Step 4 can only serve a row whose `consume_at` is non-empty and `consume_at` is derived from `kind` — so the store had a producer and a consumer and nothing between them: **139 of 147 rows were unservable**, and the 8 that were servable got their kind from a derivable mapping rather than a judgement. `--next` hands out exactly one record with its verbatim note, because SPEC 4.1 item 2 forbids the distiller seeing another entry or a previous claim — the loop that produced 808 duplicates from one false fact. `--apply` validates the kind against the adapter table, derives `consume_at` there and nowhere else, and refuses a second hop. `--refuse` suppresses rather than deletes and keeps the `raw_ref`, so a refusal stays auditable, and adds **no** new `retired_reason` value: a distillation outcome is not a lifecycle state. The rewrite goes through a temp file, a non-empty check and a row-count check before `mv` — `entries.jsonl` is rebuildable, but a rewrite that silently kept 3 of 147 rows would not look wrong from the outside. Demonstrated on three real records with one isolated judge each: servable **8 → 11**, and a serving now carries the claim instead of the run-local verbatim. `priest-prior-art` is deliberately **not** repointed — it reads live state, the ledger is corpus-frozen, and Step 5 does not exist, so repointing today would show fewer current findings
- **`fog[]` — a fourth home in the ripper artifact, for a decision the split can point at but cannot yet phrase.** It had three homes (`tasks[]` phrased with criteria, `rejected[]` considered and closed, `coverage.unaddressed[]` no task covers this) and an unphrased-but-known decision fell into the third, where it reads as a coverage hole rather than an unresolved question. `fog` deliberately does **not** change the coverage claim: coverage asks whether a task covers the ask, fog asks whether a decision inside it is still unphrased. Required and may be empty — the same shape as `rejected[]`, because an optional field is one a producer quietly omits. `priest-decompose --check` gains six refusals, including an entry stating no reason, which is the discipline `priest-retro` already applies to a row with no cause. Ripper's output stays always a human gate: no `--approve` flag, no store, no stage, no gate, no surface class, and **nothing routes on fog**

### Fixed

- **The withheld population did not close.** The buckets were computed independently, so a row that was both `suppressed` and `resolved-upstream` counted twice and a one-entry store reported a population of two. A single if/elif cascade now lands every row in exactly one bucket, which makes `sum == total` a property of the shape rather than something to hope for
- **Prior art ranked a wrong file first.** `anchor.confidence` records how an anchor resolved at harvest time and says nothing about how it matched the current query; conflating the two served an entry anchored at `src/a.ts` to a caller asking about `totally/other/a.ts`, ranked first under `[exact]`. Match quality is computed separately and outranks confidence, and a basename-only hit is flagged. The first fix reintroduced the defect from the other side — `endswith("/" + path)` degenerates into a basename test for a top-level anchor, and the store holds 14 of those
- **The R8 floor counted judgement rows, so five judgements of one finding drove a cell to "100% not-useful — RETIRE"** — retiring a whole `(kind, phase)` routing cell on the strength of one note. It counts distinct entries now, and a repeat of the same judgement is refused unless `--again` is passed
- **`priest-decide` stored the string the caller typed instead of the clone identity.** It derived the identity from `--git-common-dir` only when `--repo` was omitted; given one, it stored that verbatim. `priest-analyze` derives the same identity for itself and joins the two ledgers on `(repo, run, surface)`, so a row logged as `--repo .claude/worktrees/<run>` matched nothing and the capture reading (H0) reported a decision that **had** been logged as `LOST to calibration` — the exact **R33** failure that reading exists to detect, manufactured by the reading itself. Measured on a real run: capture **0/1 → 1/1**. Every crusher run is a worktree run, so this was the common path, and it understated the count that opens Step 1's exit gate. A `--repo` naming no git checkout keeps the caller's value rather than being blanked: an odd identity is recoverable from the row, an absent one is not
- The duplicate reading was measuring anchor collision. All ten collision groups in the corpus hold findings with distinct notes and distinct `raw_ref`s, so none of the 21 is a duplicate; the content-addressed `id` is the real guard. The reading now says what it measures, and that the spec target of 0 only becomes meaningful once `kind` is assigned
- `raw.jsonl` moves from `--argjson` to `--slurpfile`: argv caps near 1MB and that file grows with every harvest
- **Ledger `.bak` copies and local scratch are gitignored.** `priest-migrate-stores` renames a migrated source to `<name>.bak` rather than deleting it, so those files are byte copies of three ledgers excluded for being identified — and the suffix sidestepped every pattern holding the originals. All three were staged for commit once

### Documentation

- **`docs/FILE-REVIEW.md` — a per-file necessity audit of every tracked file**, applying **R20** to the repo itself: for each of the 121 files outside the vendored fork, the failure its absence would cause. The fork is assessed as one unit, since its `VENDORED` `tree_sha` covers every byte. The bar is deliberately **not** import-reachability — a reference-only kill list scored a measured **71% false-positive rate** here, because three loaders find their inputs without naming them (`run-all.sh`'s glob, `install.sh`'s `CMDS`/`SKILLS` arrays, and the lib 31 of 32 commands source). Verdicts run **119 keep, 1 fold, 1 cut**. The load-bearing finding is a reachability one rather than dead code: **14 of 32 `bin/` commands and `skills/gleaner`** are absent from `install.sh`, so they work but cannot be invoked after installing, and five of the fourteen are named in `CLAUDE.md` as instruments the project's own readings depend on. Also recorded, each with its reproducer: `lib/route-sources.jq` is dead behind an assignment nothing reads; `bin/priest-plan-summary` crashes on a real plan and is the one command outside the error recorder; three schemas are opened by nothing while `bin/priest-report:76` asserts a test binding that does not exist; and 423 is attributed to `RETROSPECTIVE.md` §4 in three files where §4 counts 354. **Verdicts only — nothing in it was applied to the code**
- Three whole-repo review readings, each measured 2026-08-28 and each marked **for review, nothing applied**: `docs/BENCHMARK.md` (is priest achieving its goal, against off-the-shelf alternatives and the literature, and which claims can hold at all), `docs/CODE-REVIEW.md` (a defect hunt over `bin/`, `lib/`, `adapters/*.jq`, `tests/` and the enforcement claims in `CLAUDE.md` and `docs/`, each finding carrying a reproduction that was run) and `docs/LEDGER-READINESS.md` (can a run record an issue and a later run of a similar kind load it at the same step, without drowning in noise or tokens). Every internal figure names the command that computed it

### Known limits

- The `fog[]` non-reason check is **bounded, and says so in both the code and SKILL.md**: it refuses a non-reason and does not defend against a deliberately constructed invisible string. Four bypasses were found while building it, each a different code-point family, and a denylist of invisible characters cannot terminate. The bound holds because of who writes the field — a producer recording a lazy entry, not an attacker
- One distillation judge dropped a named dormancy trigger that plausibly makes its record a hazard rather than a defect. Applied as judged rather than overridden: the correction path is the per-cell not-useful rate, not a reviewer's override

## [0.25.0] — 2026-08-28

### Added

- **`bin/priest-migrate-stores` — gathers what the old per-checkout ledger locations left behind.** Nothing is deleted: sources are renamed `.bak`, the move is crash-safe by atomic rename, and any source a live run is still appending to is skipped rather than raced. It enumerates four candidate locations, not two, because a linked worktree is a checkout like any other
- **`bin/priest-op` — the writer for `operations.jsonl`**, replacing the hand-rolled `jq -n` blocks that had each drifted from the schema in their own direction
- **`## New surfaces` in the handover PR template**, for the two change categories nothing previously covered. A new log line shows a sample of the **real emitted output**, copied from a run or an artifact — a format string states what was intended, not what a reader of the logs will actually see

### Changed

- **The change-evidence rule now covers five categories instead of one.** The handover contract already required a change diagram "or a one-line documented skip". That rule is right, and it applied to one category out of five — so a PR could add a component, emit a new log line, or change what a user sees, and say nothing about any of it. Five categories (structural, logic/flow, visual, a new component or module, a new log/telemetry/output) each map to the section carrying their evidence, plus a **coverage line mandatory on every PR** naming all five with a closed vocabulary of `shown` / `none in diff` / `not captured`. Absent categories are named together in that one line rather than as an empty heading each, because every other evidence section is omitted entirely when it does not apply
- **The three cross-repo ledgers now resolve through `priest_store_root` to one home per machine**, not one per checkout. They used to resolve from `lib/priest-lib.sh`'s own directory, so they followed the *code* — and priest is checked out more than once on a normal machine (an install under `~/.claude`, a dev clone, a linked worktree per dispatched run). "The corpus" was really several corpora, and every reading was over whichever one it was launched from. Measured before the change: **25 decisions over 10 surface classes in the dev clone, 7 over 5 in the install, zero rows in common** — so `priest-shadow --stats`, which opens ROADMAP Step 1's exit gate, was counting 25 where the union is 32. `snapshots/` now travels beside its ledger
- **`repo_store` deliberately does not move.** It holds operator actions against runs in one clone and is gitignored there for that reason. Its defect was a different one — it resolved against the process working directory, so `cd docs && priest-withhold --list` reported no holds in a clone that had them. It is now anchored to the clone the run lives in

### Fixed

- **Eight claims that visual embedding is off by default, or that consent gates it.** Neither holds: `hooks/settings.sh:116` returns `true`, `tests/settings.test.sh:73` asserts that default, and Phase 5 reads the resolved value rather than whether anyone answered. The stale half was the **model-facing spec** while the user-facing docs were already correct, which is the worse direction — one was written as a test assertion that had been failing against the spec it describes, and another told a `/priest` integrator that a prompt it failed to surface would hold uploads back, when skipping the ask takes the permissive branch. **The prose is corrected; the mechanism is not.** A run with no UI scope at Phase 1, or any resume, still reaches Phase 5 with the default standing and can upload a private repo's screenshots with no answer recorded. That is now stated where it is specified instead of promised away; closing it changes Phase 5 and is left to a follow-up
- **`priest-config show`'s legacy-ledger notice disagreed with `priest-migrate-stores` in three separate ways**, each found by a different reviewer, and each in the same direction — the tool was right and the advisory was silent. (1) The notice required the `.bak` to be *absent*, but a completed migration renames the source away, so a file present *beside* its own `.bak` is new content written to the old location afterwards, which the tool merges and the notice said nothing about; it now keys on presence alone, exactly as the tool decides it. This is not hypothetical — it fired on a real machine within hours of the migration, on a row a concurrent session wrote through an older installed copy. (2) The notice enumerated two candidate locations where the tool enumerated four, so a ledger in a linked worktree was invisible to it and visible to the tool: silence precisely where the tool would act. Both now consume one `priest_checkout_candidates`, so a fourth divergence has to be introduced deliberately rather than by forgetting. (3) `git worktree list --porcelain` prints paths **unescaped**, and the extraction was `awk '{print $2}'`, which truncates at the first space; the fragment then failed the `[ -d ]` filter and vanished with no error, so a worktree under a path like `~/My Projects/` was invisible to *both* consumers at once — the exact failure the shared list was written to eliminate. Fixing it surfaced a second bug one layer up: with the path no longer truncated, the notice printed it as two broken halves, because it accumulated matches into a space-delimited string and iterated `for f in $LEGACY`
- `tests/run-all.sh` diverts `PRIEST_ERROR_LOG` for the whole suite, so a bare run no longer writes into the real error log

### Known limits

- A worktree path containing a **literal newline** hits the same truncation class as the space bug above, and no `sed`/`awk` change can close it — the format is newline-delimited and the content can contain the delimiter. It needs a deliberately pathological directory name with no accidental trigger, and is recorded as a follow-up rather than fixed
- The conservation guard keeps four reworded base lines deliberately un-retired: it resolves keys against the pre-split monolith, so a spine index line, two post-base replacements, and the fork-local `/priest` notes have no base ancestor

## [0.24.1] — 2026-08-28

### Fixed

- **`./install.sh` now puts `priest-progress` on `PATH`.** It shipped in 0.24.0 without an entry in `install.sh`'s `CMDS`, so the command existed in the checkout and nowhere a person could run it. Four other commands have drifted out of that hand-maintained array the same way; deriving it from `bin/priest-*` is the obvious fix and is deliberately left for its own change, because it alters how installation works
- **The status a run is in had two vocabularies, with different coverage.** `bin/priest-progress` mapped `expected_next_action` in the block renderer and again in the tick, and the tick's copy had no `user-push-prompt` arm and no `awaiting-agent` arm — so a run held at the push prompt, which is the single most useful thing this command can report, rendered as the bare field value. One rendered string on the row now feeds both renderers, and neither maps anything
- **The calibration caveat no longer prints after every tick.** In `--line` mode it repeated a four-line footnote under a one-line row; it is now block-mode only, and its text lives in a marked span of the header comment that `--help` and block mode both render, so the two cannot drift into two descriptions of one caveat
- `docs/CONTRACT.md` and `adapters/crusher/ADAPTER.md` each enumerated four values of `expected_next_action` where the plugin defines five. `awaiting-agent` was missing from both, and 0.24.0 made the omission material by depending on it. The CONTRACT row also states, correctly, that a **stale** `awaiting-agent` still reads as a crash: `classify.jq` separates the two readings by age, never by the value alone

### Changed

- **crusher's `expected_next_action` vocabulary moved out of the plugin-neutral driver into `adapters/crusher/progress.jq`.** The values are the plugin's, so the mapping was plugin knowledge sitting in `bin/` — the exact seam this repo is built to keep clean. The driver now prints a field it does not interpret. `tests/progress.test.sh`'s neutrality case previously grepped for phase and gate names and for none of these four values, which is why the leak survived six review rounds on the run that introduced it; it now looks for them
- **Five distinct renderings where the driver had two**, branching on the raw value before coercion so the last three stay distinguishable: a known value, `null` or absent, a non-string that names the type it got, an empty string, and an unrecognised string that names the value. A future plugin value cannot silently read as `running`, and a malformed field can no longer render identically to a missing one
- `--json` is additive only: `.ena` still carries the raw `expected_next_action` beside the new `.status`, so an existing consumer is unaffected
- `README.md` documents `watch -n 10 priest-progress --repo <clone> --line`, and why it does not flicker
- `tests/progress.test.sh`: 24 → 29 cases

## [0.24.0] — 2026-08-28

### Added

- **`bin/priest-progress` — where each run currently stands.** `priest-pending` answers "is a human blocked?" and `priest-analyze` answers "how did that run go?". Neither answers the question somebody watching a live run actually has, which is where it is now and whether it is still moving. Renders the phase ladder as a position, the review and gate-b loop counters, merge-gate status, and an elapsed-vs-estimate bar, in three modes: a block per run, a one-line tick, and `--json`. Writes nothing — not the decision log, not any run's state, and not even the run clock it reads, because checking on progress must not add rows to the calibration corpus
- **The bar does not cap at 100%, and that is the feature rather than an oversight.** Of the 23 corpus runs that reached `done` carrying both an estimate and an actual duration, 13 finished past it and three past 500%. (Population stated on purpose: across all 60 runs regardless of phase the figures are 26 and 15, and one of those extras carries an actual of 0 — a rate over an unstated population is where a dropped run hides.) A bar that fills up and stops reports the most useful fact — this run has burned five times what it predicted — as its opposite. Overrun renders as a real percentage above 100
- **A clock that cannot be believed withholds the bar rather than drawing it at 0%**, with one of six named reasons: `no-clock`, `clock-behind-state`, `clock-from-another-run`, `negative-span`, `freshness-unknown`, `no-estimate`. An empty bar is a claim that no time has passed, which is a different statement from "I could not tell". And because a reader may not stamp the clock — stamping is a write inside a run — what is reported is a **lower bound** on elapsed, never the elapsed time, and the output says so rather than hedging
- **An empty counter array means three different things, and they are distinguished.** *Not yet run* before that phase; *none recorded* after it; and `unknown` when the array is absent rather than empty, which is a third state again. One corpus run is `done` with an empty `gates.code_review.rounds[]` and exercises *none recorded*; twenty-four have no usable array — twenty-three absent, and one carrying a stray number where the array should be — and all of them are reported as unknown rather than as zero. Reporting any of the three as another would claim a future for a phase already past, or a measurement nobody took — the same not-measured-versus-zero split `flags_raised: null` already draws
- `adapters/crusher/progress.jq` — every crusher-shaped fact: the ladder and its order, the gate paths, the sidecar's name, the loop list. The driver names none of them, and `tests/progress.test.sh` proves the seam by rendering a stub adapter with one rung, a loop called `widgets` and its own clock filename through the unmodified driver
- `tests/progress.test.sh` — 24 cases. The display sanitiser's guard is mutation-tested: reverting the character class fails it, and so does moving the clean back inside the adapter call, which is the defect a pre-existing assertion could not see

### Changed

- `docs/CONTRACT.md` gains the `.run-clock.json` sidecar's own field shape (`created_at`, `updated_at`, `base`, `sealed`). `priest-progress` is the first priest command to read those fields directly rather than the `actuals.duration_min` the plugin derives from them, and the rule for that file is that a field this repo depends on but does not document is one `bin/priest-contract-drift` cannot check — so a rename upstream would change a reading with nothing catching it. `base` is called out specifically: a branch folder outlives its run, so a reader that ignores it reports the previous run's span as this one's
- `crash_stale_sec` now names both of its consumers, in `docs/SETTINGS.md` and in the `bin/priest-config` registry that is the doc's authority: seconds of silence before an auto-continue run reads as crashed (`priest-shadow`), and how far the run clock may lag the state file before `priest-progress` withholds the elapsed bar. One threshold, two jobs — tuning it for one moves the other
- `requirements[]` is rendered but labelled as filling at handover, never used as a progress axis. Across the corpus it is all-pending or all-done and almost never in between, so a run at gate-b with every requirement pending is normal and a bar drawn over it would read 0% for the whole run

## [0.23.0] — 2026-08-27

### Added

- **`operations.jsonl` — a fourth store, for operator actions rather than decisions (R49).** Three commands had been appending to `decisions.jsonl` under `surface` values that are not in `lib/schema/decisions.schema.json`'s enum: `state-amendment`, `withhold-directive`, `reconciliation`. None was in `classify.jq` or `tests/classify.test.sh` either, so all three steps of the procedure for adding a surface class were skipped three times. The cost is not tidiness — `priest-shadow --stats` counts distinct surfaces, and Step 1's exit criterion is ≥20 decisions across ≥3 surface classes, so operator actions could open the gate that decides whether priest may act at all. Demonstrated: a single `state-amendment` row counted toward `surface classes: 3` with no warning. An operator action has no absent human and no counterfactual answer to label against, so it is unscoreable and does not belong in that corpus
- `lib/schema/operations.schema.json` with a **closed `op` vocabulary** (`amend-directive`, `withhold`), refused at the writer the way `priest-final-review` refuses an out-of-vocabulary verdict. Gitignored under `repo_store`, and **never sent** — `priest-send` reads the decisions log, the run envelopes and the issue feed, and a test asserts it never learns to read this one
- `priest_record_operation` in `lib/priest-lib.sh` — one writer replacing two hand-rolled `jq -n` blocks that had each drifted from the schema in their own direction (a string in `evidence` where every other row carries an object, `confidence: 1.0` on an action nobody judged, `plugin_version: "unknown"`)

### Changed

- **`priest-amend` no longer writes a run's `STATE.json`.** It used to `cp` an operator's file over it behind a yes/no prompt, after printing a warning naming the three things that breaks — `reviewed_diff_sha`, `verified_diff_sha`, the single-commit rule — and then causing all three. A confirmation prompt is not a mechanism for doing forbidden things; it only moves the blame. It now validates the amended file, names the fields it would change, and emits the directive for the run to apply to itself, which is the only permitted mechanism
- **`priest-withhold` no longer writes a run's `STATE.json`, and says what it actually does.** The `.withhold` field it wrote is read by nothing — not the plugin (there is no `state.withhold` in its schema), not priest, not `priest-sustain` — so the old header's promise that a run "stays paused until explicitly resumed" was never kept by anything. The write bought a claim, not a pause. It now records the hold in `operations.jsonl` and states plainly that priest cannot enforce a pause on a run it does not control
- **`priest-reconcile` refuses instead of reporting work it did not do.** Its body said "For now, this is a skeleton demonstrating the structure" and then wrote a `decisions.jsonl` row carrying `outcome: park`, `confidence: 1.0`, `evidence: "Corrupted state reverted"` for a revert with no implementation behind it. A command that does nothing is harmless; one that does nothing and files a report is worse than absent. `--list` still works; everything else exits 1 having written nothing, `--dry-run` included, because a preview of an unimplemented operation is the same claim in a quieter voice. It is unimplement**able** as designed rather than merely unwritten: there are no per-gate `STATE.json` snapshots to revert to — `priest-decide` writes `snapshots/<state_sig>` at the plan gate only, and those hold the decision's inputs, not run state

### Fixed

- `priest-withhold --list` never worked. Its filter read `select(.surface == null or .surface | contains("withhold"))`, and `|` binds tighter than `or`, so jq parsed it as `select((.surface == null or .surface) | contains(...))` and called `contains` on a boolean — a hard error on every row with no surface. The listing looked empty for a reason unrelated to whether any hold existed
- `priest-reconcile:95` had `local phase` at top-level scope, which bash rejects (SC2168). The assignment on the next line worked anyway, so the only symptom was a stderr line indistinguishable from a real failure

### Notes

- **What made all three invisible is the part worth keeping.** `tests/lifecycle-skills.test.sh` covered every one of these commands and asserted two things each: the file is executable, and `--help` exits 0. Both passed throughout. It now carries 33 tests, including static sweeps over `bin/` **and** `lib/*.sh` — the lib is sourced by all 31 commands and was previously scanned by nothing, which is the highest-leverage place to hide a violation
- Each sweep **self-checks its own extraction first**, the rule `tests/void-floor.test.sh` states outright: a drift test whose pattern has stopped matching compares empty against empty and reports agreement it never checked. Every guard was then mutation-tested — the violation reintroduced and the guard confirmed to fail — including a renamed-variable evasion of the `STATE.json` sweep and a run from a checkout path containing a space, which caught one guard passing vacuously on an empty extraction
- The `STATE.json` invariant in `CLAUDE.md` now names its enforcer. It was stated under "these are not preferences" and enforced by nothing

## [0.22.0] — 2026-08-27

### Added

- **`auto_update` — what /priest Phase 0 does with an update it has already found.** `background` (default) applies it and says so in one line; `ask` puts it in the one Phase 0b prompt; `never` does nothing. **It does not change when priest looks, and it cannot**: priest ships no hook, no cron entry and no launch agent, so the only moment an update can be found is a Phase 0 a human created by typing the command. `background` means *the next time you run me*, never *on its own* — what moved into the background is the answer, not the look
- `priest-update --auto`, which exits 0 on every runtime condition (dev checkout, unreachable remote, no release, dirty clone) because it runs at Phase 0 and a command that died there would gate the run it must never gate. Exit 3 is the one exception and is not a failure: an update exists and the setting says ask
- **The network is touched only when about to apply.** `--auto` reads the same 24h cache `priest-check-version` writes, so an ordinary day costs nothing, and `ask` and a dirty clone — which by definition never apply — answer from that cache rather than fetching
- **Error capture — every command in `bin/` records what broke.** `priest_trap_errors` installs an `ERR` trap and `priest_die` records before it exits, one JSON row to `error_log`. Two kinds, deliberately separated: `kind=die` is an error path its author *wrote*, which is a usability measurement — which refusals people actually hit — and `kind=err` is an unhandled non-zero return, which is a defect. The trap does not fire for a failure the author already handled; that exemption is what makes `err` mean *nobody was expecting this*
- `priest-send --errors` — the only way a row leaves the machine, and a human runs it. `argv`, `cwd`, `cmd` and `message` go through the same absolute-path scrub the issue rows get. An unreadable row, truncated by a crash mid-write, is dropped and **counted** in `errors_dropped` rather than blocking the send or vanishing
- `tests/no-silent-invocation.test.sh` now asserts that **exactly one command in the repo can open a socket**, and that it is `bin/priest-send`

### Notes

- **The beacon shape was rejected, and for the reason that keeps `telemetry_endpoint` unset.** An HTTP call at the moment of failure would reach nobody for every user who has not configured telemetry, and would be an outbound call nobody invoked for the ones who have. So capture and transmission are split: capture is unconditional, local and needs no configuration; transmission is explicit
- The `--errors` opt-in is **structural** — without the flag the payload has no `errors` key at all, not an empty one, so a send is byte-identical to what it was before this existed. `errors`/`errors_dropped` need a `priest_errors` table on the ingest route before `--errors` will land; until then its useful mode is `--dry-run`
- `set -E` is deliberately not set, so the trap does not reach inside functions or command substitutions. It would roughly triple what is caught and most of the extra would be false: a bare command inside a function whose *caller* handles its non-zero return still trips an inherited `ERR` trap

### Fixed

- **A stall that predates this release.** The fetch watchdog in `priest-check-version` (and the new one in `priest-update`) is a backgrounded subshell, and killing it orphans its `sleep`, which goes on holding the caller's stdout — so a `$( )` capture blocked for the full timeout on a fetch that had already returned. That is exactly how /priest Phase 0 invokes the version check
- `--auto` no longer silently drops a known-pending update when the network is down: `ask` answers from the cache and still prompts
- The dirty-clone guard is deferred under `--auto` until just before the checkout. Checked up front it fired on every run whether or not a release existed — two lines at every Phase 0, forever, announcing an update had been "skipped" when there was none
- `version_cache` is resolved without the `--repo` scope, matching `priest-check-version`. A repo-scoped value would otherwise hand the two commands different files and quietly falsify the shared-cache claim, in exactly the setup that took the trouble to configure it

## [0.21.0] — 2026-08-27

### Added

- **The issue feed — every issue and insight a run recorded, as one row per item.** The run envelope carried five scalars (`followups`, `deferred_findings`, `reopened_total`, `assumptions`, `flags_raised`), so a reader could learn how many issues a run produced and nothing about what they said, while 423 parked followups sat in the corpus with 0 reads. Six sources now become rows, each marked by **origin** (which pass found it) and **disposition** (what happened to it): parked followups, deferred review findings, standing assumptions, failed checks, self-inflicted Gate-B regressions, and history entries — plus priest's own detector clauses, the 2i context gaps and a G7 shortfall. Measured: 641 rows over the 60-run corpus, all 60 artifacts valid
- `adapters/crusher/findings.jq` — the extraction, adapter-owned because every path it reads is plugin-shaped. `bin/priest-report` emits and validates the artifact; `lib/schema/report.schema.json` pins it; `skills/gleaner/` is the stage that wraps and sends it, `off` by default and writing no `decisions.jsonl` row
- **`extracted` published beside `seen`, per source.** A feed that shipped only its rows would read as complete coverage, and for `history[].result` it is 69 of 2675 by construction: that field is an OPEN vocabulary — 260+ distinct values across the corpus including free text like `110min/458000tok` — of which three name a finding outright. Enumerating it is the partial-enumeration defect `COST.md` §5 records, so the readability rate is published instead (**R39**)
- **Stable ids on the abnormality clauses** (`observations_ided`), with the prose list derived from them so the two cannot drift. This retires the dashboard's claim that detection precision is *structurally* unmeasurable — a prose string cannot hold a label, an id can — and leaves a collection gap, which is a different claim and one more runs will close
- `priest_findings` on the dashboard: its own table (own grain, upsert on `(project, repo, run, key)`), and a dedicated `/priest` section grouping by origin, marking by disposition, showing the `extracted/seen` denominators and the files carrying findings from more than one run

### Fixed

- **`flags_raised` was a hard `jq` error on 1 of 60 corpus runs, and `priest-send` swallowed it into a bare `exit 1`.** That run writes `gates.code_review.rounds: 6` — a count where the schema says array — and `// []` guards `null` and `false` and nothing else, so a number reached `[]`-iteration and died. `length` would not have caught it either: on a number, jq's `length` is its absolute value, so `(6 // []) | length` is 6 and the evaluable test read that run as having six rounds to compare. Every container both adapter modules iterate now goes through an `_arr` guard

### Notes

- `kind` is a **closed** axis with the producer's own string in `subkind`, because the corpus refuted the open version: 14 producer strings including `dispatcher-judgment-call-1`/`-2`/`-3` turned a 6-value axis into 24 with 12 singletons, so grouping produced a bucket per judgment call
- An issue row ships with **repo-relative paths intact**; absolute paths become `<abs-path>`, and repo and branch remain salted-HMAC pseudonyms. Pseudonymising `anchor` while the same row quotes that path in its own `text` would read as a protection with the mapping in the next field, so this is a stated limit with a test holding it rather than a transform that looks like one

## [0.20.0] — 2026-08-27

### Added
- **A visual change now has to prove it changed something, and show a reviewer what.** `plugins/crusher/hooks/visual-diff.sh` (+ `hooks/lib/visual-diff.py`, stdlib only — no Pillow, no ImageMagick, no node) diffs the before/after pair the run captures and writes three images: `visual-zoom.png` — the largest changed region, cropped with one region-height of context and magnified 4× nearest-neighbour, before stacked over after with a red/green stripe and a magenta rule at the changed region's right edge; `visual-diff.png` — changed pixels in magenta over a dimmed full shot, boxed, answering *where on the page*; `visual-overlay.png` — the pair blended 50/50, which reads a shifted baseline or resized box that a mask flattens
- **The exit code is the load-bearing output**, not the images: `0` a real delta, `2` a visually identical pair, `3` no comparison possible (missing, undecodable, or two different sizes — a pair captured at different viewports is not a pair). Exits 2 and 3 each route the visual AC to **INCONCLUSIVE**, never a PASS, and never a STOP. A run had marked its visual AC PASS on *"CSS uses flex items-start alignment"* — a code proxy the spec already forbade — behind a before/after whose two images differed only in the caption. Every prose rule demanding "a real before/after pair" was satisfied by that pair, which is why the check is now a byte comparison
- Provenance travels with each shot: `recon/visual-changes.json` records `url`, `env` (`prod`/`preview`/`local`/`harness`), `viewport`, `selector`, `git_sha` and `captured_at`, recorded **at capture** in Phase 1 and Phase 3 and copied verbatim at Phase 5. By handover the browser is closed, and a plausible URL written from memory survives review as if it had been checked. The PR renders them as links, so the reviewer can open the page rather than take the caption's word
- `plugins/crusher/tests/visual-diff.test.sh` — 90 assertions: exit codes (and that `0` and `2` stay distinguishable), pixel-not-byte identity across four PNG colour types, threshold behaviour, region splitting, close-up geometry, nearest-neighbour crispness, width clamping, and the spec literals that wire the helper into a phase

### Changed
- **The PR's `## Visual changes` leads with the close-up, then the `Before | After | Where` table.** Order is load-bearing rather than styling: a reviewer reads top-down and stops early, so two full frames that look identical teach them there is nothing to see and the crop below never gets opened. The standard the section is held to is now written down and pinned by test — *the reviewer sees the actual change from the PR alone, no tool on their side, nothing to download*. A section can fail that standard while every image in it is honest, which is exactly what happened: an accurate, same-crop before/after of a half-pixel-per-glyph tracking change that no reviewer could read
- Changed pixels are grouped into rectangles by two passes — rows into vertical bands, then each band split on column gaps. The second pass is not a refinement: four card titles side by side share every row, so a rows-only grouping reported them as one full-width region, pointing at the whole line including the empty gaps between cards and making the close-up crop the entire row
- A hand-authored before/after page is now forbidden by name. Both shots must come from the same render path with only the change under review between them; a harness may **mount** the real component and stylesheet, never **reconstruct** them, because a reconstruction renders the author's theory of the bug and looks equally convincing when the theory is wrong
- "The exact page is unreachable" no longer licenses a harness for a change to a *shared* rule or component. `git grep` the class, confirm the count on a live page, and prefer prod-vs-preview — both are the real app and both URLs are links. Observed: a run changed a shared type scale, found the reporting page unpublished and rendered locally, while a published page carrying twenty instances of that class sat one `git grep` away with a preview deployment of the branch already live — it even screenshotted that page and never used it in the pair

## [0.20.1] — 2026-08-27

### Fixed
- **`## Visual changes` led with pictures even when the request named the rule to change, which buries the answer.** 0.20.0 made the lead unconditional — close-up first, always — which is right for one task shape and wrong for the other. A *symptom* report ("the tick icons shrink when text wraps") describes what the user sees, so the visual outcome is the ask and the close-up belongs first. A *rule-named* request ("remove the negative letter-spacing from `.t-h6`") arrives with the diagnosis already done: the deliverable is the declaration, and the reviewer's first two questions are whether exactly that rule changed and what else it hits. Those now lead, in text — the effective compiled rule before → after, the "nothing else moved" check, and the blast radius — with the close-up demoted to corroboration
- The rendered delta of a named declaration is routinely sub-pixel (half a pixel per glyph, a 1px border), so a picture-first section opens on something that looks like nothing. That is what actually happened to the PR this work came from: its textual evidence was excellent — a pinned `letter-spacing` multiset diff, a measured +7.68px matching 16 chars × 0.48px exactly — and it sat below two honest full frames a reviewer could not tell apart, who read the pictures as "no difference" and stopped
- Shape is decided from the **request**, not from the diff: naming a property, selector or value makes it rule-named. When a request is both ("the titles are too tight, drop the tracking") it is treated as rule-named, because the named rule is the narrower claim and the only one checkable exactly
- `regions` now doubles as a **scope check** on a rule-named change. When the reviewer already knows what should change, what they cannot see is whether anything else did — so every region should fall inside the element the rule targets, and one outside it is a shared rule reaching further than the request. "Only the four card titles moved, body copy untouched" is the sentence that earns a shared-CSS change its merge

Both shapes still carry all four images; this reorders the section and drops nothing. `SKILL.md` is byte-identical — the correction lives entirely in the on-demand references, so the spine is unchanged.

## [0.19.0] — 2026-08-27

### Added
- **One settings mechanism, with defaults that work.** `priest_setting` (`lib/priest-lib.sh`) resolves `$PRIEST_<KEY>` → `<repo>/.priest.json` → `~/.claude/priest/config.json` → the built-in, and is now the only implementation of that order. Environment stays on top, so anything already configured by an export behaves exactly as before — the file layer only gives an unset variable somewhere better to look than a hardcoded literal
- `bin/priest-config` — `show` / `get` / `set` / `unset` / `keys` / `path` over one registry that is the single place a default may be declared. `show` reports **where each value came from**, which is what someone reads when a setting "isn't taking effect", and warns when an environment variable will shadow a value being written
- `docs/SETTINGS.md` — every key, its default, its precedence. There was previously no documentation at all: `grep -rn PRIEST_ docs/ README.md CLAUDE.md` returned nothing for 33 variables
- **Phase 0b — the one prompt** (`skills/priest/SKILL.md`). Everything answerable before implementation is asked once, or not at all. It was six interruptions for one task, none of which needed anything the run produced. **If every item resolves from settings, there is no prompt** — that silence is the feature
- Four ask-timing keys (`lurker`, `ripper`, `send`, `apply_suggestions`) share one vocabulary: `ask` puts an item in that prompt, `per-run` restores the old per-point timing, a standing answer removes it. `apply_suggestions` deliberately has no `always` — without an explicit yes, apply nothing (**L5**)
- `tests/config.test.sh`, `tests/policy.test.sh`, `tests/settings-drift.test.sh`, `tests/one-prompt.test.sh`. `bin/priest-policy` had no suite at all, which was a strange gap for the command deciding whether priest answers a gate in a human's place

### Changed
- The Non-negotiables did not move, and that is what makes the consolidation defensible. No key exists for the merge gate, a clarify Asked bucket, an unresolved INCONCLUSIVE AC or a destructive-op confirmation; ripper's split, the plugin's own clarify questions and every plan-gate escalation stay where they were. `tests/one-prompt.test.sh` asserts each absence **by name** — a single "unknown key is refused" case would pass against a build that had added exactly one of them
- Gate-policy built-in defaults stay `ask`. Only *when* the ask surfaces changed
- The telemetry consent rationale in `SKILL.md` claimed "the payload is not anonymous… the user consents each time". That stopped being true at 0.18.0, and a consent argument resting on a fact that has lapsed is not a safeguard. Rewritten to rest on what still holds: human free text is kept deliberately, because it is the calibration signal (**R28**)
- `priest-config show` prints `telemetry_token` as `(set, N chars — hidden)`. `get` still returns it whole — that path is for scripts, not for screens
- `install.sh` no longer says "the install will still complete" about a missing plugin root. It was true in a way that misled: eight commands hard-die on it, so the install completed and first use did not. It now names the command that fixes it

### Fixed
- **A setting value containing `|` was silently truncated.** Value and source were packed into one delimited string and split on the first pipe. `notify_cmd` is the case that makes this dangerous rather than merely wrong — a notification channel is typically a pipeline, and `priest-pending` hands the result to `sh -c`, so a configured `tr a-z A-Z | tee log` resolved to `tr a-z A-Z ` and ran as that. There is no delimiter a free-form value cannot contain, so the two now travel as two variables
- `PRIEST_CORPUS` meant two different things — the frozen corpus and the repo-local `.priest` store — with three defaults that disagreed. The repo-local use is now its own `repo_store` key
- `PRIEST_STALE_SEC` and `PRIEST_CRASH_STALE_SEC` were two names for one window, so `priest-decide` and `priest-shadow` could disagree about when a run reads as crashed. Unified on `crash_stale_sec`, with the old name kept as a resolving alias
- `bin/priest-send` compared `PROJECT` against the literal `"priest"`, making an explicit `--project priest` indistinguishable from the default and silently overriding it from `telemetry.json`
- `priest-config get telemetry_project` answered `priest` on a machine where the send actually used `acme`: `telemetry.json` was a file the resolver could not see. It is now part of the chain, below `config.json`, matching `priest-send`'s own order — while staying a separate file, because merging a bearer token into the file `priest-config set` writes to puts it one careless `cat` from a screen share
- `priest-policy set` **exited 1 on success** for every value except `push-and-pr`: the notice was a bare trailing conditional, so its false test became the command's exit status. A caller chaining on `&&` saw a write that had happened as a write that had not
- `--help` was consumed as the command name in `priest-policy` and exited non-zero
- `bin/priest-release` expired the version-check cache by a path resolved differently from the one `priest-check-version` reads, so a configured `version_cache` left the stale cache in place — the "reports the install as current while it is behind" failure that block exists to prevent
- `tests/send.test.sh` **silently skipped 126 assertions.** Its plugin probe checked the sibling and cache paths but not the vendored `plugins/crusher`, so on the now-normal checkout shape it printed SKIP and exited 0. The anonymisation, salt and null-survival cases were dark while the suite reported green

## [0.18.0] — 2026-08-27

### Added
- `bin/priest-send` is **anonymous by default**, at the send boundary only. `repo` and `run` leave as salted-HMAC pseudonyms (`repo-<12 hex>` / `run-<12 hex>`, salt at `~/.claude/priest/telemetry-salt`, 0600, generated once, never sent); `title` and `state_path` are dropped; `evidence.pr_url` is redacted in place. `decisions.jsonl` on disk stays identified, because a human reviewing a label needs to know which run a reading came from
- No published reading changes, and that is the property under test rather than under discussion: the pseudonyms are deterministic, so `(project, repo, run, state_sig)` still upserts and a label posted days later still lands on its own row. `tests/send.test.sh` asserts collision-freedom against the identified payload and stability across two sends — an anonymisation that broke identity would not drop a column, it would send every future label to the wrong row
- `--identified` opts out, for a dashboard on localhost. A flag rather than a setting: the anonymous path is the one you get by not thinking about it

### Changed
- Human free text is **kept** on purpose — `reason`, `human_reason`, the G7 summary, the retrospective's cause. It is the only record of *why* a human disagreed, which is the calibration signal itself (**R28**). Pseudonymised is not publishable, so there is still no default endpoint and no bundled token
- `CLAUDE.md` now states that priest's telemetry shares no route, table or page with the plugin's own run telemetry, and that the two rows for one supervised run **cannot** be joined: the plugin's payload carries no branch, and adding a field to the plugin "for the dispatcher" is the design smell this repo is built to avoid

### Fixed
- `priest_plugin_root` globbed one level too shallow for the layout a real machine has. An installed plugin lives at `<marketplaces|cache>/<marketplace>/<plugin>/<version>/`, so every candidate failed the probe while the enumerator sat at `cache/crusher-plugin/crusher/0.41.0/hooks/`, and every command needing the enumerator died on a machine with a working install. The shallow probes are kept — a flat layout is still legal and is what the existing fixtures resolve through. `PRIEST_PLUGIN_ROOT` stays a pin and not a hint, so a wrong pin is reported rather than silently overruled. Held by `tests/plugin-root.test.sh`

## [0.17.3] — 2026-08-27

### Removed
- `docs/WORKFLOW.md`, `docs/WORKFLOW-DIAGRAM.html` and `docs/WORKFLOW-VISUAL.html` — three renderings of one workflow map, each restating the phases from `DESIGN.md`, the invariants and rules from `RULES.md`, the phase status from `ROADMAP.md`, and the Q1/Q3/Q4 baselines from `USE-CASES.md`. Two of the three were referenced by nothing. A second copy of a published rate is a drift surface no test holds, which is the one thing this repo's measurement discipline cannot afford

### Fixed
- `CLAUDE.md`'s "when adding a surface class" instruction pointed at `lib/classify.jq`; the classifier has been per-adapter at `adapters/crusher/classify.jq` since it was moved out of core, and putting it back in `lib/` is the design smell the same file warns about. `docs/ROADMAP.md`'s directory tree and `docs/CONTRACT.md` §Classifier carried the same stale path
- `CLAUDE.md` described `RULES.md` as holding "R1–R26 and R41+" with "R29–R40 are not here" — R27 and R28 (the plan-gate exception rule and blind labelling) are defined there, and so are R33 and R34, which `RULES.md` itself flags at the point it jumps to R41
- `docs/HANDOFF.md` declared itself load-bearing for `handoff.jsonl` without recording that nothing writes the file: it has three readers (`priest-census`, `priest-inquest`, `priest-purge`) and no producer, so no reading it specifies has run against real data. It now states that, and names the writer that is missing
- Three references to `ACTION-POINTS.md` survived its deletion in `b886c79` — two in `docs/HANDOFF.md` §8, one in `bin/priest-census`'s own output, where it told the operator to "run Action Point 1"
- `docs/ROADMAP.md` claimed the suite was 58 tests; it is 1134 across 26 suites, so the figure is no longer stated as a number that goes stale silently

### Changed
- `README.md`'s docs table listed 4 of 20 documents and its code table 7 of 29 commands. Both now cover the set, with the read-on-demand files in their own table and each entry saying what it is for
- `CLAUDE.md` indexes the five documents reachable from nowhere else — `PIPELINE.md`, the two `LEDGER-*` files, `findings-ledger.html`, `HANDOFF.md` and `RESEARCH.md`

## [0.17.2] — 2026-08-27

### Fixed
- Phase 0 no longer reads a healthy install as a missing adapter interface: `SKILL.md` now states that its relative paths resolve against the priest install root, not the skill directory, and gives the command that resolves it
- `VERSION` now matches the release tag — v0.17.1 was tagged without bumping the file, so every install reported itself as 0.17.0

### Changed
- Re-recorded `plugins/crusher/VENDORED`'s `tree_sha` against the current fork, so `priest-contract-drift` stops gating on provenance the last three commits invalidated

## [0.17.1] — 2026-08-27

### Fixed
- Crusher now properly surfaces telemetry and image upload consent prompts when invoked through `/priest`, ensuring both features work correctly in nested skill contexts

## [0.17.0] — 2026-08-27

### Added
- Deterministic source routing for multi-source context gathering in priest core

### Changed
- Visual assets now enabled by default for visual changes (crusher plugin)
- Visual verification rules now prioritize deployed environments (prod → preview → local dev fallback)

## [0.16.0] — 2026-08-25

- Previous release
