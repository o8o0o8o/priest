#!/usr/bin/env bash
# priest-ripper.test.sh — test the decomposition stage implementation.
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
# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$HERE/.."
RIPPER_SKILL="$ROOT/skills/priest-ripper/SKILL.md"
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

echo "=== priest-ripper skill structure ==="
check_file "$RIPPER_SKILL"
check_contains "$RIPPER_SKILL" "^name: priest-ripper$" "SKILL.md has correct name"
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
echo "=== priest-ripper skill content ==="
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
  check_contains "$SCHEMA" 'title.*priest-ripper' "schema has priest-ripper decomposition title"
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
  "design": {"verdict": "not-assessable", "invariant_files": [], "findings": []},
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
      "depends_on": [], "serves_value": null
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
  "design": {"verdict": "not-assessable", "invariant_files": [], "findings": []},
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
      "depends_on": [], "serves_value": null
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
  "design": {"verdict": "not-assessable", "invariant_files": [], "findings": []},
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
      "depends_on": [], "serves_value": null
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
  "design": {"verdict": "not-assessable", "invariant_files": [], "findings": []},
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
      "depends_on": [], "serves_value": null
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
  "design": {"verdict": "not-assessable", "invariant_files": [], "findings": []},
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
      "depends_on": [], "serves_value": null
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
  "design": {"verdict": "not-assessable", "invariant_files": [], "findings": []},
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
      "depends_on": ["t2"], "serves_value": null
    },
    {
      "id": "t2",
      "title": "task 2",
      "tier": "standard",
      "difficulty": 4,
      "risk": 2,
      "acceptance": ["test passes"],
      "depends_on": ["t1"], "serves_value": null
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
# The per-stage descriptor this used to read (adapters/priest-ripper/ADAPTER.md) went with
# the adapter layer; its compact half is now one row of docs/PIPELINE.md's stage
# table. `fog[]` is asserted there, in the provenance cell, which is the same claim
# against the document that now owns it.
check_contains "$ROOT/docs/PIPELINE.md" 'fog\[\]' "PIPELINE.md's stage table names fog[] in priest-ripper's provenance"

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
  # mkdec <tier> <difficulty> <risk> <acceptance-json-array> [verdict] [merged_max_dr]
  #
  # merged_max_dr defaults to 7 because the default verdict is `split-needed`, and
  # R60 refuses that below 6. A caller flipping the verdict to a pass-through must
  # pass a value inside the band too — the two are one reading, not two fields.
  # writes[] are disjoint by construction so R61 stays quiet on every fixture that
  # is not about R61; a shared path here would refuse decompositions the size tests
  # need accepted, for a reason those tests are not measuring.
  jq -n --arg tier "$1" --argjson d "$2" --argjson r "$3" --argjson ac "$4" \
        --arg verdict "${5:-split-needed}" --argjson mdr "${6:-7}" '
    { schema_version: 1, task: "the ask, verbatim",
      produced_at: "2026-09-01T00:00:00Z", sensitivity: "local-only",
      assessment: { verdict: $verdict,
                    reason: "two independent verification boundaries, counted",
                    merged_max_dr: $mdr,
                    signals: ["2 boundaries"] },
      tasks: [ { id: "t1", title: "first boundary", tier: $tier,
                 difficulty: $d, risk: $r, acceptance: $ac, depends_on: [], serves_value: null,
                 writes: ["src/first.ts"] },
               { id: "t2", title: "second boundary", tier: "standard",
                 difficulty: 4, risk: 2,
                 acceptance: ["the cache evicts on write"], depends_on: [], serves_value: null,
                 writes: ["src/second.ts"] } ],
      # design defaults to `not-assessable` over an empty file list, which is the
      # one V6 verdict that asserts nothing about a repo. These fixtures are about
      # sizing and shape; a `conforms` here would be a design claim made by a
      # builder that never located an invariant. The architect cases set it
      # explicitly instead.
      design: { verdict: "not-assessable", invariant_files: [], findings: [] },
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
jq '.tasks = [.tasks[0]] | .assessment.verdict = "already-standard-size"
    | .assessment.merged_max_dr = 4' \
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
check_contains "$RIPPER_SKILL" 'R56' 'priest-ripper cites R56'
check_contains "$RIPPER_SKILL" 'R57' 'priest-ripper cites R57'
check_contains "$RIPPER_SKILL" 'difficulty' 'priest-ripper emits difficulty'
check_contains "$RIPPER_SKILL" 'risk' 'priest-ripper emits risk'

# ==========================================================================
# R59 / §10.4 — a serial chain is not a split, and now with NO exception.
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
#
# THE SIZE EXCEPTION IS GONE, and its absence is asserted below rather than merely
# not tested. It was a per-chain justification field carrying a merged max(D,R) >= 6;
# R60 moved that same test onto the PARENT and made it the entry condition for
# splitting at all, so every split reaching this rule already clears it. An escape
# hatch nothing can fail is a second copy of a threshold, and two copies drift.
# ==========================================================================
echo
echo "=== R59 — dependency shape (waves vs tasks), unconditional ==="

mkchain() {
  # mkchain <depends_on-json-for-t2> [merged_max_dr]
  jq -n --argjson dep "$1" --argjson mdr "${2:-7}" '
    { schema_version: 1, task: "add rate limiting to the public API",
      produced_at: "2026-09-01T00:00:00Z", sensitivity: "local-only",
      assessment: { verdict: "split-needed",
                    reason: "the limiter and its middleware are separate boundaries",
                    merged_max_dr: $mdr,
                    signals: ["2 boundaries"] },
      tasks: [ { id: "t1", title: "token bucket lib", tier: "standard",
                 difficulty: 3, risk: 1,
                 acceptance: ["unit tests in tests/BUCKET.test.sh pass"], depends_on: [], serves_value: null,
                 writes: ["src/bucket.ts"] },
               { id: "t2", title: "middleware using it", tier: "standard",
                 difficulty: 3, risk: 2,
                 acceptance: ["429 after the limit, asserted in an integration test"],
                 depends_on: $dep, serves_value: null, writes: ["src/middleware.ts"] } ],
      design: { verdict: "not-assessable", invariant_files: [], findings: [] },
      rejected: [], coverage: { claim: "complete", unaddressed: [] }, fog: [] }'
}

mkchain '["t1"]' > "$W/r59-serial.json"
size_case 'a fully serial chain is refused' \
          2 'that is SEQUENCED, not split' "$W/r59-serial.json"
size_case 'the refusal reports waves against tasks, not edges' \
          2 '2 tasks in 2 waves, width 1' "$W/r59-serial.json"
# Removing the edge makes the same two tasks one wave — accepted. This is the
# control that keeps the refusal about the SHAPE rather than about the tasks.
mkchain '[]' > "$W/r59-parallel.json"
size_case 'the same two tasks with no edge are accepted' \
          0 '^WELL-FORMED' "$W/r59-parallel.json"

# THE ANTI-INCENTIVE CONTROL, and the reason the rule is shaped this way. Edge
# count must not be the signal: hub-and-spoke has THREE edges to the chain's ONE
# and is the better split. If this ever starts failing, the rule has been rewritten
# into one that rewards hiding a dependency.
jq '.tasks += [{"id":"t3","title":"admin bypass","tier":"standard","difficulty":3,"risk":1,
                "acceptance":["an admin token bypasses the limit"],"depends_on":["t1"], "serves_value": null,
                "writes":["src/admin.ts"]},
               {"id":"t4","title":"throttle metrics","tier":"light","difficulty":2,"risk":1,
                "acceptance":["counter increments on a throttled request"],"depends_on":["t1"], "serves_value": null,
                "writes":["src/metrics.ts"]}]' \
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
                "acceptance":["an admin token bypasses the limit"],"depends_on":["t2"], "serves_value": null,
                "writes":["src/admin.ts"]}]' \
   "$W/r59-serial.json" > "$W/r59-chain3.json"
size_case 'a three-task chain is serial as well' \
          2 '3 tasks in 3 waves, width 1' "$W/r59-chain3.json"
# A single task can never be serial — a pass-through has no chain to be one.
jq '.tasks = [.tasks[0]] | .assessment.verdict = "already-standard-size"
    | .assessment.merged_max_dr = 4' \
   "$W/r59-parallel.json" > "$W/r59-one.json"
out="$("$DECOMPOSE" --check "$W/r59-one.json" 2>&1)"
if printf '%s' "$out" | grep -q 'SEQUENCED'; then
  printf 'FAIL the serial rule fired on a single-task pass-through\n'; fail=$((fail+1))
else
  printf 'ok   a single-task pass-through is never "serial"\n'; pass=$((pass+1))
fi

# THE EXCEPTION IS GONE — asserted, not assumed. A serial chain whose parent is
# heavy is still refused: under R60 that is EVERY legal split, so if a merged size
# could still buy the shape, the rule would be unfalsifiable.
mkchain '["t1"]' 8 > "$W/r59-serial-heavy.json"
size_case 'a serial chain is refused even at the heaviest merged size' \
          2 'that is SEQUENCED, not split' "$W/r59-serial-heavy.json"
# And the identifier itself is gone from every tracked file but the changelog, which
# is where a removed field is supposed to survive.
#
# ASSEMBLED FROM PARTS so this file does not match its own sweep. Spelling it out
# would make the check permanently red on the one file that cannot be excluded
# without the sweep going blind to a regression re-introduced HERE — and excluding
# the test that owns the rule is how a ratchet quietly stops holding.
gone_field="serial_""justification"
leftover="$(cd "$ROOT" && git grep -l "$gone_field" -- . 2>/dev/null | grep -v '^CHANGELOG.md$' | tr '\n' ' ')"
if [ -n "$leftover" ]; then
  printf 'FAIL the removed exception field still appears in: %s\n' "$leftover"; fail=$((fail+1))
else
  printf 'ok   the removed exception field survives only in CHANGELOG.md\n'; pass=$((pass+1))
fi

# --order and --check derive waves SEPARATELY, which is the cost the validator's own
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
check_contains "$DECOMPOSE" 'tests/priest-ripper.test.sh` asserts the two agree' \
               'priest-decompose names the test that holds the non-drift claim'

# The shape is PRINTED on every decomposition, not only the refused ones (R7/R8:
# counts are printed, never asserted) — the width is what the human at the gate is
# choosing an order within.
size_case 'the shape is reported on an accepted split too' \
          0 'dependency shape: 4 task(s) in 2 wave(s)' "$W/r59-hub.json"

# Documented where it is contracted, and cited by number.
check_contains "$ROOT/docs/USE-CASES.md" 'R59' 'USE-CASES.md carries R59'
check_contains "$ROOT/docs/USE-CASES.md" 'waves against tasks' 'the doc states the metric'
check_contains "$ROOT/docs/RULES.md" 'R59' 'RULES.md points at R59'
check_contains "$RIPPER_SKILL" 'R59' 'priest-ripper cites R59'
if grep -q 'Never omit an edge to pass this check' "$RIPPER_SKILL"; then
  printf 'ok   priest-ripper warns against hiding an edge to clear the check\n'; pass=$((pass+1))
else
  printf 'FAIL priest-ripper does not warn against hiding an edge — the rule invites it\n'; fail=$((fail+1))
fi

# ==========================================================================
# verdict against tasks[] — the two consistency arms, which come FIRST.
#
# THESE SHADOW EVERYTHING BELOW, which is why they are tested before it. The two
# arms sit at the head of the validator's if/elif chain, so the R60 heaviness arms
# under them are reachable only through a decomposition these two already accept.
# The R60 block that follows is covered thoroughly and was, until this block
# existed, covered only through an untested gate.
#
# Neither arm was reachable from any existing fixture, because the two builders
# each fix both variables at once: `mkchain` always emits 2 tasks with
# `split-needed`, and `passthru` always sets `.tasks = [.tasks[0]]` AND
# `already-standard-size` in one jq. So each fixture here varies exactly ONE of
# the two against `r59-parallel.json`.
#
# WHAT MAKES EACH ASSERTION SPECIFIC IS THE `elif`, NOT the merged_max_dr value.
# The chain's first matching arm is its only one, and these two come first, so
# each fixture produces exactly one refusal whatever its size field says. Measured
# both ways: flipping either fixture to a DELIBERATELY inconsistent merged_max_dr
# still gives rc=2 and the same single refusal. A consistent value is still set,
# because a fixture whose verdict and size disagree carries a second defect a
# reader has to rule out — but it is not load-bearing, and an earlier version of
# this comment said it was.
# ==========================================================================
echo
echo "=== verdict vs tasks[] — the consistency arms that shadow R60 ==="

# A pass-through's verdict over a split's tasks[]. mdr=4 is inside the
# standard-size band, so the verdict and the size agree and the tasks[] count is
# the only thing wrong with this artifact.
jq '.assessment.verdict = "already-standard-size" | .assessment.merged_max_dr = 4' \
   "$W/r59-parallel.json" > "$W/vc-passthru-2tasks.json"
size_case 'already-standard-size with 2 tasks is refused' \
          2 'but tasks\[\] has 2 tasks' "$W/vc-passthru-2tasks.json"
size_case 'the refusal says a split that produced several is split-needed' \
          2 "whatever the verdict says" "$W/vc-passthru-2tasks.json"

# The mirror. mdr=7 is a split failure as one task, so again the verdict and the
# size agree and the tasks[] count is the only thing wrong.
jq '.tasks = [.tasks[0]] | .assessment.merged_max_dr = 7' \
   "$W/r59-parallel.json" > "$W/vc-split-1task.json"
size_case 'split-needed with exactly one task is refused' \
          2 'tasks\[\] has exactly one task' "$W/vc-split-1task.json"
size_case 'the refusal names what the artifact actually is' \
          2 'pass-through wearing a split' "$W/vc-split-1task.json"

# ==========================================================================
# R60 / §10.5 — only a HEAVY ask is split.
#
# The verdict is a READING of assessment.merged_max_dr, not a claim beside it:
# >= 6 is a split failure as one task (R56) so splitting is forced; <= 5 is one
# standard-size unit so the ask is a pass-through. Both directions are refused,
# because the failure this rule exists for was measured in both: 7 of 13 dispatched
# decompositions were pass-throughs whose whole artifact resolved to "run the task
# as asked", and the one human override at the gate went the OVER-split way.
# ==========================================================================
echo
echo "=== R60 — the heaviness gate (merged_max_dr) ==="

mkchain '[]' 6 > "$W/r60-six.json"
size_case 'split-needed at the boundary merged_max_dr=6 is accepted' \
          0 '^WELL-FORMED' "$W/r60-six.json"
mkchain '[]' 5 > "$W/r60-five.json"
size_case 'split-needed at merged_max_dr=5 is refused as a pass-through' \
          2 'INSIDE the standard-size band' "$W/r60-five.json"
size_case 'the refusal says what the ask actually is, not just that it is wrong' \
          2 'PASS-THROUGH, not a split' "$W/r60-five.json"
mkchain '[]' 0 > "$W/r60-zero.json"
size_case 'split-needed at merged_max_dr=0 is refused too' \
          2 'INSIDE the standard-size band' "$W/r60-zero.json"

# The other direction. A pass-through whose merged size is a split failure is an
# ask that was NOT one unit of work, whatever the verdict says.
passthru() { jq --argjson m "$1" '.tasks = [.tasks[0]]
    | .assessment.verdict = "already-standard-size"
    | .assessment.merged_max_dr = $m' "$W/r59-parallel.json"; }
passthru 5 > "$W/r60-pt5.json"
size_case 'a pass-through at merged_max_dr=5 is accepted' \
          0 '^WELL-FORMED' "$W/r60-pt5.json"
passthru 6 > "$W/r60-pt6.json"
size_case 'a pass-through at merged_max_dr=6 is refused as a SPLIT FAILURE' \
          2 'SPLIT FAILURE as one task' "$W/r60-pt6.json"
passthru 8 > "$W/r60-pt8.json"
size_case 'a pass-through at merged_max_dr=8 is refused too' \
          2 'SPLIT FAILURE as one task' "$W/r60-pt8.json"

# The field must be READABLE before either threshold means anything. TYPE-checked
# in jq rather than pattern-matched in shell, for the reason the difficulty/risk
# gate already is: `jq -r` renders the string "7" as 7, so a shell regex would
# accept a value the schema calls an integer and rejects.
jq 'del(.assessment.merged_max_dr)' "$W/r59-parallel.json" > "$W/r60-absent.json"
size_case 'an absent merged_max_dr is refused' \
          2 'merged_max_dr is not an integer 0-8' "$W/r60-absent.json"
for badm in '"7"' '7.5' 'null' '9' '-1' '[]'; do
  jq --argjson m "$badm" '.assessment.merged_max_dr = $m' "$W/r59-parallel.json" > "$W/r60-bad.json"
  size_case "merged_max_dr $badm is refused as unreadable" \
            2 'merged_max_dr is not an integer 0-8' "$W/r60-bad.json"
done

# THE BREAK IS STATED WHERE THE READER IS. A decomposition written before this field
# existed carries an assessment and no number, so it stops validating — and the
# person meeting that refusal is running --check on an artifact they did not write,
# which is not where a producer contract reaches them.
out="$("$DECOMPOSE" --check "$W/r60-absent.json" 2>&1)"
if printf '%s' "$out" | grep -q 'intended break'; then
  printf 'ok   the refusal names the break rather than leaving it to the changelog\n'; pass=$((pass+1))
else
  printf 'FAIL a pre-R60 artifact is refused with no word about why it used to pass\n'; fail=$((fail+1))
fi
# ...and no reassuring line about the verdict may follow that refusal, the same rule
# the fog block is held to: a reader scanning for the verdict takes the ok.
if printf '%s' "$out" | grep -q 'ok    assessment'; then
  printf 'FAIL a refused merged_max_dr still printed an ok about the size reading\n'; fail=$((fail+1))
else
  printf 'ok   a refused merged_max_dr prints no reassuring ok beside it\n'; pass=$((pass+1))
fi
# The guard is not vacuous — a sound reading still gets its ok.
out="$("$DECOMPOSE" --check "$W/r59-parallel.json" 2>&1)"
if printf '%s' "$out" | grep -q 'ok    assessment: split needed at merged max(D,R)=7'; then
  printf 'ok   a sound merged_max_dr still gets its ok (guard is not vacuous)\n'; pass=$((pass+1))
else
  printf 'FAIL the sound case lost its ok — the ok-suppression is over-broad\n'; fail=$((fail+1))
fi
# The number is priest-ripper's reading, never a measurement, and the gate is told so.
size_case 'the accepted reading is flagged as a reading, not a measurement' \
          0 "priest-ripper's reading, not a measurement" "$W/r59-parallel.json"

# rejected[] follows the verdict, because a pass-through's argument is the number
# and its reason — not a list of splits it never chose among.
jq 'del(.rejected)' "$W/r60-pt5.json" > "$W/r60-pt-norej.json"
size_case 'a pass-through may omit rejected[]' \
          0 '^WELL-FORMED' "$W/r60-pt-norej.json"
jq 'del(.rejected)' "$W/r59-parallel.json" > "$W/r60-split-norej.json"
size_case 'a split may NOT omit rejected[]' \
          2 'missing required field: rejected' "$W/r60-split-norej.json"

check_contains "$ROOT/docs/USE-CASES.md" 'R60' 'USE-CASES.md carries R60'
check_contains "$ROOT/docs/RULES.md" 'R60' 'RULES.md points at R60'
check_contains "$RIPPER_SKILL" 'merged_max_dr' 'priest-ripper documents the field it must emit'

# ==========================================================================
# R61 / §10.6 — only ISOLATED tasks are split apart.
#
# Two tasks with no dependency path between them assert they can run at once. If
# they modify the same path that assertion is false, and false in the way this whole
# command exists for: both children verify green against their own criteria, then
# land on the same lines with no edge to order them. Measured: 4 of 6 dispatched
# splits carried such a pair, and the one that reached execution hit it — a child
# had to be re-based onto its sibling's tip by hand.
#
# THE REMEDY ORDER IS THE RULE'S SHAPE. `add the depends_on edge` comes FIRST and
# `merge them` second, because a rule whose only escape was merging would make
# under-declaring a write the cheapest way through — and an omission is silent where
# an added edge is one line.
# ==========================================================================
echo
echo "=== R61 — write-set isolation ==="

# Three tasks, so adding the ordering edge does not turn the graph fully serial and
# collide with R59: the two rules must be separately observable.
mkiso() {
  # mkiso <t2-writes-json> [t2-depends_on-json]
  jq -n --argjson w2 "$1" --argjson dep "${2:-[]}" '
    { schema_version: 1, task: "the ask, verbatim",
      produced_at: "2026-09-01T00:00:00Z", sensitivity: "local-only",
      assessment: { verdict: "split-needed",
                    reason: "three independent verification boundaries, counted",
                    merged_max_dr: 7 },
      tasks: [ { id: "t1", title: "first", tier: "standard", difficulty: 4, risk: 2,
                 acceptance: ["the limiter refuses over budget"], depends_on: [], serves_value: null,
                 writes: ["bin/first.sh"] },
               { id: "t2", title: "second", tier: "standard", difficulty: 3, risk: 2,
                 acceptance: ["the middleware returns 429"], depends_on: $dep, serves_value: null,
                 writes: $w2 },
               { id: "t3", title: "third", tier: "light", difficulty: 1, risk: 1,
                 acceptance: ["the counter increments"], depends_on: [], serves_value: null,
                 writes: ["bin/third.sh"] } ],
      design: { verdict: "not-assessable", invariant_files: [], findings: [] },
      rejected: [], coverage: { claim: "complete", unaddressed: [] }, fog: [] }'
}

mkiso '["bin/first.sh"]' > "$W/r61-literal.json"
size_case 'an unordered pair writing the same literal path is refused' \
          2 'unordered tasks writing the same path' "$W/r61-literal.json"
size_case 'the refusal names the pair and the path' \
          2 't1/t2 on bin/first.sh' "$W/r61-literal.json"

# The two remedies, and their ORDER. Named rather than grepped as a pair, because
# the order is the anti-incentive: disclosure must be the cheap answer.
out="$("$DECOMPOSE" --check "$W/r61-literal.json" 2>&1 | grep 'unordered tasks writing')"
edge_at="$(printf '%s' "$out" | awk '{ print index($0, "ADD THE depends_on EDGE") }')"
merge_at="$(printf '%s' "$out" | awk '{ print index($0, "merge them") }')"
if [ "${edge_at:-0}" -gt 0 ] && [ "${merge_at:-0}" -gt 0 ] && [ "$edge_at" -lt "$merge_at" ]; then
  printf 'ok   the refusal names the depends_on remedy BEFORE the merge remedy (%s < %s)\n' "$edge_at" "$merge_at"
  pass=$((pass+1))
else
  printf 'FAIL remedy order wrong or missing (edge=%s merge=%s) — under-declaring becomes the cheap way out\n' "${edge_at:-0}" "${merge_at:-0}"
  fail=$((fail+1))
fi
if printf '%s' "$out" | grep -q 'Never drop the path from writes'; then
  printf 'ok   the refusal forbids clearing it by deleting the declaration\n'; pass=$((pass+1))
else
  printf 'FAIL the refusal does not forbid under-declaring, which is the cheapest evasion\n'; fail=$((fail+1))
fi

# The two ways out, each accepted.
mkiso '["bin/first.sh"]' '["t1"]' > "$W/r61-edged.json"
size_case 'the same pair is accepted once the depends_on edge is declared' \
          0 '^WELL-FORMED' "$W/r61-edged.json"
size_case '...and the graph is still not fully serial, so R59 stays quiet' \
          0 '3 task(s) in 2 wave(s)' "$W/r61-edged.json"
mkiso '["bin/second.sh"]' > "$W/r61-disjoint.json"
size_case 'the same pair is accepted once the write sets are disjoint' \
          0 '^WELL-FORMED' "$W/r61-disjoint.json"
size_case 'an isolated split reports the count it checked' \
          0 'no unordered pair shares a path' "$W/r61-disjoint.json"

# GLOBS, under git-pathspec semantics: `*` crosses `/`. Matched BOTH ways, because
# neither entry is privileged. A `*` that stopped at a separator would silently miss
# nested files — and a MISS is this rule's expensive error, not a false positive.
mkiso '["bin/*"]' > "$W/r61-glob-lit.json"
size_case 'a glob overlapping a literal is refused' \
          2 'unordered tasks writing the same path' "$W/r61-glob-lit.json"
jq '.tasks[0].writes = ["bin/lib/deep.sh"]' "$W/r61-glob-lit.json" > "$W/r61-glob-deep.json"
size_case 'a glob crosses / like a git pathspec' \
          2 'unordered tasks writing the same path' "$W/r61-glob-deep.json"
jq '.tasks[0].writes = ["docs/*"] | .tasks[1].writes = ["docs/*.md"]' \
   "$W/r61-literal.json" > "$W/r61-glob-glob.json"
size_case 'two overlapping globs are refused' \
          2 'unordered tasks writing the same path' "$W/r61-glob-glob.json"
# ...and a glob that genuinely does not reach is NOT refused, so the matcher is not
# just "any glob collides with anything".
jq '.tasks[1].writes = ["src/other.ts"]' "$W/r61-glob-lit.json" > "$W/r61-glob-miss.json"
size_case 'a glob that does not reach the sibling path is accepted' \
          0 '^WELL-FORMED' "$W/r61-glob-miss.json"
# A regex metacharacter in a path is a LITERAL, not a wildcard — otherwise `a.b`
# would silently collide with `axb`.
jq '.tasks[0].writes = ["a.b"] | .tasks[1].writes = ["axb"]' \
   "$W/r61-literal.json" > "$W/r61-dot.json"
size_case 'a dot in a path is literal, not a regex wildcard' \
          0 '^WELL-FORMED' "$W/r61-dot.json"

# PATHS ARE NORMALISED BEFORE THEY ARE COMPARED, because a text comparison is
# exactly as blind as its spelling. All four of these name the same file as
# `bin/first.sh`, and before normalisation none of them intersected it: the pair was
# reported ISOLATED and --order put both children in one wave. Found by the
# adversarial gate at its cap, not by this suite, whose fixtures had only ever
# spelled a path one way.
jq '.tasks[1].writes = ["./bin/first.sh"]' "$W/r61-disjoint.json" > "$W/r61-dotslash.json"
for spell in "./bin/first.sh" "bin//first.sh" "bin/../bin/first.sh" "bin/first.sh/"; do
  jq --arg s "$spell" '.tasks[1].writes = [$s]' "$W/r61-disjoint.json" > "$W/r61-spell.json"
  size_case "a collision spelled $spell is still a collision" \
            2 'unordered tasks writing the same path' "$W/r61-spell.json"
done
# The refusal shows BOTH spellings, so the human can see why two strings that do not
# look alike are one file.
size_case 'the refusal quotes both spellings of a normalised collision' \
          2 'bin/first.sh ~ ./bin/first.sh' "$W/r61-dotslash.json"
# Normalisation must not fold paths that are genuinely different. A deeper path is
# not its parent, and `..` that cannot be popped stays outside the tree.
jq '.tasks[1].writes = ["bin/lib/first.sh"]' "$W/r61-disjoint.json" > "$W/r61-deeper.json"
size_case 'a deeper path is not folded into its parent' \
          0 '^WELL-FORMED' "$W/r61-deeper.json"
jq '.tasks[0].writes = ["../outside/a.sh"] | .tasks[1].writes = ["../outside/b.sh"]' \
   "$W/r61-disjoint.json" > "$W/r61-dotdot.json"
size_case 'a leading .. survives normalisation and does not collapse two paths' \
          0 '^WELL-FORMED' "$W/r61-dotdot.json"
# THE TWO HALVES OF THIS RULE AGREE ABOUT WHAT A CHARACTER IS. The declaration check
# strips invisibles to decide whether an entry NAMES a path; before the comparison did
# the same, `bin<ZWSP>/x.sh` was accepted as usable and then matched nothing — two
# entries a human cannot tell apart in the transcript, one of which was inert. Found by
# the adversarial gate on its third pass, and pinned across the whole code-point family
# rather than the one that was reported.
for inv in '\u200b' '\ufeff' '\u200d' '\u2060' '\u3164' '\u115f'; do
  jq --argjson v "[\"bin${inv}/first.sh\"]" '.tasks[1].writes = $v' \
     "$W/r61-disjoint.json" > "$W/r61-inv.json"
  size_case "an invisible ${inv} inside a path does not hide a collision" \
            2 'unordered tasks writing the same path' "$W/r61-inv.json"
done
# WHITESPACE IS NOT STRIPPED, and that is where the two checks deliberately differ: for
# EMPTINESS a space is not content, for IDENTITY it is. Folding it would make a real
# filename collide with a different real filename.
jq '.tasks[0].writes = ["my file.txt"] | .tasks[1].writes = ["myfile.txt"]' \
   "$W/r61-disjoint.json" > "$W/r61-space.json"
size_case 'a space is path CONTENT and is not folded away' \
          0 '^WELL-FORMED' "$W/r61-space.json"
jq '.tasks[0].writes = ["my file.txt"] | .tasks[1].writes = ["my file.txt"]' \
   "$W/r61-disjoint.json" > "$W/r61-space2.json"
size_case '...and two paths that really do share a space still collide' \
          2 'unordered tasks writing the same path' "$W/r61-space2.json"

# CASE IS DELIBERATELY NOT FOLDED. Whether these are one file is a property of the
# filesystem the run lands on, which this command cannot see; folding it here would
# refuse honest pairs on every case-sensitive checkout. Pinned so the omission reads
# as a decision rather than as an oversight (R3).
jq '.tasks[1].writes = ["BIN/FIRST.SH"]' "$W/r61-disjoint.json" > "$W/r61-case.json"
size_case 'case differences are NOT folded, deliberately' \
          0 '^WELL-FORMED' "$W/r61-case.json"
# ...and a normalised GLOB still reaches what it reached before.
jq '.tasks[0].writes = ["./bin/*"] | .tasks[1].writes = ["bin/first.sh"]' \
   "$W/r61-disjoint.json" > "$W/r61-globnorm.json"
size_case 'a glob normalises too and still reaches its target' \
          2 'unordered tasks writing the same path' "$W/r61-globnorm.json"

# ORDER IS TRANSITIVE. t1 -> t2 -> t3 makes t1 and t3 ordered, so a shared path
# between them is not a collision. A direct-edge test would get this wrong.
jq '.tasks[1].depends_on = ["t1"] | .tasks[2].depends_on = ["t2"]
    | .tasks[2].writes = ["bin/first.sh"] | .tasks[1].writes = ["bin/second.sh"]' \
   "$W/r61-literal.json" > "$W/r61-transitive.json"
out="$("$DECOMPOSE" --check "$W/r61-transitive.json" 2>&1)"
if printf '%s' "$out" | grep -q 'unordered tasks writing'; then
  printf 'FAIL the isolation check ignored a TRANSITIVE dependency path\n'; fail=$((fail+1))
else
  printf 'ok   a transitively ordered pair may share a path\n'; pass=$((pass+1))
fi

# The obligation to DECLARE is verdict-scoped, and non-empty. A task with acceptance
# criteria that claims it modifies nothing is a claim no gate can act on.
jq 'del(.tasks[1].writes)' "$W/r61-disjoint.json" > "$W/r61-nowrites.json"
size_case 'a split-needed task declaring no writes[] is refused' \
          2 'declare no usable writes' "$W/r61-nowrites.json"
jq '.tasks[1].writes = []' "$W/r61-disjoint.json" > "$W/r61-emptywrites.json"
size_case 'an empty writes[] is refused as an empty declaration' \
          2 'declare no usable writes' "$W/r61-emptywrites.json"

# AND NON-EMPTY IS PER ENTRY, NOT PER ARRAY. `writes: [""]` has type array and
# length 1, so an array-level test passes it — and an empty string can never
# intersect a sibling's real path, so the pair is then reported ISOLATED. That is
# the refusal's own forbidden evasion ("dropping the path does not clear it")
# reached by declaring a vacuous entry rather than by omitting the field: cheaper
# than either remedy, and silent. Found by the adversarial gate, not by this suite,
# which is why the whole invisible-character family is pinned here rather than just
# the empty string that was reported.
for vac in '""' '"   "' '"\u200b"' '"\ufeff"' '"\u3164"' '"..."' '"-"' 'null' '123' '[]'; do
  jq --argjson v "[$vac]" '.tasks[1].writes = $v' "$W/r61-disjoint.json" > "$W/r61-vac.json"
  size_case "a writes[] entry of $vac names no path and is refused" \
            2 'declare no usable writes\|check itself failed to run' "$W/r61-vac.json"
done
# ...and the guard is not vacuous: a real path is still a declaration.
size_case 'a real path is still accepted as a declaration' \
          0 '^WELL-FORMED' "$W/r61-disjoint.json"
# A pass-through has no sibling to collide with, so it owes nothing.
size_case 'a pass-through owes no writes[]' \
          0 '^WELL-FORMED' "$W/r60-pt5.json"

# A DUPLICATE TASK ID IS REFUSED BEFORE THE GRAPH IS TRAVERSED. Three readings key
# on `.id` — the cycle check, --order's waves, and R61's reachability map — and the
# last builds `from_entries`, where a repeat REPLACES rather than collides. A pair
# sharing a write is then read as ordered and the collision reported as isolation:
# a green failure, which is the one outcome this command exists to prevent.
jq '.tasks[1].id = "t1"' "$W/r61-disjoint.json" > "$W/r61-dupid.json"
size_case 'a duplicate task id is refused' \
          2 'duplicate task ids' "$W/r61-dupid.json"
size_case 'the refusal says which readings it protects' \
          2 'fails green' "$W/r61-dupid.json"

# The degenerate normalisation cases stay UNREACHABLE for a split, and this pins
# that rather than trusting the argument: `.` `/` `//` and `""` all normalise to
# the same empty string, so if any of them survived the declaration check they
# would compare equal to each other. The declaration check refuses each first.
for degen in '"."' '"/"' '"//"' '""'; do
  jq --argjson v "[$degen]" '.tasks[1].writes = $v' "$W/r61-disjoint.json" > "$W/r61-degen.json"
  size_case "a writes[] entry of $degen is refused before it can normalise to nothing" \
            2 'declare no usable writes' "$W/r61-degen.json"
done

# THE SKILL MAY NOT DEMAND `rejected[]` OF A PASS-THROUGH. The schema stopped
# requiring it and the non-negotiable kept demanding it, so producers kept filling
# it — measured at 3,970 of 13,586 bytes on a real pass-through, the largest field
# in an artifact whose whole conclusion was "run the task as asked". A
# non-negotiable outranks a field guide, so the contradiction has to be closed in
# the non-negotiable, not only in the guide.
# This file counts with printf + pass/fail, not with ok()/bad() — those live in a
# sibling suite. Written with the helpers first, and because the suite runs under
# `set -uo pipefail` WITHOUT `-e`, an unknown command printed "ok: command not
# found" to stderr and the tally still read 0 failed. Two assertions that never
# ran, reported as a clean suite.
if grep -q 'A pass-through owes none, and must not manufacture them' "$RIPPER_SKILL"; then
  printf 'ok   priest-ripper scopes rejected[] to a split and forbids manufacturing them\n'; pass=$((pass+1))
else
  printf "FAIL priest-ripper's non-negotiable still demands rejected[] unconditionally\n"; fail=$((fail+1))
fi
if grep -q 'On a pass-through keep it to the boundary count' "$RIPPER_SKILL"; then
  printf 'ok     and it bounds signals[] on a pass-through too\n'; pass=$((pass+1))
else
  printf 'FAIL   signals[] is still unbounded on a pass-through\n'; fail=$((fail+1))
fi

check_contains "$ROOT/docs/USE-CASES.md" 'R61' 'USE-CASES.md carries R61'
check_contains "$ROOT/docs/RULES.md" 'R61' 'RULES.md points at R61'
check_contains "$RIPPER_SKILL" 'writes' 'priest-ripper documents the field it must emit'

# ==========================================================================
# The parallel suggestion at the split gate. --order names every wave of two or
# more tasks that all declare writes[] and share no path. It is ADVICE for the
# human choosing the order and never a claim of concurrent execution: priest
# still dispatches one child at a time, and that sentence must survive beside it.
#
# Each absence case has a presence control on its own fixture shape — P1/P2 for
# mkchain, P1b for mkiso — so an --order that never printed a suggestion for a
# shape could not pass that shape's absences.
# ==========================================================================
echo
echo "=== the parallel suggestion (--order) ==="
PAR='could run in parallel: no dependency path, disjoint writes'
QUAL='Parallelisable means independent, not concurrent: priest still dispatches one child at a time.'

par_case() {
  # par_case <label> <want-count> <json-file> [exact-line]
  local label="$1" want="$2" f="$3" line="${4:-}" out rc n
  out="$("$DECOMPOSE" --order "$f" 2>&1)"; rc=$?
  n="$(printf '%s\n' "$out" | grep -c 'could run in parallel')"
  if [ "$rc" -eq 0 ] && [ "$n" -eq "$want" ] \
     && { [ -z "$line" ] || printf '%s\n' "$out" | grep -qxF "$line"; }; then
    printf 'ok   %s\n' "$label"; pass=$((pass+1))
  else
    printf 'FAIL %s (exit=%s, suggestions=%s, wanted %s)\n' "$label" "$rc" "$n" "$want"; fail=$((fail+1))
  fi
}

# r59-parallel: two independent tasks, distinct paths. r59-hub: t1, then three spokes.
par_case 'P1 a two-task write-disjoint wave is named as parallelisable' \
         1 "$W/r59-parallel.json" "t1, t2 $PAR"
par_case 'P2 a three-task hub wave of disjoint spokes is named in full' \
         1 "$W/r59-hub.json" "t2, t3, t4 $PAR"
par_case 'P1b the mkiso shape with disjoint writes is named in full' \
         1 "$W/r61-disjoint.json" "t1, t2, t3 $PAR"
par_case 'P3 a wave sharing a literal write path prints no parallel suggestion' \
         0 "$W/r61-literal.json"
mkiso '["./bin//first.sh"]' > "$W/par-spelled.json"
par_case 'P4 a wave sharing a path spelled differently prints no parallel suggestion' \
         0 "$W/par-spelled.json"
mkiso '["bin/*"]' > "$W/par-glob.json"
par_case 'P5 a glob overlap prints no parallel suggestion' \
         0 "$W/par-glob.json"
par_case 'P6 single-task waves print no parallel suggestion' \
         0 "$W/r59-serial.json"

# Undeclared, empty and blank write sets: disjointness nobody disclosed is never
# claimed. The zero-width space is the entry R61's declaration check also refuses.
# Each variant must still exit 0 with its waves: silence from a crash is not the
# silence this asserts.
p7=0
for w in 'del(.tasks[1].writes)' '.tasks[1].writes = []' '.tasks[1].writes = ["\u200b"]'; do
  jq "$w" "$W/r59-parallel.json" > "$W/par-undeclared.json"
  out="$("$DECOMPOSE" --order "$W/par-undeclared.json" 2>&1)"; rc=$?
  n="$(printf '%s\n' "$out" | grep -c 'could run in parallel')"
  if [ "$rc" -ne 0 ] || [ "$n" -ne 0 ] || ! printf '%s\n' "$out" | grep -q '^wave 1'; then
    p7=1
  fi
done
if [ "$p7" -eq 0 ]; then
  printf 'ok   P7 a wave with an undeclared or blank write set prints no parallel suggestion\n'; pass=$((pass+1))
else
  printf 'FAIL P7 an undeclared or blank write set was suggested, or --order lost its waves\n'; fail=$((fail+1))
fi

# A malformed entry must not cost the human the order itself.
jq '.tasks[1].writes = [3]' "$W/r59-parallel.json" > "$W/par-nonstring.json"
out="$("$DECOMPOSE" --order "$W/par-nonstring.json" 2>&1)"; rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -q '^wave 1' \
   && ! printf '%s\n' "$out" | grep -q 'could run in parallel'; then
  printf 'ok   P7b a non-string writes entry leaves the order intact\n'; pass=$((pass+1))
else
  printf 'FAIL P7b a non-string writes entry broke --order (exit=%s)\n' "$rc"; fail=$((fail+1))
fi

out="$("$DECOMPOSE" --order "$W/r59-parallel.json" 2>&1)"
if printf '%s\n' "$out" | grep -qF 'are dispatched one at a time whatever wave they sit in'; then
  printf 'ok   P8 the one-at-a-time sentence is still printed beside a suggestion\n'; pass=$((pass+1))
else
  printf 'FAIL P8 the one-at-a-time sentence is gone — the suggestion would read as concurrency\n'; fail=$((fail+1))
fi
# Placement and qualifier: after the last wave line, immediately followed by the
# qualifier, and before the FREE TO ORDER paragraph.
at_wave="$(printf '%s\n' "$out" | grep -n '^wave ' | tail -1 | cut -d: -f1)"
at_par="$(printf '%s\n' "$out" | grep -n 'could run in parallel' | head -1 | cut -d: -f1)"
at_qual="$(printf '%s\n' "$out" | grep -nxF "$QUAL" | cut -d: -f1)"
at_free="$(printf '%s\n' "$out" | grep -n 'FREE TO ORDER' | cut -d: -f1)"
if [ -n "$at_wave" ] && [ -n "$at_par" ] && [ -n "$at_qual" ] && [ -n "$at_free" ] \
   && [ "$at_wave" -lt "$at_par" ] && [ "$at_qual" -eq $((at_par + 1)) ] && [ "$at_qual" -lt "$at_free" ]; then
  printf 'ok   P9 the suggestion is followed by its not-concurrency qualifier\n'; pass=$((pass+1))
else
  printf 'FAIL P9 suggestion/qualifier missing or misplaced (wave=%s par=%s qual=%s free=%s)\n' \
    "${at_wave:-}" "${at_par:-}" "${at_qual:-}" "${at_free:-}"; fail=$((fail+1))
fi

# Captured to a file, not piped: `grep -q` exits on the first match and under
# pipefail the SIGPIPE it leaves --gate reads as a missing line.
"$DECOMPOSE" --gate "$W/r59-hub.json" > "$W/gate.out" 2>&1
if grep -qxF "t2, t3, t4 $PAR" "$W/gate.out"; then
  printf 'ok   P10 --gate carries the parallel suggestion\n'; pass=$((pass+1))
else
  printf 'FAIL P10 --gate does not carry the parallel suggestion\n'; fail=$((fail+1))
fi

step5b="$(awk '/^\*\*5b\./,/^\*\*6\./' "$RIPPER_SKILL")"
if printf '%s\n' "$step5b" | grep -q 'could run in parallel'; then
  printf 'ok   P11 step 5b tells the ripper to present the parallel suggestion\n'; pass=$((pass+1))
else
  printf 'FAIL P11 step 5b does not mention the parallel suggestion\n'; fail=$((fail+1))
fi

# A cycle: t1 and t2 depend on each other, t3 is free. --order exits 2 before any
# suggestion, so an unschedulable graph is never advertised as parallelisable.
jq '.tasks[0].depends_on = ["t2"] | .tasks[1].depends_on = ["t1"]
    | .tasks += [{"id":"t4","title":"fourth","tier":"light","difficulty":1,"risk":1,
                  "acceptance":["x"],"depends_on":[], "serves_value": null,"writes":["bin/fourth.sh"]}]' \
   "$W/r61-disjoint.json" > "$W/par-cycle.json"
out="$("$DECOMPOSE" --order "$W/par-cycle.json" 2>&1)"; rc=$?
if [ "$rc" -eq 2 ] && printf '%s\n' "$out" | grep -q '^UNSCHEDULABLE' \
   && ! printf '%s\n' "$out" | grep -q 'could run in parallel'; then
  printf 'ok   P12 a cycle prints no parallel suggestion\n'; pass=$((pass+1))
else
  printf 'FAIL P12 a cycle printed a suggestion or did not exit 2 (exit=%s)\n' "$rc"; fail=$((fail+1))
fi

# ==========================================================================
# The order choice. The split gate asks WHICH ORDER only when the waves admit more
# than one legal order — some wave of two or more tasks. When every wave holds one
# task the graph is a chain with exactly one legal order, and --order says so
# rather than leaving the gate to put a question with a single answer.
#
# A multi-task chain never reaches the gate — R59 refuses it as SEQUENCED — so at
# the gate `single` is in practice a pass-through. --order is where a multi-task
# single-order graph can be printed, and it is pinned there so the equivalence is
# held on more than one task. The fork sits in wave 2 (t1 -> {t2, t3}) so the check
# is shown to read every wave, not only the first.
# ==========================================================================
echo
echo "=== the order choice (--order / --gate) ==="
MULTI='order choice: multiple'
SINGLE='order choice: single'
oc_case() {
  # oc_case <label> <mode> <json-file> <want-prefix> <must-not-prefix>
  local label="$1" mode="$2" f="$3" want="$4" not="$5" out rc
  out="$("$DECOMPOSE" "$mode" "$f" 2>&1)"; rc=$?
  if [ "$rc" -eq 0 ] && [ "$(printf '%s\n' "$out" | grep -c "^$want")" -eq 1 ] \
     && ! printf '%s\n' "$out" | grep -q "^$not"; then
    printf 'ok   %s\n' "$label"; pass=$((pass+1))
  else
    printf 'FAIL %s (exit=%s)\n' "$label" "$rc"; fail=$((fail+1))
  fi
}
oc_case 'O1 a three-task chain has exactly one legal order' \
        --order "$W/r59-chain3.json" "$SINGLE" "$MULTI"
oc_case 'O1b a two-task chain has exactly one legal order' \
        --order "$W/r59-serial.json" "$SINGLE" "$MULTI"
jq '.tasks += [{"id":"t3","title":"admin bypass","tier":"standard","difficulty":3,"risk":1,
                "acceptance":["an admin token bypasses the limit"],"depends_on":["t1"], "serves_value": null,
                "writes":["src/admin.ts"]}]' \
   "$W/r59-serial.json" > "$W/oc-fork2.json"
oc_case 'O2 a fork in wave 2 admits more than one order' \
        --order "$W/oc-fork2.json" "$MULTI" "$SINGLE"
oc_case 'O3 --gate carries the choice on an accepted split' \
        --gate "$W/r59-hub.json" "$MULTI" "$SINGLE"
oc_case 'O4 --gate on a pass-through reports a single order' \
        --gate "$W/r59-one.json" "$SINGLE" "$MULTI"
out="$("$DECOMPOSE" --order "$W/par-cycle.json" 2>&1)"
if printf '%s\n' "$out" | grep -q '^order choice:'; then
  printf 'FAIL O5 an unschedulable graph printed an order choice\n'; fail=$((fail+1))
else
  printf 'ok   O5 an unschedulable graph prints no order choice\n'; pass=$((pass+1))
fi
# The split gate stays unconditional: the choice line removes a QUESTION, never
# the gate, and no flag answers the gate on the caller's behalf.
if grep -qE -- '^[[:space:]]*--approve\)' "$DECOMPOSE"; then
  printf 'FAIL O6 priest-decompose grew an --approve flag\n'; fail=$((fail+1))
else
  printf 'ok   O6 priest-decompose still has no --approve flag\n'; pass=$((pass+1))
fi

# Case: R61 leaves it alone for a refusal; the suggestion is a positive claim and
# must not call `BIN/FIRST.SH` and `bin/first.sh` disjoint on a case-insensitive disk.
mkiso '["BIN/FIRST.SH"]' > "$W/par-case.json"
par_case 'P13 paths differing only in case print no parallel suggestion' \
         0 "$W/par-case.json"

# A directory entry covers every path beneath it, as a git pathspec does.
jq '.tasks[0].writes = ["docs/"] | .tasks[1].writes = ["docs/USE-CASES.md"]' \
   "$W/r61-disjoint.json" > "$W/par-dir.json"
par_case 'P14 a directory entry and a file beneath it print no parallel suggestion' \
         0 "$W/par-dir.json"
# The control for P14: a sibling directory whose name merely starts the same way.
jq '.tasks[0].writes = ["docs/a.md"] | .tasks[1].writes = ["docs2/b.md"]' \
   "$W/r61-disjoint.json" > "$W/par-dir-sibling.json"
par_case 'P14b a sibling directory sharing a name prefix is still named' \
         1 "$W/par-dir-sibling.json" "t1, t2, t3 $PAR"

# Entries the comparison cannot read soundly keep the wave silent: a bracket class
# (matched literally by the glob translation) and any non-ASCII character (jq folds
# only ASCII case and cannot normalise NFC against NFD).
p15=0
for pair in '["bin/[ab].sh"]|["bin/a.sh"]' \
            '["docs/Émile.md"]|["docs/émile.md"]' \
            '["café.md"]|["café.md"]'; do
  jq --argjson a "${pair%%|*}" --argjson b "${pair#*|}" \
     '.tasks[0].writes = $a | .tasks[1].writes = $b' "$W/r61-disjoint.json" > "$W/par-unreadable.json"
  out="$("$DECOMPOSE" --order "$W/par-unreadable.json" 2>&1)"; rc=$?
  n="$(printf '%s\n' "$out" | grep -c 'could run in parallel')"
  if [ "$rc" -ne 0 ] || [ "$n" -ne 0 ]; then p15=1; fi
done
if [ "$p15" -eq 0 ]; then
  printf 'ok   P15 bracket-class and non-ASCII entries print no parallel suggestion\n'; pass=$((pass+1))
else
  printf 'FAIL P15 an entry the comparison cannot read soundly was announced as disjoint\n'; fail=$((fail+1))
fi

# A jq failure part-way through the stream: wave 1 (t1, t4) is disjoint and would
# print a suggestion before wave 2's non-string id breaks the join. Nothing from
# the partial stream may reach the screen, and the order itself must survive.
jq '.tasks[1].depends_on = ["t1"] | .tasks[2].depends_on = ["t1"] | .tasks[2].id = {"x": 1}
    | .tasks += [{"id":"t4","title":"fourth","tier":"light","difficulty":1,"risk":1,
                  "acceptance":["x"],"depends_on":[], "serves_value": null,"writes":["bin/fourth.sh"]}]' \
   "$W/r61-disjoint.json" > "$W/par-midstream.json"
# The control: the same graph with a string id does print wave 1's suggestion, so
# P16's silence comes from the failure path.
jq '.tasks[2].id = "t3"' "$W/par-midstream.json" > "$W/par-midstream-ok.json"
par_case 'P16b the same graph with string ids names both waves' \
         2 "$W/par-midstream-ok.json" "t1, t4 $PAR"
out="$("$DECOMPOSE" --order "$W/par-midstream.json" 2>&1)"; rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -q '^wave 1' \
   && printf '%s\n' "$out" | grep -q 'No parallel suggestion: the check itself failed to run' \
   && ! printf '%s\n' "$out" | grep -q 'could run in parallel'; then
  printf 'ok   P16 a mid-stream check failure shows no partial suggestion and keeps the order\n'; pass=$((pass+1))
else
  printf 'FAIL P16 a mid-stream check failure leaked a suggestion or lost the order (exit=%s)\n' "$rc"; fail=$((fail+1))
fi

# An entry that normalises to the repository root (or above it) covers every path
# but is a prefix of none, so the directory test cannot see the overlap: the wave
# stays silent. The control keeps a `..` that stays inside the tree comparable.
p17=0
for w in '["bin/.."]' '["."]' '["bin/../.."]'; do
  jq --argjson a "$w" '.tasks[0].writes = $a | .tasks[1].writes = ["docs/a.md"]' \
     "$W/r61-disjoint.json" > "$W/par-root.json"
  out="$("$DECOMPOSE" --order "$W/par-root.json" 2>&1)"; rc=$?
  n="$(printf '%s\n' "$out" | grep -c 'could run in parallel')"
  if [ "$rc" -ne 0 ] || [ "$n" -ne 0 ]; then p17=1; fi
done
if [ "$p17" -eq 0 ]; then
  printf 'ok   P17 an entry normalising to the repository root prints no parallel suggestion\n'; pass=$((pass+1))
else
  printf 'FAIL P17 an entry normalising to the repository root was announced as disjoint\n'; fail=$((fail+1))
fi
jq '.tasks[0].writes = ["lib/x/../y.sh"] | .tasks[1].writes = ["docs/a.md"]' \
   "$W/r61-disjoint.json" > "$W/par-root-inside.json"
par_case 'P17b a .. that stays inside the tree is still compared and named' \
         1 "$W/par-root-inside.json" "t1, t2, t3 $PAR"

# A glob is never compared at all: each entry's text is tested only against the
# other's pattern, so globs whose matches overlap (bin/ab matches both bin/a* and
# bin/*b) would read as disjoint, and so would a glob against a directory holding
# its matches (*.sh matches lib/x.sh, not the text lib/). Any pair with a glob in
# it keeps its wave silent.
p18=0
while IFS='|' read -r ga gb; do
  jq --arg a "$ga" --arg b "$gb" '.tasks[0].writes = [$a] | .tasks[1].writes = [$b]' \
     "$W/r61-disjoint.json" > "$W/par-globs.json"
  out="$("$DECOMPOSE" --order "$W/par-globs.json" 2>&1)"; rc=$?
  n="$(printf '%s\n' "$out" | grep -c 'could run in parallel')"
  if [ "$rc" -ne 0 ] || [ "$n" -ne 0 ] || ! printf '%s\n' "$out" | grep -q '^wave 1'; then p18=1; fi
done <<'PAIRS'
tests/priest-*|tests/*.test.sh
bin/a*|bin/*b
bin/?x|bin/y?
*.sh|lib/
bin/*/x.sh|bin/a
PAIRS
if [ "$p18" -eq 0 ]; then
  printf 'ok   P18 a pair with a glob entry prints no parallel suggestion\n'; pass=$((pass+1))
else
  printf 'FAIL P18 a pair with a glob entry was announced as disjoint\n'; fail=$((fail+1))
fi
# P18b: a single glob keeps the wave silent even against a literal it cannot
# match, because whether it can is exactly what is not attempted.
jq '.tasks[0].writes = ["bin/a*"] | .tasks[1].writes = ["docs/a.md"]' \
   "$W/r61-disjoint.json" > "$W/par-one-glob.json"
par_case 'P18b a single glob against a disjoint literal prints no parallel suggestion' \
         0 "$W/par-one-glob.json"
# The control for P18/P18b: the same pair spelled as literals is still named, so
# the silence above comes from the glob and not from the fixture.
jq '.tasks[0].writes = ["bin/ab"] | .tasks[1].writes = ["docs/a.md"]' \
   "$W/r61-disjoint.json" > "$W/par-no-glob.json"
par_case 'P18c the same pair without a glob is still compared and named' \
         1 "$W/par-no-glob.json" "t1, t2, t3 $PAR"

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
# The protocol as ONE text: SKILL.md plus the references it sends the reader to.
# This file asserts what the protocol says, not which file says it — see
# tests/lib/priest-spec.sh.
. "$ROOT/tests/lib/priest-spec.sh"
PRIEST_SKILL="$W/priest-spec.md"; priest_spec "$ROOT" > "$PRIEST_SKILL"
check_contains "$PRIEST_SKILL" 'R58' 'the split gate cites R58'
check_contains "$PRIEST_SKILL" 'verbatim' 'the handover says the criteria go over verbatim'
check_contains "$PRIEST_SKILL" 'never.*drop or weaken' 'a run may add criteria and never weaken one'
# The plugin's own half. It must honour supplied criteria WITHOUT requiring a
# dispatcher — a human typing /priest-crusher may supply them too (AP3).
P1="$ROOT/plugins/priest-crusher/skills/priest-crusher/references/phase-1-preamble.md"
check_contains "$P1" 'SUPPLIED acceptance criteria' 'priest-crusher Phase 1 handles supplied criteria'
check_contains "$P1" 'word for word' 'priest-crusher Phase 1 adopts them verbatim'
if grep -q 'a human who wrote them out when they typed' "$P1"; then
  printf 'ok   the supplied-AC rule does not require a dispatched run (AP3)\n'; pass=$((pass+1))
else
  printf 'FAIL the supplied-AC rule reads as dispatcher-only, which AP3 forbids\n'; fail=$((fail+1))
fi
# Step 6 says where the run records the criteria it ADDS, so the split gate's
# approver can find what grew beyond the words they approved.
awk '/^6\. On approval/{f=1} /^7\. /{f=0} f' "$ROOT/skills/priest/references/stage-ripper.md" > "$W/ripper-step6.md"
check_contains "$W/ripper-step6.md" 'state.acceptance.amendment.added' 'stage-ripper step 6 names where the amendment is recorded'
check_contains "$W/ripper-step6.md" 'Acceptance source: <path>' 'stage-ripper step 6 names the acceptance source file'

echo
echo "=== V6 — the architect half: reports, never routes ==="
#
# The two constraints VISION V6 settled before anyone had to decide them under
# pressure, and they pull in opposite directions, which is why both need holding:
#
#   1. It REPORTS and never ROUTES. `priest-ripper` has n=0 labelled decompositions, so
#      its design reading has earned no deciding power. A `contradicts` must
#      reach the human at the gate WITHOUT changing an exit code — the gate is
#      already unconditional, so there is nothing for it to tighten.
#   2. A verdict nobody can check is still refused. R25: quote the invariant or
#      do not raise the finding. That is a SHAPE rule, not a routing one, and the
#      distinction is the whole design of the block under test.
#
# If constraint 1 were dropped, priest-ripper would gain a power CLAUDE.md gates on
# measurement it does not have. If constraint 2 were dropped, "contradicts" would
# become a free-form objection, which is architectural taste — the miscalibrated
# signal DESIGN §3 refuses to route on.

mkdesign() {
  # mkdesign <verdict> <invariant_files-json> <findings-json>
  jq -n --arg v "$1" --argjson files "$2" --argjson find "$3" '
    { schema_version: 1, task: "the ask, verbatim",
      produced_at: "2026-09-01T00:00:00Z", sensitivity: "local-only",
      assessment: { verdict: "already-standard-size",
                    reason: "one verification boundary",
                    merged_max_dr: 4, signals: ["1 boundary"] },
      design: { verdict: $v, invariant_files: $files, findings: $find },
      tasks: [ { id: "t1", title: "the only task", tier: "standard",
                 difficulty: 4, risk: 2, acceptance: ["the limiter rejects the 11th call"],
                 depends_on: [], serves_value: null, writes: ["src/only.ts"] } ],
      rejected: [], coverage: { claim: "complete", unaddressed: [] }, fog: [] }'
}

QUOTED='[{"file":"CLAUDE.md","quote":"Never edit a run STATE.json from outside the run","violated_by":"t1 draws its boundary through another run state","task_ids":["t1"]}]'

design_case() {
  # design_case <desc> <expect-rc> <grep-pattern> <verdict> <files> <findings>
  local desc="$1" want="$2" pat="$3" out rc f
  f="$(mktemp)"; mkdesign "$4" "$5" "$6" > "$f"
  out="$("$DECOMPOSE" --check "$f" 2>&1)"; rc=$?
  rm -f "$f"
  if [ "$rc" -eq "$want" ] && printf '%s' "$out" | grep -q "$pat"; then
    printf 'ok   %s\n' "$desc"; pass=$((pass+1))
  else
    printf 'FAIL %s (exit=%s, wanted %s)\n' "$desc" "$rc" "$want"; fail=$((fail+1))
  fi
}

# --- constraint 1: no verdict moves the exit code -------------------------
design_case "V6: conforms is accepted and reported" \
  0 "design: the split conforms" conforms '["CLAUDE.md"]' '[]'

design_case "V6: a quoted contradicts is REPORTED and does NOT refuse" \
  0 "CONTRADICTS" contradicts '["CLAUDE.md"]' "$QUOTED"

design_case "V6: the contradiction says so is not a refusal, in the report itself" \
  0 "reports, never routes" contradicts '["CLAUDE.md"]' "$QUOTED"

design_case "V6: the quoted invariant reaches the report verbatim" \
  0 "Never edit a run STATE.json from outside the run" contradicts '["CLAUDE.md"]' "$QUOTED"

# R26 + R3 together: not-assessable changes no routing, AND must not read clean.
design_case "R26: not-assessable is accepted" \
  0 "design: not-assessable" not-assessable '[]' '[]'

design_case "R3: not-assessable is not a clean bill of health" \
  0 "not evidence of conformance" not-assessable '[]' '[]'

# --- constraint 2: a verdict nobody can check is refused ------------------
design_case "R25: contradicts with an empty findings[] is refused" \
  2 "empty findings" contradicts '["CLAUDE.md"]' '[]'

design_case "R25 is per finding: a blank quote is refused" \
  2 "R25 applies per finding" contradicts '["CLAUDE.md"]' \
  '[{"file":"CLAUDE.md","quote":"   ","violated_by":"something"}]'

design_case "R25 is per finding: a missing violated_by is refused" \
  2 "R25 applies per finding" contradicts '["CLAUDE.md"]' \
  '[{"file":"CLAUDE.md","quote":"a real invariant","violated_by":""}]'

# The file list and the verdict are one reading, and must agree both ways.
design_case "not-assessable that names files is refused" \
  2 "not a reader who read some" not-assessable '["CLAUDE.md"]' '[]'

design_case "conforms over an empty file list is refused" \
  2 "claim about nothing" conforms '[]' '[]'

design_case "a finding beside a non-contradicts verdict is refused" \
  2 "verdict that says there is none" conforms '["CLAUDE.md"]' "$QUOTED"

design_case "an unknown verdict is refused" \
  2 "not one of conforms" probably-fine '["CLAUDE.md"]' '[]'

# --- the field is required, so absent and not-assessable stay distinct ----
_f="$(mktemp)"; mkdesign not-assessable '[]' '[]' | jq 'del(.design)' > "$_f"
_out="$("$DECOMPOSE" --check "$_f" 2>&1)"; _rc=$?
rm -f "$_f"
case "$_rc:$_out" in
  2:*"missing required field: design"*)
    ok_msg="R3: an absent design node is refused, so it cannot read as not-assessable"
    printf 'ok   %s\n' "$ok_msg"; pass=$((pass+1)) ;;
  *)
    printf 'FAIL an absent design node was not refused (exit=%s) — absent and not-assessable would be the same artifact\n' "$_rc"
    fail=$((fail+1)) ;;
esac

# And the skill must no longer describe the role as unbuilt, or a reader follows
# the document instead of the code.
if grep -q 'The second half of the role is not built' "$ROOT/skills/priest-ripper/SKILL.md" 2>/dev/null; then
  printf 'FAIL skills/priest-ripper/SKILL.md still says the architect role is unbuilt\n'; fail=$((fail+1))
else
  printf 'ok   the skill no longer describes the architect role as unbuilt\n'; pass=$((pass+1))
fi

# --- the value mapping --------------------------------------------------------
# Every child says which part of the recorded value it serves, or null. A shape
# error refuses; an unmapped child is only named, so the exit code never moves.
# mkval <value-json-or-empty> <t1-serves_value-json> <t2-serves_value-json>
mkval() {
  mkdec standard 4 2 '["the endpoint returns 200 for a valid token"]' \
    | jq --argjson a "$2" --argjson b "$3" --arg v "$1" '
        .tasks[0].serves_value = $a | .tasks[1].serves_value = $b
        | if $v == "" then . else .value = ($v | fromjson) end'
}
HUMAN_VALUE='{"basis":"human","statement":"admins stop getting throttled"}'

value_case() {
  # value_case <desc> <expect-rc> <must-match> <must-not-match-or-empty> <json-file>
  local desc="$1" want="$2" pat="$3" nopat="$4" f="$5" out rc
  out="$("$DECOMPOSE" --check "$f" 2>&1)"; rc=$?
  if [ "$rc" -eq "$want" ] && printf '%s' "$out" | grep -qE -- "$pat" \
     && { [ -z "$nopat" ] || ! printf '%s' "$out" | grep -qE -- "$nopat"; }; then
    printf 'ok   %s\n' "$desc"; pass=$((pass+1))
  else
    printf 'FAIL %s (exit=%s, wanted %s)\n%s\n' "$desc" "$rc" "$want" "$out"; fail=$((fail+1))
  fi
}

mkval "$HUMAN_VALUE" '"the bypass"' '"the counter"' > "$W/val-mapped.json"
value_case 'value: every child mapped' 0 'ok +value: every child maps' 'serving no part' "$W/val-mapped.json"

mkval "$HUMAN_VALUE" null null > "$W/val-unmapped.json"
value_case 'value: unmapped children are named, exit 0' 0 'note +value: .*serving no part.*: t1, t2' '' "$W/val-unmapped.json"

mkval '' null null > "$W/val-none.json"
value_case 'value: no value recorded names no child' 0 'note +value: no value recorded' 'serving no part|every child maps' "$W/val-none.json"

mkval '{"basis":"nobody-asked"}' null '"x"' > "$W/val-nobody.json"
value_case 'value: nobody-asked is treated as no value recorded' 0 'no value recorded' 'serving no part' "$W/val-nobody.json"

mkval "$HUMAN_VALUE" null null | jq 'del(.tasks[1].serves_value)' > "$W/val-missing.json"
value_case 'value: a task with no serves_value is refused' 2 'INVALID task\(s\) with no serves_value field: t2' '' "$W/val-missing.json"

mkval "$HUMAN_VALUE" '"   "' null > "$W/val-blank.json"
value_case 'value: a blank serves_value is refused' 2 'INVALID .*neither null nor a non-blank string: t1' '' "$W/val-blank.json"

mkval "$HUMAN_VALUE" 3 null > "$W/val-type.json"
value_case 'value: a non-string serves_value is refused' 2 'neither null nor a non-blank string: t1' '' "$W/val-type.json"

mkval '{"basis":"maybe"}' null null > "$W/val-basis.json"
value_case 'value: an unknown value.basis is refused' 2 'value.basis is not one of' '' "$W/val-basis.json"

mkval '{"basis":"human","statement":" "}' null null > "$W/val-nostmt.json"
value_case 'value: a human value with a blank statement is refused' 2 "basis is 'human' but value.statement" '' "$W/val-nostmt.json"

mkval '{"basis":"nobody-asked","statement":"s"}' null null > "$W/val-stray.json"
value_case 'value: a statement under nobody-asked is refused' 2 "nobody-asked' but a statement" '' "$W/val-stray.json"

echo
printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
