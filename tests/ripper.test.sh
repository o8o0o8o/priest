#!/usr/bin/env bash
# ripper.test.sh — test the decomposition stage implementation.
#
# Validates that:
# 1. The skill exists and can be invoked
# 2. Decompositions are produced in the correct format
# 3. Decompositions pass validation
# 4. The validator correctly rejects malformed decompositions
# 5. Task references and dependencies are correctly validated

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

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$HERE/.."
RIPPER_SKILL="$ROOT/skills/ripper/SKILL.md"
DECOMPOSE="$ROOT/bin/priest-decompose"

pass=0; fail=0
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT

check_file() {
  if [ ! -f "$1" ]; then
    printf 'FAIL %s does not exist\n' "$1"
    fail=$((fail+1))
    return 1
  else
    printf 'ok   %s exists\n' "$1"
    pass=$((pass+1))
    return 0
  fi
}

check_contains() {
  local file="$1"
  local pattern="$2"
  local desc="$3"
  if grep -q "$pattern" "$file" 2>/dev/null; then
    printf 'ok   %s\n' "$desc"
    pass=$((pass+1))
  else
    printf 'FAIL %s — pattern not found: %s\n' "$desc" "$pattern"
    fail=$((fail+1))
  fi
}

echo "=== ripper skill structure ==="
check_file "$RIPPER_SKILL"
check_contains "$RIPPER_SKILL" "^name: ripper$" "SKILL.md has correct name"
check_contains "$RIPPER_SKILL" "Break.*standard-size" "description mentions standard-size"
check_contains "$RIPPER_SKILL" "Non-negotiables" "has non-negotiables section"
check_contains "$RIPPER_SKILL" "Procedure" "has procedure section"
check_contains "$RIPPER_SKILL" "Implementation" "has implementation guidance"
check_contains "$RIPPER_SKILL" "schema_version" "documents schema structure"
check_contains "$RIPPER_SKILL" "verbatim" "emphasizes task verbatim (R14)"
check_contains "$RIPPER_SKILL" "light.*standard" "lists tier values"
check_contains "$RIPPER_SKILL" "objective" "requires objective criteria"
check_contains "$RIPPER_SKILL" "always a human gate" "states gate is always human"
check_contains "$RIPPER_SKILL" "exception rule" "explains no exception rule"

echo
echo "=== ripper skill content ==="
check_contains "$RIPPER_SKILL" "light.*standard" "lists light and standard"
check_contains "$RIPPER_SKILL" "rejected" "documents rejected[] field"
check_contains "$RIPPER_SKILL" "coverage" "documents coverage object"
check_contains "$RIPPER_SKILL" "context_refs" "documents context_refs"
check_contains "$RIPPER_SKILL" "Example walkthrough" "includes concrete example"

echo
echo "=== decompose validator exists ==="
check_file "$DECOMPOSE"
check_contains "$DECOMPOSE" "NOT AN APPROVAL" "clarifies validation is not approval"
check_contains "$DECOMPOSE" "deterministic" "describes validator as deterministic"

echo
echo "=== schema is defined ==="
SCHEMA="$ROOT/lib/schema/decomposition.schema.json"
check_file "$SCHEMA"
if [ -f "$SCHEMA" ]; then
  check_contains "$SCHEMA" 'title.*ripper' "schema has ripper decomposition title"
  check_contains "$SCHEMA" 'schema_version' "schema defines schema_version"
  check_contains "$SCHEMA" 'tasks' "schema defines tasks array"
  check_contains "$SCHEMA" 'rejected' "schema defines rejected array"
  check_contains "$SCHEMA" 'coverage' "schema defines coverage object"
  check_contains "$SCHEMA" 'light' "schema includes light tier"
  check_contains "$SCHEMA" 'standard' "schema includes standard tier"
  # Verify heavy is listed but with proper warning
  check_contains "$SCHEMA" 'heavy' "schema lists heavy (with warning)"
  check_contains "$SCHEMA" 'SPLIT FAILURE' "schema warns heavy is split failure"
fi

echo
echo "=== task structure requirements ==="
# These checks verify the schema and validator enforce the right contracts
TEMP_DEC="$(mktemp)"
trap 'rm -f "$TEMP_DEC"' EXIT

# A minimal valid decomposition
cat > "$TEMP_DEC" <<'EOF'
{
  "schema_version": 1,
  "task": "add rate limiting",
  "produced_at": "2026-08-27T12:00:00Z",
  "sensitivity": "local-only",
  "context_bundle": null,
  "profile": null,
  "tasks": [
    {
      "id": "t1",
      "title": "implement token bucket",
      "tier": "standard",
      "acceptance": ["algorithm stores rate and burst capacity", "unit tests pass with 100% coverage"],
      "depends_on": []
    }
  ],
  "rejected": [],
  "coverage": {
    "claim": "complete",
    "unaddressed": []
  }
}
EOF

if "$DECOMPOSE" --check "$TEMP_DEC" >/dev/null 2>&1; then
  printf 'ok   minimal decomposition passes validation\n'
  pass=$((pass+1))
else
  printf 'FAIL minimal decomposition failed validation\n'
  fail=$((fail+1))
fi

echo
echo "=== validation guards (negative tests) ==="

# Task with heavy tier is rejected
cat > "$TEMP_DEC" <<'EOF'
{
  "schema_version": 1,
  "task": "add rate limiting",
  "produced_at": "2026-08-27T12:00:00Z",
  "sensitivity": "local-only",
  "context_bundle": null,
  "profile": null,
  "tasks": [
    {
      "id": "t1",
      "title": "implement everything",
      "tier": "heavy",
      "acceptance": ["it works"],
      "depends_on": []
    }
  ],
  "rejected": [],
  "coverage": {"claim": "complete", "unaddressed": []}
}
EOF

if "$DECOMPOSE" --check "$TEMP_DEC" >/dev/null 2>&1; then
  printf 'FAIL heavy tier should be refused\n'
  fail=$((fail+1))
else
  printf 'ok   heavy tier is rejected\n'
  pass=$((pass+1))
fi

# Task with vague acceptance criterion is rejected
cat > "$TEMP_DEC" <<'EOF'
{
  "schema_version": 1,
  "task": "add rate limiting",
  "produced_at": "2026-08-27T12:00:00Z",
  "sensitivity": "local-only",
  "context_bundle": null,
  "profile": null,
  "tasks": [
    {
      "id": "t1",
      "title": "implement token bucket",
      "tier": "standard",
      "acceptance": ["works correctly"],
      "depends_on": []
    }
  ],
  "rejected": [],
  "coverage": {"claim": "complete", "unaddressed": []}
}
EOF

if "$DECOMPOSE" --check "$TEMP_DEC" >/dev/null 2>&1; then
  printf 'FAIL vague acceptance should be refused\n'
  fail=$((fail+1))
else
  printf 'ok   vague acceptance criteria are rejected\n'
  pass=$((pass+1))
fi

# complete claim with unaddressed is refused
cat > "$TEMP_DEC" <<'EOF'
{
  "schema_version": 1,
  "task": "add rate limiting with config",
  "produced_at": "2026-08-27T12:00:00Z",
  "sensitivity": "local-only",
  "context_bundle": null,
  "profile": null,
  "tasks": [
    {
      "id": "t1",
      "title": "implement token bucket",
      "tier": "standard",
      "acceptance": ["algorithm works"],
      "depends_on": []
    }
  ],
  "rejected": [],
  "coverage": {
    "claim": "complete",
    "unaddressed": ["configuration system"]
  }
}
EOF

if "$DECOMPOSE" --check "$TEMP_DEC" >/dev/null 2>&1; then
  printf 'FAIL complete with unaddressed should be refused\n'
  fail=$((fail+1))
else
  printf 'ok   complete+unaddressed contradiction is rejected\n'
  pass=$((pass+1))
fi

# partial claim with unaddressed is allowed
cat > "$TEMP_DEC" <<'EOF'
{
  "schema_version": 1,
  "task": "add rate limiting with config",
  "produced_at": "2026-08-27T12:00:00Z",
  "sensitivity": "local-only",
  "context_bundle": null,
  "profile": null,
  "tasks": [
    {
      "id": "t1",
      "title": "implement token bucket",
      "tier": "standard",
      "acceptance": ["algorithm works"],
      "depends_on": []
    }
  ],
  "rejected": [],
  "coverage": {
    "claim": "partial",
    "unaddressed": ["configuration system"]
  }
}
EOF

if "$DECOMPOSE" --check "$TEMP_DEC" >/dev/null 2>&1; then
  printf 'ok   partial+unaddressed is accepted\n'
  pass=$((pass+1))
else
  printf 'FAIL partial+unaddressed should be allowed\n'
  fail=$((fail+1))
fi

# Dependency cycle is rejected
cat > "$TEMP_DEC" <<'EOF'
{
  "schema_version": 1,
  "task": "add rate limiting",
  "produced_at": "2026-08-27T12:00:00Z",
  "sensitivity": "local-only",
  "context_bundle": null,
  "profile": null,
  "tasks": [
    {
      "id": "t1",
      "title": "task 1",
      "tier": "standard",
      "acceptance": ["test passes"],
      "depends_on": ["t2"]
    },
    {
      "id": "t2",
      "title": "task 2",
      "tier": "standard",
      "acceptance": ["test passes"],
      "depends_on": ["t1"]
    }
  ],
  "rejected": [],
  "coverage": {"claim": "complete", "unaddressed": []}
}
EOF

if "$DECOMPOSE" --check "$TEMP_DEC" >/dev/null 2>&1; then
  printf 'FAIL dependency cycle should be refused\n'
  fail=$((fail+1))
else
  printf 'ok   dependency cycle is rejected\n'
  pass=$((pass+1))
fi

echo
echo "=== skill does not have approval flag ==="
if grep -q '^[[:space:]]*--approve)' "$DECOMPOSE"; then
  printf 'FAIL priest-decompose has --approve flag\n'
  fail=$((fail+1))
else
  printf 'ok   no --approve flag in priest-decompose\n'
  pass=$((pass+1))
fi

"$DECOMPOSE" --approve "$TEMP_DEC" >"$W/out" 2>&1 || true
if grep -q "unknown argument --approve" "$W/out"; then
  printf 'ok   --approve is rejected as unknown\n'
  pass=$((pass+1))
else
  printf 'FAIL --approve should be unknown (got: %s)\n' "$(cat "$W/out" | head -1)"
  fail=$((fail+1))
fi

echo
printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
