#!/usr/bin/env bash
# dispatch.test.sh — a recorded order is checked against the graph and the artifact.
#
# `--order` is the execution order a HUMAN chose at ripper's split gate. It was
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
#      third independent reader of `depends_on`, and `tests/ripper.test.sh` exists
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
# back to ripper, so the missing case is asserted for each stage too.
for st in lurker gleaner; do
  G="$(open_one "stage-generic present $st")"
  "$DISPATCH" --record "$G" --repo "$CLONE" --stage "$st=ok:$PRESENT" >/dev/null 2>&1
  if [ "$?" -eq 0 ]; then ok "$st=ok naming a present artifact still records"
  else bad "$st=ok naming a present artifact was refused"; fi
  "$DISPATCH" --record "$G" --repo "$CLONE" --stage "$st=ok:/nonexistent.json" >/dev/null 2>&1
  if [ "$?" -ne 0 ]; then ok "$st=ok naming a missing artifact is refused too"
  else bad "$st=ok naming a missing artifact recorded — the rule was scoped to ripper"; fi
done

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
