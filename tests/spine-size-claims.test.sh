#!/usr/bin/env bash
# spine-size-claims.test.sh — the spine's byte size, as claimed by docs/LESSONS.md.
#
# WHY THIS SUITE EXISTS, and why it is in priest's suite rather than the plugin's.
# The plugin already asserts its own cap: `plugins/crusher/tests/enforcement-spine.test.sh`
# checks `SKILL.md` against 122,880 B and pins the figure quoted in the plugin's README
# and CHANGELOG. That assertion was RED FOR NINE COMMITS — the spine went 2,466 B over
# and nobody heard, because `tests/run-all.sh:41` globs only this directory and nothing
# executes the plugin's suite. Wiring that suite in is a separate task; this file closes
# the specific hole that let one more copy of the number rot in the meantime.
#
# `docs/LESSONS.md` carries its own copy of the figure, in a TRIGGER block that tells the
# next author to check `wc -c` before planning where text goes. That advice is worthless
# when the number in it is stale — it was 122,842 while the file was 125,346, so a reader
# following it would have computed 38 B of headroom against a spine already over the cap.
# The lesson is priest's file, so its guard is priest's test.
#
# WHAT THIS FILE DOES NOT DO. It does not assert the cap. Whether the spine is under
# 122,880 B is the plugin's own claim about its own contract, asserted where that contract
# lives; duplicating it here would put a second copy of a threshold in a file nothing binds
# to the plugin. This file asserts only that the number LESSONS.md states is the number the
# file actually is.
#
# Usage: bash tests/spine-size-claims.test.sh

set -uo pipefail

export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
LESSONS="$REPO/docs/LESSONS.md"
SPINE="$REPO/plugins/crusher/skills/crusher/SKILL.md"

pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

for f in "$LESSONS" "$SPINE"; do
  [ -f "$f" ] || { bad "missing file: $f"; printf '\n%d passed, %d failed\n' "$pass" "$fail"; exit 1; }
done

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

# The extraction, defined once so the assertion and its negative control cannot drift
# apart. It reads the figure out of the TRIGGER block's "currently N" clause, strips the
# thousands separators, and prints nothing when the clause is not found.
claimed_size() { # <lessons-file>
  grep -oE 'currently [0-9,]+ with' "$1" | head -1 | sed 's/currently //; s/ with//' | tr -d ','
}

# --- self-check: the extraction must find something ------------------------
# A drift test whose extraction has stopped matching compares empty against empty and
# reports agreement it never checked. Assert non-empty BEFORE comparing, following
# tests/flow-drift.test.sh and tests/void-floor.test.sh.
CLAIMED="$(claimed_size "$LESSONS")"
if [ -n "$CLAIMED" ]; then
  ok "self-check: the figure was found in docs/LESSONS.md ($CLAIMED)"
else
  bad "self-check: no 'currently N with' clause in docs/LESSONS.md — every check below would be vacuous"
  printf '\n%d passed, %d failed\n' "$pass" "$fail"; exit 1
fi

# --- the claim ------------------------------------------------------------
ACTUAL="$(wc -c < "$SPINE" | tr -d ' ')"
if [ "$CLAIMED" = "$ACTUAL" ]; then
  ok "docs/LESSONS.md's spine figure matches the file ($ACTUAL B)"
else
  bad "docs/LESSONS.md says $CLAIMED B; plugins/crusher/skills/crusher/SKILL.md is $ACTUAL B"
fi

# --- the negative control --------------------------------------------------
# The whole point of this file is that the figure cannot rot unnoticed, so prove the
# check bites rather than passing vacuously. Rewrite the figure in a COPY and assert the
# same extraction now disagrees with the same live measurement. Nothing under version
# control is touched.
CTRL="$TMP/LESSONS.md"
cp "$LESSONS" "$CTRL"
sed -i '' 's/currently [0-9,]* with/currently 999999 with/' "$CTRL" 2>/dev/null \
  || sed -i 's/currently [0-9,]* with/currently 999999 with/' "$CTRL"
CTRL_CLAIMED="$(claimed_size "$CTRL")"
if [ "$CTRL_CLAIMED" = "999999" ]; then
  ok "control: the figure was rewritten in a scratch copy"
else
  bad "control: the rewrite did not take (extraction returned '$CTRL_CLAIMED') — the check below proves nothing"
fi
if [ "$CTRL_CLAIMED" != "$ACTUAL" ]; then
  ok "control: an edited figure is reported as a mismatch — the check bites"
else
  bad "control: an edited figure still compared equal — this test cannot detect rot"
fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
