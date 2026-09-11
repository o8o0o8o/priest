#!/usr/bin/env bash
# token-usage.sh — measure ACTUAL token usage of an priest-crusher run.
#
# NOT a hook. A pure reader (invoked by the priest-crusher orchestrator in Phase 5, and
# by send-telemetry.sh at phase done, which passes only --since) that sums
# `message.usage` from Claude Code session transcript JSONL files and prints a
# compact JSON breakdown. The final summary compares this against the Phase-1
# estimate (see estimate.sh).
#
# WHICH TRANSCRIPTS: Claude Code stores one JSONL per session under
#   ~/.claude/projects/<slug>/<session-id>.jsonl
# where <slug> is the absolute CWD with EVERY non-alphanumeric character mapped
# to '-'. NOTE: this includes '.', so `/.claude/` becomes `--claude-` — a
# '/'-only mapping would point at a nonexistent dir and silently report zero.
# We scan ALL *.jsonl in the resolved dir and sum across them, so a run that
# spans multiple transcripts (resume, a new session, a post-compaction file) is
# not undercounted. --transcript overrides to a single explicit file.
#
# WHICH DIRECTORY, and why it is not just the CWD's: the projects dir is named
# after the directory the SESSION was started in, while a priest-crusher run executes
# from its own linked worktree — so deriving the slug from $PWD alone found a
# directory that had never been created and reported the null shape for the whole
# run. Phase 5 and send-telemetry.sh both hit this, since neither passes a path.
#
# So the candidates are tried in order, and the FIRST that exists and holds at
# least one *.jsonl wins:
#   1. the CWD's own slug dir — unchanged, so a session genuinely started here
#      still resolves exactly as before and no working measurement moves;
#   2. the MAIN worktree's slug dir, and only when the CWD is a linked worktree of
#      the same repo (shared git common-dir, different git dir).
# Existence alone is not enough: an empty dir falls through to the next candidate,
# because summing over no files would report 0 where the contract requires null.
# The reach stops at the main worktree — never a sibling worktree, never a nested
# repo. Widening it would let one run be billed another repo's tokens, and nothing
# downstream could tell that figure from a correct one.
#
# RUN-SCOPING: --since <iso> and --until <iso> bound the window, HALF-OPEN
# [since, until):
#   (.timestamp | fromdateiso8601) >= (since | fromdateiso8601)   -- inclusive
#   (.timestamp | fromdateiso8601) <  (until | fromdateiso8601)   -- exclusive
# compared NUMERICALLY (not lexically), so a run's tokens are separated from
# earlier same-session work, and one phase's tokens from the next phase's.
# Either bound may be omitted. Both are resolved by the SAME `epoch` def in the
# SAME jq invocation, so a value the two bounds disagree about cannot exist.
#
# Two consequences of that shared def, neither obvious from the flag names:
#   - `epoch` strips fractional seconds from the BOUND as well as from each
#     line, so a sub-second window is not expressible and silently rounds down.
#   - a non-empty --until that `epoch` cannot read emits the null shape rather
#     than falling back to an unbounded sum. --since does NOT do this: an
#     unreadable --since still means "no lower bound". The asymmetry is
#     deliberate -- --since's behaviour is pinned by an existing caller.
#
# Caveat (approximate, by design): sub-agent sidechain lines ARE counted as of
# the subagents/ glob below; what stays approximate is concurrent unrelated
# same-session work inside the window, which is still counted; tokens spent
# before the first STATE write (version check, worktree setup) are a minor
# undercount.
#
# Failure policy: FAIL OPEN. Missing dir/file, no jq, unparseable input, or zero
# matching messages -> tokens_total AND breakdown are `null` (NOT 0), so a failed
# measurement is DISTINGUISHABLE from a real zero and is excluded from the stats
# actual/estimate ratio rather than poisoning it. Always exits 0.
#
# Usage (flags take a SPACE-separated value; --flag=value is not supported):
#   token-usage.sh --since 2026-07-07T00:00:00Z
#   token-usage.sh --transcript /path/to/session.jsonl --since <iso>
#   token-usage.sh --since <iso> --until <iso>        one bounded window
# Output (one line):
#   {"tokens_total":..,"tokens_breakdown":{"input":..,"output":..,"cache_read":..,"cache_creation":..},"model":"..","claude_code_version":"..","tokens_by_skill":{..},"messages":..,"transcripts":..,"since":".."[,"until":".."]}
# The `until` key is present ONLY when --until was given. Absent means no upper
# bound was applied -- which is a different statement from an empty one, and is
# why it is not emitted as "" the way `since` is.

set -uo pipefail

transcript=""; since=""; until=""; windows=""
while [ $# -gt 0 ]; do
  case "$1" in
    --transcript) transcript="${2:-}"; shift 2 || shift ;;
    --since)      since="${2:-}"; shift 2 || shift ;;
    --until)      until="${2:-}"; shift 2 || shift ;;
    --windows)    windows="${2:-}"; shift 2 || shift ;;
    *) shift ;;
  esac
done

# JSON-escaped copy of --since for OUTPUT only (the raw value still feeds jq via
# --arg, which is safe). A malformed --since (e.g. containing a `"`) must not
# break the emitted JSON — that would violate the fail-open valid-JSON contract.
since_esc="$(printf '%s' "$since" | tr -d '\000-\037' | sed 's/\\/\\\\/g; s/"/\\"/g')"
until_esc="$(printf '%s' "$until" | tr -d '\000-\037' | sed 's/\\/\\\\/g; s/"/\\"/g')"

# The `until` field is CONDITIONAL, and the three states it separates are the
# point: key absent = no upper bound was applied, key present = this bound was.
# An always-present `"until":""` would collapse those two, and would also change
# the bytes the single existing --since-only caller already reads.
until_json=""
[ -n "$until" ] && until_json="$(printf ',"until":"%s"' "$until_esc")"

# Which counting rule produced a figure. It names the RULE APPLIED, not what was
# found: a directory scan that happens to encounter no subagents/ still reports
# main-loop+subagents, because that is the rule it ran. Naming what was found
# would make the field unreadable as a corpus key, since two runs under identical
# code would carry different values.
#
# ABSENT means an old-rule figure, produced before sub-agent transcripts were
# counted at all. That is the one interpretation needing no migration, and it is
# why this is not emitted as "" the way `since` is.
counting_rule(){ if [ -n "$transcript" ]; then printf 'explicit-transcript'; else printf 'main-loop+subagents'; fi; }

# ONE definition of the timestamp parser, shared by BOTH jq programs below.
#
# It was briefly two. The argument for putting `--windows` in this file rather than
# in a helper was that a second copy of this parser is the drift the run-clock
# library refused when it kept one `epoch` def for both of its bounds — and then the
# `--windows` block was written with its own verbatim copy of it, reproducing inside
# one file exactly the hazard the placement decision was meant to avoid. Gate A
# caught it. Injected as a variable so there is genuinely one.
#
# Claude Code transcript timestamps carry fractional seconds (2026-07-07T05:46:30.170Z)
# which jq's fromdateiso8601 cannot parse, so the ".<frac>" is stripped before the Z.
RC_EPOCH_DEF='def epoch: if type=="string" then (sub("\\.[0-9]+";"") | fromdateiso8601? // null) else null end;'

emit_null(){
  printf '{"tokens_total":null,"tokens_breakdown":{"input":null,"output":null,"cache_read":null,"cache_creation":null},"model":null,"claude_code_version":null,"tokens_by_skill":{},"messages":0,"transcripts":%d,"since":"%s"%s,"counting_rule":"%s"}\n' "${1:-0}" "$since_esc" "$until_json" "$(counting_rule)"
  exit 0
}

command -v jq >/dev/null 2>&1 || emit_null 0

slug_dir_for(){
  printf '%s/.claude/projects/%s' "$HOME" "$(printf '%s' "$1" | sed 's/[^a-zA-Z0-9]/-/g')"
}

# The main worktree's path, emitted only when the cwd is a LINKED worktree of the
# same repo. Both git dirs are resolved through cd-into + `pwd -P` before being
# compared, because `--git-common-dir` is returned relative from a subdirectory and
# a raw comparison then reports every subdir of the main tree as a worktree.
#
# A nested or embedded repo has its own common-dir, so it compares equal and is
# left alone. Emits git's recorded path AND the symlink-resolved one when they
# differ: the projects dir is named after the path the session process saw, and
# which of the two forms that was cannot be recovered afterwards.
#
# Silent and empty on every failure — git may be absent and the cwd may not be a
# repo. Neither is an error here; both just mean there is no fallback to offer.
# Map a physical path back to the logical form this process would have seen, using
# the prefix substitution that $PWD and `pwd -P` differ by. Load-bearing on macOS,
# where /var is a symlink to /private/var: git reports every path physically while
# the projects dir is named after the logical one, so without this the retarget
# resolves a directory that never existed. Prints nothing when there is no symlink
# to undo or the target lies outside the substituted prefix.
logicalise(){
  local target="$1" lp pp
  lp="$PWD"; pp="$(pwd -P 2>/dev/null)" || return 0
  [ -n "$pp" ] && [ "$lp" != "$pp" ] || return 0
  while [ "${lp%/*}" != "$lp" ] && [ "${pp%/*}" != "$pp" ] && [ "${lp##*/}" = "${pp##*/}" ]; do
    lp="${lp%/*}"; pp="${pp%/*}"
  done
  case "$target" in
    "$pp"/*) printf '%s%s\n' "$lp" "${target#"$pp"}" ;;
  esac
  return 0
}

# Every question below is about THIS DIRECTORY, so it must be answered from the
# directory. GIT_DIR and GIT_COMMON_DIR override repository discovery, so with
# either exported the probe answers for whatever repo they name instead: a cwd
# that is no worktree at all can pass the linked-worktree test, and the main
# worktree it then names can belong to an unrelated repo whose transcripts are
# summed and reported as this run's cost. That figure is non-null and wrong
# rather than fail-open, and nothing downstream can tell it from a correct one —
# which is the one failure this helper's reach constraint exists to prevent.
git_from_cwd(){ env -u GIT_DIR -u GIT_COMMON_DIR git "$@"; }

main_worktree_paths(){
  command -v git >/dev/null 2>&1 || return 0
  local gd gcd recorded p l
  gd="$(cd "$(git_from_cwd rev-parse --absolute-git-dir 2>/dev/null)" 2>/dev/null && pwd -P)" || return 0
  gcd="$(cd "$(git_from_cwd rev-parse --git-common-dir 2>/dev/null)" 2>/dev/null && pwd -P)" || return 0
  [ -n "$gd" ] && [ -n "$gcd" ] || return 0
  [ "$gd" != "$gcd" ] || return 0

  local out=("$(dirname "$gcd")")
  recorded="$(git_from_cwd worktree list --porcelain 2>/dev/null | awk '/^worktree /{print substr($0,10); exit}')"
  [ -n "$recorded" ] && out+=("$recorded")

  for p in "${out[@]}"; do
    [ -d "$p" ] && printf '%s\n' "$p"
    l="$(logicalise "$p")"
    [ -n "$l" ] && [ -d "$l" ] && printf '%s\n' "$l"
  done
  return 0
}

# --- Resolve the transcript file list ----------------------------------------
files=()
if [ -n "$transcript" ]; then
  [ -f "$transcript" ] || emit_null 0
  files=("$transcript")
else
  # The cwd's own directory comes first, so a session genuinely started here keeps
  # resolving exactly as it did before; the main worktree is only ever a fallback.
  candidates=("$(slug_dir_for "$PWD")")
  while IFS= read -r main_path; do
    [ -n "$main_path" ] && candidates+=("$(slug_dir_for "$main_path")")
  done < <(main_worktree_paths)

  # A candidate must EXIST and hold at least one transcript to win. An empty
  # directory falls through instead of resolving to a sum over no files, which
  # would report 0 where the contract requires null.
  #
  # TWO shapes count as a transcript, because a session's sub-agent work is stored
  # separately and was invisible here until this glob existed: the session's own
  # transcript at the top level, and one file per spawned agent under
  # <session-uuid>/subagents/. Enumerated against a real tree rather than assumed --
  # every sub-agent transcript is <session>/subagents/agent-<hex>.jsonl, one level
  # deep, and the sibling agent-<hex>.meta.json sidecars are excluded by the .jsonl
  # suffix. The glob is deliberately NOT recursive: `tool-results/` is the only other
  # directory shape under a session and holds no .jsonl at all.
  #
  # Both shapes are gathered BEFORE the emptiness test, so a candidate holding only
  # sub-agent transcripts wins rather than falling through to a later one.
  shopt -s nullglob 2>/dev/null || true
  for dir in "${candidates[@]}"; do
    [ -d "$dir" ] || continue
    files=()
    for f in "$dir"/*.jsonl; do files+=("$f"); done
    for f in "$dir"/*/subagents/agent-*.jsonl; do files+=("$f"); done
    [ "${#files[@]}" -gt 0 ] && break
    files=()
  done
  shopt -u nullglob 2>/dev/null || true
  [ "${#files[@]}" -gt 0 ] || emit_null 0
fi

# --- --windows: N bounded windows, ONE pass ----------------------------------
#
# WHY THIS LIVES HERE rather than in a helper that calls this script N times. Timed
# against a real corpus of 306 transcripts / 208 MB, one scan costs ~1.4s — so a
# seven-phase run asking per-phase would add roughly 11 seconds to every handover,
# and it would grow with the PROJECT'S whole transcript history rather than with the
# run's own data. All windows cost one scan here.
#
# The alternative was a separate helper re-implementing the aggregation. That would
# duplicate the `epoch` def, the `message.usage` summing and the sidechain glob —
# three things this file owns — and a second copy of a timestamp parser is exactly
# the drift the run-clock library refused when it kept ONE `epoch` def for both of
# its bounds.
#
# Input is a JSON array of `[since, until]` pairs; either may be "" for unbounded.
# Output is `{"windows":[{...breakdown...}, ...]}` in the SAME ORDER, one object per
# window, each carrying the same null-not-zero contract as a single-window run: a
# window matching no messages is null throughout, never 0.
if [ -n "$windows" ]; then
  printf '%s' "$windows" | jq empty 2>/dev/null || emit_null "${#files[@]}"
  wout="$(jq -n --argjson w "$windows" "$RC_EPOCH_DEF"'
    [ inputs | select(.type == "assistant" and .message.usage != null)
      | { t: (.timestamp | epoch), u: .message.usage } ] as $m
    | { windows: [ $w[] | . as $win
        | ($win[0] | if . == "" or . == null then null else epoch end) as $a
        | ($win[1] | if . == "" or . == null then null else epoch end) as $b
        | [ $m[] | select( ($a == null or (.t != null and .t >= $a))
                       and ($b == null or (.t != null and .t <  $b)) ) ] as $sel
        | if ($sel | length) == 0
          then { input: null, output: null, cache_read: null, cache_creation: null, total: null, messages: 0 }
          else { input:          ([$sel[].u.input_tokens // 0]                | add),
                 output:         ([$sel[].u.output_tokens // 0]               | add),
                 cache_read:     ([$sel[].u.cache_read_input_tokens // 0]     | add),
                 cache_creation: ([$sel[].u.cache_creation_input_tokens // 0] | add),
                 messages:       ($sel | length) }
               | . + { total: (.input + .output + .cache_read + .cache_creation) }
          end ] }
  ' "${files[@]}" 2>/dev/null || true)"
  [ -n "$wout" ] && printf '%s' "$wout" | jq empty 2>/dev/null || emit_null "${#files[@]}"
  printf '%s\n' "$(printf '%s' "$wout" | jq -c --arg cr "$(counting_rule)" '. + {counting_rule: $cr}')"
  exit 0
fi

# --- Sum message.usage across all files in a single streaming jq pass ---------
agg="$(jq -n --arg since "$since" --arg until "$until" "$RC_EPOCH_DEF"'
  # Claude Code transcript timestamps carry fractional seconds (e.g.
  # 2026-07-07T05:46:30.170Z), which jq fromdateiso8601 canNOT parse. Strip the
  # ".<frac>" before the Z (and any trailing offset colon is already absent for
  # UTC "Z") so both sides parse to epoch seconds and compare numerically.
  ($since | if . == "" then null else epoch end) as $s
  # $u is resolved by the SAME `epoch` def as $s, in the SAME invocation. A second
  # jq call or a bash-side date check would be a second parser, and a value the two
  # disagreed about would make the window silently not the one the caller asked for.
  | ($until | if . == "" then null else epoch end) as $u
  | reduce inputs as $l (
      {input:0, output:0, cache_read:0, cache_creation:0, messages:0, model:"", version:"", by_skill:{}};
      if ($l.type == "assistant") and ($l.message.usage != null)
         and ( ($l.timestamp | epoch) as $t
               | ( $s == null or (($t != null) and ($t >= $s)) )
                 and ( $u == null or (($t != null) and ($t <  $u)) ) )
      then
        .input          += ($l.message.usage.input_tokens // 0)
        | .output       += ($l.message.usage.output_tokens // 0)
        | .cache_read   += ($l.message.usage.cache_read_input_tokens // 0)
        | .cache_creation += ($l.message.usage.cache_creation_input_tokens // 0)
        | .messages     += 1
        # last-seen (within scope) model + Claude Code version — anonymous.
        | .model        = (if (($l.message.model // "") == "") then .model else $l.message.model end)
        | .version      = (if (($l.version // "") == "") then .version else $l.version end)
        # output tokens bucketed by the skill that produced them (deterministic,
        # from attributionSkill; "priest-crusher:" prefix stripped, unattributed -> "base").
        # This is the reliable "where did the cost go" split, and it now spans
        # sub-agent work too: Task/Agent verifier and review-subagent tokens ARE
        # counted, read from <session>/subagents/agent-*.jsonl. They were never
        # missing from disk — the file list simply did not look there.
        | ( ($l.attributionSkill // "base") | sub("^priest-crusher:"; "") ) as $sk
        | .by_skill[$sk] = ((.by_skill[$sk] // 0) + ($l.message.usage.output_tokens // 0))
      else . end
    )
  | .total = (.input + .output + .cache_read + .cache_creation)
  # A non-empty --until that `epoch` could not read. Reported rather than inferred
  # from a zero message count: "the bound was unreadable" and "the window was empty"
  # both emit null, and only one of them is a mistake by the caller.
  | .until_unparsed = (($until != "") and ($u == null))
' "${files[@]}" 2>/dev/null || true)"

[ -n "$agg" ] || emit_null "${#files[@]}"
printf '%s' "$agg" | jq empty 2>/dev/null || emit_null "${#files[@]}"

# Fail open on an unreadable --until rather than summing a window the caller did
# not get. Placed before the message-count guard so the reason is this check, not
# a side effect of the count.
case "$(printf '%s' "$agg" | jq -r '.until_unparsed // false' 2>/dev/null)" in
  true) emit_null "${#files[@]}" ;;
esac

messages="$(printf '%s' "$agg" | jq -r '.messages // 0' 2>/dev/null || echo 0)"
case "$messages" in ''|*[!0-9]*) messages=0 ;; esac
[ "$messages" -gt 0 ] || emit_null "${#files[@]}"   # no matching data -> null, not 0

total="$(printf '%s' "$agg" | jq -r '.total // 0')"
in_tok="$(printf '%s' "$agg" | jq -r '.input // 0')"
out_tok="$(printf '%s' "$agg" | jq -r '.output // 0')"
cr_tok="$(printf '%s' "$agg" | jq -r '.cache_read // 0')"
cc_tok="$(printf '%s' "$agg" | jq -r '.cache_creation // 0')"
# model / Claude Code version — anonymous tokens; sanitize to a safe charset and
# emit as JSON string or null (keeps the fail-open valid-JSON contract).
model="$(printf '%s' "$agg" | jq -r '.model // ""' | tr -cd 'A-Za-z0-9._-')"
ccver="$(printf '%s' "$agg" | jq -r '.version // ""' | tr -cd 'A-Za-z0-9._-')"
model_json="null"; [ -n "$model" ] && model_json="\"$model\""
ccver_json="null"; [ -n "$ccver" ] && ccver_json="\"$ccver\""
# by-skill map is already valid JSON built by jq; pass through (fallback {}).
by_skill_json="$(printf '%s' "$agg" | jq -c '.by_skill // {}' 2>/dev/null || echo '{}')"
[ -n "$by_skill_json" ] || by_skill_json='{}'

printf '{"tokens_total":%s,"tokens_breakdown":{"input":%s,"output":%s,"cache_read":%s,"cache_creation":%s},"model":%s,"claude_code_version":%s,"tokens_by_skill":%s,"messages":%s,"transcripts":%d,"since":"%s"%s,"counting_rule":"%s"}\n' \
  "$total" "$in_tok" "$out_tok" "$cr_tok" "$cc_tok" "$model_json" "$ccver_json" "$by_skill_json" "$messages" "${#files[@]}" "$since_esc" "$until_json" "$(counting_rule)"

exit 0
