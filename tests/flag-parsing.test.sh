#!/usr/bin/env bash
# flag-parsing.test.sh — a trailing flag with no argument exits, it does not spin.
#
# `--flag) VALUE="${2:-}"; shift 2 ;;` looks safe because `${2:-}` cannot be unset.
# The unsafe half is the `shift 2`: with one argument left, bash shifts NOTHING
# rather than erroring, so `$1` is still the flag, the `case` matches it again, and
# the loop spins forever. `priest-context --validate` had to be killed with a
# signal. Nine sites across three commands had it — which is what the ask scoped,
# NOT a census of the defect class: `bin/priest-report` and two sites in
# `bin/priest-contract-drift` pair `${2:-}` with `shift 2` in the same way and
# still spin. They are a follow-up, and are deliberately not asserted here.
#
# WHY THIS FILE IS BOUNDED THE WAY IT IS. The obvious harness is `timeout 3 cmd`,
# and this machine has neither `timeout` nor `gtimeout` — they are GNU coreutils,
# not BSD. A test that skipped when they were absent would silently stop covering
# the one failure mode it exists to catch, on the platform the suite is developed
# on. So the wait is built out of a background job, a sleep and a kill, which are
# in every POSIX shell.
#
# Usage: bash tests/flag-parsing.test.sh

set -uo pipefail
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

TMP="$(mktemp -d)"
cleanup() { rm -rf "$TMP"; return 0; }
trap cleanup EXIT INT TERM HUP

# bounded <seconds> <cmd...> — prints "timeout", or the exit status.
# The command's own output is discarded; these cases are about terminating.
bounded() {
  local secs="$1"; shift
  ( "$@" >"$TMP/out" 2>"$TMP/err" ) & local p=$!
  local i=0
  while [ "$i" -lt "$((secs * 10))" ]; do
    kill -0 "$p" 2>/dev/null || { wait "$p"; printf '%s' "$?"; return 0; }
    sleep 0.1; i=$((i + 1))
  done
  kill -9 "$p" 2>/dev/null; wait "$p" 2>/dev/null
  printf 'timeout'
}

# Every flag that takes a value, in the three commands the ask names. Listed one
# per line rather than swept, because a sweep asserted once would pass with a
# single site still spinning — and a single spinning site is the whole defect.
while read -r cmd flag; do
  [ -n "$cmd" ] || continue
  rc="$(bounded 5 "$REPO/bin/$cmd" "$flag")"
  case "$rc" in
    timeout) bad "$cmd $flag spun — it had to be killed" ;;
    0)       bad "$cmd $flag exited 0 with no value supplied" ;;
    *)       ok  "$cmd $flag exits $rc rather than spinning" ;;
  esac
  # A non-zero exit alone is not the ask: the criterion says usage. A bare
  # "unknown argument" or a silent failure would satisfy the exit check and leave
  # the operator with nothing to act on.
  if grep -q 'needs' "$TMP/err" 2>/dev/null && grep -qi 'usage\|priest-' "$TMP/err" 2>/dev/null; then
    ok "  and says what the flag needs"
  else
    bad "  but printed no usage: $(head -c 120 "$TMP/err")"
  fi
done <<'FLAGS'
priest-context --validate
priest-context --require-profile
priest-context --profile
priest-context --repo
priest-decompose --check
priest-decompose --order
priest-decompose --bundle
priest-route-sources --manifest
priest-route-sources --task-file
FLAGS

# The control. Without it, a parser that rejected every flag would pass every
# assertion above. A flag WITH its value must still parse and get past argument
# handling — these exit non-zero for their own reasons (a missing file), which is
# a different failure and is what proves the argument was consumed.
rc="$(bounded 5 "$REPO/bin/priest-decompose" --check "$TMP/nope.json")"
case "$rc" in
  timeout) bad "a flag WITH its value spun" ;;
  *)       ok "a flag with its value still parses and reaches its own error (exit $rc)" ;;
esac
if grep -q 'needs a decomposition file' "$TMP/err" 2>/dev/null; then
  bad "  it reported the argument missing when one was given"
else
  ok "  and does not claim the argument was missing"
fi

# bin/priest-dispatch is the pattern these three now follow, and the ask says it
# must not be modified. Asserted rather than trusted: a sweep that "fixed" it too
# would be a silent widening of the change.
if grep -q 'shift 2' "$REPO/bin/priest-dispatch"; then
  bad "priest-dispatch uses shift 2 — it is supposed to be the reference pattern"
else
  ok "priest-dispatch still uses the shift-then-check pattern it is the reference for"
fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
