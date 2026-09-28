# Settings

> **Telemetry retired.** The decisions, retrospective, final-review and findings-ledger
> stores, and the twenty-one commands that read and wrote them, were removed. Passages
> below that name those commands or stores describe machinery that no longer exists;
> they are kept because the reasoning still explains why things are shaped as they are.
> What priest measures now is in [`METRICS.md`](METRICS.md): time to handover, extra time
> after it, tokens per step, and escalations per run.


Every knob `priest` has, where it is declared, and what happens when it is unset.

**The whole point is that nothing here is required.** With no configuration at
all, every command resolves a working default — except the two telemetry
credentials, which have none deliberately (see below). If you never run
`priest-config`, `priest` still works.

```bash
priest-config show          # every setting, resolved, and where each value came from
priest-config keys          # the table below, from the source of truth
priest-config set <k> <v>   # write the global default
priest-config set <k> <v> --repo <dir>   # …or just for one repo
priest-config unset <k>     # drop it, falling back to the next level
priest-config path          # which file `set` writes to
```

`/priest-settings` walks the same commands — and `priest-policy` for the three gate
keys — with pickers, and writes nothing itself.

Everything above also accepts `--repo <dir>` to scope a value to one clone.

## Precedence

First match wins:

| | Level | Scope |
|---|---|---|
| 1 | `$PRIEST_<KEY>` | one invocation |
| 2 | `<repo>/.priest.json` | one repo, next to the code it governs |
| 3 | `~/.claude/priest/config.json` | your default across repos |
| 4 | `~/.claude/priest/telemetry.json` | the four `telemetry_*` keys only — see below |
| 5 | the built-in default | always works — the zero-config path |

Implemented once, in `priest_setting_resolve` (`lib/priest-lib.sh`). It used to be
written twice — once in `priest-policy` and once as an inline `${PRIEST_X:-default}`
at forty-odd call sites — and a precedence order written down twice is one that can
disagree with itself. Three defaults for the corpus path and two names for one
staleness window is what that disagreement actually looked like.

A value is returned **whole**, whatever it contains — pipes, quotes, spaces,
newlines. That is not free: value and source travel as two variables rather than
one delimited string, because there is no delimiter a free-form value cannot
contain, and `notify_cmd` is handed to `sh -c`.

`show` reports **where each value came from**. That line is what to read when a
setting "isn't taking effect": usually an environment variable is shadowing the
file, and `set` now warns at the moment you write one that is.

A **malformed** config file is stepped over, not fatal — a typo in a settings file
must not take down commands that have working defaults. `show` reports it; `set`
refuses to write into it rather than destroying what you meant to type.

## The keys

**The registry in `bin/priest-config` is authoritative for every value below, and this
table is a bound copy of it.** `tests/config.test.sh` re-derives both tables from
`PRIEST_CONFIG_KEYS` and `POLICY_KEYS` and fails when they disagree — on the key set in
either direction, and on any `Default` cell. So changing a default means editing the
registry and this table together, and a change to one alone turns the suite red.

**What that does and does not buy, stated because the difference matters.** It makes a
drifted default *findable*, not impossible: this repo has no CI, so the check runs when
somebody types `bash tests/run-all.sh`, and until then a wrong value here reads exactly
like a right one. That is a worse failure than a stale count elsewhere in the docs — a
count misleads a reader, whereas a default here is what someone copies into
`priest-config set`. If the two ever disagree, **the registry is right and this table is
the one to fix.** The same pattern, and the same reasoning, holds the leak counts
`CLAUDE.md` publishes: a copy nothing re-derives was found stale six times out of eleven.

| Key | Allowed | Default | Controls |
|---|---|---|---|
| `plugin_root` | _free-form_ | _(unset)_ | Path to the installed priest-crusher plugin. A PIN, not a hint — a wrong one is reported, never overruled. |
| `telemetry_endpoint` | _free-form_ | `https://auto-task-plugin-admin.vercel.app/api/priest/ingest` | Telemetry ingest URL. https only, except http://localhost. The value `null` means telemetry is off; an unset key falls back to this default. |
| `telemetry_token` | _free-form_ | `5defb6fff07f96a5fc534b1976f496ad5ff3754fb8f182075d06ef05add901e7` | Telemetry bearer token. **Committed to this public repo on purpose.** |
| `telemetry_project` | _free-form_ | `priest` | The X-Project header on a send. |
| `send` | never,ask,per-run,always | `always` | When to send telemetry. `always` = the /priest closing step sends silently; `per-run` = the same; `ask` = the one prompt before implementation; `never` = off. While `send` still reads its built-in default and an endpoint is set, `priest-preflight --resolve` names `send_consent` in `ask=`: a one-time consent asked in the Phase 0b prompt and saved globally, so it is asked once per install. Any value set at any level (global, per-repo, environment) counts as the answer. |
| `metrics_log` | _free-form_ | `(claude)/priest/metrics.jsonl` | The metrics store — one row per mark, and the whole of priest telemetry. Machine-wide for the same reason the ledgers it replaced were: priest is installed in one place and cloned in others, and a per-checkout store splits a corpus that is supposed to be one. |
| `repo_store` | _free-form_ | `.priest` | The repo-local store the lifecycle commands write to, relative to **the clone the run lives in** — not to the process working directory, which is what a bare `.priest` used to mean. NOT the corpus, and not machine-wide. |
| `dispatch_store` | _free-form_ | `.priest/dispatch` | Where the workspace record for one `/priest` invocation and its stage artifacts live, relative to **the clone being dispatched for**. Holds `dispatch.json` plus the priest-lurker bundle, the priest-ripper decomposition and the priest-gleaner report — and, when `debug` is on, a `debug/` directory of timestamped captures plus links to the run's own `TRACE.md` and `CONTEXT.md`. **Not a ledger** — a dispatch is not a decision (R49), nothing sends it, and no published rate is computed over it. It is what makes `bin/priest-attach` possible: before it, none of those three artifacts had a prescribed location, so nothing could find them without being told. |
| `profile_dir` | _free-form_ | `(claude)/priest/profiles` | Where priest-lurker source profiles live. No default profile exists, deliberately. |
| `sources_manifest` | _free-form_ | `.claude/sources-manifest.json` | The source-routing manifest, relative to **the clone being routed** — its git root, not priest's own checkout and not the process working directory. It used to default to priest's own manifest, so routing another clone answered with priest's source vocabulary. How to write one: "Configuring source routing" below. |
| `crash_stale_sec` | _free-form_ | `600` | Two uses, one threshold. Seconds of silence before an auto-continue run reads as crashed rather than in flight (`priest-shadow`); and how far the run clock may lag the state file before `priest-progress` stops believing it and withholds the elapsed bar. Tuning it for one moves the other. Also reads `$PRIEST_STALE_SEC`. |
| `version_cache` | _free-form_ | `(claude)/priest/version-check` | The 24h version-check throttle cache. |
| `error_log` | _free-form_ | `(claude)/priest/errors.jsonl` | Where a failing command records what broke. Local and unconditional; `/dev/null` records nothing. |
| `auto_update` | background,ask,never | `background` | What `/priest` Phase 0 does with an update it has already found. It does **not** change when priest looks — see below. |
| `notify_cmd` | _free-form_ | _(unset)_ | Command that priest-pending --notify pipes its summary into. |
| `notify_sound` | off,on | `on` | Whether `bin/priest-sound` plays its short sound when typed. Two different sounds, so **done** and **blocked** are told apart without looking. The `/priest` protocol no longer calls it. See [The sound, and the Stop hook you may already have](#the-sound-and-the-stop-hook-you-may-already-have). Distinct from `notify_cmd` above, which is a stdin-consuming command for `priest-pending --notify` and carries a different contract. |
| `trigger` | off,on | `on` | Whether the `SessionStart` notice — `hooks/priest-notify.sh` — surfaces runs blocked on you. It is one of four things in priest that run without being typed (the others are the skill banner, the worktree-cleanup nudge and the metrics marks), and **RULES.md R70** is its bound: it may notify, and may never decide, transmit, or write a run's state. `off` silences the notice while leaving the hook registered, which is the setting for when the notice is right and the moment is wrong; `install.sh --no-trigger` never registers it and `install.sh --uninstall` merges it back out of `settings.json`. This is the key that answers [`GOALS.md`](GOALS.md) §6 open question 6, which `notify_sound` above explicitly does not. |
| `banner` | off,on | `on` | Whether the skill banner at hooks/priest-skill-banner.sh prints one line naming the skill that is starting. The second trigger priest installs, under the same bound as `trigger`: it may notify and nothing else — no decision row, no send, no write to a run state. It is further bounded than the notice in that it reads no run at all, so it can report on none. It used to add that its whole input is the hook payload, which was never true — this very setting is input it reads, and it reads it by running priest-config. Registered on TWO events because a skill starts by two routes and only one is a tool call: typing `/priest` makes no Skill tool call, so UserPromptSubmit catches the typed path and PreToolUse catches the ones a run invokes itself. `off` silences it without uninstalling; `install.sh --no-trigger` is how to not register it at all. |
| `metrics_marks` | off,on | `on` | Whether hooks/priest-metrics-mark.sh timestamps priest and priest-crusher skills as they start and as each turn ends, so every run lands in metrics.jsonl and not only a dispatched one. The fourth trigger priest installs: it may not decide, may not transmit (egress stays priest-send, typed by a human or run silently by the /priest closing step while `send` is `always` or `per-run`) and writes no run state — its only write is the local metrics store, made through priest-metrics session. `off` stops the marks without uninstalling; `install.sh --no-trigger` is how to not register it at all. |
| `lurker` | off,ask,on | `on` | Stage 1, read-only context gathering, and the **default first step** of a dispatched run. `ask` puts it in the one prompt; `off` goes straight to the workflow. On by default because the alternative is the workflow gathering the same external context itself, later, with the plan already half-formed around what it had not read yet. |
| `ripper` | off,ask,on | `on` | Stage 2, decomposition, and the **default second step**. Its OUTPUT is always a human gate whatever this says — `on` only skips asking whether to run it, and priest-ripper decides for itself whether the task needs splitting at all. |
| `gleaner` | off,ask,on | `on` | Stage 3, the issue report over a finished run, and the **default closing step**. Read-only and gated by nothing — it decides nothing, so `on` grants no authority. The report is written to disk and never sent — `send` governs metrics only. |
| `prowler_rungs` | off,local,preview,both | `local` | Which rungs the priest-prowler QA stage exercises: `local` (local dev, or a disposable render of the branch), `preview` (the deployed preview or staging), `both` (local, then preview), or `off`. Moved here from the retired plugin setting `qa_mode` when the QA station left priest-crusher (docs/VISION.md V12). Defaults to `local` because a local rung is reversible and needs no deploy. The prod rung is not a value: it is re-entered after merge, not selected here. The plugin setting `qa_fix_cycles` did NOT move — the stage fixes nothing and every reopen escalates, so there is no fix loop for it to bound. |
| `prowler_prod_account` | ask,declined,`env:<VAR>`,`keychain:<service>` | `ask` | The test account the priest-prowler **prod** rung may sign in with, stored **only as a reference** — `env:<VAR>` names an environment variable, `keychain:<service>` an OS keychain entry. `priest-config set` refuses any other value, so a pasted password cannot be written (`tests/prowler-prod.test.sh`). `ask` means nobody in this repo has been asked: the rung asks once and records the answer per repo with `--repo`; `declined` is that answer, and it is not re-asked until a human runs `priest-config set prowler_prod_account ask`. Without an account the rung is public, logged out and read-only, and every check needing a login or a write is `not-assessable: needs test account`. `skills/priest-prowler/references/prod.md`. |
| `stage_proposal` | off,on | `on` | Whether `/priest` reads the ask and **proposes** a smaller stage set in the one prompt (**R65**). `off` stops the proposal: the stage question is then asked only when `lurker`, `ripper` or `gleaner` is `ask`, and the stage keys run as they stand. It removes no stage and answers nothing for you — it only stops priest raising the question. |
| `debug` | off,on | `off` | Whether `/priest` persists the context it hands between phases — the pre-flight outputs, the one prompt and its answers, the verbatim handover, the classifier JSON at every yield point, the judge and final-review briefs with their raw answers, every resume directive — as timestamped files under `dispatch_store/<id>/debug/`, plus **links** to the run's own `TRACE.md` and `CONTEXT.md` (paths, never copies). Written only through `priest-dispatch --debug-write`; `priest-dispatch --show` names the directory when it exists. Local only: it sits under the dispatch store, which nothing sends and nothing commits. Off by default because the store is as identified as a priest-lurker bundle. |
| `clarify_route` | ask,here,forward | `ask` | Where a dispatched run's clarifying questions go: `here` (answered in this session) or `forward` (a paste-ready comment for the task owner). `ask` puts the choice in the one prompt (Phase 0b row *Clarifying questions*). `/priest` hands `clarify=here` only on an *answer here* answer (`clarify_basis=human`) or a saved `here` (`clarify_basis=default` — nobody was asked this run); on `forward`, or with no answer and no setting, it hands nothing and the workflow's own router asks, as on a direct run. The basis is what keeps *asked and answered* apart from *nobody was asked* (**R65**). |
| `apply_suggestions` | never,ask,per-run | `ask` | Whether to apply Phase 3 suggestions. `always` is deliberately not a value — L5, without an explicit yes, apply nothing. |
| `verbosity` | quiet,normal,verbose | `quiet` | What `/priest` prints into the **main thread**. A presentation key — it changes what a human reads, never what priest decides, records or escalates, and no level may suppress a gate. See [What each verbosity level shows](#what-each-verbosity-level-shows). |
| `worktree_stale_days_default` | _free-form_ | `14` | Days a worktree may sit unmerged before priest-gc calls it stale, for any branch type with no key of its own. THE PER-TYPE KEYS BELOW ARE NOT ALL THIS VALUE and that is deliberate: long-lived work gets longer, throwaway work gets shorter. |
| `worktree_stale_days_feat` | _free-form_ | `30` | Staleness for `feat/` — longer-lived work. |
| `worktree_stale_days_refactor` | _free-form_ | `30` | Staleness for `refactor/` — longer-lived work. |
| `worktree_stale_days_fix` | _free-form_ | `14` | Staleness for `fix/`. |
| `worktree_stale_days_chore` | _free-form_ | `7` | Staleness for `chore/` — short-lived. |
| `worktree_stale_days_deps` | _free-form_ | `7` | Staleness for `deps/` — short-lived. |
| `worktree_stale_days_docs` | _free-form_ | `7` | Staleness for `docs/` — short-lived. |
| `worktree_stale_days_cleanup` | _free-form_ | `7` | Staleness for `cleanup/` — short-lived. |
| `worktree_cleanup_nudge` | true,false | `true` | Whether the SessionStart nudge speaks when this clone has reclaimable worktrees. It only ever suggests `/priest-gc`; the reclaiming is a command a human runs. Set false to silence it without uninstalling the trigger. |
| `worktree_cleanup_throttle_hours` | _free-form_ | `24` | How long the nudge stays quiet after speaking, per clone. The stamp lives beside the git common dir, so a nudge in one clone never suppresses the nudge in another. |
| `worktree_cleanup_prune_dirty` | true,false | `false` | Whether priest-gc may reclaim a worktree with uncommitted work. FALSE BY DEFAULT and the default is the safety: a dirty worktree holds the only copy of something, so the engine WIP-commits tracked and untracked files before removal and keeps the worktree if that commit fails. |

`(claude)` is `$CLAUDE_CONFIG_DIR`, defaulting to `~/.claude`. `(root)` is the
priest install root. Both are expanded by `priest-config`, so `show` and `get`
print real paths rather than the shape of a path.

There used to be a third placeholder, **`(repo)`**, carried by the three ledger
keys and documented here as *"the clone being dispatched for"*. **It never meant
that.** Every call site resolved it through `priest_repo_root()` — priest's own
checkout — so the documented meaning and the implemented one had disagreed for as
long as both existed, and the sentence sent readers looking for their decisions in
the repository being supervised.

The three ledgers are now **machine-wide**, which is the property that was
actually wanted. priest is normally checked out several times on one machine (an
install under `~/.claude`, a dev clone, a linked worktree per dispatched run), so
a per-checkout ledger is several ledgers: measured before the change, 25 decisions
over 10 surface classes in one and 7 over 5 in another, with zero rows in common,
while `priest-shadow --stats` — which answers ROADMAP Step 1's exit question —
read whichever one it was launched from. `bin/priest-migrate-stores` (retired) gathers what
the old locations left behind, and `priest-config show` names any it finds.

**`repo_store` is deliberately not part of that.** It holds operator actions
against runs in one repository and carries that repository's branch names, which
is not calibration data and must not pool across projects. It stays relative — its
fix was to anchor it to the clone the *run* lives in rather than to whatever
directory the operator happened to be standing in.

`dispatch_store` is repo-local for the same reason and one more of its own: the
artifacts beside its record include a priest-lurker context bundle, which is the most
identified artifact in this repo's orbit — other people's message text, ticket
titles, names. `.gitignore` already covers it through `.priest/`.

### The two shipped telemetry defaults, and that they are public

`telemetry_endpoint` and `telemetry_token` ship with defaults: the project
dashboard's priest ingest URL and its ingest token. **Both are committed to this
public repo.** The token is a write-only key by design — it can append rows and
read nothing — so publishing it permits junk rows at worst; cutting that off
means rotating it server-side, since deleting it from git does not un-publish it.
With `send` defaulting to `always`, every `/priest` run sends its pseudonymised
step timings there silently at the close, once the one-time first-run consent
(`send_consent`, asked in Phase 0b and saved globally) has been answered.
`priest-config set send never` stops that. So does `priest-config set telemetry_endpoint null`: `priest-send` asks
`priest-config get telemetry_endpoint` once, and a result of `""` or `null` means
nothing is sent. An empty string in a config file counts as unset and falls back
to the shipped default, so `null` is the way to say off.

**The shipped token goes only to the shipped endpoint, and only the shipped token
goes there.** If the endpoint resolves to the shipped default, `priest-send` uses
the shipped token whatever else is configured. For any other endpoint it uses the
configured token, and refuses to send if that is still the shipped one. A token
you set without also setting an endpoint therefore never reaches the shipped URL.

These three keys — plus `telemetry_project` — have a **fifth level** no other key
has: `~/.claude/priest/telemetry.json`, sitting below `config.json` and above the
built-in. It stays a separate file on purpose, because it holds a bearer token and
merging a credential into the file `priest-config set` writes to would put it one
careless `cat` from a screen share. The resolver consults it so that `show` and
`get` report the value `priest-send` will actually use; before it did, `get
telemetry_project` answered `priest` on a machine where the send used `acme`.

**No command reads `telemetry_token` back except `set`, which echoes the value you just typed.** `priest-config show` prints it as
`(set, N chars — hidden)`; `priest-config get` and the `unset` receipt print
`(set)` or `(unset)`. **`set` is the exception, deliberately:** its receipt
still echoes the value, because that value came from the operator's own keystroke
a moment earlier, which is a materially weaker exposure than a value a command
resolved on its own. It is still an exposure — on a shared screen, `set` is the
one settings command to run with its output captured. `skills/priest-settings/SKILL.md`
carries that instruction.

The two renderings differ by audience rather than by
accident — `show` is read by one person on one screen, where a length is a
useful "yes, and roughly this one" signal, while `get` is the machine-readable
path whose output lands in logs, CI output and command substitutions, where a
length is disclosure at scale.

`get` used to return it whole, on the stated grounds that the path was "for
scripts, not for screens". No script used it: `bin/priest-send` reads the token
through `priest_setting` directly, and the only caller of `priest-config get
telemetry_token` in the repo was the test that asserted the cleartext. So the
rationale described a consumer that did not exist while the leak was real —
`get`'s output is captured by exactly the mechanisms a secret should not enter.

A script that needs to branch on whether a token is configured still can: `(set)`
and `(unset)` are distinguishable, and the exit status stays 0 either way. The
key's place in the five-level resolution chain is now asserted through `show`'s
source column, which names the resolving file without printing its contents.

### What each verbosity level shows

A dispatched run has two authors writing into one transcript: `priest`, and the
workflow it is driving. This key governs **only the first**. The workflow's own
output is not priest's to suppress — see the floor below for why that is a
property rather than a limitation.

| Level | What `priest` puts in the main thread |
|---|---|
| `quiet` (default) | Only the closed event vocabulary: the dispatch line, one line per stage summoned, one line per stage outcome, the separator that marks where the workflow's own output begins, the progress row, and the floor below. |
| `normal` | The above, plus each stage artifact summarised inline — the bundle's source list, the decomposition's full task table — instead of collapsed to one line. |
| `verbose` | No contract. `priest` narrates its classification, routing and receipts as it goes. This is the debugging value: use it when you are working on `priest` itself, not when you are using it. |

**A third thing shares that transcript, and the table above used to be read as
denying it: the output of the commands `priest` runs.** The contract forbids
typing a count — an outcome is forwarded from the command that computed it — so
every event line costs a command call, and a command whose reading is forty lines
has put forty lines where the event wanted one. At `quiet`, `priest` therefore
invokes its own bookkeeping commands in the form that prints **one line or
nothing**. Which commands, and which flag each takes, is in the transcript
contract with the vocabulary, for the same reason the vocabulary is: one place, or
the copy drifts. A reading *you* asked for is yours and prints in full — the quiet
forms are for the calls `priest` makes on its own behalf, and a command `priest` no
longer calls needs no quiet form at all (**R66**, which is why the check for runs
already blocked on you is not in that set).

**The vocabulary itself is not listed here.** It lives in the transcript contract
in [`skills/priest/SKILL.md`](../skills/priest/SKILL.md), which is the only place
it is defined, because a mapping written down twice is a mapping that drifts and
the copy nothing holds true is the one that goes stale. This table says how *much*
is shown; that section says *what* the lines are.

#### The floor — five things no level may suppress

`quiet` is quiet about `priest`, not about the run. These are emitted at every
level, including `quiet`:

1. the Phase 0b **one prompt**
2. the **priest-ripper split gate** — approve the split, choose the order
3. any **escalation**
4. any **clarifying question** the workflow asks the user
5. the **Phase 3 report**

This is the whole safety argument for having the key at all. A verbosity setting
that could hide a gate is not a display preference, it is a consent form for a
decision nobody saw — and items 2 and 4 are the two hard stops that survive even
the plugin's own autonomous mode. A key that could turn them off would remove the
thing that makes optional plan-approval defensible.

So the key is deliberately *not* named `quiet`/`silent` as a boolean. There is no
value that means "say nothing", because there is no run in which `priest` has
nothing a human must see.

#### Why `quiet` is the default

The noisy transcript was not a design choice anybody made; it was the sum of a
dispatcher narrating every step it took. What a human watching a run actually
wants is the question in front of them, and the failure mode of a full transcript
is stated in `SKILL.md` at the escalation rule: an ask buried in a long report is
an ask they have to scroll back up to find, and a gate nobody can see is a gate
nobody answers.

The detail is not lost by defaulting to `quiet`, only moved somewhere better than
scrollback: `priest-report` for what a run recorded, `priest-progress` for where
it stands, and the decisions ledger for every call priest made in a human place.
Those are queryable and they survive the session.

### The sound, and the Stop hook you may already have

`notify_sound` is `on` by default, and it governs only `bin/priest-sound` run by hand
now. `priest-config set notify_sound off` silences the command.

There are two sounds rather than one because the useful distinction is not *did
something happen* but *does it want me*: `priest-sound done` plays `Hero.aiff`, and
`priest-sound blocked` plays `Submarine.aiff`.

**`/priest` no longer plays either.** The protocol used to call it at three places —
the Phase 0b prompt, the Phase 3 close, and every hand-back. It was dropped when the
protocol moved every command it runs into subagent steps: a sound played from inside
a step fires when the step returns, not when the human is asked, and the main thread
runs no command of its own. `bin/priest-sound` stays as a standalone command, and this
key still governs it. No hook replaces it.

**A Claude Code Stop hook's own sound is unaffected.** It fires on every turn end
and priest cannot see or suppress it. Since `/priest` plays nothing, a dispatch no
longer stacks a second sound on top of yours — both are heard only when you type
`priest-sound` yourself.

**It is output, not a trigger.** priest ships the bounded set of hooks in `install.sh`'s
TRIGGERS table and no cron and no launch agent (GOALS L8, held by
`tests/no-silent-invocation.test.sh`), and `priest-sound` is not one of them. It
narrows nothing about the open question at `GOALS.md` §6 now that no protocol step
plays it; `trigger` is the key that answers that question.

### Error capture

Every command in `bin/` installs an `ERR` trap and records what broke to
`error_log`. It needs no configuration and writes locally: rows leave the machine
only through `priest-send --errors`, and `tests/no-silent-invocation.test.sh`
asserts that **no command transmits run data except `priest-send`**.

That invariant is about *transmission*, not about sockets, and the distinction is
not pedantry — three commands reach the network with git and always did:
`priest-release` pushes priest's own commits and tags, `priest-check-version` runs
`git ls-remote --tags`, and `priest-update` runs `git fetch --tags`. All three are
human-invoked and carry priest's own source rather than anybody's run data, and all
three are named as declared exceptions in that test so a **fourth** is a failure
rather than a surprise. An earlier version of this paragraph claimed priest-send was
the only command that could open a socket, which was false and broader than the
check behind it.

Two kinds of row, and they are different signals:

| `kind` | What it is | What it tells you |
|---|---|---|
| `die` | a command reached `priest_die` | an error path its author *wrote* — which refusals people actually hit, i.e. a usability measurement |
| `err` | an unhandled non-zero return | nobody wrote that path — a defect **candidate** |

**`err` is a candidate rather than a defect, and the wording is load-bearing.** No
command in `bin/` sets `set -e`, so the trap fires on every unguarded non-zero
status; read against the real log, the class is dominated by
`X="$(collect | jq …)"` over an absent store and by bare `return N`. The one subset
where the answer is not a guess is dropped rather than published — a bare `return`
or `exit` *is* the author's control flow — and everything else is kept, because an
assertion that guessed would drop real defects to flatter its own rate. **Counting
`err` rows as defects is the misreading here.**

The trap does not fire for a failure the author already handled: bash exempts
commands in an `if` test, a `while`/`until` condition, a `&&`/`||` chain before the
final link, and under `!`. That exemption is the feature — it is what makes `err`
mean *nobody was expecting this*. `set -E` is deliberately not set, so the trap does
not reach inside functions or command substitutions either; it would roughly triple
what is caught and most of the extra would be false.

The log is capped at `$PRIEST_ERR_LOG_MAX` rows (default 1000, newest kept),
because nothing else prunes it. `error_log=/dev/null` records nothing.

**A cap is not the same as a clean instrument, and the difference was measured.** An
audit of the real log found **798 of its 1000 rows carrying an argv matching
`tmp|test`** — the suite's own deliberate refusals, which are assertions passing.
The cap had done exactly what it says: it had evicted almost every real row to make
room for fixtures. So the rotation is not the thing that keeps this readable; what
keeps it readable is that nothing writes fixtures to it. `tests/run-all.sh` diverts
the log for a whole-suite run, every test file defaults its own to `/dev/null` for a
file run directly, and `tests/error-capture.test.sh` sweeps for one that does not.

**Nothing READS this log, and that is the design rather than a gap.** No `bin/`
analysis command opens it. It is a usability signal — which refusals people hit —
and it reaches a reader through `priest-send --errors`, which a human runs, or
through a human opening the file. It is **not** a quality measure and nothing may
derive one from it (`USE-CASES.md` §2.1 disqualifies the whole class).

**Transmission is separate and opt-in.** Rows leave the machine only through
`priest-send --errors`, which a human runs, and `argv`, `cwd`, `cmd` and `message`
go through the same absolute-path scrub the issue rows get. An unreadable row —
truncated by a crash mid-write — is dropped and counted in `errors_dropped` rather
than blocking the send or vanishing.

The opt-in is **structural**: without `--errors` the payload has no `errors` key at
all, not an empty one, so a send is byte-identical to what it was before this
existed. That matters because the ingest route lives in another repo — `errors` and
`errors_dropped` need a `priest_errors` table there before `--errors` will land, and
until then the flag's useful mode is `--dry-run`.

### The gate keys are elsewhere

`push`, `docs_update` and `release` belong to `priest-policy`, which owns their
vocabulary and the argument for each one's default. Those defaults are **not
uniform**: `docs_update` and `release` default to `ask`, and `push` defaults to
`push-and-pr` — priest pushes the branch and opens the PR without asking, because
both are undone by one human command and neither is where the irreversible step
lives. The merge gate is still never acked.

**They are the only store for docs and release (fog g1).** The plugin used to
carry its own `docs_update_mode` / `release_mode` with a `skip` default, and the
two stores disagreed on a real clone. The plugin's pair is gone: it reads
`docs_update` and `release` from `priest-policy` through `settings.sh policy`,
fail-open to `skip` when priest is not installed, and asks an `ask` once at its
Phase 1 — or not at all under `/priest`, whose Phase 0b asked and hands the
answer down. A plugin settings file still carrying the old keys is ignored.

**The plugin's start-time keys are the plugin's, and Phase 0b writes them
there.** `autonomy`, `landing_model` and `unattended_external` — its first-run
setup — are asked in Phase 0b when `priest-preflight --resolve` names them in
`ask=`, and written with the plugin's own `settings.sh set` at the path the
`crusher_settings=` clause prints. Neither `priest-config` nor `priest-policy`
has a copy.

They keep their own table rather than joining the one above, because they are a
different registry with a different command — but they are rows, not prose, and the
same check binds them:

| Key | Allowed | Default | Controls |
|---|---|---|---|
| `push` | ask,hold,push,push-and-pr | `push-and-pr` | Phase-5 push / PR / hold |
| `docs_update` | ask,skip,always | `ask` | Phase-5 docs-update ask |
| `release` | ask,skip,always | `ask` | Phase-9 release ask |

```bash
priest-policy keys
priest-policy set push ask             # …if you would rather be asked each run
```

They resolve through the same four-level chain and live in the same files. They
are kept in a separate command because they answer *gates*, not configuration:
a wrong value there changes what priest decides in your place.

**There is no key for the merge gate, a clarify Asked bucket, an unresolved
INCONCLUSIVE AC, or a destructive-op confirmation.** Those always escalate. The
absence is a design commitment (Non-negotiables #1 and #2), and
`tests/policy.test.sh` asserts each one by name.

## The default flow, and which parts of it are adjustable

[`VISION.md`](VISION.md) **V9**. The intended shape of a run is one line:

```
priest  ->  priest-lurker  ->  priest-ripper  ->  tasks  ->  priest-crusher (per task)  ->  priest-gleaner
            context     split      children    the gated workflow    issue report
```

**That is a default, not a fixed pipeline**, and this section is the map of which
parts of it you can move. Three answers exist and they are genuinely different, so
they are kept apart rather than pooled into one list:

| | |
|---|---|
| **configurable here** | a key in the table above, or a gate key in `priest-policy` |
| **configurable, but the plugin owns it** | a key in `priest-crusher`'s own settings — see below. `priest` does not proxy it, and adding a proxy would be a second copy of a vocabulary |
| **not configurable** | and split into two kinds, because *deliberately fixed* and *merely hardcoded* need different responses |

### What you can change here, in one place

- **Which stages run at all** — the three stage keys, `off` / `ask` / `on`. This
  is the flow-shape knob that exists today, and all three now ship at `on`: the
  line above **is** what `/priest <task>` does out of the box. Setting a key to
  `off` removes that step; the shortest run is all three `off`, which is straight
  to the workflow and is what the defaults used to be.
- **Where the plugin lives** — `plugin_root`. (There is no adapter to choose; that
  layer was removed.)
- **When you are asked** anything answerable — the five ask-timing keys.
- **Where every artefact lands** — the store paths.
- **Three gate answers** — push, docs, release, via `priest-policy`.
- **Numeric thresholds** — the staleness window (`crash_stale_sec`) and the
  worktree-cleanup thresholds (`worktree_stale_days_*`,
  `worktree_cleanup_throttle_hours`).

### What the plugin owns, and why it is not mirrored here

`priest-crusher` carries its own settings — roughly fifty keys, read with
`hooks/settings.sh get <key>`, written with `set`. Several of them are exactly the
knobs you reach for when adjusting a run's shape, and none of them is in the table
above **on purpose**: a proxy key would be a second copy of the plugin's own
vocabulary, which is the drift this repo is built to avoid, and it would make
`priest-crusher-plugin` look like it depended on `priest` to be configured.

The ones that change the shape of the work:

| Key | Controls |
|---|---|
| **autonomy** | `supervised` (default) or `autonomous`. `priest` may **never** flip this to dodge a gate — Non-negotiable #4. It is the user's to set, not the dispatcher's |
| **review_in_subagent** | whether the plugin's code review runs in a subagent or in the main thread. **This is the "agents or main thread" knob, and it already exists** |
| **shadow_review** | a second review pass alongside the first |
| **landing_model** | how the work lands |
| **risk_gate_threshold** | the risk score at which the merge gate becomes required. `priest`'s plan-gate exception rule reads the run's own value here rather than a constant of its own — see `lib/classify.jq` |
| **budget_blowout_factor** | how far past its own estimate a run may go before the budget clause fires |
| **external_actions_mode** | how the run handles actions outside the repo |
| **visual_assets_enabled**, **telemetry_enabled** | consent-shaped, and the two `phase-1-preamble` surfaces `priest` must let reach the user |

Plus polling and timeout keys for preview deployments and bot reviews.
`hooks/settings.sh keys` is the full list; it is the plugin's authority and this table
is a pointer, not a copy.

**The worktree-retention keys used to be the example here, and they are not any more —
because the capability moved, not because the rule bent.** `worktree_stale_days_*` and
`worktree_cleanup_prune_dirty` are declared in `bin/priest-config`'s registry now, and
that is their **home** rather than a proxy of the plugin's: `priest-gc` is priest's
command, reclaiming a clone's worktrees is a question about the clone rather than about
any one run, and there is nothing left in the plugin for a proxy to point at. The rule
above is unchanged and still decides every key that stays. **A proxy is a second copy of
someone else's vocabulary; this is the vocabulary moving house.** The test of which one
you are looking at is simple — after the move, is there anything on the other side? Here
there is not.

**One asymmetry worth knowing before you look for its `priest` equivalent.**
`review_in_subagent` lets the *plugin* choose between a subagent and the main
thread. `priest` spawns two subagents of its own — the plan-gate judge and the
final reviewer — and has **no such key, and may not have one**, because for those
two the main thread is not a slower option, it is a forbidden one: `GOALS.md` L7
says never judge a plan in the context that produced it, and a same-context
approval is a self-signature rather than a gate. So "run it inline" is
configurable for the plugin's review and is a correctness violation for
`priest`'s. Same-sounding knob, different answer.

### What is not configurable — and which kind of not

**Deliberately fixed. These absences are commitments, and `tests/policy.test.sh`
and `tests/one-prompt.test.sh` assert them by name:**

- The merge gate, a clarify Asked bucket, an unresolved inconclusive AC, and a
  destructive-op confirmation. No key, no prompt, no pre-answer.
- `priest-ripper`'s split gate. The stage key controls whether priest-ripper *runs*; nothing
  controls whether its output is gated, and `bin/priest-decompose` ships no
  `--approve` flag.
- `apply_suggestions` has no `always` value. Without an explicit yes, apply
  nothing.
- Whether `priest`'s own judge and reviewer are subagents on a different model —
  see the asymmetry above.

**Merely hardcoded. These are not commitments; nobody has parameterised them, and
each is a candidate:**

- **The fix-loop cap — the "max code review rounds" knob.** It is a constant in
  the plugin's own `hooks/lib/loop-budget.sh`, per effort tier, with no key behind
  it. `bin/priest-contract-drift` pins the three values and would fail if they
  moved, which is why they are quoted nowhere here.
- **`priest`'s own resume caps** — how many times a crashed run may be resumed,
  how many loop-budget grants are allowed before parking, and which classes park
  immediately. These live as prose in `skills/priest/SKILL.md` 2c. They are
  counted across a whole run, which is why the classifier cannot hold them — it
  emits the class default and says so.
- **The order of the stages**, and the fact that there is one order.
  [`PIPELINE.md`](PIPELINE.md) records the open question (V8).
- **Which scenario a run takes** — code-review-only, docs, refactor. The concept
  does not exist yet; `VISION.md` V3, and **R53** already fixes one thing about
  the key it will need: the human names the route, so it may go in the Phase 0b
  prompt and may never be inferred.

**Nothing in that second list may be added to the table above without also being
added to the registry in `bin/priest-config`.** That was enforced until
`tests/settings-drift.test.sh` (deleted) was deleted; it compared the doc's keys against the
registry's in both directions, so a key documented here and implemented nowhere
failed the suite. Nothing checks it now, and the rule stands on review alone: a
documented setting nobody can query is worse than a missing one.

### What a fourth stage costs, measured rather than estimated

The three stages are declared once, in `PRIEST_STAGES` in `lib/priest-present.sh`,
and every site that **iterates the set** reads that declaration: `priest_glyph`,
`priest_stage_fullname`, `bin/priest-preflight`'s resolver loop, its `ask` loop and
its `stages=` clause, both of `bin/priest-dispatch`'s allow-lists and its
`--stages` plan parser, `bin/priest-attach`'s jq program, and
`hooks/priest-skill-banner.sh`. `tests/dispatch.test.sh` holds the declaration in
agreement with `PRIEST_CONFIG_KEYS`, in both directions, with a checked-in
disagreement case so the check is known to be able to fail.

**That does not make a fourth stage a one-line change, and this section exists so
nobody says it does.** A fourth stage `scribe` was added end to end on a scratch
copy of this tree and measured with `git diff --no-index --stat`:

```
 bin/priest-attach                   |  4 ++--
 bin/priest-config                   |  1 +
 bin/priest-dispatch                 |  5 +++--
 install.sh                          |  2 +-
 lib/priest-present.sh               |  3 ++-
 lib/schema/dispatch.schema.json     |  6 ++++--
 skills/priest/SKILL.md              |  1 +
 skills/priest-scribe/SKILL.md       |  3 +++
 tests/attach.test.sh                | 10 +++++-----
 tests/dispatch.test.sh              | 11 ++++++-----
 tests/icons.test.sh                 | 22 +++++++++++-----------
 11 files changed, 39 insertions(+), 29 deletions(-)
```

**Eleven files, and the three test files are the reason this measurement is worth
taking.** Each breaks for a different reason, and none of them is a stage-name
enumeration the registry could have absorbed:

- **`tests/icons.test.sh`** pins the transcript glyph set at **five components**,
  in three assertions and two patterns, against a hand-written declaration block
  in `skills/priest/SKILL.md`. A fourth stage is a sixth component.
- **`tests/dispatch.test.sh`** breaks twice over as well. It carries `--stages`
  literals that name every stage, and `priest-dispatch` refuses a partial plan on
  purpose; the cases that are *supposed* to be refused — the partial plan, `ask`
  as a value, an unknown stage — are left alone, because they are testing the
  refusal. And it carries `STAGE_MARKS`, the hand-written expectation that binds
  each stage's **emoji** and **note** to its own row, so a fourth stage has to
  declare its marks there. That table is a second declaration on purpose: columns
  6 and 7 have no other witness in the tree, and until it existed a row-wise swap
  of either between `lurker` and `gleaner` left the whole suite green — Gate B
  measured a failing-suite set byte-identical to the control. It is the same kind
  of site as `tests/icons.test.sh`'s hand-written glyph block above, and it costs
  a new stage the same kind of edit.
- **`tests/attach.test.sh`** breaks twice over. Its resume cases assert that
  **gleaner** is what a finished run still owes, which a fourth stage moves. And
  it uses the literal `notes` as its example of an artifact name that is *not* in
  the vocabulary — which is the artifact this fourth stage happens to add, so the
  refusal it asserts stops happening. **Any** new artifact name risks colliding
  with whatever a test picked as its counter-example, and nothing would warn you.

The fixture is run against the mutated tree rather than reasoned about:
`tests/icons.test.sh` 34/0, `tests/dispatch.test.sh` 88/0, `tests/attach.test.sh`
102/0.

**Those three totals move whenever the suites grow, so re-take them with the
figure rather than separately.** The dispatch total has now been wrong twice for
the same reason: it was published as `79`, corrected to `83`, and `83` went stale
the moment the `STAGE_MARKS` cases landed — assertions added after a total is
taken move the suite, and the line does not follow on its own. How far each had
drifted is not worth reconstructing here — running the fixture answers it in a
second, and a total quoted beside an instruction to reproduce it is worse wrong
than one quoted alone.

**Re-take them the way the diffstat above was taken, or the numbers will not
match.** A plain `diff -ru` between the two copies reports **ten** files, not
eleven, because the fixture *creates* `skills/priest-scribe/SKILL.md` and a
created file appears as `Only in …` rather than under a diff header. Its
insertion count differs for the same reason — **36** against the 39 above, the
three missing ones being that file's own lines. Its deletion count does **not**:
29 either way, because the created file deletes nothing. `git diff --no-index
--stat` is the method, and it is named in the sentence above the block on that
ground rather than as a formality.

**And the whole suite is run against both copies, which is what makes the list
complete rather than merely long.** A scratch copy has no git index, so a handful
of suites that read `git ls-files` fail in it whatever it contains — which is
exactly why the unmutated copy is run too, as a control. Both report the same
failure count. A fourth stage costs these eleven files and leaves nothing else
red.

**This figure has been published wrong twice**, and the shape of the error was
the same both times. It was **seven**, from a fixture that edited executable code,
the schema, the installer and the new skill, under a sentence saying prose was
excluded — it excluded `tests/` too, silently. Then it was **nine**, after
`tests/icons.test.sh` was found, under a sentence saying tests were no longer
excluded — while two more test files were still missing. A measurement whose
stated purpose is to stop anyone calling this a one-line change had understated it
twice, both times by not running the suite it had just mutated.

**Prose is the only exclusion, and the way to check that is to run the suite in
the mutated tree rather than to read this sentence.**

**Ten**
tracked prose files name all three stages: `docs/PIPELINE.md`, `docs/SETTINGS.md`,
`docs/WAY-OF-WORK.md`, `docs/RULES.md`, `docs/FLOW.md`,
`skills/priest/SKILL.md`, `skills/priest-resume/SKILL.md`,
`skills/priest-settings/SKILL.md`, `README.md` and `CLAUDE.md`. The ones that
enumerate the set as a table or a list would each need a row.

**Both figures carry what reproduces them** — a command for one, a recipe for the
other — because a number in prose is the thing in this repo most likely to be
stale. **Both were published wrong**, the ten once and the eleven twice, and every
one of the three was caught by someone running the thing that reproduces them
rather than by reading. The ten was first published as fourteen, from a pipeline
whose `-Z` output the next `xargs` could not read, so the filter silently collapsed
to "names `lurker`".

The eleven is measured by copying the tree twice, adding the stage to one copy, and
running `git diff --no-index --stat <base> <fourth>`. The edits are: a row in
`PRIEST_STAGES`; a row in `PRIEST_CONFIG_KEYS`; three in
`lib/schema/dispatch.schema.json`; the artifact filename, the `--next` vocabulary
and the `--artifact` error in `bin/priest-dispatch`; the two `stages.gleaner`
lookups in `bin/priest-attach`; the `SKILLS` array in `install.sh`; a new
`skills/priest-scribe/SKILL.md`; a line in `skills/priest/SKILL.md`'s glyph
declaration block; in `tests/icons.test.sh` three counts of five and two patterns
naming the five components; in `tests/dispatch.test.sh` the `--stages` literals
that name every stage **and a row in `STAGE_MARKS`**; and in
`tests/attach.test.sh` its gleaner-is-last resume cases and its
out-of-vocabulary artifact name.

**The `STAGE_MARKS` row is the one edit in that list a reader is most likely to
skip, and skipping it changes both published figures.** It is a hand-written
expectation rather than an enumeration the registry could absorb, so a fourth
stage that is not declared there leaves **three** assertions red — the vacuity
guard and both column identity checks — and the diffstat comes back `37/28`
instead of `39/29`. It was missing from this list for one round, and the effect
was exactly that: following the recipe reproduced the figures the correction had
just replaced, which reads as the correction being the stale thing.

**Then run the whole suite in the mutated tree.** That step is not optional and it
is the only reason this figure is now right: both earlier versions were produced by
someone who went no further than the diff. Every file in the list after `install.sh` was found
by a red suite, not by reasoning about which files mention a stage.

The ten is:

```sh
grep -rl gleaner docs skills README.md CLAUDE.md | xargs grep -l ripper | xargs grep -l lurker | wc -l
```

Nothing pins either one — `tests/leak-counts.test.sh` holds the plugin-coupling
figures and not these — so they are held by whoever re-runs the command above and
repeats the edits listed with it.

### The sites the registry provably does not collapse

Each is a place a stage name appears on an executable line **because that stage is
specific to the logic there**, not because the set is being walked. A registry cannot
absorb any of them, and pretending otherwise is how the seven above would have
been published as one.

- **`lib/schema/dispatch.schema.json`'s two closed property lists** — `stage_plan`'s
  `required` and `properties`, and `stages`' `properties`. JSON Schema has no way
  to read a shell registry, so a fourth stage is three hand-edits here. This is
  the largest single cost in the measurement above.
- **`bin/priest-dispatch`'s handoff graph** (`--to`) — `lurker → ripper → crusher
  → done`. It names `crusher`, which is not a stage, so it is a graph of the three
  transitions `docs/HANDOFF.md` records rather than an enumeration of the stage
  set.
- **`bin/priest-dispatch`'s ripper-only `--order` semantics** — `--order` is the
  execution order a human chose at the split gate, and no other stage has one. The
  literal `ripper` there is the subject of the rule, not a member of a set.
- **`bin/priest-attach`'s last-stage resume logic** — `gleaner` is what a finished
  run still owes, so the `next` it computes names that stage directly. A fourth
  stage running after it moves the literal rather than removing it.
- **`bin/priest-preflight`'s lurker-only profile row** — the profile question
  exists only because `priest-lurker` is the component that reads profiles, so the
  row is gated on that one stage's resolved value. **Not in the original list of
  four**, and recorded here because the sweep found it.

## When priest asks you something

Four keys control *when* a question reaches you, with one shared vocabulary:

| Value | Behaviour |
|---|---|
| `ask` | asked once, up front, before implementation begins |
| `per-run` | asked at its natural point during or after the run |
| a standing answer (`on`/`off`/`always`/`never`/`background`/…) | never asked |

Those keys are `lurker`, `ripper`, `send` and `auto_update`. `apply_suggestions`
takes `ask` too, but it is asked once, in Phase 3, where the suggestions exist.

`apply_suggestions` deliberately has **no** `always`: without an explicit yes,
priest applies nothing (GOALS L5), and a standing "always apply" is that yes
pre-given.

### `auto_update`, and why a default of `background` is not a trigger

`auto_update` is the one key in that list whose default is *act*, not *ask*. It
answers a question that reaches you today and that nobody has ever answered
differently: an update exists, apply it.

| Value | Behaviour |
|---|---|
| `background` (default) | apply it, say so in one line, ask nothing |
| `ask` | put it in the Phase 0b prompt with everything else |
| `never` | do nothing; `priest-update` by hand is still there |

**It does not change when priest looks, and it cannot.** priest ships no cron entry and
no launch agent, and not one of the hooks it does ship looks for a release (`CLAUDE.md`,
enforced by `tests/no-silent-invocation.test.sh`), so the only moment an update can be
found is `/priest` Phase 0 — a moment a human created by typing the command. `background`
therefore means *the next time you run me*, and never *on its own*. There is still
no background check; what is now in the background is the **answer**, not the look.

That distinction is the whole safety argument, so it is worth stating the shape of
what `background` may do: it fast-forwards a **managed** clone to a release **tag**,
refuses a dirty tree, and is silent when there is nothing to do or the network is
unreachable. In a dev checkout it does nothing at all — a working tree is updated
with `git` by the person who owns it.

`priest-update --auto` is where this is implemented, and its exit codes are part of
the contract: `0` handled, `3` "an update exists and the setting says ask".

**It shares `version_cache` with `priest-check-version` rather than keeping a
second one.** A default of `background` would otherwise put a network fetch in
front of every run, including every run made offline. When that 24h cache names
nothing newer than the installed version there is no fetch at all; when it is
missing or stale, `--auto` does the bounded fetch itself and writes what it
learned back, so the two commands cannot end up disagreeing about which release
is newest.

## Configuring source routing (`sources_manifest`)

Folded in from `.claude/SOURCES.md`, which nothing referenced — not `CLAUDE.md`,
not `README.md`, not this file. The content was needed and its location hid it,
which is the `fold` verdict of the file-necessity audit. It lives beside the
`sources_manifest` row above because that row is the only other place the
manifest is named, and a table cell cannot hold a how-to.

When priest invokes priest-lurker for context gathering, priest first routes the task to relevant sources. This prevents unnecessary API calls and keeps context focused.

### What is a source?

A **source** is any place priest-lurker can gather information:
- `git` — a repository's commit history and files
- `prior-art` — earlier runs' findings (priest's own corpus)
- `slack` — Slack workspace messages
- `jira` — Jira tickets and boards
- `asana` — Asana tasks and projects
- `notion` — Notion databases and pages
- `file` — local files in the repo

Each source has:
- **id** — unique name (`main-repo`, `feedback-issues`, etc.)
- **type** — what kind of source it is
- **scope** — `local` (no auth needed) or `external` (requires config)
- **profile** — which account/workspace scope it belongs to
- **keywords** — words that trigger this source in routing

### How routing works

Priest routes tasks to sources using patterns in `.claude/sources-manifest.json`:

```json
{
  "routing": {
    "patterns": [
      {
        "match": "(?i)(priest-crusher|workflow|plugin)",
        "sources": ["main-repo", "priest-crusher-plugin"],
        "reason": "Task involves priest-crusher plugin"
      }
    ],
    "fallback": ["main-repo"]
  }
}
```

When you run `/priest <task>`:
1. Priest calls `bin/priest-route-sources "<task>"`
2. Routes to first matching pattern (regex search, case-insensitive)
3. If no match, uses `fallback` sources
4. Invokes priest-lurker with those sources

Routing is **deterministic** — same task always gets the same sources.

### Setting up your sources

#### Step 1: Add available sources

Edit `.claude/sources-manifest.json` under `sources`:

```json
{
  "sources": [
    {
      "id": "main-repo",
      "type": "git",
      "scope": "local",
      "description": "The priest repository",
      "profile": "local"
    },
    {
      "id": "jira-backlog",
      "type": "jira",
      "scope": "external",
      "description": "Jira board for feature backlog",
      "workspace": "acme-jira",
      "profile": "acme"
    }
  ]
}
```

Required fields:
- `id` — must be unique, lowercase letters/dashes only
- `type` — one of: git, prior-art, slack, jira, asana, notion, file
- `scope` — `local` or `external`
- `description` — what this source contains
- `profile` — which authentication scope this belongs to

Optional:
- `workspace` — for external sources, the workspace/project name
- `keywords` — words that hint this source is relevant (for routing)

#### Step 2: Add routing patterns

Patterns match against the task description. First match wins.

```json
{
  "routing": {
    "patterns": [
      {
        "match": "(?i)(design|architecture)",
        "sources": ["main-repo", "product-docs"],
        "reason": "Architecture questions need design docs"
      }
    ],
    "fallback": ["main-repo"]
  }
}
```

- `match` — regex pattern (case-insensitive with `(?i)`)
- `sources` — array of source IDs to query
- `reason` — why this routing was chosen (for debugging)

Patterns are matched in order; first to match is used.

#### Step 3: Ensure profiles are configured

Each source belongs to a `profile`. Profiles are in `~/.claude/priest/profiles/`:

```bash
mkdir -p ~/.claude/priest/profiles
```

Create `~/.claude/priest/profiles/acme.json`:

```json
{
  "profile": "acme",
  "sources": [
    {"id": "jira-backlog", "kind": "jira", "workspace": "acme-jira"},
    {"id": "team-slack", "kind": "slack", "workspace": "acme-slack"}
  ]
}
```

Verify with:

```bash
bin/priest-context --profiles
```

### Testing your routing

Test the routing without invoking priest-lurker:

```bash
# JSON output
bin/priest-route-sources "Fix bug in workflow" --json

# Human-readable
bin/priest-route-sources "Improve architectural design"
```

This shows which sources would be queried for that task.

### Troubleshooting

#### All tasks route to fallback
- Your patterns may be too specific (regex syntax issues)
- Use `bin/priest-route-sources` to debug
- Check that patterns don't have typos

#### "No profile configured" error
- Create `~/.claude/priest/profiles/<name>.json`
- Ensure the profile name matches a source's `profile` field
- Run `bin/priest-context --profiles` to verify

#### External sources unreachable
- Profile configured, but auth token missing
- priest-lurker will report `unconfigured` or `denied`
- This is not a routing problem — it's an auth configuration issue

### What priest-lurker does with routing

Lurker receives the routed sources from priest but **always fetches fresh data**.

It never:
- Caches data from previous runs
- Skips sources in the profile just because they weren't routed
- Makes assumptions about what data matters

It always:
- Reads the latest state from each source in the profile
- Reports which sources were queried and what they returned
- Carries full provenance — where every claim came from

Routing is an optimization, not a correctness mechanism.

## Install-time variables

These are read by `install.sh` before any config file can be loaded, so they are
environment-only and are not in the table above:

| Variable | Default | Controls |
|---|---|---|
| `PRIEST_BIN_DIR` | `~/.local/bin` | where `bin/*` symlinks go (also `--prefix`) |
| `PRIEST_SKILL_DIR` | `(claude)/skills` | where the skill symlinks go |
| `PRIEST_SRC_DIR` | `(claude)/priest/src` | the managed checkout for `--from-remote` |
| `PRIEST_REPO_URL` | the upstream remote | clone URL for `--from-remote` |

## Test seams

`PRIEST_CONFIG` pins the config file to an explicit path. Every suite sets it to
a scratch file, because a test that read the developer's real settings would pass
or fail on them — and the cases asserting an *absence* are exactly the ones a
stray config would quietly satisfy.

`PRIEST_REMOTE_VERSION`, `PRIEST_SKIP_THROTTLE`, `PRIEST_LOADED_PLUGIN_ROOT`,
`PRIEST_DRIFT_SCAN_REPO` and `PRIEST_TEST_PLUGIN` are diagnostic or test seams
rather than settings, and are documented at their call sites.
