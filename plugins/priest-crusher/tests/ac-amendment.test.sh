#!/usr/bin/env bash
# ac-amendment.test.sh — a run may ADD acceptance criteria and never drop or
# weaken a handed one (R58).
#
# WHY THIS EXISTS. Criteria handed to a run are the contract Gate A and Gate B
# verify against. If the run rewords one, the verifiers check the diff against
# words the run wrote itself and every gate can pass green on an unfinished ask.
# So a drop is a STOP, never an edit. This file holds both halves:
#
#   1. BEHAVIOUR. hooks/ac-amendment.sh against real STATE/PLAN fixtures — kept,
#      dropped, reworded, extended ("X, unless Y" contains X and weakens it),
#      reflowed, escaped pipe, quoted outside the AC section, unreadable, and the
#      direct run with nothing handed (AP3), which must lose nothing.
#   2. SPEC. The protocol runs the checker at the end of Phase 1 and at Gate A,
#      treats every non-zero exit as a stop, records additions beside the handed
#      criteria, and shows them at the merge gate.
#
# Hermetic: temp files only. Usage: tests/ac-amendment.test.sh   Exit 0 = pass.

set -uo pipefail
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHK="$ROOT/hooks/ac-amendment.sh"
. "$ROOT/tests/lib/spec.sh"
spec_concat_into SKILL

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
PASS=0; FAIL=0
expect(){ if [ "$2" = "$3" ]; then PASS=$((PASS+1)); printf '  PASS  %-60s (%s)\n' "$1" "$2"
  else FAIL=$((FAIL+1)); printf '  FAIL  %-60s got=[%s] want=[%s]\n' "$1" "$2" "$3"; fi; }
has(){ grep -qF -- "$2" "$1" && echo yes || echo no; }

A='the login route returns 200 for valid credentials'
B='a | pipe survives'

TASK="Fix login. Criteria: $A; also $B."
state(){ # state <file> <jq expression for .acceptance> [task text]
  jq -n --arg d "${3-$TASK}" "{description: \$d, acceptance: ($2)}" > "$1"; }
plan(){ # plan <file> <row-1 criterion cell> <row-2 criterion cell> [extra section]
  printf '# Plan\n\n## Clarifications\n- quoted: %s\n\n## Acceptance Criteria\n\n| # | Criterion | Gate |\n|---|---|---|\n| 1 | %s | self-verify |\n| 2 | %s | gate-a |\n| 3 | an added one | gate-a |\n\n## Critique\n%s\n' \
    "$A" "$2" "$3" "${4:-}" > "$1"; }
run(){ bash "$CHK" "$1" "$2" >"$T/out" 2>/dev/null; echo $?; }
verdict(){ jq -r .verdict "$T/out"; }

state "$T/s.json" "{handed:[{id:\"h1\",text:\"$A\"},{id:\"h2\",text:\"$B\"}],basis:\"handed\",amendment:{added:[{ac:3,text:\"an added one\",reason:\"recon\"}]}}"

echo "================ ac-amendment.sh: behaviour ================"
plan "$T/p.md" "$A" 'a \| pipe survives'
expect "intact criteria + an addition: exit 0"          "$(run "$T/s.json" "$T/p.md")" "0"
expect "  verdict ok"                                   "$(verdict)" "ok"
expect "  the addition is counted"                      "$(jq -r .added "$T/out")" "1"

plan "$T/p.md" "something else" 'a \| pipe survives'
expect "a dropped criterion: exit 2"                    "$(run "$T/s.json" "$T/p.md")" "2"
expect "  names the dropped id"                         "$(jq -c .missing "$T/out")" '["h1"]'

state "$T/rel.json" "{handed:[{id:\"h1\",text:\"$A\"},{id:\"h2\",text:\"$B\"}],released:[{id:\"h1\",answer:\"drop it\",at:\"x\"}]}"
expect "a drop the human released: exit 0"              "$(run "$T/rel.json" "$T/p.md")" "0"
state "$T/rel2.json" "{handed:[{id:\"h1\",text:\"$A\"},{id:\"h2\",text:\"$B\"}],released:[{id:\"h2\",answer:\"x\",at:\"x\"}]}"
expect "  releasing another id does not cover h1: exit 2" "$(run "$T/rel2.json" "$T/p.md")" "2"

plan "$T/p.md" "the login route returns 2xx for valid credentials" 'a \| pipe survives'
expect "a reworded (weakened) criterion: exit 2"        "$(run "$T/s.json" "$T/p.md")" "2"

plan "$T/p.md" "$A, unless the cache is cold" 'a \| pipe survives'
expect "an extended criterion (X, unless Y): exit 2"    "$(run "$T/s.json" "$T/p.md")" "2"

plan "$T/p.md" "the  login route   returns 200 for valid credentials " 'a \| pipe survives'
expect "whitespace-only reflow still matches: exit 0"   "$(run "$T/s.json" "$T/p.md")" "0"

plan "$T/p.md" "The login route returns 200 for valid credentials" 'a \| pipe survives'
expect "a case change is a change: exit 2"              "$(run "$T/s.json" "$T/p.md")" "2"

plan "$T/p.md" "$A" 'a'
expect "an unescaped pipe splitting the cell: exit 2"   "$(run "$T/s.json" "$T/p.md")" "2"
expect "  names the pipe criterion"                     "$(jq -c .missing "$T/out")" '["h2"]'

plan "$T/p.md" "moved" 'a \| pipe survives' "- $A"
expect "quoted only outside the AC table: exit 2"       "$(run "$T/s.json" "$T/p.md")" "2"

expect "plan missing: exit 3 (fails closed)"            "$(run "$T/s.json" "$T/nope.md")" "3"
printf '# Plan\n\n## Acceptance Criteria\n\nprose, no table\n' > "$T/notable.md"
expect "no AC table: exit 3"                            "$(run "$T/s.json" "$T/notable.md")" "3"
echo '{not json' > "$T/bad.json"
expect "unreadable state: exit 3"                       "$(run "$T/bad.json" "$T/p.md")" "3"
state "$T/empty.json" '{handed:[{id:"h1",text:"  "}]}'
expect "an empty handed criterion proves nothing: exit 3" "$(run "$T/empty.json" "$T/p.md")" "3"

echo "================ the source of truth ================"
plan "$T/p.md" "$A" 'a \| pipe survives'
printf '{"id":"t12","acceptance":["%s","%s"]}' "$A" "$B" > "$T/src.json"
state "$T/src-ok.json" "{handed:[{id:\"h1\",text:\"$A\"},{id:\"h2\",text:\"$B\"}],source:\"$T/src.json\"}" ""
expect "handed[] matches its source: exit 0"            "$(run "$T/src-ok.json" "$T/p.md")" "0"
W='the login route returns 2xx for valid credentials'
plan "$T/pw.md" "$W" 'a \| pipe survives'
state "$T/src-weak.json" "{handed:[{id:\"h1\",text:\"$W\"},{id:\"h2\",text:\"$B\"}],source:\"$T/src.json\"}" ""
expect "handed[] weakened on first write vs source: exit 2" "$(run "$T/src-weak.json" "$T/pw.md")" "2"
expect "  names the source criterion"                   "$(jq -c .missing "$T/out")" '["source:1"]'
state "$T/src-drop.json" "{handed:[{id:\"h2\",text:\"$B\"}],source:\"$T/src.json\"}" ""
expect "a source criterion never written to handed[]: exit 2" "$(run "$T/src-drop.json" "$T/p.md")" "2"
state "$T/src-gone.json" "{handed:[{id:\"h1\",text:\"$A\"}],source:\"$T/nope.json\"}" ""
expect "unreadable source: exit 3"                      "$(run "$T/src-gone.json" "$T/p.md")" "3"
echo '{"id":"t12"}' > "$T/src-noac.json"
state "$T/src-noac-s.json" "{handed:[{id:\"h1\",text:\"$A\"}],source:\"$T/src-noac.json\"}" ""
expect "source with no acceptance[]: exit 3"            "$(run "$T/src-noac-s.json" "$T/p.md")" "3"

state "$T/src-empty.json" "{handed:[],source:\"$T/src.json\"}" ""
expect "a source with nothing handed is not none: exit 2" "$(run "$T/src-empty.json" "$T/p.md")" "2"
state "$T/src-rel.json" "{handed:[{id:\"h2\",text:\"$B\"}],source:\"$T/src.json\",released:[{id:\"source:1\",answer:\"drop it\",at:\"x\"}]}" ""
expect "a released source criterion is skipped: exit 0" "$(run "$T/src-rel.json" "$T/p.md")" "0"

echo "================ direct run: the task text as typed ================"
state "$T/d-ok.json" "{handed:[{id:\"h1\",text:\"$A\"},{id:\"h2\",text:\"$B\"}]}"
expect "direct run, handed[] as typed in the task: exit 0" "$(run "$T/d-ok.json" "$T/p.md")" "0"
state "$T/d-weak.json" "{handed:[{id:\"h1\",text:\"$W\"},{id:\"h2\",text:\"$B\"}]}"
expect "direct run, handed[] not in the task text: exit 2" "$(run "$T/d-weak.json" "$T/pw.md")" "2"
expect "  names the id"                                 "$(jq -c .missing "$T/out")" '["h1"]'
state "$T/d-notask.json" "{handed:[{id:\"h1\",text:\"$A\"}]}" ""
expect "direct run with no task text: exit 3, never a skip" "$(run "$T/d-notask.json" "$T/p.md")" "3"

echo "================ a split child must name its source ================"
# Only a split child's handover carries `Dispatch child:`; it must name its source,
# because the task-text check is the weak one. `Run answers:` alone is not the marker.
HANDED="{handed:[{id:\"h1\",text:\"$A\"},{id:\"h2\",text:\"$B\"}]}"
plan "$T/p.md" "$A" 'a \| pipe survives'
state "$T/child.json" "$HANDED" "$(printf '%s\nRun answers: docs=decline release=decline\nDispatch child: t2' "$TASK")"
expect "split child, no Acceptance source: exit 3"      "$(run "$T/child.json" "$T/p.md")" "3"
expect "  verdict unreadable, never a fallback"         "$(verdict)" "unreadable"
state "$T/child-noask.json" "$HANDED" "$(printf '%s\nDispatch child: t2' "$TASK")"
expect "split child whose 0b asked nothing: still exit 3" "$(run "$T/child-noask.json" "$T/p.md")" "3"
state "$T/unsplit.json" "$HANDED" "$(printf '%s\nRun answers: docs=decline release=decline' "$TASK")"
expect "unsplit dispatched run (Run answers): task text, exit 0" "$(run "$T/unsplit.json" "$T/p.md")" "0"
state "$T/direct.json" "$HANDED"
expect "direct run: task text, exit 0"                  "$(run "$T/direct.json" "$T/p.md")" "0"

echo "================ ids never clash ================"
# h1 is explicit on the SECOND entry; the first, id-less, must not also be h1.
state "$T/ids.json" "{handed:[{text:\"$A\"},{id:\"h1\",text:\"$B\"}],released:[{id:\"h1\",answer:\"x\",at:\"x\"}]}"
plan "$T/p.md" "something else" 'something else'
expect "one release skips exactly one criterion: exit 2" "$(run "$T/ids.json" "$T/p.md")" "2"
expect "  the auto id skipped the explicit one"         "$(jq -c .missing "$T/out")" '["h2"]'
state "$T/dup.json" "{handed:[{id:\"x\",text:\"$A\"},{id:\"x\",text:\"$B\"}]}"
state "$T/qid.json" "{handed:[{id:\"a\\\"b\",text:\"\"}]}"
run "$T/qid.json" "$T/p.md" >/dev/null
expect "  a quoted id still yields valid JSON"          "$(jq -r .verdict "$T/out" 2>/dev/null)" "unreadable"
state "$T/rsv.json" "{handed:[{id:\"source:1\",text:\"$A\"}]}"
expect "a handed id in the source: namespace: exit 3"   "$(run "$T/rsv.json" "$T/p.md")" "3"
expect "two entries sharing an id: exit 3"              "$(run "$T/dup.json" "$T/p.md")" "3"

echo "================ the direct run loses nothing (AP3) ================"
state "$T/none.json" '{handed:[],basis:"authored",amendment:{added:[]}}'
expect "nothing handed: exit 0"                         "$(run "$T/none.json" "$T/nope.md")" "0"
expect "  verdict none"                                 "$(verdict)" "none"
echo '{"phase":"define"}' > "$T/old.json"
expect "no acceptance object (older run): exit 0"       "$(run "$T/old.json" "$T/nope.md")" "0"

echo "================ spec ================"
PRE="$ROOT/skills/priest-crusher/references/phase-1-preamble.md"
GATES="$ROOT/skills/priest-crusher/references/phase-3-gates.md"
HAND="$ROOT/skills/priest-crusher/references/phase-5-handover.md"
SCHEMA="$ROOT/skills/priest-crusher/references/state-schema.md"
expect "Phase 1 runs the checker"                       "$(has "$PRE" 'hooks/ac-amendment.sh')" "yes"
expect "Phase 1: any non-zero exit is a stop"           "$(has "$PRE" 'Any non-zero exit is a stop, never an edit')" "yes"
expect "Phase 1: the stop holds in every autonomy mode" "$(has "$PRE" 'in every autonomy mode')" "yes"
expect "Phase 1: additions recorded as amendment"       "$(has "$PRE" 'state.acceptance.amendment.added[]')" "yes"
expect "Gate A re-runs the checker"                     "$(has "$GATES" 'hooks/ac-amendment.sh')" "yes"
expect "Gate A: any non-zero exit is a stop"            "$(has "$GATES" 'Any non-zero exit is a stop, never an edit')" "yes"
expect "schema: handed and amendment side by side"      "$(has "$SCHEMA" 'side by side')" "yes"
expect "schema: a drop is never recorded, never made"   "$(has "$SCHEMA" 'A drop or a weakening is never recorded here')" "yes"
expect "spine skeleton carries acceptance.handed"       "$(has "$ROOT/skills/priest-crusher/SKILL.md" '"handed": [')" "yes"
expect "schema: a released drop is the human's answer"   "$(has "$SCHEMA" 'acceptance.released[]')" "yes"
expect "Phase 1: a checker not found is a stop"         "$(has "$PRE" 'cannot be located is a stop')" "yes"
expect "Gate A: a checker not found is a stop"          "$(has "$GATES" 'cannot be located is a stop')" "yes"
STEP7B="$T/7b.md"; awk '/^7b\. /{f=1} /^8\. /{f=0} f' "$HAND" > "$STEP7B"
expect "merge gate (7b) shows the added criteria"       "$(has "$STEP7B" 'acceptance.amendment.added[]')" "yes"
expect "Phase 1 names the acceptance source line"       "$(has "$PRE" 'Acceptance source: <path>')" "yes"
expect "Phase 1: no source compares the task text"      "$(has "$PRE" 'the task text as typed')" "yes"
# stage-ripper.md step 6 is priest's file, not the plugin's, so it is held on
# priest's side (tests/priest-ripper.test.sh, R58) where it always exists.

echo
echo "SUMMARY: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
