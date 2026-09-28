#!/usr/bin/env bash
# priest-lurker.test.sh — test the context gathering stage
#
# Tests the priest-lurker skill end-to-end: gather context, build a valid bundle,
# validate it with priest-context.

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
LIB="$ROOT/lib/priest-lib.sh"

pass=0; fail=0

W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT

expect() {
  if [ "$2" = "$3" ]; then
    printf 'ok   %s (%s)\n' "$1" "$3"
    pass=$((pass+1))
  else
    printf 'FAIL %s\n  want %s\n  got  %s\n' "$1" "$2" "$3"
    fail=$((fail+1))
  fi
}

rc() { "$@" > "$W/out" 2>&1; printf '%s' "$?"; }
saw() { grep -c "$1" "$W/out" | head -1; }
output() { cat "$W/out"; }

# Test that priest-context exists and is executable
[ -x "$CTX" ] || { echo "FATAL: $CTX not found"; exit 1; }
[ -f "$LIB" ] || { echo "FATAL: $LIB not found"; exit 1; }

echo "== priest-lurker: stage 1 of the priest pipeline =="
echo ""

# --- Profiles ----------------------------------------------------------------
echo "Profiles and scope:"

# No default profile
expect "priest-context --profiles exits 0" "0" "$(rc "$CTX" --profiles)"
expect "  and says no profiles exist" "1" "$(saw 'No profiles')"

# Create a test profile
mkdir -p "$W/profiles"
cat > "$W/profiles/test.json" <<'P'
{"profile":"test","sources":[{"id":"test-git","kind":"git"},{"id":"test-local","kind":"prior-art"}]}
P
expect "a valid profile is readable" "0" "$(PRIEST_PROFILE_DIR="$W/profiles" rc "$CTX" --profiles)"
expect "  and lists it" "1" "$(PRIEST_PROFILE_DIR="$W/profiles" saw 'test')"

# Create an invalid profile
echo "not json" > "$W/profiles/bad.json"
expect "an invalid profile is reported" "0" "$(PRIEST_PROFILE_DIR="$W/profiles" rc "$CTX" --profiles)"
expect "  with UNREADABLE marker" "1" "$(PRIEST_PROFILE_DIR="$W/profiles" saw 'UNREADABLE')"

echo ""

# --- Sources ------------------------------------------------------------------
echo "Source discovery:"

# Local sources without repo
expect "sources without --repo shows unconfigured git" "0" "$(rc "$CTX" --sources)"
expect "  git status is unconfigured" "1" "$(saw 'unconfigured')"

# Local sources with valid repo
expect "sources with --repo shows git ok" "0" "$(rc "$CTX" --sources --repo "$ROOT")"
expect "  git status is ok" "1" "$(saw 'git.*ok')"

# External sources from test profile
expect "sources with profile lists declared sources" "0" \
  "$(PRIEST_PROFILE_DIR="$W/profiles" rc "$CTX" --sources --profile test)"
expect "  and lists git and prior-art" "2" \
  "$(PRIEST_PROFILE_DIR="$W/profiles" grep -c 'test-git\|test-local' "$W/out")"

echo ""

# --- Bundle validation -------------------------------------------------------
echo "Bundle validation:"

# Valid minimal bundle
cat > "$W/bundle.json" <<'B'
{
  "schema_version": 1,
  "profile": "test",
  "task": "fix the auth bug",
  "gathered_at": "2026-08-27T10:00:00Z",
  "sensitivity": "local-only",
  "sources": [
    {"id": "git", "kind": "git", "status": "ok", "item_count": 3}
  ],
  "findings": [
    {"id": "f1", "source_id": "git", "claim": "bug was in handler.go", "provenance": "a1b2c3d4", "confidence": "quoted"}
  ],
  "gaps": ["no access to Slack to check for context"]
}
B

expect "a valid minimal bundle passes" "0" "$(rc "$CTX" --validate "$W/bundle.json")"
expect "  and says bundle is valid" "1" "$(saw 'valid')"

# Test each required field
for field in schema_version profile task gathered_at sensitivity sources findings gaps; do
  cat > "$W/b.json" <"$W/bundle.json"
  jq "del(.$field)" "$W/bundle.json" > "$W/b.json"
  expect "missing $field is rejected" "2" "$(rc "$CTX" --validate "$W/b.json")"
done

# Invalid schema version
jq '.schema_version=2' "$W/bundle.json" > "$W/b.json"
expect "schema_version 2 is rejected" "2" "$(rc "$CTX" --validate "$W/b.json")"

# Invalid profile (not a slug)
jq '.profile="My Profile"' "$W/bundle.json" > "$W/b.json"
expect "invalid profile slug is rejected" "2" "$(rc "$CTX" --validate "$W/b.json")"

# Invalid sensitivity
jq '.sensitivity="top-secret"' "$W/bundle.json" > "$W/b.json"
expect "invalid sensitivity is rejected" "2" "$(rc "$CTX" --validate "$W/b.json")"

echo ""

# --- Provenance (obligation 3) -----------------------------------------------
echo "Provenance validation (obligation 3):"

# Finding with no source_id
jq '.findings[0].source_id=""' "$W/bundle.json" > "$W/b.json"
expect "finding with no source_id is rejected" "2" "$(rc "$CTX" --validate "$W/b.json")"

# Finding citing undeclared source
jq '.findings[0].source_id="unknown"' "$W/bundle.json" > "$W/b.json"
expect "finding citing unknown source is rejected" "2" "$(rc "$CTX" --validate "$W/b.json")"

# Finding with no provenance
jq '.findings[0].provenance=""' "$W/bundle.json" > "$W/b.json"
expect "finding with no provenance is rejected" "2" "$(rc "$CTX" --validate "$W/b.json")"

# Finding with short provenance
jq '.findings[0].provenance="https://slack.com/archives/C123/p456"' "$W/bundle.json" > "$W/b.json"
expect "finding with full provenance passes" "0" "$(rc "$CTX" --validate "$W/b.json")"

echo ""

# --- Sensitivity vs content --------------------------------------------------
echo "Sensitivity rules (obligation 4):"

# Local-only with external source
jq '.sensitivity="local-only" | .sources[0].kind="slack"' "$W/bundle.json" > "$W/b.json"
expect "local-only + external source is rejected" "2" "$(rc "$CTX" --validate "$W/b.json")"
expect "  and names the external source" "1" "$(saw 'slack')"

# A non-string kind is external, as the base IN() check had it: jq's index()
# on an array is a subsequence match, so ["git"] must not pass as internal.
jq '.sensitivity="local-only" | .sources[0].kind=["git"]' "$W/bundle.json" > "$W/b.json"
expect "local-only + array kind [\"git\"] is rejected" "2" "$(rc "$CTX" --validate "$W/b.json")"
expect "  and says external sources are present" "1" "$(saw 'external sources are present')"

# Identified with only local sources passes
jq '.sensitivity="identified" | .sources[0].kind="git"' "$W/bundle.json" > "$W/b.json"
expect "identified + local sources is allowed" "0" "$(rc "$CTX" --validate "$W/b.json")"

echo ""

# --- Completeness trap (both empty lists) -----------------------------------
echo "Completeness checks:"

# Both findings and gaps empty = claims perfect read that found nothing
jq '.findings=[] | .gaps=[]' "$W/bundle.json" > "$W/b.json"
expect "empty findings + empty gaps is rejected" "2" "$(rc "$CTX" --validate "$W/b.json")"
expect "  and explains the trap" "1" "$(saw 'complete read')"

# Empty findings but gaps named = honest
jq '.findings=[] | .gaps=["access denied"]' "$W/bundle.json" > "$W/b.json"
expect "empty findings + named gaps is allowed" "0" "$(rc "$CTX" --validate "$W/b.json")"

# Findings but no gaps = may be honest
jq '.findings=[{"id":"f1","source_id":"git","claim":"x","provenance":"y","confidence":"quoted"}] | .gaps=[]' "$W/bundle.json" > "$W/b.json"
expect "findings + empty gaps is allowed" "0" "$(rc "$CTX" --validate "$W/b.json")"

echo ""

# --- Profile guard (obligation 4b) ------------------------------------------
echo "Profile guard (cross-contamination prevention):"

# Matching profile
expect "matching profile passes" "0" "$(rc "$CTX" --validate "$W/bundle.json" --require-profile test)"
expect "  and reports match" "1" "$(saw 'ok.*profile.*test')"

# Mismatched profile exits 3 (not 2)
expect "mismatched profile exits 3" "3" "$(rc "$CTX" --validate "$W/bundle.json" --require-profile other)"
expect "  and says cross-contamination" "1" "$(saw 'cross-contamination')"

# Mismatch is checked after validity
jq '.findings[0].provenance=""' "$W/bundle.json" > "$W/b.json"
out="$(rc "$CTX" --validate "$W/b.json" --require-profile other)"
expect "malformed + mismatch still exits 3" "3" "$out"

echo ""

# --- Multi-source bundles ---------------------------------------------------
echo "Complex bundles:"

cat > "$W/bundle.json" <<'M'
{
  "schema_version": 1,
  "profile": "acme",
  "task": "add rate limiting to API",
  "gathered_at": "2026-08-27T10:00:00Z",
  "sensitivity": "identified",
  "sources": [
    {"id": "git", "kind": "git", "status": "ok", "item_count": 5},
    {"id": "prior", "kind": "prior-art", "status": "empty", "item_count": 0},
    {"id": "slack", "kind": "slack", "status": "ok", "item_count": 3},
    {"id": "jira", "kind": "jira", "status": "unconfigured"},
    {"id": "asana", "kind": "asana", "status": "unreachable", "detail": "auth expired"}
  ],
  "findings": [
    {"id": "f1", "source_id": "git", "claim": "limiter exists in main", "provenance": "a1b2c3d", "confidence": "quoted"},
    {"id": "f2", "source_id": "slack", "claim": "team discussed rate limits last week", "provenance": "https://slack.com/archives/C123/p456", "confidence": "quoted"},
    {"id": "f3", "source_id": "slack", "claim": "performance issue in production", "provenance": "https://slack.com/archives/C123/p789", "confidence": "inferred"}
  ],
  "gaps": [
    "could not reach Asana (auth expired)",
    "jira unconfigured on this machine",
    "no access to private incident channel"
  ]
}
M

expect "multi-source bundle with mixed statuses" "0" "$(rc "$CTX" --validate "$W/bundle.json")"
expect "  identifies unread sources" "1" "$(saw 'not evidence')"

echo ""

# --- Confidence levels -------------------------------------------------------
echo "Confidence marking (validated by schema):"

# Valid: quoted
jq '.findings[0].confidence="quoted"' "$W/bundle.json" > "$W/b.json"
expect "confidence:quoted is allowed" "0" "$(rc "$CTX" --validate "$W/b.json")"

# Valid: inferred
jq '.findings[0].confidence="inferred"' "$W/bundle.json" > "$W/b.json"
expect "confidence:inferred is allowed" "0" "$(rc "$CTX" --validate "$W/b.json")"

echo ""

# --- Summary -----------------------------------------------------------------
echo ""
if [ "$fail" -eq 0 ]; then
  printf '✓ All tests passed (%d)\n' "$pass"
  exit 0
else
  printf 'FAILED: %d/%d tests failed\n' "$fail" "$((pass + fail))"
  exit 1
fi
