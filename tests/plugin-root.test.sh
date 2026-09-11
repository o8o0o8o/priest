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

# A plugin tree: the enumerator (what the probe keys on) and a manifest.
mkplugin() {
  local root="$1" version="${2:-}"
  mkdir -p "$root/hooks" "$root/.claude-plugin"
  : > "$root/$ENUM"
  [ -n "$version" ] && printf '{"name":"crusher","version":"%s"}\n' "$version" > "$root/.claude-plugin/plugin.json"
  return 0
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
# incidental subdirectories of a flat install. None carries the enumerator, so
# none may become a candidate — otherwise the version sort is ranking `lib`
# against `0.41.0` and calling the result an ordering.
C6="$TMP/cfg6"
mkdir -p "$C6/plugins/marketplaces/mp/skills/priest-crusher" \
         "$C6/plugins/marketplaces/mp/hooks/lib" \
         "$C6/plugins/cache/mp/other-plugin/1.0.0/hooks"
: > "$C6/plugins/cache/mp/other-plugin/1.0.0/hooks/auto-task-resume-list.sh"
got="$(resolve "$C6")"
[ -z "$got" ] \
  && ok "no enumerator anywhere -> unresolvable, not a wrong guess" \
  || bad "no enumerator anywhere -> unresolvable (got '$got')"

cands="$( . "$REPO/lib/priest-lib.sh"; CLAUDE_CONFIG_DIR="$C6" \
          priest_plugin_nested_candidates "$ENUM" )"
[ -z "$cands" ] \
  && ok "  and the candidate list is empty, not merely unmatched" \
  || bad "  and the candidate list is empty (got '$cands')"

# A DIFFERENT plugin's enumerator must not satisfy the probe. Both priest-crusher and
# the deprecated upstream are installed side by side on a real machine, at the
# same version number — the enumerator filename is the only thing telling them
# apart (lib comment: "a marketplace copy of the DEPRECATED plugin will not
# match, because its enumerator is still under the old filename").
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
          PRIEST_PLUGIN_ROOT="$TMP/bare-no-enum"; mkdir -p "$PRIEST_PLUGIN_ROOT"
          priest_plugin_root ) 2>/dev/null )"
[ -z "$got" ] \
  && ok "a pinned root without the enumerator fails instead of falling through" \
  || bad "a pinned root without the enumerator fails instead of falling through (got '$got')"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
