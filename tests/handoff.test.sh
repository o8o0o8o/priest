#!/bin/bash

# Test suite for handoff envelope spec and schema validation
# Validates: docs/HANDOFF.md and lib/schema/handoff.schema.json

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
SCHEMA_FILE="$REPO_ROOT/lib/schema/handoff.schema.json"
FIXTURES_DIR="$REPO_ROOT/tests/fixtures/handoff"

# Ensure jq is installed
if ! command -v jq &>/dev/null; then
  echo "FAIL: jq not found in PATH"
  exit 1
fi

# Ensure ajv-cli is available for schema validation
if ! command -v ajv &>/dev/null; then
  echo "WARN: ajv-cli not installed. Install with: npm install -g ajv-cli"
  echo "      Schema validation tests will be skipped."
  HAS_AJV=false
else
  HAS_AJV=true
fi

test_count=0
pass_count=0
fail_count=0

# Helper: run a test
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

# Helper: validate JSON against schema (requires ajv)
validate_json() {
  local json_file="$1"
  local schema_file="$2"

  if [ "$HAS_AJV" = true ]; then
    ajv validate -s "$schema_file" -d "$json_file" >/dev/null 2>&1
  else
    # Fallback: just check valid JSON structure
    jq empty "$json_file" >/dev/null 2>&1
  fi
}

# Test: Schema file exists and is valid JSON
test_schema_exists() {
  [ -f "$SCHEMA_FILE" ] && jq empty "$SCHEMA_FILE" >/dev/null 2>&1
}

# Test: Lurker → Ripper handoff (clean path)
test_lurker_ripper_handoff() {
  local row=$(jq -n \
    --arg at "$(date -u +'%Y-%m-%dT%H:%M:%SZ')" \
    '{
      schema: 1,
      at: $at,
      run_id: "fix/auth-bug",
      profile: "staging-a",
      stage_from: "lurker",
      stage_to: "ripper",
      artifact_type: "context-bundle",
      artifact_ref: "/tmp/context-bundle.json",
      readable: true,
      readability_note: null,
      cost_tokens: 12400,
      cost_tokens_breakdown: {input: 2100, cache_read: 0, output: 10300},
      cost_wall_clock_seconds: 42,
      metadata: {
        sources_checked: 7,
        sources_reached: 6,
        sources_empty: 1,
        findings_count: 14,
        findings_quoted: 12,
        findings_inferred: 2,
        gaps_count: 3,
        sensitivity: "identified"
      }
    }')

  echo "$row" | validate_json /dev/stdin "$SCHEMA_FILE"
}

# Test: Ripper → Crusher handoff (clean path)
test_ripper_crusher_handoff() {
  local row=$(jq -n \
    --arg at "$(date -u +'%Y-%m-%dT%H:%M:%SZ')" \
    '{
      schema: 1,
      at: $at,
      run_id: "feature/new-api",
      profile: "prod-b",
      stage_from: "ripper",
      stage_to: "crusher",
      artifact_type: "decomposition",
      artifact_ref: "/tmp/decomp.json",
      readable: true,
      readability_note: null,
      cost_tokens: 8900,
      cost_tokens_breakdown: {input: 1800, cache_read: 200, output: 6900},
      cost_wall_clock_seconds: 31,
      metadata: {
        task_count: 5,
        task_tiers: {light: 2, standard: 2, heavy: 1},
        coverage_claim: "complete",
        unaddressed_count: 0,
        rejected_splits_count: 3,
        context_bundle_ref: "/tmp/context.json"
      }
    }')

  echo "$row" | validate_json /dev/stdin "$SCHEMA_FILE"
}

# Test: Crusher → Done handoff (terminal)
test_crusher_done_handoff() {
  local row=$(jq -n \
    --arg at "$(date -u +'%Y-%m-%dT%H:%M:%SZ')" \
    '{
      schema: 1,
      at: $at,
      run_id: "fix/auth-bug",
      profile: "staging-a",
      stage_from: "crusher",
      stage_to: "done",
      artifact_type: "state",
      artifact_ref: "/tmp/.crusher/fix/auth-bug/STATE.json",
      readable: true,
      readability_note: null,
      cost_tokens: 15200,
      cost_tokens_breakdown: {input: 3100, cache_read: 5000, output: 7100},
      cost_wall_clock_seconds: 120,
      metadata: {
        phase: "done",
        terminal_state: "passed",
        commits_count: 3,
        diff_lines_added: 180,
        diff_lines_removed: 24,
        diff_lines_changed: 204,
        test_results: "pass",
        ac_results: {ac_count: 4, ac_passed: 4, ac_failed: 0},
        iterations: {fix_loops: 2, review_rounds: 1},
        gates_passed: ["self_verify", "gate_a", "code_review", "gate_b"]
      }
    }')

  echo "$row" | validate_json /dev/stdin "$SCHEMA_FILE"
}

# Test: Readable false with note
test_readable_false_with_note() {
  local row=$(jq -n \
    --arg at "$(date -u +'%Y-%m-%dT%H:%M:%SZ')" \
    '{
      schema: 1,
      at: $at,
      run_id: "feature/new-api",
      profile: "prod-b",
      stage_from: "ripper",
      stage_to: "crusher",
      artifact_type: "decomposition",
      artifact_ref: "/tmp/decomp-bad.json",
      readable: false,
      readability_note: "Schema version 2 found; expected v1. Re-run ripper.",
      cost_tokens: 8900,
      cost_wall_clock_seconds: 31,
      metadata: {}
    }')

  echo "$row" | validate_json /dev/stdin "$SCHEMA_FILE"
}

# Test: Cost fields can be null
test_cost_fields_null() {
  local row=$(jq -n \
    --arg at "$(date -u +'%Y-%m-%dT%H:%M:%SZ')" \
    '{
      schema: 1,
      at: $at,
      run_id: "fix/timeout",
      profile: "staging-a",
      stage_from: "lurker",
      stage_to: "ripper",
      artifact_type: "context-bundle",
      artifact_ref: "/tmp/context.json",
      readable: false,
      readability_note: "Lurker timeout at 10m",
      cost_tokens: null,
      cost_wall_clock_seconds: null,
      metadata: {
        sources_checked: 3,
        findings_count: 0,
        gaps_count: 5,
        sensitivity: "local-only"
      }
    }')

  echo "$row" | validate_json /dev/stdin "$SCHEMA_FILE"
}

# Test: Invalid stage transition should fail (requires ajv)
test_invalid_stage_transition() {
  if [ "$HAS_AJV" = false ]; then
    echo "(skipped: requires ajv-cli)"
    return 0
  fi

  local row=$(jq -n \
    --arg at "$(date -u +'%Y-%m-%dT%H:%M:%SZ')" \
    '{
      schema: 1,
      at: $at,
      run_id: "fix/auth-bug",
      profile: "staging-a",
      stage_from: "lurker",
      stage_to: "crusher",
      artifact_type: "context-bundle",
      artifact_ref: "/tmp/context.json",
      readable: true,
      cost_tokens: 1000,
      cost_wall_clock_seconds: 10,
      metadata: {}
    }')

  # This should fail validation (lurker can only go to ripper)
  ! echo "$row" | validate_json /dev/stdin "$SCHEMA_FILE" 2>/dev/null
}

# Test: Missing required field should fail (requires ajv)
test_missing_required_field() {
  if [ "$HAS_AJV" = false ]; then
    echo "(skipped: requires ajv-cli)"
    return 0
  fi

  local row=$(jq -n \
    --arg at "$(date -u +'%Y-%m-%dT%H:%M:%SZ')" \
    '{
      schema: 1,
      at: $at,
      run_id: "fix/auth-bug",
      profile: "staging-a",
      stage_from: "lurker",
      stage_to: "ripper",
      artifact_type: "context-bundle",
      artifact_ref: "/tmp/context.json",
      readable: true,
      cost_tokens: 1000,
      metadata: {}
    }')

  # Missing cost_wall_clock_seconds
  ! echo "$row" | validate_json /dev/stdin "$SCHEMA_FILE" 2>/dev/null
}

# Run all tests
echo "Running handoff envelope tests..."
echo ""

run_test "Schema file exists and is valid JSON" test_schema_exists
run_test "Lurker → Ripper handoff (context-bundle)" test_lurker_ripper_handoff
run_test "Ripper → Crusher handoff (decomposition)" test_ripper_crusher_handoff
run_test "Crusher → Done handoff (state)" test_crusher_done_handoff
run_test "Readable false with note" test_readable_false_with_note
run_test "Cost fields can be null" test_cost_fields_null
run_test "Invalid stage transition fails" test_invalid_stage_transition
run_test "Missing required field fails" test_missing_required_field

echo ""
echo "Results: $pass_count passed, $fail_count failed out of $test_count tests"

if [ $fail_count -gt 0 ]; then
  exit 1
fi
