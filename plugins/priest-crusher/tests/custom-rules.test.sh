#!/usr/bin/env bash
# Focused test for custom rules: hooks/rules.sh (the reader), its use by
# hooks/step.sh, and hooks/inject-step-rules.sh (the verifier and review hand-off).
#
# Asserts, in a scratch repo with a hermetic settings home:
#   - nothing is printed while custom_rules_enabled is false, and --preview overrides;
#   - all.md comes before the step's own file, empty files add nothing, and the
#     block carries the bound (and the plan judge's one-way sentence);
#   - check names a file no step reads and exits 1; unknown steps exit 2;
#   - a worktree with no rules directory reads the main worktree's;
#   - an oversize block is cut and says so;
#   - every crusher phase that does work is a rule step;
#   - step.sh enter prints the phase's rules only when enabled;
#   - the hook appends gate rules to the verifier prompt (keeping the original and
#     approving nothing), adds review rules as context, and is silent otherwise.
#
# Usage: tests/custom-rules.test.sh   Exit 0 = all passed. Exit 77 = skipped.

set -uo pipefail

: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RULES="$ROOT/hooks/rules.sh"
STEP="$ROOT/hooks/step.sh"
HOOK="$ROOT/hooks/inject-step-rules.sh"
for t in git jq; do command -v "$t" >/dev/null 2>&1 || { echo "SKIP: $t not installed"; exit 77; }; done

PASS=0; FAIL=0
expect(){ if [ "$2" = "$3" ]; then PASS=$((PASS+1)); printf '  PASS  %-66s (%s)\n' "$1" "$2"
  else FAIL=$((FAIL+1)); printf '  FAIL  %-66s got=%s want=%s\n' "$1" "$2" "$3"; fi; }

T="$(cd -P "$(mktemp -d)" && pwd)"; trap 'rm -rf "$T"' EXIT
export CRUSHER_HOME="$T/home"   # the enable switch lands here, never in a real home
REPO="$T/repo"; mkdir -p "$REPO"; cd "$REPO" || exit 1
git init -q -b main 2>/dev/null || git init -q
git -c user.email=t@t -c user.name=t commit -q --allow-empty -m init
RD="$REPO/.claude/step-rules"; mkdir -p "$RD"
printf 'Write in British English.\n' > "$RD/all.md"
printf 'Always run the linter before reviewing.\n' > "$RD/review.md"
printf '   \n\n' > "$RD/gate-a.md"
export CLAUDE_PROJECT_DIR="$REPO"

echo "================ rules.sh ================"
bash -n "$RULES"; expect "rules.sh: bash -n clean" "$?" "0"
bash -n "$HOOK";  expect "inject-step-rules.sh: bash -n clean" "$?" "0"

expect "off by default: show prints nothing"      "$(bash "$RULES" show review)" ""
expect "--preview prints while off"               "$(bash "$RULES" show review --preview | grep -c 'Always run the linter')" "1"
bash "$RULES" enable >/dev/null
expect "enable turns it on"                       "$(bash "$ROOT/hooks/settings.sh" get custom_rules_enabled)" "true"

out="$(bash "$RULES" show review)"
expect "on: the block opens with its step"        "$(printf '%s\n' "$out" | head -1)" "── Custom rules for this step: review ──"
expect "names the files it read, all.md first"    "$(printf '%s\n' "$out" | sed -n 2p)" "From: .claude/step-rules/all.md .claude/step-rules/review.md"
expect "all.md text comes before the step's"      "$(printf '%s\n' "$out" | grep -n -e 'British' -e 'linter' | cut -d: -f2 | tr '\n' ' ')" "Write in British English. Always run the linter before reviewing. "
expect "carries the bound"                        "$(printf '%s\n' "$out" | grep -c 'cannot relax a gate, a hook or a non-negotiable')" "1"
expect "the block closes"                         "$(printf '%s\n' "$out" | tail -1)" "── End of custom rules ──"
expect "an empty step file adds nothing"          "$(bash "$RULES" show gate-a | sed -n 2p)" "From: .claude/step-rules/all.md"
expect "only the plan judge gets the one-way line" \
  "$(bash "$RULES" show plan-judge | grep -c 'may only make you escalate'),$(bash "$RULES" show review | grep -c 'may only make you escalate')" "1,0"
bash "$RULES" show gate-c >/dev/null 2>&1;         expect "unknown step -> exit 2"                 "$?" "2"
bash "$RULES" show >/dev/null 2>&1;                expect "missing step -> exit 2"                 "$?" "2"

bash "$RULES" check >/dev/null;                    expect "a clean directory checks clean"         "$?" "0"
printf 'x\n' > "$RD/reveiw.md"
chk="$(bash "$RULES" check)";                      expect "a misspelt file fails check"            "$?" "1"
expect "check names the file no step reads"       "$(printf '%s\n' "$chk" | grep -c 'reveiw.md .*NOT READ')" "1"
rm -f "$RD/reveiw.md"

head -c 20000 /dev/zero | tr '\0' 'a' > "$RD/execute.md"
expect "an oversize block is cut and says so"     "$(bash "$RULES" show execute | grep -c 'cut at 16000 bytes')" "1"
bash "$RULES" check >/dev/null;                    expect "check reports the oversize file"        "$?" "1"
rm -f "$RD/execute.md"

git -c user.email=t@t -c user.name=t worktree add -q "$T/wt" -b feat/x 2>/dev/null
expect "a worktree without rules reads the main worktree's" "$(bash "$RULES" dir --repo "$T/wt")" "$RD"
mkdir -p "$T/wt/.claude/step-rules"
expect "a worktree with its own rules reads those" "$(bash "$RULES" dir --repo "$T/wt")" "$T/wt/.claude/step-rules"
rmdir "$T/wt/.claude/step-rules"

missing=""
for p in $(bash "$STEP" steps); do
  [ "$p" = "done" ] && continue
  bash "$RULES" steps | cut -f1 | grep -qx "$p" || missing="$missing $p"
done
expect "every crusher phase that does work is a rule step" "$missing" ""

echo "================ step.sh enter ================"
SD="$REPO/.priest/priest-crusher/main"; mkdir -p "$SD"
printf '{"approved":true,"phase":"gate-a","expected_next_action":"auto-continue"}' > "$SD/STATE.json"
expect "enter prints the phase's rules when on"   "$(bash "$STEP" enter review | grep -c 'Always run the linter')" "1"
expect "enter still opens with its own line"      "$(bash "$STEP" enter review | head -1)" "entered review"
bash "$RULES" disable >/dev/null
expect "enter prints only its line when off"      "$(bash "$STEP" enter review)" "entered review"
bash "$RULES" enable >/dev/null

echo "================ inject-step-rules.sh ================"
V="task-execution-verifier"
agent(){ jq -n --arg a "$1" --arg p "$2" --arg c "$REPO" '{tool_name:"Agent",tool_input:{subagent_type:$a,prompt:$p,description:"d"},cwd:$c}'; }
skill(){ jq -n --arg s "$1" --arg c "$REPO" '{tool_name:"Skill",tool_input:{skill:$s},cwd:$c}'; }

printf 'Check the migration files too.\n' > "$RD/gate-b.md"
o="$(agent $V 'mode: "adversarial"
Find what is wrong.' | bash "$HOOK")"
expect "gate spawn: rules appended to the prompt" "$(printf '%s' "$o" | jq -r '.hookSpecificOutput.updatedInput.prompt' | grep -c 'Check the migration files too.')" "1"
expect "gate spawn: the original prompt is kept"  "$(printf '%s' "$o" | jq -r '.hookSpecificOutput.updatedInput.prompt' | head -1)" 'mode: "adversarial"'
expect "gate spawn: other inputs are kept"        "$(printf '%s' "$o" | jq -r '.hookSpecificOutput.updatedInput | [.subagent_type,.description] | join(",")')" "$V,d"
expect "gate spawn: approves nothing"             "$(printf '%s' "$o" | jq -r '.hookSpecificOutput | has("permissionDecision")')" "false"
o="$(agent "priest-crusher:$V" 'mode: "completeness"' | bash "$HOOK")"
expect "Gate A gets all.md even with no gate-a rules" "$(printf '%s' "$o" | jq -r '.hookSpecificOutput.updatedInput.prompt' | grep -c 'British')" "1"

o="$(skill priest-crusher-code-review | bash "$HOOK")"
expect "review skill: rules added as context"     "$(printf '%s' "$o" | jq -r '.hookSpecificOutput.additionalContext' | grep -c 'Always run the linter')" "1"
o="$(skill priest-crusher:priest-crusher-security-review | bash "$HOOK")"
expect "security review gets the review rules"    "$(printf '%s' "$o" | jq -r '.hookSpecificOutput.additionalContext' | grep -c 'Always run the linter')" "1"

expect "another skill: silent"                    "$(skill priest-crusher-commit | bash "$HOOK")" ""
expect "a general-purpose agent: silent"          "$(agent general-purpose 'mode: "adversarial"' | bash "$HOOK")" ""
expect "a verifier with no mode: silent"          "$(agent $V 'Verify.' | bash "$HOOK")" ""
bash "$RULES" disable >/dev/null
expect "off: the verifier prompt is untouched"    "$(agent $V 'mode: "adversarial"' | bash "$HOOK")" ""
expect "off: the review skill gets nothing"       "$(skill priest-crusher-code-review | bash "$HOOK")" ""
agent $V 'mode: "adversarial"' | bash "$HOOK" >/dev/null; expect "every path exits 0" "$?" "0"

expect "hooks.json registers it on Agent|Task|Skill" \
  "$(jq -r '[.hooks.PreToolUse[] | select(.matcher == "Agent|Task|Skill") | .hooks[].command | select(endswith("/hooks/inject-step-rules.sh"))] | length' "$ROOT/hooks/hooks.json")" "1"
expect "the reader and the hook are executable" "$([ -x "$RULES" ] && [ -x "$HOOK" ] && echo yes)" "yes"

echo
echo "SUMMARY: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
