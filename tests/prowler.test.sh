#!/usr/bin/env bash
# prowler.test.sh — the priest-prowler stage: its skill, its schema, its install.
#
# WHAT THIS HOLDS AND WHAT IT CANNOT. The stage is prose a model executes, so the
# skill's behavioural rules — "never read the plan", "write nothing but the
# artifact", "tear down in reverse" — are held here only as STATEMENTS the skill
# must make. That a model then obeys them is held by review, not by this file.
#
# The schema half is mechanical. No JSON-schema executor ships in this repo, so the
# rule that a leftover (or an unverified teardown) stops a rung passing is checked
# by a jq predicate that reads its verdict values OUT of the schema's own
# `$defs/rung.allOf`, and is run against fixtures that must be rejected. Edit the
# rule in the schema and the predicate moves with it.
#
# Usage: bash tests/prowler.test.sh

set -uo pipefail

export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
SKILL="$REPO/skills/priest-prowler/SKILL.md"
SCHEMA="$REPO/lib/schema/prowler-report.schema.json"
pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }
finish() { printf '\n%d passed, %d failed\n' "$pass" "$fail"; [ "$fail" -eq 0 ]; exit $?; }

command -v jq >/dev/null 2>&1 || { echo "SKIP: jq not installed"; exit 77; }
[ -f "$SKILL" ]  || { bad "no skill at skills/priest-prowler/SKILL.md"; finish; }
[ -f "$SCHEMA" ] || { bad "no schema at lib/schema/prowler-report.schema.json"; finish; }

# --- 1. callable alone -------------------------------------------------------
if sed -n '1,4p' "$SKILL" | grep -qx 'name: priest-prowler'; then ok "frontmatter names the skill priest-prowler"
else bad "frontmatter does not declare name: priest-prowler"; fi

# A skill directory nobody links is never invocable: install.sh links only SKILLS.
if grep -E '^SKILLS=\(' "$REPO/install.sh" | grep -qw 'priest-prowler'; then ok "install.sh links priest-prowler"
else bad "install.sh SKILLS does not list priest-prowler — /priest-prowler would not exist"; fi

has() { # <label> <extended regex>
  if grep -qiE "$2" "$SKILL"; then ok "skill states: $1"; else bad "skill does not state: $1"; fi
}
has "it is callable with no dispatcher (AP3)" 'typed by a human, with no `/priest` in the|AP3'
has "it reads the acceptance criteria"       'acceptance criteria'
has "it reads the value statement"           'value statement'
has "it reads the smoke list"                'smoke list'
has "it never reads the plan"                'Never read the plan'
has "PLAN.md by name is forbidden"           'Not `PLAN\.md`'

# --- 2. modes, rungs, clean-test discipline ---------------------------------
for m in Delivery Regression Smoke; do has "the $m mode" "\*\*$m\*\*"; done
has "the local rung"                         '\*\*local\*\*'
has "the preview rung"                       '\*\*preview\*\*'
has "the prowler-<run-id> tag"               'prowler-<run-id>'
has "a creation ledger"                      'creation ledger'
has "evidence before teardown"               'Capture evidence before teardown'
has "reverse teardown"                       'Tear down in reverse'
has "verified teardown"                      'Verify the teardown'
has "a leftover is a finding"                'A leftover is a finding'
has "a leftover fails the rung"              'the rung cannot pass'
has "irreversible flows are not-assessable"  'Irreversible flows are `not-assessable`'
has "no smoke list is never a pass"          'never `pass`'

# --- 3. grading and the single artifact -------------------------------------
has "the (a)/(b)/(c) test"                   '\(a\)/\(b\)/\(c\) test'
has "the test's source"                      'plugins/priest-crusher/skills/priest-crusher/SKILL\.md'
has "fail closed"                            'Fail closed on doubt'
has "exactly one artifact"                   'exactly one artifact'
has "it never writes run state"              'write a run.s `STATE\.json`'
has "the schema it emits"                    'lib/schema/prowler-report\.schema\.json'

# --- 4. the schema ------------------------------------------------------------
jq -e . "$SCHEMA" >/dev/null 2>&1 && ok "the schema is valid JSON" || bad "the schema does not parse"

enum() { jq -c "$1" "$SCHEMA"; }
[ "$(enum '.["$defs"].verdict.enum')" = '["pass","fail","not-assessable"]' ] \
  && ok "verdicts are pass / fail / not-assessable" || bad "verdict enum is $(enum '.["$defs"].verdict.enum')"
[ "$(enum '.["$defs"].finding.properties.abc.enum')" = '["a","b","c","none"]' ] \
  && ok "every finding carries an (a)/(b)/(c)/none grade" || bad "abc enum is $(enum '.["$defs"].finding.properties.abc.enum')"
[ "$(enum '.["$defs"].rung.properties.modes.required')" = '["delivery","regression","smoke"]' ] \
  && ok "every rung carries the three modes" || bad "modes.required is $(enum '.["$defs"].rung.properties.modes.required')"
[ "$(enum '.["$defs"].rung.properties.rung.enum')" = '["local","preview","prod"]' ] \
  && ok "rungs are local, preview and prod" || bad "rung enum is $(enum '.["$defs"].rung.properties.rung.enum')"
jq -e '.properties.inputs.properties | has("plan") | not' "$SCHEMA" >/dev/null \
  && ok "the plan is not an input field" || bad "the schema accepts a plan input"
jq -e '.properties.inputs.additionalProperties == false' "$SCHEMA" >/dev/null \
  && ok "inputs are closed, so a plan cannot be smuggled in" || bad "inputs admit undeclared keys"
jq -e '.["$defs"].finding.required | index("evidence") and index("abc") and index("reopen")' "$SCHEMA" >/dev/null \
  && ok "a finding requires evidence, grade and reopen" || bad "finding.required lost evidence/abc/reopen"

# The rule, located by its `if` paths so a rewrite that moves it is caught.
RULES='.["$defs"].rung.allOf'
LEFT_THEN="$(jq -c "${RULES}[] | select(.if.properties.teardown.properties.leftovers.exclusiveMinimum == 0) | .then.properties.verdict" "$SCHEMA")"
UNVER_THEN="$(jq -c "${RULES}[] | select(.if.properties.teardown.properties.verified.const == false) | .then.properties.verdict" "$SCHEMA")"
[ -n "$LEFT_THEN" ]  && ok "the schema declares the leftover rule"  || bad "no leftover → verdict rule in \$defs/rung.allOf"
[ -n "$UNVER_THEN" ] && ok "the schema declares the unverified-teardown rule" || bad "no unverified → verdict rule in \$defs/rung.allOf"

# The predicate: allowed verdicts are read from the schema's `then`, never restated.
allows() { # <schema `then` for verdict> <verdict> -> 0 if the verdict is permitted
  jq -e --arg v "$2" '(if has("const") then [.const] else .enum end) | index($v) != null' <<<"$1" >/dev/null
}
violates() { # <rung json> -> 0 if the rung breaks a rule
  local v l u
  v="$(jq -r .verdict <<<"$1")"; l="$(jq -r .teardown.leftovers <<<"$1")"; u="$(jq -r .teardown.verified <<<"$1")"
  if [ "$l" -gt 0 ] && ! allows "$LEFT_THEN" "$v"; then return 0; fi
  if [ "$u" = false ] && ! allows "$UNVER_THEN" "$v"; then return 0; fi
  return 1
}
rung() { # <verdict> <verified> <leftovers>
  jq -n -c --arg v "$1" --argjson ver "$2" --argjson l "$3" \
    '{verdict:$v, teardown:{verified:$ver, leftovers:$l}}'
}
if [ -n "$LEFT_THEN" ] && [ -n "$UNVER_THEN" ]; then
  violates "$(rung pass true 0)"  && bad "a clean verified rung was rejected" || ok "a clean, verified rung may pass"
  violates "$(rung pass true 1)"  && ok "a rung with a leftover cannot pass" || bad "a leftover rung passed"
  violates "$(rung fail true 1)"  && bad "a failing rung with a leftover was rejected" || ok "a leftover rung may fail"
  violates "$(rung pass false 0)" && ok "an unverified teardown cannot pass" || bad "an unverified rung passed"
  violates "$(rung not-assessable false 0)" && bad "an unreached rung was rejected" || ok "an unverified rung may be not-assessable"
fi

finish
