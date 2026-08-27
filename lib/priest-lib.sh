#!/usr/bin/env bash
# priest-lib.sh — shared helpers. Sourced, never executed.
#
# Everything here is read-only with respect to crusher runs: nothing in this
# file writes inside a run directory.
#
# It touches exactly two plugin files, both named in docs/CONTRACT.md §1:
#   - hooks/crusher-resume-list.sh   executed (documented read-only, exit 0 always)
#   - hooks/lib/loop-budget.sh         SOURCED, in a subshell, for lb_cap_for_tier
#
# Sourcing runs the file's top level, so it is only acceptable because that lib is
# pure function definitions. It is preferred over hardcoding the tier caps because
# the caps are hook-enforced, and a private copy would drift from the authority
# that enforces them.

# The plugin commit this repo's CONTRACT.md was verified against.
# Keep in sync with the pin table in docs/CONTRACT.md.
PRIEST_PINNED_PLUGIN_VERSION="0.41.0"
PRIEST_PINNED_PLUGIN_COMMIT="4715760"

priest_repo_root() {
  cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd
}

# priest's own version, stamped on every decision row.
#
# `plugin_version` attributes a pattern to the pipeline; this attributes one to
# the CLASSIFIER, and they drift independently. It matters the moment a routing
# rule changes: rows written before the plan-gate exception rule carry the OLD
# meaning of the surface name `plan-approval`, so a firing rate computed across
# that boundary mixes two rules and reads as a measurement of one.
priest_version() {
  local v
  v="$(cat "$(priest_repo_root)/VERSION" 2>/dev/null | tr -d '[:space:]')"
  printf '%s' "${v:-unknown}"
}

# Where one adapter's files live: classify.jq, observations.jq, ADAPTER.md.
#
# Plugin-neutral on purpose — it resolves a path in priest's own layout and knows
# nothing about what is inside. The adapter is the only layer allowed to know a
# particular plugin's state shape, so a command that needs plugin-shaped jq asks
# for the directory and includes from it rather than spelling the path out at the
# call site. Fails rather than printing a path that is not there, because the
# callers hand the result to `jq -L`, where a missing directory degrades into an
# unhelpful "module not found" instead of naming the real problem.
priest_adapter_dir() {
  local name="${1:-crusher}" d
  d="$(priest_repo_root)/adapters/$name"
  [ -d "$d" ] || return 1
  printf '%s' "$d"
}

# Resolve an adapter directory AND prove the named jq module inside it actually
# loads and exports what its callers reference. Prints the directory; the exit
# code says which thing failed:
#   1 no such adapter directory   2 no such module
#   3 the module does not load, or does not export a name a caller references
#
# The third check REFERENCES the required names rather than only loading the
# module, because "it compiles" and "it exports what the callers call" are
# different claims: a module missing one def loads fine, and the caller then dies
# inside a per-run jq — which for priest-send is mute, and for priest-analyze is
# an exit-0 report of nothing. Naming them is what makes the required export set
# a checked contract rather than a paragraph in ADAPTER.md.
#
# WHY THE DIRECTORY CHECK IS NOT ENOUGH. `jq -L <dir> 'include "m";'` resolves at
# COMPILE time: a missing or broken module is a jq error before a single byte of
# state is read, and both consumers fail badly at it in different ways.
# `priest-send` swallows jq's stderr per-run, so it exited 1 printing nothing at
# all; `priest-analyze` lets the error reach the terminal but still exited 0 with
# an empty report for a clone holding thirteen real runs. The second is the worse
# one: an analysis of zero runs where thirteen exist looks like an answer, and it
# is precisely the "read a stale dashboard as a current one" failure this tool
# refuses to fail open on.
#
# Probing with `-n` runs it against null input, so this costs one process at
# startup and cannot be confused with a data-dependent error later.
priest_adapter_module() {
  local name="${1:?priest_adapter_module needs an adapter name}" \
        module="${2:?priest_adapter_module needs a module name}" d probe
  shift 2
  d="$(priest_adapter_dir "$name")" || return 1
  [ -f "$d/$module.jq" ] || return 2
  # Every remaining argument is a def the callers reference. With none given this
  # degrades to a plain load check.
  if [ "$#" -eq 0 ]; then
    probe="include \"$module\"; empty"
  else
    # REFERENCED AT TOP LEVEL, not wrapped in a `def`. jq resolves a name only at
    # a call site, so `def _required: a, b; empty` compiles clean against a module
    # missing both — the first version of this check was inert for exactly that
    # reason, and proved it by passing a module with `flags_raised` deleted.
    # `[ … ] | empty` evaluates the names and discards the result; every export
    # here is a pure reader with `//` guards, so `-n` (null input) is safe. A
    # transitively-missing def is caught too: resolving `flags_raised` resolves
    # its body, which is how a missing `observations_evaluable` surfaces without
    # being named here.
    probe="include \"$module\"; [ $(printf '%s, ' "$@" | sed 's/, $//') ] | empty"
  fi
  jq -n -L "$d" "$probe" >/dev/null 2>&1 || return 3
  printf '%s' "$d"
}

# One definition of "this string is an absence, however a producer here writes it".
#
# NOT "however it was written" — that would overclaim. `_ws` below covers ASCII
# space, tab, LF and CR; the `gsub("\\s")` form it replaced also matched
# vertical tab, form feed and Unicode whitespace, so an NBSP-padded "unknown"
# now survives as a value where it used to be nulled. That is a real narrowing,
# taken deliberately: no producer in this repo writes those (priest-decide
# writes the bare literal), and the exotic classes are not worth putting a jq
# build option on the envelope path — see the note above the definition.
#
# priest-decide writes the literal "unknown" when it could not locate the plugin;
# a hand-edited or older row can carry an empty string or a padded one. All of
# them mean the same thing, and shipping any of them puts a non-version on the
# dashboard as though it were one. Defined here, in the same shape as
# $PRIEST_REC_JQ above, because priest-send needs it in TWO jq programs — the
# decision-log lookup and the envelope — and the guard being applied to only one
# of a pair of sources is exactly the defect this replaced.
# NO REGEX, deliberately. `gsub("^\\s+|\\s+$"; "")` was the obvious way to write
# the trim, and it put a jq-built-with-oniguruma dependency on the ENVELOPE path.
# Two other regex calls exist in this repo (bin/priest-pending, bin/priest-shadow)
# so the dependency is not new to priest — what would have been new is where it
# sat: an undefined `gsub` is a jq COMPILE error, priest-send swallows that jq's
# stderr per-run, and the send would have exited 1 having printed nothing. That
# is the exact mute failure the adapter guard was added to eliminate, arriving
# through a capability nothing checks: `priest_require jq` proves the binary
# exists, not what it was compiled with, and the module probe cannot see a shell
# variable. explode/implode are core builtins, so this version needs no build
# option — and the two older call sites fail loudly, which is why they stay.
PRIEST_KNOWN_JQ='def known:
  def _ws: . == 32 or . == 9 or . == 10 or . == 13;
  if type != "string" then null
  else ( explode
         | until(length == 0 or ((.[0] | _ws) | not); .[1:])
         | until(length == 0 or ((.[-1] | _ws) | not); .[:-1])
         | implode ) as $t
       | if $t == "" or $t == "unknown" then null else $t end
  end;'

# ─────────────────────────────────────────────────────────────────────────────
# ERROR CAPTURE
#
# WHY THIS IS A LOCAL LOG AND NOT A BEACON. The obvious shape for "tell us when a
# command breaks" is an HTTP call at the moment it breaks. priest cannot have one:
# there is no default endpoint and no bundled token, deliberately (docs/SETTINGS.md
# — "a pseudonymised payload is still not a publishable one"), so an automatic
# beacon would reach nobody for every user who has not configured telemetry, and
# would be an outbound call nobody invoked for the ones who have.
#
# So capture and transmission are split. Capture is unconditional, local, and needs
# no configuration: one JSON row appended to `error_log`. Transmission is
# `priest-send`, which a human runs, through the same salted-HMAC boundary that
# already pseudonymises every other row. Nothing here ever opens a socket.
#
# WHAT IS RECORDED, and the two kinds are not the same signal:
#
#   kind=die   a command reached `priest_die` — an error path its author WROTE.
#              Reading these tells you which refusals people actually hit, which is
#              a usability measurement, not a defect report.
#   kind=err   an unhandled non-zero return caught by the ERR trap — nobody wrote
#              that path. These are the defects.
#
# `set -E` (errtrace) is deliberately NOT set, so the trap does not reach inside
# shell functions or command substitutions. It would roughly triple what is caught
# and most of the extra would be false: a bare command inside a function whose
# CALLER handles the function's non-zero return still trips an inherited ERR trap,
# and `if some_func; then` is everywhere in this codebase. Top-level unhandled
# failures plus every `priest_die` is the honest, low-noise half.
#
# The ERR trap deliberately does NOT fire for a failure the author already handled:
# bash exempts commands in an `if` test, in a `while`/`until` condition, in a
# `&&`/`||` chain before the final link, and under `!`. That exemption is the
# feature — it is what makes `kind=err` mean "nobody was expecting this".
#
# IT MUST NEVER CHANGE AN EXIT CODE OR PRINT ANYTHING. Several commands contract to
# exit 0 on every path (`priest-check-version`, `priest-update --auto`); a recorder
# that leaked a status or a line would break them. Every path here ends `return 0`,
# every write is redirected, and jq's absence is a silent skip rather than a failure.
PRIEST_ERR_LOG_MAX="${PRIEST_ERR_LOG_MAX:-1000}"

priest_error_log() {
  priest_setting error_log "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/priest/errors.jsonl"
}

# The stashed arguments as a JSON array. `jq --args` encodes each element
# separately, which is the only way to keep one that CONTAINS A NEWLINE intact —
# joining on newlines and splitting them back turned `--cause "line1<LF>line2"`
# into two arguments, silently, in a log whose whole job is to be believed. The
# newline-join fallback stays for a jq too old for `--args` (pre-1.6), because the
# recorder may never fail; it is the lossy path and only that jq gets it.
priest_argv_json() {
  local out
  # `--` is load-bearing: without it jq parses the first argument that starts with a
  # dash as one of its OWN options and exits 2 — and priest's arguments all start
  # with a dash, so the `--args` path failed for every real invocation and quietly
  # took the lossy fallback. A fallback that is always taken is not a fallback.
  if out="$(jq -nc '$ARGS.positional' --args -- ${PRIEST_ERR_ARGV_ARR[@]+"${PRIEST_ERR_ARGV_ARR[@]}"} 2>/dev/null)" \
     && [ -n "$out" ]; then
    printf '%s' "$out"; return 0
  fi
  printf '%s\n' ${PRIEST_ERR_ARGV_ARR[@]+"${PRIEST_ERR_ARGV_ARR[@]}"} \
    | jq -Rsc 'rtrimstr("\n") | if . == "" then [] else split("\n") end' 2>/dev/null \
    || printf '[]'
}

# priest_record_error <exit> <line> <func> <command-text> <kind> [message]
priest_record_error() {
  # Re-entrancy guard. The recorder runs inside an ERR trap, so a failure INSIDE it
  # would trip the same trap and recurse until the shell dies — taking the caller
  # with it, which is the one thing this must never do.
  [ "${PRIEST_ERR_RECORDING:-0}" = "1" ] && return 0
  PRIEST_ERR_RECORDING=1

  local rc="${1:-0}" line="${2:-0}" fn="${3:-main}" cmd="${4:-}" kind="${5:-err}" msg="${6:-}"
  local log dir ver row
  {
    command -v jq >/dev/null 2>&1 || { PRIEST_ERR_RECORDING=0; return 0; }
    log="$(priest_error_log)"
    [ -n "$log" ] || { PRIEST_ERR_RECORDING=0; return 0; }
    case "$log" in /dev/null) PRIEST_ERR_RECORDING=0; return 0 ;; esac
    dir="$(dirname "$log")"
    mkdir -p "$dir" 2>/dev/null || { PRIEST_ERR_RECORDING=0; return 0; }
    ver="$(priest_version 2>/dev/null)"
    [ "$ver" = "unknown" ] && ver=""

    # `cmd` is $BASH_COMMAND: the command text with variables UNEXPANDED
    # (`git -C "$ROOT" fetch`), so it names what broke without carrying the path it
    # broke on. `argv` is the part that can carry one, and it is scrubbed at the
    # send boundary, not here — this file is identified on disk by the same rule
    # that keeps decisions.jsonl identified and gitignored.
    row="$(jq -nc \
      --arg ts   "$(date -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null)" \
      --arg kind "$kind" \
      --arg command "${PRIEST_ERR_CMD:-unknown}" \
      --arg version "$ver" \
      --arg os   "$(uname -s 2>/dev/null | tr '[:upper:]' '[:lower:]')" \
      --arg fn   "$fn" \
      --arg cmd  "$cmd" \
      --arg msg  "$msg" \
      --arg cwd  "$PWD" \
      --argjson exit "$(printf '%d' "$rc" 2>/dev/null || echo 0)" \
      --argjson line "$(printf '%d' "$line" 2>/dev/null || echo 0)" \
      --argjson argv "$(priest_argv_json)" \
      '{ts: $ts, kind: $kind, command: $command, version: (if $version == "" then null else $version end),
        os: $os, exit: $exit, line: $line, func: $fn, cmd: $cmd,
        message: (if $msg == "" then null else $msg end), argv: $argv, cwd: $cwd}')" || {
      PRIEST_ERR_RECORDING=0; return 0
    }
    printf '%s\n' "$row" >> "$log" 2>/dev/null || { PRIEST_ERR_RECORDING=0; return 0; }

    # Bounded, because nothing ever prunes it otherwise and a log that fills a disk
    # is a worse failure than the one it was recording. Trimmed to the NEWEST rows.
    local n
    n="$(wc -l < "$log" 2>/dev/null | tr -d ' ')"
    case "$n" in ''|*[!0-9]*) n=0 ;; esac
    if [ "$n" -gt "$PRIEST_ERR_LOG_MAX" ]; then
      tail -n "$PRIEST_ERR_LOG_MAX" "$log" > "$log.trim" 2>/dev/null \
        && mv -f "$log.trim" "$log" 2>/dev/null
      rm -f "$log.trim" 2>/dev/null
    fi
  } >/dev/null 2>&1
  PRIEST_ERR_RECORDING=0
  return 0
}

# Install the ERR trap. Call ONCE, early, as `priest_trap_errors "$@"` so the row
# carries the arguments the command was actually given.
# THE HAPPY PATH MUST COST NOTHING. This runs at the top of every command, and
# almost every invocation of every command succeeds. So the arguments are stashed
# in an array — a pure-bash assignment — and only encoded to JSON inside the
# recorder, which by definition only ever runs when something already went wrong.
# An earlier version spent a jq subprocess here on every single invocation,
# including bin/priest-check-version, whose stated contract is never to noticeably
# slow whatever invoked it.
#
# `${a[@]+"${a[@]}"}` rather than `"${a[@]}"`: macOS ships bash 3.2, where `set -u`
# treats an empty array expansion as unbound and aborts.
priest_trap_errors() {
  PRIEST_ERR_CMD="${0##*/}"
  PRIEST_ERR_ARGV_ARR=( ${@+"$@"} )
  trap 'priest_record_error "$?" "$LINENO" "${FUNCNAME[0]:-main}" "$BASH_COMMAND" err' ERR
}

# An error path the author wrote, recorded before it exits. `$?` is captured first:
# the recorder runs commands of its own, and reading the status afterwards would
# report the recorder's own success as the failure that caused the exit.
priest_die() {
  local rc=$?
  [ "$rc" -ne 0 ] || rc=1
  priest_record_error "$rc" "${BASH_LINENO[0]:-0}" "${FUNCNAME[1]:-main}" "" die "$*"
  printf 'priest: %s\n' "$*" >&2
  exit 1
}

priest_require() {
  local missing=0 c
  for c in "$@"; do
    command -v "$c" >/dev/null 2>&1 || { printf 'priest: missing required command: %s\n' "$c" >&2; missing=1; }
  done
  [ "$missing" -eq 0 ] || exit 1
}

# ---------------------------------------------------------------------------
# Settings resolution — ONE precedence chain, used by every command.
#
# WHY THIS EXISTS. Configuration had spread across 33 PRIEST_* environment
# variables read at 40-odd sites, each carrying its own inline default. Three
# of those defaults disagreed about the same path and two names meant the same
# window, which is what happens when a default is written next to its reader
# instead of in one table. Nothing was documented, so the only way to discover a
# knob was to grep the source.
#
# Precedence, first match wins:
#   1. $PRIEST_<KEY>                       environment — one invocation
#   2. <repo>/.priest.json                 per-repo, next to the code it governs
#   3. ~/.claude/priest/config.json        your default across repos
#   4. the built-in default                always works, so zero-config runs
#
# Environment stays at the TOP on purpose. Every existing caller and every test
# that drives behaviour by exporting a PRIEST_* var keeps working unchanged, so
# adding a file layer underneath is not a behaviour change for anything that was
# already configured — it only gives an unset var somewhere better to look than
# a hardcoded literal.
#
# `policy.json` is read as a fallback alias of `config.json` so the three gate
# keys written by `priest-policy set` before this existed still resolve.

# The config file this process reads. $PRIEST_CONFIG is an explicit path and is
# honoured ahead of the ~/.claude location — tests set it to a scratch file so a
# suite can never pick up the developer's real settings and pass or fail on them.
priest_config_file() {
  if [ -n "${PRIEST_CONFIG:-}" ]; then printf '%s' "$PRIEST_CONFIG"; return; fi
  printf '%s/priest/config.json' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
}

# Read one key out of one JSON file. Empty output means "not set here" — which a
# malformed file also produces, deliberately: a settings file that cannot be
# parsed must not silently take precedence over the built-in that still works.
# `priest-config show` reports the unreadable file; resolution steps past it.
priest_config_read() {
  local file="$1" key="$2"
  [ -f "$file" ] || return 0
  command -v jq >/dev/null 2>&1 || return 0
  jq -r --arg k "$key" '.[$k] // empty' "$file" 2>/dev/null
}

# priest_setting_resolve <key> <builtin-default> [repo] [env-alias...]
#   -> "<value>" on stdout, AND in $PRIEST_SETTING_VALUE / $PRIEST_SETTING_SOURCE
#
# TWO CHANNELS, NOT ONE DELIMITED STRING. This returned "value|source" and the
# callers split on the first `|`. Every free-form setting whose value legitimately
# contains a pipe was then silently truncated — and `notify_cmd` is the case that
# makes it dangerous rather than merely wrong, because a notification channel is
# typically a pipeline and bin/priest-pending hands the result to `sh -c`. A
# configured `tr a-z A-Z | tee log` resolved to `tr a-z A-Z ` and ran as that. A
# token containing `|` would have failed auth with nothing to explain it.
#
# There is no delimiter that a free-form value cannot contain, so the fix is to
# stop packing. Both globals are set on every return path.
#
# The value is ALSO printed, because the ~40 call sites want `$(priest_setting …)`
# and a command substitution runs in a subshell where an assignment to a global is
# discarded. A caller that needs the SOURCE must therefore not use `$( )`: call
# this directly, discard stdout, and read the two variables in the same shell.
#
# The source half is what makes the sprawl navigable: `priest-config show` prints
# where each value came from, so "it is not taking effect" stops being a guess.
#
# ALIASES exist because the env var name and the file key are not always the same
# string, and for two reasons that are worth keeping apart:
#
#   - A rename. $PRIEST_STALE_SEC and $PRIEST_CRASH_STALE_SEC named one window.
#     The old name still resolves, because a rename that silently reverts someone
#     to the default is worse than the duplication it replaced.
#   - A prefix. The gate keys read $PRIEST_POLICY_PUSH but are stored as `push`,
#     so the file key and the env name genuinely differ.
#
# Aliases are checked in order, immediately after the canonical name and ahead of
# the files. The source names whichever variable actually carried the value —
# reporting the canonical name for a value that came from an alias would send the
# reader to unset a variable that was never set.
PRIEST_SETTING_SOURCE=""; PRIEST_SETTING_VALUE=""
priest_setting_resolve() {
  local key="$1" fallback="${2:-}" repo="${3:-}" v ev gcfg a
  shift 3 2>/dev/null || shift $#
  ev="PRIEST_$(printf '%s' "$key" | tr '[:lower:]' '[:upper:]')"
  v="${!ev:-}"
  if [ -n "$v" ]; then
    PRIEST_SETTING_SOURCE="environment \$$ev"; PRIEST_SETTING_VALUE="$v"; printf '%s' "$v"; return
  fi

  for a in "$@"; do
    [ -n "$a" ] || continue
    v="${!a:-}"
    if [ -n "$v" ]; then
      PRIEST_SETTING_SOURCE="environment \$$a"; PRIEST_SETTING_VALUE="$v"; printf '%s' "$v"; return
    fi
  done

  if [ -n "$repo" ] && [ -f "$repo/.priest.json" ]; then
    v="$(priest_config_read "$repo/.priest.json" "$key")"
    if [ -n "$v" ]; then
      PRIEST_SETTING_SOURCE="$repo/.priest.json"; PRIEST_SETTING_VALUE="$v"; printf '%s' "$v"; return
    fi
  fi

  gcfg="$(priest_config_file)"
  v="$(priest_config_read "$gcfg" "$key")"
  if [ -n "$v" ]; then
    PRIEST_SETTING_SOURCE="$gcfg"; PRIEST_SETTING_VALUE="$v"; printf '%s' "$v"; return
  fi

  # Backward compatibility: the three gate keys predate config.json and were
  # written to policy.json by `priest-policy set`. Only consulted when
  # $PRIEST_CONFIG is unset — a test pinning a scratch config must not fall
  # through to the developer's real policy file.
  if [ -z "${PRIEST_CONFIG:-}" ]; then
    gcfg="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/priest/policy.json"
    v="$(priest_config_read "$gcfg" "$key")"
    if [ -n "$v" ]; then
      PRIEST_SETTING_SOURCE="$gcfg"; PRIEST_SETTING_VALUE="$v"; printf '%s' "$v"; return
    fi
  fi

  # telemetry.json, for the three keys priest-send also reads it for.
  case "$key" in
    telemetry_endpoint|telemetry_token|telemetry_project)
      gcfg="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/priest/telemetry.json"
      v="$(priest_config_read "$gcfg" "${key#telemetry_}")"
      if [ -n "$v" ]; then
        PRIEST_SETTING_SOURCE="$gcfg"; PRIEST_SETTING_VALUE="$v"; printf '%s' "$v"; return
      fi ;;
  esac

  PRIEST_SETTING_SOURCE="built-in default"; PRIEST_SETTING_VALUE="$fallback"; printf '%s' "$fallback"
}

# The telemetry credentials have a FIFTH level that no other key has: the
# pre-existing ~/.claude/priest/telemetry.json, read by bin/priest-send. It is
# kept as its own file rather than folded into config.json — it holds a bearer
# token, and merging a credential into the file `priest-config set` writes to
# would put it one careless `cat` from a screen share.
#
# But `priest-config show` claiming a value that priest-send does not use is the
# exact failure `show` exists to prevent, so resolution consults it here too,
# below config.json and above the built-in. Same order priest-send applies.
priest_telemetry_file() {
  printf '%s/priest/telemetry.json' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
}

# The value alone, for the ~40 call sites that just want a resolved setting.
#
# A plain alias now that resolve returns only the value. Kept as its own name
# because it says at the call site that the source is not wanted, and because
# $PRIEST_SETTING_SOURCE does not survive the command substitution a caller
# wraps this in — a caller that needs the source must call resolve directly and
# read the variable in the same shell.
priest_setting() {
  priest_setting_resolve "$@"
}

# Locate the plugin. A candidate counts only if it carries the read-only
# enumerator — that is the single file we depend on being executable.
#
# `plugins/crusher` is the vendored copy and is probed FIRST: crusher is
# deprecated, and crusher is the implementation this repo now owns. The sibling
# and cache candidates stay behind it so an existing checkout keeps resolving
# while the vendored copy is still being proven, and so a run that executed under
# the sibling can still be read by pinning PRIEST_PLUGIN_ROOT at it.
#
# The wire format is NOT renamed with the plugin. `.crusher/` as the state
# directory, `skill:crusher-code-review` as the value of gates.code_review.tool,
# and the `crusher-*` hook filenames are FROZEN IDENTIFIERS in STATE.json, not
# names. Tidying them is a schema change wearing a rename's clothes, and it resets
# every baseline in docs/ to n=0.
#
# An explicitly set plugin_root — $PRIEST_PLUGIN_ROOT or the config file — is a
# PIN, not a hint. If it does not carry
# the enumerator, resolution fails rather than quietly falling through to the
# sibling dev checkout or the cache. Silently using a different plugin than the
# one someone named is the same defect `--loaded` was added to fix: the tool
# reporting on a version that is not the one in play.
#
# It also made a regression test pass by accident of geography. The "unlocatable
# plugin fails the send" case set PRIEST_PLUGIN_ROOT to a nonexistent path and
# expected failure — which happened only on a checkout with no
# a sibling checkout beside it. In the real repo the probe below found the
# sibling and the send succeeded, so the assertion held in a worktree and failed
# at home. A test whose result depends on where the clone sits is not testing
# what it says. (That probe is now gone — see the loop — so the hazard is
# historical, but the reason it was a hazard is not.)
priest_plugin_root() {
  local c pin
  # The pin may now come from config.json as well as the environment, so an
  # install can record where the plugin is once instead of every shell needing
  # the export. The PIN SEMANTICS are unchanged and deliberately so: whichever
  # level supplied it, a value that does not carry the enumerator fails rather
  # than falling through to a probe. A configured pin that silently resolved to
  # a different checkout would be the same defect as an exported one.
  pin="$(priest_setting plugin_root "")"
  if [ -n "$pin" ]; then
    if [ -f "$pin/hooks/crusher-resume-list.sh" ]; then
      ( cd "$pin" && pwd )
      return 0
    fi
    return 1
  fi
  # The vendored copy first — it is the implementation this repo owns.
  #
  # The named sibling and named-cache probes were removed with the rename: they
  # resolved a directory named for the deprecated plugin, and renaming someone
  # else's checkout from here is not this repo's business. The cache probe is
  # replaced by a GLOB rather than dropped, because dropping it was wrong: the
  # marketplace cache on a real machine does hold an installed plugin, and
  # removing the probe broke a test fixture that had been resolving through it.
  # A comment claiming the path "never existed" was written before that was
  # checked — it existed, with six versions in it.
  #
  # Globbing on the ENUMERATOR rather than on a name is what makes this survive
  # the next rename: the candidate is whatever carries the one read-only file
  # priest depends on, whatever its directory is called.
  #
  # NOTE, so nobody debugs this twice: a marketplace copy of the DEPRECATED
  # plugin will not match, because its enumerator is still under the old
  # filename. That is a consequence of the rename, not a bug in the probe —
  # priest reads crusher now, and an old install is reached by pinning
  # PRIEST_PLUGIN_ROOT at it, which bypasses this loop entirely.
  for c in \
    "$(priest_repo_root)/plugins/crusher" \
    "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/plugins/marketplaces/*/ \
    "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/plugins/cache/*/
  do
    [ -n "$c" ] || continue
    [ -f "$c/hooks/crusher-resume-list.sh" ] || continue
    ( cd "$c" && pwd )
    return 0
  done
  # The nested layout, which is the one a real machine actually has. The globs
  # above are one level too shallow to see it: an installed plugin lives at
  # `<marketplaces|cache>/<marketplace>/<plugin>/<version>/`, so on this machine
  # every shallow candidate failed the probe while the enumerator sat at
  # `cache/crusher-plugin/crusher/0.41.0/hooks/`. The shallow probes are kept
  # rather than replaced — a flat install is still legal, and they are what the
  # existing fixtures resolve through.
  #
  # bin/priest-contract-drift already knew this depth (it reads the version out
  # of the same path segment to report what is cached); the knowledge just never
  # reached the probe.
  while IFS= read -r c; do
    [ -n "$c" ] || continue
    ( cd "$c" && pwd )
    return 0
  done < <(priest_plugin_nested_candidates 'hooks/crusher-resume-list.sh')
  return 1
}

# Nested plugin installs carrying $1, newest version first, marketplaces before
# cache. One path per line, no trailing slash.
#
# Filtering on the marker BEFORE sorting rather than after is what keeps this
# honest. A depth-3 glob over ~/.claude/plugins matches ~80 directories on a real
# machine — `marketplaces/<mp>/skills/<skill>`, `hooks/lib`, and every other
# incidental subdirectory of a FLAT install. Sorting that list by version and
# handing it to the caller would rank `lib` against `0.41.0` and call the result
# an ordering. Only real candidates reach the sort.
#
# Two orderings matter, and neither is glob order:
#
#   - VERSION order, not lexicographic. `0.9.0` sorts AFTER `0.41.0` as a string,
#     so a plain glob prefers the older tree on any clone holding more than one
#     version — and the cache does hold them (four copies of one plugin here).
#   - marketplaces BEFORE cache, preserved from the shallow probe above. Ranking
#     the two trees together by version would let a stale cache copy outrank an
#     installed one, which is a different policy than the one already in force.
priest_plugin_nested_candidates() {
  local marker="${1:?priest_plugin_nested_candidates: marker file required}"
  local pdir tree d
  pdir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins"
  for tree in marketplaces cache; do
    for d in "$pdir/$tree"/*/*/*/; do
      d="${d%/}"
      [ -f "$d/$marker" ] || continue
      printf '%s\t%s\n' "${d##*/}" "$d"
    done | sort -t"$(printf '\t')" -k1,1 -V -r | cut -f2
  done
}

# Absolute physical path of $1, or nothing with a non-zero status.
#
# Exists because `cd ""` succeeds: it is a no-op that leaves you in $PWD, so
# `"$(cd "$maybe_empty" && pwd -P)"` yields the CURRENT directory rather than the
# empty string a caller comparing two paths is expecting. Refusing an empty
# argument here is what makes those comparisons safe to write inline.
priest_abspath() {
  local p="${1:-}"
  [ -n "$p" ] || return 1
  ( cd "$p" 2>/dev/null && pwd -P ) || return 1
}

# Is this plugin root a copy vendored INTO priest's own repository?
#
# The distinction is not cosmetic: a vendored copy has no independent git
# history, so `git -C <root> rev-parse HEAD` walks up and answers about PRIEST.
# bin/priest-contract-drift hit this on 2026-08-25 — the pin read a priest
# commit against CONTRACT.md's 4715760 and reported drift that was an artifact of
# geography. It grew a local predicate then; this is that predicate, moved here
# so the ledger writers cannot disagree with the drift checker about what
# "vendored" means.
priest_plugin_is_vendored() {
  local root="${1:-}" top top_abs repo_abs
  [ -n "$root" ] || return 1
  [ -f "$root/VENDORED" ] || return 1
  top="$(git -C "$root" rev-parse --show-toplevel 2>/dev/null)" || return 1
  # Both sides must RESOLVE before they may be compared. `cd ""` SUCCEEDS and
  # leaves you where you were, so an unguarded `cd "$(...)" && pwd` turns this
  # from "is the plugin vendored into priest" into "is the plugin's toplevel the
  # same as $PWD" the moment either side fails to resolve — answering yes from
  # inside the repo and no from /tmp. That is the accident-of-geography failure
  # this file already carries a scar about further up; priest_abspath is what
  # keeps it from recurring here.
  top_abs="$(priest_abspath "$top")"                   || return 1
  repo_abs="$(priest_abspath "$(priest_repo_root)")"   || return 1
  [ "$top_abs" = "$repo_abs" ]
}

# Provenance for a plugin root: the `plugin_version` / `plugin_commit` pair
# stamped on every decision row. Prints "<version>\t<commit>", each `unknown`
# rather than absent when it cannot be read (R9 — a missing value is not a value).
#
# Why this is not two lines of jq and git at the call site, which is what
# priest-decide and priest-shadow used to do:
#
#   - VENDORED case. Provenance comes from the VENDORED marker, which records the
#     upstream revision the tree was copied from. `git rev-parse` here returns
#     priest's own HEAD, which is already carried by `priest_version` — so the
#     naive read silently turns the pipeline axis into a duplicate of the
#     classifier axis, and DESIGN §5's "attribute a pattern to a plugin revision
#     rather than to noise" stops being true of rows written after the vendoring.
#   - FOREIGN-REPO case. A plugin root sitting inside some OTHER checkout has the
#     same failure with a different neighbour's commit. A commit is reported only
#     when the root is the toplevel of its own repository; anything else is
#     `unknown`, because a neighbour's revision is worse than no revision.
#
# The VENDORED marker is a claim, and validating it is priest-contract-drift's
# job (check 1b recomputes the tree hash). A row therefore inherits a stale
# claim if the vendored tree was edited without re-recording it — which is the
# right split: provenance stamping must not block a decision on a docs check.
priest_plugin_provenance() {
  local root="${1:-}" v c top root_abs
  v='unknown'; c='unknown'
  if [ -n "$root" ]; then
    # Three sources, most precise FIRST, because two of them can be true at once
    # and picking the wrong one loses information that was available.
    #
    # Note this is deliberately NOT keyed on priest_plugin_is_vendored. That
    # predicate answers "is this copy inside PRIEST's repo", which is the right
    # question for the drift checker (it decides whether `git rev-parse` here
    # would answer about the wrong project) and the wrong question here. Two
    # shapes prove it, and both were observed rather than imagined:
    #
    #   - an INSTALLED copy carries VENDORED and is not a git repo at all (the
    #     marketplace cache tree). Keyed on the strict predicate it reported
    #     `unknown`, so the same bytes attributed themselves to 4715760 through
    #     plugins/crusher and to nothing through the cache — fragmenting the very
    #     axis this function exists to keep continuous, and only reachable at all
    #     because the nested-probe fix above opened that path.
    #   - a standalone CLONE of the fork carries VENDORED *and* has its own
    #     history. Keyed on the marker first it reported the ancestry 4715760
    #     while git could name the revision that actually ran.
    #
    # Hence: own history wins, because it is the revision that executed. VENDORED
    # is a fallback for a copy that cannot answer for itself, and its own note is
    # explicit that upstream_commit records ancestry rather than current identity.
    top="$(priest_abspath "$(git -C "$root" rev-parse --show-toplevel 2>/dev/null)")" || top=''
    root_abs="$(priest_abspath "$root")" || root_abs=''
    if [ -n "$top" ] && [ -n "$root_abs" ] && [ "$top" = "$root_abs" ]; then
      # 1. The copy IS its own repository, so its HEAD is exactly what ran.
      v="$(jq -r '.version // "unknown"' "$root/.claude-plugin/plugin.json" 2>/dev/null)" || v='unknown'
      c="$(git -C "$root" rev-parse --short HEAD 2>/dev/null)" || c='unknown'
    elif [ -f "$root/VENDORED" ]; then
      # 2. Not its own repository, but it records where it came from.
      v="$(jq -r '.upstream_version // "unknown"' "$root/VENDORED" 2>/dev/null)" || v='unknown'
      c="$(jq -r '.upstream_commit  // "unknown"' "$root/VENDORED" 2>/dev/null)" || c='unknown'
    else
      # 3. Neither. A version if the manifest carries one, and never a
      #    neighbouring repository's commit.
      v="$(jq -r '.version // "unknown"' "$root/.claude-plugin/plugin.json" 2>/dev/null)" || v='unknown'
    fi
  fi
  # An empty string is an absence, never a value to ship (CLAUDE.md, on the same
  # two fields): jq prints "" for a present-but-empty key, which `// "unknown"`
  # does not catch.
  printf '%s\t%s' "${v:-unknown}" "${c:-unknown}"
}

# Fix/review loop cap for an effort tier.
#
# Sourced from the plugin's own hooks/lib/loop-budget.sh when available, so the
# numbers cannot drift from the authority that enforces them. The fallback table
# is pinned to the same source and is what bin/priest-contract-drift checks.
priest_tier_cap() {
  local tier="${1:-standard}" plugin lb
  plugin="$(priest_plugin_root 2>/dev/null || true)"
  lb="$plugin/hooks/lib/loop-budget.sh"
  if [ -n "$plugin" ] && [ -f "$lb" ]; then
    # shellcheck disable=SC1090
    if ( set +u; . "$lb" >/dev/null 2>&1; declare -F lb_cap_for_tier >/dev/null ) 2>/dev/null; then
      ( set +u; . "$lb" >/dev/null 2>&1; lb_cap_for_tier "$tier" )
      return 0
    fi
  fi
  case "$tier" in
    light)   printf '2' ;;
    heavy)   printf '6' ;;
    *)       printf '4' ;;
  esac
}

# Enumerate runs in ONE target clone via the plugin's read-only enumerator.
# Emits a JSON array.
#
# The enumerator scans `git worktree list` for the clone it is INVOKED FROM, not
# the clone the plugin lives in. priest dispatches for other repositories, so the
# target is always explicit — running it from priest's own directory finds
# nothing, which reads as "no runs pending" and is the wrong kind of silence.
priest_enumerate_runs() {
  local repo="${1:?priest_enumerate_runs needs a target repo path}" plugin
  plugin="$(priest_plugin_root)" || priest_die "cannot locate the crusher plugin at plugins/crusher (set PRIEST_PLUGIN_ROOT)"
  [ -d "$repo" ] || { printf '[]'; return 0; }
  ( cd "$repo" && bash "$plugin/hooks/crusher-resume-list.sh" --json 2>/dev/null ) || printf '[]'
}

# Seconds since a run's STATE.json was last WRITTEN, or -1 if that cannot be read.
#
# This is the only truthful "is the run moving right now" signal, and it is
# deliberately NOT the enumerator's last_activity_ts. That field is
# `(($lastat | fromdateiso8601?) // $mtime)` (crusher-resume-list.sh:130) — it
# PREFERS a timestamp the run wrote about itself and falls back to mtime only when
# that is unparseable. A run whose history entries are stamped at midnight reports
# "10h ago" for a file written seconds ago, which is exactly the case observed on
# the first live poll. Narrated activity is not observed activity.
#
# `stat -f` is BSD/macOS, `stat -c` is GNU; try both rather than assume a platform.
priest_state_age_sec() {
  local f="$1" m now age
  m="$(stat -f %m "$f" 2>/dev/null)" || m="$(stat -c %Y "$f" 2>/dev/null)" || true
  case "${m:-}" in ''|*[!0-9]*) printf -- '-1'; return 0 ;; esac
  now="$(date +%s)"
  age=$(( now - m ))
  # A future mtime means clock skew, not a stale run. Treat it as just-written:
  # the conservative reading, since it keeps a live turn out of the corpus.
  [ "$age" -lt 0 ] && age=0
  printf '%s' "$age"
}

# What a human's label is compared against — the ONE definition, shared.
#
# `outcome` records how a decision ROUTED; for most classes that is also what
# priest recommended, so the label can be compared against it directly. Two
# classes break that:
#
#   judge     — says only "this class gets judged", never what the judge said.
#   escalate  — says only "a human was asked". Comparing a label against it makes
#               every escalation agree with itself, which measures nothing: the
#               human's answer is approve/reject/descope, and the row's `verdict`
#               is what priest WOULD have answered (DESIGN §5, R33).
#
# Defined here because three commands need the same answer and a copy that drifts
# is how a fail-open survives — the exact lesson bin/priest-analyze records about
# itself. It had already happened to THIS rule: priest-shadow and priest-label
# carried the judge conditional while priest-analyze compared `.human == .outcome`,
# so a plan-approval row labelled `approve` scored there as a disagreement.
PRIEST_REC_JQ='if .outcome == "judge" or .outcome == "escalate" then .verdict else .outcome end'

# A stable fingerprint of the routing-relevant slice of a run's state. Two reads
# of the same undisturbed surface produce the same signature, which is what makes
# the shadow log idempotent instead of one row per poll.
priest_state_signature() {
  local state="$1"
  jq -S -c '{
    branch, phase, approved,
    ena: .expected_next_action,
    fix: .iteration.fix, review: .iteration.review,
    self_verify: .gates.self_verify.passed,
    gate_a: .gates.gate_a.passed,
    code_review: .gates.code_review.passed,
    gate_b: .gates.gate_b.passed,
    merge_acked: .gates.merge.acked,
    acked_through: .gates.loop_budget.acked_through,
    history_n: ((.history // []) | length),
    assumptions_n: ((.assumptions // []) | length),
    checks_n: ((.checks // []) | length),
    passes_n: ((.gates.gate_b.passes // []) | length),
    rounds_n: ((.gates.code_review.rounds // []) | length),
    clarify_pending: .clarify_forward_pending.pending
  }' "$state" 2>/dev/null | shasum -a 256 2>/dev/null | cut -c1-16
}

# --- the operator log -------------------------------------------------------
#
# WHY THIS EXISTS AS A HELPER AND NOT AS TWO INLINE jq CALLS. The two callers
# (priest-amend, priest-withhold) are the two commands that used to write
# operator rows into `decisions.jsonl` under surface values that were never in
# `lib/schema/decisions.schema.json`'s enum. Both were hand-rolled `jq -n`
# blocks, and both had drifted from the schema in their own direction — one put a
# string in `evidence` where every other row has an object, both stamped
# `confidence: 1.0` on an action nobody had judged, and both wrote
# `plugin_version: "unknown"`, which priest-send already has a guard calling an
# absence wearing a value's clothes. Two copies is how that happened. One copy is
# the fix, and `lib/schema/operations.schema.json` is what it is a copy OF.
#
# AN OPERATOR ACTION IS NOT A DECISION. Nobody was absent and nothing was
# answered in a human's place, so there is no counterfactual answer to label the
# row against — which means it cannot enter the corpus every published agreement
# rate is computed over, nor count toward Step 1's exit criterion. That is the
# whole reason for the separate store; the schema's description carries the
# argument in full.
#
# Usage: priest_record_operation <run> <op> <reason> [note]
# Writes one row to "$(priest_setting repo_store .priest)/operations.jsonl".
# Returns 0 on success, non-zero if the row could not be written. The CALLER
# decides whether that is fatal — for both current callers it is not, because
# the operator action itself has already happened and failing the command after
# the fact would report a rollback that did not occur.
priest_record_operation() {
  local run="$1" op="$2" reason="$3" note="${4:-}" store row
  case "$op" in
    amend-directive|withhold) ;;
    # Refused rather than written, and refused HERE rather than at the call site:
    # the same closed-vocabulary rule bin/priest-final-review applies to its
    # verdicts, for the same reason. An out-of-vocabulary op that got stored is
    # how `decisions.schema.json`'s enum came to be missing three values that
    # were being written to it.
    *) priest_die "priest_record_operation: unknown op '$op' — add it to lib/schema/operations.schema.json, here, and to tests/lifecycle-skills.test.sh in one commit" ;;
  esac

  store="$(priest_setting repo_store .priest)"
  [ -d "$store" ] || mkdir -p "$store" 2>/dev/null || return 1

  # `operator` is $USER or null — never the "unknown" string. An empty or unset
  # environment is an absence, and the string form is the one shape that reads as
  # a value downstream.
  row="$(jq -c -n \
    --arg at "$(date -u +'%Y-%m-%dT%H:%M:%SZ')" \
    --arg run "$run" --arg op "$op" --arg reason "$reason" --arg note "$note" \
    --arg operator "${USER:-}" \
    '{schema: 1, at: $at, run: $run, op: $op, reason: $reason,
      operator: (if ($operator | length) > 0 then $operator else null end),
      note: (if ($note | length) > 0 then $note else null end)}')" || return 1

  printf '%s\n' "$row" >> "$store/operations.jsonl"
}
