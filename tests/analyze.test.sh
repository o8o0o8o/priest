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

command -v jq  >/dev/null 2>&1 || { echo "SKIP: jq not installed";  exit 77; }
command -v git >/dev/null 2>&1 || { echo "SKIP: git not installed"; exit 77; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
CLONE="$TMP/target"
mkdir -p "$CLONE"; git -C "$CLONE" init -q
git -C "$CLONE" config user.email t@t.t; git -C "$CLONE" config user.name t
echo x > "$CLONE/f"; git -C "$CLONE" add f; git -C "$CLONE" commit -qm init

mk() { mkdir -p "$CLONE/.priest/priest-crusher/$1"; printf '%s' "$2" > "$CLONE/.priest/priest-crusher/$1/STATE.json"; }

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

OUT="$("$REPO/bin/priest-analyze" --caveats --repo "$CLONE" --run feat/bare 2>&1)"

has "NOT CHECKED"           "$OUT" "R3: the report has a NOT CHECKED section"
has "null means unmeasured, not zero" "$OUT" "R9: a null token count is named as unmeasured"
has "Duration — unmeasured" "$OUT" "R9: a null duration is excluded, not defaulted"
has "no rounds recorded"    "$(printf '%s' "$OUT" | sed 's/Per-round review data — none recorded/no rounds recorded/')" \
                            "R3: absent per-round data is declared"
has "self-inflicted-fix detection did not run" "$OUT" "R3: absent Gate-B data is declared"
has "DECIDED WITHOUT YOU"   "$OUT" "R4: the section is present"

# --- the two readings the report did not used to carry -----------------------
# EVERY SECTION THIS REPORT PRINTED WAS ABOUT EFFORT OR PROCESS. Nothing said
# whether the work was good, and the one cost line was buried inside the effort
# section and read "not recorded" on half of all finished runs. Both readings are
# durable and neither is in run state, which is why they rendered nowhere: the G7
# verdict is final-review.jsonl, the 2i loop cause is retro.jsonl, and this report
# only ever read the worktree.
has "QUALITY"               "$OUT" "the report has a QUALITY section"
has "final review :"        "$OUT" "quality names the G7 verdict slot"
has "loop cause   :"        "$OUT" "quality names the 2i loop-cause slot"
has "SPEED & COST"          "$OUT" "the report has a SPEED & COST section"
has "duration     :"        "$OUT" "cost names duration"
has "output tokens:"        "$OUT" "cost names output tokens"
# NOT RECORDED IS NOT CLEAN, on both of them. A run nobody reviewed and a run
# reviewed as sound are different facts (R9/R11), and this fixture has neither
# store populated — so both must say so rather than print a blank or a zero.
has "final review : not recorded" "$OUT" "an unreviewed run says so rather than reading clean"
has "loop cause   : not recorded" "$OUT" "a run with no retrospective says so"

# --- R3 is satisfied by the COLLAPSED section, and the flag is the expansion ---
# The rule is "state what was not checked, every time" — not "print eleven bullets
# per run", which is what this had grown into: 29 of the 149 lines a three-run
# report printed, near-identical between runs and read past for exactly that
# reason. The count and the flag are the statement.
OUTQ="$("$REPO/bin/priest-analyze" --repo "$CLONE" --run feat/bare 2>&1)"
has "NOT CHECKED"           "$OUTQ" "R3: the section is present without the flag too"
has "priest-analyze --caveats lists them" "$OUTQ" "R3: the collapsed form names the flag that expands it"
if grep -qF -- "Value delivered" <<<"$OUTQ"; then
  bad "the default report still prints the full caveat list"
else ok "the default report collapses the caveat list"; fi
if [ "$(printf '%s' "$OUTQ" | wc -l)" -lt "$(printf '%s' "$OUT" | wc -l)" ]; then
  ok "the collapsed report is shorter than --caveats"
else bad "--caveats did not expand anything"; fi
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

OUT2="$("$REPO/bin/priest-analyze" --caveats --repo "$CLONE" --run feat/full 2>&1)"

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

OUT3="$("$REPO/bin/priest-analyze" --caveats --repo "$CLONE" --run fix/offcontract 2>&1)"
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

OUT4="$("$REPO/bin/priest-analyze" --caveats --repo "$CLONE" --run fix/roundsnoreopened 2>&1)"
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
OUT7="$("$REPO/bin/priest-analyze" --caveats --repo "$CLONE" --run fix/nosi 2>&1)"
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
OUT9="$("$REPO/bin/priest-analyze" --caveats --repo "$CLONE" --run fix/offcontract-si 2>&1)"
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
OUT8="$("$REPO/bin/priest-analyze" --caveats --repo "$CLONE" --run fix/withsi 2>&1)"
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
OUT5="$("$REPO/bin/priest-analyze" --caveats --repo "$CLONE" --run fix/oneround 2>&1)"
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
OUT6="$("$REPO/bin/priest-analyze" --caveats --repo "$CLONE" --run fix/onebroken 2>&1)"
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

OUT4="$("$REPO/bin/priest-analyze" --caveats --repo "$CLONE" --run fix/mixedshape 2>&1)"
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
OUTACC="$("$REPO/bin/priest-analyze" --caveats --repo "$CLONE" --run feat/full --log "$ACCLOG" 2>&1)"
has "agreement        : 2/2" "$OUTACC" "a judged and an escalated row both score against their verdict"

# ...and an unscorable labelled row is held out rather than counted against.
printf '%s\n' \
  '{"schema":1,"at":"2026-01-01T00:00:00Z","run":"feat/full","state_path":"x","state_sig":"a4","surface":"plan-approval","outcome":"judge","reason":"r","evidence":{},"confidence":null,"verdict":null,"human":"approve","human_reason":null,"plugin_version":"0","plugin_commit":"0","mode":"shadow"}' \
  > "$ACCLOG"
OUTACC2="$("$REPO/bin/priest-analyze" --caveats --repo "$CLONE" --run feat/full --log "$ACCLOG" 2>&1)"
has "held out" "$OUTACC2" "a labelled row with no recommendation is held out, not a disagreement"

# --- suggest-only, per L9 / AP1 ------------------------------------------
has "Nothing was applied" "$OUT2" "the report states it changed nothing"
SUM_BEFORE="$(find "$CLONE" -type f -not -path '*/.git/*' -exec shasum {} \; | sort | shasum)"
"$REPO/bin/priest-analyze" --caveats --repo "$CLONE" >/dev/null 2>&1
SUM_AFTER="$(find "$CLONE" -type f -not -path '*/.git/*' -exec shasum {} \; | sort | shasum)"
if [ "$SUM_AFTER" = "$SUM_BEFORE" ]; then ok "analyze is read-only (clone byte-identical)"
else bad "analyze modified the target clone"; fi


# --- H0: the capture reading -----------------------------------------------
#
# The reading that was descoped once already, and the reason it was descoped is
# the thing these tests hold: the two ledgers describe different populations, and
# a ratio taken across them read above 100% on ordinary runs (docs/RULES.md R46).
#
# One fixture carries every exclusion at once, because the failure mode is a
# denominator quietly absorbing the wrong bucket — and that is only visible when
# all three buckets are present together.
mk "feat/capture" '{
  "branch":"feat/capture","phase":"done","title":"capture fixture","effort":{"tier":"standard"},
  "expected_next_action":null,
  "estimate":{},"actuals":{},"followups":[],"requirements":[],
  "assumptions":[
    {"kind":"dispatcher-plan-approval","note":"judged and approved"},
    {"kind":"dispatcher-push-prompt","note":"policy said push-and-pr"},
    {"kind":"dispatcher-commit-reference","note":"picked the base commit"},
    {"kind":"risk-accepted","note":"not a dispatcher call at all"}],
  "gates":{"code_review":{"passed":true},"gate_b":{"passed":true}}}'

CAPLOG="$TMP/capture.jsonl"
row() { # <run> <surface> <outcome> <mode> <sig> [verdict]
  printf '{"schema":1,"at":"2026-01-01T00:00:00Z","run":"%s","state_path":"x","state_sig":"%s","surface":"%s","outcome":"%s","reason":"r","evidence":{},"confidence":null,"verdict":%s,"human":null,"human_reason":null,"plugin_version":"0","plugin_commit":"0","mode":"%s"}\n' \
    "$1" "$5" "$2" "$3" "${6:-null}" "$4"
}
{
  # matched: the run recorded dispatcher-plan-approval and priest logged it.
  row feat/capture plan-approval judge act c1 '"approve"'
  # logged, never disclosed: no dispatcher-docs-ask entry exists. A G2 miss.
  row feat/capture docs-ask answer act c2
  # handed back — a human decided. The run owes no ledger entry, so this must not
  # land in the disclosure denominator.
  row feat/capture merge-gate escalate act c3 '"reject"'
  # observed only. priest resumed nothing; counting this would report a permanent
  # miss on every run priest never drove, which is 5 of 5 rows on record today.
  row feat/capture crash answer shadow c4
} > "$CAPLOG"

OUTC="$("$REPO/bin/priest-analyze" --caveats --repo "$CLONE" --run feat/capture --log "$CAPLOG" 2>&1)"

has "CAPTURE (H0"          "$OUTC" "H0: the section is present"
# in_vocab = 2 (plan-approval, push-prompt). NOT 3 — the off-vocabulary kind is
# excluded from the denominator rather than counted as a miss.
has "capture    : 1/2"     "$OUTC" "H0: capture counts in-vocabulary entries only"
# decided = 2 (plan-approval, docs-ask). NOT 4 — escalate and shadow are out.
has "disclosure : 1/2"     "$OUTC" "H0: disclosure excludes handed-back and shadow rows"
has "LOST to calibration  : push-prompt x1" "$OUTC" "H0: a decision the run recorded and priest never logged is named"
has "NOT DISCLOSED to you : docs-ask x1"    "$OUTC" "H0: a decision priest logged and the run never disclosed is named"
has "1 shadow row(s)"      "$OUTC" "H0: the shadow exclusion is counted, not silent"
has "1 handed-back row(s)" "$OUTC" "H0: the handed-back exclusion is counted, not silent"
has "OFF-VOCABULARY: dispatcher-commit-reference" "$OUTC" "H0: an off-vocabulary kind is reported with the kind quoted (SKILL.md 2f)"
# The near-miss that matters: `risk-accepted` is an assumption but not a dispatcher
# call, and pulling it into either ledger is the same class of error as pulling in
# the off-vocabulary kinds.
hasnt "risk-accepted x"    "$OUTC" "H0: a non-dispatcher assumption is in neither ledger"

# The defect that caused the original descope: a ratio over mismatched populations
# read ABOVE 100%. No rate this tool prints may.
if grep -oE '\((1[0-9][0-9]|[2-9][0-9][0-9])%\)' <<<"$OUTC" >/dev/null; then
  bad "H0: a rate exceeded 100% — the populations are mismatched again"
else
  ok "H0: no rate exceeds 100%"
fi

# --- H0: multiplicity, counted and never paired ---------------------------
# Two decisions at one surface, one recorded. matched = min(2,1) = 1, and the
# surplus is reported on the side that has it. Pairing them individually would
# need a clock the run does not have.
mk "feat/multi" '{
  "branch":"feat/multi","phase":"done","title":"multiplicity","effort":{"tier":"light"},
  "expected_next_action":null,
  "estimate":{},"actuals":{},"followups":[],"requirements":[],
  "assumptions":[{"kind":"dispatcher-push-prompt","note":"one of the two"}],
  "gates":{"code_review":{"passed":true},"gate_b":{"passed":true}}}'
{ row feat/multi push-prompt policy act m1; row feat/multi push-prompt policy act m2; } > "$CAPLOG"
OUTM="$("$REPO/bin/priest-analyze" --caveats --repo "$CLONE" --run feat/multi --log "$CAPLOG" 2>&1)"
has "capture    : 1/1 (100%)" "$OUTM" "H0: matched is min(logged, recorded), so capture is complete"
has "disclosure : 1/2 (50%)"  "$OUTM" "H0: the surplus lands on the disclosure side"
has "NOT DISCLOSED to you : push-prompt x1" "$OUTM" "H0: the surplus is named per surface, not as a total"

# --- H0: an empty denominator is n/a, never 0% and never 100% -------------
# R9/R11's shape. A run priest never drove has nothing to capture, and both
# wrong answers are worse than the honest one: 0% reads as a logging failure,
# 100% reads as complete coverage.
: > "$CAPLOG"
OUTE="$("$REPO/bin/priest-analyze" --caveats --repo "$CLONE" --run feat/bare --log "$CAPLOG" 2>&1)"
has "capture    : n/a"    "$OUTE" "H0: no dispatcher entry reads n/a"
has "disclosure : n/a"    "$OUTE" "H0: no logged decision reads n/a"
hasnt "capture    : 0/0"  "$OUTE" "H0: an empty denominator is not rendered as a ratio"
if grep -qE 'capture    : (0|100)%' <<<"$OUTE"; then
  bad "H0: an empty denominator rendered as a percentage"
else
  ok "H0: an empty denominator never renders as a percentage"
fi

# --- H0: off-vocabulary only — the other half of the same trap -------------
# Every dispatcher kind outside the enum. The old ratio would have read 0/0 or
# worse; the honest reading is n/a for capture WITH the kinds named, because the
# calls were made and the report is where they belong (SKILL.md 2f).
mk "feat/offvocab" '{
  "branch":"feat/offvocab","phase":"done","title":"off vocabulary only","effort":{"tier":"light"},
  "expected_next_action":null,
  "estimate":{},"actuals":{},"followups":[],"requirements":[],
  "assumptions":[{"kind":"dispatcher-judgment-call-1","note":"observed on a real run"},
                 {"kind":"dispatcher","note":"a bare prefix, which must not vanish"}],
  "gates":{"code_review":{"passed":true},"gate_b":{"passed":true}}}'
: > "$CAPLOG"
OUTO="$("$REPO/bin/priest-analyze" --caveats --repo "$CLONE" --run feat/offvocab --log "$CAPLOG" 2>&1)"
has "capture    : n/a"                  "$OUTO" "H0: off-vocabulary kinds do not create a denominator"
has "dispatcher-judgment-call-1"        "$OUTO" "H0: the real observed off-vocabulary kind is reported"
has "dispatcher,"                       "$OUTO" "H0: a bare 'dispatcher' kind lands in off-vocabulary rather than vanishing"

# --- H0: the vocabulary is read from the schema, not restated -------------
# SKILL.md 2f makes this argument about its own prose and it applies to code with
# more force: a second copy of the enum drifts, and a drifted copy reports a kind
# that IS in the vocabulary as outside it. `terminal` and `unparseable` are the
# two exempt names — they mark a non-decision, the same two priest-shadow --stats
# names for the same reason.
leaked=0
for s in $(jq -r '.properties.surface.enum[]' "$REPO/lib/schema/decisions.schema.json"); do
  case "$s" in terminal|unparseable) continue ;; esac
  if grep -qF -- "\"$s\"" "$REPO/bin/priest-analyze"; then
    bad "H0: the surface '$s' is restated as a literal in priest-analyze"
    leaked=1
  fi
done
[ "$leaked" -eq 0 ] && ok "H0: no decision surface is restated as a literal — the enum is read from the schema"

# --- H0: the reading states its own limits --------------------------------
# A rate printed without them reads as stronger evidence than it is, which is the
# exact failure R3 exists to prevent.
has "never paired"        "$OUTC" "R3: the reading admits it counts rather than pairs"
has "never that it was correct" "$OUTC" "R3: capture is not confused with agreement"

# --- H0 in --json, so a consumer reads the same numbers ------------------
{ row feat/capture plan-approval judge act c1 '"approve"'; row feat/capture docs-ask answer act c2; } > "$CAPLOG"
JOUT="$("$REPO/bin/priest-analyze" --caveats --repo "$CLONE" --run feat/capture --json --log "$CAPLOG" 2>&1)"
if [ "$(printf '%s' "$JOUT" | jq -r '.[0].capture.matched')" = "1" ] \
   && [ "$(printf '%s' "$JOUT" | jq -r '.[0].capture.recorded_in_vocab')" = "2" ] \
   && [ "$(printf '%s' "$JOUT" | jq -r '.[0].capture.logged_decided')" = "2" ]; then
  ok "H0: --json carries the same three counts the text renders"
else
  bad "H0: --json capture counts disagree with the text reading"
fi
if [ "$(printf '%s' "$JOUT" | jq -r '.[0].capture.excluded.off_vocabulary | join(",")')" = "dispatcher-commit-reference" ]; then
  ok "H0: --json names the off-vocabulary kinds"
else
  bad "H0: --json does not carry the off-vocabulary kinds"
fi

# --- H0: run identity is (repo, branch), never branch alone ---------------
# The schema says so in the `repo` field's own description, and bin/priest-send
# already joins on both. Two clones running the same branch name is ordinary — the
# corpus has two rows sharing `fix/cdc-gap-event-handling` — and joining on the
# branch alone counts the other clone's decisions as this run's.
rowrepo() { # <repo> <run> <surface> <outcome> <mode> <sig>
  printf '{"schema":1,"at":"2026-01-01T00:00:00Z","run":"%s","repo":"%s","state_path":"x","state_sig":"%s","surface":"%s","outcome":"%s","reason":"r","evidence":{},"confidence":null,"verdict":null,"human":null,"human_reason":null,"plugin_version":"0","plugin_commit":"0","mode":"%s"}\n' \
    "$2" "$1" "$6" "$3" "$4" "$5"
}
# The clone identity priest-decide would have written for THIS clone, resolved the
# same way: --git-common-dir, then its parent. Computed rather than assumed, so the
# assertion cannot pass by both sides being wrong in the same way.
CID="$(cd "$(git -C "$CLONE" rev-parse --path-format=absolute --git-common-dir)/.." && pwd)"

mk "feat/samename" '{
  "branch":"feat/samename","phase":"done","title":"branch name shared across clones","effort":{"tier":"light"},
  "expected_next_action":null,
  "estimate":{},"actuals":{},"followups":[],"requirements":[],
  "assumptions":[{"kind":"dispatcher-push-prompt","note":"decided here"}],
  "gates":{"code_review":{"passed":true},"gate_b":{"passed":true}}}'
{
  rowrepo "$CID"            feat/samename push-prompt policy act s1
  # Same branch, DIFFERENT clone. Must not be counted here at all.
  rowrepo /elsewhere/clone  feat/samename docs-ask    answer act s2
  # No `repo` at all — not in the schema's required list, so a row that carries
  # none predates the field. Dropping it would delete a real decision, so it is
  # kept: the near-miss that stops the fix from over-correcting.
  row                       feat/samename plan-approval judge act s3 '"approve"'
} > "$CAPLOG"
OUTR="$("$REPO/bin/priest-analyze" --caveats --repo "$CLONE" --run feat/samename --log "$CAPLOG" 2>&1)"
has "capture    : 1/1 (100%)" "$OUTR" "H0: a row from another clone does not inflate matched"
has "disclosure : 1/2 (50%)"  "$OUTR" "H0: only this clone's rows and the repo-less row are in the denominator"
hasnt "docs-ask"              "$OUTR" "H0: the other clone's surface is absent from the whole report — the
#                                     accuracy footer reads the SAME log in the SAME invocation, so a join the
#                                     two blocks disagree on prints one clone's decision in one and not the other"
has "NOT DISCLOSED to you : plan-approval x1" "$OUTR" "H0: a row with no repo is kept, not dropped"

# --- H0: a schema with no surface enum degrades, and never empties the report ---
# `jq -c '.properties.surface.enum'` emits the STRING null at exit 0 on such a
# schema, so a `|| printf '[]'` fallback never fires. Passing that through as
# --argjson killed the per-run filter on `IN($surfaces[])` and report() emitted no
# row at all — an empty report at exit 0, which is the worst failure available.
STUB="$TMP/stub-schema"
# The jq modules ARE copied, even though analyze never classifies: the report
# includes `observations.jq` for its abnormality clauses, and the module guard
# fails the command outright when it is absent. Leaving them out would make this
# fixture exercise the guard instead of the enum degrade it exists to pin.
# (They used to arrive as `cp -R $REPO/adapters`; the adapter layer was collapsed,
# so they are lib/*.jq now and travel with priest-lib.sh.)
mkdir -p "$STUB/bin" "$STUB/lib/schema"
cp "$REPO/bin/priest-analyze" "$STUB/bin/"
cp "$REPO/lib/priest-lib.sh" "$STUB/lib/"
cp "$REPO"/lib/*.jq "$STUB/lib/"
# The vendored plugin is copied too. It used to resolve out of the marketplace
# cache by accident of that probe's name, so the fixture worked without it and
# nobody noticed the dependency; the rename removed the accident. A fixture that
# resolves its plugin from outside itself is testing the machine, not the code.
mkdir -p "$STUB/plugins/priest-crusher/hooks"
# THE ENUMERATOR IS COPIED FROM bin/, NOT FROM THE PLUGIN, and the `2>/dev/null` it
# used to carry is gone with it. That copy named the plugin's resume-list hook,
# which moved to bin/priest-run-list — and the suppressed stderr meant the copy
# would have failed silently, leaving the stub without an enumerator and every
# assertion downstream degrading with no visible cause. A fixture that cannot build
# itself should say so.
cp "$REPO/bin/priest-run-list" "$STUB/bin/"
[ -d "$REPO/plugins/priest-crusher/hooks/lib" ] && cp -R "$REPO/plugins/priest-crusher/hooks/lib" "$STUB/plugins/priest-crusher/hooks/"
printf '%s' '{"properties":{"surface":{}}}' > "$STUB/lib/schema/decisions.schema.json"
[ -f "$REPO/VERSION" ] && cp "$REPO/VERSION" "$STUB/VERSION"
OUTS="$("$STUB/bin/priest-analyze" --caveats --repo "$CLONE" --run feat/capture --log "$CAPLOG" 2>&1)"
has "cannot read the surface enum" "$OUTS" "H0: an unreadable enum is announced, not swallowed"
has "CAPTURE (H0"                  "$OUTS" "H0: the report still renders — the run does not vanish"
has "capture    : n/a"             "$OUTS" "H0: with no vocabulary every kind is off-vocabulary, so capture is n/a"
hasnt "Cannot iterate over null"   "$OUTS" "H0: the filter does not die on a null enum"


# R3 again, on the capture reading's own method: a NOT CHECKED line that
# misdescribes the join is worse than no line, because it reads as a disclosed
# limit. The join gained `repo` and the prose has to say so.
has "joined on (repo, run, surface)" "$OUTC" "R3: NOT CHECKED names the actual join key"
has "Which clone a repo-less decision row came from" "$OUTC" "R3: the one surviving imprecision is disclosed, not left implicit"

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
gout() { "$GTMP/bin/priest-analyze" --caveats --repo "$CLONE" --json 2>&1; }

rc_is() { if [ "$1" = "$2" ]; then ok "$3 ($1)"; else bad "$3 — want rc $2, got $1"; fi; }

out="$(gout)"; rc=$?
rc_is "$rc" "0" "guard: an intact adapter reports normally"

mv "$GTMP/lib/observations.jq" "$GTMP/observations.jq.bak"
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
grep -v '^def gb_broken:' "$GTMP/observations.jq.bak" > "$GTMP/lib/observations.jq"
out="$(gout)"; rc=$?
rc_is "$rc" "1" "guard: a module missing a def this report calls fails it"
case "$out" in
  *"missing a definition"*) ok "guard: and names a missing definition" ;;
  *) bad "guard: a missing def was not reported by the guard — got: ${out:-<nothing at all>}" ;;
esac

# --- the acting caps ------------------------------------------------------
#
# `answer` is the only outcome where priest ACTS rather than asks, and the two
# caps are the entire bound on it. They were prose in skills/priest/SKILL.md 2c
# and docs/FLOW.md Step 7 with no counter, no store and no test behind them, so a
# resumed session started counting from zero and nothing noticed. These
# assertions are the "something other than prose" that was missing.
CAPTMP="$TMP/caps"; mkdir -p "$CAPTMP"
mk "fix/caps" '{
  "branch":"fix/caps","phase":"done","title":"cap fixture","effort":{"tier":"light"},
  "expected_next_action":null,
  "estimate":{"tokens_output":null,"duration_min":null},
  "actuals":{"tokens_output":null,"duration_min":null},
  "assumptions":[],"followups":[],"requirements":[],
  "gates":{"code_review":{"passed":true},"gate_b":{"passed":true}}}'

# The row's `repo` must be the clone id the reader RESOLVES, not the path this
# script happens to hold. priest-analyze derives it by cd'ing to the git common
# dir's parent, which canonicalises symlinks — and on macOS `mktemp -d` hands
# back /var/... while the resolved form is /private/var/... So a fixture written
# with the raw $CLONE names a different clone, every row is filtered out by the
# clone predicate, and the assertions fail while the code is correct. Cost an
# hour once; canonicalise here.
CLONE_ID="$(cd "$CLONE" && pwd -P)"
caprow() { printf '{"schema":1,"at":"2026-01-0%sT00:00:00Z","repo":"%s","run":"fix/caps","state_sig":"cs%s","surface":"%s","outcome":"%s","mode":"act","verdict":"approve","snapshot":null,"human":null}\n' "$1" "$CLONE_ID" "$1" "$2" "$3"; }

capout() {  # $1 = how many crash rows, answered
  # Split, not one `local`: bash expands every word of a `local` before binding
  # any of them, so `local n="$1" log="…$n…"` reads the OUTER n — unset here, so
  # `set -u` kills the function and every assertion below it fails as "missing".
  local n="$1"
  local i=1
  local log="$CAPTMP/log-$n.jsonl"
  : > "$log"
  while [ "$i" -le "$n" ]; do caprow "$i" crash answer >> "$log"; i=$((i+1)); done
  PRIEST_LOG="$log" "$REPO/bin/priest-analyze" --caveats --repo "$CLONE" --run fix/caps 2>&1
}

OUT="$(capout 0)"
has "ACTING CAPS"        "$OUT" "caps: the section is present on a run that spent none"
has "crash : 0/2"        "$OUT" "caps: a surface at zero PRINTS — 'answered none' and 'never asked' are different states"
has "loop-budget-ack : 0/1" "$OUT" "caps: every capped surface is listed, not only the ones that fired"

OUT="$(capout 2)"
has "crash : 2/2"        "$OUT" "caps: a run exactly at its cap reads as at its cap"
hasnt "EXCEEDED"         "$OUT" "caps: at the cap is NOT a breach"

OUT="$(capout 3)"
has "crash : 3/2"        "$OUT" "caps: a run past its cap shows the real count, not a clamped one"
has "EXCEEDED"           "$OUT" "caps: and a breach is MARKED, not merely printed for a reader to notice"

# Only `answer` spends a cap: an escalated crash asked a human.
printf '%s' "$(caprow 1 crash escalate)" > "$CAPTMP/esc.jsonl"
OUT="$(PRIEST_LOG="$CAPTMP/esc.jsonl" "$REPO/bin/priest-analyze" --caveats --repo "$CLONE" --run fix/caps 2>&1)"
has "crash : 0/2" "$OUT" "caps: an ESCALATED crash spends no cap — it asked rather than decided"

# --- the caps are declared ONCE, and the prose agrees with the declaration ---
#
# The drift this prevents: the reading and the two documents each holding their
# own copy of the same number, which is how "at most twice" becomes three
# different claims. The declaration in lib/ is the authority; both prose sites
# are checked against it.
CAP_CRASH="$(bash -c '. "'"$REPO"'/lib/priest-lib.sh"; priest_surface_cap crash')"
CAP_LB="$(bash -c '. "'"$REPO"'/lib/priest-lib.sh"; priest_surface_cap loop-budget-ack')"
[ "$CAP_CRASH" = "2" ] && ok "caps: crash resolves from the single declaration ($CAP_CRASH)" \
                       || bad "caps: crash cap is '$CAP_CRASH', expected 2"
[ "$CAP_LB" = "1" ] && ok "caps: loop-budget-ack resolves from the single declaration ($CAP_LB)" \
                    || bad "caps: loop-budget-ack cap is '$CAP_LB', expected 1"

# The prose. Spelled with markdown emphasis in one file and CAPITALS in the
# other, which is exactly why a literal grep for "at most twice" returned nothing
# in both and was mistaken for "the caps are unimplemented". Match the number
# near the surface name instead, case-insensitively, and self-check the
# extraction before trusting the comparison.
for f in "$REPO/skills/priest/SKILL.md" "$REPO/docs/FLOW.md"; do
  ctx="$(grep -io 'crash.\{0,60\}' "$f" | grep -i 'resume' | head -1)"
  if [ -z "$ctx" ]; then
    bad "caps: found no crash-resume sentence in $(basename "$f") — the extraction stopped matching, so the comparison below would be vacuous"
  elif grep -qiE "(twice|[^0-9]${CAP_CRASH}[^0-9])" <<<"$ctx"; then
    ok "caps: $(basename "$f") states the crash cap consistently with lib/ ($CAP_CRASH)"
  else
    bad "caps: $(basename "$f") states a crash cap that disagrees with lib/'s $CAP_CRASH — got: $ctx"
  fi
done

# === a MALFORMED counter must not delete the run (R9, lib/observations.jq) ===
# One run in the frozen corpus writes `gates.code_review.rounds` as a NUMBER where
# the schema says array — lib/observations.jq records it. `// []` only catches
# null, so that number reached the iterator, jq aborted mid-report, and `--json`
# returned `[]`: the malformed counter deleted the whole RUN rather than itself.
# A report that silently drops the runs least like the others is the one
# measurement nobody can notice is missing.
mk "feat/numcount" '{
  "branch":"feat/numcount","phase":"done","title":"rounds as a number",
  "expected_next_action":null,
  "gates":{"code_review":{"rounds":6,"deferred":7}},
  "iteration":{"fix":1,"review":2},"followups":[]
}'
out="$("$REPO/bin/priest-analyze" --caveats --repo "$CLONE" --run feat/numcount --json 2>/dev/null)"
if [ "$(printf '%s' "$out" | jq -r 'length' 2>/dev/null)" = "1" ]; then
  ok "a run whose rounds is a number is still reported, not dropped"
else
  bad "the malformed run was dropped from --json"
fi
if [ "$(printf '%s' "$out" | jq -r '.[0].review_rounds | type' 2>/dev/null)" = "array" ]; then
  ok "...and its unreadable counter degrades to an empty array rather than aborting jq"
else
  bad "review_rounds is not an array for the malformed run"
fi
# `deferred` is asserted separately: it carried the identical unguarded idiom and
# could be fixed one at a time.
if [ "$(printf '%s' "$out" | jq -r '.[0].deferred | type' 2>/dev/null)" = "array" ]; then
  ok "...and so does deferred, which carried the identical unguarded iteration"
else
  bad "deferred is not an array for the malformed run"
fi

# === ABSENT is not ZERO (R9) ==============================================
# lib/progress.jq argues this at length for these very fields, and names the trap:
# `(... | length) // 0` collapses ABSENT into EMPTY. A counter nobody wrote down is
# not a counter that read zero, and the reader cannot tell a guess from a reading.
mk "feat/nocounters" '{
  "branch":"feat/nocounters","phase":"done","title":"no counters at all",
  "expected_next_action":null,
  "gates":{"code_review":{"rounds":[],"deferred":[]}}
}'
j="$("$REPO/bin/priest-analyze" --caveats --repo "$CLONE" --run feat/nocounters --json 2>/dev/null)"
if [ "$(printf '%s' "$j" | jq -r '.[0].loops.fix' 2>/dev/null)" = "null" ] && \
   [ "$(printf '%s' "$j" | jq -r '.[0].loops.review' 2>/dev/null)" = "null" ]; then
  ok "absent loop counters stay null out to the caller, never 0"
else
  bad "an absent loop counter was rendered as a number"
fi
if [ "$(printf '%s' "$j" | jq -r '.[0].followups' 2>/dev/null)" = "null" ]; then
  ok "an absent followups list is null, not a length of 0"
else
  bad "an absent followups list rendered as a number"
fi
txt="$("$REPO/bin/priest-analyze" --caveats --repo "$CLONE" --run feat/nocounters 2>/dev/null)"
has "loops        : fix not recorded, review not recorded" "$txt" "...and the renderer says 'not recorded' in words rather than printing a zero"
has "follow-ups   : not recorded" "$txt" "...and says it for an absent follow-up list too"

# === UNREADABLE is not EMPTY, for deferred too ==============================
# `_arr` makes an unreadable list render as an empty one, so a count of 0 can
# mean "there were none" or "it could not be read". The file already carries a
# separate field for exactly this on the Gate-B passes; deferred had none, and
# reported a malformed value as `0` with nothing saying so.
mk "feat/maldef" '{
  "branch":"feat/maldef","phase":"done","expected_next_action":null,
  "gates":{"code_review":{"rounds":[],"deferred":7}}
}'
d="$("$REPO/bin/priest-analyze" --caveats --repo "$CLONE" --run feat/maldef 2>/dev/null)"
has "deferred     : not readable" "$d" "an unreadable deferred says so rather than reporting a count of 0"

# === a malformed rounds gets ONE coherent line, not two contradictory ones ===
# It used to answer as both "none recorded" and "0 of 0 round(s) carry no numeric
# reopened" — the second counting a list that was never a list. Nobody recorded
# nothing here; somebody recorded something unreadable, which is a different
# report and the only one of the three states that was missing.
mk "feat/malrounds" '{
  "branch":"feat/malrounds","phase":"done","expected_next_action":null,
  "gates":{"code_review":{"rounds":6,"deferred":[]}}
}'
rraw="$("$REPO/bin/priest-analyze" --caveats --repo "$CLONE" --run feat/malrounds 2>/dev/null)"
r="$(printf '%s' "$rraw" | grep -c 'Per-round review data')"
if [ "$r" = "1" ]; then
  ok "a malformed rounds produces exactly one Per-round line, not two"
else
  bad "a malformed rounds produced $r Per-round lines"
fi
pr="$("$REPO/bin/priest-analyze" --caveats --repo "$CLONE" --run feat/malrounds 2>/dev/null)"
has "present but not a list (number)" "$pr" "...and that line names what was actually found rather than counting 0 of 0"
# The count assertion above cannot see this: it matches only lines carrying
# "Per-round review data", and the contradiction it exists to prevent reappeared
# in a DIFFERENT section, where the renderer read a length and said "none
# recorded" for a counter that was present and unreadable.
hasnt "review rounds: none recorded" "$pr" "...and WHERE EFFORT WENT does not call an unreadable counter none recorded"
has "review rounds: not readable" "$pr" "...and names it unreadable there too"

# === a malformed followups is unreadable, not absent =======================
mk "feat/malfollow" '{
  "branch":"feat/malfollow","phase":"done","expected_next_action":null,
  "followups":3,"gates":{"code_review":{"rounds":[],"deferred":[]}}
}'
mf="$("$REPO/bin/priest-analyze" --caveats --repo "$CLONE" --run feat/malfollow 2>/dev/null)"
has   "follow-ups   : not readable" "$mf" "an unreadable followups says so rather than 'not recorded'"
hasnt "follow-ups   : not recorded" "$mf" "...because it WAS recorded, just unreadably"

# --- the owed reading must agree with the classifier ------------------------
#
# lib/classify.jq decides whether a run is BLOCKED; this command decides what a
# report tells a human is OUTSTANDING. When the two disagree, one of them is
# saying the opposite of the other about the same run — and this is the one the
# human reads. Both cases below were measured disagreements.
#
# Each assertion runs the classifier on the SAME fixture and requires the two to
# match, rather than pinning priest-analyze against a hand-written expectation.
# A test that only pinned this command would go green again the moment the
# classifier moved, which is the drift it exists to catch.
CLASSIFY="$REPO/lib/classify.jq"
surface_of() {
  printf '%s' "$1" | jq -r --argjson cap 4 --argjson age_sec 5 --argjson stale_sec 600 \
    -f "$CLASSIFY" 2>/dev/null | jq -r '.surface' 2>/dev/null
}

# A merge gate carrying reason and disclaimer and NO `required` key. The gate
# demonstrably exists; the classifier fails closed on `required != false` and
# escalates. This command tested `required == true` and reported "nothing
# outstanding" — the opposite answer, to the person the gate is for.
MERGE_NOREQ='{"phase":"handover","approved":true,"expected_next_action":"user-approval","base":"HEAD",
  "gates":{"merge":{"reason":"needs a human","disclaimer":"irreversible"}}}'
mk fix/mergenoreq "$MERGE_NOREQ"
OUT="$("$REPO/bin/priest-analyze" --caveats --repo "$CLONE" --run fix/mergenoreq 2>&1)"
[ "$(surface_of "$MERGE_NOREQ")" = "merge-gate" ] \
  && ok "the classifier calls a required-less merge gate a merge-gate" \
  || bad "fixture drift: the classifier no longer escalates this shape ($(surface_of "$MERGE_NOREQ"))"
case "$OUT" in
  *"merge gate unacked"*) ok "…and priest-analyze reports it outstanding, agreeing" ;;
  *"nothing outstanding"*) bad "priest-analyze says nothing outstanding where the classifier escalates" ;;
  *) bad "priest-analyze said neither: $(printf '%s' "$OUT" | sed -n '3,6p' | tr '\n' ' ')" ;;
esac

# THE CONTROL, and it is the one the classifier's own comment warns about: an
# ALREADY-MERGED run carries passed:true and no `required`, and must not be
# reported as owing a gate. Fixing the fail-open by escalating this shape would
# turn every finished run into a permanent stop.
MERGED='{"phase":"done","approved":true,"expected_next_action":null,"base":"HEAD",
  "gates":{"merge":{"passed":true,"at":"2026-01-01T00:00:00Z","evidence":"merged clean"}}}'
mk fix/alreadymerged "$MERGED"
OUT="$("$REPO/bin/priest-analyze" --caveats --repo "$CLONE" --run fix/alreadymerged 2>&1)"
case "$OUT" in
  *"merge gate unacked"*) bad "an already-merged run is reported as owing its gate" ;;
  *) ok "an already-merged run owes no gate" ;;
esac

# An INCONCLUSIVE AC belonging to a DROPPED requirement. A descoped requirement
# is no longer a criterion of this run, so classify.jq subtracts the ACs it
# covers before counting; this command did not, and reported an unresolved AC on
# a run the classifier read as having nothing to decide.
DROPPED_ONLY='{"phase":"implement","approved":true,"expected_next_action":"auto-continue","base":"HEAD",
  "requirements":[{"id":"R1","status":"dropped","covered_by_acs":[1]}],
  "history":[{"phase":"gate-a-ac","ac":1,"result":"inconclusive"}]}'
mk fix/droppedac "$DROPPED_ONLY"
OUT="$("$REPO/bin/priest-analyze" --caveats --repo "$CLONE" --run fix/droppedac 2>&1)"
[ "$(surface_of "$DROPPED_ONLY")" != "inconclusive-ac" ] \
  && ok "the classifier does not stop on a descoped inconclusive AC" \
  || bad "fixture drift: the classifier now stops on this shape"
case "$OUT" in
  *"unresolved INCONCLUSIVE AC"*) bad "a descoped inconclusive AC is still counted as unresolved" ;;
  *) ok "…and priest-analyze does not count it either" ;;
esac
# …while the descope itself is still reported. It is a different fact, and
# dropping both would trade one silence for another.
case "$OUT" in
  *"requirement(s) descoped"*) ok "…and the descope is still reported on its own line" ;;
  *) bad "the descope stopped being reported at all" ;;
esac

# THE CONTROL for the exclusion: one descoped AC beside one LIVE one. Excluding
# everything would pass every check above and hide a real unresolved AC.
MIXED_AC='{"phase":"implement","approved":true,"expected_next_action":"auto-continue","base":"HEAD",
  "requirements":[{"id":"R1","status":"dropped","covered_by_acs":[1]},
                  {"id":"R2","status":"pending","covered_by_acs":[2]}],
  "history":[{"phase":"gate-a-ac","ac":1,"result":"inconclusive"},
             {"phase":"gate-a-ac","ac":2,"result":"inconclusive"}]}'
mk fix/mixedac "$MIXED_AC"
OUT="$("$REPO/bin/priest-analyze" --caveats --repo "$CLONE" --run fix/mixedac 2>&1)"
[ "$(surface_of "$MIXED_AC")" = "inconclusive-ac" ] \
  && ok "the classifier still stops when a LIVE inconclusive AC remains" \
  || bad "fixture drift: the classifier no longer stops on a live inconclusive AC"
case "$OUT" in
  *"unresolved INCONCLUSIVE AC"*) ok "…and priest-analyze still reports it, agreeing" ;;
  *) bad "a live inconclusive AC was excluded along with the descoped one" ;;
esac

# A re-verified AC is not outstanding either — group_by(.ac) | last is what makes
# the append-only history readable, and it must survive the exclusion.
REVERIFIED='{"phase":"implement","approved":true,"expected_next_action":"auto-continue","base":"HEAD",
  "requirements":[{"id":"R1","status":"pending","covered_by_acs":[1]}],
  "history":[{"phase":"gate-a-ac","ac":1,"result":"inconclusive"},
             {"phase":"gate-a-ac","ac":1,"result":"pass"}]}'
mk fix/reverified "$REVERIFIED"
OUT="$("$REPO/bin/priest-analyze" --caveats --repo "$CLONE" --run fix/reverified 2>&1)"
case "$OUT" in
  *"unresolved INCONCLUSIVE AC"*) bad "a re-verified AC is still reported as inconclusive" ;;
  *) ok "a re-verified AC is not outstanding" ;;
esac


# THE THIRD HARD STOP, with the same fixture-and-control shape the other two
# got. Without these the term can be neutered — `if false and (…)` — and the
# suite stays green: the drift test pins that the field NAMES are present, never
# that the report says anything.
CLARIFY_OPEN='{"phase":"implement","approved":true,"expected_next_action":"user-approval","base":"HEAD",
  "clarify_forward_pending":{"pending":true,"questions":["which database?"]}}'
mk fix/clarifyopen "$CLARIFY_OPEN"
OUT="$("$REPO/bin/priest-analyze" --caveats --repo "$CLONE" --run fix/clarifyopen 2>&1)"
[ "$(surface_of "$CLARIFY_OPEN")" = "clarify-forwarded" ] \
  && ok "the classifier stops on a pending clarify bucket" \
  || bad "fixture drift: the classifier no longer stops on this shape"
case "$OUT" in
  *"clarify Asked bucket not answered"*) ok "…and priest-analyze reports it outstanding, agreeing" ;;
  *) bad "a pending clarify bucket is not reported: $(printf '%s' "$OUT" | sed -n '3,6p' | tr '\n' ' ')" ;;
esac

# THE CONTROL: an EMPTY bucket is not an open one. Reporting every state that
# carries the key would pass the check above and make the line meaningless.
CLARIFY_EMPTY='{"phase":"implement","approved":true,"expected_next_action":"user-approval","base":"HEAD",
  "clarify_forward_pending":{"questions":[]}}'
mk fix/clarifyempty "$CLARIFY_EMPTY"
OUT="$("$REPO/bin/priest-analyze" --caveats --repo "$CLONE" --run fix/clarifyempty 2>&1)"
case "$OUT" in
  *"clarify Asked bucket not answered"*) bad "an empty clarify bucket is reported as outstanding" ;;
  *) ok "an empty clarify bucket owes nothing" ;;
esac

# A NON-ARRAY `questions` is where the two readings nearly diverged: classify.jq
# uses `// []`, so `length` on a string is non-zero and the bucket reads OPEN.
# `_arr` would collapse it to [] and read closed — house style losing to the copy
# it has to match, and failing OPEN on a stop that survives autonomous mode.
CLARIFY_STRQ='{"phase":"implement","approved":true,"expected_next_action":"user-approval","base":"HEAD",
  "clarify_forward_pending":{"questions":"one question"}}'
mk fix/clarifystrq "$CLARIFY_STRQ"
OUT="$("$REPO/bin/priest-analyze" --caveats --repo "$CLONE" --run fix/clarifystrq 2>&1)"
[ "$(surface_of "$CLARIFY_STRQ")" = "clarify-forwarded" ] \
  && ok "the classifier reads a non-array questions as an open bucket" \
  || bad "fixture drift: the classifier no longer reads this shape as open"
case "$OUT" in
  *"clarify Asked bucket not answered"*) ok "…and priest-analyze agrees, operator for operator" ;;
  *) bad "a non-array questions reads closed here and open in the classifier" ;;
esac

# And a SCALAR container must not delete the run — the same failure as a
# malformed covered_by_acs, on an index rather than an iteration.
CLARIFY_SCALAR='{"phase":"implement","approved":true,"expected_next_action":"user-approval","base":"HEAD",
  "clarify_forward_pending":"pending"}'
mk fix/clarifyscalar "$CLARIFY_SCALAR"
OUT="$("$REPO/bin/priest-analyze" --caveats --repo "$CLONE" --run fix/clarifyscalar 2>&1)"
case "$OUT" in
  *"jq: error"*) bad "a scalar clarify container aborted the report" ;;
  *"clarify Asked bucket not answered"*) ok "an unreadable clarify container reports outstanding, not silence" ;;
  *) bad "an unreadable clarify container was rendered as nothing owed" ;;
esac

# A MALFORMED CONTAINER MUST NOT DELETE THE RUN. `// []` catches only null, so a
# `covered_by_acs` holding a number reached the iterator and aborted jq
# mid-report — the run then vanished from the text AND from --json, which is the
# failure this file already documents for `rounds`: a malformed field deleting
# the run rather than the field. A run that vanishes reads exactly like a run
# that was never there.
BADCOV='{"phase":"implement","approved":true,"expected_next_action":"auto-continue","base":"HEAD",
  "requirements":[{"id":"R1","status":"dropped","covered_by_acs":3}],
  "history":[{"phase":"gate-a-ac","ac":1,"result":"inconclusive"}]}'
mk fix/badcovered "$BADCOV"
OUT="$("$REPO/bin/priest-analyze" --caveats --repo "$CLONE" --run fix/badcovered 2>&1)"
case "$OUT" in
  *"jq: error"*) bad "a malformed covered_by_acs aborted the report: $(printf '%s' "$OUT" | grep -m1 'jq: error')" ;;
  *OUTCOME*)     ok "a malformed covered_by_acs still renders the run" ;;
  *)             bad "the run vanished from the report entirely" ;;
esac
# …and from --json too, which is the half a human never sees fail.
# Counted rather than selected: these fixtures carry no branch field, so every
# row's `run` reads "unknown" and a selector on it matches nothing whether the
# run is present or not — a check that passes for the wrong reason either way.
# The number of rows against the number of state files is the claim that holds.
STATES="$(find "$CLONE/.priest/priest-crusher" -name STATE.json 2>/dev/null | wc -l | tr -d ' ')"
ROWS="$("$REPO/bin/priest-analyze" --caveats --repo "$CLONE" --json 2>/dev/null | jq 'length' 2>/dev/null)"
if [ -n "$ROWS" ] && [ "$ROWS" = "$STATES" ]; then
  ok "…and --json still carries every run ($ROWS of $STATES)"
else
  bad "--json dropped a run: $ROWS rows for $STATES state files"
fi

# --- the second copy, bound to its original ---------------------------------
#
# The predicates above are a SECOND COPY of lib/classify.jq's `merge_gate_open`,
# `clarify_open` and `dropped_acs`. Copying is the right call and the repo has
# already measured why: classify.jq ends in a top-level expression, so it is a jq
# PROGRAM and not an includable module — `lib/void-floor.jq` carries the same
# note over the same problem. What that precedent also carries, and what the
# first version of this change did not, is a test that makes drift mechanical.
#
# The four behavioural assertions above run the real classifier on four fixtures.
# That catches a disagreement on those four shapes and nothing else: add a fifth
# term to `merge_gate_open` in classify.jq and every one of them still passes.
# This compares the TERMS, so a term added on one side and not the other is a
# failure rather than a shape nobody thought to fixture.
#
# Self-checked first, the way void-floor.test.sh insists: an extraction that
# stops matching compares two empty strings and reports agreement, which is the
# vacuous-pass shape this suite exists to avoid.
# WHITESPACE COLLAPSED FIRST, and the comparand left open. The first version
# matched only `[!=]= (true|false)` on a single line, so a fifth term comparing
# against null — `and (.gates.merge.waived == null)` — was invisible while the
# predicates genuinely differed, and wrapping an existing term across two lines
# failed a reformat that changed nothing. Under- and over-sensitive at once.
terms_of() { tr -d ' \n' | grep -oE '\.gates\.merge\.[a-z_]+[!=]=[A-Za-z0-9_"]+|\(\.gates\.merge\|type\)=="object"' | sort -u; }
CLS_MERGE="$(sed -n '/^def merge_gate_open:/,/;$/p' "$REPO/lib/classify.jq" | terms_of)"
ANA_MERGE="$(sed -n '/^        owed: \[/,/merge gate unacked/p' "$REPO/bin/priest-analyze" | terms_of)"
if [ -z "$CLS_MERGE" ]; then
  bad "drift self-check: no merge-gate terms extracted from classify.jq — this comparison would be vacuous"
elif [ -z "$ANA_MERGE" ]; then
  bad "drift self-check: no merge-gate terms extracted from priest-analyze — this comparison would be vacuous"
else
  ok "drift self-check: both merge-gate extractions are non-empty ($(printf '%s' "$CLS_MERGE" | wc -l | tr -d ' ')+1 terms)"
  if [ "$CLS_MERGE" = "$ANA_MERGE" ]; then
    ok "the merge-gate predicate matches classify.jq term for term"
  else
    bad "drift: the merge-gate predicates differ"
    diff <(printf '%s\n' "$CLS_MERGE") <(printf '%s\n' "$ANA_MERGE") | sed 's/^/       /'
  fi
fi

# The clarify bucket, the same way. Its two terms are the whole predicate.
CLS_CLARIFY="$(sed -n '/^def clarify_open:/,/;$/p' "$REPO/lib/classify.jq" \
               | grep -oE 'clarify_forward_pending\.[a-z_]+' | sort -u)"
ANA_CLARIFY="$(sed -n '/^        owed: \[/,/clarify Asked bucket not answered/p' "$REPO/bin/priest-analyze" \
               | grep -oE 'clarify_forward_pending\.[a-z_]+' | sort -u)"
if [ -z "$CLS_CLARIFY" ] || [ -z "$ANA_CLARIFY" ]; then
  bad "drift self-check: a clarify extraction came back empty — the comparison would be vacuous"
elif [ "$CLS_CLARIFY" = "$ANA_CLARIFY" ]; then
  ok "the clarify predicate reads the same fields as classify.jq"
else
  bad "drift: the clarify predicates read different fields"
  diff <(printf '%s\n' "$CLS_CLARIFY") <(printf '%s\n' "$ANA_CLARIFY") | sed 's/^/       /'
fi

# REVISIT TRIGGER, borrowed from lib/void-floor.jq's own header: two copies plus
# an equality test is defensible; three is not. If a third consumer of these
# predicates appears, extract a module rather than adding another copy.
THIRD="$(grep -rln 'merge gate unacked' "$REPO/bin" 2>/dev/null | wc -l | tr -d ' ')"
[ "$THIRD" = "1" ] \
  && ok "only one consumer copies the merge-gate predicate — the two-copy budget holds" \
  || bad "a third copy of the merge-gate predicate appeared ($THIRD in bin/) — extract a module instead"


printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
