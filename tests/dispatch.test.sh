#!/usr/bin/env bash
# dispatch.test.sh — a recorded order is checked against the graph and the artifact.
#
# `--order` is the execution order a HUMAN chose at priest-ripper's split gate. It was
# validated four ways — parseable, `t<N>`-shaped, no repeats, and a permutation of
# `tasks[]` — and not at all in the way that decides whether the run can actually
# start: `depends_on`. An order placing a child before the child it depends on
# recorded at exit 0, so the graph the split gate calls "a floor the chosen order
# cannot dig under" had nothing under it.
#
# Worse, the permutation check sat behind a three-arm guard whose every arm SKIPPED
# rather than refused. So naming an artifact that could not be read turned the only
# check off — at exactly the moment it was least able to be spared. `ripper=ok`
# accepted a path naming no file at all, which is a claim that a validator accepted
# something that is not there.
#
# The cases below are built around the two things that make this fix real rather
# than plausible:
#
#   1. EVERY ARM OF THE GUARD REFUSES, and each is probed where it is SEPARATELY
#      REACHABLE. `ok:/missing` never reaches the guard — the status rule stops it
#      first — so the `-f` arm is probed with `invalid:/missing`, the only shape
#      that reaches it alone. Two probes that collapse into one input would leave
#      an arm untested while looking like coverage.
#   2. THE GRAPH IS READ THE WAY `priest-decompose` READS IT. This command is now a
#      third independent reader of `depends_on`, and `tests/priest-ripper.test.sh` exists
#      because two readers of the same graph can disagree. A missing key, an
#      explicit null and `[]` must all mean "no edges" here exactly as they do
#      there, or this refusal enforces a graph the human was never shown.
#
# Usage: bash tests/dispatch.test.sh

set -uo pipefail
export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
DISPATCH="$REPO/bin/priest-dispatch"
pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

command -v jq  >/dev/null 2>&1 || { echo "SKIP: jq not installed";  exit 77; }
command -v git >/dev/null 2>&1 || { echo "SKIP: git not installed"; exit 77; }
# Guarded because case 1's strongest assertion is built on it: without shasum both
# hashes are the empty string, they compare equal, and "the record is byte-identical"
# reports ok having measured nothing. tests/decide.test.sh guards it the same way.
command -v shasum >/dev/null 2>&1 || { echo "SKIP: shasum not installed"; exit 77; }
[ -x "$DISPATCH" ] || { echo "FAIL: $DISPATCH not executable"; exit 1; }

TMP="$(mktemp -d)"
cleanup() { rm -rf "$TMP"; return 0; }
trap cleanup EXIT INT TERM HUP
export PRIEST_ERROR_LOG="$TMP/errors.jsonl"; : > "$PRIEST_ERROR_LOG"

CLONE="$TMP/clone"; mkdir -p "$CLONE"; git -C "$CLONE" init -q
open_one() { "$DISPATCH" --open "$1" --repo "$CLONE" 2>/dev/null | tail -1 | sed 's|.*/||'; }
rec_of()   { printf '%s/.priest/dispatch/%s/dispatch.json' "$CLONE" "$1"; }

# t2 depends on t1; t1 and t3 depend on nothing. So t2,t1,t3 violates exactly one
# edge and t1,t2,t3 violates none — the smallest fixture that tells them apart.
EDGED="$TMP/edged.json"
cat > "$EDGED" <<'JSON'
{"schema":1,"assessment":{"verdict":"split-needed"},
 "tasks":[{"id":"t1","title":"one","tier":"standard","difficulty":3,"risk":3,"acceptance":["a"],"depends_on":[]},
          {"id":"t2","title":"two","tier":"standard","difficulty":3,"risk":3,"acceptance":["b"],"depends_on":["t1"]},
          {"id":"t3","title":"three","tier":"standard","difficulty":3,"risk":3,"acceptance":["c"],"depends_on":[]}]}
JSON

# The three ways to say "no edges". `priest-decompose` normalises all three with
# `.depends_on // []`; so must this command, or it enforces a different graph.
NOEDGE="$TMP/noedge.json"
cat > "$NOEDGE" <<'JSON'
{"schema":1,"assessment":{"verdict":"split-needed"},
 "tasks":[{"id":"t1","title":"key omitted entirely","tier":"standard","difficulty":3,"risk":3,"acceptance":["a"]},
          {"id":"t2","title":"key present but null","tier":"standard","difficulty":3,"risk":3,"acceptance":["b"],"depends_on":null},
          {"id":"t3","title":"key present and empty","tier":"standard","difficulty":3,"risk":3,"acceptance":["c"],"depends_on":[]}]}
JSON

NOTJSON="$TMP/notjson.json"; printf 'this is not json at all\n' > "$NOTJSON"
NOTASKS="$TMP/notasks.json"; printf '{"schema":1,"assessment":{"verdict":"x"}}\n' > "$NOTASKS"
TASKSNOTARRAY="$TMP/tasksnotarray.json"; printf '{"schema":1,"tasks":"t1,t2"}\n' > "$TASKSNOTARRAY"
PRESENT="$TMP/present.json"; printf '{"any":"content"}\n' > "$PRESENT"

# --- 1. an order that digs under the graph is refused, and records nothing ---
ID="$(open_one "an order that digs under the graph")"
REC="$(rec_of "$ID")"
before="$(shasum -a 256 "$REC" | cut -d' ' -f1)"
out="$("$DISPATCH" --record "$ID" --repo "$CLONE" --stage "ripper=ok:$EDGED" --order t2,t1,t3 2>&1)"; rc=$?
after="$(shasum -a 256 "$REC" | cut -d' ' -f1)"
if [ "$rc" -ne 0 ]; then
  ok "an order placing t2 before the t1 it depends on is refused (exit $rc)"
else
  bad "an order placing t2 before the t1 it depends on recorded at exit 0"
fi
if [ "$before" = "$after" ]; then
  ok "…and the record is byte-identical — the refusal wrote nothing"
else
  bad "the refusal still altered the record"
fi

# --- 2. the refusal NAMES the edge, so the human need not re-derive the graph -
# Asserting merely that both ids appear is satisfied by ECHOING the order string:
# the order under test is `t2,t1,t3`, so any refusal that quotes its input contains
# both. Verified — a die rewritten to the bare "not a valid order: $ORDER" that this
# criterion exists to forbid passed such a check. So the pattern requires the two ids
# with NO COMMA between them, which the comma-separated echo cannot satisfy and a
# sentence naming the relation can.
if printf '%s' "$out" | grep -Eq 't2[^,]*t1'; then
  ok "the refusal states the relation, not just the two ids the input already carries"
else
  bad "the refusal does not name the edge it caught: $out"
fi

# --- 3. the guard arms, each probed where it is SEPARATELY reachable ---------
# (a) the status rule, and ONLY the status rule. Deliberately passes NO --order:
#     with one, this probe also reaches the file-existence arm below and stops
#     pinning the rule it names — verified by deleting the status rule, after which
#     an --order-carrying version of this probe still passed. A probe that survives
#     the removal of the thing it tests is not a probe.
"$DISPATCH" --record "$ID" --repo "$CLONE" --stage "ripper=ok:/nonexistent.json" >/dev/null 2>&1
if [ "$?" -ne 0 ]; then ok "ripper=ok naming a missing artifact is refused by the status rule alone"
else bad "ripper=ok naming a missing artifact recorded at exit 0"; fi

# (a2) NO artifact named at all. This was the one arm left skipping, and skipping
#      here is what left the whole check one status value away from being bypassed:
#      a status other than `ok` carries no path, so `ripper=invalid --order` reached
#      none of the checks and recorded at exit 0. The order it recorded is not inert
#      — `--show` prints it back as the order chosen by the human at the gate, and
#      `--child` enforces every child against it. So an absent graph is a reason to
#      refuse the order, not a licence to accept it unverified.
"$DISPATCH" --record "$ID" --repo "$CLONE" --stage "ripper=invalid" --order t2,t1,t3 >/dev/null 2>&1
if [ "$?" -ne 0 ]; then ok "an order with NO artifact to check it against is refused, not accepted unchecked"
else bad "a stage naming no artifact recorded an unchecked order — the check is bypassable by status"; fi

# (b) a NAMED artifact that is missing, with a non-ok status so the status rule does
#     not stop it first. Stated precisely, because an earlier version of this comment
#     claimed more than the probe delivers: it pins that this STATE refuses, not that
#     the file-existence arm is what refuses it — deleting that arm leaves the suite
#     green, because a missing file also fails the parse arm below. The arm earns its
#     place on the message it gives ("names an artifact that does not exist") rather
#     than on being separately load-bearing, which is the same standard criterion 5
#     applies to the graph refusal.
"$DISPATCH" --record "$ID" --repo "$CLONE" --stage "ripper=invalid:/nonexistent.json" --order t1,t2 >/dev/null 2>&1
if [ "$?" -ne 0 ]; then ok "a NAMED artifact that is missing refuses rather than skipping the check"
else bad "a named missing artifact still skips the cross-check and records"; fi

# (c) present, but not JSON at all.
"$DISPATCH" --record "$ID" --repo "$CLONE" --stage "ripper=ok:$NOTJSON" --order t1,t2,t3 >/dev/null 2>&1
if [ "$?" -ne 0 ]; then ok "an artifact that does not parse refuses rather than skipping"
else bad "an unparseable artifact still skips the cross-check and records"; fi

# (d) parses, but carries no tasks[] to check against — two ways.
"$DISPATCH" --record "$ID" --repo "$CLONE" --stage "ripper=ok:$NOTASKS" --order t1,t2,t3 >/dev/null 2>&1
if [ "$?" -ne 0 ]; then ok "valid JSON with no tasks[] refuses rather than skipping"
else bad "valid JSON with no tasks[] still skips the cross-check and records"; fi
"$DISPATCH" --record "$ID" --repo "$CLONE" --stage "ripper=ok:$TASKSNOTARRAY" --order t1,t2 >/dev/null 2>&1
if [ "$?" -ne 0 ]; then ok "tasks[] present but not an array refuses rather than skipping"
else bad "tasks[] present but not an array still skips the cross-check"; fi

# --- 4. a legal order is untouched: it records, and --show reports it ---------
LEGAL="$(open_one "a legal order")"
"$DISPATCH" --record "$LEGAL" --repo "$CLONE" --stage "ripper=ok:$EDGED" --order t1,t2,t3 >/dev/null 2>&1
if [ "$?" -eq 0 ]; then ok "an order violating no edge still records at exit 0"
else bad "an order violating no edge was refused"; fi
shown="$("$DISPATCH" --show "$LEGAL" --repo "$CLONE" 2>/dev/null | grep -c 't1 -> t2 -> t3')"
if [ "$shown" -ge 1 ]; then ok "…and --show reports the order the human chose"
else bad "--show does not report the recorded order"; fi

# --- 5. the graph is read as priest-decompose reads it -----------------------
# Every task here declares no edges, by all three spellings. If this command
# normalised any of them differently it would invent an edge and refuse.
NOE="$(open_one "three spellings of no edges")"
"$DISPATCH" --record "$NOE" --repo "$CLONE" --stage "ripper=ok:$NOEDGE" --order t3,t2,t1 >/dev/null 2>&1
if [ "$?" -eq 0 ]; then
  ok "a missing depends_on key, an explicit null and [] all read as no edges"
else
  bad "one of the three no-edge spellings was read as an edge and refused the order"
fi

# …but the case above has NO discriminating power on its own, and that matters more
# than it looks. An un-normalised `$t.depends_on[]` ABORTS on the omitted key, the
# capture comes back empty, and empty reads as "no violations" — so the mutant this
# criterion exists to forbid passed the assertion above while silently reopening the
# very defect case 1 closes. The fixture below is the one that tells them apart: a
# REAL edge (t2 depends on t1) beside a task that omits the key, so an un-normalised
# read crashes while a violation is genuinely present and must be refused.
MIXED="$TMP/mixed.json"
cat > "$MIXED" <<'JSON'
{"schema":1,"assessment":{"verdict":"split-needed"},
 "tasks":[{"id":"t1","title":"one","tier":"standard","difficulty":3,"risk":3,"acceptance":["a"],"depends_on":[]},
          {"id":"t2","title":"two","tier":"standard","difficulty":3,"risk":3,"acceptance":["b"],"depends_on":["t1"]},
          {"id":"t3","title":"three, key omitted","tier":"standard","difficulty":3,"risk":3,"acceptance":["c"]}]}
JSON
MIX="$(open_one "a real edge beside an omitted key")"
"$DISPATCH" --record "$MIX" --repo "$CLONE" --stage "ripper=ok:$MIXED" --order t2,t1,t3 >/dev/null 2>&1
if [ "$?" -ne 0 ]; then
  ok "a violated edge is still caught when another task omits depends_on entirely"
else
  bad "the violating order recorded — the graph reader failed on the omitted key and empty read as clean"
fi
"$DISPATCH" --record "$MIX" --repo "$CLONE" --stage "ripper=ok:$MIXED" --order t1,t2,t3 >/dev/null 2>&1
if [ "$?" -eq 0 ]; then
  ok "…and the satisfying order over that same fixture still records"
else
  bad "a legal order over the mixed fixture was refused"
fi

# A GRAPH READER THAT FAILS MUST NOT READ AS A GRAPH WITH NO VIOLATIONS. The two
# checks above capture jq output, and an aborted `$(jq …)` returns empty — which is
# byte-for-byte what "nothing wrong found" looks like. Normalising `depends_on`
# stops the common abort, so nothing else in this file can reach that branch: with
# the normalisation in place, removing its `|| priest_die` changed no assertion.
# `depends_on` as a STRING is the shape that still aborts a normalised read, and
# `--record` never requires the artifact to have passed `priest-decompose --check`,
# so it is reachable rather than hypothetical.
BADDEP="$TMP/baddep.json"
cat > "$BADDEP" <<'JSON'
{"schema":1,"assessment":{"verdict":"split-needed"},
 "tasks":[{"id":"t1","title":"one","tier":"standard","difficulty":3,"risk":3,"acceptance":["a"],"depends_on":[]},
          {"id":"t2","title":"depends_on is a string, not a list","tier":"standard","difficulty":3,"risk":3,"acceptance":["b"],"depends_on":"t1"}]}
JSON
BD="$(open_one "a graph the reader cannot walk")"
"$DISPATCH" --record "$BD" --repo "$CLONE" --stage "ripper=ok:$BADDEP" --order t1,t2 >/dev/null 2>&1
if [ "$?" -ne 0 ]; then
  ok "a graph the reader cannot walk is refused, not read as having no violations"
else
  bad "the reader failed and its empty output was taken for a clean graph — the order recorded"
fi

# The SAME fail-open, one check earlier. The permutation read builds its message by
# concatenating ids onto strings, so a NUMERIC task id aborts it — and an aborted
# capture returns empty, which reads as "no ids missing". Without its guard an order
# that is not a permutation at all records clean, which is the very thing the
# permutation check exists to stop. That guard was added to a pre-existing line, and
# until this case it was the one line in the change with nothing holding it.
NUMID="$TMP/numid.json"
cat > "$NUMID" <<'JSON'
{"schema":1,"assessment":{"verdict":"split-needed"},
 "tasks":[{"id":1,"title":"a numeric id, not a t-string","tier":"standard","difficulty":3,"risk":3,"acceptance":["a"],"depends_on":[]},
          {"id":"t2","title":"two","tier":"standard","difficulty":3,"risk":3,"acceptance":["b"],"depends_on":[]}]}
JSON
NI="$(open_one "a task set the permutation read cannot compare")"
"$DISPATCH" --record "$NI" --repo "$CLONE" --stage "ripper=ok:$NUMID" --order t2 >/dev/null 2>&1
if [ "$?" -ne 0 ]; then
  ok "a task set the permutation read cannot compare is refused, not read as matching"
else
  bad "the permutation read failed and empty was taken for a match — a non-permutation order recorded"
fi

# --- 6. the ok-artifact rule is stage-generic, in BOTH directions -------------
# It lives in the loop shared by all three stages. Asserting only that a present
# artifact records would pass an implementation that quietly scoped the refusal
# back to priest-ripper, so the missing case is asserted for each stage too.
for st in lurker gleaner; do
  G="$(open_one "stage-generic present $st")"
  "$DISPATCH" --record "$G" --repo "$CLONE" --stage "$st=ok:$PRESENT" >/dev/null 2>&1
  if [ "$?" -eq 0 ]; then ok "$st=ok naming a present artifact still records"
  else bad "$st=ok naming a present artifact was refused"; fi
  "$DISPATCH" --record "$G" --repo "$CLONE" --stage "$st=ok:/nonexistent.json" >/dev/null 2>&1
  if [ "$?" -ne 0 ]; then ok "$st=ok naming a missing artifact is refused too"
  else bad "$st=ok naming a missing artifact recorded — the rule was scoped to priest-ripper"; fi
done

# --- a re-record keeps the human's answer -----------------------------------
#
# The order is what a human chose at the split gate. The stage write set
# `order: $o` unconditionally, so re-recording the same stage WITHOUT --order —
# which is what a resume does when it revalidates the artifact — set it back to
# null and lost the answer. Nothing warned: --show simply stopped printing the
# order line, and --child stopped checking children against it, because that
# check is skipped when no order exists.
BUNDLE="$TMP/bundle.json"; printf '{"profile":"p","sources":[]}\n' > "$BUNDLE"

ID="$(open_one "a re-record keeps the order")"
"$DISPATCH" --record "$ID" --repo "$CLONE" --stage "ripper=ok:$EDGED" --order t1,t3,t2 >/dev/null 2>&1
before="$(jq -c '.stages.ripper.order' "$(rec_of "$ID")" 2>/dev/null)"
[ "$before" = '["t1","t3","t2"]' ] \
  && ok "the order records in the first place ($before)" \
  || bad "the order did not record at all: $before"

"$DISPATCH" --record "$ID" --repo "$CLONE" --stage "ripper=ok:$EDGED" >/dev/null 2>&1
after="$(jq -c '.stages.ripper.order' "$(rec_of "$ID")" 2>/dev/null)"
[ "$after" = "$before" ] \
  && ok "a re-record without --order leaves it intact ($after)" \
  || bad "a re-record wiped the order: was $before, now $after"

# --show is what the criteria name, and it is the surface a human actually reads.
shown="$("$DISPATCH" --show "$ID" --repo "$CLONE" 2>/dev/null | grep -c 'order chosen by the human')"
[ "$shown" = "1" ] \
  && ok "--show still prints the order line after the re-record" \
  || bad "--show printed the order line $shown times after a re-record"

# Recording a DIFFERENT order still replaces it — preservation is not a freeze.
# Without this the fix could have been "ignore --order on any stage that has one".
"$DISPATCH" --record "$ID" --repo "$CLONE" --stage "ripper=ok:$EDGED" --order t3,t1,t2 >/dev/null 2>&1
changed="$(jq -c '.stages.ripper.order' "$(rec_of "$ID")" 2>/dev/null)"
[ "$changed" = '["t3","t1","t2"]' ] \
  && ok "a new --order still replaces the old one ($changed)" \
  || bad "a new --order did not take: $changed"

# A PRESERVED ORDER IS RE-CHECKED AGAINST THE ARTIFACT IT IS PRESERVED ONTO.
# Preservation without this is a bypass: the order was validated against the
# decomposition it arrived with, and re-recording a CORRECTED split kept it
# unchecked. Measured before the re-check: an order over a three-task split
# survived onto a two-task one, naming a t3 that no longer existed and digging
# under the new graph — `--show` printed it as the answer given at the gate, and
# `--child t3` accepted a child the human never approved.
SHRUNK="$TMP/shrunk.json"
cat > "$SHRUNK" <<'JSON'
{"schema":1,"assessment":{"verdict":"split-needed"},
 "tasks":[{"id":"t1","title":"one","tier":"standard","difficulty":3,"risk":3,"acceptance":["a"],"depends_on":["t2"]},
          {"id":"t2","title":"two","tier":"standard","difficulty":3,"risk":3,"acceptance":["b"],"depends_on":[]}]}
JSON

ID="$(open_one "a preserved order meets a corrected split")"
"$DISPATCH" --record "$ID" --repo "$CLONE" --stage "ripper=ok:$EDGED" --order t1,t3,t2 >/dev/null 2>&1
out="$("$DISPATCH" --record "$ID" --repo "$CLONE" --stage "ripper=ok:$SHRUNK" 2>&1)"; rc=$?
[ "$rc" -ne 0 ] \
  && ok "a preserved order that no longer fits the split is refused (exit $rc)" \
  || bad "a preserved order was carried onto a decomposition it does not match"
case "$out" in
  *"carried forward"*) ok "…and the refusal says the order was carried, not given" ;;
  *) bad "the refusal does not distinguish a carried order: $(printf '%s' "$out" | head -1)" ;;
esac
# …and the refusal changed nothing: the stage still names the artifact it was
# recorded with. A refusal that half-wrote would be worse than the bypass.
[ "$(jq -r '.stages.ripper.artifact' "$(rec_of "$ID")" 2>/dev/null)" = "$EDGED" ] \
  && ok "…and the refused re-record left the stage as it was" \
  || bad "a refused re-record changed the artifact"

# The same order against the SAME artifact still preserves — the re-check must
# not have turned preservation off.
"$DISPATCH" --record "$ID" --repo "$CLONE" --stage "ripper=ok:$EDGED" >/dev/null 2>&1
[ "$(jq -c '.stages.ripper.order' "$(rec_of "$ID")" 2>/dev/null)" = '["t1","t3","t2"]' ] \
  && ok "…while the same artifact still preserves it" \
  || bad "the re-check broke ordinary preservation"

# And a human supplying an order that fits the new split is accepted, so the
# refusal is a prompt to re-answer rather than a dead end.
"$DISPATCH" --record "$ID" --repo "$CLONE" --stage "ripper=ok:$SHRUNK" --order t2,t1 >/dev/null 2>&1
[ "$(jq -c '.stages.ripper.order' "$(rec_of "$ID")" 2>/dev/null)" = '["t2","t1"]' ] \
  && ok "…and a fresh order for the corrected split is accepted" \
  || bad "a valid order for the new split was not accepted"

# A NON-OK RIPPER OUTCOME MUST STILL BE RECORDABLE AFTER AN ORDER EXISTS.
# The re-check needs an artifact, and a stage recording a failure carries none —
# so loading the stored order unconditionally made `--stage ripper=invalid` die
# on the missing-artifact arm, with NO command able to record the outcome:
# supplying --order hit the same arm, so the refusal's own advice could not be
# followed. skills/priest/SKILL.md prescribes recording `<stage> invalid` /
# `failed` after each stage, so this left the workspace record unwritable — the
# one thing this command exists to guarantee. Main recorded all three.
ID="$(open_one "a non-ok outcome after an order")"
"$DISPATCH" --record "$ID" --repo "$CLONE" --stage "ripper=ok:$EDGED" --order t1,t3,t2 >/dev/null 2>&1
for st in invalid skipped failed; do
  "$DISPATCH" --record "$ID" --repo "$CLONE" --stage "ripper=$st" >/dev/null 2>&1; rc=$?
  got="$(jq -r '.stages.ripper.status' "$(rec_of "$ID")" 2>/dev/null)"
  [ "$rc" -eq 0 ] && [ "$got" = "$st" ] \
    && ok "ripper=$st records after an order exists (exit 0)" \
    || bad "ripper=$st was refused after an order (exit $rc, status now $got)"
done
# …and the order survives those, untouched: a failed attempt does not replace the
# split the human answered for. This is the ONLY path where the write's own
# preservation expression is load-bearing — the re-check supplies the value on
# every other, so without this case that expression could be deleted with the
# suite still green.
[ "$(jq -c '.stages.ripper.order' "$(rec_of "$ID")" 2>/dev/null)" = '["t1","t3","t2"]' ] \
  && ok "…and the order survives a non-ok outcome untouched" \
  || bad "a non-ok outcome lost the order: $(jq -c '.stages.ripper.order' "$(rec_of "$ID")")"
# …and the re-check comes back when an artifact does.
"$DISPATCH" --record "$ID" --repo "$CLONE" --stage "ripper=ok:$SHRUNK" >/dev/null 2>&1; rc=$?
[ "$rc" -ne 0 ] \
  && ok "…and a later ok re-record is re-checked again (exit $rc)" \
  || bad "the re-check did not return after a non-ok outcome"

# A CARRIED ORDER IS JUDGED, NEVER REWRITTEN. Reaching the validator means
# joining the stored array into a comma string and splitting it back, which is
# lossy. Judging a value is not licence to normalise it — and these shapes are
# only reachable by hand-editing, which is exactly when a silent rewrite is worst.
#
# WHAT THIS DOES NOT CLAIM: that either shape is legitimate. Both violate the
# schema's own `order.items.pattern` of ^t[0-9]+$, and the join/split hides it —
# `["t1,t3","t2"]` joins to a string that splits into three valid ids, so the
# re-check accepts what `--child` later reads as the two-element set it really
# is, and the two readers disagree. Not rewriting it therefore makes an invalid
# value durable where main erased it at the next re-record. The assertion below
# holds only the narrow property it names; refusing a stored order whose elements
# do not match the pattern is the fix, and it is a follow-up rather than this
# change, which is about not losing the human's answer.
ID="$(open_one "a carried order is not rewritten")"
"$DISPATCH" --record "$ID" --repo "$CLONE" --stage "ripper=ok:$EDGED" --order t1,t3,t2 >/dev/null 2>&1
for stored in '["t1,t3","t2"]' '["t1","","t3","t2"]'; do
  t="$TMP/rw.json"
  jq --argjson o "$stored" '.stages.ripper.order = $o' "$(rec_of "$ID")" > "$t" && mv "$t" "$(rec_of "$ID")"
  "$DISPATCH" --record "$ID" --repo "$CLONE" --stage "ripper=ok:$EDGED" >/dev/null 2>&1
  [ "$(jq -c '.stages.ripper.order' "$(rec_of "$ID")" 2>/dev/null)" = "$stored" ] \
    && ok "a stored order $stored is returned unchanged" \
    || bad "a stored order was rewritten: $stored became $(jq -c '.stages.ripper.order' "$(rec_of "$ID")")"
done

# --- one --record, both stages, one order -----------------------------------
#
# The refusal used to sit inside the per-stage loop, so it fired on whichever
# stage came first: `--stage lurker=… --stage ripper=… --order t1,t2` died on the
# priest-lurker iteration, before the stage the order belongs to was reached. Recording
# what one gate produced in one command is the ordinary shape.
ID="$(open_one "a multi-stage batch")"
out="$("$DISPATCH" --record "$ID" --repo "$CLONE" \
        --stage "lurker=ok:$BUNDLE" --stage "ripper=ok:$EDGED" --order t1,t3,t2 2>&1)"; rc=$?
[ "$rc" -eq 0 ] \
  && ok "a batch carrying both stages and an order records (exit 0)" \
  || bad "a multi-stage batch was refused: $(printf '%s' "$out" | head -1)"
[ "$(jq -c '.stages.ripper.order' "$(rec_of "$ID")" 2>/dev/null)" = '["t1","t3","t2"]' ] \
  && ok "…and the order is attached to the priest-ripper stage" \
  || bad "the order did not reach priest-ripper: $(jq -c '.stages.ripper.order' "$(rec_of "$ID")")"
[ "$(jq -r '.stages.lurker.order' "$(rec_of "$ID")" 2>/dev/null)" = "null" ] \
  && ok "…and NOT to the priest-lurker stage beside it" \
  || bad "the order leaked onto priest-lurker: $(jq -c '.stages.lurker.order' "$(rec_of "$ID")")"
[ "$(jq -r '.stages.lurker.status' "$(rec_of "$ID")" 2>/dev/null)" = "ok" ] \
  && ok "…and the priest-lurker stage still recorded its own status" \
  || bad "the priest-lurker stage was lost from the batch"

# The graph check must still run inside a batch — hoisting the priest-ripper test must
# not have hoisted the validation with it.
ID="$(open_one "a batch with a violating order")"
out="$("$DISPATCH" --record "$ID" --repo "$CLONE" \
        --stage "lurker=ok:$BUNDLE" --stage "ripper=ok:$EDGED" --order t2,t1,t3 2>&1)"; rc=$?
[ "$rc" -ne 0 ] \
  && ok "a batch whose order digs under the graph is still refused (exit $rc)" \
  || bad "a violating order recorded at exit 0 inside a batch"
[ -f "$(rec_of "$ID")" ] && [ "$(jq -r '(.stages // {}) | length' "$(rec_of "$ID")")" = "0" ] \
  && ok "…and the refused batch recorded no stage at all" \
  || bad "a refused batch left stages behind: $(jq -c '.stages' "$(rec_of "$ID")" 2>/dev/null)"

# --- the refusal moved, it did not go --------------------------------------
ID="$(open_one "an order with no priest-ripper stage")"
out="$("$DISPATCH" --record "$ID" --repo "$CLONE" --stage "lurker=ok:$BUNDLE" --order t1,t2 2>&1)"; rc=$?
[ "$rc" -ne 0 ] \
  && ok "--order naming only a non-priest-ripper stage is still refused (exit $rc)" \
  || bad "--order on a priest-lurker-only record was accepted"
case "$out" in
  *"ripper stage only"*) ok "…and the refusal still says why" ;;
  *) bad "the refusal no longer names the rule: $(printf '%s' "$out" | head -1)" ;;
esac
out="$("$DISPATCH" --record "$ID" --repo "$CLONE" --order t1,t2 2>&1)"; rc=$?
[ "$rc" -ne 0 ] \
  && ok "--order with no --stage at all is refused (exit $rc)" \
  || bad "--order with no stage was accepted"

# --- and none of it writes a decision (R49) ---------------------------------
# A dispatch is not a decision. Every path above ran with PRIEST_LOG pointed at a
# fixture, so a row appearing here means one of them logged where it must not.
LEDGER="$TMP/decisions.jsonl"; : > "$LEDGER"
ID="$(open_one "no decision row")"
PRIEST_LOG="$LEDGER" "$DISPATCH" --record "$ID" --repo "$CLONE" \
  --stage "lurker=ok:$BUNDLE" --stage "ripper=ok:$EDGED" --order t1,t3,t2 >/dev/null 2>&1
PRIEST_LOG="$LEDGER" "$DISPATCH" --record "$ID" --repo "$CLONE" --stage "ripper=ok:$EDGED" >/dev/null 2>&1
PRIEST_LOG="$LEDGER" "$DISPATCH" --record "$ID" --repo "$CLONE" --stage "lurker=ok:$BUNDLE" --order t1,t2 >/dev/null 2>&1
PRIEST_LOG="$LEDGER" "$DISPATCH" --show "$ID" --repo "$CLONE" >/dev/null 2>&1
rows="$(wc -l < "$LEDGER" | tr -d ' ')"
[ "$rows" = "0" ] \
  && ok "no path here writes a decisions.jsonl row (R49)" \
  || bad "a dispatch path wrote $rows decision row(s): $(head -1 "$LEDGER")"


# --- `route` on the dispatch record (t3) --------------------------------------
#
# The twin of the decisions-row field. Three properties are under test and each
# one is a fact that would otherwise become two facts in the corpus:
#
#   1. OPTIONAL. A record with no route validates, and stays ABSENT rather than
#      being written as null — every record made before the field existed is in
#      that state, and a validator that demanded the key would refuse all of them.
#   2. NOT CLEARED BY A LATER --record. The route is a fact about the ask, fixed
#      when the human named it; a phase update is not a re-declaration of what
#      kind of work this is. This is the parked gate-b-pass-2 hazard exactly: a
#      record already carrying a field, updated again, second write dropping it.
#   3. ONE SPELLING PER FACT. Whitespace-only is refused and padding is trimmed,
#      because this is the axis the corpus may be re-partitioned on later, and
#      `  docs` beside `docs` would be two cohorts for one route.
#
# Not under test, because it is not the behaviour: any value set. R53 puts the
# scenario name in the human hands and no intake surface defines a legal one yet.
RT_ID="$("$DISPATCH" --open "an ask whose route a human named" --repo "$CLONE" 2>/dev/null | tail -1 | sed 's|.*/||')"
RT_REC="$CLONE/.priest/dispatch/$RT_ID/dispatch.json"
if [ ! -f "$RT_REC" ]; then
  bad "could not open a dispatch to exercise --route"
else
  # 1. optional, and absent rather than null when unnamed
  "$DISPATCH" --validate "$RT_REC" >/dev/null 2>&1 \
    && ok "a record with no route validates" \
    || bad "a record with no route was refused — the field must be optional for every record written before it"
  [ "$(jq -r 'has("route")' "$RT_REC")" = "false" ] \
    && ok "an unnamed route is ABSENT, not written as null" \
    || bad "an unnamed route was written as a key — absent and null would become two spellings of one fact"

  # a route lands, and the record still validates with it
  "$DISPATCH" --record "$RT_ID" --repo "$CLONE" --route docs --phase 1 >/dev/null 2>&1
  [ "$(jq -r '.route // "ABSENT"' "$RT_REC")" = "docs" ] \
    && ok "--route stores the value the human named" \
    || bad "--route did not store: got $(jq -r '.route // "ABSENT"' "$RT_REC")"
  "$DISPATCH" --validate "$RT_REC" >/dev/null 2>&1 \
    && ok "a record carrying a route validates" \
    || bad "a record carrying a route was refused by --validate"

  # 2. the hazard: a second --record that does not name a route must not clear it
  "$DISPATCH" --record "$RT_ID" --repo "$CLONE" --phase 2 >/dev/null 2>&1
  rt_after="$(jq -r '.route // "CLEARED"' "$RT_REC")"
  rt_phase="$(jq -r '.phase' "$RT_REC")"
  [ "$rt_after" = "docs" ] \
    && ok "a later --record without --route leaves the stored route alone" \
    || bad "a second --record CLEARED the route (got $rt_after) — the parked gate-b-pass-2 hazard, reproduced"
  [ "$rt_phase" = "2" ] \
    && ok "and the later --record still applied its own change (phase 2)" \
    || bad "the later --record did not apply: phase is $rt_phase"

  # 3. one spelling per fact
  "$DISPATCH" --record "$RT_ID" --repo "$CLONE" --route '   ' >/dev/null 2>&1 \
    && bad "a whitespace-only route was accepted — empty and absent would be two spellings of one fact" \
    || ok "a whitespace-only route is refused"
  "$DISPATCH" --record "$RT_ID" --repo "$CLONE" --route '  refactor  ' >/dev/null 2>&1
  [ "$(jq -r '.route' "$RT_REC")" = "refactor" ] \
    && ok "a padded route is trimmed, so padding cannot fork the cohort" \
    || bad "a padded route was stored unpaddedly-untrimmed: [$(jq -r '.route' "$RT_REC")]"

  # --route alone is a legitimate --record, since naming the kind of work is a
  # change worth recording on its own.
  RT2="$("$DISPATCH" --open "route named on its own" --repo "$CLONE" 2>/dev/null | tail -1 | sed 's|.*/||')"
  "$DISPATCH" --record "$RT2" --repo "$CLONE" --route research >/dev/null 2>&1 \
    && ok "--route alone satisfies the at-least-one-flag guard" \
    || bad "--route alone was refused — naming the kind of work is a change worth recording"

  # AND IT MUST NOT ROUTE. R38: a cohort axis may gate the promotion of a cell and
  # may never be read at a DECISION POINT.
  #
  # WHAT THIS HOLDS, STATED NARROWLY. It looks for the route VALUE compared against
  # something — a `case` arm naming a scenario, or a test against a literal. That
  # is the shape which would make the field routing.
  #
  # It deliberately does NOT flag a PRESENCE test. `[ -n "$ROUTE" ]` guards the
  # write and `$ROUTE` appears in the at-least-one-flag guard; both ask "was the
  # flag given", which every optional flag in this file asks, and neither reads
  # what the human named. A check that flagged those would have to be silenced on
  # every legitimate line, and a filter with an exclusion list for each real use is
  # a filter the next author defeats by accident.
  #
  # It is WEAKER than tests/decide.test.sh, which owns the ledger side with a full
  # declaration ratchet — every match declared by exact text, failing in both
  # directions, proven by mutation. That apparatus is not reproduced here, so say
  # what this one is: a targeted check against the obvious breach, not a ratchet.
  # A hostile author, or a value laundered through another variable, would pass it.
  rt_branch="$(grep -nE 'case[[:space:]]+"?\$ROUTE|\$ROUTE"?[[:space:]]*(=|==|!=)|\.route[[:space:]]*(==|!=)' \
               "$REPO/bin/priest-dispatch" \
               | grep -vE '^[0-9]+:[[:space:]]*#' \
               | grep -vE 'case "\$ROUTE" in' || true)"
  [ -z "$rt_branch" ] \
    && ok "R38: nothing in priest-dispatch compares the route value against anything" \
    || bad "R38: priest-dispatch reads the route at a decision point: $rt_branch"
fi

# --- `stage_plan` — proposing is not applying (R65) ---------------------------
#
# The field exists so not every task has to run the whole pipeline, and the
# refusals are what keep that from becoming priest deciding silently. Each one
# below blocks a way the distinction could collapse:
#
#   - NO BASIS. A plan whose basis this command guessed is a proposal nobody
#     confirmed, stored in the one field whose purpose is to say what was decided.
#   - PARTIAL PLAN. The unnamed stages would fall back to the settings at read
#     time, so one record would mean different things on two clones.
#   - `ask` AS A VALUE. The settings vocabulary off|ask|on is a QUESTION; this
#     field is the ANSWER. Storing `ask` records that nobody had decided yet.
#
# And the field must be optional: absent means no plan was recorded and the
# settings decide, which is every dispatch made before it existed.
SP_ID="$("$DISPATCH" --open "review the auth changes" --repo "$CLONE" 2>/dev/null | tail -1 | sed 's|.*/||')"
SP_REC="$CLONE/.priest/dispatch/$SP_ID/dispatch.json"
if [ ! -f "$SP_REC" ]; then
  bad "could not open a dispatch to exercise --stages"
else
  [ "$(jq -r 'has("stage_plan")' "$SP_REC")" = "false" ] \
    && ok "stage_plan is ABSENT until something records one" \
    || bad "a fresh dispatch already carries a stage_plan"
  "$DISPATCH" --validate "$SP_REC" >/dev/null 2>&1 \
    && ok "a record with no stage_plan validates" \
    || bad "a record with no stage_plan was refused — every dispatch predating the field is in that state"

  # the happy path: a human-confirmed plan, with priest's reason kept as evidence
  "$DISPATCH" --record "$SP_ID" --repo "$CLONE" \
    --stages lurker=off,ripper=off,gleaner=on --stages-basis human \
    --stages-reason "reads as a single code review" >/dev/null 2>&1
  # `ok`/`bad` and NOT a `check` helper: this file has no `check`, and the first
  # draft of this block used one. Bash reported "command not found" per line and
  # the suite still printed 0 failed — four assertions that did not run, reading
  # exactly like four that passed. Use the idiom the file actually defines.
  sp_v="$(jq -r '[.stage_plan.lurker,.stage_plan.ripper,.stage_plan.gleaner]|join(",")' "$SP_REC")"
  [ "$sp_v" = "off,off,on" ] \
    && ok "the plan stores all three stages (off,off,on)" \
    || bad "the plan stored [$sp_v], wanted off,off,on"
  sp_b="$(jq -r '.stage_plan.basis' "$SP_REC")"
  [ "$sp_b" = "human" ] \
    && ok "and the basis the caller declared (human)" \
    || bad "basis stored as [$sp_b], wanted human"
  sp_r="$(jq -r '.stage_plan.reason' "$SP_REC")"
  [ "$sp_r" = "reads as a single code review" ] \
    && ok "and priest's reason, kept as evidence" \
    || bad "reason stored as [$sp_r]"
  "$DISPATCH" --validate "$SP_REC" >/dev/null 2>&1 \
    && ok "a record carrying a stage_plan validates" \
    || bad "a stage_plan was refused by --validate"

  # not cleared by a later --record: the plan is the answer to a question already
  # asked, and a phase update does not re-ask it
  "$DISPATCH" --record "$SP_ID" --repo "$CLONE" --phase 2 >/dev/null 2>&1
  sp_after="$(jq -r '.stage_plan.basis // "CLEARED"' "$SP_REC")"
  [ "$sp_after" = "human" ] \
    && ok "a later --record leaves the plan alone" \
    || bad "a second --record changed the plan basis to [$sp_after]"

  # --- the three refusals -----------------------------------------------------
  "$DISPATCH" --record "$SP_ID" --repo "$CLONE" --stages lurker=on,ripper=on,gleaner=on >/dev/null 2>&1 \
    && bad "a plan with no --stages-basis was accepted — it cannot be told apart from an unconfirmed guess (R65)" \
    || ok "a plan with no basis is refused"
  "$DISPATCH" --record "$SP_ID" --repo "$CLONE" --stages lurker=on,ripper=on,gleaner=on --stages-basis maybe >/dev/null 2>&1 \
    && bad "an off-vocabulary basis was accepted" \
    || ok "a basis outside human|default is refused"
  "$DISPATCH" --record "$SP_ID" --repo "$CLONE" --stages ripper=off --stages-basis human >/dev/null 2>&1 \
    && bad "a partial plan was accepted — the unnamed stages would fall back to the settings at read time" \
    || ok "a partial plan is refused"
  "$DISPATCH" --record "$SP_ID" --repo "$CLONE" --stages lurker=ask,ripper=on,gleaner=on --stages-basis human >/dev/null 2>&1 \
    && bad "'ask' was accepted as a stage value — that records that nobody had decided, in the field for what was decided" \
    || ok "'ask' is refused as a stage value: the settings ask, this field answers"
  "$DISPATCH" --record "$SP_ID" --repo "$CLONE" --stages lurker=on,ripper=on,gleaner=on,architect=on --stages-basis human >/dev/null 2>&1 \
    && bad "an unknown stage name was accepted" \
    || ok "an unknown stage name is refused"

  # `default` is a legitimate basis, and it must be recordable: a run nobody asked
  # still has to say what ran and on whose authority.
  SP2="$("$DISPATCH" --open "a run nobody was asked about" --repo "$CLONE" 2>/dev/null | tail -1 | sed 's|.*/||')"
  "$DISPATCH" --record "$SP2" --repo "$CLONE" --stages lurker=on,ripper=on,gleaner=on --stages-basis default >/dev/null 2>&1 \
    && ok "basis=default is recordable, so an unasked run still says what ran" \
    || bad "basis=default was refused — an unasked run could then only be recorded as a choice"
fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
