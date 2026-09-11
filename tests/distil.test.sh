#!/usr/bin/env bash
# distil.test.sh — LEDGER-SPEC 4.1, the deterministic half.
#
# Five properties whose removal would leave a command that still writes rows and
# no longer honours the contract it cites:
#
#   1. The taxonomy is FROZEN and read from the adapter table. An eighth kind must
#      not enter through a flag — Step 1 froze the seven before collection so a
#      category could not be retrofitted to make a pattern appear.
#   2. `consume_at` is DERIVED and cannot be supplied. Spec 2.1: a writer setting
#      it directly is a bug, and a caller-supplied value is how the routing table
#      stops being the authority.
#   3. `distil_hops` is 1 and STAYS 1. A second judgement on one row lets a claim
#      drift from the note it came from, invisibly.
#   4. A refusal SUPPRESSES and keeps the evidence. Spec 4.1 item 5 refuses rather
#      than invents, and the raw_ref must survive so the refusal is auditable.
#   5. The store is never truncated. The write goes through a temp file, a
#      non-empty check and a ROW-COUNT check before the move — a rewrite that
#      silently dropped rows would look exactly like a smaller store.
#
# Property 5 is the one that matters most and is easiest to lose: entries.jsonl is
# rebuildable, but a partial rewrite that keeps 3 of 147 rows is not obviously
# wrong from the outside.
#
# Usage: bash tests/distil.test.sh

set -uo pipefail

export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"
# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
DS="$REPO/bin/priest-distil"
SV="$REPO/bin/priest-ledger"
TABLE="$REPO/lib/consume-at.json"
pass=0; fail=0

ok()  { pass=$((pass+1)); printf 'ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf 'FAIL %s\n' "$1"; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (got '$2', want '$3')"; fi; }

command -v jq >/dev/null 2>&1 || { printf 'jq is required\n' >&2; exit 1; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

# --- fixture ---------------------------------------------------------------
LEDGER="$TMP/ledger"; mkdir -p "$LEDGER"
mkrow() { # id path kind
  jq -n -c --arg id "$1" --arg path "$2" --arg kind "$3" '
    { schema: 1, id: $id, status: "live", repo_key: "aaaabbbbcccc",
      anchor: { path: $path, glob: null, module: null, line_hint: 7,
                blame_sha: "dead", blame_pin: "frozen-ts",
                content_key: ("ck-" + $id), confidence: "exact", candidates: null },
      claim: null, raw_ref: ("r-" + $id), distil_hops: 0, distilled_by: null,
      pending_distillation: true,
      tags: { kind: (if $kind == "" then null else $kind end), scope: "repo",
              consume_at: [], table_version: 1 },
      origin: { run_branch: "fix/fx", source_array: "followups",
                source_label: "code-review", at: "2026-01-01T00:00:00Z" },
      first_seen: "2026-01-01T00:00:00Z", last_confirmed: "2026-01-01T00:00:00Z",
      invalid_at: null, retired_reason: null,
      served_count: 0, acted_count: 0, suppressed: false }'
}
{ mkrow f_a "src/a.ts" ""; mkrow f_b "src/b.ts" ""; mkrow f_c "src/c.ts" ""; } > "$LEDGER/entries.jsonl"
{ jq -n -c '{schema:1,id:"r-f_a",run_branch:"fix/fx",source_array:"followups",verbatim:"a.ts:7 — the retry helper swallows a non-2xx and returns null, so a caller cannot tell absent from failed.",harvested_at:"2026-01-01T00:00:00Z",source_element:{}}'
  jq -n -c '{schema:1,id:"r-f_b",run_branch:"fix/fx",source_array:"followups",verbatim:"Deferred to the round-3 batch; revisit after the Gate B pass.",harvested_at:"2026-01-01T00:00:00Z",source_element:{}}'
  jq -n -c '{schema:1,id:"r-f_c",run_branch:"fix/fx",source_array:"followups",verbatim:"c.ts has no fixture covering the empty-input path.",harvested_at:"2026-01-01T00:00:00Z",source_element:{}}'
} > "$LEDGER/raw.jsonl"

N_FIX="$(wc -l < "$LEDGER/entries.jsonl" | tr -d ' ')"
check "the fixture is non-empty before anything is asserted on it" "$N_FIX" "3"

# --- refusals --------------------------------------------------------------
if "$DS" >/dev/null 2>&1; then bad "no arguments exited 0"
else ok "no arguments is a usage error"; fi
if "$DS" --ledger "$TMP/absent" --status >/dev/null 2>&1
then bad "a missing ledger reported instead of refusing"
else ok "a missing ledger is a refusal with an instruction"; fi
if "$DS" --ledger "$LEDGER" --apply f_nope --kind defect --claim x >/dev/null 2>&1
then bad "a judgement on a non-existent id was accepted"
else ok "an unknown entry id is refused"; fi
if "$DS" --ledger "$LEDGER" --apply f_a --kind defect >/dev/null 2>&1
then bad "--apply with no claim was accepted"
else ok "--apply requires a claim"; fi
if "$DS" --ledger "$LEDGER" --apply f_a --claim "a claim" >/dev/null 2>&1
then bad "--apply with no kind was accepted"
else ok "--apply requires a kind"; fi
if "$DS" --ledger "$LEDGER" --refuse f_a >/dev/null 2>&1
then bad "--refuse with no reason was accepted"
else ok "--refuse requires a reason"; fi

# 1. THE FROZEN TAXONOMY, both directions.
if "$DS" --ledger "$LEDGER" --apply f_a --kind "regression" --claim "c" >/dev/null 2>&1
then bad "an eighth kind entered through a flag"
else ok "a kind outside the frozen seven is refused"; fi
VOCAB="$(jq -r '.kinds | keys | join(" ")' "$TABLE")"
if [ -n "$VOCAB" ]; then ok "the vocabulary is readable from the adapter table"
else bad "the adapter table yielded no kinds — every check below would be vacuous"; fi
for k in $VOCAB; do
  if "$DS" --ledger "$LEDGER" --apply f_a --kind "$k" --claim "c" --dry-run >/dev/null 2>&1
  then : ; else bad "the declared kind '$k' was refused"; fi
done
ok "every kind the table declares is accepted"

# --- the write -------------------------------------------------------------
BEFORE="$(wc -l < "$LEDGER/entries.jsonl" | tr -d ' ')"
"$DS" --ledger "$LEDGER" --apply f_a --kind defect \
  --claim "The retry helper at a.ts:7 returns null for a non-2xx, so a caller cannot distinguish absent from failed." \
  --by "test-model" >/dev/null 2>&1
check "the store keeps its row count across a write" \
  "$(wc -l < "$LEDGER/entries.jsonl" | tr -d ' ')" "$BEFORE"
ROW="$(jq -c 'select(.id == "f_a")' "$LEDGER/entries.jsonl")"
check "the kind is recorded" "$(printf '%s' "$ROW" | jq -r '.tags.kind')" "defect"
check "the claim is recorded" \
  "$(printf '%s' "$ROW" | jq -r '.claim | if . == null then "null" else "set" end')" "set"
check "distil_hops becomes 1" "$(printf '%s' "$ROW" | jq -r '.distil_hops')" "1"
check "pending_distillation is cleared" \
  "$(printf '%s' "$ROW" | jq -r '.pending_distillation')" "false"
check "the judge is attributed" "$(printf '%s' "$ROW" | jq -r '.distilled_by')" "test-model"

# 2. consume_at is DERIVED from the table, not supplied and not invented.
EXPECT="$(jq -c '.kinds.defect' "$TABLE")"
check "consume_at is derived from the adapter table" \
  "$(printf '%s' "$ROW" | jq -c '.tags.consume_at')" "$EXPECT"
if "$DS" --ledger "$LEDGER" --apply f_c --kind test-gap --claim "c" --consume-at '["docs"]' >/dev/null 2>&1
then bad "a caller-supplied consume_at was accepted"
else ok "there is no flag to supply consume_at"; fi

# 3. distil_hops stays 1.
if "$DS" --ledger "$LEDGER" --apply f_a --kind perf --claim "a different claim" >/dev/null 2>&1
then bad "a second judgement was written over the first"
else ok "a second hop on one row is refused"; fi
check "and the first judgement is untouched" \
  "$(jq -r 'select(.id == "f_a") | .tags.kind' "$LEDGER/entries.jsonl")" "defect"

# 4. A refusal suppresses and keeps the evidence.
"$DS" --ledger "$LEDGER" --refuse f_b --reason "process framing only — a deferral record, no claim about code" >/dev/null 2>&1
RB="$(jq -c 'select(.id == "f_b")' "$LEDGER/entries.jsonl")"
check "a refused row is suppressed" "$(printf '%s' "$RB" | jq -r '.suppressed')" "true"
check "a refused row has no kind" "$(printf '%s' "$RB" | jq -r '.tags.kind')" "null"
check "a refused row keeps its evidence pointer" "$(printf '%s' "$RB" | jq -r '.raw_ref')" "r-f_b"
check "a refused row records why" \
  "$(printf '%s' "$RB" | jq -r '.distilled_by | test("refused") | tostring')" "true"
check "a refused row is not pending any more" \
  "$(printf '%s' "$RB" | jq -r '.pending_distillation')" "false"
# The near-miss: a refusal must not become servable.
check "a refused row is not servable" \
  "$("$SV" --ledger "$LEDGER" --serve --files "src/b.ts" --phase plan --json 2>/dev/null | jq -r '.served | length')" "0"

# --- the handout -----------------------------------------------------------
check "--next hands out a row with no kind yet" \
  "$("$DS" --ledger "$LEDGER" --next --json 2>/dev/null | jq -r '.id')" "f_c"
check "and it carries the verbatim note it must be judged from" \
  "$("$DS" --ledger "$LEDGER" --next --json 2>/dev/null | jq -r '.verbatim | test("empty-input") | tostring')" "true"
check "and the vocabulary it must classify into" \
  "$("$DS" --ledger "$LEDGER" --next --json 2>/dev/null | jq -r '.kinds | length')" \
  "$(jq -r '.kinds | keys | length' "$TABLE")"
# The near-miss: a judged row and a refused row must not come back around.
NEXT_IDS="$("$DS" --ledger "$LEDGER" --next --json 2>/dev/null | jq -r '.id')"
if [ "$NEXT_IDS" = "f_a" ] || [ "$NEXT_IDS" = "f_b" ]
then bad "--next handed back a row that was already judged or refused"
else ok "--next skips rows already judged or refused"; fi

"$DS" --ledger "$LEDGER" --apply f_c --kind test-gap --claim "c.ts has no fixture for the empty-input path." >/dev/null 2>&1
check "--next reports nothing pending once the queue drains" \
  "$("$DS" --ledger "$LEDGER" --next --json 2>/dev/null)" "null"

# --- status counts are consistent -----------------------------------------
ST="$("$DS" --ledger "$LEDGER" --status --json 2>/dev/null)"
check "status: pending" "$(printf '%s' "$ST" | jq -r '.pending')" "0"
check "status: distilled" "$(printf '%s' "$ST" | jq -r '.distilled')" "2"
check "status: refused" "$(printf '%s' "$ST" | jq -r '.refused')" "1"
# pending + distilled + refused must account for the store, or a row is in no
# bucket and the queue can never drain.
SUM="$(printf '%s' "$ST" | jq -r '.pending + .distilled + .refused')"
check "the three states account for every row" "$SUM" "3"

# A row is never both pending and distilled — the defect the pending predicate
# was tightened to remove, since priest-harvest marks derived-kind rows pending.
DERIVED="$TMP/derived"; mkdir -p "$DERIVED"
mkrow f_d "src/d.ts" "drift" > "$DERIVED/entries.jsonl"
DS2="$("$DS" --ledger "$DERIVED" --status --json 2>/dev/null)"
check "a row whose kind was derived is not counted as pending" \
  "$(printf '%s' "$DS2" | jq -r '.pending')" "0"
check "and is counted as distilled" \
  "$(printf '%s' "$DS2" | jq -r '.distilled')" "1"

# --- the end-to-end property ---------------------------------------------
# A distilled row becomes servable at the phases the table names, and serves its
# CLAIM rather than the verbatim note. That is the whole point of the step.
SRV="$("$SV" --ledger "$LEDGER" --serve --files "src/a.ts" --phase plan --json 2>/dev/null)"
check "a distilled row is servable at a phase its kind names" \
  "$(printf '%s' "$SRV" | jq -r '.served[0].id')" "f_a"
check "and the serving carries the claim, not the verbatim note" \
  "$(printf '%s' "$SRV" | jq -r '.served[0].claim | test("cannot distinguish absent from failed") | tostring')" "true"
check "at a phase its kind does NOT name, it is withheld" \
  "$("$SV" --ledger "$LEDGER" --serve --files "src/a.ts" --phase docs --json 2>/dev/null | jq -r '.served | length')" "0"

# --- 5. the store is never silently shrunk --------------------------------
#
# The constructible case, and it exists because a mutation survived without it:
# removing the row-count guard left the whole suite green, since a normal rewrite
# never drops a row. A store carrying a stray blank line — what an interrupted
# append leaves behind — makes jq emit fewer values than the file has lines. The
# guard must refuse rather than write the shorter store back.
SHRINK="$TMP/shrink"; mkdir -p "$SHRINK"
{ mkrow f_s1 "src/s1.ts" ""; printf '\n'; mkrow f_s2 "src/s2.ts" ""; } > "$SHRINK/entries.jsonl"
cp "$LEDGER/raw.jsonl" "$SHRINK/raw.jsonl"
BEFORE_LINES="$(wc -l < "$SHRINK/entries.jsonl" | tr -d ' ')"
check "the fixture really does carry a blank line" "$BEFORE_LINES" "3"
if "$DS" --ledger "$SHRINK" --apply f_s1 --kind defect --claim "a claim about s1" >/dev/null 2>&1
then bad "a rewrite that drops a row was written back"
else ok "a rewrite that would shrink the store is refused"; fi
check "and the store is untouched" \
  "$(wc -l < "$SHRINK/entries.jsonl" | tr -d ' ')" "$BEFORE_LINES"
check "the row it would have written is still unjudged" \
  "$(jq -r 'select(.id == "f_s1") | .tags.kind' "$SHRINK/entries.jsonl")" "null"

# --- housekeeping ---------------------------------------------------------
if grep -q 'priest_trap_errors' "$DS"; then ok "priest-distil installs the error recorder"
else bad "priest-distil does not install priest_trap_errors"; fi
if grep -qE '(curl|wget|nc|telnet|ncat|socat)[[:space:]]|/dev/tcp/' "$DS"
then bad "priest-distil contains an egress mechanism"
else ok "priest-distil opens no socket"; fi
if grep -qE 'cat "\$[A-Za-z_]+" >' "$DS"
then bad "priest-distil truncates a store with cat >"
else ok "priest-distil writes through mv, not truncate-then-copy"; fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
