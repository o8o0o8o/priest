#!/usr/bin/env bash
# contract-repin.test.sh — `priest-contract-drift --repin` may fix a stale pin, and
# may NEVER fix anything else.
#
# WHY THIS SUITE EXISTS. The pin records a plugin version and commit, so it goes
# stale on every plugin release, by construction. Two releases in one afternoon is
# enough to make the drift check read as noise — and a check that reads as noise is
# waved through, taking any real drift with it. `--repin` removes the chore so the
# check keeps its signal. That trade is only safe while the refusal holds, so the
# refusal is what this suite spends its assertions on.
#
# THE ASYMMETRY THAT MATTERS. A false refusal costs one manual edit. A false repin
# records "verified against <version>" for a contract nobody re-read, and every
# later check passes green against it — the exact laundering the drift check exists
# to prevent, made permanent and invisible. So every ambiguous case must refuse.

set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$HERE/.."
DRIFT="$ROOT/bin/priest-contract-drift"
pass=0; fail=0

expect() { # name want got
  if [ "$2" = "$3" ]; then printf 'ok   %s (%s)\n' "$1" "$3"; pass=$((pass+1))
  else printf 'FAIL %s\n  want %s\n  got  %s\n' "$1" "$2" "$3"; fail=$((fail+1)); fi
}

SRC="${PRIEST_TEST_PLUGIN:-$ROOT/../auto-task-plugin}"
if [ ! -d "$SRC/.claude-plugin" ]; then
  printf 'SKIP contract-repin: no auto-task-plugin checkout at %s\n' "$SRC"
  printf '\n0 passed, 0 failed (skipped)\n'; exit 0
fi

WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT

# An isolated copy of priest, so a repin under test can never touch the real pins.
# This is not tidiness: an earlier draft of this suite ran against the live checkout
# and silently rewrote lib/priest-lib.sh while "testing" the refusal path.
copy_priest() {
  rm -rf "$WORK/priest"; mkdir -p "$WORK/priest"
  cp -R "$ROOT/bin" "$ROOT/lib" "$ROOT/docs" "$WORK/priest/" 2>/dev/null
}
pins() { printf '%s|%s' \
  "$(sed -n 's/^PRIEST_PINNED_PLUGIN_VERSION="\(.*\)"/\1/p' "$WORK/priest/lib/priest-lib.sh")" \
  "$(sed -n 's/^PRIEST_PINNED_PLUGIN_COMMIT="\(.*\)"/\1/p' "$WORK/priest/lib/priest-lib.sh")"; }
con_pins() { printf '%s|%s' \
  "$(sed -n 's#^| Plugin version | `\([^`]*\)`.*#\1#p' "$WORK/priest/docs/CONTRACT.md")" \
  "$(sed -n 's#^| Commit | `\([^`]*\)` |#\1#p' "$WORK/priest/docs/CONTRACT.md")"; }
set_pin() { # version commit
  sed -i.bak -e "s/^PRIEST_PINNED_PLUGIN_VERSION=\".*\"/PRIEST_PINNED_PLUGIN_VERSION=\"$1\"/" \
             -e "s/^PRIEST_PINNED_PLUGIN_COMMIT=\".*\"/PRIEST_PINNED_PLUGIN_COMMIT=\"$2\"/" \
             "$WORK/priest/lib/priest-lib.sh"
  sed -i.bak -e "s#^| Plugin version | \`.*\` (\`.claude-plugin/plugin.json\`) |#| Plugin version | \`$1\` (\`.claude-plugin/plugin.json\`) |#" \
             -e "s#^| Commit | \`.*\` |#| Commit | \`$2\` |#" \
             "$WORK/priest/docs/CONTRACT.md"
  rm -f "$WORK/priest"/lib/*.bak "$WORK/priest"/docs/*.bak
}
run() { PRIEST_PLUGIN_ROOT="$1" bash "$WORK/priest/bin/priest-contract-drift" "${@:2}" >"$WORK/out" 2>&1; printf '%s' "$?"; }

PLUG="$WORK/plugin"; cp -R "$SRC" "$PLUG"
REAL_V="$(jq -r '.version' "$PLUG/.claude-plugin/plugin.json")"
REAL_C="$(git -C "$PLUG" rev-parse --short HEAD 2>/dev/null || printf 'unknown')"

echo "== a stale pin with every field intact: repin is the correct answer =="
copy_priest; set_pin "0.0.1" "deadbee"
expect "plain check reports drift"            "3" "$(run "$PLUG")"
expect "repin succeeds"                       "0" "$(run "$PLUG" --repin)"
expect "lib pin now matches the plugin"       "$REAL_V|$REAL_C" "$(pins)"
expect "CONTRACT.md pin matches too"          "$REAL_V|$REAL_C" "$(con_pins)"
expect "and the check is now clean"           "0" "$(run "$PLUG")"

echo
echo "== a MOVED FIELD: repin must refuse, and must change nothing =="
# The mutation must not merely rename to a superstring: `expected_next_action_X`
# still CONTAINS the token, so a substring check keeps passing. An earlier draft of
# this test made exactly that mistake and reported a passing refusal that never ran.
copy_priest; set_pin "0.0.1" "deadbee"
BEFORE_LIB="$(pins)"; BEFORE_CON="$(con_pins)"
perl -0pi -e 's/expected_next_action/ENA_RENAMED/g' "$PLUG/skills/auto-task/SKILL.md"
expect "repin REFUSES when a read field moved"   "3" "$(run "$PLUG" --repin)"
expect "  ...and says so"                        "1" "$(grep -c 'REFUSING TO REPIN' "$WORK/out")"
expect "  ...naming the drifted field"           "1" "$(grep -c 'DRIFT expected_next_action' "$WORK/out")"
expect "  ...leaving lib/priest-lib.sh alone"    "$BEFORE_LIB" "$(pins)"
expect "  ...leaving docs/CONTRACT.md alone"     "$BEFORE_CON" "$(con_pins)"
# The control that proves the refusal was caused by the FIELD, not by the stale pin:
# restore the field and the identical stale pin now repins.
cp -R "$SRC/skills" "$PLUG/" 2>/dev/null
expect "control: same stale pin repins once the field is back" "0" "$(run "$PLUG" --repin)"

echo
echo "== an already-current pin is a no-op, not a rewrite =="
# `--repin` on an in-sync repo takes the ordinary in-sync exit, before the repin block
# is reached. Asserted explicitly because the first draft of this suite expected a
# dedicated "nothing to repin" message, which exposed that branch as unreachable: an
# in-sync run exits 0 earlier, so pin_drift==0 could never hold there. The dead guard
# was removed rather than made reachable; this asserts the behaviour that replaced it.
copy_priest; set_pin "$REAL_V" "$REAL_C"
expect "repin is a no-op"                     "0" "$(run "$PLUG" --repin)"
expect "  ...taking the ordinary in-sync exit" "1" "$(grep -c 'in sync' "$WORK/out")"
expect "  ...claiming no repin happened"      "0" "$(grep -c 'REPINNED' "$WORK/out")"
expect "  ...pins untouched"                  "$REAL_V|$REAL_C" "$(pins)"

echo
echo "== --repin is opt-in: the plain check never writes =="
copy_priest; set_pin "0.0.1" "deadbee"
B="$(pins)"
expect "plain check drifts"                   "3" "$(run "$PLUG")"
expect "  ...and rewrote NOTHING"             "$B" "$(pins)"
# priest ships no hooks (GOALS L8): a repin that fired without being asked would be a
# trigger by another name, and would destroy the signal that says "re-read the contract".
expect "  ...and never claims to have repinned" "0" "$(grep -c 'REPINNED' "$WORK/out")"

echo
echo "== --scan: a malformed row gates a LIVE run, and only reports a finished one =="
# WHY THIS SPLIT EXISTS. A finished run's STATE.json lives in its worktree forever, so
# one malformed legacy row made --scan exit 3 on EVERY future /priest in that clone --
# not repinnable (the pin was fine), not fixable without editing another run's state
# (which the invariants forbid). A gate nobody can clear is one everybody waves
# through, and the live-run case gets waved through with it. So the exit code splits
# on run state while the REPORT stays complete either way.
copy_priest; set_pin "$REAL_V" "$REAL_C"
mkscan() { # $1 = phase
  rm -rf "$WORK/scan"; mkdir -p "$WORK/scan/.auto-task/feat/x"
  printf '{"phase":"%s","approved":true,"gates":{"gate_b":{"passes":[{"scope":"full","self_inflicted":false,"findings":{"required":1}}]}}}' \
    "$1" > "$WORK/scan/.auto-task/feat/x/STATE.json"
}
mkscan gate-b
expect "a malformed row in an UNFINISHED run drifts"  "3" "$(run "$PLUG" --scan "$WORK/scan")"
expect "  ...and names it as still-classifiable"      "1" "$(grep -c 'UNFINISHED runs lack n/reopened' "$WORK/out")"
mkscan done
expect "the SAME row in a finished run does not gate" "0" "$(run "$PLUG" --scan "$WORK/scan")"
expect "  ...but is still reported in full"           "1" "$(grep -c 'only in runs at phase=done' "$WORK/out")"
expect "  ...and is not silently downgraded to ok"    "0" "$(grep -c 'entries all carry the CONTRACT' "$WORK/out")"
# A well-formed row must still read ok, or the check has stopped distinguishing anything.
rm -rf "$WORK/scan"; mkdir -p "$WORK/scan/.auto-task/feat/x"
printf '{"phase":"done","approved":true,"gates":{"gate_b":{"passes":[{"n":1,"reopened":0,"scope":"full","self_inflicted":false}]}}}' \
  > "$WORK/scan/.auto-task/feat/x/STATE.json"
wf_rc="$(run "$PLUG" --scan "$WORK/scan")"   # `run` prints the exit code; capture it first
expect "a well-formed row does not drift"             "0" "$wf_rc"
expect "  ...and reads ok"                            "1" "$(grep -c 'entries all carry the CONTRACT' "$WORK/out")"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
