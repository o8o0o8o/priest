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
# pointed at this machine's own `.priest/priest-crusher/` would pass or fail on which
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

command -v jq  >/dev/null 2>&1 || { echo "SKIP: jq not installed";  exit 77; }
command -v git >/dev/null 2>&1 || { echo "SKIP: git not installed"; exit 77; }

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

mk_run "$TMP/wt-new"    "feat/alpha-run"  ".priest/priest-crusher" \
  '{"phase":"review","expected_next_action":"auto-continue","title":"alpha"}'
mk_run "$TMP/wt-legacy" "fix/legacy-run"  ".crusher" \
  '{"phase":"handover","expected_next_action":"user-push-prompt","title":"legacy"}'

WT_NEW="$(phys "$TMP/wt-new")"; WT_LEGACY="$(phys "$TMP/wt-legacy")"

# --- 0. self-check: the fixture is what the test thinks it is -----------------
# A fixture that silently failed to build makes every assertion below compare
# empty against empty and report agreement it never checked.
check "self-check: the new-root state file exists at the layout path" \
  "$([ -f "$WT_NEW/.priest/priest-crusher/feat/alpha-run/STATE.json" ] && echo yes)" "yes"
check "self-check: the legacy-root state file exists at the layout path" \
  "$([ -f "$WT_LEGACY/.crusher/fix/legacy-run/STATE.json" ] && echo yes)" "yes"
RID_SAMPLE="feat/alpha-run"
check "self-check: the run ids contain a slash" \
  "$([ "${RID_SAMPLE%%/*}" != "$RID_SAMPLE" ] && echo yes)" "yes"
check "self-check: each fixture worktree is checked out on its run's branch" \
  "$(git -C "$WT_NEW" branch --show-current)" "feat/alpha-run"
[ "$fail" -eq 0 ] || { printf '\n%d passed, %d failed\n' "$pass" "$fail"; exit 1; }

# --- 1. AC1 — found from a checkout that is NOT the run's worktree ------------
for spec in "feat/alpha-run|$WT_NEW|.priest/priest-crusher" "fix/legacy-run|$WT_LEGACY|.crusher"; do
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

# --- 6. AC7 — an ambiguous id is refused, but only when it is GENUINELY ambiguous
#
# THIS SECTION'S FIRST ASSERTION WAS REVERSED, DELIBERATELY. It used to assert
# that this fixture — one LIVE candidate plus one RESIDUAL — refuses. It now
# asserts that the live candidate wins. The reversal is the point of the change,
# not an accident of it, so it is recorded here rather than left for a reader to
# infer from a diff.
#
# Why it was wrong: a RESIDUAL holder is a worktree checked out on some other
# branch that happens to hold this run's state. It can never be resumed — the
# branch check refuses it — so calling it a candidate and refusing the whole
# lookup handed the user a --worktree choice in which one option was guaranteed
# to fail, while a live candidate sat in the same set. Standing inside the
# residual holder was worse still: the old path-equality carve-out preferred it
# over the live one and died.
#
# Why the refusal itself SURVIVES, and why the old comment here was also wrong:
# it claimed "git forbids two worktrees on one branch, so a second holder is
# always residual". That is false. `git worktree add --force` puts a second
# worktree on a branch that already has one — reproduced, and asserted below — so
# two genuinely live candidates exist and refusing between them is correct.
mk_run "$TMP/wt-dup-a" "feat/dup-run" ".priest/priest-crusher" \
  '{"phase":"review","expected_next_action":"auto-continue","title":"dup-a"}'
git -C "$CLONE" worktree add -q -b feat/dup-other "$TMP/wt-dup-b" >/dev/null 2>&1
mkdir -p "$TMP/wt-dup-b/.priest/priest-crusher/feat/dup-run"
printf '%s\n' '{"phase":"review","expected_next_action":"auto-continue","title":"dup-b"}' \
  > "$TMP/wt-dup-b/.priest/priest-crusher/feat/dup-run/STATE.json"
WT_DUP_A="$(phys "$TMP/wt-dup-a")"; WT_DUP_B="$(phys "$TMP/wt-dup-b")"

# AC2 — REVERSED from the old AC7a. One live, one residual: no ambiguity.
OUT="$(cd "$CLONE" && "$SUSTAIN" feat/dup-run 2>&1)"; RC=$?
check "AC2 a residual holder no longer creates a false ambiguity" "$RC" "0"
check "AC2 resolves to the LIVE candidate" "$(printed_cd "$OUT")" "$WT_DUP_A"
hasnt "AC2 does not refuse" "$OUT" "Ambiguous run id"

OUT="$(cd "$WT_DUP_A" && "$SUSTAIN" feat/dup-run 2>&1)"; RC=$?
check "AC7b standing in the live candidate resolves to it" "$RC" "0"
check "AC7b resolves to the worktree you are standing in" "$(printed_cd "$OUT")" "$WT_DUP_A"

# AC3 — standing in the RESIDUAL holder must NOT prefer it. This is the exact
# defect: path equality used to win here, so the run died on a branch mismatch
# while the live candidate was already in the same candidate set.
OUT="$(cd "$WT_DUP_B" && "$SUSTAIN" feat/dup-run 2>&1)"; RC=$?
check "AC3 standing in the residual holder still resolves" "$RC" "0"
check "AC3 resolves to the LIVE candidate, not the invoking one" \
  "$(printed_cd "$OUT")" "$WT_DUP_A"

# --worktree still disambiguates, which is what the refusal points the user at.
OUT="$(cd "$CLONE" && "$SUSTAIN" feat/dup-run --worktree "$WT_DUP_A" 2>&1)"; RC=$?
check "AC7c --worktree resolves the ambiguity the refusal names" "$RC" "0"
check "AC7c --worktree selects the named worktree" "$(printed_cd "$OUT")" "$WT_DUP_A"

# THE RESIDUAL --worktree CASE IS STILL PARKED, and this run did not touch it.
# `--worktree` takes the other arm of the `if` in bin/priest-sustain and never
# enters the search at all, so nothing the ranking above does can reach it:
# naming a residual holder explicitly still reaches the branch check and is still
# refused. That remains a known follow-up. The assertion below is left exactly as
# it was, which is what keeps it a pin rather than a casualty.
OUT="$(cd "$CLONE" && "$SUSTAIN" feat/dup-run --worktree "$WT_DUP_B" 2>&1)"; RC=$?
check "a residual holder is refused, not resumed" "$([ "$RC" -ne 0 ] && echo yes)" "yes"
has   "the residual refusal names the branch mismatch" "$OUT" "Branch mismatch"

# --- 7. the refusals that must NOT have changed ------------------------------
OUT="$(cd "$CLONE" && "$SUSTAIN" feat/no-such-run 2>&1)"; RC=$?
check "a genuinely absent run still exits 1" "$RC" "1"
has   "a genuinely absent run keeps its message" "$OUT" "Run not found: feat/no-such-run"

# A run that is not paused is not resumable, and that is a different refusal.
mk_run "$TMP/wt-done" "chore/done-run" ".priest/priest-crusher" \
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
  "$(jq -r '.title' "$WT_NEW/.priest/priest-crusher/feat/alpha-run/STATE.json")" "alpha"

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
if mk_run "$APOS_WT" "feat/apos-run" ".priest/priest-crusher" \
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

# --- 11. ranking candidates by branch: the five rungs -----------------------
# The refusal used to fire on any two holders of one run id, and the
# invoking-worktree carve-out was a bare path comparison. Both are now ranked by
# whether a candidate is actually ON the run's branch. Section 6 covers the
# one-live-plus-one-residual shape; these are the shapes its fixture could not
# reach.
#
# RANK, NEVER FILTER — the constraint the whole design turns on. A branch FILTER
# would drop residual candidates from the set, which empties it whenever the only
# holder is residual and degrades `Branch mismatch: expected X, got Y` into a bare
# `Run not found`. AC5a below is what holds that.

# AC1 — a GENUINE ambiguity: two worktrees BOTH on the run's branch. git refuses
# this by default and allows it under --force, so the case is reachable and the
# refusal is correct. The old comment in section 6 claimed it was impossible.
git -C "$CLONE" worktree add -q -b feat/two-live "$TMP/live-a" >/dev/null 2>&1
mkdir -p "$TMP/live-a/.priest/priest-crusher/feat/two-live"
printf '%s\n' '{"phase":"review","expected_next_action":"auto-continue","title":"la"}' \
  > "$TMP/live-a/.priest/priest-crusher/feat/two-live/STATE.json"
if git -C "$CLONE" worktree add -q --force "$TMP/live-b" feat/two-live >/dev/null 2>&1; then
  mkdir -p "$TMP/live-b/.priest/priest-crusher/feat/two-live"
  printf '%s\n' '{"phase":"review","expected_next_action":"auto-continue","title":"lb"}' \
    > "$TMP/live-b/.priest/priest-crusher/feat/two-live/STATE.json"
  LIVE_A="$(phys "$TMP/live-a")"; LIVE_B="$(phys "$TMP/live-b")"
  check "self-check: --force really put two worktrees on one branch" \
    "$(git -C "$CLONE" worktree list --porcelain | grep -c 'branch refs/heads/feat/two-live')" "2"

  OUT="$(cd "$CLONE" && "$SUSTAIN" feat/two-live 2>&1)"; RC=$?
  check "AC1 two live candidates is a genuine ambiguity, and refuses" \
    "$([ "$RC" -ne 0 ] && echo yes)" "yes"
  has   "AC1 names the first candidate"  "$OUT" "$LIVE_A"
  has   "AC1 names the second candidate" "$OUT" "$LIVE_B"
  has   "AC1 names the disambiguator"    "$OUT" "--worktree"
  # Two independent absences: the literal, and the shape of the line itself. One
  # substring alone weakens silently if it is ever reused in other refusal text.
  hasnt "AC1 prints no resume block"     "$OUT" "To resume this run"
  check "AC1 prints no cd line at all" \
    "$(printf '%s\n' "$OUT" | grep -c '^  cd ')" "0"

  # Rung 3 — standing in one of several live candidates answers it.
  OUT="$(cd "$LIVE_B" && "$SUSTAIN" feat/two-live 2>&1)"; RC=$?
  check "AC1/rung3 standing in one live candidate resolves to it" "$RC" "0"
  check "AC1/rung3 resolves to the invoking worktree" "$(printed_cd "$OUT")" "$LIVE_B"
else
  bad "fixture: git worktree add --force did not create a second worktree on one branch"
fi

# AC5a — a LONE residual holder must still reach the branch check. This is the
# case a filter would have destroyed, so it is asserted by its message, not just
# by an exit code.
git -C "$CLONE" worktree add -q -b feat/elsewhere "$TMP/lonely" >/dev/null 2>&1
mkdir -p "$TMP/lonely/.priest/priest-crusher/feat/lonely-run"
printf '%s\n' '{"phase":"review","expected_next_action":"auto-continue","title":"lonely"}' \
  > "$TMP/lonely/.priest/priest-crusher/feat/lonely-run/STATE.json"
OUT="$(cd "$CLONE" && "$SUSTAIN" feat/lonely-run 2>&1)"; RC=$?
check "AC5a a lone residual holder is still found" "$([ "$RC" -ne 0 ] && echo yes)" "yes"
has   "AC5a it reaches the branch check and says so" "$OUT" "Branch mismatch"
hasnt "AC5a it is NOT reported as missing" "$OUT" "Run not found"

# AC5b — several candidates, none on the run's branch. Every one would be refused
# by the branch check, so there is no right answer to pick; naming them all still
# beats silence, because each is a real directory holding real state.
for n in o1 o2; do
  git -C "$CLONE" worktree add -q -b "feat/orph-$n" "$TMP/orph-$n" >/dev/null 2>&1
  mkdir -p "$TMP/orph-$n/.priest/priest-crusher/feat/orphan-run"
  printf '%s\n' '{"phase":"review","expected_next_action":"auto-continue","title":"o"}' \
    > "$TMP/orph-$n/.priest/priest-crusher/feat/orphan-run/STATE.json"
done
OUT="$(cd "$CLONE" && "$SUSTAIN" feat/orphan-run 2>&1)"; RC=$?
check "AC5b several candidates, none on-branch, refuses" "$([ "$RC" -ne 0 ] && echo yes)" "yes"
has   "AC5b names the first"  "$OUT" "$(phys "$TMP/orph-o1")"
has   "AC5b names the second" "$OUT" "$(phys "$TMP/orph-o2")"

# AC4 — the refusal's own instruction must be pasteable. The AC7 fixture paths
# carry no spaces or apostrophes, which is exactly why the suite passed over this
# until now. shell_quote existed and was applied at one call site; the refusal is
# the OTHER string this command tells a human to paste.
mkdir -p "$TMP/Ambiguous Runs" "$TMP/Sergey's Ambiguity"
QA="$TMP/Ambiguous Runs/wt"; QB="$TMP/Sergey's Ambiguity/wt"
git -C "$CLONE" worktree add -q -b feat/quoted-a "$QA" >/dev/null 2>&1
git -C "$CLONE" worktree add -q -b feat/quoted-b "$QB" >/dev/null 2>&1
for d in "$QA" "$QB"; do
  mkdir -p "$d/.priest/priest-crusher/feat/quoted-run"
  printf '%s\n' '{"phase":"review","expected_next_action":"auto-continue","title":"q"}' \
    > "$d/.priest/priest-crusher/feat/quoted-run/STATE.json"
done
OUT="$(cd "$CLONE" && "$SUSTAIN" feat/quoted-run 2>&1)"; RC=$?
check "AC4 a quoted-path ambiguity refuses" "$([ "$RC" -ne 0 ] && echo yes)" "yes"
# Every candidate line must survive the shell it is pasted into AND resolve back
# to the real directory. A substring check would pass on an unquoted path.
CAND_LINES="$(printf '%s\n' "$OUT" | grep "^  '" || true)"
check "AC4 both candidates were listed" "$(printf '%s\n' "$CAND_LINES" | grep -c .)" "2"
# GATE B pass 2: this loop used to leave q_ok at its initialised value when
# CAND_LINES was empty, so removing shell_quote made it report ok — the adjacent
# count check was doing all the work. Start from the failing value.
q_ok=no
[ -n "$CAND_LINES" ] && q_ok=yes
while IFS= read -r line; do
  [ -n "$line" ] || continue
  back="$(eval "printf '%s' ${line# }" 2>/dev/null)" || { q_ok=no; continue; }
  [ -d "$back" ] || q_ok=no
done <<< "$CAND_LINES"
check "AC4 every printed candidate round-trips through eval to a real directory" "$q_ok" "yes"

# --- 12. a candidate that is not a worktree root must not rank as live --------
# GATE B, pass 1, blocker. `git -C <dir>` walks UP to the enclosing repository, so
# an ordinary directory sitting inside a worktree reports that worktree's branch.
# One candidate is not guaranteed to be a worktree root — the invoking directory
# is pushed into the stream as `here` — so a plain directory holding a state file
# was ranked LIVE, outranked the genuine holder, and the command died
# `Not a git worktree` while naming nothing. The base commit printed both
# candidates, so this was a strict regression.
#
# Every other fixture in this file is built with `git worktree add`, which is
# exactly why the suite could not see it: `on_run_branch` was only ever handed a
# worktree root.
git -C "$CLONE" worktree add -q -b feat/vv-run "$TMP/vvW" >/dev/null 2>&1
git -C "$CLONE" worktree add -q -b feat/vv-oth "$TMP/vvR" >/dev/null 2>&1
mkdir -p "$TMP/vvW/backup/.priest/priest-crusher/feat/vv-run" "$TMP/vvR/.priest/priest-crusher/feat/vv-run"
for d in "$TMP/vvW/backup" "$TMP/vvR"; do
  printf '%s\n' '{"phase":"review","expected_next_action":"auto-continue","title":"v"}' \
    > "$d/.priest/priest-crusher/feat/vv-run/STATE.json"
done
# self-check: the trap is real — a plain directory really does report a branch
check "self-check: git -C on a non-worktree dir reports the enclosing branch" \
  "$(git -C "$TMP/vvW/backup" branch --show-current)" "feat/vv-run"
check "self-check: and that directory holds no .git of its own" \
  "$([ -e "$TMP/vvW/backup/.git" ] && echo yes || echo no)" "no"

OUT="$(cd "$TMP/vvW/backup" && "$SUSTAIN" feat/vv-run 2>&1)"; RC=$?
check "a non-worktree candidate does not rank as live, so this refuses" \
  "$([ "$RC" -ne 0 ] && echo yes)" "yes"
has   "and the genuine holder is still named" "$OUT" "$(phys "$TMP/vvR")"
hasnt "it does not resolve to the plain directory" "$OUT" "To resume this run"
hasnt "and it does not die on the worktree check instead" "$OUT" "Not a git worktree"

# GATE B pass 2: the first fix for the above tested `-e "$dir/.git"`, which an
# EMPTY DIRECTORY named .git satisfies while git walks straight past it. That
# left the same wrong candidate ranking live and made it worse — it resolved and
# printed a non-worktree instead of dying. The predicate now asks git which
# directory is the root (`rev-parse --show-toplevel`) and requires it to BE this
# one, so the whole class closes at once. These assertions cover the shapes a
# `-e` proxy cannot tell apart.
mkdir -p "$TMP/vvW/emptygit/.git"
mkdir -p "$TMP/vvW/emptygit/.priest/priest-crusher/feat/vv-run"
printf '%s\n' '{"phase":"review","expected_next_action":"auto-continue","title":"eg"}' \
  > "$TMP/vvW/emptygit/.priest/priest-crusher/feat/vv-run/STATE.json"
check "self-check: an empty dir named .git satisfies -e, so the old proxy passed it" \
  "$([ -e "$TMP/vvW/emptygit/.git" ] && echo yes)" "yes"
check "self-check: but git does not treat it as a root" \
  "$(git -C "$TMP/vvW/emptygit" rev-parse --show-toplevel)" "$(phys "$TMP/vvW")"
OUT="$(cd "$TMP/vvW/emptygit" && "$SUSTAIN" feat/vv-run 2>&1)"; RC=$?
check "an empty .git does not make a plain directory a live candidate" \
  "$([ "$RC" -ne 0 ] && echo yes)" "yes"
hasnt "and it is NOT resolved to and printed as a worktree" "$OUT" "To resume this run"
has   "the genuine holder is still named" "$OUT" "$(phys "$TMP/vvR")"

# --- 13. the command's own prose describes the rules it actually applies ------
# GATE B, pass 1, required. Three statements survived the ranking change and
# contradicted it, one of them in `--help` output a user reads. AC6 pinned that
# `--help` names every flag and that the header still disclaims resuming, so both
# assertions stayed green over sentences that had become false. These assert the
# CLAIMS, not just the flags.
HELPTXT="$("$SUSTAIN" --help 2>&1)"
SRC="$(cat "$SUSTAIN")"
hasnt "--help no longer claims yours is simply tried first" \
  "$HELPTXT" "yours is tried first"
has   "--help states the branch actually decides" \
  "$HELPTXT" "on the run's own branch"
hasnt "the header no longer claims the invoking worktree is tried first" \
  "$SRC" "The worktree you are standing in is tried first"
has   "the header states the ranking rule" \
  "$SRC" "outranks one that is not"
# THE THIRD STATEMENT. Section 13's comment said three statements were stale and
# asserted two — the two a user reads. The third is an inline comment, and that
# is precisely why its replacement shipped false: nothing pinned it. The order of
# collection settles nothing (`seen` admits each path once, so the tie-break is
# an order-independent equality test), so any comment claiming order settles the
# tie is wrong whichever wording it uses.
hasnt "the collection comment no longer claims the ORDER settles the tie" \
  "$SRC" "it is what settles a tie"
hasnt "nor the older wording of the same false claim" \
  "$SRC" "which is also what settles a tie"
has   "it states that order decides nothing" "$SRC" "ORDER decides nothing at all"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
