# shellcheck shell=bash
# session-pointer.sh — which worktree a session's run lives in, when the session
# never entered it.
#
# SOURCED, never executed. Written by hooks/stamp-run-clock.sh, read by
# hooks/lib/resolve-run-state.sh (only when a caller opts in — today that is
# hooks/enforce-step-entry.sh alone).
#
# WHY. A run driven from a session whose working directory is the primary checkout
# (a workflow dispatched behind a subagent boundary, where EnterWorktree refuses)
# reaches its worktree by prefixing every Bash command with `cd <worktree> &&`.
# A Bash hook can read that prefix. An Agent, Task or Skill payload has no command,
# so a hook on those calls resolves to the primary checkout, finds no run there,
# and is inert for the whole run. The pointer carries what the Bash side learned
# over to the command-less side, for the same session only.
#
# THE KEY IS session_id + agent_id, AND BOTH ARE REQUIRED. A subagent's calls carry
# the parent's session_id, so session_id alone would let a dispatched child's run
# retarget its parent's hooks, and two children would overwrite each other. With
# either id missing the key is empty and nothing is written or read: behaviour is
# exactly what it was before this file existed.
#
# WHERE. Under the git common dir, which every worktree of the clone shares and
# which no commit can carry: <common-dir>/priest-crusher-sessions/<key>. One line,
# the worktree's absolute path.
#
# A POINTER IS ONLY A HINT. sp_read returns it only while it still names a worktree
# whose current branch holds a run that is not done, so a finished run, a switched
# branch or a removed worktree reads as nothing. Callers still apply their own
# same-repo linked-worktree check to whatever it returns. Entries are never pruned:
# each is one short line, overwritten per key, and validated on every read.
#
# FAIL OPEN, SILENT. Every function returns 0 and prints nothing on any failure.

# sp_key <payload>
#   Prints "<session_id>.<agent_id>", each reduced to [A-Za-z0-9._-], or nothing
#   when either is missing or jq is absent.
sp_key() {
  local input="${1:-}" sid aid
  command -v jq >/dev/null 2>&1 || return 0
  sid="$(printf '%s' "$input" | jq -r '.session_id // ""' 2>/dev/null | tr -cd 'A-Za-z0-9._-')"
  aid="$(printf '%s' "$input" | jq -r '.agent_id // ""' 2>/dev/null | tr -cd 'A-Za-z0-9._-')"
  [ -n "$sid" ] && [ -n "$aid" ] || return 0
  printf '%s.%s\n' "$sid" "$aid"
}

# sp_path <repo_dir> <key>
#   Prints the pointer file's absolute path, or nothing.
sp_path() {
  local repo="${1:-}" key="${2:-}" common
  [ -n "$repo" ] && [ -n "$key" ] || return 0
  common="$(cd "$repo" 2>/dev/null && cd "$(git rev-parse --git-common-dir 2>/dev/null)" 2>/dev/null && pwd -P)" || return 0
  [ -n "$common" ] || return 0
  printf '%s/priest-crusher-sessions/%s\n' "$common" "$key"
}

# sp_write <repo_dir> <key> <worktree_root>
#   Records <worktree_root> for <key>. Atomic (temp file + mv).
sp_write() {
  local path wt="${3:-}" dir tmp
  path="$(sp_path "${1:-}" "${2:-}")"
  [ -n "$path" ] && [ -n "$wt" ] || return 0
  dir="$(dirname "$path")"
  mkdir -p "$dir" 2>/dev/null || return 0
  [ -w "$dir" ] || return 0
  # Unchanged pointer: skip the write. This runs on every Bash call of the run.
  [ -f "$path" ] && [ "$(cat "$path" 2>/dev/null)" = "$wt" ] && return 0
  tmp="$path.tmp.$$"
  printf '%s\n' "$wt" > "$tmp" 2>/dev/null || { rm -f "$tmp" 2>/dev/null; return 0; }
  mv -f "$tmp" "$path" 2>/dev/null || rm -f "$tmp" 2>/dev/null
  return 0
}

# sp_read <repo_dir> <key>
#   Prints the recorded worktree root only while it is a directory whose current
#   branch holds a readable run that is not done; otherwise nothing.
sp_read() {
  local path wt br root state
  path="$(sp_path "${1:-}" "${2:-}")"
  [ -n "$path" ] && [ -f "$path" ] || return 0
  command -v jq >/dev/null 2>&1 || return 0
  wt="$(head -n 1 "$path" 2>/dev/null)"
  [ -n "$wt" ] && [ -d "$wt" ] || return 0
  br="$(cd "$wt" 2>/dev/null && git branch --show-current 2>/dev/null)"
  [ -n "$br" ] || return 0
  # The run root is named once, in lib/run-root.sh (sourced by resolve-run-state.sh,
  # which every caller of this file sources first). Without it, no pointer.
  command -v priest_crusher_run_root >/dev/null 2>&1 || return 0
  root="$(priest_crusher_run_root "$wt")"
  state="$root/$br/STATE.json"
  jq -e 'type == "object" and (.phase // "") != "done"' "$state" >/dev/null 2>&1 || return 0
  printf '%s\n' "$wt"
}
