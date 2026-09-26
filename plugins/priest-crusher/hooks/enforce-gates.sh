#!/usr/bin/env bash
# Enforces priest-crusher's gate-passage contract on `git commit`.
#
# Registered as a PreToolUse hook on Bash. When the command being run is
# `git commit` AND an priest-crusher run is active (STATE.json present + approved),
# blocks the commit until all required gates have passed.
#
# Path: resolves the per-branch STATE.json via `git branch --show-current`,
# so multiple concurrent branches each have their own state.
#
# Failure policy: this is a SAFETY hook, so it fails CLOSED. Once we know the
# command is a `git commit` and a STATE.json exists for the branch, anything
# that prevents verification (jq missing, malformed JSON) blocks the commit
# rather than letting it through. `set -e` is intentionally NOT used — a stray
# non-zero from jq must not crash the script into a fail-open exit.
#
# ONE guard is broader than that, deliberately: an unresolvable RUN ROOT blocks
# before any state is known to exist, so a broken install blocks every commit in
# every repo rather than only in repos holding a run. It has to be broader,
# because the root is what the existence check is performed UNDER — a hook that
# skipped the gate when it could not resolve the root would allow exactly the
# commits it exists to stop, and would do it silently.

set -uo pipefail

input="$(cat)"

# Shared, PURE run-state resolver (branch/worktree/STATE + cross-branch scan).
# Sourced for the merge-gate block below; the commit path still resolves branch
# and project_dir inline, so the ~100-assertion enforcement spine test keeps
# proving that part unchanged. The helper is a faithful extraction of the same
# logic, and the ops guard uses it too, so the merge-gate and the guard cannot
# diverge from each other.
#
# The commit path is NO LONGER independent of this source: it takes the run root
# from `rrs_run_root` here, because the root is the one piece it cannot spell for
# itself without losing the legacy layout. It fails closed if this file did not
# load — see the guard further down.
ENFORCE_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd)"
# shellcheck source=/dev/null
. "$ENFORCE_SCRIPT_DIR/lib/resolve-run-state.sh" 2>/dev/null || true
# Shared, PURE fix-loop budget resolver — the single executable home of the
# effort-tier cap table, sourced by this hook AND by prevent-mid-protocol-stall.sh
# so the two cannot drift. Sourced permissively (`|| true`) like the resolver above;
# the loop-budget block below re-checks that its functions actually loaded, because
# a fail-CLOSED hook must not silently skip a guard just because a source failed.
# shellcheck source=/dev/null
. "$ENFORCE_SCRIPT_DIR/lib/loop-budget.sh" 2>/dev/null || true

# `cmd_is_raw=1` means cmd is the raw JSON payload (jq absent or decode failed),
# not a decoded shell command. The two need different commit-detection regexes:
# the decoded command can use shell-boundary anchors, but inside raw JSON the
# verb is preceded by `"` (not a boundary char), so an anchored regex would miss
# it — which would skip the fail-closed blocks below and fail OPEN.
cmd_is_raw=1
if command -v jq >/dev/null 2>&1; then
  has_jq=1
  decoded="$(printf '%s' "$input" | jq -r '.tool_input.command // ""' 2>/dev/null || true)"
  if [ -n "$decoded" ]; then cmd="$decoded"; cmd_is_raw=0; else cmd="$input"; fi
else
  has_jq=0
  cmd="$input"
fi

# Only fire on `git commit`. We must catch every real invocation of the commit
# subcommand while NOT matching the verb in prose (`echo see the git commit
# guidelines`) or inside a longer token (`git committed-xyz`, `mygit`). A real
# commit can be reached through several forms a naive `git[[:space:]]+commit`
# misses — each of which would silently FAIL OPEN (skip the fail-closed gate
# below), the exact defect this guards:
#   - global options between git and the subcommand: `git -C <path> commit`,
#     `git -c user.name=x commit`, `git --no-pager commit`
#   - leading environment assignments: `GIT_AUTHOR_NAME=x git commit`
#   - a command wrapper: `sudo git commit`, `command git commit`, `env A=b git commit`
#   - a path-qualified binary: `/usr/bin/git commit`, `./git commit`
#   - values containing quoted whitespace: `git -c user.name='A B' commit`
# The regex is assembled from shared sub-patterns so the decoded-command and
# raw-JSON-fallback variants stay in lockstep — they differ ONLY in the leading
# boundary alternation (the raw variant also allows the JSON value's opening `"`,
# since inside raw JSON the verb is preceded by `"` rather than a shell boundary).
# `git` is anchored to a command boundary (start / shell separator `; & |` /
# backtick / `$(` / — raw only — `"`), so prose mentions never match. The trailing
# `commit(\b|$)` is intentionally UNCHANGED.
#
# Deliberately NOT covered (documented, lower-realism, deferred — NOT a silent
# gap): wrapper OPTIONS (`sudo -u bob git commit`), wrappers outside the fixed
# allowlist, git aliases / shell functions shadowing `git`, and — on the raw
# jq-absent path only — quoted values whose inner quotes arrive backslash-escaped.
# `jq` is a hard prerequisite (the gate fails closed when it is absent and a state
# file exists), so raw mode is a degraded fallback. A fully evasion-proof detector
# would need shell parsing, out of scope for a PreToolUse regex on the Bash hot path.
# (Also pre-existing and untouched: the trailing `\b` over-blocks `git commit-graph`
# / `git commit-tree` — a fail-SAFE false positive, deferred separately.)
sq="'"
# A shell "value" token: a double-quoted span, a single-quoted span, or a run of
# non-space chars — so a quoted value containing spaces does not break the walk.
val="(\"[^\"]*\"|${sq}[^${sq}]*${sq}|[^[:space:]])+"
# Optional leading command wrappers (bounded allowlist — these reserved words only,
# so they engage only at a command boundary, never as prose words mid-sentence).
wrap="((sudo|command|env|nice|doas|time|xargs)[[:space:]]+)*"
# Optional leading environment assignments (value may be quoted-with-spaces).
envp="([A-Za-z_][A-Za-z0-9_]*=${val}?[[:space:]]+)*"
# git, optionally path-qualified (`/usr/bin/git`, `./git`).
gitq="([^[:space:]]*/)?git"
# git global options before the subcommand: each a -token, optionally followed by
# one value arg (covers `-C <path>`, `-c <k=v>`, quoted values). grep matching is
# existential, so a flag directly before `commit` still leaves `commit` to match.
opts="([[:space:]]+-[^[:space:]]+([[:space:]]+${val})?)*"
mid="${wrap}${envp}${gitq}${opts}[[:space:]]+commit(\\b|\$)"
if [ "$cmd_is_raw" -eq 1 ]; then
  commit_re="(^|[;&|\`]|\\\$\\(|\")[[:space:]]*${mid}"
else
  commit_re="(^|[;&|\`]|\\\$\\()[[:space:]]*${mid}"
fi
# --- Merge gate (land action: git push / git merge) --------------------------
# The sole mandatory human gate is the merge/land. When a run set
# gates.merge.required=true and has not recorded gates.merge.acked, the land action
# is BLOCKED until the ack exists — mechanically, so an autonomous run cannot skip
# it. Detected with the SAME anti-evasion sub-patterns as commit, and placed BEFORE
# the commit-only early exit so a push/merge (which is never a `git commit`) is
# actually inspected instead of silently allowed (the fail-open the critique
# flagged). Two landing styles are covered: (a) push while on the run branch, and
# (b) direct-to-main (checkout on main / another branch) via the cross-branch
# active-run scan — so an on-main land is guarded, not fail-open.
land_mid="${wrap}${envp}${gitq}${opts}[[:space:]]+(push|merge)(\\b|\$)"
# Also gate `gh pr merge` — the land action for landing_model=pr (the default),
# where the run does not push-to-main. Reuses the wrapper/env prefix; `gh` is not
# path-qualified like git, so it is matched directly.
gh_mid="${wrap}${envp}gh[[:space:]]+pr[[:space:]]+merge(\\b|\$)"
if [ "$cmd_is_raw" -eq 1 ]; then
  land_re="(^|[;&|\`]|\\\$\\(|\")[[:space:]]*(${land_mid}|${gh_mid})"
else
  land_re="(^|[;&|\`]|\\\$\\()[[:space:]]*(${land_mid}|${gh_mid})"
fi
# HERESTRING, not `printf … | grep -qE`. This detector and the commit one below decide
# whether the hook engages AT ALL, so a false negative here silently skips EVERY gate in
# this file — review flags, staleness, Gate B, diff hygiene and the loop budget alike.
# `grep -q` exits at its first match, closing the pipe; `printf` is a shell BUILTIN, so
# SIGPIPE kills the subshell running it and `set -o pipefail` (line 17) promotes 141 to the
# pipeline's status, making the `if` read "no match". A herestring is not a pipeline, so
# the status is grep's alone.
#
# It needs a MULTI-LINE command to fire — BSD grep reads a single long line whole and never
# SIGPIPEs, which is why a 200 KB one-liner is fine and 4001 lines is not (measured
# rc=141 vs rc=0). End-to-end before this fix: `git commit -m x` chained with ~100 KB of
# further lines exited 0 against a state with `gates.code_review.passed=false` — a total,
# silent bypass of a fail-closed safety hook. Reachable via an ordinary compound call: a
# commit chained with a large heredoc, `git commit -F - <<EOF` with a big body, or a commit
# followed by a generated script.
if LC_ALL=C grep -qE "$land_re" <<< "$cmd"; then
  _eg_gate=merge
  _eg_file="$ENFORCE_SCRIPT_DIR/lib/gates/$_eg_gate.sh"
  if [ ! -r "$_eg_file" ]; then
    printf 'Blocked by priest-crusher-plugin: the %s gate module is missing or unreadable:\n  %s\nThis hook fails closed, so a gate it cannot load blocks the action that gate guards. Reinstall the plugin and retry.\n' "$_eg_gate" "$_eg_file" >&2
    exit 2
  fi
  # shellcheck source=/dev/null
  . "$_eg_file"
  # NOTE: do NOT exit here. A land action that is not blocked must fall through to
  # the commit detector below — otherwise a compound command like
  # `git commit -m x && git push` (which matches land_re on the push) would skip
  # the entire commit gate. A pure push/merge simply won't match commit_re and
  # exits 0 there; a chained commit is still gated.
fi

# HERESTRING for the same reason as the land detector above — see that comment. This is the
# more consequential of the two: a false negative here takes the `exit 0` below and skips
# every gate in the file.
if ! LC_ALL=C grep -qE "$commit_re" <<< "$cmd"; then
  exit 0
fi

# Resolve the project root that owns .priest/priest-crusher/<branch>/. Start from
# CLAUDE_PROJECT_DIR (the session's project root) or $PWD, then resolve that to
# its git worktree root, so a commit from a subdirectory still finds
# .priest/priest-crusher/<branch>/ at the top. Resolving the toplevel OF the base keeps an
# explicitly-set CLAUDE_PROJECT_DIR authoritative for the common case. Fall back
# to base when it is not inside a working tree (no repo / bare / inside .git/).
project_dir_base="${CLAUDE_PROJECT_DIR:-$PWD}"
project_dir="$(cd "$project_dir_base" 2>/dev/null && git rev-parse --show-toplevel 2>/dev/null)"
[ -n "$project_dir" ] || project_dir="$project_dir_base"

# Worktree retarget. priest-crusher isolates every run in a linked git worktree, but
# the harness keeps CLAUDE_PROJECT_DIR pinned to the MAIN checkout. A `git commit`
# actually runs in the worktree (the session's cwd), so it lands on the worktree's
# branch — yet the base resolution above points at the main checkout. Left
# uncorrected, this hook then inspects main's branch + .priest/priest-crusher/ instead of the
# worktree's, and (when main has no active run but other branches do) fires a
# bogus checkout-drift block. Fix: when the operation's real cwd is a linked
# worktree OF THE SAME REPO, retarget project_dir to it. Same-repo worktree vs
# nested/embedded repo is discriminated by the git common-dir: a linked worktree
# SHARES the main repo's common-dir (different toplevel), while a nested/embedded
# repo has its OWN — so nested repos never retarget and the no-fail-open guarantee
# for them is preserved. Common-dirs are compared after `cd`-into + `pwd -P` so a
# relative `.git` (returned from a toplevel) vs an absolute path (from a worktree)
# and the macOS /var->/private/var symlink both normalise. The real cwd comes from
# the payload's .cwd (the authoritative session cwd), falling back to $PWD.
op_cwd=""
if [ "$has_jq" -eq 1 ]; then
  op_cwd="$(printf '%s' "$input" | jq -r '.cwd // ""' 2>/dev/null || true)"
fi
[ -n "$op_cwd" ] || op_cwd="$PWD"
# A leading `cd <worktree> &&` / `git -C <worktree>` is where the command really
# runs when the session could not enter the worktree (see rrs_command_dir).
if [ "$cmd_is_raw" -eq 0 ] && command -v rrs_command_dir >/dev/null 2>&1; then
  cmd_dir="$(rrs_command_dir "$cmd" "$op_cwd")"
  [ -n "$cmd_dir" ] && op_cwd="$cmd_dir"
fi
if [ -d "$op_cwd" ]; then
  cwd_top="$(cd "$op_cwd" 2>/dev/null && git rev-parse --show-toplevel 2>/dev/null || true)"
  if [ -n "$cwd_top" ] && [ "$cwd_top" != "$project_dir" ]; then
    cwd_common="$(cd "$op_cwd" 2>/dev/null && cd "$(git rev-parse --git-common-dir 2>/dev/null || echo .)" 2>/dev/null && pwd -P || true)"
    base_common="$(cd "$project_dir" 2>/dev/null && cd "$(git rev-parse --git-common-dir 2>/dev/null || echo .)" 2>/dev/null && pwd -P || true)"
    if [ -n "$cwd_common" ] && [ "$cwd_common" = "$base_common" ]; then
      project_dir="$cwd_top"   # same repo, linked worktree → the real commit target
    fi
  fi
fi
branch="$(cd "$project_dir" && git branch --show-current 2>/dev/null || true)"
if [ -z "$branch" ]; then
  exit 0  # detached HEAD or not a repo — let git handle it
fi
# The run root is lib/run-root.sh's to name, and this hook used to spell the new
# path literally. A clone holding only the legacy `.crusher/` layout therefore
# found no state and took the `exit 0` below — a silent fail-open of every gate in
# this file, on exactly the clones the fallback exists for.
# Both hook libs are sourced permissively above, so either can fail to load: the
# accessor may be missing outright, or present and forced to GUESS the layout
# (non-zero status). Neither is good enough here. Guessing picks the new root,
# which is wrong on exactly the legacy clones this change is about — and a root
# this hook resolves wrongly is a root under which it finds no state, so it would
# allow every commit rather than gate them, silently.
#
# So it fails closed, which is BROADER than the policy stated at the top of this
# file: it blocks before knowing whether any run exists, so a broken install
# blocks every commit in every repo until the plugin is reinstalled. That is
# deliberate and the header says so.
if ! command -v rrs_run_root >/dev/null 2>&1 || ! crusher_dir="$(rrs_run_root "$project_dir")"; then
  printf 'Blocked by priest-crusher-plugin: the run root could not be resolved (hooks/lib/run-root.sh or hooks/lib/resolve-run-state.sh did not load), so the gate contract cannot be verified.\nThis hook fails closed. Reinstall the plugin and retry.\n' >&2
  exit 2
fi
# What the operator has to type to reach it. Relative, because the messages below
# are read next to a shell already sitting in the clone.
run_dir="${crusher_dir#"$project_dir"/}/$branch"
state="$crusher_dir/$branch/STATE.json"
if [ ! -f "$state" ]; then
  # No state for the CURRENT branch. Normally this means no priest-crusher run is
  # active here, so the commit is none of our business — allow it. BUT guard the
  # checkout-drift case: if the working tree moved off an in-place run's branch
  # (an active run exists for ANOTHER branch, not this one), committing here
  # would land on the wrong branch and bypass the gates of that run. This closes
  # what was previously a silent fail-open (the old `[ -f "$state" ] || exit 0`).
  # Requires jq to read states; without jq we cannot PROVE drift, so we do NOT
  # manufacture a block (the current-branch fail-closed rules below are
  # unaffected). Scope is the current working tree only — .priest/priest-crusher/ is
  # per-worktree, so a parallel run in another worktree can never trigger this.
  if [ "$has_jq" -eq 1 ] && [ -d "$crusher_dir" ]; then
    cur_active=0; others=""
    while IFS= read -r sf; do
      [ -n "$sf" ] || continue
      [ -f "$sf" ] || continue
      jq empty "$sf" 2>/dev/null || continue
      [ "$(jq -r '.approved // false' "$sf" 2>/dev/null || echo false)" = "true" ] || continue
      [ "$(jq -r '.phase // ""' "$sf" 2>/dev/null || echo "")" = "done" ] && continue
      rel="${sf#"$crusher_dir"/}"; br="${rel%/STATE.json}"
      [ "$br" != "$rel" ] || continue   # stray top-level STATE.json (no <branch>/ segment)
      [ -n "$br" ] || continue
      if [ "$br" = "$branch" ]; then cur_active=1; continue; fi
      case " $others " in *" $br "*) ;; *) others="$others $br" ;; esac
    done <<< "$(find "$crusher_dir" -name STATE.json 2>/dev/null)"
    if [ "$cur_active" -eq 0 ] && [ -n "$others" ]; then
      drifted="${others# }"
      printf 'Blocked by priest-crusher-plugin: the checkout moved underneath an active priest-crusher run.\nAn active run exists on branch(es) [%s], but the working tree is on "%s" (no run state here).\nCommitting now would land on the wrong branch and bypass the gates of that run.\nSwitch back (git switch %s) and resume, OR remove %s/%s/ if that run is abandoned — then retry the commit.\n' "$drifted" "$branch" "$drifted" "${crusher_dir#"$project_dir"/}" "$drifted" >&2
      exit 2
    fi
  fi
  exit 0
fi

# From here: a commit is being attempted AND an priest-crusher state file exists for
# this branch. We MUST be able to read it to decide. Fail closed otherwise.
if [ "$has_jq" -eq 0 ]; then
  printf 'Blocked by priest-crusher-plugin: an priest-crusher run state file exists for branch "%s" but `jq` is not installed, so the gate contract cannot be verified before this commit.\nInstall jq (a hard prerequisite of this plugin) and retry. If no run is active, remove %s/.\n' "$branch" "$run_dir" >&2
  exit 2
fi
if ! jq empty "$state" 2>/dev/null; then
  printf 'Blocked by priest-crusher-plugin: %s/STATE.json is not valid JSON, so the gate contract cannot be verified.\nRepair the state file (it must parse and contain the gates object) and retry, or remove %s/ if no run is active.\n' "$run_dir" "$run_dir" >&2
  exit 2
fi

approved="$(jq -r '.approved // false' "$state" 2>/dev/null || echo false)"
[ "$approved" = "true" ] || exit 0

phase="$(jq -r '.phase // ""' "$state" 2>/dev/null || echo "")"
if [ "$phase" = "done" ]; then
  exit 0
fi

# ---- The commit gates ------------------------------------------------------
# Each gate is one module under lib/gates/, sourced here IN THIS ORDER, and the
# order is the reason this is a list rather than a glob: the review flags are
# cheapest and most often the cause, the diff scan costs a full diff, and a
# directory listing would also run any stray file dropped beside them. A gate is
# added by writing its module and naming it here. A named module that cannot be
# read BLOCKS the commit — skipping it would be a fail-open this hook must not have.
#
# `base` and `tier` are read here rather than in a module for the same reason as
# DIFF_FLAGS below: more than one gate reads them (review and diff-hygiene read
# `base`; review and fix-loop-budget read `tier`), and a module that another one
# silently depends on could not be removed or reordered on its own.
base="$(jq -r '.base // ""' "$state" 2>/dev/null || echo "")"
tier="$(jq -r '.effort.tier // "standard"' "$state" 2>/dev/null || echo standard)"
#
# DIFF_FLAGS is defined here rather than in a module because two gates hash the
# diff with it — review staleness and diff hygiene — and must hash the same bytes.
# Why each flag is pinned: the comment above the staleness check in lib/gates/review.sh.
DIFF_FLAGS='--no-color --no-ext-diff --no-textconv --no-renames --diff-algorithm=myers --src-prefix=a/ --dst-prefix=b/'
EG_COMMIT_GATES='review diff-hygiene round-hygiene fix-loop-budget'
for _eg_gate in $EG_COMMIT_GATES; do
  _eg_file="$ENFORCE_SCRIPT_DIR/lib/gates/$_eg_gate.sh"
  if [ ! -r "$_eg_file" ]; then
    printf 'Blocked by priest-crusher-plugin: the %s gate module is missing or unreadable:\n  %s\nThis hook fails closed, so a gate it cannot load blocks the action that gate guards. Reinstall the plugin and retry.\n' "$_eg_gate" "$_eg_file" >&2
    exit 2
  fi
  # shellcheck source=/dev/null
  . "$_eg_file"
done

exit 0
