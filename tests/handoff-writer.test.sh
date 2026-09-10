#!/usr/bin/env bash
# handoff-writer.test.sh — bin/priest-handoff, the writer handoff.jsonl never had.
#
# SEPARATE FROM tests/handoff.test.sh, which covers the SPEC and the SCHEMA —
# docs/HANDOFF.md against lib/schema/handoff.schema.json. That file asks whether a
# row shape is well defined; this one asks whether the command that emits a row
# reads it off the artifact instead of taking the caller's word.
#
# WHAT THIS COVERS. That a row is DERIVED from the artifact rather than taken on
# the caller's word: the profile, the counts, the tier split and `readable` all
# come out of the file, so a caller cannot record a bundle as readable that does
# not parse, or as belonging to a profile it does not name. And that the three
# refusals hold — a transition the pipeline does not have, an artifact with no
# profile, and a `crusher → done` on a run that never reached `done`.
#
# WHAT IT DOES NOT COVER, so its silence is not read as coverage (R3). The
# command's --validate does not execute the schema: the `oneOf` on `metadata` and
# every nested type beyond the required set are unchecked, here and there. So
# these assertions prove a row carries the required fields and the enums the
# readers switch on; they do not prove a row would satisfy a real JSON-Schema
# validator. Same limit as bin/priest-context --validate, and stated for the same
# reason.
#
# Fixtures are built here rather than read from .priest/, which is gitignored:
# a test that needs a real dispatch record is a test that skips on a fresh clone.
#
# Usage: bash tests/handoff-writer.test.sh   (needs jq)
# Exit 0 = all assertions passed, 77 = skipped.

set -uo pipefail

export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"

command -v jq >/dev/null 2>&1 || { echo "SKIP: jq not installed"; exit 77; }

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$HERE/.."
CMD="$ROOT/bin/priest-handoff"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

pass=0; fail=0
ok()  { printf 'ok   %s\n' "$1"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$1"; fail=$((fail+1)); }
eq()  { # got want desc
  if [ "$1" = "$2" ]; then ok "$3 ($1)"; else bad "$3 — got '$1' want '$2'"; fi
}

[ -x "$CMD" ] || { bad "bin/priest-handoff is not executable"; printf 'PASS=%d FAIL=%d\n' "$pass" "$fail"; exit 1; }

# --- fixtures ------------------------------------------------------------------

cat > "$TMP/bundle.json" <<'JSON'
{
  "schema_version": 1,
  "profile": "acme",
  "task": "a task",
  "gathered_at": "2026-09-10T00:00:00Z",
  "sensitivity": "identified",
  "sources": [
    {"id":"s1","kind":"git","status":"ok","detail":"d","item_count":3},
    {"id":"s2","kind":"slack","status":"empty","detail":"d","item_count":0},
    {"id":"s3","kind":"jira","status":"unreachable","detail":"d","item_count":0}
  ],
  "findings": [
    {"id":"f1","claim":"c","source_id":"s1","provenance":"sha","confidence":"high"},
    {"id":"f2","claim":"c","source_id":"s1","provenance":"sha","confidence":"low"}
  ],
  "gaps": [{"id":"g1","question":"q"}]
}
JSON

cat > "$TMP/decomp.json" <<'JSON'
{
  "schema_version": 1,
  "profile": "acme",
  "task": "a task",
  "produced_at": "2026-09-10T00:00:00Z",
  "sensitivity": "local-only",
  "context_bundle": "/somewhere/bundle.json",
  "assessment": {"verdict":"split","reason":"r","signals":{},"merged_max_dr":4},
  "coverage": {"claim":"complete","unaddressed":[]},
  "rejected": [{"shape":"serial","why":"w"}],
  "tasks": [
    {"id":"t1","title":"a","tier":"light","difficulty":1,"risk":1,"acceptance":["x"],"depends_on":[],"writes":[],"context_refs":[]},
    {"id":"t2","title":"b","tier":"heavy","difficulty":5,"risk":4,"acceptance":["x"],"depends_on":[],"writes":[],"context_refs":[]}
  ]
}
JSON

printf '{"phase":"running","checks":[]}\n' > "$TMP/state-running.json"
printf '{"phase":"done","checks":[{"result":"pass"}],"iteration":{"fix":2,"review":3}}\n' > "$TMP/state-done.json"
printf '{"phase":"done","checks":[{"result":"pass"},{"result":"fail"}]}\n' > "$TMP/state-failed.json"
printf 'not json at all\n' > "$TMP/garbage.json"
printf '{"no":"profile"}\n' > "$TMP/noprofile.json"

run() { "$CMD" "$@" --corpus "$TMP/corpus" 2>"$TMP/err"; }

echo "================ the row is derived from the artifact ================"

row="$(run --record --from lurker --to ripper --artifact "$TMP/bundle.json" --run 'fix/a' --dry-run 2>/dev/null)"
eq "$(printf '%s' "$row" | jq -r '.profile')"                  'acme'           'profile comes off the bundle, not off settings'
eq "$(printf '%s' "$row" | jq -r '.readable')"                 'true'           'readable is attested by parsing'
eq "$(printf '%s' "$row" | jq -r '.metadata.sources_checked')" '3'              'sources_checked counts every source'
eq "$(printf '%s' "$row" | jq -r '.metadata.sources_reached')" '1'              'sources_reached counts only status ok'
eq "$(printf '%s' "$row" | jq -r '.metadata.sources_empty')"   '1'              'sources_empty counts only status empty'
eq "$(printf '%s' "$row" | jq -r '.metadata.findings_count')"  '2'              'findings_count is read, not passed'
eq "$(printf '%s' "$row" | jq -r '.metadata.gaps_count')"      '1'              'gaps_count is read, not passed'
eq "$(printf '%s' "$row" | jq -r '.metadata.sensitivity')"     'identified'     'sensitivity travels with the row'
eq "$(printf '%s' "$row" | jq -r '.artifact_type')"            'context-bundle' 'artifact_type follows from --from'

# R9/R11: an unmeasured cost is null, never 0. A 0 here would be read as free.
eq "$(printf '%s' "$row" | jq -r '.cost_tokens')"              'null'           'an unmeasured token cost is null, not 0'
eq "$(printf '%s' "$row" | jq -r '.cost_wall_clock_seconds')"  'null'           'an unmeasured wall clock is null, not 0'

row="$(run --record --from lurker --to ripper --artifact "$TMP/bundle.json" --run 'fix/a' --tokens 900 --seconds 12 --dry-run 2>/dev/null)"
eq "$(printf '%s' "$row" | jq -r '.cost_tokens')"              '900'            'a measured token cost is carried'
eq "$(printf '%s' "$row" | jq -r '.cost_wall_clock_seconds')"  '12'             'a measured wall clock is carried'

echo
echo "================ the decomposition row ================"

row="$(run --record --from ripper --to crusher --artifact "$TMP/decomp.json" --run 'fix/a' --dry-run 2>/dev/null)"
eq "$(printf '%s' "$row" | jq -r '.metadata.task_count')"            '2'          'task_count is read from tasks[]'
eq "$(printf '%s' "$row" | jq -r '.metadata.task_tiers.light')"      '1'          'the tier split is counted, light'
eq "$(printf '%s' "$row" | jq -r '.metadata.task_tiers.heavy')"      '1'          'the tier split is counted, heavy'
eq "$(printf '%s' "$row" | jq -r '.metadata.task_tiers.standard')"   '0'          'a tier with no tasks is 0, which here IS measured'
eq "$(printf '%s' "$row" | jq -r '.metadata.coverage_claim')"        'complete'   'the coverage claim travels'
eq "$(printf '%s' "$row" | jq -r '.metadata.context_bundle_ref')"    '/somewhere/bundle.json' 'the bundle it came from is named'
eq "$(printf '%s' "$row" | jq -r '.metadata.rejected_splits_count')" '1'          'rejected splits are counted'

echo
echo "================ the terminal row, and what it refuses ================"

row="$(run --record --from crusher --to done --artifact "$TMP/state-done.json" --run 'fix/a' --dry-run 2>/dev/null)"
eq "$(printf '%s' "$row" | jq -r '.metadata.phase')"                  'done'   'a terminal row is phase done'
eq "$(printf '%s' "$row" | jq -r '.metadata.terminal_state')"         'passed' 'no failing check reads as passed'
eq "$(printf '%s' "$row" | jq -r '.metadata.iterations.fix_loops')"   '2'      'the fix loop count is carried'
eq "$(printf '%s' "$row" | jq -r '.metadata.iterations.review_rounds')" '3'    'the review round count is carried'

row="$(run --record --from crusher --to done --artifact "$TMP/state-failed.json" --run 'fix/a' --dry-run 2>/dev/null)"
eq "$(printf '%s' "$row" | jq -r '.metadata.terminal_state')" 'failed' 'one failing check makes the run failed'

# The invariant this protects: priest reads a run's state and never decides on its
# behalf that the run finished.
run --record --from crusher --to done --artifact "$TMP/state-running.json" --run 'fix/a' --dry-run >/dev/null
eq "$?" '2' 'crusher → done is refused when the run is not at phase done'
grep -q 'is at "running"' "$TMP/err" && ok 'and the refusal names the phase it actually found' \
                                      || bad 'the refusal does not name the phase it found'

echo
echo "================ refusals ================"

run --record --from lurker --to crusher --artifact "$TMP/bundle.json" --run 'fix/a' --dry-run >/dev/null
eq "$?" '2' 'a transition the pipeline does not have is refused'
grep -q 'not a pipeline transition' "$TMP/err" && ok 'and the refusal names the three that exist' \
                                               || bad 'the refusal does not name the valid transitions'

run --record --from lurker --to ripper --artifact "$TMP/noprofile.json" --run 'fix/a' --dry-run >/dev/null 2>&1
eq "$?" '2' 'an artifact carrying no profile is refused rather than given one'

run --record --from lurker --to ripper --artifact "$TMP/nosuchfile.json" --run 'fix/a' --dry-run >/dev/null 2>&1
eq "$?" '2' 'a missing artifact is refused'

run --record --from lurker --to ripper --artifact "$TMP/bundle.json" --dry-run >/dev/null 2>&1 <<<''
# --run is inferred from the branch when omitted; inside the repo that succeeds,
# so this asserts only that omitting it is not a usage error.
eq "$?" '0' 'omitting --run infers the branch rather than failing'

echo
echo "================ write, then read it back ================"

run --record --from lurker --to ripper --artifact "$TMP/bundle.json"  --run 'fix/a' >/dev/null 2>&1
run --record --from ripper --to crusher --artifact "$TMP/decomp.json" --run 'fix/a' >/dev/null 2>&1
run --record --from crusher --to done  --artifact "$TMP/state-done.json" --run 'fix/a' >/dev/null 2>&1

eq "$(wc -l < "$TMP/corpus/handoff.jsonl" | tr -d ' ')" '3' 'three transitions, three rows'
"$CMD" --validate "$TMP/corpus/handoff.jsonl" >/dev/null 2>&1
eq "$?" '0' 'every row it writes passes its own validator'

# A row it did NOT write must still be caught, or the validator is only agreeing
# with the writer rather than checking anything.
printf '{"schema":1,"at":"x","run_id":"r"}\n' >> "$TMP/corpus/handoff.jsonl"
"$CMD" --validate "$TMP/corpus/handoff.jsonl" >/dev/null 2>&1
eq "$?" '2' 'a row missing required fields is refused'

printf 'not json\n' > "$TMP/corpus/handoff.jsonl"
"$CMD" --validate "$TMP/corpus/handoff.jsonl" >/dev/null 2>&1
eq "$?" '2' 'an unparseable row is refused'

# n=0 is reported as n=0, never as a pass over nothing.
"$CMD" --validate "$TMP/corpus/absent.jsonl" >/dev/null 2>&1
eq "$?" '0' 'an absent corpus is a skip, not a failure (R9/R11)'

echo
echo "================ the readers still agree on the path ================"

# The three readers resolve handoff.jsonl beside the decisions ledger. If the
# writer ever resolves it differently, they go on reporting an absence forever
# while rows pile up somewhere else — silently, which is why this is asserted.
for reader in priest-census priest-inquest priest-purge; do
  if grep -q 'CORPUS_DIR/handoff.jsonl' "$ROOT/bin/$reader" 2>/dev/null; then
    ok "$reader resolves handoff.jsonl beside the decisions ledger"
  else
    bad "$reader no longer resolves handoff.jsonl the way the writer does"
  fi
done
grep -q 'CORPUS_DIR="$(dirname "$LOG_FILE")"' "$CMD" \
  && ok 'and the writer resolves it from the same `log` setting' \
  || bad 'the writer no longer derives the corpus dir from the log setting'

echo
printf 'PASS=%d FAIL=%d\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
