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
# reports ok having measured nothing. tests/decide.test.sh (deleted) guards it the same way.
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
  # It is WEAKER than tests/decide.test.sh (deleted), which owns the ledger side with a full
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

# --- the stage set agrees with the settings registry -----------------------
# TWO REGISTRIES NAME THE SAME THREE STAGES and nothing but this connects them.
# `PRIEST_STAGES` in `lib/priest-present.sh` is what every enumerator reads;
# `PRIEST_CONFIG_KEYS` in `bin/priest-config` is where each stage's on/ask/off
# setting is declared, and CLAUDE.md makes that file the only place a default may
# live. So neither can absorb the other, and a stage added to one alone is the
# failure this checks for: added to the registry alone it is enumerated with no
# setting to resolve, added to the settings alone it is configurable and never
# runs. Both are silent.
#
# THE CONFIG SIDE IS FOUND BY ITS OWN DESCRIPTION rather than by a list here. A
# stage row's description opens `Stage <n>,` — which is how the three already
# read — so the settings registry declares which of its keys are stages, and a
# fourth stage written in the same shape is picked up with nothing edited here. A
# list in this file would be a third copy of the set, which is the thing the
# registry exists to stop.
stage_disagreement() { # <PRIEST_STAGES text> <PRIEST_CONFIG_KEYS text> -> empty when they agree
  local a b only_a only_b out=""
  a="$(printf '%s\n' "$1" | awk -F'|' '$1!=""{print $1}' | sort -u)"
  b="$(printf '%s\n' "$2" | awk -F'|' '$4 ~ /^Stage [0-9]/{print $1}' | sort -u)"
  only_a="$(comm -23 <(printf '%s\n' "$a") <(printf '%s\n' "$b"))"
  only_b="$(comm -13 <(printf '%s\n' "$a") <(printf '%s\n' "$b"))"
  [ -n "$only_a" ] && out="$out; in PRIEST_STAGES only: $(printf '%s' "$only_a" | tr '\n' ' ')"
  [ -n "$only_b" ] && out="$out; in priest-config only: $(printf '%s' "$only_b" | tr '\n' ' ')"
  printf '%s' "${out#; }"
}

# Read from the source rather than sourced, because `bin/priest-config` is a
# command that runs when sourced.
#
# THE RANGE IS ANCHORED ON THE CLOSING QUOTE WHERE IT ACTUALLY IS, which is at
# the END of the last row rather than on a line of its own. The borrowed form
# `/^PRIEST_CONFIG_KEYS='/,/^'/p` looks for a line STARTING with a quote; there
# is none, so it ran from the registry to end of file — 371 lines of arbitrary
# shell instead of the registry's 35. It passed anyway, because the column
# filters below reject everything else, which is what makes this the kind of bug
# that sits there: a later line shaped like `name|…|…|Stage 4, …` would have been
# counted as a stage setting and nothing would have said so.
CFG_REG="$(sed -n "/^PRIEST_CONFIG_KEYS='/,/'\$/p" "$REPO/bin/priest-config" \
           | sed "1s/^PRIEST_CONFIG_KEYS='//; \$s/'\$//")"
# shellcheck source=/dev/null
. "$REPO/lib/priest-present.sh"

# VACUITY FIRST. Both sides are extracted by pattern, and a pattern that matches
# nothing makes every comparison below pass while measuring nothing.
n_reg="$(printf '%s\n' "$PRIEST_STAGES" | awk -F'|' '$1!=""' | wc -l | tr -d ' ')"
n_cfg="$(printf '%s\n' "$CFG_REG" | awk -F'|' '$4 ~ /^Stage [0-9]/' | wc -l | tr -d ' ')"
n_cfg_rows="$(printf '%s\n' "$CFG_REG" | grep -c .)"
n_cfg_shaped="$(printf '%s\n' "$CFG_REG" | grep -cE '^[a-z_0-9]+\|')"
if [ "$n_reg" -ge 3 ] && [ "$n_cfg" -ge 3 ]; then
  ok "both registries were read ($n_reg stages, $n_cfg stage settings)"
else bad "a registry read empty or short (stages=$n_reg, settings=$n_cfg) — the agreement checks below are vacuous"; fi

# AND EVERY LINE IT READ IS A REGISTRY ROW. Too FEW lines is caught by the guard
# above; too many is not, and too many is what the old range gave.
#
# THE FIRST VERSION OF THIS CHECK COULD NOT FAIL. It compared the extraction's
# line count against the whole file's, and the extraction starts partway down the
# file — so it is a proper suffix whatever the end pattern does, and the
# comparison is structurally true even with the bug restored. Verified by
# restoring it: `346 of 407 lines`, reported `ok`.
#
# So the check is on SHAPE instead of size. Every row of the registry begins
# `key|`; a line of shell does not, and the runaway's very first extra line is
# the blank one after the closing quote.
if [ "$n_cfg_shaped" -eq "$n_cfg_rows" ]; then
  ok "every line of the settings extraction is a registry row ($n_cfg_rows)"
else bad "the extraction picked up $((n_cfg_rows - n_cfg_shaped)) line(s) that are not registry rows — it is reading shell, not a registry"; fi

if d="$(stage_disagreement "$PRIEST_STAGES" "$CFG_REG")" && [ -z "$d" ]; then
  ok "PRIEST_STAGES and PRIEST_CONFIG_KEYS name the same stages"
else bad "the two stage registries disagree: $d"; fi

# THE DISAGREEMENT CASES ARE CHECKED IN, not performed once by hand and deleted.
# A comparison is only worth having if it can fail, and the only way to know this
# one can is to hand it a disagreement and watch it say so. Both directions,
# because the two failures are different: a renamed stage is enumerated with no
# setting, a deleted setting is configurable and never runs.
mutated_reg="$(printf '%s\n' "$PRIEST_STAGES" | sed '1s/^lurker|/prowler|/')"
d="$(stage_disagreement "$mutated_reg" "$CFG_REG")"
case "$d" in
  *prowler*lurker*|*lurker*prowler*) ok "a stage renamed in the registry alone is caught ($d)" ;;
  "") bad "a renamed stage was not caught — the agreement check cannot fail, so it holds nothing" ;;
  *)  bad "a renamed stage produced a report naming neither name: $d" ;;
esac

mutated_cfg="$(printf '%s\n' "$CFG_REG" | grep -v '^gleaner|')"
d="$(stage_disagreement "$PRIEST_STAGES" "$mutated_cfg")"
case "$d" in
  *gleaner*) ok "a stage with no setting is caught ($d)" ;;
  "") bad "a stage missing from the settings registry was not caught" ;;
  *)  bad "a missing setting produced a report not naming it: $d" ;;
esac

# COLUMNS 3 AND 4 ARE HELD HERE, and before this nothing held them. The registry
# declares seven columns; `priest_glyph`, the banner and the transcript lines read
# 1, 5, 6 and 7, so a wrong value in `artifact` or `config_key` was invisible to
# every check in the tree — and invisible to the run's own before/after comparison
# too, which can only compare what some accessor returns. That is exactly the
# "transposed column survives" failure the acceptance criterion names and could
# not reach.
#
# BOTH CHECKS ARE IDENTITY CHECKS, NOT VOCABULARY CHECKS, and the difference is
# the whole value. A first version asked only whether each value was *some* real
# setting and *some* real artifact — which a row-wise swap passes, because
# swapping `lurker`'s artifact with `gleaner`'s leaves both values in vocabulary.
# So each column is bound to the row it belongs to:
#
#   column 4 (config_key) -> the settings row whose description opens
#                            `Stage <column 2>,`, which is that stage's ORDER.
#                            A swapped key lands on the wrong order and fails.
#   column 3 (artifact)   -> artifact_file()'s arms compared AS A SEQUENCE, in
#                            registry order against file order. A swap changes the
#                            sequence even though every name is still real.
#
# Neither column has a consumer yet. That is the reason to check them, not a
# reason not to: the first consumer will read whatever is there.
#
# AND NO STAGE MAY BE NAMED FOR A FIELD OF THE PLAN RECORD. `--stages` builds
# `stage_plan` by folding `name=value` pairs and then adding `{basis, reason}`, so
# the two live in one namespace and the right-hand side wins. A stage called
# `reason` was accepted, validated, folded in, and then silently overwritten by
# priest's own prose — recorded, exit 0, nothing said. `bin/priest-dispatch`
# refuses the name at the parser; this refuses it at the declaration, which is
# where someone adding a fourth stage would actually meet it.
# READ OUT OF THE jq THAT ADDS THEM, not written down here. The reserved set is
# whatever `bin/priest-dispatch` puts on the right-hand side of the fold, and a
# list in this file would be a third copy of it — with `bin/priest-dispatch`'s own
# `basis|reason)` arm as the second. Add a third key to that jq (`order` is the
# obvious candidate, since `--order` already exists on this command) and a list
# here would not move, so a stage named `order` would be accepted, validated,
# folded in and silently overwritten: the very defect the guard closes, reopened
# by the guard's own mechanism.
# SCOPED TWICE, and both bounds are load-bearing.
#
# FIRST to the `.stage_plan` assignment, because `+ {` is a common jq shape and a
# sweep over the whole file picks up `at` and `worktree` from other records.
#
# THEN to everything from `+ {` TO THE END OF THAT ASSIGNMENT, rather than to the
# lines that contain `+ {`. The first version used `sed -n 's/.*+ {//p'`, which
# prints only MATCHING lines — so a third field added on a continuation line,
# which is the natural place to put one since that expression is already at the
# margin, silently returned a NARROWER set. Proven end to end: with `order: null`
# on a continuation line and a stage called `order` declared, the four checks
# below reported ok and the real command recorded `"order": null` at exit 0 over
# the operator's `order=off`. That is precisely the defect the comment above
# says this guard exists to prevent, reopened by the guard.
#
# THE SUITE WAS NOT BLIND TO IT, AND THAT MATTERS FOR ANYONE TIDYING UP HERE.
# Declaring a stage called `order` on this tree takes EIGHT assertions red — the
# stage-set disagreement check, the config_key and artifact column checks, and
# five in the stage_plan block. These four checks were the ones that stayed
# green, not the only ones that would have spoken. So do not read this block as
# evidence that nothing else guards the set, and do not weaken one of those
# eight on the grounds that this bound covers it: what this bound uniquely
# catches is a plan FIELD added to the fold, which none of the eight sees.
#
# A NARROWING is the drift to watch. Widening the set, losing the start anchor,
# and dropping the `+ {` all fail loudly; a narrowing does not, which is why the
# assertion below names the two fields it must contain rather than only testing
# non-empty — non-empty is exactly what a narrowed set still is.
#
# THAT IS A FLOOR, NOT A PROOF, and saying so is the honest part: naming `basis`
# and `reason` catches a narrowing that DROPS one of them, and a narrowing that
# keeps both while missing a third field would still pass. The `sed` accepts a
# quoted key for that reason — `"order": null` used to be invisible to it while
# the fold recorded it — but no regex here can promise it matches every spelling
# of a jq key. What it can do is match every spelling this repo uses, and fail
# loudly on the reformats that break the range.
PLAN_FIELDS="$(sed -n '/\.stage_plan = /,/^     "\$TMP"/p' "$REPO/bin/priest-dispatch" \
               | sed -n '/+ {/,$p' | sed '1s/.*+ {//' \
               | tr ',' '\n' \
               | sed -n 's/^ *"\{0,1\}\([a-z_][a-z_]*\)"\{0,1\}:.*/\1/p' | sort -u | tr '\n' ' ')"
PLAN_FIELDS="${PLAN_FIELDS% }"
_pf_missing=""
for _pf in basis reason; do
  case " $PLAN_FIELDS " in
    *" $_pf "*) ;;
    *) _pf_missing="$_pf_missing $_pf" ;;
  esac
done
if [ -z "$_pf_missing" ]; then
  ok "the reserved field set was read from the jq that adds it ($PLAN_FIELDS)"
else bad "the derived field set is missing$_pf_missing (got: '$PLAN_FIELDS') — the extraction has narrowed, and a stage named for a missing field would be silently overwritten"; fi

# AND THE COMMAND'S OWN GUARD MUST REFUSE EVERY ONE OF THEM. The guard is a
# hand-written `case` arm; this is what stops it drifting from the jq above.
_arm="$(sed -n 's/^ *\(.*\)) priest_die "--stages: .\$_sp_k. is a field of the plan record.*/\1/p' "$REPO/bin/priest-dispatch")"
if [ -n "$_arm" ]; then
  ok "bin/priest-dispatch has a reserved-name arm ($_arm)"
else bad "bin/priest-dispatch has no reserved-name arm — a stage named for a plan field would be folded in and overwritten"; fi
for _pf in $PLAN_FIELDS; do
  case "|$_arm|" in
    *"|$_pf|"*) ;;
    *) bad "the plan adds '$_pf' but the reserved-name arm ($_arm) does not refuse it" ;;
  esac
done
plan_field_collision() { # <registry text> -> names any stage that collides
  local st f out=""
  for st in $(printf '%s\n' "$1" | awk -F'|' '$1!=""{print $1}'); do
    for f in $PLAN_FIELDS; do
      [ "$st" = "$f" ] && out="$out $st"
    done
  done
  printf '%s' "${out# }"
}

d="$(plan_field_collision "$PRIEST_STAGES")"
[ -z "$d" ] && ok "no stage is named for a field of the plan record ($PLAN_FIELDS)" \
            || bad "a stage shares a name with a plan field and would be silently overwritten:$d"

collided="$(printf '%s\n' "$PRIEST_STAGES" | sed '2s/^ripper|/reason|/')"
d="$(plan_field_collision "$collided")"
case "$d" in
  *reason*) ok "a stage named for a plan field is caught ($d)" ;;
  *) bad "a stage named 'reason' passed the collision check" ;;
esac

# ONE BLIND SPOT, NAMED RATHER THAN CLOSED. `config_key` is bound to `order`, and
# `order` has no reader outside this file — so swapping BOTH together across two
# rows is internally consistent and passes. A change to either alone is caught.
# Closing it would need a third independent witness to the stage order, and there
# is none in the tree; inventing one to satisfy this check would make the check
# its own evidence.
cfg_row_for() { # <config key> -> that key's row in PRIEST_CONFIG_KEYS
  printf '%s\n' "$CFG_REG" | awk -F'|' -v k="$1" '$1==k{print;exit}'
}
cfg_stage_order() { # <config key> -> the order its description declares, or empty
  cfg_row_for "$1" | sed -n 's/^[^|]*|[^|]*|[^|]*|Stage \([0-9][0-9]*\),.*/\1/p'
}

art_seq() { # the artifact_file() arms, in the order the function lists them
  sed -n '/^artifact_file()/,/^}/p' "$REPO/bin/priest-dispatch" \
    | sed -n 's/^ *\([a-z][a-z]*\)).*/\1/p'
}
reg_art_seq() { # <registry text> -> its artifact column, in registry order
  printf '%s\n' "$1" | awk -F'|' '$1!=""{print $3}'
}

# VACUITY FIRST. Both sides are extracted by pattern, and a pattern that matches
# nothing makes every comparison below pass while measuring nothing.
n_art="$(art_seq | grep -c .)"
if [ "$n_art" -ge 3 ]; then
  ok "artifact_file() was read ($n_art arms)"
else bad "artifact_file() read short ($n_art arms) — the artifact check below is vacuous"; fi

# The column-4 identity check, as a function so the mutation case below exercises
# THE SAME CODE rather than a second copy of it that could drift green.
config_key_mismatch() { # <registry text> -> names the first row whose key is on the wrong stage
  local st want got out=""
  for st in $(printf '%s\n' "$1" | awk -F'|' '$1!=""{print $1}'); do
    want="$(printf '%s\n' "$1" | awk -F'|' -v s="$st" '$1==s{print $2;exit}')"
    got="$(cfg_stage_order "$(printf '%s\n' "$1" | awk -F'|' -v s="$st" '$1==s{print $4;exit}')")"
    [ "$want" = "$got" ] || { out="$out $st(order $want, its config_key is stage ${got:-none})"; }
  done
  printf '%s' "${out# }"
}

d="$(config_key_mismatch "$PRIEST_STAGES")"
[ -z "$d" ] && ok "every stage's config_key names the settings row for that stage's own order" \
            || bad "a config_key column is on the wrong stage: $d"

if [ "$(reg_art_seq "$PRIEST_STAGES" | tr '\n' ' ')" = "$(art_seq | tr '\n' ' ')" ]; then
  ok "the artifact column matches artifact_file() arm for arm, in order"
else bad "the artifact column and artifact_file() disagree: registry [$(reg_art_seq "$PRIEST_STAGES" | tr '\n' ' ')] vs function [$(art_seq | tr '\n' ' ')]"; fi

# THE MUTATIONS ARE CHECKED IN, and each is the shape the check exists for: a
# ROW-WISE SWAP, where every value stays in vocabulary and only its row is wrong.
# The first version of these cases mutated columns 3 and 4 into each other within
# one row, which any vocabulary check catches and which therefore proved nothing
# about the identity checks above.
swapped_keys="$(printf '%s\n' "$PRIEST_STAGES" | sed '1s/|bundle|lurker|/|bundle|gleaner|/; 3s/|report|gleaner|/|report|lurker|/')"
d="$(config_key_mismatch "$swapped_keys")"
case "$d" in
  *lurker*gleaner*|*gleaner*lurker*) ok "two stages with each other's config_key are caught ($d)" ;;
  "") bad "a row-wise config_key swap passed — the check is a vocabulary check, not an identity one" ;;
  *)  bad "a config_key swap produced a report naming neither stage: $d" ;;
esac

swapped_arts="$(printf '%s\n' "$PRIEST_STAGES" | sed '1s/|1|bundle|/|1|report|/; 3s/|3|report|/|3|bundle|/')"
if [ "$(reg_art_seq "$swapped_arts" | tr '\n' ' ')" = "$(art_seq | tr '\n' ' ')" ]; then
  bad "two stages with each other's artifact name passed — the sequence check is not ordered"
else ok "two stages with each other's artifact name are caught (registry reads [$(reg_art_seq "$swapped_arts" | tr '\n' ' ')])"; fi

# COLUMNS 6 AND 7 ARE HELD HERE, and before this nothing held them ROW-WISE.
# Gate A reopened this run for columns 3 and 4 on the grounds that a value read
# by nothing and held by nothing is exactly how a transposed column survives.
# Columns 6 (`emoji`) and 7 (`note`) have the identical exposure and that
# argument was never carried across. Gate B pass 2 swapped each of them between
# `lurker` and `gleaner` in a scratch copy and the failing-suite set came back
# BYTE-IDENTICAL to the control: the banner rendered
# `🌾 priest-lurker — reading, changing nothing` and nothing in the tree objected.
#
# THE COLUMN-3/4 COMMENT ABOVE IS WHAT MISLED, and that belongs here rather than
# in a commit message, because it is what someone tidying up would read. It notes
# that `priest_glyph`, the banner and the transcript lines READ columns 1, 5, 6
# and 7, which scans as coverage. Being read is not being held: the banner prints
# whatever column 6 holds, and `tests/skill-banner.test.sh`'s check that the
# glyphs are all DISTINCT passes a swap, because a permutation preserves
# distinctness. Only column 5 was ever really bound, by `icons` and `event-lines`.
#
# THE EXPECTATION BELOW IS A DELIBERATE SECOND DECLARATION, which this file
# otherwise refuses — the order blind spot two blocks up is NAMED rather than
# closed, on the grounds that inventing a witness would make the check its own
# evidence. The two cases differ, and the difference is the whole justification:
# `order` already has an internal binding (`config_key` -> `order`), so a
# hand-written copy would duplicate a witness that exists and prove nothing.
# Columns 6 and 7 have NO witness anywhere in the tree, so a hand-written one
# moves them from unheld to held. It is a RATCHET, not evidence — it fails when
# the registry moves, which is the point — and it is the same shape as the
# hand-written glyph table in `tests/skill-banner.test.sh` that `CLAUDE.md` names
# as the ratchet covering every shipped skill.
STAGE_MARKS='lurker|🔍|reading, changing nothing
ripper|🔪|splitting the work
gleaner|🌾|gathering what the run left'

# VACUITY FIRST, as everywhere else in this file: an expectation that parses to
# nothing makes every comparison below pass while measuring nothing.
n_marks="$(printf '%s\n' "$STAGE_MARKS" | awk -F'|' 'NF==3 && $1!=""' | grep -c .)"
n_stages="$(printf '%s\n' "$PRIEST_STAGES" | awk -F'|' '$1!=""' | grep -c .)"
if [ "$n_marks" -eq "$n_stages" ] && [ "$n_marks" -ge 3 ]; then
  ok "the expected marks cover all $n_stages stages"
else bad "the expected-marks table has $n_marks rows against $n_stages stages — the checks below are vacuous"; fi

# ONE function for both columns, so the mutation cases exercise THE SAME CODE
# rather than a second copy of it that could drift green.
mark_mismatch() { # <registry text> <registry column> <STAGE_MARKS column> -> names the wrong rows
  local st want got out=""
  for st in $(printf '%s\n' "$1" | awk -F'|' '$1!=""{print $1}'); do
    want="$(printf '%s\n' "$STAGE_MARKS" | awk -F'|' -v s="$st" -v c="$3" '$1==s{print $c;exit}')"
    got="$(printf '%s\n' "$1" | awk -F'|' -v s="$st" -v c="$2" '$1==s{print $c;exit}')"
    [ -n "$want" ] || { out="$out $st(no expectation declared)"; continue; }
    [ "$want" = "$got" ] || out="$out $st(expected '$want', registry has '$got')"
  done
  printf '%s' "${out# }"
}

d="$(mark_mismatch "$PRIEST_STAGES" 6 2)"
[ -z "$d" ] && ok "every stage's emoji is the one declared for that stage" \
            || bad "an emoji column is on the wrong stage: $d"

d="$(mark_mismatch "$PRIEST_STAGES" 7 3)"
[ -z "$d" ] && ok "every stage's note is the one declared for that stage" \
            || bad "a note column is on the wrong stage: $d"

# THE MUTATIONS ARE CHECKED IN, each a ROW-WISE SWAP where both values stay in
# vocabulary and only the row is wrong — the shape that survived every other
# check in the tree.
swapped_emoji="$(printf '%s\n' "$PRIEST_STAGES" | sed '1s/|○|🔍|/|○|🌾|/; 3s/|□|🌾|/|□|🔍|/')"
d="$(mark_mismatch "$swapped_emoji" 6 2)"
case "$d" in
  *lurker*gleaner*|*gleaner*lurker*) ok "two stages with each other's emoji are caught ($d)" ;;
  "") bad "a row-wise emoji swap passed — the check is a vocabulary check, not an identity one" ;;
  *)  bad "an emoji swap produced a report naming neither stage: $d" ;;
esac

swapped_note="$(printf '%s\n' "$PRIEST_STAGES" | sed '1s/|reading, changing nothing|/|gathering what the run left|/; 3s/|gathering what the run left|/|reading, changing nothing|/')"
d="$(mark_mismatch "$swapped_note" 7 3)"
case "$d" in
  *lurker*gleaner*|*gleaner*lurker*) ok "two stages with each other's note are caught ($d)" ;;
  "") bad "a row-wise note swap passed — the check is a vocabulary check, not an identity one" ;;
  *)  bad "a note swap produced a report naming neither stage: $d" ;;
esac

# COLUMN 8 (side) IS HELD HERE, and it is the first column with a consumer that
# DECIDES something: `priest-dispatch --to` derives its hand-off seams from it.
# So it gets both checks the others earned the hard way — vocabulary, and identity
# against a reference outside the registry. The reference is the pipeline order
# CLAUDE.md states: lurker -> ripper -> the split gate -> crusher per child ->
# gleaner, so lurker and ripper are before the workflow and gleaner after it.
side_bad="$(printf '%s\n' "$PRIEST_STAGES" | awk -F'|' '$1!="" && $8!="before" && $8!="after"{print $1"="$8}' | tr '\n' ' ')"
[ -z "$side_bad" ] && ok "every stage's side is before or after" \
                   || bad "a stage's side is outside before|after: $side_bad"
before_seq="$(priest_stages_before_workflow | tr '\n' ' ')"
[ "$before_seq" = "lurker ripper " ] && ok "the stages before the workflow are lurker then ripper, as the pipeline runs" \
                                     || bad "the stages before the workflow read [$before_seq], not [lurker ripper ]"
# A fourth stage placed before the workflow is picked up IN ORDER with nothing
# else edited — the property the column exists for. Order 0 puts it first.
_saved_stages="$PRIEST_STAGES"
PRIEST_STAGES="$PRIEST_STAGES
scout|0|notes|scout|◇|🧭|looking around|before"
added_seq="$(priest_stages_before_workflow | tr '\n' ' ')"
PRIEST_STAGES="$_saved_stages"
[ "$added_seq" = "scout lurker ripper " ] && ok "a stage added before the workflow joins the seams in order ($added_seq)" \
                                          || bad "a stage added before the workflow read [$added_seq], not [scout lurker ripper ]"
# End to end, through the command: the derived seams are exactly the ones the
# case arms it replaced accepted, and the first step is never a destination.
_ho_err="$("$DISPATCH" --stage-done nope --stage lurker=ok:/dev/null --to lurker 2>&1 >/dev/null)"
case "$_ho_err" in
  *"--to must be one of: ripper, crusher, done, or next "*) ok "--to lists the derived seams and refuses the first step as a destination" ;;
  *) bad "--to did not refuse lurker with the derived seam list: $_ho_err" ;;
esac

# --- `title` — the dispatch's one-line name ---------------------------------
# A list of dispatches is scanned by a human, and the id's slug is the first 40
# characters of the raw ask cut mid-word. So --open takes a distilled one-line
# title. What makes it worth a field is that it is ALWAYS there and ALWAYS one
# line — a row it breaks is worse than the slug it replaced — so every refusal is
# checked for writing nothing, and the fallback is checked against the id itself.
TCLONE="$TMP/title-clone"; mkdir -p "$TCLONE"; git -C "$TCLONE" init -q
dirs_in() { find "$TCLONE/.priest/dispatch" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | wc -l | tr -d ' '; }
open_t()  { "$DISPATCH" --open "$1" --repo "$TCLONE" --quiet "${@:2}"; }
title_of() { jq -r '.title // "(absent)"' "$TCLONE/.priest/dispatch/$1/dispatch.json"; }
refused_title() { # <label> <title>
  local before err
  before="$(dirs_in)"
  if err="$(open_t "task for: $1" --title "$2" 2>&1 >/dev/null)"; then
    bad "$1 — accepted"
  elif [ "$(dirs_in)" != "$before" ]; then
    bad "$1 — refused, but a dispatch directory was left behind"
  else
    case "$err" in
      *title*) ok "$1" ;;
      *) bad "$1 — refused for another reason: $err" ;;
    esac
  fi
}

T1="$(open_t "open the thing" --title "Short parent title")"
[ "$(title_of "$T1")" = "Short parent title" ] && ok "--title is stored as .title" \
                                               || bad "--title stored as [$(title_of "$T1")]"

refused_title "title with a newline is refused" "$(printf 'line one\nline two')"
# A TRAILING newline is its own case, and the one that got through first: jq's
# `$` matches before a final newline, and trimming would then have removed it.
refused_title "title ending in a newline is refused, not trimmed" "Trailing nl
"
refused_title "title with a carriage return is refused" "$(printf 'line one\rline two')"
refused_title "title with a tab is refused" "$(printf 'tab\there')"
# Written as UTF-8 bytes so the probe does not depend on the shell's locale.
refused_title "title with U+2028 is refused" "$(printf 'line\342\200\250sep')"
refused_title "title with U+0085 is refused" "$(printf 'next\302\205line')"
refused_title "title over 60 characters is refused" "$(printf 'x%.0s' $(seq 61))"
refused_title "whitespace-only title is refused" "   "

T60="$(open_t "sixty" --title "$(printf 'x%.0s' $(seq 60))")"
[ "$(title_of "$T60" | awk '{print length}')" = 60 ] && ok "a 60-character title is accepted" \
                                                    || bad "a 60-character title was not stored"
TU="$(open_t "unicode" --title "$(for _ in $(seq 60); do printf '\303\251'; done)")"
[ "$(jq -r '.title | length' "$TCLONE/.priest/dispatch/$TU/dispatch.json" 2>/dev/null)" = 60 ] \
  && ok "the limit counts characters, not bytes (60 two-byte characters accepted)" \
  || bad "60 non-ASCII characters were refused or mangled"
TP="$(open_t "padded" --title "  Padded title  ")"
[ "$(title_of "$TP")" = "Padded title" ] && ok "a padded title is trimmed" \
                                         || bad "a padded title was stored as [$(title_of "$TP")]"

TP59="$(open_t "padded long" --title "   $(printf 'x%.0s' $(seq 59))")"
[ "$(title_of "$TP59" | awk '{print length}')" = 59 ] && ok "padding does not count against the limit" \
                                                     || bad "a padded 59-character title was refused or mangled"

TF="$(open_t "Fix The Login  Page!")"
[ "$(title_of "$TF")" = "fix-the-login-page" ] && [ "${TF%-*}" = "fix-the-login-page" ] \
  && ok "no --title stores the slug fallback, and it is the id's own slug" \
  || bad "no --title stored [$(title_of "$TF")] for id $TF"

err="$("$DISPATCH" --record "$TF" --repo "$TCLONE" --phase 1 --title "late" 2>&1 >/dev/null)" \
  && bad "--title with --record was accepted and would have been dropped" \
  || case "$err" in *"--open only"*) ok "--title outside --open is refused, not dropped" ;;
                    *) bad "--title with --record refused for another reason: $err" ;; esac

# Captured before grepping: under pipefail, `grep -q` closing the pipe early would
# fail the producer and read as a missing line.
show_t1="$("$DISPATCH" --show "$T1" --repo "$TCLONE")"
printf '%s\n' "$show_t1" | grep -qE '^title +: Short parent title$' \
  && ok "--show prints the title line" || bad "--show has no title line for a titled record"

OLD="old-task-slug-here-20250101T000000Z"; mkdir -p "$TCLONE/.priest/dispatch/$OLD"
jq -n --arg id "$OLD" '{schema:1,id:$id,opened_at:"2025-01-01T00:00:00Z",updated_at:null,task:"Old Task slug here",phase:"0",repo:null,run:null,worktree:null,stages:{},notes:null}' \
  > "$TCLONE/.priest/dispatch/$OLD/dispatch.json"
"$DISPATCH" --validate "$TCLONE/.priest/dispatch/$OLD/dispatch.json" >/dev/null \
  && ok "a record from before the title field still validates" \
  || bad "a record with no title no longer validates"
show_old="$("$DISPATCH" --show "$OLD" --repo "$TCLONE")"
printf '%s\n' "$show_old" | grep -qE '^title +: old-task-slug-here$' \
  && ok "--show gives an untitled record the slug fallback, timestamp stripped" \
  || bad "--show on an untitled record: $(printf '%s\n' "$show_old" | grep '^title')"

VBASE='{schema:1,id:"a-20250101T000000Z",opened_at:"2025-01-01T00:00:00Z",task:"a",phase:"0"}'
jq -n "$VBASE + {title: \"two\nlines\"}" > "$TMP/title-nl.json"
jq -n "$VBASE + {title: \"trailing\n\"}" > "$TMP/title-trailing-nl.json"
jq -n --arg t "$(printf 'y%.0s' $(seq 61))" "$VBASE + {title: \$t}" > "$TMP/title-long.json"
for f in title-nl title-trailing-nl title-long; do
  "$DISPATCH" --validate "$TMP/$f.json" >/dev/null 2>&1; rc=$?
  [ "$rc" -eq 2 ] && ok "--validate refuses a stored $f" || bad "--validate on a stored $f exited $rc, not 2"
done

# --- the seam follows the recorded stage plan (M1, M2) ----------------------
# A hard-coded `--to ripper` opened a ripper span on a run whose plan turned
# ripper off, which nothing ever closed; and with gleaner off the handover mark
# had no writer at all. Both are held against the metrics store itself.
PCLONE="$TMP/plan-clone"; mkdir -p "$PCLONE"; git -C "$PCLONE" init -q
export PRIEST_METRICS_LOG="$TMP/plan-metrics.jsonl"
plan_dispatch() { # <plan> <label>
  local id
  id="$("$DISPATCH" --open "plan $2: $1" --repo "$PCLONE" --quiet)"
  "$DISPATCH" --record "$id" --repo "$PCLONE" --stages "$1" --stages-basis human --quiet >/dev/null
  printf '%s' "$id"
}
PB="$TMP/plan-bundle.json"; printf '{}\n' > "$PB"
marks() { jq -r '"\(.step):\(.edge)"' "$PRIEST_METRICS_LOG" 2>/dev/null | tr '\n' ' '; }

rm -f "$PRIEST_METRICS_LOG"
PR_OFF="$(plan_dispatch lurker=on,ripper=off,gleaner=on a)"
out="$("$DISPATCH" --stage-done "$PR_OFF" --repo "$PCLONE" --stage lurker=ok:"$PB" --to next 2>&1)"
[ "$(marks)" = "lurker:end crusher:start " ] \
  && ok "ripper off: --to next hands lurker to crusher and opens no ripper mark" \
  || bad "ripper off: --to next wrote [$(marks)], want [lurker:end crusher:start ]"
case "$out" in *"next:"*) bad "ripper off: --to next printed a next artifact for the workflow: $out" ;;
               *) ok "and prints no next artifact, since the workflow carries none" ;; esac

rm -f "$PRIEST_METRICS_LOG"
PR_ON="$(plan_dispatch lurker=on,ripper=on,gleaner=on b)"
out="$("$DISPATCH" --stage-done "$PR_ON" --repo "$PCLONE" --stage lurker=ok:"$PB" --to next 2>&1)"
[ "$(marks)" = "lurker:end ripper:start " ] \
  && ok "ripper on: --to next hands lurker to ripper" \
  || bad "ripper on: --to next wrote [$(marks)], want [lurker:end ripper:start ]"
case "$out" in *"next: "*/decomposition.json*) ok "and prints ripper's artifact unasked" ;;
               *) bad "ripper on: --to next did not print the decomposition path: $out" ;; esac

rm -f "$PRIEST_METRICS_LOG"
PR_X="$(plan_dispatch lurker=on,ripper=off,gleaner=on c)"
if err="$("$DISPATCH" --stage-done "$PR_X" --repo "$PCLONE" --stage lurker=ok:"$PB" --to ripper 2>&1 >/dev/null)"; then
  bad "an explicit --to ripper with ripper off was accepted"
else
  case "$err" in *"turned ripper off"*) ok "an explicit --to ripper with ripper off is refused" ;;
                 *) bad "--to ripper with ripper off refused for another reason: $err" ;; esac
fi
[ ! -s "$PRIEST_METRICS_LOG" ] && ok "and the refusal writes no mark" || bad "the refused --to wrote marks: $(marks)"
[ "$(jq -r '.stages.lurker.status // "none"' "$PCLONE/.priest/dispatch/$PR_X/dispatch.json")" = none ] \
  && ok "and records no stage" || bad "the refused --to still recorded the stage"

# Gleaner off: gleaner-start's off branch is the one command that closes
# crusher->done, so it must write the handover — once.
rm -f "$PRIEST_METRICS_LOG"
PG_OFF="$(plan_dispatch lurker=on,ripper=on,gleaner=off d)"
PS="$TMP/plan-state.json"; printf '{"phase":"done"}\n' > "$PS"
"$DISPATCH" --stage-done "$PG_OFF" --repo "$PCLONE" --stage gleaner=ok:"$PB" --to done --to-artifact "$PS" >/dev/null 2>&1
nh="$(jq -r 'select(.edge == "handover") | .edge' "$PRIEST_METRICS_LOG" 2>/dev/null | wc -l | tr -d ' ')"
[ "$nh" = 1 ] && ok "gleaner off: the dispatch still writes exactly one handover mark" \
              || bad "gleaner off: $nh handover marks written, want 1 ([$(marks)])"
[ "$(marks)" = "crusher:end task:handover " ] && ok "and closes crusher without opening a step" \
                                              || bad "gleaner off wrote [$(marks)]"
rm -f "$PRIEST_METRICS_LOG"
PL_OFF="$(plan_dispatch lurker=off,ripper=on,gleaner=on e)"
"$DISPATCH" --stage-done "$PL_OFF" --repo "$PCLONE" --stage lurker=ok:"$PB" --to next >/dev/null 2>&1 \
  && bad "--to next from a stage the plan turned off was accepted" \
  || ok "--to next from a stage the plan turned off is refused"
[ ! -s "$PRIEST_METRICS_LOG" ] && ok "and writes no handover for a run still starting" || bad "it wrote [$(marks)]"
unset PRIEST_METRICS_LOG


# --- seeded is derived from the bundle's findings (R52) ----------------------
# A run is seeded when any finding comes from a non-internal source kind. Only
# main-repo history and repo docs → unseeded; one external finding → seeded,
# with that finding named as the basis. Every doubt resolves to seeded.
SD_INT="$TMP/seed-internal.json"
printf '%s\n' '{"profile":"local","sources":[{"id":"h","kind":"git"},{"id":"d","kind":"file"}],
  "findings":[{"id":"f1","source_id":"h","claim":"c","provenance":"x"},{"id":"f2","source_id":"d","claim":"c","provenance":"y"}]}' > "$SD_INT"
SD_EXT="$TMP/seed-external.json"
printf '%s\n' '{"profile":"p","sources":[{"id":"h","kind":"git"},{"id":"s","kind":"slack"}],
  "findings":[{"id":"f1","source_id":"h","claim":"c","provenance":"x"},{"id":"f2","source_id":"s","claim":"c","provenance":"y","confidence":"inferred"}]}' > "$SD_EXT"
SD_ORPH="$TMP/seed-orphan.json"
printf '%s\n' '{"profile":"p","sources":[{"id":"h","kind":"git"}],
  "findings":[{"id":"f9","source_id":"gone","claim":"c","provenance":"x"}]}' > "$SD_ORPH"
SD_BAD="$TMP/seed-bad.json"; printf 'not json\n' > "$SD_BAD"
seeded_of() { jq -c '.stages.lurker.seeded' "$(rec_of "$1")" 2>/dev/null; }
seeded_line() { "$DISPATCH" --show "$1" --repo "$CLONE" 2>/dev/null | grep '^seeded '; }

SD="$(open_one "seeded internal-only")"
"$DISPATCH" --record "$SD" --repo "$CLONE" --stage "lurker=ok:$SD_INT" >/dev/null 2>&1
[ "$(seeded_of "$SD")" = '{"value":false,"basis":[]}' ] \
  && ok "a bundle of only git and file findings records unseeded" \
  || bad "internal-only bundle recorded: $(seeded_of "$SD")"
case "$(seeded_line "$SD")" in *"no — every finding is from an internal source"*) ok "--show says unseeded, and why" ;;
  *) bad "--show seeded line for internal-only: $(seeded_line "$SD")" ;; esac

"$DISPATCH" --record "$SD" --repo "$CLONE" --stage "lurker=ok:$SD_EXT" >/dev/null 2>&1
[ "$(seeded_of "$SD")" = '{"value":true,"basis":[{"finding":"f2","source_id":"s","kind":"slack"}]}' ] \
  && ok "an external-source finding records seeded, naming that finding as the basis — confidence ignored" \
  || bad "external bundle recorded: $(seeded_of "$SD")"
case "$(seeded_line "$SD")" in *"yes — f2 (s: slack)"*) ok "--show names the finding that seeded it" ;;
  *) bad "--show seeded line for external: $(seeded_line "$SD")" ;; esac

"$DISPATCH" --record "$SD" --repo "$CLONE" --stage "lurker=ok:$SD_INT" >/dev/null 2>&1
[ "$(jq -r '.value' <<<"$(seeded_of "$SD")")" = false ] \
  && ok "a re-record re-derives the flag from the new bundle" \
  || bad "re-record kept a stale flag: $(seeded_of "$SD")"

"$DISPATCH" --record "$SD" --repo "$CLONE" --stage "lurker=failed" >/dev/null 2>&1
[ "$(seeded_of "$SD")" = null ] && ok "a non-ok lurker record writes seeded null — no bundle handed" \
  || bad "non-ok lurker recorded: $(seeded_of "$SD")"
case "$(seeded_line "$SD")" in *"no — no bundle was handed over"*) ok "--show renders a non-ok lurker as no bundle" ;;
  *) bad "--show seeded line for non-ok: $(seeded_line "$SD")" ;; esac

SD2="$(open_one "seeded orphan finding")"
"$DISPATCH" --record "$SD2" --repo "$CLONE" --stage "lurker=ok:$SD_ORPH" >/dev/null 2>&1
[ "$(seeded_of "$SD2")" = '{"value":true,"basis":[{"finding":"f9","source_id":"gone","kind":"unresolved"}]}' ] \
  && ok "a finding naming no source fails closed to seeded (unresolved)" \
  || bad "orphan finding recorded: $(seeded_of "$SD2")"

SD3="$(open_one "seeded unreadable bundle")"
"$DISPATCH" --record "$SD3" --repo "$CLONE" --stage "lurker=ok:$SD_BAD" >/dev/null 2>&1
[ "$(jq -r '.value, .basis[0].kind' <<<"$(seeded_of "$SD3")" | tr '\n' ' ')" = "true unreadable " ] \
  && ok "an unreadable bundle fails closed to seeded (unreadable)" \
  || bad "unreadable bundle recorded: $(seeded_of "$SD3")"

printf '{"any":"content"}\n' > "$TMP/seed-notbundle.json"
SD5="$(open_one "seeded not a bundle")"
"$DISPATCH" --record "$SD5" --repo "$CLONE" --stage "lurker=ok:$TMP/seed-notbundle.json" >/dev/null 2>&1
[ "$(jq -r '.value, .basis[0].kind' <<<"$(seeded_of "$SD5")" | tr '\n' ' ')" = "true unreadable " ] \
  && ok "valid JSON that is not a context bundle fails closed to seeded" \
  || bad "non-bundle JSON recorded: $(seeded_of "$SD5")"
printf '%s\n' '{"sources":[{"id":"a","kind":"slack"},{"id":"a","kind":"git"}],"findings":[{"id":"f1","source_id":"a"}]}' > "$TMP/seed-dup.json"
SD6="$(open_one "seeded duplicate source id")"
"$DISPATCH" --record "$SD6" --repo "$CLONE" --stage "lurker=ok:$TMP/seed-dup.json" >/dev/null 2>&1
[ "$(jq -r '.value, .basis[0].kind' <<<"$(seeded_of "$SD6")" | tr '\n' ' ')" = "true slack " ] \
  && ok "a source id shared by an external and an internal source reads as external" \
  || bad "duplicate source id recorded: $(seeded_of "$SD6")"

printf '%s\n' '{"sources":[{"id":"a","kind":null}],"findings":[{"id":"f1","source_id":"a"}]}' > "$TMP/seed-nokind.json"
SD7="$(open_one "seeded source without kind")"
"$DISPATCH" --record "$SD7" --repo "$CLONE" --stage "lurker=ok:$TMP/seed-nokind.json" >/dev/null 2>&1
[ "$(jq -r '.value, .basis[0].kind' <<<"$(seeded_of "$SD7")" | tr '\n' ' ')" = "true unknown " ] \
  && ok "a source with no kind reads as external" \
  || bad "kind-less source recorded: $(seeded_of "$SD7")"

printf '%s\n' '{"sources":[{"id":"a","kind":["git"]}],"findings":[{"id":"f1","source_id":"a"}]}' > "$TMP/seed-arraykind.json"
SD8="$(open_one "seeded array kind")"
"$DISPATCH" --record "$SD8" --repo "$CLONE" --stage "lurker=ok:$TMP/seed-arraykind.json" >/dev/null 2>&1
[ "$(jq -r '.value, .basis[0].kind' <<<"$(seeded_of "$SD8")" | tr '\n' ' ')" = "true unknown " ] \
  && ok "a non-string kind such as [\"git\"] reads as unknown, so seeded" \
  || bad "array-kind source recorded: $(seeded_of "$SD8")"

printf '%s\n' '{"sources":[{"id":"a","kind":"internal"}],"findings":[{"id":"f1","source_id":"a"}]}' > "$TMP/seed-literal-internal.json"
SD9="$(open_one "seeded kind literally internal")"
"$DISPATCH" --record "$SD9" --repo "$CLONE" --stage "lurker=ok:$TMP/seed-literal-internal.json" >/dev/null 2>&1
[ "$(seeded_of "$SD9")" = '{"value":true,"basis":[{"finding":"f1","source_id":"a","kind":"internal"}]}' ] \
  && ok "a source whose kind is literally \"internal\" still counts as seeded — no in-band sentinel" \
  || bad "literal-internal kind recorded: $(seeded_of "$SD9")"

cat "$SD_INT" "$SD_INT" > "$TMP/seed-two-docs.json"
SD10="$(open_one "seeded two documents")"
"$DISPATCH" --record "$SD10" --repo "$CLONE" --stage "lurker=ok:$TMP/seed-two-docs.json" >/dev/null 2>&1
[ "$(jq -r '.value, .basis[0].kind' <<<"$(seeded_of "$SD10")" | tr '\n' ' ')" = "true unreadable " ] \
  && ok "a lurker file of two concatenated JSON documents fails closed to seeded" \
  || bad "two-document bundle recorded: $(seeded_of "$SD10")"

# A record write that fails must fail the command — never print `recorded:`.
# The shim fails only the stage-update jq; every other jq call is the real one.
mkdir -p "$TMP/failjq"; REALJQ="$(command -v jq)"
printf '#!/bin/bash\ncase "$*" in *".stages = "*) exit 1 ;; esac\nexec "%s" "$@"\n' "$REALJQ" > "$TMP/failjq/jq"
chmod +x "$TMP/failjq/jq"
SD11="$(open_one "record write fails")"
out="$(PATH="$TMP/failjq:$PATH" "$DISPATCH" --record "$SD11" --repo "$CLONE" --stage "lurker=ok:$SD_INT" 2>/dev/null)"; rc=$?
[ "$rc" -ne 0 ] && ! grep -q '^recorded:' <<<"$out" \
  && ok "--record exits non-zero and prints no recorded: line when the record write fails" \
  || bad "failed record write: rc=$rc out=$out"

SD4="$(open_one "seeded older record")"
"$DISPATCH" --record "$SD4" --repo "$CLONE" --stage "lurker=ok:$SD_INT" >/dev/null 2>&1
jq 'del(.stages.lurker.seeded)' "$(rec_of "$SD4")" > "$TMP/old.json" && mv "$TMP/old.json" "$(rec_of "$SD4")"
case "$(seeded_line "$SD4")" in *"yes — recorded before the flag existed"*) ok "an older record with a bundle and no flag reads as seeded" ;;
  *) bad "--show seeded line for an older record: $(seeded_line "$SD4")" ;; esac
case "$("$DISPATCH" --show "$(open_one "seeded none")" --repo "$CLONE" 2>/dev/null | grep '^seeded ')" in
  *"no — no bundle was handed over"*) ok "a dispatch with no lurker stage reads unseeded" ;;
  *) bad "no-lurker dispatch did not read unseeded" ;; esac

# --- --acceptance-file: the Acceptance source a split child is handed -------
# The file must hold the child's acceptance[] exactly as the decomposition has it,
# and the path printed must be absolute: the run reads it from another worktree.
AF="$(open_one "acceptance file writer")"
AFDEC="$(dirname "$(rec_of "$AF")")/decomposition.json"
jq '.tasks[1].acceptance = ["b holds", "  spaced   `x` | y  "]' "$EDGED" > "$AFDEC"
out="$(cd "$TMP" && "$DISPATCH" --acceptance-file "$AF" --child t2 --repo clone 2>/dev/null)"; rc=$?
case "$out" in /*) ok "--acceptance-file prints an absolute path" ;; *) bad "--acceptance-file path not absolute: rc=$rc out=$out" ;; esac
[ "$out" = "$(cd -P "$(dirname "$AFDEC")" && pwd)/acceptance-t2.json" ] \
  && ok "…at the fixed name beside the dispatch record" || bad "--acceptance-file wrote to $out"
[ -f "$out" ] && [ "$(jq -c .acceptance "$out")" = "$(jq -c '.tasks[1].acceptance' "$AFDEC")" ] \
  && ok "…and its acceptance[] is the child's, verbatim" || bad "acceptance file content differs: $(cat "$out" 2>&1)"
"$DISPATCH" --acceptance-file "$AF" --child t9 --repo "$CLONE" >/dev/null 2>&1 \
  && bad "--acceptance-file wrote a file for a child the split does not hold" \
  || ok "--acceptance-file refuses a child the decomposition does not hold"
[ ! -e "$(dirname "$AFDEC")/acceptance-t9.json" ] && ok "…and writes nothing for it" || bad "a refused child left a file"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
