#!/usr/bin/env bash
# shadow-decide.test.sh — bin/priest-shadow-decide: the blind prediction, the
# human label beside it, and every fail-open path.
#
# The model is a stub on PATH, so this needs no poorjev and no network. The stub
# records the arguments it was given, which is how the BLIND half is held: the
# human answer must never reach the model's argv or its input files.
#
# Usage: bash tests/shadow-decide.test.sh

set -uo pipefail
export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
CMD="$REPO/bin/priest-shadow-decide"
pass=0; fail=0
ok()   { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad()  { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }
check(){ if [ "$2" = "$3" ]; then ok "$1 ($3)"; else bad "$1 — want '$3', got '$2'"; fi; }

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin"
export PRIEST_SHADOW_LOG="$T/shadow.jsonl" PRIEST_SHADOW_CMD=fakejev
cat >"$T/bin/fakejev" <<'S'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$FAKEJEV_ARGS"
for a in "$@"; do [ -f "$a" ] && cat "$a" >>"$FAKEJEV_ARGS"; done
case "${FAKEJEV_MODE:-ok}" in
  ok)    printf '{"lurker":{"value":"run","confidence":0.95,"probs":[0.95,0.05]},"ripper":{"value":"split","confidence":0.6}}\n' ;;
  junk)  printf 'Loading weights…\n' ;;
  fail)  exit 3 ;;
  slow)  sleep 5 ;;
esac
S
chmod +x "$T/bin/fakejev"
export PATH="$T/bin:$PATH" FAKEJEV_ARGS="$T/args"
printf 'Fix the SECRET-TASK badge\n' >"$T/state.txt"
printf '{"lurker":{"type":"choice","options":["run","skip"]},"ripper":{"type":"choice","options":["split","single"]}}' >"$T/q.json"
ANS='{"lurker":"skip","ripper":"split"}'
rec() { "$CMD" record --decision stages --state-file "$T/state.txt" --questions "$T/q.json" --answer "$ANS" "$@"; }

# --- the recorded row ------------------------------------------------------
out="$(rec --run d1 --priest '{"lurker":"skip"}')"; rc=$?
check "record exits 0" "$rc" 0
check "record prints the agreement" "$out" "shadow: recorded stages agree=no,yes"
row="$(tail -1 "$PRIEST_SHADOW_LOG")"
check "row carries the decision"   "$(jq -r .decision <<<"$row")" stages
check "row carries the run"        "$(jq -r .run <<<"$row")" d1
check "row keeps the human answer" "$(jq -c .answer <<<"$row")" "$ANS"
check "row keeps priest's reading" "$(jq -r .priest.lurker <<<"$row")" skip
check "prediction is reduced to value+confidence" "$(jq -c .prediction.lurker <<<"$row")" '{"value":"run","confidence":0.95}'
check "agree per question"         "$(jq -c .agree <<<"$row")" '{"lurker":false,"ripper":true}'
check "state text is kept for re-scoring" "$(jq -r .state <<<"$row")" "Fix the SECRET-TASK badge"

# --- BLIND: the answer never reaches the model -----------------------------
if grep -q '"skip","ripper"\|--answer' "$FAKEJEV_ARGS"; then bad "the human answer reached the model"; else ok "the model never sees the human answer"; fi
grep -q -- '--state-file' "$FAKEJEV_ARGS" && ok "the model is called with --state-file" || bad "model not called with --state-file"

# --- fail-open --------------------------------------------------------------
n0="$(wc -l <"$PRIEST_SHADOW_LOG" | tr -d ' ')"
out="$(PRIEST_SHADOW_CMD=no-such-model rec)"; rc=$?
check "missing model exits 0" "$rc" 0
check "missing model is a skip" "$out" "shadow: skipped (no-such-model not installed)"
check "missing model writes no row" "$(wc -l <"$PRIEST_SHADOW_LOG" | tr -d ' ')" "$n0"

out="$(PRIEST_SHADOW=off rec)"; rc=$?
check "shadow=off exits 0" "$rc" 0
check "shadow=off is a skip" "$out" "shadow: skipped (shadow=off)"

for mode in junk fail; do
  out="$(FAKEJEV_MODE=$mode rec)"; rc=$?
  check "model $mode exits 0" "$rc" 0
  check "model $mode is an error row" "$(tail -1 "$PRIEST_SHADOW_LOG" | jq -c '[.prediction, .agree]')" '[null,null]'
done
out="$(FAKEJEV_MODE=slow PRIEST_SHADOW_TIMEOUT_SEC=1 rec)"; rc=$?
check "slow model exits 0" "$rc" 0
check "slow model is a timeout row" "$(tail -1 "$PRIEST_SHADOW_LOG" | jq -r .error)" "timeout after 1s"

out="$("$CMD" record --decision stages --state-file "$T/state.txt" --questions "$T/q.json" --answer 'not json')"; rc=$?
check "bad --answer exits 0" "$rc" 0
check "bad --answer is a skip" "$out" "shadow: skipped (--answer is not a JSON object)"

out="$(PRIEST_SHADOW_LOG=/dev/null/nope rec)"; rc=$?
check "unwritable store exits 0" "$rc" 0

# --- report -----------------------------------------------------------------
rep="$("$CMD" report --json)"
check "report counts rows"   "$(jq .rows <<<"$rep")" 4
check "report counts errors" "$(jq .errors <<<"$rep")" 3
check "report lurker agreement" "$(jq -c '.by[] | select(.question=="lurker") | [.n,.agree]' <<<"$rep")" '[1,0]'
check "report carries an interval" "$(jq -c '.by[] | select(.question=="ripper") | .interval | length' <<<"$rep")" 2
out="$(PRIEST_SHADOW_LOG="$T/empty.jsonl" "$CMD" report)"
case "$out" in *"(n=0)"*) ok "empty store reports n=0, not 0%" ;; *) bad "empty store: $out" ;; esac

# --- the store is never sent -------------------------------------------------
if grep -qE 'shadow_log|shadow\.jsonl' "$REPO/bin/priest-send"; then bad "priest-send reads the shadow store"; else ok "priest-send never reads the shadow store"; fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
