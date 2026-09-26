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
# and reports agreement it never checked. Same rule as tests/void-floor.test.sh (deleted).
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
# THIS ASSERTION USED TO ACCEPT "Phase 0c" AND THAT WAS THE DEFECT, not the
# expectation. The fixture above records `lurker=invalid`, and the reading said
# "the stage artifacts below are already produced" — it counted stage ENTRIES,
# so a bundle that failed validation reported an artifact a later phase would go
# looking for. The `next` now names the stage to re-run, which is what a reader
# of a dispatch with a broken artifact actually needs.
case "$(printf '%s' "$J" | jq -r '.dispatches[0].next')" in
  *"re-run lurker"*) ok "attach: an invalid stage is named for re-run, not reported as produced" ;;
  *) bad "attach: wrong next step for a run-less dispatch with an invalid stage: $(printf '%s' "$J" | jq -r '.dispatches[0].next')" ;;
esac
case "$(printf '%s' "$J" | jq -r '.dispatches[0].next')" in
  *"already produced"*) bad "attach: an invalid stage still reads as an artifact already produced" ;;
  *) ok "attach: an invalid stage does not read as an artifact already produced" ;;
esac

# --- 4b. every pipeline position is separately expressible ---------------------
# The defect these cover: the run-less arm derived `next` from
# `(.stages | length) > 0` and read `status` nowhere, so FOUR distinct positions
# collapsed into one sentence — an invalid bundle, a skipped stage, a validated
# split awaiting its gate, and an approved split with a recorded order all said
# "the stage artifacts below are already produced". The order was extracted into
# the JSON and then never consulted on this arm, which is the same
# recompute-over-the-human-answer defect the split arm has a comment about.
#
# WHERE MORE THAN ONE POSITION IS UNRESOLVED AT ONCE, EVERY ONE IS REPORTED AND
# NONE IS RANKED. That is a recorded human decision at this run's plan gate, not a
# default: a precedence rule over positions x statuses exists nowhere in this
# repo, and inventing one in a jq branch would settle the resume semantics of
# priest by whoever happened to be editing the derivation.
mkstage() {  # mkstage <task-text> -> dispatch id, in its own store
  D --open "$1" 2>/dev/null | tail -1 | sed 's|.*/||'
}
SDEC="$TMP/split-dec.json"
cat > "$SDEC" <<'JSON'
{"tasks":[{"id":"t1","title":"one","tier":"standard","difficulty":3,"risk":3,"acceptance":["a"],"depends_on":[]},
          {"id":"t2","title":"two","tier":"standard","difficulty":3,"risk":3,"acceptance":["b"],"depends_on":[]}]}
JSON
nxt() { A "$1" --json | jq -r '.dispatches[0].next // ""'; }
rsn() { A "$1" --json | jq -r '.dispatches[0].reason // ""'; }

# A SKIPPED stage is told apart from an absent one, and is not read as produced.
SKIP_ID="$(mkstage 'a stage the user turned off')"
D --record "$SKIP_ID" --stage "lurker=skipped" >/dev/null 2>&1
ABSENT_ID="$(mkstage 'no stages at all')"
case "$(nxt "$SKIP_ID")" in
  *"already produced"*) bad "attach: a SKIPPED stage reads as an artifact already produced" ;;
  *"was skipped"*)      ok "attach: a skipped stage is named so a resume does not re-run it" ;;
  *) bad "attach: a skipped stage is not named: $(nxt "$SKIP_ID")" ;;
esac
check "attach: skipped and absent do not collapse to the same next" \
  "$([ "$(nxt "$SKIP_ID")" != "$(nxt "$ABSENT_ID")" ] && echo yes)" "yes"

# A validated split with NO recorded order stands at the gate.
GATE_ID="$(mkstage 'a split awaiting its gate')"
D --record "$GATE_ID" --stage "ripper=ok:$SDEC" >/dev/null 2>&1
case "$(nxt "$GATE_ID")" in
  *"stand at the split gate"*) ok "attach: a validated split with no order stands at the gate" ;;
  *) bad "attach: a validated split does not name the gate: $(nxt "$GATE_ID")" ;;
esac

# A recorded order names the FIRST CHILD OF THAT ORDER, re-read never recomputed.
# `t2,t1` is deliberately NOT the dependency-derived order, so an implementation
# that recomputed would answer t1 and fail here.
ORD_ID="$(mkstage 'a split whose order the human chose')"
D --record "$ORD_ID" --stage "ripper=ok:$SDEC" --order t2,t1 >/dev/null 2>&1
case "$(nxt "$ORD_ID")" in
  *"child t2"*) ok "attach: the recorded order is read, not recomputed (t2 leads, not t1)" ;;
  *) bad "attach: the recorded order was not read: $(nxt "$ORD_ID")" ;;
esac
case "$(nxt "$ORD_ID")" in
  *"stand at the split gate"*) bad "attach: still standing at the gate though the order is recorded" ;;
  *) ok "attach: a recorded order moves past the gate" ;;
esac

# BOTH FACTS REPORTED, ONLY ONE OF THEM UNRESOLVED — an invalid lurker beside an
# ok ripper WITH an order. A precedence rule would have to discard one of the two;
# this reports both. But the gate here has been ANSWERED, so exactly one position
# is outstanding and the unranked wording must NOT fire. The fixture was labelled
# "two positions unresolved" for two rounds, and that mislabelling is what made
# the round-3 AC artifact assert the opposite of what belongs here.
BOTH_ID="$(mkstage 'one unresolved position beside an answered gate')"
BB="$(D --path "$BOTH_ID" --artifact bundle)"; printf '{}\n' > "$BB"
D --record "$BOTH_ID" --stage "lurker=invalid:$BB" >/dev/null 2>&1
D --record "$BOTH_ID" --stage "ripper=ok:$SDEC" --order t2,t1 >/dev/null 2>&1
case "$(nxt "$BOTH_ID")" in
  *"re-run lurker"*) ok "attach: the broken stage is reported when a second position is also unresolved" ;;
  *) bad "attach: the broken stage was dropped: $(nxt "$BOTH_ID")" ;;
esac
case "$(nxt "$BOTH_ID")" in
  *"child t2"*) ok "attach: the recorded order survives beside a broken stage" ;;
  *) bad "attach: the recorded order was discarded: $(nxt "$BOTH_ID")" ;;
esac
# UNRESOLVED IS NOT THE SAME COUNT AS REPORTED, and this assertion was on the
# wrong fixture until it was. Above, the split gate HAS been answered — an order
# is recorded — so exactly one position is unresolved (the broken lurker) even
# though two things are reported. The unranked wording belongs on a record where
# two positions are genuinely outstanding: a broken stage AND a gate nobody has
# stood at.
case "$(rsn "$BOTH_ID")" in
  *"resumes before handover"*) ok "attach: an answered gate is not counted as an unresolved position" ;;
  *) bad "attach: a settled fact is counted as unresolved: $(rsn "$BOTH_ID")" ;;
esac
TWO_ID="$(mkstage 'two positions genuinely unresolved')"
TB="$(D --path "$TWO_ID" --artifact bundle)"; printf '{}\n' > "$TB"
D --record "$TWO_ID" --stage "lurker=invalid:$TB" >/dev/null 2>&1
D --record "$TWO_ID" --stage "ripper=ok:$SDEC" >/dev/null 2>&1
case "$(rsn "$TWO_ID")" in
  *"none is ranked"*) ok "attach: two genuinely unresolved positions are declared unranked" ;;
  *) bad "attach: the unranked reading is not declared: $(rsn "$TWO_ID")" ;;
esac
case "$(rsn "$TWO_ID")" in
  *"2 positions"*) ok "attach: two unresolved positions are counted as two" ;;
  *) bad "attach: the count of two unresolved positions is wrong: $(rsn "$TWO_ID")" ;;
esac
case "$(nxt "$TWO_ID")" in
  *"re-run lurker"*) ok "attach: the broken stage is reported beside an unanswered gate" ;;
  *) bad "attach: the broken stage was dropped: $(nxt "$TWO_ID")" ;;
esac
case "$(nxt "$TWO_ID")" in
  *"stand at the split gate"*) ok "attach: the unanswered gate is reported beside a broken stage" ;;
  *) bad "attach: the gate was dropped: $(nxt "$TWO_ID")" ;;
esac

# THE COUNT IS OF POSITIONS, NEVER OF CATEGORIES. Gate A round 3's finding: the
# count summed two FLAGS — "some stage is broken" as one, "the gate is unanswered"
# as one — so it could never exceed 2 however many positions were outstanding, and
# rendered "both" over three. Two fixtures, because each catches a different half:
# THREE_ID has an unanswered gate and would read 2 under the category count;
# TWOBROKE_ID has an ANSWERED gate, so its whole count comes from stages and it
# would read 1 — below the threshold, dropping the unranked reading entirely.
THREE_ID="$(mkstage 'three positions genuinely unresolved')"
T3B="$(D --path "$THREE_ID" --artifact bundle)"; printf '{}\n' > "$T3B"
D --record "$THREE_ID" --stage "lurker=invalid:$T3B" >/dev/null 2>&1
D --record "$THREE_ID" --stage "gleaner=failed" >/dev/null 2>&1
D --record "$THREE_ID" --stage "ripper=ok:$SDEC" >/dev/null 2>&1
case "$(rsn "$THREE_ID")" in
  *"3 positions"*) ok "attach: three unresolved positions are counted as three, not as two categories" ;;
  *) bad "attach: the count is of categories, not positions: $(rsn "$THREE_ID")" ;;
esac
case "$(rsn "$THREE_ID")" in
  *both*) bad "attach: 'both' is said over three positions: $(rsn "$THREE_ID")" ;;
  *) ok "attach: the unranked wording does not assume exactly two" ;;
esac
for s in lurker gleaner "split gate"; do
  case "$(nxt "$THREE_ID")" in
    *"$s"*) ok "attach: $s is named among three outstanding positions" ;;
    *) bad "attach: $s is missing from a three-position reading: $(nxt "$THREE_ID")" ;;
  esac
done

TWOBROKE_ID="$(mkstage 'two broken stages past an answered gate')"
T2B="$(D --path "$TWOBROKE_ID" --artifact bundle)"; printf '{}\n' > "$T2B"
D --record "$TWOBROKE_ID" --stage "lurker=invalid:$T2B" >/dev/null 2>&1
D --record "$TWOBROKE_ID" --stage "gleaner=failed" >/dev/null 2>&1
D --record "$TWOBROKE_ID" --stage "ripper=ok:$SDEC" --order t2,t1 >/dev/null 2>&1
case "$(rsn "$TWOBROKE_ID")" in
  *"2 positions"*) ok "attach: two broken stages count two even with the gate answered" ;;
  *) bad "attach: broken stages are counted as one category: $(rsn "$TWOBROKE_ID")" ;;
esac
case "$(nxt "$TWOBROKE_ID")" in
  *"child t2"*) ok "attach: the recorded order survives two broken stages" ;;
  *) bad "attach: the order was dropped: $(nxt "$TWOBROKE_ID")" ;;
esac

# THE TWO CASES GATE A FOUND UNREACHABLE. Both were `elif` rungs that could only
# fire in the configuration where nothing was at stake, so both passed their
# original criterion and failed in use. They are asserted here because a fix
# without a test is the same unreachability one layer up.
#
# (a) A RECORDED ORDER IS READ EVEN WHEN RIPPER IS BROKEN. The split step used to
# be guarded on `ripper.status == "ok"`, so a `ripper=invalid` beside a recorded
# order did not lose a race — it never entered one, and the order vanished in
# silence. That is the exact defect this arm exists to remove, surviving for one
# configuration.
BADORD_ID="$(mkstage 'an order recorded beside a broken ripper')"
D --record "$BADORD_ID" --stage "ripper=ok:$SDEC" --order t2,t1 >/dev/null 2>&1
D --record "$BADORD_ID" --stage "ripper=invalid:$SDEC" >/dev/null 2>&1
case "$(nxt "$BADORD_ID")" in
  *"child t2"*) ok "attach: a recorded order is read even when ripper is recorded invalid" ;;
  *) bad "attach: the order was dropped because ripper was not ok: $(nxt "$BADORD_ID")" ;;
esac
case "$(nxt "$BADORD_ID")" in
  *disagree*) ok "attach: a broken ripper beside a recorded order is stated as a disagreement" ;;
  *) bad "attach: the contradiction was resolved silently: $(nxt "$BADORD_ID")" ;;
esac

# (b) A SKIPPED STAGE IS NAMED EVEN WHEN ANOTHER STAGE IS OK — the configuration
# `priest-config set ripper off` produces on every run. The naming used to sit
# below the artifact fallback, so it fired only when NO stage was `ok`.
SKIPOK_ID="$(mkstage 'a skipped stage beside a healthy one')"
SB="$(D --path "$SKIPOK_ID" --artifact bundle)"; printf '{}\n' > "$SB"
D --record "$SKIPOK_ID" --stage "lurker=ok:$SB" >/dev/null 2>&1
D --record "$SKIPOK_ID" --stage "ripper=skipped" >/dev/null 2>&1
case "$(nxt "$SKIPOK_ID")" in
  *"ripper was skipped"*) ok "attach: a skipped stage is named even when another stage produced an artifact" ;;
  *) bad "attach: the skipped stage is invisible beside a healthy one: $(nxt "$SKIPOK_ID")" ;;
esac
case "$(nxt "$SKIPOK_ID")" in
  *"produced by lurker"*) ok "attach: the healthy stage keeps its artifact beside a skipped one" ;;
  *) bad "attach: the healthy artifact was lost: $(nxt "$SKIPOK_ID")" ;;
esac

# --- 4c. gleaner, and the refusal the arm must NOT lose -----------------------
# gleaner runs at Phase 3, AFTER the run, so a dispatch whose run is no longer
# paused may still owe its issue report. The arm that reads this is the one place
# that REFUSES to distinguish finished from mid-turn — so the gleaner step is
# conditional, and the refusal has to survive verbatim. Both halves are asserted,
# because a `next` naming gleaner and a `reason` that had quietly started
# claiming the run finished would satisfy a one-sided check.
GL_WT="$TMP/gl-wt"; GL_RUN="fix/finished-no-gleaner"
mkdir -p "$GL_WT/.priest/priest-crusher/$GL_RUN"
cat > "$GL_WT/.priest/priest-crusher/$GL_RUN/STATE.json" <<'JSON'
{"phase":"done","expected_next_action":null,"title":"a finished run"}
JSON
GL_ID="$(mkstage 'a run with no gleaner report')"
D --record "$GL_ID" --run "$GL_RUN" --worktree "$GL_WT" >/dev/null 2>&1
case "$(nxt "$GL_ID")" in
  *gleaner*) ok "attach: a run with no gleaner report names gleaner as what is left" ;;
  *) bad "attach: gleaner is never named: $(nxt "$GL_ID")" ;;
esac
case "$(rsn "$GL_ID")" in
  *"finished, or a turn is still in flight"*)
    ok "attach: naming gleaner did not cost the refusal to distinguish finished from mid-turn" ;;
  *) bad "attach: the arm stopped refusing to guess finished from mid-turn: $(rsn "$GL_ID")" ;;
esac
# And a dispatch whose gleaner IS recorded does not get told to run it.
GL2_ID="$(mkstage 'a run whose gleaner ran')"
GL_REP="$(D --path "$GL2_ID" --artifact report)"; printf '{}\n' > "$GL_REP"
D --record "$GL2_ID" --run "$GL_RUN" --worktree "$GL_WT" >/dev/null 2>&1
D --record "$GL2_ID" --stage "gleaner=ok:$GL_REP" >/dev/null 2>&1
case "$(nxt "$GL2_ID")" in
  *gleaner*) bad "attach: gleaner is named though its report is recorded: $(nxt "$GL2_ID")" ;;
  *) ok "attach: a recorded gleaner report is not asked for again" ;;
esac
# `ok` IS THE ONLY STATUS THAT MEANS A REPORT EXISTS, in this arm as in the
# run-less one. This read `null or "failed"`, so `invalid` — the exact status the
# whole change exists to stop reading as an artifact — was treated as a produced
# report, and the two arms of one derivation disagreed about one word.
GL3_ID="$(mkstage 'a gleaner report that failed validation')"
GL3_REP="$(D --path "$GL3_ID" --artifact report)"; printf '{}\n' > "$GL3_REP"
D --record "$GL3_ID" --run "$GL_RUN" --worktree "$GL_WT" >/dev/null 2>&1
D --record "$GL3_ID" --stage "gleaner=invalid:$GL3_REP" >/dev/null 2>&1
case "$(nxt "$GL3_ID")" in
  *gleaner*) ok "attach: an INVALID gleaner report is not read as a produced one" ;;
  *) bad "attach: gleaner=invalid reads as a produced report: $(nxt "$GL3_ID")" ;;
esac

# THE SPLIT ARM OWES THE SAME READING, and this covers it. gleaner is a
# once-per-DISPATCH Phase-3 step, so a split whose children are all finished
# still owes its issue report — and that arm returned `next: null`, "nothing left
# to do", which is the one place a whole outstanding stage could vanish. Gate A
# found the branch correct and asserted by nothing, which is how it would have
# regressed silently.
SPLITGL_ID="$(mkstage 'a split whose children are done and gleaner is not')"
for c in c1 c2; do
  cwt="$TMP/sg-$c"; crun="fix/child-$c"
  mkdir -p "$cwt/.priest/priest-crusher/$crun"
  cat > "$cwt/.priest/priest-crusher/$crun/STATE.json" <<'JSON'
{"phase":"done","expected_next_action":null,"title":"a finished child"}
JSON
done
D --record "$SPLITGL_ID" --stage "ripper=ok:$SDEC" --order t1,t2 >/dev/null 2>&1
D --record "$SPLITGL_ID" --child t1 --run "fix/child-c1" --worktree "$TMP/sg-c1" >/dev/null 2>&1
D --record "$SPLITGL_ID" --child t2 --run "fix/child-c2" --worktree "$TMP/sg-c2" >/dev/null 2>&1
case "$(nxt "$SPLITGL_ID")" in
  *gleaner*) ok "attach: a split with every child finished still names the outstanding gleaner report" ;;
  *) bad "attach: the split arm loses gleaner when the children are done: $(nxt "$SPLITGL_ID")" ;;
esac
case "$(rsn "$SPLITGL_ID")" in
  *"finished or mid-turn"*) ok "attach: the split arm keeps its refusal to claim the children finished" ;;
  *) bad "attach: the split arm stopped refusing to guess finished from mid-turn: $(rsn "$SPLITGL_ID")" ;;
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
# The stage names the command accepts come from ONE list, `PRIEST_STAGES` in
# lib/priest-present.sh. The schema used to carry a second copy in three places
# and this section checked only one direction of it — a stage added to the
# registry and forgotten in the schema passed. The schema now names no stage, so
# there is nothing to forget: this checks that it stays that way, and that the
# command agrees with the registry in both directions.
REG_STAGES="$(bash -c '. "$1/lib/priest-present.sh"; priest_stage_names' _ "$REPO" | tr '\n' ' ')"
if [ -n "${REG_STAGES// /}" ]; then ok "the stage registry was read ($REG_STAGES)"
else bad "the stage registry read empty — the checks below are vacuous"; fi
for st in $REG_STAGES; do
  case "$(D --record "$ID" --stage "$st=skipped" >/dev/null 2>&1; echo $?)" in
    0) ok "the command accepts the registry's stage '$st'" ;;
    *) bad "the registry declares stage '$st' and the command refuses it" ;;
  esac
done
case "$(D --record "$ID" --stage "prowler=skipped" >/dev/null 2>&1; echo $?)" in
  0) bad "the command accepted 'prowler', a stage the registry does not declare" ;;
  *) ok "the command refuses a stage the registry does not declare" ;;
esac
_sch_names="$(jq -r '[(.properties.stages.properties // {} | keys[]),
                      (.properties.stage_plan.properties // {} | keys[] | select(. != "basis" and . != "reason"))]
                     | join(" ")' "$SCHEMA")"
if [ -z "$_sch_names" ]; then ok "the schema names no stage, so the registry is the only list"
else bad "the schema names stages again ($_sch_names) — a second list a new stage would have to find"; fi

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

# --- one row per parent: the title, and a state per child --------------------
# The summary row used to be labelled by the NEXT CHILD's title, or by
# `(no split recorded)` for a leaf, so no row named the dispatch itself. It is now
# labelled by the record's one-line `.title`, and a split carries one state per
# child in the recorded order. Each of the four states is built from real state
# files here, plus the fifth word for a child whose state cannot be read.
# The decomposition goes where the protocol writes it — beside the record, at the
# path `--path --artifact decomposition` names — because that is the one place
# attach reads child titles from.
PT_ID="$(D --open "a long ask whose text must never reach the summary row" --title "One row per parent" 2>/dev/null)"
PT_DEC="$(D --path "$PT_ID" --artifact decomposition)"
cat > "$PT_DEC" <<'JSON'
{"schema":1,"assessment":{"verdict":"split-needed"},
 "tasks":[{"id":"t1","title":"the finished one","tier":"standard","difficulty":3,"risk":3,"acceptance":["a"],"depends_on":[]},
          {"id":"t2","title":"the paused one","tier":"standard","difficulty":3,"risk":3,"acceptance":["b"],"depends_on":[]},
          {"id":"t3","title":"the running one","tier":"standard","difficulty":3,"risk":3,"acceptance":["c"],"depends_on":[]},
          {"id":"t4","title":"the lost one","tier":"standard","difficulty":3,"risk":3,"acceptance":["d"],"depends_on":[]},
          {"id":"t5","title":"the unstarted one","tier":"standard","difficulty":3,"risk":3,"acceptance":["e"],"depends_on":[]}]}
JSON
D --record "$PT_ID" --stage "ripper=ok:$PT_DEC" --order t2,t1,t3,t4,t5 >/dev/null 2>&1
pt_child() {  # <id> <phase> <expected_next_action as JSON>
  local wt="$TMP/pt-$1" run="feat/pt-$1"
  mkdir -p "$wt/.priest/priest-crusher/$run"
  printf '{"phase":"%s","expected_next_action":%s,"title":"a child"}\n' "$2" "$3" \
    > "$wt/.priest/priest-crusher/$run/STATE.json"
  D --record "$PT_ID" --child "$1" --run "$run" --worktree "$wt" >/dev/null 2>&1
}
pt_child t1 "done" null
pt_child t2 execute '"user-approval"'
pt_child t3 review null
D --record "$PT_ID" --child t4 --run "feat/pt-t4" --worktree "$TMP/pt-gone" >/dev/null 2>&1
PT_J="$(A --json 2>/dev/null | jq -c --arg i "$PT_ID" '.dispatches[] | select(.id == $i)')"
check "attach --json: a dispatch row carries its recorded title" \
  "$(jq -r '.title' <<<"$PT_J")" "One row per parent"
check "attach --json: child_status follows the recorded order, not the record order" \
  "$(jq -r '[.child_status[].id] | join(",")' <<<"$PT_J")" "t2,t1,t3,t4,t5"
check "attach --json: each child carries its decomposition title" \
  "$(jq -r '.child_status[] | select(.id == "t3") | .title' <<<"$PT_J")" "the running one"
check "attach --json: a child whose run wrote phase done reads done" \
  "$(jq -r '.child_status[] | select(.id == "t1") | .state' <<<"$PT_J")" "done"
check "attach --json: a child with a non-null expected_next_action reads paused" \
  "$(jq -r '.child_status[] | select(.id == "t2") | .state' <<<"$PT_J")" "paused"
check "attach --json: a started child neither paused nor done reads running" \
  "$(jq -r '.child_status[] | select(.id == "t3") | .state' <<<"$PT_J")" "running"
check "attach --json: a child whose state cannot be read reads unknown, not a guess" \
  "$(jq -r '.child_status[] | select(.id == "t4") | .state' <<<"$PT_J")" "unknown"
check "attach --json: an ordered child with no run recorded reads unstarted" \
  "$(jq -r '.child_status[] | select(.id == "t5") | .state' <<<"$PT_J")" "unstarted"
check "attach --json: a single-run row carries no child_status" \
  "$(A --json 2>/dev/null | jq -r --arg i "$ID" '.dispatches[] | select(.id == $i) | .child_status')" "null"

pt_row="$(A 2>/dev/null | grep -F "$PT_ID")"
case "$pt_row" in
  "  One row per parent "*) ok "attach: the summary row leads with the dispatch title" ;;
  *) bad "attach: the summary row does not lead with the title: [$pt_row]" ;;
esac
case "$pt_row" in
  *"the paused one"*|*"(no split recorded)"*) bad "attach: the row still names the next child: [$pt_row]" ;;
  *) ok "attach: the row no longer names the next child" ;;
esac
case "$pt_row" in
  *"a long ask whose text"*) bad "attach: the summary row prints task text" ;;
  *) ok "attach: the summary row carries no task text" ;;
esac
case "$pt_row" in
  *"children t2 paused, t1 done, t3 running, t4 unknown, t5 unstarted"*)
    ok "attach: the row summarises each child's state in the recorded order" ;;
  *) bad "attach: no compact child summary on the row: [$pt_row]" ;;
esac
case "$pt_row" in
  *"order t2 -> t1 -> t3 -> t4 -> t5") ok "attach: the recorded order still ends the row" ;;
  *) bad "attach: the recorded order was lost from the row: [$pt_row]" ;;
esac

# A record from before `title` existed names itself by its id's slug — the same
# fallback `priest-dispatch --show` prints, so the two views agree.
OLD_ID="$(D --open "a record older than the title field" 2>/dev/null)"
OLD_REC="$(D --path "$OLD_ID")/dispatch.json"
jq 'del(.title)' "$OLD_REC" > "$OLD_REC.tmp" && mv "$OLD_REC.tmp" "$OLD_REC"
check "attach --json: a pre-title record falls back to the id slug" \
  "$(A --json 2>/dev/null | jq -r --arg i "$OLD_ID" '.dispatches[] | select(.id == $i) | .title')" \
  "a-record-older-than-the-title-field"
case "$(A 2>/dev/null | grep -F "$OLD_ID")" in
  "  a-record-older-than-the-title-field "*) ok "attach: and the summary row leads with that slug" ;;
  *) bad "attach: the pre-title row does not lead with the slug" ;;
esac

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
