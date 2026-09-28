#!/usr/bin/env bash
# report.test.sh — the issue detector, the report artifact, and what the sender
# does with it.
#
# WHAT THIS SUITE IS ACTUALLY GUARDING. Four defects were found while building
# this, every one of them silent, and each has a case below. A suite that only
# asserted "the happy path produces rows" would have passed all four:
#
#  1. A FAN-OUT. `match(re; "g")` emits one output per match and binding it with
#     `as $m` re-ran the whole row expression — 9 followups became 29 rows, every
#     one with `ordinal: 0`. Guarded by the extracted-vs-seen arithmetic, which is
#     asserted here AND checked by `priest-report --validate` on every write.
#  2. A TRUNCATION. 4 of 407 followups are bare strings; `$v.note` on a string is a
#     hard jq error, and jq's response is to emit what it already produced and
#     abort. Behind `2>/dev/null` that silently drops every later row while the
#     funnel still closes.
#  3. A NON-ARRAY CONTAINER. 1 of 60 corpus runs writes
#     `gates.code_review.rounds: 6` — a count where the schema says array. `// []`
#     guards null and false and nothing else, so a number reaches `[]`-iteration
#     and dies.
#  4. A MISPLACED PAREN. `map(select(X) == "fail")` filters on a truthy string and
#     compares the result, so every check counted as failed.
#
# Per PROCESS-RULES: a test a mutation does not fail is not a test. Each assertion
# below was confirmed to go red with its guard removed.
#
# Usage: bash tests/report.test.sh

set -uo pipefail
export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"
# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
ADAPTER="$REPO/lib"
pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
report() { bash "$REPO/bin/priest-report" "$@"; }

# jq is the whole implementation; a suite that skipped silently without it would
# report "all passed" on a machine that cannot run any of this.
command -v jq >/dev/null 2>&1 || { printf 'FAIL jq is required for this suite\n'; exit 1; }

# --- the module contract ---------------------------------------------------
# Referenced at top level, not wrapped in a def: jq resolves a name only at a call
# site, so `def _x: a, b; empty` compiles clean against a module missing both.
if jq -n -L "$ADAPTER" 'include "findings";
      [ findings, findings_sources, findings_evaluable, findings_extracted ] | empty' >/dev/null 2>&1; then
  ok "findings.jq loads and exports all four defs the callers name"
else
  bad "findings.jq does not load, or is missing an export"
fi

if jq -n -L "$ADAPTER" 'include "observations"; [ observations_ided, observations, flags_raised ] | empty' >/dev/null 2>&1; then
  ok "observations.jq still loads, with observations_ided added"
else
  bad "observations.jq does not load"
fi

# THE PROSE LIST MUST BE THE IDED LIST. Two hand-kept copies is the drift the
# module was extracted to prevent: priest-analyze renders the prose and
# priest-send counts the flags, so a divergence would make the false-quiet reading
# false. Asserted over a state that fires several clauses, not over an empty one —
# `[] == []` is the vacuous pass this repo has been bitten by.
cat > "$TMP/fires.json" <<'JSON'
{ "branch": "feat/fires", "title": "fires several clauses",
  "gates": { "code_review": { "rounds": [ {"n":1,"reopened":1}, {"n":2,"reopened":3} ],
                              "deferred": [ {"note":"a"}, {"note":"b"}, {"note":"c"} ] },
             "gate_b": { "passes": [ {"n":1,"reopened":1,"self_inflicted":true},
                                     {"n":2,"reopened":1,"self_inflicted":true} ] } },
  "estimate": { "duration_min": 10, "tokens_output": 1000 },
  "actuals": { "duration_min": 90, "tokens_breakdown": { "output": 9000 } } }
JSON
n_ided="$(jq -L "$ADAPTER" 'include "observations"; observations_ided | length' "$TMP/fires.json" 2>/dev/null)"
if [ "${n_ided:-0}" -ge 3 ] 2>/dev/null; then
  ok "the ided-clause fixture actually fires clauses (n=$n_ided) — not a vacuous comparison"
else
  bad "the ided-clause fixture fires only ${n_ided:-0} clauses; the equality below would pass vacuously"
fi
if jq -e -L "$ADAPTER" 'include "observations"; observations == [ observations_ided[] | .text ]' \
     "$TMP/fires.json" >/dev/null 2>&1; then
  ok "observations is derived from observations_ided — the prose and the ids cannot drift"
else
  bad "observations and observations_ided disagree"
fi
ids="$(jq -r -L "$ADAPTER" 'include "observations"; [ observations_ided[] | .id ] | join(",")' "$TMP/fires.json" 2>/dev/null)"
case "$ids" in
  *cr-long-loop*|*gb-self-inflicted-fixes*) ok "clause ids are stable strings ($ids)" ;;
  *) bad "clause ids missing or unrecognised: $ids" ;;
esac
if jq -e -L "$ADAPTER" 'include "observations"; [ observations_ided[] | .id ] | (length == (unique | length))' \
     "$TMP/fires.json" >/dev/null 2>&1; then
  ok "clause ids are unique — a label cannot land on two clauses"
else
  bad "duplicate clause ids"
fi

# --- defect 1: the fan-out ------------------------------------------------
# A note quoting several paths must produce ONE row. This is the case that was
# broken, and the arithmetic below is what makes it visible from outside.
cat > "$TMP/multipath.json" <<'JSON'
{ "branch": "fix/multipath",
  "followups": [
    { "source": "code-review-round-3",
      "note": "bin/priest-send:167 and bin/priest-analyze:17 and lib/priest-lib.sh:21 all repeat it",
      "at": "2026-08-01T00:00:00Z" } ] }
JSON
n="$(jq -L "$ADAPTER" 'include "findings"; findings | length' "$TMP/multipath.json" 2>/dev/null)"
if [ "$n" = "1" ]; then
  ok "a note quoting three paths yields one row, not three (fan-out guard)"
else
  bad "expected 1 row from a three-path note, got ${n:-none} — anchor_of is fanning out"
fi
a="$(jq -r -L "$ADAPTER" 'include "findings"; findings[0].anchor' "$TMP/multipath.json" 2>/dev/null)"
[ "$a" = "bin/priest-send:167" ] \
  && ok "the anchor is the first path with its line, not a concatenation" \
  || bad "unexpected anchor: $a"

# The invariant itself, over every source, on the real frozen corpus. This is the
# assertion that would have caught the fan-out on 60 runs at once.
CORPUS="$(bash "$REPO/bin/priest-config" get corpus 2>/dev/null || true)"
[ -n "$CORPUS" ] && [ -d "$CORPUS/state" ] || CORPUS="$HOME/.claude/priest/corpus"
if [ -d "$CORPUS/state" ]; then
  viol=0; seen_runs=0
  for f in "$CORPUS"/state/*.STATE.json; do
    [ -f "$f" ] || continue
    seen_runs=$((seen_runs + 1))
    # stderr NOT discarded: a jq abort here must fail the test rather than read as
    # an empty result. That is defect 2 dressed as a passing suite.
    out="$(jq -r -L "$ADAPTER" 'include "findings";
             [ findings_sources | to_entries[] | select(.value.extracted > .value.seen) ] | length' "$f" 2>&1)"
    [ "$out" = "0" ] || { viol=$((viol + 1)); [ "$viol" -le 2 ] && printf '     %s: %s\n' "$(basename "$f")" "$out"; }
  done
  if [ "$seen_runs" -gt 0 ] && [ "$viol" -eq 0 ]; then
    ok "extracted <= seen on every source of all $seen_runs corpus runs, with stderr visible"
  elif [ "$seen_runs" -eq 0 ]; then
    printf 'skip no corpus states under %s/state\n' "$CORPUS"
  else
    bad "$viol of $seen_runs corpus runs violate extracted <= seen or abort extraction"
  fi
else
  printf 'skip no corpus at %s\n' "$CORPUS"
fi

# --- defect 2: a bare string element --------------------------------------
cat > "$TMP/barestring.json" <<'JSON'
{ "branch": "fix/barestring",
  "followups": [
    "a followup written as a bare string, which 4 of 407 corpus elements are",
    { "source": "gate-b", "note": "and an object one after it", "at": null } ] }
JSON
n="$(jq -L "$ADAPTER" 'include "findings"; findings | length' "$TMP/barestring.json" 2>&1)"
if [ "$n" = "2" ]; then
  ok "a bare-string followup is extracted, and does not truncate the element after it"
else
  bad "expected 2 rows across a string and an object element, got: $n"
fi
t="$(jq -r -L "$ADAPTER" 'include "findings"; findings[0].text' "$TMP/barestring.json" 2>/dev/null)"
case "$t" in "a followup written as a bare string"*) ok "the string element carries its own text" ;;
             *) bad "string element text lost: $t" ;; esac

# --- defect 3: a non-array container --------------------------------------
# The corpus shape: a COUNT where the schema says array. Extraction must survive
# it and report the family as empty, not abort.
cat > "$TMP/numarray.json" <<'JSON'
{ "branch": "fix/numarray",
  "gates": { "code_review": { "rounds": 6, "deferred": [ {"note":"still readable"} ] } },
  "followups": [ {"source":"plan","note":"and this too","at":null} ] }
JSON
out="$(jq -L "$ADAPTER" 'include "findings"; findings | length' "$TMP/numarray.json" 2>&1)"
if [ "$out" = "2" ]; then
  ok "a numeric container does not abort extraction — the readable sources still produce rows"
else
  bad "rounds:6 broke extraction; expected 2 rows, got: $out"
fi
# And the same shape through observations, which is where it was first reachable.
out="$(jq -L "$ADAPTER" 'include "observations"; flags_raised' "$TMP/numarray.json" 2>&1)"
case "$out" in
  ''|*error*) bad "flags_raised still dies on a numeric rounds container: $out" ;;
  *)          ok "flags_raised survives a numeric rounds container (got $out)" ;;
esac

# --- defect 4: resolved:"" is not resolved --------------------------------
# jq's only falsy values are false and null, so `if .resolved then` marks an empty
# string RESOLVED. The disposition must come from a length test.
cat > "$TMP/resolved.json" <<'JSON'
{ "branch": "fix/resolved",
  "gates": { "code_review": { "deferred": [
    { "note": "empty resolved must stay deferred", "resolved": "" },
    { "note": "whitespace resolved must stay deferred", "resolved": "   " },
    { "note": "a real one", "resolved": "fixed at round 2" } ] } } }
JSON
d="$(jq -r -L "$ADAPTER" 'include "findings"; [ findings[] | .disposition ] | join(",")' "$TMP/resolved.json" 2>/dev/null)"
if [ "$d" = "deferred,deferred,resolved" ]; then
  ok "resolved is decided by a length test, so \"\" and \"   \" stay deferred"
else
  bad "expected deferred,deferred,resolved — got: $d"
fi
# The same trap on the text side: `.note // .finding` does not fall through on "".
cat > "$TMP/emptynote.json" <<'JSON'
{ "branch": "fix/emptynote",
  "gates": { "code_review": { "deferred": [ { "note": "", "finding": "the real text lives here" } ] } } }
JSON
t="$(jq -r -L "$ADAPTER" 'include "findings"; findings[0].text // "LOST"' "$TMP/emptynote.json" 2>/dev/null)"
[ "$t" = "the real text lives here" ] \
  && ok 'an empty note falls through to finding (// would not)' \
  || bad "text fallback failed: $t"

# --- markers are closed axes ----------------------------------------------
cat > "$TMP/kinds.json" <<'JSON'
{ "branch": "fix/kinds",
  "assumptions": [
    { "kind": "dispatcher-judgment-call-1", "note": "one" },
    { "kind": "dispatcher-judgment-call-2", "note": "two" },
    { "kind": "risk-accepted", "note": "three" } ] }
JSON
k="$(jq -r -L "$ADAPTER" 'include "findings"; [ findings[] | .kind ] | unique | join(",")' "$TMP/kinds.json" 2>/dev/null)"
if [ "$k" = "assumption" ]; then
  ok "kind stays closed — per-instance producer strings do not enter it"
else
  bad "kind admitted an open vocabulary: $k"
fi
sk="$(jq -r -L "$ADAPTER" 'include "findings"; [ findings[] | .subkind ] | join(",")' "$TMP/kinds.json" 2>/dev/null)"
[ "$sk" = "dispatcher-judgment-call-1,dispatcher-judgment-call-2,risk-accepted" ] \
  && ok "the producer string is preserved verbatim in subkind" \
  || bad "subkind lost the producer string: $sk"
dsp="$(jq -r -L "$ADAPTER" 'include "findings"; [ findings[] | .dispatcher ] | join(",")' "$TMP/kinds.json" 2>/dev/null)"
[ "$dsp" = "true,true,false" ] \
  && ok "the dispatcher marker is its own boolean, not a value inside label" \
  || bad "dispatcher marker wrong: $dsp"

# A Gate-B pass with no self_inflicted field is UNMEASURED, not a no. Reading it
# as a no is how a blind detector produced a confident zero.
cat > "$TMP/gbsi.json" <<'JSON'
{ "branch": "fix/gbsi",
  "gates": { "gate_b": { "passes": [
    { "n": 1, "reopened": 2, "verdict": "carries no self_inflicted at all" },
    { "n": 2, "reopened": 1, "self_inflicted": false, "verdict": "explicitly not" },
    { "n": 3, "reopened": 1, "self_inflicted": true, "verdict": "explicitly yes" } ] } } }
JSON
n="$(jq -L "$ADAPTER" 'include "findings"; findings | length' "$TMP/gbsi.json" 2>/dev/null)"
s_seen="$(jq -r -L "$ADAPTER" 'include "findings"; findings_sources["gate-b"] | "\(.extracted)/\(.seen)"' "$TMP/gbsi.json" 2>/dev/null)"
if [ "$n" = "1" ] && [ "$s_seen" = "1/3" ]; then
  ok "only the pass that carries self_inflicted:true becomes a row, and 1/3 is published"
else
  bad "gate-b extraction wrong: $n row(s), sources $s_seen"
fi

# --- the artifact ---------------------------------------------------------
cat > "$TMP/full.json" <<'JSON'
{ "branch": "feat/full", "title": "a run with issues",
  "followups": [ { "source": "code-review-round-8", "note": "bin/x.sh:4 is stale", "at": "2026-08-01T00:00:00Z" } ],
  "assumptions": [ { "kind": "dispatcher-plan-approval", "note": "approved the plan in your absence" } ],
  "checks": [ { "name": "tsc", "result": "fail", "gate": "self-verify", "evidence": "2 errors", "category": "build" },
              { "name": "lint", "result": "pass" } ],
  "history": [ { "phase": "gate-a", "result": "fail", "summary": "one weakly-satisfied AC", "at": null },
               { "phase": "implement", "result": "committed", "summary": "not a finding", "at": null } ],
  "gates": { "code_review": { "rounds": [ {"n":1,"reopened":1} ], "deferred": [ {"note":"deferred one","label":"required"} ] },
             "gate_b": { "passes": [ {"n":1,"reopened":1,"self_inflicted":true,"verdict":"self-inflicted"} ] } } }
JSON
if report --state "$TMP/full.json" --out "$TMP/full.report.json" >"$TMP/emit.log" 2>&1; then
  ok "priest-report emits and self-validates an artifact"
else
  bad "priest-report failed: $(cat "$TMP/emit.log")"
fi
grep -q "report is valid" "$TMP/emit.log" \
  && ok "--out validates on the way out" \
  || bad "--out did not validate: $(cat "$TMP/emit.log")"

got="$(jq -r '[ .issues[] | .origin ] | sort | unique | join(",")' "$TMP/full.report.json" 2>/dev/null)"
[ "$got" = "assumption,check,code-review,followup,gate-b,history" ] \
  && ok "all six state-derived origins are represented ($got)" \
  || bad "origins wrong: $got"

# The summary must be derived, never independently maintained.
if jq -e '.summary.total == (.issues | length)' "$TMP/full.report.json" >/dev/null 2>&1 \
   && jq -e '([ .summary.by_origin[] ] | add) == (.issues | length)' "$TMP/full.report.json" >/dev/null 2>&1; then
  ok "summary totals equal the list they summarise"
else
  bad "summary disagrees with issues"
fi

# The published readability rate for the one open-vocabulary source.
if jq -e '[ .gaps[] | select(test("history")) ] | length == 1' "$TMP/full.report.json" >/dev/null 2>&1; then
  ok "history publishes its readability as a derived gap line (R39)"
else
  bad "no history gap line: $(jq -c '.gaps' "$TMP/full.report.json")"
fi
if jq -e '.detector.sources.history | .seen == 2 and .extracted == 1' "$TMP/full.report.json" >/dev/null 2>&1; then
  ok "the history denominator counts every entry, not only the matched ones"
else
  bad "history denominators wrong: $(jq -c '.detector.sources.history' "$TMP/full.report.json")"
fi

# --- the validator earns its keep ----------------------------------------
# Each case FABRICATES the defect and requires exit 2. A validator nobody proved
# rejects anything is a comment with an exit code.
mutate() { jq "$1" "$TMP/full.report.json" > "$TMP/mut.json"; report --validate "$TMP/mut.json" >"$TMP/mut.log" 2>&1; }

mutate '.detector.sources.followup.extracted = 99'
[ $? -eq 2 ] && grep -q "fanning out" "$TMP/mut.log" \
  && ok "validator refuses extracted > seen" \
  || bad "validator accepted extracted > seen"

mutate '.issues[0].origin = "made-up"'
[ $? -eq 2 ] && ok "validator refuses an out-of-vocabulary origin" || bad "validator accepted a bad origin"

mutate '.issues[0].kind = "vibes"'
[ $? -eq 2 ] && ok "validator refuses an out-of-vocabulary kind" || bad "validator accepted a bad kind"

mutate '.issues[0].disposition = "probably-fine"'
[ $? -eq 2 ] && ok "validator refuses an out-of-vocabulary disposition" || bad "validator accepted a bad disposition"

mutate '.issues[1].key = .issues[0].key'
[ $? -eq 2 ] && grep -q "duplicate" "$TMP/mut.log" \
  && ok "validator refuses duplicate issue keys" \
  || bad "validator accepted duplicate keys"

mutate '.issues[0].text = ""'
[ $? -eq 2 ] && ok "validator refuses a row with no text" || bad "validator accepted an empty row"

mutate '.issues = [] | .gaps = [] | .detector.evaluable = true'
[ $? -eq 2 ] && grep -q "learned nothing" "$TMP/mut.log" \
  && ok "validator refuses no-issues-and-no-gaps with an evaluable detector (completeness trap)" \
  || bad "validator accepted a report claiming a complete read that learned nothing"

# ...and the exemption: nothing to read is a legitimate empty report.
#
# THE SOURCES MUST BE ZEROED TOO, and getting that wrong first is worth recording:
# the mutation originally left `detector.sources` claiming extractions while
# emptying `issues`, and the validator refused it on the row-count check rather
# than the completeness trap. That refusal was CORRECT — an artifact claiming 12
# extractions and shipping 0 rows is inconsistent whatever `evaluable` says — so
# the fixture was wrong, not the guard. A real inevaluable run has both empty,
# which is what bin/priest-report produces and what the case below asserts.
mutate '.issues = [] | .gaps = [] | .detector.evaluable = false
        | .detector.sources |= with_entries(.value = {seen: 0, extracted: 0})'
[ $? -eq 0 ] && ok "an inevaluable detector may report empty — not measured is not a defect" \
             || bad "the evaluable:false exemption is not honoured: $(cat "$TMP/mut.log")"

mutate '.schema = 2'
[ $? -eq 2 ] && ok "validator pins the schema version" || bad "validator accepted schema 2"

# --- not measured is not zero -------------------------------------------
echo '{ "branch": "fix/nothing" }' > "$TMP/empty.json"
report --state "$TMP/empty.json" --out "$TMP/empty.report.json" >/dev/null 2>&1
if jq -e '.detector.evaluable == false and (.issues | length) == 0' "$TMP/empty.report.json" >/dev/null 2>&1; then
  ok "a run with no source arrays reports evaluable:false, not a clean run"
else
  bad "an inevaluable run is not marked as such: $(jq -c '.detector' "$TMP/empty.report.json")"
fi
if jq -e '[ .gaps[] | select(test("NOT MEASURED")) ] | length >= 1' "$TMP/empty.report.json" >/dev/null 2>&1; then
  ok "the artifact says so in words a reader will see, not only in a boolean"
else
  bad "no not-measured gap line on an inevaluable run"
fi
# The render must not print a bare zero either — that is the one formatting
# mistake that turns "nobody looked" into "nothing was wrong".
if report --state "$TMP/empty.json" 2>/dev/null | grep -q "HAD NO INPUTS"; then
  ok "the render says HAD NO INPUTS rather than reporting 0 issues"
else
  bad "the render presents an inevaluable run as clean"
fi

# ── the sender: retired ────────────────────────────────────────────────────
#
# This block asserted that issue rows survived the send boundary CORRECTLY — that
# `anonymize_payload` collected every array it shipped, that a repo path was
# pseudonymised rather than passed through, that `--identified` reached the issue
# rows and `--decisions-only` withheld them. It was the most load-bearing half of
# this suite, because the failure it guarded was silent: an array added to the
# payload and not added to that collection shipped identified paths while the
# payload still called itself anonymized.
#
# bin/priest-send is retired with the telemetry corpus, and nothing in this repo
# transmits anything now — tests/pipeline.test.sh asserts the set of files that
# can open a socket is EMPTY, and tests/no-silent-invocation.test.sh asserts the
# same over bin/, lib/, hooks/ and plugins/. There is no boundary left to cross,
# so there is nothing here to hold.
#
# What survives is everything above: the report is still produced, still
# validated against its schema, and still written outside git.

# A missing detector module must be a NAMED failure, never an empty feed. An
# absent module that silently produced `findings: []` is indistinguishable from a
# run whose detectors had nothing to read.
# There is no env override for the module directory — there never was; this case
# always printed `skip`, and the old sender's suite — which exercised the real absence
# path against a COPIED tree — is retired with that sender (the suite now at
# tests/send.test.sh is the metrics sender's, and never read findings.jq). So the guard's own
# message is asserted here instead, which is a claim this block can actually
# check, and nothing now exercises the absence path itself.
case "$(grep -c 'lib/findings.jq is missing' "$REPO/bin/priest-report")" in
  0) bad "priest-report has no named failure for an absent findings.jq" ;;
  *) ok "an absent findings.jq is a named failure, not an empty feed" ;;
esac

# --- the artifact is unconditional (R67) ----------------------------------
# Nothing in bin/ or lib/ reads the three stage keys — SKILL.md is their only
# reader — so R67 has no code path to exercise and lives in prose. Asserted in
# prose for the reason tests/one-prompt.test.sh gives for the same shape: the
# failure it catches is someone folding step 1 back under the `gleaner` key, a
# one-line edit that reads as harmless and takes the only durable record of what
# a run found with it. All four assertions below were confirmed to go red under
# mutation, one at a time, against a clean baseline.
SKILL="$REPO/skills/priest/SKILL.md"
# The protocol as ONE text: SKILL.md plus the references it sends the reader to.
# This file asserts what the protocol says, not which file says it — see
# tests/lib/priest-spec.sh.
. "$REPO/tests/lib/priest-spec.sh"
SKILL="$TMP/priest-spec.md"; priest_spec "$REPO" > "$SKILL"

grep -q 'Step 1 is unconditional (R67)' "$SKILL" \
  && ok "SKILL.md marks the report write unconditional at the step itself (R67)" \
  || bad "step 1 of priest-gleaner no longer states it is unconditional (R67)"

grep -q 'the `gleaner` key governs steps 2 and 3' "$SKILL" \
  && ok "SKILL.md scopes the gleaner key to the send half, not the write (R67)" \
  || bad "the gleaner key is no longer scoped away from the report write (R67)"

# `off` is the value the rule turns on. A reader who takes it as "skip the whole
# stage" loses the artifact, so the doc must say which of the two it means.
grep -q 'never as \*do not record\*' "$SKILL" \
  && ok "SKILL.md reads gleaner=off as do-not-send, never do-not-record (R67)" \
  || bad "gleaner=off no longer distinguishes not-sending from not-recording (R67)"

grep -q '\*\*R67\*\*' "$REPO/docs/RULES.md" \
  && ok "R67 is stated in RULES.md, which is the authority for it" \
  || bad "R67 is cited by SKILL.md but absent from RULES.md"

# --- `--out` may not write inside a run ---------------------------------------
# THE INVARIANT THIS RESTORES. `--out` took any path, so
# `priest-report --state <run>/STATE.json --out <run>/STATE.json` replaced that run's
# state with a report — the third invariant in CLAUDE.md, which exists because such a
# write breaks gates.code_review.reviewed_diff_sha, the single-commit rule and Gate B's
# verified_diff_sha boundary. It was invisible to the static sweep in
# tests/lifecycle-skills.test.sh, whose regex keys on the literal `STATE.json` target
# and on $STATE_FILE / $state_file: the write here goes through a local named `dest`.
# So the refusal is asserted behaviourally, here, where the flag lives.
RUNDIR="$TMP/clone/.priest/priest-crusher/feat-x"; mkdir -p "$RUNDIR"
cp "$TMP/full.json" "$RUNDIR/STATE.json"
BEFORE="$(cksum < "$RUNDIR/STATE.json")"
report --state "$RUNDIR/STATE.json" --out "$RUNDIR/STATE.json" >/dev/null 2>&1
[ "$(cksum < "$RUNDIR/STATE.json")" = "$BEFORE" ] \
  && ok "--out refuses a run's own STATE.json, and leaves it byte-identical" \
  || bad "--out overwrote a run's STATE.json from outside the run"
# Not just the state file: nothing under a run root is priest's to write.
report --state "$RUNDIR/STATE.json" --out "$RUNDIR/report.json" >/dev/null 2>&1
[ -f "$RUNDIR/report.json" ] \
  && bad "--out wrote an artifact inside the run directory" \
  || ok "--out refuses any destination inside a run directory"
# RELATIVE, from inside the clone. The run dirnames are path fragments, so a check
# that matches them raw needs a leading component to anchor against — the first
# version of this guard absolutised nothing and `--out .priest/priest-crusher/x/r.json`
# walked through it. This is the spelling an operator standing in the clone would
# actually type.
( cd "$TMP/clone" && report --state "$RUNDIR/STATE.json" \
    --out ".priest/priest-crusher/feat-x/relative.json" >/dev/null 2>&1 )
[ -f "$RUNDIR/relative.json" ] \
  && bad "--out accepted a RELATIVE path into the run directory" \
  || ok "--out refuses a relative destination inside a run directory"
# The control, without which the three above would pass on a command that refused
# every --out: a destination outside the run still writes and still validates.
report --state "$RUNDIR/STATE.json" --out "$TMP/outside.report.json" >/dev/null 2>&1 \
  && [ -s "$TMP/outside.report.json" ] \
  && ok "--out still writes a destination outside the run" \
  || bad "--out no longer writes a legitimate destination"

# --- --dispatch: one report across every child of a split -----------------------
# Three children, each a real run under its own worktree, so the per-child numbers
# the merge must reproduce are read from the same command run over each child
# alone — the expected totals are measured, not typed.
DC="$TMP/dclone"; mkdir -p "$DC"; git -C "$DC" init -q
DID="split-20260101T000000Z"; mkdir -p "$DC/.priest/dispatch/$DID"
for t in t1 t2 t3; do
  mkdir -p "$TMP/wt-$t/.priest/priest-crusher/feat/$t"
  jq --arg b "feat/$t" '.branch = $b' "$TMP/full.json" > "$TMP/wt-$t/.priest/priest-crusher/feat/$t/STATE.json"
done
write_dispatch() { # <children-json>
  jq -n --argjson c "$1" '{ title: "a split", children: $c, stages: { ripper: { order: ["t2","t1","t3"] } } }' \
    > "$DC/.priest/dispatch/$DID/dispatch.json"
}
child() { printf '{"run":"feat/%s","worktree":"%s"}' "$1" "$TMP/wt-$1"; }
write_dispatch "{\"t1\":$(child t1),\"t2\":$(child t2),\"t3\":$(child t3)}"
one="$(report --state "$TMP/wt-t1/.priest/priest-crusher/feat/t1/STATE.json" --json 2>/dev/null)"
per_rows="$(printf '%s' "$one" | jq '.issues | length')"
report --dispatch "$DID" --repo "$DC" --out "$TMP/three.json" >/dev/null 2>&1; rc=$?
if [ "$rc" -eq 0 ] && [ "$(jq '.dispatch.children | length' "$TMP/three.json")" = 3 ] \
   && [ "$(jq '.issues | length' "$TMP/three.json")" = "$((per_rows * 3))" ] \
   && [ "$(jq -r '[.issues[].child.task] | unique | join(",")' "$TMP/three.json")" = "t1,t2,t3" ]; then
  ok "three-child dispatch: one validated artifact carrying every child's rows"
else
  bad "three-child dispatch: rc=$rc, children=$(jq '.dispatch.children|length' "$TMP/three.json" 2>/dev/null), rows=$(jq '.issues|length' "$TMP/three.json" 2>/dev/null) want $((per_rows*3))"
fi
[ "$(jq -r '[.dispatch.children[].task] | join(",")' "$TMP/three.json")" = "t2,t1,t3" ] \
  && ok "three-child dispatch: children follow the recorded order, not key order" \
  || bad "three-child dispatch: children not in the recorded order"
[ "$(jq '[.issues[] | select(.child == null or .child.run == null)] | length' "$TMP/three.json")" = 0 ] \
  && [ "$(jq '[.issues[].key] | unique | length' "$TMP/three.json")" = "$(jq '.issues | length' "$TMP/three.json")" ] \
  && ok "three-child dispatch: every row names its child and branch, and keys stay unique" \
  || bad "three-child dispatch: a row without child, or duplicate keys"
rendered="$(report --dispatch "$DID" --repo "$DC" 2>/dev/null)"
case "$rendered" in *"[t1 · feat/t1]"*) ok "three-child dispatch: the render labels rows with task id and branch" ;;
  *) bad "three-child dispatch: the render does not show [t1 · feat/t1]" ;; esac
# Per-source sums are exact, so extracted <= seen holds for the whole.
want_src="$(printf '%s' "$one" | jq -c '.detector.sources | map_values({seen: (.seen*3), extracted: (.extracted*3)})')"
[ "$(jq -c '.detector.sources' "$TMP/three.json")" = "$want_src" ] \
  && ok "three-child dispatch: detector.sources is the exact per-source sum" \
  || bad "three-child dispatch: detector.sources is not the per-source sum"
# The bundle is stated once for the dispatch, never once per child.
[ "$(jq '[.gaps[] | select(test("bundle"))] | length' "$TMP/three.json")" = 1 ] \
  && ok "three-child dispatch: the bundle line appears once, not per child" \
  || bad "three-child dispatch: bundle line count is $(jq '[.gaps[] | select(test("bundle"))] | length' "$TMP/three.json")"

# The unreadable child: t3 has no branch yet, and it must be a counted row.
write_dispatch "{\"t1\":$(child t1),\"t2\":$(child t2),\"t3\":{}}"
report --dispatch "$DID" --repo "$DC" --out "$TMP/unreadable.json" >/dev/null 2>&1; rc=$?
if [ "$rc" -eq 0 ] \
   && [ "$(jq '[.issues[] | select(.origin == "dispatch" and .kind == "unreadable-run")] | length' "$TMP/unreadable.json")" = 1 ] \
   && [ "$(jq '.summary.total' "$TMP/unreadable.json")" = "$((per_rows * 2 + 1))" ] \
   && [ "$(jq -r '.dispatch.children[] | select(.task == "t3") | .readable' "$TMP/unreadable.json")" = false ]; then
  ok "unreadable child: one origin:dispatch row, counted in summary.total"
else
  bad "unreadable child: rc=$rc total=$(jq '.summary.total' "$TMP/unreadable.json" 2>/dev/null) want $((per_rows*2+1))"
fi
want_src="$(printf '%s' "$one" | jq -c '.detector.sources | map_values({seen: (.seen*2), extracted: (.extracted*2)})')"
[ "$(jq -c '.detector.sources' "$TMP/unreadable.json")" = "$want_src" ] \
  && ok "unreadable child: detector.sources sums only the readable children" \
  || bad "unreadable child: detector.sources is not the readable-children sum"
# A missing STATE.json is unreadable too, not an omission.
write_dispatch "{\"t1\":$(child t1),\"t9\":{\"run\":\"feat/t9\",\"worktree\":\"$TMP/nowhere\"}}"
report --dispatch "$DID" --repo "$DC" --json 2>/dev/null \
  | jq -e '[.issues[] | select(.kind == "unreadable-run" and .child.task == "t9")] | length == 1' >/dev/null \
  && ok "unreadable child: a missing STATE.json is a row, not an omission" \
  || bad "unreadable child: a missing STATE.json was not reported"

# The validator refuses a dispatch row that does not name its child.
jq 'del(.issues[0].child)' "$TMP/three.json" > "$TMP/orphan.json"
report --validate "$TMP/orphan.json" >/dev/null 2>&1; rc=$?
[ "$rc" -eq 2 ] && ok "--validate refuses a dispatch row with no child (exit 2)" \
  || bad "--validate accepted a dispatch row with no child (rc=$rc)"
jq '.issues[0].child.task = "t7"' "$TMP/three.json" > "$TMP/orphan2.json"
report --validate "$TMP/orphan2.json" >/dev/null 2>&1; rc=$?
[ "$rc" -eq 2 ] && ok "--validate refuses a row naming a child the dispatch does not list" \
  || bad "--validate accepted a row naming an unlisted child (rc=$rc)"

# Usage edges: a dispatch that is not a split, and --dispatch with --run.
write_dispatch '{}'
report --dispatch "$DID" --repo "$DC" >/dev/null 2>&1; rc=$?
[ "$rc" -eq 1 ] && ok "--dispatch over a record with no children exits 1" || bad "--dispatch with no children rc=$rc"
report --dispatch "$DID" --repo "$DC" --run feat/t1 >/dev/null 2>&1; rc=$?
[ "$rc" -eq 1 ] && ok "--dispatch with --run is a usage error" || bad "--dispatch with --run rc=$rc"
report --dispatch "../x" --repo "$DC" >/dev/null 2>&1; rc=$?
[ "$rc" -eq 1 ] && ok "--dispatch refuses a traversal id" || bad "--dispatch traversal id rc=$rc"

# --- first-catching gate (M8.1) ---------------------------------------------
# Two Gate-A catches (a followup and a failing check), one Gate-B catch that
# Phase 4 later deferred — its `caught_by` must win over where it now lives — one
# finding with no attribution, and one with a value outside the vocabulary. The
# out-of-vocabulary one and the bare one are both unattributed; neither may open
# a bucket or land in a zero.
cat > "$TMP/caught.json" <<'JSON'
{ "branch": "feat/caught", "title": "first-catching gate",
  "followups": [
    { "source": "gate-a", "note": "missing guard in lib/x.sh:4", "caught_by": "gate-a", "at": "2026-09-28T00:00:00Z" },
    { "source": "code-review", "note": "unattributed legacy entry", "at": "2026-09-28T00:00:00Z" },
    { "source": "code-review", "note": "junk attribution", "caught_by": "somewhere", "at": "2026-09-28T00:00:00Z" } ],
  "checks": [ { "name": "unit", "result": "fail", "gate": "gate-a", "evidence": "1 failing", "caught_by": "gate-a" } ],
  "gates": { "code_review": { "deferred": [
    { "label": "required", "location": "bin/y:9", "note": "bypass found adversarially", "caught_by": "gate-b" } ] } },
  "assumptions": [ { "kind": "thin-cite-decision", "note": "an assumption is not a catch", "caught_by": "gate-a" } ] }
JSON
cj="$(report --state "$TMP/caught.json" --json 2>/dev/null)"
printf '%s' "$cj" | jq -e '.summary.catch_by_gate.gates == {"self-verify":0,"gate-a":2,"code-review":0,"security-review":0,"gate-b":1,"bot-review":0,"preview":0}' >/dev/null \
  && ok "catch_by_gate: gate-a 2, gate-b 1, every other gate present at 0" \
  || bad "catch_by_gate attribution wrong: $(printf '%s' "$cj" | jq -c '.summary.catch_by_gate')"
printf '%s' "$cj" | jq -e '.summary.catch_by_gate.unattributed == 2' >/dev/null \
  && ok "catch_by_gate: a missing and an out-of-vocabulary caught_by are both unattributed" \
  || bad "catch_by_gate unattributed wrong: $(printf '%s' "$cj" | jq -c '.summary.catch_by_gate.unattributed')"
printf '%s' "$cj" | jq -e '[.issues[] | select(.origin == "code-review")][0].caught_by == "gate-b"' >/dev/null \
  && ok "a Gate-B catch later deferred by Phase 4 keeps caught_by gate-b" \
  || bad "a deferred row lost its first-catching gate"
printf '%s' "$cj" | jq -e '[.issues[] | select(.origin != "detector") | has("caught_by")] | all' >/dev/null \
  && ok "every finding row carries a caught_by key" || bad "a finding row has no caught_by key"
report --state "$TMP/caught.json" 2>/dev/null \
  | grep -qF 'first caught by: self-verify n=0  gate-a n=2  code-review n=0  security-review n=0  gate-b n=1  bot-review n=0  preview n=0  unattributed n=2' \
  && ok "rendered report prints n per gate, n=0 as n=0" || bad "rendered per-gate line missing or wrong"
report --state "$TMP/caught.json" --out "$TMP/caught-out" >/dev/null 2>&1; rc=$?
[ "$rc" -eq 0 ] && ok "a report carrying caught_by still validates on write" || bad "report with caught_by failed --validate (rc=$rc)"

# --- caught_by: writers, reader, schema and spec are one set ----------------
# The reader (lib/findings.jq), the report schema and the plugin's state schema
# each carry the vocabulary, and each gate's own reference is where the value is
# WRITTEN. Nothing else binds the four copies, so this does: every writer site
# must name its value, and the writer set must equal each vocabulary copy.
SK="$REPO/plugins/priest-crusher/skills"
CB_WRITERS="
self-verify|$SK/priest-crusher/references/phase-3-gates.md
gate-a|$SK/priest-crusher/references/phase-3-gates.md
gate-b|$SK/priest-crusher/references/phase-3-gates.md
passes|$SK/priest-crusher/references/phase-3-gates.md
code-review|$SK/priest-crusher/references/phase-3-gates.md
code-review|$SK/priest-crusher-code-review/SKILL.md
security-review|$SK/priest-crusher-security-review/SKILL.md
security-review|$SK/priest-crusher/SKILL.md
bot-review|$SK/priest-crusher/references/phase-6-8-post-pr.md
preview|$SK/priest-crusher/references/phase-6-8-post-pr.md"
for row in $CB_WRITERS; do
  g="${row%%|*}"; f="${row#*|}"
  # `passes` is the Gate B pass record, a site of its own: it must name gate-b
  # on the record's own line, not merely somewhere in the file.
  if [ "$g" = passes ]; then
    grep -F 'Append to `gates.gate_b.passes[]`' "$f" | grep -qF 'caught_by: "gate-b"' \
      && ok "writer site names caught_by gate-b on the passes[] record" \
      || bad "passes[] record does not name caught_by gate-b"
    continue
  fi
  grep -qF "caught_by: \"$g\"" "$f" \
    && ok "writer site names caught_by $g: ${f#"$REPO"/}" \
    || bad "writer site does not name caught_by $g: ${f#"$REPO"/}"
done
cb_writers="$(for row in $CB_WRITERS; do printf '%s\n' "${row%%|*}"; done | grep -vx passes | sort -u)"
cb_reader="$(jq -nr "include \"findings\"; catch_gates[]" -L "$REPO/lib" | sort -u)"
cb_schema="$(jq -r '.. | objects | select(has("caught_by")) | .caught_by.enum[]? | strings' "$REPO/lib/schema/report.schema.json" | sort -u)"
cb_spec="$(grep -F 'First-catching gate (`caught_by`)' "$SK/priest-crusher/references/state-schema.md" \
  | sed 's/.*closed vocabulary//; s/\*\*First, not current.*//' | grep -oE '`[a-z-]+`' | tr -d '`' | sort -u)"
[ -n "$cb_reader" ] && [ "$cb_writers" = "$cb_reader" ] && ok "caught_by: writer set == lib/findings.jq catch_gates" \
  || bad "caught_by: writers [$(echo $cb_writers)] != reader [$(echo $cb_reader)]"
[ "$cb_writers" = "$cb_schema" ] && ok "caught_by: writer set == report schema enum" \
  || bad "caught_by: writers [$(echo $cb_writers)] != schema [$(echo $cb_schema)]"
[ "$cb_writers" = "$cb_spec" ] && ok "caught_by: writer set == state-schema.md vocabulary" \
  || bad "caught_by: writers [$(echo $cb_writers)] != spec [$(echo $cb_spec)]"

printf '\n%s passed, %s failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
