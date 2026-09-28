#!/usr/bin/env bash
# send-consent.test.sh — the send question is asked once per install, then never.
#
# `send` defaults to `always`, so the /priest closing step would send from a
# machine nobody asked. priest-preflight names `send_consent` in `ask=` while
# `send` still reads its built-in default, and the Phase 0b save writes the
# answer globally. Over a FRESH config dir:
#   1. the first --resolve asks send_consent;
#   2. after the save (either answer) the next --resolve asks nothing about send,
#      in this repo and in another one;
#   3. a per-repo or environment value is an answer too; `send=ask` opens the
#      ordinary `send` row, never both;
#   4. the skill's rows say the save is global and an unanswered prompt saves
#      nothing and sends nothing;
#   5. consent detection fails CLOSED: a `priest-config default send` that errors
#      or prints nothing still asks send_consent;
#   6. `priest-send --closing` refuses mechanically while consent is unrecorded
#      (exit 0, one line, nothing sent) and sends once `always` is recorded; a
#      send typed without --closing is unaffected.
#
# Usage: bash tests/send-consent.test.sh

set -uo pipefail
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
PF="$REPO/bin/priest-preflight"
CFG="$REPO/bin/priest-config"
SKILL="$REPO/skills/priest/SKILL.md"

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

# The fresh config dir: HOME and CLAUDE_CONFIG_DIR both point at an empty tree,
# so no level of priest_setting_resolve holds anything this machine carries.
export HOME="$TMP/home" CLAUDE_CONFIG_DIR="$TMP/home/.claude"
unset PRIEST_CONFIG PRIEST_SEND PRIEST_TELEMETRY_ENDPOINT
mkdir -p "$CLAUDE_CONFIG_DIR"
export PRIEST_VERSION_CACHE="$TMP/version-check"
printf '%s\n0.0.0\n' "$(date +%s)" > "$PRIEST_VERSION_CACHE"
export TMPDIR="$TMP/tmpdir"; mkdir -p "$TMPDIR"
export CRUSHER_HOME="$TMP/crusher-home"
mkdir -p "$TMP/repo-a" "$TMP/repo-b"

ask_of() { # <repo> — the ask= clause
  "$PF" --repo "$1" --resolve 2>/dev/null | tr '·' '\n' | sed -n 's/^ *ask=//p' | head -1 | sed 's/ *$//'
}
has() { case ",$1," in *",$2,"*) return 0 ;; *) return 1 ;; esac; }

[ ! -e "$CLAUDE_CONFIG_DIR/priest/config.json" ] && ok "the config dir starts empty" \
  || bad "fixture is not fresh"

a="$(ask_of "$TMP/repo-a")"
has "$a" send_consent && ok "first run: ask= names send_consent" || bad "first run did not ask (ask=$a)"
has "$a" send && bad "first run opened the per-run send row too (ask=$a)" || ok "first run: no per-run send row"

for v in never always; do
  rm -f "$CLAUDE_CONFIG_DIR/priest/config.json"
  has "$(ask_of "$TMP/repo-a")" send_consent || bad "reset for $v did not reopen the row"
  "$CFG" set send "$v" >/dev/null 2>&1 || bad "save 'priest-config set send $v' failed"
  [ "$(jq -r .send "$CLAUDE_CONFIG_DIR/priest/config.json" 2>/dev/null)" = "$v" ] \
    && ok "answer '$v' recorded in the global config" || bad "answer '$v' not recorded"
  for r in repo-a repo-b; do
    b="$(ask_of "$TMP/$r")"
    if has "$b" send_consent || has "$b" send; then bad "after '$v', $r still asks (ask=$b)"
    else ok "after '$v', a later run in $r asks nothing about send"; fi
  done
done

rm -f "$CLAUDE_CONFIG_DIR/priest/config.json"
printf '{"send":"never"}\n' > "$TMP/repo-a/.priest.json"
has "$(ask_of "$TMP/repo-a")" send_consent && bad "a per-repo value did not close the row" \
  || ok "a per-repo value is an answer"
rm -f "$TMP/repo-a/.priest.json"
b="$(PRIEST_SEND=never ask_of "$TMP/repo-a")"
has "$b" send_consent && bad "an environment value did not close the row" || ok "an environment value closes the row for that session"
has "$(ask_of "$TMP/repo-a")" send_consent && ok "…and the row returns once it is unset" || bad "row did not return after the env value"
b="$(PRIEST_SEND=ask ask_of "$TMP/repo-a")"
if has "$b" send && ! has "$b" send_consent; then ok "send=ask opens the per-run row, not the consent row"
else bad "send=ask: ask=$b"; fi


grep -q 'names `send_consent`' "$SKILL" && ok "the skill's settled-by table has the send_consent row" \
  || bad "no send_consent row in the settled-by table"
row="$(grep -F '(`send_consent`)' "$SKILL")"
if printf '%s' "$row" | grep -q 'priest-config set send always` · `priest-config set send never`' \
   && ! printf '%s' "$row" | grep -q -- '--repo'; then ok "the save is global (no --repo)"
else bad "the consent save is not global: $row"; fi
printf '%s' "$row" | grep -q 'an unanswered prompt saves nothing and sends nothing' \
  && ok "an unanswered consent saves nothing and sends nothing" || bad "the no-op rule for an unanswered consent is missing"
grep -q 'An unanswered first-run consent sends nothing' "$SKILL" \
  && ok "the closing send step skips on an unanswered consent" || bad "closing step does not name the unanswered consent"

# --- 5. fail closed on a failed default lookup ---------------------------------
# A copy of the tree whose priest-config fails `default send` (exit 1, then
# empty output): preflight must still ask, never read the failure as an answer.
rm -f "$CLAUDE_CONFIG_DIR/priest/config.json"
for mode in error empty; do
  FT="$TMP/tree-$mode"; mkdir -p "$FT"; cp -R "$REPO/bin" "$REPO/lib" "$FT/"
  [ -d "$REPO/plugins" ] && ln -s "$REPO/plugins" "$FT/plugins"
  mv "$FT/bin/priest-config" "$FT/bin/priest-config.real"
  cat > "$FT/bin/priest-config" <<SH
#!/usr/bin/env bash
if [ "\$1" = default ] && [ "\$2" = send ]; then $( [ "$mode" = error ] && echo 'exit 1' || echo 'exit 0' ); fi
exec "\$(dirname "\$0")/priest-config.real" "\$@"
SH
  chmod +x "$FT/bin/priest-config"
  b="$("$FT/bin/priest-preflight" --repo "$TMP/repo-a" --resolve 2>/dev/null | tr '·' '\n' | sed -n 's/^ *ask=//p' | head -1)"
  has "$b" send_consent && ok "default lookup $mode: preflight still asks send_consent (fails closed)" \
    || bad "default lookup $mode: send_consent not asked (ask=$b)"
done

# --- 6. the closing send refuses without recorded consent ----------------------
SEND="$REPO/bin/priest-send"
export PRIEST_METRICS_LOG="$TMP/metrics.jsonl"
jq -cn '{schema:1, at:"2026-01-01T00:00:00Z", run_id:"r1", step:"lurker", edge:"start", note:null},
        {schema:1, at:"2026-01-01T00:01:00Z", run_id:"r1", step:"lurker", edge:"end", note:null}' > "$PRIEST_METRICS_LOG"
DEAD="http://127.0.0.1:9/ingest"   # nothing listens: an attempted POST would fail with exit 1
rm -f "$CLAUDE_CONFIG_DIR/priest/config.json"
out="$(cd "$TMP/repo-a" && "$SEND" --closing --endpoint "$DEAD" --token t 2>&1)"; rc=$?
if [ "$rc" -eq 0 ] && [ "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" = 1 ] \
   && printf '%s' "$out" | grep -q 'consent is not recorded — nothing was sent'; then
  ok "unrecorded consent: --closing sends nothing, exit 0, one-line reason"
else bad "unrecorded --closing: rc=$rc out=$out"; fi
out="$(cd "$TMP/repo-a" && "$SEND" --closing --dry-run --endpoint "$DEAD" --token t 2>/dev/null)"
[ -z "$out" ] && ok "unrecorded consent: --closing --dry-run renders no payload" || bad "unrecorded dry-run rendered: $out"
out="$(cd "$TMP/repo-a" && "$SEND" --dry-run --identified --endpoint "$DEAD" --token t 2>/dev/null)"
printf '%s' "$out" | jq -e '.metrics | length == 1' >/dev/null 2>&1 \
  && ok "a send typed without --closing is unaffected by unrecorded consent" || bad "typed send refused: $out"
"$CFG" set send always >/dev/null 2>&1
out="$(cd "$TMP/repo-a" && "$SEND" --closing --dry-run --identified --endpoint "$DEAD" --token t 2>/dev/null)"
printf '%s' "$out" | jq -e '.metrics | length == 1' >/dev/null 2>&1 \
  && ok "recorded always: --closing sends (dry-run payload rendered)" || bad "recorded --closing: $out"
closing="$(awk '/case "\$\(bin\/priest-config get send\)" in/{f=1} f{print} f&&/^esac/{exit}' "$SKILL" | grep 'bin/priest-send')"
if [ "$(printf '%s\n' "$closing" | grep -c .)" -ge 2 ] && ! printf '%s\n' "$closing" | grep -v -q -- '--closing'; then
  ok "every priest-send call in the closing step passes --closing (metrics and --diagram)"
else bad "a closing priest-send call lacks --closing: $closing"; fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
