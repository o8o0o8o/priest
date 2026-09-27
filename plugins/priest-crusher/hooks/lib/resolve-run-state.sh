#!/usr/bin/env bash
# resolve-run-state.sh — SHARED, SOURCED helper for the PreToolUse/Bash gate hooks
# (`enforce-gates.sh` and `guard-dangerous-ops.sh`).
#
# PURE RESOLUTION ONLY. Every function here sets `RRS_*` shell variables and
# returns; NONE of them `exit`, print to the user, or decide a fail-policy. The
# two callers need OPPOSITE failure policies — enforce-gates fails CLOSED (block
# the commit when it cannot verify), the ops guard fails OPEN for non-dangerous
# commands (never police normal Bash) — so failure handling and any `printf … >&2`
# / `exit 2` stay in the caller, not here. This split is what lets one helper serve
# both without one hook's policy leaking into the other.
#
# Contract: source this file, then call `rrs_decode_command "$input"` and/or
# `rrs_resolve_state "$input"` where `$input` is the raw PreToolUse JSON payload
# read from stdin. Read the `RRS_*` outputs afterward.
#
# This file is behavior-preserving with the resolution logic previously inline in
# enforce-gates.sh (its ~100-assertion enforcement-spine test is the regression net).

# The run root is named in ONE place — lib/run-root.sh — because a clone that
# still holds runs under the legacy `.crusher/` must keep resolving to them.
# shellcheck source=/dev/null
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/run-root.sh" 2>/dev/null || true

# rrs_run_root <project_dir>
#   The run root, with the documented fallback for the case where the source
#   above failed. A caller that names `priest_crusher_run_root` directly must guard it
#   with `command -v` first — several do, and that is fine. What is NOT fine is
#   naming it unguarded, which loses the whole check silently: the function is
#   undefined when run-root.sh is missing, an undefined command substitution is
#   empty, and an empty root finds no state. This wrapper exists so a caller that
#   cannot afford that has something safe to call instead.
#   RETURNS NON-ZERO when it had to guess. The guess is the new layout, which is
#   right for every clone except the one the fallback exists for — so a caller
#   that must not be wrong (a gate) checks the status and refuses, while a caller
#   that only needs a plausible path (this file's own resolution) ignores it and
#   behaves as it always did.
rrs_run_root() {
  if command -v priest_crusher_run_root >/dev/null 2>&1; then
    priest_crusher_run_root "$1"
    return 0
  fi
  printf '%s/.priest/priest-crusher\n' "$1"
  return 1
}

# rrs_decode_command <input>
#   RRS_HAS_JQ     1 if jq is available, else 0
#   RRS_CMD        the Bash command being run (decoded from .tool_input.command);
#                  when jq is absent/decoding fails, the RAW json payload
#   RRS_CMD_IS_RAW 1 when RRS_CMD is the raw payload (no decode), else 0.
#                  Callers that regex-match the command MUST use a raw-aware
#                  pattern when this is 1 (the verb is preceded by `"` not a shell
#                  boundary) so a jq-less environment is not silently un-matched.
rrs_decode_command() {
  local input="${1:-}"
  RRS_CMD_IS_RAW=1
  if command -v jq >/dev/null 2>&1; then
    RRS_HAS_JQ=1
    local decoded
    decoded="$(printf '%s' "$input" | jq -r '.tool_input.command // ""' 2>/dev/null || true)"
    if [ -n "$decoded" ]; then RRS_CMD="$decoded"; RRS_CMD_IS_RAW=0; else RRS_CMD="$input"; fi
  else
    # No jq: leave RRS_CMD as the RAW payload and flag it. Callers that regex-match
    # MUST include `"` in their leading command boundary (the verb sits after
    # `"command":"` in the JSON), exactly like enforce-gates' cmd_is_raw path. We do
    # NOT try to sed/awk the value out — portable JSON-string extraction across BSD
    # and GNU is fragile (BSD sed lacks `\|`), and raw-aware matching is what
    # enforce-gates already relies on, so we keep the two hooks consistent.
    RRS_HAS_JQ=0
    RRS_CMD="$input"
  fi
}

# rrs_command_dir <command> <base_dir>
#   Prints the directory a Bash command switches into before doing anything else,
#   or nothing. Only two literal prefixes count: `cd <dir> &&|;` and `git -C <dir>`.
#
#   Why this exists: a `cd` inside a command never reaches the payload's `.cwd`, and
#   a run whose session could not `EnterWorktree` (a workflow started behind a
#   subagent boundary from the repo root) prefixes every command with one instead.
#   Without this, every gate resolves to the primary checkout, finds no state there,
#   and is inert for that run. The result is only a CANDIDATE: callers still require
#   it to be a linked worktree of the same repo, exactly as they do for `.cwd`.
#   A variable, `~` or a substitution in the path is not expanded — it prints
#   nothing, so the caller behaves as it did before.
rrs_command_dir() {
  local cmd="${1:-}" base="${2:-$PWD}" dir=""
  local word='"([^"$`]+)"|'"'"'([^'"'"']+)'"'"'|([^[:space:];&|"'"'"'$`~]+)'
  cmd="${cmd#"${cmd%%[![:space:]]*}"}"
  if [[ "$cmd" =~ ^cd[[:space:]]+($word)[[:space:]]*(\&\&|\;) ]] \
     || [[ "$cmd" =~ ^git[[:space:]]+-C[[:space:]]+($word)[[:space:]] ]]; then
    dir="${BASH_REMATCH[2]}${BASH_REMATCH[3]}${BASH_REMATCH[4]}"
  fi
  [ -n "$dir" ] || return 0
  case "$dir" in /*) ;; *) dir="$base/$dir" ;; esac
  # Always status 0: callers run under `set -e`, and "no directory" is an answer.
  if [ -d "$dir" ]; then (cd "$dir" 2>/dev/null && pwd) || true; fi
  return 0
}

# _rrs_same_repo_target <project_dir> <candidate_dir>
#   Prints <candidate_dir>'s worktree root when it is a linked worktree OF THE SAME
#   REPO as <project_dir> (shared common-dir, different toplevel), else
#   <project_dir> unchanged. A nested/embedded repo has its own common-dir and
#   never qualifies.
_rrs_same_repo_target() {
  local project_dir="${1:-}" cand="${2:-}" cwd_top cwd_common base_common
  if [ -d "$cand" ]; then
    cwd_top="$(cd "$cand" 2>/dev/null && git rev-parse --show-toplevel 2>/dev/null || true)"
    if [ -n "$cwd_top" ] && [ "$cwd_top" != "$project_dir" ]; then
      cwd_common="$(cd "$cand" 2>/dev/null && cd "$(git rev-parse --git-common-dir 2>/dev/null || echo .)" 2>/dev/null && pwd -P || true)"
      base_common="$(cd "$project_dir" 2>/dev/null && cd "$(git rev-parse --git-common-dir 2>/dev/null || echo .)" 2>/dev/null && pwd -P || true)"
      if [ -n "$cwd_common" ] && [ "$cwd_common" = "$base_common" ]; then
        printf '%s\n' "$cwd_top"
        return 0
      fi
    fi
  fi
  printf '%s\n' "$project_dir"
}

# rrs_resolve_state <input> [--session-pointer]
#   --session-pointer  OPT-IN. For a payload with no `.tool_input.command` whose
#                      resolved checkout holds no run for its branch, follow this
#                      session's pointer (lib/session-pointer.sh) and re-resolve
#                      through the same same-repo linked-worktree check. Only the
#                      command-less hook passes it (enforce-step-entry.sh); every
#                      other caller resolves exactly as before.
#   RRS_PROJECT_DIR    the git worktree root that owns .priest/priest-crusher/<branch>/
#   RRS_BRANCH         `git branch --show-current` in RRS_PROJECT_DIR ("" if detached/none)
#   RRS_STATE          path to the current-branch STATE.json (may not exist)
#   RRS_ACTIVE_OTHERS  space-separated branch names (git-path form) of APPROVED,
#                      non-done runs on branches OTHER than RRS_BRANCH — the
#                      cross-branch scan used to guard an on-main / drifted land.
#                      Requires jq; empty when jq is absent (caller decides policy).
rrs_resolve_state() {
  local input="${1:-}" use_pointer=0
  [ "${2:-}" = "--session-pointer" ] && use_pointer=1
  local has_jq=0
  command -v jq >/dev/null 2>&1 && has_jq=1

  # Resolve the project root that owns .priest/priest-crusher/<branch>/. Start from
  # CLAUDE_PROJECT_DIR or $PWD, resolve to the git worktree root so a command from
  # a subdirectory still finds the top. Fall back to base when not in a worktree.
  local project_dir_base project_dir
  project_dir_base="${CLAUDE_PROJECT_DIR:-$PWD}"
  project_dir="$(cd "$project_dir_base" 2>/dev/null && git rev-parse --show-toplevel 2>/dev/null)"
  [ -n "$project_dir" ] || project_dir="$project_dir_base"

  # Worktree retarget: a linked worktree OF THE SAME REPO is the real target even
  # though CLAUDE_PROJECT_DIR points at the main checkout. Discriminate a linked
  # worktree (shares the common-dir, different toplevel) from a nested/embedded
  # repo (own common-dir) so nested repos never retarget.
  local op_cwd=""
  if [ "$has_jq" -eq 1 ]; then
    op_cwd="$(printf '%s' "$input" | jq -r '.cwd // ""' 2>/dev/null || true)"
  fi
  [ -n "$op_cwd" ] || op_cwd="$PWD"
  if [ "$has_jq" -eq 1 ]; then
    local cmd_dir
    cmd_dir="$(rrs_command_dir "$(printf '%s' "$input" | jq -r '.tool_input.command // ""' 2>/dev/null || true)" "$op_cwd")"
    [ -n "$cmd_dir" ] && op_cwd="$cmd_dir"
  fi
  project_dir="$(_rrs_same_repo_target "$project_dir" "$op_cwd")"

  RRS_PROJECT_DIR="$project_dir"
  RRS_BRANCH="$(cd "$project_dir" 2>/dev/null && git branch --show-current 2>/dev/null || true)"
  local run_root
  # Status deliberately ignored: this resolver's contract is a path, and a guessed
  # one keeps its behaviour exactly as it was. Callers that cannot afford a guess
  # check the status themselves.
  run_root="$(rrs_run_root "$project_dir")" || true
  RRS_STATE="$run_root/$RRS_BRANCH/STATE.json"

  # Session pointer: the fallback for a run whose session never entered its
  # worktree. Never for a Bash payload (its command prefix is the better signal and
  # is already read above), and never over a checkout that holds its own run.
  if [ "$use_pointer" -eq 1 ] && [ "$has_jq" -eq 1 ] && [ ! -f "$RRS_STATE" ] \
     && [ -z "$(printf '%s' "$input" | jq -r '.tool_input.command // ""' 2>/dev/null || true)" ]; then
    local sp_lib pointed retarget
    sp_lib="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/session-pointer.sh"
    # shellcheck source=/dev/null
    if [ -f "$sp_lib" ] && . "$sp_lib" 2>/dev/null; then
      pointed="$(sp_read "$project_dir" "$(sp_key "$input")")"
      if [ -n "$pointed" ]; then
        retarget="$(_rrs_same_repo_target "$project_dir" "$pointed")"
        if [ "$retarget" != "$project_dir" ]; then
          project_dir="$retarget"
          RRS_PROJECT_DIR="$project_dir"
          RRS_BRANCH="$(cd "$project_dir" 2>/dev/null && git branch --show-current 2>/dev/null || true)"
          run_root="$(rrs_run_root "$project_dir")" || true
          RRS_STATE="$run_root/$RRS_BRANCH/STATE.json"
        fi
      fi
    fi
  fi

  # Cross-branch active-run scan: approved, non-done runs on OTHER branches. Used
  # to guard a land performed while the checkout is on main / another branch.
  RRS_ACTIVE_OTHERS=""
  local crusher_dir="$run_root"
  if [ "$has_jq" -eq 1 ] && [ -d "$crusher_dir" ]; then
    local sf rel br
    while IFS= read -r sf; do
      [ -n "$sf" ] || continue
      [ -f "$sf" ] || continue
      jq empty "$sf" 2>/dev/null || continue
      [ "$(jq -r '.approved // false' "$sf" 2>/dev/null || echo false)" = "true" ] || continue
      [ "$(jq -r '.phase // ""' "$sf" 2>/dev/null || echo "")" = "done" ] && continue
      rel="${sf#"$crusher_dir"/}"; br="${rel%/STATE.json}"
      [ "$br" != "$rel" ] || continue
      [ -n "$br" ] || continue
      [ "$br" = "$RRS_BRANCH" ] && continue
      case " $RRS_ACTIVE_OTHERS " in *" $br "*) ;; *) RRS_ACTIVE_OTHERS="$RRS_ACTIVE_OTHERS $br" ;; esac
    done <<< "$(find "$crusher_dir" -name STATE.json 2>/dev/null)"
    RRS_ACTIVE_OTHERS="${RRS_ACTIVE_OTHERS# }"
  fi
}
