#!/usr/bin/env bash
# schema-binding.test.sh — the three schemas nothing used to open.
#
# Finding 6 of the file-necessity audit: `context-bundle`, `final-review` and
# `report` each described an artifact and were opened by no test, so a writer
# could drift from the shape its schema declares with nothing noticing. Two of
# the three validators restated the required-field list in bash beside a `SCHEMA`
# variable they never read — and bin/priest-report carried a comment claiming
# "tests/report.test.sh binds the two" when that test never opened the schema.
#
# What this suite asserts, mechanically rather than by rereading the list:
#   1. each validator READS its schema — drop a required field from the schema
#      and the validator's refusal set moves with it;
#   2. every field the schema marks required is actually refused when absent;
#   3. final-review, which has no --validate, emits every required field and
#      only in-vocabulary verdicts.
#
# Usage: bash tests/schema-binding.test.sh

set -uo pipefail

export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"
# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
pass=0; fail=0

ok()   { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad()  { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }
check(){ if [ "$2" = "$3" ]; then ok "$1 ($3)"; else bad "$1 — want '$3', got '$2'"; fi; }

command -v jq >/dev/null 2>&1 || { echo "SKIP: jq not installed"; exit 77; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

# --- every schema is loadable and declares what it requires ----------------
for s in context-bundle final-review report run-state; do
  f="$REPO/lib/schema/$s.schema.json"
  check "$s.schema.json is valid JSON" "$(jq -e . "$f" >/dev/null 2>&1 && echo yes)" "yes"
  n="$(jq -r '(.required // []) | length' "$f")"
  check "$s.schema.json declares required fields" "$([ "$n" -gt 0 ] && echo yes)" "yes"
done

# --- a valid bundle, then one dropped field at a time ----------------------
cat > "$TMP/bundle.json" <<'JSON'
{
  "schema_version": 1,
  "profile": "test-profile",
  "task": "a task",
  "gathered_at": "2026-08-28T00:00:00Z",
  "sensitivity": "local-only",
  "sources": [{"id": "s1", "kind": "git", "status": "ok"}],
  "findings": [{"id": "f1", "source_id": "s1", "provenance": "git log", "text": "a finding"}],
  "gaps": []
}
JSON
out="$("$REPO/bin/priest-context" --validate "$TMP/bundle.json" 2>&1)"
check "the reference bundle validates" "$(printf '%s' "$out" | grep -c INVALID)" "0"

for req in $(jq -r '.required[]' "$REPO/lib/schema/context-bundle.schema.json"); do
  jq "del(.\"$req\")" "$TMP/bundle.json" > "$TMP/less.json"
  out="$("$REPO/bin/priest-context" --validate "$TMP/less.json" 2>&1)"
  case "$out" in
    *"missing required field: $req"*) ok "context-bundle refuses a bundle missing $req" ;;
    *) bad "context-bundle accepted a bundle missing $req" ;;
  esac
done

# The binding itself: a field the SCHEMA adds must become a refusal with no edit
# to the command. If the list were still hardcoded in bash this would pass a
# bundle that the schema calls incomplete.
jq '.required += ["invented_by_the_test"]' "$REPO/lib/schema/context-bundle.schema.json" > "$TMP/ctx.schema.json"
sed "s#SCHEMA=\"\$HERE/../lib/schema/context-bundle.schema.json\"#SCHEMA=\"$TMP/ctx.schema.json\"#" \
  "$REPO/bin/priest-context" > "$TMP/ctx-patched"
out="$(bash "$TMP/ctx-patched" --validate "$TMP/bundle.json" 2>&1)"
case "$out" in
  *"missing required field: invented_by_the_test"*) ok "context-bundle reads its required list FROM the schema" ;;
  *) bad "context-bundle did not follow the schema's required list: $out" ;;
esac

# --- the report artifact ---------------------------------------------------
cat > "$TMP/report.json" <<'JSON'
{
  "schema": 1,
  "at": "2026-08-28T00:00:00Z",
  "repo": "/tmp/repo",
  "run": "a-branch",
  "adapter": "crusher",
  "sensitivity": "local-only",
  "detector": {"sources": {}},
  "issues": [],
  "gaps": ["nothing was extracted from this fixture"]
}
JSON
out="$("$REPO/bin/priest-report" --validate "$TMP/report.json" 2>&1)"
check "the reference report validates" "$(printf '%s' "$out" | grep -c INVALID)" "0"

for req in $(jq -r '.required[]' "$REPO/lib/schema/report.schema.json"); do
  jq "del(.\"$req\")" "$TMP/report.json" > "$TMP/less.json"
  out="$("$REPO/bin/priest-report" --validate "$TMP/less.json" 2>&1)"
  case "$out" in
    *"missing required field: $req"*) ok "report refuses an artifact missing $req" ;;
    *) bad "report accepted an artifact missing $req" ;;
  esac
done

jq '.required += ["invented_by_the_test"]' "$REPO/lib/schema/report.schema.json" > "$TMP/rep.schema.json"
sed "s#SCHEMA=\"\$HERE/../lib/schema/report.schema.json\"#SCHEMA=\"$TMP/rep.schema.json\"#" \
  "$REPO/bin/priest-report" > "$TMP/rep-patched"
out="$(bash "$TMP/rep-patched" --validate "$TMP/report.json" 2>&1)"
case "$out" in
  *"missing required field: invented_by_the_test"*) ok "report reads its required list FROM the schema" ;;
  *) bad "report did not follow the schema's required list: $out" ;;
esac

# --- the run-state shape ---------------------------------------------------
# Same binding as the two above, over a schema whose required lists are NESTED:
# what a run gets wrong is not a missing top-level key but a missing field inside
# a rounds[] or passes[] entry (docs/RUN-REVIEW.md finding 2). So the patch below
# targets `rounds.items.required` rather than the top-level list — if the entry
# check were a hardcoded list in bash, this would pass a state the schema calls
# incomplete, which is exactly the drift this suite exists to catch.
cat > "$TMP/state.json" <<'JSON'
{
  "phase": "done",
  "estimate": { "duration_min": null, "tokens_output": null, "basis": null, "at": null },
  "actuals": {
    "duration_min": null, "tokens_total": null,
    "tokens_breakdown": { "input": null, "output": null, "cache_read": null, "cache_creation": null },
    "model": null, "at": null
  },
  "history": [ { "phase": "done", "at": "2026-09-04T18:14:43Z" } ],
  "gates": {
    "code_review": { "rounds": [ { "n": 1, "blockers": 0, "required": 0, "reopened": 0, "at": "2026-09-04T17:23:12Z" } ] },
    "gate_b": { "passes": [ { "n": 1, "scope": "main", "blockers": 0, "required": 0, "reopened": 0, "self_inflicted": false, "at": "2026-09-04T17:42:58Z" } ] }
  }
}
JSON
out="$("$REPO/bin/priest-run-state" --validate "$TMP/state.json" 2>&1)"
check "the reference run state validates" "$(printf '%s' "$out" | grep -c INVALID)" "0"

for req in $(jq -r '.required[]' "$REPO/lib/schema/run-state.schema.json"); do
  jq "del(.\"$req\")" "$TMP/state.json" > "$TMP/less.json"
  out="$("$REPO/bin/priest-run-state" --validate "$TMP/less.json" 2>&1)"
  case "$out" in
    *"missing required field: $req"*) ok "run-state refuses a state missing $req" ;;
    *) bad "run-state accepted a state missing $req" ;;
  esac
done

# Each nested required list, dropped one field at a time from the ENTRY.
# `history` is in this list because leaving it out left a hole: with only rounds and
# passes covered, `history.items.required` could be emptied in the schema and nothing
# would fail — check_entries returns silently on an empty required list, so the
# binding would have been asserted for two of the three arrays and assumed for the
# third.
for path in 'gates.code_review.rounds' 'gates.gate_b.passes' 'history'; do
  case "$path" in
    gates.code_review.rounds) sp='.properties.gates.properties.code_review.properties.rounds.items.required[]' ;;
    gates.gate_b.passes)      sp='.properties.gates.properties.gate_b.properties.passes.items.required[]' ;;
    history)                  sp='.properties.history.items.required[]' ;;
  esac
  for req in $(jq -r "$sp" "$REPO/lib/schema/run-state.schema.json"); do
    jq "del(.$path[0].\"$req\")" "$TMP/state.json" > "$TMP/less.json"
    out="$("$REPO/bin/priest-run-state" --validate "$TMP/less.json" 2>&1)"
    case "$out" in
      *"$path[] entry 1 of 1 is missing"*"$req"*) ok "run-state refuses a $path[] entry missing $req" ;;
      *) bad "run-state accepted a $path[] entry missing $req" ;;
    esac
  done
done

# The binding proper, at the level that matters here: add a required field to the
# ENTRY schema and the refusal must appear with no edit to the command.
jq '.properties.gates.properties.code_review.properties.rounds.items.required += ["invented_by_the_test"]' \
  "$REPO/lib/schema/run-state.schema.json" > "$TMP/rs.schema.json"
sed "s#SCHEMA=\"\$HERE/../lib/schema/run-state.schema.json\"#SCHEMA=\"$TMP/rs.schema.json\"#" \
  "$REPO/bin/priest-run-state" > "$TMP/rs-patched"
out="$(bash "$TMP/rs-patched" --validate "$TMP/state.json" 2>&1)"
case "$out" in
  *"invented_by_the_test"*) ok "run-state reads its required list FROM the schema" ;;
  *) bad "run-state did not follow the schema's required list: $out" ;;
esac

# The TYPE half of the same binding, which the required half does not cover. run-state
# is the only validator here that enforces a declared `type`, and without this the
# type check would be pinned by fixtures that encode the CURRENT types — proving the
# command and the schema agree today, not that one follows the other. Narrow a type in
# the schema and the refusal must appear with no edit to the command.
jq '.properties.gates.properties.code_review.properties.rounds.items.properties.blockers.type = "string"' \
  "$REPO/lib/schema/run-state.schema.json" > "$TMP/rs-type.schema.json"
sed "s#SCHEMA=\"\$HERE/../lib/schema/run-state.schema.json\"#SCHEMA=\"$TMP/rs-type.schema.json\"#" \
  "$REPO/bin/priest-run-state" > "$TMP/rs-type-patched"
out="$(bash "$TMP/rs-type-patched" --validate "$TMP/state.json" 2>&1)"
case "$out" in
  *"wrong type for"*blockers*) ok "run-state reads declared TYPES from the schema too" ;;
  *) bad "run-state did not follow the schema's declared type: $out" ;;
esac
# …and the other direction, so this cannot pass by refusing everything: widening a
# type to admit what the state carries must make the refusal go away.
jq '.properties.gates.properties.code_review.properties.rounds.items.properties.blockers.type = ["number","string"]' \
  "$REPO/lib/schema/run-state.schema.json" > "$TMP/rs-wide.schema.json"
sed "s#SCHEMA=\"\$HERE/../lib/schema/run-state.schema.json\"#SCHEMA=\"$TMP/rs-wide.schema.json\"#" \
  "$REPO/bin/priest-run-state" > "$TMP/rs-wide-patched"
out="$(bash "$TMP/rs-wide-patched" --validate "$TMP/state.json" 2>&1)"
check "…and a widened type stops refusing" "$(printf '%s' "$out" | grep -c INVALID)" "0"

# --- final-review: no --validate, so bind the WRITER to the schema ---------
# --dry-run prints the row it would append and writes nothing, which is the only
# place the emitted shape can be compared against the schema without a store.
row="$("$REPO/bin/priest-final-review" --repo "$REPO" --run test-branch \
        --verdict delivers --note 'a note' --dry-run 2>/dev/null | head -1)"
check "final-review --dry-run emits JSON" "$(printf '%s' "$row" | jq -e . >/dev/null 2>&1 && echo yes)" "yes"

for req in $(jq -r '.required[]' "$REPO/lib/schema/final-review.schema.json"); do
  if printf '%s' "$row" | jq -e "has(\"$req\")" >/dev/null 2>&1; then
    ok "final-review's row carries the required field $req"
  else
    bad "final-review's row is missing the required field $req"
  fi
done

# The closed vocabulary is the reason this store exists at all — an
# out-of-vocabulary verdict is refused rather than stored.
for v in $(jq -r '.properties.verdict.enum[]' "$REPO/lib/schema/final-review.schema.json"); do
  "$REPO/bin/priest-final-review" --repo "$REPO" --run b --verdict "$v" --dry-run >/dev/null 2>&1 \
    && ok "final-review accepts the in-vocabulary verdict '$v'" \
    || bad "final-review refused the schema's own verdict '$v'"
done
"$REPO/bin/priest-final-review" --repo "$REPO" --run b --verdict looks-fine --dry-run >/dev/null 2>&1 \
  && bad "final-review stored an out-of-vocabulary verdict" \
  || ok "final-review refuses an out-of-vocabulary verdict"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
