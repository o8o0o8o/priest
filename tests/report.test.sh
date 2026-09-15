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

# ── the sender ─────────────────────────────────────────────────────────────
#
# The rows only matter if they survive the send boundary CORRECTLY, and the half
# that is easy to lose is the anonymisation: `anonymize_payload` collects the
# pseudonym maps from the arrays it knows about, and `px` deliberately leaves an
# unmapped value verbatim rather than nulling it. So an array added to the payload
# and NOT added to that collection ships identified repo paths while the payload
# still says `anonymized: true` — silent, and in the direction that flatters the
# sender. These cases exist to make that loud.
#
# The REAL enumerator is used, not a stub: a hand-written fake would validate
# priest against the fake instead of against the plugin (R21). Probe order matches
# priest_plugin_root()'s own.
if [ -z "${PRIEST_PLUGIN_ROOT:-}" ]; then
  for c in "$REPO/plugins/priest-crusher" \
           "$REPO/../priest-crusher-plugin" \
           "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/marketplaces/priest-crusher-plugin" \
           "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/cache/priest-crusher-plugin"; do
    # Select with THE SAME FUNCTION priest_plugin_root validates a pin with,
    # rather than a copy of it. This probe sets PRIEST_PLUGIN_ROOT, which is a
    # pin, and a pin the code rejects is worse than no pin: the run fails to
    # resolve instead of skipping cleanly. Keying the two on different rules is
    # how that happens — and an inlined copy of the rule is the same hazard one
    # step later, since it goes stale the next time the marker moves.
    ( . "$REPO/lib/priest-lib.sh"; priest_is_plugin_root "$c" ) \
      && { PRIEST_PLUGIN_ROOT="$(cd "$c" && pwd)"; break; }
  done
fi
if [ -z "${PRIEST_PLUGIN_ROOT:-}" ]; then
  printf 'skip priest-crusher-plugin not installed — the send cases need its enumerator\n'
else
  export PRIEST_PLUGIN_ROOT
  CLONE="$TMP/clone"
  mkdir -p "$CLONE/.priest/priest-crusher/fix/sendable"
  # A REAL git repo, because the enumerator walks `git worktree list` — a bare
  # directory holding a STATE.json enumerates as nothing, and the send cases then
  # fail for a reason that has nothing to do with what they test.
  git -C "$CLONE" init -q 2>/dev/null
  git -C "$CLONE" config user.email t@t.t; git -C "$CLONE" config user.name t
  echo x > "$CLONE/f"; git -C "$CLONE" add f; git -C "$CLONE" commit -qm init
  # An ABSOLUTE path in the text and a REPO-RELATIVE one in the anchor, because the
  # boundary treats them differently on purpose and the difference is the whole
  # claim: an absolute path names the machine, the account and the clone in one
  # token and undoes the repo pseudonym by itself.
  cat > "$CLONE/.priest/priest-crusher/fix/sendable/STATE.json" <<'JSON'
{ "branch": "fix/sendable", "title": "a sendable run", "phase": "done",
  "followups": [ { "source": "code-review-round-2",
                   "note": "src/components/Hero.tsx:42 duplicates the guard in /Users/someone/project/aclient/src/lib/x.ts",
                   "at": "2026-08-02T00:00:00Z" } ],
  "assumptions": [ { "kind": "dispatcher-plan-approval", "note": "approved in your absence" } ] }
JSON
  echo '{}' > "$TMP/nolog.jsonl"
  send() { bash "$REPO/bin/priest-send" --log "$TMP/nolog.jsonl" "$@" 2>/dev/null; }

  pay="$(send --repo "$CLONE" --run fix/sendable --dry-run)"
  n="$(printf '%s' "$pay" | jq '(.findings // []) | length' 2>/dev/null)"
  if [ "${n:-0}" = "2" ]; then
    ok "the sender carries one row per issue (n=$n), not just a count"
  else
    bad "expected 2 issue rows in the payload, got: ${n:-none}"
  fi

  # The envelope keeps the denominators the rows cannot carry.
  if printf '%s' "$pay" | jq -e '.runs[0] | .findings_extracted == 2 and (.findings_sources.followup.seen == 1)' >/dev/null 2>&1; then
    ok "the run envelope carries findings_extracted and the per-source denominators"
  else
    bad "envelope denominators missing: $(printf '%s' "$pay" | jq -c '.runs[0] | {findings_extracted, findings_sources}')"
  fi

  # THE PSEUDONYM CASE. Both fields, on the rows themselves.
  if printf '%s' "$pay" | jq -e '[ .findings[] | .repo ] | all(test("^repo-[0-9a-f]{12}$"))' >/dev/null 2>&1 \
     && printf '%s' "$pay" | jq -e '[ .findings[] | .run ] | all(test("^run-[0-9a-f]{12}$"))' >/dev/null 2>&1; then
    ok "issue rows leave with pseudonymised repo and run, like the decisions do"
  else
    bad "an issue row shipped an identified repo or run: $(printf '%s' "$pay" | jq -c '[ .findings[] | {repo, run} ]')"
  fi

  # ...and the pseudonyms must MATCH the ones on the other arrays, or the row can
  # never be joined to its own run on the dashboard.
  if printf '%s' "$pay" | jq -e '(.findings[0].repo == .runs[0].repo) and (.findings[0].run == .runs[0].run)' >/dev/null 2>&1; then
    ok "an issue row joins to its own run envelope — the pseudonyms agree across arrays"
  else
    bad "issue rows carry different pseudonyms from their run envelope"
  fi

  if printf '%s' "$pay" | jq -e '[ .findings[] | .text ] | any(test("/Users/")) | not' >/dev/null 2>&1; then
    ok "an absolute path is stripped out of the text"
  else
    bad "an absolute path survived into the sent text: $(printf '%s' "$pay" | jq -c '[ .findings[] | .text ]')"
  fi
  if printf '%s' "$pay" | jq -e '[ .findings[] | .text ] | any(test("<abs-path>"))' >/dev/null 2>&1; then
    ok "it is replaced in place rather than deleted, so a reader sees a path was there"
  else
    bad "the absolute path was deleted rather than marked"
  fi
  # THE STATED LIMIT, asserted so it cannot quietly change: a repo-relative path
  # STAYS. Pseudonymising the anchor while the row quotes the same path in its own
  # text would be theatre, and a protection that is not one is worse than a limit
  # written down.
  if printf '%s' "$pay" | jq -e '[ .findings[] | .anchor ] | any(. == "src/components/Hero.tsx:42")' >/dev/null 2>&1; then
    ok "a repo-relative anchor is kept verbatim — the documented limit, not an oversight"
  else
    bad "the repo-relative anchor changed; if that is deliberate, the comment at the boundary needs updating too: $(printf '%s' "$pay" | jq -c '[ .findings[] | .anchor ]')"
  fi

  if printf '%s' "$pay" | jq -e '.anonymized == true' >/dev/null 2>&1; then
    ok "the payload is marked anonymized"
  else
    bad "the payload is not marked anonymized"
  fi

  # --identified must round-trip the real names, or the escape hatch is broken.
  payi="$(send --repo "$CLONE" --run fix/sendable --dry-run --identified)"
  if printf '%s' "$payi" | jq -e --arg c "$CLONE" '[ .findings[] | .repo ] | all(. == $c)' >/dev/null 2>&1; then
    ok "--identified ships the real repo path on issue rows too"
  else
    bad "--identified did not reach the issue rows"
  fi

  # --decisions-only must ship NO rows: it is the flag a person reaches for when
  # envelope building is broken, and it needs no adapter at all.
  payd="$(send --decisions-only --repo "$CLONE" --dry-run)"
  if printf '%s' "$payd" | jq -e '((.findings // []) | length) == 0' >/dev/null 2>&1; then
    ok "--decisions-only ships no issue rows"
  else
    bad "--decisions-only shipped issue rows"
  fi

  # A missing detector module must be a NAMED failure, never an empty feed. An
  # absent module that silently produced `findings: []` is indistinguishable from a
  # run whose detectors had nothing to read.
  # There is no env override for the module directory — there never was; this case
  # always printed `skip`. tests/send.test.sh (a)-(e) exercise the real absence
  # path against a COPIED tree, which is the only way to remove a module without
  # editing a tracked file. Asserting the guard's own message here instead, so the
  # claim this block makes is one it can actually check.
  case "$(grep -c 'lib/findings.jq is missing' "$REPO/bin/priest-report")" in
    0) bad "priest-report has no named failure for an absent findings.jq" ;;
    *) ok "an absent findings.jq is a named failure, not an empty feed" ;;
  esac
fi

# --- the artifact is unconditional (R67) ----------------------------------
# Nothing in bin/ or lib/ reads the three stage keys — SKILL.md is their only
# reader — so R67 has no code path to exercise and lives in prose. Asserted in
# prose for the reason tests/one-prompt.test.sh gives for the same shape: the
# failure it catches is someone folding step 1 back under the `priest-gleaner` key, a
# one-line edit that reads as harmless and takes the only durable record of what
# a run found with it. All four assertions below were confirmed to go red under
# mutation, one at a time, against a clean baseline.
SKILL="$REPO/skills/priest/SKILL.md"

grep -q 'Step 1 is unconditional (R67)' "$SKILL" \
  && ok "SKILL.md marks the report write unconditional at the step itself (R67)" \
  || bad "step 1 of priest-gleaner no longer states it is unconditional (R67)"

grep -q 'the `priest-gleaner` key governs steps 2 and 3' "$SKILL" \
  && ok "SKILL.md scopes the priest-gleaner key to the send half, not the write (R67)" \
  || bad "the priest-gleaner key is no longer scoped away from the report write (R67)"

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

printf '\n%s passed, %s failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
