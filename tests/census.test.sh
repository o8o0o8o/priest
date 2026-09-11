#!/bin/bash

# Test suite for priest-census diagnostic tool

set -euo pipefail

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


SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
CENSUS_BIN="$REPO_ROOT/bin/priest-census"

# --- corpus isolation -----------------------------------------------------
# This pointed at $REPO_ROOT, whose `decisions.jsonl` is GITIGNORED. It exists in
# a clone that has driven real runs and in no fresh checkout or worktree — which
# is where priest-crusher runs every task — so four of these seven assertions passed only
# on the author's machine and failed everywhere else. Same defect, same shape, as
# the `--log` pin in tests/error-capture.test.sh.
#
# The fixture is a real corpus rather than an empty file: these tests assert on
# `by_outcome`, `by_surface`, `in_flight_runs` and `oldest_active_run`, all of
# which need rows to be meaningful. Two of the three carry an in-flight outcome so
# the in-flight and oldest-active paths are actually exercised.
CORPUS_DIR="$(mktemp -d)"
trap 'rm -rf "$CORPUS_DIR"' EXIT
cat > "$CORPUS_DIR/decisions.jsonl" <<'ROWS'
{"schema":1,"at":"2026-08-20T09:00:00Z","run":"feat/alpha","repo":"/x","surface":"plan-approval","outcome":"judge","verdict":"approve","state_sig":"aaa1","mode":"act"}
{"schema":1,"at":"2026-08-21T10:00:00Z","run":"fix/beta","repo":"/x","surface":"merge-gate","outcome":"escalate","verdict":"approve","state_sig":"bbb2","mode":"act"}
{"schema":1,"at":"2026-08-22T11:00:00Z","run":"chore/gamma","repo":"/x","surface":"convergence","outcome":"park","verdict":"descope","state_sig":"ccc3","mode":"act"}
ROWS

test_count=0
pass_count=0
fail_count=0

run_test() {
  local name="$1"
  local fn="$2"

  test_count=$((test_count + 1))
  echo -n "  [$test_count] $name ... "

  local out
  if out="$("$fn" 2>&1)"; then
    echo "PASS"
    pass_count=$((pass_count + 1))
  else
    echo "FAIL"
    [ -n "$out" ] && printf '        %s\n' "$out"
    fail_count=$((fail_count + 1))
  fi
}

# Test: Binary exists and is executable
test_binary_exists() {
  [ -x "$CENSUS_BIN" ]
}

# Test: Runs without errors on corpus with decisions.jsonl
test_runs_with_corpus() {
  "$CENSUS_BIN" --corpus "$CORPUS_DIR" >/dev/null
}

# Test: JSON output is valid JSON
test_json_output_valid() {
  local output
  output=$("$CENSUS_BIN" --corpus "$CORPUS_DIR" --json)
  echo "$output" | jq empty >/dev/null 2>&1
}

# Test: JSON output has required fields
test_json_has_required_fields() {
  local output
  output=$("$CENSUS_BIN" --corpus "$CORPUS_DIR" --json)
  echo "$output" | jq -e '.timestamp and .decisions_count and .by_outcome and .by_surface and .in_flight_runs' >/dev/null
}

# Test: Human output is readable
test_human_output_readable() {
  local output
  output=$("$CENSUS_BIN" --corpus "$CORPUS_DIR")
  echo "$output" | grep -q "PRIEST CENSUS"
}

# Test: Exit code is always 0
test_exit_code_zero() {
  "$CENSUS_BIN" --corpus "$CORPUS_DIR" >/dev/null 2>&1
  [ $? -eq 0 ]
}

# Test: Non-existent corpus fails gracefully
test_nonexistent_corpus_fails() {
  ! "$CENSUS_BIN" --corpus /nonexistent/path >/dev/null 2>&1
}

echo "Running priest-census tests..."
echo ""

run_test "Binary exists and is executable" test_binary_exists
run_test "Runs without errors on corpus" test_runs_with_corpus
run_test "JSON output is valid JSON" test_json_output_valid
run_test "JSON has required fields" test_json_has_required_fields
run_test "Human output is readable" test_human_output_readable
run_test "Exit code is always 0" test_exit_code_zero
run_test "Non-existent corpus fails gracefully" test_nonexistent_corpus_fails


# --- the registry default, and what "in flight" means -----------------------
#
# TWO DEFECTS, and they compound.
#
#   1. `CORPUS_DIR="."` was not a default, it was a coin flip. Run from a
#      directory holding a decisions.jsonl it read that one; run from the repo
#      root it refused, because the checkout has none. The `log` registry key
#      exists to stop exactly this ("one per MACHINE, not per checkout — a
#      per-checkout ledger splits the corpus every published rate is computed
#      over"), and this command was the one reader ignoring it.
#
#   2. "In flight" matched ANY escalate-or-park row, so it never expired: a run
#      blocked one week and answered the next stayed in flight forever. The human
#      non-handoff mode also counted ROWS, so one run escalated three times
#      counted three times. Measured on the author's ledger at the time of the
#      fix: 48 rows, 31 runs holding such a row, 28 actually blocked — against 47
#      runs in total. A headline larger than the number of runs that exist.
#
# Separate fixtures from the one above, because these need a CLOSED run and a run
# that escalated more than once, which that fixture deliberately does not have.
CLOSED_DIR="$(mktemp -d)"
REPEAT_DIR="$(mktemp -d)"
DECOY_DIR="$(mktemp -d)"
trap 'rm -rf "$CORPUS_DIR" "$CLOSED_DIR" "$REPEAT_DIR" "$DECOY_DIR"' EXIT

# closed/run escalates on the 1st and is answered on the 3rd; open/run escalates
# on the 2nd and never is. Only the second is in flight — and the oldest OPEN one
# is open/run even though closed/run's row is older.
cat > "$CLOSED_DIR/decisions.jsonl" <<'ROWS'
{"schema":1,"at":"2026-01-01T00:00:00Z","run":"closed/run","repo":"/x","surface":"plan-approval","outcome":"escalate","state_sig":"c1","mode":"act"}
{"schema":1,"at":"2026-01-03T00:00:00Z","run":"closed/run","repo":"/x","surface":"plan-approval","outcome":"judge","state_sig":"c2","mode":"act"}
{"schema":1,"at":"2026-01-02T00:00:00Z","run":"open/run","repo":"/x","surface":"merge-gate","outcome":"escalate","state_sig":"o1","mode":"act"}
ROWS

# One run, escalated three times.
cat > "$REPEAT_DIR/decisions.jsonl" <<'ROWS'
{"schema":1,"at":"2026-02-01T00:00:00Z","run":"noisy/run","repo":"/x","surface":"merge-gate","outcome":"escalate","state_sig":"n1","mode":"act"}
{"schema":1,"at":"2026-02-02T00:00:00Z","run":"noisy/run","repo":"/x","surface":"merge-gate","outcome":"escalate","state_sig":"n2","mode":"act"}
{"schema":1,"at":"2026-02-03T00:00:00Z","run":"noisy/run","repo":"/x","surface":"merge-gate","outcome":"escalate","state_sig":"n3","mode":"act"}
ROWS

# A ledger sitting in a working directory, which the old default would have read.
cat > "$DECOY_DIR/decisions.jsonl" <<'ROWS'
{"schema":1,"at":"2026-03-01T00:00:00Z","run":"decoy/run","repo":"/x","surface":"merge-gate","outcome":"escalate","state_sig":"d1","mode":"act"}
ROWS

# The pinned default. Two rows, neither of them the decoy's, so "the default was
# read" and "the decoy was ignored" are separately observable.
PINNED_DIR="$(mktemp -d)"
trap 'rm -rf "$CORPUS_DIR" "$CLOSED_DIR" "$REPEAT_DIR" "$DECOY_DIR" "$PINNED_DIR"' EXIT
cat > "$PINNED_DIR/decisions.jsonl" <<'ROWS'
{"schema":1,"at":"2026-04-01T00:00:00Z","run":"pinned/one","repo":"/x","surface":"merge-gate","outcome":"escalate","state_sig":"p1","mode":"act"}
{"schema":1,"at":"2026-04-02T00:00:00Z","run":"pinned/two","repo":"/x","surface":"plan-approval","outcome":"judge","state_sig":"p2","mode":"act"}
ROWS
export PRIEST_LOG="$PINNED_DIR/decisions.jsonl"

# "Oldest active" ranks by how long a run has been BLOCKED, and a run can be
# escalated more than once. Deciding membership by the latest row is right;
# ranking by it is not, because a re-escalation would reset the clock and hand
# the slot to a run that blocked later. Neither fixture above can see this — one
# has a single row per run, the other a single run.
REESC_DIR="$(mktemp -d)"
CYCLE_DIR="$(mktemp -d)"
trap 'rm -rf "$CORPUS_DIR" "$CLOSED_DIR" "$REPEAT_DIR" "$DECOY_DIR" "$PINNED_DIR" "$REESC_DIR" "$CYCLE_DIR"' EXIT

# long/blocked blocks in January and is nudged in June; recent/blocked blocks in
# March. Both are open, so the closed-run filter is not what decides this.
cat > "$REESC_DIR/decisions.jsonl" <<'ROWS'
{"schema":1,"at":"2026-01-01T00:00:00Z","run":"long/blocked","repo":"/x","surface":"merge-gate","outcome":"escalate","state_sig":"l1","mode":"act"}
{"schema":1,"at":"2026-06-01T00:00:00Z","run":"long/blocked","repo":"/x","surface":"merge-gate","outcome":"escalate","state_sig":"l2","mode":"act"}
{"schema":1,"at":"2026-03-01T00:00:00Z","run":"recent/blocked","repo":"/x","surface":"merge-gate","outcome":"escalate","state_sig":"r1","mode":"act"}
ROWS

# The other direction: cycled/run was answered in February, so its January block
# is over. Its wait dates from the July re-block, which is LATER than other/run's.
cat > "$CYCLE_DIR/decisions.jsonl" <<'ROWS'
{"schema":1,"at":"2026-01-01T00:00:00Z","run":"cycled/run","repo":"/x","surface":"merge-gate","outcome":"escalate","state_sig":"c1","mode":"act"}
{"schema":1,"at":"2026-02-01T00:00:00Z","run":"cycled/run","repo":"/x","surface":"merge-gate","outcome":"judge","state_sig":"c2","mode":"act"}
{"schema":1,"at":"2026-07-01T00:00:00Z","run":"cycled/run","repo":"/x","surface":"merge-gate","outcome":"escalate","state_sig":"c3","mode":"act"}
{"schema":1,"at":"2026-05-01T00:00:00Z","run":"other/run","repo":"/x","surface":"merge-gate","outcome":"escalate","state_sig":"o1","mode":"act"}
ROWS

test_closed_run_not_in_flight() {
  local got
  got="$("$CENSUS_BIN" --corpus "$CLOSED_DIR" --json | jq -rc '.in_flight_runs')"
  [ "$got" = '["open/run"]' ] || { echo "in_flight_runs=$got want [\"open/run\"]"; return 1; }
}

# The control: a predicate that returned nothing would pass the check above.
test_closed_run_rows_still_counted() {
  "$CENSUS_BIN" --corpus "$CLOSED_DIR" --json | jq -e '.decisions_count == 3' >/dev/null \
    || { echo "all three rows should still be counted"; return 1; }
}

test_oldest_active_is_the_oldest_open() {
  local got
  got="$("$CENSUS_BIN" --corpus "$CLOSED_DIR" --json | jq -r '.oldest_active_run')"
  [ "$got" = "open/run" ] || { echo "oldest_active_run=$got want open/run"; return 1; }
}

test_repeat_escalations_count_once_human() {
  local got
  got="$("$CENSUS_BIN" --corpus "$REPEAT_DIR" | grep 'In-flight runs:' | tr -s ' ')"
  [ "$got" = "In-flight runs: 1" ] || { echo "human report said [$got] want [In-flight runs: 1]"; return 1; }
}

test_repeat_escalations_count_once_json() {
  local got
  got="$("$CENSUS_BIN" --corpus "$REPEAT_DIR" --json | jq -rc '.in_flight_runs')"
  [ "$got" = '["noisy/run"]' ] || { echo "in_flight_runs=$got want [\"noisy/run\"]"; return 1; }
}

# The point of a registry default: the same reading from anywhere. Read against
# the PINNED ledger, so this asserts a property of the code rather than of
# whatever the machine happens to have accumulated.
test_default_is_independent_of_cwd() {
  local a b
  a="$(cd "$DECOY_DIR" && "$CENSUS_BIN" --json | jq -r '.decisions_count')"
  b="$(cd "$REPO_ROOT" && "$CENSUS_BIN" --json | jq -r '.decisions_count')"
  { [ "$a" = "2" ] && [ "$a" = "$b" ]; } \
    || { echo "want 2 from both directories, got decoy=$a repo=$b"; return 1; }
}

test_decoy_in_cwd_is_ignored() {
  cd "$DECOY_DIR" || return 1
  "$CENSUS_BIN" --json | jq -e '.in_flight_runs == ["pinned/one"]' >/dev/null \
    || { echo "want the pinned ledger's run, got $("$CENSUS_BIN" --json | jq -c '.in_flight_runs')"; return 1; }
}

# The setting names a FILE, and this command used to take its directory and
# re-append `decisions.jsonl` — so a `log` pointed anywhere else was read by
# priest-analyze and the other four consumers, and not by this one.
test_default_follows_the_log_setting_verbatim() {
  local other
  other="$(mktemp -d)"
  cp "$PINNED_DIR/decisions.jsonl" "$other/audit.jsonl"
  PRIEST_LOG="$other/audit.jsonl" "$CENSUS_BIN" --json | jq -e '.decisions_count == 2' >/dev/null \
    || { echo "a log named audit.jsonl was not read"; rm -rf "$other"; return 1; }
  rm -rf "$other"
}

test_explicit_corpus_still_overrides() {
  "$CENSUS_BIN" --corpus "$CLOSED_DIR" --json | jq -e '.decisions_count == 3' >/dev/null \
    || { echo "--corpus no longer overrides the registry default"; return 1; }
}

test_reescalation_does_not_reset_the_clock() {
  local got
  got="$("$CENSUS_BIN" --corpus "$REESC_DIR" --json | jq -r '.oldest_active_run')"
  [ "$got" = "long/blocked" ] || { echo "oldest_active_run=$got want long/blocked"; return 1; }
}

test_reescalation_reports_the_first_block_date() {
  local got
  got="$("$CENSUS_BIN" --corpus "$REESC_DIR" | grep 'Oldest active:' | tr -s ' ')"
  [ "$got" = "Oldest active: long/blocked @ 2026-01-01T00:00:00Z" ] \
    || { echo "human report said [$got]"; return 1; }
}

# The control in the other direction: a wait that genuinely restarted must date
# from the restart, or the first check above could pass by always taking the
# earliest row whatever happened after it.
test_a_resolved_block_does_not_count_toward_the_wait() {
  local got
  got="$("$CENSUS_BIN" --corpus "$CYCLE_DIR" --json | jq -r '.oldest_active_run')"
  [ "$got" = "other/run" ] || { echo "oldest_active_run=$got want other/run"; return 1; }
}

# install.sh said in three places that the log lands in the checkout. It has not
# for some time: priest-config is the only place a default may be declared, and
# it puts the ledger under the machine-wide config directory.
test_install_claims_no_per_checkout_ledger() {
  ! grep -q 'SELF/decisions.jsonl' "$REPO_ROOT/install.sh" \
    || { echo "install.sh still claims the log lands at \$SELF/decisions.jsonl"; return 1; }
}

test_install_resolves_ledger_via_registry() {
  grep -q 'priest_setting log' "$REPO_ROOT/install.sh" \
    || { echo "install.sh does not resolve the ledger through the registry"; return 1; }
}

# Naming `priest_setting log` is not enough on its own. Called with an EMPTY
# fallback it returns nothing on an unconfigured machine — every fresh install —
# and the printed path then comes from install.sh's own literal, so the registry
# is never consulted at all. That is a second declaration of a default, which is
# the thing this change exists to remove, and it is invisible while the two
# strings happen to agree. Assert the ARGUMENT, not just the call.
test_install_passes_the_registry_default_as_fallback() {
  grep -q 'priest_setting log "\$(priest_store_root)/decisions.jsonl"' "$REPO_ROOT/install.sh" \
    || { echo "install.sh calls priest_setting log without the registry default as its fallback"; return 1; }
}

run_test "A closed run is not in flight" test_closed_run_not_in_flight
run_test "...and its rows are still counted" test_closed_run_rows_still_counted
run_test "Oldest active is the oldest OPEN run" test_oldest_active_is_the_oldest_open
run_test "Repeat escalations count once (human)" test_repeat_escalations_count_once_human
run_test "Repeat escalations count once (JSON)" test_repeat_escalations_count_once_json
run_test "Default corpus does not depend on cwd" test_default_is_independent_of_cwd
run_test "A decoy ledger in cwd is ignored" test_decoy_in_cwd_is_ignored
run_test "The default is the log setting verbatim" test_default_follows_the_log_setting_verbatim
run_test "A re-escalation does not reset the clock" test_reescalation_does_not_reset_the_clock
run_test "...and the first block date is reported" test_reescalation_reports_the_first_block_date
run_test "A resolved block does not count as waiting" test_a_resolved_block_does_not_count_toward_the_wait
run_test "--corpus still overrides the default" test_explicit_corpus_still_overrides
run_test "install.sh names no per-checkout ledger" test_install_claims_no_per_checkout_ledger
run_test "install.sh resolves it via the registry" test_install_resolves_ledger_via_registry
run_test "install.sh passes the registry default" test_install_passes_the_registry_default_as_fallback

# The live reading, PRINTED AND NOT ASSERTED (R7/R8). A threshold here would
# measure the machine's corpus rather than the code, and would fail on the next
# decision anyone records.
echo ""
echo "  note live census: $(env -u PRIEST_LOG "$CENSUS_BIN" 2>&1 | grep -E 'Decisions logged:|In-flight runs:' | tr -s ' ' | tr '\n' ' ')"

echo ""
echo "Results: $pass_count passed, $fail_count failed out of $test_count tests"

if [ $fail_count -gt 0 ]; then
  exit 1
fi
