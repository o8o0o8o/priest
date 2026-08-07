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
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CLASSIFY="$HERE/../adapters/auto-task/classify.jq"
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

echo
printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
