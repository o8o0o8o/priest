#!/usr/bin/env bash
# phase-tokens.sh — token cost per PHASE of one run, from measured boundaries.
#
# NOT a hook. A pure reader, invoked by the orchestrator at Phase 5 beside
# token-usage.sh. It answers the question the whole-run figure cannot: where did a
# run's tokens actually go.
#
# HOW IT COMPOSES THREE PRIMITIVES, none of which it re-implements:
#   - `.run-phases.jsonl` (hooks/lib/run-clock.sh) supplies boundaries that were
#     MEASURED from `date -u` rather than narrated by a model. That distinction is
#     the reason this file can exist: driving the same split from `state.history`
#     timestamps was measured returning null for five of six phases, because the
#     narrated timeline had run 3x ahead of the real one.
#   - `token-usage.sh --windows` does the summing, in ONE pass over the corpus.
#   - `counting_rule` (also token-usage.sh) says which counting rule produced the
#     numbers, and is carried through unchanged.
#
# WHAT IT REFUSES TO DO, and each refusal has a reason:
#
#   1. IT NEVER TURNS AN ABSENCE INTO A ZERO. A phase the run never entered is
#      absent from the map. A phase entered whose window held no messages is
#      present with null members. Those are different facts and a `0` would erase
#      the difference — the same null-not-zero contract token-usage.sh already
#      keeps for a failed measurement.
#   2. IT NEVER ABSORBS THE REMAINDER. Messages can legitimately fall outside every
#      window: anything before the first boundary, and anything in a gap if the log
#      is incomplete. Spreading those across phases would produce a plausible number
#      nobody can source. The difference is emitted as `residual`.
#   3. IT NEVER CONSULTS `state.history`. The map is derived from the phase log
#      alone. Reconciling the two would make this figure depend on exactly the
#      narrated timeline it exists to replace.
#   4. IT OWNS NO PHASE VOCABULARY. Keys come from the log. A phase name this file
#      has never heard of is carried through, and pre-seeding a known list with
#      nulls would make "never entered" indistinguishable from "entered and empty".
#
# CONSECUTIVE DUPLICATE ROWS ARE COLLAPSED FIRST, and that is not tidying. The
# writer's dedup is check-then-act and deliberately unlocked, so two concurrent
# stamps at one transition can both append — measured at 20/20 with three racing
# stamps. Left uncollapsed, the duplicate becomes a zero-length window inside a real
# phase and corrupts the very figure this file produces.
#
# THE LAST ROW ALWAYS OWNS AN OPEN WINDOW, `done` or not. Every row's window ends at
# the next row's stamp; the final row has no successor. A run abandoned mid-`execute`
# is as valid an input as one that reached `done`.
#
# Failure policy: FAIL OPEN. Missing jq, missing state, missing or unreadable log,
# malformed lines, unparseable timestamps — all emit `{"tokens_by_phase":null}` and
# exit 0. A null map means "not measured", never "measured as nothing".
#
# Usage:   phase-tokens.sh --state <STATE.json path> [--transcript <file>]
# Output:  {"tokens_by_phase":{...}|null,"residual":{...}|null,
#           "counting_rule":"...","windows":N}

set -uo pipefail

state=""; transcript=""; since=""
while [ $# -gt 0 ]; do
  case "$1" in
    --state)      state="${2:-}"; shift 2 || shift ;;
    --transcript) transcript="${2:-}"; shift 2 || shift ;;
    --since)      since="${2:-}"; shift 2 || shift ;;
    *) shift ;;
  esac
done

emit_null(){ printf '{"tokens_by_phase":null,"residual":null,"counting_rule":null,"windows":0,"dropped_rows":0}\n'; exit 0; }

command -v jq >/dev/null 2>&1 || emit_null
[ -n "$state" ] || emit_null

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)" || emit_null
TU="$SCRIPT_DIR/token-usage.sh"
[ -f "$TU" ] || emit_null

phases="$(dirname "$state")/.run-phases.jsonl"
[ -f "$phases" ] || emit_null

# Collapse consecutive duplicates, drop rows that are not usable, and pair each row
# with its successor. `phase` and `at` must both be present and non-empty; a row
# failing that is dropped rather than guessed at, and the drop shows up in the
# residual rather than being hidden.
dropped="$(jq -s -c '
  [ .[] | select((type != "object")
                 or (.phase // "") == "" or (.at // "") == ""
                 or ((.at | sub("\\.[0-9]+"; "") | fromdateiso8601? // null) == null)) ] | length
' "$phases" 2>/dev/null || echo 0)"
case "$dropped" in ''|*[!0-9]*) dropped=0 ;; esac

pairs="$(jq -s -c '
  # A ROW WHOSE `at` DOES NOT PARSE IS DROPPED, not carried. Fed onward it would
  # reach --windows, which resolves an unreadable bound to NO bound for that window —
  # the same rule that let an unparseable --since restore an unbounded scan, one hop
  # upstream. A single corrupt stamp would silently widen the window starting there
  # AND the one ending there, and two widened neighbours can overlap and double-count
  # a message. Dropping the row instead pushes its messages into the residual, where
  # an unattributable token is supposed to go.
  #
  # The rule is the reader own: strip fractional seconds, then fromdateiso8601. Not a
  # second parser — a third copy of a timestamp rule is how they drift apart.
  [ .[] | select(type == "object")
        | select((.phase // "") != "" and (.at // "") != "")
        | select((.at | sub("\\.[0-9]+"; "") | fromdateiso8601? // null) != null)
        | {phase: .phase, at: .at} ]
  | reduce .[] as $r ([]; if (length > 0 and .[-1].phase == $r.phase) then . else . + [$r] end)
  | [ range(0; length) as $i | { phase: .[$i].phase,
                                 since: .[$i].at,
                                 until: (if $i + 1 < length then .[$i+1].at else "" end) } ]
' "$phases" 2>/dev/null || true)"
[ -n "$pairs" ] || emit_null
printf '%s' "$pairs" | jq -e 'type == "array" and length > 0' >/dev/null 2>&1 || emit_null

wins="$(printf '%s' "$pairs" | jq -c '[ .[] | [.since, .until] ]' 2>/dev/null || true)"
[ -n "$wins" ] || emit_null

# ONE pass for every window. See token-usage.sh's --windows comment for why this is
# not N invocations: a scan of a real corpus costs ~1.4s and grows with the whole
# project's history, so per-phase invocation would tax every handover.
# THE WHOLE-RUN CALL MUST BE RUN-SCOPED. Without a bound it globs every transcript
# under the project slug — every run this project has ever executed — so the residual
# stops meaning "what fell outside this run's phases" and starts meaning "everything
# any other run ever did". That is the plausible-number-nobody-can-source failure this
# file exists to prevent, arriving through its own reconciliation.
#
# So `--since` is REQUIRED unless `--transcript` bounds the read to one file. The
# caller passes the same value Phase 5 already passes for its own whole-run figure,
# and the two figures are then scoped identically — which is what makes comparing
# them meaningful.
if [ -z "$transcript" ] && [ -z "$since" ]; then emit_null; fi

# AND IT MUST ACTUALLY PARSE. A non-empty `--since` clears the check above while
# token-usage.sh resolves an unreadable one to "no lower bound" — deliberately, and
# documented there — so `--since garbage` silently restores the unbounded corpus scan
# the guard exists to prevent. Measured: an unrelated transcript leaked 9999 tokens
# into the residual with no error and no null.
#
# The first version of this guard asked "is --since present". That is the same
# fixture-convenience blind spot that hid the unbounded scan one clause earlier,
# recurring one clause later: presence is not validity.
if [ -n "$since" ]; then
  jq -n --arg s "$since" \
    'if ($s | sub("\\.[0-9]+"; "") | fromdateiso8601? // null) == null then empty else 1 end' \
    2>/dev/null | grep -q 1 || emit_null
fi

if [ -n "$transcript" ]; then
  measured="$(bash "$TU" --transcript "$transcript" --windows "$wins" 2>/dev/null || true)"
  whole="$(bash "$TU" --transcript "$transcript" ${since:+--since "$since"} 2>/dev/null || true)"
else
  measured="$(bash "$TU" --windows "$wins" 2>/dev/null || true)"
  whole="$(bash "$TU" --since "$since" 2>/dev/null || true)"
fi
if [ -z "$measured" ]; then emit_null; fi
printf '%s' "$measured" | jq -e 'has("windows")' >/dev/null 2>&1 || emit_null
[ -n "$whole" ] || emit_null

# The whole-run figure is measured INDEPENDENTLY, not summed from the parts, so the
# reconciliation below compares two separately-derived numbers rather than restating
# one. The residual is whatever the windows did not cover.
printf '%s\n' "$(jq -n -c \
  --argjson p "$pairs" --argjson m "$measured" --argjson w "$whole" --argjson d "$dropped" '
  ($m.windows // []) as $win
  # A PHASE ENTERED TWICE IS SUMMED, NOT OVERWRITTEN. The writer deliberately records
  # a re-entry as a second row — a resume, or a review loop reopening a phase — because
  # collapsing it would erase the loop a per-phase reading exists to measure. Keying a
  # map on the phase name and letting `from_entries` keep the last occurrence would
  # throw the earlier one away silently, AND break the reconciliation, since the
  # residual is computed from every window. So occurrences of one phase are summed and
  # their count is reported; `since`/`until` name the FIRST and LAST bounds it spanned.
  #
  # Nulls do not become zeros here: a phase is null only if EVERY occurrence was
  # unmeasurable. One measured occurrence makes the phase measured.
  | ( [ range(0; ($p | length)) | { phase: $p[.].phase, w: $win[.], p: $p[.] } ]
      | group_by(.phase)
      | map( { key: .[0].phase,
               value: ( { occurrences: length,
                          since: (.[0].p.since),
                          until: (.[-1].p.until),
                          messages: ([ .[] | .w.messages // 0 ] | add) }
                        + ( if ([ .[] | select(.w.output != null) ] | length) == 0
                            then { input: null, output: null, cache_read: null, cache_creation: null, total: null }
                            else { input:          ([ .[] | .w.input // 0 ]          | add),
                                   output:         ([ .[] | .w.output // 0 ]         | add),
                                   cache_read:     ([ .[] | .w.cache_read // 0 ]     | add),
                                   cache_creation: ([ .[] | .w.cache_creation // 0 ] | add),
                                   total:          ([ .[] | .w.total // 0 ]          | add) }
                            end ) ) } )
      | from_entries ) as $bp
  | { tokens_by_phase: $bp,
      # THE RESIDUAL IS NULL WHEN THE WHOLE IS NULL, never a number derived from a
      # missing one. `// 0` on the whole-run figure would substitute zero for
      # "unmeasured" and emit a real-looking, usually negative, residual — precisely
      # the plausible-number-nobody-can-source failure the header of this file says it
      # exists to prevent, arriving through its own reconciliation. token-usage.sh
      # fail-opens to null on several ordinary paths (no qualifying messages in the
      # bound, an unreadable transcript, a jq failure), so this is not adversarial.
      #
      # `// 0` on the WINDOW sums is correct and stays: an unmeasurable window has no
      # summable value, contributes nothing, and keeps its own null wherever it is
      # exposed in tokens_by_phase.
      residual:
        ( if $w.tokens_breakdown.output == null or $w.tokens_total == null
          then { output: null, total: null }
          else { output: ($w.tokens_breakdown.output - ([ $win[] | .output // 0 ] | add // 0)),
                 total:  ($w.tokens_total            - ([ $win[] | .total  // 0 ] | add // 0)) }
          end ),
      counting_rule: ($m.counting_rule // null),
      windows: ($win | length),
      # DROPPED ROWS ARE COUNTED, because dropping one is not free. A row whose
      # timestamp cannot be read carries no information about where its boundary was,
      # so the previous phase window necessarily runs on to the next readable stamp
      # and ABSORBS messages that belonged to the dropped phase. That is a
      # mis-attribution rather than an unattributable token, and the reconciliation
      # still balances — which is exactly why it has to be surfaced rather than
      # inferred. Non-zero here means the map is degraded: some phase is over-credited
      # by an unknown amount and the phase that was dropped is missing entirely.
      dropped_rows: $d }
')"
exit 0
