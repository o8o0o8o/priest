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
# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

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
  # BOTH flags. This row is the regression fixture for the closure defect: the
  # first version counted it under `suppressed` AND `retired`, so the withheld
  # buckets summed to more than the store. The cascade puts it in exactly one.
  mk f_both     "src/a.ts"  exact    defect '["plan"]'               live  true  "resolved-upstream"
} > "$LEDGER/entries.jsonl"

N_FIX="$(wc -l < "$LEDGER/entries.jsonl" | tr -d ' ')"
check "fixture is non-empty before anything is asserted on it" "$N_FIX" "9"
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
check "the serving reports the whole store as its population" "$got_total" "9"

# THE invariant. If this drifts, some row is outside every bucket.
SUM="$(printf '%s' "$S" | jq -r '
  (.served | length) + .over_cap + .undistilled + .wrong_phase
  + .counts.excl_files + .counts.excl_suppressed + .counts.excl_retired + .counts.excl_status')"
check "population closes: served + every withheld reason == store" "$SUM" "9"

check "an undistilled row is withheld under its own reason" \
  "$(printf '%s' "$S" | jq -r '.undistilled')" "1"
check "a row whose consume_at lacks the phase is withheld as wrong-phase" \
  "$(printf '%s' "$S" | jq -r '.wrong_phase')" "1"
# 2, not 1: f_both lands here because the cascade tests `suppressed` first. The
# point is that it lands in ONE bucket, which the closure assertion above proves.
check "a suppressed row is withheld" \
  "$(printf '%s' "$S" | jq -r '.counts.excl_suppressed')" "2"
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
check "population still closes at another phase" "$SUM2" "9"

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
check "the both-flags row is counted once, not twice" \
  "$(printf '%s' "$S3" | jq -r '.counts.excl_suppressed')" "2"
SUM3="$(printf '%s' "$S3" | jq -r '
  (.served | length) + .over_cap + .undistilled + .wrong_phase
  + .counts.excl_files + .counts.excl_suppressed + .counts.excl_retired + .counts.excl_status')"
check "population closes when nothing is served" "$SUM3" "9"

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

# --- match quality outranks anchor confidence ------------------------------
#
# An `exact` anchor that matched only by basename is a different file with the
# same name. Asserted with BOTH a path-match and a basename-match present: on a
# single-element list any comparator passes.
MQ="$TMP/mq"; mkdir -p "$MQ"
{
  mk f_pathmatch "deep/dir/b.ts" basename defect '["plan"]' live false ""
  mk f_basematch "other/b.ts"    exact    defect '["plan"]' live false ""
} > "$MQ/entries.jsonl"
MQJ="$("$LG" --ledger "$MQ" --serve --files "deep/dir/b.ts" --phase plan --cap 5 --json 2>/dev/null)"
check "the path-match ranks first even though its anchor is only basename" \
  "$(printf '%s' "$MQJ" | jq -r '.served[0].id')" "f_pathmatch"
check "and the exact-anchored basename-match ranks second" \
  "$(printf '%s' "$MQJ" | jq -r '.served[1].id')" "f_basematch"
check "the match quality is reported alongside the anchor confidence" \
  "$(printf '%s' "$MQJ" | jq -r '.served[1].match')" "basename"
if "$LG" --ledger "$MQ" --serve --files "deep/dir/b.ts" --phase plan 2>/dev/null | grep -q 'filename only'
then ok "a basename-only match is flagged in the rendered output"
else bad "a basename-only match is served with no warning"; fi

# A TOP-LEVEL anchor carries no directory, so the suffix arm must not fire for
# it. Without the `contains("/")` guard, `endswith("/" + path)` degenerates into
# a basename test and `package.json` path-matches `vendor/sub/package.json` at
# the top rank with no warning. The real store holds 14 such anchors — README.md,
# package.json, CLAUDE.md — the filenames that repeat most in any tree. This
# defect was introduced BY the fix for the basename demotion, which is the
# round-N-fix-causes-round-N+1-finding shape PROCESS-RULES.md records.
TOP="$TMP/top"; mkdir -p "$TOP"
mk f_top "package.json" exact defect '["plan"]' live false "" > "$TOP/entries.jsonl"
check "a slashless anchor matched in another directory is a basename match" \
  "$("$LG" --ledger "$TOP" --serve --files "vendor/sub/package.json" --phase plan --json 2>/dev/null | jq -r '.served[0].match')" \
  "basename"
check "and the same anchor queried by its own path is a path match" \
  "$("$LG" --ledger "$TOP" --serve --files "package.json" --phase plan --json 2>/dev/null | jq -r '.served[0].match')" \
  "path"
# The near-miss for the guard itself: a DIRECTORY-carrying anchor must still
# suffix-match, or the guard has been over-applied and every anchor is basename.
SFX="$TMP/sfx"; mkdir -p "$SFX"
mk f_sfx "src/a/target.ts" exact defect '["plan"]' live false "" > "$SFX/entries.jsonl"
check "a directory-carrying anchor still suffix-matches a longer path" \
  "$("$LG" --ledger "$SFX" --serve --files "packages/app/src/a/target.ts" --phase plan --json 2>/dev/null | jq -r '.served[0].match')" \
  "path"

# =========================================================================
# 5. The n floor (R8), from both sides
# =========================================================================
check "a cell below the floor prints no rate" \
  "$(printf '%s' "$M" | jq -r '.cells[0].rate')" "null"
if "$LG" --ledger "$LEDGER" --metric 2>/dev/null | grep -q 'no rate below'
then ok "the floor is printed as a refusal, not an omission"
else bad "a suppressed rate is indistinguishable from a forgotten one"; fi

# FOUR DISTINCT entries, not one entry four times. The floor is over distinct
# entries, and the earlier version of this block reached n=5 by judging f_third
# repeatedly — which is n=1 of information wearing n=5, and the defect the
# duplicate guard now refuses.
for e in f_third f_supp f_retired f_other; do
  "$LG" --ledger "$LEDGER" --feedback "$e" --outcome not-useful --phase plan >/dev/null 2>&1
done
M2="$("$LG" --ledger "$LEDGER" --metric --json 2>/dev/null)"
CELL="$(printf '%s' "$M2" | jq -c '.cells[] | select(.kind == "defect" and .phase == "plan")')"
check "the cell reached the floor on distinct entries" "$(printf '%s' "$CELL" | jq -r '.entries')" "5"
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

# --- the floor counts DISTINCT ENTRIES, not judgements --------------------
#
# The discriminating case, and it exists because a mutation survived without it:
# swapping `.entries >= min_n` back to `.n >= min_n` left the whole suite green,
# since the cell above happens to have one judgement per entry. Five judgements
# of ONE finding must not publish a rate — that was measured driving a cell to
# "100% not-useful — RETIRE" on a single finding.
SOLO="$TMP/solo"; mkdir -p "$SOLO"
mk f_solo "src/s.ts" exact defect '["plan"]' live false "" > "$SOLO/entries.jsonl"
"$LG" --ledger "$SOLO" --feedback f_solo --outcome not-useful --phase plan >/dev/null 2>&1
for i in 2 3 4 5; do
  "$LG" --ledger "$SOLO" --feedback f_solo --outcome not-useful --phase plan --again >/dev/null 2>&1
done
SJ="$("$LG" --ledger "$SOLO" --metric --json 2>/dev/null)"
check "five judgements of one entry is five rows" \
  "$(printf '%s' "$SJ" | jq -r '.cells[0].n')" "5"
check "but only one distinct entry" \
  "$(printf '%s' "$SJ" | jq -r '.cells[0].entries')" "1"
check "so no rate is published" \
  "$(printf '%s' "$SJ" | jq -r '.cells[0].rate')" "null"
if "$LG" --ledger "$SOLO" --metric 2>/dev/null | grep -qE '[0-9]+% not-useful'
then bad "a rate was published from one entry judged five times"
else ok "one entry judged five times publishes no rate"; fi

# --- the duplicate guard --------------------------------------------------
#
# A repeat of the same judgement is a double-submit, not a second observation.
# Both directions, because a guard that refused everything would also pass the
# refusal half.
if "$LG" --ledger "$LEDGER" --feedback f_exact --outcome acted --phase plan >/dev/null 2>&1
then bad "a duplicate judgement was appended without --again"
else ok "a repeat of the same judgement is refused"; fi
BEFORE="$(wc -l < "$FB" | tr -d ' ')"
if "$LG" --ledger "$LEDGER" --feedback f_exact --outcome acted --phase plan --again >/dev/null 2>&1
then ok "--again records a genuine repeat"
else bad "--again did not record a repeat"; fi
check "and the repeat is actually appended" \
  "$(( $(wc -l < "$FB" | tr -d ' ') - BEFORE ))" "1"
# A DIFFERENT outcome on the same entry is not a duplicate — it is a change of
# mind, and refusing it would make the store unable to record one.
if "$LG" --ledger "$LEDGER" --feedback f_exact --outcome not-useful --phase plan >/dev/null 2>&1
then ok "a different outcome on the same entry is not treated as a duplicate"
else bad "a change of judgement was refused as a duplicate"; fi

# =========================================================================
# 6. Health — Step 3's readings exist and are honest about what they are not
# =========================================================================
H="$("$LG" --ledger "$LEDGER" --health --json 2>/dev/null)"
check "health counts the store" "$(printf '%s' "$H" | jq -r '.n')" "9"
check "health counts servable rows separately from total" \
  "$(printf '%s' "$H" | jq -r '.servable')" "8"
check "health counts pending distillation" \
  "$(printf '%s' "$H" | jq -r '.pending')" "1"
check "health reports drifting pins (target 0)" \
  "$(printf '%s' "$H" | jq -r '.drifting')" "0"
# The collision reading must separate "rows sharing an anchor" from "the same
# finding twice". The fixture has seven rows on src/a.ts, and content_key is
# per-id in mk(), so they do NOT collide — which is the near-miss: a reading that
# counted rows-per-path would report 7 here.
check "rows sharing a PATH are not counted as anchor collisions" \
  "$(printf '%s' "$H" | jq -r '.collisions')" "0"
check "and the group count agrees" \
  "$(printf '%s' "$H" | jq -r '.collision_groups')" "0"
# The match: two rows sharing repo_key + content_key + kind.
COL="$TMP/col"; mkdir -p "$COL"
{ mk f_c1 "src/c.ts" exact defect '["plan"]' live false ""
  mk f_c2 "src/c.ts" exact defect '["plan"]' live false ""; } \
  | jq -c '.anchor.content_key = "shared-ck"' > "$COL/entries.jsonl"
CH="$("$LG" --ledger "$COL" --health --json 2>/dev/null)"
check "two rows on one anchor are counted as a collision" \
  "$(printf '%s' "$CH" | jq -r '.collisions')" "2"
check "in one group" "$(printf '%s' "$CH" | jq -r '.collision_groups')" "1"
check "and the group is reported as holding distinct notes" \
  "$(printf '%s' "$CH" | jq -r '.collisions_distinct')" "1"
if "$LG" --ledger "$COL" --health 2>/dev/null | grep -q 'Not duplicates'
then ok "the reading says plainly that a collision is not a duplicate"
else bad "the collision reading still reads as a duplicate count"; fi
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

# =========================================================================
# 8. --supersede — the delete path, and whether it actually withholds
#
# CBR settled in 1995 that a store with an add path and no delete path is
# broken, and `superseded_by` shipped as a field with no writer. Two properties
# matter: the write lands on BOTH fields (a forwarding address that leaves the
# row servable buys nothing), and a forwarding address that points nowhere is
# refused — a reader following one cannot tell an absence from a typo.
# =========================================================================
SUP="$TMP/sup"; mkdir -p "$SUP"
{ mk f_old "src/s.ts" exact defect '["plan"]' live false ""
  mk f_new "src/s.ts" exact defect '["plan"]' live false ""
  mk f_far "src/s.ts" exact defect '["plan"]' live false ""; } > "$SUP/entries.jsonl"
check "supersede fixture is non-empty" "$(wc -l < "$SUP/entries.jsonl" | tr -d ' ')" "3"

BEFORE="$("$LG" --ledger "$SUP" --serve --files "src/s.ts" --phase plan --cap 9 --json 2>/dev/null)"
check "all three rows are served before any supersede" \
  "$(printf '%s' "$BEFORE" | jq -r '.served | length')" "3"

if "$LG" --ledger "$SUP" --supersede f_old --by f_nope >/dev/null 2>&1
then bad "a forwarding address to a nonexistent id was accepted"
else ok "--supersede refuses a --by that names no entry"; fi
if "$LG" --ledger "$SUP" --supersede f_old --by f_old >/dev/null 2>&1
then bad "an entry was superseded by itself"
else ok "--supersede refuses a self-reference"; fi
if "$LG" --ledger "$SUP" --supersede f_old >/dev/null 2>&1
then bad "--supersede ran without --by"
else ok "--supersede refuses without --by"; fi

# --dry-run must not touch the store. Asserted on the bytes, not on the message.
SUM_BEFORE="$(cksum < "$SUP/entries.jsonl")"
"$LG" --ledger "$SUP" --supersede f_old --by f_new --dry-run >/dev/null 2>&1
check "--dry-run leaves entries.jsonl byte-identical" \
  "$(cksum < "$SUP/entries.jsonl")" "$SUM_BEFORE"

"$LG" --ledger "$SUP" --supersede f_old --by f_new >/dev/null 2>&1
check "--supersede exits 0 on the write" "$?" "0"
check "row count is unchanged by the rewrite" "$(wc -l < "$SUP/entries.jsonl" | tr -d ' ')" "3"
OLD_ROW="$(jq -c 'select(.id == "f_old")' "$SUP/entries.jsonl")"
if [ -n "$OLD_ROW" ]; then ok "the superseded row is still in the store"
else bad "the superseded row vanished — supersede is not deletion"; fi
check "superseded_by names the replacement" \
  "$(printf '%s' "$OLD_ROW" | jq -r '.superseded_by')" "f_new"
# The second half of the write, and the one whose absence would be invisible: a
# forwarding address on a row that is still served is a delete path in name only.
check "retired_reason is set alongside it" \
  "$(printf '%s' "$OLD_ROW" | jq -r '.retired_reason')" "superseded"

AFTER="$("$LG" --ledger "$SUP" --serve --files "src/s.ts" --phase plan --cap 9 --json 2>/dev/null)"
check "the superseded row is no longer served" \
  "$(printf '%s' "$AFTER" | jq -r '[.served[].id] | index("f_old") | tostring')" "null"
check "and it is counted under retired rather than dropped" \
  "$(printf '%s' "$AFTER" | jq -r '.counts.excl_retired')" "1"
# The population must still close with the new bucket in play.
check "population still closes after a supersede" \
  "$(printf '%s' "$AFTER" | jq -r '
     (.eligible + .undistilled + .wrong_phase + .counts.excl_files
      + .counts.excl_suppressed + .counts.excl_retired + .counts.excl_status)
     == .counts.total | tostring')" "true"

if "$LG" --ledger "$SUP" --supersede f_old --by f_far >/dev/null 2>&1
then bad "a second forwarding address overwrote the first"
else ok "--supersede refuses to overwrite an existing forwarding address"; fi
if "$LG" --ledger "$SUP" --supersede f_new --by f_old >/dev/null 2>&1
then bad "a supersede cycle was accepted"
else ok "--supersede refuses a cycle (f_new is already the target of f_old)"; fi
if "$LG" --ledger "$SUP" --supersede f_far --by f_old >/dev/null 2>&1
then bad "a chain through an already-superseded row was accepted"
else ok "--supersede refuses a chain onto a row that is itself superseded"; fi

# =========================================================================
# 9. --promote — the promotion ladder, and what it must NOT do
#
# The shape of this reading is the risk: it is one short step from becoming a
# second retrieval path keyed on similarity, which is the axis with no
# validation behind it. So both directions are asserted — a recurring claim
# across two repo keys IS a candidate, and a claim recurring inside one repo is
# NOT, because a repo-local finding is already where it belongs.
# =========================================================================
PRM="$TMP/prm"; mkdir -p "$PRM"
mkrow() { # id repo_key claim scope
  jq -n -c --arg id "$1" --arg rk "$2" --arg claim "$3" --arg scope "$4" '
    { schema: 1, id: $id, status: "live", repo_key: $rk,
      anchor: { path: ("src/" + $id + ".ts"), glob: null, module: null, line_hint: 3,
                blame_sha: "deadbeef", blame_pin: "frozen-ts",
                content_key: ("ck-" + $id), confidence: "exact", candidates: null },
      claim: (if $claim == "" then null else $claim end),
      raw_ref: ("r-" + $id), distil_hops: 1, distilled_by: "fixture",
      pending_distillation: (if $claim == "" then true else false end),
      tags: { kind: "defect", scope: $scope, consume_at: ["plan"], table_version: 1 },
      origin: { run_branch: "fix/fixture", source_array: "followups",
                source_label: "plan", at: "2026-01-01T00:00:00Z" },
      first_seen: "2026-01-01T00:00:00Z", last_confirmed: "2026-01-01T00:00:00Z",
      invalid_at: null, retired_reason: null, superseded_by: null,
      served_count: 0, acted_count: 0, suppressed: false }'
}
{ mkrow p_tool1 repokey-aaaa "jq streaming aborts partway through an array on a type error" tool
  mkrow p_tool2 repokey-bbbb "jq streaming aborts partway through an array on a type error" tool
  mkrow p_same1 repokey-cccc "the hostname lookup returns the first match without asserting uniqueness" repo
  mkrow p_same2 repokey-cccc "the hostname lookup returns the first match without asserting uniqueness" repo
  mkrow p_lone  repokey-dddd "the release script tags before the changelog entry exists" repo
  mkrow p_undis repokey-eeee "" repo; } > "$PRM/entries.jsonl"
check "promote fixture is non-empty" "$(wc -l < "$PRM/entries.jsonl" | tr -d ' ')" "6"

PR="$("$LG" --ledger "$PRM" --promote --json 2>/dev/null)"
if [ -n "$PR" ]; then ok "--promote emits a reading"; else bad "--promote emitted nothing"; fi
check "an undistilled row is unclusterable and counted, not clustered" \
  "$(printf '%s' "$PR" | jq -r '.unclusterable')" "1"
check "the clusterable population is the rest" \
  "$(printf '%s' "$PR" | jq -r '.clusterable')" "5"
check "one candidate — the claim recurring across two repo keys" \
  "$(printf '%s' "$PR" | jq -r '.candidates | length')" "1"
check "and it is proposed for the shell whose bar it could clear" \
  "$(printf '%s' "$PR" | jq -r '.candidates[0].shell')" "PITFALLS.md"
check "the candidate names its member ids" \
  "$(printf '%s' "$PR" | jq -r '.candidates[0].ids | sort | join(",")')" "p_tool1,p_tool2"
# THE NEAR-MISS THAT MATTERS. Two identical repo-scope claims inside ONE repo
# key cluster, but must not be a candidate: a repo-local finding recurring in
# its own repo is already where it belongs, and promoting it would move a
# path-anchored finding into a file that cannot anchor it.
check "a claim recurring inside one repo key clusters" \
  "$(printf '%s' "$PR" | jq -r '[.clusters[] | select(.ids | index("p_same1"))] | length')" "1"
check "but is NOT a promotion candidate" \
  "$(printf '%s' "$PR" | jq -r '[.candidates[] | select(.ids | index("p_same1"))] | length')" "0"
check "a claim appearing once is a singleton" \
  "$(printf '%s' "$PR" | jq -r '.singletons')" "1"
# A scope=process claim across two clones is PROCESS-RULES' bar, and scope
# fails closed to `repo`, so this arm is only reachable when a human set it.
{ mkrow p_proc1 repokey-aaaa "a review round that only adds evidence to an existing rule is not a new finding" process
  mkrow p_proc2 repokey-bbbb "a review round that only adds evidence to an existing rule is not a new finding" process; } \
  > "$PRM/entries.jsonl"
check "a process-scope claim across two clones is proposed for PROCESS-RULES.md" \
  "$("$LG" --ledger "$PRM" --promote --json 2>/dev/null | jq -r '.candidates[0].shell')" "PROCESS-RULES.md"

if "$LG" --ledger "$PRM" --promote 2>/dev/null | grep -q 'It does not promote'
then ok "--promote says plainly that it promotes nothing"
else bad "--promote reads as if it applied something"; fi
if "$LG" --ledger "$PRM" --promote 2>/dev/null | grep -q 'not a retrieval path'
then ok "--promote states it is not a retrieval path"
else bad "--promote does not disclaim being a retrieval path — the drift risk it carries"; fi
SUM_PRM="$(cksum < "$PRM/entries.jsonl")"
"$LG" --ledger "$PRM" --promote >/dev/null 2>&1
check "--promote writes nothing" "$(cksum < "$PRM/entries.jsonl")" "$SUM_PRM"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
