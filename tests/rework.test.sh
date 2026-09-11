#!/usr/bin/env bash
# rework.test.sh — Q1, the rework detector.
#
# The one test that matters is the SEPARATOR. USE-CASES 2.2 makes rework the
# load-bearing quality signal and states the line that keeps it honest: did a later
# change modify the lines an earlier run ADDED. Two runs touching one file is not
# rework, and a detector that cannot tell those apart is measuring file overlap under
# Q1's name. So every fixture below comes in both directions — a same-file/same-line
# case that MUST fire and a same-file/different-line case that MUST NOT.
#
# Also held here:
#
#   the three mapping paths (direct / merge / squash) and unresolved
#   a run's own later commits are excluded — that is self_inflicted, not Q1
#   a pure insertion modifies nobody
#   `lines` counts lines, not files
#   accounting: measurable + states == runs seen
#   a duplicate --repo does not double-count
#   the default branch is resolved, never assumed to be `main`
#   R3 / R10 / R9 discipline in the output
#
# Usage: bash tests/rework.test.sh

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
pass=0; fail=0

ok()   { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad()  { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }
has()  { if grep -qF -- "$1" <<<"$2"; then ok "$3"; else bad "$3 — missing: $1"; fi; }
hasnt(){ if grep -qF -- "$1" <<<"$2"; then bad "$3 — present: $1"; else ok "$3"; fi; }

command -v jq  >/dev/null 2>&1 || { echo "SKIP: jq not installed";  exit 77; }
command -v git >/dev/null 2>&1 || { echo "SKIP: git not installed"; exit 77; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t.t
export GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t.t

newrepo() { # <name> [default-branch] -> path
  local c="$TMP/$1" def="${2:-main}"
  mkdir -p "$c"; git -C "$c" init -q -b "$def" 2>/dev/null || { git -C "$c" init -q; git -C "$c" checkout -q -b "$def"; }
  printf 'l1\nl2\nl3\nl4\nl5\nl6\n' > "$c/f.txt"
  printf 'other\n' > "$c/g.txt"
  git -C "$c" add -A; git -C "$c" commit -qm "init"
  printf '%s' "$c"
}

# A run is a STATE.json the plugin's enumerator can find, plus whatever git shape the
# fixture builds. pr_url is what makes the squash path resolvable.
state() { # <repo> <branch> [pr_url]
  mkdir -p "$1/.priest/priest-crusher/$2"
  jq -cn --arg b "$2" --arg pr "${3:-}" \
    '{branch:$b, phase:"done", title:"t", effort:{tier:"standard"},
      estimate:{}, actuals:{}, assumptions:[], followups:[], requirements:[],
      pr_url:(if $pr == "" then null else $pr end), gates:{}}' > "$1/.priest/priest-crusher/$2/STATE.json"
}

# ==========================================================================
# A — THE SEPARATOR. Same file, different lines: not rework. Same lines: rework.
# ==========================================================================
A="$(newrepo A)"
# The run: rewrite lines 1-2 of f.txt, land it on main.
( cd "$A" && printf 'RUN1\nRUN2\nl3\nl4\nl5\nl6\n' > f.txt && git add -A && git commit -qm "run: rewrite 1-2" )
RUNSHA="$(git -C "$A" rev-parse --short=8 HEAD)"
git -C "$A" branch fix/sep "$RUNSHA"
state "$A" fix/sep
# A LATER commit that touches the same file but only lines 5-6 — the run's lines are
# untouched. This is decomposition, or two people working, and it is NOT rework.
( cd "$A" && printf 'RUN1\nRUN2\nl3\nl4\nLATER5\nLATER6\n' > f.txt && git add -A && git commit -qm "later: rewrite 5-6" )

OUTA="$("$REPO/bin/priest-rework" --repo "$A" 2>&1)"
JA="$("$REPO/bin/priest-rework" --repo "$A" --json 2>&1)"
has "rework rate  : 0/1"  "$OUTA" "THE SEPARATOR: same file, different lines is not rework"
hasnt "RUNS WHOSE LINES"  "$OUTA" "and no run is listed as reworked"

# Now the other direction, same fixture shape: a later commit that rewrites the
# run's OWN lines. This must fire.
B="$(newrepo B)"
( cd "$B" && printf 'RUN1\nRUN2\nl3\nl4\nl5\nl6\n' > f.txt && git add -A && git commit -qm "run: rewrite 1-2" )
git -C "$B" branch fix/sep "$(git -C "$B" rev-parse --short=8 HEAD)"
state "$B" fix/sep
( cd "$B" && printf 'CHANGED1\nCHANGED2\nl3\nl4\nl5\nl6\n' > f.txt && git add -A && git commit -qm "later: rewrite the run's lines" )

OUTB="$("$REPO/bin/priest-rework" --repo "$B" 2>&1)"
JB="$("$REPO/bin/priest-rework" --repo "$B" --json 2>&1)"
has "rework rate  : 1/1"        "$OUTB" "THE SEPARATOR: same lines IS rework"
has "RUNS WHOSE LINES"          "$OUTB" "the reworked run is listed"
has "2 line(s)"                 "$OUTB" "and `lines` counts lines, not files"
has "fix/sep"                   "$OUTB" "named by branch"

# `lines` really is lines: three rewritten lines in ONE file must read 3, not 1.
C="$(newrepo C)"
( cd "$C" && printf 'R1\nR2\nR3\nl4\nl5\nl6\n' > f.txt && git add -A && git commit -qm "run" )
git -C "$C" branch fix/three "$(git -C "$C" rev-parse --short=8 HEAD)"
state "$C" fix/three
( cd "$C" && printf 'X1\nX2\nX3\nl4\nl5\nl6\n' > f.txt && git add -A && git commit -qm "later" )
OUTC="$("$REPO/bin/priest-rework" --repo "$C" 2>&1)"
has "3 line(s)" "$OUTC" "three rewritten lines in one file count as 3, not as 1 file"

# ==========================================================================
# B — a pure insertion modifies nobody
#
# Adding lines beside someone else's is not rework. Attributing it to the neighbour
# is exactly the confusion the separator exists to prevent, and an append-only file
# would otherwise report its whole history as rework of itself.
# ==========================================================================
D="$(newrepo D)"
( cd "$D" && printf 'R1\nR2\nl3\nl4\nl5\nl6\n' > f.txt && git add -A && git commit -qm "run" )
git -C "$D" branch fix/ins "$(git -C "$D" rev-parse --short=8 HEAD)"
state "$D" fix/ins
( cd "$D" && printf 'R1\nR2\nl3\nl4\nl5\nl6\nAPPENDED\n' > f.txt && git add -A && git commit -qm "later: append only" )
OUTD="$("$REPO/bin/priest-rework" --repo "$D" 2>&1)"
has "rework rate  : 0/1" "$OUTD" "a pure insertion is not rework of the lines above it"

# ==========================================================================
# B2 — one fixture per diff status, because `M` alone silently missed two
#
# The first version filtered `--diff-filter=M`, so DELETING every line a run wrote
# reported as no rework at all — the strongest possible rework rendering as a
# measured 0%. That is not an unaccounted row a coverage sum would catch; it looks
# exactly like a clean result, which is why the guard has to be a fixture per status.
# ==========================================================================
DEL="$(newrepo DEL)"
( cd "$DEL" && printf 'RUN1\nRUN2\nRUN3\n' > made.txt && git add -A && git commit -qm "run: add a file" )
git -C "$DEL" branch fix/del "$(git -C "$DEL" rev-parse --short=8 HEAD)"
state "$DEL" fix/del
( cd "$DEL" && git rm -q made.txt && git commit -qm "later: delete the file the run added" )
OUTDEL="$("$REPO/bin/priest-rework" --repo "$DEL" 2>&1)"
has "rework rate  : 1/1" "$OUTDEL" "D: deleting every line a run wrote IS rework"
has "3 line(s)"          "$OUTDEL" "and all three deleted lines are counted"

REN="$(newrepo REN)"
( cd "$REN" && printf 'RUN1\nRUN2\nRUN3\n' > old.txt && git add -A && git commit -qm "run" )
git -C "$REN" branch fix/ren "$(git -C "$REN" rev-parse --short=8 HEAD)"
state "$REN" fix/ren
( cd "$REN" && git mv old.txt new.txt && printf 'RUN1\nCHANGED\nRUN3\n' > new.txt && git add -A && git commit -qm "later: rename and edit" )
OUTREN="$("$REPO/bin/priest-rework" --repo "$REN" 2>&1)"
has "rework rate  : 1/1" "$OUTREN" "R: a rename-plus-edit is attributed through the delete half"

# The negative that keeps `D` from over-firing: a later commit that only ADDS an
# unrelated file touches nobody's lines.
ADD="$(newrepo ADD)"
( cd "$ADD" && printf 'RUN1\n' > made.txt && git add -A && git commit -qm "run" )
git -C "$ADD" branch fix/add "$(git -C "$ADD" rev-parse --short=8 HEAD)"
state "$ADD" fix/add
( cd "$ADD" && printf 'brand new\n' > unrelated.txt && git add -A && git commit -qm "later: add an unrelated file" )
OUTADD="$("$REPO/bin/priest-rework" --repo "$ADD" 2>&1)"
has "rework rate  : 0/1" "$OUTADD" "A: adding a new file is not rework of anyone"

# ==========================================================================
# C — a run's own later commits are excluded (that is self_inflicted, not Q1)
# ==========================================================================
E="$(newrepo E)"
( cd "$E" && printf 'R1\nR2\nl3\nl4\nl5\nl6\n' > f.txt && git add -A && git commit -qm "run commit 1" )
( cd "$E" && printf 'FIX1\nFIX2\nl3\nl4\nl5\nl6\n' > f.txt && git add -A && git commit -qm "run commit 2 fixes its own lines" )
# The merge path gives BOTH commits as the run's own, so commit 2 reworking commit 1
# must not count: the plugin measures that inside the run as self_inflicted.
git -C "$E" branch feat/self "$(git -C "$E" rev-parse --short=8 HEAD)"
state "$E" feat/self
OUTE="$("$REPO/bin/priest-rework" --repo "$E" 2>&1)"
has "rework rate  : 0/1" "$OUTE" "a run modifying its own earlier lines is not Q1"
has "self_inflicted"     "$OUTE" "and the report names what does measure it"

# ==========================================================================
# D — the three mapping paths, and the ancestor-tip bug
#
# `merge-base(tip, def)..tip` is EMPTY by definition when the tip is an ancestor, so
# the first version of `direct` could never resolve a landed branch and priest's own
# feat/decision-ledger-capture reported not-landed while sitting on main.
# ==========================================================================
F="$(newrepo F)"
( cd "$F" && printf 'R1\nl2\nl3\nl4\nl5\nl6\n' > f.txt && git add -A && git commit -qm "run" )
git -C "$F" branch fix/direct "$(git -C "$F" rev-parse --short=8 HEAD)"   # tip IS an ancestor
state "$F" fix/direct
( cd "$F" && printf 'X1\nl2\nl3\nl4\nl5\nl6\n' > f.txt && git add -A && git commit -qm "later" )
OUTF="$("$REPO/bin/priest-rework" --repo "$F" 2>&1)"
has "resolved by  : direct x1" "$OUTF" "an ancestor tip resolves via direct, not as never-landed"
has "rework rate  : 1/1"       "$OUTF" "and its rework is found"

# merge: a merge commit naming the branch gives the branch side's commits.
G="$(newrepo G)"
git -C "$G" checkout -q -b feat/merged
( cd "$G" && printf 'M1\nl2\nl3\nl4\nl5\nl6\n' > f.txt && git add -A && git commit -qm "branch work" )
git -C "$G" checkout -q main
git -C "$G" merge -q --no-ff feat/merged -m "Merge pull request #7 from org/feat/merged"
state "$G" feat/merged
( cd "$G" && printf 'Z1\nl2\nl3\nl4\nl5\nl6\n' > f.txt && git add -A && git commit -qm "later" )
OUTG="$("$REPO/bin/priest-rework" --repo "$G" 2>&1)"
has "resolved by  : merge x1" "$OUTG" "a merge commit naming the branch resolves via merge"
has "rework rate  : 1/1"      "$OUTG" "and the branch side's lines are attributed"
# The near-miss: a merge naming a DIFFERENT branch whose name shares a prefix must
# not match. `fix/a` matching `fix/ab` would attribute one run's lines to another.
G2="$(newrepo G2)"
git -C "$G2" checkout -q -b feat/ab
( cd "$G2" && printf 'M1\nl2\nl3\nl4\nl5\nl6\n' > f.txt && git add -A && git commit -qm "work" )
git -C "$G2" checkout -q main
git -C "$G2" merge -q --no-ff feat/ab -m "Merge pull request #8 from org/feat/ab"
state "$G2" feat/a          # a run named feat/a, which has NO merge and NO ref
OUTG2="$("$REPO/bin/priest-rework" --repo "$G2" 2>&1)"
has "not-landed" "$OUTG2" "a branch-name prefix does not match another branch's merge commit"
hasnt "resolved by  : merge" "$OUTG2" "so nothing resolves via merge"

# squash: the branch commits never land; one (#N) commit carries the work.
H="$(newrepo H)"
git -C "$H" checkout -q -b fix/squashed
( cd "$H" && printf 'S1\nl2\nl3\nl4\nl5\nl6\n' > f.txt && git add -A && git commit -qm "branch work" )
git -C "$H" checkout -q main
git -C "$H" merge -q --squash fix/squashed 2>/dev/null || true
git -C "$H" commit -qm "fix: the squashed thing (#42)"
state "$H" fix/squashed "https://github.com/org/repo/pull/42"
( cd "$H" && printf 'Q1\nl2\nl3\nl4\nl5\nl6\n' > f.txt && git add -A && git commit -qm "later" )
OUTH="$("$REPO/bin/priest-rework" --repo "$H" 2>&1)"
has "resolved by  : squash x1" "$OUTH" "a (#N) commit matching pr_url resolves via squash"
has "rework rate  : 1/1"       "$OUTH" "and the squash commit's lines are attributed"
# The near-miss: the same repo, a run whose pr_url points at a PR with no commit.
state "$H" fix/nosquash "https://github.com/org/repo/pull/999"
OUTH2="$("$REPO/bin/priest-rework" --repo "$H" 2>&1)"
has "not-landed" "$OUTH2" "a pr_url with no matching commit stays unresolved, not guessed"

# ==========================================================================
# E — accounting, dedupe, and the empty denominator
# ==========================================================================
# Every run is measurable or in exactly one state. The check is printed by the tool
# itself, so a status that escapes the grouping is visible in the report — the first
# version filtered three named statuses and twelve of thirteen runs vanished while
# the rate still printed.
for CL in "$A" "$B" "$C" "$D" "$E" "$F" "$G" "$G2" "$H"; do
  J="$("$REPO/bin/priest-rework" --repo "$CL" --json 2>&1)"
  if [ "$(jq -r '.accounted == .runs_seen' <<<"$J")" = "true" ]; then
    ok "accounting balances ($(basename "$CL"))"
  else
    bad "accounting broken in $(basename "$CL"): $(jq -c '{runs_seen,measurable,accounted,not_measurable}' <<<"$J")"
  fi
done
hasnt "ACCOUNTING BROKEN" "$OUTB" "the tool does not report its own accounting as broken"

# The same clone named twice must not count its runs twice. The first full-corpus
# reading listed one run's rework identically twice, because `.` and `../priest/`
# both resolved to the same path.
JDUP="$("$REPO/bin/priest-rework" --repo "$B" --repo "$B" --json 2>&1)"
if [ "$(jq -r '.runs_seen' <<<"$JDUP")" = "$(jq -r '.runs_seen' <<<"$JB")" ] \
   && [ "$(jq -r '.reworked' <<<"$JDUP")" = "1" ]; then
  ok "a duplicate --repo does not double-count"
else
  bad "duplicate --repo changed the counts: seen=$(jq -r '.runs_seen' <<<"$JDUP") reworked=$(jq -r '.reworked' <<<"$JDUP")"
fi

# A repo with no landed run reports n/a, never 0% — R9/R11. 0% reads as "measured and
# clean"; n/a reads as "nothing to measure", and only one of those is true.
I="$(newrepo I)"
git -C "$I" checkout -q -b fix/never
( cd "$I" && printf 'N1\nl2\nl3\nl4\nl5\nl6\n' > f.txt && git add -A && git commit -qm "unmerged work" )
git -C "$I" checkout -q main
state "$I" fix/never
OUTI="$("$REPO/bin/priest-rework" --repo "$I" 2>&1)"
has "rework rate  : n/a" "$OUTI" "no landed run reads n/a"
hasnt "rework rate  : 0/0" "$OUTI" "and not as a ratio"
if grep -qE 'rework rate  : 0%' <<<"$OUTI"; then
  bad "an empty denominator rendered as 0%"
else
  ok "an empty denominator never renders as a percentage"
fi

# ==========================================================================
# F — the default branch is resolved, never assumed
#
# A clone on `master` would otherwise report every run as never-landed: a fail-open
# that looks exactly like a clean corpus.
# ==========================================================================
M="$(newrepo M master)"
( cd "$M" && printf 'R1\nl2\nl3\nl4\nl5\nl6\n' > f.txt && git add -A && git commit -qm "run" )
git -C "$M" branch fix/onmaster "$(git -C "$M" rev-parse --short=8 HEAD)"
state "$M" fix/onmaster
( cd "$M" && printf 'X1\nl2\nl3\nl4\nl5\nl6\n' > f.txt && git add -A && git commit -qm "later" )
OUTM="$("$REPO/bin/priest-rework" --repo "$M" 2>&1)"
has "rework rate  : 1/1" "$OUTM" "a repo on master is measured, not reported as never-landed"

# ==========================================================================
# G — output discipline: R3, R10, R5, read-only
# ==========================================================================
has "NOT CHECKED"            "$OUTB" "R3: the section is present"
has "not a verdict"          "$OUTB" "R10: rework is named as evidence, not a judgment"
has "NOT rework"             "$OUTB" "the separator is stated in the report itself"
has "MECHANICALLY"           "$OUTB" "R3: the mechanical-file confound is disclosed"
has "requirement change"     "$OUTB" "R3: admits it cannot say why a line changed"
for w in "wasteful" "sloppy" "worst" "best" "bad run" "poor quality"; do
  hasnt "$w" "$OUTB" "R10: no directional value language ($w)"
done
for w in "score:" "/100" "grade" "rating"; do
  hasnt "$w" "$OUTB" "R5: no composite score ($w)"
done

BEFORE="$(cd "$B" && find . -type f -not -path './.git/*' -exec shasum {} \; | sort)"
"$REPO/bin/priest-rework" --repo "$B" >/dev/null 2>&1
AFTER="$(cd "$B" && find . -type f -not -path './.git/*' -exec shasum {} \; | sort)"
if [ "$BEFORE" = "$AFTER" ]; then ok "the target clone is byte-identical after the reading"
else bad "the rework detector modified the target clone"; fi
has "Nothing was applied" "$OUTB" "the report states it changed nothing"

# --commit audits one commit's provenance and is the check that validated the tool
# against a case verifiable by hand before any aggregate was trusted (R21).
LATER="$(git -C "$B" rev-parse --short=8 HEAD)"
OUTP="$("$REPO/bin/priest-rework" --repo "$B" --commit "$LATER" 2>&1)"
has "provenance of"  "$OUTP" "--commit reports one commit's provenance"
has "f.txt"          "$OUTP" "naming the file whose lines it modified"
has "modify nobody"  "$OUTP" "and stating that insertions are excluded"

if "$REPO/bin/priest-rework" >/dev/null 2>&1; then
  bad "no --repo exited 0"
else
  ok "no --repo is a usage error, not an empty report"
fi

# ==========================================================================
# H — which state row wins is deterministic, and never less resolvable
#
# One branch legitimately has several state files (prev-run-*), and
# cdc-per-channel-resubscribe-liveness has five. First-wins made measurability
# depend on enumeration order: a retained row with pr_url:null cannot resolve the
# squash path that another order would have resolved.
# ==========================================================================
P="$(newrepo P)"
git -C "$P" checkout -q -b fix/multi
( cd "$P" && printf 'S1\nl2\nl3\nl4\nl5\nl6\n' > f.txt && git add -A && git commit -qm "branch work" )
git -C "$P" checkout -q main
git -C "$P" merge -q --squash fix/multi 2>/dev/null || true
git -C "$P" commit -qm "fix: squashed (#77)"
( cd "$P" && printf 'Q1\nl2\nl3\nl4\nl5\nl6\n' > f.txt && git add -A && git commit -qm "later" )
# Two state rows for ONE branch: an earlier attempt with no PR, and one with it.
state "$P" fix/multi
mkdir -p "$P/.priest/priest-crusher/fix/multi/prev-run-2026-01-01"
jq -cn '{branch:"fix/multi", phase:"done", title:"t", effort:{tier:"standard"},
         estimate:{}, actuals:{}, assumptions:[], followups:[], requirements:[],
         pr_url:"https://github.com/org/repo/pull/77", gates:{}}' \
  > "$P/.priest/priest-crusher/fix/multi/prev-run-2026-01-01/STATE.json"
OUTP1="$("$REPO/bin/priest-rework" --repo "$P" 2>&1)"
has "resolved by  : squash x1" "$OUTP1" "the row carrying a pr_url is preferred, so the run resolves"
has "rework rate  : 1/1"       "$OUTP1" "and its rework is found"
# Deterministic: repeated runs must agree. Order-dependence would show up here as a
# flake rather than as a wrong answer, which is the harder kind to notice.
SAME=true
for _ in 1 2 3; do
  [ "$("$REPO/bin/priest-rework" --repo "$P" --json 2>&1 | jq -c '{measurable,reworked,mapping_paths}')" \
    = "$("$REPO/bin/priest-rework" --repo "$P" --json 2>&1 | jq -c '{measurable,reworked,mapping_paths}')" ] || SAME=false
done
[ "$SAME" = true ] && ok "repeated readings agree — the row choice is deterministic" \
                   || bad "readings disagreed across runs — the state-row choice is order-dependent"

# ==========================================================================
# I — the diff header parser cannot leak one file's path onto another's hunks
#
# By default git renders a non-ASCII path as `--- "a/caf\303\251.txt"`, which does
# not match the header pattern. The parser then kept the PREVIOUS file's path and
# blamed one file's line numbers against another: a run whose only line was never
# touched reported 1/1 (100%) rework. A quality detector that INVENTS findings is
# worse than one that misses them, so this fixture is the false-positive guard.
# ==========================================================================
Q="$(newrepo Q)"
printf 'P1\nP2\nP3\n' > "$Q/a_plain.txt"
printf 'C1\nC2\nC3\n' > "$Q/zcaf\xc3\xa9.txt"     # sorts AFTER a_plain, so f would be stale
( cd "$Q" && git add -A && git commit -qm "add both files" )
( cd "$Q" && printf 'RUN1\nP2\nP3\n' > a_plain.txt && git add -A && git commit -qm "run: rewrite line 1" )
git -C "$Q" branch fix/quoted "$(git -C "$Q" rev-parse --short=8 HEAD)"
state "$Q" fix/quoted
# The later commit touches a_plain.txt line 3 — NOT the run's line 1 — and line 1 of
# the non-ASCII file. A leaked path attributes the second to a_plain.txt:1.
( cd "$Q" && printf 'RUN1\nP2\nLATER\n' > a_plain.txt \
          && printf 'X1\nC2\nC3\n' > "zcaf\xc3\xa9.txt" && git add -A && git commit -qm "later" )
OUTQ="$("$REPO/bin/priest-rework" --repo "$Q" 2>&1)"
has "rework rate  : 0/1" "$OUTQ" "a non-ASCII path does not leak onto another file's hunks"
hasnt "RUNS WHOSE LINES"  "$OUTQ" "and no rework is invented"

# The true-positive counterpart, same repo shape: rewriting the run's actual line
# must still fire. Without this the fix could be "always skip" and look correct.
( cd "$Q" && printf 'CHANGED\nP2\nLATER\n' > a_plain.txt && git add -A && git commit -qm "later2: the run's line" )
OUTQ2="$("$REPO/bin/priest-rework" --repo "$Q" 2>&1)"
has "rework rate  : 1/1" "$OUTQ2" "and real rework in the same repo still fires"

# THE DECISIVE ONE for core.quotePath=false, and the reason the two fixtures above
# are not enough: the `diff --git` reset alone already prevents the leak, so both of
# them pass with quoting still on. What quoting breaks is the opposite direction —
# rework INSIDE a non-ASCII-named file becomes invisible, because its header never
# matches and its hunks are skipped. Without the flag this reads 0/1.
NA="$(newrepo NA)"
printf 'C1
C2
C3
' > "$NA/cafÃ©.txt"
( cd "$NA" && git add -A && git commit -qm "add the non-ASCII file" )
( cd "$NA" && printf 'RUN1
C2
C3
' > "cafÃ©.txt" && git add -A && git commit -qm "run: rewrite line 1" )
git -C "$NA" branch fix/nonascii "$(git -C "$NA" rev-parse --short=8 HEAD)"
state "$NA" fix/nonascii
( cd "$NA" && printf 'CHANGED
C2
C3
' > "cafÃ©.txt" && git add -A && git commit -qm "later: rewrite the run's line" )
OUTNA="$("$REPO/bin/priest-rework" --repo "$NA" 2>&1)"
has "rework rate  : 1/1" "$OUTNA" "rework inside a non-ASCII-named file is visible (core.quotePath=false)"
has "1 line(s)"          "$OUTNA" "and its line is counted"

# The reset is anchored on `diff --git`, not on `^--- `. With --unified=0 a REMOVED
# source line reading `-- foo` renders as `--- foo` in the diff body; resetting there
# would clear the path mid-file and skip every later hunk in it.
S="$(newrepo S)"
printf 'L1\n-- sql comment\nL3\nL4\nL5\nL6\n' > "$S/q.sql"
( cd "$S" && git add -A && git commit -qm "add q.sql" )
( cd "$S" && printf 'L1\n-- sql comment\nL3\nL4\nL5\nRUN6\n' > q.sql && git add -A && git commit -qm "run: rewrite line 6" )
git -C "$S" branch fix/dashline "$(git -C "$S" rev-parse --short=8 HEAD)"
state "$S" fix/dashline
# One commit that both REMOVES the `-- foo` line and rewrites the run's line 6.
( cd "$S" && printf 'L1\nL3\nL4\nL5\nLATER6\n' > q.sql && git add -A && git commit -qm "later: drop the comment and rewrite 6" )
OUTS="$("$REPO/bin/priest-rework" --repo "$S" 2>&1)"
has "rework rate  : 1/1" "$OUTS" "a removed '-- foo' line does not clear the path mid-file"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
