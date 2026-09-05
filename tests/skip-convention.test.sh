#!/usr/bin/env bash
# skip-convention.test.sh — a test that skips must say so with exit 77, never exit 0.
#
# WHY THIS EXISTS. 26 files in `tests/` cannot run without `jq`, `git` or `shasum`, and
# they all announced it the same civilised way:
#
#     command -v jq >/dev/null 2>&1 || { echo "SKIP: jq not installed"; exit 0; }
#
# `exit 0` is the defect. `tests/run-all.sh` treats a zero exit as a pass, so on a machine
# without `jq` the suite printed `all suites passed` while a third of its assertions had
# never been attempted. **A skipped test is not a passing test**, and the only thing that
# made them look alike was the exit code.
#
# The convention is now **exit 77**, and the runner reports skips as `INCOMPLETE` with the
# files named. 77 is Automake's long-standing skip code — a convention rather than an
# invention — and it avoids 3, which this runner already spends on contract drift.
#
# WHAT THIS ASSERTS: every file in `tests/` that announces a SKIP exits 77 when it does,
# and none exits 0 from a skip guard. It is a static sweep because the alternative is
# uninstalling `jq` in CI, which this repo has no CI to do.
#
# **SCOPE, and it is a real boundary rather than an oversight.** This sweeps `tests/`
# only. `plugins/crusher/tests/` has the same guards and still exits 0 from them, so the
# plugin half of the suite can still skip silently. That is recorded as a follow-up: this
# change's write set is priest's own tests, and widening it would put two arguments in one
# commit. The convention is stated in `docs/PROCESS-RULES.md`, which names this file.
#
# Usage: bash tests/skip-convention.test.sh
#        TESTDIR=<path> bash tests/skip-convention.test.sh   # point at another corpus

set -uo pipefail

export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TESTDIR="${TESTDIR:-$HERE}"

pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

[ -d "$TESTDIR" ] || { bad "no test directory at $TESTDIR"; printf '\n%d passed, %d failed\n' "$pass" "$fail"; exit 1; }

# A skip guard is a line that ANNOUNCES a skip. Comments are stripped first: this file's
# own header quotes the old `exit 0` idiom to explain what was wrong with it, and a sweep
# that read prose would flag the explanation as the offence.
#
# BOTH `echo` and `printf`, and BOTH quote styles, because the first version of this
# matched only `echo "SKIP:` — and a guard written `printf "SKIP: jq not installed\n"` or
# `echo 'SKIP: …'` was therefore INVISIBLE to the sweep. Not merely unflagged: it did not
# count toward the self-check either, so a corpus made entirely of such guards reported
# "no skip guards found" rather than a violation. That is this task's own defect — a skip
# that reads as a pass — reproduced inside the mechanism built to prevent it.
#
# It survived a Phase-4 round because the sweep's own negative fixture is written with
# `echo`, so it shared the blind spot rather than probing it. The fixtures below now
# cover every form this matches, which is the only way a control can bound a matcher.
#
# WHAT IT STILL DOES NOT SEE, written down because the failure above was precisely a
# limit nobody had written down: a guard whose message is not a literal argument to
# `echo`/`printf` — held in a variable (`MSG="SKIP: …"; echo "$MSG"`), built in a
# heredoc, or emitted by some other command. Such a guard exits 0 and is reported by
# nothing, this file included. Nothing in the corpus is written that way.
#
# **Treat that as the shape of the gap, not as a complete list.** An earlier version of
# this paragraph enumerated three forms, and a reviewer then found a FOURTH sitting
# between them — `echo -n "SKIP: …"`, still `echo`, still a literal, but with a flag in
# the way. The enumeration was why nobody looked: a list of what is missing reads as
# exhaustive. Flags are handled now; the honest bound is the sentence above, not a count.
# `([[:space:]]+-[^[:space:]]+)*` allows FLAGS between the command and the message —
# `echo -n "SKIP: …"`, `echo -e`, `printf -v`. A flagged invocation is still `echo`/
# `printf`, so the previous pattern missed it while the comment above enumerated three
# residual bounds and thereby implied everything else was covered. That enumeration is
# exactly why nobody looked for a fourth adjacent form: a list of what is missing reads
# as a complete list.
skip_lines() { grep -nE "(echo|printf)([[:space:]]+-[^[:space:]]+)*[[:space:]]+[\"']SKIP:" <(sed 's/#.*$//' "$1"); }

# --- self-check: the corpus must contain skip guards at all ----------------
# With no guards found, every assertion below is vacuously true and this file would report
# a clean convention over a corpus it never examined.
total_guards=0
for f in "$TESTDIR"/*.test.sh; do
  [ -f "$f" ] || continue
  n="$(skip_lines "$f" | grep -c . || true)"
  total_guards=$((total_guards + n))
done
if [ "$total_guards" -gt 0 ]; then
  ok "self-check: found $total_guards skip guard(s) to check the convention against"
else
  bad "self-check: no skip guards found in $TESTDIR — every check below would be vacuous"
  printf '\n%d passed, %d failed\n' "$pass" "$fail"; exit 1
fi

# --- the convention: a skip exits 77 --------------------------------------
# Checked per FILE rather than per line, so the failure message names the file a reader
# has to open. A guard's `exit` may sit on the same line (the one-liner form) or on the
# next (the multi-line `if` form), so both are considered.
offenders=""
for f in "$TESTDIR"/*.test.sh; do
  [ -f "$f" ] || continue
  body="$(sed 's/#.*$//' "$f")"
  while IFS= read -r entry; do
    [ -n "$entry" ] || continue
    ln="${entry%%:*}"
    same="$(printf '%s\n' "$body" | sed -n "${ln}p")"
    next="$(printf '%s\n' "$body" | sed -n "$((ln+1))p")"
    # The exit belonging to this guard, whichever line carries it.
    code=""
    printf '%s' "$same" | grep -qE 'exit[[:space:]]+[0-9]+' && \
      code="$(printf '%s' "$same" | grep -oE 'exit[[:space:]]+[0-9]+' | tail -1 | grep -oE '[0-9]+')"
    [ -z "$code" ] && printf '%s' "$next" | grep -qE '^[[:space:]]*exit[[:space:]]+[0-9]+' && \
      code="$(printf '%s' "$next" | grep -oE '[0-9]+' | head -1)"
    if [ "$code" != "77" ]; then
      offenders="$offenders $(basename "$f"):$ln(exit ${code:-?})"
    fi
  done < <(skip_lines "$f")
done

if [ -z "$offenders" ]; then
  ok "every skip guard in $(basename "$TESTDIR") exits 77"
else
  bad "skip guards not exiting 77 —$offenders"
fi

# --- the inverse, so the sweep cannot pass by finding nothing --------------
# A guard that exits 0 is the exact defect this file was written for, and a synthetic
# fixture proves the sweep still sees it. Without this, a future edit that broke
# `skip_lines` would report a clean corpus rather than a broken matcher.
#
# The re-invocation is guarded by SKIP_CONVENTION_CHILD, and that is not defensive
# programming — without it this file calls itself, the child runs its own inverse check
# and calls itself again, and the test never terminates. Measured the hard way: the first
# version of this block ran past 120s before it was killed.
if [ -z "${SKIP_CONVENTION_CHILD:-}" ]; then
  SYNTH="$(mktemp -d)"; trap 'rm -rf "$SYNTH"' EXIT
  # ASSEMBLED, not written literally, and that is required rather than clever. This file
  # is itself inside the swept corpus, so a heredoc containing a real `echo "SKIP:…"` with
  # `exit 0` makes the sweep flag its own fixture — verified: it reported
  # `skip-convention.test.sh:109(exit 0)` against itself. Splitting the token means the
  # offending line exists only in the generated file, where it belongs.
  # THREE offenders, one per spelling the matcher claims to cover. One fixture per form is
  # the point: a control written only in the form the matcher already handles proves the
  # matcher handles that form, and nothing else. Gate B broke the previous single-`echo`
  # fixture by writing a `printf` guard the sweep could not see at all.
  {
    printf '#!/usr/bin/env bash\n'
    printf 'command -v jq >/dev/null 2>&1 || { echo "%s: jq not installed"; exit 0; }\n' "SKIP"
    printf 'echo "1 passed, 0 failed"\n'
  } > "$SYNTH/offender-echo-double.test.sh"
  {
    printf '#!/usr/bin/env bash\n'
    printf "command -v jq >/dev/null 2>&1 || { echo '%s: jq not installed'; exit 0; }\n" "SKIP"
    printf 'echo "1 passed, 0 failed"\n'
  } > "$SYNTH/offender-echo-single.test.sh"
  {
    printf '#!/usr/bin/env bash\n'
    printf 'command -v jq >/dev/null 2>&1 || { printf "%s: jq not installed\\n"; exit 0; }\n' "SKIP"
    printf 'echo "1 passed, 0 failed"\n'
  } > "$SYNTH/offender-printf.test.sh"
  {
    printf '#!/usr/bin/env bash\n'
    printf 'command -v jq >/dev/null 2>&1 || { echo -n "%s: jq not installed"; exit 0; }\n' "SKIP"
    printf 'echo "1 passed, 0 failed"\n'
  } > "$SYNTH/offender-flagged.test.sh"

  if SKIP_CONVENTION_CHILD=1 TESTDIR="$SYNTH" bash "${BASH_SOURCE[0]}" >/dev/null 2>&1; then
    bad "a guard exiting 0 was NOT caught — the sweep passes a corpus it should reject"
  else
    ok "a guard exiting 0 is caught (verified against a synthetic offender)"
  fi
fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
