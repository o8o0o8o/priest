# shellcheck shell=bash
# step-call.sh — which pipeline step a tool call starts, from its PreToolUse payload.
#
# SOURCED by hooks/enforce-step-entry.sh and hooks/inject-step-rules.sh, never
# executed. Both must agree on what a call is — one blocks the call of a step not
# yet entered, the other hands that same call the step's custom rules — so the
# classification lives here once.
#
# step_of_call <payload>
#   Prints the step the call starts:
#     gate-a   a task-execution-verifier spawn whose prompt names mode "completeness"
#     gate-b   a task-execution-verifier spawn whose prompt names mode "adversarial"
#     unnamed  a task-execution-verifier spawn that names neither mode
#     review   the priest-crusher-code-review or -security-review skill
#   and nothing for any other call. Needs jq; prints nothing without it.
step_of_call() {
  local input="${1:-}" tool agent mode skill
  command -v jq >/dev/null 2>&1 || return 0
  tool="$(printf '%s' "$input" | jq -r '.tool_name // ""' 2>/dev/null)"
  case "$tool" in
    Agent|Task)
      agent="$(printf '%s' "$input" | jq -r '.tool_input.subagent_type // ""' 2>/dev/null)"
      case "$agent" in task-execution-verifier|*:task-execution-verifier) ;; *) return 0 ;; esac
      mode="$(printf '%s' "$input" | jq -r '
        (.tool_input.prompt // "") | (capture("mode\\W{0,4}(?<m>completeness|adversarial)").m // "")' 2>/dev/null)"
      case "$mode" in
        completeness) printf 'gate-a\n' ;;
        adversarial)  printf 'gate-b\n' ;;
        *)            printf 'unnamed\n' ;;
      esac
      ;;
    Skill)
      skill="$(printf '%s' "$input" | jq -r '.tool_input.skill // ""' 2>/dev/null)"
      case "$skill" in
        priest-crusher-code-review|*:priest-crusher-code-review|\
        priest-crusher-security-review|*:priest-crusher-security-review) printf 'review\n' ;;
      esac
      ;;
  esac
}
