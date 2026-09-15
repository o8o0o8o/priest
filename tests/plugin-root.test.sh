#!/usr/bin/env bash
# plugin-root.test.sh — locating the plugin, and stamping which plugin it was.
#
# Two defects, both silent, both found by reading what the code actually resolved
# on a real machine rather than what its comments said it resolved:
#
#   1. `plugin_commit` was read with `git -C <root> rev-parse HEAD`. An in-repo
#      copy has no history of its own, so git walked up and answered about
#      PRIEST — stamping this repo's commit into the field that identifies the
#      PIPELINE, and silently making it a duplicate of `priest_version`. The
#      ledger's revision axis would have changed meaning mid-corpus with nothing
#      marking the seam. bin/priest-contract-drift had already been bitten by
#      this and grown a local fix; the ledger writers had not.
#
#   2. The probe globbed `plugins/{marketplaces,cache}/*/`, one level shallower
#      than the layout a real install has (`<tree>/<marketplace>/<plugin>/<version>/`).
#      Every candidate on a real machine failed while the enumerator sat at
#      `cache/priest-crusher-plugin/priest-crusher/0.41.0/hooks/`. Masked only because the
#      vendored copy is probed first — so it bit exactly the person the fallback
#      was written for: someone with no vendored copy in reach.
#
# Both directions are checked throughout. A provenance function that returned
# `unknown` for everything would pass a one-sided suite, and so would a probe
# that matched every directory it saw.
#
# Usage: bash tests/plugin-root.test.sh

set -uo pipefail

# --- settings isolation ---------------------------------------------------
# priest now resolves settings from a config file when an env var is unset. A
# suite that let that file be the real one would pass or fail on whatever the
# developer happens to have configured — and the cases that assert an ABSENCE
# (`env -u PRIEST_NOTIFY_CMD`, an unset telemetry endpoint) are exactly the ones
# a stray config would quietly satisfy.
#
# /dev/null, not a temp file. The resolver skips any path that is not a regular
# file, so this reads as "nothing configured" — and it needs no cleanup, which
# matters because most suites install their own EXIT trap further down and a trap
# added here would simply be overwritten by it.
export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"
# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG


HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
pass=0; fail=0

ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

command -v jq  >/dev/null 2>&1 || { echo "SKIP: jq not installed";  exit 77; }
command -v git >/dev/null 2>&1 || { echo "SKIP: git not installed"; exit 77; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ENUM='hooks/priest-crusher-resume-list.sh'

# A plugin tree: the manifest (what the probe keys on) and the enumerator.
#
# THE MANIFEST IS WRITTEN UNCONDITIONALLY AND NAMES `priest-crusher`. Both halves
# changed with the marker, and both were latent bugs in the fixture before it:
# the name was `crusher`, which matched nothing real (the one manifest in this
# repo says `priest-crusher`), and the manifest was written only when a version
# argument was passed — so a version-less fixture had no manifest at all. Neither
# mattered while the probe keyed on the enumerator and nothing read the name.
# Both would have silently broken every case below the moment it did.
mkplugin() {
  local root="$1" version="${2:-0.0.0}"
  mkdir -p "$root/hooks" "$root/.claude-plugin"
  : > "$root/$ENUM"
  printf '{"name":"priest-crusher","version":"%s"}\n' "$version" > "$root/.claude-plugin/plugin.json"
  return 0
}

# A directory carrying ONLY the old enumerator — no manifest. This is what the
# probe used to accept and must now reject.
mkhookonly() {
  local root="$1"
  mkdir -p "$root/hooks"
  : > "$root/$ENUM"
}

# A directory carrying somebody else's plugin manifest. The glob reaches every
# installed plugin, so this is the candidate an existence-only test would have
# wrongly resolved as priest-crusher.
#
# $2 names it, and the DEFAULT IS NOT THE INTERESTING CASE. `some-other-plugin`
# shares no text with `priest-crusher`, so it cannot tell an exact match from a
# substring one — a marker written as `case $name in *priest-crusher*)` passes
# every assertion built on it. The near-miss names below are what discriminate,
# and Gate A round 2 found their absence by mutation: the substring form went
# uncaught through a 22-assertion suite.
mkforeign() {
  local root="$1" name="${2:-some-other-plugin}"
  mkdir -p "$root/hooks" "$root/.claude-plugin"
  : > "$root/$ENUM"
  printf '{"name":"%s","version":"9.9.9"}\n' "$name" > "$root/.claude-plugin/plugin.json"
}

# A manifest that cannot be parsed, and one that parses but names nothing.
mkbroken() {
  local root="$1" kind="$2"
  mkdir -p "$root/hooks" "$root/.claude-plugin"
  : > "$root/$ENUM"
  case "$kind" in
    malformed) printf '{\n'                  > "$root/.claude-plugin/plugin.json" ;;
    nameless)  printf '{"version":"1"}\n'    > "$root/.claude-plugin/plugin.json" ;;
  esac
}


# ---------------------------------------------------------------------------
# 3. The probe — the nested layout a real machine has.
# ---------------------------------------------------------------------------
echo "== probe: the nested <tree>/<marketplace>/<plugin>/<version>/ layout resolves =="

# Every probe case runs with the vendored copy out of reach, because that copy is
# deliberately first and would mask all of it — which is exactly how the defect
# survived. `resolve` overrides priest_repo_root to a path that does not exist.
resolve() {
  ( CLAUDE_CONFIG_DIR="$1"
    . "$REPO/lib/priest-lib.sh"
    priest_repo_root() { printf '%s' "$TMP/no-such-priest-root"; }
    unset PRIEST_PLUGIN_ROOT
    priest_plugin_root ) 2>/dev/null
}

C1="$TMP/cfg1"; mkplugin "$C1/plugins/cache/priest-crusher-plugin/priest-crusher/0.41.0" '0.41.0'
got="$(resolve "$C1")"
[ "$got" = "$C1/plugins/cache/priest-crusher-plugin/priest-crusher/0.41.0" ] \
  && ok "a nested cache install is found" \
  || bad "a nested cache install is found (got '$got')"

C2="$TMP/cfg2"; mkplugin "$C2/plugins/marketplaces/mp/priest-crusher/1.2.3" '1.2.3'
got="$(resolve "$C2")"
[ "$got" = "$C2/plugins/marketplaces/mp/priest-crusher/1.2.3" ] \
  && ok "a nested marketplaces install is found" \
  || bad "a nested marketplaces install is found (got '$got')"

echo "== probe: the shallow layout still resolves (nothing was replaced) =="

C3="$TMP/cfg3"; mkplugin "$C3/plugins/cache/flat" '0.1.0'
got="$(resolve "$C3")"
[ "$got" = "$C3/plugins/cache/flat" ] \
  && ok "a flat install is still found" \
  || bad "a flat install is still found (got '$got')"

echo "== probe: versions rank by VERSION order, not glob order =="

# The case a plain glob gets wrong: 0.9.0 sorts AFTER 0.41.0 as a string.
C4="$TMP/cfg4"
for v in 0.9.0 0.41.0 0.10.0; do mkplugin "$C4/plugins/cache/mp/priest-crusher/$v" "$v"; done
got="$(resolve "$C4")"
[ "$got" = "$C4/plugins/cache/mp/priest-crusher/0.41.0" ] \
  && ok "0.41.0 beats 0.10.0 and 0.9.0" \
  || bad "0.41.0 beats 0.10.0 and 0.9.0 (got '$got')"

echo "== probe: marketplaces outranks cache, at every depth =="

C5="$TMP/cfg5"
mkplugin "$C5/plugins/marketplaces/mp/priest-crusher/1.0.0" '1.0.0'
mkplugin "$C5/plugins/cache/mp/priest-crusher/2.0.0"        '2.0.0'
got="$(resolve "$C5")"
[ "$got" = "$C5/plugins/marketplaces/mp/priest-crusher/1.0.0" ] \
  && ok "an installed 1.0.0 outranks a cached 2.0.0" \
  || bad "an installed 1.0.0 outranks a cached 2.0.0 (got '$got')"

echo "== probe: the near-misses that must NOT match =="

# The noise the depth-3 glob sees on a real machine: ~80 directories, almost all
# incidental subdirectories of a flat install. None declares itself
# priest-crusher, so none may become a candidate — otherwise the version sort is
# ranking `lib` against `0.41.0` and calling the result an ordering.
C6="$TMP/cfg6"
mkdir -p "$C6/plugins/marketplaces/mp/skills/priest-crusher" \
         "$C6/plugins/marketplaces/mp/hooks/lib" \
         "$C6/plugins/cache/mp/other-plugin/1.0.0/hooks"
: > "$C6/plugins/cache/mp/other-plugin/1.0.0/hooks/auto-task-resume-list.sh"
got="$(resolve "$C6")"
[ -z "$got" ] \
  && ok "no manifest anywhere -> unresolvable, not a wrong guess" \
  || bad "no manifest anywhere -> unresolvable (got '$got')"

cands="$( . "$REPO/lib/priest-lib.sh"; CLAUDE_CONFIG_DIR="$C6" \
          priest_plugin_nested_candidates )"
[ -z "$cands" ] \
  && ok "  and the candidate list is empty, not merely unmatched" \
  || bad "  and the candidate list is empty (got '$cands')"

# A DIFFERENT plugin must not satisfy the probe. Both priest-crusher and the
# deprecated upstream are installed side by side on a real machine, at the same
# version number — the manifest's `.name` is the only thing telling them apart
# (lib comment: "a marketplace copy of the DEPRECATED plugin will not match,
# because its manifest names the old plugin").
C7="$TMP/cfg7"
mkdir -p "$C7/plugins/cache/auto-task-plugin/auto-task/0.41.0/hooks"
: > "$C7/plugins/cache/auto-task-plugin/auto-task/0.41.0/hooks/auto-task-resume-list.sh"
mkplugin "$C7/plugins/cache/priest-crusher-plugin/priest-crusher/0.41.0" '0.41.0'
got="$(resolve "$C7")"
[ "$got" = "$C7/plugins/cache/priest-crusher-plugin/priest-crusher/0.41.0" ] \
  && ok "the deprecated plugin at the same version is not mistaken for priest-crusher" \
  || bad "the deprecated plugin at the same version is not mistaken for priest-crusher (got '$got')"

echo "== probe: PRIEST_PLUGIN_ROOT stays a PIN, not a hint =="

# Pre-existing behaviour, asserted here because the new fallback is exactly the
# thing an explicit pin must not fall through to.
got="$( ( CLAUDE_CONFIG_DIR="$C1"; . "$REPO/lib/priest-lib.sh"
          PRIEST_PLUGIN_ROOT="$TMP/bare-no-manifest"; mkdir -p "$PRIEST_PLUGIN_ROOT"
          priest_plugin_root ) 2>/dev/null )"
[ -z "$got" ] \
  && ok "a pinned root without the manifest fails instead of falling through" \
  || bad "a pinned root without the manifest fails instead of falling through (got '$got')"

# The pin semantics are unchanged, so the HOOK-ONLY case must fail the same way.
# This is the pin half of the marker swap: a pin at a directory carrying the old
# enumerator and nothing else used to resolve, and must not now.
PINHOOK="$TMP/pin-hook-only"; mkhookonly "$PINHOOK"
got="$( ( CLAUDE_CONFIG_DIR="$C1"; . "$REPO/lib/priest-lib.sh"
          PRIEST_PLUGIN_ROOT="$PINHOOK"
          priest_plugin_root ) 2>/dev/null )"
[ -z "$got" ] \
  && ok "a pin carrying only the old enumerator fails, and does not fall through to the probe" \
  || bad "a pin carrying only the old enumerator fails (got '$got')"

echo "== marker: the manifest resolves; the old hook alone does not =="

# The marker swap, stated as its two halves. A directory carrying the manifest
# resolves; the same directory carrying only the enumerator does not. Without
# the second half the suite would pass on an implementation that accepted both.
C8="$TMP/cfg8"; mkplugin "$C8/plugins/cache/mp/priest-crusher/1.0.0" '1.0.0'
got="$(resolve "$C8")"
[ "$got" = "$C8/plugins/cache/mp/priest-crusher/1.0.0" ] \
  && ok "a manifest naming priest-crusher resolves" \
  || bad "a manifest naming priest-crusher resolves (got '$got')"

C9="$TMP/cfg9"; mkhookonly "$C9/plugins/cache/mp/priest-crusher/1.0.0"
got="$(resolve "$C9")"
[ -z "$got" ] \
  && ok "a directory carrying only the old enumerator does NOT resolve" \
  || bad "a directory carrying only the old enumerator does NOT resolve (got '$got')"

# Existence of a manifest is not enough — the NAME decides. Every installed
# plugin has a plugin.json, so an existence-only marker would resolve whichever
# one the glob reached first and report it as priest-crusher.
C10="$TMP/cfg10"; mkforeign "$C10/plugins/cache/mp/some-other-plugin/9.9.9"
got="$(resolve "$C10")"
[ -z "$got" ] \
  && ok "another plugin's manifest does NOT resolve — the name is checked, not the file" \
  || bad "another plugin's manifest does NOT resolve (got '$got')"

# THE NAME IS MATCHED EXACTLY, and these two are the only fixtures that can say
# so. `some-other-plugin` above shares no text with `priest-crusher`, so it is
# refused by an exact match and by a substring match alike — it cannot tell the
# two apart. A fork and a legacy copy can: both are plausible things to find in a
# real cache, and both would resolve under `case $name in *priest-crusher*)`.
#
# Found by mutation at Gate A round 2, which is the only way it could have been:
# the implementation was already correct, so nothing failed and nothing looked
# wrong. A check that cannot fail for the right reason is the defect this whole
# run keeps turning up.
for near in not-priest-crusher-fork priest-crusher-legacy; do
  C="$TMP/cfg-near-$near"
  mkforeign "$C/plugins/cache/mp/$near/9.9.9" "$near"
  got="$(resolve "$C")"
  [ -z "$got" ] \
    && ok "a plugin named '$near' does NOT resolve — the name is matched exactly, not by substring" \
    || bad "a plugin named '$near' does NOT resolve (got '$got')"
done

echo "== marker: a broken manifest is skipped, not fatal and not accepted =="

# A manifest that cannot be parsed, and one that parses but names nothing.
# Neither may resolve, and neither may stop the loop: each is placed in a tree
# that ALSO holds a good candidate, which must still be found. A probe that
# aborted on one broken plugin would make an unrelated install fatal to every
# priest command.
for kind in malformed nameless; do
  C="$TMP/cfg-$kind"
  mkbroken "$C/plugins/cache/mp/priest-crusher/9.9.9" "$kind"
  mkplugin "$C/plugins/cache/mp/priest-crusher/1.0.0" '1.0.0'
  got="$(resolve "$C")"
  [ "$got" = "$C/plugins/cache/mp/priest-crusher/1.0.0" ] \
    && ok "a $kind manifest is skipped and the good candidate behind it still resolves" \
    || bad "a $kind manifest is skipped and the good candidate behind it still resolves (got '$got')"
done

# The broken candidate sorts FIRST by version (9.9.9 beats 1.0.0), so these
# cases would pass vacuously if the sort happened to put the good one first.
# Asserted explicitly so the ordering is the one the test claims.
C="$TMP/cfg-malformed"
cands="$( . "$REPO/lib/priest-lib.sh"; CLAUDE_CONFIG_DIR="$C" \
          priest_plugin_nested_candidates )"
[ "$cands" = "$C/plugins/cache/mp/priest-crusher/1.0.0" ] \
  && ok "  and the broken candidate never enters the list, though it sorts ahead" \
  || bad "  and the broken candidate never enters the list (got '$cands')"

# AND IT IS SILENT ABOUT IT. This is the one assertion that distinguishes the
# guard in priest_is_plugin_root from a bare `jq -r '.name'`, and it had to be
# written deliberately: with no `set -e` anywhere in this codebase (priest-lib.sh
# says so at the `priest_replace_file` comment) and no shape of broken manifest
# whose stdout differs between the two, the guard's ONLY observable effect is
# that jq's parse error does not reach the terminal. Every behavioural check
# above passes with the guard removed — verified by mutation. So the stderr must
# be captured rather than discarded, which is why this does not use `resolve`.
#
# It matters because the noise is per-command, not per-probe: one unparseable
# plugin.json anywhere in the user's cache would otherwise print a jq error on
# every priest command they run.
errs="$( ( CLAUDE_CONFIG_DIR="$C"
           . "$REPO/lib/priest-lib.sh"
           priest_repo_root() { printf '%s' "$TMP/no-such-priest-root"; }
           unset PRIEST_PLUGIN_ROOT
           priest_plugin_root >/dev/null ) 2>&1 )"
[ -z "$errs" ] \
  && ok "  and the probe stays silent — a broken manifest leaks no parse error" \
  || bad "  and the probe stays silent (stderr was '$errs')"

echo "== marker: the drift walk-up applies the same rule =="

# THE SECOND SITE, and it needs its own fixtures rather than an argument from
# symmetry. `bin/priest-contract-drift --loaded <path>` walks UP from whatever it
# is given until it finds the plugin, and it used to stop on a bare
# `.claude-plugin/plugin.json` OR the enumerator — so it would have halted at any
# installed plugin and reported ITS version as the loaded one, which is the exact
# mis-report `--loaded` exists to catch.
#
# Gate A found this half covered by nothing: the row's own method named it, and
# the suite only exercised the probe loop. Verified by hand there and automated
# here, because a hand-verified behaviour regresses silently.
DRIFT_OK='loaded root resolved'
DRIFT_NO='could not resolve a plugin root from --loaded'
drift_says() {  # $1 = fixture dir -> prints the walk-up's verdict line(s)
  bash "$REPO/bin/priest-contract-drift" --loaded "$1" 2>&1 | grep -F "$DRIFT_NO"
}

D="$TMP/drift"
mkplugin   "$D/good"      '1.0.0'
mkforeign  "$D/foreign"
mkhookonly "$D/hookonly"
mkbroken   "$D/malformed" malformed
mkbroken   "$D/nameless"  nameless

[ -z "$(drift_says "$D/good")" ] \
  && ok "the walk-up resolves a manifest naming priest-crusher" \
  || bad "the walk-up resolves a manifest naming priest-crusher"

for kind in foreign hookonly malformed nameless; do
  [ -n "$(drift_says "$D/$kind")" ] \
    && ok "the walk-up refuses a $kind root rather than reporting its version as loaded" \
    || bad "the walk-up refuses a $kind root (it resolved one)"
done

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
