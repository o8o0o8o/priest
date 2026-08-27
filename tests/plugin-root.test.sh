#!/usr/bin/env bash
# plugin-root.test.sh — locating the plugin, and stamping which plugin it was.
#
# Two defects, both silent, both found by reading what the code actually resolved
# on a real machine rather than what its comments said it resolved:
#
#   1. `plugin_commit` was read with `git -C <root> rev-parse HEAD`. A VENDORED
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
#      `cache/crusher-plugin/crusher/0.41.0/hooks/`. Masked only because the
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


HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
pass=0; fail=0

ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

command -v jq  >/dev/null 2>&1 || { echo "SKIP: jq not installed";  exit 0; }
command -v git >/dev/null 2>&1 || { echo "SKIP: git not installed"; exit 0; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ENUM='hooks/crusher-resume-list.sh'

# A plugin tree: the enumerator (what the probe keys on) and a manifest.
mkplugin() {
  local root="$1" version="${2:-}"
  mkdir -p "$root/hooks" "$root/.claude-plugin"
  : > "$root/$ENUM"
  [ -n "$version" ] && printf '{"name":"crusher","version":"%s"}\n' "$version" > "$root/.claude-plugin/plugin.json"
  return 0
}

# Field $1 (1=version, 2=commit) of a provenance line.
prov() { ( . "$REPO/lib/priest-lib.sh"; priest_plugin_provenance "$2" ) | cut -f"$1"; }

# ---------------------------------------------------------------------------
# 1. Provenance — the vendored case, which is the one that was wrong.
# ---------------------------------------------------------------------------
echo "== provenance: a vendored copy reports UPSTREAM, never priest's HEAD =="

priest_head="$(git -C "$REPO" rev-parse --short HEAD 2>/dev/null || printf '')"
want_v="$(jq -r '.upstream_version' "$REPO/plugins/crusher/VENDORED" 2>/dev/null || printf '')"
want_c="$(jq -r '.upstream_commit'  "$REPO/plugins/crusher/VENDORED" 2>/dev/null || printf '')"

if [ -f "$REPO/plugins/crusher/VENDORED" ] && [ -n "$want_c" ]; then
  got_v="$(prov 1 "$REPO/plugins/crusher")"
  got_c="$(prov 2 "$REPO/plugins/crusher")"

  [ "$got_c" = "$want_c" ] \
    && ok "commit is VENDORED's upstream_commit ($got_c)" \
    || bad "commit is VENDORED's upstream_commit (want $want_c, got $got_c)"

  # The assertion that actually pins the defect shut. Equality with the pin above
  # would also hold if VENDORED happened to record priest's HEAD, so the negative
  # is checked separately rather than inferred.
  if [ -n "$priest_head" ]; then
    [ "$got_c" != "$priest_head" ] \
      && ok "  and is NOT priest's own HEAD ($priest_head)" \
      || bad "  and is NOT priest's own HEAD — the vendored-geography defect is back"
  fi

  [ "$got_v" = "$want_v" ] \
    && ok "version is VENDORED's upstream_version ($got_v)" \
    || bad "version is VENDORED's upstream_version (want $want_v, got $got_v)"

  ( . "$REPO/lib/priest-lib.sh"; priest_plugin_is_vendored "$REPO/plugins/crusher" ) \
    && ok "the vendored predicate fires on it" \
    || bad "the vendored predicate fires on it"
else
  echo "SKIP: no vendored plugin with a VENDORED marker to check"
fi

# ---------------------------------------------------------------------------
# 2. Provenance — the near-misses. Each must NOT be treated as vendored.
# ---------------------------------------------------------------------------
echo "== provenance: the vendored predicate does not depend on where you stand =="

# `cd ""` SUCCEEDS and leaves you in $PWD. So a comparison written as
# `[ "$(cd "$a" && pwd -P)" = "$(cd "$b" && pwd -P)" ]` silently becomes "is $a
# the same as $PWD" whenever $b fails to resolve — answering yes from inside the
# repo and no from /tmp. Two directions, because a predicate that returned false
# unconditionally would also pass a one-sided version of this.
vendored_from() { # <cwd> <fake-repo-root-behaviour>
  ( cd "$1" 2>/dev/null || exit 2
    . "$REPO/lib/priest-lib.sh"
    eval "$2"
    priest_plugin_is_vendored "$REPO/plugins/crusher" && echo yes || echo no )
}
if [ -f "$REPO/plugins/crusher/VENDORED" ]; then
  a="$(vendored_from "$REPO"  'priest_repo_root() { return 1; }')"
  b="$(vendored_from "$TMP"   'priest_repo_root() { return 1; }')"
  [ "$a" = no ] && [ "$b" = no ] \
    && ok "an unresolvable repo root is never 'vendored', from any cwd" \
    || bad "an unresolvable repo root leaks \$PWD into the comparison (in-repo=$a, elsewhere=$b)"

  # The real predicate must still answer yes, from anywhere — otherwise the guard
  # above was bought by breaking the thing it guards.
  c="$(vendored_from "$TMP" ':')"
  [ "$c" = yes ] \
    && ok "  and the genuine vendored copy is still detected from an unrelated cwd" \
    || bad "  and the genuine vendored copy is still detected from an unrelated cwd (got $c)"
fi

echo "== priest_abspath: refuses what cd would silently accept =="
[ -z "$( . "$REPO/lib/priest-lib.sh"; priest_abspath '' 2>/dev/null )" ] \
  && ok "an empty path resolves to nothing, not to \$PWD" \
  || bad "an empty path resolves to nothing, not to \$PWD"
( . "$REPO/lib/priest-lib.sh"; priest_abspath '' >/dev/null 2>&1 ) \
  && bad "an empty path returns non-zero" \
  || ok "an empty path returns non-zero"
[ "$( . "$REPO/lib/priest-lib.sh"; priest_abspath "$TMP" )" = "$(cd "$TMP" && pwd -P)" ] \
  && ok "a real path resolves physically" \
  || bad "a real path resolves physically"

echo "== provenance: an INSTALLED copy carrying the marker reads it too =="

# The shape the nested-probe fix made reachable: the marketplace cache tree
# carries VENDORED but is not a git repository. Keying provenance on
# priest_plugin_is_vendored (which additionally requires membership of priest's
# OWN repo) reported `unknown` for it, so the same plugin bytes attributed
# themselves to two different commits depending on which path resolved them —
# fragmenting the revision axis the provenance function exists to keep whole.
INST="$TMP/installed/crusher/0.41.0"
mkplugin "$INST" '0.41.0'
printf '{"upstream_version":"0.41.0","upstream_commit":"4715760","forked":true}\n' > "$INST/VENDORED"

[ "$(prov 2 "$INST")" = '4715760' ] \
  && ok "a non-git copy with a VENDORED marker still reports upstream_commit" \
  || bad "a non-git copy with a VENDORED marker still reports upstream_commit (got $(prov 2 "$INST"))"
[ "$(prov 1 "$INST")" = '0.41.0' ] \
  && ok "  and upstream_version" \
  || bad "  and upstream_version (got $(prov 1 "$INST"))"

# ...while the STRICTER predicate must keep saying no about it: it is not inside
# priest's repo, which is the question priest-contract-drift asks so it knows
# whether `git rev-parse` here would answer about the wrong project.
( . "$REPO/lib/priest-lib.sh"; priest_plugin_is_vendored "$INST" ) \
  && bad "  but is_vendored must still say no (it is not in priest's repo)" \
  || ok "  but is_vendored still says no (it is not in priest's repo)"

# The two paths must agree, which is the property that was broken.
if [ -f "$REPO/plugins/crusher/VENDORED" ]; then
  [ "$(prov 2 "$INST")" = "$(prov 2 "$REPO/plugins/crusher")" ] \
    && ok "  so both resolution paths agree on the commit" \
    || bad "  so both resolution paths agree on the commit ($(prov 2 "$INST") vs $(prov 2 "$REPO/plugins/crusher"))"
fi

echo "== provenance: own history OUTRANKS a VENDORED marker =="

# The other shape where both sources are true at once: a standalone clone of the
# fork has VENDORED *and* its own git history. VENDORED's own note says
# upstream_commit records ancestry, never current identity — so preferring the
# marker here would report 4715760 for a checkout git can name exactly.
CLONE="$TMP/forkclone"
mkplugin "$CLONE" '0.42.0'
printf '{"upstream_version":"0.41.0","upstream_commit":"4715760","forked":true}\n' > "$CLONE/VENDORED"
( cd "$CLONE" && git init -q . && git add -A && \
  git -c user.email=t@t -c user.name=t commit -qm init ) >/dev/null 2>&1
clone_head="$(git -C "$CLONE" rev-parse --short HEAD 2>/dev/null || printf '')"

[ "$(prov 2 "$CLONE")" = "$clone_head" ] \
  && ok "its own HEAD ($clone_head) wins over the recorded ancestry" \
  || bad "its own HEAD ($clone_head) wins over the recorded ancestry (got $(prov 2 "$CLONE"))"
[ "$(prov 2 "$CLONE")" != '4715760' ] \
  && ok "  and the ancestry commit is not reported as current" \
  || bad "  and the ancestry commit is not reported as current"
[ "$(prov 1 "$CLONE")" = '0.42.0' ] \
  && ok "  with the manifest version, not upstream_version" \
  || bad "  with the manifest version, not upstream_version (got $(prov 1 "$CLONE"))"

echo "== provenance: a plugin with its own history reports that history =="

OWN="$TMP/own"
mkplugin "$OWN" '9.9.9'
( cd "$OWN" && git init -q . && git add -A && \
  git -c user.email=t@t -c user.name=t commit -qm init ) >/dev/null 2>&1
own_head="$(git -C "$OWN" rev-parse --short HEAD 2>/dev/null || printf '')"

[ "$(prov 2 "$OWN")" = "$own_head" ] \
  && ok "an own-repo plugin reports its own HEAD ($own_head)" \
  || bad "an own-repo plugin reports its own HEAD (want $own_head, got $(prov 2 "$OWN"))"
[ "$(prov 1 "$OWN")" = '9.9.9' ] \
  && ok "  and its manifest version" \
  || bad "  and its manifest version (got $(prov 1 "$OWN"))"

echo "== provenance: a root inside a FOREIGN repo reports no commit at all =="

# The generalisation of defect 1: a plugin copied into someone else's checkout
# has the same problem with a different neighbour's commit. A neighbour's
# revision is worse than no revision — it reads as measured.
FOREIGN="$TMP/foreign"
mkdir -p "$FOREIGN"
( cd "$FOREIGN" && git init -q . && printf 'x\n' > f && git add -A && \
  git -c user.email=t@t -c user.name=t commit -qm init ) >/dev/null 2>&1
mkplugin "$FOREIGN/vendor/crusher" '8.8.8'
foreign_head="$(git -C "$FOREIGN" rev-parse --short HEAD 2>/dev/null || printf '')"

got="$(prov 2 "$FOREIGN/vendor/crusher")"
[ "$got" = 'unknown' ] \
  && ok "commit is unknown, not the enclosing repo's HEAD" \
  || bad "commit is unknown, not the enclosing repo's HEAD (got $got, enclosing is $foreign_head)"
[ "$(prov 1 "$FOREIGN/vendor/crusher")" = '8.8.8' ] \
  && ok "  but the manifest version is still read" \
  || bad "  but the manifest version is still read (got $(prov 1 "$FOREIGN/vendor/crusher"))"

echo "== provenance: absences report unknown, never empty (R9) =="

BARE="$TMP/bare"; mkplugin "$BARE" ''   # no manifest, no git
[ "$(prov 1 "$BARE")" = 'unknown' ] && ok "no manifest    -> version unknown" || bad "no manifest -> version unknown (got $(prov 1 "$BARE"))"
[ "$(prov 2 "$BARE")" = 'unknown' ] && ok "no git repo    -> commit unknown"  || bad "no git repo -> commit unknown (got $(prov 2 "$BARE"))"
[ "$(prov 1 "$TMP/nope")" = 'unknown' ] && ok "missing root   -> version unknown" || bad "missing root -> version unknown"
[ "$(prov 2 "")" = 'unknown' ]          && ok "empty root     -> commit unknown"  || bad "empty root -> commit unknown"

# An empty manifest STRING is an absence too — jq's `// "unknown"` does not catch
# `""`, so this is the case the alternative operator misses.
EMPTY="$TMP/emptyver"; mkplugin "$EMPTY" ''
printf '{"name":"crusher","version":""}\n' > "$EMPTY/.claude-plugin/plugin.json"
[ "$(prov 1 "$EMPTY")" = 'unknown' ] \
  && ok 'an empty version string    -> unknown, not ""' \
  || bad 'an empty version string    -> unknown, not "" (got '"$(prov 1 "$EMPTY")"')'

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

C1="$TMP/cfg1"; mkplugin "$C1/plugins/cache/crusher-plugin/crusher/0.41.0" '0.41.0'
got="$(resolve "$C1")"
[ "$got" = "$C1/plugins/cache/crusher-plugin/crusher/0.41.0" ] \
  && ok "a nested cache install is found" \
  || bad "a nested cache install is found (got '$got')"

C2="$TMP/cfg2"; mkplugin "$C2/plugins/marketplaces/mp/crusher/1.2.3" '1.2.3'
got="$(resolve "$C2")"
[ "$got" = "$C2/plugins/marketplaces/mp/crusher/1.2.3" ] \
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
for v in 0.9.0 0.41.0 0.10.0; do mkplugin "$C4/plugins/cache/mp/crusher/$v" "$v"; done
got="$(resolve "$C4")"
[ "$got" = "$C4/plugins/cache/mp/crusher/0.41.0" ] \
  && ok "0.41.0 beats 0.10.0 and 0.9.0" \
  || bad "0.41.0 beats 0.10.0 and 0.9.0 (got '$got')"

echo "== probe: marketplaces outranks cache, at every depth =="

C5="$TMP/cfg5"
mkplugin "$C5/plugins/marketplaces/mp/crusher/1.0.0" '1.0.0'
mkplugin "$C5/plugins/cache/mp/crusher/2.0.0"        '2.0.0'
got="$(resolve "$C5")"
[ "$got" = "$C5/plugins/marketplaces/mp/crusher/1.0.0" ] \
  && ok "an installed 1.0.0 outranks a cached 2.0.0" \
  || bad "an installed 1.0.0 outranks a cached 2.0.0 (got '$got')"

echo "== probe: the near-misses that must NOT match =="

# The noise the depth-3 glob sees on a real machine: ~80 directories, almost all
# incidental subdirectories of a flat install. None carries the enumerator, so
# none may become a candidate — otherwise the version sort is ranking `lib`
# against `0.41.0` and calling the result an ordering.
C6="$TMP/cfg6"
mkdir -p "$C6/plugins/marketplaces/mp/skills/crusher" \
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

# A DIFFERENT plugin's enumerator must not satisfy the probe. Both crusher and
# the deprecated upstream are installed side by side on a real machine, at the
# same version number — the enumerator filename is the only thing telling them
# apart (lib comment: "a marketplace copy of the DEPRECATED plugin will not
# match, because its enumerator is still under the old filename").
C7="$TMP/cfg7"
mkdir -p "$C7/plugins/cache/auto-task-plugin/auto-task/0.41.0/hooks"
: > "$C7/plugins/cache/auto-task-plugin/auto-task/0.41.0/hooks/auto-task-resume-list.sh"
mkplugin "$C7/plugins/cache/crusher-plugin/crusher/0.41.0" '0.41.0'
got="$(resolve "$C7")"
[ "$got" = "$C7/plugins/cache/crusher-plugin/crusher/0.41.0" ] \
  && ok "the deprecated plugin at the same version is not mistaken for crusher" \
  || bad "the deprecated plugin at the same version is not mistaken for crusher (got '$got')"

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
