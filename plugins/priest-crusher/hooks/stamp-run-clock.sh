#!/usr/bin/env bash
# stamp-run-clock.sh — stamps the run's MEASURED wall-clock from `date -u`.
#
# Registered on BOTH PreToolUse/Bash and Stop. This is PURE MEASUREMENT — it
# never blocks a tool call, never blocks a turn-end, and never influences the
# pipeline. It exists so a run's duration is something the machine observed
# rather than something the model narrated: the previous figure came from the
# first and last `state.history[].at` strings, which the model writes without
# access to a clock.
#
# WHY TWO EVENTS. `Stop` alone would stamp `created_at` at the first turn-end,
# which on this pipeline is the Phase-1 clarify or plan gate — potentially many
# minutes after the run actually started, a systematic undercount. Adding the
# PreToolUse/Bash registration means the first stamp lands on the next Bash
# command after STATE.json exists, which during branch setup is seconds away.
# Neither event type is new; both blocks already exist in hooks/hooks.json.
#
# ORDER ON `Stop` IS NOT RELIED ON. This hook is registered first in the Stop
# block, but that is cosmetic: an event's hooks are executed in PARALLEL, so array
# position is not an execution-order contract. The two row writers
# (`record-outcome.sh`, `send-telemetry.sh`) therefore call `rc_stamp` themselves
# immediately before reading, rather than racing this hook's write and recording a
# row whose `updated_at` predates the final — and typically longest — turn. This
# hook still matters for the runs neither writer touches: `record-outcome.sh`
# no-ops without an opted-in ledger and `send-telemetry.sh` no-ops with telemetry
# off, so without a Stop stamper an opted-out run's clock would never seal.
#
# The clock file, the sealing rule and the three-state duration verdict all live
# in hooks/lib/run-clock.sh; this script is only the trigger.
#
# A RUN THAT NEVER ENTERED ITS WORKTREE. When EnterWorktree refuses (a session
# started at the repo root, e.g. a dispatched subagent) the run reaches its worktree
# with a `cd <worktree> &&` prefix on every command, and the payload's `.cwd` stays
# the primary checkout. So this hook reads the prefix too, through the same
# `rrs_command_dir` the Bash gates use, and applies the same same-repo check to it.
# When the run was found that way it also records a session pointer
# (hooks/lib/session-pointer.sh), which is how the command-less Agent/Task/Skill
# hook finds the same run.
#
# EXPLICIT STAMP. `stamp-run-clock.sh --state <absolute STATE.json>` stamps that
# run's clock with no payload at all. It is what seals the clock of a run whose
# Stop event never fires — a dispatched child's turn-end is `SubagentStop`, which
# this plugin does not register — so such a run calls it after writing
# `phase: "done"`.
#
# Failure policy: FAIL OPEN, ALWAYS. Every path exits 0 and nothing is written to
# stdout (a PreToolUse hook's stdout is not a free-form channel). A missing jq, a
# missing run, an unreadable state file or a failed write all silently skip.
# `set -e` is intentionally omitted so a stray non-zero cannot abort the script
# before its final `exit 0`.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)"

# Either the run is named explicitly (`--state`) or it is resolved from the hook
# payload. Both then pass the same gates below.
from_command=0
retargeted=0
_input=""
if [ "${1:-}" = "--state" ]; then
  state="${2:-}"
  [ -n "$state" ] || exit 0
else
  # rrs_command_dir (the `cd`/`git -C` prefix) and the session pointer. Both are
  # optional: without them the hook resolves from `.cwd` alone, as it always did.
  # shellcheck source=lib/resolve-run-state.sh
  . "$SCRIPT_DIR/lib/resolve-run-state.sh" 2>/dev/null || true
  # shellcheck source=lib/session-pointer.sh
  . "$SCRIPT_DIR/lib/session-pointer.sh" 2>/dev/null || true

  # --- Resolve the project root that owns .priest/priest-crusher/<branch>/ ------------------
  # Mirrors record-outcome.sh: start from CLAUDE_PROJECT_DIR (or $PWD), resolve to
  # the git toplevel, then retarget to a same-repo linked worktree when the event
  # actually fired in one (shared git-common-dir, different toplevel; common-dirs
  # normalised via cd-into + `pwd -P`). Nested/embedded repos have their own
  # common-dir and are deliberately left alone.
  project_dir_base="${CLAUDE_PROJECT_DIR:-$PWD}"
  project_dir="$(cd "$project_dir_base" 2>/dev/null && git rev-parse --show-toplevel 2>/dev/null)"
  [ -n "$project_dir" ] || project_dir="$project_dir_base"

  [ -t 0 ] || _input="$(cat 2>/dev/null || true)"
  op_cwd=""
  if [ -n "$_input" ] && command -v jq >/dev/null 2>&1; then
    op_cwd="$(printf '%s' "$_input" | jq -r '.cwd // ""' 2>/dev/null || true)"
  fi
  [ -n "$op_cwd" ] || op_cwd="$PWD"
  if [ -n "$_input" ] && command -v jq >/dev/null 2>&1 && command -v rrs_command_dir >/dev/null 2>&1; then
    cmd_dir="$(rrs_command_dir "$(printf '%s' "$_input" | jq -r '.tool_input.command // ""' 2>/dev/null || true)" "$op_cwd")"
    if [ -n "$cmd_dir" ]; then op_cwd="$cmd_dir"; from_command=1; fi
  fi
  target=""
  if command -v _rrs_same_repo_target >/dev/null 2>&1; then
    target="$(_rrs_same_repo_target "$project_dir" "$op_cwd")"
  fi
  if [ -n "$target" ] && [ "$target" != "$project_dir" ]; then
    project_dir="$target"
    retargeted=1
  fi

  branch="$(cd "$project_dir" && git branch --show-current 2>/dev/null || true)"
  [ -n "$branch" ] || exit 0   # not a repo / detached HEAD → nothing to stamp

  # Resolve the layout the way sp_read does, so a run under a legacy layout gets a
  # clock and a pointer too. The literal is kept only for a missing library.
  if command -v priest_crusher_run_root >/dev/null 2>&1; then
    state="$(priest_crusher_run_root "$project_dir")/$branch/STATE.json"
  else
    state="$project_dir/.priest/priest-crusher/$branch/STATE.json"
  fi
fi

# No run for this branch → do NOT create a clock. The clock describes a run; a
# stray file in a repo that never invoked priest-crusher would be noise, and its
# absence is exactly what makes the `absent` verdict meaningful.
[ -f "$state" ] || exit 0
# An unparseable state is not an in-flight run — refuse rather than guess. Reading
# `phase` out of a truncated file yields "", which is not "done", so the
# already-done guard in rc_stamp would not fire and a clock would be seeded for a
# finished run (a fabricated `0`). `rc_stamp` gates on this too; this is
# defence-in-depth at the hook boundary.
#
# NOTE the check differs from the siblings ON PURPOSE. `record-outcome.sh` and
# `send-telemetry.sh` use `jq empty`, which ACCEPTS a zero-byte file (no values is
# valid input) — harmless for them, since they then read `phase` and no-op unless it
# is `done`. Here a missing phase is what triggers the bad write, so the check must
# be `type == "object"`. Do not "align" this with the siblings.
command -v jq >/dev/null 2>&1 || exit 0
jq -e 'type == "object"' "$state" >/dev/null 2>&1 || exit 0

# shellcheck source=lib/run-clock.sh
. "$SCRIPT_DIR/lib/run-clock.sh" 2>/dev/null || exit 0
command -v rc_stamp >/dev/null 2>&1 || exit 0

rc_stamp "$(rc_clock_path "$state")" "$state" 2>/dev/null || true

# Only a run reached through the command prefix gets a pointer: a session that
# entered its worktree resolves from `.cwd` on every event and needs none.
if [ "$from_command" -eq 1 ] && [ "$retargeted" -eq 1 ] && command -v sp_write >/dev/null 2>&1; then
  sp_write "$project_dir" "$(sp_key "$_input")" "$project_dir" 2>/dev/null || true
fi

exit 0
