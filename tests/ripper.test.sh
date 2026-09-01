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
      "difficulty": 4,
      "risk": 2,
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
      "difficulty": 7,
      "risk": 2,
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
      "difficulty": 4,
      "risk": 2,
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
      "difficulty": 4,
      "risk": 2,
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
      "difficulty": 4,
      "risk": 2,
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
      "difficulty": 4,
      "risk": 2,
      "acceptance": ["test passes"],
      "depends_on": ["t2"]
    },
    {
      "id": "t2",
      "title": "task 2",
      "tier": "standard",
      "difficulty": 4,
      "risk": 2,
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

# ==========================================================================
# The size doctrine — USE-CASES.md §10, R56/R57.
#
# `standard-size` was a closed-vocabulary verdict with no definition: an enum
# value, a validated contradiction, a FLOW.md branch and the first line of the
# skill's own description, and nothing said what size it was. These cases hold
# the definition that closed that, and they are keyed to max(difficulty, risk)
# rather than to `tier` because the tier is a lossy bucketing of that axis.
# ==========================================================================
echo
echo "=== size (R56/R57) ==="

# One builder, so a case differs from the baseline only in what it is testing.
# tier is passed explicitly: the tier/bucket agreement check is itself under test,
# so a builder that derived the tier would make that case unwritable.
mkdec() {
  # mkdec <tier> <difficulty> <risk> <acceptance-json-array> [verdict]
  jq -n --arg tier "$1" --argjson d "$2" --argjson r "$3" --argjson ac "$4" \
        --arg verdict "${5:-split-needed}" '
    { schema_version: 1, task: "the ask, verbatim",
      produced_at: "2026-09-01T00:00:00Z", sensitivity: "local-only",
      assessment: { verdict: $verdict,
                    reason: "two independent verification boundaries, counted",
                    signals: ["2 boundaries"] },
      tasks: [ { id: "t1", title: "first boundary", tier: $tier,
                 difficulty: $d, risk: $r, acceptance: $ac, depends_on: [] },
               { id: "t2", title: "second boundary", tier: "standard",
                 difficulty: 4, risk: 2,
                 acceptance: ["the cache evicts on write"], depends_on: [] } ],
      rejected: [], coverage: { claim: "complete", unaddressed: [] }, fog: [] }'
}

size_case() {
  # size_case <desc> <expect-rc> <grep-pattern> <json-file>
  local desc="$1" want="$2" pat="$3" f="$4" out rc
  out="$("$DECOMPOSE" --check "$f" 2>&1)"; rc=$?
  if [ "$rc" -eq "$want" ] && printf '%s' "$out" | grep -q "$pat"; then
    printf 'ok   %s\n' "$desc"; pass=$((pass+1))
  else
    printf 'FAIL %s (exit=%s, wanted %s)\n' "$desc" "$rc" "$want"; fail=$((fail+1))
  fi
}

# The standard-size band itself: max(D,R) 3-5 with 1-4 criteria on one boundary.
mkdec standard 4 2 '["the endpoint returns 200 for a valid token"]' > "$W/sz-ok.json"
size_case 'a standard-size child (max(D,R)=4, 1 criterion) is accepted' \
          0 '^WELL-FORMED' "$W/sz-ok.json"
mkdec standard 3 1 '["a","b","c","d"]' > "$W/sz-edge.json"
size_case 'the band edges are INSIDE the band (max(D,R)=3, 4 criteria)' \
          0 '^WELL-FORMED' "$W/sz-edge.json"

# R56, the upper refusal. Stated on max(D,R) rather than on tier: this is the
# case the old tier-only check could not see, because a task may carry max(D,R)=6
# while spelling its tier `standard` and nothing downstream re-derives it.
mkdec heavy 7 2 '["x is true"]' > "$W/sz-over.json"
size_case 'max(D,R) >= 6 is refused as a SPLIT FAILURE' \
          2 'SPLIT FAILURE' "$W/sz-over.json"
size_case 'the oversize refusal cites the axis, not the tier' \
          2 'max(difficulty,risk) >= 6' "$W/sz-over.json"
mkdec heavy 6 0 '["x is true"]' > "$W/sz-over6.json"
size_case 'max(D,R)=6 is the refusal boundary, not 7' \
          2 'SPLIT FAILURE' "$W/sz-over6.json"
mkdec standard 5 5 '["x is true"]' > "$W/sz-five.json"
size_case 'max(D,R)=5 is still inside the band' \
          0 '^WELL-FORMED' "$W/sz-five.json"

# The tier is a BUCKETING of the axis, never an independent judgement. Without
# this the run gets a loop budget the size reading does not support.
mkdec light 5 1 '["x is true"]' > "$W/sz-mismatch.json"
size_case 'a tier that disagrees with its own max(D,R) bucket is refused' \
          2 'tier disagrees with max(difficulty,risk)' "$W/sz-mismatch.json"
size_case 'the mismatch refusal names both readings' \
          2 'tier=light but max(D,R)=5 buckets to standard' "$W/sz-mismatch.json"

# The presence gate. Checked explicitly rather than left to the schema file,
# which this command does not load — and the failure it prevents is SILENCE:
# jq's `[null,null] | max` is null and `null >= 6` is false, so an absent pair
# would sail through the oversize check reporting nothing wrong.
jq 'del(.tasks[0].difficulty, .tasks[0].risk)' "$W/sz-ok.json" > "$W/sz-absent.json"
size_case 'an absent difficulty/risk pair is refused, not silently skipped' \
          2 'difficulty/risk absent or out of range' "$W/sz-absent.json"
out="$("$DECOMPOSE" --check "$W/sz-absent.json" 2>&1)"
if printf '%s' "$out" | grep -q 'ok .*no oversize children'; then
  printf 'FAIL an unreadable pair still printed a reassuring oversize count\n'; fail=$((fail+1))
else
  printf 'ok   an unreadable pair prints no reassuring oversize count\n'; pass=$((pass+1))
fi
for bad in 9 -1 '"4"' 3.5; do
  jq --argjson b "$bad" '.tasks[0].difficulty = $b' "$W/sz-ok.json" > "$W/sz-bad.json"
  size_case "difficulty $bad is out of the 0-8 integer range and is refused" \
            2 'difficulty/risk absent or out of range' "$W/sz-bad.json"
done

# The lower bound is a NOTE, not a refusal: whether a tiny child earns its own
# verification boundary is a judgement about the ask, which is the human's.
# This is also the shape of the observed failure — a child a comment satisfies.
mkdec light 1 0 '["a comment explains the tradeoff"]' > "$W/sz-under.json"
size_case 'an undersize child is NOTED, not refused' \
          0 '^WELL-FORMED' "$W/sz-under.json"
size_case 'the undersize note names the pass-through/merge alternatives' \
          0 'undersize children' "$W/sz-under.json"
# A pass-through is ONE task, so the undersize note must not fire on it: at
# already-standard-size there is no sibling to merge into and nothing to say.
jq '.tasks = [.tasks[0]] | .assessment.verdict = "already-standard-size"' \
   "$W/sz-under.json" > "$W/sz-passthru.json"
out="$("$DECOMPOSE" --check "$W/sz-passthru.json" 2>&1)"
if printf '%s' "$out" | grep -q 'undersize children'; then
  printf 'FAIL the undersize note fired on a pass-through, which has no sibling\n'; fail=$((fail+1))
else
  printf 'ok   the undersize note does not fire on a pass-through\n'; pass=$((pass+1))
fi

# The criteria band. A count is a PROXY for the boundary count — the thing that
# actually matters and the thing no command can see — so the refusal says so.
mkdec standard 4 2 '["a","b","c","d","e"]' > "$W/sz-manyac.json"
size_case 'more than four criteria on one task is refused' \
          2 'more than four acceptance criteria' "$W/sz-manyac.json"
size_case 'the criteria refusal explains it as a boundary count' \
          2 'means five boundaries' "$W/sz-manyac.json"

# The doctrine is documented where it is contracted, and cited by number. A rule
# the code enforces and no doc defines is what §10 was written to end.
check_contains "$ROOT/docs/USE-CASES.md" 'R56' 'USE-CASES.md carries R56'
check_contains "$ROOT/docs/USE-CASES.md" 'R57' 'USE-CASES.md carries R57'
check_contains "$ROOT/docs/USE-CASES.md" 'one standard-size unit' 'USE-CASES.md defines the unit'
check_contains "$ROOT/docs/USE-CASES.md" 'independent verification boundaries' \
               'the definition is stated in verification boundaries'
check_contains "$ROOT/docs/RULES.md" 'R56' 'RULES.md points at R56 rather than restating it'
check_contains "$RIPPER_SKILL" 'R56' 'ripper cites R56'
check_contains "$RIPPER_SKILL" 'R57' 'ripper cites R57'
check_contains "$RIPPER_SKILL" 'difficulty' 'ripper emits difficulty'
check_contains "$RIPPER_SKILL" 'risk' 'ripper emits risk'

# ==========================================================================
# R59 / §10.4 — a serial chain is not a split.
#
# The rule is measured in WAVES AGAINST TASKS, and the whole point is that edge
# count cannot substitute: the 4-task hub-and-spoke below has THREE edges and is
# accepted, while the 2-task chain has ONE edge and is refused. A rule keyed to
# "has dependencies" would get both backwards.
#
# The second property matters as much as the first: the rule must punish the SHAPE
# and never the DISCLOSURE. `depends_on` gates a child from starting on an unlanded
# dependency, so if declaring an edge were what got refused, omitting one would be
# the cheapest way to pass — silently.
# ==========================================================================
echo
echo "=== R59 — dependency shape (waves vs tasks) ==="

mkchain() {
  # mkchain <depends_on-json-for-t2> [serial_justification-json]
  jq -n --argjson dep "$1" --argjson sj "${2:-null}" '
    { schema_version: 1, task: "add rate limiting to the public API",
      produced_at: "2026-09-01T00:00:00Z", sensitivity: "local-only",
      assessment: ({ verdict: "split-needed",
                     reason: "the limiter and its middleware are separate boundaries",
                     signals: ["2 boundaries"] }
                   + (if $sj == null then {} else { serial_justification: $sj } end)),
      tasks: [ { id: "t1", title: "token bucket lib", tier: "standard",
                 difficulty: 3, risk: 1,
                 acceptance: ["unit tests in tests/bucket.test.sh pass"], depends_on: [] },
               { id: "t2", title: "middleware using it", tier: "standard",
                 difficulty: 3, risk: 2,
                 acceptance: ["429 after the limit, asserted in an integration test"],
                 depends_on: $dep } ],
      rejected: [], coverage: { claim: "complete", unaddressed: [] }, fog: [] }'
}

# The case that motivated the rule: two tasks, one edge, width 1.
mkchain '["t1"]' > "$W/r59-serial.json"
size_case 'a fully serial chain is refused' \
          2 'that is SEQUENCED, not split' "$W/r59-serial.json"
size_case 'the refusal reports waves against tasks, not edges' \
          2 '2 tasks in 2 waves, width 1' "$W/r59-serial.json"
# Removing the edge makes the same two tasks one wave — accepted. This is the
# control proving the refusal is about the SHAPE and not about the task count.
mkchain '[]' > "$W/r59-parallel.json"
size_case 'the same two tasks with no edge are accepted' \
          0 '^WELL-FORMED' "$W/r59-parallel.json"

# THE ANTI-INCENTIVE CONTROL, and the reason the rule is shaped this way. Edge
# count must not be the signal: hub-and-spoke has THREE edges to the chain's ONE
# and is the better split. If this ever starts failing, the rule has been rewritten
# into one that rewards hiding a dependency.
jq '.tasks += [{"id":"t3","title":"admin bypass","tier":"standard","difficulty":3,"risk":1,
                "acceptance":["an admin token bypasses the limit"],"depends_on":["t1"]},
               {"id":"t4","title":"throttle metrics","tier":"light","difficulty":2,"risk":1,
                "acceptance":["counter increments on a throttled request"],"depends_on":["t1"]}]' \
   "$W/r59-serial.json" > "$W/r59-hub.json"
size_case 'hub-and-spoke is accepted with THREE edges' \
          0 '^WELL-FORMED' "$W/r59-hub.json"
size_case '...and its shape is reported as 4 tasks in 2 waves' \
          0 '4 task(s) in 2 wave(s)' "$W/r59-hub.json"
edges_hub="$(jq '[.tasks[] | (.depends_on // []) | length] | add' "$W/r59-hub.json")"
edges_chain="$(jq '[.tasks[] | (.depends_on // []) | length] | add' "$W/r59-serial.json")"
if [ "$edges_hub" -gt "$edges_chain" ]; then
  printf 'ok   the ACCEPTED shape has more edges (%s) than the REFUSED one (%s)\n' "$edges_hub" "$edges_chain"
  pass=$((pass+1))
else
  printf 'FAIL the anti-incentive control is vacuous — the accepted shape no longer has more edges\n'
  fail=$((fail+1))
fi
# A three-task chain is serial too. Pinned so the rule is not read as "two tasks".
jq '.tasks += [{"id":"t3","title":"admin bypass","tier":"standard","difficulty":3,"risk":1,
                "acceptance":["an admin token bypasses the limit"],"depends_on":["t2"]}]' \
   "$W/r59-serial.json" > "$W/r59-chain3.json"
size_case 'a three-task chain is serial as well' \
          2 '3 tasks in 3 waves, width 1' "$W/r59-chain3.json"
# A single task can never be serial — a pass-through has no chain to be one.
jq '.tasks = [.tasks[0]] | .assessment.verdict = "already-standard-size"' \
   "$W/r59-parallel.json" > "$W/r59-one.json"
out="$("$DECOMPOSE" --check "$W/r59-one.json" 2>&1)"
if printf '%s' "$out" | grep -q 'SEQUENCED'; then
  printf 'FAIL the serial rule fired on a single-task pass-through\n'; fail=$((fail+1))
else
  printf 'ok   a single-task pass-through is never "serial"\n'; pass=$((pass+1))
fi

# The exception is SIZE, and it is computed rather than asserted.
mkchain '["t1"]' '{"merged_max_dr":7,"reason":"one task would touch the limiter, the middleware chain and the admin path, with three unrelated criteria"}' > "$W/r59-sj7.json"
size_case 'a serial chain WITH a >= 6 merged size is accepted' \
          0 '^WELL-FORMED' "$W/r59-sj7.json"
size_case '...and says the chain is forced rather than chosen' \
          0 'so the chain is forced' "$W/r59-sj7.json"
mkchain '["t1"]' '{"merged_max_dr":5,"reason":"the bucket and the middleware are really one feature"}' > "$W/r59-sj5.json"
size_case 'a merged size INSIDE the band is refused — it was one task' \
          2 'INSIDE the standard-size band' "$W/r59-sj5.json"
# 6 is the boundary, matching R56's own threshold rather than a second one.
mkchain '["t1"]' '{"merged_max_dr":6,"reason":"as one task it carries three unrelated criteria across two layers"}' > "$W/r59-sj6.json"
size_case '6 is the boundary, and it is the same 6 R56 uses' \
          0 '^WELL-FORMED' "$W/r59-sj6.json"
for badm in 9 -1 '"7"' null; do
  mkchain '["t1"]' "{\"merged_max_dr\":$badm,\"reason\":\"a real argument about the merged size\"}" > "$W/r59-badm.json"
  size_case "merged_max_dr $badm is refused as unreadable" \
            2 'not an integer 0-8' "$W/r59-badm.json"
done
# The number needs an argument, held to the SAME discipline as assessment.reason.
mkchain '["t1"]' '{"merged_max_dr":7,"reason":"   "}' > "$W/r59-blank.json"
size_case 'a blank justification reason is refused' \
          2 'states no reason' "$W/r59-blank.json"
for ph in 'TBD' 'unclear' 'too big' 'n/a' '?'; do
  mkchain '["t1"]' "{\"merged_max_dr\":7,\"reason\":\"$ph\"}" > "$W/r59-ph.json"
  size_case "the placeholder justification '$ph' is refused" \
            2 'placeholder rather than a reason' "$W/r59-ph.json"
done
# Whole-string anchoring, the same near-miss the fog block is held to: a real
# argument that CONTAINS a placeholder word is an argument.
mkchain '["t1"]' '{"merged_max_dr":7,"reason":"unclear how the limiter will be consumed, but as one task it carries three unrelated criteria"}' > "$W/r59-contains.json"
size_case 'a real reason CONTAINING a placeholder word is accepted' \
          0 '^WELL-FORMED' "$W/r59-contains.json"

# Refused in the OTHER direction too: a justification for a shape the graph does
# not have is a stale claim that reads as a live one — the same two-directional
# discipline tests/plugin-knowledge.test.sh applies to its ratchet.
jq '.assessment.serial_justification = {"merged_max_dr":7,"reason":"left over from an earlier shape"}' \
   "$W/r59-hub.json" > "$W/r59-surplus.json"
size_case 'a justification on a NON-serial graph is refused as surplus' \
          2 'not fully serial, so there is nothing to justify' "$W/r59-surplus.json"

# THE TWO WAVE DERIVATIONS MUST AGREE, and this is the test priest-decompose's own
# comment now names. `--order` builds the wave LIST the human reads at the gate;
# `--check` counts waves to refuse. They are separate recursions, so nothing but
# this holds them together — and a disagreement is the worst kind: the gate would
# enforce a shape different from the one printed on the screen the human is looking
# at. Asserted on both shapes, because a bug that collapses every graph to one wave
# would pass a serial-only check.
for shape in r59-serial r59-hub r59-chain3 r59-parallel; do
  ow="$("$DECOMPOSE" --order "$W/$shape.json" 2>&1 | grep -c '^wave ')"
  cw="$("$DECOMPOSE" --check "$W/$shape.json" 2>&1 \
        | sed -n 's/.*dependency shape: [0-9]* task(s) in \([0-9]*\) wave(s).*/\1/p')"
  if [ -n "$cw" ] && [ "$ow" = "$cw" ]; then
    printf 'ok   --order and --check agree on the wave count for %s (%s)\n' "$shape" "$ow"
    pass=$((pass+1))
  else
    printf 'FAIL wave-count DRIFT on %s: --order=%s --check=%s\n' "$shape" "$ow" "${cw:-<none>}"
    fail=$((fail+1))
  fi
done
check_contains "$DECOMPOSE" 'tests/ripper.test.sh` asserts the two agree' \
               'priest-decompose names the test that holds the non-drift claim'

# A refusal of serial_justification must NOT be preceded by an ok asserting R59 is
# satisfied — the same rule the fog block is held to, applied to the same field.
jq '.assessment.serial_justification = {"merged_max_dr":7,"reason":"TBD"}' \
   "$W/r59-serial.json" > "$W/r59-noisy.json"
out="$("$DECOMPOSE" --check "$W/r59-noisy.json" 2>&1)"
if printf '%s' "$out" | grep -q 'ok .*the chain is forced'; then
  printf 'FAIL a refused serial_justification still printed an ok claiming R59 satisfied\n'; fail=$((fail+1))
else
  printf 'ok   a refused serial_justification prints no reassuring ok above it\n'; pass=$((pass+1))
fi
# ...and the sound case still gets its ok, so the guard above is not vacuous.
# CAPTURED FIRST, never piped straight into `grep -q`. This suite runs under
# `set -uo pipefail`, and `grep -q` closes the pipe the instant it matches, so a
# still-writing producer takes SIGPIPE and the PIPELINE reports 141 — a successful
# match read as a failure. Piping `$DECOMPOSE` straight in is what that looks like,
# and it cost a false FAIL here before this line was added.
#
# Capture is sufficient at THIS size and is not a general fix: it only moves the
# producer to `printf`, which still loses the race once the string outgrows the pipe
# buffer (~24 KB on this platform). A validator report is a couple of KB, so it is
# safe here. `docs/PITFALLS.md` carries the reproducer for both halves, including the
# size at which capture stops working.
out="$("$DECOMPOSE" --check "$W/r59-sj7.json" 2>&1)"
if printf '%s' "$out" | grep -q 'ok .*the chain is forced'; then
  printf 'ok   a sound serial_justification still gets its ok (guard is not vacuous)\n'; pass=$((pass+1))
else
  printf 'FAIL the sound case lost its ok — the ok-suppression is over-broad\n'; fail=$((fail+1))
fi

# The shape is PRINTED on every decomposition, not only the refused ones (R7/R8:
# counts are printed, never asserted) — the width is what the human at the gate is
# choosing an order within.
size_case 'the shape is reported on an accepted split too' \
          0 'dependency shape: 4 task(s) in 2 wave(s)' "$W/r59-hub.json"

# Documented where it is contracted, and cited by number.
check_contains "$ROOT/docs/USE-CASES.md" 'R59' 'USE-CASES.md carries R59'
check_contains "$ROOT/docs/USE-CASES.md" 'waves against tasks' 'the doc states the metric'
check_contains "$ROOT/docs/RULES.md" 'R59' 'RULES.md points at R59'
check_contains "$RIPPER_SKILL" 'R59' 'ripper cites R59'
check_contains "$RIPPER_SKILL" 'serial_justification' 'ripper documents the exception field'
if grep -q 'Never omit an edge to pass this check' "$RIPPER_SKILL"; then
  printf 'ok   ripper warns against hiding an edge to clear the check\n'; pass=$((pass+1))
else
  printf 'FAIL ripper does not warn against hiding an edge — the rule invites it\n'; fail=$((fail+1))
fi

# ==========================================================================
# R58 — the child's approved acceptance[] IS the run's Acceptance Criteria.
#
# priest-decompose validates acceptance[] hard and the human approves THOSE
# words at the gate; if the run then authors its own, Gate A and Gate B verify
# against criteria the run wrote itself and the approved contract never reaches
# a verifier. The observed failure is a child committing a comment, green.
# ==========================================================================
echo
echo "=== R58 — acceptance criteria reach the run ==="
PRIEST_SKILL="$ROOT/skills/priest/SKILL.md"
check_contains "$PRIEST_SKILL" 'R58' 'the split gate cites R58'
check_contains "$PRIEST_SKILL" 'verbatim' 'the handover says the criteria go over verbatim'
check_contains "$PRIEST_SKILL" 'never.*drop or weaken' 'a run may add criteria and never weaken one'
# The plugin's own half. It must honour supplied criteria WITHOUT requiring a
# dispatcher — a human typing /crusher may supply them too (AP3).
P1="$ROOT/plugins/crusher/skills/crusher/references/phase-1-preamble.md"
check_contains "$P1" 'SUPPLIED acceptance criteria' 'crusher Phase 1 handles supplied criteria'
check_contains "$P1" 'word for word' 'crusher Phase 1 adopts them verbatim'
if grep -q 'a human who wrote them out when they typed' "$P1"; then
  printf 'ok   the supplied-AC rule does not require a dispatched run (AP3)\n'; pass=$((pass+1))
else
  printf 'FAIL the supplied-AC rule reads as dispatcher-only, which AP3 forbids\n'; fail=$((fail+1))
fi

echo
printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
