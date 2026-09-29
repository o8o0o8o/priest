#!/usr/bin/env bash
# diagram.test.sh — bin/priest-diagram draws a dispatch from its records, read-only.
#
# What it holds: the three bands and every child id reach the page; a missing
# stage artifact is "not recorded" (null in the model), never 0 and never a
# failure; no id means the latest dispatch; every call redraws; and nothing but
# the page is written — no STATE.json, no run file, no dispatch record.
#
# Usage: bash tests/diagram.test.sh

set -uo pipefail
export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }
command -v jq >/dev/null 2>&1 || { printf 'FAIL jq is required for this suite\n'; exit 1; }

TMP="$(mktemp -d)"; INJ="$(mktemp -d)"; trap 'rm -rf "$TMP" "$INJ"' EXIT
CLONE="$TMP/clone"; WT="$TMP/wt"
git init -q "$CLONE"
diagram() { bash "$REPO/bin/priest-diagram" "$@"; }

# --- fixture: a split of three, two started, one waiting at its merge gate -----
ID=fixture-20260101T000000Z
DD="$CLONE/.priest/dispatch/$ID"; mkdir -p "$DD"
jq -n --arg wt "$WT" --arg id "$ID" '{schema:1,id:$id,opened_at:"2026-01-01T00:00:00Z",
  title:"Fixture task",task:"Draw the fixture",value:{statement:"someone benefits",basis:"human"},
  stages:{ripper:{status:"ok",order:["t1","t2","t3"]}},
  children:{t1:{run:"feat/one",worktree:$wt},t2:{run:"feat/two",worktree:$wt}}}' > "$DD/dispatch.json"
jq -n '{assessment:{verdict:"split-needed",reason:"three parts"},tasks:[
  {id:"t1",title:"First",tier:"standard",depends_on:[]},
  {id:"t2",title:"Second",tier:"light",depends_on:["t1"]},
  {id:"t3",title:"Third",tier:"standard",depends_on:["t1"]}]}' > "$DD/decomposition.json"
jq -n '{summary:{total:4,by_disposition:{open:1}}}' > "$DD/report.json"
mkdir -p "$WT/.priest/priest-crusher/feat/one" "$WT/.priest/priest-crusher/feat/two"
jq -n '{phase:"done",history:[{at:"2026-01-01T00:00:00Z"},{at:"2026-01-01T00:42:00Z"}],
  gates:{code_review:{rounds:[{},{}]},gate_b:{passes:[{}]},merge:{required:false}},iteration:{fix:1},
  actuals:{duration_min:30,tokens_breakdown:{output:120000}}}' > "$WT/.priest/priest-crusher/feat/one/STATE.json"
jq -n '{phase:"handover",history:[{at:"2026-01-01T01:00:00Z"},{at:"2026-01-01T01:10:00Z"}],
  gates:{code_review:{rounds:[{}]},merge:{required:true,acked:false}}}' > "$WT/.priest/priest-crusher/feat/two/STATE.json"

snapshot() { find "$TMP" -type f ! -name 'diagram.html' -exec shasum {} + | sort; }
before="$(snapshot)"

# --- the full dispatch ----------------------------------------------------------
M="$(diagram "$ID" --repo "$CLONE" --model)" && ok "--model exits 0" || bad "--model failed"
printf '%s' "$M" | jq -e '.schema == 1' >/dev/null && ok "model is JSON with a schema" || bad "model has no schema field"
for c in t1 t2 t3; do
  printf '%s' "$M" | jq -e --arg c "$c" '[.split.children[].id] | index([$c])' >/dev/null \
    && ok "child $c is in the model" || bad "child $c missing from the model"
done
printf '%s' "$M" | jq -e '.split.children[0].status.key == "done" and .split.children[1].status.key == "held" and .split.children[2].status.key == "idle"' >/dev/null \
  && ok "status: done / held at merge gate / not started" || bad "child statuses wrong: $(printf '%s' "$M" | jq -c '[.split.children[].status.key]')"
printf '%s' "$M" | jq -e '.split.children[0].stats == {time_min:42,measured_min:30,rounds:2,gate_b_passes:1,fix_loops:1,tokens_output:120000}' >/dev/null \
  && ok "piece figures come from the piece's state" || bad "piece figures wrong: $(printf '%s' "$M" | jq -c '.split.children[0].stats')"
printf '%s' "$M" | jq -e '.split.children[2].stats == null' >/dev/null \
  && ok "an unstarted piece has no figures (null, not 0)" || bad "unstarted piece carries figures"
printf '%s' "$M" | jq -e '.assembled.rounds == 3 and .assembled.tokens_output == 120000 and .assembled.tokens_missing == ["t2"] and .assembled.findings_total == 4' >/dev/null \
  && ok "run totals sum the started pieces and name the partial" || bad "totals wrong: $(printf '%s' "$M" | jq -c .assembled)"

OUT="$(diagram "$ID" --repo "$CLONE")" && ok "page render exits 0" || bad "page render failed"
[ "$OUT" = "$DD/diagram.html" ] && ok "default page path is beside the records, and printed" || bad "unexpected path: $OUT"
page="$(cat "$OUT" 2>/dev/null)"
for band in '"TASK"' '"data-band":"split"' '"ASSEMBLED"'; do
  printf '%s' "$page" | grep -q -- "$band" && ok "page carries band marker $band" || bad "page lacks band marker $band"
done
emb="$(printf '%s' "$page" | sed -n 's/^const MODEL=\(.*\);$/\1/p')"
printf '%s' "$emb" | jq -e --argjson m "$M" '. == $m' >/dev/null \
  && ok "the page embeds exactly the model --model prints" || bad "embedded model differs from --model"
for c in t1 t2 t3; do printf '%s' "$emb" | grep -q "\"$c\"" && ok "child $c is on the page" || bad "child $c missing from the page"; done
# Every URL the page could load — script/link/img src or href, fetch(), CSS url() —
# and the ones that leave the machine. A word grep over the command proved nothing
# about the page; this reads the page itself.
external_urls() { # <file>
  grep -oE '(src|href)=["'"'"'][^"'"'"']*|fetch\(["'"'"'`][^"'"'"'`]*|url\(["'"'"']?[^)"'"'"']*' "$1" \
    | sed -E 's/^(src|href)=.//; s/^fetch\(.//; s/^url\(["'"'"']?//' | grep -E '^(https?:)?//'
}
external_urls "$OUT" >/dev/null && bad "page loads an external URL: $(external_urls "$OUT" | head -1)" || ok "page loads no external URL"
sed 's#<head>#<head><script src="https://cdn.example/x.js"></script>#' "$OUT" > "$INJ/inj-src.html"
external_urls "$INJ/inj-src.html" >/dev/null && ok "an injected external script src is caught" || bad "network check missed an injected external src"
printf '%s' "$page" | grep -q "$WT" && bad "page leaks a worktree path" || ok "no path on the page"

# --- every call redraws ---------------------------------------------------------
printf 'stale' > "$OUT"; diagram "$ID" --repo "$CLONE" >/dev/null
grep -q stale "$OUT" && bad "second call reused the old page" || ok "every call redraws"

# --- no id means the latest dispatch --------------------------------------------
OLD=older-20250101T000000Z; mkdir -p "$CLONE/.priest/dispatch/$OLD"
jq -n --arg id "$OLD" '{schema:1,id:$id,opened_at:"2025-01-01T00:00:00Z",title:"Old"}' > "$CLONE/.priest/dispatch/$OLD/dispatch.json"
before="$before
$(shasum "$CLONE/.priest/dispatch/$OLD/dispatch.json")"
before="$(printf '%s\n' "$before" | sort)"
[ "$(diagram --repo "$CLONE" --model | jq -r .id)" = "$ID" ] && ok "no id picks the newest dispatch" || bad "no id did not pick the newest"

# --- missing stage artifacts render "not recorded" and never fail -----------------
M2="$(diagram "$OLD" --repo "$CLONE" --model)" && ok "a dispatch with no split, report or children renders" || bad "bare dispatch failed"
printf '%s' "$M2" | jq -e '.split.recorded == false and .assembled.report_recorded == false and .assembled.findings_total == null and .assembled.rounds == null and (.split.children | length) == 1' >/dev/null \
  && ok "missing split and report are null (not recorded), not 0" || bad "bare model wrong: $M2"
diagram "$OLD" --repo "$CLONE" >/dev/null && ok "bare dispatch page renders" || bad "bare dispatch page failed"
grep -q 'not recorded' "$REPO/lib/diagram.html" && ok "renderer prints null as 'not recorded'" || bad "renderer has no not-recorded wording"
diagram nope-id --repo "$CLONE" >/dev/null 2>&1; [ $? -eq 2 ] && ok "unknown dispatch exits 2" || bad "unknown dispatch did not exit 2"

# --- a started piece with no review rounds is "not recorded", not 0 ---------------
NR_ID=norounds-20240101T000000Z; mkdir -p "$CLONE/.priest/dispatch/$NR_ID" "$WT/.priest/priest-crusher/feat/three"
jq -n '{phase:"execute",history:[{at:"2026-01-01T00:00:00Z"}]}' > "$WT/.priest/priest-crusher/feat/three/STATE.json"
jq -n --arg wt "$WT" --arg id "$NR_ID" '{schema:1,id:$id,opened_at:"2024-01-01T00:00:00Z",title:"No rounds",run:"feat/three",worktree:$wt}' > "$CLONE/.priest/dispatch/$NR_ID/dispatch.json"
before="$(printf '%s\n%s\n%s\n' "$before" "$(shasum "$CLONE/.priest/dispatch/$NR_ID/dispatch.json")" "$(shasum "$WT/.priest/priest-crusher/feat/three/STATE.json")" | sort)"
M3="$(diagram "$NR_ID" --repo "$CLONE" --model)"
printf '%s' "$M3" | jq -e '.assembled.rounds == null' >/dev/null \
  && ok "run rounds with no recorded round is null, not 0" || bad "rounds summed to $(printf '%s' "$M3" | jq -c .assembled.rounds)"
printf '%s' "$M3" | jq -e '.split.children[0].started == true and .split.children[0].status.key == "running"' >/dev/null \
  && ok "a dispatch that is not a split reads its own run's state" || bad "unsplit dispatch ignored its run: $(printf '%s' "$M3" | jq -c .split.children[0])"

# --- a pointer whose state is gone is "not recorded", not "not started" -------------
GONE=gone-20230101T000000Z; mkdir -p "$CLONE/.priest/dispatch/$GONE"
jq -n --arg id "$GONE" '{schema:1,id:$id,opened_at:"2023-01-01T00:00:00Z",title:"Gone",children:{t1:{run:"feat/reclaimed",worktree:"/nonexistent/wt"}}}' > "$CLONE/.priest/dispatch/$GONE/dispatch.json"
printf '[{"title":"no id"}]' > "$CLONE/.priest/dispatch/$GONE/decomposition.json"
before="$(printf '%s\n%s\n%s\n' "$before" "$(shasum "$CLONE/.priest/dispatch/$GONE/dispatch.json")" "$(shasum "$CLONE/.priest/dispatch/$GONE/decomposition.json")" | sort)"
M4="$(diagram "$GONE" --repo "$CLONE" --model)" && ok "a malformed decomposition does not fail the model" || bad "malformed decomposition failed the model"
printf '%s' "$M4" | jq -e '.split.children[0].status.key == "unknown" and .split.children[0].state_recorded == false and .assembled.unrecorded == ["t1"] and .split.recorded == false' >/dev/null \
  && ok "a reclaimed run is 'state not recorded', not 'not started'" || bad "reclaimed run misreported: $M4"

# --- --out may never overwrite a run's state -----------------------------------------
diagram "$ID" --repo "$CLONE" --out "$WT/.priest/priest-crusher/feat/one/STATE.json" >/dev/null 2>&1 \
  && bad "--out onto a STATE.json was accepted" || ok "--out onto a STATE.json is refused"
diagram "$ID" --repo "$CLONE" --out "$WT/.priest/priest-crusher/feat/one/page.html" >/dev/null 2>&1 \
  && bad "--out inside a run directory was accepted" || ok "--out inside a run directory is refused"
[ ! -e "$WT/.priest/priest-crusher/feat/one/page.html" ] && ok "a refused --out writes nothing" || bad "a refused --out left a file"
# A commit SHA, short or full: a 7+ hex word holding both a digit and a letter, so a
# plain count or a date run of digits is not mistaken for one.
has_sha() { grep -oE '\b[0-9a-f]{7,40}\b' "$1" | grep '[a-f]' | grep -q '[0-9]'; }
has_sha "$OUT" && bad "page carries a SHA" || ok "no SHA on the page"
sed 's#<head>#<head><!-- 4ae7eb4 -->#' "$OUT" > "$INJ/inj-sha.html"
has_sha "$INJ/inj-sha.html" && ok "an injected short SHA is caught" || bad "SHA check missed an injected 7-hex SHA"

# --- a child entry that is not an object is a named error, not a jq crash ---------
for kids in '{"t1":"feat/x"}' '[1]'; do
  NO=nonobj-20220101T000000Z; mkdir -p "$CLONE/.priest/dispatch/$NO"
  jq -n --arg id "$NO" --argjson k "$kids" '{schema:1,id:$id,opened_at:"2022-01-01T00:00:00Z",children:$k}' > "$CLONE/.priest/dispatch/$NO/dispatch.json"
  err="$(diagram "$NO" --repo "$CLONE" --model 2>&1 >/dev/null)"; rc=$?
  [ "$rc" -eq 2 ] && printf '%s' "$err" | grep -q 'not an object: children\.' && ! printf '%s' "$err" | grep -q 'jq: error' \
    && ok "non-object child $kids exits 2 with a named error" || bad "non-object child $kids: rc=$rc err=$err"
  rm -rf "$CLONE/.priest/dispatch/$NO"
done

# --- read-only: nothing but diagram.html changed ----------------------------------
after="$(snapshot)"
[ "$before" = "$after" ] && ok "no STATE.json, run file or record was written" || bad "files changed: $(diff <(printf '%s\n' "$before") <(printf '%s\n' "$after") | head -5)"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
