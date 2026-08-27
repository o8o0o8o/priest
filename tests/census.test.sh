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


SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
CENSUS_BIN="$REPO_ROOT/bin/priest-census"

# --- corpus isolation -----------------------------------------------------
# This pointed at $REPO_ROOT, whose `decisions.jsonl` is GITIGNORED. It exists in
# a clone that has driven real runs and in no fresh checkout or worktree — which
# is where crusher runs every task — so four of these seven assertions passed only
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

  if "$fn" >/dev/null 2>&1; then
    echo "PASS"
    pass_count=$((pass_count + 1))
  else
    echo "FAIL"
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

echo ""
echo "Results: $pass_count passed, $fail_count failed out of $test_count tests"

if [ $fail_count -gt 0 ]; then
  exit 1
fi
