#!/usr/bin/env bash
# decide.test.sh — bin/priest-decide, the gate-time capture path.
#
# This is the tool that turns a decision into a row something can later score,
# and its most important behaviour is a REFUSAL: a row recording only how a
# decision routed is unscoreable, and writing one is worse than writing nothing,
# because it counts toward the corpus size that gates promotion while
# contributing nothing to the agreement it is supposed to measure (R33).
#
# The suite therefore checks two directions everywhere: that the refusals fire,
# and that they do NOT fire on the rows where `outcome` already carries the
# recommendation. A tool that refused everything would pass a one-sided suite.
#
# Usage: bash tests/decide.test.sh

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


# Herestrings, not `printf | grep -q` — the pipeline is a SIGPIPE race under
# pipefail that reports a found string as missing. Same reasoning as
# tests/analyze.test.sh, and it was an intermittent red there before the fix.
HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
DECIDE="$REPO/bin/priest-decide"
pass=0; fail=0

ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

command -v jq     >/dev/null 2>&1 || { echo "SKIP: jq not installed";     exit 77; }
command -v shasum >/dev/null 2>&1 || { echo "SKIP: shasum not installed"; exit 77; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
LOG="$TMP/decisions.jsonl"

mk() { printf '%s' "$2" > "$TMP/$1.json"; }

# A surface per route, chosen so none depends on the state file's mtime — an
# age-dependent fixture would make this suite flaky on a slow machine.
mk mergegate '{"branch":"fix/a","phase":"handover","approved":true,"expected_next_action":"user-approval","gates":{"merge":{"required":true,"acked":false}}}'
mk planapproval '{"branch":"fix/b","phase":"define","approved":false,"expected_next_action":"user-approval","requirements":[{"id":"R1","text":"x","covered_by_acs":[1],"status":"pending"}],"history":[{"phase":"define-requirements","all_covered":true},{"phase":"define-disclaimer","result":"not-required"}]}'
mk budgetack '{"branch":"fix/c","phase":"review","approved":true,"expected_next_action":"user-approval","iteration":{"fix":0,"review":9},"effort":{"tier":"standard"},"settings":{"source":"/x"}}'
mk park '{"branch":"fix/d","phase":"gate-b","approved":true,"expected_next_action":"user-approval","gates":{"gate_b":{"passes":[{"n":1,"reopened":1,"self_inflicted":true},{"n":2,"reopened":1,"self_inflicted":true}]}}}'
mk exception '{"branch":"fix/x","phase":"define","approved":false,"expected_next_action":"user-approval","effort":{"tier":"heavy","difficulty":7,"risk":7},"requirements":[{"id":"R1","text":"x","covered_by_acs":[1],"status":"pending"}],"history":[{"phase":"define-requirements","all_covered":true},{"phase":"define-disclaimer","result":"not-required"}]}'

# run <fixture> [args...] -> sets $out (stdout), $err (stderr), $rc
run() {
  local f="$1"; shift
  out="$(PRIEST_LOG="$LOG" bash "$DECIDE" --state "$TMP/$f.json" --log "$LOG" "$@" 2>"$TMP/err")"
  rc=$?
  err="$(cat "$TMP/err")"
  return 0
}

# --- the refusals ----------------------------------------------------------
echo "== refuses a row that could never be scored =="

run mergegate --dry-run
[ "$rc" -ne 0 ] && ok "an escalate row with no verdict is refused" \
  || bad "an escalate row with no verdict is refused (rc=$rc)"
[ -z "$out" ] && ok "  and writes no row to stdout" || bad "  and writes no row to stdout"
case "$err" in *verdict*) ok "  and the message names the verdict" ;; *) bad "  and the message names the verdict" ;; esac

run planapproval --dry-run
[ "$rc" -ne 0 ] && ok "a judge row with no verdict is refused" \
  || bad "a judge row with no verdict is refused (rc=$rc)"

# The check runs BEFORE the dry-run branch on purpose: a dry run that passed a
# check the real write would fail is a rehearsal of the wrong thing.
run mergegate
[ "$rc" -ne 0 ] && ok "the refusal is not a dry-run-only check" \
  || bad "the refusal is not a dry-run-only check (rc=$rc)"
[ ! -s "$LOG" ] && ok "  and nothing reached the log" || bad "  and nothing reached the log"

# --- judge_model: L7 becomes findable, not enforceable ---------------------
#
# L7 says "never judge a plan in the context that produced it — subagent,
# DIFFERENT model". It was prose only: the instruction lives in SKILL.md, is
# executed by the very model it exists to exclude, and no field on a decision row
# recorded which model judged — so no row in the corpus could be checked, ever.
# These assertions cover the field and the receipt, not compliance: nothing inside
# a row can prove the spawn honoured the instruction. What they hold is that a
# judge row with no model says so out loud instead of reading as clean.
echo "== judge_model =="

run planapproval --dry-run --verdict approve --judge-model some-other-model
[ "$rc" -eq 0 ] && ok "a judge row accepts --judge-model" \
  || bad "a judge row accepts --judge-model (rc=$rc; $err)"
[ "$(jq -r '.judge_model' <<<"$out")" = "some-other-model" ] \
  && ok "  and records it verbatim" || bad "  and records it verbatim ($(jq -r '.judge_model' <<<"$out"))"

run planapproval --dry-run --verdict approve
[ "$(jq -r '.judge_model | tostring' <<<"$out")" = "null" ] \
  && ok "an omitted judge model is null, never an empty string" \
  || bad "an omitted judge model is null ($(jq -c '.judge_model' <<<"$out"))"

# The receipt, on a REAL write — a dry run prints the row and returns before the
# receipt, so asserting it there would rehearse the wrong path (the same reason
# the refusals above are checked outside --dry-run as well).
: > "$LOG"
run planapproval --verdict approve
case "$out" in *"no judge model recorded"*)
    ok "  and the receipt names the row as unaudited for L7" ;;
  *) bad "  and the receipt names the row as unaudited for L7 (out: $out)" ;; esac
run planapproval --verdict approve --judge-model some-other-model
case "$out" in *"no judge model recorded"*)
    bad "  the receipt warns even when a model WAS recorded" ;;
  *) ok "  and stays quiet when a model was recorded" ;; esac
: > "$LOG"

run budgetack --dry-run --judge-model some-other-model
[ "$(jq -r '.judge_model' <<<"$out")" = "some-other-model" ] \
  && ok "the field is carried on a non-judge row too — the schema does not gate it" \
  || bad "the field is dropped on a non-judge row"

# --- the rows that need no verdict ----------------------------------------
echo "== does not refuse where the route already carries the recommendation =="

run budgetack --dry-run
[ "$rc" -eq 0 ] && ok "an answer row is written without a verdict" \
  || bad "an answer row is written without a verdict (rc=$rc; $err)"
[ "$(jq -r '.verdict | tostring' <<<"$out")" = "null" ] \
  && ok "  with verdict null" || bad "  with verdict null"
[ "$(jq -r '.outcome' <<<"$out")" = "answer" ] \
  && ok "  and outcome answer" || bad "  and outcome answer"

run park --dry-run
[ "$rc" -eq 0 ] && ok "a park row is written without a verdict" \
  || bad "a park row is written without a verdict (rc=$rc; $err)"

# --- cause -----------------------------------------------------------------
echo "== cause (R34) =="

run mergegate --verdict reject --dry-run
[ "$(jq -r '.cause' <<<"$out")" = "constitutional" ] \
  && ok "the classifier stamp reaches the row" || bad "the classifier stamp reaches the row"

run budgetack --outcome escalate --verdict approve --dry-run
[ "$rc" -ne 0 ] && ok "an escalate override with no cause is refused" \
  || bad "an escalate override with no cause is refused (rc=$rc)"
case "$err" in *cause*) ok "  and the message names the cause" ;; *) bad "  and the message names the cause" ;; esac

run budgetack --outcome escalate --verdict approve --cause nonsense --dry-run
[ "$rc" -ne 0 ] && ok "an out-of-enum cause is refused at the boundary" \
  || bad "an out-of-enum cause is refused at the boundary (rc=$rc)"

run budgetack --outcome escalate --verdict approve --cause blind --dry-run
[ "$rc" -eq 0 ] && ok "an escalate override with an explicit cause is written" \
  || bad "an escalate override with an explicit cause is written (rc=$rc; $err)"
[ "$(jq -r '.cause' <<<"$out")" = "blind" ] && ok "  carrying that cause" || bad "  carrying that cause"

# The override moves the cause in BOTH directions, or "did not escalate implies
# no cause" holds in the classifier and is broken by the flag that bypasses it.
run mergegate --outcome park --verdict descope --dry-run
[ "$rc" -eq 0 ] && ok "a downgrade override is written" || bad "a downgrade override is written (rc=$rc)"
[ "$(jq -r '.cause | tostring' <<<"$out")" = "null" ] \
  && ok "  and clears the cause it no longer earns" || bad "  and clears the cause it no longer earns"

run mergegate --verdict reject --cause blind --dry-run
[ "$rc" -ne 0 ] && ok "a cause contradicting the classifier is refused" \
  || bad "a cause contradicting the classifier is refused (rc=$rc)"
case "$err" in *constitutional*) ok "  and the message names both values" ;; *) bad "  and the message names both values" ;; esac

run mergegate --verdict reject --cause constitutional --dry-run
[ "$rc" -eq 0 ] && ok "a cause agreeing with the classifier is idempotent" \
  || bad "a cause agreeing with the classifier is idempotent (rc=$rc; $err)"

# The combination neither refusal block was tested against: a DOWNGRADE carrying
# a differing --cause. The contradiction only matters where the cause reaches the
# row, and on a downgrade it is cleared regardless — so refusing here rejected a
# legitimate call over a value that was about to be discarded. Two orderings of
# these two blocks were wrong before this test existed.
run mergegate --outcome park --verdict descope --cause blind --dry-run
[ "$rc" -eq 0 ] && ok "a downgrade is not refused over a cause it discards" \
  || bad "a downgrade is not refused over a cause it discards (rc=$rc; $err)"
[ "$(jq -r '.cause | tostring' <<<"$out")" = "null" ] \
  && ok "  and still clears the cause" || bad "  and still clears the cause"
# ...while the escalating direction still refuses it.
run mergegate --outcome escalate --verdict reject --cause blind --dry-run
[ "$rc" -ne 0 ] && ok "  but an escalating row still refuses a contradicting cause" \
  || bad "  but an escalating row still refuses a contradicting cause (rc=$rc)"

# --- the real write --------------------------------------------------------
echo "== the row that lands =="

run mergegate --verdict reject
[ "$rc" -eq 0 ] && ok "a complete escalate row is written for real" \
  || bad "a complete escalate row is written for real (rc=$rc; $err)"
[ -s "$LOG" ] && ok "  and reached the log" || bad "  and reached the log"
row="$(tail -1 "$LOG")"
[ "$(jq -r '.verdict' <<<"$row")" = "reject" ] && ok "  with the verdict" || bad "  with the verdict"
[ "$(jq -r '.cause' <<<"$row")" = "constitutional" ] && ok "  with the cause" || bad "  with the cause"

# additionalProperties is false in the schema and nothing executes it, so a key
# the schema does not list invalidates every new row silently. This is the only
# thing that would notice.
SCHEMA="$REPO/lib/schema/decisions.schema.json"
unlisted="$(jq -r --slurpfile s "$SCHEMA" 'keys[] | select(. as $k | ($s[0].properties | has($k)) | not)' <<<"$row")"
[ -z "$unlisted" ] && ok "every key it writes is listed in the schema" \
  || bad "every key it writes is listed in the schema — unlisted: $unlisted"

echo
echo "== the repo identity a row is stored under =="

# The two ledgers are joined on (repo, run, surface), and priest-analyze derives
# `repo` itself from --git-common-dir (priest-analyze:122). So priest-decide must
# derive the SAME identity rather than storing whatever --repo string it was
# handed — otherwise a row logged from inside a worktree matches nothing, and the
# capture reading (H0) reports a decision that WAS logged as `LOST to
# calibration`: the exact R33 failure that reading exists to detect, produced by
# the reading itself. Every priest-crusher run lives in a worktree, so this is the
# common path, not an edge case.
CLONE="$(cd "$(git -C "$REPO" rev-parse --path-format=absolute --git-common-dir)/.." && pwd)"

# a) an absolute worktree path, b) a relative path, c) the clone root itself —
# three spellings of one clone, which must produce one stored value.
WT="$(git -C "$REPO" worktree list --porcelain | awk '/^worktree /{print $2}' | sed -n 2p)"
for spelling in "${WT:-$REPO}" "." "$CLONE"; do
  rm -f "$LOG"
  ( cd "$REPO" && PRIEST_LOG="$LOG" bash "$DECIDE" --state "$TMP/mergegate.json" \
      --log "$LOG" --repo "$spelling" --verdict reject >/dev/null 2>&1 )
  got="$(jq -r '.repo // ""' "$LOG" 2>/dev/null | tail -1)"
  if [ "$got" = "$CLONE" ]; then
    ok "--repo '$spelling' is stored as the clone root"
  else
    bad "--repo '$spelling' stored '$got', not the clone root '$CLONE' — the capture join will miss it"
  fi
done

# A --repo naming no git checkout keeps the caller's value rather than being
# blanked: a wrong-looking identity is recoverable from the row, a missing one
# is not, and dropping it would silently move the row into the has-no-repo
# bucket that priest-analyze matches to every run on the branch name alone.
rm -f "$LOG"
( cd "$REPO" && PRIEST_LOG="$LOG" bash "$DECIDE" --state "$TMP/mergegate.json" \
    --log "$LOG" --repo "/nonexistent/not-a-checkout" --verdict reject >/dev/null 2>&1 )
got="$(jq -r '.repo // ""' "$LOG" 2>/dev/null | tail -1)"
[ "$got" = "/nonexistent/not-a-checkout" ] \
  && ok "a --repo that is not a checkout keeps the caller's value rather than being blanked" \
  || bad "a non-checkout --repo became '$got' — an absent identity is worse than an odd one"

# --- --surface: the asserted gate vs. live state ---------------------------
#
# The gap this closes is the one no field held. Every contradiction the
# classifier can see it already resolves — merge_gate_open sits above the $ena
# dispatch — but a gate the run has not written down yet is invisible to it, and
# a decision logged one step early lands under the wrong surface silently.
echo "== --surface asserts the gate, and a disagreement is refused =="

# A stale expected_next_action, which is exactly how the observed row was
# produced: a merge-gate decision recorded as awaiting-agent because a subagent
# spawn had left that value behind.
mk stale '{"branch":"fix/e","phase":"execute","approved":true,"expected_next_action":"awaiting-agent"}'

run stale --surface merge-gate --verdict reject --dry-run
[ "$rc" -ne 0 ] \
  && ok "refuses a --surface that live state contradicts" \
  || bad "wrote a merge-gate row for a state classifying as awaiting-agent"
case "$err" in *"classifies as awaiting-agent"*)
  ok "names both surfaces, so the disagreement is readable" ;;
  *) bad "the refusal did not name what state actually classifies as" ;; esac
case "$err" in *"NEVER edit its STATE.json"*)
  ok "points at resuming the run, not at editing its state" ;;
  *) bad "the refusal left the forbidden fix unmentioned" ;; esac

# The other direction, or the flag would just refuse everything.
run mergegate --surface merge-gate --verdict reject --dry-run
[ "$rc" -eq 0 ] \
  && ok "a --surface that agrees with the classifier writes normally" \
  || bad "refused an assertion that matched: $err"

# Absent, nothing changes: the flag is opt-in, and every existing caller
# predates it.
run mergegate --verdict reject --dry-run
[ "$rc" -eq 0 ] \
  && ok "omitting --surface changes nothing" \
  || bad "the row stopped being writable without --surface: $err"

# The vocabulary comes from the schema, so a typo cannot invent a surface —
# and this asserts the READ, not a copy of the list.
run mergegate --surface merge_gate --verdict reject --dry-run
[ "$rc" -ne 0 ] \
  && ok "refuses a --surface outside the schema enum" \
  || bad "accepted 'merge_gate', which no schema enum names"
enum_n="$(jq -r '.properties.surface.enum | length' "$REPO/lib/schema/decisions.schema.json")"
listed_n="$(printf '%s\n' "$err" | grep -cE '^    [a-z][a-z0-9-]*$')"
[ "$listed_n" -eq "$enum_n" ] \
  && ok "the refusal prints all $enum_n schema surfaces rather than a restated subset" \
  || bad "printed $listed_n of $enum_n surfaces — a second copy of the list has drifted"

# === --outcome may only TIGHTEN =============================================
# The enum check proves the value is a route the schema names. It says nothing
# about DIRECTION, and both are needed. Every routing rule in this repo tightens
# one way only, and this flag was the one place they could be run backwards: the
# classifier sends `merge-gate` to `escalate` because irreversibility stays human,
# and `--outcome answer` turned that into a row saying priest ANSWERED the merge
# gate, at exit 0. Those rows are what every published agreement rate is computed
# over, so the invariant held in the classifier and was forgeable one flag away.
echo "== --outcome may only tighten =="

: > "$LOG"
for spec in "mergegate --outcome answer" \
            "mergegate --outcome judge --verdict approve" \
            "mergegate --outcome policy" \
            "exception --outcome judge --verdict approve"; do
  # shellcheck disable=SC2086
  run $spec
  if [ "$rc" -ne 0 ]; then
    ok "refused: $spec"
  else
    bad "LOOSENED a route: $spec exited 0"
  fi
done
# The row count is asserted separately from the exit codes: a refusal that still
# wrote would leave the corpus holding exactly the claim the refusal exists to
# prevent, and an exit code alone cannot see that.
n="$(wc -l < "$LOG" | tr -d ' ')"
[ "$n" = "0" ] && ok "and none of the four wrote a decisions.jsonl row" \
                || bad "a refused override still wrote $n row(s)"

# The message has to name BOTH routes. "refused" alone leaves the operator to
# work out which direction was refused, and the whole point is that one direction
# is legal.
run mergegate --outcome answer
case "$err" in
  *"escalate"*answer*|*answer*"escalate"*) ok "the refusal names the classified route and the requested one" ;;
  *) bad "the refusal does not name both routes: $err" ;;
esac

# The tightening direction still works. This is the existing case above, restated
# here as the control for this block: without it, a fix that refused every
# override would pass all five assertions above.
run mergegate --outcome park --verdict descope --dry-run
[ "$rc" -eq 0 ] && ok "a merge gate may still be downgraded to park — declining to decide takes nothing" \
                || bad "the tightening direction was refused too (rc=$rc; $err)"

# The two route groups in bin/priest-decide are a hand-restated copy of the schema
# enum, and they fail OPEN: a route added to the schema later would pass the enum
# check, land in neither group, and silently bypass the direction guard. This file
# already refuses to restate the SURFACE enum for that exact reason and asserts the
# non-restatement; the outcome groups get the same treatment. Reading the split FROM
# the schema is not possible — the schema carries the routes, not which of them are
# priest deciding — so the next best thing is a test that fails when they diverge.
enum_outcomes="$(jq -r '.properties.outcome.enum[]' "$REPO/lib/schema/decisions.schema.json" | sort | tr '\n' ' ')"
grouped="$( { sed -n 's/^_decides() { case "\$1" in \([^)]*\)).*/\1/p' "$DECIDE"
             sed -n 's/^_defers()  { case "\$1" in \([^)]*\)).*/\1/p' "$DECIDE"; } \
           | tr '|' '\n' | sed '/^$/d'; echo none; )"
grouped="$(printf '%s\n' "$grouped" | sort | tr '\n' ' ')"
if [ "$enum_outcomes" = "$grouped" ]; then
  ok "every outcome the schema names is classified as deciding or not — the guard cannot fail open on a new route"
else
  bad "the route groups have drifted from the schema enum: schema [$enum_outcomes] vs grouped [$grouped]"
fi

# `none` is the case the first version of this guard missed, and it is the one the
# classifier is most emphatic about: lib/classify.jq says an outcome of none means
# THIS IS NOT A DECISION, and the schema says such rows are never written. Naming
# the DEFERRING routes positively left none in neither group and so outside the
# check, and a terminal run overridden to `answer` recorded priest as answering a
# gate that does not exist — a worse row than the merge-gate one the guard was
# written for, because that gate at least existed.
mk terminal '{"branch":"fix/t","phase":"done","approved":true,"expected_next_action":null}'
: > "$LOG"
run terminal --outcome answer
[ "$rc" -ne 0 ] && ok "a NOT-A-DECISION surface cannot be overridden into a deciding route" \
                || bad "a terminal run was recorded as answered (rc=$rc)"
[ "$(wc -l < "$LOG" | tr -d ' ')" = "0" ] && ok "  and wrote no row" || bad "  and wrote no row"
# The message must not tell the operator that `none` leaves the decision with a
# human. It does not: there is no decision. A refusal that misdescribes what it
# refused teaches the wrong rule.
case "$err" in
  *"no decision here to make"*) ok "  and says why none is different rather than reusing the escalate wording" ;;
  *) bad "  the refusal describes none as if a human held the decision: $err" ;;
esac
# Tightening FROM none is still legal: nothing is being taken from anyone.
run terminal --outcome escalate --verdict approve --cause blind --dry-run
[ "$rc" -eq 0 ] && ok "  while tightening a not-a-decision into an escalate is still permitted" \
                || bad "  tightening from none was refused too (rc=$rc; $err)"


# --- the route field: recorded, never read -----------------------------------
# R38 says a cohort axis never routes. A field that is merely RECORDED is one
# refactor away from being READ, so the third assertion below is a mechanical
# sweep rather than a promise in prose.
echo "== the route field =="

run planapproval --outcome escalate --verdict approve --cause blind --route code-review --dry-run
if [ "$rc" -eq 0 ] && [ "$(printf '%s' "$out" | jq -r '.route')" = "code-review" ]; then
  ok "route field: a row carrying route validates and keeps its value"
else
  bad "route field: a row carrying route was refused or lost the value (rc=$rc; $err)"
fi

run planapproval --outcome escalate --verdict approve --cause blind --dry-run
if [ "$rc" -eq 0 ] && [ "$(printf '%s' "$out" | jq -r 'has("route")')" = "true" ] \
   && [ "$(printf '%s' "$out" | jq -r '.route')" = "null" ]; then
  ok "route field: a row without route still validates, and carries null rather than absent"
else
  bad "route field: the no-flag row is absent the key or was refused (rc=$rc; $err)"
fi

# The sweep. `route` may appear in bin/priest-decide (the flag and the row
# builder), bin/priest-shadow and bin/priest-send (writers/scrubbers) and in this
# file. It may never appear in a CONDITIONAL — that would be reading a cohort
# axis at a decision point, which is exactly what R38 forbids.
# A RATCHET in the house shape — the one tests/plugin-knowledge.test.sh used,
# before that file was deleted with the doc-consistency suites — and deliberately
# with NO exclusion regex. Two earlier forms of this check leaked, both the same
# way: a keyword regex needed `.route` and a branch on one physical line, which the
# house idiom never is; and a line-level exclusion list let an ordinary trailing
# comment ("# the route we recorded") suppress a live branch. A filter that reads
# the whole line is a filter an author defeats by accident.
#
# So: every raw match is DECLARED with the reason it is allowed, matched on its
# exact text, and the check fails in BOTH directions. An undeclared match means
# something new touches the field; a declared one that vanished means this list is
# stale. R38 is held by every entry being a writer, the scrubber, or named prose —
# never a reader that decides anything.
#
# WHAT THIS HOLDS, STATED NARROWLY, because the earlier wording claimed more than
# four line-keyed assertions can deliver: no UNDECLARED reference appeared, no
# DECLARED line changed, and the `case "$ROUTE"` body is byte-identical. That covers
# every breach a refactor produces — an appended branch, a new file, whitespace
# drift, laundering the value through another variable, an arm added inside the
# case, and the jq spelling — each proven by mutation. It does NOT hold against a
# deliberately hostile author: the PROSE entry that ends in
# `priest_die` takes a tail BACKGROUNDED with `&` and leaves it live while the
# prefix still matches. That is sabotage rather than drift, and drift is this
# guard's subject. Say what it holds; do not let the message outrun it.
#
# CODE LINES ARE MATCHED EXACTLY, prose by prefix, and the separator is \001 rather
# than `|`. Both were defects: prefix matching admitted a live branch APPENDED to a
# declared line (one line, so the count held at 10; declared, so not undeclared;
# outside the pinned case body, so the pin was silent — all four assertions green on
# a real breach). And a `|` separator truncated the priest-send declaration at the
# `|` inside its own jq text, leaving its pattern as eight spaces — every indented
# line in that file read as declared. A separator that can occur in the data is not
# a separator.
#
# THE PATTERN COVERS BOTH SPELLINGS, and that is not decoration. An earlier form
# swept only the JSON spelling (`.route`) over `lib/*.jq`, so `case "$ROUTE" in
# code-review) OUTCOME=park ;; esac` inside bin/priest-decide — a cohort axis read
# at the decision point, exactly R38's subject — passed it GREEN. `lib/*.sh` is in
# the glob for the same reason: lib/priest-lib.sh is the largest file under lib/ and
# was unswept while the message said "under lib/".
#
# THE FIELD HAS FIVE SPELLINGS AND THE PATTERN MUST CARRY ALL OF THEM, because a
# breach is written in whichever one is local to the file it is written in:
#   .route / "route" / route:  the JSON forms, in the schema and the row literals
#   $ROUTE                     the shell variable the flag parses into
#   $route                     the JQ variable, inside `--arg route` programs
# The last one cost a round. The row builder is the single place where the route and
# the routing decision already share an expression, so `outcome:(if $route == "docs"
# then "park" ...)` is the most natural place a breach would ever appear — and it was
# invisible while the pattern knew only the other four.
#
# A PROSE FALSE POSITIVE IS THE INTENDED COST, and the reason there is no filter:
# a new comment reading "a route: ..." in bin/priest-* fails this check until
# someone declares it. That is the ratchet working — a human looks at the match and
# says which kind it is. Do NOT add an exclusion regex to silence it. Two versions
# of this check did exactly that and both leaked: the filter reads the whole line,
# so a live branch carrying an incidental phrase in a trailing comment passed as
# green. Declare the line instead; it is one row and it records what was decided.
DECLARED_ROUTE_REFS='bin/priest-decideXSTATE=""; TARGET_REPO=""; VERDICT="null"; SNAPSHOT=""; JUDGE_MODEL=""; ROUTE=""; ASSERT_SURFACE=""declares it: the variable init
bin/priest-decideX    --route)      ROUTE="${2:?--route needs a value}"; shift 2 ;;reads the FLAG: the arg parser, separated form
bin/priest-decideX    --route=*)    ROUTE="${1#--route=}"reads the FLAG: the arg parser, attached form
bin/priest-decideX                  [ -n "$ROUTE" ] || priest_die "--route needs a value"refuses an empty attached value, so both spellings agree
bin/priest-decideXcase "$ROUTE" inBRANCHES on emptiness to refuse — body pinned verbatim below
bin/priest-decideX    ROUTE="${ROUTE#"${ROUTE%%[![:space:]]*}"}"normalises it: trim leading space, inside the declared guard
bin/priest-decideX    ROUTE="${ROUTE%"${ROUTE##*[![:space:]]}"}"normalises it: trim trailing space, inside the declared guard
bin/priest-decideP  priest_die "refusing to loosen a route: the classifieNOT-A-REFERENCE: a priest_die argument about outcome routing. Prefix-matched, and its tail is NOT inert — it carries a live command substitution, which is the limit the header states
bin/priest-decideX  --arg route "$ROUTE" \passes it to jq: the row builder input
bin/priest-decideX    route:(if $route == "" then null else $route end),writes it: the row builder
bin/priest-interveneP# IT DOES NOT ROUTE ON A DETECTOR.PROSE: the header of the third mode, stating the clause R55 makes hardest to keep — a licence is spent on a CLASS, never on a detector firing. It names no field and reads none: bin/priest-intervene writes surface and outcome, and no route at all
bin/priest-reportP# IT DECIDES NOTHING, AND NOTHING MAY ROUTE ON IT. A roPROSE: a sentence about a report row, not this field
bin/priest-sendX        | (if has("route") then .route = null else . end)scrubs it: nulls the value in the decision row
bin/priest-shadowX        route:null,writes it: null in a row literal
bin/priest-shadowX        route:null,writes it: null in a row literal
bin/priest-dispatchXROUTE=""; STAGES_PLAN=""; STAGES_BASIS=""; STAGES_REASON=""declares it: the variable init, shared with the R65 stage-plan flags
bin/priest-dispatchX    --route)    shift; [ -n "${1:-}" ] || priest_die "--route needs a value"; ROUTE="$1" ;;reads the FLAG: the arg parser, shift-then-require idiom this file uses
bin/priest-dispatchX[ -n "$PHASE$RUN$WORKTREE$NOTE$ROUTE$STAGES_PLAN" ] || [ "${#STAGES[@]}" -gt 0 ] || [ "${#DEBUG_LINKS[@]}" -gt 0 ] \tests PRESENCE only, in the at-least-one-flag guard: naming the kind of work is a change worth recording on its own
bin/priest-dispatchXcase "$ROUTE" inthe boundary: opens the empty/whitespace/trim arms, and branches on SHAPE not on value
bin/priest-dispatchX    ROUTE="${ROUTE#"${ROUTE%%[![:space:]]*}"}"trims leading space, so padding cannot fork the cohort
bin/priest-dispatchX    ROUTE="${ROUTE%"${ROUTE##*[![:space:]]}"}"trims trailing space, same reason
bin/priest-dispatchXif [ -n "$ROUTE" ]; thentests PRESENCE only, guarding the write: a later --record without the flag must not clear a stored route
bin/priest-dispatchX  jq --arg v "$ROUTE" '"'"'.route = $v'"'"' "$TMP" > "$TMP.n" && mv "$TMP.n" "$TMP"writes it: sets the value on the dispatch record'
SEP="$(printf '\001')"
found="$(cd "$REPO" && grep -nE '\.route\b|"route"|\broute:|\bROUTE\b|\$route\b' lib/*.jq lib/*.sh bin/priest-* 2>/dev/null || true)"
found_n="$(printf '%s\n' "$found" | grep -c . || true)"
undeclared=""
while IFS= read -r line; do
  [ -n "$line" ] || continue
  f="${line%%:*}"; rest="${line#*:}"; text=":${rest#*:}"; text="${text#:}"
  matched=0
  while IFS= read -r decl; do
    [ -n "$decl" ] || continue
    df="${decl%%$SEP*}"; rest="${decl#*$SEP}"
    kind="${rest%%$SEP*}"; rest="${rest#*$SEP}"
    dpat="${rest%%$SEP*}"
    case "$f" in *"$df") ;; *) continue ;; esac
    if [ "$kind" = "X" ]; then
      [ "$text" = "$dpat" ] && { matched=1; break; }
    else
      case "$text" in "$dpat"*) matched=1; break ;; esac
    fi
  done <<EOF
$DECLARED_ROUTE_REFS
EOF
  [ "$matched" -eq 1 ] || undeclared="$undeclared$line
"
done <<EOF
$found
EOF

if [ "$found_n" -eq 0 ]; then
  bad "route field: the reference sweep matched NOTHING, so it is vacuous"
elif [ -n "$undeclared" ]; then
  bad "route field: an undeclared reference to the field (R38): $(printf '%s' "$undeclared" | tr '\n' ' ')"
elif [ "$found_n" -ne 23 ]; then
  bad "route field: expected 23 declared references, found $found_n — the list is stale"
else
  ok "route field: no undeclared reference, and every declared one is unchanged (R38, as far as a line-keyed sweep reaches)"
fi

# The whitespace arm is PINNED above but was never exercised: the pin asserts the
# arm's text, not its behaviour. A guard nobody runs is a guard that can rot behind
# a passing pin.
run planapproval --outcome escalate --verdict approve --cause blind --route "   " --dry-run
if [ "$rc" -ne 0 ] && printf '%s' "$err" | grep -q 'must not be empty or whitespace-only'; then
  ok "route field: a whitespace-only route is refused, by the route guard and not another"
else
  bad "route field: whitespace-only was not refused by the route guard (rc=$rc; $err)"
fi

# The error-log carrier is guarded in tests/send.test.sh, against the REAL
# bin/priest-send. An earlier version of that check lived here and re-implemented
# the scrub inline, so deleting the def from the file left every suite green — a
# test carrying its own copy of the code under test guards nothing.

# Padding must not split one cohort into two. This is the axis the field exists to
# partition on, so `  docs` and `docs` being two values would defeat its purpose.
run planapproval --outcome escalate --verdict approve --cause blind --route "  docs  " --dry-run
if [ "$(printf '%s' "$out" | jq -r '.route' 2>/dev/null)" = "docs" ]; then
  ok "route field: a padded route is trimmed, so padding cannot split a cohort"
else
  bad "route field: a padded route was stored untrimmed (got: $(printf '%s' "$out" | jq -r '.route' 2>/dev/null))"
fi

# THE ONE DECLARED BRANCH IS PINNED BY ITS WHOLE BODY, not by its first line.
# A line-keyed sweep cannot hold a multi-line construct: the declaration above
# matches `case "$ROUTE" in`, and an arm added INSIDE it — `code-review) OUTCOME=park ;;`
# — carries no `route` token at all, so it is invisible to the grep and changes no
# count. That is a live R38 breach written inside the guard that exists to catch it,
# and it passed 61/0 until this check existed. So the body is pinned verbatim: any
# arm added, removed or reworded fails here and a human re-reads it.
expected_guard='case "$ROUTE" in
  "") ;;
  *[![:space:]]*)
    # TRIM, and not as tidiness. This is the one axis the field exists to partition
    # on later, so `  docs` and `docs` must not become two cohort values for one
    # fact — the same defect the empty-vs-absent refusal above prevents, arriving
    # through padding instead. Nothing downstream normalises: priest-label merges
    # the row rather than rebuilding it.
    ROUTE="${ROUTE#"${ROUTE%%[![:space:]]*}"}"
    ROUTE="${ROUTE%"${ROUTE##*[![:space:]]}"}"
    ;;
  *) priest_die "--route must not be empty or whitespace-only; omit the flag instead" ;;
esac'
actual_guard="$(sed -n '/^case "\$ROUTE" in/,/^esac/p' "$REPO/bin/priest-decide")"
if [ "$actual_guard" = "$expected_guard" ]; then
  ok "route field: the one declared branch is byte-identical to its pin (no arm was added)"
else
  bad "route field: the \$ROUTE guard body changed — re-read it, an arm may branch on the VALUE:
$actual_guard"
fi

# --- confidence: the field that was written and never read -----------------
#
# `confidence` was specified as a one-way downgrade of answer->escalate and the
# downgrade was never implemented: lib/classify.jq does not mention the word and
# nothing in bin/ branches on it. Nineteen of ninety-two rows carried a number
# nobody consulted. Schema 3 drops it, and the rule it was meant to serve is
# carried at SKILL.md 2e by the judge VERDICT instead.
#
# The flag is refused BY NAME rather than left to fall through to "unknown
# argument", because a caller still passing it is following an instruction this
# repo used to give, and the message is the only place that can say where the
# rule went.
echo "== confidence is gone =="

run planapproval --dry-run --verdict approve --confidence 0.8
[ "$rc" -ne 0 ] && ok "--confidence is refused" || bad "--confidence was accepted (rc=$rc)"
case "$err" in *"--confidence was removed"*) ok "  and the refusal names the flag rather than saying 'unknown argument'" ;;
               *) bad "  and the refusal names the flag: $err" ;; esac
case "$err" in *escalate*) ok "  and points at what carries the downgrade now" ;;
               *) bad "  and points at what carries the downgrade now" ;; esac

run planapproval --dry-run --verdict approve --confidence=0.8
[ "$rc" -ne 0 ] && ok "--confidence=<v> is refused too — both spellings agree" \
  || bad "the attached spelling slipped through (rc=$rc)"

run planapproval --dry-run --verdict approve
[ "$rc" -eq 0 ] && ok "a plan-approval row without it is written normally" || bad "row refused: $err"
printf '%s' "$out" | jq -e 'has("confidence") | not' >/dev/null 2>&1 \
  && ok "  and the row carries no confidence key" || bad "  and the row carries no confidence key"
[ "$(printf '%s' "$out" | jq -r '.schema')" = "3" ] \
  && ok "  and it is schema 3" || bad "  and it is schema 3"

# The schema keeps the property so the rows already on disk still validate. This
# is the same treatment plugin_version got at schema 2 — rows are never reshaped
# in place, so a legacy row must not become invalid by our dropping the writer.
SCHEMA_FILE="$REPO/lib/schema/decisions.schema.json"
jq -e '.required | index("confidence") == null' "$SCHEMA_FILE" >/dev/null 2>&1 \
  && ok "the schema no longer REQUIRES confidence" || bad "confidence is still required"
jq -e '.properties | has("confidence")' "$SCHEMA_FILE" >/dev/null 2>&1 \
  && ok "the schema still PERMITS it, so the 19 legacy rows validate" || bad "legacy rows would now be invalid"
jq -e '.properties.schema.enum | index(3) != null' "$SCHEMA_FILE" >/dev/null 2>&1 \
  && ok "the schema names version 3" || bad "version 3 is not in the enum"

# Nothing may quietly start reading it again. COMMENTS ARE EXCLUDED and the two
# refusal lines are named: the word still belongs in prose — DESIGN 101 is what
# the removal is justified BY — and a sweep that banned the word would push the
# explanation out of the file that needs it most. What is banned is a line of
# CODE, which is what "read by nothing" has to keep meaning.
live_conf="$(cd "$REPO" && grep -n 'confidence' lib/classify.jq bin/priest-decide bin/priest-shadow 2>/dev/null \
  | awk -F: '{ line = $0; sub(/^[^:]*:[0-9]+:/, "", line); sub(/^[ \t]+/, "", line)
               if (line ~ /^#/) next
               if (line ~ /^--confidence\|/) next
               if (line ~ /^priest_die "--confidence was removed/) next
               print }')"
if [ -n "$live_conf" ]; then
  bad "a live reference to confidence is back in the routing path: $live_conf"
else
  ok "no live reference to confidence in the classifier or either writer — only prose"
fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
