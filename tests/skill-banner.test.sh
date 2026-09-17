#!/usr/bin/env bash
# skill-banner.test.sh — the second trigger, and what it prints.
#
# `tests/no-silent-invocation.test.sh` holds the BOUND — exactly the set of triggers
# `install.sh` registers, none of which may decide, transmit, or write a run's state. That is a static
# sweep over the source. This file holds the BEHAVIOUR, which a sweep cannot
# reach:
#
#   - it speaks for a priest skill on BOTH routes a skill can start by
#   - it is silent for anybody else's skill, when off, and on junk input
#   - it exits 0 on every path, including the ones where its dependencies are absent
#   - its glyph table COVERS every skill this repo ships, and the glyphs render
#
# WHY THE COVERAGE CHECK IS THE IMPORTANT ONE. The table is hand-written and the
# skills are directories; nothing but this test connects them. A skill added
# without a glyph would be silently unbannered, which is indistinguishable from
# the banner being broken — and the person adding the skill is the last one who
# would notice.
#
# WHY THE CODEPOINT CHECK EXISTS. The hook's own comment claims every glyph is a
# single codepoint with emoji presentation and no U+FE0F variation selector,
# because a `U+FE0F` sequence renders at an inconsistent width across terminals
# and corrupts the alignment of the line it sits in. A claim in a comment that
# nothing checks is how the next glyph arrives with a selector on it.
#
# Usage: bash tests/skill-banner.test.sh

set -uo pipefail

export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
HOOK="$REPO/hooks/priest-skill-banner.sh"
pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

[ -f "$HOOK" ] || { bad "no banner hook at $HOOK"; printf '\n%d passed, %d failed\n' "$pass" "$fail"; exit 1; }
[ -x "$HOOK" ] || bad "the banner hook is not executable — it would be registered and never run"
command -v jq >/dev/null 2>&1 || { bad "jq is absent — this suite cannot judge the hook"; printf '\n%d passed, %d failed\n' "$pass" "$fail"; exit 1; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
STUB="$TMP/stub"; mkdir -p "$STUB"

# STUBBED, NOT FIXTURED. The hook's only dependency is `priest-config get banner`,
# and stubbing it tests exactly the gate rather than the settings resolver — which
# has its own suite and would otherwise decide this one's result.
stub_config() { # <value>
  cat > "$STUB/priest-config" <<EOF
#!/usr/bin/env bash
[ "\$1" = "get" ] && [ "\$2" = "banner" ] && printf '%s\n' "$1"
exit 0
EOF
  chmod +x "$STUB/priest-config"
}

run() { # <json> -> stdout; sets RC
  printf '%s' "$1" | PATH="$STUB:$PATH" "$HOOK"; RC=$?
}

prompt_json() { jq -n -c --arg p "$1" '{hook_event_name:"UserPromptSubmit", prompt:$p}'; }
skill_json()  { jq -n -c --arg s "$1" '{hook_event_name:"PreToolUse", tool_input:{skill:$s}}'; }

stub_config on

# --- 1. it speaks on both routes -------------------------------------------
# The two routes are not interchangeable and that is the whole reason there are
# two registrations: typing `/priest` produces NO Skill tool call, so a hook on
# PreToolUse alone is silent on the only path a human actually uses.
out="$(run "$(prompt_json '/priest fix the flaky test')"; :)"
if printf '%s' "$out" | jq -e '.systemMessage | test("priest")' >/dev/null 2>&1; then
  ok "the typed route (UserPromptSubmit) produces a banner"
else bad "no banner for a typed /priest: ${out:-<silent>}"; fi

out="$(run "$(skill_json 'priest-lurker')"; :)"
if printf '%s' "$out" | jq -e '.systemMessage | test("priest-lurker")' >/dev/null 2>&1; then
  ok "the model route (PreToolUse) produces a banner"
else bad "no banner for a Skill call: ${out:-<silent>}"; fi

# A plugin skill arrives as `plugin:skill`; the table is keyed on the bare name.
out="$(run "$(skill_json 'priest-crusher:priest-crusher-plan')"; :)"
if printf '%s' "$out" | jq -e '.systemMessage | test("priest-crusher-plan")' >/dev/null 2>&1; then
  ok "a plugin-prefixed skill name is resolved to its bare name"
else bad "plugin prefix not stripped: ${out:-<silent>}"; fi

# --- 2. the reply is a well-formed hook response ---------------------------
# Built by jq rather than printf precisely so this holds for a name carrying a
# quote or a dash; asserting it is what keeps the next edit from hand-rolling it.
out="$(run "$(prompt_json '/priest-gleaner')"; :)"
if printf '%s' "$out" | jq -e 'type=="object" and (.systemMessage|type=="string") and (keys|length==1)' >/dev/null 2>&1; then
  ok "the reply is a JSON object carrying exactly systemMessage"
else bad "malformed hook response: ${out:-<silent>}"; fi

# --- 3. silence, in every direction ----------------------------------------
silent() { # <label> <json>
  local out; out="$(run "$2"; :)"
  if [ -z "$out" ]; then ok "silent: $1"; else bad "spoke when it should not ($1): $out"; fi
}
silent "a skill that is not ours"        "$(skill_json 'some-other-skill')"
silent "a prompt that merely mentions /priest" "$(prompt_json 'what does /priest do?')"
silent "an unrelated slash command"      "$(prompt_json '/clear')"
# REGRESSION. sed applies its expression to every line, so before the `1` anchor
# this prompt produced a banner for a run nobody started — the reader-trains-
# themselves-to-ignore-it failure. A slash command is the first thing in the
# prompt or it is not one.
silent "a pasted doc with /priest on a LATER line" \
  "$(prompt_json 'here is a doc
some text
/priest-gleaner is a thing')"
silent "a prompt merely ending in a command"  "$(prompt_json 'compare this with /priest-ripper')"
silent "an event it is not registered on" '{"hook_event_name":"Stop"}'
silent "malformed json"                  'not json at all'
silent "empty input"                     ''

stub_config off
silent "the banner is turned off"        "$(prompt_json '/priest go')"
stub_config on

# priest not installed at all: the hook must be inert in every unrelated repo,
# because UserPromptSubmit fires on EVERY prompt everywhere.
out="$(printf '%s' "$(prompt_json '/priest go')" | PATH="$TMP/empty" "$HOOK" 2>/dev/null; :)"
if [ -z "$out" ]; then ok "silent when priest is not installed at all"
else bad "spoke with no priest on PATH: $out"; fi

# --- 4. exit 0 on every path ------------------------------------------------
# A non-zero PreToolUse hook can deny a tool call, and a non-zero
# UserPromptSubmit hook can block the prompt. Either would let a cosmetic banner
# break the session it decorates, which is the one failure that must be
# impossible.
rcs=""
for payload in "$(prompt_json '/priest go')" "$(skill_json 'priest-lurker')" \
               "$(skill_json 'nobody')" 'garbage' '' '{"hook_event_name":"Stop"}'; do
  run "$payload" >/dev/null 2>&1
  rcs="$rcs $RC"
done
stub_config off; run "$(prompt_json '/priest go')" >/dev/null 2>&1; rcs="$rcs $RC"; stub_config on
if [ -z "${rcs//[ 0]/}" ]; then ok "exits 0 on every path ($rcs )"
else bad "a non-zero exit can block a prompt or deny a tool call:$rcs"; fi

# --- 5. the table covers every skill this repo ships ------------------------
# The ratchet. Skills are directories and the table is hand-written; nothing else
# connects them, so a new skill would otherwise ship unbannered and nobody would
# be told.
missing=""
for d in "$REPO"/skills/*/ "$REPO"/plugins/priest-crusher/skills/*/; do
  [ -d "$d" ] || continue
  name="$(basename "$d")"
  out="$(run "$(skill_json "$name")"; :)"
  printf '%s' "$out" | jq -e '.systemMessage' >/dev/null 2>&1 || missing="$missing $name"
done
if [ -z "$missing" ]; then ok "every shipped skill has a glyph"
else bad "shipped skills with no glyph in the table:$missing"; fi

# --- 6. the glyphs are what the hook's comment claims -----------------------
glyphs="$(grep -oE "glyph='[^']+'" "$HOOK" | sed "s/glyph='//; s/'$//")"
n_glyphs="$(printf '%s\n' "$glyphs" | grep -c .)"
if [ "$n_glyphs" -ge 18 ]; then ok "the table carries $n_glyphs glyphs"
else bad "only $n_glyphs glyphs found — the table or this grep is wrong"; fi

if [ "$(printf '%s\n' "$glyphs" | sort -u | grep -c .)" -eq "$n_glyphs" ]; then
  ok "every glyph is distinct"
else bad "two skills share a glyph, which defeats the point of having one"; fi

# Single codepoint, and no U+FE0F anywhere. python3 is used rather than shell
# because the property IS about codepoints, and the shell has no view of them.
if command -v python3 >/dev/null 2>&1; then
  bad_glyphs="$(printf '%s\n' "$glyphs" | python3 -c '
import sys
out=[]
for line in sys.stdin:
    g=line.strip()
    if not g: continue
    if len(g)!=1 or any(ord(c)==0xFE0F for c in g):
        out.append(g+" (%s)"%" ".join("U+%04X"%ord(c) for c in g))
print(" ".join(out))
')"
  if [ -z "$bad_glyphs" ]; then ok "every glyph is one codepoint with no U+FE0F selector"
  else bad "a glyph needs a variation selector or is multi-codepoint: $bad_glyphs"; fi
fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
