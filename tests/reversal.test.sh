#!/usr/bin/env bash
# reversal.test.sh — Q2, the human-reversal detector.
#
# The thing that matters most here is NOT the rate. It is that each of the three
# legs keeps its own denominator and that an unmeasurable is never reported as a
# zero. Q2 is negative-evidence-only (docs/RESEARCH.md — "reverts are a reliable
# defect anchor" was refuted 0-3), so a 0% that is really "nobody could look" is the
# exact failure this suite exists to catch: it reads as a pass on a quality page.
#
# Held here:
#
#   a revert of a landed commit fires; an unrelated later commit does not
#   a run reverting its OWN commit is self_inflicted, not Q2
#   a revert that is itself reverted is a RE-LAND, counted apart
#   a not-landed run is outside the revert denominator and named in its own bucket
#   no PR / no gh / --offline are three distinct unmeasured states, never 0%
#   the merge-gate leg scores LABELLED rows only; an unlabelled row is unscored
#   the three rates are never pooled
#   a duplicate --repo does not double-count
#   the default branch is resolved, never assumed to be `main`
#   R9 / R10 / R8 discipline in the output
#
# Usage: bash tests/reversal.test.sh

set -uo pipefail

# Settings isolation — same reason as tests/rework.test.sh: a resolver that fell
# through to the developer's real config would make the assertions depend on
# whatever they happen to have set, and the ABSENCE cases are the ones a stray
# config quietly satisfies.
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

# Every case below runs --offline unless it is the case ABOUT gh. The command
# would otherwise reach the network from a test, which is both slow and a
# dependency on whoever runs the suite being authenticated.
R() { "$REPO/bin/priest-reversal" --offline "$@" 2>&1; }

newrepo() { # <name> [default-branch] -> path
  local c="$TMP/$1" def="${2:-main}"
  mkdir -p "$c"; git -C "$c" init -q -b "$def" 2>/dev/null || { git -C "$c" init -q; git -C "$c" checkout -q -b "$def"; }
  printf 'l1\nl2\nl3\nl4\n' > "$c/f.txt"
  git -C "$c" add -A; git -C "$c" commit -qm "init"
  printf '%s' "$c"
}

state() { # <repo> <branch> [pr_url]
  mkdir -p "$1/.priest/priest-crusher/$2"
  jq -cn --arg b "$2" --arg pr "${3:-}" \
    '{branch:$b, phase:"done", title:"t", effort:{tier:"standard"},
      estimate:{}, actuals:{}, assumptions:[], followups:[], requirements:[],
      pr_url:(if $pr == "" then null else $pr end), gates:{}}' > "$1/.priest/priest-crusher/$2/STATE.json"
}

# ==========================================================================
# A — a landed commit that was reverted fires; an unrelated later one does not
# ==========================================================================
A="$(newrepo A)"
( cd "$A" && printf 'RUN1\nl2\nl3\nl4\n' > f.txt && git add -A && git commit -qm "run: edit l1" )
git -C "$A" branch fix/reverted HEAD
state "$A" fix/reverted
# `git revert` rather than a hand-written commit, because the trailer it writes is
# the thing under test: the detector matches `This reverts commit <sha>` and
# nothing else, so a fixture that forged the trailer would test the fixture.
git -C "$A" revert --no-edit HEAD >/dev/null 2>&1 || { echo "SKIP: git revert unavailable"; exit 77; }

OUTA="$(R --repo "$A")"
JA="$(R --repo "$A" --json)"
has "1/1 run(s) reverted (100%)" "$OUTA" "A: a reverted landed commit is found"
has "RUNS WITH A REVERSAL"       "$OUTA" "A: the reverted run is listed"
[ "$(jq -r '.revert.hits' <<<"$JA")" = "1" ] && ok "A: json revert.hits == 1" || bad "A: json revert.hits"
[ "$(jq -r '.revert.relanded' <<<"$JA")" = "0" ] && ok "A: nothing re-landed" || bad "A: relanded should be 0"

B="$(newrepo B)"
( cd "$B" && printf 'RUN1\nl2\nl3\nl4\n' > f.txt && git add -A && git commit -qm "run: edit l1" )
git -C "$B" branch fix/kept HEAD
state "$B" fix/kept
( cd "$B" && printf 'RUN1\nl2\nl3\nLATER\n' > f.txt && git add -A && git commit -qm "later: unrelated edit" )
OUTB="$(R --repo "$B")"
has "0/1 run(s) reverted (0%)" "$OUTB" "B: an unrelated later commit is not a reversal"
has "95% CI"                   "$OUTB" "B: the rate carries an interval (R51), not a bare percentage"

# ==========================================================================
# C — a run reverting its OWN commit is self_inflicted, measured by the plugin
#     at Gate B. Counting it here would report an internal fix as a human undoing
#     the work.
# ==========================================================================
C="$(newrepo C)"
( cd "$C" && printf 'RUN1\nl2\nl3\nl4\n' > f.txt && git add -A && git commit -qm "run: edit l1" )
C1="$(git -C "$C" rev-parse HEAD)"
( cd "$C" && git revert --no-edit "$C1" >/dev/null 2>&1 )
# BOTH commits belong to the run: the branch tip is the revert, and `direct`
# resolution needs the tip to be an ancestor of the default branch, which it is.
git -C "$C" branch fix/selfrevert HEAD
state "$C" fix/selfrevert
OUTC="$(R --repo "$C")"
has "0/1 run(s) reverted" "$OUTC" "C: a run reverting its own commit is not Q2"

# ==========================================================================
# D — a revert that is itself reverted is a RE-LAND. Counting it as reverted
#     overstates the finding; dropping it hides that the first attempt failed.
# ==========================================================================
D="$(newrepo D)"
( cd "$D" && printf 'RUN1\nl2\nl3\nl4\n' > f.txt && git add -A && git commit -qm "run: edit l1" )
git -C "$D" branch fix/relanded HEAD
state "$D" fix/relanded
( cd "$D" && git revert --no-edit HEAD >/dev/null 2>&1 )
( cd "$D" && git revert --no-edit HEAD >/dev/null 2>&1 )   # revert the revert
OUTD="$(R --repo "$D")"
JD="$(R --repo "$D" --json)"
has "0/1 run(s) reverted" "$OUTD" "D: a re-landed run is not counted as reverted"
has "the work came back"  "$OUTD" "D: the re-land is reported rather than dropped"
[ "$(jq -r '.revert.relanded' <<<"$JD")" = "1" ] && ok "D: json relanded == 1" || bad "D: json relanded"

# ==========================================================================
# E — a run that never landed is OUTSIDE the revert denominator, and named
# ==========================================================================
E="$(newrepo E)"
git -C "$E" checkout -q -b fix/never-landed
( cd "$E" && printf 'X\nl2\nl3\nl4\n' > f.txt && git add -A && git commit -qm "run: unlanded" )
git -C "$E" checkout -q main
state "$E" fix/never-landed
OUTE="$(R --repo "$E")"
JE="$(R --repo "$E" --json)"
has "no run landed on a default branch" "$OUTE" "E: n=0 is reported as n=0, never as 0% (R9/R11)"
has "outside this denominator"          "$OUTE" "E: the excluded run is counted where it was excluded"
[ "$(jq -r '.revert.measurable' <<<"$JE")" = "0" ] && ok "E: json revert.measurable == 0" || bad "E: measurable"
[ "$(jq -r '.revert.rate' <<<"$JE")" = "null" ] && ok "E: an empty denominator yields null, not 0" || bad "E: rate should be null"

# ==========================================================================
# F — the review leg's unmeasured states are distinct, and none of them is 0%
# ==========================================================================
has "no PR was opened — never offered for review" "$OUTB" "F: no-pr is its own state"
hasnt "0/0" "$OUTB" "F: no rate is printed over an empty review denominator"

G="$(newrepo G)"
( cd "$G" && printf 'RUN1\nl2\nl3\nl4\n' > f.txt && git add -A && git commit -qm "run" )
git -C "$G" branch fix/withpr HEAD
state "$G" fix/withpr "https://github.com/o/r/pull/7"
OUTG="$(R --repo "$G")"
has "--offline was given" "$OUTG" "F: --offline is reported as its own unmeasured state"
hasnt "changes requested on its PR" "$OUTG" "F: an unread review is never rendered as a finding"

# ==========================================================================
# H — the merge-gate leg scores LABELLED rows only
# ==========================================================================
H="$(newrepo H)"
( cd "$H" && printf 'RUN1\nl2\nl3\nl4\n' > f.txt && git add -A && git commit -qm "run" )
git -C "$H" branch fix/gate HEAD
state "$H" fix/gate
LOGF="$TMP/decisions.jsonl"
{
  jq -cn --arg r "$H" '{run:"fix/gate", repo:$r, surface:"merge-gate", outcome:"escalate", human:"reject"}'
  jq -cn --arg r "$H" '{run:"fix/gate", repo:$r, surface:"merge-gate", outcome:"escalate", human:"approve"}'
  jq -cn --arg r "$H" '{run:"fix/gate", repo:$r, surface:"merge-gate", outcome:"escalate", human:null}'
  jq -cn --arg r "$H" '{run:"fix/gate", repo:$r, surface:"plan-approval", outcome:"judge", human:"reject"}'
} > "$LOGF"
OUTH="$(PRIEST_LOG="$LOGF" R --repo "$H")"
JH="$(PRIEST_LOG="$LOGF" R --repo "$H" --json)"
has "1/2 labelled decision(s) rejected (50%)" "$OUTH" "H: only labelled merge-gate rows are scored"
has "of 3 recorded"                           "$OUTH" "H: the unlabelled row is counted where it was excluded"
[ "$(jq -r '.merge_gate.rows' <<<"$JH")" = "3" ] && ok "H: a plan-approval row is not a merge-gate row" || bad "H: merge_gate.rows"

H2="$(newrepo H2)"
( cd "$H2" && printf 'RUN1\nl2\nl3\nl4\n' > f.txt && git add -A && git commit -qm "run" )
git -C "$H2" branch fix/unlabelled HEAD
state "$H2" fix/unlabelled
printf '%s\n' "$(jq -cn --arg r "$H2" '{run:"fix/unlabelled", repo:$r, surface:"merge-gate", outcome:"escalate", human:null}')" > "$TMP/d2.jsonl"
OUTH2="$(PRIEST_LOG="$TMP/d2.jsonl" R --repo "$H2")"
has "an unlabelled row is UNSCORED, not clean" "$OUTH2" "H2: an unlabelled gate is not a gate that passed"

# ==========================================================================
# H3 — a decisions row with NO repo cannot be placed, and is excluded rather
#      than credited to whichever clone was scanned
# ==========================================================================
#
# Run identity is (repo, run) and never run alone. `repo` is not in
# decisions.schema.json's required list, so rows written before it existed omit it.
# Reading those as "this repo" made one row match EVERY scanned clone, and the
# aggregate sums per row — so the same row inflated both the numerator and the
# denominator of a published rate, once per --repo.
H3="$(newrepo H3)"
H3B="$(newrepo H3B)"
for d in "$H3" "$H3B"; do
  ( cd "$d" && printf 'RUN1\nl2\nl3\nl4\n' > f.txt && git add -A && git commit -qm "run" )
  git -C "$d" branch fix/shared HEAD
  state "$d" fix/shared
done
{
  jq -cn --arg r "$H3" '{run:"fix/shared", repo:$r, surface:"merge-gate", outcome:"escalate", human:"reject"}'
  jq -cn          '{run:"fix/shared", surface:"merge-gate", outcome:"escalate", human:"reject"}'
} > "$TMP/d3.jsonl"
OUTH3="$(PRIEST_LOG="$TMP/d3.jsonl" R --repo "$H3" --repo "$H3B")"
JH3="$(PRIEST_LOG="$TMP/d3.jsonl" R --repo "$H3" --repo "$H3B" --json)"
[ "$(jq -r '.merge_gate.labelled' <<<"$JH3")" = "1" ] \
  && ok "H3: the placeable row is counted once, across two clones" \
  || bad "H3: labelled = $(jq -r '.merge_gate.labelled' <<<"$JH3"), not 1"
[ "$(jq -r '.merge_gate.unattributed' <<<"$JH3")" = "1" ] \
  && ok "H3: the row with no repo is counted once, in its own bucket" \
  || bad "H3: unattributed = $(jq -r '.merge_gate.unattributed' <<<"$JH3")"
has "cannot be placed" "$OUTH3" "H3: and the exclusion is printed, not silent"

# ==========================================================================
# H4 — gh-failed and gh-unparseable are DIFFERENT unmeasurables
# ==========================================================================
#
# They need different fixes — one is a read that never answered (rate limit,
# permissions, host), the other is a read that answered with something else — and
# the numeric guard used to run after a failed call too, rewriting the first into
# the second. `gh-failed` became unreachable, so the command misdiagnosed the one
# distinction it exists to draw.
#
# A stub `gh` on PATH is how both halves are reached without a network: the real
# one is never called, and `gh auth status` has to succeed for the leg to run at all.
H4="$(newrepo H4)"
( cd "$H4" && printf 'RUN1\nl2\nl3\nl4\n' > f.txt && git add -A && git commit -qm "run" )
git -C "$H4" branch fix/gh HEAD
state "$H4" fix/gh "https://github.com/o/r/pull/9"
STUB="$TMP/stub"; mkdir -p "$STUB"

# (a) gh exits non-zero on `pr view` — a read that never answered.
cat > "$STUB/gh" <<'GHEOF'
#!/usr/bin/env bash
case "$1" in
  auth) exit 0 ;;
  pr)   exit 1 ;;
esac
exit 1
GHEOF
chmod +x "$STUB/gh"
OUTGH1="$(PATH="$STUB:$PATH" "$REPO/bin/priest-reversal" --repo "$H4" 2>&1)"
has "gh could not read the PR" "$OUTGH1" "H4a: a failed gh read is reported as gh-failed"
hasnt "not with a review list"  "$OUTGH1" "H4a: …and not misreported as unparseable"

# (b) gh exits 0 but answers with something that is not a review list.
cat > "$STUB/gh" <<'GHEOF'
#!/usr/bin/env bash
case "$1" in
  auth) exit 0 ;;
  pr)   printf '{"unexpected":true}\n'; exit 0 ;;
esac
exit 1
GHEOF
chmod +x "$STUB/gh"
OUTGH2="$(PATH="$STUB:$PATH" "$REPO/bin/priest-reversal" --repo "$H4" 2>&1)"
has "not with a review list" "$OUTGH2" "H4b: an unparseable answer is reported as unparseable"

# (b2) gh answers with non-JSON. gh ANSWERED, badly — which is unparseable, not a
# read that never happened. This is the case that came back as `gh-failed` when the
# helper let jq's status be its return value.
cat > "$STUB/gh" <<'GHEOF'
#!/usr/bin/env bash
case "$1" in
  auth) exit 0 ;;
  pr)   printf 'not json at all\n'; exit 0 ;;
esac
exit 1
GHEOF
chmod +x "$STUB/gh"
OUTGH2B="$(PATH="$STUB:$PATH" "$REPO/bin/priest-reversal" --repo "$H4" 2>&1)"
has "not with a review list"   "$OUTGH2B" "H4b2: non-JSON output is unparseable, not a failed read"
hasnt "gh could not read the PR" "$OUTGH2B" "H4b2: …and is not misreported as gh-failed"

# (b3) an EMPTY review list is a MEASURED zero, not an unmeasurable. A PR nobody
# reviewed is a real reading; conflating it with the two states above would throw
# away the only denominator this leg has.
cat > "$STUB/gh" <<'GHEOF'
#!/usr/bin/env bash
case "$1" in
  auth) exit 0 ;;
  pr)   printf '{"reviews":[]}\n'; exit 0 ;;
esac
exit 1
GHEOF
chmod +x "$STUB/gh"
OUTGH2C="$(PATH="$STUB:$PATH" "$REPO/bin/priest-reversal" --repo "$H4" 2>&1)"
has "0/1 PR(s) with changes requested (0%)" "$OUTGH2C" "H4b3: an empty review list is a measured zero"

# (c) gh answers properly — the leg actually measures, and CHANGES_REQUESTED counts.
cat > "$STUB/gh" <<'GHEOF'
#!/usr/bin/env bash
case "$1" in
  auth) exit 0 ;;
  pr)   printf '{"reviews":[{"state":"CHANGES_REQUESTED"},{"state":"APPROVED"}]}\n'; exit 0 ;;
esac
exit 1
GHEOF
chmod +x "$STUB/gh"
OUTGH3="$(PATH="$STUB:$PATH" "$REPO/bin/priest-reversal" --repo "$H4" 2>&1)"
JGH3="$(PATH="$STUB:$PATH" "$REPO/bin/priest-reversal" --repo "$H4" --json 2>&1)"
has "1/1 PR(s) with changes requested (100%)" "$OUTGH3" "H4c: a CHANGES_REQUESTED review is counted"
[ "$(jq -r '.rows[0].changes_requested' <<<"$JGH3")" = "1" ] \
  && ok "H4c: only the CHANGES_REQUESTED review counts, not the approval" \
  || bad "H4c: changes_requested = $(jq -r '.rows[0].changes_requested' <<<"$JGH3")"

# ==========================================================================
# I — a duplicate --repo does not double-count
# ==========================================================================
OUTI="$(R --repo "$A" --repo "$A")"
has "1/1 run(s) reverted" "$OUTI" "I: the same clone named twice counts its runs once"
[ "$(jq -r '.runs_seen' <<<"$(R --repo "$A" --repo "$A" --json)")" = "1" ] \
  && ok "I: runs_seen is not doubled" || bad "I: runs_seen doubled"

# ==========================================================================
# J — the default branch is resolved, never assumed to be `main`
# ==========================================================================
J="$(newrepo J trunk)"
( cd "$J" && printf 'RUN1\nl2\nl3\nl4\n' > f.txt && git add -A && git commit -qm "run" )
git -C "$J" branch fix/trunk HEAD
state "$J" fix/trunk
( cd "$J" && git revert --no-edit HEAD >/dev/null 2>&1 )
OUTJ="$(R --repo "$J")"
has "1/1 run(s) reverted" "$OUTJ" "J: a clone on trunk is measured against trunk, not main"

# ==========================================================================
# K — the discipline the report is required to carry
# ==========================================================================
has "NEGATIVE EVIDENCE ONLY"            "$OUTB" "K: the negative-evidence framing is printed, not assumed"
has "never as a pass"                   "$OUTB" "K: a 0% is told not to read as a pass"
has "never pooled into one rate"        "$OUTB" "K: the three legs are declared unpoolable (R8)"
has "NOT CHECKED"                       "$OUTB" "K: R3 — what this report did not examine"
has "A revert with no machine-readable" "$OUTB" "K: the leg's main blind spot is named"
has "the bias is DOWNWARD"              "$OUTB" "K: the direction of the bias is named"
has "Reported only. Nothing was applied" "$OUTB" "K: read-only is stated where it prints"
has "revert is evidence, not a verdict" "$OUTB" "K: R10 — a reversal is never scored as quality"

# ==========================================================================
# L — exit status and --json shape
# ==========================================================================
R --repo "$B" >/dev/null 2>&1
[ $? -eq 0 ] && ok "L: exits 0 — a report, not a gate" || bad "L: non-zero exit"
JB="$(R --repo "$B" --json)"
for k in runs_seen revert changes_requested merge_gate not_landed review_unmeasured runs rows; do
  jq -e --arg k "$k" 'has($k)' <<<"$JB" >/dev/null 2>&1 \
    && ok "L: --json carries .$k" || bad "L: --json missing .$k"
done

"$REPO/bin/priest-reversal" --nope >/dev/null 2>&1
[ $? -ne 0 ] && ok "L: an unknown argument is refused, never ignored" || bad "L: unknown argument accepted"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
