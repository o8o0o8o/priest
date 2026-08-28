#!/usr/bin/env bash
# ledger-serve.test.sh — LEDGER-PLAN Steps 3 and 4: health, serving, feedback.
#
# Five properties whose removal would leave a command that still runs, still
# prints something shaped like a serving, and no longer means what
# LEDGER-SPEC §4.3 and §6.1 say it means:
#
#   1. The POPULATION CLOSES. served + every withheld reason == the store. A
#      serving whose buckets do not sum is one where a row is being dropped from
#      every denominator, which is the same defect priest-void-floor asserts
#      against. Tested as arithmetic, not by eye.
#   2. An UNDISTILLED row is withheld and COUNTED, never served. `consume_at` is
#      derived from `kind`, and a row with neither has no phase to match. Serving
#      it anyway at every phase is the plausibly-related-wrong-note failure, and
#      it is the single easiest thing to get wrong here because it fails toward
#      looking useful.
#   3. Rank order is exact > basename, and it is checked with BOTH present. A
#      ranking asserted on a single-element list passes for any comparator.
#   4. The outcome vocabulary is closed and `--phase` is required — both refused
#      at the boundary, because feedback.jsonl is the one ledger file that cannot
#      be rebuilt (§1.1) and an unscoreable row in it costs a human's judgement
#      and buys nothing.
#   5. No rate below n=5, printed as a REFUSAL rather than an omission (R8), and
#      n=0 reported as n=0 rather than as 0%.
#
# Every fixture assertion is preceded by a check that the fixture is non-empty.
# A suite whose extraction has stopped matching compares empty against empty and
# reports agreement it never checked — this repo's own PROCESS-RULES entry.
#
# Usage: bash tests/ledger-serve.test.sh

set -uo pipefail

# Settings isolation: priest resolves settings from a config file when the env
# var is unset, and a suite that let that be the real one would pass or fail on
# whatever the developer happens to have configured. /dev/null reads as "nothing
# configured" and needs no cleanup, which matters because the EXIT trap below
# would overwrite one added here.
export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
LG="$REPO/bin/priest-ledger"
SCHEMA="$REPO/lib/schema/ledger-feedback.schema.json"
pass=0; fail=0

ok()  { pass=$((pass+1)); printf 'ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf 'FAIL %s\n' "$1"; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (got '$2', want '$3')"; fi; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
LEDGER="$TMP/ledger"; mkdir -p "$LEDGER"

command -v jq >/dev/null 2>&1 || { printf 'jq is required\n' >&2; exit 1; }

# --- the fixture -----------------------------------------------------------
#
# Eight entries, each present to make exactly one withheld reason or rank
# comparison reachable. Anchored on paths that do not exist in this repo, so a
# resolution change cannot silently alter what the fixture means.
mk() { # id path confidence kind consume_at status suppressed retired
  jq -n -c --arg id "$1" --arg path "$2" --arg conf "$3" --arg kind "$4" \
        --argjson ca "$5" --arg status "$6" --argjson sup "$7" --arg ret "$8" '
    { schema: 1, id: $id, status: $status, repo_key: "aaaabbbbcccc",
      anchor: { path: $path, glob: null, module: null, line_hint: 11,
                blame_sha: "deadbeef", blame_pin: "frozen-ts",
                content_key: ("ck-" + $id), confidence: $conf, candidates: null },
      claim: (if $kind == "" then null else ("a claim about " + $path) end),
      raw_ref: ("r-" + $id), distil_hops: 0, distilled_by: null,
      pending_distillation: (if $kind == "" then true else false end),
      tags: { kind: (if $kind == "" then null else $kind end), scope: "repo",
              consume_at: $ca, table_version: 1 },
      origin: { run_branch: "fix/fixture", source_array: "followups",
                source_label: "code-review", at: "2026-01-01T00:00:00Z" },
      first_seen: "2026-01-01T00:00:00Z", last_confirmed: "2026-01-01T00:00:00Z",
      invalid_at: null, retired_reason: (if $ret == "" then null else $ret end),
      served_count: 0, acted_count: 0, suppressed: $sup }'
}
{
  mk f_exact    "src/a.ts"  exact    defect '["plan","code-review"]' live  false ""
  mk f_base     "src/a.ts"  basename defect '["plan","code-review"]' live  false ""
  mk f_third    "src/a.ts"  module   defect '["plan","code-review"]' live  false ""
  mk f_fourth   "src/a.ts"  exact    perf   '["implement"]'          live  false ""
  mk f_undist   "src/a.ts"  exact    ""     '[]'                     live  false ""
  mk f_supp     "src/a.ts"  exact    defect '["plan"]'               live  true  ""
  mk f_retired  "src/a.ts"  exact    defect '["plan"]'               live  false "resolved-upstream"
  mk f_other    "src/z.ts"  exact    defect '["plan"]'               live  false ""
} > "$LEDGER/entries.jsonl"

N_FIX="$(wc -l < "$LEDGER/entries.jsonl" | tr -d ' ')"
check "fixture is non-empty before anything is asserted on it" "$N_FIX" "8"
if jq -e . "$LEDGER/entries.jsonl" >/dev/null 2>&1; then ok "fixture rows are valid JSON"
else bad "fixture rows are not valid JSON"; fi

# =========================================================================
# 1. Refusals — the near-misses that must NOT succeed
# =========================================================================
if "$LG" >/dev/null 2>&1; then bad "no arguments exited 0 — an empty report reads as an answer"
else ok "no arguments is a usage error, not a report of nothing"; fi

if "$LG" --ledger "$LEDGER" --serve >/dev/null 2>&1
then bad "--serve without --files exited 0 — priest cannot derive the blast radius"
else ok "--serve refuses without --files (LEDGER-SPEC 4.3)"; fi

if "$LG" --ledger "$LEDGER" --serve --files "src/a.ts" --phase not-a-phase >/dev/null 2>&1
then bad "an out-of-vocabulary --phase was accepted"
else ok "--phase is validated against the adapter's declared vocabulary"; fi

if "$LG" --ledger "$LEDGER" --serve --files "src/a.ts" --cap abc >/dev/null 2>&1
then bad "a non-numeric --cap was accepted"
else ok "--cap requires a whole number"; fi

if "$LG" --ledger "$LEDGER" --health --serve >/dev/null 2>&1
then bad "two modes at once were accepted"
else ok "two modes at once is refused rather than silently picking one"; fi

if "$LG" --ledger "$TMP/absent" --health >/dev/null 2>&1
then bad "a missing ledger reported instead of refusing"
else ok "a missing ledger is a refusal with an instruction, not an empty report"; fi

# =========================================================================
# 2. Serving — the population closes, and every reason is reachable
# =========================================================================
S="$("$LG" --ledger "$LEDGER" --serve --files "src/a.ts" --phase plan --cap 2 --json 2>/dev/null)"
if [ -n "$S" ] && printf '%s' "$S" | jq -e . >/dev/null 2>&1
then ok "--serve --json emits parseable JSON"
else bad "--serve --json emitted nothing parseable"; fi

got_total="$(printf '%s' "$S" | jq -r '.counts.total')"
check "the serving reports the whole store as its population" "$got_total" "8"

# THE invariant. If this drifts, some row is outside every bucket.
SUM="$(printf '%s' "$S" | jq -r '
  (.served | length) + .over_cap + .undistilled + .wrong_phase
  + .counts.excl_files + .counts.excl_suppressed + .counts.excl_retired + .counts.excl_status')"
check "population closes: served + every withheld reason == store" "$SUM" "8"

check "an undistilled row is withheld under its own reason" \
  "$(printf '%s' "$S" | jq -r '.undistilled')" "1"
check "a row whose consume_at lacks the phase is withheld as wrong-phase" \
  "$(printf '%s' "$S" | jq -r '.wrong_phase')" "1"
check "a suppressed row is withheld" \
  "$(printf '%s' "$S" | jq -r '.counts.excl_suppressed')" "1"
check "a resolved-upstream row is withheld" \
  "$(printf '%s' "$S" | jq -r '.counts.excl_retired')" "1"
check "a row anchored outside --files is withheld" \
  "$(printf '%s' "$S" | jq -r '.counts.excl_files')" "1"
check "the cap is respected" \
  "$(printf '%s' "$S" | jq -r '.served | length')" "2"
check "what the cap displaced is counted, not dropped" \
  "$(printf '%s' "$S" | jq -r '.over_cap')" "1"

# The undistilled row must not merely be absent — it must be absent BECAUSE it
# was withheld. Asserting only on the served list would pass if it were dropped
# silently, which is the bug this pair exists to separate.
if printf '%s' "$S" | jq -e '.served | map(.id) | index("f_undist")' >/dev/null 2>&1
then bad "an undistilled row was served"
else ok "the undistilled row is not in the served list"; fi

# 3. Rank order, checked with BOTH present.
FIRST="$(printf '%s' "$S" | jq -r '.served[0].id')"
SECOND="$(printf '%s' "$S" | jq -r '.served[1].id')"
check "exact ranks before basename" "$FIRST" "f_exact"
check "basename ranks before module" "$SECOND" "f_base"

# Near-miss on the phase axis: the same store at a phase only one entry declares.
S2="$("$LG" --ledger "$LEDGER" --serve --files "src/a.ts" --phase implement --cap 5 --json 2>/dev/null)"
check "a different phase serves a different row" \
  "$(printf '%s' "$S2" | jq -r '.served | map(.id) | join(",")')" "f_fourth"
SUM2="$(printf '%s' "$S2" | jq -r '
  (.served | length) + .over_cap + .undistilled + .wrong_phase
  + .counts.excl_files + .counts.excl_suppressed + .counts.excl_retired + .counts.excl_status')"
check "population still closes at another phase" "$SUM2" "8"

# A file nobody is anchored to serves nothing and says so.
S3="$("$LG" --ledger "$LEDGER" --serve --files "src/nobody.ts" --phase plan --json 2>/dev/null)"
check "an unmatched file serves nothing" \
  "$(printf '%s' "$S3" | jq -r '.served | length')" "0"
# 6, not 8: suppressed and resolved-upstream are filtered BEFORE the file test,
# so they are counted under their own reasons rather than double-counted here.
# The closure assertion below is what proves nothing was lost either way — which
# is why it is asserted here too and not only on the served case.
check "and withholds the rest as not-in-files, minus the rows already excluded" \
  "$(printf '%s' "$S3" | jq -r '.counts.excl_files')" "6"
SUM3="$(printf '%s' "$S3" | jq -r '
  (.served | length) + .over_cap + .undistilled + .wrong_phase
  + .counts.excl_files + .counts.excl_suppressed + .counts.excl_retired + .counts.excl_status')"
check "population closes when nothing is served" "$SUM3" "8"

# =========================================================================
# 4. Feedback — the closed vocabulary and the required phase
# =========================================================================
FB="$LEDGER/feedback.jsonl"

if "$LG" --ledger "$LEDGER" --feedback f_exact --outcome sort-of --phase plan >/dev/null 2>&1
then bad "an out-of-vocabulary outcome was stored"
else ok "the outcome vocabulary is closed (acted | not-useful | already-fixed)"; fi

if "$LG" --ledger "$LEDGER" --feedback f_exact --outcome acted >/dev/null 2>&1
then bad "a feedback row with no phase was stored — the metric cell needs it"
else ok "--phase is required on feedback (the metric is per (kind, phase))"; fi

if "$LG" --ledger "$LEDGER" --feedback f_nope --outcome acted --phase plan >/dev/null 2>&1
then bad "feedback on a non-existent entry was stored"
else ok "feedback on an unknown entry id is refused"; fi

check "no feedback file exists after only refusals" "$([ -f "$FB" ] && echo yes || echo no)" "no"

"$LG" --ledger "$LEDGER" --feedback f_exact --outcome acted --phase plan --dry-run >/dev/null 2>&1
check "--dry-run writes nothing" "$([ -f "$FB" ] && echo yes || echo no)" "no"

"$LG" --ledger "$LEDGER" --feedback f_exact --outcome acted --phase plan --note "n" >/dev/null 2>&1
check "a valid feedback row is appended" "$([ -f "$FB" ] && wc -l < "$FB" | tr -d ' ')" "1"

check "kind is copied from the entry at write time, not left null" \
  "$(jq -r '.kind' "$FB")" "defect"

# Conformance to the pinned schema, asserted as required-keys + no-extras rather
# than by a validator: ajv is not guaranteed present, and a suite that silently
# degrades to a JSON syntax check reports PASS for a shape it never examined.
if [ -f "$SCHEMA" ]; then
  REQ="$(jq -c '.required' "$SCHEMA")"
  ALLOWED="$(jq -c '.properties | keys' "$SCHEMA")"
  if [ "$(printf '%s' "$REQ" | jq 'length')" -gt 0 ]; then ok "schema declares required keys"
  else bad "schema declares no required keys — the conformance check below would be vacuous"; fi
  BADROWS="$(jq -s -c --argjson req "$REQ" --argjson ok "$ALLOWED" '
    map(keys) | map({missing: ($req - .), extra: (. - $ok)})
    | map(select((.missing | length) > 0 or (.extra | length) > 0)) | length' "$FB")"
  check "the written row conforms to the pinned schema" "$BADROWS" "0"
else
  bad "lib/schema/ledger-feedback.schema.json is missing"
fi

# `already-fixed` is stored but excluded from the rate — both halves.
"$LG" --ledger "$LEDGER" --feedback f_base --outcome already-fixed --phase plan >/dev/null 2>&1
M="$("$LG" --ledger "$LEDGER" --metric --json 2>/dev/null)"
check "already-fixed is stored" "$(printf '%s' "$M" | jq -r '.n')" "2"
check "already-fixed enters no (kind, phase) cell" \
  "$(printf '%s' "$M" | jq -r '[.cells[] | .n] | add')" "1"

# =========================================================================
# 5. The n floor (R8), from both sides
# =========================================================================
check "a cell below the floor prints no rate" \
  "$(printf '%s' "$M" | jq -r '.cells[0].rate')" "null"
if "$LG" --ledger "$LEDGER" --metric 2>/dev/null | grep -q 'no rate below n='
then ok "the floor is printed as a refusal, not an omission"
else bad "a suppressed rate is indistinguishable from a forgotten one"; fi

for i in 1 2 3 4; do
  "$LG" --ledger "$LEDGER" --feedback f_third --outcome not-useful --phase plan >/dev/null 2>&1
done
M2="$("$LG" --ledger "$LEDGER" --metric --json 2>/dev/null)"
CELL="$(printf '%s' "$M2" | jq -c '.cells[] | select(.kind == "defect" and .phase == "plan")')"
check "the cell reached the floor" "$(printf '%s' "$CELL" | jq -r '.n')" "5"
check "and now prints a rate" "$(printf '%s' "$CELL" | jq -r '.rate')" "80"

# n=0 is reported as n=0, never as 0%.
EMPTY="$TMP/empty"; mkdir -p "$EMPTY"; cp "$LEDGER/entries.jsonl" "$EMPTY/"
if "$LG" --ledger "$EMPTY" --metric 2>/dev/null | grep -q 'n=0'
then ok "an empty feedback corpus reports n=0"
else bad "an empty feedback corpus did not report n=0"; fi
# Matched on the RATE FORMAT, not on the characters "0%". The report's own
# explanation contains the string "never as 0%", so a bare `grep 0%` flags the
# sentence that promises the thing it is checking for — which it did, on the
# first run of this suite. The rate is only ever printed as `<n>% not-useful`.
if "$LG" --ledger "$EMPTY" --metric 2>/dev/null | grep -qE '[0-9]+% not-useful'
then bad "an empty feedback corpus printed a rate — that is a rate over nothing"
else ok "and prints no rate at all, rather than 0%"; fi

# =========================================================================
# 6. Health — Step 3's readings exist and are honest about what they are not
# =========================================================================
H="$("$LG" --ledger "$LEDGER" --health --json 2>/dev/null)"
check "health counts the store" "$(printf '%s' "$H" | jq -r '.n')" "8"
check "health counts servable rows separately from total" \
  "$(printf '%s' "$H" | jq -r '.servable')" "7"
check "health counts pending distillation" \
  "$(printf '%s' "$H" | jq -r '.pending')" "1"
check "health reports drifting pins (target 0)" \
  "$(printf '%s' "$H" | jq -r '.drifting')" "0"
if "$LG" --ledger "$LEDGER" --health 2>/dev/null | grep -q 'unclaimable rate'
then ok "health names the reading it cannot compute rather than omitting it"
else bad "a reading absent from the store is silently missing from the report"; fi

# =========================================================================
# 7. The command is a report, and installs the error recorder
# =========================================================================
if grep -q 'priest_trap_errors' "$LG"; then ok "priest-ledger installs the error recorder"
else bad "priest-ledger does not install priest_trap_errors"; fi
if grep -qE '(curl|wget|nc|telnet|ncat|socat)[[:space:]]|/dev/tcp/' "$LG"
then bad "priest-ledger contains an egress mechanism"
else ok "priest-ledger opens no socket"; fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
