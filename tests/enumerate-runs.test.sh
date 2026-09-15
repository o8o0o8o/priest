#!/usr/bin/env bash
# enumerate-runs.test.sh — an unreadable clone must not report as an empty one.
#
# `priest_enumerate_runs` dies when it cannot resolve the plugin. Its callers read
# it through a command substitution, so that die runs in a SUBSHELL: it kills the
# subshell, never the script. A caller that read it as a pipeline element lost the
# status twice over — once to the pipe, once to the outer `done | jq -s` — and the
# whole pipeline evaluated to `[]`.
#
# `[]` is also what a clone with no runs produces. That is the entire defect, and
# it was measured rather than reasoned about: before the fix, these two printed
# BYTE-IDENTICAL stdout at exit 0.
#
#   PRIEST_PLUGIN_ROOT=/nonexistent priest-progress --repo <clone>   -> "no runs found."
#   PRIEST_PLUGIN_ROOT=<real>      priest-progress --repo <empty>    -> "no runs found."
#
# So the cases below are paired on purpose. Three assert that a failed lookup is
# now loud; two assert that a genuinely empty result stayed quiet. Only checking
# the first half would be passed by a fix that simply made everything fail.
#
# `priest-pending` is checked separately from `priest-progress` because it swallows
# in a second place of its own: it runs the poller inside a three-stage pipe, whose
# status is the LAST stage's, and it discarded the poller's stderr. Its answer -
# "nothing is blocked on you." - used to be what /priest opened every dispatched
# run with; R66 dropped that call, so the command is now typed by a human who is
# asking precisely this question and has no other way to ask it. A confident wrong
# answer there got MORE expensive with the drop, not less.
#
# Usage: bash tests/enumerate-runs.test.sh

set -uo pipefail

export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
PROGRESS="$REPO/bin/priest-progress"
PENDING="$REPO/bin/priest-pending"
pass=0; fail=0

ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

command -v jq  >/dev/null 2>&1 || { echo "SKIP: jq not installed";  exit 77; }
command -v git >/dev/null 2>&1 || { echo "SKIP: git not installed"; exit 77; }
[ -x "$PROGRESS" ] || { echo "FAIL: $PROGRESS not executable"; exit 1; }
[ -x "$PENDING" ]  || { echo "FAIL: $PENDING not executable";  exit 1; }

TMP="$(mktemp -d)"
cleanup() { rm -rf "$TMP"; return 0; }
trap cleanup EXIT INT TERM HUP

# A real git clone that holds no priest-crusher runs. This is the control: it is what a
# CORRECT empty answer looks like, and it must stay exit 0.
EMPTY="$TMP/empty-clone"
mkdir -p "$EMPTY" && git -C "$EMPTY" init -q

# The error log is diverted for this file specifically. priest_record_error appends
# to the machine-wide log otherwise, and one of the cases below COUNTS its rows —
# against the real log that count would race every other process on the machine.
export PRIEST_ERROR_LOG="$TMP/errors.jsonl"
: > "$PRIEST_ERROR_LOG"

# The plugin ships inside this repo, so a run of this suite always has one to point
# at. Resolving it explicitly rather than letting the probe find it keeps the
# success cases from depending on what else is installed on the machine.
PLUGIN="$REPO/plugins/priest-crusher"
# THE GUARD IS ON PRIEST'S OWN ENUMERATOR NOW, and the change is not cosmetic. It
# tested for the plugin's resume-list hook, which this commit moved to
# bin/priest-run-list — so the moment the hook was gone this whole suite took the
# `exit 77` and went SILENTLY DARK: seventeen assertions stopped running and
# `tests/run-all.sh` stayed green, because a skip is not a failure. A guard that
# turns into a skip is worse than one that turns into an error, and that is why
# this one names what the suite actually exercises.
[ -x "$REPO/bin/priest-run-list" ] || { echo "SKIP: bin/priest-run-list not present"; exit 77; }

# run <run-list-path> <cmd> <args...> — leaves the result in RC, OUT and ERR.
#
# THE SEAM MOVED FROM THE PLUGIN TO THE ENUMERATOR, and the property these blocks
# protect did not. Enumeration used to resolve the plugin and shell into its
# resume-list hook, so pointing $PRIEST_PLUGIN_ROOT at /nonexistent was how you
# made the lookup fail. The enumerator is now priest's own `bin/priest-run-list`
# and the plugin is not consulted at all — so an unlocatable plugin is no longer a
# failure here, correctly, and $PRIEST_RUN_LIST is what makes the real failure
# reachable.
run() {
  local rl="$1"; shift
  OUT="$TMP/out"; ERR="$TMP/err"
  PRIEST_RUN_LIST="$rl" "$@" >"$OUT" 2>"$ERR"
  RC=$?
  return 0
}

# --- 1. an unlocatable enumerator is loud in priest-progress (AC 1) ---------
run /nonexistent "$PROGRESS" --repo "$REPO"
if [ "$RC" -ne 0 ]; then
  ok "progress: unlocatable enumerator exits non-zero (got $RC)"
else
  bad "progress: unlocatable enumerator exited 0 — a failed lookup read as an answer"
fi
if grep -qi 'enumerator\|priest-run-list' "$ERR"; then
  ok "progress: names the unlocatable enumerator on stderr"
else
  bad "progress: stderr does not name the enumerator: [$(cat "$ERR")]"
fi
if grep -q 'no runs found' "$OUT"; then
  bad "progress: still printed 'no runs found' — indistinguishable from an empty clone"
else
  ok "progress: does not claim 'no runs found' when it could not look"
fi

# --- 2. an unlocatable enumerator is loud in priest-pending (AC 2) ----------
run /nonexistent "$PENDING" --repo "$REPO"
if [ "$RC" -ne 0 ]; then
  ok "pending: unlocatable enumerator exits non-zero (got $RC)"
else
  bad "pending: unlocatable enumerator exited 0 — /priest would open a run on this"
fi
if [ -s "$ERR" ]; then
  ok "pending: prints a diagnostic on stderr"
else
  bad "pending: stderr was EMPTY — the poller's diagnostic was swallowed"
fi

# --- 2b. and an unlocatable PLUGIN is no longer a failure here --------------
# The other half of the same change, asserted rather than left implicit: priest can
# now answer "which runs are on this clone" on a clone where the plugin cannot be
# found at all. This is the property the move bought, and without an assertion it
# would be indistinguishable from an accident.
OUT="$TMP/out"; ERR="$TMP/err"
PRIEST_PLUGIN_ROOT=/nonexistent "$PROGRESS" --repo "$REPO" >"$OUT" 2>"$ERR"; RC=$?
if [ "$RC" -eq 0 ]; then
  ok "progress: an unlocatable PLUGIN no longer breaks enumeration"
else
  bad "progress: an unlocatable plugin still breaks enumeration (rc=$RC): [$(cat "$ERR")]"
fi
if grep -q 'nothing is blocked on you' "$OUT"; then
  bad "pending: still claimed 'nothing is blocked on you' without reading anything"
else
  ok "pending: does not claim nothing is blocked when it could not look"
fi

# --- 3. a successful enumeration is unchanged, and files no error rows (AC 3)
before="$(wc -l < "$PRIEST_ERROR_LOG" | tr -d ' ')"
run "$PLUGIN" "$PROGRESS" --repo "$REPO"
after="$(wc -l < "$PRIEST_ERROR_LOG" | tr -d ' ')"
if [ "$RC" -eq 0 ]; then
  ok "progress: a real clone still exits 0"
else
  bad "progress: a real clone exited $RC — the guard fires on a healthy lookup"
fi
if [ -s "$OUT" ]; then
  ok "progress: a real clone still renders its runs"
else
  bad "progress: a real clone rendered nothing"
fi
# v0.40.2: probing a worktree that does not hold the run returned non-zero from a
# bare assignment and tripped the ERR trap — 25 rows per successful invocation on a
# 26-worktree clone. The count is printed rather than compared to a threshold
# (R7/R8); what is ASSERTED is that it did not move.
printf 'note error rows across one successful enumeration: before=%s after=%s\n' "$before" "$after"
if [ "$before" = "$after" ]; then
  ok "progress: a successful enumeration files no error rows"
else
  bad "progress: filed $((after - before)) error row(s) on a SUCCESSFUL lookup (v0.40.2 regression)"
fi

# --- 4. a genuinely empty clone stays quiet (AC 5) --------------------------
# The control for case 1. Before the fix this printed exactly what case 1 printed;
# if it ever starts failing, the fix has stopped distinguishing "looked and found
# none" from "could not look", which is the same defect facing the other way.
run "$PLUGIN" "$PROGRESS" --repo "$EMPTY"
if [ "$RC" -eq 0 ]; then
  ok "empty clone: exits 0 — an empty result is not an error"
else
  bad "empty clone: exited $RC — a genuine empty result became a failure"
fi
if grep -q 'no runs found' "$OUT"; then
  ok "empty clone: still reports 'no runs found'"
else
  bad "empty clone: no longer reports the empty result: [$(cat "$OUT")]"
fi
if [ -s "$ERR" ]; then
  bad "empty clone: printed a diagnostic for a clone that is simply empty: [$(cat "$ERR")]"
else
  ok "empty clone: prints no diagnostic"
fi

# --- 5. pending stays quiet on the success path -----------------------------
# The poller writes its ROUTINE summary to stderr at exit 0, so the fix could not
# simply stop redirecting it — that would have printed "priest-shadow (dry run):
# N run(s) seen …" on every invocation. This asserts the capture-and-replay kept
# a quiet success quiet.
run "$PLUGIN" "$PENDING" --repo "$REPO"
if [ "$RC" -eq 0 ]; then
  ok "pending: a real clone still exits 0"
else
  bad "pending: a real clone exited $RC"
fi
if [ -s "$ERR" ]; then
  bad "pending: leaked the poller's routine summary to stderr: [$(head -1 "$ERR")]"
else
  ok "pending: a successful read prints nothing on stderr"
fi

# --- 6. a target whose run list will not parse is a failed read, not an empty one
# Nothing pinned this before, which is how it drifted: the plan recorded one
# behaviour for a jq parse failure and the code shipped another, and no assertion
# could tell. It is the same claim as case 1 one stage later — the enumerator ran
# but produced something unreadable — so it gets the same answer, loudly.
#
# jq's OWN stderr must stay suppressed. `jq: parse error: Invalid numeric literal
# at line 1, column 4` is not something a reader can act on; the named diagnostic
# is. That distinction is the whole content of this case's second assertion.
(
  # shellcheck source=/dev/null
  . "$REPO/lib/priest-lib.sh" 2>/dev/null || exit 0
  priest_enumerate_runs() { printf 'not valid json'; return 0; }
  priest_enumerate_runs_targets /tmp >"$TMP/o6" 2>"$TMP/e6"
  printf '%s' "$?" > "$TMP/rc6"
) 2>/dev/null
RC6="$(cat "$TMP/rc6" 2>/dev/null || echo 0)"
if [ "$RC6" -ne 0 ]; then
  ok "unparseable run list: returns non-zero rather than contributing nothing"
else
  bad "unparseable run list: returned 0 — a target that could not be read counted as empty"
fi
if grep -q 'cannot read the run list' "$TMP/e6" 2>/dev/null; then
  ok "unparseable run list: names the target in a diagnostic a reader can act on"
else
  bad "unparseable run list: no named diagnostic: [$(cat "$TMP/e6" 2>/dev/null)]"
fi
if grep -qi 'parse error\|Invalid numeric literal' "$TMP/e6" 2>/dev/null; then
  bad "unparseable run list: leaked jq's raw parse error to stderr"
else
  ok "unparseable run list: jq's own noise stays suppressed"
fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
