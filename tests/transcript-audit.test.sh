#!/usr/bin/env bash
# transcript-audit.test.sh — what `priest-transcript` counts, over built transcripts.
#
# WHY THIS SUITE EXISTS. Seven attempts to keep a dispatched run's main thread
# clean were held by a grep over SKILL.md prose, and every one of them was GREEN
# during the flood it existed to prevent — because no test in this repo reads a
# transcript, so a run that misbehaved could not turn the suite red. The command
# under test is the first reader. This file is what makes IT trustworthy: a
# measurement nobody has checked is just a number with a command's name on it,
# and the previous seven failures all came from believing exactly that.
#
# THE FIXTURES ARE BUILT, NOT HARVESTED, and that is the point. A real transcript
# carries task text, repo paths and other people's words, so a checked-in one
# would commit identity this repo is careful to keep out (CLAUDE.md, "Never
# commit another project's identity"). Every session below is assembled here with
# counts known in advance, which is also the only way to assert an exact number
# rather than "about right".
#
# WHAT IS HELD:
#   1. the four counters, exactly, on a session built to produce known values,
#      and the date column beside them;
#   2. the author split — the `dispatch` event opens the window and the
#      `handing over` rule flips halves, so a line's author is decided by the
#      two transitions the contract already defines;
#   3. subagent records are NOT main thread and must not be counted;
#   4. stall ⊂ mute — a prose-only turn with a wait line is a stall, a gate
#      question is only a mute, and conflating them would grade a required
#      question as a defect;
#   5. an un-closed window is reported but kept OUT of the rates, and a session
#      whose dispatches only PARTLY closed is excluded too;
#   6. a session with no dispatch is skipped, not reported as a clean zero;
#   7. a malformed line does not take the read down — these files are appended
#      to live and the newest is usually mid-write;
#   8. a clean run records NO error row — the trap is installed, so a heredoc
#      `read` returning 1 at EOF must not be reported as a failure;
#   9. read-only — and checked by content, not just by filename: an earlier
#      version hashed only the list of paths, which a command that APPENDED to an
#      existing file would have passed.
#
# NOT TESTED, named rather than left silent: that a REAL dispatch behaves. This
# suite proves the instrument, not the run. Only `priest-transcript` over a real
# session settles that, and its own header says so.
#
# Usage: bash tests/transcript-audit.test.sh

set -uo pipefail
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
PT="$REPO/bin/priest-transcript"

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"; unset CLAUDE_CONFIG_DIR

pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

# A clone to key the transcript directory on. The CLI's slug is the absolute path
# with separators dashed; the command derives it the same way, so the fixture
# mirrors the derivation rather than hardcoding a slug the command could drift from.
CLONE="$TMP/clone"; mkdir -p "$CLONE"
CLONE_ABS="$(cd "$CLONE" && pwd -P)"
SLUG="$(printf '%s' "$CLONE_ABS" | tr '/.' '--')"
TDIR="$HOME/.claude/projects/$SLUG"; mkdir -p "$TDIR"

# --- fixture writers -------------------------------------------------------
# One JSON record per call, so a session reads as the sequence of turns it is.
txt()  { jq -cn --arg t "$1" --argjson sc "${2:-false}" \
           '{timestamp:"2026-09-12T10:00:00Z", isSidechain:$sc,
             message:{role:"assistant", content:[{type:"text", text:$t}]}}'; }
tool() { jq -cn --arg n "${1:-Bash}" \
           '{timestamp:"2026-09-12T10:00:00Z", isSidechain:false,
             message:{role:"assistant", content:[{type:"tool_use", name:$n, input:{}}]}}'; }
usr()  { jq -cn '{timestamp:"2026-09-12T10:00:00Z", message:{role:"user", content:[{type:"text",text:"go"}]}}'; }

# --- session A: known counts, both halves ----------------------------------
# priest half : 1 block, 2 prose lines (1 of them a wait), 1 mute, 1 stall
# workflow    : 2 blocks, 3 prose lines (1 wait), 2 mute, 1 stall
# Event lines (`priest ·`) must count as events, never as prose.
A="$TDIR/aaaaaaaa-0000-0000-0000-000000000000.jsonl"
{
  usr
  txt "Some chatter before any dispatch, which must not be counted."
  tool Bash                                   # pre-window block, excluded
  txt "◇ priest · dispatch run-1 — \"a task\" · stages lurker:off"
  tool Bash                                   # priest block 1
  txt "A plain prose line."                   # priest prose 1, mute 1
  txt "Waiting on the lurker stage."          # priest prose 2 + wait + mute + stall
  txt "▶ priest · handing over — child 1 of 1"
  txt "Now the rewrites."                     # workflow prose 1, mute 1
  tool Bash                                   # workflow block 1
  tool Read                                   # workflow block 2
  txt "Gate A is in flight."                  # workflow prose 2 + wait + mute + stall
  txt "◇ priest · stopped at plan-approval → escalate"
  txt "Which option?"                         # workflow prose 3, mute 3
  txt "A subagent said something noisy." true # sidechain — must be ignored
} > "$A"

J="$("$PT" --repo "$CLONE_ABS" --json 2>/dev/null)"
get() { printf '%s' "$J" | jq -r "$1"; }

[ "$(get '.totals.dispatches')" = "1" ] && ok "one dispatch counted" || bad "dispatches: $(get '.totals.dispatches')"

for k in blocks:1 prose:2 wait:1 stall:1; do
  f="${k%%:*}"; want="${k##*:}"; got="$(get ".totals.priest.$f")"
  [ "$got" = "$want" ] && ok "priest.$f = $want" || bad "priest.$f = $got (want $want)"
done
for k in blocks:2 prose:3 wait:1 stall:1; do
  f="${k%%:*}"; want="${k##*:}"; got="$(get ".totals.workflow.$f")"
  [ "$got" = "$want" ] && ok "workflow.$f = $want" || bad "workflow.$f = $got (want $want)"
done

# 1b. the date column. Asserted because a "robustness" fix once dropped `-R` from
# the jq that reads it, which made `fromjson?` fail on every already-parsed value
# and silently blanked the column to "unknown" on every row — indistinguishable
# from a transcript that genuinely carries no timestamp. The suite was 35/35 green
# through it, because nothing here looked at the field.
[ "$(get '.sessions[0].date')" = "2026-09-12" ] \
  && ok "the date column resolves from the transcript's first timestamp" \
  || bad "date = $(get '.sessions[0].date') (want 2026-09-12)"

# 2. the author split is decided by the two transitions, not by position
[ "$(get '.totals.priest.blocks')" = "1" ] && [ "$(get '.totals.workflow.blocks')" = "2" ] \
  && ok "author split: handover line moves blocks to the workflow's half" \
  || bad "author split wrong"

# 3. the pre-dispatch block is outside the window
[ "$(( $(get '.totals.priest.blocks') + $(get '.totals.workflow.blocks') ))" = "3" ] \
  && ok "pre-dispatch block excluded (3 of 4 counted)" || bad "window does not open at the dispatch event"

# 4. stall is a strict subset of mute, and the gate question is mute-only
pm="$(get '.totals.priest.mute')"; ps="$(get '.totals.priest.stall')"
wm="$(get '.totals.workflow.mute')"; ws="$(get '.totals.workflow.stall')"
[ "$ps" -le "$pm" ] && [ "$ws" -le "$wm" ] && ok "stall ⊆ mute in both halves" || bad "stall exceeded mute ($ps/$pm, $ws/$wm)"
[ "$wm" = "3" ] && [ "$ws" = "1" ] \
  && ok "the gate question counts as mute but NOT as a stall" || bad "mute/stall split: $wm/$ws (want 3/1)"

# 5. `priest ·` lines are events, never prose
[ "$(get '.totals.priest.events')" -ge 1 ] && [ "$(get '.totals.workflow.events')" -ge 1 ] \
  && ok "event lines counted as events in both halves" || bad "event lines miscounted"

# --- session B: a window that never closed ---------------------------------
# A dispatch with no handover has no closing boundary, so everything the session
# did afterwards is still attributed to priest. Such a row must be PRINTED (an
# abandoned dispatch is a real thing to see) and kept OUT of the rates, or a
# contaminated numerator silently inflates every per-dispatch figure. This is the
# confound that made an abandoned dispatch read as a 100-block flood by hand.
B="$TDIR/bbbbbbbb-0000-0000-0000-000000000000.jsonl"
{
  txt "◇ priest · dispatch run-2 — \"abandoned\""
  tool Bash; tool Bash; tool Bash; tool Bash; tool Bash
  txt "Unrelated work the session did for the next hour."
} > "$B"

J2="$("$PT" --repo "$CLONE_ABS" --json 2>/dev/null)"
[ "$(printf '%s' "$J2" | jq -r '.sessions | length')" = "2" ] \
  && ok "the un-closed session is reported, not hidden" || bad "un-closed session missing from rows"
[ "$(printf '%s' "$J2" | jq -r '.totals.dispatches')" = "1" ] \
  && ok "the un-closed dispatch is excluded from the rates" \
  || bad "totals.dispatches = $(printf '%s' "$J2" | jq -r '.totals.dispatches') (want 1)"
[ "$(printf '%s' "$J2" | jq -r '.totals.priest.blocks')" = "1" ] \
  && ok "its five blocks stayed out of the totals" \
  || bad "priest.blocks = $(printf '%s' "$J2" | jq -r '.totals.priest.blocks') (want 1)"
printf '%s' "$J2" | jq -e '.sessions[] | select(.handed_over == false)' >/dev/null 2>&1 \
  && ok "the row carries handed_over=false so a reader can tell why" || bad "handed_over flag missing"
# Captured before grepping, not piped: `grep -q` closes the pipe on its first
# match, and under `pipefail` the command's SIGPIPE becomes the pipeline's status
# — which fails a test whose assertion actually passed.
tbl="$("$PT" --repo "$CLONE_ABS" 2>/dev/null)"
printf '%s' "$tbl" | grep -q '1\*' \
  && ok "the human-readable table marks it with *" || bad "no * marker on the open row"
# The text path computes its own totals, separately from --json. Asserting only on
# --json left the exclusion unheld on the half a human actually reads — a surviving
# mutation found exactly that, so both paths are pinned here.
printf '%s' "$tbl" | grep -q 'over 1 dispatch:' \
  && ok "the text path excludes the un-closed dispatch from its rate line too" \
  || bad "text rate line: $(printf '%s' "$tbl" | grep -o 'over .* dispatch.*:')"

# --- session E: several dispatches, only some of them closed ----------------
# The counters are per SESSION, not per dispatch, so one un-closed window taints
# the whole row however many siblings closed. A session-wide "a handover was seen"
# flag reported such a row as clean and admitted every one of its dispatches to
# the rates — found in the live corpus, where a 3-dispatch session was let in on
# one handover. The flag is `closed == dispatches`, and this pins it.
E="$TDIR/eeeeeeee-0000-0000-0000-000000000000.jsonl"
{
  txt "◇ priest · dispatch run-4 — \"first\""
  tool Bash
  txt "▶ priest · handing over — child 1 of 1"
  tool Bash
  txt "◇ priest · dispatch run-5 — \"second, abandoned\""
  tool Bash; tool Bash; tool Bash
  txt "Unrelated work for the rest of the session."
} > "$E"

JE="$("$PT" --repo "$CLONE_ABS" --json 2>/dev/null)"
er() { printf '%s' "$JE" | jq -r ".sessions[] | select(.session|startswith(\"eeeeeeee\")) | $1"; }
[ "$(er '.dispatches')" = "2" ] && [ "$(er '.closed')" = "1" ] \
  && ok "a partly-closed session reports closed < dispatches" \
  || bad "closed/dispatches = $(er '.closed')/$(er '.dispatches') (want 1/2)"
[ "$(er '.handed_over')" = "false" ] \
  && ok "one handover does NOT mark a multi-dispatch session closed" \
  || bad "partly-closed session admitted as handed_over=true"
[ "$(printf '%s' "$JE" | jq -r '.totals.dispatches')" = "1" ] \
  && ok "…so none of its dispatches reach the rates" \
  || bad "totals.dispatches = $(printf '%s' "$JE" | jq -r '.totals.dispatches') (want 1)"

# --- session F: the ABANDONED dispatch comes FIRST --------------------------
# Order matters, and session E alone does not prove it. There the abandoned
# dispatch is last, so a session-wide "did any handover happen" flag ends false
# and agrees with `closed == dispatches` by luck — a mutation reverting to the
# session-wide flag survived E. Put the abandoned window FIRST and the two
# disagree: the flag says true (a handover did happen, later), the count says
# 1 of 2. This is also the shape that actually contaminates, since the orphaned
# window's counts run until the NEXT dispatch reopens it.
F="$TDIR/ffffffff-0000-0000-0000-000000000000.jsonl"
{
  txt "◇ priest · dispatch run-6 — \"abandoned first\""
  tool Bash; tool Bash
  txt "◇ priest · dispatch run-7 — \"then a clean one\""
  tool Bash
  txt "▶ priest · handing over — child 1 of 1"
  tool Bash
} > "$F"

JF="$("$PT" --repo "$CLONE_ABS" --json 2>/dev/null)"
fr() { printf '%s' "$JF" | jq -r ".sessions[] | select(.session|startswith(\"ffffffff\")) | $1"; }
[ "$(fr '.dispatches')" = "2" ] && [ "$(fr '.closed')" = "1" ] \
  && ok "abandoned-first session counts 1 closed of 2" \
  || bad "closed/dispatches = $(fr '.closed')/$(fr '.dispatches') (want 1/2)"
[ "$(fr '.handed_over')" = "false" ] \
  && ok "a later handover does not retroactively close an earlier abandoned window" \
  || bad "abandoned-first session admitted as handed_over=true"

# --- session C: no dispatch at all ------------------------------------------
# Skipped entirely rather than reported as a clean zero: it was not a dispatch,
# and a zero row would sit in the denominator and halve every rate.
C="$TDIR/cccccccc-0000-0000-0000-000000000000.jsonl"
{ txt "Just a normal session."; tool Bash; tool Bash; } > "$C"
# Asserted by absence of THIS session rather than by a total row count: a count
# breaks every time a fixture is added above, which is a test that fails for a
# reason unrelated to what it checks.
[ "$("$PT" --repo "$CLONE_ABS" --json 2>/dev/null \
      | jq -r '.sessions | map(select(.session|startswith("cccccccc"))) | length')" = "0" ] \
  && ok "a session with no dispatch is skipped, not counted as a clean zero" \
  || bad "non-dispatch session leaked into the rows"

# --- malformed input --------------------------------------------------------
# These files are appended to live; the newest is usually mid-write. A partial
# line must drop, not take the whole read down.
D="$TDIR/dddddddd-0000-0000-0000-000000000000.jsonl"
{
  txt "◇ priest · dispatch run-3 — \"live file\""
  printf '{"timestamp":"2026-09-12T10:00:00Z","message":{"role":"assis\n'
  printf 'not json at all\n'
  tool Bash
  txt "▶ priest · handing over — child 1 of 1"
} > "$D"
out="$("$PT" --repo "$CLONE_ABS" --json 2>/dev/null)"; rc=$?
[ "$rc" = "0" ] && printf '%s' "$out" | jq -e '.totals' >/dev/null 2>&1 \
  && ok "a truncated line drops without failing the read" || bad "malformed line broke the read (rc=$rc)"
[ "$(printf '%s' "$out" | jq -r '.sessions | map(select(.session|startswith("dddddddd"))) | length')" = "1" ] \
  && ok "the session with the bad line is still measured" || bad "session with bad line was dropped entirely"

# --- read-only --------------------------------------------------------------
# Measuring how noisy a run was must not add rows to the calibration corpus, or
# the corpus would count how often you looked — the same rule priest-pending has.
snapshot() { find "$HOME" "$CLONE_ABS" -type f 2>/dev/null | sort | while IFS= read -r x; do
             printf '%s ' "$x"; wc -c < "$x" | tr -d ' '; printf ' '; cksum < "$x"; done; }
before="$(snapshot)"
"$PT" --repo "$CLONE_ABS" >/dev/null 2>&1
"$PT" --repo "$CLONE_ABS" --json >/dev/null 2>&1
after="$(snapshot)"
[ "$before" = "$after" ] && ok "read-only: nothing created OR modified under \$HOME or the clone" || bad "the command wrote something"

# --- the error log stays empty on a successful run --------------------------
# The command installs the shared ERR trap like every other bin/ command, and that
# made a latent bash detail expensive: `read -d ''` returns 1 at EOF, which is
# every time for a heredoc, so an unguarded one tripped the trap and wrote a FALSE
# failure row — carrying the whole jq program as the failing command — on every
# invocation. A poisoned error log is worse than no error log: it is the instrument
# used to find real failures, and a per-run false positive buries them.
ELOG="$TMP/errors.jsonl"
( PRIEST_ERROR_LOG="$ELOG" "$PT" --repo "$CLONE_ABS" >/dev/null 2>&1 )
( PRIEST_ERROR_LOG="$ELOG" "$PT" --repo "$CLONE_ABS" --json >/dev/null 2>&1 )
rows=0; [ -f "$ELOG" ] && rows="$(grep -c . "$ELOG" 2>/dev/null || echo 0)"
[ "$rows" = "0" ] && ok "a successful run records no error row" \
  || bad "$rows error row(s) recorded on a clean run"

# --- failure modes ----------------------------------------------------------
"$PT" --repo "$TMP/nope" >/dev/null 2>&1; [ $? = 2 ] && ok "missing clone exits 2" || bad "missing clone did not exit 2"
"$PT" --repo "$CLONE_ABS" --sessions abc >/dev/null 2>&1; [ $? = 2 ] && ok "--sessions non-numeric exits 2" || bad "--sessions abc accepted"
"$PT" --repo "$CLONE_ABS" --bogus >/dev/null 2>&1; [ $? = 2 ] && ok "unknown flag exits 2" || bad "unknown flag accepted"
"$PT" --repo "$CLONE_ABS" >/dev/null 2>&1; [ $? = 0 ] && ok "a noisy corpus still exits 0 — a report, not a gate" || bad "non-zero exit on a noisy corpus"

EMPTY="$TMP/empty"; mkdir -p "$EMPTY/.x"; mkdir -p "$HOME/.claude/projects/$(printf '%s' "$(cd "$EMPTY" && pwd -P)" | tr '/.' '--')"
emptyout="$("$PT" --repo "$EMPTY" 2>&1)"; printf '%s' "$emptyout" | grep -q 'n=0' && ok "an empty corpus reports n=0, never a zero" || bad "empty corpus did not say n=0"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" = "0" ]
