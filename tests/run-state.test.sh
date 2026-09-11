#!/usr/bin/env bash
# run-state.test.sh — bin/priest-run-state, against the REAL run corpus.
#
# The point of this file is the corpus, not the fixtures. docs/RUN-REVIEW.md
# finding 2 reports that the plugin's STATE.json dropped to a skeleton shape and
# that nothing noticed; the reason nothing noticed is that every shape test in
# both suites is a reader fed its own fixture. A validator tested only against
# fixtures this repo wrote reproduces that defect exactly one layer up — it would
# prove the validator agrees with itself.
#
# So the assertions below run in two halves:
#
#   1. FIXTURES — the two shapes AC2 names, pinned so a regression says which
#      field moved. Synthetic, and they are the smaller half on purpose.
#   2. THE CORPUS — every STATE.json this clone actually holds, classified. Two
#      guards, and both directions matter: a validator that accepted everything
#      would report `refused=0` and a validator that had gone too strict would
#      report `accepted=0`. Either is a broken detector that passes a
#      one-directional test.
#
# THE SKIP IS `exit 77`, NOT `exit 0`. tests/run-all.sh:156 detects a skipped file
# by exit code 77; a guard that exits 0 is counted as a PASS and `skipped_n` stays
# 0 (finding 6 — 26 of the plugin's 34 files do exactly that today). A test whose
# corpus glob is one segment wrong finds nothing, takes the empty branch, and
# would report a clean pass it never earned — so the empty branch prints the
# resolved glob and skips loudly.
#
# Usage: bash tests/run-state.test.sh

set -uo pipefail

export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"
# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
CMD="$REPO/bin/priest-run-state"
SCHEMA="$REPO/lib/schema/run-state.schema.json"
pass=0; fail=0

ok()   { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad()  { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }
check(){ if [ "$2" = "$3" ]; then ok "$1 ($3)"; else bad "$1 — want '$3', got '$2'"; fi; }

command -v jq >/dev/null 2>&1 || { echo "SKIP: jq not installed"; exit 77; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

# --- 1. the two shapes AC2 names ----------------------------------------------
# The full shape, written out rather than copied from a run, so this fixture keeps
# saying what the contract asks for even if every run on this machine is pruned.
cat > "$TMP/full.json" <<'JSON'
{
  "phase": "done",
  "estimate": { "duration_min": 104, "tokens_output": 443000, "basis": "calibrated(n=4)", "at": "2026-09-04T16:54:52Z" },
  "actuals": {
    "duration_min": null, "tokens_total": null,
    "tokens_breakdown": { "input": null, "output": null, "cache_read": null, "cache_creation": null },
    "model": "claude-opus-5[1m]", "at": "2026-09-04T18:14:43Z"
  },
  "history": [
    { "phase": "define-requirements", "at": "2026-09-04T16:50:00Z", "result": "ok", "summary": "5 requirements" },
    { "phase": "self-verify-ac", "ac": 1, "result": "pass", "at": "2026-09-04T17:10:00Z" },
    { "phase": "done", "at": "2026-09-04T18:14:43Z" }
  ],
  "gates": {
    "code_review": { "rounds": [ { "n": 1, "blockers": 0, "required": 1, "reopened": 1, "at": "2026-09-04T17:23:12Z" } ] },
    "gate_b": { "passes": [ { "n": 1, "scope": "full", "blockers": 1, "required": 1, "reopened": 2, "self_inflicted": true, "at": "2026-09-04T17:42:58Z" } ] }
  }
}
JSON
out="$("$CMD" --validate "$TMP/full.json" 2>&1)"; rc=$?
check "the full shape validates" "$rc" "0"
case "$out" in *"3 history entries"*) ok "…and the summary counts what it read" ;;
  *) bad "summary line did not report the counts: $out" ;; esac

# The skeleton, field for field as AC2 names it: `round` where `n` belongs, and a
# passes[] row with none of reopened / scope / self_inflicted.
jq '.gates.code_review.rounds = [{"round":1,"blockers":0,"required":0,"at":"2026-09-05T12:20:00Z"}]
  | .gates.gate_b.passes    = [{"pass":1,"blockers":0,"required":1,"at":"2026-09-05T12:45:00Z"}]' \
  "$TMP/full.json" > "$TMP/skeleton.json"
out="$("$CMD" --validate "$TMP/skeleton.json" 2>&1)"; rc=$?
check "the skeleton shape is refused" "$rc" "2"
for f in n reopened scope self_inflicted; do
  case "$out" in *"$f"*) ok "…naming the missing '$f'" ;;
    *) bad "refusal did not name '$f': $out" ;; esac
done

# One row good and one row skeletal is the case that actually breaks a convergence
# read — a validator checking only the first entry calls this file clean.
jq '.gates.code_review.rounds += [{"round":2,"blockers":0,"required":0,"at":"2026-09-05T13:00:00Z"}]' \
  "$TMP/full.json" > "$TMP/mixed.json"
out="$("$CMD" --validate "$TMP/mixed.json" 2>&1)"
check "a good row followed by a skeleton row is refused" "$?" "2"
case "$out" in *"entry 2 of 2"*) ok "…naming which entry" ;;
  *) bad "refusal did not identify the offending entry: $out" ;; esac

# An absent array is not an empty one: a run that never wrote rounds[] at all is
# the shape the detector cannot read, so it must not pass as "nothing to check".
jq 'del(.gates.code_review.rounds)' "$TMP/full.json" > "$TMP/norounds.json"
out="$("$CMD" --validate "$TMP/norounds.json" 2>&1)"
check "an absent rounds[] is refused, not read as empty" "$?" "2"

# estimate/actuals: the OBJECT going missing is the regression; all-null VALUES are
# the honest state (CONTRACT.md:309) and must stay valid. Both directions, because
# a validator that demanded numbers would reward a fabricated one.
jq '.estimate = null' "$TMP/full.json" > "$TMP/noest.json"
check "a null estimate object is refused" "$("$CMD" --validate "$TMP/noest.json" >/dev/null 2>&1; echo $?)" "2"
jq '.estimate = {duration_min:null, tokens_output:null, basis:null, at:null}' "$TMP/full.json" > "$TMP/nullest.json"
check "an all-null estimate is ACCEPTED — null is the honest value, never 0" \
  "$("$CMD" --validate "$TMP/nullest.json" >/dev/null 2>&1; echo $?)" "0"

# The one closed vocabulary. An out-of-vocabulary AC verdict removes an
# always-escalate hard stop, and checks[] cannot substitute for it (CONTRACT.md:222).
jq '.history[1].result = "PASS"' "$TMP/full.json" > "$TMP/badverdict.json"
out="$("$CMD" --validate "$TMP/badverdict.json" 2>&1)"
check "an AC verdict outside pass|fail|inconclusive is refused" "$?" "2"
# …while `result` on a non-AC entry is free text and must be left alone.
jq '.history[0].result = "anything at all"' "$TMP/full.json" > "$TMP/freetext.json"
check "…but result on a non-AC entry is free text" \
  "$("$CMD" --validate "$TMP/freetext.json" >/dev/null 2>&1; echo $?)" "0"

# --- the wrong TYPE, which is a different defect from the missing field ---------
# Both of these were accepted by the first implementation, and both are worse than
# the absence they resemble. Gate B found them; these fixtures are why they cannot
# come back.
#
# `reopened: null` is the sharp one. `has("reopened")` is true for an explicit null,
# so the row passed a presence check — and lib/classify.jq then coerces the null to
# 0, reads the series as [0,0,0], and parks the run as CONVERGED on data that never
# existed. An ABSENT count is UNEVALUABLE, which is honest; a null one is
# confidently wrong, which is worse than the regression this file exists to catch.
jq '.gates.code_review.rounds[0].reopened = null' "$TMP/full.json" > "$TMP/nullreopened.json"
out="$("$CMD" --validate "$TMP/nullreopened.json" 2>&1)"
check "a null reopened is refused, not read as present" "$?" "2"
case "$out" in *"a null is not an absence"*) ok "…and the message says why a null is worse than an absence" ;;
  *) bad "refusal did not explain the null: $out" ;; esac

for probe in '.gates.code_review.rounds[0].n = "one"' \
             '.gates.gate_b.passes[0].self_inflicted = "false"' \
             '.gates.gate_b.passes[0].scope = 7' \
             '.actuals.model = 7'; do
  jq "$probe" "$TMP/full.json" > "$TMP/badtype.json"
  check "wrong type refused: ${probe}" \
    "$("$CMD" --validate "$TMP/badtype.json" >/dev/null 2>&1; echo $?)" "2"
done

# ONE malformed entry used to switch OFF the AC-verdict check for the whole file:
# `test()` on a number is a hard jq error, the abort emptied the result, and an
# empty result reads exactly like "no bad verdicts". The bogus verdict below is the
# thing that must still be caught while a non-string phase sits next to it.
jq '.history = [{"phase":1,"at":"t"},{"phase":"gate-a-ac","ac":2,"result":"TOTALLY_BOGUS","at":"t"}]' \
  "$TMP/full.json" > "$TMP/poisoned.json"
out="$("$CMD" --validate "$TMP/poisoned.json" 2>&1)"
check "a non-string history phase cannot disable the verdict check" "$?" "2"
case "$out" in *"TOTALLY_BOGUS"*) ok "…the bogus verdict beside it is still named" ;;
  *) bad "the verdict check was silently skipped: $out" ;; esac

# The three vocabularies the schema deliberately leaves open. Asserted, not merely
# documented: a later reader who closes one of these turns the reference run into a
# rejection, and the comment in the schema is not what would stop them.
jq '.gates.gate_b.passes[0].scope = "re-attack"' "$TMP/full.json" > "$TMP/scope.json"
check "an off-contract passes[].scope is ACCEPTED — the enum is open by decision" \
  "$("$CMD" --validate "$TMP/scope.json" >/dev/null 2>&1; echo $?)" "0"
jq '.history += [{"phase":"gate-b-note","at":"2026-09-04T18:00:00Z"}]' "$TMP/full.json" > "$TMP/phase.json"
check "an off-ladder history[].phase is ACCEPTED — the ladder is open by decision" \
  "$("$CMD" --validate "$TMP/phase.json" >/dev/null 2>&1; echo $?)" "0"
jq '.a_key_no_schema_declares = 1' "$TMP/full.json" > "$TMP/extra.json"
check "an undeclared top-level key is ACCEPTED — this is a shape schema, not a total one" \
  "$("$CMD" --validate "$TMP/extra.json" >/dev/null 2>&1; echo $?)" "0"

# The TOP-LEVEL required fields are type-checked too, and that was the root cause's
# third site: `phase` is the only required top-level field with no nested structural
# check behind it, so a null one passed while `gates`, `history`, `estimate` and
# `actuals` were caught incidentally by the array/object checks. `phase` is the
# resume anchor and lib/classify.jq routes on it.
for probe in '.phase = null' '.phase = 7' '.gates = []'; do
  jq "$probe" "$TMP/full.json" > "$TMP/toplevel.json"
  check "wrong top-level type refused: ${probe}" \
    "$("$CMD" --validate "$TMP/toplevel.json" >/dev/null 2>&1; echo $?)" "2"
done

# --- --help prints the whole contract and none of the code ---------------------
# The header has grown twice and the usage() line range had to follow it twice. A
# number maintained by hand beside prose it describes is one that goes stale between
# the edit and the next reader; this asserts the two ends instead.
help_out="$("$CMD" --help 2>&1)"
case "$help_out" in
  *"priest-run-state — does a run's STATE.json"*) ok "--help starts at the header's first line" ;;
  *) bad "--help does not begin with the header: $(printf '%s' "$help_out" | head -1)" ;;
esac
case "$help_out" in
  *"Exit 0 = the shape holds"*) ok "…and reaches its last line" ;;
  *) bad "--help is truncated before the end of the header" ;;
esac
case "$help_out" in
  *"set -uo pipefail"*|*"priest_self()"*) bad "--help spills past the header into the code" ;;
  *) ok "…and stops there, without spilling into the code" ;;
esac

# --- read-only in fact, not by assertion --------------------------------------
before="$(shasum -a 256 < "$TMP/full.json")"
"$CMD" --validate "$TMP/full.json" >/dev/null 2>&1
check "the validator does not touch the file it read" "$(shasum -a 256 < "$TMP/full.json")" "$before"

# --- 2. the real corpus --------------------------------------------------------
# The clone root is the parent of the git common dir, so this resolves identically
# from the main checkout and from any linked worktree — which matters, because every
# priest-crusher run lives in a worktree and the suite is run from whichever one you are in.
COMMON="$(git -C "$REPO" rev-parse --git-common-dir 2>/dev/null)"
case "$COMMON" in /*) ;; *) COMMON="$REPO/$COMMON" ;; esac
CLONE="$(cd -P "$(dirname "$COMMON")" && pwd 2>/dev/null)" || CLONE=""
# EVERY LAYOUT, READ FROM THE LIBRARY RATHER THAN SPELLED HERE. The run root has
# moved twice (`.crusher/` -> `.priest/crusher/` -> `.priest/priest-crusher/`) and
# `PRIEST_RUN_LAYOUTS` in lib/priest-lib.sh is the one place that knows all three.
#
# THIS EXACT DRIFT ALREADY HAPPENED ONCE, and it is why the list is sourced now
# instead of written out: the rename that introduced the third layout rewrote this
# glob to the newest one, while every run on the machine was still sitting in the
# previous layout — so the corpus half of this file skipped, announced "no run
# corpus in this clone", and asserted nothing against real state. A single-layout
# glob in the suite that validates real runs is the same bug as a single-layout
# reader in the code, and it fails the same way: quietly, as an empty population.
# shellcheck source=../lib/priest-lib.sh
. "$REPO/lib/priest-lib.sh" 2>/dev/null || true
LAYOUTS=( ${PRIEST_RUN_LAYOUTS[@]+"${PRIEST_RUN_LAYOUTS[@]}"} )
[ "${#LAYOUTS[@]}" -gt 0 ] || LAYOUTS=(".priest/priest-crusher" ".priest/crusher" ".crusher")
GLOB="$(printf '%s ' "${LAYOUTS[@]/#/$CLONE/.claude/worktrees/*/}")"

states=()
if [ -n "$CLONE" ]; then
  for layout in "${LAYOUTS[@]}"; do
    for s in "$CLONE"/.claude/worktrees/*/"$layout"/*/*/STATE.json; do
      [ -f "$s" ] && states+=("$s")
    done
  done
  for s in "$CLONE"/.priest/priest-crusher/*/*/STATE.json; do [ -f "$s" ] && states+=("$s"); done
fi

if [ "${#states[@]}" -eq 0 ]; then
  # Loud, and it prints the glob. A pattern one segment wrong finds nothing and
  # looks exactly like a clone with no runs — that ambiguity is what turns a
  # broken test into a green one.
  printf 'no run corpus found. Resolved glob:\n  %s\n' "$GLOB"
  printf 'If this clone HAS priest-crusher runs, the glob is wrong — that is a bug in this test, not an empty corpus.\n'
  printf '\n%d passed, %d failed\n' "$pass" "$fail"
  # A failed fixture is a failure, not a skip: the corpus half being unreachable
  # does not excuse the half that ran.
  [ "$fail" -eq 0 ] || exit 1
  # The announcement sits immediately above its exit, per the exit-77 skip convention
  # — the sweep reads the `exit` on the guard's own line or the next one, and a skip
  # whose exit is four lines away is one a reader cannot check at a glance either.
  echo "SKIP: no priest-crusher run corpus in this clone"; exit 77
fi

# EXIT 2 IS A REFUSAL; EXIT 1 IS "COULD NOT CHECK", AND CONFLATING THEM IS HOW THIS
# GUARD PASSES HAVING CHECKED NOTHING. Branching on any non-zero counted a missing
# jq, an unreadable schema or a vanished state file as `refused` — so a corpus that
# failed environmentally end to end would report `refused > 0`, satisfy the
# discrimination guard below, and print "the required lists discriminate" about a
# validator that had discriminated nothing. The third bucket is what makes the guard
# mean what it says.
accepted=0; refused=0; errored=0; refused_names=""; errored_names=""
label_of() { printf '%s/%s' "$(basename "$(dirname "$(dirname "$1")")")" "$(basename "$(dirname "$1")")"; }
for s in "${states[@]}"; do
  "$CMD" --validate "$s" >/dev/null 2>&1
  case $? in
    0) accepted=$((accepted+1)) ;;
    2) refused=$((refused+1)); refused_names="$refused_names $(label_of "$s")" ;;
    *) errored=$((errored+1)); errored_names="$errored_names $(label_of "$s")" ;;
  esac
done

printf 'corpus: %d run states — %d accepted, %d refused, %d could-not-check\n' \
  "${#states[@]}" "$accepted" "$refused" "$errored"
[ "$refused" -eq 0 ] || printf 'refused:%s\n' "$refused_names"
[ "$errored" -eq 0 ] && ok "no run state failed for an environmental reason" \
                     || bad "could not check:$errored_names — neither accepted nor refused, and counting them either way misreports the guards below"

# The two guards. Neither is redundant: they fail on opposite defects, and a
# validator with a wrong required list passes whichever one you leave out.
[ "$accepted" -gt 0 ] && ok "some real run state is ACCEPTED ($accepted) — the required lists are not over-strict" \
                      || bad "every real run state was refused — the required lists demand fields no run writes"
[ "$refused" -gt 0 ]  && ok "some real run state is REFUSED ($refused) — the required lists discriminate" \
                      || bad "every real run state was accepted — this validator detects nothing, which is the defect it exists to catch"

# The reference run named by the acceptance criterion, when it is still on disk.
# Named rather than assumed: priest-crusher-gc reclaims worktrees, and a pruned reference
# is a criterion that can no longer be verified — which is a different thing from
# one that fails, and is reported as such rather than quietly skipped.
REF="$CLONE/.claude/worktrees/feat-progress-elapsed-tokens/.priest/priest-crusher/feat/progress-elapsed-tokens/STATE.json"
if [ -f "$REF" ]; then
  "$CMD" --validate "$REF" >/dev/null 2>&1 \
    && ok "the reference run feat/progress-elapsed-tokens validates" \
    || bad "the reference run feat/progress-elapsed-tokens was REFUSED — it is the shape this schema exists to hold as correct"
else
  printf 'note: the reference run is no longer on disk; its half of AC2 is unverifiable here, not passing.\n'
fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
