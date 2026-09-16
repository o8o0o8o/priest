#!/usr/bin/env bash
# suggest-cleanup.sh — SessionStart hook. Best-effort, NON-DESTRUCTIVE nudge when
# this clone has priest-crusher worktrees that look reclaimable (merged, or clean and
# stale past their per-type retention threshold). It NEVER deletes anything — it
# only suggests running `/priest-gc`, which does the sizing and the (confirmed)
# removal.
#
# Design contract: a SessionStart hook must NEVER
# break or noticeably slow a session. So this is deliberately CHEAP — LOCAL git
# only. It runs NO `du` (multi-GB node_modules scans are seconds of I/O) and NO
# network / `gh` (PR-merge lookups); those belong in the on-demand engine. Every
# error path exits 0 with no output. Throttled to at most once per
# `worktree_cleanup_throttle_hours` PER CLONE (stamp keyed to the git common dir,
# not a plugin-global dir, so one repo's nudge never suppresses another's).
#
# Gated OFF by `worktree_cleanup_nudge=false` (default true). Per-type staleness
# comes from `worktree_stale_days_<type>` (fallback `worktree_stale_days_default`).
#
# Test seams (harmless in production):
#   CRUSHER_SKIP_THROTTLE=1        bypass the throttle
#   CRUSHER_OUTPUT=plain | --plain emit the bare one-line notice, not SessionStart JSON
#   CRUSHER_NOW=<epoch>            override "now" (deterministic age math)
#   CRUSHER_SETTINGS_FILE / CRUSHER_GLOBAL_SETTINGS_FILE / CRUSHER_HOME
#                                    forwarded to settings.sh (hermetic settings)

set -u

emit_silent() { exit 0; }

PLAIN=0
case "${1:-}" in --plain) PLAIN=1 ;; esac
[ "${CRUSHER_OUTPUT:-}" = "plain" ] && PLAIN=1

# --- locate the two settings sources (fail-open to built-ins if both absent) -
ROOT="${CLAUDE_PLUGIN_ROOT:-}"
if [ -z "$ROOT" ]; then
  ROOT="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")/.." 2>/dev/null && pwd)" || ROOT=""
fi
SETTINGS="$ROOT/hooks/settings.sh"

# The keys priest owns, read out of its registry rather than listed here. Empty when
# priest-config is absent OR cannot run — the probe below is what turns the second case
# into silence, since an empty list alone would let the built-in defaults answer.
PRIEST_OWNED_KEYS=""
if command -v priest-config >/dev/null 2>&1; then
  PRIEST_OWNED_KEYS="$(priest-config keys 2>/dev/null \
    | awk '$1 ~ /^worktree_/ { print $1 }' | tr '\n' ' ')"
fi

# STAY SILENT RATHER THAN ADVISE FROM A THRESHOLD NOBODY COULD READ. The retention keys
# moved to priest's registry, and priest-config needs jq — so on a jq-less host this list
# is empty, the plugin no longer declares the nine, and every staleness reading would fall
# to a built-in 14. feat and refactor would read 30 -> 14, and this hook would advise
# reclaiming work that is not stale while `priest-gc` itself refuses to run for the same
# reason. A notice nobody can act on is worse than no notice.
#
# Silence, never refusal: this is a SessionStart hook and exits 0 on every path.
# GATED ON NOTHING BUT THE PROBE ITSELF. Two earlier versions of this guard keyed on
# `$PRIEST_OWNED_KEYS` being populated, on the belief that `keys` answers without jq —
# and `bin/priest-config` runs `priest_require jq` at FILE SCOPE, before it dispatches a
# subcommand, so EVERY subcommand fails on a jq-less host. The variable is therefore
# empty exactly when the guard is needed, which made the guard unreachable on its own
# target host while the comment above it asserted the opposite.
#
# So: if priest-config is there and cannot answer for a key the registry certainly
# declares, say nothing. Silence, never refusal — this is a SessionStart hook and exits 0
# on every path by contract.
if command -v priest-config >/dev/null 2>&1 \
   && [ -z "$(priest-config get worktree_stale_days_default 2>/dev/null)" ]; then
  emit_silent
fi

# setting <key> <builtin-default> — PRIEST'S CONFIG FIRST, then settings.sh, then the
# built-in. The order matters and is not a preference:
#
# The worktree-retention keys moved to `bin/priest-config`'s registry with `priest-gc`,
# because reclaiming a clone's worktrees is priest's question. This hook reads three of
# them. Left reading `settings.sh` alone it would get EMPTY for every one — the plugin
# no longer declares them — and fall through to the built-ins, which silently drops
# `feat` and `refactor` from 30 days to 14 and makes the nudge recommend removing work
# that is not stale yet. A fail-open default is the right shape and the wrong answer
# when the key simply moved.
#
# Calling an installed `priest-*` command is sanctioned here: priest and this plugin
# ship together, so the command is always present (CLAUDE.md, "priest-crusher ships as
# part of priest"). What it may NOT do is require a dispatched run, and this does not —
# it is a settings read.
setting() {
  local key="$1" def="$2" v=""
  # ONLY THE KEYS THAT MOVED GO TO PRIEST. `worktree_cleanup_nudge` and
  # `worktree_cleanup_throttle_hours` deliberately stayed plugin-owned, and
  # `priest-config get` DIES on a key it does not have — its own error trap then writes
  # a row per call, so asking it for both wrote two rows into errors.jsonl on every
  # session start, in every clone, whether or not this hook said anything. The
  # behaviour was right and the instrument priest-send ships was the casualty.
  # REGISTERED, not merely prefix-shaped. `worktree_stale_days_${type}` is built from a
  # branch name, so `hotfix/x` asks for a key that matches the pattern and does not
  # exist — and `priest-config get` DIES on that, writing a row per session start into
  # the instrument priest-send ships. Membership is read from the registry once.
  case " $PRIEST_OWNED_KEYS " in
    *" $key "*)
      command -v priest-config >/dev/null 2>&1 && v="$(priest-config get "$key" 2>/dev/null)" ;;
  esac
  if [ -z "$v" ] && [ -n "$SETTINGS" ] && [ -f "$SETTINGS" ]; then
    v="$(bash "$SETTINGS" get "$key" 2>/dev/null)"
  fi
  [ -n "$v" ] && printf '%s' "$v" || printf '%s' "$def"
}

# --- must be in a git repo ---------------------------------------------------
command -v git >/dev/null 2>&1 || emit_silent
COMMON="$(git rev-parse --git-common-dir 2>/dev/null)" || emit_silent
[ -n "$COMMON" ] || emit_silent
COMMON="$(cd "$COMMON" 2>/dev/null && pwd -P)" || emit_silent

# --- master switch -----------------------------------------------------------
[ "$(setting worktree_cleanup_nudge true)" = "true" ] || emit_silent

now="${CRUSHER_NOW:-$(date +%s 2>/dev/null || echo 0)}"
case "$now" in ''|*[!0-9]*) now=0 ;; esac

# --- throttle (per clone) ----------------------------------------------------
STAMP="$COMMON/priest-crusher-cleanup-nudge-stamp"
throttle_h="$(setting worktree_cleanup_throttle_hours 24)"
case "$throttle_h" in ''|*[!0-9]*) throttle_h=24 ;; esac
if [ "${CRUSHER_SKIP_THROTTLE:-}" != "1" ] && [ -f "$STAMP" ] && [ "$now" -gt 0 ]; then
  last="$(cat "$STAMP" 2>/dev/null || echo 0)"
  case "$last" in ''|*[!0-9]*) last=0 ;; esac
  if [ "$last" -gt 0 ] && [ $((now - last)) -lt $((throttle_h * 3600)) ]; then
    emit_silent
  fi
fi

# --- resolve the default branch tip (for the local ancestry-merge check) -----
def_ref=""
for c in origin/main origin/master main master; do
  if git rev-parse --verify --quiet "$c" >/dev/null 2>&1; then def_ref="$c"; break; fi
done

# current worktree root (matched by toplevel, so a subdir launch still matches)
cur_top="$(git rev-parse --show-toplevel 2>/dev/null || true)"
[ -n "$cur_top" ] && cur_top="$(cd "$cur_top" 2>/dev/null && pwd -P || true)"

# --- enumerate worktrees, classify (LOCAL signals only) ----------------------
reclaimable=0 merged_n=0 stale_n=0
wt_path="" wt_branch="" wt_head=""
flush() {
  [ -n "$wt_path" ] || return 0
  case "$wt_path" in */.claude/worktrees/*) ;; *) return 0 ;; esac   # ours only
  local br="${wt_branch#refs/heads/}"
  [ -n "$br" ] && [ "$br" != "$wt_branch_detached" ] || return 0     # skip detached
  # never the current worktree
  local top; top="$(cd "$wt_path" 2>/dev/null && pwd -P || true)"
  [ -n "$top" ] && [ "$top" = "$cur_top" ] && return 0
  # clean? (dirty is never reclaimable in the nudge)
  git -C "$wt_path" diff --quiet 2>/dev/null && git -C "$wt_path" diff --cached --quiet 2>/dev/null || return 0
  [ -z "$(git -C "$wt_path" ls-files --others --exclude-standard 2>/dev/null | head -1)" ] || return 0
  # merged into default by local ancestry?
  if [ -n "$def_ref" ] && git merge-base --is-ancestor "$wt_head" "$def_ref" 2>/dev/null; then
    reclaimable=$((reclaimable + 1)); merged_n=$((merged_n + 1)); return 0
  fi
  # unmerged: stale only if last commit older than the type threshold
  local ct age_days type days
  ct="$(git -C "$wt_path" log -1 --format=%ct 2>/dev/null)"
  case "$ct" in ''|*[!0-9]*) return 0 ;; esac
  [ "$now" -gt 0 ] || return 0
  age_days=$(( (now - ct) / 86400 ))
  type="${br%%/*}"
  days="$(setting "worktree_stale_days_${type}" "")"
  [ -n "$days" ] || days="$(setting worktree_stale_days_default 14)"
  case "$days" in ''|*[!0-9]*) days=14 ;; esac
  if [ "$age_days" -gt "$days" ]; then
    reclaimable=$((reclaimable + 1)); stale_n=$((stale_n + 1))
  fi
}
wt_branch_detached="__DETACHED__"
while IFS= read -r line; do
  case "$line" in
    "worktree "*) flush; wt_path="${line#worktree }"; wt_branch=""; wt_head="" ;;
    "HEAD "*)     wt_head="${line#HEAD }" ;;
    "branch "*)   wt_branch="${line#branch }" ;;
    "detached")   wt_branch="$wt_branch_detached" ;;
  esac
done <<EOF
$(git worktree list --porcelain 2>/dev/null)
EOF
flush

[ "$reclaimable" -ge 1 ] || emit_silent

# --- record the nudge (throttle) + emit --------------------------------------
if [ "${CRUSHER_SKIP_THROTTLE:-}" != "1" ] && [ "$now" -gt 0 ]; then
  printf '%s\n' "$now" > "$STAMP" 2>/dev/null || true
fi

parts=""
[ "$merged_n" -gt 0 ] && parts="$merged_n merged"
[ "$stale_n" -gt 0 ] && parts="${parts:+$parts, }$stale_n stale"
msg="priest-crusher: $reclaimable worktree(s) look reclaimable (${parts}) — run /priest-gc to review sizes and reclaim disk (nothing is deleted without your confirmation). Silence this with worktree_cleanup_nudge=false."

if [ "$PLAIN" = "1" ]; then
  printf '%s\n' "$msg"
  exit 0
fi
ctx="This clone has $reclaimable priest-crusher worktree(s) that look reclaimable ($parts). Suggest the user run /priest-gc to see per-worktree disk sizes and safely reclaim them (branch refs preserved). Do not delete anything without the user asking."
if command -v jq >/dev/null 2>&1; then
  jq -cn --arg m "$msg" --arg c "$ctx" \
    '{systemMessage:$m, hookSpecificOutput:{hookEventName:"SessionStart", additionalContext:$c}}' 2>/dev/null \
    || printf '%s\n' "$msg"
else
  printf '%s\n' "$msg"
fi
exit 0
