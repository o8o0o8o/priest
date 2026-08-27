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
| `adapter` | _free-form_ | `crusher` | Which adapters/<name>/classify.jq routes surfaces. |
| `log` | _free-form_ | `(repo)/decisions.jsonl` | The decisions ledger. |
| `retro_log` | _free-form_ | `(repo)/retro.jsonl` | The 2i retrospective store. |
| `final_review_log` | _free-form_ | `(repo)/final-review.jsonl` | The G7 final-review verdict store. |
| `corpus` | _free-form_ | `(claude)/priest/corpus` | The frozen run corpus the readings are computed over. |
| `repo_store` | _free-form_ | `.priest` | The repo-local store the lifecycle commands write to. NOT the corpus — a separate concept that used to share its name. |
| `ledger` | _free-form_ | `(claude)/priest/ledger` | The findings ledger backfilled by priest-harvest. |
| `profile_dir` | _free-form_ | `(claude)/priest/profiles` | Where lurker source profiles live. No default profile exists, deliberately. |
| `sources_manifest` | _free-form_ | `(root)/.claude/sources-manifest.json` | The source-routing manifest. |
| `crash_stale_sec` | _free-form_ | `600` | Seconds of silence before an auto-continue run reads as crashed rather than in flight. Also reads `$PRIEST_STALE_SEC`. |
| `n_floor` | _free-form_ | `5` | Minimum sample size before priest-estimator reports a rate. |
| `rework_max_files` | _free-form_ | `60` | Cap on files inspected per run by priest-rework. |
| `version_cache` | _free-form_ | `(claude)/priest/version-check` | The 24h version-check throttle cache. |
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
priest install root. `(repo)` is the clone being dispatched for, and is the one
placeholder resolved at the call site rather than by `priest-config`.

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

Four keys control *when* a question reaches you, with one shared vocabulary:

| Value | Behaviour |
|---|---|
| `ask` | asked once, up front, before implementation begins |
| `per-run` | asked at its natural point during or after the run |
| a standing answer (`on`/`off`/`always`/`never`/…) | never asked |

Those keys are `lurker`, `ripper`, `send` and `apply_suggestions`.

`apply_suggestions` deliberately has **no** `always`: without an explicit yes,
priest applies nothing (GOALS L5), and a standing "always apply" is that yes
pre-given.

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
