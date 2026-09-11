#!/usr/bin/env bash
# Focused test for the ROUND HYGIENE block in enforce-gates.sh.
#
# WHY THIS SUITE EXISTS. Two fields bound the review loops, and a 28-run corpus says
# both drift because nothing read them:
#
#   - `gates.code_review.rounds[].reopened` was absent on 16 of 115 rows. All 16 came
#     from three runs that wrote an INVENTED row shape — `{round, blockers, required,
#     at, summary}` — instead of the documented `{n, ..., reopened, via, diff_sha, ...}`.
#     Absence fails closed, so no run was mis-advanced; but the convergence test
#     compares a count it does not have, so Phase 4's only in-loop bound was disarmed
#     for the whole of those runs.
#   - `gates.gate_b.passes[].scope` was off-vocabulary on 29 of 53 rows: `full` and
#     `delta` 9 each (the Step-1 delta-scoping vocabulary, written into the Step-3
#     field), plus `re-attack`, `re-gate`, `regate`. This one does NOT fail closed —
#     Step 3 counts the passes recorded for THIS scope, so an unrecognised value is a
#     scope with zero passes spent and the cap never binds. Seven runs went over cap.
#
# The contrast that motivated a hook check rather than firmer prose: `via` lives in the
# same row shape and is populated on 89 of 115 rows, because `record-outcome.sh` and
# `priest-crusher-stats.sh` READ it. The two fields nothing reads are the two that drift.
#
# WHAT IS ASSERTED HERE: presence, type and vocabulary — never whether a value is
# CORRECT. A wrong `reopened` is a judgment error no hook can see; an absent one is a
# contract breach it can. Legacy tolerance is asserted in both directions, because a
# check that blocked runs predating either contract would be worse than the drift.
#
# Usage: tests/round-hygiene.test.sh   Exit 0 = all passed.

set -uo pipefail

# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HOOKS="$(cd "$(dirname "${BASH_SOURCE[0]}")/../hooks" && pwd)"
GATE="$HOOKS/enforce-gates.sh"

for tool in git jq; do
  command -v "$tool" >/dev/null 2>&1 || { echo "SKIP: $tool not installed (required by the hook under test)"; exit 77; }
done
[ -f "$GATE" ] || { echo "FAIL: $GATE missing"; exit 1; }

PASS=0; FAIL=0
expect(){ if [ "$2" = "$3" ]; then PASS=$((PASS+1)); printf '  PASS  %-58s (%s)\n' "$1" "$2"
  else FAIL=$((FAIL+1)); printf '  FAIL  %-58s got=%s want=%s\n' "$1" "$2" "$3"; fi; }
has(){ case "$1" in *"$2"*) echo yes ;; *) echo no ;; esac; }

DIFF_FLAGS='--no-color --no-ext-diff --no-textconv --no-renames --diff-algorithm=myers --src-prefix=a/ --dst-prefix=b/'
# Pin the suite's copy of the flags to the hook's, exactly as the hygiene suite does:
# a one-sided edit would otherwise leave this suite passing against a formula the hook
# no longer uses.
HOOK_FLAGS="$(grep -m1 "^DIFF_FLAGS=" "$GATE" | sed "s/^DIFF_FLAGS='//; s/'\$//")"

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
cd "$T"
git init -q
git config user.email t@t.t
git config user.name t
git checkout -q -b feat/widget
mkdir -p src
printf 'export const n = 1;\n' > src/app.js
git add -A
git commit -qm init
BASE="$(git rev-parse HEAD)"
printf '.priest/priest-crusher/\n' >> .git/info/exclude
SD=".priest/priest-crusher/feat/widget"; mkdir -p "$SD"; ST="$T/$SD/STATE.json"

COMMIT='{"tool_input":{"command":"git commit -m wip"}}'
gate(){ printf '%s' "$COMMIT" | CLAUDE_PROJECT_DIR="$T" bash "$GATE" >/dev/null 2>&1; echo $?; }
gerr(){ printf '%s' "$COMMIT" | CLAUDE_PROJECT_DIR="$T" bash "$GATE" 2>&1 >/dev/null; }
sha(){ git diff $DIFF_FLAGS "$BASE" | git hash-object --stdin; }
setstate(){ local tmp; tmp="$(jq "$1" "$ST")"; printf '%s' "$tmp" > "$ST"; }
repin(){ setstate "$(printf '.gates.code_review.reviewed_diff_sha="%s"' "$(sha)")"; }

# A fully-green run carrying NEITHER array — i.e. a run predating both contracts. Any
# exit 2 below is attributable to the round-hygiene block alone.
mkstate(){
  cat > "$ST" <<EOF
{"approved":true,"phase":"handover","expected_next_action":"auto-continue","base":"$BASE",
 "effort":{"tier":"standard"},"iteration":{"fix":1,"review":1},
 "gates":{"code_review":{"passed":true,"tool":"skill:priest-crusher-code-review",
   "clean_pass_after_last_fix":true,"reviewed_diff_sha":""},
  "gate_b":{"passed":true}}}
EOF
  printf 'export const n = 2;\n' > src/app.js
  repin
}

GOOD_ROUND='{"n":1,"blockers":0,"required":0,"reopened":0,"via":"subagent","diff_sha":"abc","at":"2026-01-01T00:00:00Z"}'
GOOD_PASS='{"n":1,"scope":"main","blockers":0,"required":0,"followups":0,"reopened":0,"at":"2026-01-01T00:00:00Z"}'

echo "================ baseline + legacy tolerance ================"
expect "suite's DIFF_FLAGS copy matches the hook's"        "$HOOK_FLAGS" "$DIFF_FLAGS"
mkstate
expect "no rounds[] and no passes[] key -> ALLOWED"        "$(gate)" "0"
mkstate; setstate '.gates.code_review.rounds=[] | .gates.gate_b.passes=[]'
expect "both arrays present but EMPTY -> ALLOWED"          "$(gate)" "0"
mkstate; setstate ".gates.code_review.rounds=[$GOOD_ROUND] | .gates.gate_b.passes=[$GOOD_PASS]"
expect "well-formed rounds[] and passes[] -> ALLOWED"      "$(gate)" "0"

echo "================ rounds[].reopened ================"
mkstate; setstate ".gates.code_review.rounds=[$GOOD_ROUND, {\"n\":2,\"blockers\":0,\"required\":0,\"via\":\"subagent\"}]"
expect "a row with reopened ABSENT -> BLOCKED"             "$(gate)" "2"
E="$(gerr)"
expect "  ...names the offending row index"                "$(has "$E" 'rounds[1]')" "yes"
expect "  ...reports the value as absent"                  "$(has "$E" 'reopened="absent"')" "yes"
expect "  ...names the convergence test it disarms"        "$(has "$E" 'convergence test')" "yes"
expect "  ...prints the documented row shape"              "$(has "$E" 'n, blockers, required, reopened')" "yes"
expect "  ...carries a runnable repair snippet"            "$(has "$E" 'jq')" "yes"

# The real corpus shape: `round`/`summary` instead of `n`/`reopened`. This is the case
# the whole block exists for — three runs, 16 rows, and nothing ever objected.
mkstate; setstate '.gates.code_review.rounds=[{"round":1,"blockers":0,"required":0,"at":"2026-01-01T00:00:00Z","summary":"clean"}]'
expect "the invented {round,summary} shape -> BLOCKED"     "$(gate)" "2"
expect "  ...calls the invented shape out by name"         "$(has "$(gerr)" 'invented shape')" "yes"

mkstate; setstate '.gates.code_review.rounds=[{"n":1,"reopened":"none"}]'
expect "reopened present but a STRING -> BLOCKED"          "$(gate)" "2"
mkstate; setstate '.gates.code_review.rounds=[{"n":1,"reopened":null}]'
expect "reopened present but null -> BLOCKED"              "$(gate)" "2"
mkstate; setstate '.gates.code_review.rounds=["not-an-object"]'
expect "a non-object row -> BLOCKED"                       "$(gate)" "2"
mkstate; setstate '.gates.code_review.rounds=[{"n":1,"reopened":3}]'
expect "reopened numeric and non-zero -> ALLOWED"          "$(gate)" "0"

echo "================ passes[].scope vocabulary ================"
for s in main regate:docs regate:merge regate:bot-fix regate:release; do
  mkstate; setstate ".gates.gate_b.passes=[{\"n\":1,\"scope\":\"$s\",\"reopened\":0}]"
  expect "scope=$s -> ALLOWED"                             "$(gate)" "0"
done
# The five values actually observed in the corpus, none of them legal.
for s in full delta re-attack re-gate regate; do
  mkstate; setstate ".gates.gate_b.passes=[{\"n\":1,\"scope\":\"$s\",\"reopened\":0}]"
  expect "scope=$s (observed in corpus) -> BLOCKED"        "$(gate)" "2"
done
E="$(mkstate; setstate '.gates.gate_b.passes=[{"n":1,"scope":"full","reopened":0}]'; gerr)"
expect "  ...prints the legal vocabulary"                  "$(has "$E" 'main, regate:docs, regate:merge')" "yes"
expect "  ...explains that the cap stops binding"          "$(has "$E" 'cap never binds')" "yes"
expect "  ...says full/delta belong to Step 1"             "$(has "$E" 'Step-1 delta-scoping vocabulary')" "yes"
expect "  ...names the offending row index"                "$(has "$E" 'passes[0]')" "yes"

# An ABSENT scope is legacy-tolerated: the field postdates the earliest passes[] rows,
# and blocking on absence would refuse a commit to a run that predates the vocabulary.
mkstate; setstate '.gates.gate_b.passes=[{"n":1,"reopened":0}]'
expect "scope ABSENT (legacy row) -> ALLOWED"              "$(gate)" "0"

echo "================ passes[].reopened ================"
mkstate; setstate '.gates.gate_b.passes=[{"n":1,"scope":"main"}]'
expect "passes row with reopened absent -> BLOCKED"        "$(gate)" "2"
mkstate; setstate '.gates.gate_b.passes=[{"n":1,"scope":"main","reopened":"1"}]'
expect "passes row with reopened a STRING -> BLOCKED"      "$(gate)" "2"

echo "================ review findings, pinned ================"
# Each assertion below pins a defect the review pass caught in this block's FIRST
# version. They are kept because a regression here is silent: the check still blocks,
# so only the message degrades, and a degraded message is exactly what an operator has
# to act on.

# (1) The scope vocabulary was written twice — a jq array and a prose list two lines
# apart. It is now derived into both from one shell variable. Assert every member
# reaches the message, so a member added to the list can never go unannounced.
mkstate; setstate '.gates.gate_b.passes=[{"n":1,"scope":"full","reopened":0}]'
E="$(gerr)"
for s in main regate:docs regate:merge regate:bot-fix regate:release; do
  expect "  message announces legal scope $s"             "$(has "$E" "$s")" "yes"
done

# (2) The repair snippet carried a literal `<i>` placeholder while the hook already knew
# the index. Assert the emitted command names the real row and leaves no placeholder.
mkstate; setstate '.gates.code_review.rounds=[{"n":1,"reopened":0},{"n":2}]'
E="$(gerr)"
expect "repair command carries the real row index"        "$(has "$E" 'rounds[1].reopened = <count>')" "yes"
expect "  ...and leaves no <i> placeholder"               "$(has "$E" 'rounds[<i>]')" "no"
expect "  ...and does not name the clean row 0"           "$(has "$E" 'rounds[0].reopened = <count>')" "no"

# (3) `\x27` is not a jq escape (only shell printf's). The first version used it inside
# the jq PROGRAM, so jq failed to compile and the fail-closed arm blocked EVERY run —
# including well-formed ones. The "well-formed -> ALLOWED" cases above are the real
# guard; this asserts the symptom directly so a reintroduction is unambiguous.
mkstate; setstate ".gates.code_review.rounds=[$GOOD_ROUND] | .gates.gate_b.passes=[$GOOD_PASS]"
expect "well-formed run does NOT hit the unreadable arm"  "$(has "$(gerr)" '<unreadable>')" "no"

# (4) A non-object row was offered `jq .rounds[i].reopened = <count>`, which errors on a
# string. It must get an instruction that can actually be carried out instead.
mkstate; setstate '.gates.code_review.rounds=["junk"]'
E="$(gerr)"
expect "non-object row is named as such"                  "$(has "$E" 'the row is not an object (found string)')" "yes"
expect "  ...and is NOT handed an inapplicable jq"        "$(has "$E" 'rounds[0].reopened = <count>')" "no"

echo "================ container type + non-string scope ================"
# All four pinned here came from the fresh-context review pass, and every one was a
# real bypass in the first version — a row that should have blocked and did not.

# (a) jq's index() does a SUBSEQUENCE search when the needle is an array, so a
# vocabulary member wrapped in an array read as "found". This is the original
# "cap never binds" bug in a new shape, so it is pinned per offending value.
for bad in '["main"]' '["regate:docs","regate:merge"]' '["regate:release"]'; do
  mkstate; setstate ".gates.gate_b.passes=[{\"n\":1,\"scope\":$bad,\"reopened\":0}]"
  expect "scope=$bad (array needle) -> BLOCKED"            "$(gate)" "2"
done
for bad in '5' 'true' '{}' '[]' 'null'; do
  mkstate; setstate ".gates.gate_b.passes=[{\"n\":1,\"scope\":$bad,\"reopened\":0}]"
  # `null` is the one that must be ALLOWED: an absent-or-null scope is the legacy row.
  want=2; [ "$bad" = "null" ] && want=0
  expect "scope=$bad -> $([ $want = 2 ] && echo BLOCKED || echo ALLOWED)" "$(gate)" "$want"
done

# (b) An explicit null must NOT inherit the legacy pass: legacy is a MISSING key.
for c in "code_review rounds" "gate_b passes"; do
  set -- $c
  mkstate; setstate ".gates.$1.$2=null"
  expect "$1.$2 = null (corrupt, not legacy) -> BLOCKED"   "$(gate)" "2"
done

# (c) A wrong container type must be named as such. `passes` as a NUMBER is not
# hypothetical — one run in the corpus that motivated this block carries exactly that.
mkstate; setstate '.gates.gate_b.passes=0'
expect "passes = 0 (number, seen in the corpus) -> BLOCKED" "$(gate)" "2"
E="$(gerr)"
expect "  ...names the wrong type"                         "$(has "$E" 'is a number, not an array')" "yes"
expect "  ...says legacy means a MISSING key"              "$(has "$E" 'MISSING key')" "yes"
mkstate; setstate '.gates.code_review.rounds={}'
expect "rounds = {} (object, not array) -> BLOCKED"        "$(gate)" "2"
mkstate; setstate '.gates.code_review.rounds="abc"'
expect "rounds = \"abc\" (string) -> BLOCKED"             "$(gate)" "2"
expect "  ...names the type instead of <unreadable>"       "$(has "$(gerr)" 'is a string, not an array')" "yes"

echo "================ the block is scoped to commits ================"
# A non-commit command must be untouched, or the check would fire on every Bash call.
mkstate; setstate '.gates.code_review.rounds=[{"round":1,"summary":"bad"}]'
NONCOMMIT='{"tool_input":{"command":"git status"}}'
rc="$(printf '%s' "$NONCOMMIT" | CLAUDE_PROJECT_DIR="$T" bash "$GATE" >/dev/null 2>&1; echo $?)"
expect "malformed rows + non-commit command -> ALLOWED"    "$rc" "0"

echo ""
echo "================ SUMMARY: $PASS passed, $FAIL failed ================"
[ "$FAIL" -eq 0 ]
