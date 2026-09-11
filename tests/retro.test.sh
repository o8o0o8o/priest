#!/usr/bin/env bash
# retro.test.sh — bin/priest-retro, the 2i retrospective recorder.
#
# Two things this suite exists to hold, and they pull in opposite directions.
#
# THE REFUSALS. R41 and R42 are the reason the tool exists rather than a nicety
# bolted on: a row with no `loop_cause` is a count without a cause, and a context
# gap with no quoted finding is advice. Both are refused, and — as with
# tests/decide.test.sh — the refusal must fire on the REAL write path and not only
# under --dry-run, since a dry run that passed a check the real write would fail is
# a rehearsal of the wrong thing.
#
# THE NON-REFUSALS. A tool that refused everything would pass a one-sided suite,
# so every refusal is paired with the call that must succeed: `not-determinable` is
# a first-class value and must record, a gap WITH evidence must record, and a run
# whose state carries no counters at all must still record — with nulls, because
# absence is not zero.
#
# The third thing, which is neither: `--replace` in an append-only store. The row
# count must GROW while the resolved row changes, or "supersede" has quietly become
# "rewrite" and the atomicity the header claims is gone.
#
# Usage: bash tests/retro.test.sh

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


# Herestrings, not `printf | grep -q` — the pipeline is a SIGPIPE race under
# pipefail that reports a found string as missing. Same reasoning as
# tests/decide.test.sh and tests/analyze.test.sh.
HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
RETRO="$REPO/bin/priest-retro"
pass=0; fail=0

ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

command -v jq >/dev/null 2>&1 || { echo "SKIP: jq not installed"; exit 77; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
LOG="$TMP/retro.jsonl"
CLONE="$TMP/clone"

mk() { printf '%s' "$2" > "$TMP/$1.json"; }

# A run that went several rounds in BOTH loops, so `required_after_r1` has
# something to drop the first of. Round/pass 1 of each loop carries reopened=3
# and 2; the later entries carry 1 each. Dropping each loop's first entry leaves
# 1+1 (Phase 4) + 1 (Gate B) = 3.
mk looped '{"branch":"fix/looped","title":"a looped run","effort":{"tier":"standard","risk":4},
  "gates":{"code_review":{"rounds":[{"n":1,"required":3,"reopened":3},{"n":2,"required":1,"reopened":1},{"n":3,"required":1,"reopened":1}]},
           "gate_b":{"passes":[{"n":1,"required":2,"reopened":2},{"n":2,"required":1,"reopened":1}]}}}'

# A run parked before it ever reached review: no rounds[], no passes[], no effort.
mk bare '{"branch":"fix/parked-early","title":"parked before review"}'

# Both loops present but empty — a genuinely measured zero, which must NOT read
# the same as the bare fixture above.
mk empty '{"branch":"chore/measured-zero","title":"measured zero","effort":{"tier":"light","risk":0},
  "gates":{"code_review":{"rounds":[]},"gate_b":{"passes":[]}}}'

# `feature` rather than `feat`, which USE-CASES §5.5 says must normalise or the
# cohort halves.
mk feature '{"branch":"feature/spelled-long","title":"the other spelling","effort":{"tier":"heavy","risk":6}}'

# run <fixture> [args...] -> sets $out (stdout), $err (stderr), $rc
run() {
  local f="$1"; shift
  out="$(PRIEST_RETRO_LOG="$LOG" bash "$RETRO" --state "$TMP/$f.json" --repo "$CLONE" \
         --log "$LOG" "$@" 2>"$TMP/err")"
  rc=$?
  err="$(cat "$TMP/err")"
  return 0
}

# show [args...] -> same three variables, for the read path
show() {
  out="$(PRIEST_RETRO_LOG="$LOG" bash "$RETRO" --repo "$CLONE" --log "$LOG" --show "$@" 2>"$TMP/err")"
  rc=$?
  err="$(cat "$TMP/err")"
  return 0
}

fingerprint() { [ -f "$LOG" ] && cksum < "$LOG" || printf 'absent'; }

# --- the refusals ----------------------------------------------------------
echo "== refuses a row that cannot be read =="

before="$(fingerprint)"

run looped
[ "$rc" -ne 0 ] && ok "a row with no --loop-cause is refused" \
  || bad "a row with no --loop-cause is refused (rc=$rc)"
case "$err" in *R41*) ok "  and the message names R41" ;; *) bad "  and the message names R41" ;; esac
case "$err" in *not-determinable*) ok "  and offers the honest value instead" ;; *) bad "  and offers the honest value instead" ;; esac

run looped --loop-cause fix-induced --context-gaps C1
[ "$rc" -ne 0 ] && ok "a context gap with no quoted evidence is refused" \
  || bad "a context gap with no quoted evidence is refused (rc=$rc)"
case "$err" in *R42*) ok "  and the message names R42" ;; *) bad "  and the message names R42" ;; esac
case "$err" in *"ships ids only"*) ok "  and says where the quote goes" ;; *) bad "  and says where the quote goes" ;; esac

# One of two gaps carrying evidence is not enough: the check is per gap, or a
# single quote launders the whole list.
run looped --loop-cause fix-induced --context-gaps C1,C4 --gap-evidence 'C1=blocker: stale sha shipped'
[ "$rc" -ne 0 ] && ok "evidence for one gap does not cover another" \
  || bad "evidence for one gap does not cover another (rc=$rc)"

run looped --loop-cause nonsense
[ "$rc" -ne 0 ] && ok "an out-of-enum --loop-cause is refused at the boundary" \
  || bad "an out-of-enum --loop-cause is refused at the boundary (rc=$rc)"

run looped --loop-cause fix-induced --work-type nonsense
[ "$rc" -ne 0 ] && ok "an out-of-enum --work-type is refused at the boundary" \
  || bad "an out-of-enum --work-type is refused at the boundary (rc=$rc)"

# The refusals ran on the REAL write path above, not under --dry-run. If any of
# them leaked a row, the store moved.
[ "$(fingerprint)" = "$before" ] \
  && ok "no refusal appended anything — the store is byte-identical" \
  || bad "no refusal appended anything — the store is byte-identical"

# --- the rows that must record --------------------------------------------
echo "== records what it can read =="

run looped --loop-cause not-determinable
[ "$rc" -eq 0 ] && ok "not-determinable is a first-class value, not a refusal" \
  || bad "not-determinable is a first-class value, not a refusal (rc=$rc; $err)"

show --run fix/looped --json
row="$out"
[ "$(jq -r '.loop_cause' <<<"$row")" = "not-determinable" ] \
  && ok "  and it reaches the row" || bad "  and it reaches the row"

echo "== derives the counts rather than accepting them =="

[ "$(jq -r '.rounds.n' <<<"$row")" = "5" ] \
  && ok "rounds.n sums both loops" || bad "rounds.n sums both loops (got $(jq -r '.rounds.n' <<<"$row"))"
[ "$(jq -r '.rounds.reopened' <<<"$row")" = "8" ] \
  && ok "rounds.reopened sums both loops" || bad "rounds.reopened sums both loops (got $(jq -r '.rounds.reopened' <<<"$row"))"
[ "$(jq -r '.rounds.required' <<<"$row")" = "8" ] \
  && ok "rounds.required sums both loops" || bad "rounds.required sums both loops (got $(jq -r '.rounds.required' <<<"$row"))"
# 3, not 4: each loop's OWN first entry is dropped, because pass 1 of Gate B is a
# first review too. Dropping only the first of the concatenation would keep it.
[ "$(jq -r '.rounds.required_after_r1' <<<"$row")" = "3" ] \
  && ok "required_after_r1 drops each loop's first entry, not just the first overall" \
  || bad "required_after_r1 drops each loop's first entry, not just the first overall (got $(jq -r '.rounds.required_after_r1' <<<"$row"))"

echo "== derives the cohort =="

[ "$(jq -r '.cohort.type' <<<"$row")" = "fix" ] \
  && ok "cohort.type comes from the branch prefix" || bad "cohort.type comes from the branch prefix"
[ "$(jq -r '.cohort.tier' <<<"$row")" = "standard" ] \
  && ok "cohort.tier comes from effort.tier" || bad "cohort.tier comes from effort.tier"
[ "$(jq -r '.cohort.risk_band' <<<"$row")" = "3-4" ] \
  && ok "cohort.risk_band buckets effort.risk" || bad "cohort.risk_band buckets effort.risk"
[ "$(jq -r '.cohort.domain | tostring' <<<"$row")" = "null" ] \
  && ok "cohort.domain is null — §5.5 says it is not derivable from state" \
  || bad "cohort.domain is null — §5.5 says it is not derivable from state"

run feature --loop-cause original-defect
show --run feature/spelled-long --json
[ "$(jq -r '.cohort.type' <<<"$out")" = "feat" ] \
  && ok "feature normalises onto feat, or the cohort halves (§5.5)" \
  || bad "feature normalises onto feat, or the cohort halves (§5.5)"

# --- absent versus zero ---------------------------------------------------
echo "== absent counters read null =="

run bare --loop-cause not-determinable
[ "$rc" -eq 0 ] && ok "a run with no counters at all still records" \
  || bad "a run with no counters at all still records (rc=$rc; $err)"
show --run fix/parked-early --json
bare_row="$out"
[ "$(jq -r '[.rounds.n, .rounds.required, .rounds.reopened, .rounds.required_after_r1] | map(tostring) | unique == ["null"]' <<<"$bare_row")" = "true" ] \
  && ok "absent counters read null" || bad "absent counters read null (got $(jq -c '.rounds' <<<"$bare_row"))"
[ "$(jq -r '.cohort.tier | tostring' <<<"$bare_row")" = "null" ] \
  && ok "  and an absent effort.tier reads null" || bad "  and an absent effort.tier reads null"
[ "$(jq -r '.cohort.risk_band | tostring' <<<"$bare_row")" = "null" ] \
  && ok "  and an absent effort.risk is not band 0-2" || bad "  and an absent effort.risk is not band 0-2"

# The distinction the rule exists for: present-and-empty is a MEASURED zero and
# must not read the same as absent. A `// 0` anywhere in the derivation collapses
# these two fixtures onto one answer.
run empty --loop-cause coverage-claim
show --run chore/measured-zero --json
[ "$(jq -r '.rounds.n' <<<"$out")" = "0" ] \
  && ok "present-but-empty loops read 0, not null" || bad "present-but-empty loops read 0, not null"
[ "$(jq -r '.rounds.reopened | tostring' <<<"$out")" = "null" ] \
  && ok "  while a sum with no numbers to add still reads null" \
  || bad "  while a sum with no numbers to add still reads null"

# --- work_type is never inferred (R44) ------------------------------------
echo "== work_type comes from the flag and nowhere else (R44) =="

run looped --loop-cause fix-induced --work-type other --replace
show --run fix/looped --json
[ "$(jq -r '.work_type' <<<"$out")" = "other" ] \
  && ok "a fix/ branch recorded --work-type other stores other" \
  || bad "a fix/ branch recorded --work-type other stores other"

# The absence is the test. A mapping from a branch prefix or a title onto a work
# type is R44's forbidden read arriving by a different door, and it would be
# invisible in the row above — the flag would simply be overridden for some
# branches and not others.
inferred="$(grep -nE '(fix|feat|chore|docs|refactor|deps|cleanup)[^ ]*\)[[:space:]]*(WORK_TYPE|work_type)=' "$RETRO" || true)"
[ -z "$inferred" ] && ok "no branch-prefix-to-work_type mapping exists in the file" \
  || bad "no branch-prefix-to-work_type mapping exists in the file: $inferred"
titled="$(grep -n 'WORK_TYPE=.*\.title\|work_type:.*\.title' "$RETRO" || true)"
[ -z "$titled" ] && ok "and work_type is never taken from title" \
  || bad "and work_type is never taken from title: $titled"

# --- one row per run, and what --replace means ----------------------------
echo "== one row per run; --replace supersedes rather than rewrites =="

run bare --loop-cause fix-induced
[ "$rc" -ne 0 ] && ok "a second row for the same run is refused" \
  || bad "a second row for the same run is refused (rc=$rc)"
case "$err" in *--replace*) ok "  and the message names the flag that allows it" ;; *) bad "  and the message names the flag that allows it" ;; esac

lines_before="$(grep -c '' "$LOG")"
run bare --loop-cause coverage-claim --replace
[ "$rc" -eq 0 ] && ok "--replace is accepted" || bad "--replace is accepted (rc=$rc; $err)"
lines_after="$(grep -c '' "$LOG")"
[ "$lines_after" -eq "$((lines_before + 1))" ] \
  && ok "  by APPENDING — the store is append-only, nothing was rewritten" \
  || bad "  by APPENDING — the store is append-only, nothing was rewritten ($lines_before -> $lines_after)"
show --run fix/parked-early --json
[ "$(jq -r '.loop_cause' <<<"$out")" = "coverage-claim" ] \
  && ok "  and the reader resolves the run to its LAST row" \
  || bad "  and the reader resolves the run to its LAST row"
[ "$(jq -r '.superseded_by_replace' <<<"$out")" = "true" ] \
  && ok "  which is marked, so the stale row is explicable" \
  || bad "  which is marked, so the stale row is explicable"

# --- confidence counts runs, not rows -------------------------------------
echo "== confidence counts distinct runs (R12) =="

# `confidence` is a snapshot taken at RECORD time, so it cannot be asserted
# against a cell other fixtures are still filling — the count would depend on the
# order of every test above it. These two use a cell of their own.
CELL=concurrency-lifecycle

run looped --loop-cause fix-induced --work-type "$CELL" --replace
show --run fix/looped --json
case "$(jq -r '.confidence' <<<"$out")" in
  *"one-run hypothesis"*) ok "the first run in a cell says hypothesis, not a mean (R12)" ;;
  *) bad "the first run in a cell says hypothesis, not a mean ($(jq -r '.confidence' <<<"$out"))" ;;
esac

# Record the SAME run twice more into that cell. A row count would then see three
# rows for fix/looped and call the next run's n=4; the distinct-run count sees one.
run looped --loop-cause fix-induced --work-type "$CELL" --replace
run looped --loop-cause fix-induced --work-type "$CELL" --replace
run bare --loop-cause fix-induced --work-type "$CELL" --replace
show --run fix/parked-early --json
case "$(jq -r '.confidence' <<<"$out")" in
  *"1 prior run"*) ok "three rows for one prior run count as one run, not three" ;;
  *) bad "three rows for one prior run count as one run, not three ($(jq -r '.confidence' <<<"$out"))" ;;
esac
case "$(jq -r '.confidence' <<<"$out")" in
  *"n=2"*) ok "  and n names the cell size including this run" ;;
  *) bad "  and n names the cell size including this run ($(jq -r '.confidence' <<<"$out"))" ;;
esac

# --- the read path --------------------------------------------------------
echo "== --show renders the Phase-3 section =="

show --run fix/looped
[ "$rc" -eq 0 ] && ok "--show exits 0" || bad "--show exits 0 (rc=$rc; $err)"
case "$out" in *"RETROSPECTIVE (2i"*) ok "  under its own heading" ;; *) bad "  under its own heading" ;; esac
# R41's discipline made visible: the cause is printed above the counts, because a
# section that leads with "five rounds" has made the count the finding.
cause_line="$(printf '%s\n' "$out" | grep -n 'cause' | head -1 | cut -d: -f1)"
rounds_line="$(printf '%s\n' "$out" | grep -n 'rounds' | head -1 | cut -d: -f1)"
[ -n "$cause_line" ] && [ -n "$rounds_line" ] && [ "$cause_line" -lt "$rounds_line" ] \
  && ok "  cause before counts (R41)" || bad "  cause before counts (R41)"
case "$out" in *"R43"*) ok "  and it says it reports rather than routes (R43)" ;; *) bad "  and it says it reports rather than routes (R43)" ;; esac

show --run does/not/exist
[ "$rc" -eq 0 ] && ok "--show on an unrecorded run is not an error" \
  || bad "--show on an unrecorded run is not an error (rc=$rc)"
case "$out" in *"no retrospective recorded"*) ok "  it says so plainly" ;; *) bad "  it says so plainly" ;; esac

echo "== the quoted evidence is recorded, and stays local =="

run empty --loop-cause fix-induced --replace \
  --context-gaps C1,C4 \
  --gap-evidence 'C1=blocker: the envelope shipped a stale sha' \
  --gap-evidence 'C4=required: the store had no ignore entry'
[ "$rc" -eq 0 ] && ok "gaps WITH evidence record" || bad "gaps WITH evidence record (rc=$rc; $err)"
show --run chore/measured-zero --json
[ "$(jq -r '.context_gaps | join(",")' <<<"$out")" = "C1,C4" ] \
  && ok "  the ids are stored in order" || bad "  the ids are stored in order"
[ "$(jq -r '.context_gap_evidence | length' <<<"$out")" = "2" ] \
  && ok "  each with its quoted finding (R42)" || bad "  each with its quoted finding (R42)"
show --run chore/measured-zero
case "$out" in *"would have pre-empted"*) ok "  and --show prints gap and quote together" ;; *) bad "  and --show prints gap and quote together" ;; esac

# --- append-only durability ------------------------------------------------
echo "== a torn line costs one row, not the corpus =="

printf '{"schema":1,"repo":"/x","run":"truncated"\n' >> "$LOG"
show --run fix/looped --json
[ "$rc" -eq 0 ] && ok "an unparseable line does not kill the read" \
  || bad "an unparseable line does not kill the read (rc=$rc; $err)"
[ "$(jq -r '.run' <<<"$out")" = "fix/looped" ] \
  && ok "  and the row it was looking for still resolves" || bad "  and the row it was looking for still resolves"
case "$err" in *"unparseable"*) ok "  and the skip is reported, not swallowed" ;; *) bad "  and the skip is reported, not swallowed" ;; esac

# --- the reads that had no rows to read -----------------------------------
#
# Every assertion above ran against a store holding at least one good row, which
# is why all three of the following got through: the skipped-line counter used
# `grep -c '' || printf 0`, and grep -c prints its zero AND exits 1, so the
# fallback appended a second zero and the arithmetic died on exactly the inputs
# the counter exists for. A suite that only ever reads a populated store cannot
# see that.
echo "== a store with nothing parseable in it still reads cleanly =="

EMPTY="$TMP/empty.jsonl"
: > "$EMPTY"
out="$(PRIEST_RETRO_LOG="$EMPTY" bash "$RETRO" --repo "$CLONE" --log "$EMPTY" --show --run fix/looped 2>"$TMP/err")"
rc=$?; err="$(cat "$TMP/err")"
[ "$rc" -eq 0 ] && ok "--show against an empty store exits 0" || bad "--show against an empty store exits 0 (rc=$rc)"
case "$err" in *"syntax error"*|*"integer expression"*) bad "  and emits no shell error ($err)" ;; *) ok "  and emits no shell error" ;; esac

GARBAGE="$TMP/garbage.jsonl"
printf 'not json at all\n' > "$GARBAGE"
out="$(PRIEST_RETRO_LOG="$GARBAGE" bash "$RETRO" --repo "$CLONE" --log "$GARBAGE" --show --run fix/looped 2>"$TMP/err")"
rc=$?; err="$(cat "$TMP/err")"
[ "$rc" -eq 0 ] && ok "--show against a store of only torn lines exits 0" \
  || bad "--show against a store of only torn lines exits 0 (rc=$rc)"
case "$err" in *"syntax error"*|*"integer expression"*) bad "  and emits no shell error ($err)" ;; *) ok "  and emits no shell error" ;; esac
case "$err$out" in *"1 unparseable"*) ok "  and still counts the line it skipped" ;; *) bad "  and still counts the line it skipped ($err$out)" ;; esac

# --json is a contract: stdout is JSON, or it is nothing. The no-row case is the
# input most likely to occur, and it used to print prose there.
echo "== --json emits JSON even when there is no row =="

out="$(PRIEST_RETRO_LOG="$EMPTY" bash "$RETRO" --repo "$CLONE" --log "$EMPTY" --show --json --run does/not/exist 2>/dev/null)"
[ "$(jq -r 'type' <<<"$out" 2>/dev/null)" = "null" ] \
  && ok "--json with no matching row prints null, not prose" \
  || bad "--json with no matching row prints null, not prose (got '$out')"
# Plain `jq .`, not `jq -e .` — `-e` exits 1 when the OUTPUT is null, which is the
# very value being asserted, so it would report a successful parse as a failure.
printf '%s' "$out" | jq . >/dev/null 2>&1 \
  && ok "  so a caller piping to jq does not get a parse error" \
  || bad "  so a caller piping to jq does not get a parse error"

echo "== a state file that is not JSON says so =="

printf 'not json\n' > "$TMP/notjson.json"
out="$(PRIEST_RETRO_LOG="$LOG" bash "$RETRO" --state "$TMP/notjson.json" --repo "$CLONE" --log "$LOG" \
       --loop-cause fix-induced 2>"$TMP/err")"
rc=$?; err="$(cat "$TMP/err")"
[ "$rc" -ne 0 ] && ok "an unparseable state file is refused" || bad "an unparseable state file is refused (rc=$rc)"
case "$err" in *"not valid JSON"*) ok "  and the message names the real problem" ;; *) bad "  and the message names the real problem ($err)" ;; esac

# --- schema agreement ------------------------------------------------------
echo "== the schema describes what is written =="

# additionalProperties is false and nothing executes the schema, so a key the
# schema does not list would invalidate every new row silently. Same check
# tests/decide.test.sh ends with, and for the same reason.
SCHEMA="$REPO/lib/schema/retro.schema.json"
show --run fix/looped --json
unlisted="$(jq -r --slurpfile s "$SCHEMA" 'keys[] | select(. as $k | ($s[0].properties | has($k)) | not)' <<<"$out")"
[ -z "$unlisted" ] && ok "every key it writes is listed in the schema" \
  || bad "every key it writes is listed in the schema — unlisted: $unlisted"
# Bind the key before testing it. `$row | has(.)` reads `.` as $row rather than as
# the required-key string, which makes jq error — and an errored check assigns an
# empty result, so the assertion reported `ok` while testing nothing.
missing="$(jq -r --slurpfile s "$SCHEMA" '. as $row | $s[0].required[] as $k | select($row | has($k) | not) | $k' <<<"$out")"
[ -z "$missing" ] && ok "and every key the schema requires is written" \
  || bad "and every key the schema requires is written — missing: $missing"

# Key presence is not type agreement, and the difference is not academic: `title`
# was declared `"type": "string"` while the writer emitted JSON null for a state
# file with no `.title`, so the row violated the schema shipped beside it. Both
# checks above pass on such a row — the key IS present and IS listed. Only a type
# comparison sees it, which is why this assertion exists.
typemismatch="$(jq -r --slurpfile s "$SCHEMA" '
  . as $row
  | $s[0].properties as $p
  | $row | keys[] as $k
  | ($p[$k].type) as $t
  | select($t != null)
  | ($row[$k] | if . == null then "null" else type end) as $actual
  | select( if ($t | type) == "array" then ($t | index($actual)) == null else $t != $actual end )
  | "\($k): schema says \($t | tostring), row has \($actual)"' <<<"$out")"
[ -z "$typemismatch" ] && ok "and every value it writes matches the schema type" \
  || bad "and every value it writes matches the schema type — $typemismatch"

# The reachable input that produced the mismatch, pinned as its own fixture: a
# state file with no title at all. The `bare` fixture above still carries one, so
# nothing in the suite exercised this until the adversarial pass named it.
printf '%s' '{"branch":"chore/untitled"}' > "$TMP/untitled.json"
run untitled --loop-cause not-determinable
[ "$rc" -eq 0 ] && ok "a state file with no title still records" || bad "a state file with no title still records (rc=$rc; $err)"
show --run chore/untitled --json
[ "$(jq -r '.title | tostring' <<<"$out")" = "null" ] \
  && ok "  and its title is null, not the empty string" \
  || bad "  and its title is null, not the empty string (got $(jq -c '.title' <<<"$out"))"
untitled_mismatch="$(jq -r --slurpfile s "$SCHEMA" '
  . as $row
  | $s[0].properties as $p
  | $row | keys[] as $k
  | ($p[$k].type) as $t
  | select($t != null)
  | ($row[$k] | if . == null then "null" else type end) as $actual
  | select( if ($t | type) == "array" then ($t | index($actual)) == null else $t != $actual end )
  | "\($k): schema says \($t | tostring), row has \($actual)"' <<<"$out")"
[ -z "$untitled_mismatch" ] && ok "  and that row also matches the schema types" \
  || bad "  and that row also matches the schema types — $untitled_mismatch"

# =============================================================================
# THE REPO KEY IS NORMALISED ON BOTH SIDES — write and read.
#
# `repo` is half of run identity, and the two halves were held to different
# standards. priest-final-review normalised --repo on WRITE and compared the
# caller's raw string on READ, so a row written with `--repo .` could not be read
# back with `--repo .`; priest-retro normalised on NEITHER, so it stored the
# literal `.` — a key that identifies no clone and matches no normalised reader.
#
# Neither failed loudly. A row keyed on a value nobody queries is indistinguish-
# able from a row that was never written, which is why the final-review half was
# logged as a defect twice before anyone diagnosed it, and why the retro half was
# found only by counting: 18 of 36 rows in this machine's retro.jsonl carried `.`.
# Half the retrospective corpus was invisible to its own readers.
#
# Both directions are pinned, on both commands, because fixing one side alone
# reproduces the original bug with the halves swapped.
#
# NO SUBSHELLS HERE. `( ... )` would scope the env vars tidily and discard every
# `fail=$((fail+1))` with them, so a failing assertion would print FAIL and the
# suite would still report 0 failed. Written that way first, and it did exactly
# that — which is the same fail-green shape this whole block exists to pin.
# =============================================================================
T_NORM="$(mktemp -d)"
# The CLONE, not this checkout — see the REPO_KEY note below. The commands under
# test resolve --repo to the clone, so expecting the worktree fails from one.
NORM_REPO="$( (cd -P "$REPO" 2>/dev/null && c="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" \
               && [ -n "$c" ] && cd "$c/.." && pwd) || printf '' )"
[ -n "$NORM_REPO" ] || NORM_REPO="$(cd -P "$HERE/.." && pwd)"
NORM_RUN="feat/repo-key-normalisation"

cat > "$T_NORM/state.json" <<'JSON'
{"branch":"feat/repo-key-normalisation","effort":{"tier":"standard","risk":2},
 "gates":{"code_review":{"rounds":[{"n":1,"required":0,"reopened":0}]},"gate_b":{"passes":[]}},
 "followups":[],"requirements":[]}
JSON

# --- priest-retro: written with `.`, stored absolute, readable both ways -------
PRIEST_RETRO_LOG="$T_NORM/retro.jsonl" "$REPO/bin/priest-retro" \
  --repo . --state "$T_NORM/state.json" \
  --loop-cause not-determinable --no-context-gaps >/dev/null 2>&1
norm_stored="$(jq -r --arg r "$NORM_RUN" 'select(.run==$r) | .repo' "$T_NORM/retro.jsonl" 2>/dev/null | tail -1)"
case "$norm_stored" in
  /*) ok "priest-retro --repo . stores an absolute clone root, not the literal '.'" ;;
  *)  bad "priest-retro stored a non-absolute repo key: '${norm_stored:-<none>}'" ;;
esac
[ "$norm_stored" = "$NORM_REPO" ] \
  && ok "  and it is THIS clone, resolved rather than copied" \
  || bad "  and it is THIS clone — got '$norm_stored', want '$NORM_REPO'"

for spelling in "." "$NORM_REPO"; do
  # CAPTURED FIRST, never piped into `grep -q` — this suite runs under
  # `set -uo pipefail` and grep -q closes the pipe on match, so the producer
  # takes SIGPIPE and the PIPELINE reports 141: a successful match read as a
  # failure. The same trap this file already documents in its R59 block.
  norm_out="$(PRIEST_RETRO_LOG="$T_NORM/retro.jsonl" "$REPO/bin/priest-retro" \
       --repo "$spelling" --run "$NORM_RUN" --show 2>&1)"
  if printf '%s' "$norm_out" | grep -q 'not-determinable'; then
    ok "  priest-retro --show finds it with --repo $spelling"
  else
    bad "  priest-retro --show cannot find it with --repo $spelling — the read is not normalised"
  fi
done

# --- priest-final-review: the READ side, which was the half that was broken ----
PRIEST_FINAL_REVIEW_LOG="$T_NORM/fr.jsonl" "$REPO/bin/priest-final-review" \
  --repo . --run "$NORM_RUN" --verdict delivers \
  --note "a normalisation probe" --reviewer-model probe >/dev/null 2>&1
for spelling in "." "$NORM_REPO"; do
  norm_out="$(PRIEST_FINAL_REVIEW_LOG="$T_NORM/fr.jsonl" "$REPO/bin/priest-final-review" \
       --repo "$spelling" --run "$NORM_RUN" --show 2>&1)"
  if printf '%s' "$norm_out" | grep -q 'delivers'; then
    ok "priest-final-review --show finds the row with --repo $spelling"
  else
    bad "priest-final-review --show cannot find the row with --repo $spelling"
  fi
done

# --tally scopes on the same key. An unnormalised scope silently selects nothing
# and then reports that emptiness as a reading — a wrong number, not a missing one
# — so the property asserted is that the scope it ECHOES is the resolved clone.
norm_tally="$(PRIEST_FINAL_REVIEW_LOG="$T_NORM/fr.jsonl" "$REPO/bin/priest-final-review" \
  --repo . --tally 2>&1 | sed -n 's/^ *scoped to *: *//p' | head -1)"
[ "$norm_tally" = "$NORM_REPO" ] \
  && ok "  --tally scopes to the resolved clone, not the string it was handed" \
  || bad "  --tally scoped to '$norm_tally', want '$NORM_REPO'"

# --- the same key, in the two READERS that compare it --------------------------
# priest-report and priest-send filter stored rows on `.repo`. Scoping the fix to
# the two ledger WRITERS left both comparing an unnormalised string, and
# priest-report is the one whose symptom started the hunt: with a raw `--repo .`
# it found no final-review row and reported that as a GAP — "no G7 final review
# recorded for this run" over a run that had one. A reader that turns a spelling
# mismatch into a factual claim about the run is worse than one that errors.
#
# THIS NEEDS A REAL RUN ON DISK, and the first version of this check did not have
# one. It pointed priest-report at a branch with no `.priest/priest-crusher/<b>/STATE.json`,
# so the command died at "no run '<b>' in <repo>" long before the final-review
# lookup — and the assertion, grepping for a string neither branch prints, passed
# against the FIXED and the UNFIXED tree alike. Vacuous in both worlds, which is
# the same fail-green shape this whole block exists to pin.
#
# Two further things that version got wrong, both worth stating because they are
# what makes this one real: the gap is written into the report JSON's `gaps[]`,
# NOT to stdout, so the grep has to read the artifact; and the discriminator is
# the gap's ABSENCE once a row exists, so the fixture must record one.
NORM_CLONE="$T_NORM/clone"
mkdir -p "$NORM_CLONE/.priest/priest-crusher/feat/probe"
cat > "$NORM_CLONE/.priest/priest-crusher/feat/probe/STATE.json" <<'JSON'
{"branch":"feat/probe","phase":"done","approved":true,"effort":{"tier":"standard","risk":2},
 "gates":{"code_review":{"rounds":[]},"gate_b":{"passes":[]}},
 "followups":[],"requirements":[],"assumptions":[],"history":[]}
JSON
norm_git_ok=1
git -C "$NORM_CLONE" init -q . >/dev/null 2>&1 || norm_git_ok=0
git -C "$NORM_CLONE" config user.email t@example.invalid >/dev/null 2>&1
git -C "$NORM_CLONE" config user.name t >/dev/null 2>&1
printf 'x\n' > "$NORM_CLONE/f.txt"
git -C "$NORM_CLONE" add -A >/dev/null 2>&1
git -C "$NORM_CLONE" commit -qm init >/dev/null 2>&1 || norm_git_ok=0

if [ "$norm_git_ok" -eq 0 ]; then
  ok "priest-report repo-key check SKIPPED — could not build a git fixture here"
else
  NORM_FR="$T_NORM/report-fr.jsonl"
  # The row is written with `.` from inside the fixture clone; the writer
  # normalises it, so it lands keyed on the clone root.
  norm_out="$(cd "$NORM_CLONE" && PRIEST_FINAL_REVIEW_LOG="$NORM_FR" \
    "$REPO/bin/priest-final-review" --repo . --run feat/probe \
    --verdict delivers --note "a normalisation probe" --reviewer-model probe 2>&1)"

  # The control: with the row present, a reader that resolves the key finds it and
  # raises no gap. A reader that compares raw strings misses it and invents one.
  for norm_spelling in "." "$NORM_CLONE"; do
    norm_out="$(cd "$NORM_CLONE" && PRIEST_FINAL_REVIEW_LOG="$NORM_FR" \
      "$REPO/bin/priest-report" --repo "$norm_spelling" --run feat/probe \
      --out "$T_NORM/rep.json" 2>&1)"
    norm_gap="$(jq -r '[.gaps[]? | select(test("no G7 final review"))] | length' \
      "$T_NORM/rep.json" 2>/dev/null || printf '0')"
    if [ "$norm_gap" = "0" ]; then
      ok "priest-report --repo $norm_spelling finds the row and raises no G7 gap"
    else
      bad "priest-report --repo $norm_spelling invented a G7 gap — the scope is not normalised"
    fi
  done

  # ...and the check is not vacuous the other way: with NO row, the gap IS raised.
  norm_out="$(cd "$NORM_CLONE" && PRIEST_FINAL_REVIEW_LOG="$T_NORM/empty.jsonl" \
    "$REPO/bin/priest-report" --repo . --run feat/probe --out "$T_NORM/rep2.json" 2>&1)"
  norm_gap="$(jq -r '[.gaps[]? | select(test("no G7 final review"))] | length' \
    "$T_NORM/rep2.json" 2>/dev/null || printf '0')"
  [ "$norm_gap" = "1" ] \
    && ok "  and it DOES raise the gap when no verdict was recorded (not vacuous)" \
    || bad "  but it raises no gap even with an empty store — the check proves nothing"
fi

norm_out="$("$REPO/bin/priest-send" --repo /does/not/exist --run x --dry-run 2>&1)"
if printf '%s' "$norm_out" | grep -q 'not a directory'; then
  ok "priest-send still refuses a path that is not a directory"
else
  bad "priest-send accepted a non-directory --repo"
fi

# --- an unresolvable --repo is an ERROR, and the message names what was typed --
for norm_cmd in priest-retro priest-final-review; do
  norm_out="$("$REPO/bin/$norm_cmd" --repo /does/not/exist --run x --show 2>&1)"
  case "$norm_out" in
    *"/does/not/exist"*) ok "$norm_cmd names the path it could not resolve" ;;
    *) bad "$norm_cmd refused an unresolvable --repo without naming it: $norm_out" ;;
  esac
done
rm -rf "$T_NORM"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
