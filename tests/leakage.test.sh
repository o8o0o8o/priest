#!/usr/bin/env bash
# leakage.test.sh — was the fix already in the input.
#
# The assertion that carries this suite is that the reading is COMPUTED. A declared
# boolean would be a self-report, which USE-CASES 2.1 disqualifies, so every case
# below builds a real bundle and a real landed diff and checks the overlap that falls
# out of them. Nothing here asks a fixture to state its own answer.
#
# Also held:
#
#   a line present in both bundle and diff counts; a line in neither does not
#   indentation differs between a quote and the landed line, and must not matter
#   a DELETED line was not written by the run and is not in the denominator
#   the length floor excludes short lines, and the UNFLOORED reading prints beside it
#   a missing bundle and a not-landed run are unmeasured, never 0% overlap
#   the pooled rate is over LINES, not averaged over runs
#   examples are capped and truncated — the bundle is identified data
#   R7 / R9 / R10 discipline in the output
#
# Usage: bash tests/leakage.test.sh

set -uo pipefail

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

L() { "$REPO/bin/priest-leakage" "$@" 2>&1; }

newrepo() { # <name> -> path
  local c="$TMP/$1"
  mkdir -p "$c"; git -C "$c" init -q -b main 2>/dev/null || { git -C "$c" init -q; git -C "$c" checkout -q -b main; }
  printf 'first line of the original file\n' > "$c/f.txt"
  git -C "$c" add -A; git -C "$c" commit -qm "init"
  printf '%s' "$c"
}

state() { # <repo> <branch>
  mkdir -p "$1/.priest/priest-crusher/$2"
  jq -cn --arg b "$2" '{branch:$b, phase:"done", estimate:{}, actuals:{}, gates:{}, pr_url:null}' \
    > "$1/.priest/priest-crusher/$2/STATE.json"
}

# A bundle is the artifact priest-lurker emits. Only the human-written strings matter here —
# task, each finding's claim and provenance, and the gaps.
bundle() { # <path> <claim-line>...
  local p="$1"; shift
  local args=(); local c
  for c in "$@"; do args+=(--arg "c$((${#args[@]}/2))" "$c"); done
  jq -n "${args[@]}" '
    { schema_version:1, profile:"p", task:"do the thing",
      gathered_at:"2026-01-01T00:00:00Z", sensitivity:"local-only",
      sources:[], gaps:[],
      findings: [ $ARGS.named | to_entries[] | {id:"f1", source_id:"s", claim:.value, provenance:"x"} ] }' \
    > "$p"
}

# ==========================================================================
# A — a line the bundle carried and the run added is a match; one it did not, is not
# ==========================================================================
A="$(newrepo A)"
LEAKED='if (payload.retryCount > maxRetries) { abort(payload); }'
OWN='const unrelatedHelperValueComputedHere = 42;'
( cd "$A" && printf '%s\n%s\n' "$LEAKED" "$OWN" >> f.txt && git add -A && git commit -qm "run: add two lines" )
git -C "$A" branch fix/a HEAD
state "$A" fix/a
BA="$TMP/bundle-a.json"
bundle "$BA" "$LEAKED"

OUTA="$(L --repo "$A" --run fix/a --bundle "$BA")"
JA="$(L --repo "$A" --run fix/a --bundle "$BA" --json)"
[ "$(jq -r '.matched_lines' <<<"$JA")" = "1" ] && ok "A: the line the bundle carried is matched" || bad "A: matched_lines"
[ "$(jq -r '.scored_lines' <<<"$JA")"  = "2" ] && ok "A: the line it did not carry is in the denominator, not excluded" || bad "A: scored_lines"
has "1/2 added line(s) were already in the bundle (50%)" "$OUTA" "A: the overlap is reported as a rate over lines"
has "RUNS WHOSE ADDED LINES WERE IN THE BUNDLE"          "$OUTA" "A: the run is listed"

# ==========================================================================
# B — indentation must not matter. A bundle quotes a snippet at whatever depth the
#     quoter chose; the landed line is at the file's depth. Normalisation is
#     whitespace-only for exactly this case.
# ==========================================================================
B="$(newrepo B)"
( cd "$B" && printf '        %s\n' "$LEAKED" >> f.txt && git add -A && git commit -qm "run: indented" )
git -C "$B" branch fix/b HEAD
state "$B" fix/b
BB="$TMP/bundle-b.json"
bundle "$BB" "    $LEAKED"
JB="$(L --repo "$B" --run fix/b --bundle "$BB" --json)"
[ "$(jq -r '.matched_lines' <<<"$JB")" = "1" ] \
  && ok "B: the same line at a different indent still matches" || bad "B: indentation defeated the match"

# ==========================================================================
# C — a DELETED line was not written by the run and is not in the denominator
# ==========================================================================
C="$(newrepo C)"
( cd "$C" && printf '%s\n' "$LEAKED" >> f.txt && git add -A && git commit -qm "setup" )
( cd "$C" && printf 'first line of the original file\n' > f.txt && git add -A && git commit -qm "run: delete it" )
git -C "$C" branch fix/c HEAD
state "$C" fix/c
BC="$TMP/bundle-c.json"
bundle "$BC" "$LEAKED"
JC="$(L --repo "$C" --run fix/c --bundle "$BC" --json)"
[ "$(jq -r '.matched_lines' <<<"$JC")" = "0" ] \
  && ok "C: a deleted line is not an added line" || bad "C: a deletion was counted as leakage"

# ==========================================================================
# D — the length floor, and the unfloored reading beside it
# ==========================================================================
D="$(newrepo D)"
SHORT='  }'
( cd "$D" && printf '%s\n%s\n' "$SHORT" "$OWN" >> f.txt && git add -A && git commit -qm "run: one short one long" )
git -C "$D" branch fix/d HEAD
state "$D" fix/d
BD="$TMP/bundle-d.json"
bundle "$BD" "$SHORT"
JD="$(L --repo "$D" --run fix/d --bundle "$BD" --json)"
[ "$(jq -r '.matched_lines' <<<"$JD")" = "0" ] \
  && ok "D: a brace shorter than the floor is not counted as leakage" || bad "D: the floor did not apply"
[ "$(jq -r '.rows[0].rate_unfloored' <<<"$JD")" != "null" ] \
  && ok "D: the unfloored reading is computed too, so the floor is visible" || bad "D: no unfloored reading"
JD0="$(L --repo "$D" --run fix/d --bundle "$BD" --min-line 0 --json)"
[ "$(jq -r '.matched_lines' <<<"$JD0")" = "1" ] \
  && ok "D: --min-line 0 counts it — the floor is a stated limit, not a law" || bad "D: --min-line 0 ignored"
OUTD="$(L --repo "$D" --run fix/d --bundle "$BD")"
has "a STATED limit, not a threshold (R7)" "$OUTD" "D: the floor names itself as a stated limit"
has "line floor   : 24 characters"         "$OUTD" "D: the floor in force is printed"

# ==========================================================================
# E — a missing bundle and a not-landed run are unmeasured, never 0% overlap
# ==========================================================================
OUTE="$(L --repo "$A" --run fix/a --bundle "$BA" --min-line 999)"
has "n=0" "$OUTE" "E: a floor that excludes everything yields n=0, not 0%"

F="$(newrepo F)"
git -C "$F" checkout -q -b fix/unlanded
( cd "$F" && printf '%s\n' "$LEAKED" >> f.txt && git add -A && git commit -qm "run" )
git -C "$F" checkout -q main
state "$F" fix/unlanded
BF="$TMP/bundle-f.json"
bundle "$BF" "$LEAKED"
OUTF="$(L --repo "$F" --run fix/unlanded --bundle "$BF")"
JF="$(L --repo "$F" --run fix/unlanded --bundle "$BF" --json)"
has "not measured (counted, never reported as no leakage)" "$OUTF" "F: an unmeasurable pair is counted where it was excluded"
has "no commits on the default branch"                     "$OUTF" "F: the reason is named"
[ "$(jq -r '.rate' <<<"$JF")" = "null" ] && ok "F: the rate is null, not 0" || bad "F: rate should be null"

OUTG="$(L --repo "$A" --run fix/a --bundle "$TMP/no-such-bundle.json" 2>&1)"
[ $? -ne 0 ] && ok "G: a --bundle path that does not exist is refused at the boundary" \
  || bad "G: a missing --bundle was accepted"

# The bundle-missing STATE is reached through the handoff corpus, not through
# --bundle: that is the real case, because a bundle is gitignored and profile-scoped
# and is usually gone by the time anyone asks.
HC="$TMP/corpus"; mkdir -p "$HC"
printf '%s\n' "$(jq -cn --arg r "$A" '{schema:1, at:"2026-01-01T00:00:00Z", run_id:"fix/a", profile:"p",
  stage_from:"ripper", stage_to:"crusher", artifact_type:"decomposition",
  artifact_ref:"/x", readable:true, cost_tokens:null, cost_wall_clock_seconds:null,
  metadata:{context_bundle_ref:"/nope/gone.json"}}')" > "$HC/handoff.jsonl"
OUTH="$(PRIEST_LOG="$HC/decisions.jsonl" L --repo "$A")"
JH="$(PRIEST_LOG="$HC/decisions.jsonl" L --repo "$A" --json)"
has "the bundle is gone" "$OUTH" "H: a deleted bundle is a missing measurement, named as one"
[ "$(jq -r '.rate' <<<"$JH")" = "null" ] && ok "H: and yields no rate" || bad "H: rate should be null"
[ "$(jq -r '.rows[0].state' <<<"$JH")" = "bundle-missing" ] \
  && ok "H: the pair came from the handoff corpus, not from --bundle" || bad "H: handoff pairing"

# ==========================================================================
# N — the handoff corpus is MACHINE-GLOBAL, so a pair is read once, not once
#     per --repo, and the clone that owns the run is the one it is attributed to
# ==========================================================================
N1="$(newrepo N1)"
N2="$(newrepo N2)"
( cd "$N1" && printf '%s\n' "$LEAKED" >> f.txt && git add -A && git commit -qm "run" )
git -C "$N1" branch fix/n HEAD
state "$N1" fix/n
NC="$TMP/corpus-n"; mkdir -p "$NC"
BN="$TMP/bundle-n.json"
bundle "$BN" "$LEAKED"
printf '%s\n' "$(jq -cn --arg b "$BN" '{schema:1, at:"2026-01-01T00:00:00Z", run_id:"fix/n", profile:"p",
  stage_from:"ripper", stage_to:"crusher", artifact_type:"decomposition",
  artifact_ref:"/x", readable:true, cost_tokens:null, cost_wall_clock_seconds:null,
  metadata:{context_bundle_ref:$b}}')" > "$NC/handoff.jsonl"

JN="$(PRIEST_LOG="$NC/decisions.jsonl" L --repo "$N1" --repo "$N2" --json)"
[ "$(jq -r '.pairs_seen' <<<"$JN")" = "1" ] \
  && ok "N: one handoff row is one pair, whatever --repo is repeated" || bad "N: pairs_seen doubled per --repo"
[ "$(jq -r '.rows[0].repo' <<<"$JN")" = "$N1" ] \
  && ok "N: the pair is attributed to the clone that actually holds the run" || bad "N: wrong clone"
[ "$(jq -r '.matched_lines' <<<"$JN")" = "1" ] \
  && ok "N: and the overlap is counted once, not once per clone" || bad "N: matched_lines multiplied"

# A run the named clones do not hold is OUT OF SCOPE — nobody asked about it. That
# is not the same as a run that landed nothing, and collapsing the two would report
# every other clone's runs as unmeasurable-because-not-landed.
OUTN2="$(PRIEST_LOG="$NC/decisions.jsonl" L --repo "$N2")"
JN2="$(PRIEST_LOG="$NC/decisions.jsonl" L --repo "$N2" --json)"
has "a clone --repo did not name" "$OUTN2" "N: an out-of-scope run says so"
[ "$(jq -r '.rows[0].state' <<<"$JN2")" = "run-not-in-scope" ] \
  && ok "N: …as its own state, not as not-landed" || bad "N: state was $(jq -r '.rows[0].state' <<<"$JN2")"

# A clone whose default branch cannot be resolved is a STATE, not a skip. Written as
# a bare `continue`, the pair left no row at all and `pairs_seen` lost it — the
# report's own arithmetic then did not account for every pair it was given.
NB="$TMP/nodefault"; mkdir -p "$NB"
git -C "$NB" init -q -b weird >/dev/null 2>&1
printf 'x\n' > "$NB/f.txt"; git -C "$NB" add -A >/dev/null 2>&1; git -C "$NB" commit -qm init >/dev/null 2>&1
mkdir -p "$NB/.priest/priest-crusher/fix/nb"
jq -cn '{branch:"fix/nb", phase:"done", estimate:{}, actuals:{}, gates:{}, pr_url:null}' \
  > "$NB/.priest/priest-crusher/fix/nb/STATE.json"
BNB="$TMP/bundle-nb.json"
bundle "$BNB" "$LEAKED"
JNB="$(L --repo "$NB" --run fix/nb --bundle "$BNB" --json 2>/dev/null)"
[ "$(jq -r '.pairs_seen' <<<"$JNB")" = "1" ] \
  && ok "P: an unresolvable default branch still accounts for its pair" \
  || bad "P: the pair vanished — pairs_seen = $(jq -r '.pairs_seen' <<<"$JNB")"
[ "$(jq -r '.rows[0].state' <<<"$JNB")" = "no-default-branch" ] \
  && ok "P: …as its own state, and main is never assumed" \
  || bad "P: state was $(jq -r '.rows[0].state' <<<"$JNB")"

# ==========================================================================
# O — pr_url comes from the ENUMERATOR, not from a clone-relative state path.
#     A run's state lives in its own worktree, so the clone-relative path resolves
#     to nothing for every real run — and without pr_url the `squash` arm of
#     priest_landed_commits can never fire, so a squash-merged run reports
#     not-landed: "nothing to measure", which reads as a clean corpus.
# ==========================================================================
O="$(newrepo O)"
# A REAL git worktree, because the enumerator scans `git worktree list` and a bare
# directory under .claude/worktrees/ is not a worktree. That is the point: the run's
# state is reachable through the enumerator and NOT through a clone-relative path.
git -C "$O" worktree add -q -b fix/o "$O/.claude/worktrees/fix-o" >/dev/null 2>&1 \
  || { echo "SKIP: git worktree add unavailable"; exit 77; }
mkdir -p "$O/.claude/worktrees/fix-o/.priest/priest-crusher/fix/o"
jq -cn '{branch:"fix/o", phase:"done", estimate:{}, actuals:{}, gates:{},
         pr_url:"https://github.com/o/r/pull/42"}' \
  > "$O/.claude/worktrees/fix-o/.priest/priest-crusher/fix/o/STATE.json"
# The run's own commit stays on its branch and never lands — so the tip is NOT an
# ancestor of main and the `direct` arm cannot fire, and there is no merge commit
# either. What landed is ONE squash commit on main whose subject ends `(#42)`, which
# only `pr_url` can find. Exactly the shape that reported not-landed before.
( cd "$O/.claude/worktrees/fix-o" && printf 'work in progress\n' >> f.txt \
  && git add -A && git commit -qm "run: unlanded branch commit" )
( cd "$O" && printf '%s\n' "$LEAKED" >> f.txt && git add -A \
  && git commit -qm "run: land the fix (#42)" )
BO="$TMP/bundle-o.json"
bundle "$BO" "$LEAKED"
JO="$(L --repo "$O" --run fix/o --bundle "$BO" --json)"
[ "$(jq -r '.rows[0].state' <<<"$JO")" = "measured" ] \
  && ok "O: a squash-merged run whose state is in a worktree resolves as landed" \
  || bad "O: reported $(jq -r '.rows[0].state' <<<"$JO") — pr_url did not reach priest_landed_commits"
[ "$(jq -r '.rows[0].mapping' <<<"$JO")" = "squash" ] \
  && ok "O: …through the squash arm, which is the one pr_url unlocks" \
  || bad "O: mapping was $(jq -r '.rows[0].mapping' <<<"$JO")"

# ==========================================================================
# I — pooled over LINES, not averaged over runs
# ==========================================================================
has "pooled over lines rather than averaged over runs" "$OUTA" "I: the pooling is stated where it prints"

# ==========================================================================
# J — examples are capped and truncated; the bundle is identified data
# ==========================================================================
J="$(newrepo J)"
BJ="$TMP/bundle-j.json"
LINES=()
for i in 1 2 3 4 5 6 7; do LINES+=("const leakedValueNumber${i} = computeSomethingLongEnough(${i});"); done
( cd "$J" && printf '%s\n' "${LINES[@]}" >> f.txt && git add -A && git commit -qm "run: seven leaked lines" )
git -C "$J" branch fix/j HEAD
state "$J" fix/j
bundle "$BJ" "${LINES[@]}"
JJ="$(L --repo "$J" --run fix/j --bundle "$BJ" --json)"
[ "$(jq -r '.rows[0].matched' <<<"$JJ")" = "7" ] && ok "J: all seven match" || bad "J: matched count"
[ "$(jq -r '.rows[0].examples | length' <<<"$JJ")" = "5" ] \
  && ok "J: examples are capped at 5 — a report is not a copy of an identified artifact" || bad "J: example cap"
LONG="$(printf 'x%.0s' $(seq 1 300))"
K="$(newrepo K)"
( cd "$K" && printf 'const v = "%s";\n' "$LONG" >> f.txt && git add -A && git commit -qm "run: very long line" )
git -C "$K" branch fix/k HEAD
state "$K" fix/k
BK="$TMP/bundle-k.json"
bundle "$BK" "const v = \"$LONG\";"
JK="$(L --repo "$K" --run fix/k --bundle "$BK" --json)"
[ "$(jq -r '.rows[0].examples[0] | length' <<<"$JK")" -le 120 ] \
  && ok "K: an example is truncated at 120 characters" || bad "K: example not truncated"

# ==========================================================================
# L — the discipline the report is required to carry
# ==========================================================================
has "Computed against the artifact, never declared" "$OUTA" "L: computed-not-declared is stated (USE-CASES 2.1)"
has "IT IS NOT ONE"                                 "$OUTA" "L: it says plainly it is not a quality reading (R10)"
has "NOT CHECKED"                                   "$OUTA" "L: R3 — what this report did not examine"
has "A fix described in PROSE"                      "$OUTA" "L: the main blind spot is named"
has "bias is"                                       "$OUTA" "L: the direction of the bias is named"
has "no bundle"                                     "$OUTA" "L: the read-only / no-egress line is printed"

# ==========================================================================
# M — arguments and exit status
# ==========================================================================
L --repo "$A" >/dev/null 2>&1
[ $? -eq 0 ] && ok "M: exits 0 — a report, not a gate" || bad "M: non-zero exit"
"$REPO/bin/priest-leakage" --repo "$A" --bundle "$BA" >/dev/null 2>&1
[ $? -ne 0 ] && ok "M: --bundle without --run is refused — an overlap needs one run" || bad "M: unattributed bundle accepted"
"$REPO/bin/priest-leakage" --repo "$A" --min-line nope >/dev/null 2>&1
[ $? -ne 0 ] && ok "M: a non-numeric --min-line is refused" || bad "M: bad --min-line accepted"
"$REPO/bin/priest-leakage" --nope >/dev/null 2>&1
[ $? -ne 0 ] && ok "M: an unknown argument is refused, never ignored" || bad "M: unknown argument accepted"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
