#!/usr/bin/env bash
# run-root-fallback.test.sh — every CONSUMER of the run root honours the legacy
# layout, not only the two resolvers that define it.
#
# `tests/run-root.test.sh` pins the resolvers: `priest_crusher_run_root` and
# `priest_run_root` both prefer `.priest/priest-crusher/` and fall back to `.crusher/`.
# That test passes whether or not anything CALLS them, which is the gap this file
# closes. Three consumers spelled the new path as a literal instead:
#
#   * `enforce-gates.sh` built `$project_dir/.priest/priest-crusher/$branch/STATE.json`
#     directly. On a legacy clone it found no state and took its `exit 0` — a
#     SILENT FAIL-OPEN of every gate in the file, on precisely the clones the
#     fallback exists for. Measured before the fix: exit 0 against a state with
#     `gates.code_review.passed=false`, where the new layout exits 2.
#   * `prevent-mid-protocol-stall.sh` did the same and emitted nothing, so the
#     anti-stall guarantee was off for the whole run.
#   * `bin/priest-report` split the clone root on the literal `/.priest/priest-crusher/`,
#     so a legacy path reported the run's own branch folder AS the clone — and a
#     relative `--state` missed the split for a second reason (no leading `/`)
#     and reported the same wrong thing.
#
# The three are checked against BOTH layouts and the two verdicts are compared,
# because "it blocks on the legacy layout" is only the claim worth holding if it
# blocks the SAME way. A test that asserted a non-zero exit alone would pass a
# hook that blocked for an unrelated reason.
#
# Usage: bash tests/run-root-fallback.test.sh

set -uo pipefail

# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG
HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
HOOKS="$REPO/plugins/priest-crusher/hooks"

pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }
check() { if [ "$2" = "$3" ]; then ok "$1 ($2)"; else bad "$1 — got [$2] want [$3]"; fi; }

TMP="$(mktemp -d)"
cleanup() { rm -rf "$TMP"; return 0; }
trap cleanup EXIT INT TERM HUP

# A clone with one run mid-flight and its code-review gate NOT passed — the shape
# a commit must be blocked on. `layout` is the run root to create, and only that
# root is created, so the fallback is exercised rather than shadowed.
# A clone directory named after its layout would carry a root name INSIDE the
# path, and the comparison below folds every occurrence of one — so the two
# fixtures would normalise differently and fail on their own names.
name_for() { case "$1" in .crusher) printf old ;; *) printf new ;; esac; }

make_clone() {  # make_clone <dir> <layout>
  local d="$1" layout="$2"
  mkdir -p "$d"
  ( cd "$d" || exit 1
    git init -q .
    git config user.email t@example.invalid
    git config user.name t
    git checkout -q -b fix/demo
    echo x > f
    git add f ) >/dev/null 2>&1
  mkdir -p "$d/$layout/fix/demo"
  printf '%s\n' '{"approved":true,"phase":"implement","base":"HEAD","gates":{"code_review":{"passed":false}},"iteration":{"fix":0,"review":0}}' \
    > "$d/$layout/fix/demo/STATE.json"
}

echo "== enforce-gates.sh blocks a commit on either layout =="
for layout in .priest/priest-crusher .crusher; do
  d="$TMP/eg-$(name_for "$layout")"
  make_clone "$d" "$layout"
  CLAUDE_PROJECT_DIR="$d" bash "$HOOKS/enforce-gates.sh" \
    <<< "{\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"git commit -m x\"},\"cwd\":\"$d\"}" \
    >/dev/null 2>"$TMP/eg.err"
  rc=$?
  check "layout $layout blocks" "$rc" "2"
  if grep -q 'priest-crusher run in progress' "$TMP/eg.err"; then
    ok "  and blocks for the gate, not for some unrelated reason"
  else
    bad "  blocked, but not on the gate: $(head -c 120 "$TMP/eg.err")"
  fi
done

echo "== prevent-mid-protocol-stall.sh engages on either layout =="
for layout in .priest/priest-crusher .crusher; do
  d="$TMP/ps-$(name_for "$layout")"
  make_clone "$d" "$layout"
  out="$(CLAUDE_PROJECT_DIR="$d" bash "$HOOKS/prevent-mid-protocol-stall.sh" \
         <<< "{\"cwd\":\"$d\",\"stop_hook_active\":false}" 2>/dev/null)"
  if printf '%s' "$out" | grep -q '"decision": *"block"'; then
    ok "layout $layout — the stop is blocked"
  else
    bad "layout $layout — no block decision emitted: $(printf '%s' "$out" | head -c 100)"
  fi
done

echo "== the two layouts are treated identically, not merely both non-silent =="
# Same run, same payload, two roots: the decision must not depend on which root
# holds it. Compared rather than asserted separately, because a hook that blocked
# on the legacy layout for a DIFFERENT reason would satisfy both checks above.
# Only the tmpdir prefix goes, NOT the whole path token: the root's own name is
# the one thing this comparison exists to look at, and a sed that erased the path
# erased it too. macOS resolves the tmpdir through /private, so both spellings
# have to go or the two sides differ on a prefix neither test is about.
strip() { sed -e "s#/private##g" -e "s#$TMP##g" "$1"; }
CLAUDE_PROJECT_DIR="$TMP/eg-new" bash "$HOOKS/enforce-gates.sh" \
  <<< "{\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"git commit -m x\"},\"cwd\":\"$TMP/eg-new\"}" \
  >/dev/null 2>"$TMP/new.err"
CLAUDE_PROJECT_DIR="$TMP/eg-old" bash "$HOOKS/enforce-gates.sh" \
  <<< "{\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"git commit -m x\"},\"cwd\":\"$TMP/eg-old\"}" \
  >/dev/null 2>"$TMP/old.err"
# Two things legitimately differ in the text and nothing else may: the root's
# name, and the fixture clone's own directory (the two runs cannot share one).
norm() {
  # Two separate expressions rather than one alternation: BSD sed's basic regex
  # has no `\|`, and a pattern that silently matches nothing is how this check
  # went inert the first time.
  strip "$1" | sed -e 's#/eg-new#/<clone>#g' -e 's#/eg-old#/<clone>#g' \
                   -e 's#\.priest/priest-crusher#<root>#g' -e 's#\.crusher#<root>#g'
}
# Guard the normalisation itself. If `norm` ever stops finding a root name to
# fold, this check silently weakens into "the two messages match", which the
# assertions above already cover — and the root text goes unverified again.
if ! norm "$TMP/new.err" | grep -q '<root>'; then
  bad "the root name never appears in the block message — this check is inert"
elif [ "$(norm "$TMP/new.err")" = "$(norm "$TMP/old.err")" ]; then
  ok "the block message is the same modulo the root's name"
else
  bad "the two layouts produce different blocks"
  diff <(norm "$TMP/new.err") <(norm "$TMP/old.err") | head -6
fi

echo "== an ordinary non-commit call pays no resolution =="
# The fast path must stay free: a Bash call that is not a commit exits before any
# root is resolved. Asserted by the exit status AND by silence — a hook that had
# started resolving would have something to say when the plugin lib is missing.
d="$TMP/eg-new"
CLAUDE_PROJECT_DIR="$d" bash "$HOOKS/enforce-gates.sh" \
  <<< "{\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"ls -la\"},\"cwd\":\"$d\"}" \
  >/dev/null 2>"$TMP/noop.err"
rc=$?
check "a non-commit command is allowed" "$rc" "0"
if [ ! -s "$TMP/noop.err" ]; then
  ok "  and says nothing"
else
  bad "  but wrote: $(head -c 120 "$TMP/noop.err")"
fi

echo "== the merge gate survives a missing lib/run-root.sh =="
# The gate hook reaches `priest_crusher_run_root` only through lib/resolve-run-state.sh,
# which sources run-root.sh permissively. Called by NAME, an absent function makes
# the substitution empty, the sibling scan finds nothing, and the one mandatory
# human gate in the pipeline fails OPEN — the exact shape of the bug this file
# exists for, arriving through the fix rather than through the original literal.
# So the hooks are copied and the lib is removed, which is the only way to observe
# it. A COPY, never a link: a symlinked lib would let this write into the real one.
HCOPY="$TMP/hooks-copy"
mkdir -p "$HCOPY"
cp -R "$HOOKS/." "$HCOPY/"
if [ -n "$(find "$HCOPY" -type l)" ]; then
  bad "the hooks copy contains symlinks — refusing to mutate it"
else
  rm -f "$HCOPY/lib/run-root.sh"
  d="$TMP/mg"
  make_clone "$d" ".priest/priest-crusher"
  printf '%s\n' '{"approved":true,"phase":"handover","base":"HEAD","gates":{"merge":{"required":true,"acked":false}},"iteration":{"fix":0,"review":0}}' \
    > "$d/.priest/priest-crusher/fix/demo/STATE.json"
  # The checkout must be on ANOTHER branch, which is what routes the decision
  # through the sibling scan — the only site that named the bare function. On
  # fix/demo itself the current-branch state answers first and the scan is never
  # consulted, so the fixture would pass with the defect present.
  ( cd "$d" && git commit -qm base && git checkout -q -b other ) >/dev/null 2>&1
  CLAUDE_PROJECT_DIR="$d" bash "$HCOPY/enforce-gates.sh" \
    <<< "{\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"git push origin fix/demo\"},\"cwd\":\"$d\"}" \
    >/dev/null 2>"$TMP/mg.err"
  rc=$?
  if [ "$rc" -eq 0 ]; then
    bad "the merge gate failed OPEN with run-root.sh absent (exit 0)"
  else
    ok "the merge gate still blocks with run-root.sh absent (exit $rc)"
  fi
  if grep -q 'command not found' "$TMP/mg.err"; then
    bad "  it blocked, but on an unbound function: $(grep -m1 'command not found' "$TMP/mg.err")"
  else
    ok "  and does not call an unbound function"
  fi

  # The commit gate, same degraded install, on a LEGACY clone — the case a
  # fallback that merely guesses the new layout gets wrong. The guess is right on
  # a `.priest/priest-crusher` clone, so a fixture using that layout cannot see this:
  # the hook finds no state under the guessed root and allows the commit with no
  # message at all, which is the fail-open this whole file exists to close.
  d="$TMP/mg-legacy"
  make_clone "$d" ".crusher"
  CLAUDE_PROJECT_DIR="$d" bash "$HCOPY/enforce-gates.sh" \
    <<< "{\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"git commit -m x\"},\"cwd\":\"$d\"}" \
    >/dev/null 2>"$TMP/mgl.err"
  rc=$?
  if [ "$rc" -eq 0 ]; then
    bad "a legacy clone with run-root.sh absent failed the commit gate OPEN (exit 0)"
  else
    ok "a legacy clone with run-root.sh absent still blocks the commit (exit $rc)"
  fi
  if [ -s "$TMP/mgl.err" ]; then
    ok "  and says why"
  else
    bad "  but blocked silently"
  fi
fi

echo "== priest_run_root_of derives the clone root, not the branch folder =="
# The identity field every store here is keyed on. Getting it wrong is silent:
# the record is written, just filed under a repo that does not exist.
#
# TESTED DIRECTLY, AND THAT IS A CHANGE. This used to go through
# `bin/priest-report --json` and read `.repo` off the row. priest-report is
# retired, and it was the ONLY caller of priest_run_root_of in bin/ — so the
# helper now has no caller at all. It is kept rather than deleted because the
# derivation is still the right one and the next store-writing command will need
# it; it is tested here directly because testing it through a command that no
# longer exists is not an option, and testing the seam beats testing a wrapper.
. "$REPO/lib/priest-lib.sh"
for layout in .priest/priest-crusher .crusher; do
  d="$TMP/rep-$(name_for "$layout")"
  make_clone "$d" "$layout"
  got="$(priest_run_root_of "$d/$layout/fix/demo/STATE.json" || echo "")"
  check "layout $layout" "$got" "$d"
done

# THE ORDER IS THE INVARIANT: a clone living under a directory literally named
# `.crusher` holds two layout segments at once, and `%%` takes the earliest
# match — so the newest layout has to be tried first or this returns the wrong
# clone. That is the case the helper's own comment names, asserted here.
nested="$TMP/.crusher/inner"
got="$(priest_run_root_of "$nested/.priest/priest-crusher/fix/demo/STATE.json" || echo "")"
check "a clone under a .crusher-named directory" "$got" "$nested"

# A path carrying no layout segment at all is a failure, not an empty answer.
if priest_run_root_of "$TMP/no/layout/here/STATE.json" >/dev/null 2>&1; then
  bad "a path with no layout segment was accepted"
else
  ok "a path with no layout segment is refused"
fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
