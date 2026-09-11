#!/usr/bin/env bash
# dispatch-children.test.sh — a split has N children, and the record must hold all of them.
#
# The dispatch record used to carry ONE `run` and ONE `worktree`. A priest-ripper split
# records a run per child, so child 2 overwrote child 1 and the first was gone —
# unrecoverable, silently, at exit 0. `priest-attach` then derived resumability
# from that single run, and once a child finished its `expected_next_action` was
# null, so the whole dispatch reported "the run is not paused" and there was no
# legal move. The human order was dead weight on resume, which is the exact loss
# `--order` exists to prevent.
#
# The cases below are built around the two things that make the fix real rather
# than plausible:
#
#   1. NEXT COMES FROM THE RECORDED ORDER, not from completion sequence. Case 4
#      records the order t2,t1 and finishes t1 FIRST. A fix that just picked "the
#      child with no run" passes every other case here and fails that one.
#   2. A dispatch is single-run XOR multi-child. Both refusals are asserted, in
#      both directions, because a record carrying each has no answer to "which run
#      is this on" that is not a guess.
#
# Usage: bash tests/dispatch-children.test.sh

set -uo pipefail
export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
DISPATCH="$REPO/bin/priest-dispatch"
ATTACH="$REPO/bin/priest-attach"
pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

command -v jq  >/dev/null 2>&1 || { echo "SKIP: jq not installed";  exit 77; }
command -v git >/dev/null 2>&1 || { echo "SKIP: git not installed"; exit 77; }
[ -x "$DISPATCH" ] || { echo "FAIL: $DISPATCH not executable"; exit 1; }
[ -x "$ATTACH" ]   || { echo "FAIL: $ATTACH not executable";   exit 1; }

TMP="$(mktemp -d)"
cleanup() { rm -rf "$TMP"; return 0; }
trap cleanup EXIT INT TERM HUP
export PRIEST_ERROR_LOG="$TMP/errors.jsonl"; : > "$PRIEST_ERROR_LOG"

CLONE="$TMP/clone"; mkdir -p "$CLONE"; git -C "$CLONE" init -q
# tail -1 because the command may print more than the path line, and a
# two-line id silently becomes a path no dispatch answers to.
open_one() { "$DISPATCH" --open "$1" --repo "$CLONE" 2>/dev/null | tail -1 | sed 's|.*/||'; }
rec_of()   { printf '%s/.priest/dispatch/%s/dispatch.json' "$CLONE" "$1"; }

# A child worktree holding a run at a chosen state. `expected_next_action: null`
# is how a FINISHED child reads; a non-null value is a paused one.
make_child() {  # make_child <name> <branch> <ena-or-null>
  local d="$TMP/$1" b="$2" ena="$3"
  mkdir -p "$d/.priest/priest-crusher/$b"
  if [ "$ena" = "null" ]; then
    printf '{"phase":"done","expected_next_action":null,"title":"%s"}\n' "$1" > "$d/.priest/priest-crusher/$b/STATE.json"
  else
    printf '{"phase":"review","expected_next_action":"%s","title":"%s"}\n' "$ena" "$1" > "$d/.priest/priest-crusher/$b/STATE.json"
  fi
  printf '%s' "$d"
}

# --- 1. two children are both retained (AC 1) -------------------------------
ID="$(open_one "a split with two children")"
"$DISPATCH" --record "$ID" --repo "$CLONE" --child t1 --run branchA --worktree "$CLONE" >/dev/null 2>&1
"$DISPATCH" --record "$ID" --repo "$CLONE" --child t2 --run branchB --worktree "$CLONE" >/dev/null 2>&1
got="$(jq -r '[.children.t1.run, .children.t2.run] | join(",")' "$(rec_of "$ID")" 2>/dev/null)"
if [ "$got" = "branchA,branchB" ]; then
  ok "two children are both retained (got $got)"
else
  bad "recording child 2 lost child 1 — expected branchA,branchB got [$got]"
fi

# --- 2. the record still validates (AC 2) -----------------------------------
if "$DISPATCH" --validate "$(rec_of "$ID")" >/dev/null 2>&1; then
  ok "a record carrying children validates"
else
  bad "a record carrying children does not validate"
fi

# --- 6. pre-fix-shaped records still validate (AC 6) ------------------------
# SYNTHESISED, not read from a store. `.priest/dispatch/` is per-clone local
# state that a fresh worktree does not have, so a test pointed at "this clone"
# would validate ZERO records and pass for the wrong reason.
legacy=0; legacy_bad=0
for i in 1 2 3; do
  L="$(open_one "a legacy single run $i")"
  "$DISPATCH" --record "$L" --repo "$CLONE" --run "legacy-$i" --worktree "$CLONE" >/dev/null 2>&1
  jq -e 'has("children") | not' "$(rec_of "$L")" >/dev/null 2>&1 || legacy_bad=$((legacy_bad+1))
  "$DISPATCH" --validate "$(rec_of "$L")" >/dev/null 2>&1 || legacy_bad=$((legacy_bad+1))
  legacy=$((legacy+1))
done
printf 'note pre-fix-shaped records checked: %d\n' "$legacy"
if [ "$legacy" -gt 0 ] && [ "$legacy_bad" -eq 0 ]; then
  ok "pre-fix-shaped records validate unchanged and gain no children key"
else
  bad "legacy shape broke: checked=$legacy failures=$legacy_bad"
fi

# --- 7. single-run xor multi-child, both directions (AC 7) ------------------
before="$(jq -c . "$(rec_of "$ID")")"
if "$DISPATCH" --record "$ID" --repo "$CLONE" --run branchC >/dev/null 2>&1; then
  bad "a top-level --run was accepted on a record that already has children"
else
  ok "a top-level --run is refused on a multi-child record"
fi
if [ "$(jq -c . "$(rec_of "$ID")")" = "$before" ]; then
  ok "the refused write changed nothing"
else
  bad "the refused write modified the record"
fi
SOLO="$(open_one "a single run dispatch")"
"$DISPATCH" --record "$SOLO" --repo "$CLONE" --run solo --worktree "$CLONE" >/dev/null 2>&1
if "$DISPATCH" --record "$SOLO" --repo "$CLONE" --child t1 --run branchA >/dev/null 2>&1; then
  bad "a --child was accepted on a record that already has a top-level run"
else
  ok "a --child is refused on a single-run record"
fi

# --- 3. next comes from the recorded order (AC 3) ---------------------------
# 3a: order matches completion sequence.
DEC="$TMP/dec.json"
cat > "$DEC" <<'JSON'
{"schema":1,"assessment":{"verdict":"split-needed"},
 "tasks":[{"id":"t1","title":"first","tier":"standard","difficulty":3,"risk":3,"acceptance":["a"],"depends_on":[]},
          {"id":"t2","title":"second","tier":"standard","difficulty":3,"risk":3,"acceptance":["b"],"depends_on":[]}]}
JSON
A="$(open_one "ordered split forward")"
"$DISPATCH" --record "$A" --repo "$CLONE" --stage "ripper=ok:$DEC" --order t1,t2 >/dev/null 2>&1
W1="$(make_child fwd1 branchA null)"
"$DISPATCH" --record "$A" --repo "$CLONE" --child t1 --run branchA --worktree "$W1" >/dev/null 2>&1
out="$("$ATTACH" --repo "$CLONE" --json 2>/dev/null | jq -r --arg id "$A" '.dispatches[] | select(.id==$id) | "\(.resumable)\t\(.next // "")"')"
if [ "${out%%$'\t'*}" = "true" ] && printf '%s' "$out" | grep -q 't2'; then
  ok "order t1,t2 with t1 finished: resumable, next names t2"
else
  bad "order t1,t2 with t1 finished: expected resumable + t2, got [$out]"
fi

# 3b: THE ONE THAT MATTERS. The recorded order is t2,t1 and t1 finished FIRST.
# A fix that picks "whichever child has no run" answers t2 here for the wrong
# reason, so this case asserts the REASON as well: the count of finished children
# must read 1 of 2, which only an order-based derivation produces.
B="$(open_one "ordered split reversed")"
"$DISPATCH" --record "$B" --repo "$CLONE" --stage "ripper=ok:$DEC" --order t2,t1 >/dev/null 2>&1
W2="$(make_child rev1 branchA null)"
"$DISPATCH" --record "$B" --repo "$CLONE" --child t1 --run branchA --worktree "$W2" >/dev/null 2>&1
outB="$("$ATTACH" --repo "$CLONE" --json 2>/dev/null | jq -r --arg id "$B" '.dispatches[] | select(.id==$id) | "\(.resumable)\t\(.reason)\t\(.next // "")"')"
if printf '%s' "$outB" | grep -q 't2'; then
  ok "order t2,t1 with t1 finished: next follows the ORDER, naming t2"
else
  bad "order t2,t1 with t1 finished: next did not name t2 — got [$outB]"
fi
if printf '%s' "$outB" | grep -q '1 of 2'; then
  ok "the reason counts finished children against the order (1 of 2)"
else
  bad "the reason does not count against the order — got [$outB]"
fi

# 3c: a paused child outranks an unstarted one — there is work in flight.
C="$(open_one "a paused child")"
"$DISPATCH" --record "$C" --repo "$CLONE" --stage "ripper=ok:$DEC" --order t1,t2 >/dev/null 2>&1
W3="$(make_child paused branchA user-approval)"
"$DISPATCH" --record "$C" --repo "$CLONE" --child t1 --run branchA --worktree "$W3" >/dev/null 2>&1
outC="$("$ATTACH" --repo "$CLONE" --json 2>/dev/null | jq -r --arg id "$C" '.dispatches[] | select(.id==$id) | "\(.resumable)\t\(.reason)"')"
if printf '%s' "$outC" | grep -q 'paused'; then
  ok "a paused child is reported as the thing to resume"
else
  bad "a paused child was not reported — got [$outC]"
fi

# 3e: TWO children paused at once. Which one leads is the whole question, and it
# is the case a single-paused-child test cannot ask. The recorded order is t2,t1
# and t1 is recorded FIRST, so a derivation that ranks by the children map as it
# was built answers t1 — the default, in place of the answer the human gave.
BOTH="$(open_one "two children paused at once")"
"$DISPATCH" --record "$BOTH" --repo "$CLONE" --stage "ripper=ok:$DEC" --order t2,t1 >/dev/null 2>&1
WB1="$(make_child bp1 branchA user-approval)"
WB2="$(make_child bp2 branchB user-approval)"
"$DISPATCH" --record "$BOTH" --repo "$CLONE" --child t1 --run branchA --worktree "$WB1" >/dev/null 2>&1
"$DISPATCH" --record "$BOTH" --repo "$CLONE" --child t2 --run branchB --worktree "$WB2" >/dev/null 2>&1
outBP="$("$ATTACH" --repo "$CLONE" --json 2>/dev/null | jq -r --arg id "$BOTH" '.dispatches[] | select(.id==$id) | .reason')"
case "$outBP" in
  *"child t2 is paused"*) ok "two paused children: the one the recorded order puts first leads" ;;
  *) bad "two paused children: expected t2 to lead per the order t2,t1 — got [$outBP]" ;;
esac

# 3d: every child finished is terminal, not resumable.
D2="$(open_one "all children finished")"
"$DISPATCH" --record "$D2" --repo "$CLONE" --stage "ripper=ok:$DEC" --order t1,t2 >/dev/null 2>&1
W4="$(make_child done1 branchA null)"; W5="$(make_child done2 branchB null)"
"$DISPATCH" --record "$D2" --repo "$CLONE" --child t1 --run branchA --worktree "$W4" >/dev/null 2>&1
"$DISPATCH" --record "$D2" --repo "$CLONE" --child t2 --run branchB --worktree "$W5" >/dev/null 2>&1
outD="$("$ATTACH" --repo "$CLONE" --json 2>/dev/null | jq -r --arg id "$D2" '.dispatches[] | select(.id==$id) | "\(.resumable)\t\(.reason)"')"
if [ "${outD%%$'\t'*}" = "false" ] && printf '%s' "$outD" | grep -q 'every child'; then
  ok "every child finished reads as terminal, not as an unstarted dispatch"
else
  bad "all-finished was misreported — got [$outD]"
fi

# --- children with no order say so rather than guessing ---------------------
E="$(open_one "children with no order")"
W6="$(make_child noord branchA null)"
"$DISPATCH" --record "$E" --repo "$CLONE" --child t1 --run branchA --worktree "$W6" >/dev/null 2>&1
outE="$("$ATTACH" --repo "$CLONE" --json 2>/dev/null | jq -r --arg id "$E" '.dispatches[] | select(.id==$id) | .reason')"
if printf '%s' "$outE" | grep -q 'no order'; then
  ok "children with no recorded order report that, rather than guessing a next"
else
  bad "children with no order did not say so — got [$outE]"
fi

# --- a pruned child worktree is reported and does not block the others ------
F="$(open_one "a pruned child worktree")"
"$DISPATCH" --record "$F" --repo "$CLONE" --stage "ripper=ok:$DEC" --order t1,t2 >/dev/null 2>&1
"$DISPATCH" --record "$F" --repo "$CLONE" --child t1 --run branchA --worktree "$TMP/gone" >/dev/null 2>&1
outF="$("$ATTACH" --repo "$CLONE" --json 2>/dev/null | jq -c --arg id "$F" '.dispatches[] | select(.id==$id) | {unreadable_children, resumable}')"
if printf '%s' "$outF" | grep -q 't1'; then
  ok "a pruned child worktree is named rather than swallowed"
else
  bad "a pruned child worktree was not reported — got [$outF]"
fi

# --- an unreadable child is NOT counted as a finished one -------------------
# The finished count used to be arithmetic — order length minus unstarted — so a
# child whose STATE.json could not be read was swept into "done" and reported as
# such in the one field a human acts on, while `unreadable_children` said the
# opposite two lines away. Three children, t3 genuinely done, t1 truncated
# mid-write, t2 never recorded: the honest answer names t2 as next AND says t1 is
# unverified, and must not claim 2 of 3 finished.
DEC3="$TMP/dec3.json"
cat > "$DEC3" <<'JSON'
{"schema":1,"assessment":{"verdict":"split-needed"},
 "tasks":[{"id":"t1","title":"a","tier":"standard","difficulty":3,"risk":3,"acceptance":["a"],"depends_on":[]},
          {"id":"t2","title":"b","tier":"standard","difficulty":3,"risk":3,"acceptance":["b"],"depends_on":[]},
          {"id":"t3","title":"c","tier":"standard","difficulty":3,"risk":3,"acceptance":["c"],"depends_on":[]}]}
JSON
UNV="$(open_one "an unreadable child among finished ones")"
"$DISPATCH" --record "$UNV" --repo "$CLONE" --stage "ripper=ok:$DEC3" --order t1,t2,t3 >/dev/null 2>&1
WD="$(make_child unv_done branchT null)"
WT="$TMP/unv_trunc"; mkdir -p "$WT/.priest/priest-crusher/branchR"
printf '{"phase":"rev' > "$WT/.priest/priest-crusher/branchR/STATE.json"   # truncated mid-write
"$DISPATCH" --record "$UNV" --repo "$CLONE" --child t3 --run branchT --worktree "$WD" >/dev/null 2>&1
"$DISPATCH" --record "$UNV" --repo "$CLONE" --child t1 --run branchR --worktree "$WT" >/dev/null 2>&1
outU="$("$ATTACH" --repo "$CLONE" --json 2>/dev/null | jq -r --arg id "$UNV" '.dispatches[] | select(.id==$id) | .reason')"
case "$outU" in
  *"2 of 3 children finished"*) bad "an unreadable child was counted as finished — got [$outU]" ;;
  *"1 of 3 children finished"*) ok "the finished count excludes the child whose state could not be read" ;;
  *) bad "unexpected reason for the unreadable-child case: [$outU]" ;;
esac
case "$outU" in
  *"could not be read (t1)"*) ok "the unverified child is named in the field the human acts on" ;;
  *) bad "the reason does not name the unverified child — got [$outU]" ;;
esac

# --- the two "could not be read" reports cannot disagree ---------------------
# `--child` requires a --run OR a --worktree, not both, so a child recorded with
# --run alone has a null state rather than a not-present one. Two predicates for
# one idea let the prose name a child that unreadable_children did not — the same
# contradiction as the case above, one trigger narrower. One definition now feeds
# both, and this asserts they agree.
RUNONLY="$(open_one "a child recorded with a run and no worktree")"
"$DISPATCH" --record "$RUNONLY" --repo "$CLONE" --stage "ripper=ok:$DEC3" --order t1,t2,t3 >/dev/null 2>&1
WRD="$(make_child ro_done branchT null)"
"$DISPATCH" --record "$RUNONLY" --repo "$CLONE" --child t3 --run branchT --worktree "$WRD" >/dev/null 2>&1
"$DISPATCH" --record "$RUNONLY" --repo "$CLONE" --child t1 --run branchNoWt >/dev/null 2>&1
outRO="$("$ATTACH" --repo "$CLONE" --json 2>/dev/null | jq -c --arg id "$RUNONLY" '.dispatches[] | select(.id==$id) | {reason, unreadable_children}')"
named_in_prose=0; named_in_field=0
printf '%s' "$outRO" | grep -q 'could not be read (t1)' && named_in_prose=1
printf '%s' "$outRO" | jq -e '(.unreadable_children // []) | index("t1") != null' >/dev/null 2>&1 && named_in_field=1
if [ "$named_in_prose" -eq "$named_in_field" ]; then
  ok "the prose and unreadable_children agree about a --run-only child (both=$named_in_prose)"
else
  bad "prose and unreadable_children disagree: prose=$named_in_prose field=$named_in_field — [$outRO]"
fi

# --- an id outside the recorded order is refused ----------------------------
if "$DISPATCH" --record "$A" --repo "$CLONE" --child t9 --run branchZ >/dev/null 2>&1; then
  bad "a child id outside the recorded order was accepted"
else
  ok "a child id the split gate never approved is refused"
fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
