#!/usr/bin/env bash
# enforce-step-entry.sh — a step that starts with a tool call must have been entered.
#
# Registered as a PreToolUse hook on Agent, Task and Skill. During an ACTIVE run
# (STATE.json present, approved, not done) it blocks the call that starts a step
# while the run's `phase` is still EARLIER than that step on the ladder, and says
# which `hooks/step.sh enter` command to run first. The model runs it and retries.
#
# WHY. Measured over 16 approved runs' transcripts, the phase was written before a
# step's first action in 17 of 26 transitions, and at Gate A in 4 of 10: the
# verifier was spawned and `gate-a` recorded one or two calls later. A hand-written
# phase is a request nothing checked. These three calls are the ones every run
# makes and a hook can see, so they are where the order is enforced:
#
#   task-execution-verifier spawn, mode: "completeness"   → gate-a
#   task-execution-verifier spawn, mode: "adversarial"    → gate-b
#   priest-crusher-code-review / -security-review skill   → review
#
# EARLIER, NOT EQUAL. A later phase is allowed through: a Gate B fix loop that
# re-runs the review, or a post-PR bot-review round, legitimately calls an earlier
# step's tool without leaving its own phase. What is refused is the measured
# failure — the tool of a step the run has not reached yet.
#
# A verifier spawn that names neither mode is refused during a run, because the
# hook cannot tell which gate it starts and the agent needs the mode anyway
# (agents/task-execution-verifier.md, "Mode dispatch").
#
# NOT SEEN: a `general-purpose` stand-in for the verifier (the degradation ladder
# in references/phase-3-gates.md), and every step whose work starts in the main
# thread with no call of its own — execute, self-verify, handover. Those are held
# by the spec's "enter with step.sh first" rule alone.
#
# FAIL POLICY: fail OPEN on everything that is not a match inside a readable,
# approved, in-flight run — no jq, no state, unparseable state, a phase not on the
# ladder, any other tool or skill. This is a sequencing guard, not a safety gate;
# blocking every subagent in every repo because jq is missing would get the hook
# disabled, and then it guards nothing.

set -uo pipefail

input="$(cat)"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd)"
command -v jq >/dev/null 2>&1 || exit 0
# shellcheck source=/dev/null
. "$SCRIPT_DIR/lib/resolve-run-state.sh" 2>/dev/null || exit 0

LADDER="define execute self-verify gate-a review gate-b handover bot-review preview external release done"

ladder_index() { # <phase> → its 0-based position, or nothing when off the ladder
  local i=0 p
  for p in $LADDER; do
    [ "$p" = "$1" ] && { printf '%s\n' "$i"; return 0; }
    i=$((i + 1))
  done
  return 1
}

tool="$(printf '%s' "$input" | jq -r '.tool_name // ""' 2>/dev/null)"
step=""
case "$tool" in
  Agent|Task)
    agent="$(printf '%s' "$input" | jq -r '.tool_input.subagent_type // ""' 2>/dev/null)"
    case "$agent" in task-execution-verifier|*:task-execution-verifier) ;; *) exit 0 ;; esac
    mode="$(printf '%s' "$input" | jq -r '
      (.tool_input.prompt // "") | (capture("mode\\W{0,4}(?<m>completeness|adversarial)").m // "")' 2>/dev/null)"
    case "$mode" in
      completeness) step="gate-a" ;;
      adversarial)  step="gate-b" ;;
      *)            step="unnamed" ;;
    esac
    ;;
  Skill)
    skill="$(printf '%s' "$input" | jq -r '.tool_input.skill // ""' 2>/dev/null)"
    case "$skill" in
      priest-crusher-code-review|*:priest-crusher-code-review) step="review" ;;
      priest-crusher-security-review|*:priest-crusher-security-review) step="review" ;;
      *) exit 0 ;;
    esac
    ;;
  *) exit 0 ;;
esac

rrs_resolve_state "$input"
state="$RRS_STATE"
[ -f "$state" ] || exit 0
jq -e 'type == "object" and .approved == true and (.phase // "") != "done"' "$state" >/dev/null 2>&1 || exit 0
phase="$(jq -r '.phase // ""' "$state" 2>/dev/null)"

if [ "$step" = "unnamed" ]; then
  printf 'Blocked by priest-crusher-plugin: this spawns task-execution-verifier without naming its mode.\nStart the prompt with mode: "completeness" (Gate A) or mode: "adversarial" (Gate B), then retry.\n' >&2
  exit 2
fi

have="$(ladder_index "$phase")" || exit 0
need="$(ladder_index "$step")" || exit 0
[ "$have" -lt "$need" ] || exit 0

printf 'Blocked by priest-crusher-plugin: this call starts %s, but the run has not entered it (phase is still "%s").\nRun first:  bash "%s/step.sh" enter %s\nthen retry this call.\n' \
  "$step" "$phase" "$SCRIPT_DIR" "$step" >&2
exit 2
