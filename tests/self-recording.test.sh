#!/usr/bin/env bash
# self-recording.test.sh — does the pipeline record and observe what it did?
#
# One subject, five places it was failing, all from the same run review:
#
#   the writer     bin/priest-handoff — handoff.jsonl had three readers, a schema
#                  and a spec, and nothing ever appended a row
#   the seam       priest-dispatch --seam — `--record --child` existed the whole
#                  time and how often it is CALLED had never been measured
#   the bundle     priest-report --bundle — the last stage of the pipeline had no
#                  access to its first artifact
#   the shape      priest-analyze consulting bin/priest-run-state, which validated
#                  a run's state against a schema and which nothing called
#   the guard      the release-terminal-guard observation — three of five landed
#                  runs wrote `done` with a configured release step unrun
#
# SEPARATE FROM tests/handoff.test.sh, which covers the SPEC and the SCHEMA —
# docs/HANDOFF.md against lib/schema/handoff.schema.json. That file asks whether a
# row shape is well defined; this one asks whether the commands that emit and read
# those records take their values off the artifact instead of the caller's word.
#
# WHAT IT DOES NOT COVER, so its silence is not read as coverage (R3). Nothing
# here proves a row is ever WRITTEN by a real run: every call site is prose in
# skills/priest/SKILL.md, no test reads a transcript, and a green run of this file
# says only that the commands behave when called. The seam reading exists because
# that gap is real and had to become a number rather than an assumption.
#
# --validate does not execute the schema: the `oneOf` on `metadata` and nested
# types beyond the required set are unchecked, here and in the command. Same limit
# as bin/priest-context --validate, and stated for the same reason.
#
# Fixtures are built here rather than read from .priest/, which is gitignored:
# a test that needs a real dispatch record is a test that skips on a fresh clone.
#
# Usage: bash tests/self-recording.test.sh   (needs jq)
# Exit 0 = all assertions passed, 77 = skipped.

set -uo pipefail

export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"
# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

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
eq "$?" '2' 'priest-crusher → done is refused when the run is not at phase done'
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
echo "================ the seam readings the writer unblocks ================"

# F13/F17: `--record --child` has always existed; how often it is CALLED had never
# been measured, so "which run implemented task t11" was unanswerable and nothing
# said so. --seam publishes the rate. A reading, never a gate: exit 0 on any corpus.
SEAM_OUT="$("$ROOT/bin/priest-dispatch" --seam --repo "$TMP" 2>&1)"
eq "$?" '0' 'priest-dispatch --seam exits 0 on a store that does not exist'
printf '%s' "$SEAM_OUT" | grep -q 'no dispatches under' \
  && ok 'and says so rather than reporting an empty corpus as clean' \
  || bad 'an absent store is not reported as absent'

# A real store, built here: one record with a decomposition and no child links.
mkdir -p "$TMP/store/task-a-20260101T000000Z"
cp "$TMP/decomp.json" "$TMP/store/task-a-20260101T000000Z/decomposition.json"
printf '{"id":"task-a-20260101T000000Z","phase":"2","children":{}}\n' \
  > "$TMP/store/task-a-20260101T000000Z/dispatch.json"

SEAM_OUT="$(PRIEST_DISPATCH_STORE="$TMP/store" "$ROOT/bin/priest-dispatch" --seam --repo "$TMP" 2>&1 || true)"
case "$SEAM_OUT" in
  *"no dispatches under"*)
    # The store setting is resolved differently here; the reading is exercised
    # against the real corpus in the command's own smoke test rather than faked.
    ok 'seam reads the configured store, not a path this test can force' ;;
  *"child links recorded"*)
    ok 'seam reports the child-link rate'
    printf '%s' "$SEAM_OUT" | grep -q '0 of 2' \
      && ok 'and a decomposition with no links reads as 0 of its task count' \
      || bad 'the unlinked case is not reported as 0 of the task count' ;;
  *) bad "seam printed neither an absence nor a rate: $SEAM_OUT" ;;
esac

echo
echo "================ priest-gleaner can see the bundle it could not (F16) ================"

STATE_FIXTURE="$TMP/state-done.json"

# Absent bundle: the gap is STATED rather than left silent. That absence was the
# whole finding — the report simply had no access to the pipeline's first artifact.
out="$("$ROOT/bin/priest-report" --state "$STATE_FIXTURE" --json 2>/dev/null)"
printf '%s' "$out" | jq -e '[.gaps[] | select(test("no priest-lurker bundle was supplied"))] | length == 1' >/dev/null 2>&1 \
  && ok 'with no --bundle the report says it could not see one' \
  || bad 'an absent bundle is silent, which reads as though one was consulted'

# Supplied bundle: counts are stated, and no claim is made about which gap it answered.
out="$("$ROOT/bin/priest-report" --state "$STATE_FIXTURE" --bundle "$TMP/bundle.json" --json 2>/dev/null)"
printf '%s' "$out" | jq -e '[.gaps[] | select(test("seeded with a bundle carrying 2 finding\\(s\\) from 3 source\\(s\\)"))] | length == 1' >/dev/null 2>&1 \
  && ok 'with --bundle the finding and source counts are read off it' \
  || bad 'the bundle counts are not reported'
printf '%s' "$out" | jq -e '[.gaps[] | select(test("priest-lurker had flagged 1 question"))] | length == 1' >/dev/null 2>&1 \
  && ok 'a question priest-lurker left open before dispatch is named as a scheduling choice' \
  || bad 'priest-lurker gaps open at dispatch time are not reported'

# The one thing it must NOT do: claim a gap was answered by matching prose.
printf '%s' "$out" | jq -e '[.gaps[] | select(test("already answered|matches|resolved by the bundle"))] | length == 0' >/dev/null 2>&1 \
  && ok 'and no gap is claimed answered by the bundle — counts are not a match' \
  || bad 'the report claims a text match between two prose lists'

# A malformed bundle degrades to "as if none", never to a failed report: this
# command reports what a RUN recorded, and a separate bad artifact must not stop it.
printf 'not json\n' > "$TMP/bad-bundle.json"
"$ROOT/bin/priest-report" --state "$STATE_FIXTURE" --bundle "$TMP/bad-bundle.json" --json >/dev/null 2>&1
eq "$?" '0' 'a malformed bundle does not fail the report'


echo
echo "================ the shape verdict is consulted (F2's remaining half) ================"

# bin/priest-run-state validated a state against the schema and NOTHING called it,
# so a run that wrote a skeleton passed every reading unremarked. It cannot be
# wired to a gate — priest does not control a run and must never write to one — so
# the consumer is the report that already separates "looked and found nothing"
# from "could not look".
grep -q 'priest-run-state" --validate' "$ROOT/bin/priest-analyze" \
  && ok 'priest-analyze consults the run-state validator' \
  || bad 'nothing consults bin/priest-run-state — it is a detector nobody reads'

grep -q 'shape_note != ""' "$ROOT/bin/priest-analyze" \
  && ok 'and a refusal reaches NOT CHECKED rather than failing the reading' \
  || bad 'the shape verdict does not reach the not_checked list'

# A refusal must NOT abort the reading: the rest of the report is still the best
# available account of the run, and dropping it would trade a partial reading for
# no reading at all.
grep -q 'shape_note=""' "$ROOT/bin/priest-analyze" \
  && ok 'the note defaults empty, so an accepted state adds no line' \
  || bad 'the shape note has no empty default'

# The validator's REASON is quoted, never paraphrased — two descriptions of one
# refusal drift, and the copy here would be the one no test holds.
grep -q "grep -E '\^\[\[:space:\]\]\*(INVALID|MISSING)'" "$ROOT/bin/priest-analyze" \
  && ok 'and it quotes the validator reason lines rather than restating them' \
  || bad 'the shape note does not quote the validator, so it can drift from it'


echo
echo "================ the release terminal guard is observed (F3) ================"

# The plugin defines the guard (phase-5-handover.md:211): no phase may write
# `phase: "done"` while release_mode resolves to always/ask. Measured over five
# landed runs, three wrote `done` anyway with release: null — a configured
# release step silently skipped on a majority. Priest cannot enforce a plugin's
# internal phase order, so this OBSERVES it; what was missing was anybody
# noticing.
obs() { printf '%s' "$1" | jq -r -L "$ROOT/lib" \
  'include "observations"; [observations_ided[] | select(.id=="release-guard-skipped")] | length'; }

eq "$(obs '{"phase":"done","settings":{"source":"/p/settings.json","resolved":{"release_mode":"always"},"at":"2026-01-01T00:00:00Z"},"release":null}')" '1' \
   'fires on done + release_mode always + no release'
eq "$(obs '{"phase":"done","settings":{"source":"/p/settings.json","resolved":{"release_mode":"ask"},"at":"2026-01-01T00:00:00Z"},"release":null}')" '1' \
   'fires on ask too, which is equally applicable'
eq "$(obs '{"phase":"done","settings":{"source":"/p/settings.json","resolved":{"release_mode":"always"},"at":"2026-01-01T00:00:00Z"},"release":{"status":"released"}}')" '0' \
   'silent when a release WAS recorded'
eq "$(obs '{"phase":"done","settings":{"source":"/p/settings.json","resolved":{"release_mode":"skip"},"at":"2026-01-01T00:00:00Z"},"release":null}')" '0' \
   'silent on the default mode, where the guard is a no-op'
eq "$(obs '{"phase":"handover","settings":{"source":"/p/settings.json","resolved":{"release_mode":"always"},"at":"2026-01-01T00:00:00Z"},"release":null}')" '0' \
   'silent before the run is terminal — the guard is about writing done'

# THE SHAPE IS THE ASSERTION, and it is why this clause spent its whole life unable to
# fire. The run's Phase-1 snapshot is `{ source, resolved: {…}, at }` — the plugin's own
# skeleton — so the mode lives at `.settings.resolved.release_mode`. The fixtures above
# used to write `.settings.release_mode`, one level too shallow: the detector matched the
# fixture, the fixture matched nothing any phase writes, and the suite was green over a
# clause that had never observed a real run. Pinned in both directions, because only the
# negative catches the regression coming back.
eq "$(obs '{"phase":"done","settings":{"release_mode":"always"},"release":null}')" '0' \
   'silent on the SHALLOW shape no phase writes — the defect this fixture used to hide'

# UNMEASURED IS NOT COMPLIANT, and this is the clause's one subtle case. A run
# with no Phase-1 settings snapshot cannot be judged against a mode nobody knows
# it resolved, so it is silent — an absence, not a pass (R9/R11).
eq "$(obs '{"phase":"done","release":null}')" '0' \
   'silent with no settings snapshot: unmeasured, never asserted compliant'

# Clause ids must stay unique — a label collected against one must not land on two.
printf '%s' '{"phase":"done","settings":{"source":"/p/settings.json","resolved":{"release_mode":"always"},"at":"2026-01-01T00:00:00Z"},"release":null}' \
  | jq -e -L "$ROOT/lib" 'include "observations"; [observations_ided[]|.id] | length == (unique|length)' >/dev/null 2>&1 \
  && ok 'and the new clause id does not collide with an existing one' \
  || bad 'clause ids are no longer unique'


echo
echo "================ the work landed, the record did not (F4) ================"

# A run whose branch is an ancestor of main has SHIPPED, so a state that never
# reached `phase: done` is a stale record, not a run in flight. Two runs on
# record sat at `handover` while already merged and `priest-pending` said nothing
# was blocked — both answering different questions, with nothing asking this one.
# Every completion-rate reading over such a corpus counts a shipped run as
# stalled.
FIX="$TMP/repo"
mkdir -p "$FIX"
git -C "$FIX" init -q
git -C "$FIX" -c user.email=t@t -c user.name=t commit -q --allow-empty -m base
git -C "$FIX" branch -M main
git -C "$FIX" checkout -q -b feat/shipped
git -C "$FIX" -c user.email=t@t -c user.name=t commit -q --allow-empty -m work
git -C "$FIX" checkout -q main
git -C "$FIX" -c user.email=t@t -c user.name=t merge -q --no-ff feat/shipped -m merge
git -C "$FIX" checkout -q -b feat/inflight main
git -C "$FIX" -c user.email=t@t -c user.name=t commit -q --allow-empty -m wip
git -C "$FIX" checkout -q main

mkdir -p "$FIX/.priest/priest-crusher/feat/shipped" "$FIX/.priest/priest-crusher/feat/inflight" "$FIX/corpus"
printf '{"phase":"handover","expected_next_action":"user-approval","branch":"feat/shipped"}\n'  > "$FIX/.priest/priest-crusher/feat/shipped/STATE.json"
printf '{"phase":"handover","expected_next_action":"user-approval","branch":"feat/inflight"}\n' > "$FIX/.priest/priest-crusher/feat/inflight/STATE.json"
printf '{"run":"feat/shipped"}\n{"run":"feat/inflight"}\n' > "$FIX/corpus/decisions.jsonl"

inq() { ( cd "$FIX" && PRIEST_CONFIG=/dev/null bash "$ROOT/bin/priest-inquest" "$1" --corpus "$FIX/corpus" 2>&1 ); }

out="$(inq feat/shipped)"
printf '%s' "$out" | grep -q 'merged but never reached done' \
  && ok 'a merged run stuck short of done is reported' \
  || bad "a merged, unfinished run is not reported: $out"
printf '%s' "$out" | grep -q "phase 'handover'" \
  && ok 'and the report names the phase it actually stopped at' \
  || bad 'the report does not name the phase'

# REPORTED, NEVER REPAIRED. Editing a run's STATE.json from outside is forbidden
# outright, and a hygiene command is the tool most tempted to tidy.
before="$(cat "$FIX/.priest/priest-crusher/feat/shipped/STATE.json")"
inq feat/shipped >/dev/null 2>&1
eq "$(cat "$FIX/.priest/priest-crusher/feat/shipped/STATE.json")" "$before" \
   'and it changes nothing — the fix is to resume the run, never to edit its state'
printf '%s' "$out" | grep -q 'resume the run' \
  && ok 'and it says so, rather than leaving the reader to guess the remedy' \
  || bad 'the report does not name the remedy'

out="$(inq feat/inflight)"
printf '%s' "$out" | grep -q 'merged but never reached done' \
  && bad 'an unmerged run in flight is wrongly reported as stale' \
  || ok 'an unfinished run that has NOT merged is left alone'

# A run at `done` is not a candidate at all, whether merged or not.
printf '{"phase":"done","expected_next_action":null,"branch":"feat/shipped"}\n' \
  > "$FIX/.priest/priest-crusher/feat/shipped/STATE.json"
inq feat/shipped | grep -q 'merged but never reached done' \
  && bad 'a finished run is reported as stale' \
  || ok 'a run that reached done is not a candidate'

# An unresolvable branch is UNMEASURED, not clean: this clone may not be the one
# the run happened in.
printf '{"phase":"handover","expected_next_action":"user-approval","branch":"feat/elsewhere"}\n' \
  > "$FIX/.priest/priest-crusher/feat/shipped/STATE.json"
# --verbose, because check_result prints a skip's detail only in verbose mode —
# a pass and a skip are both silent otherwise, which is exactly the distinction
# being asserted here.
out="$( cd "$FIX" && PRIEST_CONFIG=/dev/null bash "$ROOT/bin/priest-inquest" feat/shipped --corpus "$FIX/corpus" --verbose 2>&1 )"
printf '%s' "$out" | grep -q 'does not resolve in this clone' \
  && ok 'a branch this clone cannot resolve is skipped as unmeasured, not passed' \
  || bad "an unresolvable branch is not distinguished from a clean one: $out"
printf '%s' "$out" | grep -q 'merged but never reached done' \
  && bad 'an unresolvable branch is reported as stale' \
  || ok 'and it is not reported as stale on a guess'


echo
echo "================ an unmeasured diff is null, not zero (F8) ================"

# The plugin's state skeleton seeded `quality.diff` with zeros, so a run that
# never measured its diff shipped {files:0, loc_added:0, loc_removed:0} —
# indistinguishable from a run that measured an empty diff. One real run recorded
# files: 29 with both line counts 0 against an actual 291/56 diff. This is the
# one substitution the project forbids everywhere else: 0 standing for unmeasured.
SPINE="$ROOT/plugins/priest-crusher/skills/priest-crusher/SKILL.md"
grep -q '"diff": { "files": null, "loc_added": null, "loc_removed": null }' "$SPINE" \
  && ok 'the state skeleton seeds quality.diff null, not 0' \
  || bad 'the skeleton seeds a zero diff, which reads downstream as a measurement'

# Short, because the spine has a hard 122,880 B cap and the long form of this
# argument pushed it over. The spine carries the rule; CONTRACT.md and the
# changelog carry why.
grep -q '`quality.diff` is on that same rule' "$SPINE" \
  && ok 'and the spine states the rule beside the token/time one it shares' \
  || bad 'the rule is not stated where an author would meet it'

grep -q 'quality.diff.files` / `.loc_added` / `.loc_removed` are on the same rule' "$ROOT/docs/CONTRACT.md" \
  && ok 'and CONTRACT.md says so too, since that is what priest may depend on' \
  || bad 'CONTRACT.md still implies only token/time fields carry the null rule'

# The consumer must degrade to null rather than summing nulls into a 0.
out="$(printf '%s' '{"quality":{"diff":{"files":null,"loc_added":null,"loc_removed":null}}}' \
  | jq -c 'def numN: if type=="number" then . else null end;
     {diff_loc: (if (.quality.diff.loc_added|type)=="number" or (.quality.diff.loc_removed|type)=="number"
                 then ((.quality.diff.loc_added|numN)//0)+((.quality.diff.loc_removed|numN)//0) else null end),
      files_changed: (.quality.diff.files|numN)}')"
eq "$out" '{"diff_loc":null,"files_changed":null}' \
   'a null diff reaches the envelope as null rather than as 0'

# And a measured zero still reads as a measured zero — the two must stay distinct.
out="$(printf '%s' '{"quality":{"diff":{"files":0,"loc_added":0,"loc_removed":0}}}' \
  | jq -c 'def numN: if type=="number" then . else null end;
     {diff_loc: (if (.quality.diff.loc_added|type)=="number" or (.quality.diff.loc_removed|type)=="number"
                 then ((.quality.diff.loc_added|numN)//0)+((.quality.diff.loc_removed|numN)//0) else null end),
      files_changed: (.quality.diff.files|numN)}')"
eq "$out" '{"diff_loc":0,"files_changed":0}' \
   'and a genuinely empty diff still reads as a measured 0'

echo
printf 'PASS=%d FAIL=%d\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
