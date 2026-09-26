#!/usr/bin/env bash
# preflight-volume.test.sh — what the Phase 0a preflight reading is allowed to cost.
#
# THE DEFECT THIS HOLDS. `bin/priest-attach` answers two different questions with
# one render. Named a dispatch id it answers "what does it take to continue THIS
# one", which genuinely wants every field. Named none it answers the question the
# protocol asks at Phase 0a, whose contract in `skills/priest/SKILL.md` is ONE
# LINE — the `prior dispatches` event: how many records, the command that lists
# them, and how many hold a run PAUSED AT A GATE. It was spending the full reading
# on that: measured on the development clone at 25 records, 354 lines and 96,252
# bytes, almost all of it one field (`task`, ~2000 characters per record). A
# preflight read that costs a hundred kilobytes scrolls the gate it exists to
# announce off the screen.
#
# What is asserted here, in five groups:
#   0. the fixture store is really populated, so no later group can pass by
#      comparing nothing against nothing (the rule tests/void-floor.test.sh (deleted) keeps);
#   1. THE ZERO-RECORD BOUNDARY FIRST — an absent store and a present-but-empty
#      store both short-circuit BEFORE the render, so they are precisely the paths
#      a render change breaks without anything noticing;
#   2. the line bound: at most (records + 5), with both numbers counted from the
#      SAME store, because two stores would make the comparison meaningless;
#   3. what must NOT have changed — `--json` byte-identical over one store, and
#      the by-id reading still complete. Plus a static guard that keeps the
#      byte-identity true in future, since the live half of this comparison stops
#      discriminating once the change it measures is history;
#   4. the three contracted figures, and the one substitution that would silently
#      falsify one of them: PAUSED IS NOT RESUMABLE. On the development clone they
#      read 0 and 7, so a paused count read off `.resumable` publishes a figure
#      seven times wrong. The fixture makes them differ on purpose.
#
# Usage: bash tests/preflight-volume.test.sh

set -uo pipefail

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
BIN="$REPO/bin"

command -v jq >/dev/null 2>&1 || { echo "SKIP: jq not installed"; exit 77; }
command -v git >/dev/null 2>&1 || { echo "SKIP: git not installed"; exit 77; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
# Never through the real config, error log or decision log — all three are
# instruments, and a suite that provokes refusals into them measures itself.
export PRIEST_CONFIG=/dev/null
export PRIEST_ERROR_LOG="$TMP/errors.jsonl"
export PRIEST_LOG="$TMP/decisions.jsonl"

pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }
check(){ if [ "$2" = "$3" ]; then ok "$1 ($3)"; else bad "$1 — want '$3', got '$2'"; fi; }

CLONE="$TMP/clone"; mkdir -p "$CLONE"; git -C "$CLONE" init -q . 2>/dev/null
D() { "$BIN/priest-dispatch" --repo "$CLONE" "$@"; }
A() { "$BIN/priest-attach" --repo "$CLONE" "$@"; }

# Counted from the store itself rather than from a variable the test increments,
# so the bound in group 2 is checked against what is on disk and not against the
# test's own idea of it.
# COUNTED NUL-SAFELY, and this is the correction that matters most in this file.
# The first draft counted with `find | wc -l`, which counts LINES rather than
# directories — so a dispatch directory whose name contained a newline inflated
# this denominator by exactly as much as it inflated the rendered line count, and
# the bound assertion below passed while the bound was actually violated. A
# vacuous pass in the one place this suite exists to be rigorous.
records() {
  find "$CLONE/.priest/dispatch" -mindepth 1 -maxdepth 1 -type d -print0 2>/dev/null \
    | tr -cd '\0' | wc -c | tr -d ' '
}

# --- 1. THE ZERO-RECORD BOUNDARY --------------------------------------------
# Both of these return before the render, which is exactly why they are first: a
# render change cannot be observed here, so nothing else in this file would catch
# their regression.
EMPTY="$TMP/no-store"; mkdir -p "$EMPTY"; git -C "$EMPTY" init -q . 2>/dev/null
absent_out="$("$BIN/priest-attach" --repo "$EMPTY" 2>&1)"; absent_rc=$?
check "an absent store exits 0 — nothing to attach to is an answer, not a failure" "$absent_rc" "0"
check "an absent store stays within the bound at n=0" \
  "$([ "$(printf '%s\n' "$absent_out" | wc -l | tr -d ' ')" -le 5 ] && echo yes)" "yes"
case "$absent_out" in
  *"Nothing to attach to"*) ok "an absent store keeps priest-attach's own answer" ;;
  *) bad "an absent store lost its answer: [$absent_out]" ;;
esac

mkdir -p "$CLONE/.priest/dispatch"
empty_out="$(A 2>&1)"; empty_rc=$?
check "a present-but-empty store exits 0" "$empty_rc" "0"
check "a present-but-empty store stays within the bound at n=0" \
  "$([ "$(printf '%s\n' "$empty_out" | wc -l | tr -d ' ')" -le 5 ] && echo yes)" "yes"

# --- 0. the fixture is really populated -------------------------------------
# Built here rather than at the top because group 1 needs the store empty first.
# Three never-handed-over records and one that will be given a paused run, so
# `resumable` and `paused` cannot coincide by accident.
PAUSED_ID="$(D --open 'a dispatch whose run is sitting at a gate' 2>/dev/null | tail -1 | sed 's|.*/||')"
sleep 1
D --open 'a dispatch that never reached handover' >/dev/null 2>&1; sleep 1
D --open 'another that never reached handover'    >/dev/null 2>&1; sleep 1
SPLIT_DEC="$TMP/split.json"
cat > "$SPLIT_DEC" <<'JSON'
{"schema":1,"assessment":{"verdict":"split-needed"},
 "tasks":[{"id":"t1","title":"one","tier":"standard","difficulty":3,"risk":3,"acceptance":["a"],"depends_on":[]},
          {"id":"t2","title":"two","tier":"standard","difficulty":3,"risk":3,"acceptance":["b"],"depends_on":[]},
          {"id":"t3","title":"three","tier":"standard","difficulty":3,"risk":3,"acceptance":["c"],"depends_on":[]}]}
JSON
SPLIT_ID="$(D --open 'a split whose order the human chose' 2>/dev/null | tail -1 | sed 's|.*/||')"
D --record "$SPLIT_ID" --stage "ripper=ok:$SPLIT_DEC" --order t3,t1,t2 >/dev/null 2>&1

# The paused run: a worktree with a real STATE.json carrying a non-null
# expected_next_action, which is the whole of the paused predicate.
WT="$TMP/wt"; RUN="fix/sitting-at-a-gate"
mkdir -p "$WT/.priest/priest-crusher/$RUN"
cat > "$WT/.priest/priest-crusher/$RUN/STATE.json" <<'JSON'
{"phase":"handover","expected_next_action":"user-approval","title":"sitting at a gate"}
JSON
D --record "$PAUSED_ID" --run "$RUN" --worktree "$WT" >/dev/null 2>&1

# An UNREADABLE record — a dispatch directory whose record is gone. It must render
# and must count toward NEITHER figure, because an unknown is not a yes.
BROKEN="$CLONE/.priest/dispatch/broken-record-20260101T000000Z"; mkdir -p "$BROKEN"

N="$(records)"
check "self-check: the fixture store is populated" "$([ "$N" -ge 5 ] && echo yes)" "yes"

# --- 2. the line bound, both numbers from the same store ---------------------
out="$(A 2>&1)"
lines="$(printf '%s\n' "$out" | wc -l | tr -d ' ')"
if [ "$lines" -le $((N + 5)) ]; then
  ok "the bounded summary fits records+5 (records=$N, bound=$((N+5)), lines=$lines)"
else
  bad "the bounded summary overran: records=$N, bound=$((N+5)), lines=$lines"
fi
# One line per record, and every record present. A bound met by DROPPING records
# would satisfy the arithmetic and defeat the purpose.
for id in "$PAUSED_ID" "$SPLIT_ID" "broken-record-20260101T000000Z"; do
  case "$out" in
    *"$id"*) ok "the summary names record $id" ;;
    *) bad "the summary dropped record $id — a bound met by hiding records is not a bound" ;;
  esac
done
case "$out" in
  *"Phase null"*) bad "an unreadable record rendered 'Phase null'" ;;
  *"UNREADABLE"*) ok "an unreadable record renders UNREADABLE rather than a null phase" ;;
  *) bad "an unreadable record rendered neither UNREADABLE nor a null phase" ;;
esac
# The task text is what made this 96KB. It must not be back.
case "$out" in
  *"a dispatch that never reached handover"*)
     bad "the summary prints task text — that field is the byte bulk this bounds" ;;
  *) ok "the summary carries no task text" ;;
esac

# --- 3. what must NOT have changed -------------------------------------------
# The AC as written: `--json` byte-identical over the SAME store, against the
# revision of this file that predates the change. Resolved from origin/main, with
# main as the fallback; the pre-change copy is staged in a bin/+lib/ layout
# because the command resolves its library as `$HERE/../lib`, so a copy anywhere
# else cannot load and would "differ" for a reason that is not the change.
# ANCHORED TO THE FORK POINT, not to a branch tip. `origin/main` moves: any
# unrelated commit touching this file before the branch merges would make this
# group compare against a diff that has nothing to do with the change, and it
# would then fail — or worse, mask a real regression — for a reason that is not
# about the code under review. `merge-base` is the commit this branch forked
# from, which is the definition of "pre-change" and does not move when main does.
PRE_REF=""
if base="$(git -C "$REPO" merge-base HEAD origin/main 2>/dev/null)" && [ -n "$base" ] \
   && git -C "$REPO" cat-file -e "$base:bin/priest-attach" 2>/dev/null; then
  PRE_REF="$base"
else
  for ref in origin/main main; do
    if git -C "$REPO" cat-file -e "$ref:bin/priest-attach" 2>/dev/null; then PRE_REF="$ref"; break; fi
  done
fi
if [ -n "$PRE_REF" ]; then
  mkdir -p "$TMP/pre/bin"
  git -C "$REPO" show "$PRE_REF:bin/priest-attach" > "$TMP/pre/bin/priest-attach" 2>/dev/null
  chmod +x "$TMP/pre/bin/priest-attach"
  ln -sfn "$REPO/lib" "$TMP/pre/lib"
  # NARROWED TO EXCLUDE `next` AND `reason`, and the reason belongs here rather
  # than in a commit message.
  #
  # This comparison is byte-for-byte against `origin/main` computed at RUNTIME —
  # there is no stored baseline, so there is nothing to "re-pin" when the output
  # changes ON PURPOSE. It was written to catch `--json` moving as a SIDE EFFECT
  # of a change that was not about `--json`, and that is still what it does for
  # every other field.
  #
  # `next` and `reason` are the two fields a change to the re-entry DERIVATION
  # exists to alter — the run-less arm was made to read `stages[].status` and the
  # recorded order instead of counting stage entries, which is a deliberate
  # change to exactly these two strings and to nothing else. Comparing them here
  # would mean a derivation can never be improved without deleting this
  # assertion, which is a worse outcome than narrowing it: the shape, the field
  # set, the ordering, the counts and every other value stay pinned.
  #
  # What actually protects the contract long-term is the STRUCTURAL assertion
  # below — that the `--json` emission precedes the render — and that one is
  # untouched. This block was always the half its own comment calls live, the one
  # that "stops discriminating the moment this change is itself the content of
  # origin/main".
  # NO `-S`. The first version sorted keys, which silently dropped key ORDERING
  # from the comparison — a property the comment above explicitly claims stays
  # pinned. `del()` preserves order on its own, so `-S` bought nothing the
  # narrowing needed and cost the one thing the narrowing promised to keep.
  #
  # `title` AND `child_status` ARE DROPPED TOO, for the same reason and no wider.
  # They are the two fields the one-row-per-parent change ADDED on purpose — the
  # dispatch's one-line name and the per-child state list — so the pre-change
  # file cannot emit them and comparing them would fail on the change itself.
  # Adding is all it did: every field that existed before is still compared.
  strip_next() { jq 'if type=="object" and has("dispatches")
                     then .dispatches |= map(del(.next, .reason, .title, .child_status)) else . end' "$1" 2>/dev/null || cat "$1"; }
  "$TMP/pre/bin/priest-attach" --repo "$CLONE" --json > "$TMP/json-pre.txt" 2>&1
  A --json > "$TMP/json-now.txt" 2>&1
  strip_next "$TMP/json-pre.txt" > "$TMP/json-pre-cmp.txt"
  strip_next "$TMP/json-now.txt" > "$TMP/json-now-cmp.txt"
  if diff -q "$TMP/json-pre-cmp.txt" "$TMP/json-now-cmp.txt" >/dev/null 2>&1; then
    ok "--json is identical to $PRE_REF over the same store, every field but next/reason"
  else
    bad "--json changed against $PRE_REF outside next/reason: $(diff "$TMP/json-pre-cmp.txt" "$TMP/json-now-cmp.txt" | head -3 | tr '\n' ' ')"
  fi
else
  bad "could not resolve a pre-change revision of bin/priest-attach from origin/main or main"
fi

# THE DURABLE HALF. The live diff above stops discriminating the moment this
# change is itself the content of origin/main — it then compares the file with
# itself and agrees for free. What keeps `--json` safe afterwards is structural:
# the JSON is emitted and the command exits BEFORE the render, so no render can
# reach it. Asserted on line order rather than on output, because that is the
# property, and a future edit that moved the emission below the render — or made
# it read $ID — would pass every output comparison on this branch and break the
# contract for everyone downstream.
json_exit="$(grep -n 'jq -n --arg r "\$ROOT" --argjson d "\$ALL"' "$BIN/priest-attach" | head -1 | cut -d: -f1)"
render_at="$(grep -n '^# --- the render' "$BIN/priest-attach" | head -1 | cut -d: -f1)"
if [ -n "$json_exit" ] && [ -n "$render_at" ] && [ "$json_exit" -lt "$render_at" ]; then
  ok "the --json emission precedes the render, so no render can alter it (json:$json_exit render:$render_at)"
else
  bad "the --json emission no longer precedes the render (json:${json_exit:-?} render:${render_at:-?})"
fi

# The full reading is still reachable by naming an id — the other half of AC2,
# and the reason bounding the default view is not a loss of information.
byid="$(A "$PAUSED_ID" 2>&1)"
case "$byid" in
  *"task      :"*) ok "the by-id reading still carries the task field" ;;
  *) bad "the by-id reading lost the task field" ;;
esac
case "$byid" in
  *"attach    :"*) ok "the by-id reading still carries the attach verdict" ;;
  *) bad "the by-id reading lost the attach verdict" ;;
esac
byid_lines="$(printf '%s\n' "$byid" | wc -l | tr -d ' ')"
check "the by-id reading is not itself bounded — it is the full reading" \
  "$([ "$byid_lines" -gt 5 ] && echo yes)" "yes"

# --- 4. the three contracted figures, and paused != resumable ----------------
# Pinned to the summary line's own shape. NOT to the bare word "records", which
# already appears inside task text on a real store and would match a line that
# carries no figure at all.
if printf '%s\n' "$out" | grep -qE '^[0-9]+ records · [0-9]+ paused at a gate · [0-9]+ resumable$'; then
  ok "the summary carries the record count and the paused-at-a-gate count in one line"
else
  bad "the summary is missing the contracted counts line"
fi
case "$out" in
  *"priest-dispatch --list"*) ok "the summary names the command that lists them" ;;
  *) bad "the summary names no listing command" ;;
esac

counts="$(printf '%s\n' "$out" | grep -E '^[0-9]+ records · ' | head -1)"
# Extracted by PATTERN, not by field position: the separator is a multi-byte `·`
# that awk counts as a field of its own, so positional indices silently pick up
# the separator instead of the number — which is how the first draft of this case
# compared "1" against "·" and reported a failure that was entirely its own.
got_n="$(printf '%s' "$counts" | sed -E 's/^([0-9]+) records .*/\1/')"
got_p="$(printf '%s' "$counts" | sed -E 's/.* ([0-9]+) paused at a gate .*/\1/')"
got_r="$(printf '%s' "$counts" | sed -E 's/.* ([0-9]+) resumable$/\1/')"
check "the reported record count matches the store" "$got_n" "$N"
# One paused run in the fixture, and more than one resumable. The point is not
# the literal numbers but that they DIFFER: a paused count read off `.resumable`
# would report the larger one, which is the substitution this case exists to
# refuse. Measured on the development clone as 0 paused against 7 resumable.
check "exactly the one genuinely paused run is counted" "$got_p" "1"
if [ "${got_r:-0}" -gt "${got_p:-0}" ]; then
  ok "resumable ($got_r) exceeds paused ($got_p) — the two figures are not the same field"
else
  bad "paused ($got_p) and resumable ($got_r) did not diverge — the fixture cannot discriminate them"
fi
# And the summary's paused count agrees with the by-id render's own reading of the
# same record. read_one derives "paused" for its prose and emits no boolean, so
# the summary must recompute — which is how two notions of one word drift apart.
case "$byid" in
  *"is paused at user-approval"*) ok "the by-id render agrees the same record is paused" ;;
  *) bad "the summary counts a paused run the by-id render does not report as paused" ;;
esac

# The order the human chose at the split gate survives into the bounded view.
case "$out" in
  *"t3 -> t1 -> t2"*) ok "the recorded gate order survives the bound" ;;
  *) bad "the bounded summary dropped the gate order — a resuming session would reach for the default instead" ;;
esac

# --- 5. a multi-line task must still mint ONE record, on ONE line -------------
# The regression this group exists for was reproduced end to end before it was
# fixed: `priest_dispatch_id` slugified through line-oriented `sed`/`cut`, so a
# two-line task produced an id containing a literal newline, the store enumerated
# it as TWO records, and the bounded summary printed two rows for one dispatch —
# 7 lines against a bound of 6, with the record count one too high as well. It is
# asserted here rather than only at the minting helper because THIS is the
# contract it breaks: one line per record, and a count that matches the store.
ML="$TMP/multiline"; mkdir -p "$ML"; git -C "$ML" init -q . 2>/dev/null
"$BIN/priest-dispatch" --repo "$ML" --open "$(printf 'a task whose text\nruns to two lines')" >/dev/null 2>&1
ml_dirs="$(find "$ML/.priest/dispatch" -mindepth 1 -maxdepth 1 -type d -print0 2>/dev/null | tr -cd '\0' | wc -c | tr -d ' ')"
check "a multi-line task mints exactly one dispatch directory" "$ml_dirs" "1"
ml_out="$("$BIN/priest-attach" --repo "$ML" 2>&1)"
ml_lines="$(printf '%s\n' "$ml_out" | wc -l | tr -d ' ')"
if [ "$ml_lines" -le $((ml_dirs + 5)) ]; then
  ok "a multi-line task stays within the bound (dirs=$ml_dirs, bound=$((ml_dirs+5)), lines=$ml_lines)"
else
  bad "a multi-line task overran the bound: dirs=$ml_dirs, bound=$((ml_dirs+5)), lines=$ml_lines"
fi
ml_counts="$(printf '%s\n' "$ml_out" | grep -E '^[0-9]+ records · ' | head -1)"
check "the reported record count is not inflated by a newline" \
  "$(printf '%s' "$ml_counts" | sed -E 's/^([0-9]+) records .*/\1/')" "1"
# The id itself must carry no newline — the invariant, asserted at the source so
# a future reader knows where it is enforced rather than merely observed.
#
# READ NUL-DELIMITED, and never through `tr '\0' '\n' | head -1`. That was the
# first version of this assertion and it could not fail: converting the NUL
# terminator to a newline makes an embedded newline indistinguishable from it, so
# `head -1` truncated the name at the very character under test and the case
# always took the `ok` branch. A dead assertion is worse than no assertion — it
# reports that an invariant was checked at its source when nothing was.
ml_id=""
while IFS= read -r -d '' ml_path; do ml_id="${ml_path##*/}"; break; done \
  < <(find "$ML/.priest/dispatch" -mindepth 1 -maxdepth 1 -type d -print0 2>/dev/null)
check "self-check: the multi-line fixture produced a name to inspect" \
  "$([ -n "$ml_id" ] && echo yes)" "yes"
case "$ml_id" in
  *"
"*) bad "a minted dispatch id still contains a newline" ;;
  *) ok "a minted dispatch id contains no newline" ;;
esac

# --- 6. the summary's paused count may not contradict the by-id reading --------
# The shape that breaks the equivalence: a record carrying BOTH a paused
# top-level run AND a children map. `read_one` stops consulting the top-level
# state once `children` is non-empty, so an `or` across the two made the summary
# count a paused run the authoritative reading does not recognise — the summary
# contradicted itself on one screen, reporting `1 paused at a gate` beside a
# record rendering `0 paused`. `priest-dispatch --record` refuses to mint this
# (single-run xor multi-child, in both directions), so it is built here the only
# way it can occur: by editing the record, as a torn write or a restored layout
# would. A corrupt store is a real state, which is why this file already reports
# an unreadable record rather than skipping it.
BS="$TMP/both"; mkdir -p "$BS"; git -C "$BS" init -q . 2>/dev/null
BS_ID="$("$BIN/priest-dispatch" --repo "$BS" --open 'both a leaf and a split' 2>/dev/null | tail -1 | sed 's|.*/||')"
BS_WT="$TMP/bs-wt"; mkdir -p "$BS_WT/.priest/priest-crusher/fix/parent"
printf '%s\n' '{"phase":"handover","expected_next_action":"user-approval"}' \
  > "$BS_WT/.priest/priest-crusher/fix/parent/STATE.json"
"$BIN/priest-dispatch" --repo "$BS" --record "$BS_ID" --run fix/parent --worktree "$BS_WT" >/dev/null 2>&1
BS_REC="$("$BIN/priest-dispatch" --repo "$BS" --path "$BS_ID")/dispatch.json"
# The CLI guard is itself worth asserting — it is the reason this shape is rare.
if "$BIN/priest-dispatch" --repo "$BS" --record "$BS_ID" --child t1 --run fix/c1 --worktree "$BS_WT" >/dev/null 2>&1; then
  bad "priest-dispatch allowed a dispatch to be both single-run and multi-child"
else
  ok "priest-dispatch still refuses to mix a single run with children"
fi
# MUTATED WITH jq, not python3. This file SKIPs when `jq` or `git` is absent and
# declares no other dependency, so reaching for a third interpreter here would
# make the suite fail on a clone without it — for a reason that is not about the
# code under review, which is the exact failure group 3's own comment warns
# about. `tests/progress.test.sh` guards its one python3 use behind
# `command -v`; guarding would work here too, but it would SKIP this group and
# lose the coverage, and jq is already a hard requirement two lines from the top.
BS_TMP="$TMP/bs-rec.json"
jq --arg wt "$BS_WT" \
  '.children = {t1: {run: "fix/c1", worktree: $wt}, t2: {run: "fix/c2", worktree: $wt}}
   | .stages  = {ripper: {status: "ok", artifact: "x", order: ["t1", "t2"]}}' \
  "$BS_REC" > "$BS_TMP" && mv "$BS_TMP" "$BS_REC"
check "self-check: the leaf+split fixture really carries both" \
  "$(jq -r '((.run != null) and ((.children // {}) | length) > 0)' "$BS_REC")" "true"
bs_out="$("$BIN/priest-attach" --repo "$BS" 2>&1)"
bs_summary_paused="$(printf '%s\n' "$bs_out" | grep -E '^[0-9]+ records · ' | sed -E 's/.* ([0-9]+) paused at a gate .*/\1/')"
# TAKEN FROM THE RECORD LINE ONLY, and both halves of that matter. Not anchored
# to end-of-line, because the record line continues past this figure with the gate
# order — a `$` anchor matched nothing and compared against an unset value. And
# restricted to the indented per-record lines, because the SUMMARY line also
# contains the substring `N paused at a gate`: a bare `head -1` picked that up and
# compared the summary against itself, which passed even against the pre-fix
# predicate. Two different wrong extractions in one line, both of which made the
# assertion look like it was checking something.
bs_record_paused="$(printf '%s\n' "$bs_out" | grep -E '^  ' | grep -oE '[0-9]+ paused' | head -1 | sed -E 's/ paused//')"
check "the store-wide paused count agrees with the per-record child count" \
  "$bs_summary_paused" "${bs_record_paused:-unset}"
# And against the by-id reading, which is the authority the predicate claims to mirror.
bs_byid="$("$BIN/priest-attach" --repo "$BS" "$BS_ID" 2>&1)"
case "$bs_byid" in
  *"is paused at"*) bs_byid_paused=1 ;;
  *) bs_byid_paused=0 ;;
esac
check "the summary's paused count agrees with the by-id reading" "$bs_summary_paused" "$bs_byid_paused"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
