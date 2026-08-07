#!/usr/bin/env bash
# send.test.sh — tests for bin/priest-send.
#
# Three things are worth a test here, and only the first is about telemetry:
#
#  1. OFF BY DEFAULT. An unconfigured send must refuse and say so. There is no
#     bundled endpoint and no bundled token, because these rows are identified —
#     a default destination would mean task titles and repo paths leaving the
#     machine for somewhere nobody chose.
#  2. THE ENVELOPE READS THE PINNED PATHS. `actuals.tokens_breakdown.output` is
#     the one that has already been got wrong once in this project (priest read a
#     measured 394k-token run as "not recorded" from `actuals.tokens_output`,
#     which is null on every real run, and the drift check passed because the
#     NAME exists — just not at that path). R21: validate a detector against real
#     state, not only against a hand-written fixture.
#  3. NULL SURVIVES AS NULL. An unmeasured field must reach the wire as null and
#     never as 0 (R9). A zero here becomes a manufactured regression on the
#     dashboard, which is the failure mode the whole comparison exists to avoid.
#
# It sends nothing anywhere: every case is --dry-run or points at a closed port.
#
# Usage: bash tests/send.test.sh

set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
pass=0; fail=0

ok()   { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad()  { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }
check(){ if [ "$2" = "$3" ]; then ok "$1 ($3)"; else bad "$1 — want '$3', got '$2'"; fi; }

command -v jq  >/dev/null 2>&1 || { echo "SKIP: jq not installed";  exit 0; }
command -v git >/dev/null 2>&1 || { echo "SKIP: git not installed"; exit 0; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
CLONE="$TMP/target"; LOG="$TMP/decisions.jsonl"; CFG="$TMP/config"

# Resolve the plugin BEFORE isolating the config root, and pin it explicitly.
#
# CLAUDE_CONFIG_DIR is not only where telemetry.json lives — priest_plugin_root()
# probes `$CLAUDE_CONFIG_DIR/plugins/{marketplaces,cache}/auto-task-plugin` too.
# Repointing it at a temp dir therefore hid the enumerator as a side effect, so
# priest_enumerate_runs died, every run envelope came back empty, and 37 of this
# suite's assertions failed for a reason that had nothing to do with what they
# test. Pin PRIEST_PLUGIN_ROOT (probe 1, ahead of the config-dir probes) so the
# isolation still protects the real telemetry config without blinding discovery.
#
# The REAL enumerator is used deliberately rather than a stub: this suite exists
# partly to catch a path that moved (see note 2 in the header), and a hand-written
# fake would validate priest against the fake instead of against the plugin (R21).
if [ -z "${PRIEST_PLUGIN_ROOT:-}" ]; then
  for c in "$REPO/../auto-task-plugin" \
           "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/marketplaces/auto-task-plugin" \
           "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/cache/auto-task-plugin"; do
    [ -f "$c/hooks/auto-task-resume-list.sh" ] && { PRIEST_PLUGIN_ROOT="$(cd "$c" && pwd)"; break; }
  done
fi
if [ -z "${PRIEST_PLUGIN_ROOT:-}" ]; then
  echo "SKIP: auto-task-plugin not installed — the run-envelope cases need its enumerator"
  exit 0
fi
export PRIEST_PLUGIN_ROOT

# Isolated config root, so the test can neither read nor write the real one.
export CLAUDE_CONFIG_DIR="$CFG"
mkdir -p "$CFG/priest"
# Unset any real configuration from the environment.
unset PRIEST_TELEMETRY_ENDPOINT PRIEST_TELEMETRY_TOKEN PRIEST_TELEMETRY_PROJECT

send() { bash "$REPO/bin/priest-send" --log "$LOG" "$@"; }

# --- fixture clone ---------------------------------------------------------
mkdir -p "$CLONE"
git -C "$CLONE" init -q 2>/dev/null
git -C "$CLONE" config user.email t@t.t; git -C "$CLONE" config user.name t
echo x > "$CLONE/f"; git -C "$CLONE" add f; git -C "$CLONE" commit -qm init

# A terminal run carrying the full metric surface. Note what is DELIBERATELY
# unmeasured: `estimate.duration_min` is null, and `actuals.tokens_output` is
# null while `actuals.tokens_breakdown.output` holds the real number — exactly
# the shape a live run has.
mkdir -p "$CLONE/.auto-task/feat/full"
cat > "$CLONE/.auto-task/feat/full/STATE.json" <<'JSON'
{
  "branch": "feat/full", "phase": "done", "title": "a full run",
  "autonomy": "supervised", "plugin_version": "0.30.1",
  "effort": { "tier": "heavy", "history": [ {"from":"standard","to":"heavy"} ] },
  "iteration": { "fix": 4, "review": 6 },
  "requirements": [
    {"id":"R1","text":"a","covered_by_acs":[1,2],"status":"done"},
    {"id":"R2","text":"b","covered_by_acs":[3],"status":"done"},
    {"id":"R3","text":"c","covered_by_acs":[4],"status":"dropped"},
    {"id":"R4","text":"d","covered_by_acs":[5,6],"status":"done"}
  ],
  "followups": [ {"t":"x"}, {"t":"y"} ],
  "assumptions": [
    {"kind":"risk-accepted"},
    {"kind":"dispatcher-plan-approval"},
    {"kind":"dispatcher-push"}
  ],
  "history": [
    {"phase":"define-requirements","all_covered":true},
    {"phase":"implement","result":"drift"},
    {"phase":"implement","result":"drift"}
  ],
  "checks": [
    {"name":"a","result":"pass"}, {"name":"b","result":"fail"},
    {"name":"c","result":"info"}
  ],
  "gates": {
    "self_verify": {"passed": true},
    "code_review": {
      "passed": true, "reviewed_diff_sha": "deadbeef",
      "rounds": [ {"n":1,"reopened":2}, {"n":2,"reopened":1} ],
      "deferred": [ {"id":"d1"}, {"id":"d2"}, {"id":"d3"} ]
    },
    "gate_b": {
      "passed": true, "verified_diff_sha": "cafe1234",
      "passes": [ {"n":1,"reopened":1,"self_inflicted":0},
                  {"n":2,"reopened":0,"self_inflicted":2} ]
    },
    "merge": {"required": true, "acked": false}
  },
  "estimate": { "tokens_output": 50000, "duration_min": null },
  "actuals": {
    "tokens_output": null,
    "tokens_breakdown": { "output": 180000 },
    "tokens_total": 533000000,
    "duration_min": 150
  },
  "quality": {
    "diff": { "loc_added": 300, "loc_removed": 40, "files": 19 },
    "defects": { "early": 3, "late": 4 }
  }
}
JSON

# A decision log holding the APPROVAL-TIME scope snapshot for that run. This is
# the pairing the drift measurement depends on: 2 requirements approved, 4 in the
# terminal ledger.
cat > "$LOG" <<JSON
{"schema":1,"at":"2026-08-01T10:00:00Z","run":"feat/full","repo":"$CLONE","title":"a full run","phase":"define","state_path":"$CLONE/.auto-task/feat/full/STATE.json","state_sig":"aaaa000000000001","surface":"plan-approval","outcome":"judge","reason":"r","evidence":{"requirements":2,"acs":3,"effort":"standard","autonomy":"supervised"},"confidence":0.8,"human":"approve","human_reason":null,"plugin_version":"0.30.1","plugin_commit":"abc1234","mode":"shadow"}
{"schema":1,"at":"2026-08-01T11:00:00Z","run":"feat/full","repo":"$CLONE","title":"a full run","phase":"handover","state_path":"$CLONE/.auto-task/feat/full/STATE.json","state_sig":"aaaa000000000002","surface":"push-prompt","outcome":"policy","reason":"r","evidence":{},"confidence":null,"human":null,"human_reason":null,"plugin_version":"0.30.1","plugin_commit":"abc1234","mode":"shadow"}
JSON

# --- 1. off by default -----------------------------------------------------
out="$(send 2>&1)"; rc=$?
check "unconfigured send exits 1" "$rc" "1"
case "$out" in
  *"not configured"*) ok "unconfigured send explains what to set" ;;
  *) bad "unconfigured send did not explain itself: $out" ;;
esac
case "$out" in
  *"no default endpoint"*) ok "states there is no default destination" ;;
  *) bad "did not state that there is no default destination" ;;
esac

# --- 2. a dry run needs no configuration and sends nothing -----------------
out="$(send --dry-run 2>/dev/null)"; rc=$?
check "dry run exits 0 unconfigured" "$rc" "0"
check "dry run carries both decisions" "$(printf '%s' "$out" | jq '.decisions | length')" "2"

# --- 3. cleartext is refused ----------------------------------------------
out="$(PRIEST_TELEMETRY_ENDPOINT=http://evil.example/x PRIEST_TELEMETRY_TOKEN=t send 2>&1)"; rc=$?
check "plain http is refused" "$rc" "1"
case "$out" in *"must be https"*) ok "http refusal names the reason" ;; *) bad "http refusal unclear: $out" ;; esac

# localhost is the documented exception. Port 9 is discard — closed in practice —
# so this exercises the URL check and then fails at the network, which is exit 2.
out="$(PRIEST_TELEMETRY_ENDPOINT=http://localhost:9/x PRIEST_TELEMETRY_TOKEN=t send 2>&1)"; rc=$?
check "http on localhost passes the URL check and fails at the network" "$rc" "2"

# --- 4. the run envelope --------------------------------------------------
env_json="$(send --repo "$CLONE" --run feat/full --dry-run 2>/dev/null | jq -c '.runs[0]')"
[ -n "$env_json" ] && [ "$env_json" != "null" ] \
  && ok "built a run envelope from the fixture clone" \
  || bad "no run envelope built"

g() { printf '%s' "$env_json" | jq -c "$1"; }

check "run"                       "$(g .run)"                       '"feat/full"'
check "terminal_phase"            "$(g .terminal_phase)"            '"done"'
check "tier"                      "$(g .tier)"                      '"heavy"'
check "tier_initial from effort.history[0].from" "$(g .tier_initial)" '"standard"'
check "escalations = effort.history length" "$(g .escalations)"      '1'

# The path that has already been got wrong once. actuals.tokens_output is null
# here; the real number is at actuals.tokens_breakdown.output.
check "act_tokens_output reads tokens_breakdown.output" "$(g .act_tokens_output)" '180000'
check "est_tokens_output"         "$(g .est_tokens_output)"          '50000'
check "act_duration_min"          "$(g .act_duration_min)"          '150'
# R9: unmeasured stays null. A 0 here would read as "estimated zero minutes".
check "unmeasured est_duration_min stays null" "$(g .est_duration_min)" 'null'

check "diff_loc = added + removed" "$(g .diff_loc)"                 '340'
check "files_changed"             "$(g .files_changed)"             '19'
check "fix_iterations"            "$(g .fix_iterations)"            '4'
check "review_iterations"         "$(g .review_iterations)"         '6'
check "code_review_rounds"        "$(g .code_review_rounds)"        '2'
check "gate_b_passes"             "$(g .gate_b_passes)"             '2'
# Both loops summed: rounds 2+1, passes 1+0.
check "reopened_total sums both loops" "$(g .reopened_total)"        '4'
check "self_inflicted"            "$(g .self_inflicted)"            '2'
check "defects_late"              "$(g .defects_late)"              '4'
check "checks_run"                "$(g .checks_run)"                '3'
check "checks_failed counts only result==fail" "$(g .checks_failed)" '1'

# The scope-drift pairing: 2 approved (from the decision log) vs 4 delivered.
check "requirements_at_approval from the plan-approval row" "$(g .requirements_at_approval)" '2'
check "acs_at_approval from the plan-approval row" "$(g .acs_at_approval)" '3'
check "requirements_total"        "$(g .requirements_total)"        '4'
# "done", not "satisfied". This fixture used to say "satisfied" and the check
# passed against it for the life of the file — while every real run wrote "done"
# and the field reported 0 on all of them. R21 in one line: a detector validated
# only against a hand-written fixture is validated against its author.
check "requirements_satisfied counts status==done" "$(g .requirements_satisfied)" '3'
check "requirements_dropped"      "$(g .requirements_dropped)"      '1'
check "acs_total is the unique union of covered_by_acs" "$(g .acs_total)" '6'
check "drift_events counts history result==drift" "$(g .drift_events)" '2'
check "followups"                 "$(g .followups)"                 '2'
check "deferred_findings"         "$(g .deferred_findings)"         '3'
check "assumptions"               "$(g .assumptions)"               '3'
check "dispatcher_assumptions counts only dispatcher-*" "$(g .dispatcher_assumptions)" '2'
check "merge_required"            "$(g .merge_required)"            'true'
check "merge_acked"               "$(g .merge_acked)"               'false'
check "code_review_sha_match"     "$(g .code_review_sha_match)"     'true'
check "gate_b_sha_match"          "$(g .gate_b_sha_match)"          'true'

# --- 5. a gate that never ran is null, never false ------------------------
mkdir -p "$CLONE/.auto-task/fix/nogates"
cat > "$CLONE/.auto-task/fix/nogates/STATE.json" <<'JSON'
{ "branch": "fix/nogates", "phase": "done", "title": "no gates ran",
  "requirements": [], "gates": {}, "estimate": {}, "actuals": {}, "quality": {} }
JSON
ng="$(send --repo "$CLONE" --run fix/nogates --dry-run 2>/dev/null | jq -c '.runs[0]')"
h() { printf '%s' "$ng" | jq -c "$1"; }
check "ungated code_review_sha_match is null not false" "$(h .code_review_sha_match)" 'null'
check "ungated gate_b_sha_match is null not false"      "$(h .gate_b_sha_match)"      'null'
check "unmeasured act_tokens_output is null"            "$(h .act_tokens_output)"     'null'
check "unmeasured diff_loc is null not 0"               "$(h .diff_loc)"              'null'
check "a run with no plan-approval row has null approval scope" \
  "$(h .requirements_at_approval)" 'null'

# --- 5b. an ESCALATED plan gate still carries its approval-time scope -----
# The exception rule (R27) routes a risky plan to `plan-approval-exception`. That
# plan still reached a human and was still approved, so its scope snapshot still
# exists — and it is the run whose spec drift matters most. A lookup keyed on the
# literal string "plan-approval" silently reports "not measurable" for every one
# of them, which reads identically to having no drift.
mkdir -p "$CLONE/.auto-task/fix/escalated"
cat > "$CLONE/.auto-task/fix/escalated/STATE.json" <<JSON
{ "branch": "fix/escalated", "title": "escalated at the plan gate", "phase": "done",
  "requirements": [{"id":"R1","status":"done"},{"id":"R2","status":"done"},
                   {"id":"R3","status":"done"},{"id":"R4","status":"done"}],
  "gates": {}, "estimate": {}, "actuals": {}, "quality": {} }
JSON
cat >> "$LOG" <<ROW
{"schema":1,"at":"2026-08-01T09:00:00Z","run":"fix/escalated","repo":"$CLONE","title":"escalated at the plan gate","phase":"define","state_path":"$CLONE/.auto-task/fix/escalated/STATE.json","state_sig":"aaaa000000000009","surface":"plan-approval-exception","outcome":"escalate","reason":"r","evidence":{"requirements":2,"acs":5,"exception_clauses":["tier-heavy"]},"confidence":null,"verdict":null,"snapshot":null,"human":"approve","human_reason":null,"plugin_version":"0.30.1","plugin_commit":"abc1234","priest_version":"0.4.0","mode":"act"}
ROW
esc="$(send --repo "$CLONE" --run fix/escalated --dry-run 2>/dev/null | jq -c '.runs[0]')"
e() { printf '%s' "$esc" | jq -c "$1"; }
check "an escalated plan gate still yields requirements_at_approval" "$(e .requirements_at_approval)" '2'
check "and acs_at_approval"                                          "$(e .acs_at_approval)"          '5'
# The point of the snapshot: approved scope 2, delivered 4. Drift is visible only
# because the input was captured at the gate rather than read back off the ledger.
check "so drift against the delivered ledger is computable"           "$(e .requirements_total)"       '4'

# --- 6. the per-run verdict flags describe ONE run ------------------------
out="$(send --repo "$CLONE" --final-review sign-off --dry-run 2>&1)"; rc=$?
check "--final-review without --run is refused" "$rc" "1"
case "$out" in *"single run"*) ok "the refusal explains why" ;; *) bad "unclear refusal: $out" ;; esac

out="$(send --run-verdict nonsense --run feat/full --dry-run 2>&1)"; rc=$?
check "an unknown --run-verdict is refused" "$rc" "1"

fr="$(send --repo "$CLONE" --run feat/full --final-review sign-off \
        --final-review-note 'reads like the ask' --dry-run 2>/dev/null | jq -c '.runs[0]')"
check "final_review_verdict is carried" "$(printf '%s' "$fr" | jq -c .final_review_verdict)" '"sign-off"'
check "final_review_summary is carried" "$(printf '%s' "$fr" | jq -c .final_review_summary)" '"reads like the ask"'

# --- 7. an envelope that cannot be built is an ERROR, never an empty array ---
# The regression this suite could not previously catch, because it was itself the
# victim of it. priest_enumerate_runs dies inside a command substitution, which
# kills the subshell and not the script; collect_runs' caller then folded that
# into `RUNS_JSON='[]'` and exited 0. Net effect: a user who passed --repo/--run
# got a payload with no runs, no error, and a dashboard that silently stopped
# gaining rows. priest-send is explicitly NOT fail-open (see its header) — a
# person typed it, so a failure has to surface.
out="$(PRIEST_PLUGIN_ROOT="$TMP/nonexistent" send --repo "$CLONE" --run feat/full --dry-run 2>&1)"; rc=$?
check "an unlocatable plugin fails the send" "$rc" "1"
case "$out" in
  *"cannot enumerate runs"*) ok "the failure names enumeration as the cause" ;;
  *) bad "unlocatable-plugin failure unclear: $out" ;;
esac
case "$out" in
  *'"runs": []'*|*'"runs":[]'*) bad "emitted a runs-less payload instead of failing" ;;
  *) ok "no runs-less payload was emitted" ;;
esac

# A --run that matches nothing is the same class of mistake: a typo'd branch must
# not read as "that run had nothing to report".
out="$(send --repo "$CLONE" --run feat/does-not-exist --dry-run 2>&1)"; rc=$?
check "an unmatched --run fails the send" "$rc" "1"
case "$out" in
  *"no run 'feat/does-not-exist'"*) ok "the failure names the missing run" ;;
  *) bad "unmatched-run failure unclear: $out" ;;
esac

# --- 8. it writes nothing into the run -----------------------------------
# The read-only guarantee, tested rather than documented — same argument as
# tests/shadow.test.sh: this is the entire risk case for pointing a sender at a
# live clone.
before="$(find "$CLONE" -type f -exec shasum {} \; 2>/dev/null | sort | shasum)"
send --repo "$CLONE" --dry-run >/dev/null 2>&1
after="$(find "$CLONE" -type f -exec shasum {} \; 2>/dev/null | sort | shasum)"
check "the target clone is byte-identical afterwards" "$after" "$before"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
