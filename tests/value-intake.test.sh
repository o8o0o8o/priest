#!/usr/bin/env bash
# value-intake.test.sh — the value statement is drafted, confirmed by a human,
# recorded with a basis, and handed on unchanged.
#
# Four things, each the part a plausible implementation gets wrong:
#
#   1. The bundle's `value_draft` is validated: a malformed one is refused, and
#      `null` (could not draft) is accepted.
#   2. priest-dispatch records a value only as passed, with a mandatory basis,
#      and refuses every combination that would blur "a human confirmed this"
#      with "nobody did".
#   3. The value reaches EVERY child unchanged and survives a resume-shaped
#      re-record that does not mention it. The line is read off the record by
#      `--value-line`, so what is compared here is what the handover carries.
#   4. The protocol asks the question where the human put it: after priest-lurker
#      returns and before Phase 1, and Phase 1 hands on the recorded line.
#
# Usage: bash tests/value-intake.test.sh

set -uo pipefail
export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
DISPATCH="$REPO/bin/priest-dispatch"
CONTEXT="$REPO/bin/priest-context"
SKILL="$REPO/skills/priest/SKILL.md"
LURKER="$REPO/skills/priest-lurker/SKILL.md"
pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

command -v jq  >/dev/null 2>&1 || { echo "SKIP: jq not installed";  exit 77; }
command -v git >/dev/null 2>&1 || { echo "SKIP: git not installed"; exit 77; }

TMP="$(mktemp -d)"
cleanup() { rm -rf "$TMP"; return 0; }
trap cleanup EXIT INT TERM HUP
export PRIEST_ERROR_LOG="$TMP/errors.jsonl"; : > "$PRIEST_ERROR_LOG"

CLONE="$TMP/clone"; mkdir -p "$CLONE"; git -C "$CLONE" init -q
open_one() { "$DISPATCH" --open "$1" --repo "$CLONE" 2>/dev/null | tail -1 | sed 's|.*/||'; }
rec_of()   { printf '%s/.priest/dispatch/%s/dispatch.json' "$CLONE" "$1"; }
refused()  { "$DISPATCH" "$@" --repo "$CLONE" --quiet >/dev/null 2>&1 && return 1; return 0; }

# --- 1. the bundle's value draft ---------------------------------------------
bundle() {  # bundle <file> <value_draft json>
  jq -n --argjson vd "$2" '{schema_version:1, profile:"local", task:"t",
    gathered_at:"2026-01-01T00:00:00Z", sensitivity:"local-only",
    sources:[{id:"main-repo",kind:"git",status:"ok"}],
    findings:[{id:"f1",source_id:"main-repo",claim:"c",provenance:"abc123",confidence:"quoted"}],
    gaps:[], value_draft:$vd}' > "$1"
}
bundle "$TMP/b-ok.json" '{"who_benefits":"operators","what_changes":"fewer re-asks","signal":"one prompt per run"}'
"$CONTEXT" --validate "$TMP/b-ok.json" >/dev/null 2>&1 && ok "bundle: a full value_draft validates" || bad "bundle: a full value_draft was refused"
bundle "$TMP/b-null.json" 'null'
"$CONTEXT" --validate "$TMP/b-null.json" >/dev/null 2>&1 && ok "bundle: value_draft null validates" || bad "bundle: value_draft null was refused"
bundle "$TMP/b-miss.json" '{"who_benefits":"operators","what_changes":"x"}'
"$CONTEXT" --validate "$TMP/b-miss.json" >/dev/null 2>&1 && bad "bundle: value_draft missing signal was accepted" || ok "bundle: value_draft missing signal is refused"
bundle "$TMP/b-extra.json" '{"who_benefits":"a","what_changes":"b","signal":"c","why":"d"}'
"$CONTEXT" --validate "$TMP/b-extra.json" >/dev/null 2>&1 && bad "bundle: value_draft extra key was accepted" || ok "bundle: value_draft extra key is refused"
bundle "$TMP/b-empty.json" '{"who_benefits":"  ","what_changes":"b","signal":"c"}'
"$CONTEXT" --validate "$TMP/b-empty.json" >/dev/null 2>&1 && bad "bundle: blank who_benefits was accepted" || ok "bundle: blank who_benefits is refused"
grep -q 'value_draft' "$LURKER" && ok "priest-lurker SKILL.md tells the stage to draft value_draft" || bad "priest-lurker SKILL.md never names value_draft"

# --- 2. recorded only as passed, with a basis ---------------------------------
ID="$(open_one "value intake task")"
[ -n "$ID" ] || { echo "FAIL: could not open a dispatch"; exit 1; }
refused --record "$ID" --value "x" && ok "refused: --value with no basis" || bad "accepted --value with no basis"
refused --record "$ID" --value-draft "x" && ok "refused: --value-draft with no basis" || bad "accepted --value-draft with no basis"
refused --record "$ID" --value-basis human && ok "refused: basis human with no value" || bad "accepted basis human with no value"
refused --record "$ID" --value "x" --value-basis nobody-asked && ok "refused: a value with basis nobody-asked" || bad "accepted a value with basis nobody-asked"
refused --record "$ID" --value "x" --value-basis default && ok "refused: a basis outside the vocabulary" || bad "accepted basis default"
refused --record "$ID" --value "   " --value-basis human && ok "refused: a whitespace-only value" || bad "accepted a whitespace-only value"
refused --record "$ID" --value $'two\nlines' --value-basis human && ok "refused: a multi-line value" || bad "accepted a multi-line value"
refused --record "$ID" --value "$(printf 'x%.0s' $(seq 1 501))" --value-basis human && ok "refused: a value over the schema's maxLength" || bad "accepted a 501-character value"
refused --show "$ID" --value-basis human && ok "refused: value flags outside --record" || bad "accepted value flags on --show"
jq -e 'has("value") | not' "$(rec_of "$ID")" >/dev/null && ok "no refusal wrote a value" || bad "a refused call left a value on the record"
[ -z "$("$DISPATCH" --value-line "$ID" --repo "$CLONE")" ] && ok "value-line: prints nothing when no value is recorded" || bad "value-line printed something for an absent value"

VALUE="Operators stop re-answering the same question; the signal is one prompt per run"
"$DISPATCH" --record "$ID" --repo "$CLONE" --value "  $VALUE  " --value-basis human --value-draft "a draft" --quiet \
  && ok "recorded a confirmed value" || bad "could not record a confirmed value"
jq -e --arg v "$VALUE" '.value.statement == $v and .value.basis == "human" and .value.draft == "a draft"' "$(rec_of "$ID")" >/dev/null \
  && ok "stored as given, trimmed, basis human, draft kept for the audit" || bad "stored value differs: $(jq -c .value "$(rec_of "$ID")")"
"$DISPATCH" --validate "$(rec_of "$ID")" >/dev/null && ok "a record carrying a value validates" || bad "a record carrying a value is refused by --validate"
jq '.value.basis = "guessed"' "$(rec_of "$ID")" > "$TMP/bad-basis.json"
"$DISPATCH" --validate "$TMP/bad-basis.json" >/dev/null 2>&1 && bad "--validate accepted basis guessed" || ok "--validate refuses an out-of-vocabulary basis"
jq '.value.statement = null' "$(rec_of "$ID")" > "$TMP/bad-null.json"
"$DISPATCH" --validate "$TMP/bad-null.json" >/dev/null 2>&1 && bad "--validate accepted basis human with no statement" || ok "--validate refuses basis human with no statement"

# --- 3. every child, and a resume, gets the same line -------------------------
LINE="$("$DISPATCH" --value-line "$ID" --repo "$CLONE")"
[ "$LINE" = "Value: $VALUE (basis: human)" ] && ok "value-line prints the value unchanged" || bad "value-line printed: $LINE"
"$DISPATCH" --record "$ID" --repo "$CLONE" --phase 2 --child t1 --run feat/one --quiet
L1="$("$DISPATCH" --value-line "$ID" --repo "$CLONE")"
"$DISPATCH" --record "$ID" --repo "$CLONE" --phase 2 --child t2 --run feat/two --quiet
L2="$("$DISPATCH" --value-line "$ID" --repo "$CLONE")"
# A resume re-records the phase and the child pointer and never mentions the value.
"$DISPATCH" --record "$ID" --repo "$CLONE" --phase 2 --child t2 --worktree "$TMP/wt2" --quiet
"$DISPATCH" --record "$ID" --repo "$CLONE" --stage lurker=ok:"$TMP/b-ok.json" --quiet
LR="$("$DISPATCH" --value-line "$ID" --repo "$CLONE")"
[ "$L1" = "$LINE" ] && [ "$L2" = "$LINE" ] && ok "child t1 and child t2 are handed the same line" || bad "children differ: t1=$L1 t2=$L2"
[ "$LR" = "$LINE" ] && ok "the line survives a resume-shaped re-record without --value" || bad "after resume: $LR"
jq -e '.value.at' "$(rec_of "$ID")" >/dev/null && [ "$(jq -r '.value.statement' "$(rec_of "$ID")")" = "$VALUE" ] \
  && ok "the stored value was not re-derived" || bad "stored value changed on re-record"

ID2="$(open_one "skipped value task")"
"$DISPATCH" --record "$ID2" --repo "$CLONE" --value-basis nobody-asked --quiet \
  && ok "a skip records basis nobody-asked" || bad "could not record a skip"
jq -e '.value.statement == null and .value.basis == "nobody-asked" and .value.draft == null' "$(rec_of "$ID2")" >/dev/null \
  && ok "a skip stores no value and no draft" || bad "skip stored: $(jq -c .value "$(rec_of "$ID2")")"
[ "$("$DISPATCH" --value-line "$ID2" --repo "$CLONE")" = "Value: none recorded (basis: nobody-asked)" ] \
  && ok "value-line names a skip rather than printing a value" || bad "value-line for a skip: $("$DISPATCH" --value-line "$ID2" --repo "$CLONE")"

# --- 4. the protocol asks where the human said, and hands on the line ---------
SECTION="$(awk '/^### The value question/{f=1;next} /^### /{f=0} f' "$SKILL")"
ln_q="$(grep -n '^### The value question' "$SKILL" | head -1 | cut -d: -f1)"
ln_0c="$(grep -n '^## Phase 0c' "$SKILL" | head -1 | cut -d: -f1)"
ln_1="$(grep -n '^## Phase 1 ' "$SKILL" | head -1 | cut -d: -f1)"
[ -n "$ln_q" ] && [ "$ln_q" -gt "$ln_0c" ] && [ "$ln_q" -lt "$ln_1" ] \
  && ok "the value question sits in Phase 0c, before Phase 1" || bad "the value question is missing or outside Phase 0c (at ${ln_q:-none})"
printf '%s' "$SECTION" | grep -q 'draft as the default' && ok "the question offers the draft as the default" || bad "no 'draft as the default'"
printf '%s' "$SECTION" | grep -q 'no draft' && ok "the lurker-off branch asks with no draft" || bad "no lurker-off branch"
printf '%s' "$SECTION" | grep -q 'nobody-asked' && ok "a skip records nobody-asked" || bad "the section never names nobody-asked"
PHASE1="$(awk '/^## Phase 1 /{f=1;next} /^## /{f=0} f' "$SKILL")"
printf '%s' "$PHASE1" | grep -q 'priest-dispatch --value-line' && ok "Phase 1 hands on the recorded value line" || bad "Phase 1 never reads --value-line"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
