#!/usr/bin/env bash
# attach.test.sh — the dispatch workspace, and the resume path it makes possible.
#
# The defect this covers: `/priest` was resumable in exactly one of its two
# halves. The priest-crusher run can be resumed; priest's own position in Phase 0 -> 2i
# lived only in the session driving it, so a lost session left the next `/priest`
# able to see a blocked run, instructed not to start a second one on top of it,
# and with no path to continue the first.
#
# What is asserted here, in four groups:
#   1. the record's shape is READ OUT OF THE SCHEMA — add a required field and the
#      refusal moves with no edit to the command (the binding tests/schema-binding
#      holds for the other three schemas, for the reason recorded there);
#   2. every closed vocabulary refuses an out-of-vocabulary value rather than
#      storing it — the defect that put three undeclared surfaces into
#      decisions.jsonl;
#   3. `attach` derives resumability from what is on disk and never from a stored
#      flag, including the four cases where the answer is "no" for four different
#      reasons that must not collapse into one;
#   4. the two invariants that make this safe to add at all: it writes NO decision
#      row, and `priest-send` never learns to read it.
#
# Usage: bash tests/attach.test.sh

set -uo pipefail

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
BIN="$REPO/bin"
SCHEMA="$REPO/lib/schema/dispatch.schema.json"

command -v jq >/dev/null 2>&1 || { echo "SKIP: jq not installed"; exit 77; }
command -v git >/dev/null 2>&1 || { echo "SKIP: git not installed"; exit 77; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
# The suite must not run through the real error log or the real decisions log —
# both are instruments, and a test that provokes refusals into them measures the
# test suite instead of the user. Same reason tests/run-all.sh diverts the first.
export PRIEST_CONFIG=/dev/null
export PRIEST_ERROR_LOG="$TMP/errors.jsonl"
export PRIEST_LOG="$TMP/decisions.jsonl"

pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }
check(){ if [ "$2" = "$3" ]; then ok "$1 ($3)"; else bad "$1 — want '$3', got '$2'"; fi; }

CLONE="$TMP/clone"
mkdir -p "$CLONE" && git -C "$CLONE" init -q . 2>/dev/null

D() { "$BIN/priest-dispatch" --repo "$CLONE" "$@"; }
A() { "$BIN/priest-attach" --repo "$CLONE" "$@"; }

# --- 0. self-check: the extractions below are live ----------------------------
# A drift test whose extraction has stopped matching compares empty against empty
# and reports agreement it never checked. Same rule as tests/void-floor.test.sh.
NREQ="$(jq -r '(.required // []) | length' "$SCHEMA")"
check "self-check: the schema declares required fields" "$([ "$NREQ" -gt 0 ] && echo yes)" "yes"
NPH="$(jq -r '(.properties.phase.enum // []) | length' "$SCHEMA")"
check "self-check: the schema declares a phase vocabulary" "$([ "$NPH" -gt 0 ] && echo yes)" "yes"
NST="$(jq -r '(.["$defs"].stage.properties.status.enum // []) | length' "$SCHEMA")"
check "self-check: the schema declares a stage-status vocabulary" "$([ "$NST" -gt 0 ] && echo yes)" "yes"
[ "$fail" -eq 0 ] || { printf '\n%d passed, %d failed\n' "$pass" "$fail"; exit 1; }

# --- 1. open, and the record it writes ---------------------------------------
TASK='Make the runs resumable, "quoted" & odd$chars'
ID="$(D --open "$TASK" 2>/dev/null)"
check "--open prints a dispatch id" "$([ -n "$ID" ] && echo yes)" "yes"
REC="$(D --path "$ID")/dispatch.json"
check "--open writes a record" "$([ -f "$REC" ] && echo yes)" "yes"
check "the record validates" "$(D --validate "$REC" >/dev/null 2>&1 && echo yes)" "yes"
check "the task is stored VERBATIM, not slugged or rewritten" "$(jq -r '.task' "$REC")" "$TASK"
check "a fresh dispatch has no run" "$(jq -r '.run // "null"' "$REC")" "null"
check "a fresh dispatch has updated_at null, not opened_at repeated into it" \
  "$(jq -r '.updated_at // "null"' "$REC")" "null"

# The id carries a UTC stamp so two dispatches of the same task cannot collide,
# and so the listings have something chronological to sort ON. They do NOT sort
# on the whole id: the slug leads, so a plain reverse sort was alphabetical by
# slug while every caller reads the first entry as the most recent. The listing
# order is asserted separately below.
case "$ID" in
  *-????????T??????Z) ok "the id ends in a UTC compact timestamp" ;;
  *) bad "the id has no timestamp: $ID" ;;
esac

# REFUSE RATHER THAN OVERWRITE — the property priest-decide gives a snapshot
# filename. A second dispatch silently replacing a first is how a run's own
# record of itself disappears. The id is `<slug>-<UTC second>`, so re-opening the
# same task text within the same second collides, and the collision is refused.
# That refusal is the assertion; it is not a usability wart to be smoothed over,
# because the alternative is a lost record.
# THE CLOCK IS PINNED FOR THIS CASE, and it has to be. The id is
# `<slug>-<UTC second>`, so two --open calls collide only when both land inside the
# same wall-clock second. Under a full suite run they routinely do not, which made
# this case FLAKY rather than wrong — observed pass/fail/fail across three
# consecutive `bash tests/run-all.sh` runs, and it is what blocked a release, since
# priest-release refuses to tag a tree whose suite fails.
#
# A stub `date` earlier on PATH makes the collision certain. Test-only on purpose:
# a production clock seam would be a new public surface added for one assertion,
# and this needs none. The stub answers ONLY the two UTC forms priest-dispatch
# asks for and delegates everything else to the real `date`, so it cannot silently
# change behaviour it was not written to pin.
STUBBIN="$TMP/stubbin"; mkdir -p "$STUBBIN"
cat > "$STUBBIN/date" <<'STUBDATE'
#!/bin/sh
case "$*" in
  "-u +%Y%m%dT%H%M%SZ")     echo "20260831T121212Z" ;;
  "-u +%Y-%m-%dT%H:%M:%SZ") echo "2026-08-31T12:12:12Z" ;;
  *) exec /bin/date "$@" ;;
esac
STUBDATE
chmod +x "$STUBBIN/date"
pinned() { PATH="$STUBBIN:$PATH" D "$@"; }

# A task of its own, so the refusal cannot disturb $ID/$REC — which later cases
# assert are untouched, including that no refusal advanced the phase.
CTASK="a task opened twice inside one second"
CID="$(pinned --open "$CTASK" 2>/dev/null)"
check "the pinned dispatch opened" "$([ -n "$CID" ] && echo yes)" "yes"
CDIR="$(D --path "$CID")"
touch "$CDIR/.marker"
check "re-opening a colliding dispatch is refused" \
  "$(pinned --open "$CTASK" >/dev/null 2>&1; echo $?)" "1"
check "the first dispatch directory survives the refusal untouched" \
  "$([ -f "$CDIR/.marker" ] && echo yes)" "yes"
check "and its record still validates" \
  "$(D --validate "$CDIR/dispatch.json" >/dev/null 2>&1 && echo yes)" "yes"

# And the original dispatch is still intact — the refusal above touched nothing
# belonging to it. Asserted separately because the case above now uses its own id,
# so this is no longer implied by it.
check "the unrelated first dispatch still validates" \
  "$(D --validate "$REC" >/dev/null 2>&1 && echo yes)" "yes"

# An id naming a path is a traversal in a command that creates directories.
for evil in '../escape' 'a/b' '..'; do
  check "--path refuses an id containing a path ('$evil')" \
    "$(D --path "$evil" >/dev/null 2>&1; echo $?)" "1"
done

# --- 2. the schema binding ----------------------------------------------------
# Add a required field to a COPY of the schema and point the command at it. If
# the required list were restated in bash this would accept a record the schema
# calls incomplete.
jq '.required += ["invented_by_the_test"]' "$SCHEMA" > "$TMP/patched.schema.json"
sed "s#SCHEMA=\"\$HERE/../lib/schema/dispatch.schema.json\"#SCHEMA=\"$TMP/patched.schema.json\"#" \
  "$BIN/priest-dispatch" > "$TMP/dispatch-patched"
out="$(bash "$TMP/dispatch-patched" --validate "$REC" 2>&1)"
case "$out" in
  *"missing required field: invented_by_the_test"*)
    ok "the validator reads its required list FROM the schema" ;;
  *) bad "the validator did not follow the schema's required list: $out" ;;
esac

# And every field the schema requires is actually refused when absent.
for req in $(jq -r '.required[]' "$SCHEMA"); do
  jq "del(.\"$req\")" "$REC" > "$TMP/less.json"
  out="$("$BIN/priest-dispatch" --validate "$TMP/less.json" 2>&1)"
  case "$out" in
    *"missing required field: $req"*) ok "a record missing $req is refused" ;;
    *) bad "a record missing $req was accepted" ;;
  esac
done

# --- 3. the closed vocabularies -----------------------------------------------
check "an out-of-vocabulary phase is refused" \
  "$(D --record "$ID" --phase 7 >/dev/null 2>&1; echo $?)" "1"
check "an out-of-vocabulary stage status is refused" \
  "$(D --record "$ID" --stage 'lurker=maybe' >/dev/null 2>&1; echo $?)" "1"
check "an unknown stage name is refused" \
  "$(D --record "$ID" --stage 'gossiper=ok:/tmp/x' >/dev/null 2>&1; echo $?)" "1"
check "an unknown artifact name is refused" \
  "$(D --path "$ID" --artifact notes >/dev/null 2>&1; echo $?)" "1"
# `ok` means the stage's own validator accepted an artifact, so there is a path.
check "stage=ok with no artifact path is refused" \
  "$(D --record "$ID" --stage 'lurker=ok' >/dev/null 2>&1; echo $?)" "1"
# …and the record is untouched by every refusal above.
check "the record still validates after five refusals" \
  "$(D --validate "$REC" >/dev/null 2>&1 && echo yes)" "yes"
check "no refusal advanced the phase" "$(jq -r '.phase' "$REC")" "0"

# A stage that ran and produced a bad artifact is RECORDED, not dropped: absent
# and invalid are different claims, and an attach must be able to see the second.
B="$(D --path "$ID" --artifact bundle)"
printf '{}\n' > "$B"
D --record "$ID" --stage "lurker=invalid:$B" >/dev/null
check "an invalid stage artifact is recordable" "$(jq -r '.stages.lurker.status' "$REC")" "invalid"
check "recording a stage stamps updated_at" \
  "$([ "$(jq -r '.updated_at // "null"' "$REC")" != "null" ] && echo yes)" "yes"

# --- 4. attach with no run ----------------------------------------------------
# The dispatch never reached handover, so it resumes at a STAGE. `run: null` is
# the load-bearing value here.
J="$(A "$ID" --json)"
check "attach: a dispatch with no run is resumable" \
  "$(printf '%s' "$J" | jq -r '.dispatches[0].resumable')" "true"
case "$(printf '%s' "$J" | jq -r '.dispatches[0].next')" in
  *"Phase 0c"*) ok "attach: it routes a run-less dispatch back to the stage phase" ;;
  *) bad "attach: wrong next step for a run-less dispatch: $(printf '%s' "$J" | jq -r '.dispatches[0].next')" ;;
esac

# --- 5. attach with a paused run ----------------------------------------------
# THE FIXTURE IS BRANCH-NESTED, and that is the whole point of the path. A run's
# state lives at `.priest/priest-crusher/<branch>/STATE.json`, and `<branch>` here
# contains a slash — which is the ordinary case, since every branch this repo
# cuts is `<type>/<slug>`. A fixture written one level up passes against code
# that resolves the path the same wrong way, so the two agree and the suite goes
# green over a defect no real run survives. It did: attach could not read any
# run's state from the day it was introduced.
RUNB='priest/resume-path'
WT="$TMP/wt"; mkdir -p "$WT/.priest/priest-crusher/$RUNB"
cat > "$WT/.priest/priest-crusher/$RUNB/STATE.json" <<'JSON'
{"phase": "3-verify", "expected_next_action": "user-approval", "title": "a run"}
JSON
D --record "$ID" --phase 2 --run "$RUNB" --worktree "$WT" >/dev/null
J="$(A "$ID" --json)"
check "attach: a paused run is resumable" \
  "$(printf '%s' "$J" | jq -r '.dispatches[0].resumable')" "true"
check "attach: it finds a run's state under the branch-nested path" \
  "$(printf '%s' "$J" | jq -r '.dispatches[0].state.present')" "true"
check "attach: it reads the run's live expected_next_action through the pointer" \
  "$(printf '%s' "$J" | jq -r '.dispatches[0].state.expected_next_action')" "user-approval"
case "$(printf '%s' "$J" | jq -r '.dispatches[0].next')" in
  *"Phase 2"*) ok "attach: it routes a paused run back to Phase 2" ;;
  *) bad "attach: wrong next step for a paused run" ;;
esac

# THE POINTER IS A POINTER. Nothing copied the run's state under .priest/ —
# doing so would make priest-crusher-plugin's state depend on a dispatch store that a
# plain /priest-crusher run never creates, which is the design smell the invariants name
# outright.
check "no copy of STATE.json was made under the dispatch store" \
  "$(find "$CLONE/.priest" -name 'STATE.json' | wc -l | tr -d ' ')" "0"

# --- 6. the five different "no"s ----------------------------------------------
# Each needs its own response, and collapsing them into one is where a dropped
# run hides.
mv "$WT" "$WT.moved"
check "attach: a pruned worktree is not resumable" \
  "$(A "$ID" --json | jq -r '.dispatches[0].resumable')" "false"
case "$(A "$ID" --json | jq -r '.dispatches[0].state.reason')" in
  *"worktree is gone"*) ok "attach: it names the pruned worktree as the reason" ;;
  *) bad "attach: it did not name the pruned worktree" ;;
esac
mv "$WT.moved" "$WT"

# A run that is not paused: expected_next_action null means finished OR a turn
# still in flight, and those two are NOT guessed apart.
printf '{"phase":"done","expected_next_action":null}\n' > "$WT/.priest/priest-crusher/$RUNB/STATE.json"
r="$(A "$ID" --json | jq -r '.dispatches[0].reason')"
check "attach: a run that is not paused is not resumable" \
  "$(A "$ID" --json | jq -r '.dispatches[0].resumable')" "false"
case "$r" in
  *"finished, or a turn is still in flight"*) ok "attach: it declines to guess finished from in-flight" ;;
  *) bad "attach: it collapsed finished and in-flight: $r" ;;
esac

# A truncated STATE.json is a real state, not a hypothetical.
printf '{"phase":"3-ver\n' > "$WT/.priest/priest-crusher/$RUNB/STATE.json"
case "$(A "$ID" --json | jq -r '.dispatches[0].state.reason')" in
  *"not valid JSON"*) ok "attach: a truncated STATE.json is reported, not treated as absent" ;;
  *) bad "attach: a truncated STATE.json was misreported" ;;
esac

# A worktree with NO RUN recorded against it. `--run` and `--worktree` are
# independent flags, so this is reachable rather than hypothetical — and it is a
# different "no" from a missing file: the run was never handed over, instead of
# handed over and then lost. It needs its own dispatch, because `$ID` already
# carries a run and `--run` refuses an empty value, so it cannot be cleared back.
NRID="$(D --open 'a dispatch whose run was never handed over' 2>/dev/null)"
NRWT="$TMP/wt-norun"; mkdir -p "$NRWT"
D --record "$NRID" --worktree "$NRWT" >/dev/null
NRJ="$(A "$NRID" --json | jq -c '.dispatches[0].state')"
check "attach: a worktree with no recorded run is not present" \
  "$(printf '%s' "$NRJ" | jq -r '.present')" "false"
case "$(printf '%s' "$NRJ" | jq -r '.reason')" in
  *"names no run"*) ok "attach: it names the missing run as the reason" ;;
  *"no run state at"*) bad "attach: it collapsed a missing run into a missing state file" ;;
  *) bad "attach: wrong reason for a run-less worktree: $(printf '%s' "$NRJ" | jq -r '.reason')" ;;
esac
# A path built from an empty run id would carry a doubled separator, which is the
# shape the join produces when nothing guards it.
case "$NRJ" in
  *"//"*) bad "attach: the run-less branch emitted a malformed path: $NRJ" ;;
  *) ok "attach: no malformed path on the run-less branch" ;;
esac

# A dispatch directory whose record is gone looks identical to no dispatch and
# means something quite different, so it is reported rather than skipped.
mkdir -p "$CLONE/.priest/dispatch/ghost-20260101T000000Z"
J="$(A --json)"
check "attach: an unreadable dispatch is listed, not silently skipped" \
  "$(printf '%s' "$J" | jq '[.dispatches[] | select(.readable == false)] | length')" "1"
check "attach: an unreadable dispatch is not resumable" \
  "$(printf '%s' "$J" | jq -r '[.dispatches[] | select(.readable == false)][0].resumable')" "false"

# A finished dispatch stops being an attach point.
D --record "$ID" --phase done >/dev/null
check "attach: a dispatch at phase done is not resumable" \
  "$(A "$ID" --json | jq -r '.dispatches[0].resumable')" "false"

# --- 7. an absent store is an answer, not a failure --------------------------
check "attach: an absent store exits 0" \
  "$("$BIN/priest-attach" --repo "$TMP" >/dev/null 2>&1; echo $?)" "0"
check "attach: a read does not create the store" \
  "$([ ! -d "$TMP/.priest" ] && echo yes)" "yes"

# --- 8. the two invariants that make this safe to add -----------------------
#
# R49. A dispatch is not a decision: nobody was absent and nothing was answered
# in a human's place by opening one. A row here would inflate every published
# agreement rate and the count that opens Step 1's exit gate.
check "NO decision row was written by any of the above" \
  "$([ ! -s "$TMP/decisions.jsonl" ] && echo yes)" "yes"

# Asserted by content, not by trusting the run above: neither command may contain
# a write to a decisions log at all. tests/lifecycle-skills.test.sh holds the same
# property for every other command; this is the same check aimed at the two new
# ones, so the assertion lands in the commit that adds them.
for c in priest-dispatch priest-attach; do
  if grep -nE '>>[[:space:]]*"?\$?[A-Za-z_/.{}$-]*decisions\.jsonl' "$BIN/$c" >/dev/null 2>&1; then
    bad "$c appends to a decisions log"
  else
    ok "$c contains no append to a decisions log"
  fi
done

# priest-send reads the decisions log, the run envelopes and the issue feed. It
# must never learn to read this store — the record holds the user's task text
# verbatim and sits beside a priest-lurker bundle, the most identified artifact in this
# repo's orbit. Same assertion operations.jsonl already earns for itself.
if grep -nE 'dispatch_store|priest_dispatch_(root|dir|id)|dispatch\.json' "$BIN/priest-send" >/dev/null 2>&1; then
  bad "priest-send has learned to read the dispatch store"
else
  ok "priest-send does not read the dispatch store"
fi

# --help renders the header comment, and the header grows. A fixed line range
# truncated it silently once (the debug-store lines pushed --validate past line
# 42), so the window is anchored to the `Exit:` line and asserted here.
HELP="$("$BIN/priest-dispatch" --help 2>&1)"
check "--help reaches the Exit line" "$(printf '%s\n' "$HELP" | grep -c '^Exit:')" "1"
check "--help still documents --validate" "$(printf '%s\n' "$HELP" | grep -c -- '--validate <file>')" "1"
check "--help documents --debug-write" "$(printf '%s\n' "$HELP" | grep -c -- '--debug-write <id>')" "1"
check "--help renders no source below the header" "$(printf '%s\n' "$HELP" | grep -c 'set -uo pipefail')" "0"

# The debug object is the one optional field a later feature added to the record.
# It must validate when written through --record and be refused when malformed,
# by the same schema every other field is held to — tests/debug-store.test.sh
# holds the store itself; this holds only the record's shape.
DID="$(D --open "debug link shape" | sed 's#.*/##')"
D --record "$DID" --debug-link "trace=$CLONE/t/TRACE.md" --debug-link "context=$CLONE/t/CONTEXT.md" >/dev/null 2>&1
check "--debug-link writes a record the schema accepts" "$?" "0"
check "both links are read back" "$(jq -r '[.debug.links.trace, .debug.links.context] | map(. != null) | all' "$CLONE/.priest/dispatch/$DID/dispatch.json")" "true"
D --record "$DID" --debug-link "nope=/x" >/dev/null 2>&1
check "an out-of-vocabulary link kind is refused" "$?" "1"

# attach must not write the record it reads, either. The clearest form of that
# claim is a content check: no redirection into a dispatch record anywhere in it.
if grep -nE '>[[:space:]]*"?[^|]*dispatch\.json' "$BIN/priest-attach" >/dev/null 2>&1; then
  bad "priest-attach writes to a dispatch record"
else
  ok "priest-attach writes to no dispatch record"
fi

# --- 9. the vocabularies are single-sourced ----------------------------------
# The artifact names the command accepts and the stage names it accepts must not
# drift from the schema's own stage properties. Three copies of a vocabulary is
# the drift this repo is built to avoid.
SCH_STAGES="$(jq -r '.properties.stages.properties | keys_unsorted | join(" ")' "$SCHEMA")"
for st in $SCH_STAGES; do
  case "$(D --record "$ID" --stage "$st=skipped" >/dev/null 2>&1; echo $?)" in
    0) ok "the command accepts the schema's stage '$st'" ;;
    *) bad "the schema declares stage '$st' and the command refuses it" ;;
  esac
done

# --- the recorded order is RENDERED, not merely stored (t13) ---------------
# The protocol sends a resuming session to `priest-attach`, not to `--show`, so
# an order the render drops is an answer that session never sees — and it then
# reaches for `priest-decompose --order`, the default the human chose INSTEAD OF.
ORD_DEC="$TMP/ord-dec.json"
cat > "$ORD_DEC" <<'JSON'
{"schema":1,"assessment":{"verdict":"split-needed"},
 "tasks":[{"id":"t1","title":"one","tier":"standard","difficulty":3,"risk":3,"acceptance":["a"],"depends_on":[]},
          {"id":"t2","title":"two","tier":"standard","difficulty":3,"risk":3,"acceptance":["b"],"depends_on":[]},
          {"id":"t3","title":"three","tier":"standard","difficulty":3,"risk":3,"acceptance":["c"],"depends_on":[]}]}
JSON
ORD_ID="$(D --open "a split whose order was chosen" 2>/dev/null | tail -1 | sed 's|.*/||')"
D --record "$ORD_ID" --stage "ripper=ok:$ORD_DEC" --order t3,t1,t2 >/dev/null 2>&1
# Captured BEFORE grepping, not piped into `grep -q`. This file runs under
# `set -o pipefail`, and `grep -q` exits as soon as it matches, so the producer
# takes SIGPIPE and the pipeline reports failure ON A SUCCESSFUL MATCH.
ord_render="$(A 2>/dev/null)"
if printf '%s' "$ord_render" | grep -q "t3 -> t1 -> t2"; then
  ok "the recorded order is rendered in the text view"
else
  bad "the recorded order is not rendered — a resuming session cannot see the human answer"
fi

# --- both listings are newest-first BY TIME, not by slug --------------------
# Three ids whose slug order and timestamp order disagree: zulu is opened first,
# alpha last, so alphabetical and chronological are opposites.
D --open "zulu first"  >/dev/null 2>&1; sleep 1
D --open "mike second" >/dev/null 2>&1; sleep 1
D --open "alpha last"  >/dev/null 2>&1
first_listed="$(D --list 2>/dev/null | sed -n '2p' | awk '{print $1}')"
case "$first_listed" in
  alpha-last-*) ok "priest-dispatch --list leads with the newest, not the alphabetically-last" ;;
  *) bad "priest-dispatch --list led with [$first_listed], expected alpha-last-*" ;;
esac
first_attached="$(A --json 2>/dev/null | jq -r '.dispatches[0].id')"
case "$first_attached" in
  alpha-last-*) ok "priest-attach leads with the newest, not the alphabetically-last" ;;
  *) bad "priest-attach led with [$first_attached], expected alpha-last-*" ;;
esac

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
