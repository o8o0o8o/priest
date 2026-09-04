#!/usr/bin/env bash
# run-all-drift.test.sh — the suite runner's contract-drift step must not claim
# more than it checked.
#
# WHY THIS SUITE EXISTS. `tests/run-all.sh` ends by running `bin/priest-contract-drift`
# and printing one line saying which mode ran. That line is the only thing most
# readers see, and three separate defects let it overstate what happened:
#
#   1. The loaded-plugin resolver's version pattern was UNANCHORED, so a cache
#      holding only `0.41.0.bak-20260902113112` — a backup — matched, and the suite
#      announced `mode: --loaded <backup>`.
#   2. Neither arm passed `--scan`, so the data checks `priest-contract-drift`'s own
#      header calls "the half that matters" never ran. The command said so, in a
#      NOTE the suite printed and nobody acted on.
#   3. `priest_plugin_root()` reads the pin when set and otherwise the vendored copy,
#      so a resolved `--loaded` root that is neither means the field checks describe a
#      DIFFERENT plugin than the mode line names. The command warns and exits 0; the
#      warning was swallowed into a pass.
#
# WHAT THIS FILE ASSERTS, and the shape is deliberate: **one assertion per defect**,
# so running it against a copy of the pre-change runner fails three times rather than
# proving one thing and inferring the rest.
#
# IT MUST PASS STANDALONE. `tests/run-all.sh` globs `*.test.sh`, so this file is run
# BY the runner it tests — a runner broken in the right way could fail to reach it and
# its silence would read as a pass. `bash tests/run-all-drift.test.sh` run directly is
# evidence independent of that dispatch, which is why the run that added this file
# verified it both ways.
#
# WHAT IT DOES NOT COVER: whether the drift command's own checks are correct. That is
# `bin/priest-contract-drift`'s business. This file only asks whether the suite invokes
# it honestly and reports what it got.
#
# Usage: bash tests/run-all-drift.test.sh
#        RUNNER=<path> bash tests/run-all-drift.test.sh   # point at another runner

set -uo pipefail

export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RUNNER="${RUNNER:-$HERE/run-all.sh}"

pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

[ -f "$RUNNER" ] || { bad "runner not found: $RUNNER"; printf '\n%d passed, %d failed\n' "$pass" "$fail"; exit 1; }

TMP="$(mktemp -d)"; TMP="$(cd -P "$TMP" && pwd)"; trap 'rm -rf "$TMP"' EXIT

# --- self-check: the block we are asserting about must be findable --------
# Every check below reads the runner's drift block. If the extraction stops matching,
# an empty haystack would make each `grep -c` return 0 and two of the three assertions
# would report the very failure they are meant to detect — for the wrong reason. Assert
# the extraction first, exactly as tests/flow-drift.test.sh does.
BLOCK="$(awk '/^# --- contract drift/{s=1} s' "$RUNNER")"
if [ -n "$BLOCK" ]; then
  ok "self-check: the contract-drift block was extracted from $(basename "$RUNNER")"
else
  bad "self-check: no contract-drift block in $RUNNER — every assertion below would be vacuous"
  printf '\n%d passed, %d failed\n' "$pass" "$fail"; exit 1
fi

# --- defect 1: a cache holding only a backup must resolve to nothing ------
# The resolver is re-run here rather than imported, because it is four lines inside a
# script that also runs the whole suite. The pattern is READ OUT OF THE RUNNER so this
# check cannot drift from it: a runner whose pattern changes changes this test's input.
PAT="$(printf '%s\n' "$BLOCK" | grep -oE "grep -E '\^\[0-9\]\+\\\\\.\[0-9\]\+\\\\\.\[0-9\]\+\\\$?'" | head -1)"
PAT="${PAT#grep -E \'}"; PAT="${PAT%\'}"
if [ -z "$PAT" ]; then
  bad "could not read the version pattern out of the runner — extraction is stale"
else
  FAKE="$TMP/cache"; mkdir -p "$FAKE/0.41.0.bak-20260902113112"
  got="$(ls -1 "$FAKE" | grep -E "$PAT" | sort -t. -k1,1n -k2,2n -k3,3n | tail -1)"
  if [ -z "$got" ]; then
    ok "defect 1: a cache holding only a backup resolves to no loaded plugin"
  else
    bad "defect 1: the resolver selected a backup as the loaded plugin — got '$got'"
  fi
fi

# --- defect 2: both arms must pass --scan --------------------------------
# Counted over invocations of the drift command, not over the whole file, so an
# unrelated `--scan` elsewhere could not satisfy this.
CALLS="$(printf '%s\n' "$BLOCK" | grep -c 'priest-contract-drift')"
SCANNED="$(printf '%s\n' "$BLOCK" | grep 'priest-contract-drift' | grep -c -- '--scan')"
if [ "$CALLS" -gt 0 ] && [ "$SCANNED" -eq "$CALLS" ]; then
  ok "defect 2: every priest-contract-drift invocation passes --scan ($SCANNED of $CALLS)"
else
  bad "defect 2: $SCANNED of $CALLS priest-contract-drift invocations pass --scan — the data checks would not run"
fi

# --- defect 3: a root mismatch must be named -----------------------------
# EXECUTED, not grepped, and the difference is the whole assertion. `field checks read`
# appears in BOTH branches, so a static grep for it passes even when the comparison is
# INVERTED — a runner that warns when the roots agree and reassures when they differ
# scores green on a substring check. That was this file's first shape and a review
# broke it with a one-character mutation. So: lift the mode block out, run it with
# controlled values, and read what it actually printed.
# Lifted from the OUTER `if [ -n "$loaded" ]` down to the inner block's `fi`, then
# closed with a `fi` of our own — the outer construct's own terminator sits past the
# `priest-contract-drift` calls, which must not run here.
#
# Anchoring on the outer line rather than on any inner branch is deliberate: an anchor
# naming a branch stops matching when that branch is the thing being removed, so
# deleting the empty-`checked` arm would fail this file at "extraction is stale" —
# a true failure for the wrong reason, which reports a broken test rather than the
# behaviour regression it actually is. The outer line survives every inner shape.
MODE="$(printf '%s\n' "$BLOCK" | awk '/^if \[ -n "\$loaded" \]; then/{s=1} s{print} s&&/^  fi$/{exit}')"
MODE="$MODE
fi"
# The drive below EXECUTES what was lifted, so strip any invocation of the drift
# command out of it first. A runner shaped so the awk overshoots — the pre-change one
# has no inner `fi` at all — otherwise carries that line into the lift, and the test
# spawns the very command it is only supposed to be reading about.
MODE="$(printf '%s\n' "$MODE" | grep -v 'priest-contract-drift')"
if ! printf '%s' "$MODE" | grep -q '^  fi$'; then
  bad "defect 3: could not lift a complete mode block out of the runner — extraction is stale"
else
  drive() { # <loaded> <checked> -> whatever the block printed
    bash -c "$(printf 'loaded=%q; checked=%q\n%s' "$1" "$2" "$MODE")" 2>&1
  }
  differ="$(drive /a/loaded /b/checked)"
  same="$(drive /a/same /a/same)"
  unknown="$(drive /a/loaded '')"

  # BOTH paths must come back out, EACH ON ITS OWN LINE. A line announcing a mismatch
  # without naming which root the field checks read is the same blank-field defect as
  # the empty-`checked` case below, one step along — and the very next line of the
  # runner tells the reader to point PRIEST_PLUGIN_ROOT at "the same root", advice
  # that needs the path.
  #
  # Checked per line rather than over the whole output, because presence is not
  # position and two mutants proved the difference. Printing a FIXED string in place
  # of `%s "$checked"` scored 6/6 green until the paths were asserted at all; then
  # SWAPPING the two — `mode:` naming the checked root and the mismatch line naming
  # the loaded one — scored 6/6 again, since both literals were still somewhere in
  # the output. That mutant reports the wrong root as the one a session runs, which
  # is precisely the overstatement this whole file exists to catch.
  mode_line="$(printf '%s\n' "$differ" | grep 'mode: --loaded')"
  diff_line="$(printf '%s\n' "$differ" | grep 'DIFFERENT root')"
  if printf '%s' "$mode_line" | grep -q '/a/loaded' \
     && printf '%s' "$diff_line" | grep -q '/b/checked'; then
    ok "defect 3: a mismatch names the loaded root and the checked root, each on its own line"
  else
    bad "defect 3: the mismatch did not name each root on its own line — mode: '$mode_line' / differ: '$diff_line'"
  fi
  # The inverse, which is what a substring grep cannot see: agreement must NOT warn.
  # It must still say WHICH root, so the agreement arm cannot decay to a bare "ok".
  if printf '%s' "$same" | grep -q 'DIFFERENT root'; then
    bad "defect 3: identical roots printed a MISMATCH — the comparison is inverted"
  elif printf '%s' "$same" | grep -q '/a/same'; then
    ok "defect 3: identical roots are reported as agreement, and the root is named"
  else
    bad "defect 3: the agreement line did not name the root — got: $(printf '%s' "$same" | head -2 | tr '\n' ' ')"
  fi
  # And an unresolvable checked root must say so rather than printing a blank path.
  if printf '%s' "$unknown" | grep -q 'could NOT be resolved' \
     && printf '%s' "$unknown" | grep -q '/a/loaded'; then
    ok "defect 3: an unresolvable checked root is named as unknown, not as a difference"
  else
    bad "defect 3: an empty checked root did not report a failed resolution — got: $(printf '%s' "$unknown" | head -2 | tr '\n' ' ')"
  fi
fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
