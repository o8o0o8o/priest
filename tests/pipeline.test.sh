#!/usr/bin/env bash
# pipeline.test.sh — the stage contract: priest-lurker's bundle and priest-ripper's split.
#
# WHAT THIS SUITE SPENDS ITS ASSERTIONS ON. Both validators exist to catch things
# a producer cannot be trusted to catch in itself, so every check here is
# NEGATIVE: a malformed artifact must be refused. A validator that only ever
# passes its own happy path is a validator nobody has tested.
#
# The two exit codes are asserted separately on purpose. `2` (malformed) and `3`
# (profile mismatch) are different events — "this is broken" versus "this belongs
# to someone else" — and collapsing them into non-zero hides the second, which is
# the one with a confidentiality consequence.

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
ROOT="$HERE/.."
CTX="$ROOT/bin/priest-context"
DEC="$ROOT/bin/priest-decompose"
pass=0; fail=0
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT

expect() { if [ "$2" = "$3" ]; then printf 'ok   %s (%s)\n' "$1" "$3"; pass=$((pass+1))
           else printf 'FAIL %s\n  want %s\n  got  %s\n' "$1" "$2" "$3"; fail=$((fail+1)); fi }
rc() { "$@" > "$W/out" 2>&1; printf '%s' "$?"; }
saw() { grep -c "$1" "$W/out" | head -1; }

# --- priest-lurker bundles -----------------------------------------------------------
mkb() { cat > "$W/b.json"; }
good_bundle() {
  mkb <<'J'
{"schema_version":1,"profile":"acme","task":"add rate limiting","gathered_at":"2026-08-25T10:00:00Z",
 "sensitivity":"identified",
 "sources":[{"id":"s1","kind":"git","status":"ok","item_count":4},
            {"id":"s2","kind":"slack","status":"empty","item_count":0},
            {"id":"s3","kind":"jira","status":"unconfigured"}],
 "findings":[{"id":"f1","source_id":"s1","claim":"limiter was reverted in March","provenance":"a1b2c3d","confidence":"quoted"}],
 "gaps":["no access to the incident channel"]}
J
}
echo "== priest-lurker: the bundle validator =="
good_bundle
expect "a well-formed bundle validates"            "0" "$(rc "$CTX" --validate "$W/b.json")"
expect "  ...and names the sources it did NOT read" "1" "$(saw 'not evidence')"

# Provenance (obligation 3). Both halves: a finding citing a source that was never
# declared, and a finding with no provenance at all. Neither can be checked later,
# which is the whole reason the field is required.
good_bundle; jq '.findings[0].source_id="nope"' "$W/b.json" > "$W/t" && mv "$W/t" "$W/b.json"
expect "a finding citing an undeclared source is refused" "2" "$(rc "$CTX" --validate "$W/b.json")"
good_bundle; jq '.findings[0].provenance=""' "$W/b.json" > "$W/t" && mv "$W/t" "$W/b.json"
expect "a finding with no provenance is refused"          "2" "$(rc "$CTX" --validate "$W/b.json")"

# Sensitivity must follow content, not intent.
good_bundle; jq '.sensitivity="local-only"' "$W/b.json" > "$W/t" && mv "$W/t" "$W/b.json"
expect "local-only while holding external sources is refused" "2" "$(rc "$CTX" --validate "$W/b.json")"
expect "  ...and names the sources that make it identified"   "1" "$(saw 'slack')"

# The completeness trap: nothing found AND nothing unknown claims a perfect sweep.
good_bundle; jq '.findings=[] | .gaps=[]' "$W/b.json" > "$W/t" && mv "$W/t" "$W/b.json"
expect "no findings and no gaps is refused"        "2" "$(rc "$CTX" --validate "$W/b.json")"

# THE GUARD. Structural, because careful prompting does not prevent a failure
# whose output is plausible either way.
good_bundle
expect "a matching profile passes"                 "0" "$(rc "$CTX" --validate "$W/b.json" --require-profile acme)"
expect "a MISMATCHED profile exits 3, not 2"       "3" "$(rc "$CTX" --validate "$W/b.json" --require-profile other)"
expect "  ...and says why rather than only refusing" "1" "$(saw 'cross-contamination')"
# A malformed bundle for the WRONG profile must still report malformed-ness: the
# guard is checked after validity so a mismatch cannot mask a broken artifact.
jq '.findings[0].provenance=""' "$W/b.json" > "$W/t" && mv "$W/t" "$W/b.json"
mm="$(rc "$CTX" --validate "$W/b.json" --require-profile other)"
expect "malformed is reported even when the profile also mismatches" "1" "$(saw 'no provenance')"
expect "  ...and the mismatch still wins the exit code"              "3" "$mm"

expect "there is no default profile"               "0" "$(PRIEST_PROFILE_DIR="$W/none" rc "$CTX" --profiles)"
expect "  ...and it says so rather than inventing one" "1" "$(saw 'no default')"

# --- priest-ripper decompositions ----------------------------------------------------
mkd() { cat > "$W/d.json"; }
good_dec() {
  mkd <<'J'
{"schema_version":1,"task":"add rate limiting","produced_at":"2026-08-25T10:00:00Z",
 "sensitivity":"identified","context_bundle":null,"profile":null,
 "assessment":{"verdict":"split-needed","reason":"three independent verification boundaries, counted","merged_max_dr":7},
 "design":{"verdict":"not-assessable","invariant_files":[],"findings":[]},
 "tasks":[{"id":"t1","title":"token bucket","tier":"standard","difficulty":4,"risk":2,"acceptance":["unit tests cover burst"],"depends_on":[],"writes":["src/bucket.ts"]},
          {"id":"t2","title":"middleware","tier":"light","difficulty":2,"risk":1,"acceptance":["429 after limit, asserted in an integration test"],"depends_on":["t1"],"writes":["src/middleware.ts"]},
          {"id":"t3","title":"throttle metrics","tier":"light","difficulty":2,"risk":1,"acceptance":["counter increments on a throttled request"],"depends_on":["t1"],"writes":["src/metrics.ts"]}],
 "rejected":[{"split":"per-route","reason":"duplicates the bucket"}],
 "coverage":{"claim":"complete","unaddressed":[]},
 "fog":[]}
J
}
echo
echo "== priest-ripper: the split validator =="
good_dec
expect "a well-formed split passes"                "0" "$(rc "$DEC" --check "$W/d.json")"
expect "  ...and says explicitly it is NOT an approval" "1" "$(saw 'NOT AN APPROVAL')"

# The silent failure this stage exists to catch.
good_dec; jq '.coverage={"claim":"complete","unaddressed":["metrics"]}' "$W/d.json" > "$W/t" && mv "$W/t" "$W/d.json"
expect "complete-with-unaddressed is refused"      "2" "$(rc "$DEC" --check "$W/d.json")"
good_dec; jq '.coverage={"claim":"partial","unaddressed":["metrics"]}' "$W/d.json" > "$W/t" && mv "$W/t" "$W/d.json"
expect "partial-with-unaddressed is ALLOWED"       "0" "$(rc "$DEC" --check "$W/d.json")"

good_dec; jq '.tasks[0].tier="heavy"' "$W/d.json" > "$W/t" && mv "$W/t" "$W/d.json"
expect "a heavy child is a split failure"          "2" "$(rc "$DEC" --check "$W/d.json")"

good_dec; jq '.tasks[0].acceptance=["works correctly"]' "$W/d.json" > "$W/t" && mv "$W/t" "$W/d.json"
expect "an unverifiable criterion is refused"      "2" "$(rc "$DEC" --check "$W/d.json")"
good_dec; jq '.tasks[0].acceptance=[]' "$W/d.json" > "$W/t" && mv "$W/t" "$W/d.json"
expect "no criteria at all is refused"             "2" "$(rc "$DEC" --check "$W/d.json")"

# Graph integrity. The cycle case is the one that deadlocks rather than errors.
good_dec; jq '.tasks[0].depends_on=["t2"]' "$W/d.json" > "$W/t" && mv "$W/t" "$W/d.json"
expect "a dependency cycle is refused"             "2" "$(rc "$DEC" --check "$W/d.json")"
expect "  ...and names the tasks in it"            "1" "$(saw 'cycle among: t1, t2')"
good_dec; jq '.tasks[0].depends_on=["t9"]' "$W/d.json" > "$W/t" && mv "$W/t" "$W/d.json"
expect "an edge to a nonexistent task is refused"  "2" "$(rc "$DEC" --check "$W/d.json")"
good_dec; jq '.tasks[0].depends_on=["t1"]' "$W/d.json" > "$W/t" && mv "$W/t" "$W/d.json"
expect "a self-dependency is refused"              "2" "$(rc "$DEC" --check "$W/d.json")"

# THE FALSE-CLEAN REGRESSION. The cycle check first shipped reading "acyclic"
# while jq errored underneath it — the exact silent pass this repo's rules are
# written against. A broken graph must fail the check, never satisfy it.
good_dec; jq '.tasks=[{"id":"t1","title":"x","tier":"light","difficulty":1,"risk":0,"acceptance":["a test passes"],"depends_on":"not-an-array"}]' "$W/d.json" > "$W/t" && mv "$W/t" "$W/d.json"
expect "a graph jq cannot read fails rather than passing" "2" "$(rc "$DEC" --check "$W/d.json")"
expect "  ...and never reports 'acyclic' on the way"      "0" "$(saw 'acyclic and fully resolved')"

# Sensitivity is inherited, never recomputed.
good_bundle; good_dec
expect "a split matching its bundle's sensitivity passes" "0" "$(rc "$DEC" --check "$W/d.json" --bundle "$W/b.json")"
jq '.sensitivity="local-only"' "$W/d.json" > "$W/t" && mv "$W/t" "$W/d.json"
expect "recomputed sensitivity is refused"         "2" "$(rc "$DEC" --check "$W/d.json" --bundle "$W/b.json")"
good_dec; jq '.tasks[0].context_refs=["f404"]' "$W/d.json" > "$W/t" && mv "$W/t" "$W/d.json"
expect "a context_ref absent from the bundle is refused" "2" "$(rc "$DEC" --check "$W/d.json" --bundle "$W/b.json")"

# --- the rule with no exception ----------------------------------------------
# Asserted against the SOURCE, because "there is no approve path" is a claim about
# what does not exist, and only reading the file can check it.
echo
echo "== the gate that has no exception rule =="
# The claim is that no approve PATH exists, so the assertion is against the argv
# parser rather than against the word: the file names `--approve` twice, in prose
# explaining why it is absent, and a grep for the string would fail on its own
# rationale — a guard someone deletes instead of satisfying.
expect "priest-decompose parses no --approve flag" "0" \
  "$(grep -cE '^[[:space:]]*--approve\)' "$DEC")"
rc "$DEC" --help >/dev/null
expect "  ...and its help says the absence is deliberate" "1" "$(saw 'NEVER approves')"
expect "an unknown --approve is rejected like any other" "1" "$(rc "$DEC" --approve "$W/d.json")"

# A stage must not write to the calibration corpus: rows that were never decisions
# would inflate the denominator of every agreement rate priest publishes.
expect "no stage appends to decisions.jsonl"      "0" \
  "$(grep -cE '>>[[:space:]]*.*decisions\.jsonl|priest_append_decision' "$CTX" "$DEC" | awk -F: '{s+=$NF} END{print s+0}')"

# --- egress -------------------------------------------------------------------
# The bundle must never leave the machine. Asserted rather than promised: the
# sender has no bundle path at all, and "there is currently no code doing this"
# decays into "there is now code doing this" without a test that notices.
#
# The envelope carries the USER'S OWN runs — one row per step, with its wall
# clock and token figure. A bundle carries other people's messages and ticket
# text, and no consent the user gave when configuring telemetry extends to that.
# This is the one rule in the pipeline whose breach cannot be walked back: sent
# is sent.
echo
echo "== egress: a bundle never reaches telemetry =="
SEND="$ROOT/bin/priest-send"
expect "priest-send reads no context bundle" "0" \
  "$(grep -cE 'context-bundle|context_bundle|--bundle|priest-context' "$SEND")"
expect "priest-send reads only the metrics store" "0" \
  "$(grep -cE 'priest-report|findings|decisions\.jsonl|retro\.jsonl' "$SEND")"
# The stage validators must not be reachable from the sender either — a helper
# that "just validates" is one import away from being a helper that reads.
expect "the sender does not source a stage validator" "0" \
  "$(grep -cE 'priest-decompose|priest-context' "$SEND")"
# Exactly one file may open a socket, and it must be the sender a human runs.
expect "exactly one file reaches the network" "1" \
  "$(grep -lE '(^|[^[:alnum:]_])(curl|wget)([^[:alnum:]_]|$)' "$ROOT"/bin/* "$ROOT"/lib/*.sh 2>/dev/null | wc -l | tr -d ' ')"
expect "...and it is priest-send" "bin/priest-send" \
  "$(cd "$ROOT" && grep -lE '(^|[^[:alnum:]_])(curl|wget)([^[:alnum:]_]|$)' bin/* lib/*.sh 2>/dev/null)"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
