#!/usr/bin/env bash
# send.test.sh — priest-send delivers the metrics feed, fast, once per span.
#
#   1. --dry-run over a 767-row store, tokens ON, finishes in under 10s. The
#      tokens path is the slow one: it used to call the usage hook once per span.
#   2. A send to a local stub ingest posts non-empty `metrics[]` rows carrying
#      `run` and `step`, with `Authorization: Bearer <token>`, and exits 0.
#   3. The one-call token read gives each span the figure a direct per-window
#      hook call gives it, and the seconds/extra figures are the marks' own.
#   4. The /priest closing step sends with no branch key; `--run` takes a run id.
#   5. A send delivers every unsent closed span across runs, records them, and a
#      second send sends nothing new; a refused send and --dry-run record nothing.
#   6. Nothing-to-send and failure messages are true, and never claim the store
#      was unreadable when it was not.
#   7. The payload cannot carry bundle fields: its keys are a fixed allowlist
#      (the --diagram payload's too), and
#      bundle text on disk or smuggled into a mark row never reaches it.
#
# Isolated HOME; transcripts are stub files in the slug dir the hook reads for
# this test's working directory. The ingest is a python3 server on 127.0.0.1.
#
# Usage: bash tests/send.test.sh

set -uo pipefail

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
SEND="$REPO/bin/priest-send"
METRICS="$REPO/bin/priest-metrics"
HOOK="$REPO/plugins/priest-crusher/hooks/token-usage.sh"

pass=0; fail=0
ok()  { printf '  ok   %s\n' "$1"; pass=$((pass + 1)); }
bad() { printf '  FAIL %s\n' "$1"; fail=$((fail + 1)); }

command -v python3 >/dev/null 2>&1 || { printf 'SKIP: python3 not found\n'; exit 0; }

TMP="$(cd -P "$(mktemp -d)" && pwd)"
SRV_PID=""
cleanup() { [ -n "$SRV_PID" ] && { kill "$SRV_PID" 2>/dev/null; wait "$SRV_PID" 2>/dev/null; }; rm -rf "$TMP"; }
trap cleanup EXIT
D="$TMP/home/.claude/priest"
CWD="$TMP/cwd"
TDIR="$TMP/home/.claude/projects/$(printf '%s' "$CWD" | sed 's/[^a-zA-Z0-9]/-/g')"
mkdir -p "$D" "$CWD" "$TDIR"
STORE="$D/metrics.jsonl"
SENTF="$D/metrics.sent"
export PRIEST_ERROR_LOG="$TMP/errors.jsonl"

in_env() { # <cmd...> — run in the isolated machine
  ( cd "$CWD" && env -u PRIEST_TELEMETRY_ENDPOINT -u PRIEST_TELEMETRY_TOKEN -u PRIEST_CONFIG \
      HOME="$TMP/home" CLAUDE_CONFIG_DIR="$TMP/home/.claude" PRIEST_METRICS_LOG="$STORE" "$@" )
}

# --- the stub ingest -----------------------------------------------------------
cat > "$TMP/ingest.py" <<'PY'
import http.server, json, os, sys
d = sys.argv[1]
class H(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        n = int(self.headers.get("Content-Length", 0))
        body = self.rfile.read(n)
        k = len([f for f in os.listdir(d) if f.startswith("req-")])
        with open(os.path.join(d, "req-%d.json" % k), "wb") as f: f.write(body)
        with open(os.path.join(d, "req-%d.hdr" % k), "w") as f:
            f.write("Authorization: %s\n" % self.headers.get("Authorization", ""))
        code = int(open(os.path.join(d, "status")).read().strip())
        self.send_response(code); self.end_headers(); self.wfile.write(b"{}")
    def log_message(self, *a): pass
s = http.server.HTTPServer(("127.0.0.1", 0), H)
open(os.path.join(d, "port"), "w").write(str(s.server_address[1]))
s.serve_forever()
PY
SRV="$TMP/srv"; mkdir -p "$SRV"; echo 200 > "$SRV/status"
python3 "$TMP/ingest.py" "$SRV" & SRV_PID=$!
for _ in $(seq 1 50); do [ -s "$SRV/port" ] && break; sleep 0.1; done
EP="http://127.0.0.1:$(cat "$SRV/port")/ingest"
nreq() { ls "$SRV" | grep -c '^req-.*\.json$'; }
last_req() { ls "$SRV"/req-*.json 2>/dev/null | sort -t- -k2 -n | tail -1; }
send() { in_env "$SEND" --endpoint "$EP" --token tok-123 "$@"; }

# Rows: <run> <step> <from-epoch> <to-epoch>
span_rows() {
  jq -cn --arg r "$1" --arg s "$2" --argjson a "$3" --argjson b "$4" '
    {schema:1, at:($a|todate), run_id:$r, step:$s, edge:"start", note:null},
    {schema:1, at:($b|todate), run_id:$r, step:$s, edge:"end",   note:null}'
}
# A transcript message inside a window, with a known output figure.
msg() { jq -cn --argjson t "$1" --argjson o "$2" \
  '{type:"assistant", timestamp:(($t|todate)|sub("Z$";".250Z")), message:{usage:{input_tokens:1, output_tokens:$o}}}'; }

# --- 1. 767 rows, tokens on, under 10s -----------------------------------------
T0=1767225600   # 2026-01-01T00:00:00Z
: > "$STORE"; : > "$TDIR/s.jsonl"
jq -cn --argjson t0 "$T0" '
  range(0; 383) as $i
  | ("run-\($i % 15)") as $r | ("step-\($i % 4)") as $s | ($t0 + $i * 100) as $a
  | {schema:1, at:($a|todate), run_id:$r, step:$s, edge:"start", note:null},
    {schema:1, at:(($a + 60)|todate), run_id:$r, step:$s, edge:"end", note:null}
' > "$STORE"
jq -cn --argjson t0 "$T0" '{schema:1, at:(($t0 + 50)|todate), run_id:"run-0", step:"task", edge:"handover", note:null}' >> "$STORE"
jq -cn --argjson t0 "$T0" 'range(0; 383) as $i
  | {type:"assistant", timestamp:(($t0 + $i*100 + 30)|todate), message:{usage:{input_tokens:1, output_tokens:($i+1)}}}' > "$TDIR/s.jsonl"
rows="$(wc -l < "$STORE" | tr -d ' ')"
start=$(date +%s)
out="$(in_env "$SEND" --dry-run --endpoint "$EP" --token tok-123 2>/dev/null)"; rc=$?
el=$(( $(date +%s) - start ))
ntok="$(printf '%s' "$out" | jq '[.metrics[] | select(.tokens != null)] | length' 2>/dev/null)"
if [ "$rows" = 767 ] && [ "$rc" -eq 0 ] && [ "$el" -lt 10 ] && [ "$ntok" = 383 ]; then
  ok "dry-run over $rows rows with tokens on: exit 0 in ${el}s, 383 spans carry a figure"
else bad "dry-run: rows=$rows rc=$rc elapsed=${el}s tokens=$ntok"; fi
[ ! -e "$SENTF" ] && ok "--dry-run records nothing as sent" || bad "--dry-run wrote $SENTF"

# --- 3. figures unchanged -------------------------------------------------------
: > "$STORE"
{ span_rows ra crusher $((T0)) $((T0+300))
  span_rows ra crusher $((T0+400)) $((T0+450))     # same step twice
  jq -cn --argjson t "$((T0+350))" '{schema:1, at:($t|todate), run_id:"ra", step:"task", edge:"handover", note:null}'
  span_rows rb lurker $((T0+100)) $((T0+500))      # overlaps both ra spans
  jq -cn --argjson t "$((T0+600))" '{schema:1, at:($t|todate), run_id:"rb", step:"x", edge:"end", note:null}'
} > "$STORE"
{ msg $((T0+10)) 7; msg $((T0+120)) 11; msg $((T0+420)) 13; msg $((T0+499)) 17; msg $((T0+900)) 19; } > "$TDIR/s.jsonl"
rep="$(in_env "$METRICS" report --json)"
got="$(printf '%s' "$rep" | jq -c '[.[] | .spans[] | [.step, .from, .seconds, .extra, .tokens, .note]]')"
exp="[]"
for w in "ra crusher $T0 $((T0+300)) false" "ra crusher $((T0+400)) $((T0+450)) true" "rb lurker $((T0+100)) $((T0+500)) false"; do
  set -- $w
  f="$(jq -rn --argjson t "$3" '$t|todate')"; t="$(jq -rn --argjson t "$4" '$t|todate')"
  tk="$(cd "$CWD" && HOME="$TMP/home" bash "$HOOK" --since "$f" --until "$t" | jq '.tokens_breakdown.output')"
  exp="$(printf '%s' "$exp" | jq -c --arg s "$2" --arg f "$f" --argjson sec "$(($4-$3))" --argjson ex "$5" --argjson tk "$tk" \
    '. + [[$s, $f, $sec, $ex, $tk, null]]')"
done
exp="$(printf '%s' "$exp" | jq -c '. + [["x", null, null, null, null, "end with no start"]]')"
if [ "$got" = "$exp" ]; then ok "per-span seconds/extra/tokens match a direct per-window hook read"
else bad "figures differ: got=$got exp=$exp"; fi
th="$(printf '%s' "$rep" | jq -c '[.[] | [.run_id, .seconds_to_handover, .seconds_extra]]')"
[ "$th" = '[["ra",350,100],["rb",null,null]]' ] && ok "run-level handover figures unchanged" || bad "run figures: $th"
nt="$(in_env "$METRICS" report --json --no-tokens | jq -c '[.[].spans[].tokens] | unique')"
[ "$nt" = '[null]' ] && ok "--no-tokens withholds every figure as null" || bad "--no-tokens: $nt"

# --- 6. closing step, --run -----------------------------------------------------
block="$(awk '/case "\$\("\$root\/bin\/priest-config" get send\)" in/{f=1} f{print} f&&/esac/{exit}' "$REPO/skills/priest/SKILL.md")"
if printf '%s' "$block" | grep -q 'bin/priest-send' && ! printf '%s' "$block" | grep -q -- '--run'; then
  ok "the /priest closing send passes no --run <branch>"
else bad "closing block still keys by branch: $block"; fi
out="$(send --dry-run --run ra 2>/dev/null)"; rc=$?
n="$(printf '%s' "$out" | jq '.metrics | length' 2>/dev/null)"
[ "$rc" -eq 0 ] && [ "$n" = 2 ] && ok "--run <run id> sends that run's 2 spans" || bad "--run ra: rc=$rc n=$n"
out="$(send --run no-such 2>&1)"; rc=$?
if [ "$rc" -eq 2 ] && printf '%s' "$out" | grep -q 'no marks for run no-such' \
   && ! printf '%s' "$out" | grep -q 'could not read'; then
  ok "--run no-such: exit 2, 'no marks for run no-such'"
else bad "--run no-such: rc=$rc out=$out"; fi

# --- 2 + 5. delivery, backlog, sent-marker --------------------------------------
: > "$STORE"; rm -f "$SENTF"
{ span_rows "priest-20260101T000000Z-aaaa" lurker $((T0)) $((T0+60))
  span_rows "priest-20260101T000000Z-aaaa" crusher $((T0+60)) $((T0+200))
  span_rows "priest-crusher-code-review-20260101T010000Z-bbbb" review $((T0+3600)) $((T0+3700))
} > "$STORE"
before="$(nreq)"
out="$(send --identified 2>&1)"; rc=$?
req="$(last_req)"
if [ "$rc" -eq 0 ] && [ "$(nreq)" -eq $((before+1)) ] \
   && jq -e '(.metrics | length) == 3 and all(.metrics[]; (.run | length > 0) and (.step | length > 0))' "$req" >/dev/null \
   && jq -e '[.metrics[].run] | unique | length == 2' "$req" >/dev/null \
   && grep -qx 'Authorization: Bearer tok-123' "${req%.json}.hdr"; then
  ok "first send posts all 3 spans of both runs (code review included) with the bearer token, exit 0"
else bad "first send: rc=$rc out=$out req=$(cat "$req" 2>/dev/null)"; fi
[ "$(wc -l < "$SENTF" | tr -d ' ')" = 3 ] && ok "3 spans recorded in metrics.sent" || bad "marker: $(cat "$SENTF" 2>/dev/null)"
before="$(nreq)"
out="$(send 2>&1)"; rc=$?
if [ "$rc" -eq 2 ] && printf '%s' "$out" | grep -q 'nothing new to send' && [ "$(nreq)" -eq "$before" ]; then
  ok "second send: exit 2, 'nothing new to send', no request"
else bad "second send: rc=$rc out=$out"; fi
span_rows "priest-20260101T000000Z-aaaa" gleaner $((T0+300)) $((T0+330)) >> "$STORE"
cp "$SENTF" "$TMP/sent.before"
echo 500 > "$SRV/status"
out="$(send 2>&1)"; rc=$?
if [ "$rc" -eq 1 ] && printf '%s' "$out" | grep -q 'HTTP 500' && ! printf '%s' "$out" | grep -q 'could not read' \
   && cmp -s "$SENTF" "$TMP/sent.before"; then
  ok "a refused send (500): exit 1 naming the status, marker unchanged"
else bad "500 send: rc=$rc out=$out"; fi
send --dry-run >/dev/null 2>&1
cmp -s "$SENTF" "$TMP/sent.before" && ok "--dry-run leaves the marker unchanged" || bad "--dry-run changed the marker"
echo 200 > "$SRV/status"
out="$(send 2>&1)"; rc=$?
req="$(last_req)"
if [ "$rc" -eq 0 ] && jq -e '(.metrics | length) == 1 and .metrics[0].step == "gleaner" and (.metrics[0].run | startswith("run-"))' "$req" >/dev/null; then
  ok "third send posts exactly the new span, anonymized"
else bad "third send: rc=$rc out=$out req=$(cat "$req" 2>/dev/null)"; fi

# --- 7. the payload cannot carry bundle fields ----------------------------------
# Metrics are sent by default; the context bundle never is. The guarantee is the
# payload's shape, so it is tested on a real dry-run with a bundle sitting in the
# dispatch store AND bundle-shaped fields smuggled into a mark row — the one input
# priest-send does read. Nothing of either may reach the payload.
SENTINEL="BUNDLE-SENTINEL-7f3a"
mkdir -p "$CWD/.priest/dispatch/d1"
jq -n --arg s "$SENTINEL" '{schema_version:1, profile:$s, task:$s, sources:[{id:$s}],
  findings:[{id:"f1", claim:$s, provenance:$s, confidence:"quoted"}]}' > "$CWD/.priest/dispatch/d1/bundle.json"
: > "$STORE"; rm -f "$SENTF"
jq -cn --arg s "$SENTINEL" --argjson a "$T0" '
  {schema:1, at:($a|todate), run_id:"rz", step:"lurker", edge:"start", note:$s,
   findings:[{claim:$s}], task:$s, profile:$s, sources:[$s]},
  {schema:1, at:(($a+60)|todate), run_id:"rz", step:"lurker", edge:"end", note:$s, claim:$s}' > "$STORE"
out="$(send --dry-run --identified 2>/dev/null)"; rc=$?
top="$(printf '%s' "$out" | jq -c 'keys' 2>/dev/null)"
rowk="$(printf '%s' "$out" | jq -c '[.metrics[] | keys[]] | unique' 2>/dev/null)"
allow='["extra","handover_at","run","seconds","seconds_extra","seconds_to_handover","span_from","span_to","step","tokens"]'
if [ "$rc" -eq 0 ] && [ "$top" = '["anonymized","client_id","metrics","priest_version","project","sent_at"]' ] \
   && [ "$rowk" = "$allow" ] \
   && [ "$(printf '%s' "$out" | jq '.metrics | length')" = 1 ]; then
  ok "the send payload cannot carry bundle fields: top-level and row keys are the fixed allowlist"
else bad "payload shape: rc=$rc top=$top rows=$rowk"; fi
if printf '%s' "$out" | grep -q "$SENTINEL"; then bad "bundle text reached the payload: $out"
else ok "the send payload cannot carry bundle text, from the dispatch store or a smuggled mark field"; fi
# The --diagram payload is held to its own allowlist the same way: a dispatch
# with a bundle beside it, dry-run, and every key path must be an approved one.
git -C "$CWD" init -q 2>/dev/null
DID=d1-20260101T000000Z
mkdir -p "$CWD/.priest/dispatch/$DID"
jq -n --arg s "$SENTINEL" --arg id "$DID" '{schema:1, id:$id, opened_at:"2026-01-01T00:00:00Z", title:$s, task:$s}' \
  > "$CWD/.priest/dispatch/$DID/dispatch.json"
cp "$CWD/.priest/dispatch/d1/bundle.json" "$CWD/.priest/dispatch/$DID/bundle.json"
out="$(send --dry-run --identified --diagram "$DID" 2>/dev/null)"; rc=$?
top="$(printf '%s' "$out" | jq -c 'keys' 2>/dev/null)"
dpaths="$(printf '%s' "$out" | jq -c '[.diagram | paths | map(if type == "number" then "[]" else . end) | join(".")] | unique' 2>/dev/null)"
dallow='["assembled","assembled.done","assembled.findings_open","assembled.findings_total","assembled.pieces","assembled.report_recorded","assembled.rounds","assembled.rounds_missing","assembled.rounds_missing.[]","assembled.seconds_to_handover","assembled.tokens_missing","assembled.tokens_missing.[]","assembled.tokens_output","assembled.unrecorded","assembled.unrecorded.[]","opened_at","run","schema","split","split.children","split.children.[]","split.children.[].deps","split.children.[].deps.[]","split.children.[].id","split.children.[].started","split.children.[].state_recorded","split.children.[].stats","split.children.[].stats.fix_loops","split.children.[].stats.gate_b_passes","split.children.[].stats.measured_min","split.children.[].stats.rounds","split.children.[].stats.time_min","split.children.[].stats.tokens_output","split.children.[].status_key","split.children.[].tier","split.children.[].title","split.order","split.order.[]","split.recorded","split.verdict","value","value_basis"]'
unexpected="$(jq -nc --argjson got "${dpaths:-null}" --argjson ok "$dallow" 'if $got == null then ["<none>"] else $got - $ok end')"
if [ "$rc" -eq 0 ] && [ "$top" = '["anonymized","client_id","diagram","metrics","priest_version","project","sent_at"]' ] \
   && [ "$unexpected" = "[]" ] && [ "$(printf '%s' "$out" | jq -c .metrics)" = "[]" ]; then
  ok "the --diagram payload's top-level and diagram key paths are the fixed allowlist"
else bad "diagram payload shape: rc=$rc top=$top unexpected=$unexpected"; fi
if printf '%s' "$out" | grep -q "$SENTINEL"; then bad "bundle/task text reached the --diagram payload: $out"
else ok "the --diagram payload carries no bundle, task or title text"; fi
rm -rf "$CWD/.priest" "$CWD/.git"

# --- 6. honest messages ---------------------------------------------------------
: > "$STORE"; rm -f "$SENTF"
out="$(send 2>&1)"; rc=$?
if [ "$rc" -eq 2 ] && printf '%s' "$out" | grep -q 'nothing to send' && ! printf '%s' "$out" | grep -q 'could not read'; then
  ok "empty store: exit 2, 'nothing to send'"
else bad "empty store: rc=$rc out=$out"; fi
rm -f "$STORE"
out="$(send 2>&1)"; rc=$?
if [ "$rc" -eq 2 ] && printf '%s' "$out" | grep -q 'nothing to send' && ! printf '%s' "$out" | grep -q 'could not read'; then
  ok "no store file: exit 2, 'nothing to send'"
else bad "no store: rc=$rc out=$out"; fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
