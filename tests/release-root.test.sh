#!/usr/bin/env bash
# release-root.test.sh — priest-release releases the checkout you stand in.
#
# The copy on PATH lives in the managed install clone, and it used to resolve the
# repo from its own path — so a maintainer in a dev clone ran the suite of, and
# would have tagged, the install clone instead. Each case runs a script installed
# in one checkout from inside another directory and checks which one it read.
# Only `--notes` is exercised: it reads VERSION and tags and touches no network.
#
# Usage: bash tests/release-root.test.sh

set -uo pipefail

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

# A priest-shaped checkout: VERSION, bin/priest-release, one tag, one later commit.
mk_checkout() {
  local d="$1" ver="$2" msg="$3"
  mkdir -p "$d/bin"
  cp "$REPO/bin/priest-release" "$d/bin/priest-release"
  printf '%s\n' "$ver" > "$d/VERSION"
  git -C "$d" init -q
  git -C "$d" -c user.email=t@t -c user.name=t add -A
  git -C "$d" -c user.email=t@t -c user.name=t commit -qm init
  git -C "$d" tag "v$ver"
  git -C "$d" -c user.email=t@t -c user.name=t commit -q --allow-empty -m "$msg"
}
mk_checkout "$TMP/install" 1.0.0 "install-only change"
mk_checkout "$TMP/dev"     2.0.0 "dev-only change"
mkdir -p "$TMP/elsewhere"

# 1. The install's script, run inside the dev checkout, reads the dev checkout.
out="$(cd "$TMP/dev" && bash "$TMP/install/bin/priest-release" --notes 2>&1)"
grep -qF 'dev-only change' <<<"$out" \
  && ok "installed script run in a dev checkout releases the dev checkout" \
  || bad "installed script run in a dev checkout releases the dev checkout: $out"
grep -qF 'install-only change' <<<"$out" \
  && bad "installed script leaked the install clone's history" \
  || ok "installed script does not read the install clone"

# 2. Run from a subdirectory of the checkout, it still finds the checkout.
mkdir -p "$TMP/dev/sub"
out="$(cd "$TMP/dev/sub" && bash "$TMP/install/bin/priest-release" --notes 2>&1)"
grep -qF 'dev-only change' <<<"$out" \
  && ok "a subdirectory resolves to its checkout" \
  || bad "a subdirectory resolves to its checkout: $out"

# 3. Outside any priest checkout it refuses rather than releasing the install.
rc=0; out="$(cd "$TMP/elsewhere" && bash "$TMP/install/bin/priest-release" --notes 2>&1)" || rc=$?
[ "$rc" -ne 0 ] && grep -qF 'run this from inside a priest checkout' <<<"$out" \
  && ok "outside a checkout it refuses" \
  || bad "outside a checkout it refuses (rc=$rc): $out"

# 4. A git repo that is not a priest checkout is refused too.
git -C "$TMP/elsewhere" init -q
rc=0; out="$(cd "$TMP/elsewhere" && bash "$TMP/install/bin/priest-release" --notes 2>&1)" || rc=$?
[ "$rc" -ne 0 ] && grep -qF 'run this from inside a priest checkout' <<<"$out" \
  && ok "a non-priest git repo is refused" \
  || bad "a non-priest git repo is refused (rc=$rc): $out"

printf '\n%s passed, %s failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
