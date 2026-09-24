#!/usr/bin/env bash
# registration-parity.test.sh — every list the plugin keeps twice agrees with itself.
#
# WHY THIS FILE EXISTS. Adding a hook or a setting to this plugin means writing it
# down in more than one place, and until this file each feature's own test checked
# only its own entry — so the next feature had to remember to copy that assertion,
# and a feature whose author forgot shipped half-registered with every suite green.
# This file checks the WHOLE set, so a new entry is held the moment it exists.
#
# What it holds:
#
#   1. HOOK REGISTRATION. hooks/hooks.json is what a marketplace install wires;
#      settings-fragment.json is the reference copy for a hand install. Same events,
#      same matchers, same scripts, same order — order matters because PreToolUse
#      hooks run in sequence and enforce-gates.sh reads the clock the stamper wrote.
#   2. THE INSTALLER'S PRINTED BLOCK. install.sh generates it from hooks.json; this
#      proves the generated block is hooks.json with the root substituted, and that
#      every path it prints names a script that exists and is executable.
#   3. SETTINGS DEFAULTS. hooks/settings.sh declares every key twice — defaults_json()
#      is the typed table `get` and `all` read, default_for() the untyped fallback
#      `get` uses when jq is absent. Both must name the same keys with the same
#      value, or a machine without jq resolves a different setting.
#   4. THE GATE MODULES. enforce-gates.sh sources its checks from hooks/lib/gates/
#      by name, from one list. A module on disk that no list names never runs, and
#      a named module that is missing must BLOCK the action it guards rather than
#      be skipped — while an ordinary command stays unaffected.
#
# WHAT IT DOES NOT HOLD. That a hook in hooks/ is registered at all: hooks/ also
# holds helpers the orchestrator calls directly (checks.sh, estimate.sh, …), so an
# unregistered script there is not a defect by itself. docs/components.md is the list
# of which is which, and review holds it.
#
# Usage: tests/registration-parity.test.sh   (needs jq)
# Exit 0 = all assertions passed. Exit 77 = skipped.

set -uo pipefail

: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOOKS_JSON="$ROOT/hooks/hooks.json"
FRAGMENT="$ROOT/settings-fragment.json"
SETTINGS_SH="$ROOT/hooks/settings.sh"

command -v jq >/dev/null 2>&1 || { echo "SKIP: jq not installed"; exit 77; }

T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
# Hermetic: the defaults under test are the built-in ones, not the developer's.
export CRUSHER_HOME="$T"
export CRUSHER_SETTINGS_FILE="$T/project-settings.json"
export CRUSHER_GLOBAL_SETTINGS_FILE="$T/global-settings.json"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf 'ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf 'FAIL %s\n' "$1"; }

# One line per registered command: <event> <matcher> <script basename>, in order.
registrations() { # <hooks-config.json>
  jq -r '.hooks | to_entries[] | .key as $e | .value[] | .matcher as $m
         | .hooks[] | "\($e) [\($m)] \(.command | sub(".*/"; ""))"' "$1"
}

# ------------------------------------------------------- 1. hooks.json vs fragment
registrations "$HOOKS_JSON" > "$T/hooks.txt"
registrations "$FRAGMENT"   > "$T/fragment.txt"
if [ -s "$T/hooks.txt" ]; then ok "hooks.json registers $(wc -l < "$T/hooks.txt" | tr -d ' ') commands"
else bad "hooks.json registered nothing readable — every check below would pass vacuously"; fi
if diff "$T/hooks.txt" "$T/fragment.txt" > "$T/d1.txt"; then
  ok "settings-fragment.json registers exactly what hooks.json does, in the same order"
else
  bad "settings-fragment.json and hooks.json disagree (< hooks.json, > fragment):"
  sed 's/^/     /' "$T/d1.txt"
fi

# ----------------------------------------------------- 2. the installer's block
# install.sh links into CLAUDE_DIR, so point it at scratch; only the printed JSON
# is read.
CLAUDE_DIR="$T/claude" bash "$ROOT/install.sh" > "$T/install.out" 2>/dev/null
awk '/^\{/,/^\}/' "$T/install.out" > "$T/install.json"
if jq -e .hooks "$T/install.json" >/dev/null 2>&1; then
  ok "install.sh prints a parseable hooks block"
  registrations "$T/install.json" > "$T/install.txt"
  if diff "$T/hooks.txt" "$T/install.txt" > "$T/d2.txt"; then
    ok "install.sh prints exactly what hooks.json registers, in the same order"
  else
    bad "install.sh's printed block and hooks.json disagree (< hooks.json, > install.sh):"
    sed 's/^/     /' "$T/d2.txt"
  fi
  _unresolved=""
  while IFS= read -r _cmd; do
    case "$_cmd" in
      "$ROOT"/hooks/*) [ -x "$_cmd" ] || _unresolved="$_unresolved $_cmd" ;;
      *) _unresolved="$_unresolved $_cmd" ;;
    esac
  done < <(jq -r '.. | .command? // empty' "$T/install.json")
  if [ -z "$_unresolved" ]; then ok "every printed command is an executable script under this clone"
  else bad "printed commands that are not executable scripts under $ROOT/hooks:$_unresolved"; fi
else
  bad "install.sh printed no parseable hooks block"
fi

# ------------------------------------------------------------ 3. settings defaults
bash "$SETTINGS_SH" all > "$T/all.json" 2>/dev/null
bash "$SETTINGS_SH" keys > "$T/keys.txt" 2>/dev/null
# default_for's key set, read from its case arms rather than from `keys`, because
# `keys` is derived from defaults_json and would make this comparison circular.
awk '/^default_for\(\)/,/^}/' "$SETTINGS_SH" \
  | sed -nE 's/^[[:space:]]+([a-z_]+)\)[[:space:]].*/\1/p' | sort > "$T/default_for.txt"
jq -r 'keys[]' "$T/all.json" | sort > "$T/defaults_json.txt"

if [ "$(wc -l < "$T/default_for.txt" | tr -d ' ')" -gt 0 ]; then
  ok "default_for() declares $(wc -l < "$T/default_for.txt" | tr -d ' ') keys"
else
  bad "no keys read out of default_for() — the parser no longer matches its shape"
fi
if diff "$T/default_for.txt" "$T/defaults_json.txt" > "$T/d3.txt"; then
  ok "default_for() and defaults_json() declare the same keys"
else
  bad "default_for() and defaults_json() declare different keys (< default_for, > defaults_json):"
  sed 's/^/     /' "$T/d3.txt"
fi
if diff <(sort "$T/keys.txt") "$T/defaults_json.txt" >/dev/null; then
  ok "settings.sh keys lists every declared key"
else
  bad "settings.sh keys and defaults_json() disagree"
fi

# default_for() is the NO-JQ fallback — `get` answers from defaults_json whenever jq
# is present — so asking `get` would compare defaults_json with itself. Source the
# function (and the two defaults it interpolates) and ask it directly.
{ grep -E '^CRUSHER_CLOUDINARY_DEFAULT_[A-Z]+=' "$SETTINGS_SH"
  awk '/^default_for\(\)/,/^}/' "$SETTINGS_SH"; } > "$T/default_for.sh"
# ONE KEY DIFFERS ON PURPOSE. defaults_json() is also the template `init` seeds, so it
# carries the CURRENT settings_schema_version; default_for() reports 0, "unstamped",
# which is the documented default (references/settings.md). schema-status reads the
# file's own stamp and neither of these, so the difference changes no decision.
# Exempted by name, so a second key cannot join it silently.
_EXEMPT="settings_schema_version"
_mismatch=""
while IFS= read -r _k; do
  [ "$_k" = "$_EXEMPT" ] && continue
  _df="$(bash -c '. "$1"; default_for "$2"' _ "$T/default_for.sh" "$_k" 2>/dev/null)"
  _all="$(jq -r --arg k "$_k" '.[$k] | if . == null then "" else tostring end' "$T/all.json")"
  [ "$_df" = "$_all" ] || _mismatch="$_mismatch $_k(default_for=$_df,defaults_json=$_all)"
done < "$T/default_for.txt"
if [ -z "$_mismatch" ]; then ok "every key has the same default in default_for() and defaults_json()"
else bad "default_for() and defaults_json() disagree on a default — get answers differently without jq:$_mismatch"; fi

# ------------------------------------------------------------- 4. gate modules
EG="$ROOT/hooks/enforce-gates.sh"
_listed="$(sed -n "s/^EG_COMMIT_GATES='\(.*\)'\$/\1/p" "$EG")"
if [ -n "$_listed" ]; then ok "enforce-gates.sh names its commit gates: $_listed"
else bad "EG_COMMIT_GATES not found in enforce-gates.sh — the checks below would be vacuous"; fi
_named=" merge $_listed "
_orphans=""; _absent=""
for _f in "$ROOT"/hooks/lib/gates/*.sh; do
  _n="$(basename "$_f" .sh)"
  case "$_named" in *" $_n "*) ;; *) _orphans="$_orphans $_n" ;; esac
done
for _n in $_named; do [ -r "$ROOT/hooks/lib/gates/$_n.sh" ] || _absent="$_absent $_n"; done
if [ -z "$_orphans" ]; then ok "every module under hooks/lib/gates/ is named, so none sits unrun"
else bad "gate modules no list names — they never run:$_orphans"; fi
if [ -z "$_absent" ]; then ok "every named gate has its module"
else bad "named gates with no module:$_absent"; fi

# A missing module, end to end: a real repo with an approved, active run.
R="$T/repo"; H="$T/hooks-copy"
mkdir -p "$R" && cp -R "$ROOT/hooks" "$H"
( cd "$R" && git init -q && git config user.email t@t.t && git config user.name t \
  && git checkout -q -b feat/x && printf 'a\n' > f && git add f && git commit -qm i ) >/dev/null 2>&1
mkdir -p "$R/.priest/priest-crusher/feat/x"
printf '%s' '{"phase":"execute","approved":true,"gates":{"code_review":{"passed":false}}}' \
  > "$R/.priest/priest-crusher/feat/x/STATE.json"
_run() { printf '{"tool_input":{"command":"%s"}}' "$1" | CLAUDE_PROJECT_DIR="$R" bash "$H/enforce-gates.sh" >/dev/null 2>"$T/err"; echo $?; }
rm -f "$H/lib/gates/review.sh"
_rc="$(_run 'git commit -m x')"
if [ "$_rc" = "2" ] && grep -q 'review gate module is missing' "$T/err"; then
  ok "a missing commit-gate module blocks the commit, naming the module"
else bad "a missing commit-gate module did not block the commit (rc=$_rc: $(head -1 "$T/err"))"; fi
rm -f "$H/lib/gates/merge.sh"
_rc="$(_run 'git push origin HEAD')"
if [ "$_rc" = "2" ] && grep -q 'merge gate module is missing' "$T/err"; then
  ok "a missing merge-gate module blocks the push"
else bad "a missing merge-gate module did not block the push (rc=$_rc: $(head -1 "$T/err"))"; fi
_rc="$(_run 'ls -la')"
if [ "$_rc" = "0" ]; then ok "an ordinary command is unaffected by missing gate modules"
else bad "missing gate modules blocked an ordinary command (rc=$_rc) — a broken install would stop every Bash call"; fi

printf '\nSUMMARY: %d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
