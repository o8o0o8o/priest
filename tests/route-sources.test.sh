#!/usr/bin/env bash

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

# Tests for bin/priest-route-sources — source routing logic

set -u

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN="$HERE/../bin"
MANIFEST="$HERE/../.claude/sources-manifest.json"

# Colorized output
pass() { printf '  ✓ %s\n' "$1"; ((PASS++)) || true; }
fail() { printf '  ✗ %s\n' "$1"; ((FAIL++)) || true; }

PASS=0 FAIL=0

echo "=== Testing priest-route-sources ==="

# Test 1: Route a task about priest-crusher to priest-crusher-plugin source
result=$("$BIN/priest-route-sources" --manifest "$MANIFEST" "Fix priest-crusher workflow" --json)
sources=$(echo "$result" | jq -r '.sources | join(",")')
if [[ "$sources" == "main-repo,priest-crusher-plugin" ]]; then
  pass "priest-crusher task routes to priest-crusher-plugin"
else
  fail "priest-crusher task should route to priest-crusher-plugin, got: $sources"
fi

# Test 2: Route a task about bugs to issues source
result=$("$BIN/priest-route-sources" --manifest "$MANIFEST" "Check for bugs in the code" --json)
sources=$(echo "$result" | jq -r '.sources | join(",")')
if [[ "$sources" =~ "feedback-issues" ]]; then
  pass "bug task routes to feedback-issues"
else
  fail "bug task should route to feedback-issues, got: $sources"
fi

# Test 3: Route a task about priest to main-repo
result=$("$BIN/priest-route-sources" --manifest "$MANIFEST" "Improve priest dispatcher" --json)
sources=$(echo "$result" | jq -r '.sources | join(",")')
if [[ "$sources" == "main-repo" ]]; then
  pass "priest task routes to main-repo only"
else
  fail "priest task should route to main-repo, got: $sources"
fi

# Test 4: Route a task with no pattern match to fallback
result=$("$BIN/priest-route-sources" --manifest "$MANIFEST" "Some random task about nothing" --json)
pattern=$(echo "$result" | jq -r '.pattern_matched')
if [[ "$pattern" == "none" ]]; then
  pass "unmatch task uses fallback pattern"
else
  fail "unmatched task should use fallback, got pattern: $pattern"
fi

# Test 5: Routing is deterministic
task="Fix bug in crushing phase"
result1=$("$BIN/priest-route-sources" --manifest "$MANIFEST" "$task" --json)
result2=$("$BIN/priest-route-sources" --manifest "$MANIFEST" "$task" --json)
if [[ "$result1" == "$result2" ]]; then
  pass "routing is deterministic"
else
  fail "same task should route identically"
fi

# Test 6: Case insensitivity
result_upper=$("$BIN/priest-route-sources" --manifest "$MANIFEST" "CRUSHER WORKFLOW" --json)
result_lower=$("$BIN/priest-route-sources" --manifest "$MANIFEST" "priest-crusher workflow" --json)
if [[ "$(echo "$result_upper" | jq .sources)" == "$(echo "$result_lower" | jq .sources)" ]]; then
  pass "routing is case-insensitive"
else
  fail "routing should be case-insensitive"
fi

# Test 7: Reason field is populated
result=$("$BIN/priest-route-sources" --manifest "$MANIFEST" "Fix priest-crusher bug" --json)
reason=$(echo "$result" | jq -r '.reason')
if [[ -n "$reason" && "$reason" != "null" ]]; then
  pass "reason field is populated"
else
  fail "reason field should be populated, got: $reason"
fi

# Test 8: Primary profile is determined
result=$("$BIN/priest-route-sources" --manifest "$MANIFEST" "Check Slack for feedback" --json)
profile=$(echo "$result" | jq -r '.primary_profile')
if [[ "$profile" != "null" && -n "$profile" ]]; then
  pass "primary_profile is determined"
else
  fail "primary_profile should be set, got: $profile"
fi


# --- the routed profile is the profile that was chosen ----------------------
#
# `primary_profile` was the literal "local" on both branches, so a task routed to
# `feedback-issues` and `team-slack` — both `acme` — still reported `local`. That
# is not a cosmetic field: `priest-context --require-profile` exits 3 on a
# mismatch, so a bundle gathered under one profile was validated against another.
#
# Test 8 above is why this needed adding rather than tightening: it asserts the
# field is non-null, which the hardcoded literal satisfied. A field that is
# "determined" is not a field that is right.

# Test 9: a task routed to acme sources reports the acme profile
result=$("$BIN/priest-route-sources" --manifest "$MANIFEST" "triage the feedback issues" --json)
sources=$(echo "$result" | jq -r '.sources | join(",")')
profile=$(echo "$result" | jq -r '.primary_profile')
if [[ "$sources" =~ "feedback-issues" && "$profile" == "acme" ]]; then
  pass "sources carrying the acme profile route as acme (got: $profile)"
else
  fail "acme sources should route as acme, got profile=$profile sources=$sources"
fi

# Test 10: the profile each routed source actually carries, checked against the
# manifest rather than against a value written here — so the assertion follows a
# manifest edit instead of pinning today's vocabulary.
ids=$(echo "$result" | jq -r '.sources[]')
want=""
for id in $ids; do
  p=$(jq -r --arg i "$id" '.sources[] | select(.id == $i) | .profile // "local"' "$MANIFEST")
  reach=$(jq -r --arg p "$p" '.profiles[$p].can_reach_external // false' "$MANIFEST")
  [ "$reach" = "true" ] && want="$p"
done
[ -n "$want" ] || want=$(jq -r --arg i "$(echo "$ids" | head -1)" \
  '.sources[] | select(.id == $i) | .profile // "local"' "$MANIFEST")
if [[ "$profile" == "$want" ]]; then
  pass "the reported profile is the widest one the routed sources carry ($want)"
else
  fail "profile should be $want for these sources, got $profile"
fi

# Test 11: a purely local routing still reports local — the control, without
# which "always report acme" would pass Test 9.
result=$("$BIN/priest-route-sources" --manifest "$MANIFEST" "Improve priest dispatcher" --json)
profile=$(echo "$result" | jq -r '.primary_profile')
if [[ "$profile" == "local" ]]; then
  pass "local-only sources still route as local"
else
  fail "local-only sources should route as local, got: $profile"
fi

# Test 12: a manifest declaring NO profiles still answers local, so the fix
# cannot change the reading on a machine that has configured none.
NOPROF="$(mktemp)"
jq 'del(.profiles) | .sources = [(.sources[] | del(.profile))]' "$MANIFEST" > "$NOPROF"
result=$("$BIN/priest-route-sources" --manifest "$NOPROF" "triage the feedback issues" --json)
profile=$(echo "$result" | jq -r '.primary_profile')
if [[ "$profile" == "local" ]]; then
  pass "a manifest with no profiles configured still routes as local"
else
  fail "no profiles should still mean local, got: $profile"
fi

# Test 13: and priest-context --require-profile local still validates a bundle
# under that reading — the half of the criterion that is about not breaking this
# machine, asserted rather than assumed.
# A bundle the validator actually accepts. The first version of this fixture was
# malformed and failed at exit 2 — the MALFORMED code, not the profile-mismatch
# code 3 — while the validator was in fact reporting `ok profile "local"
# matches`. A fixture that fails for its own reasons proves nothing about the
# thing under test, and reads exactly like the thing under test failing.
BUNDLE="$(mktemp)"
printf '%s\n' '{"schema_version":1,"profile":"local","task":"t",
  "gathered_at":"2026-01-01T00:00:00Z","sensitivity":"local-only",
  "sources":[],"findings":[],
  "gaps":["nothing was gathered: this bundle exists to exercise the profile check"]}' > "$BUNDLE"
if "$BIN/priest-context" --validate "$BUNDLE" --require-profile local >/dev/null 2>&1; then
  pass "priest-context --require-profile local still validates"
else
  rc=$?
  fail "a local bundle no longer validates under --require-profile local (exit $rc)"
fi
rm -f "$NOPROF" "$BUNDLE"

# --- routing another clone must not inherit priest's own vocabulary ---------
#
# The default was `$HERE/../.claude/sources-manifest.json` — the manifest priest
# ships — so routing a clone with none of its own answered with PRIEST's sources:
# `main-repo`, `priest-crusher-plugin`, priest's own team channels. priest-lurker would then go
# and read them. A routing answer naming sources the caller does not have is not
# a fallback; it is a wrong answer wearing priest's identity.
OTHER="$(mktemp -d)"
mkdir -p "$OTHER/.claude"
out=$(cd "$OTHER" && "$BIN/priest-route-sources" "Improve priest dispatcher" --json 2>&1); rc=$?
if [ "$rc" -ne 0 ]; then
  pass "routing a clone with no manifest is refused (exit $rc)"
else
  fail "a clone with no manifest was routed anyway: $out"
fi
case "$out" in
  *main-repo*|*priest-crusher-plugin*)
    fail "the refusal leaked priest's own source vocabulary: $out" ;;
  *"$OTHER"*)
    pass "…and the message names the manifest it looked for, in the caller's clone" ;;
  *)
    fail "the message names neither the path nor a source: $out" ;;
esac
# The control: give that clone a manifest of its own and it routes against it.
jq '.sources = [{"id":"their-repo","type":"git","scope":"local","profile":"local"}]
    | .routing = {"patterns":[{"match":"(?i)anything","sources":["their-repo"],"reason":"theirs"}],
                  "fallback":["their-repo"]}' "$MANIFEST" > "$OTHER/.claude/sources-manifest.json"
out=$(cd "$OTHER" && "$BIN/priest-route-sources" "anything at all" --json 2>&1)
if [ "$(echo "$out" | jq -r '.sources | join(",")')" = "their-repo" ]; then
  pass "…and a clone with its own manifest routes against that one"
else
  fail "a clone with its own manifest did not use it: $out"
fi
rm -rf "$OTHER"

# --- the lurker-start step survives the refusal --------------------------------
# `--quiet` with no manifest must stay a refusal (non-zero, empty stdout), and the
# stage step lifted verbatim from stage-lurker.md must still complete on it.
NOMAN="$(mktemp -d)"; git -C "$NOMAN" init -q
out=$(cd "$NOMAN" && "$BIN/priest-route-sources" "anything" --quiet 2>/dev/null); rc=$?
if [ "$rc" -ne 0 ] && [ -z "$out" ]; then
  pass "--quiet with no manifest exits non-zero with empty stdout"
else
  fail "--quiet with no manifest: exit $rc, stdout '$out'"
fi
STAGE_DOC="$HERE/../skills/priest/references/stage-lurker.md"
block=$(awk '/subagent-step:begin lurker-start/{f=1} f&&/^```bash$/{b=1;next} b&&/^```$/{exit} b' "$STAGE_DOC")
block=${block//bin\//$BIN/}
block=${block//<task>/anything}
out=$(cd "$NOMAN" && bash -c "$block" 2>&1); rc=$?
if [ "$rc" -eq 0 ] && [[ "$out" == *local-only* ]]; then
  pass "the lurker-start block completes with no manifest and names local-only sources"
else
  fail "the lurker-start block failed with no manifest (exit $rc): $out"
fi
mkdir "$NOMAN/.claude"; printf '{bad' > "$NOMAN/.claude/sources-manifest.json"
out=$(cd "$NOMAN" && bash -c "$block" 2>&1); rc=$?
if [ "$rc" -ne 0 ] && [[ "$out" != *local-only* ]]; then
  pass "the lurker-start block does not claim local-only for a malformed manifest"
else
  fail "a malformed manifest was reported as local-only (exit $rc): $out"
fi
rm -rf "$NOMAN"


# --- the clone is its git root, not the process working directory -----------
#
# The first fix for the manifest default anchored on `$PWD`, which refused from
# any subdirectory of a clone that DOES have a manifest — and a subdirectory is
# an ordinary place to run the installed command from.
SUBROOT="$(mktemp -d)"
mkdir -p "$SUBROOT/.claude" "$SUBROOT/docs/deep"
jq '.sources = [{"id":"only-here","type":"vcs","scope":"local","profile":"local"}]
    | .routing = {"patterns":[{"match":"(?i)dispatcher","sources":["only-here"],"reason":"theirs"}],
                  "fallback":["only-here"]}' "$MANIFEST" > "$SUBROOT/.claude/sources-manifest.json"
( cd "$SUBROOT" && git init -q . ) >/dev/null 2>&1
out=$(cd "$SUBROOT/docs/deep" && "$BIN/priest-route-sources" "Improve priest dispatcher" --json 2>&1); rc=$?
# `only-here` exists in no other manifest, so falling back to priest's own —
# which is what this assertion is here to catch — cannot produce it.
if [ "$rc" -eq 0 ] && [ "$(echo "$out" | jq -r '.sources | join(",")' 2>/dev/null)" = "only-here" ]; then
  pass "a subdirectory of the clone finds THAT clone's manifest"
else
  fail "routing from a subdirectory did not use the clone's own manifest (exit $rc): $out"
fi
rm -rf "$SUBROOT"

# --- an unknown profile is not quietly local --------------------------------
#
# reach() used to answer 0 for any profile absent from `.profiles`, so an
# undeclared profile LOST to a declared `local` — the understating direction the
# rule exists to close, arriving through a typo instead of a hardcoded literal.
GHOST="$(mktemp)"
jq '.profiles = {"local": {"can_reach_external": false}}
    | .sources = [{"id":"g","type":"git","scope":"local","profile":"ghost"},
                  {"id":"l","type":"git","scope":"local","profile":"local"}]
    | .routing = {"patterns":[{"match":"(?i)anything","sources":["g","l"],"reason":"both"}],
                  "fallback":["l"]}' "$MANIFEST" > "$GHOST"
profile=$("$BIN/priest-route-sources" --manifest "$GHOST" "anything at all" --json | jq -r '.primary_profile')
if [ "$profile" = "ghost" ]; then
  pass "a profile absent from .profiles is reported, not swallowed by local"
else
  fail "an undeclared profile should be reported, got: $profile"
fi

# …and a non-object sitting at .profiles.<name> — the shipped manifest has a
# STRING at .profiles.description — must not error the program into refusing.
STR="$(mktemp)"
jq '.profiles = {"local": {"can_reach_external": false}, "description": "not a profile"}
    | .sources = [{"id":"d","type":"git","scope":"local","profile":"description"}]
    | .routing = {"patterns":[{"match":"(?i)anything","sources":["d"],"reason":"one"}],
                  "fallback":["d"]}' "$MANIFEST" > "$STR"
out=$("$BIN/priest-route-sources" --manifest "$STR" "anything at all" --json 2>&1); rc=$?
if [ "$rc" -eq 0 ] && [ "$(echo "$out" | jq -r '.primary_profile')" = "description" ]; then
  pass "a non-object at .profiles.<name> still routes instead of erroring"
else
  fail "a string-valued profile entry broke routing (exit $rc): $out"
fi
rm -f "$GHOST" "$STR"


# …and a typo beside a real external profile must not rename the answer. Both
# reach externally under the rule above — the undeclared one because it is
# unknown — so without a declaredness tie-break the alphabetically-later typo
# wins and the routed profile names a profile nobody configured.
MIX="$(mktemp)"
jq '.profiles = {"local":{"can_reach_external":false},"acme":{"can_reach_external":true}}
    | .sources = [{"id":"g","type":"vcs","scope":"local","profile":"typo-acme"},
                  {"id":"a","type":"vcs","scope":"local","profile":"acme"}]
    | .routing = {"patterns":[{"match":"(?i)zz","sources":["g","a"],"reason":"r"}],
                  "fallback":["a"]}' "$MANIFEST" > "$MIX"
profile=$("$BIN/priest-route-sources" --manifest "$MIX" "zz task" --json | jq -r '.primary_profile')
if [ "$profile" = "acme" ]; then
  pass "a declared profile outranks an undeclared one that reaches as far"
else
  fail "the declared profile should win the tie, got: $profile"
fi
rm -f "$MIX"

echo ""
echo "Tests passed: $PASS"
[ "$FAIL" -gt 0 ] && echo "Tests failed: $FAIL" && exit 1 || exit 0
