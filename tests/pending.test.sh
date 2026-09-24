#!/usr/bin/env bash
# pending.test.sh — the notify path, and the three ways it could quietly stop working.
#
# `escalate` means a human is blocked NOW. priest ships no cron and no launch agent, and
# a trigger may only notify, so nothing pages anyone: the most this command can do is
# answer "what is blocked on me?" — when someone asks, or when `hooks/priest-notify.sh`
# asks it for them at the start of a session they came back to anyway. That makes three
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
# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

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

mk() { mkdir -p "$CLONE/.priest/priest-crusher/$1"; printf '%s' "$2" > "$CLONE/.priest/priest-crusher/$1/STATE.json"; }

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

# THE WORKTREE IS THE CLONE, NOT THE STATE FILE. It is the state path cut at its run
# layout, and the cut used to name only the current layout — so a run under a legacy
# one printed its whole STATE.json path as its "worktree". Both layouts, checked by
# value rather than by the label being present.
_wt="$(printf '%s\n' "$OUT" | sed -n 's/^ *worktree: //p' | head -1)"
[ "$(cd "$_wt" 2>/dev/null && pwd -P)" = "$(cd "$CLONE" && pwd -P)" ] \
  && ok "the worktree line names the clone the run lives in" \
  || bad "the worktree line reads [$_wt], not the clone [$CLONE]"
LEG="$TMP/legacy"
mkdir -p "$LEG"; git -C "$LEG" init -q
git -C "$LEG" config user.email t@t.t; git -C "$LEG" config user.name t
echo x > "$LEG/f"; git -C "$LEG" add f; git -C "$LEG" commit -qm init
mkdir -p "$LEG/.crusher/feat/old"
printf '%s' '{"branch":"feat/old","phase":"handover","title":"legacy","approved":true,
  "expected_next_action":"user-approval","effort":{"tier":"standard"},
  "gates":{"merge":{"required":true,"acked":false,"reason":"risk"}}}' > "$LEG/.crusher/feat/old/STATE.json"
_lout="$("$PENDING" --repo "$LEG" 2>&1)"
_lwt="$(printf '%s\n' "$_lout" | sed -n 's/^ *worktree: //p' | head -1)"
case "$_lwt" in
  *STATE.json*) bad "a legacy-layout run printed its state file as its worktree: $_lwt" ;;
  "") bad "the legacy-layout run was not reported at all: $_lout" ;;
  *) [ "$(cd "$_lwt" 2>/dev/null && pwd -P)" = "$(cd "$LEG" && pwd -P)" ] \
       && ok "a legacy-layout run reports its clone as the worktree" \
       || bad "a legacy-layout run's worktree reads [$_lwt], not [$LEG]" ;;
esac

# --- 0. every command this block names is one you can actually run --------
#
# THE DEFECT THIS HOLDS. The `detail:` line named `priest-analyze` for as long as
# `priest-analyze` had been deleted. That is the worst place in the tree for a dead
# command name: the block is emitted for EVERY blocked run, and hooks/priest-notify.sh
# pipes it out at SessionStart — so one of the three triggers priest is allowed to
# ship was telling people to run something that is not installed.
#
# Asserted over the command's CAPTURED OUTPUT rather than over its source, because
# the names are assembled inside a jq program and a source grep would be checking the
# wrong artifact. tests/dead-command-refs.test.sh is the tree-wide ratchet; this is
# the one block that earns its own behavioural check.
names_resolve() { # <label> <text>
  local label="$1" text="$2" t dead=""
  local found; found="$(printf '%s' "$text" | grep -oE 'priest-[a-z][a-z0-9-]*' | sort -u)"
  # Self-check first: a block that named NO command would satisfy the loop below
  # vacuously, and that is exactly what deleting the detail line would produce.
  if [ -z "$found" ]; then
    bad "$label: the block names no priest-* command at all — the check below is vacuous"
    return
  fi
  for t in $found; do
    [ -f "$REPO/bin/$t" ] || dead="$dead $t"
  done
  if [ -z "$dead" ]; then
    ok "$label: every priest-* command it names is a file in bin/"
  else
    bad "$label: names commands with no file in bin/:$dead"
  fi
}
names_resolve "the blocked-run block" "$OUT"
case "$OUT" in *priest-analyze*) bad "the detail line still names priest-analyze, which is deleted" ;;
               *) ok "…and priest-analyze specifically is gone" ;; esac

# The same text, through the trigger that actually shows it to people. Not a stub:
# tests/trigger.test.sh stubs priest-pending to test the hook's pass-through, which
# is the right subject there and the wrong one here — what this asserts is that the
# REAL command's REAL output is clean by the time it reaches a session start.
HOOK="$REPO/hooks/priest-notify.sh"
if [ -f "$HOOK" ]; then
  # The labels below say "session-start" rather than naming the event verbatim.
  # tests/no-silent-invocation.test.sh asserts the exact set of files whose
  # non-comment lines name that event, on the grounds that a fourth is a second
  # registration path — and it strips full-line comments only, so an assertion
  # label would have counted. This file registers nothing; the word was prose.
  HOOK_OUT="$(cd "$CLONE" && PATH="$REPO/bin:$PATH" bash "$HOOK" 2>&1)"
  case "$HOOK_OUT" in
    *"feat/blocked"*) ok "the session-start trigger reaches the blocked run" ;;
    *) bad "the trigger printed nothing about the blocked run: '$HOOK_OUT'" ;;
  esac
  names_resolve "the session-start trigger's output" "$HOOK_OUT"
else
  bad "hooks/priest-notify.sh is missing — the trigger half of this check cannot run"
fi

# --- 1. the run is reported EVERY time, not once --------------------------
# THE DEDUP IS GONE, AND SO IS THE FAILURE MODE. priest-shadow used to skip a
# surface whose state_sig was already in decisions.jsonl, so a naive composition
# reported a run once and never again while it stayed blocked. There is no log to
# dedup against now — the poller holds no memory between invocations — so the
# property is asserted directly: poll twice, get the run both times.
OUT_A="$(run)"
OUT_B="$(run)"
case "$OUT_A" in *"feat/blocked"*) ok "the blocked run is reported on the first poll" ;;
                 *) bad "the blocked run was not reported at all" ;; esac
case "$OUT_B" in *"feat/blocked"*) ok "and again on the second — the notify path is not a one-shot" ;;
                 *) bad "a still-blocked run went silent on the second poll" ;; esac

# --- 2. it must write nothing --------------------------------------------
# Widened with the dedup's removal: this used to checksum the one file the
# poller appended to. There is no such file, so the assertion is that the whole
# config dir stays empty — which catches a write to any store path, not just the
# one the test happened to know about.
WHOME="$TMP/pending-home"; mkdir -p "$WHOME"
HOME="$WHOME" CLAUDE_CONFIG_DIR="$WHOME/.claude" "$PENDING" --repo "$CLONE" >/dev/null 2>&1
check_n="$(find "$WHOME" -type f 2>/dev/null | wc -l | tr -d ' ')"
[ "$check_n" = "0" ] && ok "checking what is blocked writes nothing at all" \
                     || bad "priest-pending wrote $check_n file(s)"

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

# --- and NEITHER MAY ITS CALLER: the preflight must not re-gate the report --
# THE DEFECT THIS HOLDS. `bin/priest-preflight` used to exit 3 when this command
# found anything — `if [ "$blocked" -eq 1 ] || [ "$drift_rc" = "3" ]`. That put the
# report back behind a gate one layer up, so every NEW dispatch opened with a
# question about runs that were not its subject and that the human could only
# answer one way. It also contradicted two rules stated in SKILL.md itself: gate
# only on what can change the outcome of the run you are about to start, and do
# not gate on another run's history.
#
# Asserted STATICALLY rather than by running the command, and that is deliberate:
# priest-preflight also runs the contract check, which exits 3 on a genuinely
# drifted plugin, so a live invocation cannot tell the two causes of a 3 apart —
# the assertion would pass or fail on unrelated drift. The exit condition is one
# line, and reading it is the measurement.
PREFLIGHT="$REPO/bin/priest-preflight"
EXIT_COND="$(grep -n 'exit 3; fi' "$PREFLIGHT")"
if [ -z "$EXIT_COND" ]; then
  bad "preflight: the exit-3 condition did not extract — the assertion below is vacuous"
else
  ok "self-check: the preflight exit-3 condition extracted"
  case "$EXIT_COND" in
    *blocked*) bad "preflight gates on a blocked run again: $EXIT_COND" ;;
    *)         ok "preflight's exit 3 does not test \$blocked — prior state is not a gate" ;;
  esac
fi

# The other half went the other way, and R66 is why. Not gating was once only
# correct because the run was still REPORTED — a preflight that gated on nothing
# and reported nothing would have passed the assertion above while being strictly
# worse than the defect. That reasoning held for as long as the report was cheap,
# and it was not: five lines per blocked run plus a header, in front of the gates
# of a run they are not about. R66 dropped the whole check rather than the gate
# alone, and accepted the cost in the open (docs/RULES.md).
#
# So the assertion inverts, and it is asserted here rather than only in
# tests/quiet-commands.test.sh because THIS file is where the report's necessity
# was argued. A future edit restoring it would come looking for the sentence above.
if grep -q 'pending' "$PREFLIGHT"; then
  case "$(grep 'pending' "$PREFLIGHT")" in
    *run_check*|*'$TMP/pending'*)
      bad "preflight reads priest-pending again — R66 dropped the check, not just the gate" ;;
    *)
      ok "preflight mentions pending only in prose (R66)" ;;
  esac
else
  ok "preflight does not read priest-pending at all (R66)"
fi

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
