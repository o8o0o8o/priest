#!/usr/bin/env bash
# run-all-coverage.test.sh — the suite runner must run every test file in the repo.
#
# WHY THIS EXISTS. `tests/run-all.sh` globbed `tests/*.test.sh` and nothing else, so
# `plugins/crusher/tests/*.test.sh` — 34 files at the time this was written — was never
# executed by the thing that prints `all suites passed`. Those tests were written,
# reviewed and maintained, and none of them could fail anything.
#
# **A test suite that silently omits a directory is worse than one that fails**, because
# the omission reads exactly like success. Nothing in the output said "34 files were not
# run"; there was simply no line about them at all. That is the same silent-omission
# shape `tests/plugin-test-isolation.test.sh` guards for settings.sh calls, one level up.
#
# WHAT IT ASSERTS: every `*.test.sh` under `tests/` and under `plugins/crusher/tests/`
# appears in the runner's own `--list` output. Both sides are derived from the
# filesystem at run time.
#
# **NO COUNT IS HARDCODED, deliberately.** Writing `98` here would make this test pass by
# coincidence the day someone adds a file to one directory and deletes one from the
# other, and would need editing every time the corpus grows — an assertion nobody
# maintains is one that gets deleted. The corpus is the expectation.
#
# WHY `--list` RATHER THAN GREPPING THE RUNNER: a static check for the glob string is the
# hollow-assertion class this repo has been bitten by (see the six review rounds behind
# `tests/plugin-test-isolation.test.sh`). Asking the runner what it covers is behaviour.
# Running the whole suite to find out would cost ~10 minutes inside a test.
#
# Usage: bash tests/run-all-coverage.test.sh
#        RUNNER=<path> bash tests/run-all-coverage.test.sh   # point at another runner

set -uo pipefail

export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RUNNER="${RUNNER:-$HERE/run-all.sh}"

pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

[ -f "$RUNNER" ] || { bad "runner not found: $RUNNER"; printf '\n%d passed, %d failed\n' "$pass" "$fail"; exit 1; }

# --- the corpus floor, checked FIRST --------------------------------------
# Before asking the runner anything, because an empty corpus makes `--list` refuse and
# the self-check below would then report "the flag is broken" about a flag that is
# working correctly. Order matters for the diagnosis, not for the verdict: both orders
# fail, only one says why.
for _d in "$HERE" "$HERE/../plugins/crusher/tests"; do
  _n=0
  for _f in "$_d"/*.test.sh; do [ -f "$_f" ] && _n=$((_n+1)); done
  if [ "$_n" -eq 0 ]; then
    bad "corpus floor: no *.test.sh in $_d — an empty corpus is consistent with every other check in this file, so it is asserted here rather than inferred"
  fi
done
unset _d _f _n

# --- what the runner says it covers ---------------------------------------
listed="$(bash "$RUNNER" --list 2>/dev/null)"
listed_n="$(printf '%s\n' "$listed" | grep -c '\.test\.sh$' || true)"

# --- self-check: --list must actually answer ------------------------------
# Every assertion below compares against `$listed`. If --list printed nothing — removed,
# renamed, or erroring — each comparison would report "not covered" for every file, which
# is a true failure with a misleading reason. Say which it is.
if [ "$listed_n" -gt 0 ]; then
  ok "self-check: the runner's --list reported $listed_n file(s)"
else
  bad "self-check: --list produced no test files, so every check below would blame the corpus for a broken flag"
  printf '\n%d passed, %d failed\n' "$pass" "$fail"; exit 1
fi

# --- one assertion per directory, so an omitted directory names itself -----
# Per directory rather than per file: 98 ok lines would bury the drift check's output,
# and the failure this guards against is a whole directory going missing, not one file.
# The message names the missing files, so a partial omission is still diagnosable.
check_dir() {
  local label="$1" dir="$2" f missing=0 found=0 names=""
  if [ ! -d "$dir" ]; then
    bad "$label: directory not found at $dir — the corpus this test derives from is gone"
    return
  fi
  for f in "$dir"/*.test.sh; do
    [ -f "$f" ] || continue
    found=$((found+1))
    # Compared by basename: the runner lists paths built from its own $HERE, which is a
    # different string from this test's $dir when either is reached via a symlink or a
    # relative segment. The basenames are unique across both directories (asserted below),
    # so this cannot match the wrong file.
    if ! printf '%s\n' "$listed" | grep -qF "/$(basename "$f")"; then
      missing=$((missing+1)); names="$names $(basename "$f")"
    fi
  done
  # `basename "$dir"` is "tests" for BOTH directories, so the label carries the identity
  # here rather than the path — two lines reading "every *.test.sh in tests" would be
  # indistinguishable, which is the wrong thing for output whose job is to say what was
  # and was not covered.
  # An EMPTY directory would otherwise pass here vacuously: the loop above iterates
  # nothing, `missing` stays 0, and this reports "every one is covered" about a corpus
  # with nothing in it. That is the original defect — a third of the suite not running —
  # in the one shape this test was built to catch, and it is self-consistent, so no
  # comparison between the list and the filesystem can see it. Hence a floor.
  if [ "$found" -eq 0 ]; then
    bad "$label: the directory exists but holds no *.test.sh at all — an empty corpus agrees with every check below it, so this is asserted rather than inferred"
  elif [ "$missing" -eq 0 ]; then
    ok "$label: all $found are covered by the runner"
  else
    bad "$label: $missing file(s) exist but the runner does not run them —$names"
  fi
}

check_dir "priest tests"  "$HERE"
check_dir "plugin tests"  "$HERE/../plugins/crusher/tests"

# --- the premise the basename comparison rests on -------------------------
# If a basename existed in both directories, the check above could pass for a file the
# runner never lists, by matching its namesake. No collision exists today; this asserts
# that rather than assuming it, because the day one appears is the day the check above
# quietly weakens.
dupes="$(
  { ls "$HERE"/*.test.sh 2>/dev/null; ls "$HERE"/../plugins/crusher/tests/*.test.sh 2>/dev/null; } \
    | xargs -n1 basename 2>/dev/null | sort | uniq -d
)"
if [ -z "$dupes" ]; then
  ok "no basename is shared between the two test directories, so the check above cannot match a namesake"
else
  bad "basename collision between the two test directories — the coverage check above can pass on the wrong file: $dupes"
fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
