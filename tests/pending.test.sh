#!/usr/bin/env bash
# pending.test.sh — the notify path, and the three ways it could quietly stop working.
#
# `escalate` means a human is blocked NOW. priest ships no hook, no cron and no
# launch agent, so nothing can page anyone on its own — the most this command can
# do is answer "what is blocked on me?" the moment someone asks. That makes three
# things load-bearing, none of which is obvious from reading the output:
#
#   1. It must report a blocked run even when that run has ALREADY been logged.
#      priest-shadow dedups against its log, so composing on it naively means a
#      run goes silent precisely because it was seen before — the exact opposite
#      of what "still blocked" means.
#   2. It must write nothing. Checking whether anything is blocked cannot add
#      rows to the calibration corpus, or the corpus counts how often you looked.
#   3. A `park` must never appear. Park blocks nobody; conflating it with
#      escalate produces the pager everyone mutes (DESIGN §3).
#
# Usage: bash tests/pending.test.sh

set -uo pipefail

# --- settings isolation ---------------------------------------------------
# priest now resolves settings from a config file when an env var is unset. A
# suite that let that file be the real one would pass or fail on whatever the
# developer happens to have configured — and the cases that assert an ABSENCE
# (`env -u PRIEST_NOTIFY_CMD`, an unset telemetry endpoint) are exactly the ones
# a stray config would quietly satisfy.
#
# /dev/null, not a temp file. The resolver skips any path that is not a regular
# file, so this reads as "nothing configured" — and it needs no cleanup, which
# matters because most suites install their own EXIT trap further down and a trap
# added here would simply be overwritten by it.
export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
PENDING="$REPO/bin/priest-pending"
pass=0; fail=0

ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

command -v jq  >/dev/null 2>&1 || { echo "SKIP: jq not installed";  exit 77; }
command -v git >/dev/null 2>&1 || { echo "SKIP: git not installed"; exit 77; }
[ -x "$PENDING" ] || { echo "FAIL: $PENDING not executable"; exit 1; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
CLONE="$TMP/target"
mkdir -p "$CLONE"; git -C "$CLONE" init -q
git -C "$CLONE" config user.email t@t.t; git -C "$CLONE" config user.name t
echo x > "$CLONE/f"; git -C "$CLONE" add f; git -C "$CLONE" commit -qm init

mk() { mkdir -p "$CLONE/.priest/crusher/$1"; printf '%s' "$2" > "$CLONE/.priest/crusher/$1/STATE.json"; }

# Blocked: the merge gate, an always-escalate class.
mk "feat/blocked" '{
  "branch":"feat/blocked","phase":"handover","title":"waiting on a person",
  "approved":true,"expected_next_action":"user-approval",
  "effort":{"tier":"standard"},
  "gates":{"merge":{"required":true,"acked":false,"reason":"risk"}}}'
# Parked: blocks nobody.
mk "feat/parked" '{
  "branch":"feat/parked","phase":"external","title":"owed by someone else",
  "approved":true,"expected_next_action":"user-approval",
  "effort":{"tier":"standard"},
  "external":{"status":"awaiting-external"},
  "gates":{}}'
# Finished: not a surface at all.
mk "feat/done" '{
  "branch":"feat/done","phase":"done","title":"finished","expected_next_action":null,
  "effort":{"tier":"standard"},"gates":{}}'

run() { "$PENDING" --repo "$CLONE" "$@" 2>&1; }

OUT="$(run)"
case "$OUT" in *"feat/blocked"*) ok "a blocked run is reported" ;;
               *) bad "the blocked run was not reported: $OUT" ;; esac
case "$OUT" in *"feat/parked"*) bad "a parked run was reported as blocking someone" ;;
               *) ok "a parked run is not reported — park blocks nobody" ;; esac
case "$OUT" in *"feat/done"*) bad "a finished run was reported as blocking someone" ;;
               *) ok "a finished run is not reported" ;; esac
case "$OUT" in *"1 run(s) blocked"*) ok "the count is stated" ;;
               *) bad "no count in the summary" ;; esac
case "$OUT" in *"worktree:"*) ok "and where the run lives, so the report is answerable" ;;
               *) bad "the report says what is blocked but not what to do" ;; esac

# --- 1. dedup must not silence a still-blocked run ------------------------
# The failure mode this exists to catch: priest-shadow skips a surface whose
# state_sig is already in the log, so a naive composition reports a run once and
# never again — while it stays blocked.
LOG="$TMP/decisions.jsonl"
sig="$(PRIEST_LOG="$LOG" "$REPO/bin/priest-shadow" --repo "$CLONE" --json --log "$LOG" 2>/dev/null \
       | jq -R -c 'fromjson? // empty' | jq -r 'select(.run=="feat/blocked") | .state_sig' | head -1)"
if [ -n "$sig" ]; then ok "the run was logged, so its signature is now 'seen'"
else bad "could not log the run to set up the dedup case"; fi

OUT2="$(PRIEST_LOG="$LOG" run)"
case "$OUT2" in *"feat/blocked"*) ok "it is STILL reported after being logged (dedup does not silence it)" ;;
                *) bad "a logged-but-still-blocked run went silent — the notify path is a one-shot" ;; esac

# --- 2. it must write nothing --------------------------------------------
before="$(cksum < "$LOG")"
PRIEST_LOG="$LOG" run >/dev/null 2>&1
after="$(cksum < "$LOG")"
[ "$before" = "$after" ] && ok "checking what is blocked appends nothing to the log" \
                         || bad "priest-pending wrote to the decision log"

# --- 3. clean state says so, and --quiet stays silent ---------------------
CLONE2="$TMP/empty"; mkdir -p "$CLONE2"; git -C "$CLONE2" init -q
git -C "$CLONE2" config user.email t@t.t; git -C "$CLONE2" config user.name t
echo x > "$CLONE2/f"; git -C "$CLONE2" add f; git -C "$CLONE2" commit -qm init
CLEAN="$("$PENDING" --repo "$CLONE2" 2>&1)"
case "$CLEAN" in *"nothing is blocked"*) ok "a clean clone says so explicitly" ;;
                 *) bad "unclear output on a clean clone: $CLEAN" ;; esac
QUIET="$("$PENDING" --repo "$CLONE2" --quiet 2>&1)"
[ -z "$QUIET" ] && ok "--quiet prints nothing when nothing is blocked" \
                || bad "--quiet still printed: $QUIET"

# --- exit code: a report, never a gate ------------------------------------
# Non-zero here would make "you have work waiting" indistinguishable from "the
# tool broke" in Phase 0, and the caller would learn to ignore both.
"$PENDING" --repo "$CLONE" >/dev/null 2>&1
[ "$?" -eq 0 ] && ok "exits 0 even with runs blocked" || bad "non-zero exit turns work into failure"

# --- --notify with nothing configured must not claim success --------------
NOTE="$(env -u PRIEST_NOTIFY_CMD "$PENDING" --repo "$CLONE" --notify 2>&1)"
case "$NOTE" in *"no notify_cmd is set"*) ok "--notify without a channel says nothing was pushed" ;;
                *) bad "--notify silently did nothing: $NOTE" ;; esac
case "$NOTE" in *"ships no default channel"*) ok "and says priest will not pick one for you" ;;
                *) bad "no explanation of why there is no default" ;; esac

# A configured channel actually receives the summary.
SINK="$TMP/sink.txt"
PRIEST_NOTIFY_CMD="cat > $SINK" "$PENDING" --repo "$CLONE" --notify >/dev/null 2>&1
if [ -s "$SINK" ] && grep -q 'feat/blocked' "$SINK"; then
  ok "a configured PRIEST_NOTIFY_CMD receives the summary"
else
  bad "the notify command got nothing useful"
fi

# A failing channel must not read as a clean check.
FAILOUT="$(PRIEST_NOTIFY_CMD="exit 1" "$PENDING" --repo "$CLONE" --notify 2>&1)"
case "$FAILOUT" in *"did NOT get pushed"*) ok "a failed push is reported, not swallowed" ;;
                   *) bad "a failing notify command looked like a success" ;; esac

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
