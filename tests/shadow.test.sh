#!/usr/bin/env bash
# shadow.test.sh — integration tests for bin/priest-shadow.
#
# Builds a throwaway git clone with hand-written STATE.json files, polls it, and
# checks the log. Runs against no real repository and mutates nothing outside its
# own temp directory.
#
# The read-only guarantee is TESTED here, not just documented: the fixture clone
# is checksummed before and after the poll. That guarantee is the entire risk
# argument for Step 1 ("it cannot affect a run even when its decisions are
# wrong"), so it needs a test that fails loudly rather than a comment.
#
# Usage: bash tests/shadow.test.sh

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

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
pass=0; fail=0

ok()   { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad()  { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }
check(){ if [ "$2" = "$3" ]; then ok "$1 ($3)"; else bad "$1 — want '$3', got '$2'"; fi; }

command -v jq >/dev/null 2>&1 || { echo "SKIP: jq not installed"; exit 77; }
command -v git >/dev/null 2>&1 || { echo "SKIP: git not installed"; exit 77; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
CLONE="$TMP/target"; LOG="$TMP/decisions.jsonl"

# --- fixture clone ---------------------------------------------------------
mkdir -p "$CLONE"
git -C "$CLONE" init -q 2>/dev/null
git -C "$CLONE" config user.email t@t.t; git -C "$CLONE" config user.name t
echo x > "$CLONE/f"; git -C "$CLONE" add f; git -C "$CLONE" commit -qm init

mk() { # mk <branch-path> <json>
  mkdir -p "$CLONE/.priest/priest-crusher/$1"
  printf '%s' "$2" > "$CLONE/.priest/priest-crusher/$1/STATE.json"
}

# A run at an assembled plan-approval gate.
mk "feat/ready" '{
  "branch":"feat/ready","phase":"define","approved":false,
  "expected_next_action":"user-approval","title":"ready","effort":{"tier":"standard"},
  "autonomy":"supervised",
  "requirements":[{"id":"R1","text":"x","covered_by_acs":[1],"status":"pending"}],
  "history":[{"phase":"define-requirements","all_covered":true},
             {"phase":"define-disclaimer","result":"not-required"}]}'

# A run stopped before the plan was assembled — the Asked-bucket inference.
mk "fix/asked" '{
  "branch":"fix/asked","phase":"define","approved":false,
  "expected_next_action":"user-approval","title":"asked","effort":{"tier":"standard"},
  "history":[{"phase":"define-recon","result":"done"}]}'

# A terminal run — must not produce a row at all.
mk "chore/done" '{
  "branch":"chore/done","phase":"done","expected_next_action":null,"title":"done"}'

# An auto-continue run whose state file was JUST written — a turn in flight. Every
# fixture here is fresh by construction, so this is the default case and the one
# that was silently logging spurious crashes before the age gate existed.
mk "feat/inflight" '{
  "branch":"feat/inflight","phase":"review","approved":true,
  "expected_next_action":"auto-continue","title":"inflight",
  "effort":{"tier":"standard"}}'

# The same shape, but backdated past the stale window, so it IS a crash.
mk "feat/crashed" '{
  "branch":"feat/crashed","phase":"review","approved":true,
  "expected_next_action":"auto-continue","title":"crashed",
  "effort":{"tier":"standard"}}'
touch -t 202001010000 "$CLONE/.priest/priest-crusher/feat/crashed/STATE.json"

# A run at the merge gate.
mk "feat/landing" '{
  "branch":"feat/landing","phase":"handover","approved":true,
  "expected_next_action":"user-approval","title":"landing",
  "effort":{"tier":"standard"},
  "gates":{"merge":{"required":true,"acked":false,"reason":"risk 3"}}}'

# Truncated state — must be park/unparseable, never read as terminal.
mkdir -p "$CLONE/.priest/priest-crusher/feat/broken"
printf '{"branch":"feat/broken","pha' > "$CLONE/.priest/priest-crusher/feat/broken/STATE.json"

SUM_BEFORE="$(find "$CLONE" -type f -not -path '*/.git/*' -exec shasum {} \; | sort | shasum)"

# --- poll ------------------------------------------------------------------
out="$("$REPO/bin/priest-shadow" --repo "$CLONE" --log "$LOG" 2>&1)" || bad "poll exited non-zero: $out"

SUM_AFTER="$(find "$CLONE" -type f -not -path '*/.git/*' -exec shasum {} \; | sort | shasum)"
check "target clone is byte-identical after the poll" "$SUM_AFTER" "$SUM_BEFORE"
[ -f "$LOG" ] || { bad "no log written"; printf '\n%d passed, %d failed\n' "$pass" "$fail"; exit 1; }

sur() { jq -r --arg r "$1" 'select(.run == $r) | .surface' "$LOG"; }
out_of() { jq -r --arg r "$1" 'select(.run == $r) | .outcome' "$LOG"; }

check "assembled plan classified"      "$(sur feat/ready)"    "plan-approval"
check "pre-assembly stop classified"   "$(sur fix/asked)"     "phase1-preapproval"
check "pre-assembly stop escalates"    "$(out_of fix/asked)"  "escalate"
check "merge gate classified"          "$(sur feat/landing)"  "merge-gate"
check "merge gate escalates"           "$(out_of feat/landing)" "escalate"
check "truncated state parks"          "$(sur feat/broken)"   "unparseable"

# Regression: a degraded row has an empty phase AND title, so a tab-delimited read
# would collapse them and shift `repo` — half of run identity — into an empty
# string. Assert the field survives on exactly the row that triggers it.
check "repo survives empty phase/title (field-shift regression)" \
  "$(jq -r 'select(.run == "feat/broken") | .repo' "$LOG")" "$CLONE"
check "and the dedup key carries it" \
  "$(jq -r 'select(.run == "feat/broken") | .state_sig' "$LOG")" "unparseable:$CLONE:feat/broken"
check "no row has an empty repo" \
  "$(jq -r 'select(.repo == "") | .run' "$LOG" | wc -l | tr -d ' ')" "0"
check "terminal run logs nothing"      "$(jq -r 'select(.run == "chore/done") | .surface' "$LOG" | wc -l | tr -d ' ')" "0"

# The corpus-poisoning regression. A run mid-turn must leave NO row; a genuinely
# quiet one must leave a crash row.
check "in-flight run logs nothing"     "$(jq -r 'select(.run == "feat/inflight") | .surface' "$LOG" | wc -l | tr -d ' ')" "0"
check "backdated auto-continue is a crash" "$(sur feat/crashed)" "crash"
check "and records the age it judged on" \
  "$(jq -r 'select(.run == "feat/crashed") | (.evidence.age_sec > .evidence.stale_sec)' "$LOG")" "true"
check "no live-turn row is ever written" \
  "$(jq -r 'select(.surface == "live-turn") | .run' "$LOG" | wc -l | tr -d ' ')" "0"

check "one row per surface"            "$(wc -l < "$LOG" | tr -d ' ')" "5"

# --- required fields on every row -----------------------------------------
missing="$(jq -r '
  # `confidence` is NOT in this list, and its absence is the assertion. Schema 3
  # drops it: it was written on 19 of 92 rows and read by nothing, and the
  # one-way downgrade it was specified for is carried by the judge verdict at 2e.
  ["schema","at","run","repo","state_path","state_sig","surface","outcome",
   "reason","evidence","human","human_reason","mode"] as $req
  | . as $row | [ $req[] as $k | select($row | has($k) | not) | $k ] | join(",")' "$LOG" | tr -d '\n')"
check "every row carries the schema's required fields" "${missing:-none}" "none"
check "every row is mode=shadow" \
  "$(jq -r 'select(.mode != "shadow") | .run' "$LOG" | wc -l | tr -d ' ')" "0"
check "no row carries the dropped confidence field (schema 3)" \
  "$(jq -r 'select(has("confidence")) | .run' "$LOG" | wc -l | tr -d ' ')" "0"
check "every row is schema 3" \
  "$(jq -r 'select(.schema != 3) | .run' "$LOG" | wc -l | tr -d ' ')" "0"
check "no row is pre-labelled" \
  "$(jq -r 'select(.human != null) | .run' "$LOG" | wc -l | tr -d ' ')" "0"

# --- idempotency ----------------------------------------------------------
"$REPO/bin/priest-shadow" --repo "$CLONE" --log "$LOG" >/dev/null 2>&1
check "a second poll appends nothing" "$(wc -l < "$LOG" | tr -d ' ')" "5"

# --- a changed surface DOES produce a new row ----------------------------
mk "fix/asked" '{
  "branch":"fix/asked","phase":"define","approved":false,
  "expected_next_action":"user-approval","title":"asked","effort":{"tier":"standard"},
  "requirements":[{"id":"R1","text":"x","covered_by_acs":[1],"status":"pending"}],
  "history":[{"phase":"define-recon","result":"done"},
             {"phase":"define-requirements","all_covered":true},
             {"phase":"define-disclaimer","result":"not-required"}]}'
"$REPO/bin/priest-shadow" --repo "$CLONE" --log "$LOG" >/dev/null 2>&1
check "a run that advanced gets a fresh row" "$(wc -l < "$LOG" | tr -d ' ')" "6"
check "and is reclassified as plan-approval" \
  "$(jq -r 'select(.run == "fix/asked") | .surface' "$LOG" | tail -1)" "plan-approval"

# --- dry run writes nothing ----------------------------------------------
cp "$LOG" "$TMP/snap"
"$REPO/bin/priest-shadow" --repo "$CLONE" --log "$LOG" --dry-run >/dev/null 2>&1
if cmp -s "$LOG" "$TMP/snap"; then ok "--dry-run leaves the log untouched"
else bad "--dry-run modified the log"; fi

# --- cause reaches the poller row (R34) ----------------------------------
# The poller writes no verdict — it is a sampler, not a gate — but the cause
# comes from the classifier, so it must survive the row builder. Absent and null
# render identically downstream, which is why this asserts the value rather than
# the key.
check "an escalating poller row carries its cause" \
  "$(jq -r '[ .[] | select(.outcome == "escalate") ] | .[0].cause // "MISSING"' <<<"$(jq -s '.' "$LOG")")" \
  "constitutional"
# The fallback the row builder cannot fix for itself: when classify.jq yields
# nothing at all, priest-shadow substitutes a hardcoded row. It ESCALATES, so it
# needs a cause like any other escalation — Gate A found it emitting null, the
# one shape R3 forbids, and no test reached it.
#
# Asserted against the source rather than by execution, and labelled as such:
# making classify.jq return empty output requires breaking the file, which would
# fail every other test in this suite first. A source assertion is the honest
# check available, and it is better than the nothing that was there before.
if grep -q '"surface":"unclassified","outcome":"escalate","cause":"blind"' "$REPO/bin/priest-shadow"; then
  ok "the classifier-failure fallback names a cause (source assertion)"
else
  bad "the classifier-failure fallback would write an escalating row with no cause"
fi

# `// "MISSING"` is load-bearing: on an empty selection `.[0].cause` yields null,
# which renders as the literal "null" this asserts — so without the guard the
# check passes when there is nothing to assert. The same empty-reads-as-pass
# shape the invariant test was corrected for.
check "a non-escalating poller row carries none" \
  "$(jq -r '([ .[] | select(.outcome != "escalate" and .surface != "unparseable") ] | .[0]) as $r
            | if $r == null then "MISSING" else ($r.cause | tostring) end' <<<"$(jq -s '.' "$LOG")")" \
  "null"

# --- labelling -----------------------------------------------------------
SIG="$(jq -r 'select(.run == "feat/landing") | .state_sig' "$LOG" | head -1)"
PRIEST_LOG="$LOG" "$REPO/bin/priest-label" "$SIG" escalate "paged me, correctly" >/dev/null 2>&1
check "label lands on the right row" \
  "$(jq -r --arg s "$SIG" 'select(.state_sig == $s) | .human' "$LOG")" "escalate"
check "labelling does not change the row count" "$(wc -l < "$LOG" | tr -d ' ')" "6"
check "an invalid label is rejected" \
  "$(PRIEST_LOG="$LOG" "$REPO/bin/priest-label" "$SIG" maybe >/dev/null 2>&1; echo $?)" "1"

# --- abstain: recorded, and held out of the arithmetic ---------------------
#
# WHY THIS BLOCK EXISTS. `maybe` above is rejected and should be; what was
# missing was any way to say "I looked at the blind view and could not reach a
# verdict from it". Without one the row stayed `human: null`, which is the same
# state as never having been looked at, so `--next` served it again — the live
# log held one snapshot refused seven times over three days.
#
# The danger in fixing it is scoring the new value. `.human == .rec` is false for
# an abstain, so the naive reading counts it as a DISAGREEMENT, which charges
# priest for an inadequacy in the snapshot. These checks pin the opposite: it is
# neither an agreement nor a disagreement, and it is visible on its own line.
# Its own log rather than the shared fixture: the checks above label rows as they
# go, so which rows are still unlabelled here depends on their order. A block that
# breaks when an earlier check is added is a block that gets deleted rather than
# fixed.
ALOG="$TMP/abstain.jsonl"
cat > "$ALOG" <<'ABSTAIN_FIXTURE'
{"schema":1,"at":"2026-09-09T00:00:00Z","run":"fix/a","repo":"/tmp/r","title":"a","phase":"define","state_path":"/tmp/r/A.json","state_sig":"aaaaaaaaaaaaaaa1","surface":"plan-approval-exception","outcome":"escalate","cause":"unproven","reason":"r","evidence":{},"confidence":null,"verdict":"approve","snapshot":"a.md","human":null,"human_reason":null,"priest_version":"0.50.0","mode":"act"}
{"schema":1,"at":"2026-09-09T00:00:01Z","run":"fix/b","repo":"/tmp/r","title":"b","phase":"define","state_path":"/tmp/r/B.json","state_sig":"bbbbbbbbbbbbbbb2","surface":"plan-approval","outcome":"escalate","cause":"unproven","reason":"r","evidence":{},"confidence":null,"verdict":"approve","snapshot":"b.md","human":null,"human_reason":null,"priest_version":"0.50.0","mode":"act"}
ABSTAIN_FIXTURE
ASIG="aaaaaaaaaaaaaaa1"
# The second row carries a real verdict, so `labelled` has a non-zero denominator
# and the exclusion check below is measuring an exclusion rather than an empty set.
PRIEST_LOG="$ALOG" "$REPO/bin/priest-label" bbbbbbbbbbbbbbb2 approve >/dev/null 2>&1
if [ -z "$ASIG" ]; then
  bad "no unlabelled row with a snapshot — cannot exercise abstain"
else
  check "abstain is accepted" \
    "$(PRIEST_LOG="$ALOG" "$REPO/bin/priest-label" "$ASIG" abstain "no verdict from the blind view" >/dev/null 2>&1; echo $?)" "0"
  check "abstain is stored as the label" \
    "$(jq -r --arg s "$ASIG" 'select(.state_sig == $s) | .human' "$ALOG")" "abstain"
  check "abstain keeps its reason" \
    "$(jq -r --arg s "$ASIG" 'select(.state_sig == $s) | .human_reason' "$ALOG")" "no verdict from the blind view"

  # The immediate feedback line, which is where the wrong framing would surface
  # first: priest-label prints a verdict on the label the moment it lands.
  _out="$(PRIEST_LOG="$ALOG" "$REPO/bin/priest-label" "$ASIG" abstain "again" 2>&1)"
  case "$_out" in
    *DISAGREES*) bad "abstain is reported as a DISAGREEMENT — it records no verdict to differ from" ;;
    *"held out"*) ok "abstain is reported as held out, not as a disagreement" ;;
    *) bad "abstain produced neither a held-out nor a disagreement line: $_out" ;;
  esac

  # And the arithmetic itself. An abstained row must not appear in `labelled`,
  # because `labelled` is the denominator of every rate R50 gates promotion on.
  _stats="$(PRIEST_LOG="$ALOG" "$REPO/bin/priest-shadow" --stats 2>&1)"
  case "$_stats" in
    *abstained*) ok "--stats reports the abstain count on its own line" ;;
    *) bad "--stats hides abstains — a rising abstain rate is a finding about the blind view (R28)" ;;
  esac
  _lab="$(printf '%s\n' "$_stats" | sed -n 's/^labelled *: \([0-9]*\) of.*/\1/p')"
  _abs="$(printf '%s\n' "$_stats" | sed -n 's/^abstained *: \([0-9]*\) .*/\1/p')"
  _humans="$(jq -r 'select(.human != null) | .human' "$ALOG" | wc -l | tr -d ' ')"
  check "labelled excludes abstains (humans=$_humans, abstained=$_abs)" \
    "$_lab" "$(( _humans - ${_abs:-0} ))"
fi


# --- --stats: the interval, the variance block, the per-class gate ---------
#
# R50/R51. The gate this exercises used to be `>=20 labelled rows in aggregate
# across >=3 classes`, and every assertion below is about why that could not
# license what R19 asks for. Hand-written rows rather than a poll, because the
# question is arithmetic over a log and not classification.

SLOG="$TMP/stats.jsonl"
mkrow() { # mkrow <surface> <outcome> <verdict> <human>
  jq -cn --arg s "$1" --arg o "$2" --arg v "$3" --arg h "$4" \
    '{schema:1, at:"2026-08-28T00:00:00Z", run:"r", repo:"/x", phase:"define",
      state_path:"/x/STATE.json", state_sig:"deadbeefdeadbeef",
      surface:$s, outcome:$o, reason:"t", evidence:{},
      confidence:null, verdict:(if $v == "" then null else $v end),
      human:(if $h == "" then null else $h end), human_reason:null,
      plugin_version:"1", plugin_commit:"c", priest_version:"9.9.9", mode:"shadow"}' \
    >> "$SLOG"
}
stats() { PRIEST_LOG="$SLOG" "$REPO/bin/priest-shadow" --stats 2>/dev/null; }

# 20 clean labels on one class, 2 each on two more: the OLD gate's exit criterion
# satisfied in full — 24 decisions, 24 labels, 3 classes, every one agreeing.
: > "$SLOG"
i=0; while [ "$i" -lt 20 ]; do mkrow plan-approval-exception escalate approve approve; i=$((i+1)); done
mkrow docs-ask     escalate approve approve
mkrow docs-ask     escalate approve approve
mkrow push-prompt  escalate approve approve
mkrow push-prompt  escalate approve approve
OUT="$(stats)"

case "$OUT" in *"95% CI"*) ok "R51: the agreement rate carries an interval" ;;
  *) bad "R51: no interval printed beside a rate" ;; esac
case "$OUT" in *"RUBBER-STAMP"*) ok "the one-category label column is named as the rubber-stamp reading" ;;
  *) bad "24 labels all 'approve' printed no rubber-stamp reading" ;; esac
case "$OUT" in *"assent rate     : 24/24"*) ok "the assent rate is reported over the ANSWERS, not over how often priest asked" ;;
  *) bad "no assent rate in: $OUT" ;; esac
# The whole point of R50: this log satisfies the old gate exactly and licenses
# nothing. A pass here would mean the old gate was reinstated by accident.
check "R50: the old exit criterion, satisfied in full, is still not met" \
  "$(printf '%s' "$OUT" | grep -c '^STATUS          : not met')" "1"
case "$OUT" in *"blocked       : every label is one category"*) ok "R50: promotion is blocked on zero label variance, and says so" ;;
  *) bad "no variance block in: $OUT" ;; esac

# The escalation rate is a measurement with no verdict attached (R7/R8).
case "$OUT" in *"escalation rate"*"reported, not judged"*) ok "R7/R8: the escalation rate is printed without a threshold" ;;
  *) bad "the escalation rate carries a verdict, or is missing" ;; esac

# --- the same corpus, with variance -----------------------------------------
#
# One disagreement of a DIFFERENT label category is all that separates a corpus
# that licenses nothing from one that can license a class. That is the finding,
# not a quirk of the fixture: with one category the agreement rate is not weak
# evidence, it is no evidence.
# The disagreement is placed on a DIFFERENT class than the 20-label one, and that
# is the demonstration rather than convenience: the 20 clean labels then license
# their own class at exactly the arithmetic the old gate quoted (0-in-20 → 13.9%,
# under the 15% tolerance), while the class carrying the disagreement needs more
# labels to pay for it and is correctly not licensed. Per class, not aggregate.
mkrow docs-ask escalate approve reject
OUT2="$(stats)"
case "$OUT2" in *"blocked       : every label is one category"*) bad "the variance block survived a second label category" ;;
  *) ok "a second label category clears the variance block" ;; esac
case "$OUT2" in *"licensed      : 1 of 3"*) ok "R50: the 20-label clean class is licensed, the two 2-label classes are not" ;;
  *) bad "wrong licensing: $(printf '%s' "$OUT2" | grep licensed)" ;; esac
check "R50: the gate is met only once a class clears its own bound" \
  "$(printf '%s' "$OUT2" | grep -c '^STATUS          : not met')" "1"

# --- the arithmetic itself --------------------------------------------------
#
# Pinned against values computed independently (scipy / the exact formula
# 1-(a)^(1/n) at k=0), because a bisection that silently converged to the wrong
# root would still print a plausible-looking interval. The one-sided bound is
# what the gate compares, the two-sided is what is published beside a rate.
# shellcheck disable=SC2016
CIOUT="$(. "$REPO/lib/priest-lib.sh" >/dev/null 2>&1; jq -n -r "$PRIEST_CI_JQ"'
  "\(cp_ci(8;9))|\(cp_ci(16;45))|\(cp_ci(10;45))|\(cp_ci(0;5))|\((cp_upper95(0;20)*1000|round)/10)|\((cp_upper95(0;9)*1000|round)/10)"')"
check "Clopper-Pearson 8/9"   "$(printf '%s' "$CIOUT" | cut -d'|' -f1)" "[51.8%, 99.7%]"
check "Clopper-Pearson 16/45" "$(printf '%s' "$CIOUT" | cut -d'|' -f2)" "[21.9%, 51.2%]"
check "Clopper-Pearson 10/45" "$(printf '%s' "$CIOUT" | cut -d'|' -f3)" "[11.2%, 37.1%]"
check "Clopper-Pearson 0/5 — the n floor excludes almost nothing" \
  "$(printf '%s' "$CIOUT" | cut -d'|' -f4)" "[0%, 52.2%]"
check "one-sided bound at 0-in-20 — what the OLD gate actually licensed" \
  "$(printf '%s' "$CIOUT" | cut -d'|' -f5)" "13.9"
check "one-sided bound at 0-in-9" \
  "$(printf '%s' "$CIOUT" | cut -d'|' -f6)" "28.3"

# --- the deleted thresholds stay deleted (R8) ------------------------------
#
# `~40%` and `≈0%` escalation thresholds stood in GOALS.md §F and DESIGN.md §5
# naming no sample they came from. R8 deletes a number with no provenance rather
# than debating it, and nothing but a check keeps it deleted.
for d in docs/GOALS.md docs/DESIGN.md; do
  if grep -qE '(>~?40%|> ~40%|~40%)' "$REPO/$d" \
     && ! grep -q 'named no sample' "$REPO/$d"; then
    bad "R8: $d states a ~40% escalation threshold with no sample behind it"
  else
    ok "R8: $d states no unsourced escalation threshold"
  fi
done

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
