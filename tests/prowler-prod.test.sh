#!/usr/bin/env bash
# prowler-prod.test.sh — the priest-prowler prod rung: read-only default, the
# once-per-repo test-account question, credentials as references only, and the
# "merged, prod not verified" notice that re-enters it.
#
#   1. a check needing a login or a write is `not-assessable: needs test account`,
#      and a prod rung saying so is a valid report;
#   2. `prowler_prod_account` accepts only a reference — a literal credential is
#      refused and nothing is written;
#   3. a decline is recorded per repo and reads back as `declined`;
#   4. priest-pending reports a merged, unverified prod rung — from a worktree too,
#      under --quiet — and nothing else; a malformed record is skipped, exit 0;
#   5. /priest-resume lists those rows and re-enters the prod rung;
#   6. SETTINGS.md documents the key.
# What it cannot hold: that the prowler, a model, asks only on `ask` and never
# signs in without an account. references/prod.md states it; review holds the rest.
#
# Usage: bash tests/prowler-prod.test.sh

set -uo pipefail

: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
CONFIG="$REPO/bin/priest-config"
PENDING="$REPO/bin/priest-pending"
PROD="$REPO/skills/priest-prowler/references/prod.md"
PROWLER="$REPO/skills/priest-prowler/SKILL.md"
RESUME="$REPO/skills/priest-resume/SKILL.md"
SETTINGS="$REPO/docs/SETTINGS.md"
SCHEMA="$REPO/lib/schema/prowler-report.schema.json"
pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }
finish() { printf '\n%d passed, %d failed\n' "$pass" "$fail"; [ "$fail" -eq 0 ]; exit $?; }
has() { # <label> <file> <fixed string>
  if grep -qF -- "$3" "$2"; then ok "$1"; else bad "$1 — $(basename "$2") lacks: $3"; fi
}

command -v jq  >/dev/null 2>&1 || { echo "SKIP: jq not installed";  exit 77; }
command -v git >/dev/null 2>&1 || { echo "SKIP: git not installed"; exit 77; }
[ -f "$PROD" ] || { bad "skills/priest-prowler/references/prod.md is missing"; finish; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
export PRIEST_CONFIG="$TMP/global.json"
unset PRIEST_PROWLER_PROD_ACCOUNT

# --- 1. read-only default: login/write checks are not-assessable ------------
has "prod is public, logged out and read-only by default" "$PROD" "public, logged out, strictly read-only"
has "a login or write check names its reason"            "$PROD" "not-assessable: needs test account"
has "an unresolved reference is not-assessable too"      "$PROD" "not resolve"
has "the prowler skill points at the prod rung contract"  "$PROWLER" "references/prod.md"
[ "$(jq -c '.["$defs"].rung.properties.rung.enum' "$SCHEMA")" = '["local","preview","prod"]' ] \
  && ok "the report schema admits a prod rung" \
  || bad "rung enum is $(jq -c '.["$defs"].rung.properties.rung.enum' "$SCHEMA")"
# A whole prod rung with no account, checked against $defs/rung: every required key
# present, no key the schema does not declare (rung, modes, each mode, teardown),
# every enum value admitted, and the rung's own allOf rules honoured. There is no
# JSON Schema validator in this repo's dependencies, so this walks the parts of the
# schema the fixture touches rather than claiming full validation.
NA='{"verdict":"not-assessable","reason":"not-assessable: needs test account","flows":[],"findings":[]}'
FIX="$(jq -n -c --argjson m "$NA" '{rung:"prod",target:"https://example.test/",build:null,reached:true,
  modes:{delivery:$m,regression:$m,smoke:$m},ledger:[],
  teardown:{verified:true,leftovers:0,processes_stopped:true},verdict:"not-assessable"}')"
jq -e --argjson f "$FIX" '
  .["$defs"] as $d
  | def fits($obj; $def): ($def.required - ($obj | keys)) == [] and (($obj | keys) - ($def.properties | keys)) == [];
    fits($f; $d.rung)
  and ($d.rung.properties.rung.enum | index($f.rung)) != null
  and ($d.verdict.enum | index($f.verdict)) != null
  and fits($f.modes; $d.rung.properties.modes)
  and ([$f.modes[] | . as $m | fits($m; $d.mode) and (($d.verdict.enum | index($m.verdict)) != null)] | all)
  and fits($f.teardown; $d.rung.properties.teardown)
  and ($f.modes.delivery.reason | type) as $t | ($d.mode.properties.reason.type | index($t)) != null
' "$SCHEMA" >/dev/null \
  && ok "a prod rung reporting not-assessable: needs test account fits the schema" \
  || bad "the schema does not admit a prod rung with the needs-test-account reason"
BADFIX="$(jq -c '.rung = "production"' <<<"$FIX")"
jq -e --argjson f "$BADFIX" '(.["$defs"].rung.properties.rung.enum | index($f.rung)) == null' "$SCHEMA" >/dev/null \
  && ok "…and the same check refuses a rung the schema does not name" || bad "the check admits any rung name"

# --- 2. credentials only as a reference -------------------------------------
[ "$("$CONFIG" get prowler_prod_account)" = "ask" ] && ok "the default is ask" \
  || bad "default is $("$CONFIG" get prowler_prod_account)"
for lit in 'hunter2' 'p@ss w0rd' 'env:' 'env:has space' 'keychain:' 'env:$(id)' 'user:secret'; do
  out="$("$CONFIG" set prowler_prod_account "$lit" 2>&1)"; rc=$?
  if [ "$rc" -ne 0 ] && [ ! -f "$PRIEST_CONFIG" ]; then ok "refused and wrote nothing: [$lit]"
  else bad "accepted a non-reference [$lit] (rc $rc)"; fi
  case "$out" in *"$lit"*) [ -n "${lit#*:}" ] && bad "the refusal echoed the rejected value [$lit]" ;; esac
done
for ref in 'env:PROD_QA_ACCOUNT' 'keychain:acme.prod-qa' 'declined' 'ask'; do
  "$CONFIG" set prowler_prod_account "$ref" >/dev/null 2>&1 && [ "$("$CONFIG" get prowler_prod_account)" = "$ref" ] \
    && ok "accepted the reference [$ref]" || bad "refused the reference [$ref]"
done
rm -f "$PRIEST_CONFIG"

# --- 3. asked once per repo; a decline is recorded per repo -----------------
R="$TMP/repo"; mkdir -p "$R"
"$CONFIG" set prowler_prod_account declined --repo "$R" >/dev/null 2>&1
[ "$(jq -r .prowler_prod_account "$R/.priest.json" 2>/dev/null)" = "declined" ] \
  && ok "a decline is written to the repo's .priest.json" || bad "the decline is not in $R/.priest.json"
[ ! -f "$PRIEST_CONFIG" ] && ok "…and not to the global config" || bad "the decline leaked into the global config"
[ "$("$CONFIG" get prowler_prod_account --repo "$R")" = "declined" ] \
  && ok "the repo reads declined back" || bad "the repo does not read declined"
[ "$("$CONFIG" get prowler_prod_account)" = "ask" ] \
  && ok "another repo is still asked" || bad "a decline in one repo silenced every repo"
"$CONFIG" set prowler_prod_account ask --repo "$R" >/dev/null 2>&1
[ "$("$CONFIG" get prowler_prod_account --repo "$R")" = "ask" ] \
  && ok "set … ask re-arms the question" || bad "set ask did not re-arm"
has "the rung asks only while the value is ask"   "$PROD" "Ask only while the value is \`ask\`"
has "a decline is not re-asked"                    "$PROD" "A decline is recorded and is not re-asked"
has "the re-ask command is named"                  "$PROD" "priest-config set prowler_prod_account ask"
has "silence records declined, never a guess"      "$PROD" "An unanswered question records \`declined\`"

# --- 4. priest-pending: merged, prod not verified ---------------------------
g() { git -C "$1" -c user.email=t@t -c user.name=t "${@:2}"; }
C="$TMP/clone"; git init -q -b main "$C"
g "$C" commit -q --allow-empty -m base
g "$C" switch -q -c feat/change
g "$C" commit -q --allow-empty -m change
SHA="$(git -C "$C" rev-parse HEAD)"
g "$C" switch -q main
arm() { # <run-id> <status> [commit]
  mkdir -p "$C/.priest/prowler/$1"
  printf '{"schema_version":1,"run_id":"%s","branch":"feat/change","commit":"%s","prod_url":"https://example.test/","status":"%s","armed_at":"2026-01-01T00:00:00Z"}' \
    "$1" "${3:-$SHA}" "$2" > "$C/.priest/prowler/$1/prod.json"
}
arm r-pending pending
arm r-done done
q() { OUT="$("$PENDING" --repo "$1" --quiet 2>"$TMP/err")"; RC=$?; }

q "$C"
[ "$RC" -eq 0 ] && [ -z "$OUT" ] && ok "an unmerged prod rung is not reported" \
  || bad "unmerged: rc $RC, out [$OUT]"
g "$C" merge -q --ff-only feat/change
q "$C"
case "$OUT" in *"merged, prod not verified"*) ok "a merged, unverified prod rung is reported under --quiet" ;;
               *) bad "merged rung not reported: rc $RC [$OUT]" ;; esac
[ "$RC" -eq 0 ] && ok "…at exit 0" || bad "exit $RC"
case "$OUT" in *r-done*) bad "a done prod rung was reported" ;; *) ok "a done prod rung is not reported" ;; esac
g "$C" worktree add -q "$TMP/wt" -b side
q "$TMP/wt"
case "$OUT" in *"merged, prod not verified"*) ok "a worktree's notice reads the primary checkout's record" ;;
               *) bad "from a worktree: [$OUT]" ;; esac
J="$("$PENDING" --repo "$C" --prod-json 2>/dev/null)"
[ "$(printf '%s' "$J" | jq -r '[.[] | .run_id] | join(",")')" = "r-pending" ] \
  && ok "--prod-json emits the owed rung" || bad "--prod-json: $J"
printf '%s' "$J" | jq -e '.[0] | .commit and .branch and .repo and (.status == "merged, prod not verified")' >/dev/null \
  && ok "…with what re-entry needs" || bad "--prod-json row lacks fields: $J"
JJ="$("$PENDING" --repo "$C" --json 2>/dev/null)"
[ "$JJ" = "[]" ] && ok "--json keeps its escalation-only shape" || bad "--json changed: $JJ"
arm r-bad pending '--output=/tmp/x'
mkdir -p "$C/.priest/prowler/r-junk"; printf 'not json' > "$C/.priest/prowler/r-junk/prod.json"
q "$C"
[ "$RC" -eq 0 ] && ok "malformed records do not fail the notice" || bad "exit $RC on malformed records"
grep -q 'r-bad/prod.json' "$TMP/err" && grep -q 'r-junk/prod.json' "$TMP/err" \
  && ok "…and each is named on stderr" || bad "stderr: $(cat "$TMP/err")"
case "$OUT" in *r-bad*|*output=*) bad "an unsafe commit field reached the output" ;; *) ok "an unsafe commit field is never used" ;; esac
N="$TMP/nodefault"; git init -q -b trunk "$N"; g "$N" commit -q --allow-empty -m x
mkdir -p "$N/.priest/prowler/r"; cp "$C/.priest/prowler/r-pending/prod.json" "$N/.priest/prowler/r/"
q "$N"
[ "$RC" -eq 0 ] && [ -z "$OUT" ] && grep -q 'no default branch' "$TMP/err" \
  && ok "no resolvable default branch: silent, said on stderr, exit 0" || bad "no default branch: rc $RC [$OUT]"
( cd "$REPO" && git diff --quiet HEAD -- hooks/ ) 2>/dev/null && [ -z "$(cd "$REPO" && git status --porcelain -- hooks/)" ] \
  && ok "no hook was added or changed — the notice rides the existing SessionStart trigger" \
  || bad "hooks/ changed"
has "nothing polls, and the doc says so" "$PROD" "on a timer"

# --- 5. /priest-resume re-enters the prod rung ------------------------------
has "resume reads the owed rungs"            "$RESUME" "priest-pending --repo <clone> --prod-json"
has "resume invokes the prowler prod rung"   "$RESUME" "\`priest-prowler\` for the **prod** rung"
has "resume labels the row"                  "$RESUME" "merged, prod not verified"

# --- 6. the setting is documented --------------------------------------------
has "SETTINGS.md carries the key" "$SETTINGS" "| \`prowler_prod_account\` |"

finish
