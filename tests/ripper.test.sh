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
  },
  "fog": []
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
  "coverage": {"claim": "complete", "unaddressed": []},
  "fog": []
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
  "coverage": {"claim": "complete", "unaddressed": []},
  "fog": []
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
  },
  "fog": []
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
  },
  "fog": []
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
  "coverage": {"claim": "complete", "unaddressed": []},
  "fog": []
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
echo "=== fog: the third place a piece can go ==="
FIX="$ROOT/tests/fixtures"

check_contains "$SCHEMA" '"fog"' "schema defines fog[]"
if jq -e '(.required|index("fog")) and (.properties.fog.items.required|index("id")) and (.properties.fog.items.required|index("area")) and (.properties.fog.items.required|index("why_unsharp")) and (.properties.fog.items.properties.id.pattern=="^g[0-9]+$") and (.properties.fog.items.properties.blocks.items.pattern=="^t[0-9]+$") and (.properties.fog.items.additionalProperties==false)' "$SCHEMA" >/dev/null 2>&1; then
  printf 'ok   schema pins fog required + entry shape (id/area/why_unsharp, patterns, closed)\n'; pass=$((pass+1))
else
  printf 'FAIL schema does not pin the fog entry shape\n'; fail=$((fail+1))
fi

# --- the refusals ---------------------------------------------------------
# Each is a fog entry that would read at the gate as having looked, without the
# content of having looked. Refused rather than stored — R41/R42's discipline.
refuse() {  # fixture, expected-substring, description
  local out rc
  out="$("$DECOMPOSE" --check "$FIX/$1" 2>&1)"; rc=$?
  if [ "$rc" -eq 2 ] && printf '%s' "$out" | grep -q "$2"; then
    printf 'ok   %s\n' "$3"; pass=$((pass+1))
  else
    printf 'FAIL %s — exit=%s, output: %s\n' "$3" "$rc" "$(printf '%s' "$out" | grep INVALID | head -1)"; fail=$((fail+1))
  fi
}

refuse fog-absent-reason.json   'naming no reason'           'refuses a fog entry with why_unsharp absent'
refuse fog-empty-reason.json    'naming no reason'           'refuses a fog entry with why_unsharp empty'
refuse fog-dangling-blocks.json 'g1->t9'                      'refuses a blocks[] edge naming a task that does not exist'
refuse fog-dup-id.json          'duplicate fog ids'           'refuses duplicate fog ids'
refuse fog-absent-area.json     'naming no area'              'refuses a fog entry with area absent'
refuse fog-empty-area.json      'naming no area'              'refuses a fog entry with area empty'

# The root type, checked before anything traverses it. This is a REGRESSION test
# for a real fail-open: `.fog // []` fires only on null/false, so a string
# survived it, `length` returned its character count, and every `.fog[]?` below
# yielded nothing rather than erroring — a junk string was reported as
# "56 fog entries, naming an area and why it cannot yet be phrased", exit 0, with
# every refusal bypassed. A `?` traversal cannot fail closed on its own.
refuse fog-not-an-array.json    'fog must be an array'        'refuses a scalar fog root instead of silently finding no entries'
refuse fog-object-root.json     'fog must be an array'        'refuses an object fog root'

# "States no reason" is about content, not length. jq's `\s` is ASCII-only, so
# these four each survived the original trim and printed at the gate as a line
# claiming a reason — the zero-width ones rendering blank in every terminal,
# which is the exact appearance the field exists to deny.
refuse fog-zwsp-reason.json     'no reason'                   'refuses a why_unsharp that is a zero-width space (U+200B)'
refuse fog-bom-reason.json      'no reason'                   'refuses a why_unsharp that is a BOM (U+FEFF)'
refuse fog-nbsp-reason.json     'no reason'                   'refuses a why_unsharp that is a non-breaking space (U+00A0)'
refuse fog-punct-reason.json    'no reason'                   'refuses a why_unsharp that is punctuation only'
# Category Lo, so \p{L} matches them, yet they render blank. The LAST code-point
# family this check enumerates — see the bound stated in priest-decompose.
refuse fog-hangul-filler-reason.json 'no reason'              'refuses a why_unsharp that is Hangul filler characters'

# The other direction, and the more dangerous one: a validator that refused a real
# reason written in a non-Latin script would fail silently on exactly the people
# least likely to be in the room when it was written.
for scr in 'нет решения о том, делят ли арендаторы квоту' '配額尚未決定，這是產品決策' 'لم يتم تحديد الحصة بعد' 'क्षमता अभी तय नहीं है' '테넌트 할당량 미정'; do
  jq --arg w "$scr" '.fog[0].why_unsharp = $w' "$FIX/fog-valid.json" > "$W/scr.json"
  if "$DECOMPOSE" --check "$W/scr.json" >/dev/null 2>&1; then
    printf 'ok   a real reason in a non-Latin script is accepted\n'; pass=$((pass+1))
  else
    printf 'FAIL a real reason in a non-Latin script was REFUSED: %s\n' "$scr"; fail=$((fail+1))
  fi
done
for u in zwsp bom nbsp punct; do
  if "$DECOMPOSE" --check "$FIX/fog-$u-reason.json" 2>&1 | grep -q '^WELL-FORMED'; then
    printf 'FAIL a %s reason reached the WELL-FORMED banner\n' "$u"; fail=$((fail+1))
  else
    printf 'ok   a %s reason never reaches the WELL-FORMED banner\n' "$u"; pass=$((pass+1))
  fi
done

# A refusal must not be followed by a reassuring count of the same field. An
# object root is traversable by `.fog[]?`, so the count line used to print
# "ok 1 fog entry, naming an area and why it cannot yet be phrased" directly
# beneath the INVALID line contradicting it — on the one output read at the gate.
out="$("$DECOMPOSE" --check "$FIX/fog-object-root.json" 2>&1)"
if printf '%s' "$out" | grep -q 'ok .*fog entr'; then
  printf 'FAIL a refused fog root still printed a reassuring count beneath the refusal\n'; fail=$((fail+1))
else
  printf 'ok   a refused fog root prints no contradicting count\n'; pass=$((pass+1))
fi
out="$("$DECOMPOSE" --check "$FIX/fog-not-an-array.json" 2>&1)"
if printf '%s' "$out" | grep -q '^WELL-FORMED'; then
  printf 'FAIL a scalar fog root still printed WELL-FORMED — the banner a human trusts\n'; fail=$((fail+1))
else
  printf 'ok   a scalar fog root never reaches the WELL-FORMED banner\n'; pass=$((pass+1))
fi

# The pinned non-reason vocabulary. Pinned in the test, not only in the code, so
# a later narrowing of the regex has to argue with this list rather than silently
# shrink what counts as a non-reason.
for ph in 'TBD' 'to be determined' 'unclear' 'unknown' 'not sure' 'needs thought' \
          'needs discussion' 'needs investigation' 'complicated' 'hard to say' 'n/a' '-' '?'; do
  jq --arg w "$ph" '.fog[0].why_unsharp = $w' "$FIX/fog-valid.json" > "$W/ph.json"
  out="$("$DECOMPOSE" --check "$W/ph.json" 2>&1)"; rc=$?
  if [ "$rc" -eq 2 ] && printf '%s' "$out" | grep -q 'placeholders rather than reasons'; then
    printf 'ok   refuses the placeholder reason %s\n' "'$ph'"; pass=$((pass+1))
  else
    printf 'FAIL placeholder %s was accepted (exit=%s)\n' "'$ph'" "$rc"; fail=$((fail+1))
  fi
done

# --- the near-misses ------------------------------------------------------
# The direction that matters. A refusal that also fires on a real reason would
# train the producer to pad, which is the opposite of what the check is for.
jq '.fog[0].why_unsharp = "unclear until we know whether tenants share a quota, and that is a product decision nobody has taken"' \
   "$FIX/fog-valid.json" > "$W/contains.json"
if "$DECOMPOSE" --check "$W/contains.json" >/dev/null 2>&1; then
  printf 'ok   a real reason that CONTAINS a placeholder word is accepted (whole-string anchoring)\n'; pass=$((pass+1))
else
  printf 'FAIL whole-string anchoring is broken — a real reason containing "unclear" was refused\n'; fail=$((fail+1))
fi

out="$("$DECOMPOSE" --check "$FIX/fog-valid.json" 2>&1)"; rc=$?
if [ "$rc" -eq 0 ] && printf '%s' "$out" | grep -q 'per-tenant vs global limits'; then
  printf 'ok   a well-formed fog entry is accepted and its area is shown at the gate\n'; pass=$((pass+1))
else
  printf 'FAIL a well-formed fog entry was not accepted/shown (exit=%s)\n' "$rc"; fail=$((fail+1))
fi

out="$("$DECOMPOSE" --check "$FIX/fog-valid-blocks.json" 2>&1)"; rc=$?
if [ "$rc" -eq 0 ] && printf '%s' "$out" | grep -q 'blocks: t1'; then
  printf 'ok   a blocks[] edge naming a real task is accepted and shown\n'; pass=$((pass+1))
else
  printf 'FAIL a valid blocks[] edge was rejected or not shown (exit=%s)\n' "$rc"; fail=$((fail+1))
fi

# --- fog is not a coverage hole -------------------------------------------
# The whole point of the field. If fog forced claim=partial it would be
# coverage.unaddressed[] under another name, and the artifact still could not
# tell an unresolved question from an uncovered part of the ask.
if [ "$(jq -r '.coverage.claim' "$FIX/fog-valid.json")" = "complete" ] \
   && [ "$(jq '.fog|length' "$FIX/fog-valid.json")" -gt 0 ] \
   && "$DECOMPOSE" --check "$FIX/fog-valid.json" >/dev/null 2>&1; then
  printf 'ok   fog does NOT force a partial coverage claim\n'; pass=$((pass+1))
else
  printf 'FAIL fog forced a partial coverage claim\n'; fail=$((fail+1))
fi
check_contains "$DECOMPOSE" 'NOT a coverage hole' "validator says fog is not a coverage hole"

# Adjacency, not a cross-bucket check: `area` is free prose, so string equality
# would catch only an item worded identically in two buckets. The human sees both
# lists together instead.
out="$("$DECOMPOSE" --check "$FIX/fog-and-unaddressed.json" 2>&1)"
if printf '%s' "$out" | grep -A4 'STILL OPEN AT THIS GATE' | grep -q 'uncovered' \
   && [ "$(printf '%s' "$out" | grep -n 'fog  g1' | cut -d: -f1)" -lt "$(printf '%s' "$out" | grep -n 'uncovered' | cut -d: -f1)" ]; then
  printf 'ok   fog and unaddressed print adjacently, fog first\n'; pass=$((pass+1))
else
  printf 'FAIL fog and unaddressed are not shown adjacently\n'; fail=$((fail+1))
fi

echo
echo "=== fog is documented where it is contracted ==="
check_contains "$RIPPER_SKILL" '^## When a piece is fog' "SKILL.md explains when a piece is fog"
check_contains "$RIPPER_SKILL" 'unaddressed' "SKILL.md distinguishes fog from unaddressed"
check_contains "$RIPPER_SKILL" 'R41' "SKILL.md cites the refuse-without-evidence precedent"
# The per-stage descriptor this used to read (adapters/ripper/ADAPTER.md) went with
# the adapter layer; its compact half is now one row of docs/PIPELINE.md's stage
# table. `fog[]` is asserted there, in the provenance cell, which is the same claim
# against the document that now owns it.
check_contains "$ROOT/docs/PIPELINE.md" 'fog\[\]' "PIPELINE.md's stage table names fog[] in ripper's provenance"

# A stage decides nothing in a human's place. Fog must not have grown a ledger.
if grep -q 'decisions.jsonl' "$DECOMPOSE"; then
  printf 'FAIL priest-decompose references decisions.jsonl — a stage writes no decision row\n'; fail=$((fail+1))
else
  printf 'ok   priest-decompose writes no decisions.jsonl row\n'; pass=$((pass+1))
fi

echo
printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
