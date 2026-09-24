#!/usr/bin/env bash
# inject-step-rules.sh — hands a step's custom rules to the call that runs it.
#
# Registered as a PreToolUse hook on Agent, Task and Skill. `step.sh enter` already
# prints a phase's rules into the main thread; this hook covers the two places that
# output cannot reach, because the work happens in another context:
#
#   the verifier spawn (Gate A / Gate B)   the rules are appended to the spawn
#                                          prompt through `updatedInput`, so the
#                                          subagent reads them as part of its brief
#   the code- or security-review skill     the rules are added as context through
#                                          `additionalContext`, in whichever
#                                          context invoked the skill — the review
#                                          subagent, or the main thread
#
# Which call starts which step is hooks/lib/step-call.sh, shared with
# enforce-step-entry.sh so the two cannot disagree. The rules themselves come from
# hooks/rules.sh, which prints nothing unless `custom_rules_enabled` is true.
#
# NEVER APPROVES. The output carries no `permissionDecision`, so a rewritten spawn
# still goes through the permission system exactly as it would have — verified
# live: the rewrite reaches the subagent in the default permission mode without it.
#
# FAIL POLICY: fail OPEN, and silently. Every path exits 0; a missing jq, an
# unreadable setting or an empty rules directory leave the call exactly as it was.

set -uo pipefail

input="$(cat)"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd)"
command -v jq >/dev/null 2>&1 || exit 0
# shellcheck source=/dev/null
. "$SCRIPT_DIR/lib/step-call.sh" 2>/dev/null || exit 0

step="$(step_of_call "$input")"
case "$step" in gate-a|gate-b|review) ;; *) exit 0 ;; esac

cwd="$(printf '%s' "$input" | jq -r '.cwd // ""' 2>/dev/null)"
[ -d "$cwd" ] || cwd="$PWD"
rules="$(bash "$SCRIPT_DIR/rules.sh" show "$step" --repo "$cwd" 2>/dev/null)" || exit 0
[ -n "$rules" ] || exit 0

if [ "$step" = "review" ]; then
  jq -n --arg r "$rules" \
    '{hookSpecificOutput: {hookEventName: "PreToolUse", additionalContext: $r}}' 2>/dev/null
else
  printf '%s' "$input" | jq --arg r "$rules" \
    '{hookSpecificOutput: {hookEventName: "PreToolUse",
       updatedInput: (.tool_input + {prompt: ((.tool_input.prompt // "") + "\n\n" + $r)})}}' 2>/dev/null
fi
exit 0
