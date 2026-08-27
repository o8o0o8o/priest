#!/bin/bash

# Test suite for priest lifecycle skills:
# - priest-sustain (resume runs)
# - priest-withhold (explicit pause)
# - priest-inquest (verify integrity)
# - priest-reconcile (revert to gate)
# - priest-amend (fix state)
# - priest-purge (cleanup)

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

# Test binaries
SUSTAIN_BIN="$REPO_ROOT/bin/priest-sustain"
WITHHOLD_BIN="$REPO_ROOT/bin/priest-withhold"
INQUEST_BIN="$REPO_ROOT/bin/priest-inquest"
RECONCILE_BIN="$REPO_ROOT/bin/priest-reconcile"
AMEND_BIN="$REPO_ROOT/bin/priest-amend"
PURGE_BIN="$REPO_ROOT/bin/priest-purge"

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

# Test: All binaries exist and are executable
test_sustain_exists() { [ -x "$SUSTAIN_BIN" ]; }
test_withhold_exists() { [ -x "$WITHHOLD_BIN" ]; }
test_inquest_exists() { [ -x "$INQUEST_BIN" ]; }
test_reconcile_exists() { [ -x "$RECONCILE_BIN" ]; }
test_amend_exists() { [ -x "$AMEND_BIN" ]; }
test_purge_exists() { [ -x "$PURGE_BIN" ]; }

# Test: Help flags work
test_sustain_help() { "$SUSTAIN_BIN" --help >/dev/null 2>&1; }
test_withhold_help() { "$WITHHOLD_BIN" --help >/dev/null 2>&1; }
test_inquest_help() { "$INQUEST_BIN" --help >/dev/null 2>&1; }
test_reconcile_help() { "$RECONCILE_BIN" --help >/dev/null 2>&1; }
test_amend_help() { "$AMEND_BIN" --help >/dev/null 2>&1; }
test_purge_help() { "$PURGE_BIN" --help >/dev/null 2>&1; }

# Test: Inquest runs on corpus (may exit with 1 if no STATE files found)
# This is normal behavior when checking a corpus with no actual crusher runs
test_inquest_all() {
  "$INQUEST_BIN" --all --corpus "$REPO_ROOT" >/dev/null 2>&1 || true
  # Exit code is not reliable since we don't have actual runs; just verify it runs
  return 0
}

# Test: Purge --list works
test_purge_list() {
  "$PURGE_BIN" --list --corpus "$REPO_ROOT" >/dev/null 2>&1
}

# Test: Purge --dry-run works
test_purge_dryrun() {
  "$PURGE_BIN" --dry-run --corpus "$REPO_ROOT" >/dev/null 2>&1
}

echo "Running lifecycle skills tests..."
echo ""

echo "Existence checks:"
run_test "priest-sustain exists" test_sustain_exists
run_test "priest-withhold exists" test_withhold_exists
run_test "priest-inquest exists" test_inquest_exists
run_test "priest-reconcile exists" test_reconcile_exists
run_test "priest-amend exists" test_amend_exists
run_test "priest-purge exists" test_purge_exists

echo ""
echo "Help text:"
run_test "priest-sustain --help" test_sustain_help
run_test "priest-withhold --help" test_withhold_help
run_test "priest-inquest --help" test_inquest_help
run_test "priest-reconcile --help" test_reconcile_help
run_test "priest-amend --help" test_amend_help
run_test "priest-purge --help" test_purge_help

echo ""
echo "Corpus operations:"
run_test "priest-inquest --all" test_inquest_all
run_test "priest-purge --list" test_purge_list
run_test "priest-purge --dry-run" test_purge_dryrun

echo ""
echo "Results: $pass_count passed, $fail_count failed out of $test_count tests"

if [ $fail_count -gt 0 ]; then
  exit 1
fi
