#!/usr/bin/env bash
# intervene.test.sh — the third mode, and the four things it may not become.
#
# VISION V1's third mode is the only capability in this repo that acts on a run
# nobody stopped. Every other deciding power answers a question the workflow
# asked; this one interrupts. So the assertions here are mostly NEGATIVE, and
# that is the point — what makes the third mode safe is the set of things it
# refuses, and a suite that only proved it works would hold none of them.
#
# The four:
#   1. It never writes the run.        L3, proved by checksum rather than by reading the source.
#   2. It never buys L1 or L2.         No licence, and no --force, reaches those classes.
#   3. It never acts unlicensed        R55 — except under an explicit, recorded --force.
#      and silently.
#   4. It never moves another class's  R49 — an intervention lands under its own surface, so
#      published rate.                 no denominator shifts underneath a rate someone published.
#
# Usage: bash tests/intervene.test.sh

set -uo pipefail

export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
CMD="$REPO/bin/priest-intervene"
SHADOW="$REPO/bin/priest-shadow"
SCHEMA="$REPO/lib/schema/decisions.schema.json"
pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

command -v jq     >/dev/null 2>&1 || { echo "SKIP: jq not installed";     exit 77; }
command -v shasum >/dev/null 2>&1 || { echo "SKIP: shasum not installed"; exit 77; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
WT="$TMP/clone"; RUNB="fix/thing"
mkdir -p "$WT/.priest/priest-crusher/$RUNB"
STATE="$WT/.priest/priest-crusher/$RUNB/STATE.json"
cat > "$STATE" <<'JSON'
{"phase":"execute","expected_next_action":"auto-continue","approved":true,
 "effort":{"tier":"standard"},
 "gates":{},"history":[],"requirements":[],"estimate":{},"actuals":{}}
JSON

# A corpus in which `convergence` IS licensed and `crash` is NOT, so both sides
# of the licence are exercised against the SAME arithmetic the poller publishes.
# 29/30 with two label categories clears a 15% tolerance at 95%; one row cannot.
seed_log() {
  local L="$1" i
  : > "$L"
  for i in $(seq 1 29); do
    printf '{"schema":3,"at":"2026-09-01T00:00:00Z","run":"r%s","state_path":"/x","state_sig":"s%s","surface":"convergence","outcome":"park","reason":"r","evidence":{},"human":"park","human_reason":"ok","mode":"act","priest_version":"0.60.0"}\n' "$i" "$i"
  done >> "$L"
  printf '{"schema":3,"at":"2026-09-01T00:00:00Z","run":"r30","state_path":"/x","state_sig":"s30","surface":"convergence","outcome":"park","reason":"r","evidence":{},"human":"approve","human_reason":"no","mode":"act","priest_version":"0.60.0"}\n' >> "$L"
  printf '{"schema":3,"at":"2026-09-01T00:00:00Z","run":"rc","state_path":"/x","state_sig":"sc","surface":"crash","outcome":"answer","reason":"r","evidence":{},"human":null,"human_reason":null,"mode":"act","priest_version":"0.60.0"}\n' >> "$L"
}

LOG="$TMP/decisions.jsonl"; seed_log "$LOG"
run() { out="$(PRIEST_LOG="$LOG" bash "$CMD" "$@" 2>&1)"; rc=$?; return 0; }
rows() { grep -c '"surface":"intervention"' "$LOG" 2>/dev/null || echo 0; }

# --- 1. the run is never written -------------------------------------------
#
# CHECKSUMMED, not reviewed. `tests/shadow.test.sh` proves its read-only claim
# the same way and for the same reason: a grep for `>` in the source is a claim
# about the code a reader can misread, while a digest over the run directory is
# a claim about what happened. L3 is the invariant V1 explicitly did NOT move,
# so this is the assertion that would matter most if it ever broke.
digest() { find "$WT" -type f -exec shasum {} \; 2>/dev/null | sort | shasum | awk '{print $1}'; }
before="$(digest)"
run --repo "$WT" --run "$RUNB" --class convergence --directive "descope AC3"
after="$(digest)"
[ "$before" = "$after" ] \
  && ok "a licensed intervention left every byte of the run untouched (L3)" \
  || bad "the run directory changed — priest wrote to a run it does not own"
[ "$rc" -eq 0 ] && ok "…and it did act (exit 0)" || bad "a licensed intervention was refused: $out"
[ "$(rows)" = "1" ] && ok "…and recorded exactly one row" || bad "wrong row count: $(rows)"

# --- 2. L1 and L2 are unreachable, licence or no licence -------------------
#
# Asserted WITH --force, because --force is the only door left and the whole
# question is whether it opens these. VISION's table marks L1 and L2 as
# surviving V1 permanently: they are not refused because priest answers them
# badly, they are refused because the answer is not priest's to give — so no
# amount of evidence, and no operator insistence, is the right currency.
for c in merge-gate clarify-forwarded inconclusive-ac; do
  n0="$(rows)"
  run --repo "$WT" --run "$RUNB" --class "$c" --directive "x" --force --reason "I really mean it"
  [ "$rc" -eq 3 ] \
    && ok "$c is refused even with --force (exit 3)" \
    || bad "$c was reachable with --force (exit $rc): $out"
  [ "$(rows)" = "$n0" ] \
    && ok "…and wrote no row" \
    || bad "$c wrote a row despite being refused"
done

# --- 3. an unlicensed class refuses, and says what would lift it -----------
n0="$(rows)"
run --repo "$WT" --run "$RUNB" --class crash --directive "resume"
[ "$rc" -eq 3 ] && ok "an unlicensed class is refused (exit 3)" || bad "unlicensed class acted (exit $rc)"
[ "$(rows)" = "$n0" ] && ok "…and wrote no row" || bad "an unlicensed refusal still logged"
case "$out" in
  *R55*) ok "…and the refusal cites the rule that priced it" ;;
  *)     bad "the refusal does not name R55: $out" ;;
esac
# A refusal that does not say how to lift it is one people route around.
case "$out" in
  *--force*) ok "…and names the escape it does have" ;;
  *)         bad "the refusal offers no path forward" ;;
esac

# --- 3b. --force is only explicit approval if the reason is on the record --
n0="$(rows)"
run --repo "$WT" --run "$RUNB" --class crash --directive "resume" --force
[ "$rc" -ne 0 ] && ok "--force without --reason is refused" || bad "--force needs no reason"
[ "$(rows)" = "$n0" ] && ok "…and wrote no row" || bad "a reasonless --force logged"

run --repo "$WT" --run "$RUNB" --class crash --directive "resume" --force --reason "watched it spin"
[ "$rc" -eq 0 ] && ok "--force --reason acts" || bad "--force --reason was refused: $out"
last="$(grep '"surface":"intervention"' "$LOG" | tail -1)"
[ "$(printf '%s' "$last" | jq -r '.evidence.licensed')" = "false" ] \
  && ok "…and the row records licensed:false rather than looking licensed" \
  || bad "a forced intervention is indistinguishable from a licensed one"
[ -n "$(printf '%s' "$last" | jq -r '.reason // empty')" ] \
  && ok "…and carries the stated reason" || bad "the forced row carries no reason"

# --- 4. the row is scoreable, and moves no other class's rate --------------
#
# R49's whole argument is that rows which were never decisions inflate every
# published rate. An intervention IS a decision in a human's place, so it
# belongs in the corpus — but under its own surface, or it would silently
# change the denominator of whichever class the run happened to be sitting in.
seed_log "$LOG"
b_conv="$(bash "$SHADOW" --stats --log "$LOG" 2>&1 | grep 'convergence:')"
run --repo "$WT" --run "$RUNB" --class convergence --directive "descope AC3"
a_conv="$(bash "$SHADOW" --stats --log "$LOG" 2>&1 | grep 'convergence:')"
[ "$b_conv" = "$a_conv" ] \
  && ok "an intervention moved no other class's published rate (R49)" \
  || bad "convergence's rate changed: '$b_conv' -> '$a_conv'"
bash "$SHADOW" --stats --log "$LOG" 2>&1 | grep -q 'intervention:' \
  && ok "…and appears under its own surface" || bad "the intervention row is invisible in --stats"

# THE STATE THE RUN WAS IN IS RECORDED, and it is not the licence class. A
# labeller is asked "would you have interrupted a run in THIS state", and the
# state is the half priest does not choose — recording only the class it spent
# would make the row unlabellable.
last="$(grep '"surface":"intervention"' "$LOG" | tail -1)"
[ "$(printf '%s' "$last" | jq -r '.evidence.classified_surface')" = "live-turn" ] \
  && ok "the row records the state the run was ACTUALLY in, not the licence spent" \
  || bad "classified_surface is wrong: $(printf '%s' "$last" | jq -r '.evidence.classified_surface')"

# Every key must be one the schema lists: additionalProperties is false there and
# nothing executes the schema at write time, so an unlisted key would invalidate
# every new row in silence.
unlisted="$(jq -r --slurpfile s "$SCHEMA" '[keys[] | select(. as $k | ($s[0].properties|keys)|index($k)|not)] | join(",")' <<<"$last")"
[ -z "$unlisted" ] && ok "every key it writes is listed in the schema" \
  || bad "keys the schema does not list: $unlisted"
for v in intervention intervene; do
  grep -q "\"$v\"" "$SCHEMA" && ok "the schema declares '$v'" || bad "the schema does not declare '$v'"
done

# --- 5. --dry-run is genuinely dry -----------------------------------------
seed_log "$LOG"; before="$(digest)"; n0="$(rows)"
run --repo "$WT" --run "$RUNB" --class convergence --directive "descope AC3" --dry-run
[ "$rc" -eq 0 ] && ok "--dry-run exits 0" || bad "--dry-run failed: $out"
[ "$(rows)" = "$n0" ] && ok "--dry-run wrote no row" || bad "--dry-run logged a decision"
[ "$before" = "$(digest)" ] && ok "--dry-run touched no run byte" || bad "--dry-run wrote to the run"
case "$out" in *"DRY RUN"*) ok "…and says so unmistakably" ;; *) bad "--dry-run output is not labelled" ;; esac

# --- 5b. --dry-run RENDERS a refusal rather than printing nothing ----------
#
# The path every user takes today, and the one the suite originally missed: with
# no class licensed, a --dry-run that exited at the licence gate would print
# nothing at all, while `skills/priest/SKILL.md` 2f-bis tells the reader to use
# --dry-run to show somebody a proposal. The preview has to survive the refusal
# or the documented workflow does not exist.
seed_log "$LOG"; before="$(digest)"; n0="$(rows)"
run --repo "$WT" --run "$RUNB" --class crash --directive "resume it" --dry-run
[ "$rc" -eq 3 ] \
  && ok "--dry-run on an unlicensed class still exits 3 — the verdict is unchanged" \
  || bad "--dry-run on an unlicensed class exited $rc, so the refusal was lost"
case "$out" in
  *"DRY RUN"*"REFUSED"*) ok "…and says both that it is a preview and that it would be refused" ;;
  *) bad "--dry-run on an unlicensed class printed no preview: $out" ;;
esac
case "$out" in
  *"resume it"*) ok "…and still shows the directive that would have been issued" ;;
  *)             bad "the preview dropped the directive" ;;
esac
case "$out" in
  *--force*) ok "…and names what would let it through" ;;
  *)         bad "the preview does not say how to proceed" ;;
esac
[ "$(rows)" = "$n0" ] && ok "…and wrote no row" || bad "a refused dry run logged"
[ "$before" = "$(digest)" ] && ok "…and touched no run byte" || bad "a refused dry run wrote to the run"

# --- 5c. the class must EXIST, or --force writes fiction into the corpus ---
#
# A typo refuses for the right-looking wrong reason: an unknown class has no
# labelled rows, so the licence reads n=0 and the command declines. Add --force
# and that becomes a WRITTEN row whose evidence.licence_class names a surface
# that does not exist — in the one ledger every published rate is computed over,
# and which nothing downstream can resolve back to a real class.
n0="$(rows)"
run --repo "$WT" --run "$RUNB" --class convergance --directive "x" --force --reason "typo"
[ "$rc" -ne 0 ] && ok "an unknown surface class is refused even with --force" \
                || bad "a misspelled class was accepted (exit $rc)"
[ "$(rows)" = "$n0" ] && ok "…and wrote no row" || bad "a misspelled class polluted the corpus"
case "$out" in
  *convergence*) ok "…and the refusal lists the classes that do exist" ;;
  *)             bad "the refusal does not name the real vocabulary: $out" ;;
esac

# --- 5d. an unreadable ledger refuses WITH a reason ------------------------
#
# jq failing used to leave the verdict empty, and the refusal printed
# "not licensed:" followed by nothing — passed straight through to the operator
# by priest-intervene. Fail closed is right; fail closed and silent is not.
printf 'not json at all\n' > "$LOG"
n0=0
run --repo "$WT" --run "$RUNB" --class convergence --directive "x"
[ "$rc" -eq 3 ] && ok "an unreadable ledger refuses (exit 3)" || bad "unreadable ledger gave exit $rc"
case "$out" in
  *"could not be read as JSON"*) ok "…and says so, rather than refusing with a blank" ;;
  *) bad "the refusal gave no reason: $out" ;;
esac
seed_log "$LOG"

# --- 6. usage floors --------------------------------------------------------
# `--class` has no default ON PURPOSE: it names the licence being spent, and a
# defaulted licence is one nobody chose.
run --repo "$WT" --run "$RUNB" --directive "x"
[ "$rc" -ne 0 ] && ok "--class is required (no default licence)" || bad "--class defaulted"
run --repo "$WT" --run "$RUNB" --class convergence
[ "$rc" -ne 0 ] && ok "--directive is required" || bad "an intervention with no directive was accepted"
run --repo "$WT" --run "no/such/run" --class convergence --directive "x"
[ "$rc" -ne 0 ] && ok "a run with no state is refused, not created" || bad "a missing run was accepted"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
