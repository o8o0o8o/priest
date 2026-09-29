#!/usr/bin/env bash
# send-diagram.test.sh — `priest-send --diagram <id>` sends what fog g1 approved
# and nothing else.
#
#   1. Every child of the fixture dispatch is in the payload.
#   2. Every key path is on the allowlist, and no value carries the task text,
#      the dispatch title, the split reason, a branch or a path. Child titles
#      are allowed (g1) and are the one field the path check skips.
#   3. A bundle sentinel never reaches the payload.
#   4. `run` is the pseudonym a metrics send gives the same run id; a dispatch
#      with no metrics rows still gets one; --identified changes `run` only.
#   5. No id, an unknown id, an unreadable dispatch.json, or a model with a field
#      nobody approved: non-zero exit and no POST.
#   5b. --diagram with --run or --no-tokens is refused naming the flag, and a jq
#      projection failure that is not a non-task id gets its own message.
#   6. A dispatch that was never split sends its one piece with title null.
#
# Usage: bash tests/send-diagram.test.sh

set -uo pipefail
HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
pass=0; fail=0
ok()  { printf '  ok   %s\n' "$1"; pass=$((pass + 1)); }
bad() { printf '  FAIL %s\n' "$1"; fail=$((fail + 1)); }
command -v python3 >/dev/null 2>&1 || { printf 'SKIP: python3 not found\n'; exit 0; }
command -v openssl >/dev/null 2>&1 || { printf 'SKIP: openssl not found\n'; exit 0; }

TMP="$(cd -P "$(mktemp -d)" && pwd)"
SRV_PID=""
cleanup() { [ -n "$SRV_PID" ] && { kill "$SRV_PID" 2>/dev/null; wait "$SRV_PID" 2>/dev/null; }; rm -rf "$TMP"; }
trap cleanup EXIT
export PRIEST_ERROR_LOG="$TMP/errors.jsonl"

SECRET_TASK="SENTINEL-TASK-TEXT raw ask"
SECRET_TITLE="SENTINEL-DISPATCH-TITLE"
SECRET_REASON="SENTINEL-SPLIT-REASON"
SECRET_BUNDLE="SENTINEL-BUNDLE-MESSAGE"
BRANCH="feat/sentinel-branch-one"

CLONE="$TMP/clone"; WT="$TMP/wt"
git init -q "$CLONE"
ID=fixture-20260101T000000Z
DD="$CLONE/.priest/dispatch/$ID"; mkdir -p "$DD"
jq -n --arg wt "$WT" --arg id "$ID" --arg task "$SECRET_TASK" --arg title "$SECRET_TITLE" --arg br "$BRANCH" '
  {schema:1, id:$id, opened_at:"2026-01-01T00:00:00Z", title:$title, task:$task,
   value:{statement:"reviewers see the split", basis:"human"},
   stages:{ripper:{status:"ok", order:["t1","t2","t3"]}},
   children:{t1:{run:$br, worktree:$wt}}}' > "$DD/dispatch.json"
jq -n --arg r "$SECRET_REASON" '{assessment:{verdict:"split-needed", reason:$r}, tasks:[
  {id:"t1", title:"First piece", tier:"standard", depends_on:[]},
  {id:"t2", title:"Second piece", tier:"light", depends_on:["t1"]},
  {id:"t3", title:"Third piece", tier:"standard", depends_on:["t1"]}]}' > "$DD/decomposition.json"
jq -n --arg m "$SECRET_BUNDLE" '{schema:1, items:[{source:"slack", text:$m}]}' > "$DD/bundle.json"
mkdir -p "$WT/.priest/priest-crusher/$BRANCH"
jq -n '{phase:"self-verify", history:[{at:"2026-01-01T00:00:00Z"},{at:"2026-01-01T00:20:00Z"}],
  gates:{code_review:{rounds:[{}]}}, iteration:{fix:0}}' > "$WT/.priest/priest-crusher/$BRANCH/STATE.json"

# A dispatch that was never split: its single piece is titled with the dispatch title.
ID2=solo-20260102T000000Z
mkdir -p "$CLONE/.priest/dispatch/$ID2"
jq -n --arg id "$ID2" --arg title "$SECRET_TITLE" --arg task "$SECRET_TASK" \
  '{schema:1, id:$id, opened_at:"2026-01-02T00:00:00Z", title:$title, task:$task}' > "$CLONE/.priest/dispatch/$ID2/dispatch.json"
ID3=broken-20260103T000000Z
mkdir -p "$CLONE/.priest/dispatch/$ID3"; printf 'not json' > "$CLONE/.priest/dispatch/$ID3/dispatch.json"

cat > "$TMP/ingest.py" <<'PY'
import http.server, os, sys
d = sys.argv[1]
class H(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        body = self.rfile.read(int(self.headers.get("Content-Length", 0)))
        k = len([f for f in os.listdir(d) if f.startswith("req-")])
        open(os.path.join(d, "req-%d.json" % k), "wb").write(body)
        self.send_response(200); self.end_headers(); self.wfile.write(b"{}")
    def log_message(self, *a): pass
s = http.server.HTTPServer(("127.0.0.1", 0), H)
open(os.path.join(d, "port"), "w").write(str(s.server_address[1]))
s.serve_forever()
PY
SRV="$TMP/srv"; mkdir -p "$SRV"
python3 "$TMP/ingest.py" "$SRV" & SRV_PID=$!
for _ in $(seq 1 50); do [ -s "$SRV/port" ] && break; sleep 0.1; done
EP="http://127.0.0.1:$(cat "$SRV/port")/ingest"
nreq() { ls "$SRV" | grep -c '^req-.*\.json$'; }

STORE="$TMP/home/.claude/priest/metrics.jsonl"; mkdir -p "$(dirname "$STORE")"; : > "$STORE"
run_send() { # <bin dir> <args...>
  local bin="$1"; shift
  ( cd "$CLONE" && env -u PRIEST_TELEMETRY_ENDPOINT -u PRIEST_TELEMETRY_TOKEN -u PRIEST_CONFIG \
      HOME="$TMP/home" CLAUDE_CONFIG_DIR="$TMP/home/.claude" PRIEST_METRICS_LOG="$STORE" \
      "$bin/priest-send" --endpoint "$EP" --token tok-123 "$@" )
}
send() { run_send "$REPO/bin" "$@"; }

# --- 1-3. the payload ----------------------------------------------------------
P="$(send --diagram "$ID" --dry-run 2>/dev/null)"; rc=$?
[ "$rc" -eq 0 ] && ok "--diagram --dry-run exits 0" || bad "--diagram --dry-run exited $rc"
[ "$(printf '%s' "$P" | jq -c '[.diagram.split.children[].id]')" = '["t1","t2","t3"]' ] \
  && ok "every child of the dispatch is in the payload" || bad "children: $(printf '%s' "$P" | jq -c '.diagram.split.children')"
[ "$(printf '%s' "$P" | jq -c '[.diagram.split.children[].title]')" = '["First piece","Second piece","Third piece"]' ] \
  && ok "child titles are sent (g1)" || bad "child titles wrong"
printf '%s' "$P" | jq -e '.diagram.value == "reviewers see the split" and .metrics == []' >/dev/null \
  && ok "the value statement is sent, and no metrics rows" || bad "value/metrics wrong"

ALLOWED='["project","client_id","sent_at","priest_version","anonymized","metrics",
 "diagram","diagram.schema","diagram.run","diagram.opened_at","diagram.value","diagram.value_basis",
 "diagram.split","diagram.split.recorded","diagram.split.verdict","diagram.split.order","diagram.split.order.[]",
 "diagram.split.children","diagram.split.children.[]","diagram.split.children.[].id",
 "diagram.split.children.[].title","diagram.split.children.[].tier","diagram.split.children.[].deps",
 "diagram.split.children.[].deps.[]","diagram.split.children.[].started","diagram.split.children.[].state_recorded",
 "diagram.split.children.[].status_key","diagram.split.children.[].stats",
 "diagram.split.children.[].stats.time_min","diagram.split.children.[].stats.measured_min",
 "diagram.split.children.[].stats.rounds","diagram.split.children.[].stats.gate_b_passes",
 "diagram.split.children.[].stats.fix_loops","diagram.split.children.[].stats.tokens_output",
 "diagram.assembled","diagram.assembled.report_recorded","diagram.assembled.findings_total",
 "diagram.assembled.findings_open","diagram.assembled.done","diagram.assembled.pieces",
 "diagram.assembled.unrecorded","diagram.assembled.unrecorded.[]","diagram.assembled.seconds_to_handover",
 "diagram.assembled.rounds","diagram.assembled.rounds_missing","diagram.assembled.rounds_missing.[]",
 "diagram.assembled.tokens_output","diagram.assembled.tokens_missing","diagram.assembled.tokens_missing.[]"]'
extra="$(printf '%s' "$P" | jq -r --argjson a "$ALLOWED" '[paths | map(if type == "number" then "[]" else . end) | join(".")] | unique - $a | join(", ")')"
[ -z "$extra" ] && ok "every key path is on the allowlist" || bad "keys off the allowlist: $extra"

nontitle="$(printf '%s' "$P" | jq -c 'del(.diagram.split.children[].title)')"
for s in "$SECRET_TASK" "$SECRET_TITLE" "$SECRET_REASON" "$SECRET_BUNDLE" "$BRANCH" "$ID" "$TMP" "$WT" "$CLONE"; do
  printf '%s' "$P" | grep -qF -- "$s" && bad "payload carries: $s" || ok "payload does not carry: ${s:0:40}"
done
printf '%s' "$nontitle" | grep -qE '"/|\.priest/|[0-9a-f]{40}' && bad "a path or SHA outside titles" || ok "no path or SHA outside titles"

# --- 4. the pseudonym ------------------------------------------------------------
run="$(printf '%s' "$P" | jq -r .diagram.run)"
case "$run" in run-[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]) ok "run is a pseudonym (no metrics rows for it)";; *) bad "run is $run";; esac
jq -cn --arg r "$ID" '{schema:1, at:"2026-01-01T00:00:00Z", run_id:$r, step:"crusher", edge:"start", note:null},
  {schema:1, at:"2026-01-01T00:05:00Z", run_id:$r, step:"crusher", edge:"end", note:null}' > "$STORE"
mrun="$(send --dry-run --no-tokens 2>/dev/null | jq -r '.metrics[0].run')"
[ "$mrun" = "$run" ] && ok "the diagram's run matches the metrics rows' run" || bad "diagram $run vs metrics $mrun"
I="$(send --diagram "$ID" --dry-run --identified 2>/dev/null)"
printf '%s' "$I" | jq -e --arg id "$ID" '.diagram.run == $id and .anonymized == false' >/dev/null \
  && ok "--identified sends the clear id" || bad "--identified run wrong"
printf '%s' "$I" | grep -qF -- "$SECRET_TASK" && bad "--identified lifted the allowlist" || ok "--identified keeps the allowlist"

# --- the POST --------------------------------------------------------------------
before="$(nreq)"
send --diagram "$ID" >/dev/null 2>&1 && [ "$(nreq)" -eq $((before + 1)) ] \
  && ok "a real send posts once and exits 0" || bad "real send failed or did not post"
[ ! -e "$TMP/home/.claude/priest/metrics.sent" ] && ok "a diagram send records nothing in metrics.sent" || bad "metrics.sent was written"

# --- 5. refusals post nothing ------------------------------------------------------
refuse() { # <label> <bin> <args...>
  local label="$1" bin="$2"; shift 2; local n; n="$(nreq)"
  if run_send "$bin" "$@" >/dev/null 2>&1; then bad "$label: exited 0"
  elif [ "$(nreq)" -ne "$n" ]; then bad "$label: posted"
  else ok "$label: refused, nothing posted"; fi
}
refuse "no id"                 "$REPO/bin" --diagram
refuse "unknown id"            "$REPO/bin" --diagram nope-20990101T000000Z
refuse "unreadable dispatch"   "$REPO/bin" --diagram "$ID3"

STUB="$TMP/stubrepo"; mkdir -p "$STUB"; cp -R "$REPO/bin" "$REPO/lib" "$STUB/"
[ -f "$REPO/VERSION" ] && cp "$REPO/VERSION" "$STUB/"
good="$(cd "$CLONE" && "$REPO/bin/priest-diagram" "$ID" --model)"
printf '#!/bin/sh\nprintf %%s %q\n' "$(printf '%s' "$good" | jq -c '.split.children[0].stats.secret = "x"')" > "$STUB/bin/priest-diagram"
chmod +x "$STUB/bin/priest-diagram"
refuse "a nested field nobody approved" "$STUB/bin" --diagram "$ID"
printf '#!/bin/sh\nprintf %%s %q\n' "$(printf '%s' "$good" | jq -c '.split.children[0].id = "../etc"')" > "$STUB/bin/priest-diagram"
refuse "a child id that is not a task id" "$STUB/bin" --diagram "$ID"

# --- 5b. named refusals ------------------------------------------------------------
says() { # <label> <expected stderr substring> <bin> <args...>
  local label="$1" want="$2" bin="$3"; shift 3; local n err; n="$(nreq)"
  if err="$(run_send "$bin" "$@" 2>&1 >/dev/null)"; then bad "$label: exited 0"
  elif [ "$(nreq)" -ne "$n" ]; then bad "$label: posted"
  elif printf '%s' "$err" | grep -qF -- "$want"; then ok "$label: refused with '$want'"
  else bad "$label: message was: $err"; fi
}
says "--diagram with --run"       "--run cannot be combined with --diagram"       "$REPO/bin" --diagram "$ID" --run "$ID"
says "--diagram with --no-tokens" "--no-tokens cannot be combined with --diagram" "$REPO/bin" --diagram "$ID" --no-tokens
says "a non-task id still names the id" "not a task id" "$STUB/bin" --diagram "$ID"
printf '#!/bin/sh\nprintf %%s %q\n' "$(printf '%s' "$good" | jq -c '.split.children[0].status = "x"')" > "$STUB/bin/priest-diagram"
says "a projection failure that is not an id" "could not project the diagram model" "$STUB/bin" --diagram "$ID"
if run_send "$STUB/bin" --diagram "$ID" 2>&1 | grep -qF "not a task id"; then bad "a projection failure is reported as a bad id"
else ok "a projection failure is not reported as a bad id"; fi

# --- 6. no split -----------------------------------------------------------------
S="$(send --diagram "$ID2" --dry-run 2>/dev/null)"
printf '%s' "$S" | jq -e '.diagram.split.children | length == 1 and .[0].id == "run" and .[0].title == null' >/dev/null \
  && ok "an unsplit dispatch sends its piece with title null" || bad "unsplit: $(printf '%s' "$S" | jq -c .diagram.split.children)"
printf '%s' "$S" | grep -qF -- "$SECRET_TITLE" && bad "unsplit payload carries the dispatch title" || ok "unsplit payload has no dispatch title"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
