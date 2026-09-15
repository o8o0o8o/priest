#!/usr/bin/env bash
# send.test.sh — tests for bin/priest-send.
#
# Three things are worth a test here, and only the first is about telemetry:
#
#  1. OFF BY DEFAULT. An unconfigured send must refuse and say so. There is no
#     bundled endpoint and no bundled token: pseudonyms or not, the rows carry the
#     free text a human typed at a gate, so a default destination would mean that
#     leaving the machine for somewhere nobody chose.
#  2. THE ENVELOPE READS THE PINNED PATHS. `actuals.tokens_breakdown.output` is
#     the one that has already been got wrong once in this project (priest read a
#     measured 394k-token run as "not recorded" from `actuals.tokens_output`,
#     which is null on every real run, and the drift check passed because the
#     NAME exists — just not at that path). R21: validate a detector against real
#     state, not only against a hand-written fixture.
#  3. ANONYMOUS BY DEFAULT, AND STILL JOINABLE. This is the case with two halves
#     that have to hold at once, which is why it is tested rather than reasoned
#     about: no repo path, branch name, title or state path may reach the wire —
#     AND the pseudonyms must be deterministic and collision-free over the
#     fixture, because the dashboard's natural keys are built from them. An
#     anonymisation that broke identity would silently stop labels from ever
#     landing on the row they belong to.
#  4. NULL SURVIVES AS NULL. An unmeasured field must reach the wire as null and
#     never as 0 (R9). A zero here becomes a manufactured regression on the
#     dashboard, which is the failure mode the whole comparison exists to avoid.
#
# It sends nothing anywhere: every case is --dry-run or points at a closed port.
#
# Usage: bash tests/send.test.sh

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

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
pass=0; fail=0

ok()   { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad()  { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }
check(){ if [ "$2" = "$3" ]; then ok "$1 ($3)"; else bad "$1 — want '$3', got '$2'"; fi; }

command -v jq  >/dev/null 2>&1 || { echo "SKIP: jq not installed";  exit 77; }
command -v git >/dev/null 2>&1 || { echo "SKIP: git not installed"; exit 77; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
CLONE="$TMP/target"; LOG="$TMP/decisions.jsonl"; CFG="$TMP/config"

# Resolve the plugin BEFORE isolating the config root, and pin it explicitly.
#
# CLAUDE_CONFIG_DIR is not only where telemetry.json lives — priest_plugin_root()
# probes `$CLAUDE_CONFIG_DIR/plugins/{marketplaces,cache}/priest-crusher-plugin` too.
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
  # `plugins/priest-crusher` FIRST, matching priest_plugin_root()'s own probe order.
  # It was missing here, so on a checkout with no sibling priest-crusher-plugin — which
  # is now the normal shape, the plugin having been vendored — this suite printed
  # SKIP and exited 0. Thirty-seven assertions about the sender did not run, and
  # a green suite said nothing about them. A skip that depends on the absence of
  # a directory nobody clones any more is a silent hole, not a graceful degrade.
  for c in "$REPO/plugins/priest-crusher" \
           "$REPO/../priest-crusher-plugin" \
           "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/marketplaces/priest-crusher-plugin" \
           "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/cache/priest-crusher-plugin"; do
    # Select with THE SAME FUNCTION priest_plugin_root validates a pin with,
    # rather than a copy of it. This probe sets PRIEST_PLUGIN_ROOT, which is a
    # pin, and a pin the code rejects is worse than no pin: the run fails to
    # resolve instead of skipping cleanly. Keying the two on different rules is
    # how that happens — and an inlined copy of the rule is the same hazard one
    # step later, since it goes stale the next time the marker moves.
    ( . "$REPO/lib/priest-lib.sh"; priest_is_plugin_root "$c" ) \
      && { PRIEST_PLUGIN_ROOT="$(cd "$c" && pwd)"; break; }
  done
fi
if [ -z "${PRIEST_PLUGIN_ROOT:-}" ]; then
  echo "SKIP: priest-crusher-plugin not installed — the run-envelope cases need its enumerator"
  exit 77
fi
export PRIEST_PLUGIN_ROOT

# Isolated config root, so the test can neither read nor write the real one.
export CLAUDE_CONFIG_DIR="$CFG"
mkdir -p "$CFG/priest"
# Unset any real configuration from the environment.
unset PRIEST_TELEMETRY_ENDPOINT PRIEST_TELEMETRY_TOKEN PRIEST_TELEMETRY_PROJECT

# --retro-log is pinned for EVERY call, not only the retro assertions. Without it
# the envelope reads the real `retro.jsonl` in the developer's checkout, so
# `.runs[0].retro` in the assertions above would depend on rows this suite never
# wrote — the same isolation the --log pin gives the decision store.
RETRO="$TMP/retro.jsonl"
send() { bash "$REPO/bin/priest-send" --log "$LOG" --retro-log "$RETRO" "$@"; }

# --- fixture clone ---------------------------------------------------------
mkdir -p "$CLONE"
git -C "$CLONE" init -q 2>/dev/null
git -C "$CLONE" config user.email t@t.t; git -C "$CLONE" config user.name t
echo x > "$CLONE/f"; git -C "$CLONE" add f; git -C "$CLONE" commit -qm init

# A terminal run carrying the full metric surface. Note what is DELIBERATELY
# unmeasured: `estimate.duration_min` is null, and `actuals.tokens_output` is
# null while `actuals.tokens_breakdown.output` holds the real number — exactly
# the shape a live run has.
mkdir -p "$CLONE/.priest/priest-crusher/feat/full"
cat > "$CLONE/.priest/priest-crusher/feat/full/STATE.json" <<'JSON'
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
{"schema":1,"at":"2026-08-01T10:00:00Z","run":"feat/full","repo":"$CLONE","title":"a full run","phase":"define","state_path":"$CLONE/.priest/priest-crusher/feat/full/STATE.json","state_sig":"aaaa000000000001","surface":"plan-approval","outcome":"judge","route":"code-review-only","reason":"r","evidence":{"requirements":2,"acs":3,"effort":"standard","autonomy":"supervised"},"confidence":0.8,"human":"approve","human_reason":null,"plugin_version":"0.30.1","plugin_commit":"abc1234","mode":"shadow"}
{"schema":1,"at":"2026-08-01T11:00:00Z","run":"feat/full","repo":"$CLONE","title":"a full run","phase":"handover","state_path":"$CLONE/.priest/priest-crusher/feat/full/STATE.json","state_sig":"aaaa000000000002","surface":"push-prompt","outcome":"policy","reason":"r","evidence":{},"confidence":null,"human":null,"human_reason":null,"plugin_version":"0.30.1","plugin_commit":"abc1234","mode":"shadow"}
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
# --identified, because everything section 4 checks is FIELD EXTRACTION from
# state, and the anonymisation of the identity columns is section 10's subject.
# Reading them through the default transform would make one failure look like the
# other's.
env_json="$(send --repo "$CLONE" --run feat/full --dry-run --identified 2>/dev/null | jq -c '.runs[0]')"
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

# --- 4b. detector output and plugin provenance ----------------------------
#
# THE DETECTOR COUNT. This fixture trips exactly two clauses — 3 deferred
# findings, and >3x the run's own output-token estimate — and trips neither the
# self-inflicted one (no pass carries `self_inflicted: true`) nor the
# round-count one. The count and the prose list priest-analyze renders come from
# one definition in the adapter; a count that drifted from the list it counts is
# the failure that sharing it exists to prevent.
check "flags_raised counts the clauses that fired" "$(g .flags_raised)" '2'

# --- 4c. the 2i retrospective (R0/R1) --------------------------------------
#
# Three claims, and the third is the one that would be expensive to get wrong.
#
# The store is deliberately EMPTY for the assertions above: a run with no
# recorded retrospective must carry `retro: null` — present and null, not absent —
# because an absent reading is not an empty one, and the dashboard reads a missing
# key and a null one differently.
check "no retro row means retro null, not absent" "$(g '.retro')" 'null'
[ "$(g 'has("retro")')" = "true" ] \
  && ok "envelope carries retro as a key even with nothing to put in it" \
  || bad "envelope carries retro as a key even with nothing to put in it"

# Now record one, through the real recorder rather than by hand-writing a row —
# a hand-written fixture would validate the envelope against its author (R21) and
# would not notice the recorder and the reader disagreeing about the row shape.
# The quote carries a sentinel so its absence downstream is provable rather than
# assumed.
retro_out="$(PRIEST_RETRO_LOG="$RETRO" bash "$REPO/bin/priest-retro" \
  --state "$CLONE/.priest/priest-crusher/feat/full/STATE.json" --repo "$CLONE" --log "$RETRO" \
  --loop-cause fix-induced --work-type policy-guard-routing \
  --context-gaps C1,C4 \
  --gap-evidence 'C1=blocker: SENTINEL-QUOTE-DO-NOT-SEND stale sha shipped' \
  --gap-evidence 'C4=required: SENTINEL-QUOTE-DO-NOT-SEND no ignore entry' 2>&1)"
rc=$?
check "the recorder wrote a row for the fixture run" "$rc" "0"
[ -s "$RETRO" ] || bad "the retro store is empty after recording: $retro_out"

env_retro="$(send --repo "$CLONE" --run feat/full --dry-run 2>/dev/null | jq -c '.runs[0].retro')"
[ "$env_retro" != "null" ] && [ -n "$env_retro" ] \
  && ok "envelope carries retro as an object once a row exists" \
  || bad "envelope carries retro as an object once a row exists (got '$env_retro')"

r() { printf '%s' "$env_retro" | jq -c "$1"; }
check "retro.loop_cause"  "$(r .loop_cause)"       '"fix-induced"'
check "retro.work_type"   "$(r .work_type)"        '"policy-guard-routing"'
check "retro.cohort.tier" "$(r .cohort.tier)"      '"heavy"'
# The fixture's two Phase-4 rounds and two Gate-B passes, first of each dropped.
check "retro.rounds.n over both loops"  "$(r .rounds.n)" '4'
check "retro.context_gaps are ids"      "$(r '.context_gaps | join(",")')" '"C1,C4"'

# THE ONE THAT MATTERS. `context_gap_evidence` quotes findings out of other
# people's repositories, and anything sent cannot be unsent — so it is stripped at
# the envelope boundary. Asserted on the WHOLE payload rather than on the retro
# object, because a strip that only cleaned the object it was told about would
# still ship the quote if any other field ever picked it up.
payload="$(send --repo "$CLONE" --run feat/full --dry-run 2>/dev/null)"
case "$payload" in
  *SENTINEL-QUOTE-DO-NOT-SEND*) bad "quoted evidence stays local — the sentinel reached the payload" ;;
  *) ok "quoted evidence stays local — the sentinel is nowhere in the payload" ;;
esac
[ "$(r 'has("context_gap_evidence")')" = "false" ] \
  && ok "  and the key itself is gone, not merely emptied" \
  || bad "  and the key itself is gone, not merely emptied"
# The local row still HAS it, or the strip has been implemented by asking the
# recorder to store less than R42 requires.
[ "$(jq -s -r '[.[] | select(.run == "feat/full")] | last | .context_gap_evidence | length' "$RETRO")" = "2" ] \
  && ok "  while the local row keeps both quotes (R42)" \
  || bad "  while the local row keeps both quotes (R42)"

# --- 5. a gate that never ran is null, never false ------------------------
mkdir -p "$CLONE/.priest/priest-crusher/fix/nogates"
cat > "$CLONE/.priest/priest-crusher/fix/nogates/STATE.json" <<'JSON'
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

# THE DISTINCTION THE FALSE-QUIET RATE RESTS ON. This run recorded no rounds, no
# Gate-B passes, no deferrals and no actuals, so every detector clause was inert.
# Reporting 0 would say "priest looked and flagged nothing", and a run that then
# turned out to have gone wrong would be counted as a false quiet that never
# happened. Unmeasured is its own answer (R9/R11).
check "flags_raised is null when no detector could fire" "$(h .flags_raised)" 'null'
# --- 5b. an ESCALATED plan gate still carries its approval-time scope -----
# The exception rule (R27) routes a risky plan to `plan-approval-exception`. That
# plan still reached a human and was still approved, so its scope snapshot still
# exists — and it is the run whose spec drift matters most. A lookup keyed on the
# literal string "plan-approval" silently reports "not measurable" for every one
# of them, which reads identically to having no drift.
mkdir -p "$CLONE/.priest/priest-crusher/fix/escalated"
cat > "$CLONE/.priest/priest-crusher/fix/escalated/STATE.json" <<JSON
{ "branch": "fix/escalated", "title": "escalated at the plan gate", "phase": "done",
  "requirements": [{"id":"R1","status":"done"},{"id":"R2","status":"done"},
                   {"id":"R3","status":"done"},{"id":"R4","status":"done"}],
  "gates": {}, "estimate": {}, "actuals": {}, "quality": {} }
JSON
cat >> "$LOG" <<ROW
{"schema":1,"at":"2026-08-01T09:00:00Z","run":"fix/escalated","repo":"$CLONE","title":"escalated at the plan gate","phase":"define","state_path":"$CLONE/.priest/priest-crusher/fix/escalated/STATE.json","state_sig":"aaaa000000000009","surface":"plan-approval-exception","outcome":"escalate","reason":"r","evidence":{"requirements":2,"acs":5,"exception_clauses":["tier-heavy"]},"confidence":null,"verdict":null,"snapshot":null,"human":"approve","human_reason":null,"plugin_version":"0.30.1","plugin_commit":"abc1234","priest_version":"0.4.0","mode":"act"}
ROW
esc="$(send --repo "$CLONE" --run fix/escalated --dry-run 2>/dev/null | jq -c '.runs[0]')"
e() { printf '%s' "$esc" | jq -c "$1"; }
check "an escalated plan gate still yields requirements_at_approval" "$(e .requirements_at_approval)" '2'
check "and acs_at_approval"                                          "$(e .acs_at_approval)"          '5'
# The point of the snapshot: approved scope 2, delivered 4. Drift is visible only
# because the input was captured at the gate rather than read back off the ledger.
check "so drift against the delivered ledger is computable"           "$(e .requirements_total)"       '4'
# The other half of the provenance pair: this run's state carries NO
# plugin_version, which is what every real run looks like. Without the log
# lookup the field is null here.

# --- 5f. an honest zero ---------------------------------------------------
#
# THE VALUE THE FIELD EXISTS FOR. `null` says the detectors had nothing to read;
# `0` says they read something and found nothing wrong. The dashboard's
# false-quiet rate is computed over exactly that difference, and 2 of 13 runs in
# the live corpus report `0` — so it is the common case, not a corner. Without
# this assertion, tightening `observations_evaluable` could turn every `0` into a
# `null` and no test would notice.
mkdir -p "$CLONE/.priest/priest-crusher/fix/clean"
cat > "$CLONE/.priest/priest-crusher/fix/clean/STATE.json" <<'JSON'
{ "branch": "fix/clean", "title": "detectors ran and found nothing", "phase": "done",
  "requirements": [],
  "gates": { "code_review": { "rounds": [ {"n":1,"reopened":2} ], "deferred": [] },
             "gate_b": { "passes": [ {"n":1,"reopened":0,"self_inflicted":false} ] } },
  "estimate": { "duration_min": 60, "tokens_output": 50000 },
  "actuals": { "duration_min": 55, "tokens_breakdown": { "output": 40000 } },
  "quality": {} }
JSON
cln="$(send --repo "$CLONE" --run fix/clean --dry-run 2>/dev/null | jq -c '.runs[0].flags_raised')"
check "flags_raised is 0 — not null — when the detectors ran and found nothing" "$cln" '0'

# --- 5f1. Gate-B passes recorded, `self_inflicted` not ---------------------
#
# THE SHAPE THE PLUGIN ACTUALLY WRITES. Two of fourteen real runs carry passes
# keyed {at, blockers, n, reopened, required, scope, verdict} — CONTRACT-shaped,
# and with no `self_inflicted` at all. The readability predicate tested `n` and
# `reopened`, which no clause reads, and not `self_inflicted`, which the only
# Gate-B clause does. So those entries counted as readable, the clause read them
# as "not self-inflicted", nothing was reported unreadable, and the family
# counted as having inputs — a confident number computed with one detector
# blind. Here Gate B is the ONLY family with entries, so the honest answer is
# null: not measured, rather than looked-and-found-nothing.
mkdir -p "$CLONE/.priest/priest-crusher/fix/no-self-inflicted"
cat > "$CLONE/.priest/priest-crusher/fix/no-self-inflicted/STATE.json" <<'JSON'
{ "branch": "fix/no-self-inflicted", "title": "gate-b passes with no self_inflicted", "phase": "done",
  "requirements": [],
  "gates": { "gate_b": { "passes": [ {"n":1,"reopened":0,"scope":"main"},
                                     {"n":2,"reopened":0,"scope":"main"} ] } },
  "estimate": {}, "actuals": {}, "quality": {} }
JSON
nsi="$(send --repo "$CLONE" --run fix/no-self-inflicted --dry-run 2>/dev/null | jq -c '.runs[0].flags_raised')"
check "a blind self-inflicted detector reports null, not a confident 0" "$nsi" 'null'

# --- 5f2. rounds recorded, `reopened` not — a family present but unreadable
#
# THE CLAUSE THAT USED TO FIRE ON NOTHING. `[ rounds[] | .reopened ]` over
# entries that never recorded one is `[null, null]`, and jq total-orders types,
# so `null >= null` is true: the convergence clause fired and `flags_raised`
# reported 1 for a run whose convergence input was never written — a number
# standing in for "not measurable", which is the inversion of the rule the whole
# field rests on. It must read 0 here: the OTHER families had inputs (there are
# rounds), so the detectors did run; this one could not be evaluated, and
# priest-analyze says so on its own `not_checked` line.
mkdir -p "$CLONE/.priest/priest-crusher/fix/unreadable-rounds"
cat > "$CLONE/.priest/priest-crusher/fix/unreadable-rounds/STATE.json" <<'JSON'
{ "branch": "fix/unreadable-rounds", "title": "rounds with no reopened", "phase": "done",
  "requirements": [],
  "gates": { "code_review": { "rounds": [ {"n":1}, {"n":2}, {"n":3} ], "deferred": [] } },
  "estimate": {}, "actuals": {}, "quality": {} }
JSON
ur="$(send --repo "$CLONE" --run fix/unreadable-rounds --dry-run 2>/dev/null | jq -c '.runs[0].flags_raised')"
check "an unreadable round family reports 0, not a fired clause" "$ur" '0'

# --- 5g. off-type state must not take the whole payload down --------------
#
# The clauses are the only arithmetic on this path. Guarded on `!= null` alone,
# an object where a minute count belongs made `* 3` a hard jq error — which this
# file swallows per-run, so the send exited 1 having printed NOTHING, where the
# version before this change returned the envelope with `est_duration_min: null`.
# A ratio clause is a suggestion; it does not get to delete the payload.
mkdir -p "$CLONE/.priest/priest-crusher/fix/mistyped"
cat > "$CLONE/.priest/priest-crusher/fix/mistyped/STATE.json" <<'JSON'
{ "branch": "fix/mistyped", "title": "state with an off-type duration", "phase": "done",
  "requirements": [], "gates": {},
  "estimate": { "duration_min": {"min": 60}, "tokens_output": "50000" },
  "actuals": { "duration_min": 300, "tokens_breakdown": { "output": 400000 } },
  "quality": {} }
JSON
mt="$(send --repo "$CLONE" --run fix/mistyped --dry-run --identified 2>/dev/null)"; rc=$?
check "off-type state still produces a payload, not a mute exit" "$rc" "0"
check "and the run is still in it" \
  "$(printf '%s' "$mt" | jq -c '.runs[0].run')" '"fix/mistyped"'
# The unreadable figures are reported unreadable (R11) rather than guessed at,
# and the clauses that could not read them simply do not fire.
check "the off-type estimate is null, not coerced" \
  "$(printf '%s' "$mt" | jq -c '.runs[0].est_duration_min')" 'null'
# NULL, not 0 — and the difference is the point. This run has no rounds, no
# Gate-B passes and no deferrals, so the ratio pairs were its only possible
# inputs, and neither pair is readable. "Nothing fired" would be a claim the
# detectors looked; they could not. An off-type figure is unreadable in exactly
# the sense R9/R11 mean, not a zero.
check "and unreadable inputs report unmeasured, not a clean bill" \
  "$(printf '%s' "$mt" | jq -c '.runs[0].flags_raised')" 'null'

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
# THE TRIGGER MOVED, THE PROPERTY DID NOT. This used to make enumeration fail by
# pointing PRIEST_PLUGIN_ROOT at nothing, because the enumerator was a plugin hook
# priest had to resolve the plugin to reach. It is priest's own bin/priest-run-list
# now and the plugin is not consulted, so an unlocatable plugin is correctly no
# longer a failure here — PRIEST_RUN_LIST is what makes the real one reachable.
out="$(PRIEST_RUN_LIST="$TMP/nonexistent" send --repo "$CLONE" --run feat/full --dry-run 2>&1)"; rc=$?
check "an unlocatable enumerator fails the send" "$rc" "1"
case "$out" in
  *"cannot enumerate runs"*) ok "the failure names enumeration as the cause" ;;
  *) bad "unlocatable-enumerator failure unclear: $out" ;;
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

# --- 7b. anonymous by default, and still joinable ------------------------
#
# Two halves, and the suite would be worth little with either alone. The first is
# that nothing identifying reaches the wire. The second is that the pseudonyms
# still work as keys — the dashboard upserts a decision on
# (project, repo, run, state_sig) and a run on (project, repo, run), so a
# transform that collapsed two runs into one pseudonym, or produced a fresh one
# per send, would not lose a column: it would make every LABEL land on the wrong
# row, or on a duplicate, for the rest of the corpus's life.
anon="$(send --repo "$CLONE" --dry-run 2>/dev/null)"
check "the payload declares itself anonymized" \
  "$(printf '%s' "$anon" | jq -c '.anonymized')" 'true'

check "no repo path reaches the wire" \
  "$(printf '%s' "$anon" | jq -c --arg c "$CLONE" '[ (.decisions[], .runs[]) | select(.repo == $c) ] | length')" '0'
check "every repo is a pseudonym" \
  "$(printf '%s' "$anon" | jq -c '[ (.decisions[], .runs[]) | .repo | test("^repo-[0-9a-f]{12}$") ] | all')" 'true'
check "every run is a pseudonym" \
  "$(printf '%s' "$anon" | jq -c '[ (.decisions[], .runs[]) | .run | test("^run-[0-9a-f]{12}$") ] | all')" 'true'
check "no branch name survives anywhere in the payload" \
  "$(printf '%s' "$anon" | grep -c 'feat/full' || true)" '0'
check "titles are dropped" \
  "$(printf '%s' "$anon" | jq -c '[ (.decisions[], .runs[]) | .title ] | unique')" '[null]'
# The route is a scenario a HUMAN typed (R53), which puts it in the same class as
# the title rather than the same class as a surface name. Asserted here because
# nothing else would notice its loss: delete the scrub line and every other
# check in this suite still passes.
check "routes are dropped" \
  "$(printf '%s' "$anon" | jq -c '[ .decisions[] | .route ] | unique')" '[null]'
check "  and the human-typed route does not survive anywhere in the payload" \
  "$(printf '%s' "$anon" | grep -c 'code-review-only' || true)" '0'
# An error row is a SECOND carrier of the route, reached by the route guard's own
# refusal — a rejected --route is exactly the invocation that lands here. This
# drives the REAL WRITER as well as the real sender: `--route` is in _secret_name's
# alternation, so the value is redacted when the row is WRITTEN and never reaches
# the log at all. A hand-written fixture would test the wrong layer — an earlier
# version of this check did exactly that, and a still earlier one re-implemented
# the scrub inline in the test, which guarded nothing.
errdir="$(mktemp -d)"
PRIEST_ERROR_LOG="$errdir/errors.jsonl" bash "$REPO/bin/priest-decide" \
  --state /dev/null --route="ACME multi word" --bogus >/dev/null 2>&1
PRIEST_ERROR_LOG="$errdir/errors.jsonl" bash "$REPO/bin/priest-decide" \
  --state /dev/null --route "ACME separated words" --bogus >/dev/null 2>&1
# `cwd` is excluded for the reason the short-route probe below spells out: it
# records WHERE the command ran, not what it was invoked with, so a checkout under
# a path containing the token fails this with the scrub working. `ACME` is far less
# likely to collide than `docs` was — but "unlikely to collide" is what the other
# probe was too, until a branch name proved otherwise. The sibling payload check
# needs no such exclusion: the send boundary redacts cwd to `<abs-path>` already.
check "a rejected --route never reaches the error log on disk" \
  "$(jq -r 'del(.cwd) | tostring' "$errdir/errors.jsonl" | grep -c 'ACME' || true)" '0'
errpay="$(PRIEST_ERROR_LOG="$errdir/errors.jsonl" bash "$REPO/bin/priest-send" \
  --log "$LOG" --retro-log "$RETRO" --repo "$CLONE" --errors --dry-run 2>/dev/null)"
# Same exclusion, and it is needed here too: the send boundary only rewrites cwd
# to `<abs-path>` when cwd sits UNDER the repo being sent, so a run from elsewhere
# carries the raw path into the payload. Dropping cwd keeps this assertion about
# the ROUTE value, which is what it is for. (That cwd reaches the payload unredacted
# at all is a separate defect, and not this probe's to assert.)
check "  and nothing of it survives into the sent payload" \
  "$(printf '%s' "$errpay" | jq -r 'walk(if type == "object" then del(.cwd) else . end) | tostring' \
     | grep -c 'ACME' || true)" '0'
# Presence, not a count: the flag appears in argv, message and cmd, and pinning
# the number would break on any of those changing for an unrelated reason.
if printf '%s' "$errpay" | grep -q -- '--route'; then
  ok "  while the flag itself survives, so the row still says what was run"
else
  bad "  the flag was scrubbed too, so the row no longer says what was run"
fi
rm -rf "$errdir"

# THE SHORT-ROUTE BAND, which is where the sixth leak lived. `docs` is four
# characters — under the length floor argv_secrets applies — so it was dropped from
# the values list and `message` was never cleaned, while `refactor` at eight was.
# The floor is justified for credentials ("no credential is that short") and that
# justification does not transfer to a field whose documented vocabulary is short
# words. The fix is upstream: priest-decide now PARSES `--route=<v>`, so a correctly
# spelled route never reaches an unknown-argument message. This probe holds that,
# and will catch the next short-valued field admitted to the predicate.
shortdir="$(mktemp -d)"
PRIEST_ERROR_LOG="$shortdir/errors.jsonl" bash "$REPO/bin/priest-decide" \
  --state /dev/null --route=docs --bogus >/dev/null 2>&1
# `cwd` is excluded because it records WHERE the command ran, not WHAT it was
# invoked with — and `docs` is a plausible path component, so a checkout under a
# path containing it failed this probe with the scrub working perfectly. That is
# a false green's opposite and just as bad: a probe nobody can run everywhere is
# one someone deletes. Everything the row REPORTS is still searched whole, so a
# bare `docs` in `message`, `argv` or `cmd` is caught exactly as before, and a
# field added later is searched by default. Widen this deletion only for another
# field that records the environment rather than the invocation.
check "a short route does not reach the error log" \
  "$(jq -r 'del(.cwd) | tostring' "$shortdir/errors.jsonl" 2>/dev/null \
     | grep -c 'docs' || true)" '0'
shortpay="$(PRIEST_ERROR_LOG="$shortdir/errors.jsonl" bash "$REPO/bin/priest-send" \
  --log "$LOG" --retro-log "$RETRO" --repo "$CLONE" --errors --dry-run 2>/dev/null)"
check "  nor the sent payload" \
  "$(printf '%s' "$shortpay" | grep -c 'route=docs' || true)" '0'
rm -rf "$shortdir"

check "state paths are dropped" \
  "$(printf '%s' "$anon" | jq -c '[ .decisions[] | .state_path ] | unique')" '[null]'

# The free text is KEPT on purpose — it is the record of why a human disagreed,
# which is the calibration signal itself. Asserted so a future tightening has to
# argue with a test rather than quietly delete the reasoning behind every label.
check "the reason a human typed is kept" \
  "$(printf '%s' "$anon" | jq -c '[ .decisions[] | .reason | select(. != null) ] | length > 0')" 'true'

# Cardinality, both ways. `unique | length` over the identified payload against
# the anonymous one: fewer pseudonyms than names is a COLLISION (two runs merged
# into one row), more is instability (the same run posting under a second
# identity), and neither shows up as a missing field.
ident="$(send --repo "$CLONE" --dry-run --identified 2>/dev/null)"
check "--identified sends names verbatim" \
  "$(printf '%s' "$ident" | jq -c --arg c "$CLONE" '[ .decisions[] | select(.repo == $c) ] | length > 0')" 'true'
check "--identified does not claim to be anonymized" \
  "$(printf '%s' "$ident" | jq -c '.anonymized')" 'null'
check "one pseudonym per distinct run, no collisions" \
  "$(printf '%s' "$anon" | jq '[ .decisions[].run ] | unique | length')" \
  "$(printf '%s' "$ident" | jq '[ .decisions[].run ] | unique | length')"
check "one pseudonym per distinct repo, no collisions" \
  "$(printf '%s' "$anon" | jq '[ .decisions[].repo ] | unique | length')" \
  "$(printf '%s' "$ident" | jq '[ .decisions[].repo ] | unique | length')"

# Determinism ACROSS INVOCATIONS, which is the property the upsert actually needs.
# A per-send random would satisfy every assertion above and still break labelling.
again="$(send --repo "$CLONE" --dry-run 2>/dev/null)"
check "the same run pseudonymises the same way on a second send" \
  "$(printf '%s' "$again" | jq -c '[ .decisions[].run ] | unique')" \
  "$(printf '%s' "$anon"  | jq -c '[ .decisions[].run ] | unique')"

# A forge URL names the org and the repo outright, so it is redacted in place —
# `[redacted]` rather than deleted, so "had a PR" stays distinguishable from
# "did not".
prlog="$TMP/pr.jsonl"
jq -c '.evidence.pr_url = "https://forge.example/an-org/a-repo/pull/7"' <(head -1 "$LOG") > "$prlog"
check "evidence.pr_url is redacted, not shipped" \
  "$(bash "$REPO/bin/priest-send" --log "$prlog" --retro-log "$RETRO" --dry-run 2>/dev/null | jq -c '.decisions[0].evidence.pr_url')" \
  '"[redacted]"'

# The salt is what makes the pseudonyms pseudonyms rather than a wordlist lookup,
# so its permissions are part of the guarantee.
[ -s "$CFG/priest/telemetry-salt" ] \
  && ok "a salt was generated on first use" \
  || bad "no salt at $CFG/priest/telemetry-salt"
check "the salt is not world-readable" \
  "$(ls -l "$CFG/priest/telemetry-salt" 2>/dev/null | cut -c1-10)" '-rw-------'
check "the salt is never sent" \
  "$(printf '%s' "$anon" | grep -c "$(cat "$CFG/priest/telemetry-salt" 2>/dev/null)" || true)" '0'

# --- 7b1. --help is whole ---------------------------------------------------
#
# Nothing in this suite read `--help` before, and it broke TWICE inside one change:
# `usage()` printed a hardcoded line range, and each time the header block above it
# grew, the flag list was silently truncated mid-way. Both times it was caught by
# hand. The range is now anchored to the config example instead of numbered, and
# this asserts the property rather than the mechanism, so it holds if someone
# numbers it again.
help_out="$(bash "$REPO/bin/priest-send" --help 2>/dev/null)"; helprc=$?
check "--help exits 0" "$helprc" "0"
check "  and runs to the end of the config block, not truncated" \
  "$(printf '%s' "$help_out" | tail -1 | grep -c '"endpoint"')" "1"
# The flag list is the part a truncation eats first, and the part a user needs.
for flag in --repo --run --dry-run --identified --decisions-only --errors --final-review; do
  case "$help_out" in
    *"$flag"*) : ;;
    *) bad "  and lists $flag"; continue ;;
  esac
  ok "  and lists $flag"
done

# --- 7c. the payload is SCOPED to the clone that was asked for -------------
#
# `decisions.jsonl` is one log per machine, not per clone, so before this existed
# a send asked for one project shipped every project's rows — measured at 63 rows
# across 6 clones on the real store. The pseudonyms made those rows
# unattributable, not absent, so this is a scoping test and not an anonymisation
# one: `--identified` is passed deliberately, because a scoping that only worked
# while the anonymiser was running would be a property of the wrong step.
#
# Asserted as a row SET rather than as a count. A count assertion passes for the
# wrong reason as soon as the fixture grows a row, and the claim here is which
# clone's rows survive.
OTHER="$TMP/other-clone"
mkdir -p "$OTHER"
git -C "$OTHER" init -q 2>/dev/null
git -C "$OTHER" config user.email t@t.t; git -C "$OTHER" config user.name t
echo y > "$OTHER/f"; git -C "$OTHER" add f; git -C "$OTHER" commit -qm init

scopelog="$TMP/scope.jsonl"
jq -c --arg r "$CLONE" '.repo = $r | .reason = "belongs to the clone that was asked for"' \
  <(head -1 "$LOG") > "$scopelog"
jq -c --arg r "$OTHER" '.repo = $r | .reason = "FOREIGN-ROW-MUST-NOT-BE-SENT"' \
  <(head -1 "$LOG") >> "$scopelog"

scoped="$(bash "$REPO/bin/priest-send" --log "$scopelog" --retro-log "$RETRO" \
  --repo "$CLONE" --decisions-only --identified --dry-run 2>/dev/null)"
check "a send scoped to one clone carries only that clone's decision rows" \
  "$(printf '%s' "$scoped" | jq -c '[ .decisions[].repo ] | unique')" \
  "$(jq -nc --arg r "$CLONE" '[ $r ]')"

# Asserted on the WHOLE payload, for the same reason the retro sentinel above is:
# a filter that only cleaned the array it was told about would still ship the row
# if any other field ever picked it up.
case "$scoped" in
  *FOREIGN-ROW-MUST-NOT-BE-SENT*) bad "  and the other clone's free text is nowhere in the payload" ;;
  *) ok "  and the other clone's free text is nowhere in the payload" ;;
esac

# Printed, never compared (R7/R8): the fixture's shape is not a threshold anyone
# agreed to, and a count asserted here would fail on a fixture edit that changed
# nothing about the claim.
printf '     rows in the fixture log: %s, kept for the requested clone: %s\n' \
  "$(jq -s 'length' "$scopelog")" \
  "$(printf '%s' "$scoped" | jq '.decisions | length')"

# The scoping report itself, on stderr — an operator who cannot tell that scoping
# happened cannot tell a scoped send from an unscoped one.
scopeerr="$(bash "$REPO/bin/priest-send" --log "$scopelog" --retro-log "$RETRO" \
  --repo "$CLONE" --decisions-only --identified --dry-run 2>&1 >/dev/null)"
case "$scopeerr" in
  *"scoped to"*"dropped"*) ok "  and the run says what it kept and what it dropped" ;;
  *) bad "  and the run says what it kept and what it dropped — got: ${scopeerr:-<nothing>}" ;;
esac

# --- 7c1. a malformed .repo neither refuses the send nor gets attributed ----
#
# Two failures found by reviewing the scoping filter, both of which it introduced
# and neither of which the row-set assertions above could see. They share a shape:
# the filter has to decide about a row it cannot attribute, and both wrong answers
# are silent.
#
#  1. A non-string `.repo` made jq abort ("Cannot index object with number"), so
#     one malformed row REFUSED THE WHOLE SEND where the unscoped code sent it.
#     The repo already holds this principle for run state at case 5g.
#  2. Worse: a junk RELATIVE value resolved to the CWD's clone, because a hint that
#     names no directory is resolved via `dirname` and "123" becomes ".". The row
#     was then attributed to the very clone the filter exists to protect - the
#     over-inclusive direction, which is the leak this whole feature closes.
oddlog="$TMP/odd.jsonl"
jq -c --arg r "$CLONE" '.repo = $r  | .reason = "WELL-FORMED"'      <(head -1 "$LOG") >  "$oddlog"
jq -c              '.repo = 123     | .reason = "NUMERIC-REPO"'     <(head -1 "$LOG") >> "$oddlog"
jq -c              '.repo = "123"   | .reason = "JUNK-RELATIVE"'    <(head -1 "$LOG") >> "$oddlog"
jq -c              '.repo = {"a":1} | .reason = "OBJECT-REPO"'      <(head -1 "$LOG") >> "$oddlog"

# RUN FROM INSIDE $CLONE, and that is the whole test rather than tidiness. The
# junk-relative bug only bites when the requested clone IS the cwd's clone, because
# "123" resolves to "." — which is the normal invocation (`priest-send --repo .`)
# and never the fixture's default cwd. Asserted from the repo root, this case passed
# for the wrong reason: the junk value resolved to the SUITE's clone, which is not
# $CLONE, so it was dropped by accident rather than by the guard.
odd="$(cd "$CLONE" && bash "$REPO/bin/priest-send" --log "$oddlog" --retro-log "$RETRO" \
  --repo "$CLONE" --decisions-only --identified --dry-run 2>/dev/null)"; oddrc=$?
check "a malformed .repo does not refuse the send" "$oddrc" "0"
check "  and only the well-formed row is carried" \
  "$(printf '%s' "$odd" | jq -c '[ .decisions[].reason ]')" \
  '["WELL-FORMED"]'
# Named individually, because "the set is right" and "this specific value was not
# mistaken for the requested clone" are different claims, and it was the second
# that failed.
for sentinel in NUMERIC-REPO JUNK-RELATIVE OBJECT-REPO; do
  case "$odd" in
    *"$sentinel"*) bad "  $sentinel was attributed to the requested clone" ;;
    *) ok "  $sentinel is not attributed to the requested clone" ;;
  esac
done

# --- 7c2. one clone reached two valid ways is ONE clone ---------------------
#
# Found by the adversarial gate, after three code-review rounds missed it. The
# resolver returns the path AS SPELLED (`cd "$d" && pwd`, no `-P`), so a clone
# reached through a symlink resolves to a different STRING than the same clone
# reached directly - and a string compare then reads the operator's own rows as
# another project's and drops them. Silent, and in the under-inclusive direction.
#
# Asserted from BOTH spellings, because the bug is symmetric: whichever way
# `--repo` is written, the other spelling's rows were the ones that vanished.
SYM="$TMP/link-to-clone"
ln -s "$CLONE" "$SYM"
symlog="$TMP/sym.jsonl"
jq -c --arg r "$CLONE"  '.repo = $r | .reason = "REAL-PATH"'    <(head -1 "$LOG") >  "$symlog"
jq -c --arg r "$SYM"    '.repo = $r | .reason = "SYMLINK-PATH"' <(head -1 "$LOG") >> "$symlog"
jq -c --arg r "$OTHER"  '.repo = $r | .reason = "OTHER-CLONE"'  <(head -1 "$LOG") >> "$symlog"

for spelling in "$CLONE" "$SYM"; do
  symout="$(bash "$REPO/bin/priest-send" --log "$symlog" --retro-log "$RETRO" \
    --repo "$spelling" --decisions-only --identified --dry-run 2>/dev/null)"
  label="direct"; [ "$spelling" = "$SYM" ] && label="via the symlink"
  check "both spellings of one clone are kept when --repo is given $label" \
    "$(printf '%s' "$symout" | jq -c '[ .decisions[].reason ] | sort')" \
    '["REAL-PATH","SYMLINK-PATH"]'
  case "$symout" in
    *OTHER-CLONE*) bad "  and the other clone is still excluded ($label)" ;;
    *) ok "  and the other clone is still excluded ($label)" ;;
  esac
done

# --- 7d. an empty result for the requested clone is REPORTED ----------------
#
# Scoping made an empty payload reachable for the first time. This command is
# deliberately not fail-open, so silence here would be the failure its own header
# names: an operator who sees nothing cannot tell a successful send from an empty
# one. Exit 0, because a clone with no rows yet is a legitimate state and not a
# configuration error — which is why the check has to precede the unconfigured
# refusal, and why this case would still pass if it did not: without an endpoint
# the run exits 1 with the config message instead.
# A THIRD clone, with no rows in the log at all — not $OTHER, which has one.
NOROWS="$TMP/no-rows-clone"
mkdir -p "$NOROWS"
git -C "$NOROWS" init -q 2>/dev/null
git -C "$NOROWS" config user.email t@t.t; git -C "$NOROWS" config user.name t
echo z > "$NOROWS/f"; git -C "$NOROWS" add f; git -C "$NOROWS" commit -qm init

emptyerr="$(bash "$REPO/bin/priest-send" --log "$scopelog" --retro-log "$RETRO" \
  --repo "$NOROWS" --decisions-only --identified 2>&1 >/dev/null)"; emptyrc=$?
case "$emptyerr" in
  *"nothing to send"*) ok "an empty result for the requested clone is reported, not silent" ;;
  *) bad "an empty result for the requested clone is reported, not silent — got: ${emptyerr:-<nothing>}" ;;
esac
check "  and it exits 0 rather than looking like a broken checkout" "$emptyrc" "0"

# --- 8. it writes nothing into the run -----------------------------------
# The read-only guarantee, tested rather than documented — same argument as
# tests/shadow.test.sh: this is the entire risk case for pointing a sender at a
# live clone.
before="$(find "$CLONE" -type f -exec shasum {} \; 2>/dev/null | sort | shasum)"
send --repo "$CLONE" --dry-run >/dev/null 2>&1
after="$(find "$CLONE" -type f -exec shasum {} \; 2>/dev/null | sort | shasum)"
check "the target clone is byte-identical afterwards" "$after" "$before"

# --- 9. the adapter-module guard, which exists to make a failure LOUD -----
#
# THE FAILURE THIS RECORDS. The module is a COMPILE-time dependency of the
# envelope, and this file swallows jq's stderr per-run. Guarded at the directory
# only, an absent module made this command exit 1 having printed nothing at all,
# and priest-analyze exit 0 printing `[]` for a clone holding thirteen real runs.
# A guard that restores loudness with nothing pinning it is one refactor away
# from being silently removed — the repo's own rule is that an invariant is
# enforced by a test, not by a paragraph.
#
# Runs against a COPY of bin/ and lib/ so the real tree is never broken. (It used
# to copy adapters/ too; the layer was collapsed into lib/, so lib/ now carries
# both priest-lib.sh and the jq modules the guard removes.)
GUARD="$TMP/guard"
mkdir -p "$GUARD"
cp -R "$REPO/bin" "$REPO/lib" "$GUARD/" 2>/dev/null
guard_send() { PRIEST_LOG="$LOG" "$GUARD/bin/priest-send" "$@" 2>&1; }

# (a) intact — the guard passes and the envelope is built.
out="$(guard_send --repo "$CLONE" --run feat/full --dry-run)"; rc=$?
check "guard: an intact adapter builds envelopes" "$rc" "0"

# (b) the module is gone. Absent, not "directory absent" — the message has to
#     name the file, which is the whole complaint the directory-only guard drew.
mv "$GUARD/lib/observations.jq" "$GUARD/observations.jq.bak"
out="$(guard_send --repo "$CLONE" --run feat/full --dry-run)"; rc=$?
check "guard: a missing module fails the send" "$rc" "1"
case "$out" in
  *"observations.jq is missing"*) ok "guard: and the failure names the file" ;;
  *) bad "guard: the failure did not name the missing module — got: $out" ;;
esac
case "$out" in
  *"--decisions-only"*) ok "guard: and points at the flag that still works" ;;
  *) bad "guard: the message did not mention --decisions-only" ;;
esac

# (c) THE FLAG THAT MUST STILL WORK. --decisions-only builds no envelope, so it
#     needs no adapter — and it is exactly what a person reaches for when
#     envelope building is broken. A startup guard broke this.
#     --repo IS PASSED ON PURPOSE. Without it `REPOS` is empty and the envelope
#     branch is skipped for that reason alone, so the case would pass even if
#     --decisions-only were ignored entirely — it has to be the flag doing the
#     work, not the absence of a target.
out="$(guard_send --repo "$CLONE" --decisions-only --dry-run)"; rc=$?
check "guard: --decisions-only still works with no adapter module" "$rc" "0"
check "guard: and still carries the decisions" \
  "$(printf '%s' "$out" | jq '.decisions | length' 2>/dev/null)" \
  "$(jq -s 'length' "$LOG")"

# (d) the module is present but does not compile.
printf 'def observations: [ ;\n' > "$GUARD/lib/observations.jq"
out="$(guard_send --repo "$CLONE" --run feat/full --dry-run)"; rc=$?
check "guard: a module that does not compile fails the send" "$rc" "1"
case "$out" in
  *"does not load"*) ok "guard: and says so, rather than dying mute" ;;
  *) bad "guard: a broken module did not report a load failure — got: ${out:-<nothing at all>}" ;;
esac

# (e) it compiles but is MISSING A DEF the caller references. "It loads" and "it
#     exports what the callers call" are different claims: this state used to
#     pass the probe and then die inside a per-run jq whose stderr is swallowed,
#     dropping one envelope out of the payload with nothing said.
grep -v '^def flags_raised:' "$GUARD/observations.jq.bak" \
  | grep -v '^  if observations_evaluable then' > "$GUARD/lib/observations.jq"
out="$(guard_send --repo "$CLONE" --run feat/full --dry-run)"; rc=$?
check "guard: a module missing a required def fails the send" "$rc" "1"
#     THE MESSAGE IS THE ASSERTION HERE, not the exit code. rc=1 also arrives
#     from the mute path this guard exists to replace — the per-run jq failing
#     and `collect_runs || exit 1` propagating it with nothing printed. Only the
#     message proves the guard caught it first. Verified by mutation: with the
#     probe removed, rc is still 1 and this line is what fails.
case "$out" in
  *"missing a definition"*) ok "guard: and names a missing definition, not a mute exit" ;;
  *) bad "guard: a missing def was not reported by the guard — got: ${out:-<nothing at all>}" ;;
esac

# (f) THIS CASE IS GONE, and deliberately rather than by omission.
# It used to move adapters/priest-crusher out of the way and require the send to name a
# missing DIRECTORY distinctly from a missing file — three exit codes, three
# messages. Collapsing the adapter layer into lib/ removed the middle one: there is
# no adapter directory to be absent, so `priest_jq_module` returns 2 (no module) or
# 3 (does not load) and nothing else. Cases (a)-(e) above cover both survivors.
#
# Retiring it is the honest move. A case that moved lib/ aside would be testing
# "is the checkout complete", which is not a claim this command makes and would
# fail for reasons that have nothing to do with the guard.
cp "$GUARD/observations.jq.bak" "$GUARD/lib/observations.jq"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
