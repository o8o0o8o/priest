#!/usr/bin/env bash
# debug-store.test.sh — the `debug` setting and the store it fills.
#
# WHAT THIS HOLDS. `debug` is the one setting that makes priest write MORE than it
# otherwise would: with it on, every piece of context priest hands between phases
# lands as a timestamped file beside the dispatch record. That store is as
# identified as a priest-lurker bundle — it holds the verbatim task, the handover, the
# judge and reviewer briefs — so the claims worth pinning are about containment,
# not about content:
#
#   1. off is silent. The default writes nothing, creates nothing, prints nothing,
#      and exits 0 — a run that never turned it on must be byte-identical to one
#      that predates the setting.
#   2. on writes WHERE it says: under dispatch_store/<id>/debug/, with the UTC stamp
#      in the name, never overwriting an earlier capture.
#   3. the store never leaves the machine: priest-send has no debug path (a grep
#      ratchet, the shape tests/attach.test.sh already uses for the record), and
#      the store's root is ignored by version control.
#   4. --show names the directory when it exists, and says nothing when it does not.
#   5. skills/priest/SKILL.md carries every capture point — grep-shaped, the same
#      limit tests/one-prompt.test.sh states: a prose obligation is asserted in prose.
#
# Counts are printed, never asserted (R7/R8).
#
# Usage: bash tests/debug-store.test.sh
set -uo pipefail

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
BIN="$REPO/bin"
SKILL="$REPO/skills/priest/SKILL.md"

command -v jq >/dev/null 2>&1 || { echo "SKIP: jq not installed"; exit 77; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
# The protocol as ONE text: SKILL.md plus the references it sends the reader to.
# This file asserts what the protocol says, not which file says it — see
# tests/lib/priest-spec.sh.
. "$REPO/tests/lib/priest-spec.sh"
SKILL="$TMP/priest-spec.md"; priest_spec "$REPO" > "$SKILL"
export PRIEST_CONFIG=/dev/null
export PRIEST_ERROR_LOG="$TMP/errors.jsonl"
export PRIEST_LOG="$TMP/decisions.jsonl"

pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }
check(){ if [ "$2" = "$3" ]; then ok "$1 ($3)"; else bad "$1 — want '$3', got '$2'"; fi; }

CLONE="$TMP/clone"; mkdir -p "$CLONE/.priest/dispatch"
D() { "$BIN/priest-dispatch" --repo "$CLONE" "$@"; }

ID="$(D --open "debug store test task" | sed 's#.*/##')"
DIR="$CLONE/.priest/dispatch/$ID"
check "self-check: a dispatch was opened" "$([ -f "$DIR/dispatch.json" ] && echo yes)" "yes"

# --- 1. the default is silent ------------------------------------------------
out="$(printf 'captured\n' | PRIEST_DEBUG=off D --debug-write "$ID" --name preflight 2>&1)"; rc=$?
check "debug=off: exit 0" "$rc" "0"
check "debug=off: prints nothing" "$out" ""
check "debug=off: creates no debug directory" "$([ -d "$DIR/debug" ] && echo yes || echo no)" "no"

out="$(unset PRIEST_DEBUG; printf 'captured\n' | D --debug-write "$ID" --name preflight 2>&1)"; rc=$?
check "debug unset (the built-in default): exit 0 and nothing written" "$rc:$out:$([ -d "$DIR/debug" ] && echo yes || echo no)" "0::no"

# --- 2. on writes where it says, and never overwrites --------------------------
p1="$(printf 'first\n' | PRIEST_DEBUG=on D --debug-write "$ID" --name preflight)"; rc=$?
check "debug=on: exit 0" "$rc" "0"
check "debug=on: the file lands under dispatch_store/<id>/debug/" "$(dirname "$p1")" "$DIR/debug"
check "debug=on: the name carries a UTC stamp then the slug" "$(basename "$p1" | grep -cE '^[0-9]{8}T[0-9]{6}Z-preflight$')" "1"
check "debug=on: the file holds the stdin bytes" "$(cat "$p1")" "first"

p2="$(printf 'second\n' | PRIEST_DEBUG=on D --debug-write "$ID" --name preflight)"
check "a second capture in the same second is a new file, not an overwrite" "$([ "$p1" != "$p2" ] && echo distinct)" "distinct"
check "the first capture is intact" "$(cat "$p1")" "first"
printf '  note %s files in the store after two captures\n' "$(find "$DIR/debug" -type f | wc -l | tr -d ' ')"

# The setting resolves through the same four-level chain as every other key, so a
# repo-scoped `.priest.json` must reach --debug-write when --repo names that clone.
printf '{"debug":"on"}\n' > "$CLONE/.priest.json"
p3="$(unset PRIEST_DEBUG; printf 'scoped\n' | D --debug-write "$ID" --name handover)"; rc=$?
check "a repo-scoped .priest.json debug=on is honoured through --repo" "$rc:$([ -f "$p3" ] && cat "$p3")" "0:scoped"
rm -f "$CLONE/.priest.json"

printf 'x' | PRIEST_DEBUG=on D --debug-write "$ID" --name 'a b' >/dev/null 2>&1
check "a slug with a space is refused" "$?" "1"
printf 'x' | PRIEST_DEBUG=on D --debug-write "$ID" >/dev/null 2>&1
check "--debug-write without --name is refused" "$?" "1"
printf 'x' | PRIEST_DEBUG=off D --debug-write "nope-20260101T000000Z" --name a >/dev/null 2>&1
check "an unknown dispatch id is refused even with debug off" "$?" "1"

# --- 3. the store never leaves the machine -----------------------------------
if grep -nE 'debug-write|/debug/|debug_dir|\.debug\.' "$BIN/priest-send" >/dev/null 2>&1; then
  bad "priest-send has learned a debug-store path"
else
  ok "priest-send names no debug-store path"
fi
check "the dispatch store's root is ignored by version control" "$(grep -cxF '.priest/' "$REPO/.gitignore")" "1"

# --- 4. --show names the directory only when it exists -----------------------
ID2="$(D --open "a second dispatch with no debug" | sed 's#.*/##')"
check "--show on a dispatch with no debug store has no debug line" "$(D --show "$ID2" | grep -c '^debug')" "0"
check "--show names the debug directory when present" "$(D --show "$ID" | grep -c "^debug    : $DIR/debug")" "1"

D --record "$ID" --debug-link "trace=$CLONE/gone/TRACE.md" >/dev/null
check "--debug-link stores the path as given" "$(jq -r '.debug.links.trace' "$DIR/dispatch.json")" "$CLONE/gone/TRACE.md"
check "--show reports a link whose file is absent as MISSING" "$(D --show "$ID" | grep -c 'debug trace  : MISSING ON DISK')" "1"
mkdir -p "$CLONE/gone" && : > "$CLONE/gone/TRACE.md"
check "--show reports the same link as present once the file exists" "$(D --show "$ID" | grep -c 'debug trace  : present')" "1"
D --record "$ID" --debug-link "bogus=/x" >/dev/null 2>&1
check "an unknown link kind is refused" "$?" "1"
check "the record still validates" "$(D --validate "$DIR/dispatch.json" >/dev/null 2>&1; echo $?)" "0"

# --- 5. the protocol names every capture point --------------------------------
for s in preflight prompt-0b handover classify judge-brief judge-verdict directive review-brief review-answer; do
  check "SKILL.md names the capture point --name $s" "$(grep -c -- "--name $s" "$SKILL" | awk '{print ($1>0)?"yes":"no"}')" "yes"
done
# Every capture line must name the clone: without --repo the command resolves the
# store from the cwd, which at Phase 2 is often the run's worktree, not the clone.
check "no capture line omits --repo" "$(grep -c -- '--debug-write <id> --name' "$SKILL")" "0"
check "SKILL.md states the link-not-copy rule" "$(grep -c 'linked, never copied' "$SKILL" | awk '{print ($1>0)?"yes":"no"}')" "yes"
check "SKILL.md states that a failed debug write never stops the run" "$(grep -c 'failed debug write never stops' "$SKILL" | awk '{print ($1>0)?"yes":"no"}')" "yes"
check "SKILL.md states the default is off" "$(grep -c 'off by default' "$SKILL" | awk '{print ($1>0)?"yes":"no"}')" "yes"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
