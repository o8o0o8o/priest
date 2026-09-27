#!/usr/bin/env bash
# classify.test.sh — fixture tests for lib/classify.jq.
#
# The classifier is a pure function of one STATE.json, so it is testable without
# a plugin, a worktree, or a run. Every always-escalate class, every park class,
# and BOTH directions of the CONTRACT §3.1 discriminator are covered — the last
# of these is the point of the suite, because misclassifying an Asked-bucket stop
# as plan approval violates a non-negotiable rather than merely costing a round.
#
# Usage: bash tests/classify.test.sh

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
CLASSIFY="$HERE/../lib/classify.jq"
REPO_ROOT="$(cd "$HERE/.." && pwd)"
pass=0; fail=0

# assert <name> <expected-surface> <expected-outcome> <state-json> [cap] [age_sec] [stale_sec]
# age_sec defaults to a value well past the stale window, so every test that is
# not ABOUT liveness sees the same auto-continue behaviour as before.
assert() {
  local name="$1" want_s="$2" want_o="$3" state="$4" cap="${5:-4}" age="${6:-9999}" stale="${7:-600}"
  local got got_s got_o
  got="$(printf '%s' "$state" | jq --argjson cap "$cap" --argjson age_sec "$age" \
           --argjson stale_sec "$stale" -f "$CLASSIFY" 2>&1)" || {
    printf 'FAIL %s\n  classifier errored: %s\n' "$name" "$got"; fail=$((fail+1)); return
  }
  got_s="$(printf '%s' "$got" | jq -r '.surface')"
  got_o="$(printf '%s' "$got" | jq -r '.outcome')"
  if [ "$got_s" = "$want_s" ] && [ "$got_o" = "$want_o" ]; then
    printf 'ok   %s (%s/%s)\n' "$name" "$got_s" "$got_o"; pass=$((pass+1))
  else
    printf 'FAIL %s\n  want %s/%s\n  got  %s/%s\n' "$name" "$want_s" "$want_o" "$got_s" "$got_o"
    fail=$((fail+1))
  fi
}

# --- building blocks -------------------------------------------------------
# A fully assembled plan: all three CONTRACT §3.1 markers present.
ASSEMBLED='"requirements":[{"id":"R1","text":"x","covered_by_acs":[1],"status":"pending"}],
"history":[{"phase":"define-requirements","count":1,"all_covered":true},
           {"phase":"define-disclaimer","result":"not-required"}]'

echo "== terminal & interrupt vector =="
assert "phase done is not a decision" terminal none \
  '{"phase":"done","expected_next_action":null}'
assert "auto-continue gone quiet means the turn crashed" crash answer \
  '{"phase":"review","expected_next_action":"auto-continue","approved":true}' 4 9999 600

# The false positive found on the first live poll: a healthy run polled mid-turn
# looks identical to a crash on the field alone. Without the age gate, EVERY such
# poll logs a spurious crash into the corpus.
assert "auto-continue written seconds ago is a live turn, not a crash" live-turn none \
  '{"phase":"review","expected_next_action":"auto-continue","approved":true}' 4 5 600
assert "just under the stale window is still live" live-turn none \
  '{"phase":"review","expected_next_action":"auto-continue","approved":true}' 4 599 600
assert "exactly at the stale window is a crash" crash answer \
  '{"phase":"review","expected_next_action":"auto-continue","approved":true}' 4 600 600
assert "unknown age refuses to guess either way" unclassified escalate \
  '{"phase":"review","expected_next_action":"auto-continue","approved":true}' 4 -1 600
assert "a custom stale window is honoured" crash answer \
  '{"phase":"review","expected_next_action":"auto-continue","approved":true}' 4 61 60

# --- awaiting-agent (plugin 0.31.0's fifth expected_next_action value) -------
# Before this class existed the value fell through to the unknown-vector branch and
# escalated. That failed CLOSED, so nothing unsafe happened -- but it paged a human
# for a run waiting on a subagent report, which needs no human at all. The MATCHING
# fixture proves the class exists; the NEAR-MISSES below are the ones that matter.
assert "a fresh awaiting-agent wait is not a surface" awaiting-agent none \
  '{"phase":"gate-a","expected_next_action":"awaiting-agent","approved":true}' 4 5 600
assert "just under the stale window is still an in-flight report" awaiting-agent none \
  '{"phase":"gate-a","expected_next_action":"awaiting-agent","approved":true}' 4 599 600
# The wait is capped at a few turn-ends, so an overdue report means nothing re-spawned
# it and the session idled. Same operational condition as a crash, different cause.
assert "an overdue awaiting-agent wait is a crash" crash answer \
  '{"phase":"gate-a","expected_next_action":"awaiting-agent","approved":true}' 4 600 600
assert "awaiting-agent with unknown age refuses to guess" unclassified escalate \
  '{"phase":"gate-a","expected_next_action":"awaiting-agent","approved":true}' 4 -1 600
# NEAR-MISSES. Only the exact value is the new class; anything that merely looks like
# it must still fail closed to escalate, or the class becomes a hole rather than a
# classification. A regression here is silent -- it reads as "priest got quieter".
assert "near-miss: awaiting-external is NOT awaiting-agent" unclassified escalate \
  '{"phase":"gate-a","expected_next_action":"awaiting-external","approved":true}' 4 5 600
assert "near-miss: bare awaiting is NOT awaiting-agent" unclassified escalate \
  '{"phase":"gate-a","expected_next_action":"awaiting","approved":true}' 4 5 600
assert "near-miss: awaiting-agents (plural) is NOT awaiting-agent" unclassified escalate \
  '{"phase":"gate-a","expected_next_action":"awaiting-agents","approved":true}' 4 5 600
assert "near-miss: a trailing space is NOT awaiting-agent" unclassified escalate \
  '{"phase":"gate-a","expected_next_action":"awaiting-agent ","approved":true}' 4 5 600
# And the fresh wait must NOT inherit auto-continue's liveness semantics: a quiet
# auto-continue run died (the hook would have blocked the stop), a quiet
# awaiting-agent run is idle BY DESIGN (the hook permits that yield). Same age,
# opposite meaning -- pinned so a future refactor cannot merge the two branches.
assert "control: same age, auto-continue is a live turn not an awaiting-agent" live-turn none \
  '{"phase":"gate-a","expected_next_action":"auto-continue","approved":true}' 4 5 600
# Liveness governs only auto-continue. A genuine human gate is a surface however
# recently the file was touched — a run waiting on a person is not "in flight".
assert "a fresh write does not suppress a real gate" merge-gate escalate \
  '{"phase":"handover","approved":true,"expected_next_action":"user-approval",
    "gates":{"merge":{"required":true,"acked":false}}}' 4 1 600
assert "push prompt routes to policy" push-prompt policy \
  '{"phase":"handover","expected_next_action":"user-push-prompt","approved":true}'
assert "unknown interrupt vector fails closed" unclassified escalate \
  '{"phase":"review","expected_next_action":"something-new","approved":true}'

echo
echo "== hard stops (never auto-answered) =="
assert "forwarded clarify pause" clarify-forwarded escalate \
  '{"phase":"define","approved":false,"expected_next_action":"user-approval",
    "clarify_forward_pending":{"pending":true,"kind":"clarify",
      "questions":[{"id":"q1","text":"which auth path?"}]}}'
assert "forwarded approach fold" clarify-forwarded escalate \
  '{"phase":"define","approved":false,"expected_next_action":"user-approval",
    "clarify_forward_pending":{"pending":true,"kind":"approach","questions":[]}}'
assert "merge gate outranks everything" merge-gate escalate \
  '{"phase":"handover","approved":true,"expected_next_action":"user-approval",
    "gates":{"merge":{"required":true,"acked":false}}}'
assert "acked merge gate is not a surface" unclassified escalate \
  '{"phase":"handover","approved":true,"expected_next_action":"user-approval",
    "gates":{"merge":{"required":true,"acked":true}}}'

# --- the hard stops, with the discriminating field ABSENT rather than false ---
#
# ABSENT IS THE CASE NONE OF THE FIXTURES ABOVE COVERED, and it is the one that
# fails open. `.gates.merge.required == true` and `.clarify_forward_pending.pending
# == true` are both false for null AND for absent, so every fixture that set the
# field to `false` passed while the shape that omits it entirely fell through the
# whole ladder to a policy answer. Reproduced before the fix:
#
#   merge gate carrying only reason+disclaimer  -> docs-ask/policy
#   clarify questions with pending unset        -> release-ask/policy
#
# Each case below is paired with the near-miss that must NOT escalate, because a
# rule that escalates both directions is "ask every time" wearing a rule's
# clothes and buys nothing.
echo
echo "== hard stops: absent discriminators (fail-open near-misses) =="

# merge gate: the object exists and says the gate exists, but never says `required`
assert "merge gate present with required ABSENT still escalates" merge-gate escalate \
  '{"phase":"code-review","approved":true,"expected_next_action":"user-approval",
    "settings":{"source":"/x/settings.sh","resolved":{"docs_update_mode":"ask"}},
    "gates":{"merge":{"reason":"land it","disclaimer":"irreversible"}}}'
# THREE ASSERTIONS BELOW CHANGED THEIR EXPECTED SURFACE, and the reason is the
# subject of this file's newest cases. They used `docs-ask` / `release-ask` as the
# place a near-miss LANDS after failing the arm under test — a convenient sink,
# not the thing being asserted. Those two arms now require their own phase, and
# these fixtures sit at `code-review` and `execute`, so the same near-misses fall
# further down the same ladder to the fail-closed branch. The subject of each is
# untouched: a near-miss must not match the arm above it. The fixtures are left
# exactly as they were, because each is a real corpus shape and rewriting one to
# keep its old landing place would trade a true fixture for a tidy expectation.
#
# NEAR-MISS: required explicitly false is a run that has no merge gate. It must
# fall through — this is the commonest shape in the corpus (51 of 60 runs).
assert "near-miss: required:false is not a merge gate" unclassified escalate \
  '{"phase":"code-review","approved":true,"expected_next_action":"user-approval",
    "settings":{"source":"/x/settings.sh","resolved":{"docs_update_mode":"ask"}},
    "gates":{"merge":{"required":false,"acked":false}}}'
# NEAR-MISS: an ALREADY-MERGED run carries passed:true and no `required` at all.
# Corpus run 051 is exactly this shape. Fail-closing on absent `required` without
# this term would escalate a finished run forever.
assert "near-miss: passed:true with required absent is terminal" terminal none \
  '{"phase":"done","expected_next_action":null,
    "gates":{"merge":{"passed":true,"at":"2026-07-27T15:38:00Z","evidence":"merged c680e102 clean"}}}'
# NEAR-MISS: gates.merge absent entirely — no gate object, no gate.
assert "near-miss: no gates.merge object at all is not a merge gate" unclassified escalate \
  '{"phase":"code-review","approved":true,"expected_next_action":"user-approval",
    "settings":{"source":"/x/settings.sh","resolved":{"docs_update_mode":"ask"}},"gates":{}}'

# clarify: the BUCKET is non-empty and `pending` was never set. The invariant
# names the bucket, so the bucket is what is tested.
assert "clarify questions with pending ABSENT still escalates" clarify-forwarded escalate \
  '{"phase":"execute","approved":true,"expected_next_action":"user-approval",
    "settings":{"source":"/x/settings.sh","resolved":{"release_mode":"ask","docs_update_mode":"auto"}},
    "clarify_forward_pending":{"questions":[{"id":"q1","text":"which API?"}]}}'
# NEAR-MISS: an EMPTY bucket with pending:false is a run with nothing forwarded.
assert "near-miss: empty bucket with pending:false falls through" unclassified escalate \
  '{"phase":"execute","approved":true,"expected_next_action":"user-approval",
    "settings":{"source":"/x/settings.sh","resolved":{"release_mode":"ask","docs_update_mode":"auto"}},
    "clarify_forward_pending":{"pending":false,"questions":[]}}'

# --- the hard stops reach the arms that used to sit above them ---------------
# Each of these matched an earlier $ena arm and so never reached the hard-stop
# block, which lived inside the `user-approval` section.
assert "an unacked merge gate outranks the push prompt" merge-gate escalate \
  '{"phase":"handover","approved":true,"expected_next_action":"user-push-prompt",
    "gates":{"merge":{"required":true,"acked":false}}}'
assert "a pending clarify bucket outranks a live auto-continue turn" clarify-forwarded escalate \
  '{"phase":"gate-a","approved":true,"expected_next_action":"auto-continue",
    "clarify_forward_pending":{"pending":true,"kind":"clarify","questions":[]}}' 4 5 600
# phase:done was the worst of them: outcome "none" tells the caller not to log the
# row, so an open gate here was neither escalated NOR recorded.
assert "phase:done with an open gate is logged, not swallowed as terminal" merge-gate escalate \
  '{"phase":"done","expected_next_action":null,
    "gates":{"merge":{"required":true,"acked":false}}}'
# NEAR-MISS, and the boundary that matters: a genuinely finished run stays
# terminal. Both stops are precise enough to be false here.
assert "near-miss: a clean finished run is still terminal" terminal none \
  '{"phase":"done","expected_next_action":null,
    "gates":{"merge":{"required":false,"acked":false}},
    "clarify_forward_pending":{"pending":false,"questions":[]}}'
# These fixtures use the shape the PLUGIN actually writes, not the shape the first
# implementation assumed. An INCONCLUSIVE AC is a history *-ac entry; in checks[]
# it is indistinguishable from an ordinary informational row (both `info`), which
# is why checks[] is deliberately not consulted.
assert "inconclusive AC from history *-ac verdict" inconclusive-ac escalate \
  '{"phase":"gate-a","approved":true,"expected_next_action":"user-approval",
    "history":[{"phase":"gate-a-ac","ac":3,"result":"inconclusive","evidence":"preview unreachable"}],
    "gates":{"gate_a":{"passed":false}}}'
assert "checks[] result=info alone is NOT a hard stop" unclassified escalate \
  '{"phase":"self-verify","approved":true,"expected_next_action":"user-approval",
    "checks":[{"name":"a","gate":"self-verify","result":"pass"},
              {"name":"b","gate":"self-verify","result":"info","evidence":"fyi only"}]}'
assert "checks[] result=inconclusive is NOT the signal (plugin never writes it)" unclassified escalate \
  '{"phase":"self-verify","approved":true,"expected_next_action":"user-approval",
    "checks":[{"name":"b","gate":"gate-a","result":"inconclusive"}]}'
assert "re-verified AC is resolved (latest verdict wins)" unclassified escalate \
  '{"phase":"gate-a","approved":true,"expected_next_action":"user-approval",
    "history":[{"phase":"gate-a-ac","ac":3,"result":"inconclusive"},
               {"phase":"gate-a-ac","ac":3,"result":"pass"}]}'
assert "descoped AC is resolved (requirement dropped)" unclassified escalate \
  '{"phase":"gate-a","approved":true,"expected_next_action":"user-approval",
    "requirements":[{"id":"R1","covered_by_acs":[3],"status":"dropped"}],
    "history":[{"phase":"gate-a-ac","ac":3,"result":"inconclusive"}]}'
assert "descoping a DIFFERENT AC does not resolve this one" inconclusive-ac escalate \
  '{"phase":"gate-a","approved":true,"expected_next_action":"user-approval",
    "requirements":[{"id":"R1","covered_by_acs":[9],"status":"dropped"}],
    "history":[{"phase":"gate-a-ac","ac":3,"result":"inconclusive"}]}'
assert "one AC resolved, another still inconclusive" inconclusive-ac escalate \
  '{"phase":"gate-a","approved":true,"expected_next_action":"user-approval",
    "history":[{"phase":"gate-a-ac","ac":1,"result":"inconclusive"},
               {"phase":"gate-a-ac","ac":1,"result":"pass"},
               {"phase":"self-verify-ac","ac":2,"result":"inconclusive"}]}'
assert "a failing AC is not an inconclusive AC" unclassified escalate \
  '{"phase":"gate-a","approved":true,"expected_next_action":"user-approval",
    "history":[{"phase":"gate-a-ac","ac":3,"result":"fail"}]}'
assert "non-AC history entries are ignored" unclassified escalate \
  '{"phase":"gate-a","approved":true,"expected_next_action":"user-approval",
    "history":[{"phase":"define-preflight","ac":3,"result":"inconclusive"}]}'

# The third hard stop: a generic quality check (typecheck, lint, build, …) that
# could not run. The first case is the one that matters — over budget, the
# `loop-budget-ack` arm routes `answer`, and without the hoisted arm it catches
# this run first.
assert "inconclusive generic check outranks the loop-budget ack" inconclusive-check escalate \
  '{"phase":"self-verify","approved":true,"expected_next_action":"user-approval",
    "effort":{"tier":"standard"},"iteration":{"fix":2,"review":5},
    "gates":{"loop_budget":{"acked_through":0}},
    "history":[{"phase":"self-verify-check","name":"build","result":"inconclusive","evidence":"toolchain missing in worktree"}]}'
assert "inconclusive generic check holds under auto-continue too" inconclusive-check escalate \
  '{"phase":"self-verify","approved":true,"expected_next_action":"auto-continue",
    "history":[{"phase":"self-verify-check","name":"build","result":"inconclusive"}]}'
assert "re-run generic check is resolved (latest verdict wins)" unclassified escalate \
  '{"phase":"self-verify","approved":true,"expected_next_action":"user-approval",
    "history":[{"phase":"self-verify-check","name":"build","result":"inconclusive"},
               {"phase":"self-verify-check","name":"build","result":"pass"}]}'
# The plugin clears a descope only with BOTH a checks[] descoped-by-user row and a
# CONTEXT.md Human-choices entry. The second is not a STATE field, so a
# checks[]-only descope must still escalate — the arm is never looser than the plugin.
assert "a checks[]-only descope still escalates (fail closed)" inconclusive-check escalate \
  '{"phase":"self-verify","approved":true,"expected_next_action":"user-approval",
    "checks":[{"name":"build","result":"info","evidence":"inconclusive; descoped-by-user"}],
    "history":[{"phase":"self-verify-check","name":"build","result":"inconclusive"}]}'
assert "descoping a DIFFERENT check does not resolve this one" inconclusive-check escalate \
  '{"phase":"self-verify","approved":true,"expected_next_action":"user-approval",
    "checks":[{"name":"lint","result":"info","evidence":"inconclusive; descoped-by-user"}],
    "history":[{"phase":"self-verify-check","name":"build","result":"inconclusive"}]}'
assert "a nameless checks[] row cannot descope a nameless verdict" inconclusive-check escalate \
  '{"phase":"self-verify","approved":true,"expected_next_action":"user-approval",
    "checks":[{"result":"info","evidence":"descoped-by-user"}],
    "history":[{"phase":"self-verify-check","result":"inconclusive"}]}'
assert "an inconclusive generic check on a finished run is terminal" terminal none \
  '{"phase":"done","expected_next_action":null,
    "history":[{"phase":"self-verify-check","name":"build","result":"inconclusive"}]}'

echo
echo "== CONTRACT 3.1 — the Asked-bucket discriminator =="
assert "assembled plan is plan-approval" plan-approval judge \
  "{\"phase\":\"define\",\"approved\":false,\"expected_next_action\":\"user-approval\",
    \"effort\":{\"tier\":\"standard\"},\"autonomy\":\"supervised\",$ASSEMBLED}"
assert "no markers at all -> preapproval" phase1-preapproval escalate \
  '{"phase":"define","approved":false,"expected_next_action":"user-approval","history":[]}'
assert "recon done but nothing else -> preapproval" phase1-preapproval escalate \
  '{"phase":"define","approved":false,"expected_next_action":"user-approval",
    "history":[{"phase":"define-recon","result":"done"}]}'
assert "requirements present but no disclaimer -> preapproval" phase1-preapproval escalate \
  '{"phase":"define","approved":false,"expected_next_action":"user-approval",
    "requirements":[{"id":"R1"}],
    "history":[{"phase":"define-requirements","all_covered":true}]}'
assert "disclaimer but empty requirements -> preapproval" phase1-preapproval escalate \
  '{"phase":"define","approved":false,"expected_next_action":"user-approval",
    "requirements":[],
    "history":[{"phase":"define-requirements","all_covered":true},
               {"phase":"define-disclaimer","result":"not-required"}]}'
assert "all_covered false -> preapproval" phase1-preapproval escalate \
  '{"phase":"define","approved":false,"expected_next_action":"user-approval",
    "requirements":[{"id":"R1"}],
    "history":[{"phase":"define-requirements","all_covered":false},
               {"phase":"define-disclaimer","result":"not-required"}]}'
assert "define-estimate is NOT a marker (fail-open step)" phase1-preapproval escalate \
  '{"phase":"define","approved":false,"expected_next_action":"user-approval",
    "requirements":[{"id":"R1"}],
    "history":[{"phase":"define-requirements","all_covered":true},
               {"phase":"define-estimate","result":"12min/40ktok"}]}'
assert "a forwarded pause outranks an assembled plan" clarify-forwarded escalate \
  "{\"phase\":\"define\",\"approved\":false,\"expected_next_action\":\"user-approval\",
    \"clarify_forward_pending\":{\"pending\":true,\"kind\":\"clarify\"},$ASSEMBLED}"

echo
echo "== R27 — the plan-gate exception rule =="
# Both directions per clause. The near-miss is the test that matters: a rule that
# escalates every plan is a pass-through, and it would pass every "fires" case
# here while failing the repo's whole reason for existing.

# --- clause 1: a declared risk disclaimer ---------------------------------
# PRESENCE of a trigger, never a score parsed out of one. These four trigger
# strings are verbatim from four real runs (R21) and share no format at all.
DISC_A='"history":[{"phase":"define-requirements","all_covered":true},
  {"phase":"define-disclaimer","triggers":["risk-dimension-production-blast=2"],"dimensions":["Production blast"]}]'
DISC_B='"history":[{"phase":"define-requirements","all_covered":true},
  {"phase":"define-disclaimer","triggers":["risk dimension '"'"'External integration'"'"' scored 2 (third-party CustomerLabs)"],"dimensions":["External integration"]}]'
DISC_C='"history":[{"phase":"define-requirements","all_covered":true},
  {"phase":"define-disclaimer","triggers":["tier=heavy","risk>=5 (risk=6)","reversibility=2"],"dimensions":["reversibility"]}]'
REQ='"requirements":[{"id":"R1","text":"x","covered_by_acs":[1],"status":"pending"}]'

assert "disclaimer with triggers escalates (kv format)" plan-approval-exception escalate \
  "{\"phase\":\"define\",\"approved\":false,\"expected_next_action\":\"user-approval\",
    \"effort\":{\"tier\":\"standard\",\"risk\":4},$REQ,$DISC_A}"
assert "disclaimer with triggers escalates (prose format)" plan-approval-exception escalate \
  "{\"phase\":\"define\",\"approved\":false,\"expected_next_action\":\"user-approval\",
    \"effort\":{\"tier\":\"standard\",\"risk\":3},$REQ,$DISC_B}"
assert "disclaimer with triggers escalates (mixed format)" plan-approval-exception escalate \
  "{\"phase\":\"define\",\"approved\":false,\"expected_next_action\":\"user-approval\",
    \"effort\":{\"tier\":\"standard\",\"risk\":4},$REQ,$DISC_C}"
# The near-miss. A not-warranted disclaimer is still WRITTEN (CONTRACT §300), so
# this is a real signal rather than a missing field — and it must not escalate.
assert "a not-required disclaimer is judgeable" plan-approval judge \
  "{\"phase\":\"define\",\"approved\":false,\"expected_next_action\":\"user-approval\",
    \"effort\":{\"tier\":\"standard\",\"risk\":2},$ASSEMBLED}"
assert "an empty triggers array is not a declared risk" plan-approval judge \
  "{\"phase\":\"define\",\"approved\":false,\"expected_next_action\":\"user-approval\",
    \"effort\":{\"tier\":\"standard\",\"risk\":1},$REQ,
    \"history\":[{\"phase\":\"define-requirements\",\"all_covered\":true},
                 {\"phase\":\"define-disclaimer\",\"triggers\":[]}]}"

# --- clause 2: already bound for a human at the merge gate ----------------
assert "risk at the merge-gate threshold escalates" plan-approval-exception escalate \
  "{\"phase\":\"define\",\"approved\":false,\"expected_next_action\":\"user-approval\",
    \"effort\":{\"tier\":\"standard\",\"risk\":6},
    \"settings\":{\"source\":\"s\",\"resolved\":{\"risk_gate_threshold\":6}},$ASSEMBLED}"
assert "risk one under the threshold is judgeable" plan-approval judge \
  "{\"phase\":\"define\",\"approved\":false,\"expected_next_action\":\"user-approval\",
    \"effort\":{\"tier\":\"standard\",\"risk\":5},
    \"settings\":{\"source\":\"s\",\"resolved\":{\"risk_gate_threshold\":6}},$ASSEMBLED}"
# Plugin 0.17.1 predates risk_gate_threshold. The clause does not evaluate, and
# says so by not firing — clause 1 covers the same ground on every version.
assert "a null threshold does not fire clause 2" plan-approval judge \
  "{\"phase\":\"define\",\"approved\":false,\"expected_next_action\":\"user-approval\",
    \"effort\":{\"tier\":\"standard\",\"risk\":9},
    \"settings\":{\"source\":\"s\",\"resolved\":{\"risk_gate_threshold\":null}},$ASSEMBLED}"

# --- clause 3: the heaviest tier -----------------------------------------
assert "heavy tier escalates" plan-approval-exception escalate \
  "{\"phase\":\"define\",\"approved\":false,\"expected_next_action\":\"user-approval\",
    \"effort\":{\"tier\":\"heavy\",\"risk\":1},$ASSEMBLED}"
assert "light tier is judgeable" plan-approval judge \
  "{\"phase\":\"define\",\"approved\":false,\"expected_next_action\":\"user-approval\",
    \"effort\":{\"tier\":\"light\",\"risk\":1},$ASSEMBLED}"

# --- watchlisted is deliberately NOT a clause ----------------------------
# Excluded on measurement, not taste: it fires on 4 of 6 real runs including a
# risk-1 test-timeout fix, which takes the rule to "ask every time" wearing a
# rule's clothes. If someone promotes it to a clause, this test fails and they
# have to argue with the number rather than with a comment.
assert "watchlisted alone does not escalate" plan-approval judge \
  "{\"phase\":\"define\",\"approved\":false,\"expected_next_action\":\"user-approval\",
    \"effort\":{\"tier\":\"standard\",\"risk\":1},$REQ,
    \"history\":[{\"phase\":\"define-requirements\",\"all_covered\":true},
                 {\"phase\":\"define-disclaimer\",\"result\":\"not-required\"},
                 {\"phase\":\"define-clarify\",\"watchlisted\":true,\"weight\":{\"c\":3,\"k\":4}}]}"

# --- the read ladder (USE-CASES §5.2) and its vocabulary -----------------
#
# Rung 3 is the fix. `phase-1-preamble.md:508` specifies ONE shape for the
# disclaimer record and the corpus contains four; the old clause read rung 2
# alone, so a run that declared a disclaimer REQUIRED and said why in the
# `result` string was judged by priest alone. Measured over the 60-run frozen
# corpus: 5 such runs, of which `001 fix/payload-hostname-resolution` and
# `048 chore/review-pr-521` were genuinely being judged rather than escalated.
#
# Every string below is verbatim from that corpus (R21). A hand-invented shape
# would test the fixture rather than the field.
RESULT_001='"required (external-integration=2, production-blast=2)"'

assert "rung 3: a bare 'required' result escalates" plan-approval-exception escalate \
  "{\"phase\":\"define\",\"approved\":false,\"expected_next_action\":\"user-approval\",
    \"effort\":{\"tier\":\"standard\",\"risk\":4},
    \"settings\":{\"source\":\"s\",\"resolved\":{\"risk_gate_threshold\":6}},$REQ,
    \"history\":[{\"phase\":\"define-requirements\",\"all_covered\":true},
                 {\"phase\":\"define-disclaimer\",\"result\":$RESULT_001}]}"
# The near-miss, and the one that matters: `not-required` is ALSO a bare result
# string with no triggers and no dimensions. Rung 3 must not swallow rung 4, or
# the rule becomes "every plan escalates" — a pass-through wearing a rule.
assert "rung 4: 'not-required' is still judgeable" plan-approval judge \
  "{\"phase\":\"define\",\"approved\":false,\"expected_next_action\":\"user-approval\",
    \"effort\":{\"tier\":\"standard\",\"risk\":2},$REQ,
    \"history\":[{\"phase\":\"define-requirements\",\"all_covered\":true},
                 {\"phase\":\"define-disclaimer\",\"result\":\"not-required\"}]}"
# A word that merely CONTAINS "required" is not a declaration. `^` is load-bearing.
assert "rung 3 anchors: 'not-required' does not match ^required" plan-approval judge \
  "{\"phase\":\"define\",\"approved\":false,\"expected_next_action\":\"user-approval\",
    \"effort\":{\"tier\":\"light\",\"risk\":0},$REQ,
    \"history\":[{\"phase\":\"define-requirements\",\"all_covered\":true},
                 {\"phase\":\"define-disclaimer\",\"result\":\"not-required (nothing scored 2)\"}]}"

# Said-nothing vs said-something-unreadable. The pair below is the whole reason
# the ladder needs a sixth branch: an entry that declares NOTHING is judgeable
# (asserted as "an empty triggers array is not a declared risk", above), while an
# entry that declares SOMETHING priest cannot read is R36 and escalates. Both
# fixtures are near-misses of each other — that is what makes them worth having.
assert "an unreadable result string is a declaration priest cannot decompose" \
  plan-approval-exception escalate \
  "{\"phase\":\"define\",\"approved\":false,\"expected_next_action\":\"user-approval\",
    \"effort\":{\"tier\":\"standard\",\"risk\":2},$REQ,
    \"history\":[{\"phase\":\"define-requirements\",\"all_covered\":true},
                 {\"phase\":\"define-disclaimer\",\"result\":\"deferred pending review\"}]}"
assert "an entry that declares nothing at all is not a declaration" plan-approval judge \
  "{\"phase\":\"define\",\"approved\":false,\"expected_next_action\":\"user-approval\",
    \"effort\":{\"tier\":\"standard\",\"risk\":2},$REQ,
    \"history\":[{\"phase\":\"define-requirements\",\"all_covered\":true},
                 {\"phase\":\"define-disclaimer\",\"triggers\":[],\"dimensions\":[]}]}"

# --- precedence between rungs --------------------------------------------
# Rungs 1-3 all fire the SAME clause, so precedence decides only how much the
# evidence can say. Asserted anyway: an unasserted ordering decays into an
# accident, and the decomposed dimension list is the payload SKILL.md 2e puts in
# front of a human.
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

# check_rung <want-rung> <name> <state-json>
check_rung() {
  local want="$1" name="$2" state="$3" got
  got="$(printf '%s' "$state" | jq -c --argjson cap 4 --argjson age_sec 9999 \
           --argjson stale_sec 600 -f "$CLASSIFY" 2>/dev/null \
         | jq -r '.evidence.disclaimer.rung // "none"' 2>/dev/null)"
  if [ "$got" = "$want" ]; then ok "$name (rung $got)"; else bad "$name — rung $got, wanted $want"; fi
}
check_rung 1 "precedence: dimensions[] beats a bare 'required' result" \
  "{\"phase\":\"define\",\"approved\":false,\"expected_next_action\":\"user-approval\",
    \"effort\":{\"tier\":\"standard\",\"risk\":2},$REQ,
    \"history\":[{\"phase\":\"define-requirements\",\"all_covered\":true},
                 {\"phase\":\"define-disclaimer\",\"result\":$RESULT_001,
                  \"dimensions\":[\"External integration\"]}]}"
check_rung 2 "precedence: triggers[] beats a bare 'required' result" \
  "{\"phase\":\"define\",\"approved\":false,\"expected_next_action\":\"user-approval\",
    \"effort\":{\"tier\":\"standard\",\"risk\":2},$REQ,
    \"history\":[{\"phase\":\"define-requirements\",\"all_covered\":true},
                 {\"phase\":\"define-disclaimer\",\"result\":$RESULT_001,
                  \"triggers\":[\"tier=heavy\"]}]}"
# Read across every entry, not just the first: a re-scored run that logged twice
# is read on its strongest entry rather than its earliest.
check_rung 1 "the ladder reads across entries, not just the first" \
  "{\"phase\":\"define\",\"approved\":false,\"expected_next_action\":\"user-approval\",
    \"effort\":{\"tier\":\"standard\",\"risk\":2},$REQ,
    \"history\":[{\"phase\":\"define-requirements\",\"all_covered\":true},
                 {\"phase\":\"define-disclaimer\",\"result\":\"not-required\"},
                 {\"phase\":\"define-disclaimer\",\"dimensions\":[\"Production blast\"]}]}"

# --- the dimension vocabulary, and its fall-through -----------------------
# R36: a risk declaration priest cannot decompose escalates. The fall-through is
# the point, and `reversibility-residue(additive column)` is why it cannot be a
# substring map: a substring test for "reversibility" MATCHES it, and §5.2 names
# that exact string as the case guessing is worst on.
# check_dims <name> <want-json> <dimension-list-literal>
check_dims() {
  local name="$1" want="$2" dims="$3" state got
  state="$(printf '{"phase":"define","approved":false,"expected_next_action":"user-approval",
    "effort":{"tier":"standard","risk":2},%s,
    "history":[{"phase":"define-requirements","all_covered":true},
               {"phase":"define-disclaimer","dimensions":[%s]}]}' "$REQ" "$dims")"
  got="$(printf '%s' "$state" | jq -c --argjson cap 4 --argjson age_sec 9999 \
           --argjson stale_sec 600 -f "$CLASSIFY" 2>/dev/null \
         | jq -c '.evidence.disclaimer | [.dimensions, .unknown_dimensions]' 2>/dev/null)"
  if [ "$got" = "$want" ]; then ok "$name"; else bad "$name — got $got, wanted $want"; fi
}
check_dims "vocabulary: the plugin's own rubric wording normalises" \
  '[["test-coverage"],[]]' '"Test coverage of touched code"'
check_dims "vocabulary: a parenthetical decoration is stripped" \
  '[["reversibility"],[]]' '"Reversibility(data)"'
check_dims "vocabulary: a parenthetical on a spaced name is stripped" \
  '[["production-blast"],[]]' '"production blast (CDC data-integrity surface)"'
check_dims "vocabulary: the hyphen/space variants collapse to one canonical name" \
  '[["external-integration"],[]]' '"External integration","external-integration"'
# THE near-miss. If this ever reports ["reversibility"] someone has replaced the
# alias table with a substring map, and R36 is defeated on the one string it was
# written for.
check_dims "fall-through: a name that only LOOKS like a dimension is unknown" \
  '[[],["reversibility-residue(additive column)"]]' '"reversibility-residue(additive column)"'
check_dims "fall-through: an unrecognised name is named, never dropped" \
  '[[],["totally-made-up-name"]]' '"totally-made-up-name"'
# `tier` restates effort.tier and names no risk. It stays a FIRING dimension all
# the same: de-escalating on it would loosen the rule, which R27 forbids.
check_dims "the tier pseudo-dimension is recognised, not unknown" \
  '[["tier"],[]]' '"tier","difficulty/breadth"'
assert "a run whose only dimension is the tier pseudo-dimension still escalates" \
  plan-approval-exception escalate \
  "{\"phase\":\"define\",\"approved\":false,\"expected_next_action\":\"user-approval\",
    \"effort\":{\"tier\":\"standard\",\"risk\":2},$REQ,
    \"history\":[{\"phase\":\"define-requirements\",\"all_covered\":true},
                 {\"phase\":\"define-disclaimer\",\"dimensions\":[\"tier\"]}]}"

# --- malformed shapes: the classifier must ANSWER, not abort --------------
#
# Every field here is written from a model's output and nothing constrains its
# type. Unguarded, `test()` on a non-string and `[]` on a non-array are jq
# RUNTIME ERRORS that abort the filter and emit no JSON at all — which is worse
# than a wrong surface, because `bin/priest-decide` calls `priest_die` on an
# unreadable classification and takes the operator's command down with it.
#
# Found by the Gate-B adversarial pass; two of these were regressions this
# ladder introduced, and `triggers` as a boolean crashed the PREVIOUS classifier
# too. The bar asserted below is deliberately the weak one — *some* valid JSON
# surface — because the strong claim (which surface) is asserted per-shape
# elsewhere. A crash is the failure mode being prevented.
malformed_ok=1
for entry in \
  '{"phase":"define-disclaimer","result":5}' \
  '{"phase":"define-disclaimer","result":true}' \
  '{"phase":"define-disclaimer","result":{"a":1}}' \
  '{"phase":"define-disclaimer","dimensions":"reversibility"}' \
  '{"phase":"define-disclaimer","dimensions":{"a":1}}' \
  '{"phase":"define-disclaimer","dimensions":[7]}' \
  '{"phase":"define-disclaimer","triggers":true}' \
  '{"phase":"define-disclaimer","triggers":"tier=heavy"}' \
  '{"phase":"define-disclaimer","result":"^.*$("}' ; do
  got="$(printf '%s' "{\"phase\":\"define\",\"approved\":false,\"expected_next_action\":\"user-approval\",
    \"effort\":{\"tier\":\"standard\",\"risk\":2},$REQ,
    \"history\":[{\"phase\":\"define-requirements\",\"all_covered\":true},$entry]}" \
    | jq -c --argjson cap 4 --argjson age_sec 9999 --argjson stale_sec 600 -f "$CLASSIFY" 2>&1)"
  printf '%s' "$got" | jq -e '.surface and .outcome' >/dev/null 2>&1 || {
    malformed_ok=0
    printf 'FAIL malformed shape aborted the classifier: %s\n  %s\n' "$entry" "$(printf '%s' "$got" | head -1)"
  }
done
if [ "$malformed_ok" = 1 ]; then
  ok "a malformed disclaimer shape is routed, never crashed (9 shapes)"
else
  bad "a malformed disclaimer shape aborted the classifier — priest-decide dies on an empty read"
fi
# A non-string result is a declaration priest cannot read, so R36 applies to it
# exactly as to an unreadable string: escalate, never default past.
assert "a non-string result is an undecomposable declaration" plan-approval-exception escalate \
  "{\"phase\":\"define\",\"approved\":false,\"expected_next_action\":\"user-approval\",
    \"effort\":{\"tier\":\"standard\",\"risk\":2},$REQ,
    \"history\":[{\"phase\":\"define-requirements\",\"all_covered\":true},
                 {\"phase\":\"define-disclaimer\",\"result\":5}]}"
# ...but an ABSENT one is still not a declaration. The coercion must not invent
# a risk out of a null, or every plan that logs the marker escalates.
assert "a null result is still not a declaration" plan-approval judge \
  "{\"phase\":\"define\",\"approved\":false,\"expected_next_action\":\"user-approval\",
    \"effort\":{\"tier\":\"standard\",\"risk\":2},$REQ,
    \"history\":[{\"phase\":\"define-requirements\",\"all_covered\":true},
                 {\"phase\":\"define-disclaimer\",\"result\":null,\"dimensions\":null}]}"
# A bare string where a list belongs is a SHAPE slip, not a semantic one, so the
# coercion reads it as one dimension and it still faces the alias table — a
# recognised name resolves, an unrecognised one falls through to `unknown`.
# Asserted directly rather than through check_dims, which wraps its argument in
# a list and so cannot express a non-array value at all.
dims_raw() {
  printf '%s' "{\"phase\":\"define\",\"approved\":false,\"expected_next_action\":\"user-approval\",
    \"effort\":{\"tier\":\"standard\",\"risk\":2},$REQ,
    \"history\":[{\"phase\":\"define-requirements\",\"all_covered\":true},
                 {\"phase\":\"define-disclaimer\",\"dimensions\":$1}]}" \
  | jq -c --argjson cap 4 --argjson age_sec 9999 --argjson stale_sec 600 -f "$CLASSIFY" 2>/dev/null \
  | jq -c '.evidence.disclaimer | [.dimensions, .unknown_dimensions]' 2>/dev/null
}
got="$(dims_raw '"reversibility"')"
if [ "$got" = '[["reversibility"],[]]' ]; then
  ok "a non-array dimensions value is decomposed, not dropped"
else bad "a non-array dimensions value — got $got"; fi
got="$(dims_raw '"not-a-dimension"')"
if [ "$got" = '[[],["not-a-dimension"]]' ]; then
  ok "a non-array dimensions value still falls through when unrecognised"
else bad "a non-array unrecognised dimension — got $got"; fi

# --- R27, forward direction: every rung that fires today must keep firing --
# The no-loosening loop below cannot cover rung 3, because a rung-3 state did
# NOT escalate before this change — that IS the change. So the directional guard
# needs its other half: a future edit that narrows `^required`, reorders the
# elif chain, or drops a rung would keep every no-loosening fixture green while
# silently reopening the fail-open this whole ladder closed.
# Found by Gate B: the original loop's three states all escalated identically
# under the OLD classifier, so it guarded nothing that mattered.
rung_fires=1
for spec in \
  '1|{"phase":"define-disclaimer","dimensions":["Production blast"]}' \
  '2|{"phase":"define-disclaimer","triggers":["tier=heavy"]}' \
  '3|{"phase":"define-disclaimer","result":"required (external-integration=2, production-blast=2)"}' ; do
  want="${spec%%|*}"; entry="${spec#*|}"
  got="$(printf '%s' "{\"phase\":\"define\",\"approved\":false,\"expected_next_action\":\"user-approval\",
    \"effort\":{\"tier\":\"light\",\"risk\":0},$REQ,
    \"history\":[{\"phase\":\"define-requirements\",\"all_covered\":true},$entry]}" \
    | jq -c --argjson cap 4 --argjson age_sec 9999 --argjson stale_sec 600 -f "$CLASSIFY" 2>/dev/null)"
  o="$(printf '%s' "$got" | jq -r '.outcome' 2>/dev/null)"
  r="$(printf '%s' "$got" | jq -r '.evidence.disclaimer.rung' 2>/dev/null)"
  # light tier, risk 0, no threshold: the disclaimer clause is the ONLY thing
  # that can escalate these, so the assertion cannot be satisfied by a backstop.
  [ "$o" = "escalate" ] && [ "$r" = "$want" ] || {
    rung_fires=0; printf 'FAIL rung %s did not fire alone: outcome=%s rung=%s\n' "$want" "$o" "$r"; }
done
if [ "$rung_fires" = 1 ]; then
  ok "R27 forward: rungs 1, 2 and 3 each escalate on their own, with no backstop available"
else
  bad "R27 forward: a firing rung stopped firing — the fail-open has reopened"
fi

# --- R27: the ladder only ever TIGHTENS ----------------------------------
# The no-loosening half. Every content assertion above would still pass if a
# future edit let some rung turn an escalate into a judge, so the direction is
# asserted separately — the same shape as tests/plan-gate.test.sh's own
# one-way check.
tighten_only=1
for st in \
  "{\"phase\":\"define\",\"approved\":false,\"expected_next_action\":\"user-approval\",\"effort\":{\"tier\":\"heavy\",\"risk\":1},$REQ,\"history\":[{\"phase\":\"define-requirements\",\"all_covered\":true},{\"phase\":\"define-disclaimer\",\"result\":\"not-required\"}]}" \
  "{\"phase\":\"define\",\"approved\":false,\"expected_next_action\":\"user-approval\",\"effort\":{\"tier\":\"standard\",\"risk\":6},\"settings\":{\"source\":\"s\",\"resolved\":{\"risk_gate_threshold\":6}},$REQ,\"history\":[{\"phase\":\"define-requirements\",\"all_covered\":true},{\"phase\":\"define-disclaimer\",\"result\":\"not-required\"}]}" \
  "{\"phase\":\"define\",\"approved\":false,\"expected_next_action\":\"user-approval\",\"effort\":{\"tier\":\"standard\",\"risk\":2},$REQ,$DISC_A}" ; do
  got="$(printf '%s' "$st" | jq -r --argjson cap 4 --argjson age_sec 1 --argjson stale_sec 600 -f "$CLASSIFY" 2>/dev/null | jq -r '.outcome' 2>/dev/null)"
  [ "$got" = "escalate" ] || tighten_only=0
done
if [ "$tighten_only" = 1 ]; then
  ok "R27: every state that escalated before the ladder still escalates"
else
  bad "R27: the ladder turned an escalate into a judge — it may only tighten"
fi

# --- precedence: the hard stops still outrank the exception rule ---------
# An exception is an escalate either way, but the SURFACE must stay the specific
# one. Collapsing an Asked bucket into "plan-approval-exception" would lose the
# reason a human is needed, which is the whole payload of an escalation.
assert "a forwarded pause outranks an exception" clarify-forwarded escalate \
  "{\"phase\":\"define\",\"approved\":false,\"expected_next_action\":\"user-approval\",
    \"effort\":{\"tier\":\"heavy\"},
    \"clarify_forward_pending\":{\"pending\":true,\"kind\":\"clarify\"},$ASSEMBLED}"
assert "an unassembled plan is preapproval, not an exception" phase1-preapproval escalate \
  "{\"phase\":\"define\",\"approved\":false,\"expected_next_action\":\"user-approval\",
    \"effort\":{\"tier\":\"heavy\"},\"requirements\":[],\"history\":[]}"

# --- the snapshot rides both routes --------------------------------------
# Spec drift is measured against the APPROVAL-TIME scope. An escalated plan that
# a human then approves is still a run whose scope can drift, so the snapshot
# cannot be attached to the judged route alone.
snap_check() {
  local name="$1" state="$2" got
  got="$(printf '%s' "$state" | jq --argjson cap 4 --argjson age_sec 9999 \
           --argjson stale_sec 600 -f "$CLASSIFY" 2>&1 \
         | jq -r '[.evidence.requirements, .evidence.acs] | tostring')"
  if [ "$got" = "[1,1]" ]; then
    printf 'ok   %s\n' "$name"; pass=$((pass+1))
  else
    printf 'FAIL %s\n  want [1,1] got %s\n' "$name" "$got"; fail=$((fail+1))
  fi
}
snap_check "judged route carries the approval-time scope snapshot" \
  "{\"phase\":\"define\",\"approved\":false,\"expected_next_action\":\"user-approval\",
    \"effort\":{\"tier\":\"standard\"},$ASSEMBLED}"
snap_check "escalated route carries it too" \
  "{\"phase\":\"define\",\"approved\":false,\"expected_next_action\":\"user-approval\",
    \"effort\":{\"tier\":\"heavy\"},$ASSEMBLED}"

echo
echo "== park classes =="
assert "second self_inflicted pass parks" gate-b-self-inflicted park \
  '{"phase":"gate-b","approved":true,"expected_next_action":"user-approval",
    "gates":{"gate_b":{"passes":[
      {"n":1,"reopened":3,"self_inflicted":false},
      {"n":2,"reopened":4,"self_inflicted":true},
      {"n":3,"reopened":1,"self_inflicted":true}]}}}'
assert "one self_inflicted pass does not park" unclassified escalate \
  '{"phase":"gate-b","approved":true,"expected_next_action":"user-approval",
    "gates":{"gate_b":{"passes":[
      {"n":1,"reopened":3,"self_inflicted":false},
      {"n":2,"reopened":2,"self_inflicted":true}]}}}'
assert "gate B convergence parks" convergence park \
  '{"phase":"gate-b","approved":true,"expected_next_action":"user-approval",
    "gates":{"gate_b":{"passes":[{"n":1,"reopened":2},{"n":2,"reopened":3}]}}}'
assert "review-loop convergence parks too" convergence park \
  '{"phase":"review","approved":true,"expected_next_action":"user-approval",
    "gates":{"code_review":{"rounds":[{"n":1,"reopened":1},{"n":2,"reopened":1}]}}}'
assert "decreasing reopened is not convergence" unclassified escalate \
  '{"phase":"gate-b","approved":true,"expected_next_action":"user-approval",
    "gates":{"gate_b":{"passes":[{"n":1,"reopened":3},{"n":2,"reopened":1}]}}}'
# ABSENT `reopened` IS NOT ZERO. num() maps a missing field to 0, so two rows that
# never carried the field used to compare [0,0], read as non-decreasing, and park as
# CONVERGED off a series that does not exist. The fixture below is the real shape a
# live run wrote -- {scope, self_inflicted, findings{...}, resolution} instead of
# CONTRACT §226 -- which is exactly how the bug reached production data.
assert "rows without reopened cannot fake a convergence" unclassified escalate \
  '{"phase":"gate-b","approved":true,"expected_next_action":"user-approval",
    "gates":{"gate_b":{"passes":[
      {"scope":"full","self_inflicted":false,"findings":{"required":1},"resolution":"parked"},
      {"scope":"full","self_inflicted":false,"findings":{"required":1},"resolution":"parked"}]}}}'
assert "the same holds for the review loop" unclassified escalate \
  '{"phase":"review","approved":true,"expected_next_action":"user-approval",
    "gates":{"code_review":{"rounds":[{"n":1},{"n":2}]}}}'
# A PARTIALLY-populated series is unevaluable too: one row carrying the field does not
# make the pair comparable, and picking the readable half is how a half-real series
# gets treated as whole.
assert "one row with reopened, one without, is still unevaluable" unclassified escalate \
  '{"phase":"gate-b","approved":true,"expected_next_action":"user-approval",
    "gates":{"gate_b":{"passes":[{"n":1,"reopened":2},{"n":2}]}}}'
# CONTROL: the fix must not have disabled the class. An explicit `reopened: 0` on both
# rows is a genuine measured non-decrease and MUST still park -- this is the assertion
# that catches "fixed it by making convergence unreachable".
assert "explicit reopened:0 twice is a REAL convergence" convergence park \
  '{"phase":"gate-b","approved":true,"expected_next_action":"user-approval",
    "gates":{"gate_b":{"passes":[{"n":1,"reopened":0},{"n":2,"reopened":0}]}}}'
assert "single pass cannot converge" unclassified escalate \
  '{"phase":"gate-b","approved":true,"expected_next_action":"user-approval",
    "gates":{"gate_b":{"passes":[{"n":1,"reopened":3}]}}}'
assert "external handoff parks" external-handoff park \
  '{"phase":"external","approved":true,"expected_next_action":"user-approval",
    "external":{"status":"awaiting-external"}}'
assert "declared external parks" external-handoff park \
  '{"phase":"external","approved":true,"expected_next_action":"user-approval",
    "external":{"status":"declared"}}'
assert "applied-verified external is not a park" unclassified escalate \
  '{"phase":"external","approved":true,"expected_next_action":"user-approval",
    "external":{"status":"applied-verified"}}'
assert "release failure parks" release-failure park \
  '{"phase":"release","approved":true,"expected_next_action":"user-approval",
    "release":{"status":"partial-failure"}}'

echo
echo "== answerable classes =="
assert "flakiness at handover retries" flakiness answer \
  '{"phase":"handover","approved":true,"expected_next_action":"user-approval",
    "quality":{"flaky":true},"iteration":{"fix":1,"review":1}}'
# state.quality is assembled at Phase 5, so mid-loop the field is still its
# initialised false even while a clause-4 surface is happening. Mid-loop flakiness
# is only in TRACE prose, so it must fail closed rather than be guessed at.
assert "mid-loop flakiness is NOT detectable — fails closed" unclassified escalate \
  '{"phase":"review","approved":true,"expected_next_action":"user-approval",
    "quality":{"flaky":false},"iteration":{"fix":1,"review":1}}'
# AND IT DOES NOT OUTLIVE HANDOVER, which is the half the arm's own comment claimed
# and nothing enforced. `state.quality` is assembled at Phase 5 and then persists
# through 6-9, so an unguarded `.quality.flaky == true` sitting this high in the
# ladder shadowed every later stop. Both fixtures below are the SAME state as their
# unflagged counterparts elsewhere in this file with `quality.flaky` added: before
# the phase test they answered `flakiness`, which is priest deciding "retry once"
# at a run standing on a failed release.
assert "flaky does not shadow a failed release" release-failure park \
  '{"phase":"release","approved":true,"expected_next_action":"user-approval",
    "quality":{"flaky":true},
    "settings":{"source":"/p/s.json","resolved":{"release_mode":"ask"}},
    "release":{"status":"failed"}}'
assert "flaky does not shadow the Phase-9 release ask" release-ask policy \
  '{"phase":"release","approved":true,"expected_next_action":"user-approval",
    "quality":{"flaky":true},
    "settings":{"source":"/p/s.json","resolved":{"release_mode":"ask"}}}'
assert "over budget asks for an ack" loop-budget-ack answer \
  '{"phase":"review","approved":true,"expected_next_action":"user-approval",
    "effort":{"tier":"standard"},"iteration":{"fix":2,"review":5},
    "gates":{"loop_budget":{"acked_through":0}}}'
assert "at budget is not over budget" unclassified escalate \
  '{"phase":"review","approved":true,"expected_next_action":"user-approval",
    "effort":{"tier":"standard"},"iteration":{"fix":2,"review":4}}'
assert "an existing ack raises the effective budget" unclassified escalate \
  '{"phase":"review","approved":true,"expected_next_action":"user-approval",
    "effort":{"tier":"standard"},"iteration":{"fix":2,"review":8},
    "gates":{"loop_budget":{"acked_through":8}}}'
assert "light tier caps at 2" loop-budget-ack answer \
  '{"phase":"review","approved":true,"expected_next_action":"user-approval",
    "effort":{"tier":"light"},"iteration":{"fix":3,"review":0}}' 2
assert "docs ask is policy" docs-ask policy \
  '{"phase":"handover","approved":true,"expected_next_action":"user-approval",
    "settings":{"source":"/x/settings.sh","resolved":{"docs_update_mode":"ask"}}}'
assert "release ask is policy" release-ask policy \
  '{"phase":"release","approved":true,"expected_next_action":"user-approval",
    "settings":{"source":"/x/settings.sh","resolved":{"release_mode":"ask"}}}'
# == a run with Phase-1 answers is never standing at either ask =============
# The workflow asks docs/release once at Phase 1 and records `run_answers`, so a
# user-approval stop at handover/release on such a run is some other surface and
# must fail closed rather than be settled as a docs or release policy.
assert "docs ask not matched once run_answers is recorded" unclassified escalate \
  '{"phase":"handover","approved":true,"expected_next_action":"user-approval",
    "run_answers":{"docs":"apply","release":null,"basis":"asked"},
    "settings":{"source":"/x/settings.sh","resolved":{"docs_update_mode":"ask"}}}'
assert "release ask not matched once run_answers is recorded" unclassified escalate \
  '{"phase":"release","approved":true,"expected_next_action":"user-approval",
    "run_answers":{"docs":null,"release":"apply","basis":"asked"},
    "settings":{"source":"/x/settings.sh","resolved":{"release_mode":"ask"}}}'
# == the ask arms are bound to their own phase ==============================
# Both arms sit ABOVE the fail-closed `unclassified -> escalate` branch and used
# to test only their setting, so on a repo with either at `ask` that branch was
# unreachable for every post-define user-approval stop — and it is the branch that
# catches a loop-rule clause 1-3 surface or a destructive-op confirmation, neither
# of which is recorded in structured state. A configured repo therefore resumed
# the run with the docs answer at a stop that was never a docs ask.
#
# The phases are the PLUGIN's, not this file's reading of a doc: the workflow
# writes `phase: "handover"` on entry to Phase 5 where the docs ask lives, and
# `phase: "release"` on entry to Phase 9 where the release ask does. They differ,
# so each arm is asserted at its own phase AND at the other's.
assert "docs ask does not fire at execute" unclassified escalate \
  '{"phase":"execute","approved":true,"expected_next_action":"user-approval",
    "settings":{"source":"/x/settings.sh","resolved":{"docs_update_mode":"ask"}}}'
assert "docs ask does not fire at review" unclassified escalate \
  '{"phase":"review","approved":true,"expected_next_action":"user-approval",
    "settings":{"source":"/x/settings.sh","resolved":{"docs_update_mode":"ask"}}}'
assert "docs ask does not fire at the RELEASE phase either" unclassified escalate \
  '{"phase":"release","approved":true,"expected_next_action":"user-approval",
    "settings":{"source":"/x/settings.sh","resolved":{"docs_update_mode":"ask"}}}'
assert "release ask does not fire at execute" unclassified escalate \
  '{"phase":"execute","approved":true,"expected_next_action":"user-approval",
    "settings":{"source":"/x/settings.sh","resolved":{"release_mode":"ask"}}}'
assert "release ask does not fire at HANDOVER, the docs arm phase" unclassified escalate \
  '{"phase":"handover","approved":true,"expected_next_action":"user-approval",
    "settings":{"source":"/x/settings.sh","resolved":{"release_mode":"ask"}}}'
# A phase the vocabulary does not name, and an absent phase, both fail the
# comparison and fall through. The safe direction: the cost is asking a human too
# often, never answering in their place.
assert "an unknown phase falls through rather than matching" unclassified escalate \
  '{"phase":"not-a-real-phase","approved":true,"expected_next_action":"user-approval",
    "settings":{"source":"/x/settings.sh","resolved":{"docs_update_mode":"ask"}}}'
assert "an absent phase falls through rather than matching" unclassified escalate \
  '{"approved":true,"expected_next_action":"user-approval",
    "settings":{"source":"/x/settings.sh","resolved":{"docs_update_mode":"ask"}}}'

assert "unresolved settings is not a defaulted policy" unclassified escalate \
  '{"phase":"handover","approved":true,"expected_next_action":"user-approval",
    "settings":{"source":null,"resolved":{}}}'

echo
echo "== precedence: the conservative branch wins =="
assert "park outranks a budget grant" gate-b-self-inflicted park \
  '{"phase":"gate-b","approved":true,"expected_next_action":"user-approval",
    "effort":{"tier":"standard"},"iteration":{"fix":2,"review":9},
    "gates":{"gate_b":{"passes":[
      {"n":1,"reopened":1,"self_inflicted":true},
      {"n":2,"reopened":1,"self_inflicted":true}]}}}'
assert "an inconclusive AC outranks a park" inconclusive-ac escalate \
  '{"phase":"gate-b","approved":true,"expected_next_action":"user-approval",
    "history":[{"phase":"gate-a-ac","ac":4,"result":"inconclusive"}],
    "gates":{"gate_b":{"passes":[
      {"n":1,"reopened":1,"self_inflicted":true},
      {"n":2,"reopened":1,"self_inflicted":true}]}}}'
assert "an empty state object fails closed" unclassified escalate \
  '{"expected_next_action":"user-approval"}'

# --- cause (R34) -----------------------------------------------------------
# Its own helper rather than a fifth parameter on assert(), because assert() has
# 80+ existing call sites and widening its signature to check a field most of
# them do not care about is how a helper stops being readable.
#
# `want` is the literal string "null" for a row that must carry no cause — jq -r
# renders JSON null that way, and testing for it explicitly is the point: an
# absent key renders identically, so these assertions are what stop a silently
# dropped `cause` from reading as a correct one.
assert_cause() {
  local name="$1" want="$2" state="$3" cap="${4:-4}" age="${5:-9999}" stale="${6:-600}"
  local got
  got="$(printf '%s' "$state" | jq -r --argjson cap "$cap" --argjson age_sec "$age" \
           --argjson stale_sec "$stale" -f "$CLASSIFY" 2>&1 | jq -r '.cause | tostring')" || {
    printf 'FAIL %s\n  classifier errored\n' "$name"; fail=$((fail+1)); return
  }
  if [ "$got" = "$want" ]; then
    printf 'ok   %s (cause=%s)\n' "$name" "$got"; pass=$((pass+1))
  else
    printf 'FAIL %s\n  want cause %s\n  got  cause %s\n' "$name" "$want" "$got"; fail=$((fail+1))
  fi
}

echo "== cause: constitutional (a human must decide, always) =="
assert_cause "merge gate is constitutional" constitutional \
  '{"phase":"handover","approved":true,"expected_next_action":"user-approval",
    "gates":{"merge":{"required":true,"acked":false}}}'
assert_cause "an unresolved INCONCLUSIVE AC is constitutional" constitutional \
  '{"phase":"gate-a","approved":true,"expected_next_action":"user-approval",
    "history":[{"phase":"gate-a-ac","ac":1,"result":"inconclusive"}]}'
assert_cause "an unresolved INCONCLUSIVE generic check is constitutional" constitutional \
  '{"phase":"self-verify","approved":true,"expected_next_action":"user-approval",
    "history":[{"phase":"self-verify-check","name":"build","result":"inconclusive"}]}'
assert_cause "a forwarded clarify is constitutional" constitutional \
  '{"phase":"define","approved":false,"expected_next_action":"user-approval",
    "clarify_forward_pending":{"pending":true,"kind":"clarify"}}'

echo "== cause: blind (priest could not read the signal) =="
assert_cause "an unknown interrupt vector is blind" blind \
  '{"phase":"execute","approved":true,"expected_next_action":"something-new"}'
assert_cause "auto-continue with an unreadable age is blind" blind \
  '{"phase":"review","approved":true,"expected_next_action":"auto-continue"}' 4 -1 600
assert_cause "awaiting-agent with an unreadable age is blind" blind \
  '{"phase":"gate-a","approved":true,"expected_next_action":"awaiting-agent"}' 4 -1 600
assert_cause "the fail-closed fallback is blind" blind \
  '{"expected_next_action":"user-approval"}'
assert_cause "a Phase-1 stop that is not provably plan approval is blind" blind \
  '{"phase":"define","approved":false,"expected_next_action":"user-approval",
    "requirements":[]}'

echo "== cause: unproven (priest could have answered; it has not earned it) =="
assert_cause "a plan tripping an exception clause is unproven" unproven \
  '{"phase":"define","approved":false,"expected_next_action":"user-approval",
    "effort":{"tier":"heavy"},
    "requirements":[{"id":"R1","covered_by_acs":[1]}],
    "history":[{"phase":"define-requirements","all_covered":true},
               {"phase":"define-disclaimer","triggers":["tier=heavy"]}]}'

echo "== cause: null on everything that did not escalate (the near-misses) =="
# The half that would pass even if `cause` had never been implemented, so it is
# a regression guard and never evidence the mapping is right. The block above is
# the half that can fail.
assert_cause "a judged plan carries no cause" null \
  "{\"phase\":\"define\",\"approved\":false,\"expected_next_action\":\"user-approval\",$ASSEMBLED}"
assert_cause "a crash resume carries no cause" null \
  '{"phase":"review","approved":true,"expected_next_action":"auto-continue"}'
assert_cause "a live turn carries no cause" null \
  '{"phase":"review","approved":true,"expected_next_action":"auto-continue"}' 4 5 600
assert_cause "a terminal run carries no cause" null \
  '{"phase":"done","expected_next_action":null}'
assert_cause "the push prompt carries no cause" null \
  '{"phase":"handover","approved":true,"expected_next_action":"user-push-prompt"}'
assert_cause "a budget-ack answer carries no cause" null \
  '{"phase":"review","approved":true,"expected_next_action":"user-approval",
    "iteration":{"fix":0,"review":9},"effort":{"tier":"standard"},
    "settings":{"source":"/x"}}'
assert_cause "a convergence park carries no cause" null \
  '{"phase":"gate-b","approved":true,"expected_next_action":"user-approval",
    "gates":{"gate_b":{"passes":[{"n":1,"reopened":2},{"n":2,"reopened":2}]}}}'
assert_cause "a self-inflicted park carries no cause" null \
  '{"phase":"gate-b","approved":true,"expected_next_action":"user-approval",
    "gates":{"gate_b":{"passes":[
      {"n":1,"reopened":1,"self_inflicted":true},
      {"n":2,"reopened":1,"self_inflicted":true}]}}}'
assert_cause "an external handoff park carries no cause" null \
  '{"phase":"external","approved":true,"expected_next_action":"user-approval",
    "external":{"status":"awaiting-external"},"settings":{"source":"/x"}}'

echo "== cause: the invariant, derived from the classifier itself =="
# classify.jq deliberately has no defaulting arm in cause_of and delegates that
# risk HERE, so this check has to survive a surface being added that no fixture
# in this file knows about. It therefore reads the classifier's own source for
# every surface it can emit with outcome "escalate", and asserts cause_of has an
# arm for each — rather than re-listing the surfaces a second time, which is the
# enumeration this block used to be and which a new surface would silently skip.
# NOTE: this suite defines no ok()/bad() helpers — only assert() and
# assert_cause(). Use printf and the counters directly, as every other block
# here does. An earlier version of this check called ok/bad, which do not exist:
# it emitted "command not found" on stderr, left `fail` at 0, and reported the
# suite green. run-all.sh keys on the exit code, so the whole suite passed while
# the one assertion classify.jq delegates its fail-open risk to did nothing.
esc_surfaces="$(grep -o 'out("[a-z0-9-]*"; *"escalate"' "$CLASSIFY" | sed 's/out("//; s/"; *"escalate"//' | sort -u)"
if [ -z "$esc_surfaces" ]; then
  printf 'FAIL could not read the escalating surfaces out of the classifier\n'; fail=$((fail+1))
else
  missing=""
  # Bounded by the NEXT top-level `def`, not by a specific indentation of
  # `end;`. The sed range this replaces was `/^def cause_of/,/^  end;/` — reindent
  # that one line and the range runs to EOF, swallowing the `out("<surface>";
  # "escalate"` call sites, so every surface "appears in cause_of" and the check
  # passes unconditionally. A guard on the extraction follows for the same reason:
  # a check whose input silently widened is worse than no check.
  cause_of_src="$(awk '/^def cause_of/{f=1;next} f&&/^def /{exit} f' "$CLASSIFY")"
  # Matches a CALL SITE (`out("<surface>"; …`), not the bare word: prose in the
  # surrounding comments legitimately mentions `out()`, and keying on that made
  # the guard fire on documentation.
  case "$cause_of_src" in
    "")        printf 'FAIL could not extract cause_of from the classifier\n'; fail=$((fail+1)) ;;
    *'out("'*) printf 'FAIL cause_of extraction over-ran into the classify body — the check would pass vacuously\n'; fail=$((fail+1)) ;;
    *)         printf 'ok   cause_of extracted cleanly (%s lines, no call sites)\n' \
                 "$(printf '%s\n' "$cause_of_src" | grep -c .)"; pass=$((pass+1)) ;;
  esac
  while IFS= read -r sfc; do
    [ -n "$sfc" ] || continue
    # An arm exists iff cause_of names this surface.
    case "$cause_of_src" in *"\"$sfc\""*) ;; *) missing="$missing $sfc" ;; esac
  done <<<"$esc_surfaces"
  if [ -z "$missing" ]; then
    printf 'ok   every escalating surface in the classifier has a cause_of arm (%s surfaces)\n' \
      "$(printf '%s\n' "$esc_surfaces" | grep -c .)"; pass=$((pass+1))
  else
    printf 'FAIL escalating surfaces with no cause_of arm:%s\n' "$missing"; fail=$((fail+1))
  fi
fi

# And the runtime half: whatever escalates must actually emit a cause. An empty
# result is a FAILURE here, not a pass — the earlier version accepted "" so a
# classifier that errored under 2>/dev/null went green.
inv_fail=0; inv_seen=0
for st in \
  '{"phase":"handover","approved":true,"expected_next_action":"user-approval","gates":{"merge":{"required":true,"acked":false}}}' \
  '{"phase":"gate-a","approved":true,"expected_next_action":"user-approval","history":[{"phase":"gate-a-ac","ac":1,"result":"inconclusive"}]}' \
  '{"phase":"define","approved":false,"expected_next_action":"user-approval","clarify_forward_pending":{"pending":true,"kind":"clarify"}}' \
  '{"phase":"execute","approved":true,"expected_next_action":"something-new"}' \
  '{"phase":"define","approved":false,"expected_next_action":"user-approval","requirements":[]}' \
  '{"expected_next_action":"user-approval"}' \
  '{"phase":"define","approved":false,"expected_next_action":"user-approval","effort":{"tier":"heavy"},"requirements":[{"id":"R1","covered_by_acs":[1]}],"history":[{"phase":"define-requirements","all_covered":true},{"phase":"define-disclaimer","triggers":["tier=heavy"]}]}'
do
  o="$(printf '%s' "$st" | jq -r --argjson cap 4 --argjson age_sec -1 --argjson stale_sec 600 \
        -f "$CLASSIFY" 2>/dev/null | jq -r 'select(.outcome == "escalate") | .cause | tostring')"
  case "$o" in
    constitutional|blind|unproven) inv_seen=$((inv_seen + 1)) ;;
    *) inv_fail=1 ;;   # "" (classifier errored or did not escalate) and "null" both fail
  esac
done
if [ "$inv_fail" -eq 0 ] && [ "$inv_seen" -eq 7 ]; then
  printf 'ok   every escalating fixture emits a real cause (%d/7)\n' "$inv_seen"; pass=$((pass+1))
else
  printf 'FAIL escalating fixtures emitting a real cause: %d of 7\n' "$inv_seen"; fail=$((fail+1))
fi

echo
# == the doc says what the code does, and no more ============================
# CRITERION 4. This asserts an INVARIANT OVER THE FILE, never a diff shape.
#
# The first version diffed docs/FLOW.md against this run's base SHA and required
# exactly four changed lines. That is a one-time property written into a permanent
# test: once this lands, the SHA still resolves but the diff against it grows with
# every later FLOW.md edit, so the next author to touch the precedence table gets a
# failure that reads like a criterion-4 regression on THIS change and is nothing of
# the kind. A committed test may not assert what a single commit happened to look
# like.
#
# The durable form of the same subject: the two predicate rows say what the code
# says, and the predicate column publishes no number. CLAUDE.md is explicit that
# FLOW.md carries no published number and paraphrases no rule; flow-drift (deleted) once
# holds surface and outcome, and holds the predicate not at all, so this is the
# only check on that column.
pred_row() { sed -n '/<!-- flow-logic:precedence -->/,/^```$/p' "$REPO_ROOT/docs/FLOW.md" \
             | grep -E "^[0-9]+ +$1 +" ; }

# The row's PREDICATE COLUMN is derived from the arm and compared whole, not
# probed for two substrings. Substring probes hold the two clauses they name and
# leave the connective structure free: `when settings are configured AND
# phase=="handover" AND docs_update_mode == "ask" (see below)` satisfies every
# probe while being exactly the paraphrase CLAUDE.md forbids. Canonicalising both
# sides to one string holds the whole predicate, so a reworded row fails.
# The two forms differ only in jq syntax the doc column drops by convention:
# the `elif (`/`) then` wrapper, the `$` on phase, the `.settings.resolved.`
# prefix, the doc's `AND` for jq's `and`, and spacing around `==`.
#
# CASE IS FOLDED ON THE CONNECTIVE ONLY, NEVER ON THE WHOLE STRING. A blanket
# `tr '[:upper:]' '[:lower:]'` also folds the STRING LITERALS, and jq compares
# strings case-sensitively — so a row reading `phase=="Handover"` (not a phase
# the classifier can ever match) or `docs_update_mode == "ASK"` (a value the
# arm never sees) canonicalised to the same string as the correct arm and the
# assertion reported ok. Demonstrated on both. That is the whole failure this
# block exists to catch, arriving through the normaliser meant to enable it.
# The arm's own source already spells `and` lowercase, so only the row folds.
canon_arm() { sed -E -e 's/^ *elif *\(//' -e 's/\) *then *$//' -e 's/\$//g' \
                     -e 's/\.settings\.resolved\.//g' -e 's/ *== */==/g' \
                     -e 's/  +/ /g' -e 's/^ *//' -e 's/ *$//'; }
canon_row() { awk '{$1="";$2="";$3=""; print}' \
              | sed -E -e 's/(^| )AND( |$)/\1and\2/g' -e 's/ *== */==/g' \
                       -e 's/  +/ /g' -e 's/^ *//' -e 's/ *$//'; }

for pair in "docs-ask:handover:docs_update_mode" "release-ask:release:release_mode"; do
  surface="${pair%%:*}"; rest="${pair#*:}"; phase="${rest%%:*}"; setting="${rest##*:}"
  row="$(pred_row "$surface")"
  if [ -z "$row" ]; then
    bad "docs/FLOW.md has no precedence row for $surface — the extraction has stopped matching; fix the test, not the doc"
    continue
  fi
  # One row, or the comparison below is meaningless: every check downstream would
  # be satisfied by DIFFERENT lines of a multi-line match, each holding half.
  rows="$(printf '%s\n' "$row" | wc -l | tr -d ' ')"
  if [ "$rows" != 1 ]; then
    bad "docs/FLOW.md has $rows precedence rows named $surface — the name must be unique for this comparison to mean anything"
    continue
  fi
  # THE CHECK IS BOUND TO THE ARM THAT EMITS THIS SURFACE, not to the file. A bare
  # `grep "phase == \"release\"" classify.jq` passes while the release-ask arm has
  # no phase test at all, because the release-FAILURE arm above it also tests that
  # phase — verified by stripping the guard and watching that assertion report ok.
  # The arm is extracted by the `out("<surface>"` it emits.
  arm="$(awk -v want="$surface" '
    /elif *\(/ { buf = $0; inarm = 1 }
    inarm && !/elif *\(/ { buf = buf " " $0 }
    inarm && /then *$/ { cond = buf; inarm = 0; next }
    cond != "" && $0 ~ ("out\\(\"" want "\"") { print cond; exit }
    cond != "" && /out\(/ { cond = "" }
  ' "$CLASSIFY")"
  if [ -z "$arm" ]; then
    bad "could not locate the classify.jq arm emitting $surface — the extraction has stopped matching; fix the test, not the classifier"
    continue
  fi
  arm_canon="$(printf '%s' "$arm" | canon_arm)"
  row_canon="$(printf '%s' "$row" | canon_row)"
  if [ "$arm_canon" = "$row_canon" ]; then
    ok "docs/FLOW.md's $surface row IS the arm's predicate, whole ($phase / $setting)"
  else
    bad "docs/FLOW.md's $surface row is not the predicate of the arm emitting it.
       arm: $arm_canon
       row: $row_canon"
  fi
  # No published number: the leading row identifier is stripped, and what remains
  # must carry no digit at all. Separate from the comparison above, which a row
  # and an arm carrying the SAME digit would pass.
  digits="$(printf '%s' "$row" | sed -E 's/^[0-9]+ +//' | grep -oE '[0-9]+' | tr '\n' ' ')"
  if [ -z "$digits" ]; then
    ok "docs/FLOW.md's $surface row publishes no number"
  else
    bad "docs/FLOW.md's $surface row publishes a number: $digits"
  fi
done

# == no arm reads a setting without testing the phase =======================
# CRITERION 5, enumerated by every `.settings.resolved.` read INSIDE the ladder
# rather than by the literal string `settings_known`. That distinction is not
# hypothetical: clause_merge_bound elsewhere in the same file reads
# `.settings.resolved.risk_gate_threshold` behind its own type-guard and never
# calls settings_known, so a future ladder arm copying that shape would slip past
# a grep keyed on the helper's name.
ladder="$(sed -n '/=== ena == "user-approval"/,/^  else$/p' "$CLASSIFY" 2>/dev/null)"
[ -n "$ladder" ] || ladder="$(sed -n '/procedural asks, answerable from policy/,/fail closed/p' "$CLASSIFY")"
# Each ARM is examined whole, not line by line: a condition split across two
# lines puts the phase test on a different line from the settings read, and a
# per-line check would report a guarded arm as unguarded. awk joins each `elif`
# up to its `then` before testing.
# A SINGLE-LINE ARM CLOSES ON ITS OWN LINE, and missing that is not cosmetic:
# the pre-fix shape of both arms was exactly one line, so an extractor that only
# closed on a LATER `then` dropped them and reported "ok" over an empty set. A
# mutation test caught it — stripping the phase test made the count fall from 2
# to 1 while the assertion still passed. Hence the count is asserted too.
arms="$(printf '%s' "$ladder" | awk '
  /elif *\(/ && /then *$/ { print; next }
  /elif *\(/ { buf = $0; inarm = 1; next }
  inarm { buf = buf " " $0 }
  inarm && /then *$/ { print buf; inarm = 0; buf = "" }
')"
total="$(printf '%s' "$arms" | grep -c '\.settings\.resolved\.' || true)"
printf 'note settings-keyed arms in the user-approval ladder: %s\n' "$total"
# The count is part of the assertion, not decoration. An extractor that silently
# stops matching reports a clean sweep over nothing, which is the failure this
# whole file is about, one level up.
if [ "$total" -ge 2 ]; then
  ok "the ladder extractor still finds both settings-keyed arms"
else
  bad "the ladder extractor found $total settings-keyed arm(s) — it has stopped matching; fix the test, not the classifier"
fi
unguarded=0
while IFS= read -r arm; do
  [ -n "$arm" ] || continue
  case "$arm" in *'.settings.resolved.'*) ;; *) continue ;; esac
  case "$arm" in
    *'$phase =='*) ;;
    *) unguarded=$((unguarded+1)); printf '     unguarded arm: %s\n' "$(printf '%s' "$arm" | cut -c1-100)" ;;
  esac
done <<< "$arms"
if [ "$unguarded" -eq 0 ]; then
  ok "every settings-keyed arm in the ladder also tests the phase"
else
  bad "$unguarded settings-keyed arm(s) in the ladder do not test the phase"
fi

# --- off-type containers: the read must not stop the read ------------------
#
# jq iterating a number aborts the program, so the classifier exits 5 with no
# JSON and `bin/priest-decide` dies with the operator's command — the asymmetry
# BLIND-SPOTS §3 tabulates. Five shapes did it. Asserted on the deliberately weak
# bar of "some valid JSON surface", because a crash is the failure being
# prevented and the strong per-shape claims are made separately below.
off_type() { # <name> <state-json>
  local out rc
  out="$(printf '%s' "$2" | jq --argjson cap 4 --argjson age_sec 5 --argjson stale_sec 600 \
         -f "$CLASSIFY" 2>&1)"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    printf 'FAIL off-type container %s — classifier exited %s: %s\n' "$1" "$rc" \
      "$(printf '%s' "$out" | head -1)"; fail=$((fail+1)); return
  fi
  if printf '%s' "$out" | jq -e '.surface | type == "string"' >/dev/null 2>&1; then
    printf 'ok   off-type container %s → %s\n' "$1" \
      "$(printf '%s' "$out" | jq -rc '{surface,outcome}')"; pass=$((pass+1))
  else
    printf 'FAIL off-type container %s — exit 0 but no surface: %s\n' "$1" \
      "$(printf '%s' "$out" | head -c 120)"; fail=$((fail+1))
  fi
}

OT='"phase":"implement","approved":true,"expected_next_action":"user-approval"'
off_type "rounds as a number"        "{$OT,\"gates\":{\"code_review\":{\"rounds\":3}}}"
off_type "gate_b.passes as a number" "{$OT,\"gates\":{\"gate_b\":{\"passes\":2}}}"
off_type "a scalar round element"    "{$OT,\"gates\":{\"code_review\":{\"rounds\":[3]}}}"
off_type "a scalar pass element"     "{$OT,\"gates\":{\"gate_b\":{\"passes\":[\"x\"]}}}"
off_type "history as a non-list"     "{$OT,\"history\":\"nope\"}"
off_type "clarify as a string"       "{$OT,\"clarify_forward_pending\":\"yes\"}"
off_type "requirements as a number"  "{$OT,\"requirements\":5}"
off_type "rounds as an object"       "{$OT,\"gates\":{\"code_review\":{\"rounds\":{}}}}"

# EVERY ROUTE, not just user-approval. The eight fixtures above all pin
# `expected_next_action: "user-approval"`, and that is exactly why the first
# version of this change shipped a hole: coercing an unreadable `history` to `[]`
# made the INCONCLUSIVE-AC list empty, which reads as "nothing unverified". On
# user-approval the run still escalated for other reasons, so the suite was
# green — while the other three routes returned `policy` or an unlogged `none`
# on a container nobody could read. The old classifier aborted on the same input,
# which is louder and, on that arm, safer.
for ena in user-approval user-push-prompt auto-continue awaiting-agent; do
  off_type "history as a non-list @ $ena" \
    "{\"phase\":\"implement\",\"approved\":true,\"expected_next_action\":\"$ena\",\"history\":\"nope\"}"
  got="$(printf '%s' "{\"phase\":\"implement\",\"approved\":true,\"expected_next_action\":\"$ena\",\"history\":\"nope\"}" \
    | jq -r --argjson cap 4 --argjson age_sec 5 --argjson stale_sec 600 -f "$CLASSIFY" 2>/dev/null \
    | jq -r '.outcome')"
  if [ "$got" = "escalate" ]; then
    printf 'ok   an unreadable history escalates at %s\n' "$ena"; pass=$((pass+1))
  else
    printf 'FAIL an unreadable history routed to %s at %s — the INCONCLUSIVE-AC stop cannot be read\n' "$got" "$ena"; fail=$((fail+1))
  fi
done

# …and the arm is BELOW terminal, so a finished run with an unreadable history is
# a gap in the record rather than a gate nobody can clear. The same argument the
# file makes for the inconclusive stop itself.
assert "a finished run with an unreadable history is terminal" terminal none \
  '{"phase":"done","approved":true,"expected_next_action":null,"history":"nope"}'

# The control: a WELL-FORMED history still reaches the stop this arm protects.
# Without it the fix could pass by escalating everything with a history in it.
assert "a well-formed inconclusive AC still stops the run" inconclusive-ac escalate \
  '{"phase":"implement","approved":true,"expected_next_action":"auto-continue",
    "history":[{"phase":"gate-a-ac","ac":1,"result":"inconclusive"}]}'

# A scalar ELEMENT is NOT a lesser case, and the comment that used to sit here
# claimed it was — "a non-object entry carries no verdict to lose". That asserted
# the conclusion instead of testing it, and the fixture passed for the other,
# readable element's reason. The dropped row may BE the verdict: a `gate-a-ac`
# entry carrying result:"inconclusive", or the `define-disclaimer` entry R36
# reads. Measured on the first version of this fix — two good entries plus a bare
# `7` returned plan-approval/judge where the old classifier aborted.
assert "an unreadable history ROW escalates, verdict or not" unclassified escalate \
  '{"phase":"implement","approved":true,"expected_next_action":"auto-continue",
    "history":["x",{"phase":"gate-a-ac","ac":1,"result":"inconclusive"}]}'
assert "…even when the readable rows would have judged" unclassified escalate \
  '{"phase":"define","approved":false,"expected_next_action":"user-approval",
    "effort":{"tier":"standard"},"autonomy":"supervised",
    "requirements":[{"id":1,"covered_by_acs":[1]}],
    "history":[{"phase":"define-requirements","all_covered":true},
               {"phase":"define-disclaimer","result":""},7]}'
# The same at the other end of the record: an unreadable requirement is counted
# by `length` in the approval snapshot but cannot yield its ACs, so the scope the
# gate records would show it as one that simply has none.
assert "an unreadable requirements ROW escalates too" unclassified escalate \
  '{"phase":"define","approved":false,"expected_next_action":"user-approval",
    "effort":{"tier":"standard"},"autonomy":"supervised",
    "requirements":[{"id":1,"covered_by_acs":[1]},5],
    "history":[{"phase":"define-requirements","all_covered":true},
               {"phase":"define-disclaimer","result":""}]}'

# THE CONTROL for all of the above: a fully readable record still judges. Without
# it this arm could pass by escalating every state that has a history at all.
assert "a fully readable record still judges" plan-approval judge \
  '{"phase":"define","approved":false,"expected_next_action":"user-approval",
    "effort":{"tier":"standard"},"autonomy":"supervised",
    "requirements":[{"id":1,"covered_by_acs":[1]}],
    "history":[{"phase":"define-requirements","all_covered":true},
               {"phase":"define-disclaimer","result":""}]}'

# R39's marker on this arm, which had no test — and it is the field whose ABSENCE
# on the other arms is what let the container-level hole escape notice in the
# first place, so it is exactly the one that must not regress silently.
ht="$(printf '%s' '{"phase":"implement","approved":true,"expected_next_action":"auto-continue","history":"nope"}' \
  | jq -r --argjson cap 4 --argjson age_sec 5 --argjson stale_sec 600 -f "$CLASSIFY" 2>/dev/null \
  | jq -r '.evidence.history_type')"
[ "$ht" = "string" ] && { printf 'ok   the escalating row names the history type it found (%s)\n' "$ht"; pass=$((pass+1)); } \
                     || { printf 'FAIL the row does not name the history type: %s\n' "$ht"; fail=$((fail+1)); }
ht="$(printf '%s' '{"phase":"implement","approved":true,"expected_next_action":"auto-continue","history":[{"phase":"x"},7]}' \
  | jq -r --argjson cap 4 --argjson age_sec 5 --argjson stale_sec 600 -f "$CLASSIFY" 2>/dev/null \
  | jq -r '.evidence.history_type')"
[ "$ht" = "null" ] && { printf 'ok   …and reports null for a well-formed container with a bad row\n'; pass=$((pass+1)); } \
                   || { printf 'FAIL history_type should be null when the container is a list: %s\n' "$ht"; fail=$((fail+1)); }

# --- the coercion must not become a judgement ------------------------------
#
# An unreadable clarify bucket is one of the two stops priest may never answer,
# so it fails CLOSED — reading it as empty would produce a confident answer on a
# run whose Asked bucket nobody could read, which is worse than the abort it
# replaces.
assert "a malformed clarify bucket still escalates" clarify-forwarded escalate \
  "{$OT,\"clarify_forward_pending\":\"yes\"}"

# …and the row says WHY it is empty, so a reader can tell a full bucket from an
# unreadable one. R39 is the rule against rendering those alike.
got="$(printf '%s' "{$OT,\"clarify_forward_pending\":\"yes\"}" \
  | jq -r --argjson cap 4 --argjson age_sec 5 --argjson stale_sec 600 \
       -f "$CLASSIFY" 2>/dev/null | jq -r '.evidence.container_type // "absent"')"
[ "$got" = "string" ] && { printf 'ok   the clarify row names the container type it found (%s)\n' "$got"; pass=$((pass+1)); } \
                      || { printf 'FAIL the clarify row does not name the container type: %s\n' "$got"; fail=$((fail+1)); }

# The merge gate is the other hard stop, and a malformed ROUNDS field must not
# stop it firing — the combined fixture the criteria ask for.
assert "merge gate fires despite malformed rounds" merge-gate escalate \
  "{$OT,\"gates\":{\"merge\":{\"required\":true},\"code_review\":{\"rounds\":3}}}"

# An ABSENT container still reads as absent and stays judgeable. Without this the
# coercion could have been a blanket "treat everything as empty", which would
# have quietly changed every plan-approval verdict in the suite.
# Reuses $ASSEMBLED, the fixture the canonical plan-approval case is built from,
# so this asserts the coercion changed nothing there. The first version of this
# check invented its own fixture, which tripped `risk-disclaimer-declared` and
# read as a regression — main returned the identical result, so what it caught
# was my fixture, not the code. A fixture that fails for its own reasons is worse
# than no fixture: it costs a bisect to learn nothing.
assert "an absent rounds field is still judgeable" plan-approval judge \
  "{\"phase\":\"define\",\"approved\":false,\"expected_next_action\":\"user-approval\",
    \"effort\":{\"tier\":\"standard\"},\"autonomy\":\"supervised\",$ASSEMBLED}"

# A malformed loop counter must not read as a CONVERGED series. reopened_of's
# `null` means unevaluable and non_decreasing refuses to fire on it; mapping the
# malformed shape to [] instead would have parked the run off a series that never
# existed — the fabricated-data failure that def already existed to prevent.
got="$(printf '%s' "{$OT,\"gates\":{\"code_review\":{\"rounds\":3}}}" \
  | jq -r --argjson cap 4 --argjson age_sec 5 --argjson stale_sec 600 \
       -f "$CLASSIFY" 2>/dev/null | jq -rc '.surface')"
if [ "$got" = "convergence" ]; then
  printf 'FAIL a malformed loop counter parked as converged\n'; fail=$((fail+1))
else
  printf 'ok   a malformed loop counter does not park as converged (%s)\n' "$got"; pass=$((pass+1))
fi

# --- and the consumer that used to die ------------------------------------
# This asserted that `bin/priest-decide` survived the rounds-as-number state
# (BLIND-SPOTS §3) by writing a decisions.jsonl row. Both the command and that
# corpus are retired, so there is no consumer left to take the operator's command
# with it, and the assertion is deleted rather than rewritten against a different
# one: the classifier's own behaviour on this state is already covered above, and
# a consumer test with no consumer is a test of nothing.


printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
