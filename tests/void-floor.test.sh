#!/usr/bin/env bash
# void-floor.test.sh — Q4, the verification floor, and the guard on its vocabulary.
#
# Four properties whose removal would leave a reading that still runs, still looks
# like a number, and no longer means what USE-CASES §6.2 says it means:
#
#   1. The four outcomes are distinguished ON REAL RUN STATE (R21 — a fixture is
#      necessary and not sufficient, and the four defects that produced that rule
#      were all fixtures asserting the same wrong assumption the reader made).
#   2. The population is CLOSED. Buckets sum to the runs seen, or a run is being
#      dropped from every denominator and the rate is a claim about nothing.
#   3. No rate below n=5 (R8), printed as a REFUSAL rather than an omission — a
#      reader cannot tell a suppressed number from a forgotten one.
#   4. The dimension vocabulary cannot drift from classify.jq's copy — AND the
#      drift check cannot silently die. An extraction that stops matching compares
#      empty against empty and reports agreement it never checked, which is the
#      failure observations.jq's header records for a drifting copy of gb_readable,
#      arriving one level up. Property 4 is the reason the copy is defensible at
#      all, so a dead check is worse here than elsewhere.
#
# Usage: bash tests/void-floor.test.sh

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
VF="$REPO/bin/priest-void-floor"
MOD="$REPO/lib/void-floor.jq"
CLASSIFY="$REPO/lib/classify.jq"
pass=0; fail=0

ok()   { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad()  { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }
has()  { if grep -qF -- "$1" <<<"$2"; then ok "$3"; else bad "$3 — missing: $1"; fi; }
hasnt(){ if grep -qF -- "$1" <<<"$2"; then bad "$3 — present: $1"; else ok "$3"; fi; }

command -v jq >/dev/null 2>&1 || { echo "SKIP: jq not installed"; exit 77; }
[ -f "$VF" ]  || { echo "FAIL: $VF not found"; exit 1; }
[ -f "$MOD" ] || { echo "FAIL: $MOD not found"; exit 1; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

read_one() { # <state-file> -> the run-level read, compact
  jq -c -L "$REPO/lib" 'include "void-floor"; void_floor_measurable' "$1"
}

# A state file carrying one define-disclaimer entry of a given shape.
entry_state() { # <path> <branch> <json-entry>
  jq -n --arg b "$2" --argjson e "$3" \
    '{branch:$b, phase:"done", title:"t", history:[$e]}' > "$1"
}

# ==========================================================================
# A — the module loads and exports what bin/priest-void-floor references
#
# Not a formality: a jq module missing one def COMPILES, and the caller then dies
# inside a per-run jq. For a report that means an exit-0 summary of nothing, which
# is the "stale dashboard read as a current one" failure this repo refuses to fail
# open on. The names below are the ones the command actually calls.
# ==========================================================================
if jq -n -L "$REPO/lib" \
     'include "void-floor"; [ canonical_dimensions, dimension_canonical("x"), void_floor_measurable ] | empty' \
     >/dev/null 2>&1; then
  ok "the module loads and every def the command references resolves"
else
  bad "the module does not load, or is missing a def bin/priest-void-floor calls"
fi

# ==========================================================================
# B — the four outcomes, EACH FROM A REAL CORPUS RUN (R21)
#
# The frozen corpus is outside every repository on purpose (it is identified data),
# so this block SKIPS rather than fails when it is absent — but it is the block
# that matters. A green suite with this skipped has proved the fixtures agree with
# the reader, which is exactly what R21 says proves nothing.
# ==========================================================================
CORPUS="${PRIEST_CORPUS:-$HOME/.claude/priest/corpus/state}"
if [ -d "$CORPUS" ]; then
  # Find one real run per outcome by asking the module, then assert the SHAPE that
  # made it that outcome — so the test fails if the reader and the state disagree,
  # not merely if the reader is self-consistent.
  for want in decomposable undecomposable clean no-entry; do
    found=""
    for f in "$CORPUS"/*STATE.json; do
      [ -f "$f" ] || continue
      got="$(read_one "$f" | jq -r '.outcome')"
      [ "$got" = "$want" ] && { found="$f"; break; }
    done
    if [ -z "$found" ]; then
      printf 'skip  no real run in the corpus reads as %s\n' "$want"
      continue
    fi
    row="$(read_one "$found")"
    case "$want" in
      decomposable)
        n="$(jq -r '[(.history // [])[] | select(.phase=="define-disclaimer") | (.dimensions // [])[]] | length' "$found")"
        if [ "${n:-0}" -gt 0 ]; then ok "real run reads decomposable, and its state does carry dimensions[] (n=$n)"
        else bad "a run read as decomposable with no dimensions[] in its state"; fi
        # A decomposable run must commit to an answer; that is what measurable means.
        if [ "$(jq -r '.test_coverage_2 | type' <<<"$row")" = "boolean" ]; then
          ok "decomposable commits to true/false rather than null"
        else bad "decomposable left test_coverage_2 null — then it was not decomposable"; fi ;;
      undecomposable)
        if [ "$(jq -r '.measurable' <<<"$row")" = "false" ] && [ "$(jq -r '.test_coverage_2' <<<"$row")" = "null" ]; then
          ok "real run reads undecomposable, and is NOT measurable and NOT a negative"
        else bad "undecomposable was counted as measurable or as a negative — the one thing R9/R11 forbid"; fi ;;
      clean)
        r="$(jq -r '[(.history // [])[] | select(.phase=="define-disclaimer") | .result] | last' "$found")"
        if [ "$r" = "not-required" ]; then ok "real run reads clean, and its state does record result: not-required"
        else bad "a run read as clean whose result is '$r', not not-required"; fi
        if [ "$(jq -r '.measurable' <<<"$row")" = "true" ] && [ "$(jq -r '.test_coverage_2' <<<"$row")" = "false" ]; then
          ok "clean is a MEASURED negative, not an absence"
        else bad "clean was not treated as a measured negative"; fi ;;
      no-entry)
        n="$(jq -r '[(.history // [])[] | select(.phase=="define-disclaimer")] | length' "$found")"
        if [ "${n:-0}" -eq 0 ]; then ok "real run reads no-entry, and its state carries no define-disclaimer entry"
        else bad "a run read as no-entry that has $n disclaimer entries"; fi
        if [ "$(jq -r '.measurable' <<<"$row")" = "false" ]; then ok "no-entry is not measured"
        else bad "no-entry was counted as measured"; fi ;;
    esac
  done

  # The corpus reading itself: real numbers, seen (R21's sharpened form — "the
  # command ran without error" is not validation).
  OUT="$("$VF" --corpus "$CORPUS" 2>&1)"
  has "buckets -> runs" "$OUT" "the corpus reading prints the buckets-to-runs invariant"
  has "runs -> files"   "$OUT" "and the runs-to-files invariant, which is the one a lost row breaks"
  has "closed"          "$OUT" "and both close on real data"
  has "readability"     "$OUT" "and publishes the readability rate beside the rate (R39)"
  J="$("$VF" --corpus "$CORPUS" --json 2>/dev/null)"
  if [ "$(jq -r '.accounting_closes' <<<"$J")" = "true" ]; then
    ok "json: accounting_closes is true on the real corpus"
  else bad "json: the buckets do not sum to the runs seen on real data"; fi
  # Not a threshold on the rate itself — that would freeze a measurement into a
  # test. Only that a rate WAS reportable, so the refusal branch is not the only
  # branch this suite ever exercises against real data.
  if [ "$(jq -r '.rate_reported' <<<"$J")" = "true" ]; then
    ok "json: the real corpus is large enough to report a rate at all"
  else printf 'skip  the corpus has fewer than 5 measurable runs\n'; fi
  if [ "$(jq -r '.positives | length' <<<"$J")" -gt 0 ]; then
    ok "json: the void-floor runs are NAMED, so the sample travels with the rate (R40)"
  else printf 'skip  no void-floor runs in this corpus to name\n'; fi
else
  printf 'skip  frozen corpus not present at %s — R21 validation not run\n' "$CORPUS"
fi

# ==========================================================================
# C — the shapes the corpus may not contain, and the two directions of the
#     unknown-dimension rule
#
# A POSITIVE SURVIVES AN UNKNOWN; A NEGATIVE DOES NOT. If test-coverage is named,
# nothing can talk it away. If it is not named and some string missed the
# vocabulary, test-coverage may be hiding inside that string, so the run is not a
# measured negative. Getting this backwards is the fail-open: it would rule out
# a dimension the reader could not read.
# ==========================================================================
entry_state "$TMP/tc.json" fix/a '{"phase":"define-disclaimer","dimensions":["Test coverage"]}'
if [ "$(read_one "$TMP/tc.json" | jq -r '.test_coverage_2')" = "true" ]; then
  ok "a capitalised 'Test coverage' normalises and counts"
else bad "the alias table did not normalise 'Test coverage'"; fi

entry_state "$TMP/unk.json" fix/b '{"phase":"define-disclaimer","dimensions":["reversibility-residue(additive column)"]}'
R="$(read_one "$TMP/unk.json")"
if [ "$(jq -r '.outcome' <<<"$R")" = "undecomposable" ] && [ "$(jq -r '.test_coverage_2' <<<"$R")" = "null" ]; then
  ok "an unreadable dimension makes the run undecomposable, not a negative"
else bad "an unreadable dimension was resolved to a negative — test-coverage could be hiding in it"; fi

entry_state "$TMP/mix.json" fix/c '{"phase":"define-disclaimer","dimensions":["test-coverage","reversibility-residue(additive column)"]}'
if [ "$(read_one "$TMP/mix.json" | jq -r '.test_coverage_2')" = "true" ]; then
  ok "a named test-coverage still counts alongside an unreadable string"
else bad "an unreadable string suppressed a POSITIVE — nothing may talk a named dimension away"; fi

# The residue is the exact string USE-CASES §5.2 calls out. A substring map would
# match it as `reversibility`; the alias table must not.
if [ "$(jq -n -L "$REPO/lib" 'include "void-floor"; dimension_canonical("reversibility-residue(additive column)")' -r)" = "unknown" ]; then
  ok "the residue string misses the table rather than matching 'reversibility' (§5.2)"
else bad "the residue string resolved to a dimension — this is a substring map, not an alias table"; fi

# Bare `required` with nothing decomposable: the measured fail-open USE-CASES §5.2
# documents, and Q4's not-measurable bucket.
entry_state "$TMP/req.json" fix/d '{"phase":"define-disclaimer","result":"required (external-integration=2, production-blast=2)"}'
if [ "$(read_one "$TMP/req.json" | jq -r '.outcome')" = "undecomposable" ]; then
  ok "a bare 'required' result is undecomposable, never clean"
else bad "a declared-but-undecomposable run was not counted as such"; fi

# An empty marker declared NOTHING. It must not read as a measured negative —
# that is the same substitution of silence for evidence R9/R11 forbid.
entry_state "$TMP/empty.json" fix/e '{"phase":"define-disclaimer","triggers":[]}'
E="$(read_one "$TMP/empty.json")"
if [ "$(jq -r '.outcome' <<<"$E")" = "no-entry" ] && [ "$(jq -r '.measurable' <<<"$E")" = "false" ]; then
  ok "a marker that declared nothing is not measured, and not clean"
else bad "an empty marker was read as a measured value"; fi

# PRECEDENCE + the union tie-break. A re-scored run logs twice; the strongest
# entry wins, and within decomposable the dimensions are UNIONED so one entry's
# silence cannot talk the run back into a negative.
jq -n '{branch:"fix/f", phase:"done", history:[
  {phase:"define-disclaimer", dimensions:["tier"]},
  {phase:"define-disclaimer", dimensions:["test coverage"]}]}' > "$TMP/two.json"
T="$(read_one "$TMP/two.json")"
if [ "$(jq -r '.test_coverage_2' <<<"$T")" = "true" ]; then
  ok "two disagreeing entries union: the named test-coverage wins over the silent entry"
else bad "the tie-break let one entry's silence suppress the other's named dimension"; fi

jq -n '{branch:"fix/g", phase:"done", history:[
  {phase:"define-disclaimer", result:"not-required"},
  {phase:"define-disclaimer", dimensions:["test coverage"]}]}' > "$TMP/rescore.json"
if [ "$(read_one "$TMP/rescore.json" | jq -r '.outcome')" = "decomposable" ]; then
  ok "precedence: a re-scored run resolves on its strongest entry, not its earliest"
else bad "precedence read the run on a weaker entry"; fi

# THE OTHER PRECEDENCE PAIR, and the one the rank map loses most quietly. The
# case above pins `clean` against `decomposable`; this pins `undecomposable`
# against `clean`, and nothing else in this suite distinguishes them. Swap those
# two ranks and every assertion in this file still passes.
#
# What the swap does is not a mis-labelled outcome, it is the R9/R11 substitution
# the map's own comment forbids: a run that re-scored from `not-required` to a
# risk this read cannot decompose resolves as `clean`, which is a MEASURED
# NEGATIVE. It then enters the rate's denominator as a run that was read and
# found floor-free, rather than being excluded as unreadable — so the swap moves
# a published number while leaving the corpus looking better than it is.
jq -n '{branch:"fix/h", phase:"done", history:[
  {phase:"define-disclaimer", result:"not-required"},
  {phase:"define-disclaimer", result:"required: a risk this read cannot parse"}]}' > "$TMP/mixed.json"
M="$(read_one "$TMP/mixed.json")"
if [ "$(jq -r '.outcome' <<<"$M")" = "undecomposable" ]; then
  ok "precedence: undecomposable outranks clean — a re-declared risk is not read as clean"
else bad "precedence: a declared risk resolved as '$(jq -r '.outcome' <<<"$M")', not undecomposable"; fi
if [ "$(jq -r '.measurable' <<<"$M")" = "false" ] && [ "$(jq -r '.test_coverage_2' <<<"$M")" = "null" ]; then
  ok "...and stays unmeasurable rather than entering the rate as a measured negative"
else bad "an undecomposable run reported measurable=$(jq -r '.measurable' <<<"$M") test_coverage_2=$(jq -r '.test_coverage_2' <<<"$M")"; fi

# ==========================================================================
# D — no rate below n=5, printed as a refusal (R8)
# ==========================================================================
SMALL="$TMP/small"; mkdir -p "$SMALL"
for i in 1 2 3; do
  entry_state "$SMALL/00$i.STATE.json" "fix/small$i" '{"phase":"define-disclaimer","result":"not-required"}'
done
OUTS="$("$VF" --corpus "$SMALL" 2>&1)"
has   "not reported" "$OUTS" "R8: below n=5 the rate is a printed refusal"
hasnt "%"            "$OUTS" "R8: and no percentage appears anywhere in that output"
has   "R8"           "$OUTS" "R8: the refusal cites the rule it obeys"
JS="$("$VF" --corpus "$SMALL" --json 2>/dev/null)"
if [ "$(jq -r '.rate' <<<"$JS")" = "null" ] && [ "$(jq -r '.rate_reported' <<<"$JS")" = "false" ]; then
  ok "json: the suppressed rate is null, not 0 — 0 would read as 'no run had a void floor'"
else bad "json: a suppressed rate was emitted as a number"; fi

# BOTH RATES, IN BOTH OUTPUT MODES. This assertion exists because its absence is
# how the same defect shipped twice: the suite checked `.rate` in --json and checked
# readability only in the TEXT output, so a renderer-only fix looked complete while
# --json kept shipping `readability: 1` at n=3 with `rate: null` beside it. A
# consumer reading the structured contract got the small-n claim the refusal exists
# to prevent. Gate B pass 2 found it; this is the coverage that would have.
if [ "$(jq -r '.readability' <<<"$JS")" = "null" ] \
   && [ "$(jq -r '.readability_reported' <<<"$JS")" = "false" ]; then
  ok "json: the readability rate is suppressed at low n too — R8 binds both rates"
else
  bad "json: readability was emitted at n<5 ($(jq -c '{runs,readability,readability_reported}' <<<"$JS"))"
fi

# Five measurable runs, one positive: the rate becomes reportable and the
# accounting still closes.
BIG="$TMP/big"; mkdir -p "$BIG"
for i in 1 2 3 4; do
  entry_state "$BIG/00$i.STATE.json" "fix/big$i" '{"phase":"define-disclaimer","result":"not-required"}'
done
entry_state "$BIG/005.STATE.json" fix/big5 '{"phase":"define-disclaimer","dimensions":["test coverage"]}'
JB="$("$VF" --corpus "$BIG" --json 2>/dev/null)"
if [ "$(jq -r '.void_floor' <<<"$JB")" = "1" ] && [ "$(jq -r '.measurable' <<<"$JB")" = "5" ] \
   && [ "$(jq -r '.rate_reported' <<<"$JB")" = "true" ]; then
  ok "at n=5 the rate is reported, and reads 1/5"
else bad "the n=5 boundary did not report: $(jq -c '{void_floor,measurable,rate_reported}' <<<"$JB")"; fi
# The other side of the boundary for the other rate: at n=5 readability reports.
if [ "$(jq -r '.readability_reported' <<<"$JB")" = "true" ] \
   && [ "$(jq -r '.readability' <<<"$JB")" != "null" ]; then
  ok "and readability reports at n=5 as well — the gate opens, not just closes"
else bad "readability stayed suppressed at n=5: $(jq -c '{runs,readability,readability_reported}' <<<"$JB")"; fi
if [ "$(jq -r '.accounting_closes' <<<"$JB")" = "true" ]; then
  ok "the population stays closed on the reportable case too"
else bad "accounting did not close"; fi

# ==========================================================================
# D2 — the two defects Gate B found, each with the trigger that exposed it
#
# Both slipped Phase 4 for the same reason: every fixture here fed the reading a
# directory that already loaded cleanly, from a single source. Neither the
# unreadable file nor the two-clones case had a test, so the guard that was supposed
# to catch a dropped run had never been shown a dropped run.
# ==========================================================================

# (1) An unparseable state file must be COUNTED, not vanish. It used to emit no row
# at all, so it disappeared before the buckets were counted and the accounting
# compared the buckets against the already-filtered rows — true by construction.
MIX="$TMP/mixed"; mkdir -p "$MIX"
entry_state "$MIX/001.STATE.json" fix/ok '{"phase":"define-disclaimer","result":"not-required"}'
printf '{ this is not valid json\n' > "$MIX/002.STATE.json"
JM="$("$VF" --corpus "$MIX" --json 2>/dev/null)"
if [ "$(jq -r '.files_seen' <<<"$JM")" = "2" ] && [ "$(jq -r '.unparseable' <<<"$JM")" = "1" ]; then
  ok "an unparseable state file is counted, not silently dropped"
else bad "the unparseable file vanished: $(jq -c '{files_seen,unparseable,runs}' <<<"$JM")"; fi
if [ "$(jq -r '.runs' <<<"$JM")" = "1" ]; then
  ok "and it does not become a phantom run"
else bad "the unparseable file was counted as a run"; fi
OUTM="$("$VF" --corpus "$MIX" 2>&1)"
has "unparseable"      "$OUTM" "and the report prints the unparseable count where a reader will see it"
has "state files read" "$OUTM" "the population is stated as the files on disk, not the files that parsed"

# (2) Two clones, one branch name: they must stay TWO runs. Run identity is
# (repo, run) — the rule lib/schema/final-review.schema.json states for the Q3
# store, which this command did not apply. Grouping on the branch alone merged two
# genuinely distinct runs and took one out of every denominator.
if command -v git >/dev/null 2>&1; then
  mk_clone() { # <path> <branch> <disclaimer-entry-json>
    local c="$1" b="$2" e="$3"
    mkdir -p "$c"
    git -C "$c" init -q -b main 2>/dev/null || { git -C "$c" init -q; git -C "$c" checkout -q -b main; }
    printf 'x\n' > "$c/f.txt"
    GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t.t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t.t \
      git -C "$c" add -A >/dev/null 2>&1
    GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t.t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t.t \
      git -C "$c" commit -qm init >/dev/null 2>&1
    mkdir -p "$c/.priest/priest-crusher/$b"
    entry_state "$c/.priest/priest-crusher/$b/STATE.json" "$b" "$e"
  }
  # Deliberately DIFFERENT readings behind one branch name, so a collapse is not
  # merely a count error — it silently picks one run's answer for both.
  mk_clone "$TMP/cloneA" fix/typo '{"phase":"define-disclaimer","dimensions":["test coverage"]}'
  mk_clone "$TMP/cloneB" fix/typo '{"phase":"define-disclaimer","result":"not-required"}'
  JT="$("$VF" --repo "$TMP/cloneA" --repo "$TMP/cloneB" --json 2>/dev/null)"
  if [ -z "$JT" ]; then
    printf 'skip  the run enumerator is unavailable (the priest-crusher plugin not locatable)\n'
  else
    if [ "$(jq -r '.runs' <<<"$JT")" = "2" ] && [ "$(jq -r '.collapsed' <<<"$JT")" = "0" ]; then
      ok "two clones sharing a branch name stay two runs — identity is (repo, run)"
    else bad "the two runs collapsed: $(jq -c '{runs,collapsed,files_seen}' <<<"$JT")"; fi
    if [ "$(jq -r '.decomposable' <<<"$JT")" = "1" ] && [ "$(jq -r '.clean' <<<"$JT")" = "1" ]; then
      ok "and each keeps its OWN reading rather than one answer standing for both"
    else bad "one run's reading was applied to both: $(jq -c '{decomposable,clean}' <<<"$JT")"; fi
    if [ "$(jq -r '.positives[0].repo' <<<"$JT")" != "null" ]; then
      ok "the named sample carries the repo, so a run is identifiable across clones"
    else bad "the named sample has no repo — the sample cannot be resolved to a run"; fi
  fi

  # (3) The unparseable file must be counted on the --repo path TOO. The first fix
  # closed only --corpus; --repo still filtered the enumerator's own `parse_ok`
  # flag, dropping the degraded row (which carries a real state_path) before this
  # command counted anything. Same vanishing, one call frame up, on the more common
  # invocation — and the only reason it was missed is that D2's unparseable case
  # above tests --corpus and nothing tested --repo.
  mk_clone "$TMP/cloneC" fix/broken '{"phase":"define-disclaimer","result":"not-required"}'
  printf '{ truncated\n' > "$TMP/cloneC/.priest/priest-crusher/fix/broken/STATE.json"
  JC="$("$VF" --repo "$TMP/cloneC" --json 2>/dev/null)"
  if [ -z "$JC" ]; then
    printf 'skip  the run enumerator is unavailable — the --repo unparseable case not exercised\n'
  else
    if [ "$(jq -r '.unparseable' <<<"$JC")" -ge 1 ]; then
      ok "an unparseable STATE.json inside a --repo clone is counted, not filtered away"
    else bad "the --repo path dropped an unparseable state file: $(jq -c '{files_seen,unparseable,runs}' <<<"$JC")"; fi
    if [ "$(jq -r '.files_seen' <<<"$JC")" -ge 1 ]; then
      ok "and it is part of the population the reading reports"
    else bad "files_seen did not include the unparseable file"; fi
  fi
else
  printf 'skip  git not installed — the multi-clone identity case not exercised\n'
fi

# (4) --corpus and --repo together are REFUSED. A snapshot is normally taken from a
# clone, so a run can be in both; the two sources carry different repo labels, so
# [repo, run] cannot tell them apart and counts the run twice — while the accounting
# lines still close, because both rows are properly accounted for. The double-count
# is semantic, so the input is refused rather than the output caveated.
if "$VF" --corpus "$MIX" --repo "$REPO" >/dev/null 2>&1; then
  bad "--corpus and --repo together were accepted — a run in both is counted twice"
else
  ok "--corpus and --repo together are refused, not silently merged"
fi

# ==========================================================================
# E — THE DRIFT GUARD, and its own self-check
#
# The vocabulary is a second copy of classify.jq's alias table, deliberately (the
# approach note in void-floor.jq gives the measured reason). This block is what
# makes that defensible, so it has to be impossible for it to pass vacuously.
# ==========================================================================
extract_table() { # <file> -> "key<TAB>value" lines, sorted
  sed -n '/^def canonical_dimensions:/,/};/p' "$1" \
    | grep -oE '"[^"]+":[[:space:]]+"[^"]+"' \
    | sed 's/"//g; s/:[[:space:]]*/\t/' \
    | LC_ALL=C sort
}

MOD_TABLE="$(extract_table "$MOD")"
CLS_TABLE="$(extract_table "$CLASSIFY")"

# The self-check comes FIRST and is the whole reason this block is trustworthy: an
# extraction that has stopped matching yields "" on both sides, and "" = "" is a
# pass reporting agreement it never checked.
if [ -n "$MOD_TABLE" ]; then ok "drift self-check: the table extracted from void-floor.jq is non-empty"
else bad "drift self-check: extracted NOTHING from void-floor.jq — the comparison below would be vacuous"; fi
if [ -n "$CLS_TABLE" ]; then ok "drift self-check: the table extracted from classify.jq is non-empty"
else bad "drift self-check: extracted NOTHING from classify.jq — the comparison below would be vacuous"; fi

if [ -n "$MOD_TABLE" ] && [ -n "$CLS_TABLE" ]; then
  if [ "$MOD_TABLE" = "$CLS_TABLE" ]; then
    ok "drift: the two dimension vocabularies are identical ($(printf '%s\n' "$MOD_TABLE" | wc -l | tr -d ' ') aliases)"
  else
    bad "drift: the vocabularies differ — a dimension classify.jq routes on may be invisible to Q4"
    # LC_ALL=C on comm as well as on the sort that produced these, so the two agree
    # about collation. Kept as hygiene, NOT because a failure was observed — see the
    # correction below, which is the honest version of what this comment used to say.
    #
    # It used to claim: "Measured: mutating one alias produced exactly that empty
    # diagnostic." That was FALSE. The empty diagnostic I saw came from my own
    # inspection command — I piped this suite through
    # `grep -E 'FAIL drift|only in'`, which matches the two HEADER lines and not the
    # indented table rows beneath them, so the content was filtered out by the
    # filter. The guard had been printing the drifted alias correctly all along.
    # Re-running the mutation with and without LC_ALL=C produces identical, correct
    # output on this machine (LANG=C.UTF-8, where C and the default collation
    # coincide). The general trap is in docs/PITFALLS.md; the lesson about asserting
    # an unverified cause is in docs/LESSONS.md.
    printf '     only in classify.jq:\n'
    LC_ALL=C comm -13 <(printf '%s\n' "$MOD_TABLE") <(printf '%s\n' "$CLS_TABLE") | sed 's/^/       /'
    printf '     only in void-floor.jq:\n'
    LC_ALL=C comm -23 <(printf '%s\n' "$MOD_TABLE") <(printf '%s\n' "$CLS_TABLE") | sed 's/^/       /'
  fi
fi

# The normaliser is the other half of the copy: an identical table read through a
# different normaliser is still a drift. Compare behaviour, not source text.
NORM_DRIFT=0
for s in "Test coverage" "TEST-COVERAGE" "test coverage of touched code" \
         "reversibility(data)" "reversibility-residue(additive column)" \
         "  external integration  " "difficulty/breadth" "not a dimension at all"; do
  a="$(jq -n -r -L "$REPO/lib" 'include "void-floor"; dimension_canonical($s)' --arg s "$s" 2>/dev/null)"
  b="$(jq -n -r --arg s "$s" "$(sed -n '/^def canonical_dimensions:/,/^  | canonical_dimensions\[\$key\] \/\/ "unknown";/p' "$CLASSIFY") dimension_canonical(\$s)" 2>/dev/null)"
  if [ -z "$a" ] || [ -z "$b" ]; then
    bad "drift: could not evaluate the normaliser on both sides for '$s'"; NORM_DRIFT=1; continue
  fi
  [ "$a" = "$b" ] || { bad "drift: the normalisers disagree on '$s' — void-floor=$a classify=$b"; NORM_DRIFT=1; }
done
[ "$NORM_DRIFT" -eq 0 ] && ok "drift: both normalisers agree on every probe, including the §5.2 residue"

# ==========================================================================
# F — read-only. The reading must not touch the state it reads.
# ==========================================================================
SUM_BEFORE="$(find "$SMALL" -type f -exec shasum {} \; | LC_ALL=C sort | shasum)"
"$VF" --corpus "$SMALL" >/dev/null 2>&1
SUM_AFTER="$(find "$SMALL" -type f -exec shasum {} \; | LC_ALL=C sort | shasum)"
if [ "$SUM_BEFORE" = "$SUM_AFTER" ]; then ok "the reading changed not one byte of the state it read"
else bad "the reading modified the state files"; fi

OUTR="$("$VF" --corpus "$SMALL" 2>&1)"
has "Nothing was written" "$OUTR" "and the report says so, so a reader need not take it on trust"

# ==========================================================================
# G — usage errors are errors, not empty reports
# ==========================================================================
if "$VF" >/dev/null 2>&1; then bad "no arguments exited 0 — an empty report reads as an answer"
else ok "no arguments is a usage error, not a report of nothing"; fi
if "$VF" --adapter no-such-adapter --corpus "$SMALL" >/dev/null 2>&1; then
  bad "an unknown adapter exited 0"
else ok "an unknown adapter fails loudly rather than reporting nothing"; fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
