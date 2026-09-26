#!/usr/bin/env bash
# priest-metrics-mark.sh — the fourth trigger priest installs. It timestamps when
# a priest or priest-crusher skill starts and when the turn running it ends, so
# EVERY run is measured — a direct `/priest-crusher`, a code review, a QA pass —
# and not only the transitions a `/priest` dispatch records.
#
# WHY IT EXISTS. Marks used to be written only by `priest-dispatch --stage-done`.
# The first stage of a pipeline therefore never got a `start`, a run outside
# `/priest` got nothing, and `priest-send` answered "no run has a closed span"
# on a machine that had done plenty of work.
#
# THE BOUND. It may not decide and it may not transmit — it never calls
# `priest-send`; egress is `priest-send`, typed by a human or run silently by the
# `/priest` closing step while `send` is `always` or `per-run`, and never by a
# hook (`send=never` stops it). It writes no run's state.
# What it does write is the local metrics store, and it writes nothing itself:
# every write is `priest-metrics session`'s, which owns the pairing state. The
# three events it hears:
#
#   UserPromptSubmit  `/priest…` typed as the first line   -> begin --new
#                     any other prompt                     -> resume
#   PreToolUse/Skill  a priest skill the model invoked     -> begin
#   Stop              the turn ended                       -> pause
#
# FAILING MUST COST NOTHING. Two of those events fire on every prompt and every
# turn in every repo. Exit 0 on every path, print nothing, and reject cheaply
# before any subprocess when this session has nothing open.

set -uo pipefail

input="$(cat 2>/dev/null || true)"

_self="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)"
METRICS="$_self/../bin/priest-metrics"
[ -x "$METRICS" ] || exit 0

# THE CHEAP REJECT. A payload with no "priest" in it can only matter to a session
# that already has an open run, and no open run anywhere means no file in the
# sessions dir — both checks are pure shell.
case "$input" in
  *priest*) ;;
  *) _sd="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/priest/metrics-sessions"
     set -- "$_sd"/*.json
     [ -e "$1" ] || exit 0 ;;
esac

command -v jq >/dev/null 2>&1 || exit 0
command -v priest-config >/dev/null 2>&1 && \
  [ "$(priest-config get metrics_marks 2>/dev/null || echo on)" = "off" ] && exit 0

event="$(printf '%s' "$input" | jq -r '.hook_event_name // empty' 2>/dev/null)"
sid="$(printf '%s' "$input" | jq -r '.session_id // empty' 2>/dev/null | tr -cd 'A-Za-z0-9_-')"
[ -n "$sid" ] || exit 0

# The same allow list the banner keys on: priest's own skills and the plugin's.
ours() { case "$1" in priest|priest-*) return 0 ;; *) return 1 ;; esac; }

case "$event" in
  UserPromptSubmit)
    prompt="$(printf '%s' "$input" | jq -r '.prompt // empty' 2>/dev/null)"
    skill="$(printf '%s' "$prompt" | sed -n '1s|^/\([A-Za-z0-9_:-]\{1,64\}\).*|\1|p')"
    skill="${skill##*:}"
    if [ -n "$skill" ] && ours "$skill"; then
      "$METRICS" session --session "$sid" --begin "$skill" --new >/dev/null 2>&1
    else
      "$METRICS" session --session "$sid" --resume >/dev/null 2>&1
    fi ;;
  PreToolUse)
    skill="$(printf '%s' "$input" | jq -r '.tool_input.skill // empty' 2>/dev/null)"
    skill="${skill##*:}"
    [ -n "$skill" ] && ours "$skill" && \
      "$METRICS" session --session "$sid" --begin "$skill" >/dev/null 2>&1 ;;
  Stop)
    "$METRICS" session --session "$sid" --pause >/dev/null 2>&1 ;;
esac

exit 0
