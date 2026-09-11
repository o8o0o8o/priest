#!/usr/bin/env bash
# consent-prompt.test.sh — a consent prompt is not a gate decision.
#
# WHAT WENT WRONG. Phase 1 used to ask two consent questions — telemetry, and
# whether screenshots may be uploaded to a public image host. Both instructed the
# model to set `expected_next_action: "user-approval"` before asking, under a
# heading that began "Critical when invoked through `/priest`". That was wrong twice.
#
# ONE OF THE TWO IS GONE, and the sweep is narrower for it rather than weaker: the
# telemetry question consented to a `Stop` hook that POSTed, and that hook is retired
# — egress is `bin/priest-send`, one command, run by a human. The visual-assets check
# is the remaining consent surface and is the one that matters more anyway, because
# its setting defaults to PERMISSIVE.
#
#   1. AP3. Nothing in the plugin may condition its behaviour on being dispatched.
#      A human typing `/priest-crusher` with no dispatcher in the loop must get every
#      phase, and an instruction scoped to "when invoked through priest" is that
#      dependency written down.
#   2. It misdescribed the stop. `AskUserQuestion` is answered INSIDE the turn, so
#      the Stop hook never sees it and no yield value makes it work. Writing
#      `user-approval` anyway produced a state triple the classifier reads as
#      `phase1-preapproval` — escalate, cause `blind`, "assume the clarify Asked
#      bucket". A dispatcher then pages a human for a question it may not answer
#      and that needed no answer from it.
#
# So the checks below assert the DOCUMENT (no such instruction, no such
# dependency) and the CLASSIFIER (the triple a consent prompt now leaves behind
# is not a gate), and — third — that a genuine plan-approval stop still is one.
# Without that last check the fix could pass by making the class unreachable,
# which would break the gate it is supposed to leave alone.
#
# Usage: bash tests/consent-prompt.test.sh

set -uo pipefail
export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"
# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
PREAMBLE="$REPO/plugins/priest-crusher/skills/priest-crusher/references/phase-1-preamble.md"
CLASSIFY="$REPO/lib/classify.jq"

pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

# classify <state-json> -> "<surface>/<outcome>/<cause>"
# age well inside the stale window: these cases are about routing, not liveness.
classify() {
  printf '%s' "$1" | jq -r --argjson cap 4 --argjson age_sec 5 --argjson stale_sec 600 \
    -f "$CLASSIFY" 2>/dev/null | jq -r '"\(.surface)/\(.outcome)/\(.cause // "-")"' 2>/dev/null
}

echo "== the instruction is gone from both consent checks =="
# Scoped to the consent region rather than the whole file: `user-approval` is
# CORRECT further down, at the plan-approval gate and the clarify forward, and a
# whole-file sweep would either fail on those or have to whitelist them by line
# number, which rots on the next edit.
consent_region() { sed -n '/^\*\*A consent prompt does not gate the work/,/^\*\*Component preflight/p' "$PREAMBLE"; }

if [ -z "$(consent_region)" ]; then
  bad "could not locate the consent region — the anchors moved, this test is blind"
else
  ok "the consent region is locatable ($(consent_region | wc -l | tr -d ' ') lines)"

  # A region that SHRINKS is the silent direction: every grep below then passes
  # because it swept almost nothing. Widening is safe — the region would swallow
  # the legitimate `user-approval` at the plan gate and fail loudly. So assert
  # positively that both checks are inside what was swept, rather than only that
  # something was.
  if consent_region | grep -q '^\*\*Visual-assets consent check'; then
    ok "  and covers both consent checks, not just the first"
  else
    bad "  but the visual-assets check is outside it — the sweep below proves nothing about it"
  fi

  if consent_region | grep -q 'set `expected_next_action: "user-approval"`'; then
    bad "a consent check still instructs setting user-approval before asking"
  else
    ok "neither consent check sets user-approval before asking"
  fi

  if consent_region | grep -q 'Reset `expected_next_action'; then
    bad "a consent check still resets expected_next_action — nothing was set to reset"
  else
    ok "neither consent check resets a value it no longer writes"
  fi
fi

echo "== First-run setup asks the same question and is swept too =="
# It sits ABOVE the region's start anchor and asks the policy questions in one pass,
# so a yield instruction reintroduced there would slip past the sweep above.
firstrun() { sed -n '/^\*\*First-run setup/,/^\*\*A consent prompt does not gate the work/p' "$PREAMBLE"; }
if [ -z "$(firstrun)" ]; then
  bad "could not locate the First-run setup block"
elif firstrun | grep -q 'set `expected_next_action: "user-approval"`'; then
  bad "First-run setup instructs setting user-approval before asking"
else
  ok "First-run setup sets no yield value either"
fi

echo "== no consent behaviour is conditioned on being dispatched (AP3) =="
if consent_region | grep -qi 'when invoked through\|invoked as a skill through priest\|nested inside another skill'; then
  bad "a consent check still conditions behaviour on being invoked through priest"
else
  ok "no consent instruction is scoped to a dispatched run"
fi

echo "== the triple a consent prompt leaves behind is not a gate =="
# What the run's state actually holds while a consent AskUserQuestion is open,
# now that nothing writes a yield value: mid-Phase-1, unapproved, still running.
CONSENT='{"phase":"define","approved":false,"expected_next_action":"auto-continue","requirements":[],"history":[]}'
got="$(classify "$CONSENT")"
case "$got" in
  phase1-preapproval/*) bad "a consent prompt still classifies as the clarify Asked bucket ($got)" ;;
  */escalate/*)         bad "a consent prompt still escalates ($got)" ;;
  live-turn/none/*)     ok  "a consent prompt classifies $got — nothing to decide" ;;
  *)                    bad "a consent prompt classifies $got — expected live-turn/none" ;;
esac

# The defect itself, pinned as a fixture so the reason this test exists survives
# the fix. This is what the removed instruction produced.
BEFORE='{"phase":"define","approved":false,"expected_next_action":"user-approval","requirements":[],"history":[]}'
got="$(classify "$BEFORE")"
if [ "$got" = "phase1-preapproval/escalate/blind" ]; then
  ok "and the old triple still would have — $got — so the routing is what changed, not the classifier"
else
  bad "the pre-fix triple no longer classifies as it did (got $got) — the classifier moved under this test"
fi

echo "== a genuine plan-approval stop is untouched =="
# Without this the fix could 'pass' by making the class unreachable. A fully
# assembled plan at the Phase-1 gate is the one judgeable class, and it must stay
# judgeable — the shape comes from lib/classify.jq's plan_assembled predicate.
APPROVAL='{
  "phase":"define","approved":false,"expected_next_action":"user-approval",
  "requirements":[{"id":"r1","text":"do the thing"}],
  "acceptance_criteria":[{"ac":"it works","method":"test"}],
  "effort":{"tier":"standard","difficulty":3,"risk":3},
  "blast_radius":{"files":1},
  "plan_path":"PLAN.md",
  "history":[{"phase":"define-requirements","all_covered":true},
             {"phase":"define-disclaimer"},
             {"phase":"define-critique","rounds":1}]
}'
got="$(classify "$APPROVAL")"
case "$got" in
  plan-approval/judge/*|plan-approval-exception/escalate/*)
    ok "a fully assembled plan still reaches the approval gate — $got" ;;
  phase1-preapproval/*)
    bad "the approval gate now falls through to the pre-approval net ($got) — the fixture may be under-assembled rather than the code wrong" ;;
  *)
    bad "a fully assembled plan classifies $got — expected plan-approval" ;;
esac

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
