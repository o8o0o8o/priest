#!/usr/bin/env bash
# priest-gc-nudge.sh — the third trigger priest installs. A SessionStart notice when
# this clone has worktrees that look reclaimable, pointing at `/priest-gc`, which does
# the sizing and the confirmed removal. It NEVER deletes anything.
#
# WHY IT IS PRIEST'S. It was the plugin's, and reaching across for its own thresholds:
# the nine `worktree_stale_days_*` keys moved to `bin/priest-config` with `priest-gc`,
# so the hook read two settings sources in a fixed order, guarded a `priest-config`
# fork twice, and carried three comment blocks explaining which half answered what.
# All of that was the seam being in the wrong place. Here there is one source.
#
# THE BOUND IS THE ONE EVERY TRIGGER IS HELD TO, and this satisfies it more cheaply
# than the notice it joins (see `hooks/priest-notify.sh` for the argument in full):
#
#   1. IT MAY NOT DECIDE. It writes no `decisions.jsonl` row and calls nothing that
#      does. It reports a count; the reclaiming is a command a human runs.
#   2. IT MAY NOT TRANSMIT. It never calls `priest-send`. No network and no `gh` —
#      which is also why it cannot see PR-merge state, and says "look" rather than
#      "these are dead".
#   3. IT MAY NOT WRITE A RUN'S STATE. It opens no run. Its only write is the throttle
#      stamp beside the git common dir, which is not a run and holds nothing a run
#      reads.
#
# DELIBERATELY CHEAP, because a SessionStart hook that is slow makes every session
# worse, including the ones with nothing to do with priest. LOCAL git only: no `du`
# (a multi-GB node_modules scan is seconds of I/O) and no network. Every error path
# exits 0 with no output, and the throttle is per clone — keyed to the git common dir,
# so one repo's nudge never suppresses another's.
#
# Test seams (harmless in production):
#   PRIEST_NUDGE_SKIP_THROTTLE=1   bypass the throttle
#   PRIEST_NUDGE_OUTPUT=plain      emit the bare one-line notice, not SessionStart JSON
#   --plain                        the same, as an argument
#   PRIEST_NOW=<epoch>             override "now", so age arithmetic is deterministic

set -uo pipefail

# EVERY EXIT IS 0. `set -e` is deliberately absent so a failing command falls through
# rather than ending the script, and every deliberate exit below is 0. A trigger's
# failure mode must be silence, never a broken session.
emit_silent() { exit 0; }

PLAIN=0
case "${1:-}" in --plain) PLAIN=1 ;; esac
[ "${PRIEST_NUDGE_OUTPUT:-}" = "plain" ] && PLAIN=1

# --- one settings source ------------------------------------------------------
# `priest-config` needs jq, and it calls `priest_require jq` at file scope — so on a
# jq-less host EVERY subcommand fails, not just the ones that parse. Probe with a key
# the registry certainly declares: if that cannot be answered, every threshold below
# would silently fall to a built-in and this hook would advise reclaiming work that is
# not stale, while `priest-gc` itself refuses to run for the same reason. A notice
# nobody can act on is worse than no notice.
command -v priest-config >/dev/null 2>&1 || emit_silent
[ -n "$(priest-config get worktree_stale_days_default 2>/dev/null)" ] || emit_silent

setting() { priest-config get "$1" 2>/dev/null; }

# `worktree_stale_days_<type>` is built from a branch name, so `hotfix/x` asks for a key
# that is not registered — and `priest-config get` DIES on one, writing a row into the
# error log on every session start in every clone. Membership is read from the registry
# once, and asked for only for keys that are in it.
REGISTERED="$(priest-config keys 2>/dev/null \
  | awk '$1 ~ /^worktree_stale_days_/ { print $1 }' | tr '\n' ' ')"
# THE PROBE ABOVE GUARDS `get`, AND THE THRESHOLDS COME FROM `keys`. A config that answers
# one and not the other leaves this list empty, every per-type threshold falls back to the
# default, and the longer-lived types — feat/ and refactor/ at 30 days — silently become
# 14. The hook would then advise reclaiming work that is not stale, which is the one thing
# the whole guard above exists to prevent. Same failure, one level down.
[ -n "$REGISTERED" ] || emit_silent

# --- must be in a git repo ----------------------------------------------------
command -v git >/dev/null 2>&1 || emit_silent
COMMON="$(git rev-parse --git-common-dir 2>/dev/null)" || emit_silent
[ -n "$COMMON" ] || emit_silent
COMMON="$(cd "$COMMON" 2>/dev/null && pwd -P)" || emit_silent

# --- master switch ------------------------------------------------------------
[ "$(setting worktree_cleanup_nudge)" = "true" ] || emit_silent

now="${PRIEST_NOW:-$(date +%s 2>/dev/null || echo 0)}"
case "$now" in ''|*[!0-9]*) now=0 ;; esac

# --- throttle (per clone) -----------------------------------------------------
STAMP="$COMMON/priest-gc-nudge-stamp"
throttle_h="$(setting worktree_cleanup_throttle_hours)"
case "$throttle_h" in ''|*[!0-9]*) throttle_h=24 ;; esac
if [ "${PRIEST_NUDGE_SKIP_THROTTLE:-}" != "1" ] && [ -f "$STAMP" ] && [ "$now" -gt 0 ]; then
  last="$(cat "$STAMP" 2>/dev/null || echo 0)"
  case "$last" in ''|*[!0-9]*) last=0 ;; esac
  if [ "$last" -gt 0 ] && [ $((now - last)) -lt $((throttle_h * 3600)) ]; then
    emit_silent
  fi
fi

# --- the default branch tip, for the local ancestry check ---------------------
def_ref=""
for c in origin/main origin/master main master; do
  if git rev-parse --verify --quiet "$c" >/dev/null 2>&1; then def_ref="$c"; break; fi
done

# Matched by toplevel, so launching from a subdirectory still matches.
cur_top="$(git rev-parse --show-toplevel 2>/dev/null || true)"
[ -n "$cur_top" ] && cur_top="$(cd "$cur_top" 2>/dev/null && pwd -P || true)"

# --- enumerate worktrees, classify (LOCAL signals only) -----------------------
reclaimable=0 merged_n=0 stale_n=0
wt_path="" wt_branch="" wt_head=""
wt_branch_detached="__DETACHED__"
flush() {
  [ -n "$wt_path" ] || return 0
  case "$wt_path" in */.claude/worktrees/*) ;; *) return 0 ;; esac   # ours only
  local br="${wt_branch#refs/heads/}"
  [ -n "$br" ] && [ "$br" != "$wt_branch_detached" ] || return 0     # skip detached
  local top; top="$(cd "$wt_path" 2>/dev/null && pwd -P || true)"
  [ -n "$top" ] && [ "$top" = "$cur_top" ] && return 0               # never the current one
  # Dirty is never reclaimable in a nudge: uncommitted work is exactly what a person
  # would lose, and the nudge cannot ask.
  git -C "$wt_path" diff --quiet 2>/dev/null && git -C "$wt_path" diff --cached --quiet 2>/dev/null || return 0
  [ -z "$(git -C "$wt_path" ls-files --others --exclude-standard 2>/dev/null | head -1)" ] || return 0
  if [ -n "$def_ref" ] && git merge-base --is-ancestor "$wt_head" "$def_ref" 2>/dev/null; then
    reclaimable=$((reclaimable + 1)); merged_n=$((merged_n + 1)); return 0
  fi
  # Unmerged: stale only if its last commit is older than the type's threshold.
  local ct age_days type days
  ct="$(git -C "$wt_path" log -1 --format=%ct 2>/dev/null)"
  case "$ct" in ''|*[!0-9]*) return 0 ;; esac
  [ "$now" -gt 0 ] || return 0
  age_days=$(( (now - ct) / 86400 ))
  type="${br%%/*}"
  days=""
  case " $REGISTERED " in
    *" worktree_stale_days_${type} "*) days="$(setting "worktree_stale_days_${type}")" ;;
  esac
  # THE SAME LADDER bin/priest-gc:234 CLIMBS, and it has to be: the nudge's whole
  # output is "run /priest-gc", so a threshold the two disagree on advises reclaiming
  # work the engine considers live. A non-numeric per-type value falls back to the
  # DECLARED DEFAULT — a real registered value — before it falls back to the literal,
  # which is the step this had skipped. Silent where priest-gc warns: a hook may notify
  # about worktrees and has no business printing a config complaint into a session.
  case "$days" in
    ''|*[!0-9]*) days="$(setting worktree_stale_days_default)" ;;
  esac
  case "$days" in ''|*[!0-9]*) days=14 ;; esac
  if [ "$age_days" -gt "$days" ]; then
    reclaimable=$((reclaimable + 1)); stale_n=$((stale_n + 1))
  fi
}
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

if [ "${PRIEST_NUDGE_SKIP_THROTTLE:-}" != "1" ] && [ "$now" -gt 0 ]; then
  printf '%s\n' "$now" > "$STAMP" 2>/dev/null || true
fi

parts=""
[ "$merged_n" -gt 0 ] && parts="$merged_n merged"
[ "$stale_n" -gt 0 ] && parts="${parts:+$parts, }$stale_n stale"
msg="priest: $reclaimable worktree(s) look reclaimable (${parts}) — run /priest-gc to review sizes and reclaim disk (nothing is deleted without your confirmation). Silence this with \`priest-config set worktree_cleanup_nudge false\`."

if [ "$PLAIN" = "1" ]; then
  printf '%s\n' "$msg"
  exit 0
fi
ctx="This clone has $reclaimable worktree(s) that look reclaimable ($parts). Suggest the user run /priest-gc to see per-worktree disk sizes and safely reclaim them (branch refs preserved). Do not delete anything without the user asking."
if command -v jq >/dev/null 2>&1; then
  jq -cn --arg m "$msg" --arg c "$ctx" \
    '{systemMessage:$m, hookSpecificOutput:{hookEventName:"SessionStart", additionalContext:$c}}' 2>/dev/null \
    || printf '%s\n' "$msg"
else
  printf '%s\n' "$msg"
fi
exit 0
