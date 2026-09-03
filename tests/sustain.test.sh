#!/usr/bin/env bash
# sustain.test.sh — priest-sustain actually locates a run and prints where to go.
#
# THE DEFECT THIS COVERS. `priest-sustain` is the command five others name as the
# user's next step (`priest-attach`, `priest-withhold`, `priest-amend`,
# `priest-reconcile`, and `priest-dispatch`'s own header). It had never completed
# a single non-dry-run invocation, in any layout, since its first commit:
#
#   1. it recovered the worktree with `dirname "$(dirname "$STATE_FILE")"`. State
#      lives at `<worktree>/<run-root>/<run-id>/STATE.json`, the run root is one
#      or two components and a run id is a branch name that usually carries a
#      slash — so the strip is three to five deep and was always two. It landed
#      inside the run store every time, the `.git` check failed, and the command
#      died before printing anything;
#   2. it searched only the invoking directory, so every run in a sibling
#      worktree reported "not found" on a clone holding dozens;
#   3. `--dry-run` returned before any validation, so the ONE path that reported
#      success printed a directory that did not exist and exited 0.
#
# WHY THIS FILE HAD TO EXIST. The only prior coverage was in
# tests/lifecycle-skills.test.sh: the file is executable, and `--help` exits 0.
# Neither runs the locate path, which is how three defects survived every release.
#
# WHAT IT DELIBERATELY DOES NOT DO. It never reads or writes a real run. Every
# fixture is a throwaway clone under `mktemp -d`, removed on EXIT. A test that
# pointed at this machine's own `.priest/crusher/` would pass or fail on which
# runs happened to be lying around.
#
# THE TRAP IT IS WRITTEN AGAINST. Commit 331342b fixed this same class of bug in
# `priest-attach` and recorded how the suite had agreed with it: "tests/attach.
# test.sh wrote its fixture to the same wrong path the code read, so test and
# code shared one misconception and the tests passed green over a defect no real
# run survived." So the fixtures here are built from the LAYOUT — a real linked
# worktree, a real slashed branch, state at `<wt>/<root>/<branch>/STATE.json` —
# and never from what the implementation happens to look for. Both run roots are
# covered because the resolver supports both.
#
# Usage: bash tests/sustain.test.sh

set -uo pipefail

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
BIN="$REPO/bin"
SUSTAIN="$BIN/priest-sustain"

command -v jq  >/dev/null 2>&1 || { echo "SKIP: jq not installed";  exit 0; }
command -v git >/dev/null 2>&1 || { echo "SKIP: git not installed"; exit 0; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
# Never through the real config or the real error log — a suite that provokes
# refusals into the instrument measures itself. Same reason tests/run-all.sh
# diverts the first.
export PRIEST_CONFIG=/dev/null
export PRIEST_ERROR_LOG="$TMP/errors.jsonl"

pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }
check(){ if [ "$2" = "$3" ]; then ok "$1 ($3)"; else bad "$1 — want '$3', got '$2'"; fi; }
has()  { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1 — '$3' absent from output" ;; esac; }
hasnt(){ case "$2" in *"$3"*) bad "$1 — '$3' present and should not be" ;; *) ok "$1" ;; esac; }

phys() { (cd -P "$1" && pwd); }
# The path the command PRINTS for the human, pulled out of its own output rather
# than recomputed — a test that recomputes it asserts its own arithmetic.
printed_worktree() { printf '%s\n' "$1" | sed -n 's/^  Worktree: *//p' | head -1; }
printed_cd()       { printf '%s\n' "$1" | sed -n "s/^  cd '\(.*\)'$/\1/p" | head -1; }

# --- fixture: one clone, three linked worktrees, both run roots ---------------
# Deliberately built to the layout, not to the implementation. `git -c` supplies
# an identity so the fixture does not depend on the machine's git config.
CLONE="$TMP/clone"
git init -q "$CLONE"
git -C "$CLONE" -c user.email=t@example.invalid -c user.name=t \
    commit -q --allow-empty -m init

mk_run() {  # <worktree-dir> <branch> <run-root> <state-json>
  git -C "$CLONE" worktree add -q -b "$2" "$1" >/dev/null 2>&1 || return 1
  mkdir -p "$1/$3/$2"
  printf '%s\n' "$4" > "$1/$3/$2/STATE.json"
}

mk_run "$TMP/wt-new"    "feat/alpha-run"  ".priest/crusher" \
  '{"phase":"review","expected_next_action":"auto-continue","title":"alpha"}'
mk_run "$TMP/wt-legacy" "fix/legacy-run"  ".crusher" \
  '{"phase":"handover","expected_next_action":"user-push-prompt","title":"legacy"}'

WT_NEW="$(phys "$TMP/wt-new")"; WT_LEGACY="$(phys "$TMP/wt-legacy")"

# --- 0. self-check: the fixture is what the test thinks it is -----------------
# A fixture that silently failed to build makes every assertion below compare
# empty against empty and report agreement it never checked.
check "self-check: the new-root state file exists at the layout path" \
  "$([ -f "$WT_NEW/.priest/crusher/feat/alpha-run/STATE.json" ] && echo yes)" "yes"
check "self-check: the legacy-root state file exists at the layout path" \
  "$([ -f "$WT_LEGACY/.crusher/fix/legacy-run/STATE.json" ] && echo yes)" "yes"
RID_SAMPLE="feat/alpha-run"
check "self-check: the run ids contain a slash" \
  "$([ "${RID_SAMPLE%%/*}" != "$RID_SAMPLE" ] && echo yes)" "yes"
check "self-check: each fixture worktree is checked out on its run's branch" \
  "$(git -C "$WT_NEW" branch --show-current)" "feat/alpha-run"
[ "$fail" -eq 0 ] || { printf '\n%d passed, %d failed\n' "$pass" "$fail"; exit 1; }

# --- 1. AC1 — found from a checkout that is NOT the run's worktree ------------
for spec in "feat/alpha-run|$WT_NEW|.priest/crusher" "fix/legacy-run|$WT_LEGACY|.crusher"; do
  RID="${spec%%|*}"; rest="${spec#*|}"; WANT="${rest%%|*}"; ROOT="${rest##*|}"
  OUT="$(cd "$CLONE" && "$SUSTAIN" "$RID" 2>&1)"; RC=$?
  check "AC1 [$ROOT] exits 0 from the clone's main tree, with no --worktree" "$RC" "0"
  check "AC1 [$ROOT] the reported worktree is the one holding the run" \
    "$(printed_worktree "$OUT")" "$WANT"
  check "AC1 [$ROOT] the printed cd path is that worktree" \
    "$(printed_cd "$OUT")" "$WANT"
done

# --- 2. AC2 — from inside the run's own worktree, the final block is reached --
# That block was unreachable on every non-dry-run path before this fix.
OUT="$(cd "$WT_NEW" && "$SUSTAIN" feat/alpha-run 2>&1)"; RC=$?
check "AC2 exits 0 from inside the run's own worktree" "$RC" "0"
has "AC2 reaches the final block the command exists to print" "$OUT" "To resume this run"
CD="$(printed_cd "$OUT")"
check "AC2 the printed path is a git worktree (holds a .git entry)" \
  "$([ -n "$CD" ] && [ -e "$CD/.git" ] && echo yes)" "yes"

# --- 3. AC3 — dry-run and the real invocation agree, and the path exists ------
# Defect 3 was that dry-run exited 0 while reporting a directory that did not
# exist, so the check is equality-and-existence, never an exit code.
DRY="$(cd "$CLONE" && "$SUSTAIN" feat/alpha-run --dry-run 2>&1)"
REAL="$(cd "$CLONE" && "$SUSTAIN" feat/alpha-run 2>&1)"
DW="$(printed_worktree "$DRY")"; RW="$(printed_worktree "$REAL")"
check "AC3 --dry-run reports the same worktree as the real invocation" "$DW" "$RW"
check "AC3 the reported worktree exists on disk" \
  "$([ -n "$DW" ] && [ -d "$DW" ] && echo yes)" "yes"
hasnt "AC3 --dry-run prints no resume commands" "$DRY" "To resume this run"

# --- 4. AC5 — it PRINTS the resume commands, it does not RUN them -------------
# A `claude` that would be loud if executed. The command must stay a locator:
# priest does not control the run, and a locator that started one would be
# claiming an authority the header explicitly disclaims.
mkdir -p "$TMP/shim"
SENTINEL="$TMP/claude-was-executed"
printf '#!/bin/sh\ntouch "%s"\nexit 42\n' "$SENTINEL" > "$TMP/shim/claude"
chmod +x "$TMP/shim/claude"
OUT="$(cd "$CLONE" && PATH="$TMP/shim:$PATH" "$SUSTAIN" feat/alpha-run 2>&1)"; RC=$?
check "AC5 exits 0 with a hostile claude first on PATH" "$RC" "0"
has  "AC5 prints the cd line as text"       "$OUT" "cd '"
# The expected string is ASSEMBLED, never written as a literal — and so is the
# line it checks, over in bin/priest-sustain. tests/no-silent-invocation.test.sh
# statically sweeps this repo for `claude` followed by `-p`, because priest must
# never start a run; a static sweep cannot tell an assertion about the text from
# an invocation of it. Do not "tidy" either side back into one string: that
# reintroduces a false positive in the guard that protects the whole project's
# central promise.
RESUME_CMD="claude"
has  "AC5 prints the resume command as text" "$OUT" "$RESUME_CMD -p"
check "AC5 never executed it" "$([ -e "$SENTINEL" ] && echo ran || echo no)" "no"

# --- 5. AC6 — the shipped help matches the parser, and the contract stands ----
HELP="$("$SUSTAIN" --help 2>&1)"; RC=$?
check "AC6 --help exits 0" "$RC" "0"
# Every flag the argument parser accepts, read OUT OF THE PARSER rather than
# listed here — a second copy of the list is the drift this checks for.
PARSER_FLAGS="$(sed -n '/^while \[ \$# -gt 0 \]/,/^done$/p' "$SUSTAIN" \
                | sed -n 's/^[[:space:]]*\(--[a-z-]*\))/\1/p' | sort -u)"
check "AC6 self-check: flags were extracted from the parser" \
  "$([ -n "$PARSER_FLAGS" ] && echo yes)" "yes"
for f in $PARSER_FLAGS; do has "AC6 --help documents $f" "$HELP" "$f"; done
has "AC6 the header still disclaims resuming" \
  "$(cat "$SUSTAIN")" "IT DOES NOT RESUME ANYTHING"
# The two claims the docs make about this command, kept true by the above:
# docs/FLOW.md — "It does not resume anything"; README.md — it is still listed.
has "AC6 docs/FLOW.md's claim still holds of the shipped command" \
  "$(cat "$REPO/docs/FLOW.md")" "It does not resume anything"
has "AC6 README.md still lists the command" \
  "$(cat "$REPO/README.md")" "bin/priest-sustain"

# --- 6. AC7 — an ambiguous id is refused, unless you are standing in one ------
# Real case on a live clone: one worktree holds state for two different runs, and
# a pruned worktree leaves a residual third. Picking one silently is the same
# quiet wrong answer as defect 3, so the command names the candidates instead.
mk_run "$TMP/wt-dup-a" "feat/dup-run" ".priest/crusher" \
  '{"phase":"review","expected_next_action":"auto-continue","title":"dup-a"}'
git -C "$CLONE" worktree add -q -b feat/dup-other "$TMP/wt-dup-b" >/dev/null 2>&1
mkdir -p "$TMP/wt-dup-b/.priest/crusher/feat/dup-run"
printf '%s\n' '{"phase":"review","expected_next_action":"auto-continue","title":"dup-b"}' \
  > "$TMP/wt-dup-b/.priest/crusher/feat/dup-run/STATE.json"
WT_DUP_A="$(phys "$TMP/wt-dup-a")"; WT_DUP_B="$(phys "$TMP/wt-dup-b")"

OUT="$(cd "$CLONE" && "$SUSTAIN" feat/dup-run 2>&1)"; RC=$?
check "AC7a refuses an ambiguous id (exit non-zero)" "$([ "$RC" -ne 0 ] && echo yes)" "yes"
has   "AC7a names the first candidate"  "$OUT" "$WT_DUP_A"
has   "AC7a names the second candidate" "$OUT" "$WT_DUP_B"
has   "AC7a names the disambiguator"    "$OUT" "--worktree"
hasnt "AC7a picks nothing"              "$OUT" "To resume this run"

OUT="$(cd "$WT_DUP_A" && "$SUSTAIN" feat/dup-run 2>&1)"; RC=$?
check "AC7b standing in one candidate resolves to it, no refusal" "$RC" "0"
check "AC7b resolves to the worktree you are standing in" "$(printed_cd "$OUT")" "$WT_DUP_A"

# --worktree still disambiguates, which is what the refusal points the user at.
OUT="$(cd "$CLONE" && "$SUSTAIN" feat/dup-run --worktree "$WT_DUP_A" 2>&1)"; RC=$?
check "AC7c --worktree resolves the ambiguity the refusal names" "$RC" "0"
check "AC7c --worktree selects the named worktree" "$(printed_cd "$OUT")" "$WT_DUP_A"

# WHY ONLY ONE CANDIDATE IS EVER RESUMABLE, and why that is not this fix's job.
# git forbids two worktrees on one branch, so a second holder of the same run id
# is always RESIDUAL — state left under a worktree checked out on some other
# branch. Naming it with --worktree reaches the branch check and is refused. That
# check is a known follow-up (bin/priest-sustain, "Branch mismatch"), parked
# because no acceptance criterion covers it and the ask does not name it. It is
# asserted here so the behaviour is pinned rather than discovered later as a
# regression: before this change the same run died "Run not found" instead, so
# the fix MOVES the residual case between two refusals and creates neither.
OUT="$(cd "$CLONE" && "$SUSTAIN" feat/dup-run --worktree "$WT_DUP_B" 2>&1)"; RC=$?
check "a residual holder is refused, not resumed" "$([ "$RC" -ne 0 ] && echo yes)" "yes"
has   "the residual refusal names the branch mismatch" "$OUT" "Branch mismatch"

# --- 7. the refusals that must NOT have changed ------------------------------
OUT="$(cd "$CLONE" && "$SUSTAIN" feat/no-such-run 2>&1)"; RC=$?
check "a genuinely absent run still exits 1" "$RC" "1"
has   "a genuinely absent run keeps its message" "$OUT" "Run not found: feat/no-such-run"

# A run that is not paused is not resumable, and that is a different refusal.
mk_run "$TMP/wt-done" "chore/done-run" ".priest/crusher" \
  '{"phase":"done","expected_next_action":null,"title":"done"}'
OUT="$(cd "$CLONE" && "$SUSTAIN" chore/done-run 2>&1)"; RC=$?
check "a finished run is refused, not located" "$([ "$RC" -ne 0 ] && echo yes)" "yes"
has   "the finished-run refusal says why" "$OUT" "Run is not paused"

OUT="$(cd "$CLONE" && "$SUSTAIN" feat/alpha-run --worktree "$TMP/no-such-dir" 2>&1)"; RC=$?
check "--worktree pointing nowhere is refused" "$([ "$RC" -ne 0 ] && echo yes)" "yes"

# --- 8. the run's own state was never written to ------------------------------
# priest reads a run through a pointer and never writes it. If this command ever
# starts mutating state, this is where it shows up.
check "the command wrote nothing into the run's state" \
  "$(jq -r '.title' "$WT_NEW/.priest/crusher/feat/alpha-run/STATE.json")" "alpha"

# --- 9. a successful lookup files no defect candidates -----------------------
# GATE B, pass 1. Searching every worktree means probing worktrees that do not
# hold the run, and "this one does not have it" is the ordinary answer for almost
# all of them. The probe helper returned non-zero for each, was consumed in a bare
# assignment (not a condition context), and so tripped the ERR trap: one `err` row
# per non-matching worktree, 25 per successful invocation on the 26-worktree clone
# this was found on, zero at the base commit. errors.jsonl is a defect-tracking
# instrument and `priest-send --errors` ships it, with cwd and argv attached.
#
# The suite could not have caught it: diverting PRIEST_ERROR_LOG is what makes
# these tests hermetic, and nothing then looked at the file. So look at it.
errlog_lines() { [ -f "$PRIEST_ERROR_LOG" ] && wc -l < "$PRIEST_ERROR_LOG" | tr -d ' ' || echo 0; }
BEFORE="$(errlog_lines)"
OUT="$(cd "$CLONE" && "$SUSTAIN" feat/alpha-run 2>&1)"; RC=$?
AFTER="$(errlog_lines)"
check "a successful lookup still exits 0" "$RC" "0"
check "a successful lookup writes NO error rows" "$((AFTER - BEFORE))" "0"

# The refusals must keep recording, or this fix would have bought a clean log by
# blinding the instrument — which is the opposite of the point.
BEFORE="$(errlog_lines)"
(cd "$CLONE" && "$SUSTAIN" feat/no-such-run >/dev/null 2>&1)
AFTER="$(errlog_lines)"
check "a genuine refusal DOES still record one" "$([ "$AFTER" -gt "$BEFORE" ] && echo yes)" "yes"

# --- 10. the printed cd line survives the shell it is pasted into ------------
# GATE B, pass 1. The `cd` line is this command's entire product. It was wrapped
# in bare single quotes, so any apostrophe in the path produced an unpasteable
# line — and `~/Sergey's Runs/` is an ordinary directory name. The printf was
# unchanged by this run, but the final block was unreachable before it, so this
# is the first release in which the line can be printed at all.
APOS_WT="$TMP/Sergey's Runs/wt"
mkdir -p "$TMP/Sergey's Runs"
if mk_run "$APOS_WT" "feat/apos-run" ".priest/crusher" \
     '{"phase":"review","expected_next_action":"auto-continue","title":"apos"}'; then
  OUT="$(cd "$CLONE" && "$SUSTAIN" feat/apos-run 2>&1)"; RC=$?
  check "AC2/AC5 a path with an apostrophe still locates" "$RC" "0"
  CD_LINE="$(printf '%s\n' "$OUT" | grep '^  cd ' | head -1)"
  check "the emitted cd line parses as shell" \
    "$(printf '%s\n' "$CD_LINE" | bash -n 2>/dev/null && echo yes || echo no)" "yes"
  # and it must still name the right directory once the shell has unquoted it
  check "the emitted cd line round-trips to the real worktree" \
    "$(eval "$CD_LINE" 2>/dev/null && pwd -P)" "$(phys "$APOS_WT")"
else
  bad "fixture: could not create a worktree at a path containing an apostrophe"
fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
