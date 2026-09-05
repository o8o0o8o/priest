#!/usr/bin/env bash
# schema-enforcement.test.sh — a schema declared is not a schema enforced.
#
# Every schema in lib/schema/ sets `"additionalProperties": false` at its root.
# Until this test existed, NONE of the four commands that validate against one
# enforced it: a record carrying an arbitrary unknown top-level key validated
# clean at exit 0 from all of
#
#   priest-dispatch --validate     priest-context --validate
#   priest-decompose --check       priest-report  --validate
#
# Each is hand-rolled bash checking required fields and a few enums rather than
# executing the schema, so every constraint outside that hand-coded set was
# declared in ten files and honoured in none.
#
# The cases below are PAIRED, and the pairing is the point. Refusing an undeclared
# key is easy to get right by refusing more or less everything, so each rejection
# case has a matching acceptance case built from a REAL artifact — the failure
# mode this guards is a false refusal, and these four commands gate what enters
# the dispatch store, the bundle path, the decomposition path and the report path.
# `priest-dispatch --record` validates before it writes, so a false refusal there
# does not merely make a checker noisy: it stops the write.
#
# Usage: bash tests/schema-enforcement.test.sh

set -uo pipefail
export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

command -v jq  >/dev/null 2>&1 || { echo "SKIP: jq not installed";  exit 77; }
command -v git >/dev/null 2>&1 || { echo "SKIP: git not installed"; exit 77; }

TMP="$(mktemp -d)"
cleanup() { rm -rf "$TMP"; return 0; }
trap cleanup EXIT INT TERM HUP
export PRIEST_ERROR_LOG="$TMP/errors.jsonl"; : > "$PRIEST_ERROR_LOG"

CLONE="$TMP/clone"; mkdir -p "$CLONE"; git -C "$CLONE" init -q

# --- the helper itself, in isolation -----------------------------------------
# Its three branches are exercised directly because two of them cannot be reached
# through any real schema: all ten declare additionalProperties:false, so the
# no-op branch would ship untested, and a non-object record never survives the
# `jq -e .` parse guard each command runs first.
# shellcheck source=/dev/null
. "$REPO/lib/priest-lib.sh" 2>/dev/null || { echo "SKIP: cannot source priest-lib.sh"; exit 77; }

jq -n '{"$schema":"x","type":"object","additionalProperties":false,"properties":{"a":{},"b":{}}}' > "$TMP/closed.json"
jq -n '{"$schema":"x","type":"object","properties":{"a":{}}}'                                     > "$TMP/open.json"

jq -n '{a:1,b:2}'      > "$TMP/clean.json"
jq -n '{a:1,ZZZ:2}'    > "$TMP/dirty.json"
jq -n '[1,2]'          > "$TMP/array.json"
jq -n '"just a string"'> "$TMP/scalar.json"

if out="$(priest_schema_unknown_keys "$TMP/closed.json" "$TMP/clean.json")"; then
  ok "helper: a clean record returns 0 and prints nothing"
else
  bad "helper: a clean record was refused — [$out]"
fi
if out="$(priest_schema_unknown_keys "$TMP/closed.json" "$TMP/dirty.json")"; then
  bad "helper: an undeclared key was accepted"
else
  case "$out" in *ZZZ*) ok "helper: names the undeclared key (got $out)" ;;
                 *) bad "helper: refused but did not name the key — [$out]" ;; esac
fi
# The branch no real schema reaches. A defensive path no test touches is the same
# class of defect this whole file is about.
if priest_schema_unknown_keys "$TMP/open.json" "$TMP/dirty.json" >/dev/null; then
  ok "helper: a schema that does not declare the constraint is a no-op"
else
  bad "helper: refused against a schema that never asked for the constraint"
fi
for shape in array scalar; do
  if out="$(priest_schema_unknown_keys "$TMP/closed.json" "$TMP/$shape.json")"; then
    bad "helper: a JSON $shape was accepted as a record"
  else
    case "$out" in *"not an object"*) ok "helper: refuses a JSON $shape with a diagnostic" ;;
                   *) bad "helper: refused a $shape without saying why — [$out]" ;; esac
  fi
done

# --- keys whose SHAPE defeats the transport ----------------------------------
# Two bypasses, both found by the adversarial gate and neither reachable through
# the ordinary "add a BOGUS key" case every earlier pass used.
#
#   "\n"    — jq -r prints it as a bare newline, and `$(...)` strips ALL trailing
#             newlines, so the captured text was empty and the key read as clean.
#             The record was malformed; the shell ate the evidence. This is the
#             same class as the `//` versus `has()` trap the helper guards above,
#             one layer lower: trusting the transport instead of the payload.
#   "ev\nil" — a key CONTAINING a newline arrives at the callers' `while read`
#             loop as two lines, so one malformed key reported two findings, one
#             of them invented.
#
# Both are pinned because a count is not enough: the first must be REFUSED, and
# the second must be refused EXACTLY ONCE.
jq -n '{a:1} + {"\n":"evil"}'   > "$TMP/nlkey.json"
jq -n '{a:1} + {"ev\nil":"x"}'  > "$TMP/nlinside.json"

if out="$(priest_schema_unknown_keys "$TMP/closed.json" "$TMP/nlkey.json")"; then
  bad "helper: a key that is only a newline was accepted — the transport ate it"
else
  ok "helper: refuses a key that is only a newline"
fi
lines="$(priest_schema_unknown_keys "$TMP/closed.json" "$TMP/nlinside.json" | wc -l | tr -d ' ')"
if [ "$lines" = "1" ]; then
  ok "helper: a key containing a newline reports exactly one finding, not two"
else
  bad "helper: a key containing a newline reported $lines findings — one of them invented"
fi

# --- the four commands, each paired against a real artifact -------------------
# A real artifact, never a synthetic one. An earlier survey of these same four
# commands used hand-made fixtures, got exit 2 for unrelated reasons, and would
# have concluded the opposite of the truth.
# The store lives beside the CLONE, not beside a worktree — `.priest/` is
# gitignored and per-clone, so a run from a linked worktree finds nothing at
# $REPO. The common dir is what resolves to the clone from either place. Without
# this, three of the four command cases silently skipped whenever the suite ran
# from a worktree, which is where this change was developed.
STORE=""
COMMON="$(git -C "$REPO" rev-parse --git-common-dir 2>/dev/null)"
for cand in "$REPO/.priest/dispatch" "${COMMON%/.git}/.priest/dispatch" "$(dirname "${COMMON:-/nonexistent}")/.priest/dispatch"; do
  [ -n "$cand" ] && [ -d "$cand" ] && { STORE="$cand"; break; }
done

probe() {  # probe <label> <cmd...> -- <real-artifact>
  local label="$1"; shift
  local real="${!#}"; local cmd=( "${@:1:$#-1}" )
  [ -f "$real" ] || { printf 'note %s: no real artifact available here, case skipped\n' "$label"; return 0; }
  if "${cmd[@]}" "$real" >/dev/null 2>&1; then
    ok "$label: the real artifact still validates"
  else
    bad "$label: the real artifact stopped validating — a FALSE REFUSAL"
  fi
  # A `note`, not a bare return. This line builds the artifact for the REJECTION
  # half of the pair, and the acceptance half has already printed by the time it
  # runs — so failing silently here drops exactly the assertion this file exists
  # to make, leaving an `ok` on screen that reads like the case passed. That is
  # the defect the decompose loop below was fixed for, sitting one function up.
  if ! jq '. + {BOGUS_UNDECLARED_KEY:"surprise"}' "$real" > "$TMP/probe.json" 2>/dev/null; then
    printf 'note %s: could not build the rejection fixture from %s, so only the acceptance half ran\n' "$label" "$real"
    return 0
  fi
  out="$("${cmd[@]}" "$TMP/probe.json" 2>&1)"
  if [ $? -eq 0 ]; then
    bad "$label: an undeclared top-level key was accepted"
  elif printf '%s' "$out" | grep -q 'BOGUS_UNDECLARED_KEY'; then
    ok "$label: refuses an undeclared key and names it"
  else
    bad "$label: refused but did not name the key"
  fi
}

# A dispatch record this test creates itself, so the case holds on a fresh clone
# where no store exists.
ID="$("$REPO/bin/priest-dispatch" --open "schema enforcement probe" --repo "$CLONE" 2>/dev/null | tail -1 | sed 's|.*/||')"
probe "priest-dispatch --validate" "$REPO/bin/priest-dispatch" --validate "$CLONE/.priest/dispatch/$ID/dispatch.json"

if [ -n "$STORE" ]; then
  probe "priest-context --validate"  "$REPO/bin/priest-context"  --validate "$(ls "$STORE"/*/bundle.json 2>/dev/null | head -1)"
  probe "priest-report --validate"   "$REPO/bin/priest-report"   --validate "$(ls "$STORE"/*/report*.json 2>/dev/null | head -1)"
  # A decomposition that PASSES today — 15 of the 21 in this clone's store fail a
  # pre-existing merged_max_dr check that predates them, and pairing against one
  # of those would assert a refusal this change did not cause.
  #
  # THE `note` ON THE EMPTY PATH IS THE POINT, not politeness. A store where no
  # decomposition passes is reachable — it is only 6 of 21 here — and without this
  # the loop would end having printed nothing at all, so the case would vanish
  # from the count with no line saying it had. A check that can disappear silently
  # is the same defect class this whole file exists to close.
  # THE TWO EMPTY CONDITIONS ARE COUNTED SEPARATELY, because they are different
  # facts about the clone and one note claiming both would assert something false
  # about whichever it was not. `dec_seen` is how many decompositions exist;
  # `dec_probed` is whether one of them passed and got probed. A store with no
  # decompositions at all is not a store whose decompositions fail.
  dec_seen=0; dec_probed=0
  for d in "$STORE"/*/decomposition.json; do
    [ -f "$d" ] || continue
    dec_seen=$((dec_seen + 1))
    "$REPO/bin/priest-decompose" --check "$d" >/dev/null 2>&1 || continue
    probe "priest-decompose --check" "$REPO/bin/priest-decompose" --check "$d"
    dec_probed=1
    break
  done
  if [ "$dec_probed" -eq 0 ]; then
    if [ "$dec_seen" -eq 0 ]; then
      printf 'note priest-decompose --check: this store holds no decompositions, so the paired real-artifact case did not run\n'
    else
      printf 'note priest-decompose --check: none of the %d decompositions in this store currently passes, so the paired real-artifact case did not run\n' "$dec_seen"
    fi
  fi
else
  printf 'note no dispatch store on this clone; the three store-backed cases were skipped\n'
fi

# --- no command claims a full schema check -----------------------------------
# WEAKER THAN EVERY CASE ABOVE, and said so rather than presented as equal. It
# catches the literal phrase returning unqualified; it cannot catch a header that
# overclaims in different words, and it says nothing about whether the positive
# half of the claim stays true. Kept because the alternative is no check at all
# on a contract these commands got wrong for their whole existence.
claims=0
for f in priest-dispatch priest-context priest-decompose priest-report; do
  grep -n 'schema check' "$REPO/bin/$f" 2>/dev/null | grep -vi 'partial' | grep -q . && {
    bad "$f: an unqualified 'schema check' claim is back in its header"; claims=1; }
done
[ "$claims" -eq 0 ] && ok "no command's header claims an unqualified schema check (weak check: literal phrase only)"

# --- the help window ends where the header does ------------------------------
# `priest-decompose --help` prints a FIXED LINE RANGE of its own header, so any
# paragraph added above silently changes what the last line is. That has now gone
# wrong twice in one change: widening the range restored a contract line that had
# been pushed out, and cut the next paragraph off mid-sentence. A line count
# encodes where the prose happened to end on the day it was written, so this pins
# the boundary instead: the last line of --help is the Exit line, which is the
# header's real end.
last="$("$REPO/bin/priest-decompose" --help 2>/dev/null | grep -v '^[[:space:]]*$' | tail -1)"
case "$last" in
  Exit\ 0*) ok "priest-decompose --help ends at the header's last line, not mid-paragraph" ;;
  *) bad "priest-decompose --help ends on [$last] — the window no longer matches the header" ;;
esac

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
