#!/usr/bin/env bash
# clarify-dispatched.test.sh — M6: a dispatched run skips the clarify router, and
# an answer-here stop carries its questions from state.
#
# Three halves, one per acceptance criterion:
#   1. the preamble skips Step 4a only on a handed `clarify=here`, and keeps it
#      mandatory otherwise (prose, so it is held by the exact sentences);
#   2. the classifier puts `clarify_asked` question text into a
#      phase1-preapproval stop, over a fixture STATE.json — and fails closed on
#      an approved run whose bucket is unanswered or unreadable;
#   3. AP3: nothing about the direct path moved — the router is still there with
#      no Run answers line, and every phase is still enterable by step.sh.
#
# Usage: bash tests/clarify-dispatched.test.sh

set -uo pipefail
export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
PRE="$ROOT/plugins/priest-crusher/skills/priest-crusher/references/phase-1-preamble.md"
SCHEMA="$ROOT/plugins/priest-crusher/skills/priest-crusher/references/state-schema.md"
SKILL="$ROOT/skills/priest/SKILL.md"
CLASSIFY="$ROOT/lib/classify.jq"
STEP="$ROOT/plugins/priest-crusher/hooks/step.sh"
FIX="$HERE/fixtures/clarify-asked.state.json"
pass=0; fail=0

ok()  { printf 'ok   %s\n' "$1"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$1"; fail=$((fail+1)); }
has() { if grep -qF -- "$3" "$2"; then ok "$1"; else bad "$1"; fi; }

classify() {
  jq --argjson cap 4 --argjson age_sec 9999 --argjson stale_sec 600 -f "$CLASSIFY"
}
eq() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (want [$2] got [$3])"; fi; }

echo "== 1. the router is skipped on a handed route, and only then =="
has "a1: the skip is keyed to a handed clarify=here" "$PRE" \
  'When the task input carries a `Run answers:` line with `clarify=here`'
has "a1: the skip goes straight to Step 4b-answer" "$PRE" \
  'Then do not present the router: go straight to Step 4b-answer.'
has "a1: anything else leaves Step 4a mandatory" "$PRE" \
  'Any other value, or no such line, leaves Step 4a mandatory as written'
has "a1: the settings pass does not mistake the clarify half for a row" "$PRE" \
  'A `clarify=` half on the same line is not a settings row'
has "a4: /priest hands clarify=here on every handover" "$SKILL" \
  '**The line always carries `clarify=here`**'
if grep -qF '| a stop, and **no question text** |' "$SKILL"; then
  bad "a4: the boundary table still says the stop has no question text"
else ok "a4: the boundary table no longer says the stop has no question text"; fi

echo "== 2. the Asked bucket travels with the stop =="
has "a2: Step 4b-answer writes clarify_asked before asking, on every run" "$PRE" \
  '**Write the Asked bucket to state BEFORE the `AskUserQuestion` call, on every run.**'
has "a2: the resume dispatcher reads it (a direct-path reader)" "$PRE" \
  '**No forward pending, but `clarify_asked` is unanswered**'
has "a2: the forward marker wins when both are set" "$PRE" '**The forward marker wins when both are set**'
has "a2: the schema documents the object" "$SCHEMA" '**`clarify_asked` object.**'

out="$(classify < "$FIX")"
eq "a3: the fixture stop is phase1-preapproval" "phase1-preapproval" "$(jq -r .surface <<<"$out")"
eq "a3: ...and it escalates" "escalate" "$(jq -r .outcome <<<"$out")"
eq "a3: ...carrying both questions verbatim, in order" \
  '["Should the badge show on archived pull requests too?","Is a red badge acceptable for a failed check, or must it match the theme colour?"]' \
  "$(jq -c .evidence.asked_questions <<<"$out")"

out="$(jq 'del(.clarify_asked)' "$FIX" | classify)"
eq "a3: a run from before the field still stops" "phase1-preapproval" "$(jq -r .surface <<<"$out")"
eq "a3: ...with an empty list, not invented text" "[]" "$(jq -c .evidence.asked_questions <<<"$out")"

out="$(jq '.clarify_asked = "garbage"' "$FIX" | classify)"
eq "a3: an unreadable bucket still stops" "phase1-preapproval" "$(jq -r .surface <<<"$out")"
eq "a3: ...and names why it is empty" "string" "$(jq -r .evidence.asked_type <<<"$out")"

# Approved with an unanswered bucket: phase1-preapproval no longer applies, so the
# hard stop must come from clarify_open — never an answerable class.
for mut in '.approved=true | .phase="execute" | .expected_next_action="auto-continue"' \
           '.approved=true | .phase="done" | .expected_next_action=null' \
           '.approved=true | .phase="execute" | .clarify_asked="garbage"' \
           '.approved=true | .phase="done" | .expected_next_action=null | .clarify_asked.questions=true' \
           '.approved=true | .phase="done" | .expected_next_action=null | .clarify_asked.questions=0' \
           '.approved=true | .phase="done" | .expected_next_action=null | .clarify_asked.questions={}' \
           '.approved=true | .phase="done" | .expected_next_action=null | .clarify_asked.questions=true | .clarify_asked.answered=true'; do
  out="$(jq "$mut" "$FIX" | classify)"
  eq "a3: approved + unanswered/unreadable bucket escalates ($mut)" "escalate" "$(jq -r .outcome <<<"$out")"
done
out="$(jq '.approved=true | .phase="execute" | .expected_next_action="auto-continue"' "$FIX" | classify)"
eq "a3: ...and the approved-run stop carries the questions too" "2" "$(jq '.evidence.asked_questions | length' <<<"$out")"
eq "a3: ...and does not claim they were forwarded" "answer-here" "$(jq -r .evidence.kind <<<"$out")"
out="$(jq '.clarify_forward_pending={pending:true,kind:"clarify",questions:[{id:"f",text:"fwd"}]}' "$FIX" | classify)"
eq "a3: a real forward keeps its own kind" "clarify" "$(jq -r .evidence.kind <<<"$out")"
out="$(jq '.approved=true | .phase="done" | .expected_next_action=null | .clarify_asked.answered=true' "$FIX" | classify)"
eq "a3: an answered bucket does not hold a finished run" "terminal" "$(jq -r .surface <<<"$out")"

echo "== 3. AP3: the direct path is unchanged =="
router="$(awk '/CLARIFY-ROUTER-BEGIN/{f=1} f' "$PRE")"
if grep -qF '**Step 4a — routing question (ALWAYS FIRST, MANDATORY).**' <<<"$router"; then
  ok "a5: Step 4a is still in the router block"; else bad "a5: Step 4a is gone"; fi
has "a5: the skip names the direct run as keeping the router" "$PRE" \
  '**a direct `/priest-crusher` run gets the router**'
got="$(bash "$STEP" steps | tr '\n' ' ')"
eq "a5: every phase is still enterable" \
  "define execute self-verify gate-a review gate-b handover bot-review preview external release done " "$got"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
