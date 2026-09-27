#!/usr/bin/env bash
# shellcheck disable=SC2016
# ^ FILE-WIDE, and it must sit before the first command to be file-wide (a directive
#   after `set -uo pipefail` binds only to the next command — measured, that was the
#   first attempt and it left 4 findings standing).
#   Every quoted string in this file is a grep PATTERN, not a shell expression, and
#   several contain backticks because the spec prose they match is Markdown. Single
#   quotes are therefore mandatory: expansion is exactly what must not happen.
# generic-check-floor.test.sh — the INCONCLUSIVE floor over the GENERIC quality checks.
#
# NOT tests/void-floor.test.sh (deleted), which guards a different thing that shares the word
# "floor": priest's Q4 verification-floor READING (USE-CASES §6.2). This file guards
# the priest-crusher plugin's contract for a quality check that could not be executed.
#
# WHY IT LIVES IN priest/tests/ RATHER THAN plugins/priest-crusher/tests/.
# `tests/run-all.sh:41` globs only `"$HERE"/*.test.sh` — priest's own suite. The
# plugin directory holds 36 test files and no runner, and nothing executes them:
# measured at the base of this change, 32 passed and 4 failed and no automated path
# reported it. An assertion placed there would be a comment with syntax. Precedent
# for asserting on plugin spec from here: tests/priest-ripper.test.sh (which also checks an
# AP3 property the same way).
#
# WHAT THIS FILE DOES NOT COVER, so its silence is not read as coverage (R3).
# Every assertion below is a grep over spec prose. That proves the contract is
# WRITTEN; it cannot prove a run HONOURS it, because the floor has no mechanical
# enforcement — the plugin says so itself ("The floor is prose the model must
# honor", skills/priest-crusher/SKILL.md). Runtime behaviour needs a live /priest-crusher run.
# The mutation proof in artifacts/mutation-proof.txt shows each assertion is live —
# it goes red when the literal it guards is broken — which closes the vacuous-guard
# failure but not the case where prose and test share one misreading.
#
# Usage: bash tests/generic-check-floor.test.sh   (needs grep)
# Exit 0 = all assertions passed.

set -uo pipefail

# Settings isolation, for the same reason every other suite here does it: priest
# resolves settings from a config file when the env var is unset, and a suite that
# let that be the developer's real file would pass or fail on their configuration.
export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"
# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$HERE/.."

VERIFY="$ROOT/plugins/priest-crusher/skills/priest-crusher-verify/SKILL.md"
GATES="$ROOT/plugins/priest-crusher/skills/priest-crusher/references/phase-3-gates.md"
SPINE="$ROOT/plugins/priest-crusher/skills/priest-crusher/SKILL.md"

pass=0; fail=0

has() {  # file pattern desc
  if grep -q "$2" "$1" 2>/dev/null; then
    printf 'ok   %s\n' "$3"; pass=$((pass+1))
  else
    printf 'FAIL %s — pattern not found: %s\n' "$3" "$2"; fail=$((fail+1))
  fi
}
hasnt() {  # file pattern desc
  if grep -q "$2" "$1" 2>/dev/null; then
    printf 'FAIL %s — pattern present and must not be: %s\n' "$3" "$2"; fail=$((fail+1))
  else
    printf 'ok   %s\n' "$3"; pass=$((pass+1))
  fi
}
count_is() {  # file pattern want desc
  local got; got="$(grep -c "$2" "$1" 2>/dev/null || printf 0)"
  if [ "$got" -eq "$3" ]; then
    printf 'ok   %s\n' "$4"; pass=$((pass+1))
  else
    printf 'FAIL %s — got %s want %s for: %s\n' "$4" "$got" "$3" "$2"; fail=$((fail+1))
  fi
}

for f in "$VERIFY" "$GATES" "$SPINE"; do
  [ -f "$f" ] || { printf 'FAIL missing spec file: %s\n' "$f"; exit 1; }
done

echo "================ R1 — the vocabulary has a fourth state ================"

# The state itself must exist in the skill that owns the vocabulary.
has "$VERIFY" 'INCONCLUSIVE' 'R1: the verify skill names INCONCLUSIVE at all'

# The bare two-value instruction must be GONE. This is the exact literal that let
# the motivating defect through: "Report pass/fail for each." with no third state.
hasnt "$VERIFY" '^- Report pass/fail for each\.$' \
  'R1: the bare two-value instruction is gone'

# INCONCLUSIVE and NOT CONFIGURED must be distinguished, not conflated. A file that
# merely mentioned both would pass a looser check; require the distinction to be
# stated, since conflating them is the specific error.
has "$VERIFY" 'no such command exists' \
  'R1: NOT CONFIGURED is defined as no such command existing'
has "$VERIFY" 'could not be executed' \
  'R1: INCONCLUSIVE is defined as the command existing but not running'
has "$VERIFY" 'opposites' \
  'R1: the two absences are stated to be opposites, not neighbours'

# The zero-exit trap. A check can exit 0 having inspected nothing; without this the
# vocabulary exists and still reads a no-op as a pass.
has "$VERIFY" 'NEVER a PASS' \
  'R1: a command exiting early without doing work is never a PASS'
has "$VERIFY" 'inspected nothing is INCONCLUSIVE' \
  'R1: a zero exit code over nothing inspected is INCONCLUSIVE'

# All three reported rows must carry the four states, not just one of them. Anchored
# per row rather than by a single grep-anywhere, so widening one row cannot mask
# two unchanged ones (PROCESS-RULES: first-match anchors break on a second match).
for row in Lint Build Tests; do
  has "$VERIFY" "^- ${row}: PASS / FAIL / INCONCLUSIVE / NOT CONFIGURED" \
    "R1: the ${row} row reports all four states"
done

# The evidence must let a later reader tell the two failure shapes apart.
has "$VERIFY" 'ran and failed' \
  'R1: evidence must distinguish "ran and failed" from "never ran"'

echo "================ R2 — the blocking clause, on the GATE FLAG ================"

has "$GATES" 'GENERIC quality checks too' \
  'R2: the floor is extended to the generic checks explicitly'

# The blocking must be worded on the gate flag. This is the load-bearing assertion:
# the whole design turns on NOT routing the block through checks[].result.
has "$GATES" 'blocks `gates.self_verify.passed` exactly like a `fail`' \
  'R2: the block is worded on gates.self_verify.passed'

# Both resolution paths, named. One without the other is either a deadlock or a
# silent green.
has "$GATES" 'Verify now' 'R2: the verify-now resolution path is named'
has "$GATES" 'Explicitly descope' 'R2: the explicit-descope resolution path is named'
has "$GATES" 'no third way' 'R2: no third resolution is admitted'

# A generic check has no requirements[] row, so the AC descope mechanism does not
# reach it. Without this the descope path is unimplementable and the rule deadlocks.
has "$GATES" 'descoped-by-user' \
  'R2: a descoped generic check has a recorded marker of its own'
has "$GATES" 'may be set only when every generic quality check' \
  'R2: the gate precondition is stated positively'
has "$GATES" 'cannot deadlock' \
  'R2: the anti-deadlock argument is stated'

# The over-block guard. Without this carve-out the INCONCLUSIVE definition reads onto
# every check the tier never asked for — `build` is not in STANDARD's scope — and
# would block the gate on every run below HEAVY. Found in review; the failure it
# prevents is worse than the one the clause fixes.
has "$GATES" 'does not ask for is NOT inconclusive' \
  'R2: an out-of-tier-scope check is excluded from inconclusive'
has "$GATES" 'was in this tier.s scope, was attempted' \
  'R2: inconclusive requires the check to have been attempted in scope'
has "$GATES" 'HEAVY run, where `build` was in scope' \
  'R2: and the motivating HEAVY case still blocks'

# The negative half, in BOTH directions. checks[].result must never become the
# blocking signal — that route is pinned shut and was a dead detector once already.
#
# ORDER-INSENSITIVE, deliberately. The first version of this was
# `blocks.*checks\[\]\.result`, which required "blocks" to precede the pattern on
# one line — so a future clause phrased `checks[].result` blocks the gate` would
# violate the contract and still pass. That is docs/PROCESS-RULES.md's own harvested
# rule ("first-match anchors and grep-anywhere checks break the day a second match
# appears") landing on this very file, one section after its header cites it. Both
# orderings are now checked.
#
# WHAT THESE THREE DO NOT COVER, stated so their silence is not read as coverage.
# They are a DENYLIST OF PHRASINGS, and a denylist of phrasings cannot terminate —
# the same argument docs/COST.md §5 records as the partial-enumeration defect, and
# the same bound skills/priest-ripper/SKILL.md states about its own fog check. Measured, not
# assumed: after the three were added, both of these were injected into the clause
# file and the suite stayed green at 38/38 —
#   "the gate reads `checks[].result` to decide."
#   "route the block through `checks[].result` instead."
# ("block" singular defeats the `blocks` pattern; "reads" is not in the list at all.)
# So these three catch the phrasings actually seen, and are a tripwire rather than a
# proof. The guarantee that does hold is the POSITIVE one just above — the clause must
# name `gates.self_verify.passed` as what blocks — plus the explicit prohibition
# asserted below. A spec carrying both that positive statement and a
# checks[].result-blocking clause is self-contradictory, and catching a contradiction
# a human wrote deliberately is a review's job, not a grep's.
hasnt "$GATES" 'blocks.*`checks\[\]\.result`' \
  'R2: no clause makes checks[].result the blocking signal (blocks-first)'
hasnt "$GATES" '`checks\[\]\.result`[^.]*blocks' \
  'R2: nor with the words the other way round (result-first)'
hasnt "$GATES" '`checks\[\]\.result`[^.]*is the signal' \
  'R2: nor phrased as checks[].result being the signal'
has "$GATES" 'do not make `checks\[\]\.result` the signal' \
  'R2: the clause forbids checks[].result as the signal in so many words'
has "$GATES" 'result: "info"' \
  'R2: an inconclusive generic check records info in checks[], preserving the pin'

# The advance condition must have been tightened. Its old wording admitted any
# non-PASS state by silence.
hasnt "$GATES" 'tasks COMPLETE + all quality checks PASS' \
  'R2: the old advance condition wording is gone'
has "$GATES" 'every generic quality check PASS, NOT CONFIGURED, or an INCONCLUSIVE' \
  'R2: the advance condition names the three clearing states'

# The :97 sentence quotes what a REPORT might wrongly say and must survive; a blind
# find-and-replace across the file would have destroyed it.
has "$GATES" "report says \"all quality checks PASS\"" \
  'R2: the report-quotation sentence was not collaterally rewritten'

echo "================ the autonomous-mode hard stop (J1) ================"

has "$SPINE" 'Three hard stops survive autonomous mode' \
  'J1: the spine names three hard stops, not two'
has "$SPINE" 'unresolved INCONCLUSIVE generic quality check' \
  'J1: the third stop is the unresolved inconclusive generic check'
has "$GATES" 'survives `autonomy: autonomous`' \
  'J1: the clause claims autonomous survival too'
# :524 is the Phase-1 plan-approval branch. A Phase-3 check cannot exist there, so
# it must NOT have been swept along.
has "$SPINE" 'two mandatory exceptions' \
  'J1: the Phase-1 plan-approval exception list was left alone'

echo "================ the scope boundary (J2) ================"

# The boundary moved: priest's classifier now routes on the stop (M5), so the
# clause states that, and that the plugin still blocks its own gate (AP3).
has "$GATES" 'A dispatcher routes on it too' \
  'J2: the dispatcher boundary is stated, not left to inference'
has "$GATES" 'The plugin still blocks its own gate' \
  'J2: the plugin keeps its own stop without a dispatcher (AP3)'

echo "================ R3 — the pin the design must not break ================"

# priest-contract-drift pins this literal precisely so checks[] stays unusable as a
# signal. classify.jq once read checks[].result == "inconclusive" and it was a dead
# detector. If this count reaches 0, that design has been silently resurrected.
count_is "$SPINE" 'result: "info"' 1 \
  'R3: the checks[]-stays-unusable pin survives in the spine'

# AP3: the plugin must not be made to require a dispatcher.
has "$GATES" 'typed directly with no dispatcher in the loop' \
  'AP3: the clause states the direct-invocation path still works'

echo
printf 'PASS=%d FAIL=%d\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
