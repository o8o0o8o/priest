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
CLONE="$TMP/target"
# NOT A LOG THE COMMAND WRITES. priest-shadow appended a decisions.jsonl row per
# surface until that corpus was retired; it now prints the same rows to stdout
# under --json and writes no file at all. This is stdout, captured — so every
# assertion below reads the same shape it always did, while the read-only proof
# above it got stronger rather than weaker.
ROWS="$TMP/rows.jsonl"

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
out="$("$REPO/bin/priest-shadow" --repo "$CLONE" --json 2>/dev/null)" || bad "poll exited non-zero"
printf '%s\n' "$out" | jq -R -c 'fromjson? // empty' > "$ROWS"

SUM_AFTER="$(find "$CLONE" -type f -not -path '*/.git/*' -exec shasum {} \; | sort | shasum)"
check "target clone is byte-identical after the poll" "$SUM_AFTER" "$SUM_BEFORE"
[ -s "$ROWS" ] || { bad "the poll emitted no rows"; printf '\n%d passed, %d failed\n' "$pass" "$fail"; exit 1; }

sur() { jq -r --arg r "$1" 'select(.run == $r) | .surface' "$ROWS"; }
out_of() { jq -r --arg r "$1" 'select(.run == $r) | .outcome' "$ROWS"; }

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
  "$(jq -r 'select(.run == "feat/broken") | .repo' "$ROWS")" "$CLONE"
check "and the dedup key carries it" \
  "$(jq -r 'select(.run == "feat/broken") | .state_sig' "$ROWS")" "unparseable:$CLONE:feat/broken"
check "no row has an empty repo" \
  "$(jq -r 'select(.repo == "") | .run' "$ROWS" | wc -l | tr -d ' ')" "0"
check "terminal run logs nothing"      "$(jq -r 'select(.run == "chore/done") | .surface' "$ROWS" | wc -l | tr -d ' ')" "0"

# The corpus-poisoning regression. A run mid-turn must leave NO row; a genuinely
# quiet one must leave a crash row.
check "in-flight run logs nothing"     "$(jq -r 'select(.run == "feat/inflight") | .surface' "$ROWS" | wc -l | tr -d ' ')" "0"
check "backdated auto-continue is a crash" "$(sur feat/crashed)" "crash"
check "and records the age it judged on" \
  "$(jq -r 'select(.run == "feat/crashed") | (.evidence.age_sec > .evidence.stale_sec)' "$ROWS")" "true"
check "no live-turn row is ever written" \
  "$(jq -r 'select(.surface == "live-turn") | .run' "$ROWS" | wc -l | tr -d ' ')" "0"

check "one row per surface"            "$(wc -l < "$ROWS" | tr -d ' ')" "5"

# --- required fields on every row -----------------------------------------
missing="$(jq -r '
  # `confidence` is NOT in this list, and its absence is the assertion. Schema 3
  # drops it: it was written on 19 of 92 rows and read by nothing, and the
  # one-way downgrade it was specified for is carried by the judge verdict at 2e.
  ["schema","at","run","repo","state_path","state_sig","surface","outcome",
   "reason","evidence","human","human_reason","mode"] as $req
  | . as $row | [ $req[] as $k | select($row | has($k) | not) | $k ] | join(",")' "$ROWS" | tr -d '\n')"
check "every row carries the schema's required fields" "${missing:-none}" "none"
check "every row is mode=shadow" \
  "$(jq -r 'select(.mode != "shadow") | .run' "$ROWS" | wc -l | tr -d ' ')" "0"
check "no row carries the dropped confidence field (schema 3)" \
  "$(jq -r 'select(has("confidence")) | .run' "$ROWS" | wc -l | tr -d ' ')" "0"
check "every row is schema 3" \
  "$(jq -r 'select(.schema != 3) | .run' "$ROWS" | wc -l | tr -d ' ')" "0"
check "no row is pre-labelled" \
  "$(jq -r 'select(.human != null) | .run' "$ROWS" | wc -l | tr -d ' ')" "0"

# --- read-only, proved rather than promised --------------------------------
# The clone was already checked byte-identical above. This is the other half:
# the command must not write ANYWHERE, and with the decision log gone there is
# no path on which it is supposed to. A second poll into a fresh HOME catches a
# write to a store path that a per-clone checksum cannot see.
HOMEDIR="$TMP/home"; mkdir -p "$HOMEDIR"
HOME="$HOMEDIR" CLAUDE_CONFIG_DIR="$HOMEDIR/.claude" \
  "$REPO/bin/priest-shadow" --repo "$CLONE" --json >/dev/null 2>&1
check "the poll writes nothing under a fresh config dir" \
  "$(find "$HOMEDIR" -type f 2>/dev/null | wc -l | tr -d ' ')" "0"

# --- the retired flags are gone, and say so --------------------------------
# `--log`, `--stats`, `--licence` and `--dry-run` all went with the corpus. An
# unknown flag must be refused rather than ignored: a caller still passing
# `--log /dev/null` to mean "do not record" has to learn that the guarantee now
# comes from the command, not from the flag.
for flag in --log --stats --licence --dry-run; do
  if "$REPO/bin/priest-shadow" --repo "$CLONE" "$flag" x >/dev/null 2>&1; then
    bad "$flag is still accepted"
  else
    ok "$flag is refused"
  fi
done

# --- the guarantee block may not name a flag the parser does not accept --------
#
# The loop above asserts the runtime half: a retired flag is REFUSED. This is the
# documentation half, and it is the one that was wrong. The READ-ONLY GUARANTEE
# block promised "the only file this script writes is its own log (--log, default
# ./decisions.jsonl)" long after --log and that corpus were gone — and because
# `-h|--help` prints the header, that was not a stale comment but a sentence a user
# reads when they ask the command what it does.
#
# Scoped to the guarantee block, not the whole header, and that is deliberate: the
# header's own retirement note names --stats, --licence and --log in the PAST tense,
# which is correct prose. A header-wide sweep would flag it and be wrong to.
# WHAT THIS EXTRACTION CANNOT SEE, recorded because the terminator is fragile in a
# way the file's own style makes reachable: the block ends at the first bare `#`, and
# a bare `#` is exactly what this header uses to separate paragraphs. So a flag
# reinstated AFTER a bare `#` — still inside what a reader would call the guarantee —
# extracts as out-of-block and goes unflagged, with the non-empty self-check below
# none the wiser. Ending at the next unindented `# WORD` line instead would be
# tighter; it is not written until the block grows a paragraph break, because a
# terminator tuned for a shape the block does not have is untested either way.
guarantee_block() {
  sed -n '/THE READ-ONLY GUARANTEE/,/^#$/p' "$1"
}
flags_in() {  # every --flag token, one per line
  grep -oE -- '--[a-zA-Z0-9][a-zA-Z0-9-]*' "$1" | sort -u
}

BLOCK="$TMP/guarantee.txt"
guarantee_block "$REPO/bin/priest-shadow" > "$BLOCK"
[ -s "$BLOCK" ] && ok "self-check: the guarantee block extracted ($(wc -l < "$BLOCK" | tr -d ' ') lines)" \
                || bad "self-check: the guarantee block did not extract — the check below would be vacuous"

# The parser shapes this recognises are the ones bin/priest-shadow actually uses: a
# case arm opening with the flag, optionally behind one short alternate (`-h|--help)`).
# It would NOT recognise `--foo=*)` or a three-way alternation, and would then report a
# documented flag as unparsed — a false POSITIVE, which is loud and one line to fix.
# Neither shape exists in this parser; the wider regex is not written until one does.
unparsed_flags() {  # <block-file> -> flags named there that the parser lacks
  local f out=""
  while read -r f; do
    [ -n "$f" ] || continue
    grep -qE "^[[:space:]]*(-[a-zA-Z]\|)?${f}[)|]" "$REPO/bin/priest-shadow" || out="$out $f"
  done < <(flags_in "$1")
  printf '%s' "${out# }"
}

MISSING="$(unparsed_flags "$BLOCK")"
[ -z "$MISSING" ] && ok "the guarantee block names no flag the parser lacks" \
                  || bad "the guarantee block names flags the parser does not accept:$MISSING"

# THE NEGATIVE, and it carries this check's whole weight. After the fix the block
# names ZERO flags, so the loop above runs zero iterations and would stay green if
# `unparsed_flags` stopped working entirely. Planting --log into a COPY — never into
# the tracked file, per tests/icons.test.sh's pattern — is what proves it still fires.
PLANTED="$TMP/guarantee-planted.txt"
{ cat "$BLOCK"; printf '#   - writes its log (--log, default ./decisions.jsonl)\n'; } > "$PLANTED"
case "$(unparsed_flags "$PLANTED")" in
  *--log*) ok "…and says so when a retired flag is reinstated in the comment alone" ;;
  *)       bad "a reinstated --log went unflagged — this check cannot fail" ;;
esac

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
