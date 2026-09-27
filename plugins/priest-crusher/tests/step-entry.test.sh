#!/usr/bin/env bash
# Focused test for hooks/step.sh (entering a step) and hooks/enforce-step-entry.sh
# (refusing a step's first call when it was not entered).
#
# Asserts, with crafted payloads and a scratch repo holding one run:
#   - step.sh validates the name, writes phase + expected_next_action atomically,
#     preserves every other field, refuses (without rewriting) a state that does not
#     parse, and stamps the phase log at entry;
#   - the three ladders agree: step.sh, the hook, and SKILL.md's `phase` enum;
#   - the hook blocks the verifier spawns and the review skills while the phase is
#     EARLIER than their step, allows the same phase and any later one, refuses a
#     verifier spawn with no mode, and fails open outside an approved in-flight run;
#   - the command the block message names is the one that clears it.
#
# Usage: tests/step-entry.test.sh   Exit 0 = all passed. Exit 77 = skipped.

set -uo pipefail

: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STEP="$ROOT/hooks/step.sh"
HOOK="$ROOT/hooks/enforce-step-entry.sh"
for t in git jq; do command -v "$t" >/dev/null 2>&1 || { echo "SKIP: $t not installed"; exit 77; }; done

PASS=0; FAIL=0
expect(){ if [ "$2" = "$3" ]; then PASS=$((PASS+1)); printf '  PASS  %-66s (%s)\n' "$1" "$2"
  else FAIL=$((FAIL+1)); printf '  FAIL  %-66s got=%s want=%s\n' "$1" "$2" "$3"; fi; }

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export CRUSHER_HOME="$T/home"   # hermetic: custom rules stay off whatever this machine has set
cd "$T" || exit 1
git init -q -b main 2>/dev/null || git init -q
git checkout -q -b feat/x 2>/dev/null
SD=".priest/priest-crusher/feat/x"; mkdir -p "$SD"; ST="$SD/STATE.json"
export CLAUDE_PROJECT_DIR="$T"

state(){ # <phase> [approved]
  jq -n --arg p "$1" --argjson a "${2:-true}" \
    '{approved:$a, phase:$p, expected_next_action:"awaiting-agent", title:"t", gates:{gate_a:{passed:false}}, history:[{phase:"execute",at:"x"}]}' > "$ST"
}
st(){ jq -r "$1" "$ST"; }
agent(){ # <subagent_type> <prompt>
  jq -n --arg a "$1" --arg p "$2" --arg c "$T" '{tool_name:"Agent",tool_input:{subagent_type:$a,prompt:$p},cwd:$c}'; }
skill(){ jq -n --arg s "$1" --arg c "$T" '{tool_name:"Skill",tool_input:{skill:$s},cwd:$c}'; }
h(){ "$@" | bash "$HOOK" >/dev/null 2>&1; echo $?; }

echo "================ step.sh ================"
bash -n "$STEP"; expect "step.sh: bash -n clean" "$?" "0"
bash -n "$HOOK"; expect "enforce-step-entry.sh: bash -n clean" "$?" "0"

# --- the three ladders agree -------------------------------------------------
ladder_step="$(bash "$STEP" steps | tr '\n' ' ' | sed 's/ $//')"
ladder_hook="$(sed -n 's/^LADDER="\(.*\)"$/\1/p' "$HOOK")"
ladder_spec="$(sed -n 's/^  "phase": "\([a-z|-]*\)",$/\1/p' "$ROOT/skills/priest-crusher/SKILL.md" | tr '|' ' ')"
expect "step.sh ladder = SKILL.md phase enum"   "$ladder_step" "$ladder_spec"
expect "hook ladder = SKILL.md phase enum"      "$ladder_hook" "$ladder_spec"
expect "the enum is the 12 known phases"        "$(printf '%s\n' $ladder_spec | wc -l | tr -d ' ')" "12"

# --- refusals ----------------------------------------------------------------
rm -f "$ST"
bash "$STEP" enter gate-a >/dev/null 2>&1; expect "no run state -> exit 3"          "$?" "3"
state execute
bash "$STEP" enter gate-c >/dev/null 2>&1; expect "unknown step -> exit 2"          "$?" "2"
bash "$STEP" enter >/dev/null 2>&1;        expect "missing step -> exit 2"          "$?" "2"
bash "$STEP" nonsense >/dev/null 2>&1;     expect "unknown subcommand -> exit 2"    "$?" "2"
expect "a refused call leaves the phase alone"  "$(st .phase)" "execute"
printf '{"approved":true,"phase":"exec' > "$ST"; cp "$ST" "$T/before"
bash "$STEP" enter gate-a >/dev/null 2>&1; expect "unparseable state -> exit 3"     "$?" "3"
cmp -s "$ST" "$T/before";                  expect "unparseable state is not rewritten" "$?" "0"

# --- entering ------------------------------------------------------------------
state self-verify
out="$(bash "$STEP" enter gate-a 2>&1)";   expect "enter gate-a -> exit 0"          "$?" "0"
expect "prints one line naming the step"        "$out" "entered gate-a"
expect "phase written"                          "$(st .phase)" "gate-a"
expect "approved run -> auto-continue"          "$(st .expected_next_action)" "auto-continue"
expect "other fields preserved"                 "$(st '[.title, (.history|length), .gates.gate_a.passed] | join(",")')" "t,1,false"
expect "no temp file left beside the state"     "$(find "$SD" -name '.STATE.json.*' | wc -l | tr -d ' ')" "0"

# The clock seeds only at `define` (hooks/lib/run-clock.sh), so the log is proved
# the way a real run meets it: seeded at define, then a later phase entered.
rm -f "$SD/.run-clock.json" "$SD/.run-phases.jsonl"
state define false; bash "$STEP" enter define >/dev/null 2>&1
jq '.approved = true' "$ST" > "$T/s" && mv "$T/s" "$ST"
bash "$STEP" enter gate-a >/dev/null 2>&1
expect "phase log records the entry, at entry"  "$(jq -r .phase "$SD/.run-phases.jsonl" 2>/dev/null | tr '\n' ' ')" "define gate-a "

state define false; jq '.expected_next_action = "user-approval"' "$ST" > "$T/s" && mv "$T/s" "$ST"
bash "$STEP" enter define >/dev/null 2>&1
expect "pre-approval: expected_next_action untouched" "$(st .expected_next_action)" "user-approval"
state preview
bash "$STEP" enter done >/dev/null 2>&1
expect "enter done -> expected_next_action null" "$(st .expected_next_action)" "null"

mkdir -p "$T/elsewhere"; state execute; cp "$ST" "$T/elsewhere/STATE.json"
bash "$STEP" enter review --state "$T/elsewhere/STATE.json" >/dev/null 2>&1
expect "--state writes the named file"          "$(jq -r .phase "$T/elsewhere/STATE.json")" "review"
expect "--state leaves the branch's run alone"  "$(st .phase)" "execute"

echo "================ enforce-step-entry.sh ================"
V="task-execution-verifier"
GA='mode: "completeness"
Check every AC.'
GB='mode: "adversarial"
Find what is wrong.'

# --- blocks: the step's call while the phase is earlier -----------------------
state self-verify; expect "Gate A spawn at self-verify -> block"        "$(h agent $V "$GA")" "2"
state execute;     expect "Gate A spawn at execute -> block"            "$(h agent $V "$GA")" "2"
state gate-a;      expect "Gate B spawn at gate-a -> block"             "$(h agent $V "$GB")" "2"
state review;      expect "Gate B spawn at review -> block"             "$(h agent $V "$GB")" "2"
state gate-a;      expect "review skill at gate-a -> block"             "$(h skill priest-crusher-code-review)" "2"
state gate-a;      expect "security review at gate-a -> block"          "$(h skill priest-crusher-security-review)" "2"
state self-verify; expect "namespaced verifier type is recognised"      "$(h agent "priest-crusher:$V" "$GA")" "2"
state gate-a;      expect "namespaced review skill is recognised"       "$(h skill priest-crusher:priest-crusher-code-review)" "2"
state gate-a;      expect "mode as key=value is recognised"             "$(h agent $V 'Gate B, mode="adversarial"')" "2"
state gate-b;      expect "verifier with no mode -> block"              "$(h agent $V 'Verify the diff.')" "2"

# --- allows: entered, later, or not a step's call ------------------------------
state gate-a;      expect "Gate A spawn at gate-a -> allow"             "$(h agent $V "$GA")" "0"
state gate-b;      expect "Gate B spawn at gate-b -> allow"             "$(h agent $V "$GB")" "0"
state review;      expect "review skill at review -> allow"             "$(h skill priest-crusher-code-review)" "0"
state gate-b;      expect "review skill at gate-b (fix loop) -> allow"  "$(h skill priest-crusher-code-review)" "0"
state bot-review;  expect "review skill post-PR -> allow"               "$(h skill priest-crusher-code-review)" "0"
state handover;    expect "Gate B spawn at handover -> allow"           "$(h agent $V "$GB")" "0"
state execute;     expect "other skill -> allow"                        "$(h skill priest-crusher-commit)" "0"
state execute;     expect "general-purpose agent -> allow"              "$(h agent general-purpose "$GA")" "0"
state execute;     expect "Bash tool -> allow" "$(jq -n --arg c "$T" '{tool_name:"Bash",tool_input:{command:"ls"},cwd:$c}' | bash "$HOOK" >/dev/null 2>&1; echo $?)" "0"

# --- fails open outside an approved, in-flight, readable run -------------------
state self-verify false; expect "not approved -> allow"                 "$(h agent $V "$GA")" "0"
state done;              expect "done -> allow"                         "$(h agent $V "$GA")" "0"
state warp-9;            expect "phase off the ladder -> allow"         "$(h agent $V "$GA")" "0"
printf 'not json' > "$ST"; expect "unparseable state -> allow"          "$(h agent $V "$GA")" "0"
rm -f "$ST";             expect "no run -> allow"                       "$(h agent $V "$GA")" "0"
rm -f "$ST";             expect "no run, no mode -> allow"              "$(h agent $V 'Verify.')" "0"

# --- the message names the fix, and the fix works ------------------------------
state self-verify
msg="$(agent $V "$GA" | bash "$HOOK" 2>&1 >/dev/null)"
fix="$(printf '%s\n' "$msg" | sed -n 's/^Run first:  //p')"
expect "block message names step.sh enter gate-a" "$(printf '%s' "$fix" | grep -c 'step.sh" enter gate-a$')" "1"
eval "$fix" >/dev/null 2>&1
expect "running the named command clears the block" "$(h agent $V "$GA")" "0"

# --- registration ----------------------------------------------------------------
expect "hooks.json registers it on Agent|Task|Skill" \
  "$(jq -r '[.hooks.PreToolUse[] | select(.matcher == "Agent|Task|Skill") | .hooks[].command | select(endswith("/hooks/enforce-step-entry.sh"))] | length' "$ROOT/hooks/hooks.json")" "1"
expect "the hook is executable" "$([ -x "$HOOK" ] && echo yes)" "yes"
expect "step.sh is executable"  "$([ -x "$STEP" ] && echo yes)" "yes"

# --- cd-prefix fallback: a session that never entered its worktree ----------------
# The run lives in a linked worktree; every payload's cwd is the primary checkout.
# The clock hook reads the Bash `cd <worktree> &&` prefix and records a session
# pointer; this hook, whose payloads carry no command, follows it for that session.
echo "================ cd-prefix fallback ================"
CLOCK="$ROOT/hooks/stamp-run-clock.sh"
P="$T/primary"; W="$T/wt"
git init -q -b main "$P" 2>/dev/null || git init -q "$P"
git -C "$P" -c user.email=t@t -c user.name=t commit -q --allow-empty -m init
git -C "$P" worktree add -q -b feat/wt "$W" 2>/dev/null
P="$(cd "$P" && pwd -P)"; W="$(cd "$W" && pwd -P)"
WS="$W/.priest/priest-crusher/feat/wt"; mkdir -p "$WS"
wstate(){ jq -n --arg p "$1" '{approved:true, phase:$p, base:"b0", title:"t"}' > "$WS/STATE.json"; }
bash_as(){ # <session> <agent> — a cd-prefixed Bash call from the primary checkout
  jq -n --arg c "$P" --arg w "$W" --arg s "$1" --arg a "$2" \
    '{tool_name:"Bash",tool_input:{command:("cd \"" + $w + "\" && git status")},cwd:$c,session_id:$s,agent_id:$a}
     | if $a == "" then del(.agent_id) else . end | if $s == "" then del(.session_id) else . end'; }
spawn_as(){ # <session> <agent> — a Gate A verifier spawn from the primary checkout
  jq -n --arg c "$P" --arg s "$1" --arg a "$2" --arg v "$V" --arg g "$GA" \
    '{tool_name:"Agent",tool_input:{subagent_type:$v,prompt:$g},cwd:$c,session_id:$s,agent_id:$a}
     | if $a == "" then del(.agent_id) else . end | if $s == "" then del(.session_id) else . end'; }
hp(){ "$@" | CLAUDE_PROJECT_DIR="$P" bash "$HOOK" >/dev/null 2>&1; echo $?; }
resolved(){ # [--session-pointer] < payload — the project dir the resolver picks
  CLAUDE_PROJECT_DIR="$P" bash -c '. "$1"; shift; rrs_resolve_state "$(cat)" "$@"; printf %s "$RRS_PROJECT_DIR"' \
    _ "$ROOT/hooks/lib/resolve-run-state.sh" "$@"; }
SPD="$P/.git/priest-crusher-sessions"

wstate define
bash_as S1 A1 | CLAUDE_PROJECT_DIR="$P" bash "$CLOCK" >/dev/null 2>&1
wstate execute
expect "pointer: recorded by the clock hook"          "$(cat "$SPD/S1.A1" 2>/dev/null)" "$W"
expect "pointer: same session sees the run (blocked)" "$(hp spawn_as S1 A1)" "2"
expect "pointer: other session unaffected"            "$(hp spawn_as S2 A1)" "0"
expect "pointer: no session id unaffected"            "$(hp spawn_as "" A1)" "0"
bash_as S3 "" | CLAUDE_PROJECT_DIR="$P" bash "$CLOCK" >/dev/null 2>&1
expect "pointer: no agent id -> none recorded"        "$(ls "$SPD" | tr '\n' ' ')" "S1.A1 "
expect "pointer: no agent id unaffected"              "$(hp spawn_as S3 "")" "0"
# A Bash payload is never resolved through the pointer, even with the opt-in: an
# unprefixed command from the primary checkout stays on the primary checkout.
expect "pointer: Bash payload ignores pointer" \
  "$(jq -n --arg c "$P" '{tool_name:"Bash",tool_input:{command:"ls"},cwd:$c,session_id:"S1",agent_id:"A1"}' | resolved --session-pointer)" "$P"
# Without the opt-in the resolver never follows a pointer (every other caller).
expect "pointer: not followed without the opt-in"     "$(spawn_as S1 A1 | resolved)" "$P"
# A checkout that holds its own run wins over the pointer.
PS="$P/.priest/priest-crusher/main"; mkdir -p "$PS"
jq -n '{approved:true, phase:"execute"}' > "$PS/STATE.json"
expect "pointer: own run wins"                        "$(spawn_as S1 A1 | resolved --session-pointer)" "$P"
rm -rf "$P/.priest"
# An entered session (cwd = the worktree) resolves exactly as before.
expect "pointer: entered session unchanged" \
  "$(jq -n --arg c "$W" --arg v "$V" --arg g "$GA" '{tool_name:"Agent",tool_input:{subagent_type:$v,prompt:$g},cwd:$c}' \
     | CLAUDE_PROJECT_DIR="$P" bash "$HOOK" >/dev/null 2>&1; echo $?)" "2"
# A pointer to a finished run, or to a worktree no longer on the run's branch, reads as nothing.
wstate done
expect "pointer: stale pointer ignored"               "$(spawn_as S1 A1 | resolved --session-pointer)" "$P"
wstate execute
git -C "$W" checkout -q -b other 2>/dev/null
expect "pointer: switched branch ignored"             "$(spawn_as S1 A1 | resolved --session-pointer)" "$P"
git -C "$W" checkout -q feat/wt 2>/dev/null
expect "pointer: live again once back on the branch"  "$(spawn_as S1 A1 | resolved --session-pointer)" "$W"

echo
echo "SUMMARY: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
