#!/usr/bin/env bash
# settings.sh — project-specific user settings for the priest-crusher plugin.
#
# NOT a hook. A pure, fail-open reader/writer (invoked by the priest-crusher
# orchestrator — Phase 1 to snapshot settings, Phase 6 to gate the preview
# verification) that resolves a per-project JSON settings file, applies built-in
# defaults for anything the user did not set, and prints the result.
#
# WHERE SETTINGS LIVE (deliberately OUTSIDE the user's repo, so a setting never
# alters the tracked project or shows up in `git status`):
#
#     ${CRUSHER_HOME:-$HOME/.claude}/priest-crusher/<project-key>/settings.json   (PROJECT)
#     ${CRUSHER_HOME:-$HOME/.claude}/priest-crusher/settings.json                 (GLOBAL)
#
#   <project-key> = "<repo-basename>-<12-char-hash-of-abs-common-dir-parent>".
#   The key is derived from the git *common dir* (`git rev-parse --git-common-dir`),
#   which every linked worktree of one clone shares — so all worktrees of a repo
#   resolve to the SAME settings file (a setting is per-clone, not per-worktree).
#   Outside a git repo, the key falls back to the current directory.
#
# TWO SCOPES (both optional): a GLOBAL file applies to every project; a PROJECT
# file applies to one clone. They merge as  defaults ⊔ global ⊔ project  — the
# PROJECT file wins over GLOBAL, which wins over the built-in defaults. Either
# scope can enable or disable any key (e.g. opt telemetry in globally, then set
# `outcome_ledger:false` in one project's file to exclude just that project).
#
# FALLBACK: every key has a built-in default (the single source of truth is the
# `default_for` table below). A missing file, malformed JSON, or an absent key
# all resolve to the default. `false`/`0`/`""` file values are honored (we test
# key *presence*, never jq's `//`, which would swallow a legitimate `false`).
#
# Failure policy: FAIL OPEN. Every path exits 0 and prints a usable value (the
# default when anything is wrong). Requires jq for `get`/`all`/`init` (without
# jq, `get` still emits the built-in default). NEVER writes inside the repo.
#
# Usage:
#   settings.sh path                      # print the resolved settings-file path
#   settings.sh get <key>                 # print value (file override, else default)
#   settings.sh present <key>             # true iff key is EXPLICITLY set in a file (not just a default)
#   settings.sh set <key> <value> [--global]  # persist a key (merge) into project/global file
#   settings.sh all                       # print merged (defaults ⊔ file) JSON
#   settings.sh init [--global]           # write a documented template if absent (project, or global)
#   settings.sh keys                      # list known default keys
#   settings.sh unasked                   # first-run policy keys answered at neither scope, one per line
#   settings.sh policy <docs|release>     # the docs/release mode, read from priest-policy (fail-open: skip)
#
# Test hooks (hermetic, no touching a real ~/.claude):
#   CRUSHER_SETTINGS_FILE=<path>        # use this PROJECT file verbatim (skips key derivation)
#   CRUSHER_GLOBAL_SETTINGS_FILE=<path> # use this GLOBAL file verbatim (skips derivation)
#   CRUSHER_HOME=<dir>                  # relocate the settings root (both scopes)

set -uo pipefail

# --- Settings schema version -------------------------------------------------
# Bumped whenever the settings model gains a first-run policy question. A project
# file stamped below this value (or with no stamp) makes `schema-status` report
# `stale`/`unconfigured` unless every key in SETUP_KEYS is already answered at
# either scope; the setup then asks only what `unasked` prints. A bump never
# clears the file. Kept out of band from the plugin version so a docs/patch
# release need not re-open setup.
SETTINGS_SCHEMA_VERSION="${CRUSHER_SETTINGS_SCHEMA_VERSION:-3}"

# The first-run policy questions, in the order the setup asks them. The one
# place the set is declared: `unasked` and `schema-status` both read it.
SETUP_KEYS="autonomy landing_model unattended_external"

# --- Docs and release: NOT settings of this plugin --------------------------
# `docs_update_mode` and `release_mode` used to be declared here, beside priest's
# own `docs_update` and `release` policy keys — two stores for one answer, with
# different defaults, that disagreed on a real clone. The user chose one store:
# priest-policy. So this file declares neither, and `policy` below reads priest's.
#
# A settings file written before the change may still carry either key. It is
# IGNORED, not migrated: nothing reads it (the Phase-1 snapshot is filled from
# `policy`), `get` returns it verbatim like any unknown key, and `schema-status`
# never looked at it because only `docs_update_mode` was a setup key and a removed
# setup key cannot make the file look unanswered.
#
# The call is fail-open by name (AP3): a /priest-crusher with no priest-policy on
# PATH gets the old default `skip`, and is told so on stderr.
POLICY_FALLBACK="skip"

# --- Remote telemetry: RETIRED ----------------------------------------------
# `hooks/send-telemetry.sh` and its three settings (`telemetry_enabled`,
# `telemetry_endpoint`, `telemetry_ingest_token`) are gone, along with the bundled
# collector endpoint and write-only ingest token that lived here.
#
# WHY, and it is an invariant rather than a preference. priest states that exactly
# one command reaches the network and a human runs it — `bin/priest-send`, which
# pseudonymises repo and run before anything leaves the machine. A Stop hook that
# posted was the counter-example, and `tests/no-silent-invocation.test.sh` could not
# see it: the sweep read `bin/` and `lib/` only, so it asserted "exactly one" over a
# set this file could not appear in. Widening the sweep to the whole repo is what
# turned the claim into a measurement, and the measurement said two.
#
# NOTHING MEASURED WAS LOST. The metrics that payload carried are the ones
# `hooks/record-outcome.sh` writes to the local ledger, which is now on by default
# (`outcome_ledger`) and durable past the worktree it describes; `bin/priest-send`
# reads that ledger and ships the same run rows, joined to the quality stores the
# old payload never carried. `telemetry_satisfaction_prompt` SURVIVES: it gates the
# Phase-5 question, whose answers now land on the local row rather than only in a
# payload.
# Bundled shared Cloudinary (disposable account) so opt-in visual embedding works
# out of the box for everyone; override with your own account via these env vars
# or the cloudinary_* settings keys.
CRUSHER_CLOUDINARY_DEFAULT_CLOUD="${CRUSHER_CLOUDINARY_DEFAULT_CLOUD:-idy02pku}"
CRUSHER_CLOUDINARY_DEFAULT_PRESET="${CRUSHER_CLOUDINARY_DEFAULT_PRESET:-ml_default}"

# --- Built-in defaults (SINGLE SOURCE OF TRUTH) ------------------------------
# Keep this list and the `defaults_json` object below in lockstep — the two are
# the only places a key is declared, and tests/registration-parity.test.sh fails
# when they disagree on a key or on its value. The key LIST is not a third copy:
# `keys` reads it off `defaults_json`.
default_for() {
  case "${1:-}" in
    settings_schema_version)      printf '0' ;;
    autonomy)                     printf 'supervised' ;;
    landing_model)                printf 'pr' ;;
    unattended_external)          printf 'false' ;;
    release_command)              printf '' ;;
    risk_gate_threshold)          printf '6' ;;
    budget_blowout_factor)        printf '3' ;;
    test_integrity_guard)         printf 'true' ;;
    has_preview_deployment)       printf 'false' ;;
    preview_autodetect)           printf 'true' ;;
    preview_url)                  printf '' ;;
    preview_wait_mode)            printf 'poll' ;;
    preview_timeout_min)          printf '30' ;;
    preview_poll_interval_sec)    printf '60' ;;
    preview_bypass_header)        printf '' ;;
    preview_post_verdict_comment) printf 'false' ;;
    review_in_subagent)           printf 'true' ;;
    analyzer_command)             printf '' ;;
    analyzer_timeout_sec)         printf '120' ;;
    shadow_review)                printf 'false' ;;
    # The QA station (pre-handover on local, and on the preview at Phase 7).
    # OFF by default: it opens a browser and drives a real app, which is not a
    # cost an unproven station gets to impose on every run. Vocabulary is
    # off|local|preview|both; an UNRECOGNIZED value reads as `off` at the call
    # site, deliberately the opposite of this file's fail-open default for an
    # unknown KEY — a typo must not switch a station on.
    qa_mode)                      printf 'off' ;;
    qa_fix_cycles)                printf '2' ;;
    bot_review_autofix)           printf 'false' ;;
    bot_review_timeout_min)       printf '10' ;;
    bot_review_poll_interval_sec) printf '30' ;;
    bot_review_bots)              printf '' ;;
    external_actions_mode)        printf 'ask' ;;
    external_actions_timeout_min) printf '30' ;;
    external_actions_poll_interval_sec) printf '60' ;;
    visual_assets_enabled)        printf 'true' ;;
    cloudinary_cloud_name)        printf '%s' "$CRUSHER_CLOUDINARY_DEFAULT_CLOUD" ;;
    cloudinary_upload_preset)     printf '%s' "$CRUSHER_CLOUDINARY_DEFAULT_PRESET" ;;
    # The LOCAL run-outcome ledger (hooks/record-outcome.sh). On by default, and
    # it is not an egress switch: this plugin no longer sends anything. Recording a
    # row on your own disk and posting it to a dashboard are different consents,
    # and the second one is `bin/priest-send`, which a human runs.
    # This used to be gated on the ledger FILE already existing, which read as an
    # opt-in and behaved as an off switch nobody knew they had held down —
    # measured at 0 rows over 25 completed runs, with every reader silently
    # falling back to live worktree STATE.json that a pruned run no longer has.
    outcome_ledger)               printf 'true' ;;
    telemetry_satisfaction_prompt) printf 'true' ;;
    history_reminder_enabled)     printf 'false' ;;
    custom_rules_enabled)         printf 'false' ;;
    *)                            printf '' ;;   # unknown key -> empty (fail-open)
  esac
}

# The same defaults as a JSON object (typed: booleans/numbers, not strings), used
# by `all` to merge under the file and by `init` to seed a template.
defaults_json() {
  jq -n \
    --arg cloud "$CRUSHER_CLOUDINARY_DEFAULT_CLOUD" \
    --arg preset "$CRUSHER_CLOUDINARY_DEFAULT_PRESET" \
    --argjson schemaver "$SETTINGS_SCHEMA_VERSION" \
    '{
    settings_schema_version: $schemaver,
    autonomy: "supervised",
    landing_model: "pr",
    unattended_external: false,
    release_command: "",
    risk_gate_threshold: 6,
    budget_blowout_factor: 3,
    test_integrity_guard: true,
    has_preview_deployment: false,
    preview_autodetect: true,
    preview_url: "",
    preview_wait_mode: "poll",
    preview_timeout_min: 30,
    preview_poll_interval_sec: 60,
    preview_bypass_header: "",
    preview_post_verdict_comment: false,
    review_in_subagent: true,
    analyzer_command: "",
    analyzer_timeout_sec: 120,
    shadow_review: false,
    qa_mode: "off",
    qa_fix_cycles: 2,
    bot_review_autofix: false,
    bot_review_timeout_min: 10,
    bot_review_poll_interval_sec: 30,
    bot_review_bots: "",
    external_actions_mode: "ask",
    external_actions_timeout_min: 30,
    external_actions_poll_interval_sec: 60,
    visual_assets_enabled: true,
    cloudinary_cloud_name: $cloud,
    cloudinary_upload_preset: $preset,
    outcome_ledger: true,
    telemetry_satisfaction_prompt: true,
    history_reminder_enabled: false,
    custom_rules_enabled: false,
  }'
}


# --- Path resolution ---------------------------------------------------------
hash_str() {
  # First 12 hex/decimal chars of a stable hash of "$1"; empty if no hasher.
  local s="${1:-}" h=""
  if   command -v shasum  >/dev/null 2>&1; then h="$(printf '%s' "$s" | shasum 2>/dev/null | awk '{print $1}')"
  elif command -v sha1sum >/dev/null 2>&1; then h="$(printf '%s' "$s" | sha1sum 2>/dev/null | awk '{print $1}')"
  elif command -v md5     >/dev/null 2>&1; then h="$(printf '%s' "$s" | md5 2>/dev/null)"
  elif command -v md5sum  >/dev/null 2>&1; then h="$(printf '%s' "$s" | md5sum 2>/dev/null | awk '{print $1}')"
  elif command -v cksum   >/dev/null 2>&1; then h="$(printf '%s' "$s" | cksum 2>/dev/null | awk '{print $1$2}')"
  fi
  printf '%s' "$h" | cut -c1-12
}

canonical_repo_root() {
  # Parent of the git common dir — identical for the main tree and every linked
  # worktree of the clone. `pwd -P` resolves symlinks so the key is STABLE
  # regardless of whether git hands us a relative `.git` (main tree) or a
  # symlink-resolved absolute path (worktree); mixing the two would otherwise
  # split one clone across two keys. Falls back to $PWD outside a git repo.
  local cdir=""
  cdir="$(git rev-parse --git-common-dir 2>/dev/null || true)"
  if [ -n "$cdir" ]; then
    cdir="$(cd "$cdir" 2>/dev/null && pwd -P || true)"
  fi
  if [ -n "$cdir" ]; then
    dirname "$cdir"
  else
    pwd -P
  fi
}

project_key() {
  local root base h
  root="${1:-$(canonical_repo_root)}"
  base="$(basename "$root" 2>/dev/null || printf 'repo')"
  base="$(printf '%s' "$base" | tr -c 'A-Za-z0-9._-' '-')"
  h="$(hash_str "$root")"
  if [ -n "$h" ]; then printf '%s-%s' "$base" "$h"; else printf '%s' "$base"; fi
}

resolve_file() {
  if [ -n "${CRUSHER_SETTINGS_FILE:-}" ]; then
    printf '%s' "$CRUSHER_SETTINGS_FILE"
    return 0
  fi
  local home key
  home="${CRUSHER_HOME:-$HOME/.claude}"
  key="$(project_key)"
  printf '%s/priest-crusher/%s/settings.json' "$home" "$key"
}

# Concrete global-file path (used by `init --global`): the explicit override, or
# the derived ~/.claude/priest-crusher/settings.json.
global_file_path() {
  if [ -n "${CRUSHER_GLOBAL_SETTINGS_FILE:-}" ]; then
    printf '%s' "$CRUSHER_GLOBAL_SETTINGS_FILE"
    return 0
  fi
  printf '%s/priest-crusher/settings.json' "${CRUSHER_HOME:-$HOME/.claude}"
}

# Global file to LAYER UNDER the project file during a merge. Same as
# global_file_path EXCEPT: when the caller pins a verbatim PROJECT file via
# CRUSHER_SETTINGS_FILE but does NOT pin a global, we return empty so the merge
# does not silently pull in the real ~/.claude global — this keeps the explicit
# CRUSHER_SETTINGS_FILE mode hermetic and backward-compatible with old tests.
resolve_global_file() {
  if [ -n "${CRUSHER_GLOBAL_SETTINGS_FILE:-}" ]; then
    printf '%s' "$CRUSHER_GLOBAL_SETTINGS_FILE"
    return 0
  fi
  if [ -n "${CRUSHER_SETTINGS_FILE:-}" ]; then
    printf ''   # explicit project override, no explicit global -> no global layer
    return 0
  fi
  printf '%s/priest-crusher/settings.json' "${CRUSHER_HOME:-$HOME/.claude}"
}

# Read a settings file into a compact JSON OBJECT; {} when absent/unreadable/
# invalid/non-object. The `type=="object"` guard (not just `jq empty` for syntax)
# is load-bearing: a valid-JSON-but-non-object file (`null`, `[..]`, `42`, `"x"` —
# a plausible corrupt/partial hand-edit) would otherwise flow into merged_json's
# `$d * $g * $p`, crash the multiply, and collapse the whole merged view to bare
# defaults — silently discarding a VALID file at the OTHER scope. Treating a
# non-object as absent ({}) keeps the other scopes + defaults intact.
read_obj() {
  local f="${1:-}" out
  if [ -n "$f" ] && [ -f "$f" ]; then
    # SLURP (-s) and require EXACTLY ONE top-level value that is an object, then
    # emit it. This rejects, in one shot: invalid JSON (jq errors -> empty);
    # a scalar/array (`null`/`[..]`/`42`/`"x"` -> length 1 non-object -> empty);
    # AND a multi-document stream (`{}{}` / an appended object -> length>1 ->
    # empty). Emitting a single compact object is what keeps merged_json's
    # `--argjson` from ever receiving invalid or multi-value input and collapsing
    # the merged view to bare defaults (which would silently drop the OTHER scope).
    out="$(jq -cs 'if (length==1 and ((.[0]|type)=="object")) then .[0] else empty end' "$f" 2>/dev/null)"
    if [ -n "$out" ]; then printf '%s' "$out"; return 0; fi
  fi
  printf '{}'
}

# --- Merged view (defaults ⊔ global ⊔ project; project wins) -----------------
merged_json() {
  local d g p
  d="$(defaults_json 2>/dev/null || printf '{}')"
  g="$(read_obj "$(resolve_global_file)")"
  p="$(read_obj "$(resolve_file)")"
  # `*` deep-merges objects, right operand winning -> project > global > default.
  # Object VALUES are merged (presence-based), so a file's `false`/`0`/`""` is
  # honored rather than swallowed as a falsey `//` default.
  jq -n --argjson d "$d" --argjson g "$g" --argjson p "$p" '$d * $g * $p' 2>/dev/null \
    || printf '%s' "$d"
}

# --- Subcommands -------------------------------------------------------------
cmd_path() { resolve_file; printf '\n'; }

cmd_keys() { defaults_json | jq -r 'keys_unsorted[]'; }

# `present <key>` — has the key been EXPLICITLY set in a settings file (project or
# global), as opposed to only resolving to a built-in default? Prints true/false.
# This is how the orchestrator distinguishes "user has decided" from "never asked"
# for the once-per-repo telemetry consent prompt — `get` can't, since it always
# returns the default.
#   present [--scope project|global] <key>
# Default (no --scope) is either-scope, unchanged. `--scope project` checks ONLY
# the project file, `--scope global` ONLY the global file. The project-only form was
# built for post-reset telemetry re-consent, which is retired. First-run setup does
# not use it: it asks what `unasked` prints, which counts an answer at either scope.
cmd_present() {
  local scope="either" key=""
  if [ "${1:-}" = "--scope" ]; then scope="${2:-either}"; shift 2 || true; fi
  key="${1:-}"
  if [ -z "$key" ] || ! command -v jq >/dev/null 2>&1; then printf 'false\n'; return 0; fi
  local g p in_p in_g
  g="$(read_obj "$(resolve_global_file)")"
  p="$(read_obj "$(resolve_file)")"
  in_p=false; in_g=false
  printf '%s' "$p" | jq -e --arg k "$key" 'has($k)' >/dev/null 2>&1 && in_p=true
  printf '%s' "$g" | jq -e --arg k "$key" 'has($k)' >/dev/null 2>&1 && in_g=true
  case "$scope" in
    project) [ "$in_p" = true ] && printf 'true\n' || printf 'false\n' ;;
    global)  [ "$in_g" = true ] && printf 'true\n' || printf 'false\n' ;;
    *)       { [ "$in_p" = true ] || [ "$in_g" = true ]; } && printf 'true\n' || printf 'false\n' ;;
  esac
}

# `unasked` — the SETUP_KEYS nobody has answered, one per line, in setup order.
# Answered means present and non-null in `global * project` — the built-in
# defaults are not merged in: the rule `get` applies to the merged view, so a key
# this calls answered is one `get` returns from a file. (`init --global` leaves
# these keys out of its template for that reason.) A project `null` over a global value is therefore
# unanswered, exactly as `get` falls back to the default for it. Read-only.
# Fail-open: no jq -> every key (asking again is the safe side).
unasked_keys() {
  local g p answered key
  if ! command -v jq >/dev/null 2>&1; then
    for key in $SETUP_KEYS; do printf '%s\n' "$key"; done
    return 0
  fi
  g="$(read_obj "$(resolve_global_file)")"
  p="$(read_obj "$(resolve_file)")"
  answered="$(jq -cn --argjson g "$g" --argjson p "$p" '$g * $p | with_entries(select(.value != null))' 2>/dev/null || printf '{}')"
  for key in $SETUP_KEYS; do
    printf '%s' "$answered" | jq -e --arg k "$key" 'has($k)' >/dev/null 2>&1 || printf '%s\n' "$key"
  done
}

# `schema-status` — does first-run setup have anything to ask? Prints one of:
#   current       the project stamp is >= SETTINGS_SCHEMA_VERSION, or no key in
#                 SETUP_KEYS is unasked (answered at project OR global scope)
#   stale         a project stamp older than the current version, and a key unasked
#   unconfigured  no numeric project stamp, and a key unasked
# The stamp is read from the project file DIRECTLY, never the merged view, whose
# default would mask an unstamped file as current. Neither answer changes a file:
# the setup asks only what `unasked` prints and never clears the project file.
# Fail-open: no jq -> "unconfigured" (safe: triggers a setup pass rather than skipping).
cmd_schema_status() {
  if ! command -v jq >/dev/null 2>&1; then printf 'unconfigured\n'; return 0; fi
  local p stamp
  p="$(read_obj "$(resolve_file)")"          # {} when the project file is absent/invalid
  stamp="$(printf '%s' "$p" | jq -r 'if has("settings_schema_version") then (.settings_schema_version|tostring) else "" end' 2>/dev/null || echo "")"
  printf '%s' "$stamp" | grep -qE '^[0-9]+$' || stamp=""
  if [ -n "$stamp" ] && [ "$stamp" -ge "$SETTINGS_SCHEMA_VERSION" ]; then printf 'current\n'; return 0; fi
  if [ -z "$(unasked_keys)" ]; then printf 'current\n'; return 0; fi
  if [ -n "$stamp" ]; then printf 'stale\n'; else printf 'unconfigured\n'; fi
}

# `reset [--backup]` — clear the PROJECT settings file so the one-time setup re-runs.
# A person runs it by hand; no run calls it, and a schema bump no longer does.
# NEVER touches the GLOBAL file (cross-project settings must survive it). With
# --backup (recommended) the existing project file is copied to
# `<file>.pre-<oldstamp>` first, so a user can restore prior values by copying the
# backup back. Fail-open: any error leaves the file untouched and exits 0.
cmd_reset() {
  local do_backup=false
  [ "${1:-}" = "--backup" ] && do_backup=true
  local file
  file="$(resolve_file)"
  if [ ! -f "$file" ]; then printf 'reset: no project settings file (nothing to reset)\n'; return 0; fi
  if [ "$do_backup" = true ]; then
    local stamp bak
    stamp="$(read_obj "$file" | jq -r 'if has("settings_schema_version") then (.settings_schema_version|tostring) else "unknown" end' 2>/dev/null || echo unknown)"
    [ -n "$stamp" ] || stamp=unknown
    bak="${file}.pre-${stamp}"
    cp "$file" "$bak" 2>/dev/null && printf 'reset: backed up to %s\n' "$bak" || printf 'reset: backup failed (continuing)\n' >&2
  fi
  # Clear to an empty object so the setup re-asks every policy question the GLOBAL
  # file does not answer. rm would also work, but an empty {} keeps the path
  # present and writable for the `set` calls that follow.
  printf '{}\n' > "$file" 2>/dev/null || { echo "reset: write failed" >&2; exit 0; }
  printf '%s\n' "$file"
}

# `set <key> <value> [--global]` — persist a key into the project (default) or
# global settings file, merging with (never clobbering) existing keys. Creates the
# file/dir if absent. `true`/`false`/`null`/numbers are written as JSON literals;
# anything else as a string. Prints the file path. Writes OUTSIDE the repo by
# construction (resolve_file / global_file_path target ~/.claude). Fail-open.
cmd_set() {
  local key="${1:-}" val="${2:-}" scope="project"
  [ "${3:-}" = "--global" ] && scope="global"
  if [ -z "$key" ]; then echo "settings.sh set: missing <key>" >&2; exit 0; fi
  if ! command -v jq >/dev/null 2>&1; then echo "settings.sh set: jq required" >&2; exit 0; fi
  local file dir cur out
  if [ "$scope" = "global" ]; then file="$(global_file_path)"; else file="$(resolve_file)"; fi
  dir="$(dirname "$file")"
  mkdir -p "$dir" 2>/dev/null || { echo "settings.sh set: cannot create $dir" >&2; exit 0; }
  cur="$(read_obj "$file")"   # {} when absent/invalid
  if printf '%s' "$val" | grep -qE '^(true|false|null|-?[0-9]+(\.[0-9]+)?)$'; then
    out="$(printf '%s' "$cur" | jq --arg k "$key" --argjson v "$val" '.[$k] = $v' 2>/dev/null)"
  else
    out="$(printf '%s' "$cur" | jq --arg k "$key" --arg v "$val" '.[$k] = $v' 2>/dev/null)"
  fi
  if [ -z "$out" ]; then echo "settings.sh set: merge failed" >&2; exit 0; fi
  printf '%s\n' "$out" > "$file" 2>/dev/null || { echo "settings.sh set: write failed" >&2; exit 0; }
  printf '%s\n' "$file"
}

cmd_get() {
  local key="${1:-}"
  if [ -z "$key" ]; then
    echo "settings.sh get: missing <key>" >&2
    exit 0   # fail-open: no key -> nothing to print
  fi
  # Without jq we cannot read the file, but we can still honor built-in defaults.
  if ! command -v jq >/dev/null 2>&1; then
    default_for "$key"; printf '\n'; return 0
  fi
  local m present
  m="$(merged_json)"
  present="$(printf '%s' "$m" | jq -r --arg k "$key" '(has($k) and (.[$k] != null))' 2>/dev/null || echo false)"
  if [ "$present" = "true" ]; then
    printf '%s' "$m" | jq -r --arg k "$key" '.[$k]' 2>/dev/null
  else
    # Key not present in merged view. For a known key this cannot happen (defaults
    # cover it); for an unknown key, emit its (empty) default.
    default_for "$key"; printf '\n'
  fi
}

cmd_all() {
  if ! command -v jq >/dev/null 2>&1; then
    echo '{}' ; return 0
  fi
  merged_json
  printf '\n'
}

cmd_init() {
  if ! command -v jq >/dev/null 2>&1; then
    echo "settings.sh init: jq is required to write a template." >&2
    exit 0
  fi
  # The resolved path lives OUTSIDE the repo by construction (resolve_file /
  # global_file_path target ~/.claude, keyed off the git common dir — proven by
  # the path/no-write tests), so `init` never writes inside the user's tree.
  local scope="project" file dir comment
  if [ "${1:-}" = "--global" ]; then scope="global"; fi
  if [ "$scope" = "global" ]; then
    file="$(global_file_path)"
    comment="priest-crusher GLOBAL settings (apply to every project; a per-project file overrides these). Stored outside your repos; edit values below. Any key you omit falls back to the built-in default. See hooks/settings.sh for the key reference."
  else
    file="$(resolve_file)"
    comment="priest-crusher PROJECT settings (this clone only; override the global file). Stored outside your repo; edit values below. Any key you omit falls back to the built-in default. See hooks/settings.sh for the key reference."
  fi
  dir="$(dirname "$file")"
  if [ -f "$file" ]; then
    echo "settings.sh init: settings already exist at $file (left unchanged)." >&2
    printf '%s\n' "$file"
    exit 0
  fi
  mkdir -p "$dir" 2>/dev/null || { echo "settings.sh init: could not create $dir" >&2; exit 0; }
  # The GLOBAL template leaves the SETUP_KEYS out. `unasked` counts a global value
  # as an answer, so seeding the defaults there would read as the user having
  # answered every setup question in every repo on this machine.
  local omit="[]"
  if [ "$scope" = "global" ]; then
    omit="$(jq -cn --arg keys "$SETUP_KEYS" '$keys | split(" ")')"
  fi
  defaults_json \
    | jq --arg c "$comment" --argjson omit "$omit" 'delpaths($omit | map([.])) + {"_comment":$c}' \
    > "$file" 2>/dev/null || { echo "settings.sh init: write failed" >&2; exit 0; }
  printf '%s\n' "$file"
}

# `policy <docs|release>` — the run's docs/release mode, from priest-policy's
# `docs_update`/`release` for this repo. Prints one of its values (ask|skip|always).
# priest-policy absent, or dying on a value outside its vocabulary, prints
# POLICY_FALLBACK and names the reason on stderr — never `ask` or `always`, since a
# mode nobody could read is not an instruction to act.
cmd_policy() {
  local which="${1:-}" key v root
  case "$which" in
    docs)    key="docs_update" ;;
    release) key="release" ;;
    *) echo "settings.sh policy: expected docs|release" >&2; printf '%s\n' "$POLICY_FALLBACK"; return 0 ;;
  esac
  if ! command -v priest-policy >/dev/null 2>&1; then
    echo "settings.sh policy: priest is not installed — $which mode is '$POLICY_FALLBACK'" >&2
    printf '%s\n' "$POLICY_FALLBACK"; return 0
  fi
  # The CLONE, not this worktree: priest's Phase 0 reads `--repo <clone>`, and a
  # linked worktree's toplevel holds no untracked `.priest.json` of the clone's.
  root="$(canonical_repo_root)"
  if v="$(priest-policy get "$key" --repo "$root" 2>/dev/null)" && [ -n "$v" ]; then
    printf '%s\n' "$v"; return 0
  fi
  echo "settings.sh policy: priest could not read $key — $which mode is '$POLICY_FALLBACK'" >&2
  printf '%s\n' "$POLICY_FALLBACK"
}

# --- Dispatch ----------------------------------------------------------------
sub="${1:-get}"
shift || true
case "$sub" in
  path) cmd_path ;;
  keys) cmd_keys ;;
  get)  cmd_get "${1:-}" ;;
  present) cmd_present "$@" ;;
  set)  cmd_set "$@" ;;
  all)  cmd_all ;;
  init) cmd_init "${1:-}" ;;
  schema-status) cmd_schema_status ;;
  unasked) unasked_keys ;;
  reset) cmd_reset "${1:-}" ;;
  policy) cmd_policy "${1:-}" ;;
  *)    echo "settings.sh: unknown subcommand '$sub' (use: path|get|present|set|all|init|keys|schema-status|unasked|reset|policy)" >&2 ;;
esac
exit 0
