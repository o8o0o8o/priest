#!/usr/bin/env bash
# Error capture, and the three ways a command stops.
#
# Part of the priest shell library. Sourced by lib/priest-lib.sh, which is the
# umbrella every command loads; nothing sources this file directly.
#
# shellcheck shell=bash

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
# Redaction is applied HERE, at write time, and not where the arguments are
# stashed. The stash is a bare array assignment inside the trap installer, on the
# hot path of every command; putting a jq call there would make the cost of
# arming the recorder proportional to the arguments of runs that never fail. It
# also has to stay bare so `"$@"` survives verbatim — an element containing a
# newline is exactly what the `--args` encoding below exists to keep intact, and
# scrubbing before encoding would be scrubbing the thing before it is safe to
# split.
#
# WHAT THIS IS FOR. errors.jsonl is written on a failure, and `priest-config set
# telemetry_token <value>` or `priest-send --token <value>` puts a live credential
# in argv. The file is local and gitignored, which is not the same as harmless: it
# is read by a human debugging, copied into an issue, and passed to `priest-send`
# under `--identified`. A secret in cleartext there outlives the command that
# typed it.
#
# Two shapes are redacted, and only the VALUE in each. `--flag=value` keeps its
# flag so the row still says which option was given, and a value that FOLLOWS a
# secret-named argument is replaced whole. The predicate matches a bare key too
# (`set telemetry_token <value>`), because the settings CLI names its keys
# positionally rather than as flags.
PRIEST_ARGV_SCRUB_JQ='
def _secret_name:
  # `route` is in this alternation for a DIFFERENT reason from the rest, and the
  # difference is worth keeping. The others are credentials. A route is a scenario
  # a HUMAN typed (R53), which puts it in the same class as a run title rather than
  # a secret — but the treatment it needs is identical, so it belongs in the one
  # predicate both argv_secrets and scrub_argv read rather than in a second
  # derive-then-delete pipeline of its own. There was one: bin/priest-send grew a
  # copy that omitted the LONGEST-FIRST sort and the length floor below, and both
  # omissions became leaks — a prefix pair shipping its tail, and a one-character
  # value destroying the message. Two copies of this shape drift; one does not.
  #
  # ANCHORED AT THE END, no trailing characters. Unanchored, this matched
  # `--tokens` — the boolean flag in bin/priest-progress that takes no value —
  # and redacted whatever argument came next, destroying the field the row is
  # recorded to be grouped on.
  test("^(--)?[A-Za-z0-9._-]*(token|secret|password|passwd|api[-_]?key|route)$"; "i");
# The raw secret VALUES this argv carries. Same predicate, same two shapes, so
# what gets redacted in argv and what gets removed from the rest of the row are
# decided in one place rather than two.
def argv_secrets:
  . as $a
  | [ range(0; ($a | length)) as $i
      | $a[$i] as $v
      | if ($v | type) != "string" then empty
        elif ($v | test("^--[A-Za-z0-9._-]*(token|secret|password|passwd|api[-_]?key|route)[A-Za-z0-9._-]*="; "i"))
          then ($v | sub("^[^=]*="; ""))
        elif ($i > 0 and ($a[$i - 1] | type) == "string" and ($a[$i - 1] | _secret_name)
              and ($v | test("^--") | not))
          then $v
        else empty end ]
  # LONGEST FIRST, and it has to be. `unique` sorts ascending, so where one
  # secret is a prefix of another the short one was removed first and the long
  # one left its tail behind in cleartext — a partial credential on a row whose
  # neighbours read [redacted], which is the shape this whole change exists to
  # prevent.
  #
  # The length floor is a stated limit, not a guess. Removing every occurrence of
  # a one- or two-character string turns "unknown argument" into
  # "unknown [redacted]rgument" and destroys the diagnostic the row is written to
  # carry, and no credential is that short. A short value is therefore left in
  # `message` and `cmd` — it is still redacted in `argv`, which is where a secret
  # actually arrives.
  | map(select(length >= 6)) | unique | sort_by(length) | reverse;
def scrub_argv:
  . as $a
  | [ range(0; ($a | length)) as $i
      | $a[$i] as $v
      | if ($v | type) != "string" then $v
        elif ($v | test("^--[A-Za-z0-9._-]*(token|secret|password|passwd|api[-_]?key|route)[A-Za-z0-9._-]*="; "i"))
          then ($v | sub("=.*$"; "=[redacted]"))
        elif ($i > 0 and ($a[$i - 1] | type) == "string" and ($a[$i - 1] | _secret_name)
              # A value that is itself a flag is not the secret — it is the NEXT
              # option, and the secret flag was given without one. `--token
              # --json` used to redact `--json`.
              and ($v | test("^--") | not))
          then "[redacted]"
        else $v end ];
'

# The raw secret values in the stashed argv, as a JSON array. Used to strip them
# from the row's other string fields; never written anywhere itself.
priest_argv_secrets_json() {
  local out
  if out="$(jq -nc "$PRIEST_ARGV_SCRUB_JQ"'$ARGS.positional | argv_secrets' --args -- ${PRIEST_ERR_ARGV_ARR[@]+"${PRIEST_ERR_ARGV_ARR[@]}"} 2>/dev/null)" \
     && [ -n "$out" ]; then
    printf '%s' "$out"; return 0
  fi
  printf '%s\n' ${PRIEST_ERR_ARGV_ARR[@]+"${PRIEST_ERR_ARGV_ARR[@]}"} \
    | jq -Rsc "$PRIEST_ARGV_SCRUB_JQ"'rtrimstr("\n") | (if . == "" then [] else split("\n") end) | argv_secrets' 2>/dev/null \
    || printf '[]'
}


priest_argv_json() {
  local out
  # `--` is load-bearing: without it jq parses the first argument that starts with a
  # dash as one of its OWN options and exits 2 — and priest's arguments all start
  # with a dash, so the `--args` path failed for every real invocation and quietly
  # took the lossy fallback. A fallback that is always taken is not a fallback.
  if out="$(jq -nc "$PRIEST_ARGV_SCRUB_JQ"'$ARGS.positional | scrub_argv' --args -- ${PRIEST_ERR_ARGV_ARR[@]+"${PRIEST_ERR_ARGV_ARR[@]}"} 2>/dev/null)" \
     && [ -n "$out" ]; then
    printf '%s' "$out"; return 0
  fi
  printf '%s\n' ${PRIEST_ERR_ARGV_ARR[@]+"${PRIEST_ERR_ARGV_ARR[@]}"} \
    | jq -Rsc "$PRIEST_ARGV_SCRUB_JQ"'rtrimstr("\n") | (if . == "" then [] else split("\n") end) | scrub_argv' 2>/dev/null \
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

  # WHAT `err` CAN AND CANNOT MEAN HERE, because the log was read as if it meant
  # more than it does. No command in bin/ sets `set -e` — deliberately, so a
  # reading continues past a source it could not parse. The ERR trap therefore
  # fires on every non-zero status outside a condition context, whether or not the
  # author expected it, and a sample of the log came back dominated by
  # `X="$(collect | jq …)"` assignments over absent stores and by bare `return N`.
  # So a row is a DEFECT CANDIDATE, not a proven defect, and the honest reading of
  # `err` is "a command returned non-zero where no inline guard was written".
  #
  # One subset is decidable and is dropped rather than published: a bare `return`
  # or `exit` IS the author's control flow — the statement itself is what the
  # author wrote to leave, not a command that failed underneath them. Everything
  # else stays, because an assignment whose substitution failed may be either, and
  # a recorder that guessed would drop real defects to make its own rate look
  # cleaner.
  if [ "$kind" = "err" ]; then
    case "$cmd" in
      return|return\ *|exit|exit\ *) PRIEST_ERR_RECORDING=0; return 0 ;;
    esac
  fi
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
    # broke on. `argv` is the part that can carry one, and the two things it can
    # carry are scrubbed in DIFFERENT PLACES, deliberately:
    #
    #   a SECRET is redacted here, by priest_argv_json, before the row is written.
    #     A credential in cleartext on disk outlives the command that typed it,
    #     and this file being gitignored is not the same as it being harmless.
    #   a PATH is left alone here and scrubbed at the send boundary. This file is
    #     identified on disk by the same rule that keeps decisions.jsonl
    #     identified and gitignored, and a local reader wants the real path.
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
      --argjson secrets "$(priest_argv_secrets_json)" \
      '
      # ARGV IS NOT THE ONLY FIELD ON THIS ROW BUILT FROM AN ARGUMENT, and for a
      # while it was the only one scrubbed. `priest-send --token=<value>` is not a
      # form that parser accepts, so it falls through to
      # `priest_die "unknown argument: $1"` and the whole argument — value
      # included — lands in `message`, on the same row whose `argv` reads
      # "[redacted]". A row that looks scrubbed and is not is worse than one that
      # never claimed to be: the redacted neighbour is what tells a reader it is
      # safe to paste.
      #
      # Removed by VALUE rather than by pattern. The values come from the same
      # predicate that redacts argv, so there is no second idea of what a secret
      # is, and no prose heuristic that would mangle an ordinary message. `/` and
      # `join` split on a literal — jq has no literal-replace, and building a
      # regex out of a credential is its own hazard.
      def desecret:
        if type == "string"
        then reduce $secrets[] as $s (.; . / $s | join("[redacted]"))
        else . end;
      {ts: $ts, kind: $kind, command: $command, version: (if $version == "" then null else $version end),
        # `cmd` is scrubbed too, and this line is DELIBERATELY UNTESTED because
        # nothing can currently reach it: $BASH_COMMAND is the unexpanded command
        # text, which the assertion "cmd survives intact — unexpanded text names
        # what broke, not where" already holds, so an argv value cannot appear
        # here. It stays because that property belongs to bash rather than to
        # this file — an `eval` of an expanded string, or a future change to what
        # this field records, would carry a secret with nothing else to stop it.
        # A mutation pass will report it as a survivor; that is expected.
        os: $os, exit: $exit, line: $line, func: $fn, cmd: ($cmd | desecret),
        message: (if $msg == "" then null else ($msg | desecret) end),
        argv: $argv, cwd: $cwd}')" || {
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
