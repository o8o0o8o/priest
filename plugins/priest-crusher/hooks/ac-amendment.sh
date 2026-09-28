#!/usr/bin/env bash
# ac-amendment.sh — did the run keep every acceptance criterion it was handed?
#
# NOT a hook. A pure reader the priest-crusher orchestrator runs at the end of
# Phase 1 and again at Gate A entry. It reads `acceptance.handed[]` from STATE.json
# and checks that each handed criterion's text still appears, word for word, in
# the `## Acceptance Criteria` section of PLAN.md.
#
# WHY. Criteria handed to a run (by a dispatcher's split, or typed by a human) are
# the contract (R58). The run may ADD criteria — recon finds what the caller could
# not see — and those go in `acceptance.amendment.added[]`. It may never drop or
# weaken one. "Weaken" is not something a script can judge, so the test is the
# one R58 already states: verbatim. A reworded criterion no longer appears and is
# reported exactly like a dropped one. Both are a stop, never an edit.
#
# Matching is whole-cell equality against the AC table after collapsing runs of
# whitespace (and CR), so a criterion reflowed inside its cell still matches.
# Nothing else is normalised: a changed word, number, case, quote or backtick is
# a change, and a cell that merely CONTAINS the criterion is not a match.
#
# Output (one line of JSON):
#   { verdict: "ok"|"none"|"drop"|"unreadable", handed, added, missing:[ids], note? }
# Exit: 0 ok or none (nothing handed — the ordinary direct run), 2 drop,
#       3 unreadable. Any non-zero exit is a stop.
#
# FAILS CLOSED, unlike requirements-coverage.sh: when criteria were handed but the
# plan cannot be read, nothing proves they survived, so it reports unreadable.
#
# A handed id listed in `acceptance.released[]` is skipped: that is the human's
# answer to an earlier drop stop, recorded from their reply, never by the run.
#
# IDS. An entry without an explicit `id` gets `h<n>`, the lowest n that no
# explicit id and no earlier auto id already uses — so a release names exactly
# one criterion. Two entries sharing an explicit id are unreadable (exit 3):
# one release would otherwise skip both.
#
# THE SOURCE OF TRUTH. handed[] is itself written by the run, so it is checked
# against where it came from before the plan is checked against it:
#   - `acceptance.source` set (a dispatched child: the handover's
#     `Acceptance source: <path>` line, a JSON file whose `.acceptance[]` is the
#     child's criteria) -> every source criterion must be a handed text, word for
#     word after whitespace collapsing. Missing or weakened -> drop (2); a source
#     that cannot be read or has no acceptance[] -> unreadable (3).
#   - no source (a direct /priest-crusher run, AP3) -> every handed text must
#     appear verbatim in the task text as typed, `.description`. Never a skip.
#     But a task text carrying a `Dispatch child: <id>` line is one child of a
#     split, and priest names a source for every split child: no source there
#     is unreadable (3), never a silent fall back to the weaker task-text check.
#     `Run answers:` is NOT that marker — an unsplit dispatched run carries it
#     and has no decomposition to name, so it keeps the task-text path.
#
# Usage: ac-amendment.sh <STATE.json> <PLAN.md>   (the source path is read from STATE)

set -uo pipefail

state="${1:-}"
plan="${2:-}"

emit(){ printf '%s\n' "$1"; exit "$2"; }

command -v jq >/dev/null 2>&1 || emit '{"verdict":"unreadable","note":"jq unavailable"}' 3
[ -r "$state" ] || emit '{"verdict":"unreadable","note":"STATE.json not readable"}' 3

handed_n="$(jq -r '(.acceptance.handed // []) | if type=="array" then length else "bad" end' "$state" 2>/dev/null)" \
  || emit '{"verdict":"unreadable","note":"STATE.json is not JSON"}' 3
[ "$handed_n" = "bad" ] && emit '{"verdict":"unreadable","note":"acceptance.handed is not an array"}' 3
added_n="$(jq -r '(.acceptance.amendment.added // []) | length' "$state" 2>/dev/null || echo 0)"

# A named source with nothing handed is not "none": every source criterion was
# dropped on the first write, so fall through to the source check.
if [ "$handed_n" -eq 0 ] && [ -z "$(jq -r '.acceptance.source // ""' "$state")" ]; then
  emit "{\"verdict\":\"none\",\"handed\":0,\"added\":$added_n,\"missing\":[]}" 0
fi

[ -r "$plan" ] || emit "{\"verdict\":\"unreadable\",\"handed\":$handed_n,\"note\":\"PLAN.md not readable\"}" 3

squash(){ tr '\r\n\t' '   ' | tr -s ' ' | sed 's/^ //; s/ $//'; }

# Every table cell in the AC section, one per line, whitespace squashed. A cell
# boundary is an unescaped `|`; an escaped `\|` is a literal pipe inside a cell.
# The section ends at the next `## ` heading, so a criterion quoted in
# Clarifications or Critique does not count as kept.
SOH="$(printf '\001')"   # stands in for an escaped pipe while cells are split
cells="$(awk '/^## Acceptance Criteria[[:space:]]*$/{f=1; next} /^## /{f=0} f && /^[[:space:]]*\|/' "$plan" \
  | sed "s/\\\\|/$SOH/g" | tr '|' '\n' | tr "$SOH" '|' \
  | while IFS= read -r c; do printf '%s' "$c" | squash; printf '\n'; done)"
[ -n "$cells" ] || emit "{\"verdict\":\"unreadable\",\"handed\":$handed_n,\"note\":\"no Acceptance Criteria table\"}" 3

# Resolve ids once. Explicit ids first; auto ids take the lowest free h<n>.
ids_json="$(jq -c '
  (.acceptance.handed) as $h
  | [$h[] | .id // empty | tostring] as $explicit
  | reduce range(0; $h | length) as $i ({used: $explicit, out: []};
      if ($h[$i].id // null) != null then .out += [$h[$i].id | tostring]
      else .used as $u
           | (first(range(1; 100000) | "h\(.)" | select(. as $c | $u | index([$c]) | not))) as $c
           | .used += [$c] | .out += [$c] end)
  | .out' "$state" 2>/dev/null)" \
  || emit '{"verdict":"unreadable","note":"cannot resolve handed ids"}' 3
# `source:<n>` names a source criterion; a handed id in that namespace would let
# one release skip two checks.
reserved="$(printf '%s' "$ids_json" | jq -r 'map(select(startswith("source:"))) | join(",")')"
[ -z "$reserved" ] || emit "$(jq -nc --argjson n "$handed_n" --arg d "$reserved" '{verdict:"unreadable",handed:$n,note:("handed id uses the reserved source: prefix: " + $d)}')" 3
dups="$(printf '%s' "$ids_json" | jq -r 'group_by(.) | map(select(length > 1) | .[0]) | join(",")')"
[ -z "$dups" ] || emit "$(jq -nc --argjson n "$handed_n" --arg d "$dups" '{verdict:"unreadable",handed:$n,note:("duplicate handed id: " + $d)}')" 3

missing=()

# 1. handed[] against its source of truth.
source_path="$(jq -r '.acceptance.source // ""' "$state")"
handed_texts="$(i=0; while [ "$i" -lt "$handed_n" ]; do
  jq -r --argjson i "$i" '.acceptance.handed[$i].text // ""' "$state" | squash; printf '\n'; i=$((i + 1)); done)"
if [ -n "$source_path" ]; then
  [ -r "$source_path" ] || emit "{\"verdict\":\"unreadable\",\"handed\":$handed_n,\"note\":\"acceptance source not readable\"}" 3
  src_n="$(jq -r '.acceptance | if type=="array" and length > 0 then length else "bad" end' "$source_path" 2>/dev/null)"
  case "$src_n" in ''|bad) emit "{\"verdict\":\"unreadable\",\"handed\":$handed_n,\"note\":\"acceptance source has no acceptance[]\"}" 3;; esac
  j=0
  while [ "$j" -lt "$src_n" ]; do
    want="$(jq -r --argjson j "$j" '.acceptance[$j] | if type=="object" then .text // "" else tostring end' "$source_path" | squash)"
    [ -n "$want" ] || emit "{\"verdict\":\"unreadable\",\"handed\":$handed_n,\"note\":\"acceptance source criterion $((j + 1)) has no text\"}" 3
    sid="source:$((j + 1))"
    rel="$(jq -r --arg id "$sid" '[(.acceptance.released // [])[] | select((.id | tostring) == $id)] | length' "$state" 2>/dev/null || echo 0)"
    if [ "$rel" = "0" ]; then printf '%s\n' "$handed_texts" | grep -qxF -- "$want" || missing+=("$sid"); fi
    j=$((j + 1))
  done
else
  # Only a split child carries `Dispatch child:`, and priest names a source for
  # every split child. Without one the task-text check below is the weak one (a
  # substring), so the child would silently get it: stop instead. An unsplit
  # dispatched run and a direct run (AP3) carry no such line and keep that path.
  if jq -r '.description // ""' "$state" | grep -q '^[[:space:]]*Dispatch child:'; then
    emit "{\"verdict\":\"unreadable\",\"handed\":$handed_n,\"note\":\"split-child handover (Dispatch child: line) names no Acceptance source\"}" 3
  fi
  task="$(jq -r '.description // ""' "$state" | squash)"
  [ -n "$task" ] || emit "{\"verdict\":\"unreadable\",\"handed\":$handed_n,\"note\":\"no acceptance source and no task text to compare against\"}" 3
fi

# 2. the plan against handed[]. Whole-cell equality, not a substring: "X, unless
# Y" contains "X" and is a weakening of it, so a substring match would call it kept.
# Read by index rather than as TSV, which would re-escape a backslash in the text.
i=0
while [ "$i" -lt "$handed_n" ]; do
  id="$(printf '%s' "$ids_json" | jq -r --argjson i "$i" '.[$i]')"
  released="$(jq -r --arg id "$id" '[(.acceptance.released // [])[] | select((.id | tostring) == $id)] | length' "$state" 2>/dev/null || echo 0)"
  if [ "$released" != "0" ]; then i=$((i + 1)); continue; fi
  needle="$(jq -r --argjson i "$i" '.acceptance.handed[$i].text // ""' "$state" | squash)"
  # An empty criterion would match an empty cell, so it proves nothing.
  [ -n "$needle" ] || emit "$(jq -nc --argjson n "$handed_n" --arg id "$id" '{verdict:"unreadable",handed:$n,note:("handed criterion " + $id + " has no text")}')" 3
  # Direct run: the criterion must be the human's words, as typed. KNOWN LIMIT:
  # free-form task text has no cells, so this is a substring test — a criterion
  # shortened from the typed text ("tests pass" from "tests pass on CI") passes
  # here. The human still sees handed[] at the plan gate; a source file closes it.
  if [ -z "$source_path" ]; then
    case "$task" in *"$needle"*) : ;; *) missing+=("$id"); i=$((i + 1)); continue;; esac
  fi
  printf '%s\n' "$cells" | grep -qxF -- "$needle" || missing+=("$id")
  i=$((i + 1))
done

if [ "${#missing[@]}" -eq 0 ]; then
  emit "{\"verdict\":\"ok\",\"handed\":$handed_n,\"added\":$added_n,\"missing\":[]}" 0
fi
ids="$(printf '%s\n' "${missing[@]}" | jq -R . | jq -sc .)"
emit "{\"verdict\":\"drop\",\"handed\":$handed_n,\"added\":$added_n,\"missing\":$ids}" 2
