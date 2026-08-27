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

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
pass=0; fail=0

ok()   { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad()  { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }
check(){ if [ "$2" = "$3" ]; then ok "$1 ($3)"; else bad "$1 — want '$3', got '$2'"; fi; }

command -v jq >/dev/null 2>&1 || { echo "SKIP: jq not installed"; exit 0; }
command -v git >/dev/null 2>&1 || { echo "SKIP: git not installed"; exit 0; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
CLONE="$TMP/target"; LOG="$TMP/decisions.jsonl"

# --- fixture clone ---------------------------------------------------------
mkdir -p "$CLONE"
git -C "$CLONE" init -q 2>/dev/null
git -C "$CLONE" config user.email t@t.t; git -C "$CLONE" config user.name t
echo x > "$CLONE/f"; git -C "$CLONE" add f; git -C "$CLONE" commit -qm init

mk() { # mk <branch-path> <json>
  mkdir -p "$CLONE/.crusher/$1"
  printf '%s' "$2" > "$CLONE/.crusher/$1/STATE.json"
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
touch -t 202001010000 "$CLONE/.crusher/feat/crashed/STATE.json"

# A run at the merge gate.
mk "feat/landing" '{
  "branch":"feat/landing","phase":"handover","approved":true,
  "expected_next_action":"user-approval","title":"landing",
  "effort":{"tier":"standard"},
  "gates":{"merge":{"required":true,"acked":false,"reason":"risk 3"}}}'

# Truncated state — must be park/unparseable, never read as terminal.
mkdir -p "$CLONE/.crusher/feat/broken"
printf '{"branch":"feat/broken","pha' > "$CLONE/.crusher/feat/broken/STATE.json"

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
  ["schema","at","run","repo","state_path","state_sig","surface","outcome",
   "reason","evidence","confidence","human","human_reason",
   "plugin_version","plugin_commit","mode"] as $req
  | . as $row | [ $req[] as $k | select($row | has($k) | not) | $k ] | join(",")' "$LOG" | tr -d '\n')"
check "every row carries the schema's required fields" "${missing:-none}" "none"
check "every row is mode=shadow" \
  "$(jq -r 'select(.mode != "shadow") | .run' "$LOG" | wc -l | tr -d ' ')" "0"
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

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
