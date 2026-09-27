#!/usr/bin/env bash
# metrics-marks.test.sh — hooks/priest-metrics-mark.sh and `priest-metrics session`,
# driven with real hook payloads against a scratch store. What it holds: a typed
# skill opens a run, a model-invoked one joins it, a turn end closes every open
# step into a span priest-send can carry, the next prompt reopens them, an idle
# pause starts a fresh run, somebody else's skill records nothing, and every path
# exits 0 — a non-zero hook would block the prompt or deny the tool call.
set -uo pipefail

export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
HOOK="$REPO/hooks/priest-metrics-mark.sh"
pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export CLAUDE_CONFIG_DIR="$T/cfg"
mkdir -p "$CLAUDE_CONFIG_DIR"
STORE="$CLAUDE_CONFIG_DIR/priest/metrics.jsonl"
SDIR="$CLAUDE_CONFIG_DIR/priest/metrics-sessions"

fire() { # <json> -> hook rc
  printf '%s' "$1" | bash "$HOOK" >"$T/out" 2>&1
}
typed()  { jq -cn --arg p "$2" --arg s "$1" '{hook_event_name:"UserPromptSubmit", session_id:$s, prompt:$p}'; }
skill()  { jq -cn --arg k "$2" --arg s "$1" '{hook_event_name:"PreToolUse", session_id:$s, tool_name:"Skill", tool_input:{skill:$k}}'; }
stop()   { jq -cn --arg s "$1" '{hook_event_name:"Stop", session_id:$s, stop_hook_active:false}'; }
rows()   { if [ -f "$STORE" ]; then grep -c . "$STORE"; else echo 0; fi; }

# --- somebody else's skill, and no session: nothing written, rc 0 -------------
fire "$(typed s1 '/review this')"; rc=$?
[ "$rc" -eq 0 ] && [ "$(rows)" -eq 0 ] && ok "a foreign slash command records nothing" \
  || bad "a foreign slash command wrote rows or failed (rc=$rc rows=$(rows))"
fire "$(stop s1)"; rc=$?
[ "$rc" -eq 0 ] && [ ! -d "$SDIR" ] || [ -z "$(ls -A "$SDIR" 2>/dev/null)" ] \
  && ok "a turn end with nothing open writes nothing" || bad "a bare Stop wrote session state"

# --- typed crusher, nested code review, turn end --------------------------------
fire "$(typed sessA '/priest-crusher fix the thing')"
fire "$(skill sessA 'priest-crusher:priest-crusher-code-review')"
fire "$(stop sessA)"
[ "$(rows)" -eq 4 ] && ok "start, nested start, and two ends at the turn end" \
  || bad "expected 4 rows, got $(rows): $(cat "$STORE" 2>/dev/null)"
runs="$(jq -r .run_id "$STORE" | sort -u | wc -l | tr -d ' ')"
[ "$runs" = 1 ] && ok "the nested skill joined the typed run" || bad "nested skill split the run ($runs run ids)"
jq -r .run_id "$STORE" | head -1 | grep -q '^priest-crusher-' \
  && ok "the run is named after the skill that opened it" || bad "unexpected run id: $(jq -r .run_id "$STORE" | head -1)"
steps="$(jq -r 'select(.edge=="end") | .step' "$STORE" | sort | tr '\n' ' ')"
[ "$steps" = "priest-crusher priest-crusher-code-review " ] && ok "both steps closed, plugin prefix stripped" \
  || bad "closed steps: $steps"

# The point of the whole change: the reader sees closed spans.
n="$(bash "$REPO/bin/priest-metrics" report --json --no-tokens | jq '[.[].spans[] | select(.from != null)] | length')"
[ "$n" = 2 ] && ok "priest-metrics report pairs them into 2 closed spans" || bad "closed spans: $n"
bash "$REPO/bin/priest-send" --dry-run --no-tokens >/dev/null 2>&1 \
  && ok "priest-send --dry-run has something to send" || bad "priest-send still has nothing to send"

# --- a second Stop while paused writes nothing and keeps the window -------------
before="$(rows)"; pa="$(jq -r .paused_at "$SDIR/sessA.json")"
fire "$(stop sessA)"
[ "$(rows)" = "$before" ] && [ "$(jq -r .paused_at "$SDIR/sessA.json")" = "$pa" ] \
  && ok "an idle turn end neither marks nor extends the idle window" || bad "idle Stop changed the store or paused_at"

# --- the next prompt reopens the paused steps -----------------------------------
fire "$(typed sessA 'yes, approve the plan')"
[ "$(jq -r 'select(.edge=="start") | .step' "$STORE" | wc -l | tr -d ' ')" = 4 ] \
  && ok "a plain prompt reopens both paused steps" || bad "resume did not reopen: $(cat "$STORE")"
fire "$(stop sessA)"

# --- an idle pause is a finished run -------------------------------------------
jq -c '.paused_at = "2000-01-01T00:00:00Z"' "$SDIR/sessA.json" > "$T/s" && mv "$T/s" "$SDIR/sessA.json"
before="$(rows)"
fire "$(typed sessA 'unrelated question')"
[ "$(rows)" = "$before" ] && ok "a prompt after the idle window reopens nothing" || bad "stale pause was resumed"
fire "$(skill sessA 'priest-crusher-verify')"
runs="$(jq -r .run_id "$STORE" | sort -u | wc -l | tr -d ' ')"
[ "$runs" = 2 ] && ok "a skill after the idle window opens a new run" || bad "run ids: $runs"

# --- off switch, junk, and unreachable store -----------------------------------
before="$(rows)"
printf 'not json' | bash "$HOOK" >/dev/null 2>&1; rc=$?
[ "$rc" -eq 0 ] && [ "$(rows)" = "$before" ] && ok "junk input: rc 0, nothing written" || bad "junk input rc=$rc"
out="$(fire "$(typed sessB '/priest go')"; cat "$T/out")"
[ -z "$out" ] && ok "the hook prints nothing" || bad "the hook printed: $out"

printf '\n%s passed, %s failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
