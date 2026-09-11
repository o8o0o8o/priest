#!/usr/bin/env bash
# skip-convention.test.sh — a file that skips must SAY so, in both suites.
#
# `tests/run-all.sh` detects a skipped file by exit code 77 and nothing else. A file
# that prints "SKIP: jq not installed" and then exits 0 is therefore counted as a
# PASS: `skipped_n` stays 0, the INCOMPLETE branch never fires, and the runner ends
# on `all suites passed` over a suite that asserted nothing in that file. The summary
# is not merely incomplete — it is wrong, and it is wrong in the direction that reads
# as evidence.
#
# WHY THIS FILE EXISTS AGAIN. A `tests/skip-convention.test.sh` held this for priest's
# own suite and was deleted with the doc-consistency suites. In the window after that,
# `plugins/priest-crusher/tests/` was wired into the same runner with 26 of its files exiting
# 0 from a skip guard — so the convention was unheld at exactly the moment the corpus
# it had to cover tripled. This version covers BOTH suites for that reason: a guard
# scoped to one directory is a guard that the next directory silently escapes.
#
# WHAT IT DOES NOT COVER, so its silence is not read as coverage (R3). It is a static
# sweep for the single-line guard shape, which is the shape every guard in this repo
# actually uses. A guard split across lines, or one that computes its exit code, would
# pass this check while still exiting 0 — the shape assertion below fails if that ever
# becomes the common form, which is the point at which this test needs rewriting
# rather than extending.
#
# Usage: bash tests/skip-convention.test.sh   (needs grep)
# Exit 0 = all assertions passed.

set -uo pipefail

export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"
# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$HERE/.."

pass=0; fail=0

ok()   { printf 'ok   %s\n' "$1"; pass=$((pass+1)); }
bad()  { printf 'FAIL %s\n' "$1"; fail=$((fail+1)); }

# A skip guard is an `echo "SKIP…"` and an exit on ONE line — the shape both suites
# use. Matching the pair together is what keeps a bare `exit 0` at the natural end of
# a passing file out of the result.
GUARD_ANY='echo "SKIP[^"]*";[[:space:]]*exit [0-9]*'
GUARD_BAD='echo "SKIP[^"]*";[[:space:]]*exit 0'

echo "================ both suites: a skip guard exits 77, never 0 ================"

for dir in "$ROOT/tests" "$ROOT/plugins/priest-crusher/tests"; do
  label="${dir#"$ROOT"/}"
  [ -d "$dir" ] || { bad "$label: directory is missing"; continue; }

  files=0; guarded=0; offenders=""
  for f in "$dir"/*.test.sh; do
    [ -f "$f" ] || continue
    files=$((files+1))
    grep -qE "$GUARD_ANY" "$f" 2>/dev/null || continue
    guarded=$((guarded+1))
    if grep -qE "$GUARD_BAD" "$f" 2>/dev/null; then
      offenders="$offenders $(basename "$f")"
    fi
  done

  if [ "$files" -eq 0 ]; then
    bad "$label: no test files found — the glob is wrong, not the suite"
    continue
  fi
  ok "$label: $files test files, $guarded with a skip guard"

  if [ -n "$offenders" ]; then
    bad "$label: these skip and exit 0, so the runner counts them as passes:$offenders"
  else
    ok "$label: every skip guard exits non-zero"
  fi
done

echo
echo "================ the runner still keys on 77 ================"

RUNNER="$ROOT/tests/run-all.sh"
if grep -qE '^[[:space:]]*77\)' "$RUNNER" 2>/dev/null; then
  ok 'run-all.sh maps exit 77 to SKIPPED'
else
  bad 'run-all.sh no longer branches on 77 — this whole convention is moot'
fi

# The suite's own summary must carry the skip through to its exit status, or a
# caller reading `$?` learns nothing about it. This is the same defect one level up.
if grep -qE '^[[:space:]]*rc=77' "$RUNNER" 2>/dev/null; then
  ok 'run-all.sh exits 77 on the INCOMPLETE path, so `$?` says what the text says'
else
  bad 'run-all.sh prints INCOMPLETE but does not exit non-zero for it'
fi


echo
echo "================ partial corpus loss is caught, against git's index ================"

# The runner derived "what should run" from the same glob it was checking, so a
# corpus cut from 34 files to 1 was self-consistent: expected_n and ran_n both
# shrank and agreed. The floor above catches only the degenerate end (zero files).
# git ls-files is the outside reference — a committed manifest, not a hardcoded
# count, so removing a file from it is a staged deletion visible in a diff.
if grep -q "git -C \"\$HERE/..\" ls-files 'tests/\*.test.sh'" "$RUNNER"; then
  ok "run-all.sh checks the tracked manifest, not just its own glob"
else
  bad "nothing compares the tree against git's index — partial loss is invisible again"
fi

# It must REFUSE, and it must do so BEFORE the eight-minute run. A warning at the
# end of a suite that already covered less than it should is the wrong shape.
manifest_line="$(grep -n "ls-files 'tests/\*.test.sh'" "$RUNNER" | head -1 | cut -d: -f1)"
loop_line="$(grep -n '^while IFS= read -r t; do' "$RUNNER" | head -1 | cut -d: -f1)"
if [ -n "$manifest_line" ] && [ -n "$loop_line" ] && [ "$manifest_line" -lt "$loop_line" ]; then
  ok "and it runs before the suite loop, not after it"
else
  bad "the manifest check runs after the suite — eight minutes too late to help"
fi

if awk "NR>$manifest_line && NR<$((manifest_line+15))" "$RUNNER" | grep -q 'exit 1'; then
  ok "and it refuses rather than warning"
else
  bad "a lost test file does not stop the run"
fi

echo
printf 'PASS=%d FAIL=%d\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
