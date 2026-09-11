#!/usr/bin/env bash
# estimator.test.sh — the estimator calibration reading.
#
# The reading is self-supervised: a run writes its own estimate at plan time and its
# own actual at Phase 5, so the label arrives on every run with no human involved.
# That makes it the cheapest cross-run signal in the repo, and it makes the
# arithmetic the only thing standing between it and a confidently wrong number.
#
# What is held here:
#
#   R8   no statistic below n=5, and the floor is a floor rather than a caveat
#   R9   a null figure is excluded and COUNTED, never read as zero
#   R10  the ratio is a reading of the estimate, never a verdict on the run
#   R3   the report states what it did not check
#        feat/feature normalise to one type (USE-CASES 5.5)
#        an unprefixed branch does not become its own type
#        one run seen twice is collapsed; one branch's several attempts are not
#
# Every median below is computed by hand in the fixture comment, so a regression in
# the jq shows up as a wrong number rather than as a differently-shaped output.
#
# Usage: bash tests/estimator.test.sh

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


# Herestrings, not pipes — see the SIGPIPE note in tests/analyze.test.sh.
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

newclone() { # <name> -> path
  local c="$TMP/$1"
  mkdir -p "$c"; git -C "$c" init -q
  git -C "$c" config user.email t@t.t; git -C "$c" config user.name t
  echo x > "$c/f"; git -C "$c" add f; git -C "$c" commit -qm init
  printf '%s' "$c"
}

# run <clone> <branch> <tier> <est|-> <act|-> [est_min|-] [act_min|-]
run() {
  local c="$1" br="$2" tier="$3" e="$4" a="$5" em="${6:--}" am="${7:--}"
  local ej aj emj amj
  [ "$e"  = "-" ] && ej=null  || ej="$e"
  [ "$a"  = "-" ] && aj=null  || aj="$a"
  [ "$em" = "-" ] && emj=null || emj="$em"
  [ "$am" = "-" ] && amj=null || amj="$am"
  mkdir -p "$c/.priest/priest-crusher/$br"
  cat > "$c/.priest/priest-crusher/$br/STATE.json" <<EOF
{"branch":"$br","phase":"done","title":"t","effort":{"tier":"$tier"},
 "estimate":{"tokens_output":$ej,"duration_min":$emj},
 "actuals":{"tokens_output":null,"tokens_breakdown":{"output":$aj},"duration_min":$amj},
 "assumptions":[],"followups":[],"requirements":[],
 "gates":{"code_review":{"passed":true},"gate_b":{"passed":true}}}
EOF
}

# =========================================================================
# A — the median, the range, and the floor
#
# tier=standard : ratios 1,2,3,4,5      -> n=5  median 3      range 1-5
# tier=heavy    : ratios 1,2,3,4        -> n=4  BELOW the floor, no statistic
# type=fix      : the same five         -> n=5  median 3
# type=chore    : the same four         -> n=4  below the floor
# overall       : 1,1,2,2,3,3,4,4,5     -> n=9  median 3 (5th of 9)
# =========================================================================
A="$(newclone A)"
run "$A" fix/a1   standard 100000 100000
run "$A" fix/a2   standard 100000 200000
run "$A" fix/a3   standard 100000 300000
run "$A" fix/a4   standard 100000 400000
run "$A" fix/a5   standard 100000 500000
run "$A" chore/b1 heavy    100000 100000
run "$A" chore/b2 heavy    100000 200000
run "$A" chore/b3 heavy    100000 300000
run "$A" chore/b4 heavy    100000 400000

OUTA="$("$REPO/bin/priest-estimator" --repo "$A" 2>&1)"
JA="$("$REPO/bin/priest-estimator" --repo "$A" --json 2>&1)"

has "overall     : 3x   n=9"                 "$OUTA" "the overall median is the 5th of 9, not a mean"
has "standard      3x   n=5   range 1-5"     "$OUTA" "R8: a cell at exactly n=5 reports its median with n and range"
has "fix           3x   n=5   range 1-5"     "$OUTA" "the type axis reports independently of the tier axis"

# The floor is a floor. A cell one short of it prints no number at all — not a
# number with a warning beside it, which is how an under-powered statistic gets
# quoted later without its caveat.
has "heavy           —      n=4   below the n>=5 floor (R8)"  "$OUTA" "R8: n=4 reports no median, only n and the floor"
has "chore           —      n=4   below the n>=5 floor (R8)"  "$OUTA" "R8: the floor applies per cell on every axis"
if grep -qE 'heavy +[0-9]' <<<"$OUTA"; then
  bad "R8: a below-floor cell printed a statistic anyway"
else
  ok "R8: no statistic leaks from a below-floor cell"
fi

# Mean vs median, made unmistakable: the mean of 1,2,3,4,5 is also 3, so a fixture
# that cannot tell them apart proves nothing. This one can.
#   ratios 1,1,1,1,6  ->  median 1, mean 2
M="$(newclone M)"
run "$M" fix/m1 standard 100000 100000
run "$M" fix/m2 standard 100000 100000
run "$M" fix/m3 standard 100000 100000
run "$M" fix/m4 standard 100000 100000
run "$M" fix/m5 standard 100000 600000
OUTM="$("$REPO/bin/priest-estimator" --repo "$M" 2>&1)"
has "overall     : 1x   n=5" "$OUTM" "the statistic is the median (1), not the mean (2)"
hasnt "overall     : 2x"     "$OUTM" "and one long run does not carry it"

# An even-sized cell takes the midpoint of the two middle values.
#   ratios 1,2,3,4,5,9 -> median (3+4)/2 = 3.5
# =========================================================================
# B — feat/feature is one type, and an unprefixed branch is not a type
#
# USE-CASES 5.5: "feat and feature are one type spelled two ways, so normalise on
# read or the cohort halves and neither half reaches n." Both halves are below the
# floor on their own (3 and 2), so without normalisation this cell reports NOTHING.
# That is the failure this fixture exists to catch, and it is silent.
# =========================================================================
B="$(newclone B)"
run "$B" feat/c1    light 100000 100000
run "$B" feat/c2    light 100000 200000
run "$B" feat/c3    light 100000 300000
run "$B" feature/c4 light 100000 400000
run "$B" feature/c5 light 100000 500000
run "$B" unprefixed-branch-name light 100000 900000

OUTB="$("$REPO/bin/priest-estimator" --repo "$B" 2>&1)"
JB="$("$REPO/bin/priest-estimator" --repo "$B" --json 2>&1)"

has "feat          3x   n=5   range 1-5" "$OUTB" "feat and feature merge into one cell that reaches n"
hasnt "feature "                          "$OUTB" "and 'feature' is not reported as a type of its own"
has "light         3.5x   n=6"            "$OUTB" "an even-sized cell takes the midpoint of the two middle values"

# The near-miss that matters. `split("/")[0]` on a branch with no slash returns the
# WHOLE branch name, which would mint a bogus n=1 type cell per unprefixed branch.
# The live corpus has one (`fix-stale-workout-notifications`).
has "(no prefix)"                  "$OUTB" "an unprefixed branch is reported as having no prefix"
hasnt "unprefixed-branch-name  "   "$OUTB" "and the branch name is not minted as a type"
if [ "$(jq -r '[.metrics[0].by_type[].key] | join(",")' <<<"$JB")" = "feat,(no prefix)" ]; then
  ok "the type axis holds exactly the two real cells"
else
  bad "unexpected type cells: $(jq -c '[.metrics[0].by_type[].key]' <<<"$JB")"
fi

# =========================================================================
# C — what is excluded, and that it is counted rather than dropped
#
# R9's exact claim: a null figure excluded from a ratio is correct; the same figure
# read as zero manufactures a reading. So each exclusion has to appear in a count.
# =========================================================================
C="$(newclone C)"
run "$C" fix/d1 standard -      500000   # no estimate
run "$C" fix/d2 standard 100000 -        # no actual
run "$C" fix/d3 standard 0      100000   # estimate present but zero — not divisible
run "$C" fix/d4 standard 100000 200000   # the only usable one

OUTC="$("$REPO/bin/priest-estimator" --repo "$C" 2>&1)"
JC="$("$REPO/bin/priest-estimator" --repo "$C" --json 2>&1)"

has "1 run(s) wrote no estimate" "$OUTC" "R9: a null estimate is counted, not defaulted"
has "1 run(s) wrote no actual"   "$OUTC" "R9: a null actual is counted, not defaulted"
# A written zero is a different fact about the plugin than an absent field, so it
# gets its own bucket instead of being folded into "no estimate".
has "1 run(s) wrote an estimate of 0" "$OUTC" "a zero estimate is its own bucket, not folded into 'absent'"
has "output tokens — 1 of 4 runs"     "$OUTC" "the usable count is stated against the total"
if [ "$(jq -r '.metrics[0].usable' <<<"$JC")" = "1" ]; then
  ok "only the divisible pair reaches the numerator"
else
  bad "usable count is $(jq -r '.metrics[0].usable' <<<"$JC"), expected 1"
fi
# Division by zero must not appear as a number, an infinity, or a null median that
# reads like a floor result.
hasnt "1e+"      "$OUTC" "no infinity leaks from the zero estimate"
hasnt "Infinity" "$OUTC" "and not spelled out either"

# =========================================================================
# D — one run seen twice is collapsed; one branch's several attempts are not
#
# priest-crusher keeps earlier attempts as prev-run-<date>/STATE.json, and each carried
# its own estimate — so (repo, branch) is the WRONG dedupe key: it would throw four
# of the five live `cdc-per-channel-resubscribe-liveness` attempts away. What must
# not double-count is one run whose state file exists in two places (the main clone
# archives a copy the worktree also holds). Hence a content key.
# =========================================================================
D="$(newclone D)"
run "$D" fix/e1 standard 100000 200000
mkdir -p "$D/.priest/priest-crusher/fix/e1/prev-run-2026-01-01"
# IDENTICAL figures — the same run seen twice. Must collapse.
cp "$D/.priest/priest-crusher/fix/e1/STATE.json" "$D/.priest/priest-crusher/fix/e1/prev-run-2026-01-01/STATE.json"
OUTD="$("$REPO/bin/priest-estimator" --repo "$D" 2>&1)"
JD="$("$REPO/bin/priest-estimator" --repo "$D" --json 2>&1)"
has "1 duplicate state-file copy of one run collapsed" "$OUTD" "two copies of one run collapse to one, and the collapse is reported"
if [ "$(jq -r '.runs_counted' <<<"$JD")" = "1" ] && [ "$(jq -r '.metrics[0].usable' <<<"$JD")" = "1" ]; then
  ok "the collapsed copy does not inflate the denominator"
else
  bad "counted=$(jq -r '.runs_counted' <<<"$JD") usable=$(jq -r '.metrics[0].usable' <<<"$JD"), expected 1/1"
fi

# The other direction, and the one that matters more: two attempts on ONE branch
# with DIFFERENT figures are two predictions and must both count.
E="$(newclone E)"
run "$E" fix/f1 standard 100000 200000
mkdir -p "$E/.priest/priest-crusher/fix/f1/prev-run-2026-01-01"
cat > "$E/.priest/priest-crusher/fix/f1/prev-run-2026-01-01/STATE.json" <<'EOF'
{"branch":"fix/f1","phase":"done","title":"t","effort":{"tier":"standard"},
 "estimate":{"tokens_output":150000,"duration_min":null},
 "actuals":{"tokens_output":null,"tokens_breakdown":{"output":300000},"duration_min":null},
 "assumptions":[],"followups":[],"requirements":[],
 "gates":{"code_review":{"passed":true},"gate_b":{"passed":true}}}
EOF
OUTE="$("$REPO/bin/priest-estimator" --repo "$E" 2>&1)"
JE="$("$REPO/bin/priest-estimator" --repo "$E" --json 2>&1)"
hasnt "collapsed" "$OUTE" "two distinct attempts on one branch are not collapsed"
if [ "$(jq -r '.metrics[0].usable' <<<"$JE")" = "2" ] \
   && [ "$(jq -r '.metrics[0].by_tier[0].branches' <<<"$JE")" = "1" ]; then
  ok "n counts predictions (2) while the branch count stays 1"
else
  bad "usable=$(jq -r '.metrics[0].usable' <<<"$JE") branches=$(jq -r '.metrics[0].by_tier[0].branches' <<<"$JE"), expected 2/1"
fi
has "n counts PREDICTIONS, not branches" "$OUTE" "and the report says which of the two n is"

# =========================================================================
# E — R10: this is a reading of the estimate, not a verdict on the run
# =========================================================================
has "not a worse run"    "$OUTA" "R10: the disclaimer is present"
has "Cost is"            "$OUTA" "R10: cost is named as not-value"
has "(R10)"              "$OUTA" "R10: and the rule is cited"
# Directional value language is the failure mode: a table of ratios reads as a
# leaderboard the moment one cell is called bad.
for w in "wasteful" "inefficient" "too expensive" "worst" "best" "overspent" "bloated"; do
  hasnt "$w" "$OUTA" "R10: no directional value language ($w)"
done
# R5's ban on a composite score applies here as much as in priest-analyze.
for w in "score:" "/100" "grade" "rating"; do
  hasnt "$w" "$OUTA" "R5: no composite score ($w)"
done

# R3 — what was not checked, including the limits that are structural.
has "NOT CHECKED"      "$OUTA" "R3: the section is present"
has "domain"           "$OUTA" "R3: names the cohort axis that is not derivable from state"
has "across plugin versions" "$OUTA" "R3: admits the readings pool across plugin revisions"
has "Anything about quality" "$OUTA" "R3/R29: the quality disqualification is explicit"

# =========================================================================
# F — read-only, and the two prediction metrics are independent
# =========================================================================
# A run may predict tokens and not duration. Reporting one availability figure for
# both would hide which prediction is actually measurable.
G="$(newclone G)"
run "$G" fix/g1 standard 100000 200000 -   -
run "$G" fix/g2 standard -      -      10  20
OUTG="$("$REPO/bin/priest-estimator" --repo "$G" 2>&1)"
has "output tokens — 1 of 2 runs"  "$OUTG" "the token metric counts only the run that predicted tokens"
has "duration (min) — 1 of 2 runs" "$OUTG" "the duration metric counts only the run that predicted duration"

# Read-only, byte for byte. The tool reads other people's clones; nothing it does
# may leave a trace in one.
BEFORE="$(cd "$A" && find . -type f -not -path './.git/*' -exec shasum {} \; | sort)"
"$REPO/bin/priest-estimator" --repo "$A" >/dev/null 2>&1
AFTER="$(cd "$A" && find . -type f -not -path './.git/*' -exec shasum {} \; | sort)"
if [ "$BEFORE" = "$AFTER" ]; then ok "the target clone is byte-identical after the reading"
else bad "the estimator modified the target clone"; fi
has "Nothing was applied" "$OUTA" "the report states it changed nothing"

# Usage errors are errors, not empty reports at exit 0.
if "$REPO/bin/priest-estimator" >/dev/null 2>&1; then
  bad "no --repo exited 0"
else
  ok "no --repo is a usage error, not an empty report"
fi
if "$REPO/bin/priest-estimator" --repo "$A" --floor abc >/dev/null 2>&1; then
  bad "a non-numeric --floor was accepted"
else
  ok "a non-numeric --floor is rejected at the boundary"
fi

# =========================================================================
# G — the dedupe key degenerates for a run that wrote nothing
#
# [repo, run, null, null, null, null] is identical for EVERY attempt on a branch
# that wrote no figures, so two distinct non-terminal runs collapsed into one and
# the report called them copies of each other. That is a false claim about the
# data, not merely a lost row, and non-terminal runs are 21 of 58 in the corpus —
# this is the common case, not a contrived one.
# =========================================================================
H="$(newclone H)"
run "$H" fix/h1 standard - -
mkdir -p "$H/.priest/priest-crusher/fix/h1/prev-run-2026-01-01"
cat > "$H/.priest/priest-crusher/fix/h1/prev-run-2026-01-01/STATE.json" <<'EOF'
{"branch":"fix/h1","phase":"execute","title":"t","effort":{"tier":"standard"},
 "estimate":{"tokens_output":null,"duration_min":null},
 "actuals":{"tokens_output":null,"tokens_breakdown":{"output":null},"duration_min":null},
 "assumptions":[],"followups":[],"requirements":[],"gates":{}}
EOF
OUTH="$("$REPO/bin/priest-estimator" --repo "$H" 2>&1)"
JH="$("$REPO/bin/priest-estimator" --repo "$H" --json 2>&1)"
hasnt "collapsed" "$OUTH" "two distinct runs that wrote no figures are not called duplicates"
if [ "$(jq -r '.runs_counted' <<<"$JH")" = "2" ] \
   && [ "$(jq -r '.duplicate_copies_collapsed' <<<"$JH")" = "0" ]; then
  ok "both figureless runs stay in the denominator"
else
  bad "counted=$(jq -r '.runs_counted' <<<"$JH") collapsed=$(jq -r '.duplicate_copies_collapsed' <<<"$JH"), expected 2/0"
fi
has "2 run(s) wrote no estimate" "$OUTH" "and both are counted as having written no estimate"
# The near-miss: the dedupe must STILL fire for two copies that do carry figures.
# Clone D above proves that direction, so this pair brackets the fix.

# =========================================================================
# H — an estimate present but not divisible is counted, never dropped
#
# `no_estimate` tested type, `zero_estimate` tested == 0, and the numerator tested
# > 0 — so a NEGATIVE estimate satisfied none of them. One run in the denominator
# with nothing accounting for it.
# =========================================================================
I="$(newclone I)"
run "$I" fix/i1 standard -5000 100000
OUTI="$("$REPO/bin/priest-estimator" --repo "$I" 2>&1)"
JI="$("$REPO/bin/priest-estimator" --repo "$I" --json 2>&1)"
has "1 run(s) wrote an estimate of 0 or less" "$OUTI" "a negative estimate lands in the not-divisible bucket"
if [ "$(jq -r '.metrics[0].excluded.unusable_estimate' <<<"$JI")" = "1" ] \
   && [ "$(jq -r '.metrics[0].usable' <<<"$JI")" = "0" ]; then
  ok "it is excluded from the numerator and counted in exactly one bucket"
else
  bad "unusable=$(jq -r '.metrics[0].excluded.unusable_estimate' <<<"$JI") usable=$(jq -r '.metrics[0].usable' <<<"$JI"), expected 1/0"
fi

# =========================================================================
# H2 — the plausibility bound applies to BOTH sides of the ratio
#
# Guarding only the divisor let an actual of 0 through as a legitimate ratio of 0:
# it entered the sample, moved the median, and printed in the range, with no bucket
# counting it. The coverage invariant above cannot catch this one — a zero actual is
# counted as USABLE, so the buckets balance while the statistic is wrong. That is
# why this is a fixture and not a corollary.
#
# Ratios 1,2,3,4,5 plus one 0. Five believable values give median 3; counting the
# zero makes six and gives (2+3)/2 = 2.5. Six runs, not five, because at n=4 the
# floor suppresses the statistic entirely and the fixture would prove nothing.
# =========================================================================
Z="$(newclone Z)"
run "$Z" fix/z1 standard 100000 100000
run "$Z" fix/z2 standard 100000 200000
run "$Z" fix/z3 standard 100000 300000
run "$Z" fix/z4 standard 100000 400000
run "$Z" fix/z5 standard 100000 500000
run "$Z" fix/z6 standard 100000 0
OUTZ="$("$REPO/bin/priest-estimator" --repo "$Z" 2>&1)"
JZ="$("$REPO/bin/priest-estimator" --repo "$Z" --json 2>&1)"
has "1 run(s) wrote an actual of 0 or less" "$OUTZ" "a zero actual lands in the not-believable bucket"
hasnt "range 0-"  "$OUTZ" "and does not print as the bottom of the range"
if [ "$(jq -r '.metrics[0].usable' <<<"$JZ")" = "5" ] \
   && [ "$(jq -r '.metrics[0].excluded.unusable_actual' <<<"$JZ")" = "1" ]; then
  ok "the zero actual is excluded from the numerator and counted once"
else
  bad "usable=$(jq -r '.metrics[0].usable' <<<"$JZ") unusable_actual=$(jq -r '.metrics[0].excluded.unusable_actual' <<<"$JZ"), expected 5/1"
fi
# The statistic itself must move. Without this assertion the fix could be reverted
# and only the bucket count would notice.
has "overall     : 3x   n=5"   "$OUTZ" "the median is computed over the five believable ratios"
hasnt "overall     : 2.5x"     "$OUTZ" "and not over six with the zero included"

# =========================================================================
# I — the column pad is computed, not truncated
#
# A fixed 12-character truncation rendered two distinct types as one row while the
# JSON stayed correct — and nobody re-reads the JSON to check a table.
# =========================================================================
K="$(newclone K)"
for i in 1 2 3 4 5; do run "$K" "reallylongprefix/k$i" standard 100000 "$((i * 100000))"; done
for i in 1 2 3 4 5; do run "$K" "reallylongprefixX/l$i" standard 100000 "$((i * 100000))"; done
OUTK="$("$REPO/bin/priest-estimator" --repo "$K" 2>&1)"
has "reallylongprefix "  "$OUTK" "a long type name is not truncated"
has "reallylongprefixX"  "$OUTK" "and a longer one that shares its prefix stays distinct"
if [ "$(grep -c 'reallylongprefix  ' <<<"$OUTK")" -gt 0 ] && [ "$(grep -c 'reallylongprefixX ' <<<"$OUTK")" -gt 0 ]; then
  ok "both long type cells render as separate rows"
else
  bad "the long type cells collapsed in the text output"
fi

# --floor is documented where usage() can print it: an undocumented flag that
# defeats R8 is worse than a documented one, because the number it makes looks
# like every other number on the page.
USAGE="$("$REPO/bin/priest-estimator" --help 2>&1)"
has "--floor"        "$USAGE" "the floor override appears in usage"
has "DEFEATS R8"     "$USAGE" "and usage says what lowering it costs"
has "not quotable"   "$USAGE" "and that its output must not be quoted"

# COVERAGE INVARIANT. Every run that did not reach the numerator must be named by
# at least one excluded bucket. The buckets overlap on purpose — a run can write
# neither an estimate nor an actual — so the check is `>=` rather than `==`; an
# equality here would be false for a legitimate double-count and would have to be
# weakened until it stopped testing anything.
#
# This is the invariant the negative estimate broke, and it is stated arithmetically
# so it catches the NEXT hole without anyone having to think of it first. Verified
# to fail against the pre-fix code on clone I: gap 1, buckets 0.
# EVERY fixture clone, not a chosen few. The invariant is only a guard if adding a
# bucket forces it to be updated, and it is only forced if the clone that populates
# the new bucket is in this loop. F5 added `unusable_actual` and this list did not
# include clone Z, so the check kept passing over a gap it was written to catch.
for CL in "$A" "$C" "$I" "$H" "$Z" "$M" "$B" "$D" "$E" "$G" "$K"; do
  J="$("$REPO/bin/priest-estimator" --repo "$CL" --json 2>&1)"
  for m in 0 1; do
    if [ "$(jq -r --argjson m "$m" '.metrics[$m] | ([.excluded[]] | add) >= (.total - .usable)' <<<"$J")" = "true" ]; then
      ok "every unusable run is named by a bucket ($(basename "$CL"), metric $m)"
    else
      bad "runs unaccounted for in $(basename "$CL") metric $m: $(jq -c --argjson m "$m" '.metrics[$m]|{usable,total,excluded}' <<<"$J") — a bucket was added without being counted here"
    fi
  done
done

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
