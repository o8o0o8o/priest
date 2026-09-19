#!/usr/bin/env bash
# Settings resolution, and the caps that bound what priest may answer.
#
# Part of the priest shell library. Sourced by lib/priest-lib.sh, which is the
# umbrella every command loads; nothing sources this file directly.
#
# shellcheck shell=bash

# THE ACTING CAPS, declared once.
#
# `answer` is the only outcome where priest acts rather than asks, and these two
# numbers are the entire bound on it: a third crash is a real problem rather than
# a flake, and a second loop-budget grant is the dispatcher deciding to keep going
# on its own. They were prose in exactly two places — skills/priest/SKILL.md 2c
# and docs/FLOW.md Step 7 — with no counter, no store and no test, so a resumed
# session started counting from zero and nothing noticed.
#
# NOTHING READS THIS TABLE TODAY, and that is the first thing to know about it. It was
# declared here rather than inline so the numbers would have one source instead of a
# copy per reader — the same reason this file sources the plugin's own lb_cap_for_tier
# instead of restating the tier caps. The reader it was declared for was
# `bin/priest-analyze`, and a test held the two prose sites against this table; both
# went at 546d6d8, when the measurement corpus was retired. So the binding disappeared
# because the reading it served was retired, not because a sweep took it.
#
# What that leaves: the numbers here and the numbers in those two documents are kept in
# step by review alone. Say so rather than let a reader assume a check is watching —
# the table is the declared source for the caps, not an enforced one.
#
# Format: <surface>=<max times priest may answer it in one run>.
PRIEST_SURFACE_CAPS="crash=2 loop-budget-ack=1"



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

  # A FIFTH LEVEL THAT NO OTHER KEY HAS: the credential file
  # ~/.claude/priest/telemetry.json, read by bin/priest-send. It is kept as its
  # own file rather than folded into config.json — it holds a bearer token, and
  # merging a credential into the file `priest-config set` writes to would put it
  # one careless `cat` from a screen share.
  #
  # But `priest-config show` claiming a value the sender does not use is the exact
  # failure `show` exists to prevent, so resolution consults it here too, below
  # config.json and above the built-in. Same order priest-send applies.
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
