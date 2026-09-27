#!/usr/bin/env bash
# event-lines.test.sh — the main-thread event line is PRINTED BY A COMMAND, and
# this is the reader that holds it.
#
# THE DEFECT THIS CLOSES. skills/priest/SKILL.md closes the vocabulary of lines
# priest may write and then tells it to "forward the command's bytes, never type
# a count". Those two rules only met in the model's hands: priest read a
# command's output and re-typed the event underneath it. That retyping was the
# one place a wrong count or a tidied title could enter, and prose was the only
# thing standing there — the failure mode this repo's own memory records six
# times over, base rate 0/5.
#
# So the commands print their own events. That is only worth anything if
# something checks they still do, and checks the line against the ARTIFACT rather
# than against a copy of the format string. Group 3 reads a bundle, counts its
# findings with jq, and requires the emitted line to carry that number: a command
# that starts printing a constant fails here even though its output still looks
# right.
#
# WHY REFUSAL ORDER HAS ITS OWN GROUP. Every --stage-done refusal once fired
# AFTER the record was replaced, so a bad argument left the store updated, the
# event line already claiming the stage had finished, and the error printed under
# it — a transcript where one stage both succeeded and failed. Group 4 asserts
# the store is untouched when a refusal happens, which is the half that actually
# rotted; asserting only the exit code would have passed throughout.
#
# Usage: bash tests/event-lines.test.sh

set -uo pipefail

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
BIN="$REPO/bin"
SKILL="$REPO/skills/priest/SKILL.md"

command -v jq  >/dev/null 2>&1 || { echo "SKIP: jq not installed";  exit 77; }
command -v git >/dev/null 2>&1 || { echo "SKIP: git not installed"; exit 77; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
# The protocol as ONE text: SKILL.md plus the references it sends the reader to.
# This file asserts what the protocol says, not which file says it — see
# tests/lib/priest-spec.sh.
. "$REPO/tests/lib/priest-spec.sh"
SKILL="$TMP/priest-spec.md"; priest_spec "$REPO" > "$SKILL"
# Never through the real config or corpus: priest-handoff resolves its corpus
# from the log path, so redirecting the log is what keeps test rows out of the
# store every published rate is computed over.
export PRIEST_CONFIG=/dev/null
export PRIEST_ERROR_LOG="$TMP/errors.jsonl"
export PRIEST_METRICS_LOG="$TMP/metrics.jsonl"

pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

CLONE="$TMP/clone"; mkdir -p "$CLONE"
git -C "$CLONE" init -q
git -C "$CLONE" commit -q --allow-empty -m init

new_dispatch() { "$BIN/priest-dispatch" --open "$1" --repo "$CLONE" --quiet; }

# A bundle with counts nothing in this file hardcodes: the assertions below read
# them back out with jq, so changing these numbers must not require editing a
# test. That is the difference between checking the line and checking the format.
BUNDLE="$TMP/bundle.json"
cat > "$BUNDLE" <<'JSON'
{
  "schema_version": 1,
  "task": "a task",
  "produced_at": "2026-09-14T00:00:00Z",
  "profile": "local",
  "sensitivity": "local-only",
  "sources": [
    {"id":"main-repo","status":"ok"},
    {"id":"b","status":"empty"},
    {"id":"c","status":"ok"}
  ],
  "findings": [
    {"id":"f1","kind":"quoted","text":"x"},
    {"id":"f2","kind":"inferred","text":"y"}
  ],
  "gaps": [{"id":"g1","area":"a","why":"w"}]
}
JSON

echo "=== 1. --stage-start prints the summoning event, and writes nothing ==="

out="$("$BIN/priest-dispatch" --stage-start lurker --detail "sources main-repo — profile local" 2>&1)"
rc=$?
[ "$rc" -eq 0 ] && ok "--stage-start exits 0" || bad "--stage-start exited $rc"
[ "$(printf '%s' "$out" | wc -l | tr -d ' ')" = "0" ] \
  && ok "--stage-start prints exactly one line" \
  || bad "--stage-start printed more than one line: $out"
case "$out" in
  "○ priest · summoning priest-lurker — sources main-repo — profile local. No further line will appear until the outcome.")
      ok "the summoning line is exact, glyph and silence-promise included" ;;
  *)  bad "unexpected summoning line: $out" ;;
esac
# The promise is load-bearing rather than decorative: a stage in a subagent emits
# nothing for minutes, and this sentence is what makes that silence expected.
case "$out" in *"No further line will appear until the outcome."*)
  ok "the summoning line carries the silence promise" ;;
  *) bad "the summoning line dropped the silence promise" ;; esac

for stg in lurker ripper gleaner; do
  l="$("$BIN/priest-dispatch" --stage-start "$stg" 2>&1)"
  case "$l" in
    *"priest · summoning priest-$stg"*) ok "--stage-start $stg names the component in full" ;;
    *) bad "--stage-start $stg emitted: $l" ;;
  esac
done

if "$BIN/priest-dispatch" --stage-start crusher >/dev/null 2>&1; then
  bad "--stage-start accepted 'crusher', which is not a stage priest spawns"
else ok "--stage-start refuses a non-stage"; fi

echo
echo "=== 2. every component has a distinct one-codepoint glyph ==="

# shellcheck source=../lib/priest-lib.sh
. "$REPO/lib/priest-lib.sh"
seen=""
for c in priest lurker ripper gleaner crusher; do
  g="$(priest_glyph "$c")"
  [ -n "$g" ] || { bad "no glyph for $c"; continue; }
  # One codepoint: a glyph that needs a variation selector renders double-width
  # beside a run's own output, which is the reason the set is Geometric Shapes.
  n="$(printf '%s' "$g" | wc -m | tr -d ' ')"
  [ "$n" = "1" ] && ok "glyph for $c is one codepoint" || bad "glyph for $c is $n codepoints"
  case "$seen" in *"$g"*) bad "glyph for $c collides with an earlier component" ;;
                  *) ok "glyph for $c is distinct"; seen="$seen$g" ;; esac
done

echo
echo "=== 3. --stage-done's counts come from the artifact, not from a constant ==="

ID="$(new_dispatch "count check")"
out="$("$BIN/priest-dispatch" --stage-done "$ID" --repo "$CLONE" \
        --stage lurker=ok:"$BUNDLE" --run b1 2>&1)"
rc=$?
[ "$rc" -eq 0 ] && ok "--stage-done exits 0 on a valid stage" || bad "--stage-done exited $rc: $out"

want_f="$(jq '.findings|length' "$BUNDLE")"
want_g="$(jq '.gaps|length'     "$BUNDLE")"
want_s="$(jq '.sources|length'  "$BUNDLE")"
case "$out" in
  *"$want_f findings, $want_g gaps, $want_s sources"*)
      ok "the event line carries the artifact's own counts ($want_f/$want_g/$want_s)" ;;
  *)  bad "the event line does not carry the bundle's counts: $out" ;;
esac
case "$out" in
  "○ priest · lurker ok — bundle.json ("*) ok "the outcome line is glyph-prefixed and names the artifact" ;;
  *) bad "unexpected outcome line: $out" ;;
esac

# THE MUTATION THIS GROUP EXISTS FOR: a second bundle with different counts must
# move the line. A command printing a constant passes every check above and fails
# this one.
B2="$TMP/bundle2.json"
jq '.findings = [.findings[0]] | .gaps = []' "$BUNDLE" > "$B2"
ID2="$(new_dispatch "count check two")"
out2="$("$BIN/priest-dispatch" --stage-done "$ID2" --repo "$CLONE" --stage lurker=ok:"$B2" --run b1 2>&1)"
case "$out2" in
  *"1 findings, 0 gaps, 3 sources"*) ok "a different artifact yields a different line" ;;
  *) bad "the line did not track the artifact: $out2" ;;
esac

echo
echo "=== 3a. no emitted line opens with a glyph and drops the prefix ==="
# The prefix is what lets a reader tell a gate priest is standing at from a
# question the run is asking; a glyph is decoration a font may fail to draw.
# tests/icons.test.sh asserts this over the skill's prose — this is the same
# negative over what the commands actually emit.
for line in "$out" "$out2" "$("$BIN/priest-dispatch" --stage-start ripper 2>&1)"; do
  case "$line" in
    [◇○△□▶]*)
      case "$line" in
        *"priest · "*) ok "glyph-led line keeps the priest · prefix" ;;
        *) bad "glyph-led line with no prefix: $line" ;;
      esac ;;
  esac
done

echo
echo "=== 4. --stage-done refuses BEFORE it writes ==="

refuses_clean() { # <label> <args...>
  local label="$1"; shift
  local id rec before
  id="$(new_dispatch "refusal $label")"
  rec="$("$BIN/priest-dispatch" --path "$id" --repo "$CLONE")/dispatch.json"
  before="$(jq -c '.stages // {}' "$rec")"
  if "$BIN/priest-dispatch" --stage-done "$id" --repo "$CLONE" "$@" >/dev/null 2>&1; then
    bad "$label was accepted"
    return
  fi
  if [ "$(jq -c '.stages // {}' "$rec")" = "$before" ]; then
    ok "$label refuses and leaves the record untouched"
  else
    bad "$label refused AFTER writing the record — the store and the transcript now disagree"
  fi
}
refuses_clean "two --stage flags"  --stage lurker=ok:"$BUNDLE" --stage gleaner=skipped
refuses_clean "an unknown --to"    --stage lurker=ok:"$BUNDLE" --to nowhere
refuses_clean "an unknown --next"  --stage lurker=ok:"$BUNDLE" --next nope
refuses_clean "--to with no artifact to carry" --stage gleaner=skipped --to done

echo
echo "=== 5. --to writes the two marks the transition consists of ==="

# THE SHAPE CHANGED, THE OBLIGATION DID NOT. This used to assert one
# handoff.jsonl row per --stage-done, carrying stage_from and stage_to. The
# handoff corpus is retired; a transition is now recorded as the two INSTANTS it
# consists of — the outgoing stage ended, the incoming one began — in
# metrics.jsonl. What is still being held is that a transition records something
# and records it exactly once.
export PRIEST_METRICS_LOG="$TMP/metrics.jsonl"
rm -f "$TMP/metrics.jsonl"
ID3="$(new_dispatch "transition")"
"$BIN/priest-dispatch" --stage-done "$ID3" --repo "$CLONE" \
  --stage lurker=ok:"$BUNDLE" --to ripper --next decomposition --run b9 >/dev/null 2>&1
if [ -f "$TMP/metrics.jsonl" ]; then
  n="$(wc -l < "$TMP/metrics.jsonl" | tr -d ' ')"
  [ "$n" = "2" ] && ok "two marks per --stage-done (one end, one start)" \
                 || bad "$n marks written, want 2"
  e="$(jq -r 'select(.edge == "end")   | .step' "$TMP/metrics.jsonl")"
  b="$(jq -r 'select(.edge == "start") | .step' "$TMP/metrics.jsonl")"
  [ "$e" = "lurker" ] && [ "$b" = "ripper" ] \
    && ok "--to ripper closes lurker and opens ripper" \
    || bad "wrong transition recorded: end=$e start=$b"
  # THE DISPATCH ID, NOT `--run b9`. This assertion used to want the branch, and
  # wanting the branch is what hid the defect below: the flag is absent at the
  # lurker transition of every real pipeline, because no branch exists yet.
  check_run="$(jq -r '.run_id' "$TMP/metrics.jsonl" | sort -u)"
  [ "$check_run" = "$ID3" ] && ok "both marks key on the dispatch id" \
                            || bad "run_id is '$check_run', want $ID3"
  "$BIN/priest-metrics" --validate "$TMP/metrics.jsonl" >/dev/null 2>&1 \
    && ok "the marks it wrote validate" || bad "the marks it wrote do not validate"
else
  bad "no marks were written"
fi

# THE REGRESSION THIS GROUP EXISTS FOR. Every case above passes `--run`, and that
# is precisely why the store stayed empty in the field: keyed on `--run`, a
# transition with no branch wrote nothing AND said nothing, so six real dispatches
# produced a metrics.jsonl that never existed and a dashboard with nothing on it.
# A skipped mark is silent by design (the measurement must not fail the work), so
# only a test that omits the flag can see it.
rm -f "$TMP/metrics.jsonl"
ID4="$(new_dispatch "no branch yet")"
"$BIN/priest-dispatch" --stage-done "$ID4" --repo "$CLONE" \
  --stage lurker=ok:"$BUNDLE" --to ripper --next decomposition >/dev/null 2>&1
if [ -f "$TMP/metrics.jsonl" ]; then
  n4="$(wc -l < "$TMP/metrics.jsonl" | tr -d ' ')"
  [ "$n4" = "2" ] && ok "a transition with no --run still writes its two marks" \
                  || bad "$n4 marks written with no --run, want 2"
  r4="$(jq -r '.run_id' "$TMP/metrics.jsonl" | sort -u)"
  [ "$r4" = "$ID4" ] && ok "and keys them on the dispatch id" \
                     || bad "run_id is '$r4', want $ID4"
  "$BIN/priest-metrics" --validate "$TMP/metrics.jsonl" >/dev/null 2>&1 \
    && ok "and they validate" || bad "the marks written with no --run do not validate"
else
  bad "a transition with no --run wrote no marks at all — the field defect"
fi

# ONE PIPELINE IS ONE RUN. The branch arrives part-way through a real dispatch —
# null at lurker, a name by the time crusher is dispatched — so a key that
# followed `--run` would split one pipeline across two run_ids and render it as
# two cards. Asserting the count of DISTINCT keys is what holds that; asserting
# each mark's key separately would pass on a store that fragments.
rm -f "$TMP/metrics.jsonl"
ID5="$(new_dispatch "branch arrives late")"
"$BIN/priest-dispatch" --stage-done "$ID5" --repo "$CLONE" \
  --stage lurker=ok:"$BUNDLE" --to ripper --next decomposition >/dev/null 2>&1
"$BIN/priest-dispatch" --stage-done "$ID5" --repo "$CLONE" \
  --stage ripper=ok:"$BUNDLE" --to crusher --run late-branch >/dev/null 2>&1
if [ -f "$TMP/metrics.jsonl" ]; then
  # BOTH HALVES, and the count is why. One distinct key is also what a store that
  # wrote only the second transition looks like, so `keys = 1` alone passes on the
  # very defect this case is here for. Four marks says both transitions landed.
  n5="$(wc -l < "$TMP/metrics.jsonl" | tr -d ' ')"
  [ "$n5" = "4" ] && ok "both transitions of one dispatch write their marks" \
                  || bad "$n5 marks across two transitions, want 4"
  keys="$(jq -r '.run_id' "$TMP/metrics.jsonl" | sort -u)"
  [ "$keys" = "$ID5" ] && ok "a branch arriving mid-pipeline does not split the run" \
                       || bad "run_ids across one dispatch are '$(echo "$keys" | tr '\n' ' ')', want only $ID5"
else
  bad "no marks were written across the two transitions"
fi

# `--to done` is the handover, and closes the outgoing stage without opening one.
rm -f "$TMP/metrics.jsonl"
"$BIN/priest-dispatch" --stage-done "$(new_dispatch "handover")" --repo "$CLONE" \
  --stage gleaner=ok:"$BUNDLE" --to done --run b9 >/dev/null 2>&1
if [ -f "$TMP/metrics.jsonl" ]; then
  h="$(jq -r 'select(.edge == "handover") | .edge' "$TMP/metrics.jsonl")"
  [ "$h" = "handover" ] && ok "--to done writes the handover mark" \
                        || bad "--to done wrote no handover mark"
  o="$(jq -r 'select(.edge == "start") | .step' "$TMP/metrics.jsonl" | wc -l | tr -d ' ')"
  [ "$o" = "0" ] && ok "and opens no further step" || bad "handover opened $o step(s)"
else
  bad "no marks were written for the handover"
fi

# --next is a pure function of the id, so it must name the dispatch's own path.
out3="$("$BIN/priest-dispatch" --stage-done "$(new_dispatch "next path")" --repo "$CLONE" \
         --stage lurker=ok:"$BUNDLE" --next decomposition 2>&1)"
case "$out3" in
  *"next: "*"/decomposition.json") ok "--next prints the following artifact's path" ;;
  *) bad "--next did not print a decomposition path: $out3" ;;
esac

echo
echo "=== 6. a stage with no readable artifact still gets a line ==="
# `invalid` and `skipped` are states an attach must be able to see. A stage whose
# artifact cannot be parsed must still emit its outcome — silence there is
# indistinguishable from a stage that never ran.
ID4="$(new_dispatch "no artifact")"
out4="$("$BIN/priest-dispatch" --stage-done "$ID4" --repo "$CLONE" --stage gleaner=skipped 2>&1)"
case "$out4" in
  "□ priest · gleaner skipped"*) ok "a skipped stage emits its own outcome line" ;;
  *) bad "unexpected line for a skipped stage: $out4" ;;
esac

echo
echo "=== 7. priest-decompose --gate answers the gate in one invocation ==="

DEC="$TMP/dec.json"
cat > "$DEC" <<'JSON'
{
  "design": {"verdict": "not-assessable", "invariant_files": [], "findings": []},
  "schema_version": 1,
  "task": "add rate limiting",
  "produced_at": "2026-08-27T12:00:00Z",
  "sensitivity": "local-only",
  "context_bundle": null,
  "profile": null,
  "assessment": {"verdict": "split-needed", "reason": "two independent subsystems", "merged_max_dr": 6, "signals": []},
  "tasks": [
    {"id":"t1","title":"token bucket","tier":"standard","difficulty":4,"risk":2,"acceptance":["a","b"],"depends_on":[],"serves_value":null,"writes":["src/bucket.js"]},
    {"id":"t2","title":"wire middleware","tier":"standard","difficulty":3,"risk":2,"acceptance":["c","d"],"depends_on":[],"serves_value":null,"writes":["src/mw.js"]}
  ],
  "rejected": [],
  "coverage": {"claim": "complete", "unaddressed": []},
  "fog": []
}
JSON
g="$("$BIN/priest-decompose" --gate "$DEC" 2>&1)"
case "$g" in *"SIZE VERDICT — split-needed"*) ok "--gate prints the size verdict" ;;
             *) bad "--gate printed no size verdict" ;; esac
case "$g" in *"DEPENDENCY-DERIVED ORDER"*) ok "--gate prints the waves in the same output" ;;
             *) bad "--gate printed no waves — the gate still needs two commands" ;; esac
case "$g" in *"wave 1"*) ok "--gate's waves are rendered" ;; *) bad "--gate emitted no wave rows" ;; esac
# It must not become an approval: the split gate has no exception rule.
case "$g" in *"There is no --approve flag, on purpose."*) ok "--gate still refuses to approve" ;;
             *) bad "--gate lost the no-approval statement" ;; esac

echo
echo "=== 8. the skill's call sites ask for these commands ==="
# Bound to the skill for the same reason tests/quiet-commands.test.sh binds its
# flags: a printed event no call site asks for is dead code, and a call site that
# drifts back to hand-typing the line is the defect this whole change removes.
site() { if grep -qF -- "$2" "$SKILL"; then ok "skill call site: $1"
         else bad "skill call site: $1 — no '$2' in SKILL.md"; fi; }
site "stage-start lurker"  'bin/priest-dispatch --stage-start lurker'
site "stage-start ripper"  'bin/priest-dispatch --stage-start ripper'
site "stage-start gleaner" 'bin/priest-dispatch --stage-start gleaner'
site "stage-done"          'bin/priest-dispatch --stage-done <id> --repo <clone>'
site "decompose --gate"    'bin/priest-decompose --gate <decomposition>'

flat="$(tr '\n' ' ' < "$SKILL" | tr -s ' ')"
for phrase in \
  "PRINTED BY A COMMAND, and those you must not retype" \
  "Do not retype it"
do
  case "$flat" in *"$phrase"*) ok "contract states: $phrase" ;;
                  *)           bad "contract no longer states: $phrase" ;; esac
done

# The stage vocabulary the commands accept is lurker|ripper|gleaner. SKILL.md
# spelled it `--stage priest-lurker=…` for three stages, which priest-dispatch
# refuses outright — instructions that only worked because the model silently
# corrected them.
if grep -rq -- "--stage priest-" "$REPO/skills" "$REPO/docs"; then
  bad "a call site still spells a stage as priest-<name>, which --stage refuses"
else
  ok "no call site spells a stage priest-dispatch would refuse"
fi

echo
printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
