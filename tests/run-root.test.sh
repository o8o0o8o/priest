#!/usr/bin/env bash
# run-root.test.sh — the run root is named ONCE PER SIDE, and the legacy path is
# a bridge for runs already on disk rather than a second supported layout.
#
# WHY THIS EXISTS. Runs moved from `<worktree>/.crusher/<branch>/` to
# `<worktree>/.priest/priest-crusher/<branch>/` because priest-crusher is part of priest and is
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

# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG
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
. "$REPO/plugins/priest-crusher/hooks/lib/run-root.sh"

echo "== the default: the new root, even when nothing exists yet =="
W="$TMP/empty"; mkdir -p "$W"
check "priest_run_root defaults to .priest/priest-crusher" "$(priest_run_root "$W")" "$W/.priest/priest-crusher"
check "priest_crusher_run_root agrees"                     "$(priest_crusher_run_root "$W")" "$W/.priest/priest-crusher"

echo "== legacy only: a run already on disk stays reachable =="
L="$TMP/legacy"; mkdir -p "$L/.crusher/main"
check "priest_run_root falls back"  "$(priest_run_root "$L")"  "$L/.crusher"
check "priest_crusher_run_root falls back" "$(priest_crusher_run_root "$L")" "$L/.crusher"

echo "== BOTH present: the new root wins, and the old one is inert =="
B="$TMP/both"; mkdir -p "$B/.crusher/main" "$B/.priest/priest-crusher/main"
check "priest_run_root prefers the new root"  "$(priest_run_root "$B")"  "$B/.priest/priest-crusher"
check "priest_crusher_run_root prefers the new root" "$(priest_crusher_run_root "$B")" "$B/.priest/priest-crusher"

echo "== priest_state_path prefers a state file that EXISTS =="
S="$TMP/state"; mkdir -p "$S/.crusher/fix/auth" "$S/.priest/priest-crusher"
printf '{}' > "$S/.crusher/fix/auth/STATE.json"
check "a legacy run is found although the new root exists" \
  "$(priest_state_path "$S" "fix/auth")" "$S/.crusher/fix/auth/STATE.json"
mkdir -p "$S/.priest/priest-crusher/fix/auth"
printf '{}' > "$S/.priest/priest-crusher/fix/auth/STATE.json"
check "once the new one exists it takes precedence" \
  "$(priest_state_path "$S" "fix/auth")" "$S/.priest/priest-crusher/fix/auth/STATE.json"
check "a run that exists nowhere resolves to the NEW root, not the legacy one" \
  "$(priest_state_path "$S" "nope")" "$S/.priest/priest-crusher/nope/STATE.json"

echo "== branch names keep their slashes =="
check "the <branch> segment is verbatim" \
  "$(priest_state_path "$TMP/empty" "feat/a/b")" "$TMP/empty/.priest/priest-crusher/feat/a/b/STATE.json"

echo "== ONE PLACE PER SIDE. The resolvers are where the literal is allowed. =="
# Not a grep over all of bin/ — tests/plugin-knowledge.test.sh (deleted) was the ratchet for
# that, and two suites counting the same literal would drift. This checks only
# that each resolver file actually defines the name it is supposed to own.
# Counted across lib/*.sh rather than in lib/priest-lib.sh alone: the library is
# now an umbrella over modules, so the declaration lives in one of them. EXACTLY
# one is the claim — "one place per side" is the rule this block is named for, and
# a `grep -q` in a single file could not have caught a second copy appearing in a
# sibling module.
n_dirname="$(cat "$REPO"/lib/*.sh | grep -c '^PRIEST_RUN_DIRNAME=')"
[ "$n_dirname" = "1" ] \
  && ok "lib/*.sh declares PRIEST_RUN_DIRNAME exactly once" \
  || bad "PRIEST_RUN_DIRNAME is declared $n_dirname times across lib/*.sh — expected exactly 1"
grep -q 'CRUSHER_RUN_DIRNAME=' "$REPO/plugins/priest-crusher/hooks/lib/run-root.sh" \
  && ok "hooks/lib/run-root.sh declares CRUSHER_RUN_DIRNAME" \
  || bad "hooks/lib/run-root.sh no longer declares the run dirname"
for f in resolve-run-state.sh clone-scope.sh; do
  grep -q 'priest_crusher_run_root' "$REPO/plugins/priest-crusher/hooks/lib/$f" \
    && ok "hooks/lib/$f resolves through priest_crusher_run_root" \
    || bad "hooks/lib/$f stopped asking the resolver"
done

# The run ENUMERATOR is the third consumer, and it was missing from this list while
# it hardcoded the literal at three sites — so a clone holding runs under the legacy
# root enumerated as EMPTY, and every consumer of priest_enumerate_runs (priest-analyze,
# priest-report --repo, the run picker) reported zero runs. It sits in hooks/ rather
# than hooks/lib/, so it gets its own assertion rather than joining the loop above.
# Overridable so the assertions below can be pointed at an OLDER copy of the
# enumerator and shown to fail — the difference between a test that would have
# caught this bug and a test that merely claims it would. Reproduce with:
#   git show <pre-fix-sha>:plugins/priest-crusher/hooks/priest-crusher-resume-list.sh > /tmp/old.sh
#   CRUSHER_ENUM_UNDER_TEST=/tmp/old.sh bash tests/run-root.test.sh
# Unset in normal runs, so the suite always tests the real file.
# THE ENUMERATOR IS A PRIEST COMMAND NOW, and it asks PRIEST'S resolver. It was
# plugins/priest-crusher/hooks/priest-crusher-resume-list.sh asking the plugin's
# priest_crusher_run_root; both moved in the same commit. Nothing was duplicated to
# do it — lib/priest-lib.sh already defined priest_run_root over the same three
# layouts in the same order, so this is one existing definition replacing another.
ENUM="${CRUSHER_ENUM_UNDER_TEST:-$REPO/bin/priest-run-list}"
grep -q 'priest_run_root' "$ENUM" \
  && ok "bin/priest-run-list resolves through priest_run_root" \
  || bad "bin/priest-run-list stopped asking the resolver"

echo "== the enumerator spells no run-root literal in code =="
# The criterion exempts comments and prose; a resolution or strip expression is not
# exempt. Full-line comments are filtered, so a literal in a trailing comment on a
# code line still trips this — the safe direction.
#
# ANCHORED FIRST, and the anchor is the load-bearing half. `grep -c` returns 0 both
# when the file is clean AND when the pattern has stopped matching anything at all,
# so the count alone cannot tell "no literal in code" from "this check no longer
# checks". Measured on three probes: a file with zero matches yields non-comment=0
# and passes. Rename the directory and this assertion reports clean forever. That is
# the failure `lib/void-floor.jq` names for a drift test whose extraction stopped
# matching — "compares empty against empty and reports agreement it never checked"
# — and it is guarded the same way: require the pattern to still match SOMETHING
# (the file legitimately keeps its comment mentions) before trusting the zero.
total_lits="$(grep -cE '\.priest/priest-crusher|[^a-zA-Z0-9_]\.crusher' "$ENUM" || true)"
if [ "${total_lits:-0}" -gt 0 ]; then
  ok "the literal pattern still matches the file ($total_lits mention(s), comments included)"
else
  bad "the literal pattern matches NOTHING — the check below cannot discriminate" "0" ">0"
fi
lits="$(grep -nE '\.priest/priest-crusher|[^a-zA-Z0-9_]\.crusher' "$ENUM" | grep -vcE '^[0-9]+:[[:space:]]*#' || true)"
check "no run-root literal on a non-comment line" "$lits" "0"

echo "== the ENUMERATOR itself, on all three layouts =="
# Fixtures are real repos: the enumerator reads `git worktree list --porcelain` and
# bails unless `git rev-parse --git-common-dir` succeeds. The commit carries an
# explicit identity so the fixture never depends on ambient git config.
#
# THE STATE FILES CARRY NO `branch` KEY, DELIBERATELY. The enumerator prefers the
# parsed `.branch` and only falls back to deriving it from the path — and every real
# STATE.json on a dev clone carries it, so the path strip is never exercised there.
# Omitting it is the only way to cover the strip, which is the third of the three
# sites this fix changed and the one whose breakage is silent: pre-fix it returned
# the whole absolute path as the branch name.
mkfixture() {
  local d="$1"; shift
  mkdir -p "$d"
  git -c init.defaultBranch=main init -q "$d" >/dev/null 2>&1
  git -C "$d" -c user.email=t@example.invalid -c user.name=t \
      commit -q --allow-empty -m init >/dev/null 2>&1
  local root
  for root in "$@"; do
    mkdir -p "$d/$root/fix/foo"
    printf '{"phase":"execute"}' > "$d/$root/fix/foo/STATE.json"
  done
}
enum_json() { ( cd "$1" && bash "$ENUM" --json 2>/dev/null ); }

LO="$TMP/enum-legacy"; mkfixture "$LO" ".crusher"
check "legacy-only clone: the run is found"                "$(enum_json "$LO" | jq 'length')" "1"
check "legacy-only: branch comes from the path, root stripped" \
  "$(enum_json "$LO" | jq -r '.[0].branch')" "fix/foo"

NL="$TMP/enum-new"; mkfixture "$NL" ".priest/priest-crusher"
check "new-layout clone: the run is found"                 "$(enum_json "$NL" | jq 'length')" "1"
check "new-layout: branch comes from the path"             "$(enum_json "$NL" | jq -r '.[0].branch')" "fix/foo"

BO="$TMP/enum-both"; mkfixture "$BO" ".crusher" ".priest/priest-crusher"
check "both layouts: exactly one run — the legacy root is inert" \
  "$(enum_json "$BO" | jq 'length')" "1"
sp="$(enum_json "$BO" | jq -r '.[0].state_path')"
case "$sp" in
  */.priest/priest-crusher/*) ok "both layouts: the NEW root is the one read" ;;
  *)                   bad "both layouts: read the legacy root" "$sp" "*/.priest/priest-crusher/*" ;;
esac

for d in "$LO" "$NL" "$BO"; do
  check "no path fragment leaks into a branch name ($(basename "$d"))" \
    "$(enum_json "$d" | jq -r '[.[] | select(.branch | test("\\.crusher|\\.priest"))] | length')" "0"
done

# The OTHER branch of `[ -n "$sbranch" ] || sbranch="$bfp"`. Every fixture above
# omits `branch` on purpose, to force the path strip — but every REAL STATE.json
# carries it (verified: all 6 legacy state files on the dev clone do), so the
# fixtures above cover only the fallback and the realistic path would go untested.
# A state file whose `branch` disagrees with its path proves which one wins.
BR="$TMP/enum-parsed-branch"; mkfixture "$BR" ".crusher"
printf '{"phase":"execute","branch":"feat/from-state"}' > "$BR/.crusher/fix/foo/STATE.json"
check "a parsed branch wins over the path-derived one" \
  "$(enum_json "$BR" | jq -r '.[0].branch')" "feat/from-state"
check "...and the run is still found under the legacy root" \
  "$(enum_json "$BR" | jq 'length')" "1"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
