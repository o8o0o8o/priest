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
# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG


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
# Reported at the end as well as here. A suite whose validator silently degraded
# is the failure this file carried; naming the validator in the summary is what
# makes the degradation visible in CI output rather than only in a warning nobody
# scrolls back to.
if [ "$HAS_AJV" = true ]; then VALIDATOR="ajv (full JSON Schema)"; else VALIDATOR="built-in subset (required/enum/type/additionalProperties)"; fi

test_count=0
pass_count=0
fail_count=0
skip_count=0

# Helper: run a test
run_test() {
  local name="$1"
  local fn="$2"

  test_count=$((test_count + 1))
  echo -n "  [$test_count] $name ... "

  # THREE outcomes. A test that cannot run is SKIPPED, and a skip is not a pass.
  # Two negative tests here return 0 with `echo "(skipped: requires ajv-cli)"` and
  # were printed as PASS — so on a machine without ajv the suite reported full
  # coverage of the two checks that were doing nothing. Exit 77 is the sentinel.
  # `|| rc=$?`, because this file runs under `set -e`: a bare `"$fn"` whose status
  # is then read by `case $?` takes the whole suite down on the first failure
  # instead of recording it.
  local rc=0
  "$fn" >/dev/null 2>&1 || rc=$?
  case $rc in
    0)  echo "PASS"; pass_count=$((pass_count + 1)) ;;
    77) echo "SKIP"; skip_count=$((skip_count + 1)) ;;
    *)  echo "FAIL"; fail_count=$((fail_count + 1)) ;;
  esac
}

# Helper: validate JSON against schema (requires ajv)
validate_json() {
  local json_file="$1"
  local schema_file="$2"

  if [ "$HAS_AJV" = true ]; then
    ajv validate -s "$schema_file" -d "$json_file" >/dev/null 2>&1
  else
    # NOT `jq empty`. The old fallback asserted only that jq -n had emitted valid
    # JSON — which every fixture below constructs WITH jq, so it could not fail —
    # and run_test printed the result as PASS rather than as a skip. `ajv` is not
    # on PATH on this machine, so five positive conformance tests were asserting
    # nothing: deleting `required` and every `enum` from the schema left the suite
    # green.
    #
    # This is a partial validator and says so: `required`, `enum`, `type`, and
    # `additionalProperties: false`. That is the part of handoff.schema.json the
    # fixtures actually exercise, and it is enough to fail when the schema and the
    # row shape disagree. Anything beyond it needs ajv, and the summary reports
    # which of the two ran so a green suite cannot be mistaken for a full one.
    schema_check "$schema_file" "$json_file"
  fi
}

# A dependency-free structural check against a JSON Schema subset. Returns
# non-zero and prints the first violation, so a failure names what broke.
schema_check() {
  local schema="$1" doc="$2" out
  out="$(jq -n -r --slurpfile s "$schema" --slurpfile d "$doc" '
    ($s[0]) as $schema
    | ($d[0]) as $doc
    | ($schema.properties // {}) as $props
    | [
        # required
        # `as $k` before the has(), not `has(.)`. Inside `$doc | has(.)` the dot
        # has already been rebound to $doc, so the original form asked whether an
        # object had an OBJECT as a key — a hard jq error, not a false.
        ( ($schema.required // [])[] as $k
          | select(($doc | has($k)) | not)
          | "missing required property: \($k)" ),
        # additionalProperties: false
        ( if $schema.additionalProperties == false
          then ($doc | keys[]) as $k | select(($props | has($k)) | not)
               | "property not in schema: \($k)"
          else empty end ),
        # enum and type, per declared property that is present
        ( $props | to_entries[]
          | .key as $k | .value as $spec
          | select($doc | has($k))
          | ($doc[$k]) as $v
          | ( if ($spec.enum != null) and (($spec.enum | index($v)) == null)
              then "\($k): \($v | tojson) is not one of \($spec.enum | tojson)"
              else empty end ),
            ( if ($spec.type != null) and ($v != null)
              then ( if ($spec.type | type) == "array" then $spec.type else [$spec.type] end) as $ok
                   | ( if ($v | type) == "number" and (($ok | index("integer")) != null)
                       then empty
                       elif ($ok | index($v | type)) == null
                       then "\($k): expected \($ok | join("|")), got \($v | type)"
                       else empty end )
              else empty end ) )
      ]
    | join("; ")' 2>&1)" || { printf 'schema_check could not run: %s\n' "$out" >&2; return 1; }
  [ -z "$out" ] || { printf 'schema violation: %s\n' "$out" >&2; return 1; }
  return 0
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
      artifact_ref: "/tmp/.priest/priest-crusher/fix/auth-bug/STATE.json",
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
      readability_note: "Schema version 2 found; expected v1. Re-run priest-ripper.",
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

# Test: an out-of-vocabulary enum value must fail — checkable without ajv, and
# the counterpart to the positive fixtures above. Without a negative case, a
# validator that returned 0 unconditionally would pass every test in this file.
test_enum_value_rejected() {
  local row=$(jq -n \
    --arg at "$(date -u +'%Y-%m-%dT%H:%M:%SZ')" \
    '{
      schema: 1,
      at: $at,
      run_id: "fix/auth-bug",
      profile: "staging-a",
      stage_from: "not-a-stage",
      stage_to: "ripper",
      artifact_type: "context-bundle",
      artifact_ref: "/tmp/context.json",
      readable: true,
      cost_tokens: 1000,
      cost_wall_clock_seconds: 10,
      metadata: {}
    }')
  ! echo "$row" | validate_json /dev/stdin "$SCHEMA_FILE" 2>/dev/null
}

# Test: Invalid stage transition should fail.
#
# STILL NEEDS ajv, and now says so honestly: the rule is a conditional
# (`allOf`/`if`/`then`) constraint, which is outside the built-in subset. Exit 77
# reports a SKIP rather than a PASS, so a machine without ajv-cli no longer claims
# this check ran.
test_invalid_stage_transition() {
  if [ "$HAS_AJV" = false ]; then
    return 77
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

  # This should fail validation (priest-lurker can only go to priest-ripper)
  ! echo "$row" | validate_json /dev/stdin "$SCHEMA_FILE" 2>/dev/null
}

# Test: Missing required field should fail.
#
# NO LONGER GATED ON ajv. `required` is inside the built-in subset, so this runs
# everywhere — and it is the check that makes the schema's `required` list
# load-bearing. Deleting that list from handoff.schema.json now fails this test;
# under the old `jq empty` fallback it left the suite green.
test_missing_required_field() {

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
run_test "Out-of-vocabulary enum value is rejected" test_enum_value_rejected
run_test "Invalid stage transition fails" test_invalid_stage_transition
run_test "Missing required field fails" test_missing_required_field

echo ""
echo "Results: $pass_count passed, $fail_count failed, $skip_count skipped out of $test_count tests"
echo "Schema validator: $VALIDATOR"

if [ $fail_count -gt 0 ]; then
  exit 1
fi
