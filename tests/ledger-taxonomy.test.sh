#!/usr/bin/env bash
# ledger-taxonomy.test.sh — fixture tests for lib/consume-at.json.
#
# The routing table is static data, so it is testable without a plugin, a
# worktree, or a run. Every one of the seven kinds is covered in BOTH directions:
# a positive assertion that its consume_at is exactly the specified set, and a
# NEAR-MISS asserting it does not contain a phase it must never route to. The
# near-miss is the point of the suite — a table of positive assertions passes
# vacuously the moment someone widens a phase list, which is exactly the mutation
# this file exists to fail on.
#
# Two whole-table invariants matter as much as the per-kind ones, and neither is
# implied by the key set:
#   * PHASE VOCABULARY IS CLOSED. A typo'd phase ("cod-review") routes nowhere and
#     would satisfy every key-set and non-emptiness check silently.
#   * NO DUPLICATES. ["plan","plan"] is a non-empty array of valid phases and
#     would otherwise pass unflagged.
#
# consume_at is a SET, not a sequence: comparisons sort both sides, because phase
# order carries no meaning and pinning it would make a harmless reordering red.
#
# Override the table under test with LEDGER_TABLE — that is what lets the mutation
# check point this suite at a scratch copy without editing it.
#
# Usage: bash tests/ledger-taxonomy.test.sh
#        LEDGER_TABLE=/tmp/mutated.json bash tests/ledger-taxonomy.test.sh

set -uo pipefail

# --- settings isolation ---------------------------------------------------
# priest now resolves settings from a config file when an env var is unset. A
# suite that let that file be the real one would pass or fail on whatever the
# developer happens to have configured — and the cases that assert an ABSENCE
# (`env -u PRIEST_NOTIFY_CMD`, an unset telemetry endpoint) are exactly the ones
# a stray config would quietly satisfy.
#
# /dev/null, not a temp file. The resolver skips any path that is not a regular
# file, so this reads as "nothing configured" — and it needs no cleanup, which
# matters because most suites install their own EXIT trap further down and a trap
# added here would simply be overwritten by it.
export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"
# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CANON="$HERE/../lib/consume-at.json"
TABLE="${LEDGER_TABLE:-$CANON}"
pass=0; fail=0

# An overridden table must never be mistaken for a clean bill of health on the
# real one. The override exists for the AC-9 mutation check, so it cannot fail the
# suite — but a LEDGER_TABLE left exported in a shell turns `tests/run-all.sh`
# into a false green: it would print "all suites passed" having certified a
# scratch file it was handed instead of the table in the repo. So the notice
# BRACKETS the result, above and below, on stdout and stderr, where a reader of
# run-all.sh's output cannot miss it next to the pass/fail count.
overridden=0
[ "$TABLE" != "$CANON" ] && overridden=1
warn_override() {
  [ "$overridden" -eq 1 ] || return 0
  printf '!! LEDGER_TABLE override in effect — this run does NOT certify %s\n' "$CANON"
  printf '!! LEDGER_TABLE override in effect — this run does NOT certify %s\n' "$CANON" >&2
}

ok()   { printf 'ok   %s\n' "$1"; pass=$((pass+1)); }
bad()  { printf 'FAIL %s\n  %s\n' "$1" "$2"; fail=$((fail+1)); }

# jq_true <name> <filter> — the filter must evaluate truthy against the table.
jq_true() {
  local name="$1" filter="$2" out
  out="$(jq -e "$filter" "$TABLE" 2>&1)" \
    && ok "$name" \
    || bad "$name" "filter returned: ${out:-false}"
}

# eq <name> <expected> <filter> — the filter's raw output must equal <expected>.
eq() {
  local name="$1" want="$2" filter="$3" got
  got="$(jq -r "$filter" "$TABLE" 2>&1)"
  [ "$got" = "$want" ] && ok "$name" || bad "$name" "want [$want], got [$got]"
}

# routes <kind> <phase,phase,...> — POSITIVE: the kind's set is exactly this.
# Order-insensitive on both sides.
routes() {
  local kind="$1" want="$2"
  eq "positive: $kind routes to exactly {$want}" "$want" \
     "(.kinds[\"$kind\"] // []) | sort | join(\",\")"
}

# never <kind> <phase> — NEAR-MISS: the kind must NOT contain <phase>.
# This is the assertion that has to go red when someone widens the list.
never() {
  local kind="$1" phase="$2"
  jq_true "near-miss: $kind must NOT route to $phase" \
          "(.kinds[\"$kind\"] // []) | index(\"$phase\") | not"
}

printf '=== table: %s\n' "$TABLE"
warn_override

# ---- whole-table shape -------------------------------------------------------
jq_true "table parses as JSON"                 '.'
jq_true "table_version is present and equals 1" '.table_version == 1'
eq  "exactly the seven specified kinds" \
    "defect,doc-drift,drift,hazard,perf,security,test-gap" \
    '.kinds | keys_unsorted | sort | join(",")'
jq_true "convention is absent (dropped: zero observed population)" \
        '.kinds | has("convention") | not'
jq_true "every consume_at is a non-empty array" \
        '[.kinds[] | select((type == "array" and length > 0) | not)] | length == 0'

# ---- whole-table invariants the key set does not imply -----------------------
# Two assertions, deliberately not one. The first pins the DECLARED vocabulary so
# the file cannot quietly widen what it calls legal; the second checks every phase
# actually used against that same declared set, binding the two together. The
# `. as $t` binding is what makes .phase_vocabulary reachable from inside
# .kinds[][]; without it jq errors ("Cannot index string with string
# \"phase_vocabulary\"", exit 5), which this harness reports as FAIL — a permanent
# false RED, not a silent pass. Stated precisely because this repo treats
# test-failure-mode claims as load-bearing, and an earlier draft of this comment
# had the direction backwards.
jq_true "declared phase_vocabulary is exactly the closed set" \
        '(.phase_vocabulary | sort) == ["code-review","docs","implement","plan","verify"]'
jq_true "every phase used is a member of the declared vocabulary (a typo cannot pass)" \
        '. as $t | [$t.kinds[][] | select(IN($t.phase_vocabulary[]) | not)] | length == 0'
jq_true "no kind lists a duplicate phase" \
        '[.kinds[] | select((unique | length) != length)] | length == 0'

# ---- the seven kinds, both directions ---------------------------------------
# Positive: the exact set. Near-miss: a phase this kind must never route to,
# each pair fixed so the mutation procedure is repeatable rather than improvised.
routes defect     "code-review,plan"
never  defect     docs           # a defect is not a docs-phase edit

routes security   "code-review,plan"
never  security   docs           # same as defect

routes hazard     "implement,plan"
never  hazard     code-review    # actionable while writing, not while reviewing

routes test-gap   "plan,verify"
never  test-gap   docs           # the fixture is written at verify, not docs

routes drift      "plan"
never  drift      implement      # a scoping warning; nothing to do later

routes perf       "code-review,implement"
never  perf       plan           # usually already accepted at approval

routes doc-drift  "docs"
never  doc-drift  plan           # not a planning decision

printf '\n%d passed, %d failed\n' "$pass" "$fail"
warn_override
[ "$fail" -eq 0 ] || exit 1
