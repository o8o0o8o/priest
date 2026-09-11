#!/usr/bin/env bash
# label.test.sh — R28, and the deadlock R28 exists to make survivable.
#
#   R28  a label is collected blind or not at all
#
# The failure this suite catches is not "labelling is missing". It is labelling
# that still works, still reads well, and quietly shows the labeller priest's own
# verdict first — at which point every row agrees, the agreement number climbs,
# and the number is the one ROADMAP §113 gates Step 4 promotion on. A corpus can
# be corrupted by being too HELPFUL, and nothing about the output would look
# wrong.
#
# The other half is the scoring rule. `outcome:"judge"` names a route, never a
# call, so a judge row used to be held out as unscorable "until Step 4" — while
# Step 4's entry criterion was measured agreement on the only class that routes
# to `judge`. Step 1 could not produce the number Step 4 required. A judge row
# carrying a `verdict` must now score; one without a verdict must still be held.
#
# Usage: bash tests/label.test.sh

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


# `printf ... | grep -q` is a SIGPIPE race under `set -o pipefail`, and it made
# this suite intermittently red on a PASSING assertion. grep -q exits the moment
# it matches; printf then dies of SIGPIPE (141); pipefail promotes that to the
# pipeline's status, so a found string reports "missing". Observed roughly one
# run in five once SKILL.md grew past ~500 lines. Herestrings have no pipeline
# and no second process to race with.
HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
LABEL="$REPO/bin/priest-label"
pass=0; fail=0

ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

[ -x "$LABEL" ] || { echo "FAIL: $LABEL not executable"; exit 1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
LOG="$TMP/decisions.jsonl"

# The snapshot lives BESIDE THE LEDGER, because a row stores its `snapshot` as a
# path relative to the ledger it is in.
#
# This used to write into "$REPO/snapshots" — the real checkout — because
# priest-label resolved the path from priest_repo_root(). Two things were wrong
# with that. The test had to reach into the developer's working tree and clean
# up after itself with a second trap; and it enshrined the resolution that made
# a ledger unlabelable the moment it moved, since the row and its snapshot
# followed different variables. A dispatcher exporting PRIEST_LOG to work around
# the split moved the ROW and left the SNAPSHOT behind, producing rows that look
# labelable in `--list` and are not.
#
# Beside the ledger, the pair travels together and the test touches nothing
# outside its own mktemp directory.
SNAPDIR="$TMP/snapshots"
mkdir -p "$SNAPDIR"
SNAPFILE="$SNAPDIR/testsig0000000001.md"
cat > "$SNAPFILE" <<'PLAN'
# Plan: widen the retry window
UNIQUE_PLAN_BODY_MARKER
- R1: retry twice, then dead-letter
PLAN

row() { printf '%s\n' "$1" >> "$LOG"; }

# A judged plan gate WITH a verdict and a snapshot — the labellable shape.
row '{"schema":1,"at":"2026-08-01T10:00:00Z","run":"feat/a","repo":"/r","title":"widen the retry window","phase":"define","state_path":"/r/S.json","state_sig":"testsig0000000001","surface":"plan-approval","outcome":"judge","reason":"PRIEST_REASON_MARKER","evidence":{"requirements":2,"acs":3},"confidence":0.8,"verdict":"approve","snapshot":"snapshots/testsig0000000001.md","human":null,"human_reason":null,"plugin_version":"0.30.1","plugin_commit":"abc1234","mode":"act"}'
# A judged gate with NO verdict — recorded nothing to score against.
row '{"schema":1,"at":"2026-08-01T11:00:00Z","run":"feat/b","repo":"/r","title":"b","phase":"define","state_path":"/r/S.json","state_sig":"testsig0000000002","surface":"plan-approval","outcome":"judge","reason":"r","evidence":{},"confidence":null,"verdict":null,"snapshot":null,"human":null,"human_reason":null,"plugin_version":"0.30.1","plugin_commit":"abc1234","mode":"shadow"}'
# An ordinary routed row — scores against `outcome`, as it always did.
row '{"schema":1,"at":"2026-08-01T12:00:00Z","run":"feat/c","repo":"/r","title":"c","phase":"preview","state_path":"/r/S.json","state_sig":"testsig0000000003","surface":"gate-b-self-inflicted","outcome":"park","reason":"r","evidence":{},"confidence":null,"verdict":null,"snapshot":null,"human":null,"human_reason":null,"plugin_version":"0.30.1","plugin_commit":"abc1234","mode":"shadow"}'

run() { PRIEST_LOG="$LOG" "$LABEL" "$@" 2>&1; }

# --- R28: the blind view withholds the three anchoring things --------------
SHOW="$(run --show testsig0000000001)"

if grep -q 'UNIQUE_PLAN_BODY_MARKER' <<<"$SHOW"; then
  ok "--show prints the plan as it stood at the gate"
else
  bad "--show does not print the snapshot — there is no blind view without it"
fi

if grep -qi 'approve' <<<"$SHOW"; then
  bad "R28: --show leaks priest's verdict — every label anchors to it"
else
  ok "R28: --show withholds priest's verdict"
fi

if grep -q 'PRIEST_REASON_MARKER' <<<"$SHOW"; then
  bad "R28: --show leaks priest's reason, which argues for its verdict"
else
  ok "R28: --show withholds priest's reason"
fi

if grep -qw 'judge' <<<"$SHOW"; then
  bad "R28: --show leaks the route priest took"
else
  ok "R28: --show withholds the route"
fi

# Inputs SHOULD be shown — that is the difference between blind and useless.
if grep -q 'requirements' <<<"$SHOW"; then
  ok "--show prints the approval-time evidence (an input, not a conclusion)"
else
  bad "--show withholds the evidence too — that is blind to the point of useless"
fi

# --- a row with no snapshot has no blind view ------------------------------
NOSNAP="$(run --show testsig0000000002)"
if grep -qi 'no snapshot' <<<"$NOSNAP"; then
  ok "a snapshotless row says so rather than offering a partial view"
else
  bad "a snapshotless row does not declare itself unlabellable"
fi
if grep -qi 'hindsight' <<<"$NOSNAP"; then
  ok "and names the reason: a label formed now would be hindsight"
else
  bad "the snapshotless warning does not say why it matters"
fi

# --- --next reaches only rows that can be labelled blind -------------------
NEXT="$(run --next)"
if grep -q 'UNIQUE_PLAN_BODY_MARKER' <<<"$NEXT"; then
  ok "--next picks a row that has a snapshot"
else
  bad "--next offered a row with no blind view"
fi

# --- --list is allowed to show the route -----------------------------------
# The list is for PICKING a row; --show is for answering it. A row you have not
# opened is not one you are forming a judgement on.
#
# Checked BEFORE anything is labelled, because --list is defined as the
# unlabelled set and the scoring section below fills it in.
LIST="$(run --list)"
if grep -q 'testsig0000000002' <<<"$LIST"; then
  ok "--list shows unlabelled rows"
else
  bad "--list dropped an unlabelled row"
fi
if grep -q 'snapshot' <<<"$LIST"; then
  ok "--list flags which rows can be labelled blind"
else
  bad "--list does not distinguish labellable rows from the rest"
fi

# --- scoring: a judge row WITH a verdict is ordinary evidence --------------
AGREE="$(run testsig0000000001 approve)"
if grep -qi 'agrees with priest' <<<"$AGREE"; then
  ok "a judge row with a verdict scores agreement against the verdict"
else
  bad "a judge row with a verdict did not score — the Step 4 deadlock is back"
fi
if grep -qi 'held out' <<<"$AGREE"; then
  bad "a judge row with a verdict was still held out"
else
  ok "and is not held out"
fi

REJ="$(run testsig0000000001 reject "changed my mind")"
if grep -qi 'DISAGREES' <<<"$REJ"; then
  ok "a differing label is recorded as a disagreement, not smoothed over"
else
  bad "a differing label did not register as a disagreement"
fi

# --- scoring: a judge row WITHOUT a verdict stays held out -----------------
HELD="$(run testsig0000000002 approve)"
if grep -qi 'held out' <<<"$HELD"; then
  ok "a judge row with no verdict is held out, not counted"
else
  bad "a verdictless judge row was scored — against what?"
fi
if grep -qi 'DISAGREES' <<<"$HELD"; then
  bad "a verdictless judge row counted as a DISAGREEMENT — 0% on the gated class"
else
  ok "and is not counted as a disagreement"
fi

# --- ordinary rows still score against `outcome` ---------------------------
PARK="$(run testsig0000000003 park)"
if grep -qi 'agrees with priest' <<<"$PARK"; then
  ok "a non-judge row still scores against its route"
else
  bad "the ordinary scoring path regressed"
fi

# --- the log is rewritten, not appended to ---------------------------------
n="$(wc -l < "$LOG" | tr -d ' ')"
[ "$n" = "3" ] && ok "labelling rewrites rows in place (still 3)" \
                || bad "labelling changed the row count: $n"

if [ "$(jq -r 'select(.state_sig=="testsig0000000001") | .human' "$LOG")" = "reject" ]; then
  ok "the last label wins"
else
  bad "the label did not persist"
fi

# --- the firing rate is not computed across a rule change ------------------
# `plan-approval` meant "every assembled plan" before the exception rule split it
# in two. Counting those rows as "judged, not escalated" reports 0% escalated for
# a rule that never ran on them — one rule's number contaminated by another's
# rows, which is the artifact the schema's version pin exists to prevent.
SHADOW="$REPO/bin/priest-shadow"
STATLOG="$TMP/stats.jsonl"
# two pre-rule rows (no priest_version) and one post-rule escalation
printf '%s\n' \
 '{"schema":1,"at":"2026-08-01T10:00:00Z","run":"a","repo":"/r","phase":"define","state_path":"/r/S","state_sig":"s1","surface":"plan-approval","outcome":"judge","reason":"r","evidence":{},"confidence":null,"human":null,"human_reason":null,"plugin_version":"0.30.1","plugin_commit":"a","mode":"shadow"}' \
 '{"schema":1,"at":"2026-08-01T10:01:00Z","run":"b","repo":"/r","phase":"define","state_path":"/r/S","state_sig":"s2","surface":"plan-approval","outcome":"judge","reason":"r","evidence":{},"confidence":null,"human":null,"human_reason":null,"plugin_version":"0.30.1","plugin_commit":"a","mode":"shadow"}' \
 '{"schema":1,"at":"2026-08-01T10:02:00Z","run":"c","repo":"/r","phase":"define","state_path":"/r/S","state_sig":"s3","surface":"plan-approval-exception","outcome":"escalate","reason":"r","evidence":{"exception_clauses":["tier-heavy"]},"confidence":null,"verdict":null,"snapshot":null,"human":null,"human_reason":null,"plugin_version":"0.30.1","plugin_commit":"a","priest_version":"0.4.0","mode":"act"}' \
 > "$STATLOG"

STATS="$("$SHADOW" --stats --log "$STATLOG" 2>&1)"
if grep -q '1 escalated by the exception rule (100% escalated)' <<<"$STATS"; then
  ok "the firing rate counts only rule-aware rows"
else
  bad "the firing rate mixed pre-rule rows in: $(grep -i 'plan gate')" <<<"$STATS"
fi
if grep -q 'excluded      : 2 plan-gate row' <<<"$STATS"; then
  ok "and says how many rows it set aside, rather than dropping them silently"
else
  bad "pre-rule rows were excluded without saying so"
fi
if grep -q 'clauses fired : tier-heavy x1' <<<"$STATS"; then
  ok "which clauses fired is reported, not just the rate"
else
  bad "the clause breakdown is missing"
fi

# --- an escalation is scored against its verdict, not its route (R33) -----
# The defect this closes: `outcome: "escalate"` says only that a human was asked,
# so comparing a label against it makes every escalation agree with itself. The
# human's answer is approve/reject/descope; the row's verdict is what priest
# WOULD have answered. Those are the two things that have to be compared, and
# all three consumers now read the same definition out of lib/priest-lib.sh.
ESCLOG="$TMP/escalate.jsonl"
printf '%s\n' \
  '{"schema":1,"at":"2026-08-02T10:00:00Z","run":"fix/e","repo":"/r","title":"e","phase":"handover","state_path":"/r/S.json","state_sig":"testsig0000000009","surface":"merge-gate","outcome":"escalate","cause":"constitutional","reason":"r","evidence":{},"confidence":null,"verdict":"reject","snapshot":null,"human":null,"human_reason":null,"plugin_version":"0.32.0","plugin_commit":"abc1234","priest_version":"0.5.1","mode":"act"}' \
  > "$ESCLOG"

REVEAL="$(PRIEST_LOG="$ESCLOG" "$LABEL" testsig0000000009 reject "same call" 2>&1)"
if grep -q 'agrees with priest (reject)' <<<"$REVEAL"; then
  ok "an escalation labelled the same way priest would have decided AGREES"
else
  bad "an escalation was not scored against its verdict: $REVEAL"
fi

printf '%s\n' \
  '{"schema":1,"at":"2026-08-02T10:00:00Z","run":"fix/f","repo":"/r","title":"f","phase":"handover","state_path":"/r/S.json","state_sig":"testsig0000000010","surface":"merge-gate","outcome":"escalate","cause":"constitutional","reason":"r","evidence":{},"confidence":null,"verdict":"reject","snapshot":null,"human":null,"human_reason":null,"plugin_version":"0.32.0","plugin_commit":"abc1234","priest_version":"0.5.1","mode":"act"}' \
  > "$ESCLOG"
REVEAL2="$(PRIEST_LOG="$ESCLOG" "$LABEL" testsig0000000010 approve "I would have shipped it" 2>&1)"
if grep -q 'DISAGREES' <<<"$REVEAL2"; then
  ok "and a genuinely different answer DISAGREES — the escalation earned its interruption"
else
  bad "a real disagreement on an escalation was not detected: $REVEAL2"
fi

# DESCOPED from this run: the label-vocabulary boundary guard, which refused a
# route word on a verdict-scored row. Gate B found the guard read the first row
# matching a state_sig while the write touched every match, so a duplicate sig
# bypassed it — and that a `policy` row is scored against the literal string
# "policy", which is in no vocabulary the guard offers. Both are real; neither is
# fixable without settling which population each ledger describes, which is the
# question this run got wrong. Requirements R5/R6 are marked dropped and the work
# is re-planned rather than patched further.

# The same shape of row, through --stats: one definition means one answer.
# Writes its own fixture rather than inheriting whatever the previous block left
# behind — a shared mutable log made this assertion depend on test order.
printf '%s\n' \
  '{"schema":1,"at":"2026-08-02T10:00:00Z","run":"fix/h","repo":"/r","title":"h","phase":"handover","state_path":"/r/S.json","state_sig":"testsig0000000012","surface":"merge-gate","outcome":"escalate","cause":"constitutional","reason":"r","evidence":{},"confidence":null,"verdict":"reject","snapshot":null,"human":"approve","human_reason":"I would have shipped it","plugin_version":"0.32.0","plugin_commit":"abc1234","priest_version":"0.5.1","mode":"act"}' \
  > "$ESCLOG"
STATS_E="$("$REPO/bin/priest-shadow" --stats --log "$ESCLOG" 2>&1)"
if grep -q 'agreement       : 0/1' <<<"$STATS_E"; then
  ok "--stats scores the same escalation the same way priest-label does"
else
  bad "--stats and priest-label disagree about an escalation: $(grep -i agreement <<<"$STATS_E")"
fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
