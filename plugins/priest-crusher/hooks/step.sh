#!/usr/bin/env bash
# step.sh — the one action that enters a pipeline step.
#
# NOT a hook. The orchestrator runs it on entry to every phase instead of writing
# `phase` into STATE.json by hand.
#
# WHY THIS EXISTS. The spec said "on entry, set `phase`" for every phase, and runs
# did not reliably do it: measured over 16 approved runs' transcripts, the phase was
# written before the step's first action in 17 of 26 transitions. Gate A was the
# worst at 4 of 10 — the run spawned the verifier and recorded `gate-a` one or two
# calls later. Nothing enforced the write, and a hand-written phase has no call a
# hook can see, so a step that starts in the main thread had no distinct action at
# all. This command is that action: one call per step, with one name, that a hook
# can require (hooks/enforce-step-entry.sh) and anything later can extend.
#
# What `enter` writes, and nothing else:
#   - `phase`                = <step>
#   - `expected_next_action` = "auto-continue" on an approved run, null on `done`,
#                              untouched before approval (Phase 1 owns its yields)
# Then it stamps the run clock, so the phase log beside the state records the
# boundary at entry instead of at whichever Bash call happens to come next.
#
# The write is atomic (temp file in the same directory, then mv), and a state
# file that does not parse is refused, never rewritten — a truncated STATE.json
# turned into a valid one would erase the run's own record of itself.
#
# Usage:
#   step.sh enter <step> [--state <STATE.json>]   default: this branch's run state
#   step.sh steps                                 the valid step names, one per line
#
# Exit: 0 entered · 2 usage or unknown step · 3 no run state, or unreadable.
# Prints `entered <step>` on success, then the step's custom rules when the
# project has them turned on (hooks/rules.sh) — follow what it prints.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)"

# The phase vocabulary, in ladder order. It is the `phase` enum in SKILL.md's
# state file block, and tests/step-entry.test.sh fails when the two disagree.
STEPS="define execute self-verify gate-a review gate-b handover bot-review preview external release done"

die() { printf 'step.sh: %s\n' "$2" >&2; exit "$1"; }

cmd="${1:-}"
case "$cmd" in
  steps) printf '%s\n' $STEPS; exit 0 ;;
  enter) shift ;;
  *) die 2 "usage: step.sh enter <step> [--state <STATE.json>] | step.sh steps" ;;
esac

step="${1:-}"; shift || true
[ -n "$step" ] || die 2 "enter needs a step name — one of: $STEPS"
case " $STEPS " in
  *" $step "*) ;;
  *) die 2 "unknown step '$step' — one of: $STEPS" ;;
esac

state=""
while [ $# -gt 0 ]; do
  case "$1" in
    --state) state="${2:-}"; shift 2 || die 2 "--state needs a path" ;;
    *) die 2 "unknown argument '$1'" ;;
  esac
done

command -v jq >/dev/null 2>&1 || die 3 "jq is required to write the run state"

if [ -z "$state" ]; then
  # shellcheck source=/dev/null
  . "$SCRIPT_DIR/lib/resolve-run-state.sh" 2>/dev/null \
    || die 3 "cannot load lib/resolve-run-state.sh; pass --state <STATE.json>"
  rrs_resolve_state ""
  state="$RRS_STATE"
fi

[ -f "$state" ] || die 3 "no run state at $state"
jq -e 'type == "object"' "$state" >/dev/null 2>&1 \
  || die 3 "run state at $state is not a JSON object; refusing to rewrite it"

tmp="$(mktemp "$(dirname "$state")/.STATE.json.XXXXXX" 2>/dev/null)" \
  || die 3 "cannot create a temp file beside $state"
if ! jq --arg s "$step" '
      .phase = $s
      | if $s == "done" then .expected_next_action = null
        elif .approved == true then .expected_next_action = "auto-continue"
        else . end
    ' "$state" > "$tmp" 2>/dev/null; then
  rm -f "$tmp"
  die 3 "could not write the run state at $state"
fi
mv -f "$tmp" "$state" || { rm -f "$tmp"; die 3 "could not replace $state"; }

# Measurement only, and fail-open like every other caller of the clock.
# shellcheck source=/dev/null
if . "$SCRIPT_DIR/lib/run-clock.sh" 2>/dev/null; then
  rc_stamp "$(rc_clock_path "$state")" "$state" 2>/dev/null || true
fi

printf 'entered %s\n' "$step"

# The step's custom rules, when the project has turned them on. This output is
# where the main thread receives them; the reader prints nothing otherwise.
bash "$SCRIPT_DIR/rules.sh" show "$step" 2>/dev/null || true
