# Settings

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

| Key | Allowed | Default | Controls |
|---|---|---|---|
| `plugin_root` | _free-form_ | _(unset)_ | Path to the installed crusher plugin. A PIN, not a hint — a wrong one is reported, never overruled. |
| `adapter` | _free-form_ | `crusher` | Which `adapters/<name>/` every command reads — the classifier, the detectors, the issue feed, the void-floor reading, and the name stamped on a run envelope. |
| `log` | _free-form_ | `(claude)/priest/decisions.jsonl` | The decisions ledger. One per **machine**, not per checkout — see below. |
| `retro_log` | _free-form_ | `(claude)/priest/retro.jsonl` | The 2i retrospective store. Machine-wide, same reason. |
| `final_review_log` | _free-form_ | `(claude)/priest/final-review.jsonl` | The G7 final-review verdict store. Machine-wide, same reason. |
| `corpus` | _free-form_ | `(claude)/priest/corpus` | The frozen run corpus the readings are computed over. |
| `repo_store` | _free-form_ | `.priest` | The repo-local store the lifecycle commands write to, relative to **the clone the run lives in** — not to the process working directory, which is what a bare `.priest` used to mean. NOT the corpus, and not machine-wide. |
| `ledger` | _free-form_ | `(claude)/priest/ledger` | The findings ledger backfilled by priest-harvest. |
| `profile_dir` | _free-form_ | `(claude)/priest/profiles` | Where lurker source profiles live. No default profile exists, deliberately. |
| `sources_manifest` | _free-form_ | `(root)/.claude/sources-manifest.json` | The source-routing manifest. |
| `crash_stale_sec` | _free-form_ | `600` | Two uses, one threshold. Seconds of silence before an auto-continue run reads as crashed rather than in flight (`priest-shadow`); and how far the run clock may lag the state file before `priest-progress` stops believing it and withholds the elapsed bar. Tuning it for one moves the other. Also reads `$PRIEST_STALE_SEC`. |
| `n_floor` | _free-form_ | `5` | Minimum sample size before priest-estimator reports a rate. |
| `rework_max_files` | _free-form_ | `60` | Cap on files inspected per run by priest-rework. |
| `version_cache` | _free-form_ | `(claude)/priest/version-check` | The 24h version-check throttle cache. |
| `error_log` | _free-form_ | `(claude)/priest/errors.jsonl` | Where a failing command records what broke. Local and unconditional; `/dev/null` records nothing. |
| `auto_update` | background,ask,never | `background` | What `/priest` Phase 0 does with an update it has already found. It does **not** change when priest looks — see below. |
| `notify_cmd` | _free-form_ | _(unset)_ | Command that priest-pending --notify pipes its summary into. |
| `telemetry_endpoint` | _free-form_ | _(unset)_ | Telemetry ingest URL. https only, except http://localhost. |
| `telemetry_token` | _free-form_ | _(unset)_ | Telemetry bearer token. |
| `telemetry_project` | _free-form_ | `priest` | The X-Project header on a send. |
| `lurker` | off,ask,on | `off` | Stage 1, read-only context gathering. `ask` puts it in the one prompt; `on` runs it every time. |
| `ripper` | off,ask,on | `off` | Stage 2, decomposition. Its OUTPUT is always a human gate whatever this says — `on` only skips asking whether to run it. |
| `gleaner` | `off` \| `ask` \| `on` | `off` | Stage 3, the issue report over a finished run. Read-only and gated by nothing — it decides nothing, so `on` grants no authority. Whether the report is SENT is `send`, not this. |
| `send` | never,ask,per-run,always | `ask` | When to send telemetry. `ask` = the one prompt before implementation; `per-run` = at Phase 3, as it used to be. |
| `apply_suggestions` | never,ask,per-run | `ask` | Whether to apply Phase 3 suggestions. `always` is deliberately not a value — L5, without an explicit yes, apply nothing. |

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
read whichever one it was launched from. `bin/priest-migrate-stores` gathers what
the old locations left behind, and `priest-config show` names any it finds.

**`repo_store` is deliberately not part of that.** It holds operator actions
against runs in one repository and carries that repository's branch names, which
is not calibration data and must not pool across projects. It stays relative — its
fix was to anchor it to the clone the *run* lives in rather than to whatever
directory the operator happened to be standing in.

### The two with no default, on purpose

`telemetry_endpoint` and `telemetry_token` are unset and stay unset. There is no
default endpoint and no bundled token because a pseudonymised payload is still not
a publishable one — see `CLAUDE.md`. `priest-send` exits 1 with an explanation
rather than guessing, and `--dry-run` works without either.

These three keys — plus `telemetry_project` — have a **fifth level** no other key
has: `~/.claude/priest/telemetry.json`, sitting below `config.json` and above the
built-in. It stays a separate file on purpose, because it holds a bearer token and
merging a credential into the file `priest-config set` writes to would put it one
careless `cat` from a screen share. The resolver consults it so that `show` and
`get` report the value `priest-send` will actually use; before it did, `get
telemetry_project` answered `priest` on a machine where the send used `acme`.

`priest-config show` prints `telemetry_token` as `(set, N chars — hidden)`. `get`
still returns it whole — that path is for scripts, not for screens.

### Error capture

Every command in `bin/` installs an `ERR` trap and records what broke to
`error_log`. It needs no configuration, writes locally, and **opens no socket** —
`tests/no-silent-invocation.test.sh` asserts that `priest-send` is still the only
command in the repo that can reach the network.

Two kinds of row, and they are different signals:

| `kind` | What it is | What it tells you |
|---|---|---|
| `die` | a command reached `priest_die` | an error path its author *wrote* — which refusals people actually hit, i.e. a usability measurement |
| `err` | an unhandled non-zero return | nobody wrote that path — a defect |

The trap does not fire for a failure the author already handled: bash exempts
commands in an `if` test, a `while`/`until` condition, a `&&`/`||` chain before the
final link, and under `!`. That exemption is the feature — it is what makes `err`
mean *nobody was expecting this*. `set -E` is deliberately not set, so the trap does
not reach inside functions or command substitutions either; it would roughly triple
what is caught and most of the extra would be false.

The log is capped at `$PRIEST_ERR_LOG_MAX` rows (default 1000, newest kept),
because nothing else prunes it. `error_log=/dev/null` records nothing.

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
vocabulary and the argument for why each defaults to `ask`:

```bash
priest-policy keys
priest-policy set push push-and-pr     # or --repo <dir>
```

They resolve through the same four-level chain and live in the same files. They
are kept in a separate command because they answer *gates*, not configuration:
a wrong value there changes what priest decides in your place.

**There is no key for the merge gate, a clarify Asked bucket, an unresolved
INCONCLUSIVE AC, or a destructive-op confirmation.** Those always escalate. The
absence is a design commitment (Non-negotiables #1 and #2), and
`tests/policy.test.sh` asserts each one by name.

## When priest asks you something

Five keys control *when* a question reaches you, with one shared vocabulary:

| Value | Behaviour |
|---|---|
| `ask` | asked once, up front, before implementation begins |
| `per-run` | asked at its natural point during or after the run |
| a standing answer (`on`/`off`/`always`/`never`/`background`/…) | never asked |

Those keys are `lurker`, `ripper`, `send`, `apply_suggestions` and `auto_update`.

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

**It does not change when priest looks, and it cannot.** priest ships no hook, no
cron entry and no launch agent (`CLAUDE.md`, enforced by
`tests/no-silent-invocation.test.sh`), so the only moment an update can be found
is `/priest` Phase 0 — a moment a human created by typing the command. `background`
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
