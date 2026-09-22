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
# The `[,:]` is because the line gained a `, read across N transcript directories`
# clause when worktree slugs became a second source. What this case is about is the
# COUNT — that the un-closed dispatch is excluded — so the pattern pins `1` and
# tolerates whatever follows the noun.
printf '%s' "$tbl" | grep -qE 'over 1 dispatch[,:]' \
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

# --- the worktree merge ------------------------------------------------------
# WHY THESE EXIST. A dispatched run moves into `.claude/worktrees/<branch>`, and the
# CLI keys its transcript directory on the working directory — so the session that
# carries the dispatch lands under the WORKTREE's slug. Read from the clone, this
# command reported `n=0` on every real dispatch it was built to measure, and the
# suite above was fully green throughout, because every fixture here is a single
# directory. That is the same shape as the seven prose-only failures this file's
# header describes: green over a claim nothing examined.
#
# THE FIXTURE IS A REAL GIT CLONE WITH A REAL LINKED WORKTREE. A stub would test
# the parser rather than the enumeration, and the enumeration is the whole change.
# The non-git `$CLONE` above is deliberately left non-git — it is what holds the
# fail-open guard, since an unguarded `git` in a non-repo exits 128, trips the ERR
# trap and writes a false error row (the "no error row" case above would catch it).

GC="$TMP/gitclone"; mkdir -p "$GC"
git -C "$GC" init -q 2>/dev/null
git -C "$GC" -c user.email=t@t -c user.name=t commit -q --allow-empty -m init 2>/dev/null
git -C "$GC" worktree add -q "$GC/.claude/worktrees/wt" -b wt 2>/dev/null
GC_ABS="$(cd "$GC" && pwd -P)"
WT_ABS="$(cd "$GC/.claude/worktrees/wt" 2>/dev/null && pwd -P)"

if [ -z "$WT_ABS" ]; then
  bad "fixture: could not create a git clone with a linked worktree — the merge cases did not run"
else
  slug() { printf '%s/.claude/projects/%s' "$HOME" "$(printf '%s' "$1" | tr '/.' '--')"; }
  GC_TDIR="$(slug "$GC_ABS")"; WT_TDIR="$(slug "$WT_ABS")"
  mkdir -p "$GC_TDIR" "$WT_TDIR"

  disp() { { txt "◇ priest · dispatch $1 — \"t\""; tool Bash
             txt "▶ priest · handing over — child 1 of 1"; tool Bash; } > "$2"; }
  disp run-clone "$GC_TDIR/11111111-0000-0000-0000-000000000000.jsonl"
  disp run-wtree "$WT_TDIR/22222222-0000-0000-0000-000000000000.jsonl"

  # The pre-change command, from git, run against the IDENTICAL fixture — same
  # --repo, same $HOME, same files. Without that parity the baseline would prove
  # nothing about this change.
  #
  # PINNED TO A LITERAL SHA, NOT `HEAD`, and that is the whole point of the line.
  # `git show HEAD:bin/priest-transcript` read as the pre-change file only while
  # the change was uncommitted. The moment it lands, `HEAD` carries the fix, the
  # extracted "baseline" becomes byte-identical to the command under test, and this
  # case starts asserting that the new code reads 1 — failing forever on main, for
  # a reason that has nothing to do with the behaviour. A baseline that moves is
  # not a baseline. `$BASE` is the commit this branch forked from, so the file it
  # names is the pre-change file for good.
  BASE=92f82be064b8a1cbaa0f7056a451ccb3956d8144
  #
  # STAGED WITH A SIBLING `lib/`, which is not fussiness either. The command
  # resolves its library as `$(dirname $0)/../lib/priest-lib.sh`, so a copy dropped
  # in a bare temp directory cannot source it and writes two shell errors to
  # stderr — and the AC3 case below compares stderr between the two binaries, so a
  # mis-sited baseline reports a divergence that is an artifact of the staging
  # rather than a fact about the change.
  mkdir -p "$TMP/head/bin"
  ln -sfn "$REPO/lib" "$TMP/head/lib"
  OLD="$TMP/head/bin/priest-transcript"
  git -C "$REPO" show "$BASE:bin/priest-transcript" > "$OLD" 2>/dev/null && chmod +x "$OLD"

  # AC2 — both slugs are read, and the assertion fails before the change.
  n_new="$("$PT" --repo "$GC_ABS" --json 2>/dev/null | jq -r '.totals.dispatches')"
  [ "$n_new" = "2" ] && ok "worktree merge: a clone and its worktree are both read (2 dispatches)" \
    || bad "worktree merge: read $n_new dispatches from the clone+worktree fixture (want 2)"

  if [ -s "$OLD" ]; then
    n_old="$("$OLD" --repo "$GC_ABS" --json 2>/dev/null | jq -r '.totals.dispatches')"
    [ "$n_old" = "1" ] && ok "worktree merge: the pre-change command reads only 1 — the case fails before the fix" \
      || bad "polarity: pre-change command read $n_old (want 1) — the new case would have passed before the change"
  else
    bad "polarity: could not extract $BASE:bin/priest-transcript, so the baseline was never checked"
  fi

  # AC7 — the same directory reached twice is counted once. `git worktree list` run
  # from inside a linked worktree returns that worktree too, so its slug arrives
  # both as the --repo-derived one and as an enumerated one.
  n_wt="$("$PT" --repo "$WT_ABS" --json 2>/dev/null | jq -r '.totals.dispatches')"
  [ "$n_wt" = "2" ] && ok "--repo pointed at the worktree reads the same 2, not doubled" \
    || bad "--repo at the worktree read $n_wt (want 2) — a directory was counted twice or dropped"

  # AC5 — --sessions N is the N globally newest ACROSS directories, not N per
  # directory. Two invocations of `ls -t` piped together would satisfy the wording
  # and violate the fact, so the ordering is asserted by which ids survive.
  disp run-third "$GC_TDIR/33333333-0000-0000-0000-000000000000.jsonl"
  touch -t 202609100900 "$GC_TDIR/11111111-0000-0000-0000-000000000000.jsonl"
  touch -t 202609121100 "$WT_TDIR/22222222-0000-0000-0000-000000000000.jsonl"
  touch -t 202609131200 "$GC_TDIR/33333333-0000-0000-0000-000000000000.jsonl"
  ids="$("$PT" --repo "$GC_ABS" --sessions 2 --json 2>/dev/null | jq -r '.sessions[].session' | sort | tr '\n' ' ')"
  [ "$ids" = "22222222 33333333 " ] \
    && ok "--sessions 2 returns the two globally newest across both directories" \
    || bad "--sessions 2 returned '$ids' (want '22222222 33333333 ') — ordering is per-directory"

  # AC4 — read-only, re-checked with worktree enumeration in play. This runs HERE,
  # before AC6 removes the transcript directories, and it snapshots `$GC_ABS` as
  # well as $HOME and the non-git clone. Both details ARE the case. The earlier
  # read-only check at the top of this file covers only the single-directory path;
  # and a version of this one placed after AC6's `rm -rf` fell out at the
  # `n=0 — no transcripts` branch without ever reaching the fold, the temp file or
  # --sample, so it snapshotted a run that had done nothing. It also has to watch
  # the git clone itself — that is the one directory whose enumeration this case
  # exists to exercise, and the one the original snapshot roots could not see.
  snapshot2() { find "$HOME" "$CLONE_ABS" "$GC_ABS" -type f 2>/dev/null | sort | while IFS= read -r x; do
                printf '%s ' "$x"; wc -c < "$x" | tr -d ' '; printf ' '; cksum < "$x"; done; }
  before2="$(snapshot2)"
  "$PT" --repo "$GC_ABS" >/dev/null 2>&1
  "$PT" --repo "$WT_ABS" --json >/dev/null 2>&1
  "$PT" --repo "$GC_ABS" --sample >/dev/null 2>&1
  [ "$before2" = "$(snapshot2)" ] && ok "read-only holds with worktree enumeration in play" \
    || bad "the command wrote something once worktrees were enumerated"

  # AC8 — the directory count is visible. It is the one mechanism three separate
  # failures rest on: a fail-open enumeration silently reading one directory (so
  # the fixed defect returns invisibly), the same directory counted twice, and
  # "the N most recent sessions" now spanning directories the reader did not name.
  # Nothing else here pins it — the loosened grep near the top of this file merely
  # TOLERATES the clause, which is not the same as requiring it.
  "$PT" --repo "$GC_ABS" 2>/dev/null | grep -q 'read across 2 transcript directories:' \
    && ok "the reading names how many directories it covered" \
    || bad "the directory count is missing from the text reading"
  [ "$("$PT" --repo "$GC_ABS" --json 2>/dev/null | jq -r '.directories')" = "2" ] \
    && ok "--json carries the directory count too" || bad "--json has no usable .directories"

  # The error log, on the GIT half. The case near the top of this file runs against
  # the non-git clone, which exercises only the fail-open branch — so the path where
  # `priest_git` SUCCEEDS, both `while … <<<` loops run, the `for "$d"/*.jsonl` glob
  # runs against a directory that may hold no `.jsonl`, and `grep -c .` runs was
  # asserted by nothing. That is the exact class the ERR trap makes dangerous: a
  # non-zero exit outside a conditional writes a false row on a command whose
  # contract is that it writes nothing. The design comments in `bin/priest-transcript`
  # are written around this hazard; this is the assertion that keeps them true.
  #
  # The empty-glob half is NOT covered here, and saying so is the point. A worktree
  # with no transcript directory is filtered out by `[ -d "$d" ]` before the glob
  # loop is ever reached, so a registered-but-unused worktree cannot produce an
  # empty glob. The coverage is real and comes from the `n=0` cases below, where
  # both directories exist and their `*.jsonl` are removed. Two earlier attempts to
  # claim it here were both wrong in the same way — first a stray `mkdir` that was
  # never a candidate, then a comment asserting a mechanism the `[ -d ]` filter
  # rules out — which is the same defect twice, moved from the code into the prose.
  GELOG="$TMP/git-errors.jsonl"
  ( PRIEST_ERROR_LOG="$GELOG" "$PT" --repo "$GC_ABS" >/dev/null 2>&1 )
  ( PRIEST_ERROR_LOG="$GELOG" "$PT" --repo "$WT_ABS" --json >/dev/null 2>&1 )
  ( PRIEST_ERROR_LOG="$GELOG" "$PT" --repo "$GC_ABS" --totals >/dev/null 2>&1 )
  grows=0; [ -f "$GELOG" ] && grows="$(grep -c . "$GELOG" 2>/dev/null || echo 0)"
  [ "$grows" = "0" ] && ok "the git enumeration path records no error row either" \
    || bad "$grows error row(s) recorded on a clean run over a real git clone"

  # AC6 — exit 2 is for nothing readable anywhere, not for the clone's own
  # directory being absent. That state IS the reported defect's shape.
  rm -rf "$GC_TDIR"
  "$PT" --repo "$GC_ABS" --json >/dev/null 2>&1
  [ $? = 0 ] && ok "a clone with no directory of its own still reports its worktree's" \
    || bad "absent clone directory exited non-zero although the worktree's directory exists"
  n_only_wt="$("$PT" --repo "$GC_ABS" --json 2>/dev/null | jq -r '.totals.dispatches')"
  [ "$n_only_wt" = "1" ] && ok "…and reports the worktree's 1 dispatch" \
    || bad "worktree-only read gave $n_only_wt (want 1)"
  # The multi-directory n=0 line, with the CLONE'S OWN directory absent — the state
  # AC6 above establishes is real. An earlier version printed `NDIRS-1` worktree
  # directories beside the clone's own path, which assumed that path was always one
  # of the directories read: here it is not, so the count was short by one and the
  # message named a directory the command had never opened. Both slugs exist and
  # both are empty, so two directories are read and neither holds a transcript.
  mkdir -p "$GC_TDIR" "$WT_TDIR"
  rm -f "$GC_TDIR"/*.jsonl "$WT_TDIR"/*.jsonl
  n0="$("$PT" --repo "$GC_ABS" 2>&1)"
  printf '%s' "$n0" | grep -q 'no transcripts in the 2 directories read' \
    && ok "the multi-directory n=0 line counts what was read, not what was guessed" \
    || bad "multi-directory n=0 line reads: $n0"

  # …and the SINGLE-directory arm, with the clone's own slug absent. This is the
  # variant the case above cannot reach — it creates both slugs, so it only ever
  # lands on the `>1` arm — and it is where the first two attempts at this message
  # both went wrong: the arm printed `$TDIR` unconditionally, so with one worktree
  # directory read and the clone's own missing it named a directory it had never
  # opened. Three lines, and they are the difference between the message being
  # checked and merely being rewritten.
  rm -rf "$GC_TDIR"
  n1="$("$PT" --repo "$GC_ABS" 2>&1)"
  printf '%s' "$n1" | grep -q "no transcripts in $WT_TDIR" \
    && ok "the single-directory n=0 line names the directory actually read" \
    || bad "single-directory n=0 line reads: $n1"
  rm -rf "$WT_TDIR"

  "$PT" --repo "$GC_ABS" >/dev/null 2>&1
  [ $? = 2 ] && ok "no candidate directory at all still exits 2" || bad "nothing readable did not exit 2"
fi

# AC3 — the no-dispatch path is byte-identical to the pre-change command, on all
# THREE streams. stdout alone would not see a `git` failure written to stderr,
# which is exactly how the fail-open guard could break without this noticing.
UNCH="$TMP/unchanged"; mkdir -p "$UNCH"
UNCH_ABS="$(cd "$UNCH" && pwd -P)"
UNCH_TDIR="$HOME/.claude/projects/$(printf '%s' "$UNCH_ABS" | tr '/.' '--')"; mkdir -p "$UNCH_TDIR"
{ txt "Just a normal session."; tool Bash; } > "$UNCH_TDIR/eeeeeeee-0000-0000-0000-000000000000.jsonl"

# `cap` returns a CHECKSUM of each stream, not its text. `$(cat …)` strips trailing
# newlines, so a divergence that was only a trailing newline would have compared
# equal — a comparison the word "byte-identical" does not license. The readable
# form is kept separately for the exact-message assertion below, where the message
# is pinned as a literal anyway.
cap() { "$1" --repo "$UNCH_ABS" >"$TMP/o" 2>"$TMP/e"
        printf '%s|%s|%s' "$?" "$(cksum < "$TMP/o")" "$(cksum < "$TMP/e")"; }
capout() { "$1" --repo "$UNCH_ABS" >"$TMP/o2" 2>"$TMP/e2"
           printf '%s|%s|%s' "$?" "$(cat "$TMP/o2")" "$(cat "$TMP/e2")"; }
new_txt="$(capout "$PT")"
[ "$new_txt" = "0|priest-transcript: n=0 — no dispatched runs in the 1 most recent sessions|" ] \
  && ok "no dispatched run: exact message, empty stderr, exit 0" \
  || bad "no-dispatch output changed: '$new_txt'"
# The `else bad` is the case, not politeness. `$OLD` is staged inside the fixture
# block above, so if that block never ran — or the `git show` failed — this whole
# assertion would vanish and the suite would still report green, having silently
# stopped checking the thing it names. The AC2 polarity case fails loudly for the
# same reason; this one used to fail open.
if [ -s "$TMP/head/bin/priest-transcript" ]; then
  new_cap="$(cap "$PT")"
  [ "$new_cap" = "$(cap "$TMP/head/bin/priest-transcript")" ] \
    && ok "no dispatched run: stdout, stderr and exit are byte-identical to the pre-change command" \
    || bad "no-dispatch behaviour diverged from the pre-change command"
else
  bad "could not stage the pre-change binary, so the unchanged-output comparison never ran"
fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" = "0" ]
