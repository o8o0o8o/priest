#!/usr/bin/env bash
# analyze.test.sh — the mechanically checkable reporting rules.
#
# docs/RULES.md names R3, R4, R5 and R9 as enforced here rather than by review. A
# rule with no check is a preference, and preferences erode — these four are the
# ones a grep can actually hold.
#
#   R3  state what was NOT checked, every time
#   R4  the "decided without you" section is never omitted
#   R5  no composite score
#   R9  null means not-measured, never zero
#
# Usage: bash tests/analyze.test.sh

set -uo pipefail

# `printf ... | grep -q` is a SIGPIPE race under `set -o pipefail`, and it made
# this suite intermittently red on a PASSING assertion. grep -q exits the moment
# it matches; printf then dies of SIGPIPE (141); pipefail promotes that to the
# pipeline's status, so a found string reports "missing". Observed roughly one
# run in five once SKILL.md grew past ~500 lines. Herestrings have no pipeline
# and no second process to race with.
HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
pass=0; fail=0

ok()   { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad()  { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }
has()  { if grep -qF -- "$1" <<<"$2"; then ok "$3"; else bad "$3 — missing: $1"; fi; }
hasnt(){ if grep -qF -- "$1" <<<"$2"; then bad "$3 — present: $1"; else ok "$3"; fi; }

command -v jq  >/dev/null 2>&1 || { echo "SKIP: jq not installed";  exit 0; }
command -v git >/dev/null 2>&1 || { echo "SKIP: git not installed"; exit 0; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
CLONE="$TMP/target"
mkdir -p "$CLONE"; git -C "$CLONE" init -q
git -C "$CLONE" config user.email t@t.t; git -C "$CLONE" config user.name t
echo x > "$CLONE/f"; git -C "$CLONE" add f; git -C "$CLONE" commit -qm init

mk() { mkdir -p "$CLONE/.auto-task/$1"; printf '%s' "$2" > "$CLONE/.auto-task/$1/STATE.json"; }

# --- a run with NOTHING measured: the R9 / R3 case ------------------------
# Every metric null, no rounds, no passes, no assumptions. The report must say so
# rather than print zeros or omit the sections.
mk "feat/bare" '{
  "branch":"feat/bare","phase":"done","title":"bare run","effort":{"tier":"light"},
  "expected_next_action":null,
  "estimate":{"tokens_output":null,"duration_min":null},
  "actuals":{"tokens_output":null,"duration_min":null},
  "assumptions":[],"followups":[],"requirements":[],
  "gates":{"code_review":{"passed":true},"gate_b":{"passed":true}}}'

OUT="$("$REPO/bin/priest-analyze" --repo "$CLONE" --run feat/bare 2>&1)"

has "NOT CHECKED"           "$OUT" "R3: the report has a NOT CHECKED section"
has "null means unmeasured, not zero" "$OUT" "R9: a null token count is named as unmeasured"
has "Duration — unmeasured" "$OUT" "R9: a null duration is excluded, not defaulted"
has "no rounds recorded"    "$(printf '%s' "$OUT" | sed 's/Per-round review data — none recorded/no rounds recorded/')" \
                            "R3: absent per-round data is declared"
has "self-inflicted-fix detection did not run" "$OUT" "R3: absent Gate-B data is declared"
has "DECIDED WITHOUT YOU"   "$OUT" "R4: the section is present"
has "none — every call at a gate was made by a human" "$OUT" "R4: it prints none rather than vanishing"

# R3's structural limits must appear on EVERY run, not only sparse ones.
has "Whether the code is correct"  "$OUT" "R3: names that it does not read the diff"
has "Value delivered"              "$OUT" "R3/R10: names that value is not measurable"
has "one run"                      "$OUT" "R3/R12: names that one run is a hypothesis"

# R5 — no composite score anywhere.
for word in "score:" "Score:" "/100" "grade" "rating"; do
  hasnt "$word" "$OUT" "R5: no composite score ($word)"
done

# R9 again, structurally: no metric may render as a bare 0 when it was null.
if grep -qE '(tokens|duration)[^:]*: *0( |$)' <<<"$OUT"; then
  bad "R9: a null metric rendered as 0"
else
  ok "R9: no null metric rendered as 0"
fi

# --- a run WITH data: the sections must still all be present -------------
mk "feat/full" '{
  "branch":"feat/full","phase":"done","title":"full run","effort":{"tier":"standard"},
  "expected_next_action":null,
  "estimate":{"tokens_output":40000,"duration_min":30},
  "actuals":{"tokens_output":null,"tokens_breakdown":{"output":500000},"duration_min":200},
  "assumptions":[{"kind":"dispatcher-plan-approval","note":"approved by judge subagent"},
                 {"kind":"risk-accepted","note":"migration path untested"}],
  "followups":[{"source":"code-review","note":"x"}],
  "requirements":[{"id":"R1","covered_by_acs":[1],"status":"dropped"}],
  "gates":{"code_review":{"passed":true,"rounds":[{"n":1,"reopened":2},{"n":2,"reopened":2}],
           "deferred":[{"label":"required","location":"a:1"},{"label":"required","location":"b:2"},
                       {"label":"required","location":"c:3"}]},
           "gate_b":{"passed":true,"passes":[{"n":1,"reopened":1,"self_inflicted":true},
                                             {"n":2,"reopened":1,"self_inflicted":true}]},
           "merge":{"required":true,"acked":false}}}'

OUT2="$("$REPO/bin/priest-analyze" --repo "$CLONE" --run feat/full 2>&1)"

has "NOT CHECKED"                        "$OUT2" "R3: present on a data-rich run too"
has "dispatcher-plan-approval"           "$OUT2" "R4: a dispatcher decision is surfaced"
has "approved by judge subagent"         "$OUT2" "R4: with its note, not just its kind"
has "merge gate unacked"                 "$OUT2" "outstanding work is named"
has "requirement(s) descoped"            "$OUT2" "a descope is surfaced, not silent"
has "SELF-INFLICTED"                     "$OUT2" "D2 fires and is visible"
has "3x its own duration estimate"       "$OUT2" "D6 fires with both numbers (R2)"

# --- an off-contract gate_b.passes[] shape must not read as data ----------
# The real defect, from a real run: the plugin wrote
# `{scope, result, findings{blocker,required,followup}}` where CONTRACT §226
# names `{n, scope, blockers, required, followups, reopened, self_inflicted, …}`.
# priest-analyze mapped the missing fields to null and printed
# `gate B : #null reopened=null; …` — data-shaped output from an unreadable row.
# Worse, the "none recorded" line never fired, because three entries existed. So
# the report claimed to have checked something it could not read.
mk "fix/offcontract" '{
  "branch":"fix/offcontract","phase":"done","title":"off-contract passes","effort":{"tier":"standard"},
  "expected_next_action":null,
  "estimate":{},"actuals":{},"assumptions":[],"followups":[],"requirements":[],
  "gates":{"code_review":{"passed":true},
           "gate_b":{"passed":true,"passes":[
             {"scope":"main","result":"reopened","findings":{"blocker":1,"required":1,"followup":1}},
             {"scope":"main","result":"findings","findings":{"blocker":1,"required":2,"followup":0}},
             {"scope":"main","result":"findings","findings":{"blocker":0,"required":1,"followup":2}}]}}}'

OUT3="$("$REPO/bin/priest-analyze" --repo "$CLONE" --run fix/offcontract 2>&1)"
hasnt "#null"        "$OUT3" "an unreadable pass is not rendered as a null-filled record"
hasnt "reopened=null" "$OUT3" "and not as a null counter"
has "do not carry the fields" "$OUT3" "the report says the entries were unreadable"
has "CONTRACT" "$OUT3" "and cites the contract they failed"
has "3 of 3"   "$OUT3" "and counts them, so partial drift is visible too"
# R3's actual claim: what was not checked has to be stated. An unreadable row is
# the case where that is easiest to get wrong, because something WAS there.
case "$OUT3" in
  *"NOT CHECKED"*"do not carry the fields"*) ok "the admission lands in NOT CHECKED, not in the body" ;;
  *) bad "the unreadable-entry note is not under NOT CHECKED" ;;
esac
# And the detector must not claim to have run.
hasnt "SELF-INFLICTED" "$OUT3" "self-inflicted detection does not fire on unreadable rows"

# --- the SAME split, for the Phase-4 round family -------------------------
# The Gate-B family got its readable/unreadable pair after a real off-contract
# shape. The rounds family had no such split, so `[ rounds[] | .reopened ]` on
# entries that never recorded one compared null against null — jq total-orders
# types, so `null >= null` is true — and the convergence clause fired on a run
# whose input was never written. Filtering to numbers fixes the false positive;
# without a matching NOT CHECKED line it would replace it with silence, which
# R11 forbids just as squarely. Both halves are asserted here.
mk "fix/roundsnoreopened" '{
  "branch":"fix/roundsnoreopened","phase":"done","title":"rounds with no reopened","effort":{"tier":"standard"},
  "expected_next_action":null,
  "estimate":{},"actuals":{},"assumptions":[],"followups":[],"requirements":[],
  "gates":{"code_review":{"passed":true,"rounds":[{"n":1},{"n":2},{"n":3}]}}}'

OUT4="$("$REPO/bin/priest-analyze" --repo "$CLONE" --run fix/roundsnoreopened 2>&1)"
hasnt "Reopened count did not decrease" "$OUT4" \
  "the convergence clause does not fire on rounds that recorded no reopened"
has "carry no numeric" "$OUT4" \
  "and the report says the family was present but unreadable"
has "3 of 3" "$OUT4" \
  "and counts them, so partial drift is visible here too"
hasnt "none recorded, so convergence" "$OUT4" \
  "present-but-unreadable is not reported as never-recorded"
case "$OUT4" in
  *"NOT CHECKED"*"carry no numeric"*) ok "the rounds admission lands in NOT CHECKED too" ;;
  *) bad "the unreadable-rounds note is not under NOT CHECKED" ;;
esac

# --- the self-inflicted detector's own readability -------------------------
# A readability predicate must test the field its clause READS. `gb_readable`
# tests `n` and `reopened` — the right question for the panel above, the wrong
# one for the clause, which reads `self_inflicted`. Passes carrying the contract
# shape without that field counted as readable, so the detector was blind and
# nothing said so. This is the shape the plugin writes on real runs.
mk "fix/nosi" '{
  "branch":"fix/nosi","phase":"done","title":"passes with no self_inflicted","effort":{"tier":"standard"},
  "expected_next_action":null,
  "estimate":{},"actuals":{},"assumptions":[],"followups":[],"requirements":[],
  "gates":{"code_review":{"passed":true},
           "gate_b":{"passed":true,"passes":[
             {"n":1,"reopened":0,"scope":"main"},{"n":2,"reopened":0,"scope":"main"}]}}}'
OUT7="$("$REPO/bin/priest-analyze" --repo "$CLONE" --run fix/nosi 2>&1)"
has "carry no \`self_inflicted\`" "$OUT7" \
  "a pass without self_inflicted is reported as uncountable by that detector"
has "2 of 2" "$OUT7" \
  "and counted, so the reader sees how blind the detector was"
has "ran on 0 of them" "$OUT7" \
  "and told how many it did read"
hasnt "none recorded, so self-inflicted" "$OUT7" \
  "present-but-uncountable is not reported as never-recorded"

# THE SHAPE THAT TELLS THE TWO PREDICATES APART. Off-contract (no `n`, no
# `reopened`) but carrying `self_inflicted` — the shape tests/classify.test.sh
# records a live run as having written. It is the only shape where "readable for
# the table" and "readable for the detector" disagree, so it is the only one that
# can pin either. Two things must both hold: the detector READS these entries
# (it needs only the field it consumes), and the table's exclusion line must not
# claim the detector was blind when it was not.
mk "fix/offcontract-si" '{
  "branch":"fix/offcontract-si","phase":"done","title":"off-contract passes that carry self_inflicted","effort":{"tier":"standard"},
  "expected_next_action":null,
  "estimate":{},"actuals":{},"assumptions":[],"followups":[],"requirements":[],
  "gates":{"code_review":{"passed":true},
           "gate_b":{"passed":true,"passes":[
             {"scope":"main","self_inflicted":true,"findings":{"blocker":1},"resolution":"fixed"},
             {"scope":"main","self_inflicted":true,"findings":{"blocker":1},"resolution":"fixed"}]}}}'
OUT9="$("$REPO/bin/priest-analyze" --repo "$CLONE" --run fix/offcontract-si 2>&1)"
has "the fixes became the defect source" "$OUT9" \
  "the detector reads an off-contract pass that carries the field it consumes"
has "do not carry the fields" "$OUT9" \
  "and the table still reports them as excluded from itself"
hasnt "Self-inflicted-fix detection is incomplete" "$OUT9" \
  "but does not claim the detector was blind when it just fired"
hasnt "carry no \`self_inflicted\`" "$OUT9" \
  "nor is the detector's own line raised for entries that carry the field"

# The complement: the field present means the detector really ran, so no line.
mk "fix/withsi" '{
  "branch":"fix/withsi","phase":"done","title":"passes with self_inflicted","effort":{"tier":"standard"},
  "expected_next_action":null,
  "estimate":{},"actuals":{},"assumptions":[],"followups":[],"requirements":[],
  "gates":{"code_review":{"passed":true},
           "gate_b":{"passed":true,"passes":[
             {"n":1,"reopened":0,"self_inflicted":false},{"n":2,"reopened":0,"self_inflicted":false}]}}}'
OUT8="$("$REPO/bin/priest-analyze" --repo "$CLONE" --run fix/withsi 2>&1)"
hasnt "carry no \`self_inflicted\`" "$OUT8" \
  "passes that carry the field are not reported as uncountable"

# --- the threshold itself, in both directions -----------------------------
# `cr_unreadable` first asked "fewer than two readable values", which is a
# different question from "is anything unreadable" and could only describe one of
# them. These two fixtures are the ones that tell the thresholds apart, and
# neither existed when the wrong one shipped.

# (a) OVER-REPORTING. One round, perfectly well-formed. The old threshold tripped
#     on it and alleged a drifted contract about a run whose only entry was
#     readable — in the section whose whole job is honesty about what was NOT
#     measured. The base printed nothing here, so this is also a regression test.
mk "fix/oneround" '{
  "branch":"fix/oneround","phase":"done","title":"a single well-formed round","effort":{"tier":"standard"},
  "expected_next_action":null,
  "estimate":{},"actuals":{},"assumptions":[],"followups":[],"requirements":[],
  "gates":{"code_review":{"passed":true,"rounds":[{"n":1,"reopened":2}]}}}'
OUT5="$("$REPO/bin/priest-analyze" --repo "$CLONE" --run fix/oneround 2>&1)"
hasnt "carry no numeric" "$OUT5" \
  "one well-formed round is not reported as unreadable"
hasnt "contract may have drifted" "$OUT5" \
  "and no drift is alleged about a run whose every entry is readable"
hasnt "none recorded, so convergence" "$OUT5" \
  "nor is a recorded round reported as never recorded"

# (b) UNDER-REPORTING, and the more serious half. Three rounds, one off-contract.
#     The old threshold saw two readable values, said nothing, and let the clause
#     compare round 3 against round 1 ACROSS the gap — if the missing round held
#     a lower count, the true answer is "increased" and the clause should have
#     fired. Silence plus flags_raised 0 is exactly the false quiet the split
#     exists to prevent.
mk "fix/onebroken" '{
  "branch":"fix/onebroken","phase":"done","title":"one off-contract round of three","effort":{"tier":"standard"},
  "expected_next_action":null,
  "estimate":{},"actuals":{},"assumptions":[],"followups":[],"requirements":[],
  "gates":{"code_review":{"passed":true,"rounds":[{"n":1,"reopened":3},{"n":2},{"n":3,"reopened":1}]}}}'
OUT6="$("$REPO/bin/priest-analyze" --repo "$CLONE" --run fix/onebroken 2>&1)"
has "carry no numeric" "$OUT6" \
  "one off-contract round among readable ones is still reported"
has "1 of 3" "$OUT6" \
  "and counted exactly, so a partial drift is visible"

# --- a MIXED array: some readable, some not -------------------------------
# The dangerous middle. Two valid self_inflicted entries plus one broken one must
# still fire the detector on what is readable AND still admit the gap.
mk "fix/mixedshape" '{
  "branch":"fix/mixedshape","phase":"done","title":"mixed shapes","effort":{"tier":"standard"},
  "expected_next_action":null,
  "estimate":{},"actuals":{},"assumptions":[],"followups":[],"requirements":[],
  "gates":{"code_review":{"passed":true},
           "gate_b":{"passed":true,"passes":[
             {"n":1,"reopened":1,"self_inflicted":true},
             {"n":2,"reopened":1,"self_inflicted":true},
             {"scope":"main","result":"findings","findings":{"blocker":0}}]}}}'

OUT4="$("$REPO/bin/priest-analyze" --repo "$CLONE" --run fix/mixedshape 2>&1)"
has "SELF-INFLICTED"          "$OUT4" "the detector still fires on the readable entries"
has "1 of 3"                  "$OUT4" "and the unreadable one is still counted"
hasnt "#null"                 "$OUT4" "the broken entry is dropped, not rendered"

has "Suggests the task was too broad"    "$OUT2" "D2's observation names a cause"
hasnt "Value delivered — measurable"     "$OUT2" "R10: value is never claimed as measured"

# R21: the token figure lives at actuals.tokens_breakdown.output. The fixture above
# sets tokens_output to null exactly as a real run does, so a reader that regressed
# to the wrong path would report "not recorded" and fail here.
has "output tokens: 500000 vs 40000 estimated" "$OUT2" "R21: reads the real token path, not tokens_output"
hasnt "Output tokens — not recorded"           "$OUT2" "R21: does not call a measured figure unrecorded"
has "3x its own output-token estimate"         "$OUT2" "D6 fires on tokens, not only duration"

# R2 — the cost observation must carry its comparand, not a bare figure.
if grep -qE '200min vs 30min' <<<"$OUT2"; then
  ok "R2: cost finding carries its comparand"
else
  bad "R2: cost finding lacks a comparand"
fi

# R1 — dispute-ability: the report must name the fields it read, not just verdicts.
has "reopened"     "$OUT2" "R1: raw per-round figures are shown"
has "deferred"     "$OUT2" "R1: deferred count is shown"

# --- the accuracy footer scores against the recommendation, not the route ---
# This line read `.human == .outcome`, which scored a judged plan the human
# APPROVED as a disagreement — `judge` names the route, never the call. It is
# the third consumer of $PRIEST_REC_JQ, and the one that had drifted; without
# this assertion the three can silently disagree again.
ACCLOG="$TMP/acc.jsonl"
printf '%s\n' \
  '{"schema":1,"at":"2026-01-01T00:00:00Z","run":"feat/full","state_path":"x","state_sig":"a1","surface":"plan-approval","outcome":"judge","reason":"r","evidence":{},"confidence":null,"verdict":"approve","human":"approve","human_reason":null,"plugin_version":"0","plugin_commit":"0","mode":"act"}' \
  '{"schema":1,"at":"2026-01-01T00:00:00Z","run":"feat/full","state_path":"x","state_sig":"a2","surface":"merge-gate","outcome":"escalate","cause":"constitutional","reason":"r","evidence":{},"confidence":null,"verdict":"reject","human":"reject","human_reason":null,"plugin_version":"0","plugin_commit":"0","mode":"act"}' \
  '{"schema":1,"at":"2026-01-01T00:00:00Z","run":"feat/full","state_path":"x","state_sig":"a3","surface":"crash","outcome":"answer","reason":"r","evidence":{},"confidence":null,"verdict":null,"human":null,"human_reason":null,"plugin_version":"0","plugin_commit":"0","mode":"shadow"}' \
  > "$ACCLOG"
OUTACC="$("$REPO/bin/priest-analyze" --repo "$CLONE" --run feat/full --log "$ACCLOG" 2>&1)"
has "agreement        : 2/2" "$OUTACC" "a judged and an escalated row both score against their verdict"

# ...and an unscorable labelled row is held out rather than counted against.
printf '%s\n' \
  '{"schema":1,"at":"2026-01-01T00:00:00Z","run":"feat/full","state_path":"x","state_sig":"a4","surface":"plan-approval","outcome":"judge","reason":"r","evidence":{},"confidence":null,"verdict":null,"human":"approve","human_reason":null,"plugin_version":"0","plugin_commit":"0","mode":"shadow"}' \
  > "$ACCLOG"
OUTACC2="$("$REPO/bin/priest-analyze" --repo "$CLONE" --run feat/full --log "$ACCLOG" 2>&1)"
has "held out" "$OUTACC2" "a labelled row with no recommendation is held out, not a disagreement"

# --- suggest-only, per L9 / AP1 ------------------------------------------
has "Nothing was applied" "$OUT2" "the report states it changed nothing"
SUM_BEFORE="$(find "$CLONE" -type f -not -path '*/.git/*' -exec shasum {} \; | sort | shasum)"
"$REPO/bin/priest-analyze" --repo "$CLONE" >/dev/null 2>&1
SUM_AFTER="$(find "$CLONE" -type f -not -path '*/.git/*' -exec shasum {} \; | sort | shasum)"
if [ "$SUM_AFTER" = "$SUM_BEFORE" ]; then ok "analyze is read-only (clone byte-identical)"
else bad "analyze modified the target clone"; fi

# --- the adapter-module guard --------------------------------------------
#
# THIS COMMAND HAS THE WORSE FAILURE MODE OF THE TWO that include the module.
# Unguarded, an absent or partial `observations.jq` left priest-analyze exiting
# ZERO with an empty report — for a clone holding thirteen real runs. A crash is
# recoverable; a confident report of nothing is what someone acts on. So the
# guard is pinned here as well as in tests/send.test.sh, against a COPY of the
# tree so the real one is never broken.
GTMP="$TMP/guard"
mkdir -p "$GTMP"
cp -R "$REPO/bin" "$REPO/lib" "$REPO/adapters" "$GTMP/" 2>/dev/null
gout() { "$GTMP/bin/priest-analyze" --repo "$CLONE" --json 2>&1; }

rc_is() { if [ "$1" = "$2" ]; then ok "$3 ($1)"; else bad "$3 — want rc $2, got $1"; fi; }

out="$(gout)"; rc=$?
rc_is "$rc" "0" "guard: an intact adapter reports normally"

mv "$GTMP/adapters/auto-task/observations.jq" "$GTMP/observations.jq.bak"
out="$(gout)"; rc=$?
rc_is "$rc" "1" "guard: a missing module fails the report"
case "$out" in
  *"observations.jq is missing"*) ok "guard: and names the file" ;;
  *) bad "guard: the failure did not name the missing module — got: ${out:-<nothing at all>}" ;;
esac
# The specific regression: exit 0 with an empty report is NOT an acceptable
# answer here, whatever else changes.
case "$out" in
  "[]"|"[]"*) bad "guard: still reports an empty list instead of failing" ;;
  *) ok "guard: and does not report an empty run list as though it were the answer" ;;
esac

# A module that LOADS but is missing a def this report calls.
#
# `gb_broken` is the right def to remove, and the choice is the whole test.
# It is a complete one-liner, so the module still parses — a mutant that fails to
# parse would be caught by the load check and would prove nothing about the name
# list. And `gb_broken` is referenced ONLY by priest-analyze: neither
# `observations` nor `flags_raised` calls it, so priest-send's probe passes this
# same module. That makes this the one mutant only priest-analyze's own required
# names can catch — which is exactly the thing being pinned. Verified by
# mutation: delete the name list at bin/priest-analyze and this line fails.
grep -v '^def gb_broken:' "$GTMP/observations.jq.bak" > "$GTMP/adapters/auto-task/observations.jq"
out="$(gout)"; rc=$?
rc_is "$rc" "1" "guard: a module missing a def this report calls fails it"
case "$out" in
  *"missing a definition"*) ok "guard: and names a missing definition" ;;
  *) bad "guard: a missing def was not reported by the guard — got: ${out:-<nothing at all>}" ;;
esac

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
