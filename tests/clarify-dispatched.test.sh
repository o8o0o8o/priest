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
has "a4: /priest hands clarify=here only when someone chose it" "$SKILL" \
  '**`clarify=here` is handed only when someone chose it.**'
if grep -qF 'The line always carries `clarify=here`' "$SKILL"; then
  bad "a4: the unconditional clarify=here is still in the protocol"
else ok "a4: the unconditional clarify=here is gone"; fi
has "a4: Phase 0b carries a clarify routing row" "$SKILL" \
  '| Clarifying questions: **answer here** · **forward as comment** |'
has "a4: a saved here is handed with basis default, nobody asked" "$SKILL" 'clarify=here clarify_basis=default'
has "a4: an answered here is handed with basis human" "$SKILL" 'clarify=here clarify_basis=human'
has "a4: no answer and no setting hands nothing" "$SKILL" 'hand **no** `clarify=`'
has "a4: the stale 'Both escalate' sentence is gone" "$SKILL" 'All three escalate **while the run is not done**'
has "a4: the workflow records the basis" "$PRE" 'source: "<human|default|unstated>"'
CONFIG="$ROOT/bin/priest-config"
eq "a4: clarify_route defaults to ask" "ask" "$(PRIEST_CONFIG=/dev/null "$CONFIG" default clarify_route 2>/dev/null)"
has "a4: clarify_route is documented" "$ROOT/docs/SETTINGS.md" '| `clarify_route` | ask,here,forward | `ask` |'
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

# Approved with an unanswered bucket on a run that is NOT done: phase1-preapproval
# no longer applies, so the hard stop must come from clarify_open.
for mut in '.approved=true | .phase="execute" | .expected_next_action="auto-continue"' \
           '.approved=true | .phase="execute" | .clarify_asked="garbage"' \
           '.approved=true | .phase="handover" | .expected_next_action="auto-continue" | .clarify_asked.questions=true' \
           '.approved=true | .phase="review" | .expected_next_action="auto-continue" | .clarify_asked.questions=0' \
           '.approved=true | .phase="review" | .expected_next_action="auto-continue" | .clarify_asked.questions={}' \
           '.approved=true | .phase="review" | .expected_next_action="auto-continue" | .clarify_asked.questions=true | .clarify_asked.answered=true'; do
  out="$(jq "$mut" "$FIX" | classify)"
  eq "a3: approved, not done, unanswered/unreadable bucket escalates ($mut)" "escalate" "$(jq -r .outcome <<<"$out")"
  eq "a3: ...as an answer-here stop ($mut)" "answer-here" "$(jq -r .evidence.kind <<<"$out")"
done
# A DONE run is not held forever: terminal/none, with the bucket reported.
for mut in '.approved=true | .phase="done" | .expected_next_action=null' \
           '.approved=true | .phase="done" | .expected_next_action=null | .clarify_asked.questions=true' \
           '.approved=true | .phase="done" | .expected_next_action=null | .clarify_asked="garbage"'; do
  out="$(jq "$mut" "$FIX" | classify)"
  eq "a3: done + unanswered bucket routes terminal ($mut)" "terminal/none" "$(jq -r '.surface+"/"+.outcome' <<<"$out")"
  eq "a3: ...and reports it ($mut)" "true" "$(jq -r .evidence.clarify_asked_unanswered <<<"$out")"
done
out="$(jq '.approved=true | .phase="done" | .expected_next_action=null' "$FIX" | classify)"
eq "a3: ...with its questions in the terminal row" "2" "$(jq '.evidence.asked_questions | length' <<<"$out")"
out="$(jq '.approved=true | .phase="execute" | .clarify_asked="garbage"' "$FIX" | classify)"
eq "a3: the approved-run stop names why an unreadable bucket is empty" "string" "$(jq -r .evidence.asked_type <<<"$out")"
out="$(jq '.approved=true | .phase="execute" | .expected_next_action="auto-continue"' "$FIX" | classify)"
eq "a3: ...and the approved-run stop carries the questions too" "2" "$(jq '.evidence.asked_questions | length' <<<"$out")"
eq "a3: ...and does not claim they were forwarded" "answer-here" "$(jq -r .evidence.kind <<<"$out")"
out="$(jq '.clarify_forward_pending={pending:true,kind:"clarify",questions:[{id:"f",text:"fwd"}]}' "$FIX" | classify)"
eq "a3: a real forward keeps its own kind" "clarify" "$(jq -r .evidence.kind <<<"$out")"
out="$(jq '.approved=true | .phase="done" | .expected_next_action=null | .clarify_asked.answered=true' "$FIX" | classify)"
eq "a3: an answered bucket does not hold a finished run" "terminal" "$(jq -r .surface <<<"$out")"
eq "a3: ...and reports nothing open" "false" "$(jq -r .evidence.clarify_asked_unanswered <<<"$out")"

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
