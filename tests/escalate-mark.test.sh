#!/usr/bin/env bash
# escalate-mark.test.sh — the escalate marks /priest writes in §2d of its skill.
#
# What it holds: §2d carries a start mark for every escalation and an end mark for
# the human's answer, both keyed on the dispatch-id placeholder and both
# fail-open; the lines, lifted out of the skill and run as written, land two rows
# `priest-metrics --validate` accepts and `priest-metrics report` pairs into one
# escalate span that does not become the run's start; a lifted line stays silent
# and exits 0 when the store cannot be written; and this test's own lift fails
# when the start mark leaves §2d.
#
# The lines are LIFTED rather than restated, so the skill is what gets run. A copy
# of the command in this file would pass while the skill drifted.
#
# Usage: bash tests/escalate-mark.test.sh
set -uo pipefail

export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG
# The store is chosen through CLAUDE_CONFIG_DIR below. An inherited
# PRIEST_METRICS_LOG outranks it and would send these rows to the real store.
unset PRIEST_METRICS_LOG

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
SKILL="${ESCALATE_MARK_SKILL:-$REPO/skills/priest/SKILL.md}"
pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }
tally() {
  printf '\n%d passed, %d failed\n' "$pass" "$fail"
  [ "$fail" -eq 0 ]
}

# --- 1. lift §2d --------------------------------------------------------------
SECTION="$(awk '/^### 2d\. /{f=1;next} /^### /{f=0} f' "$SKILL")"
[ -n "$SECTION" ] && ok "§2d lifted from the skill" || bad "§2d not found in $SKILL"

# --- 2. lift the two mark lines from §2d's fenced blocks ----------------------
FENCED="$(printf '%s\n' "$SECTION" | awk '/^```/{f=!f;next} f')"
START_LINE="$(printf '%s\n' "$FENCED" | grep -F 'priest-metrics mark' | grep -F -- '--step escalate --edge start' | head -1)"
END_LINE="$(printf '%s\n' "$FENCED" | grep -F 'priest-metrics mark' | grep -F -- '--step escalate --edge end' | head -1)"
[ -n "$START_LINE" ] && ok "§2d carries the escalate start mark" \
  || bad "escalate start mark missing from §2d, the escalate route"
[ -n "$END_LINE" ] && ok "§2d carries the escalate end mark" \
  || bad "escalate end mark missing from §2d, the escalate route"

# The mutation check below re-runs only this far, against a mutated copy.
if [ -n "${ESCALATE_MARK_LIFT_ONLY:-}" ]; then tally; exit $?; fi
if [ -z "$START_LINE" ] || [ -z "$END_LINE" ]; then tally; exit 1; fi

# --- 3. the shape of each line ------------------------------------------------
for pair in "start:$START_LINE" "end:$END_LINE"; do
  edge="${pair%%:*}"; line="${pair#*:}"
  case "$line" in *'--run <id>'*) ok "$edge mark is keyed on the dispatch-id placeholder" ;;
                  *) bad "$edge mark is not keyed on --run <id>: $line" ;; esac
  case "$line" in *'>/dev/null 2>&1'*) ok "$edge mark discards its output" ;;
                  *) bad "$edge mark does not discard its output: $line" ;; esac
  case "$line" in *'|| true'*) ok "$edge mark cannot fail the step it is written in" ;;
                  *) bad "$edge mark is not fail-open (no || true): $line" ;; esac
  case "$line" in *'$id'*) bad "$edge mark uses a remembered \$id, empty by the turn the answer arrives: $line" ;;
                  *) ok "$edge mark uses no remembered \$id" ;; esac
done

# --- 4. the prose around them -------------------------------------------------
printf '%s\n' "$SECTION" | grep -q 'never blocks' \
  && ok "§2d states that a mark never blocks the escalation" \
  || bad "§2d does not state the fail-open rule (no 'never blocks')"
# The paragraph between the start block's closing fence and the end block's
# opening fence is the one that says where the end mark goes.
BETWEEN="$(printf '%s\n' "$SECTION" | awk -v s="$START_LINE" -v e="$END_LINE" '
  $0 == s { seen = 1; next }
  seen && /^```/ && !open { open = 1; next }
  $0 == e { exit }
  open { print }')"
for word in answer first 2f; do
  printf '%s\n' "$BETWEEN" | grep -q -- "$word" \
    && ok "the end mark's instruction names '$word'" \
    || bad "the end mark's instruction does not name '$word'"
done

# --- 5. run the lifted lines against a scratch store ---------------------------
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export CLAUDE_CONFIG_DIR="$T/cfg"
mkdir -p "$CLAUDE_CONFIG_DIR"
STORE="$CLAUDE_CONFIG_DIR/priest/metrics.jsonl"
run_lifted() { # <line> -> rc; output in $T/out
  local cmd="${1//<id>/d-test}"
  PATH="$REPO/bin:$PATH" bash -c "$cmd" >"$T/out" 2>&1
}

run_lifted "$START_LINE"; rc=$?
[ "$rc" -eq 0 ] && [ ! -s "$T/out" ] && ok "the lifted start line exits 0 and prints nothing" \
  || bad "the lifted start line: rc=$rc output=$(cat "$T/out")"
sleep 1
run_lifted "$END_LINE"; rc=$?
[ "$rc" -eq 0 ] && [ ! -s "$T/out" ] && ok "the lifted end line exits 0 and prints nothing" \
  || bad "the lifted end line: rc=$rc output=$(cat "$T/out")"

rows="$( [ -f "$STORE" ] && grep -c . "$STORE" || echo 0)"
[ "$rows" -eq 2 ] && ok "the store holds exactly two rows" || bad "expected 2 rows, got $rows"
got="$(jq -r '[.run_id, .step, .edge] | join(" ")' "$STORE" 2>/dev/null | tr '\n' '|')"
[ "$got" = "d-test escalate start|d-test escalate end|" ] \
  && ok "rows are d-test escalate start, then end" || bad "rows read: $got"

# --- 6. the schema accepts them -----------------------------------------------
"$REPO/bin/priest-metrics" --validate "$STORE" >"$T/out" 2>&1 \
  && ok "priest-metrics --validate accepts the rows" \
  || bad "priest-metrics --validate refused the rows: $(cat "$T/out")"

# --- 7. the report pairs them -------------------------------------------------
REPORT="$("$REPO/bin/priest-metrics" report --run d-test --no-tokens --json 2>"$T/out")"
[ "$(printf '%s' "$REPORT" | jq '.[0].escalations')" = 1 ] \
  && ok "report counts one escalation" || bad "escalations: $(printf '%s' "$REPORT" | jq -c '.[0].escalations')"
[ "$(printf '%s' "$REPORT" | jq '[.[0].spans[] | select(.step == "escalate" and .seconds != null)] | length')" = 1 ] \
  && ok "report pairs them into one escalate span with a duration" \
  || bad "escalate spans: $(printf '%s' "$REPORT" | jq -c '.[0].spans')"
[ "$(printf '%s' "$REPORT" | jq -c '.[0].unpaired')" = "[]" ] \
  && ok "report leaves nothing unpaired" || bad "unpaired: $(printf '%s' "$REPORT" | jq -c '.[0].unpaired')"

# --- 7b. an escalation does not become the run's start --------------------------
# A dispatch with priest-lurker and priest-ripper off writes no mark before
# Phase 2, so its first escalation would otherwise be read as when the task began.
m() { "$REPO/bin/priest-metrics" mark --run d-bare "$@" >/dev/null; }
m --step escalate --edge start --at 2026-01-01T11:00:00Z
m --step escalate --edge end   --at 2026-01-01T11:50:00Z
m --step gleaner  --edge end   --at 2026-01-01T12:00:00Z
m --handover                   --at 2026-01-01T12:00:00Z
got="$("$REPO/bin/priest-metrics" report --run d-bare --no-tokens --json | jq '.[0].seconds_to_handover')"
[ "$got" = 0 ] && ok "an escalate start is not taken as the run's first mark" \
  || bad "time to handover counted from the first escalation: $got s (want 0)"

# --- 8. fail-open against a store that cannot be written -----------------------
export CLAUDE_CONFIG_DIR="$T/cfg-broken"
mkdir -p "$CLAUDE_CONFIG_DIR"
: > "$CLAUDE_CONFIG_DIR/priest"   # a file where the store's directory must go
# First prove the setup bites: the same mark without the suffix must fail here,
# or the suffix is being credited for a store that was writable all along.
PATH="$REPO/bin:$PATH" priest-metrics mark --run d-test --step escalate --edge start >/dev/null 2>&1; rc=$?
[ "$rc" -ne 0 ] && ok "a bare mark fails against the unwritable store (rc=$rc)" \
  || bad "a bare mark succeeded against the store meant to be unwritable — the check below proves nothing"
run_lifted "$START_LINE"; rc=$?
[ "$rc" -eq 0 ] && [ ! -s "$T/out" ] && ok "the lifted start line still exits 0 and prints nothing" \
  || bad "the lifted start line against an unwritable store: rc=$rc output=$(cat "$T/out")"
[ -f "$CLAUDE_CONFIG_DIR/priest" ] && [ ! -s "$CLAUDE_CONFIG_DIR/priest" ] \
  && ok "no store was written under the unwritable path" \
  || bad "the unwritable path changed: $(ls -la "$CLAUDE_CONFIG_DIR")"

# --- 9. the lift fails when the start mark leaves §2d ---------------------------
mutant() { # <copy> -> 0 when the lift reports the start mark missing
  ESCALATE_MARK_SKILL="$1" ESCALATE_MARK_LIFT_ONLY=1 bash "$HERE/escalate-mark.test.sh" >"$T/mutant" 2>&1 \
    && return 1
  grep -q '^FAIL escalate start mark missing from §2d' "$T/mutant"
}
awk -v s="$START_LINE" '$0 != s' "$SKILL" > "$T/deleted.md"
awk -v s="$START_LINE" '$0 != s { print } /^### 2e\. /{ print "```bash"; print s; print "```" }' "$SKILL" > "$T/moved.md"
mutant "$T/deleted.md" && ok "the lift reports the start mark missing when it is deleted from §2d" \
  || bad "the lift did not notice the start mark deleted: $(cat "$T/mutant")"
grep -qxF -- "$START_LINE" "$T/moved.md" && mutant "$T/moved.md" \
  && ok "the lift reports the start mark missing when it is moved into §2e" \
  || bad "the lift did not notice the start mark moved into §2e: $(cat "$T/mutant")"

tally
