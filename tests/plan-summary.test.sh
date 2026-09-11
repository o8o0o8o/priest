#!/usr/bin/env bash
# plan-summary.test.sh — bin/priest-plan-summary over a real PLAN.md.
#
# The regression this exists for: `count_tasks` ended `grep -c … || echo "0"`,
# and `grep -c` already prints 0 when nothing matches — it only exits 1. So an
# empty Tasks section produced "0\n0", and the arithmetic that consumes it died:
#
#   bin/priest-plan-summary: line 132: [[: 0
#   0: syntax error in expression (error token is "0")
#
# The command is called at the plan-approval gate by the vendored fork's
# skills/priest-crusher/SKILL.md, so it fails exactly where a plan is being judged. It
# had no test at all, which is plausibly why nothing caught it.
#
# Usage: bash tests/plan-summary.test.sh

set -uo pipefail

export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"
# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
CMD="$REPO/bin/priest-plan-summary"
pass=0; fail=0

ok()   { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad()  { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }
check(){ if [ "$2" = "$3" ]; then ok "$1 ($3)"; else bad "$1 — want '$3', got '$2'"; fi; }

command -v jq >/dev/null 2>&1 || { echo "SKIP: jq not installed"; exit 77; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

# --- a plan with no tasks: the reported crash -----------------------------
printf '## Tasks\n\n## Notes\nnothing yet\n' > "$TMP/empty.md"
out="$("$CMD" "$TMP/empty.md" 2>&1)"; rc=$?
check "an empty Tasks section exits 0" "$rc" "0"
case "$out" in
  *"syntax error in expression"*) bad "the multi-line task count is back: $out" ;;
  *) ok "no arithmetic error on an empty Tasks section" ;;
esac
check "and reports no task line" "$(printf '%s\n' "$out" | grep -c ' tasks$')" "0"

j="$("$CMD" "$TMP/empty.md" --json 2>/dev/null)"
check "--json is valid JSON with zero tasks" "$(printf '%s' "$j" | jq -r '.scope.tasks')" "0"

# --- a populated plan -----------------------------------------------------
cat > "$TMP/full.md" <<'PLAN'
## Estimate
STANDARD (D=1, R=2), 50-60 min, ~8k output tokens

## Tasks
- [ ] first
- [ ] second

## Architecture
- one decision

## Notes
the key learning
PLAN

out="$("$CMD" "$TMP/full.md" 2>&1)"; rc=$?
check "a populated plan exits 0" "$rc" "0"
case "$out" in *"2 tasks"*) ok "counts the tasks" ;; *) bad "task count missing: $out" ;; esac
case "$out" in *STANDARD*) ok "reports the tier" ;; *) bad "tier missing: $out" ;; esac
case "$out" in *"50-60 min"*) ok "reports the time estimate" ;; *) bad "time missing: $out" ;; esac
case "$out" in *"one decision"*) ok "reports the architecture highlights" ;; *) bad "highlights missing: $out" ;; esac

j="$("$CMD" "$TMP/full.md" --json 2>/dev/null)"
check "--json parses" "$(printf '%s' "$j" | jq -e . >/dev/null 2>&1 && echo yes)" "yes"
check "--json carries the tier"  "$(printf '%s' "$j" | jq -r '.tier')"        "STANDARD"
check "--json carries the count" "$(printf '%s' "$j" | jq -r '.scope.tasks')" "2"

# --- the two argument paths ------------------------------------------------
# --help must not be mistaken for a plan path. It used to be, which is why this
# command was one of three in bin/ that answered --help with an error.
out="$("$CMD" --help 2>&1)"; rc=$?
check "--help exits 0" "$rc" "0"
case "$out" in *"priest-plan-summary"*) ok "--help names the command" ;; *) bad "--help output unhelpful: $out" ;; esac
case "$out" in *"not found at --help"*) bad "--help is still read as a plan path" ;; *) ok "--help is not read as a plan path" ;; esac

out="$("$CMD" "$TMP/does-not-exist.md" 2>&1)"; rc=$?
check "a missing plan exits 1" "$rc" "1"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
