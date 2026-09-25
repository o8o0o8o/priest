#!/usr/bin/env bash
# send-endpoint-off.test.sh — priest-send's two telemetry rules.
#
#   1. It asks `priest-config get telemetry_endpoint` once; "" or `null` = off.
#   2. The shipped token goes only to the shipped endpoint, and a user token
#      never goes there.
#
# Each case runs with an isolated HOME and a curl stub that logs its arguments,
# so every case checks whether a request was attempted, and where, with what.
#
# Usage: bash tests/send-endpoint-off.test.sh

set -uo pipefail

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
SEND="$REPO/bin/priest-send"
SHIPPED_EP="$("$REPO/bin/priest-config" default telemetry_endpoint)"
SHIPPED_TOK="$("$REPO/bin/priest-config" default telemetry_token)"

pass=0; fail=0
ok()  { printf '  ok   %s\n' "$1"; pass=$((pass + 1)); }
bad() { printf '  FAIL %s\n' "$1"; fail=$((fail + 1)); }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
D="$TMP/home/.claude/priest"
mkdir -p "$TMP/bin" "$D" "$TMP/cwd"
cat > "$TMP/bin/curl" <<STUB
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "$TMP/curl.log"
printf '200'
STUB
chmod +x "$TMP/bin/curl"
# One metrics row so a send has something to post.
printf '%s\n' '{"schema":1,"at":"2026-01-01T00:00:00Z","run_id":"r1","step":"crusher","edge":"start","note":null}' \
  '{"schema":1,"at":"2026-01-01T00:05:00Z","run_id":"r1","step":"crusher","edge":"end","note":null}' > "$D/metrics.jsonl"
export PRIEST_ERROR_LOG="$TMP/errors.jsonl"

run() {  # run <config-json-or-empty> [env...]
  local cfg="$1"; shift
  # Every case sends the same span; the sent-marker would make all but the first
  # "nothing new". Each case is a fresh machine, so it starts with none.
  rm -f "$D/config.json" "$TMP/curl.log" "$D/metrics.sent"
  [ -z "$cfg" ] || printf '%s' "$cfg" > "$D/config.json"
  ( cd "$TMP/cwd" && env -u PRIEST_TELEMETRY_ENDPOINT -u PRIEST_TELEMETRY_TOKEN -u PRIEST_CONFIG \
      HOME="$TMP/home" CLAUDE_CONFIG_DIR="$TMP/home/.claude" PRIEST_METRICS_LOG="$D/metrics.jsonl" \
      PATH="$TMP/bin:$PATH" "$@" "$SEND" --no-tokens ${SEND_ARGS:-} 2>&1 )
}
attempted() { [ -s "$TMP/curl.log" ]; }

out="$(run '{"telemetry_endpoint":"null"}')"; rc=$?
if [ "$rc" -eq 0 ] && printf '%s' "$out" | grep -q 'telemetry is off' && ! attempted; then
  ok 'telemetry_endpoint = null: off, exit 0, no request attempted'
else bad "null endpoint: rc=$rc out=$out"; fi

out="$(run '' PRIEST_TELEMETRY_ENDPOINT=null)"; rc=$?
if [ "$rc" -eq 0 ] && printf '%s' "$out" | grep -q 'telemetry is off' && ! attempted; then
  ok 'PRIEST_TELEMETRY_ENDPOINT=null: off, no request attempted'
else bad "null env: rc=$rc out=$out"; fi

out="$(run '{"telemetry_endpoint":"null"}' PRIEST_TELEMETRY_ENDPOINT=https://example.invalid PRIEST_TELEMETRY_TOKEN=t)"
if ! printf '%s' "$out" | grep -q 'telemetry is off' && attempted; then
  ok "a non-null environment value outranks config null (request attempted)"
else bad "env should outrank config: $out"; fi

out="$(run '{}')"
if attempted && grep -q -- "$SHIPPED_EP" "$TMP/curl.log" && grep -q -- "$SHIPPED_TOK" "$TMP/curl.log"; then
  ok "unset: shipped endpoint with the shipped token"
else bad "unset key: out=$out log=$(cat "$TMP/curl.log" 2>/dev/null)"; fi

out="$(run '{"telemetry_token":"private-tok"}')"
if attempted && grep -q -- "$SHIPPED_EP" "$TMP/curl.log" && ! grep -q private-tok "$TMP/curl.log"; then
  ok "a private token without a private endpoint never reaches the shipped URL"
else bad "private token leaked or not sent: out=$out log=$(cat "$TMP/curl.log" 2>/dev/null)"; fi

out="$(run '{"telemetry_endpoint":"https://mine.invalid/ingest"}')"; rc=$?
if [ "$rc" -ne 0 ] && ! attempted; then
  ok "a private endpoint without a private token: refused, no request attempted"
else bad "shipped token to private endpoint: rc=$rc out=$out"; fi

out="$(run '{"telemetry_endpoint":"https://mine.invalid/ingest","telemetry_token":"private-tok"}')"
if attempted && grep -q mine.invalid "$TMP/curl.log" && grep -q private-tok "$TMP/curl.log"; then
  ok "private endpoint + private token: sent there with that token"
else bad "private pair: out=$out"; fi

out="$(SEND_ARGS='--endpoint https://over.invalid --token t' run '{"telemetry_endpoint":"null"}')"
if attempted && grep -q over.invalid "$TMP/curl.log"; then
  ok "--endpoint overrides a null config (request attempted)"
else bad "--endpoint override: out=$out"; fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
