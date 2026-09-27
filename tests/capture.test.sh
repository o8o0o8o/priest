#!/usr/bin/env bash
# capture.test.sh — bin/priest-capture, driven by the commands skills/priest/SKILL.md
# §2d names rather than by commands written here. The two lines are lifted out of
# the skill, their placeholders filled, and run against a scratch store: if the
# skill's spelling drifts from the command, this fails, which is the point.
#
# What it holds: the would-be answer is parked before the escalation and the
# human's answer joins it into exactly ONE row with the documented keys; the
# store lives outside the clone; a re-surfaced ask keeps the first answer; an
# answer with nothing open records nothing and exits 3; §2d-§2f agree that the
# would-be decision is logged before escalating; priest-inquest reads the store
# by default and reports an unanswered capture.
set -uo pipefail

export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
SKILL="$REPO/skills/priest/SKILL.md"
pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export CLAUDE_CONFIG_DIR="$T/cfg"
mkdir -p "$CLAUDE_CONFIG_DIR"
STORE="$CLAUDE_CONFIG_DIR/priest/decisions.jsonl"
PENDING="$CLAUDE_CONFIG_DIR/priest/capture-pending"
PATH="$REPO/bin:$PATH"

# --- lift the two commands out of the skill ---------------------------------
section="$(sed -n '/^### 2d\./,/^### 2f-bis/p' "$SKILL")"
# Each command is a line plus the quoted heredoc that carries the answer.
lift() { printf '%s\n' "$section" | awk -v p="^priest-capture $1 " '$0 ~ p {on=1} on {print} on && /^PRIEST_ANSWER$/ {exit}'; }
wb_line="$(lift would-be)"
hu_line="$(lift human)"
[ -n "$wb_line" ] && [ -n "$hu_line" ] && ok "§2d names both priest-capture commands" \
  || { bad "§2d does not name both priest-capture commands"; printf '%d passed, %d failed\n' "$pass" "$fail"; exit 1; }

# Answers are multi-word on purpose: a verdict that names a reservation is the
# common case, and the template must quote it or the call silently records nothing.
# Filled by bash substitution, not sed, so the answer is inserted literally.
fill() { # <block> <would-be|human answer>
  local b="$1"
  b="${b//<branch>/feat/demo}"; b="${b//<surface>/plan-approval-exception}"
  b="${b//<earnable|floor>/earnable}"
  b="${b//<would-be answer>/$2}"; b="${b//<human answer>/$2}"
  printf '%s\n' "$b"
}

eval "$(fill "$wb_line" "approve with one reservation")"
[ ! -s "$STORE" ] && [ "$(find "$PENDING" -name "*.json" 2>/dev/null | grep -c .)" -eq 1 ] \
  && ok "would-be parks one pending record and writes no row" \
  || bad "would-be did not park exactly one pending record before the answer"

eval "$(fill "$wb_line" reject)"
jq -e '.would_be == "approve with one reservation"' "$PENDING"/*.json >/dev/null 2>&1 \
  && ok "a re-surfaced ask keeps the first would-be answer" \
  || bad "a re-surfaced ask overwrote the first would-be answer"

eval "$(fill "$hu_line" "reject, split it first")"
if [ -f "$STORE" ] && [ "$(grep -c . "$STORE")" -eq 1 ]; then
  ok "the human's answer appends exactly one row"
else
  bad "expected exactly one row in $STORE"
fi
jq -e 'keys == (["at","class","human","run","surface","would_be","would_be_at"]) and
       .run == "feat/demo" and .surface == "plan-approval-exception" and
       .class == "earnable" and .would_be == "approve with one reservation" and .human == "reject, split it first"' \
  "$STORE" >/dev/null 2>&1 \
  && ok "the row carries run, surface, class, would-be, human and timestamps" \
  || bad "the row is missing a field or carries the wrong value: $(cat "$STORE" 2>/dev/null)"
[ -z "$(ls -A "$PENDING" 2>/dev/null)" ] && ok "answering clears the pending record" \
  || bad "the pending record survived its answer"

priest-capture human --run feat/demo --surface plan-approval-exception --answer x >/dev/null 2>&1; rc=$?
[ "$rc" -eq 3 ] && [ "$(grep -c . "$STORE")" -eq 1 ] \
  && ok "an answer with nothing open exits 3 and records nothing" \
  || bad "an answer with nothing open returned $rc or wrote a row"

top="$(git -C "$REPO" rev-parse --show-toplevel)"
real_store="$(CLAUDE_CONFIG_DIR="" HOME="$T/home" bash -c ". '$REPO/lib/priest-lib.sh'; priest_store_root")/decisions.jsonl"
case "$real_store" in
  "$top"/*) bad "the default store $real_store is inside the clone" ;;
  *) ok "the default store is outside the clone ($real_store)" ;;
esac

# --- an answer carrying shell metacharacters is stored byte-for-byte ----------
nasty='say "yes" for $HOME, `id` and $(touch '"$T"'/pwned) too'
NASTY_CFG="$T/nasty-cfg"; mkdir -p "$NASTY_CFG"   # its own store, so later counts are untouched
( export CLAUDE_CONFIG_DIR="$NASTY_CFG"
  eval "$(fill "$wb_line" "$nasty")"; eval "$(fill "$hu_line" "$nasty")" )
got_wb="$(jq -r '.would_be' "$NASTY_CFG/priest/decisions.jsonl" 2>/dev/null)"
got_hu="$(jq -r '.human' "$NASTY_CFG/priest/decisions.jsonl" 2>/dev/null)"
[ "$got_wb" = "$nasty" ] && [ "$got_hu" = "$nasty" ] && [ ! -e "$T/pwned" ] \
  && ok "an answer with \" \$ backtick and \$(...) is stored byte-for-byte, unexpanded" \
  || bad "metacharacter answer mangled: would_be=[$got_wb] human=[$got_hu]"

# --- §2d-§2f agree -----------------------------------------------------------
printf '%s\n' "$section" | grep -qE 'There is no would-be-decision log|LOGGING STEP IS GONE|That store is retired' \
  && bad "§2d-§2f still say the would-be log is gone" \
  || ok "§2d-§2f no longer say the would-be log is gone"
e_part="$(sed -n '/^### 2e\./,/^### 2f\./p' "$SKILL")"
f_part="$(sed -n '/^### 2f\./,/^### 2f-bis/p' "$SKILL")"
printf '%s' "$e_part" | grep -q 'priest-capture would-be' \
  && printf '%s' "$f_part" | grep -q 'priest-capture would-be' \
  && printf '%s' "$f_part" | grep -q 'log the would-be decision before escalating' \
  && ok "§2e and §2f both log the would-be decision before escalating" \
  || bad "§2e and §2f do not agree on logging before escalating"

# --- priest-inquest reads the restored store by default -----------------------
clone="$T/clone"
mkdir -p "$clone/.priest/priest-crusher/feat/demo"
printf '%s\n' '{"branch":"feat/demo","phase":"done","expected_next_action":null}' \
  > "$clone/.priest/priest-crusher/feat/demo/STATE.json"
priest-capture would-be --run feat/demo --surface merge-gate --class floor --answer ack >/dev/null
out="$(cd "$clone" && priest-inquest --all --verbose 2>&1)"; rc=$?
printf '%s' "$out" | grep -q 'Decision rows found (1 rows)' && [ "$rc" -eq 0 ] \
  && ok "priest-inquest --all reads the restored store with no --corpus" \
  || bad "priest-inquest did not read the restored store (rc=$rc): $out"
printf '%s' "$out" | grep -q 'Unanswered captured escalations' \
  && ok "priest-inquest reports an unanswered capture" \
  || bad "priest-inquest did not report the open capture"

# a fresh store holding only a pending would-be (no decisions.jsonl yet) is
# still reported, and a missing decisions.jsonl is not fatal.
fresh="$T/fresh"; mkdir -p "$fresh"
( export CLAUDE_CONFIG_DIR="$fresh"
  priest-capture would-be --run feat/demo --surface merge-gate --class floor --answer ack >/dev/null )
fout="$(cd "$clone" && CLAUDE_CONFIG_DIR="$fresh" priest-inquest --all --verbose 2>&1)"; frc=$?
[ ! -e "$fresh/priest/decisions.jsonl" ] && [ "$frc" -eq 0 ] \
  && printf '%s' "$fout" | grep -q 'Unanswered captured escalations' \
  && ok "a fresh store with only a pending would-be is reported, not fatal" \
  || bad "fresh store with only a pending would-be (rc=$frc): $fout"

# a run with nothing open must not trip priest's ERR trap: a count that exits
# non-zero under pipefail filed a false defect row on every normal run.
priest-capture human --run feat/demo --surface merge-gate --answer ack >/dev/null
( cd "$clone" && PRIEST_ERROR_LOG="$T/err.jsonl" priest-inquest --all >/dev/null 2>&1 )
[ ! -s "$T/err.jsonl" ] && ok "inquest over a run with nothing open writes no error row" \
  || bad "inquest wrote an error row: $(cat "$T/err.jsonl")"

# two run+surface pairs that differ only in where a '--' falls get two records
priest-capture would-be --run a--b --surface c --class earnable --answer x >/dev/null
priest-capture would-be --run a --surface b--c --class earnable --answer y >/dev/null
[ "$(find "$PENDING" -name '*.json' | grep -c .)" -eq 2 ] \
  && ok "distinct run+surface pairs never share a pending key" \
  || bad "two distinct run+surface pairs collided on one pending key"

printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
