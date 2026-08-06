#!/usr/bin/env bash
# priest-lib.sh — shared helpers. Sourced, never executed.
#
# Everything here is read-only with respect to auto-task runs: nothing in this
# file writes inside a run directory.
#
# It touches exactly two plugin files, both named in docs/CONTRACT.md §1:
#   - hooks/auto-task-resume-list.sh   executed (documented read-only, exit 0 always)
#   - hooks/lib/loop-budget.sh         SOURCED, in a subshell, for lb_cap_for_tier
#
# Sourcing runs the file's top level, so it is only acceptable because that lib is
# pure function definitions. It is preferred over hardcoding the tier caps because
# the caps are hook-enforced, and a private copy would drift from the authority
# that enforces them.

# The plugin commit this repo's CONTRACT.md was verified against.
# Keep in sync with the pin table in docs/CONTRACT.md.
PRIEST_PINNED_PLUGIN_VERSION="0.29.0"
PRIEST_PINNED_PLUGIN_COMMIT="1b16e0c"

priest_repo_root() {
  cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd
}

priest_die() { printf 'priest: %s\n' "$*" >&2; exit 1; }

priest_require() {
  local missing=0 c
  for c in "$@"; do
    command -v "$c" >/dev/null 2>&1 || { printf 'priest: missing required command: %s\n' "$c" >&2; missing=1; }
  done
  [ "$missing" -eq 0 ] || exit 1
}

# Locate auto-task-plugin. A candidate counts only if it carries the read-only
# enumerator — that is the single file we depend on being executable.
priest_plugin_root() {
  local c
  for c in \
    "${PRIEST_PLUGIN_ROOT:-}" \
    "$(priest_repo_root)/../auto-task-plugin" \
    "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/marketplaces/auto-task-plugin" \
    "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/cache/auto-task-plugin"
  do
    [ -n "$c" ] || continue
    [ -f "$c/hooks/auto-task-resume-list.sh" ] || continue
    ( cd "$c" && pwd )
    return 0
  done
  return 1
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
  plugin="$(priest_plugin_root)" || priest_die "cannot locate auto-task-plugin (set PRIEST_PLUGIN_ROOT)"
  [ -d "$repo" ] || { printf '[]'; return 0; }
  ( cd "$repo" && bash "$plugin/hooks/auto-task-resume-list.sh" --json 2>/dev/null ) || printf '[]'
}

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
