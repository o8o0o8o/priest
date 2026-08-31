#!/usr/bin/env bash
# run-root.test.sh — the run root is named ONCE PER SIDE, and the legacy path is
# a bridge for runs already on disk rather than a second supported layout.
#
# WHY THIS EXISTS. Runs moved from `<worktree>/.crusher/<branch>/` to
# `<worktree>/.priest/crusher/<branch>/` because crusher is part of priest and is
# never distributed alone. A rename that leaves a fallback in place has two ways to
# fail quietly, and both of them look like success:
#
#   1. the fallback becomes the answer — a clone that has BOTH directories keeps
#      reading the old one, so new writes and old reads drift apart silently and
#      the bug surfaces later as a run that "lost" its state;
#   2. the fallback disappears — a run in flight at the moment of the move stops
#      being findable, and the failure is reported as "run not found", which is
#      indistinguishable from a typo'd id.
#
# So the checks below pin the PRECEDENCE, in both resolvers, rather than the
# happy path. `priest_state_path` gets its own case because it answers a
# different question than `priest_run_root`: it prefers a STATE.json that exists,
# so a legacy run stays findable even after something else created the new root.
#
# Usage: bash tests/run-root.test.sh

set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

pass=0; fail=0
ok()  { printf '  ok   %s\n' "$1"; pass=$((pass+1)); }
bad() { printf '  FAIL %s — got [%s] want [%s]\n' "$1" "${2:-}" "${3:-}"; fail=$((fail+1)); }
check() { if [ "$2" = "$3" ]; then ok "$1 ($2)"; else bad "$1" "$2" "$3"; fi; }

# shellcheck source=/dev/null
. "$REPO/lib/priest-lib.sh"
# shellcheck source=/dev/null
. "$REPO/plugins/crusher/hooks/lib/run-root.sh"

echo "== the default: the new root, even when nothing exists yet =="
W="$TMP/empty"; mkdir -p "$W"
check "priest_run_root defaults to .priest/crusher" "$(priest_run_root "$W")" "$W/.priest/crusher"
check "crusher_run_root agrees"                     "$(crusher_run_root "$W")" "$W/.priest/crusher"

echo "== legacy only: a run already on disk stays reachable =="
L="$TMP/legacy"; mkdir -p "$L/.crusher/main"
check "priest_run_root falls back"  "$(priest_run_root "$L")"  "$L/.crusher"
check "crusher_run_root falls back" "$(crusher_run_root "$L")" "$L/.crusher"

echo "== BOTH present: the new root wins, and the old one is inert =="
B="$TMP/both"; mkdir -p "$B/.crusher/main" "$B/.priest/crusher/main"
check "priest_run_root prefers the new root"  "$(priest_run_root "$B")"  "$B/.priest/crusher"
check "crusher_run_root prefers the new root" "$(crusher_run_root "$B")" "$B/.priest/crusher"

echo "== priest_state_path prefers a state file that EXISTS =="
S="$TMP/state"; mkdir -p "$S/.crusher/fix/auth" "$S/.priest/crusher"
printf '{}' > "$S/.crusher/fix/auth/STATE.json"
check "a legacy run is found although the new root exists" \
  "$(priest_state_path "$S" "fix/auth")" "$S/.crusher/fix/auth/STATE.json"
mkdir -p "$S/.priest/crusher/fix/auth"
printf '{}' > "$S/.priest/crusher/fix/auth/STATE.json"
check "once the new one exists it takes precedence" \
  "$(priest_state_path "$S" "fix/auth")" "$S/.priest/crusher/fix/auth/STATE.json"
check "a run that exists nowhere resolves to the NEW root, not the legacy one" \
  "$(priest_state_path "$S" "nope")" "$S/.priest/crusher/nope/STATE.json"

echo "== branch names keep their slashes =="
check "the <branch> segment is verbatim" \
  "$(priest_state_path "$TMP/empty" "feat/a/b")" "$TMP/empty/.priest/crusher/feat/a/b/STATE.json"

echo "== ONE PLACE PER SIDE. The resolvers are where the literal is allowed. =="
# Not a grep over all of bin/ — tests/plugin-knowledge.test.sh is the ratchet for
# that, and two suites counting the same literal would drift. This checks only
# that each resolver file actually defines the name it is supposed to own.
grep -q 'PRIEST_RUN_DIRNAME=' "$REPO/lib/priest-lib.sh" \
  && ok "lib/priest-lib.sh declares PRIEST_RUN_DIRNAME" \
  || bad "lib/priest-lib.sh no longer declares the run dirname"
grep -q 'CRUSHER_RUN_DIRNAME=' "$REPO/plugins/crusher/hooks/lib/run-root.sh" \
  && ok "hooks/lib/run-root.sh declares CRUSHER_RUN_DIRNAME" \
  || bad "hooks/lib/run-root.sh no longer declares the run dirname"
for f in resolve-run-state.sh clone-scope.sh; do
  grep -q 'crusher_run_root' "$REPO/plugins/crusher/hooks/lib/$f" \
    && ok "hooks/lib/$f resolves through crusher_run_root" \
    || bad "hooks/lib/$f stopped asking the resolver"
done

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
