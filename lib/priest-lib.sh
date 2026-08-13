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
PRIEST_PINNED_PLUGIN_VERSION="0.32.0"
PRIEST_PINNED_PLUGIN_COMMIT="109ee6a"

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
#
# An explicitly set PRIEST_PLUGIN_ROOT is a PIN, not a hint. If it does not carry
# the enumerator, resolution fails rather than quietly falling through to the
# sibling dev checkout or the cache. Silently using a different plugin than the
# one someone named is the same defect `--loaded` was added to fix: the tool
# reporting on a version that is not the one in play.
#
# It also made a regression test pass by accident of geography. The "unlocatable
# plugin fails the send" case set PRIEST_PLUGIN_ROOT to a nonexistent path and
# expected failure — which happened only on a checkout with no
# ../auto-task-plugin beside it. In the real repo the probe below found the
# sibling and the send succeeded, so the assertion held in a worktree and failed
# at home. A test whose result depends on where the clone sits is not testing
# what it says.
priest_plugin_root() {
  local c
  if [ -n "${PRIEST_PLUGIN_ROOT:-}" ]; then
    if [ -f "$PRIEST_PLUGIN_ROOT/hooks/auto-task-resume-list.sh" ]; then
      ( cd "$PRIEST_PLUGIN_ROOT" && pwd )
      return 0
    fi
    return 1
  fi
  for c in \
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

# Seconds since a run's STATE.json was last WRITTEN, or -1 if that cannot be read.
#
# This is the only truthful "is the run moving right now" signal, and it is
# deliberately NOT the enumerator's last_activity_ts. That field is
# `(($lastat | fromdateiso8601?) // $mtime)` (auto-task-resume-list.sh:130) — it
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
