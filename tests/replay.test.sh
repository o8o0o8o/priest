#!/usr/bin/env bash
# replay.test.sh — replay lib/classify.jq over real run snapshots.
#
# tests/fixtures/replay/ holds 34 STATE.json snapshots taken from this repo's own
# crusher runs, and labels.tsv holds, for each one, the frozen classifier arguments
# (age_sec, cap, stale_sec) and the surface and route classify.jq returned for it.
#
# THIS IS A REGRESSION GUARD, NOT AN AGREEMENT CORPUS. A label is what the
# classifier said when the fixture was captured, never a human's answer, so
# "agreement" below means "the classifier still routes this snapshot the way it
# did". It says nothing about whether that route was right.
#
# The labels were taken from each snapshot's ORIGINAL content, before any of it
# was rewritten. The committed copies then had the home path replaced, free-text
# prose and path/command text blanked to "[prose removed]", and each run's branch
# name replaced by a neutral run-NN label; the capture refused any fixture whose
# route or surface changed on the way. So every run of this suite also checks
# that the rewritten fixture still routes like the original did.
#
# AN INTENDED ROUTE CHANGE. A commit that moves a route in lib/classify.jq on
# purpose edits that fixture's surface/route columns in labels.tsv in the same
# commit. It never edits a fixture's JSON: the fixture is the observation, the
# label is the expectation. Adding new snapshots needs the capture tool, which is
# not in the repo yet.
#
# The stop classes are declared below, by hand, and nothing binds them to
# classify.jq: a class the classifier gains is not reported until it is added to
# STOP_CLASSES. What the list does hold is the fixtures — a label that is neither a
# declared stop class nor FINISHED_CLASS fails the suite, so no fixture can fall
# outside every line of the report.
#
# Usage: bash tests/replay.test.sh

set -uo pipefail

export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

command -v jq >/dev/null 2>&1 || { echo "SKIP: jq not installed"; exit 77; }

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
FIXTURES="$HERE/fixtures/replay"
CLASSIFY="$REPO/lib/classify.jq"
LABELS_HEADER="$(printf 'fixture\tage_sec\tcap\tstale_sec\tsurface\troute')"
CI_JQ="$(bash -c '. "$1/lib/priest-lib.sh"; printf "%s" "$PRIEST_CI_JQ"' _ "$REPO")"

# surface/route, one per line, in lib/classify.jq's order. A class with no fixture
# is still reported, as n=0.
STOP_CLASSES="clarify-forwarded/escalate
merge-gate/escalate
unclassified/escalate
inconclusive-ac/escalate
crash/answer
plan-approval-exception/escalate
phase1-preapproval/escalate
gate-b-self-inflicted/park
convergence/park
flakiness/answer
loop-budget-ack/answer
external-handoff/park
release-failure/park"
# A finished run: reported on its own line, never counted in a stop class.
FINISHED_CLASS="terminal/none"

pass=0; fail=0
ok()  { printf 'ok   %s\n' "$1"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$1"; fail=$((fail+1)); }

# replay <fixture-dir> <classify.jq> <stop-classes> — classify every fixture with its
# frozen arguments and report agreement with its label: one line per declared stop
# class, then one for finished runs. Returns non-zero on any disagreement, on a
# fixture/label set mismatch, or on a label that is neither a declared stop class nor
# FINISHED_CLASS. Prints fixture names only, never the directory, so the report is
# the same wherever the fixtures live.
replay() {
  local dir="$1" classify="$2" classes="$3" rc=0
  local name age cap stale want_s want_r class got got_s got_r agreed

  if [ "$(head -1 "$dir/labels.tsv")" != "$LABELS_HEADER" ]; then
    echo "replay: labels.tsv header is not: $LABELS_HEADER"; return 1
  fi
  local labelled on_disk
  labelled="$(tail -n +2 "$dir/labels.tsv" | cut -f1 | sort)"
  on_disk="$(cd "$dir" && ls ./*.state.json 2>/dev/null | sed 's|^\./||' | sort)"
  if [ "$labelled" != "$on_disk" ]; then
    echo "replay: labels.tsv and the fixture files name different sets"
    comm -3 <(printf '%s\n' "$labelled") <(printf '%s\n' "$on_disk") | sed 's/^[[:space:]]*/  only one side: /'
    return 1
  fi

  local tally=""
  # `|| [ -n "$name" ]` keeps a last row with no trailing newline: read returns
  # non-zero on it, and dropping it would skip that fixture without a word.
  while IFS="$(printf '\t')" read -r name age cap stale want_s want_r || [ -n "$name" ]; do
    class="$want_s/$want_r"
    if [ "$class" != "$FINISHED_CLASS" ] && ! printf '%s\n' "$classes" | grep -qxF "$class"; then
      echo "  UNDECLARED $name: label $class is not a declared stop class"
      rc=1
    fi
    got="$(jq -c --argjson age_sec "$age" --argjson cap "$cap" --argjson stale_sec "$stale" \
             -f "$classify" "$dir/$name" 2>/dev/null)" || got='{}'
    got_s="$(printf '%s' "$got" | jq -r '.surface // "error"')"
    got_r="$(printf '%s' "$got" | jq -r '.outcome // "error"')"
    agreed=1
    if [ "$got_s" != "$want_s" ] || [ "$got_r" != "$want_r" ]; then
      agreed=0
      echo "  DISAGREE $name: label $class, classified $got_s/$got_r"
      rc=1
    fi
    tally="$tally$(printf '%s\t%s' "$class" "$agreed")"$'\n'
  done < <(tail -n +2 "$dir/labels.tsv")

  local c k n
  echo "  stop classes (declared in tests/replay.test.sh):"
  while read -r c; do
    n="$(printf '%s' "$tally" | awk -F'\t' -v c="$c" '$1 == c' | wc -l | tr -d ' ')"
    k="$(printf '%s' "$tally" | awk -F'\t' -v c="$c" '$1 == c && $2 == 1' | wc -l | tr -d ' ')"
    if [ "$n" -eq 0 ]; then
      printf '    %s: n=0 — no interval\n' "$c"
    else
      printf '    %s: %s/%s agree, n=%s, %s\n' "$c" "$k" "$n" "$n" \
        "$(jq -rn --argjson k "$k" --argjson n "$n" "$CI_JQ cp_ci(\$k; \$n)")"
    fi
  done <<< "$classes"

  # Finished runs are reported apart so they never enter a stop class's n.
  n="$(printf '%s' "$tally" | awk -F'\t' -v c="$FINISHED_CLASS" '$1 == c' | wc -l | tr -d ' ')"
  k="$(printf '%s' "$tally" | awk -F'\t' -v c="$FINISHED_CLASS" '$1 == c && $2 == 1' | wc -l | tr -d ' ')"
  echo "  finished runs:"
  printf '    %s: %s/%s agree, n=%s\n' "$FINISHED_CLASS" "$k" "$n" "$n"
  return "$rc"
}

echo "== replay over tests/fixtures/replay =="
report="$(replay "$FIXTURES" "$CLASSIFY" "$STOP_CLASSES")"; rc=$?
printf '%s\n' "$report"
if [ "$rc" -eq 0 ]; then
  ok "every fixture routes as its label says ($(awk 'END { print NR - 1 }' "$FIXTURES/labels.tsv") fixtures)"
else
  bad "the classifier no longer routes every fixture as labelled"
fi

echo "== a mislabelled fixture fails the replay =="
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
cp "$FIXTURES"/*.state.json "$FIXTURES/labels.tsv" "$scratch/"
first="$(sed -n 2p "$scratch/labels.tsv" | cut -f1)"
awk -F'\t' -v OFS='\t' 'NR == 2 { $5 = "crash"; $6 = "answer" } { print }' \
  "$FIXTURES/labels.tsv" > "$scratch/labels.tsv"
flipped="$(replay "$scratch" "$CLASSIFY" "$STOP_CLASSES")"; flipped_rc=$?
if [ "$flipped_rc" -ne 0 ] && printf '%s' "$flipped" | grep -q "DISAGREE $first:"; then
  ok "a flipped label on $first fails and is named"
else
  bad "a flipped label on $first was not caught (exit $flipped_rc)"
fi

echo "== a mislabelled last row with no trailing newline fails the replay =="
last="$(tail -n 1 "$FIXTURES/labels.tsv" | cut -f1)"
flipped_last="$(awk -F'\t' -v OFS='\t' -v n="$(awk 'END { print NR }' "$FIXTURES/labels.tsv")" \
  'NR == n { $5 = "crash"; $6 = "answer" } { print }' "$FIXTURES/labels.tsv")"
printf '%s' "$flipped_last" > "$scratch/labels.tsv"
flipped="$(replay "$scratch" "$CLASSIFY" "$STOP_CLASSES")"; flipped_rc=$?
if [ "$flipped_rc" -ne 0 ] && printf '%s' "$flipped" | grep -q "DISAGREE $last:"; then
  ok "a flipped label on $last, the unterminated last row, fails and is named"
else
  bad "a flipped label on the unterminated last row $last was not caught (exit $flipped_rc)"
fi

echo "== a fixture labelled with an undeclared class fails the replay =="
without_crash="$(printf '%s\n' "$STOP_CLASSES" | grep -vxF 'crash/answer')"
undeclared="$(replay "$FIXTURES" "$CLASSIFY" "$without_crash")"; undeclared_rc=$?
if [ "$undeclared_rc" -ne 0 ] && printf '%s' "$undeclared" | grep -q "UNDECLARED .*: label crash/answer is not"; then
  ok "with crash/answer left off the list, its fixtures fail and are named"
else
  bad "fixtures labelled crash/answer passed with the class left off the list (exit $undeclared_rc)"
fi

echo
echo "replay: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
