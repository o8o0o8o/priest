#!/usr/bin/env bash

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

# Tests for bin/priest-route-sources — source routing logic

set -u

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN="$HERE/../bin"
MANIFEST="$HERE/../.claude/sources-manifest.json"

# Colorized output
pass() { printf '  ✓ %s\n' "$1"; ((PASS++)) || true; }
fail() { printf '  ✗ %s\n' "$1"; ((FAIL++)) || true; }

PASS=0 FAIL=0

echo "=== Testing priest-route-sources ==="

# Test 1: Route a task about crusher to crusher-plugin source
result=$("$BIN/priest-route-sources" "Fix crusher workflow" --json)
sources=$(echo "$result" | jq -r '.sources | join(",")')
if [[ "$sources" == "main-repo,crusher-plugin" ]]; then
  pass "crusher task routes to crusher-plugin"
else
  fail "crusher task should route to crusher-plugin, got: $sources"
fi

# Test 2: Route a task about bugs to issues source
result=$("$BIN/priest-route-sources" "Check for bugs in the code" --json)
sources=$(echo "$result" | jq -r '.sources | join(",")')
if [[ "$sources" =~ "feedback-issues" ]]; then
  pass "bug task routes to feedback-issues"
else
  fail "bug task should route to feedback-issues, got: $sources"
fi

# Test 3: Route a task about priest to main-repo
result=$("$BIN/priest-route-sources" "Improve priest dispatcher" --json)
sources=$(echo "$result" | jq -r '.sources | join(",")')
if [[ "$sources" == "main-repo" ]]; then
  pass "priest task routes to main-repo only"
else
  fail "priest task should route to main-repo, got: $sources"
fi

# Test 4: Route a task with no pattern match to fallback
result=$("$BIN/priest-route-sources" "Some random task about nothing" --json)
pattern=$(echo "$result" | jq -r '.pattern_matched')
if [[ "$pattern" == "none" ]]; then
  pass "unmatch task uses fallback pattern"
else
  fail "unmatched task should use fallback, got pattern: $pattern"
fi

# Test 5: Routing is deterministic
task="Fix bug in crushing phase"
result1=$("$BIN/priest-route-sources" "$task" --json)
result2=$("$BIN/priest-route-sources" "$task" --json)
if [[ "$result1" == "$result2" ]]; then
  pass "routing is deterministic"
else
  fail "same task should route identically"
fi

# Test 6: Case insensitivity
result_upper=$("$BIN/priest-route-sources" "CRUSHER WORKFLOW" --json)
result_lower=$("$BIN/priest-route-sources" "crusher workflow" --json)
if [[ "$(echo "$result_upper" | jq .sources)" == "$(echo "$result_lower" | jq .sources)" ]]; then
  pass "routing is case-insensitive"
else
  fail "routing should be case-insensitive"
fi

# Test 7: Reason field is populated
result=$("$BIN/priest-route-sources" "Fix crusher bug" --json)
reason=$(echo "$result" | jq -r '.reason')
if [[ -n "$reason" && "$reason" != "null" ]]; then
  pass "reason field is populated"
else
  fail "reason field should be populated, got: $reason"
fi

# Test 8: Primary profile is determined
result=$("$BIN/priest-route-sources" "Check Slack for feedback" --json)
profile=$(echo "$result" | jq -r '.primary_profile')
if [[ "$profile" != "null" && -n "$profile" ]]; then
  pass "primary_profile is determined"
else
  fail "primary_profile should be set, got: $profile"
fi

echo ""
echo "Tests passed: $PASS"
[ "$FAIL" -gt 0 ] && echo "Tests failed: $FAIL" && exit 1 || exit 0
