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
#   - it exits 0 on every path, including the ones where either dependency is
#     absent — `priest-config`, and the stage registry it now sources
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

# STUBBED, NOT FIXTURED. `priest-config get banner` is stubbed so these cases test
# exactly the gate rather than the settings resolver, which has its own suite and
# would otherwise decide this one's result.
#
# IT IS NO LONGER THE HOOK'S ONLY DEPENDENCY, and this comment said it was for one
# round. Since the stage arms moved into `PRIEST_STAGES` the hook also sources
# `lib/priest-present.sh`, guarded, and that second dependency is NOT stubbed —
# section 7 below runs against a tree where it is missing, because the whole point
# of the guard is what happens when it is.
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

# EVERY PAYLOAD CARRIES A `cwd`, AND IT IS NOT DECORATION. The hook's first act
# after draining stdin is a cheap reject: `case "$input" in *priest*) ;; *) exit 0`
# (see its own comment — it fires on every prompt in every repo, so a payload with
# no "priest" anywhere cannot produce a banner and is thrown out before anything
# else costs a subprocess).
#
# A payload built from the skill name alone therefore never reaches the code most
# of the silence cases below are about. `skill_json 'lurker'` was rejected at that
# line, not by the allow list — so the three bare-stage-name cases added to hold
# the prefix fix passed identically with the fix reverted, which is a guard that
# cannot fail. A real payload in this repo carries the clone path, and the clone
# is called `priest`.
#
# So the `cwd` is what makes these cases exercise the allow list at all. It is the
# realistic value, not a contrived one, and every silence case built through these
# two helpers gains the same reach.
#
# TWO CASES BELOW ARE DELIBERATELY NOT BUILT THROUGH THEM — malformed JSON and
# empty input — because their subject is input the hook cannot parse, so there is
# nowhere to put a `cwd` and the cheap reject is the path they are about. Saying
# which cases the helpers do not cover is the point: an earlier draft of this
# comment claimed every silence case in the file was strengthened, which was
# false for exactly those two and for the unregistered-event case, and the last
# of those was a real gap rather than a legitimate exception.
CWD='/Users/someone/project/priest'
prompt_json() { jq -n -c --arg p "$1" --arg c "$CWD" '{hook_event_name:"UserPromptSubmit", cwd:$c, prompt:$p}'; }
skill_json()  { jq -n -c --arg s "$1" --arg c "$CWD" '{hook_event_name:"PreToolUse", cwd:$c, tool_input:{skill:$s}}'; }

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
# REGRESSION, and the registry is what introduced it. The stage lookup was
# written `priest_stage_field "${skill#priest-}"`, and parameter expansion strips
# an OPTIONAL prefix — so a skill named plainly `lurker` matched, and so did
# `anyone:ripper`, because the PreToolUse arm has already reduced `plugin:skill`
# to its bare name. The hand-written table it replaced keyed on `priest-lurker`
# and these fell to `*) exit 0`. Three of them are this project's own RETIRED
# skill names, which may still sit in a shared ~/.claude/skills.
# These three reach the allow list only because of the `cwd` above; without it the
# cheap reject answers first and the cases hold nothing. Verified by reverting the
# prefix fix: with `cwd` they banner, without it they are silent either way.
silent "a bare stage name with no priest- prefix" "$(skill_json 'lurker')"
silent "another bare stage name"                  "$(skill_json 'gleaner')"
silent "somebody else's plugin with our stage name" "$(skill_json 'other:ripper')"
# BUILT WITH A `cwd` FOR THE SAME REASON AS THE REST. Written as a bare
# `{"hook_event_name":"Stop"}` this case never reached the event `case` at all —
# the cheap reject answered it, so replacing the unregistered-event arm with a
# speaking one left the suite green. It is the one case here whose name promises
# a specific arm, so it is the one that has to get there.
silent "an event it is not registered on" \
  "$(jq -n -c --arg c "$CWD" '{hook_event_name:"Stop", cwd:$c}')"
# THESE TWO CANNOT CARRY A cwd AND MUST NOT. Their whole subject is input the
# hook cannot parse, so there is nowhere to put one — and the path they exercise
# IS the cheap reject and the stdin drain. They are answered before any parsing,
# which is the behaviour being asserted rather than a gap in it.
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
               "$(skill_json 'nobody')" 'garbage' '' \
               "$(jq -n -c --arg c "$CWD" '{hook_event_name:"Stop", cwd:$c}')"; do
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

# --- 7. the library is absent, which is the guard's whole reason to exist ----
# THE SECOND DEPENDENCY, EXERCISED RATHER THAN ARGUED. `hooks/priest-skill-banner.sh`
# sources `lib/priest-present.sh` guarded, and its stated failure mode is silence:
# a non-zero exit from a PreToolUse hook DENIES the tool call it is decorating, so
# "library unreachable" must land in the same place an unlisted skill lands.
#
# Nothing held that. The claim lived in a comment, and a comment is exactly what
# this file exists to replace — so the hook is copied to a tree with no `lib/` and
# run for a stage, for a table skill, and for a stranger.
NOLIB="$TMP/nolib"; mkdir -p "$NOLIB/hooks"
NOLIB_HOOK="$NOLIB/hooks/$(basename "$HOOK")"
# THE COPY IS CHECKED. Unchecked, a failed `cp` leaves no hook, every case below
# reads "silent, exit 0" from a file that is not there, and the section reports
# three passes having run nothing.
cp "$HOOK" "$NOLIB_HOOK" || bad "could not stage a library-less copy of the hook — section 7 ran nothing"
chmod +x "$NOLIB_HOOK" 2>/dev/null

# THE OUTPUT IS ASSIGNED IN THIS SHELL, NOT IN A SUBSTITUTION, and that is the
# whole reason this helper differs from `run` above. Written
# `out="$(nolib_run …; :)"` the function's `RC=$?` happens inside the subshell and
# is thrown away, so the `$RC` read afterwards is whatever the last direct call
# left behind — which was 0 from section 4, meaning the exit-code half of the
# first case could not fail. Verified by making the guarded source `exit 3`: the
# case stayed green while its two siblings went red.
nolib_run() { # <payload> -> sets NOLIB_OUT and RC in the CURRENT shell
  NOLIB_OUT="$(printf '%s' "$1" | PATH="$STUB:$PATH" "$NOLIB_HOOK" 2>/dev/null)"
  RC=$?
}

nolib_run "$(skill_json 'priest-lurker')"
if [ -z "$NOLIB_OUT" ] && [ "$RC" -eq 0 ]; then
  ok "a stage is silent with the library absent, and exits 0"
else bad "the guarded source did not fail to silence (rc=$RC): ${NOLIB_OUT:-<silent>}"; fi

# THE TABLE ARMS MUST STILL WORK, which is the half a fallback-free guard could
# have broken: they need no registry, so an absent library must not take them
# with it.
nolib_run "$(skill_json 'priest-crusher')"
if printf '%s' "$NOLIB_OUT" | jq -e '.systemMessage | test("priest-crusher")' >/dev/null 2>&1 && [ "$RC" -eq 0 ]; then
  ok "a table skill still banners with the library absent, and exits 0"
else bad "an absent library silenced the hand-written table too (rc=$RC): ${NOLIB_OUT:-<silent>}"; fi

# A STRANGER EXERCISES A DIFFERENT PATH FROM A STAGE and is kept for that reason:
# its `_stage` is empty, so it never reaches the registry lookup at all and falls
# to the table's own default arm. The stage case above is the one that covers the
# guard's actual failure mode.
nolib_run "$(skill_json 'somebody-else')"
if [ "$RC" -eq 0 ] && [ -z "$NOLIB_OUT" ]; then ok "a stranger is silent with the library absent, and exits 0"
else bad "rc=$RC with no library — a non-zero PreToolUse hook denies the tool call: ${NOLIB_OUT:-<silent>}"; fi

# --- 8. a library that PRINTS must not corrupt the reply ---------------------
# THE HOOK'S STDOUT IS ITS RESPONSE CHANNEL. The CLI parses what this hook writes
# as JSON, and before the stage registry stdout had exactly one writer. Sourcing a
# library gave it a second, and `2>/dev/null` covers the wrong stream — so one
# stray `echo` in `lib/priest-present.sh` turned every reply in every repo on this
# machine into `that line` followed by the JSON, with rc 0 and nothing to say why.
#
# Section 7 tests the library ABSENT. This tests it PRESENT AND NOISY, which is
# the reachable half of the same seam and the one that was open.
NOISY="$TMP/noisy"; mkdir -p "$NOISY/hooks" "$NOISY/lib"
NOISY_HOOK="$NOISY/hooks/$(basename "$HOOK")"
cp "$HOOK" "$NOISY_HOOK" || bad "could not stage a noisy-library copy of the hook — section 8 ran nothing"
chmod +x "$NOISY_HOOK" 2>/dev/null
{ printf 'echo "a library that talks"\n'; cat "$REPO/lib/priest-present.sh"; } > "$NOISY/lib/priest-present.sh"

# THE SAME SHAPE ASSERTION AS SECTION 2, and deliberately not a weaker one. §2
# checks `type=="object" and (.systemMessage|type=="string") and (keys|length==1)`;
# dropping the `.systemMessage` clause here would let `{"x":1}` through, which is
# a corrupted reply of a different kind. RC is read in this shell for the reason
# section 7 spells out.
NOISY_OUT="$(printf '%s' "$(skill_json 'priest-lurker')" | PATH="$STUB:$PATH" "$NOISY_HOOK" 2>/dev/null)"
RC=$?
if printf '%s' "$NOISY_OUT" | jq -e 'type=="object" and (.systemMessage|type=="string") and (keys|length==1)' >/dev/null 2>&1 \
   && [ "$RC" -eq 0 ]; then
  ok "a library that prints does not corrupt the reply, and the hook still exits 0"
else bad "the library's output reached the response channel (rc=$RC): ${NOISY_OUT:-<silent>}"; fi

# --- 6. the glyphs are what the hook's comment claims -----------------------
# TWO SOURCES SINCE THE STAGE REGISTRY LANDED, and the sum is what is pinned
# rather than either half. The hook's own table lost its three stage arms to
# `PRIEST_STAGES`, so a grep over the hook alone now under-counts by exactly
# three and would report the table "wrong" for being correct. Counting both and
# summing keeps the assertion measuring what it always measured — how many
# glyphs this hook can emit — while letting the set live in two places, which is
# the whole point of the registry.
. "$REPO/lib/priest-present.sh"
glyphs="$(grep -oE "glyph='[^']+'" "$HOOK" | sed "s/glyph='//; s/'$//")"
stage_glyphs="$(printf '%s\n' "$PRIEST_STAGES" | awk -F'|' 'NF>=6{print $6}')"
glyphs="$(printf '%s\n%s' "$glyphs" "$stage_glyphs")"
n_glyphs="$(printf '%s\n' "$glyphs" | grep -c .)"
if [ "$n_glyphs" -ge 18 ]; then ok "the table and the registry carry $n_glyphs glyphs between them"
else bad "only $n_glyphs glyphs found — the table, the registry, or this grep is wrong"; fi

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
