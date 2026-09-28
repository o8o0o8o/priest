#!/usr/bin/env bash
# pipeline.test.sh — the stage contract: priest-lurker's bundle and priest-ripper's split.
#
# WHAT THIS SUITE SPENDS ITS ASSERTIONS ON. Both validators exist to catch things
# a producer cannot be trusted to catch in itself, so every check here is
# NEGATIVE: a malformed artifact must be refused. A validator that only ever
# passes its own happy path is a validator nobody has tested.
#
# The two exit codes are asserted separately on purpose. `2` (malformed) and `3`
# (profile mismatch) are different events — "this is broken" versus "this belongs
# to someone else" — and collapsing them into non-zero hides the second, which is
# the one with a confidentiality consequence.

set -uo pipefail

# --- settings isolation ---------------------------------------------------
# priest now resolves settings from a config file when an env var is unset. A
# suite that let that file be the real one would pass or fail on whatever the
# developer happens to have configured — and the cases that assert an ABSENCE
# (`env -u PRIEST_NOTIFY_CMD`, an unset telemetry endpoint) are exactly the ones
# a stray config would quietly satisfy.
#
# /dev/null, not a temp file. The resolver skips any path that is not a regular
# file, so this reads as "nothing configured" — and it needs no cleanup, which
# matters because most suites install their own EXIT trap further down and a trap
# added here would simply be overwritten by it.
export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"
# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$HERE/.."
CTX="$ROOT/bin/priest-context"
DEC="$ROOT/bin/priest-decompose"
pass=0; fail=0
# ONE trap, cleaning every temp dir this file makes. Bash EXIT traps REPLACE
# rather than chain — the header above warns about it, and a later fix walked
# straight into it anyway: a second `trap … EXIT` added beside the stub dir
# silently disabled this one, and $W leaked from every run. $STUB is empty until
# the execution harness near EOF creates it, so ${STUB:+…} cleans it only once it
# exists. Anything else needing cleanup is added HERE, never in a second trap.
W="$(mktemp -d)"; trap 'rm -rf "$W" ${STUB:+"$STUB"}' EXIT

expect() { if [ "$2" = "$3" ]; then printf 'ok   %s (%s)\n' "$1" "$3"; pass=$((pass+1))
           else printf 'FAIL %s\n  want %s\n  got  %s\n' "$1" "$2" "$3"; fail=$((fail+1)); fi }
rc() { "$@" > "$W/out" 2>&1; printf '%s' "$?"; }
saw() { grep -c "$1" "$W/out" | head -1; }

# --- priest-lurker bundles -----------------------------------------------------------
mkb() { cat > "$W/b.json"; }
good_bundle() {
  mkb <<'J'
{"schema_version":1,"profile":"acme","task":"add rate limiting","gathered_at":"2026-08-25T10:00:00Z",
 "sensitivity":"identified",
 "sources":[{"id":"s1","kind":"git","status":"ok","item_count":4},
            {"id":"s2","kind":"slack","status":"empty","item_count":0},
            {"id":"s3","kind":"jira","status":"unconfigured"}],
 "findings":[{"id":"f1","source_id":"s1","claim":"limiter was reverted in March","provenance":"a1b2c3d","confidence":"quoted"}],
 "gaps":["no access to the incident channel"]}
J
}
echo "== priest-lurker: the bundle validator =="
good_bundle
expect "a well-formed bundle validates"            "0" "$(rc "$CTX" --validate "$W/b.json")"
expect "  ...and names the sources it did NOT read" "1" "$(saw 'not evidence')"

# Provenance (obligation 3). Both halves: a finding citing a source that was never
# declared, and a finding with no provenance at all. Neither can be checked later,
# which is the whole reason the field is required.
good_bundle; jq '.findings[0].source_id="nope"' "$W/b.json" > "$W/t" && mv "$W/t" "$W/b.json"
expect "a finding citing an undeclared source is refused" "2" "$(rc "$CTX" --validate "$W/b.json")"
good_bundle; jq '.findings[0].provenance=""' "$W/b.json" > "$W/t" && mv "$W/t" "$W/b.json"
expect "a finding with no provenance is refused"          "2" "$(rc "$CTX" --validate "$W/b.json")"

# Sensitivity must follow content, not intent.
good_bundle; jq '.sensitivity="local-only"' "$W/b.json" > "$W/t" && mv "$W/t" "$W/b.json"
expect "local-only while holding external sources is refused" "2" "$(rc "$CTX" --validate "$W/b.json")"
expect "  ...and names the sources that make it identified"   "1" "$(saw 'slack')"

# The completeness trap: nothing found AND nothing unknown claims a perfect sweep.
good_bundle; jq '.findings=[] | .gaps=[]' "$W/b.json" > "$W/t" && mv "$W/t" "$W/b.json"
expect "no findings and no gaps is refused"        "2" "$(rc "$CTX" --validate "$W/b.json")"

# THE GUARD. Structural, because careful prompting does not prevent a failure
# whose output is plausible either way.
good_bundle
expect "a matching profile passes"                 "0" "$(rc "$CTX" --validate "$W/b.json" --require-profile acme)"
expect "a MISMATCHED profile exits 3, not 2"       "3" "$(rc "$CTX" --validate "$W/b.json" --require-profile other)"
expect "  ...and says why rather than only refusing" "1" "$(saw 'cross-contamination')"
# A malformed bundle for the WRONG profile must still report malformed-ness: the
# guard is checked after validity so a mismatch cannot mask a broken artifact.
jq '.findings[0].provenance=""' "$W/b.json" > "$W/t" && mv "$W/t" "$W/b.json"
mm="$(rc "$CTX" --validate "$W/b.json" --require-profile other)"
expect "malformed is reported even when the profile also mismatches" "1" "$(saw 'no provenance')"
expect "  ...and the mismatch still wins the exit code"              "3" "$mm"

expect "there is no default profile"               "0" "$(PRIEST_PROFILE_DIR="$W/none" rc "$CTX" --profiles)"
expect "  ...and it says so rather than inventing one" "1" "$(saw 'no default')"

# --- priest-ripper decompositions ----------------------------------------------------
mkd() { cat > "$W/d.json"; }
good_dec() {
  mkd <<'J'
{"schema_version":1,"task":"add rate limiting","produced_at":"2026-08-25T10:00:00Z",
 "sensitivity":"identified","context_bundle":null,"profile":null,
 "assessment":{"verdict":"split-needed","reason":"three independent verification boundaries, counted","merged_max_dr":7},
 "design":{"verdict":"not-assessable","invariant_files":[],"findings":[]},
 "tasks":[{"id":"t1","title":"token bucket","tier":"standard","difficulty":4,"risk":2,"acceptance":["unit tests cover burst"],"depends_on":[], "serves_value": null,"writes":["src/bucket.ts"]},
          {"id":"t2","title":"middleware","tier":"light","difficulty":2,"risk":1,"acceptance":["429 after limit, asserted in an integration test"],"depends_on":["t1"], "serves_value": null,"writes":["src/middleware.ts"]},
          {"id":"t3","title":"throttle metrics","tier":"light","difficulty":2,"risk":1,"acceptance":["counter increments on a throttled request"],"depends_on":["t1"], "serves_value": null,"writes":["src/metrics.ts"]}],
 "rejected":[{"split":"per-route","reason":"duplicates the bucket"}],
 "coverage":{"claim":"complete","unaddressed":[]},
 "fog":[]}
J
}
echo
echo "== priest-ripper: the split validator =="
good_dec
expect "a well-formed split passes"                "0" "$(rc "$DEC" --check "$W/d.json")"
expect "  ...and says explicitly it is NOT an approval" "1" "$(saw 'NOT AN APPROVAL')"

# The silent failure this stage exists to catch.
good_dec; jq '.coverage={"claim":"complete","unaddressed":["metrics"]}' "$W/d.json" > "$W/t" && mv "$W/t" "$W/d.json"
expect "complete-with-unaddressed is refused"      "2" "$(rc "$DEC" --check "$W/d.json")"
good_dec; jq '.coverage={"claim":"partial","unaddressed":["metrics"]}' "$W/d.json" > "$W/t" && mv "$W/t" "$W/d.json"
expect "partial-with-unaddressed is ALLOWED"       "0" "$(rc "$DEC" --check "$W/d.json")"

good_dec; jq '.tasks[0].tier="heavy"' "$W/d.json" > "$W/t" && mv "$W/t" "$W/d.json"
expect "a heavy child is a split failure"          "2" "$(rc "$DEC" --check "$W/d.json")"

good_dec; jq '.tasks[0].acceptance=["works correctly"]' "$W/d.json" > "$W/t" && mv "$W/t" "$W/d.json"
expect "an unverifiable criterion is refused"      "2" "$(rc "$DEC" --check "$W/d.json")"
good_dec; jq '.tasks[0].acceptance=[]' "$W/d.json" > "$W/t" && mv "$W/t" "$W/d.json"
expect "no criteria at all is refused"             "2" "$(rc "$DEC" --check "$W/d.json")"

# Graph integrity. The cycle case is the one that deadlocks rather than errors.
good_dec; jq '.tasks[0].depends_on=["t2"]' "$W/d.json" > "$W/t" && mv "$W/t" "$W/d.json"
expect "a dependency cycle is refused"             "2" "$(rc "$DEC" --check "$W/d.json")"
expect "  ...and names the tasks in it"            "1" "$(saw 'cycle among: t1, t2')"
good_dec; jq '.tasks[0].depends_on=["t9"]' "$W/d.json" > "$W/t" && mv "$W/t" "$W/d.json"
expect "an edge to a nonexistent task is refused"  "2" "$(rc "$DEC" --check "$W/d.json")"
good_dec; jq '.tasks[0].depends_on=["t1"]' "$W/d.json" > "$W/t" && mv "$W/t" "$W/d.json"
expect "a self-dependency is refused"              "2" "$(rc "$DEC" --check "$W/d.json")"

# THE FALSE-CLEAN REGRESSION. The cycle check first shipped reading "acyclic"
# while jq errored underneath it — the exact silent pass this repo's rules are
# written against. A broken graph must fail the check, never satisfy it.
good_dec; jq '.tasks=[{"id":"t1","title":"x","tier":"light","difficulty":1,"risk":0,"acceptance":["a test passes"],"depends_on":"not-an-array"}]' "$W/d.json" > "$W/t" && mv "$W/t" "$W/d.json"
expect "a graph jq cannot read fails rather than passing" "2" "$(rc "$DEC" --check "$W/d.json")"
expect "  ...and never reports 'acyclic' on the way"      "0" "$(saw 'acyclic and fully resolved')"

# Sensitivity is inherited, never recomputed.
good_bundle; good_dec
expect "a split matching its bundle's sensitivity passes" "0" "$(rc "$DEC" --check "$W/d.json" --bundle "$W/b.json")"
jq '.sensitivity="local-only"' "$W/d.json" > "$W/t" && mv "$W/t" "$W/d.json"
expect "recomputed sensitivity is refused"         "2" "$(rc "$DEC" --check "$W/d.json" --bundle "$W/b.json")"
good_dec; jq '.tasks[0].context_refs=["f404"]' "$W/d.json" > "$W/t" && mv "$W/t" "$W/d.json"
expect "a context_ref absent from the bundle is refused" "2" "$(rc "$DEC" --check "$W/d.json" --bundle "$W/b.json")"

# --- the rule with no exception ----------------------------------------------
# Asserted against the SOURCE, because "there is no approve path" is a claim about
# what does not exist, and only reading the file can check it.
echo
echo "== the gate that has no exception rule =="
# The claim is that no approve PATH exists, so the assertion is against the argv
# parser rather than against the word: the file names `--approve` twice, in prose
# explaining why it is absent, and a grep for the string would fail on its own
# rationale — a guard someone deletes instead of satisfying.
expect "priest-decompose parses no --approve flag" "0" \
  "$(grep -cE '^[[:space:]]*--approve\)' "$DEC")"
rc "$DEC" --help >/dev/null
expect "  ...and its help says the absence is deliberate" "1" "$(saw 'NEVER approves')"
expect "an unknown --approve is rejected like any other" "1" "$(rc "$DEC" --approve "$W/d.json")"

# A stage must not write to the calibration corpus: rows that were never decisions
# would inflate the denominator of every agreement rate priest publishes.
expect "no stage appends to decisions.jsonl"      "0" \
  "$(grep -cE '>>[[:space:]]*.*decisions\.jsonl|priest_append_decision' "$CTX" "$DEC" | awk -F: '{s+=$NF} END{print s+0}')"

# --- egress -------------------------------------------------------------------
# The bundle must never leave the machine. Asserted rather than promised: the
# sender has no bundle path at all, and "there is currently no code doing this"
# decays into "there is now code doing this" without a test that notices.
#
# The envelope carries the USER'S OWN runs — one row per step, with its wall
# clock and token figure. A bundle carries other people's messages and ticket
# text, and no consent the user gave when configuring telemetry extends to that.
# This is the one rule in the pipeline whose breach cannot be walked back: sent
# is sent.
echo
echo "== egress: a bundle never reaches telemetry =="
SEND="$ROOT/bin/priest-send"
expect "priest-send reads no context bundle" "0" \
  "$(grep -cE 'context-bundle|context_bundle|--bundle|priest-context' "$SEND")"
# Its one other source is `priest-diagram --model`, under --diagram, and what
# that mode may carry is held by tests/send-diagram.test.sh. The two finding
# COUNTS it forwards are numbers, not findings, so their names are not a read.
expect "priest-send reads only the metrics store (and the diagram model)" "0" \
  "$(sed -E 's/findings_(total|open)//g' "$SEND" | grep -cE 'priest-report|findings|decisions\.jsonl|retro\.jsonl')"
expect "the diagram model is the only other command priest-send reads" "1" \
  "$(grep -cE '"\$HERE/priest-diagram"' "$SEND")"
# The stage validators must not be reachable from the sender either — a helper
# that "just validates" is one import away from being a helper that reads.
expect "the sender does not source a stage validator" "0" \
  "$(grep -cE 'priest-decompose|priest-context' "$SEND")"
# Exactly one file may open a socket, and it must be the sender — typed by a human,
# or run silently by the /priest closing step while `send` is `always` or `per-run`.
expect "exactly one file reaches the network" "1" \
  "$(grep -lE '(^|[^[:alnum:]_])(curl|wget)([^[:alnum:]_]|$)' "$ROOT"/bin/* "$ROOT"/lib/*.sh 2>/dev/null | wc -l | tr -d ' ')"
expect "...and it is priest-send" "bin/priest-send" \
  "$(cd "$ROOT" && grep -lE '(^|[^[:alnum:]_])(curl|wget)([^[:alnum:]_]|$)' bin/* lib/*.sh 2>/dev/null)"

# --- the boundary: what must survive it -----------------------------------
# The workflow moved behind a subagent (skills/priest/SKILL.md Phase 1). A
# subagent CANNOT ask a human anything, so every gate now reaches the user only
# because priest reads the run's own state and asks on its behalf. These cases
# pin the routing that carries — this suite cannot execute a protocol, so what is
# held is the readings it depends on, against real fixtures.
GATE="$ROOT/bin/priest-gate"
SKILL="$ROOT/skills/priest/SKILL.md"

# A MISSING priest-gate FAILS rather than skips, and Gate A caught why the first
# version was wrong: a printed note inside a passing suite is a suite that checked
# nothing and said it was fine. bin/priest-gate is a tracked, installed command in
# this repo, so its absence is a broken checkout — not an environment this suite
# should tolerate. (The repo's own convention for a genuine skip is `exit 77`,
# which run-all.sh counts as skipped; that is for an absent *dependency* like jq,
# not for a file this repo ships.)
if [ ! -x "$GATE" ]; then
  fail=$((fail+1))
  printf 'FAIL bin/priest-gate is missing or not executable — the boundary cases cannot run\n'
else
  B="$W/boundary"; mkdir -p "$B/.priest/priest-crusher/f/x"
  BS="$B/.priest/priest-crusher/f/x/STATE.json"
  bsurface() { # bsurface <jq filter> -> writes the fixture, echoes .surface
    jq "$1" > "$BS" <<'JSON'
{"phase":"define","expected_next_action":"user-approval","approved":false,
 "effort":{"tier":"standard","risk":1},"iteration":{"review":0,"fix":0},
 "requirements":[],"history":[],"autonomy":"autonomous",
 "settings":{"source":"s","resolved":{"risk_gate_threshold":6}},
 "gates":{"loop_budget":{"acked_through":0},"gate_b":{"passes":[]},
          "code_review":{"rounds":[]},"merge":{"required":false,"acked":false}}}
JSON
    "$GATE" --repo "$B" --run f/x --json 2>/dev/null | jq -r '.surface'
  }
  boutcome() { "$GATE" --repo "$B" --run f/x --json 2>/dev/null | jq -r '.outcome'; }

  ASSEMBLED='.requirements=[{id:"R1",text:"t",covered_by_acs:[1],status:"pending"}]
             | .history=[{phase:"define-requirements",all_covered:true,at:"x"},
                         {phase:"define-disclaimer",result:"not-required",at:"x"}]'
  FORWARDED='.clarify_forward_pending={pending:true,kind:"ticket",
             questions:["which env?"],at:"2026-09-23T00:00:00Z"}'

  # gate-text-verbatim — an assembled plan gate is the JUDGEABLE surface, and the
  # one whose question text the protocol forwards rather than re-authors.
  expect "a fully assembled plan gate classifies plan-approval" "plan-approval" "$(bsurface "$ASSEMBLED")"
  expect "...and the protocol forwards the run's own words rather than re-authoring" "1" \
    "$(awk '/^### 2d\./,/^### 2e\./' "$SKILL" | grep -c 'do not re-author' | head -1)"

  # clarify-escapes-the-boundary — the floor item with no obvious route out. A
  # subagent cannot ask a clarifying question, so BOTH branches must leave the
  # boundary as an escalation, or the question is lost with nobody paged.
  expect "an answer-here clarify stop escapes as phase1-preapproval" "phase1-preapproval" "$(bsurface '.')"
  expect "...and it escalates rather than being answered" "escalate" "$(boutcome)"
  expect "a forwarded clarify stop escapes as clarify-forwarded" "clarify-forwarded" "$(bsurface "$FORWARDED")"
  expect "...and it escalates rather than being answered" "escalate" "$(boutcome)"

fi

# --- the protocol's own text, NOT gated on priest-gate ----------------------
# These read skills/priest/SKILL.md and nothing else. They sat inside the
# `[ -x "$GATE" ]` else-arm above, so a priest-gate without its exec bit silently
# withdrew coverage of every Phase-2 routing claim while the suite still reported
# a single tidy failure. Code review caught it. A check belongs behind a guard
# only when it uses the thing being guarded.
P2="$(awk '/^## Phase 2 — Stand at the yield points/,/^## Phase 3 —/' "$SKILL")"
# A FLATTENED COPY for any assertion whose phrase spans more than one word. Prose
# wraps, and grep is line-based: this run has now lost that race twice — once on
# `spawn a .*subagent` in the sibling suite, once on the re-entry phrase here.
# Row-shaped patterns (`^| \`12\` |`) keep using $P2; sentence-shaped ones use this.
P2F="$(printf '%s' "$P2" | tr '\n' ' ' | tr -s ' ')"
for code in 0 1 2 3 10 11 12 13 14; do
  expect "Phase 2 routes exit $code" "1" \
    "$(printf '%s\n' "$P2" | grep -cE "^\| .$code. " | head -1)"
done
# 2c's OWN table is the authority for the six outcomes and predates this change,
# so asserting them over the whole of Phase 2 measures nothing: code review
# confirmed all six score 1 on the base commit. Widening `== 1` to `>= 1` was the
# wrong response — it made a passing check pass harder. What the boundary adds is
# the re-entry column, in its own section, so that is what is asserted; and 2c's
# table is asserted to still EXIST, since §2.0 now defers to it instead of
# copying it, and a deferral to a deleted table routes nothing.
# A HERESTRING, NOT A PIPE, and the reason is a race rather than style. `grep -q`
# exits on the first match, closing the pipe; `printf` then takes SIGPIPE and
# returns non-zero, and `set -o pipefail` (line 14) makes that the pipeline's
# status — so `&& echo yes` never runs and the assertion reports `no` on a
# pattern that DID match. It bites only when grep wins the race, which is why
# exactly one of five identical-looking assertions failed while the rest passed.
expect "2c's routing table is still the authority for the six outcomes" "yes" \
  "$(grep -qE '^\| .answer. ' <<< "$P2" && echo yes || echo no)"
expect "...and 2.0 defers to it rather than copying it" "yes" \
  "$(grep -qi 'not repeated here' <<< "$P2" && echo yes || echo no)"
expect "2.0 states which outcomes cannot arrive at exit 0" "yes" \
  "$(grep -qiE 'never arrive with exit .0|park. its own code' <<< "$P2" && echo yes || echo no)"
expect "2.0 says when to re-enter the boundary" "yes" \
  "$(grep -qi 're-enter the boundary' <<< "$P2" && echo yes || echo no)"
# `naming the run` only. The looser `names the run` matched the BASE commit by
# coincidence -- 2d's escalation payload lists "canonical names the run
# declared" -- so the alternative made the assertion blind. Measured against the
# base commit's own text, not assumed.
# WHAT NO GREP OVER PROSE CAN DO, said here because a mutation run proved it: it
# cannot detect a NEGATED sentence. Changing "naming the run" to "NOT naming the
# run" leaves every substring intact, and this assertion passes. Anchoring on the
# field the instruction must name (`branch`, from the enumerator row) raises the
# bar without closing the hole. Negation is caught by Gate A and code review
# reading the protocol, and by nothing in this file — which is the honest split.
expect "...and that re-entry names the run, from the enumerator row" "yes" \
  "$(grep -qiE 'naming the run.*branch. from the enumerator' <<< "$P2F" && echo yes || echo no)"
# A COUNT IS THE WRONG SHAPE HERE — it broke the moment the discovery step grew
# from one mention to three. What matters is that the step exists, so the check
# is presence. (The same assertion in tests/transcript.test.sh is the one that
# holds the DETAIL: by-path reading, state_path from the row, and no sleep.)
P1="$(awk '/^## Phase 1 — Hand the task over/,/^## Phase 2/' "$SKILL")"
expect "Phase 1 says how the run is discovered" "yes" \
  "$(grep -q 'priest-run-list' <<< "$P1" && echo yes || echo no)"

# --- no doc may still mandate the inline invocation ------------------------
# THE GUARDRAIL THIS CHANGE EARNED, and it is earned rather than speculative: the
# boundary was caught TWICE shipping while docs still said the opposite of it.
# Round 1 found docs/PIPELINE.md and docs/VISION.md's status block; round 2 found
# VISION.md's own owner table — inside the file whose status had just been
# corrected — plus docs/ROADMAP.md and three copies in docs/FLOW.md. Five of the
# eight were found by a reviewer sweeping for one word, which is exactly the sweep
# a test can do every run for nothing.
#
# PER LINE, NOT PER FILE, and that distinction is the whole guard. The first
# version excluded any FILE containing a historical note — so docs/VISION.md,
# which now explains the correction, was exempt as a whole, and re-introducing the
# stale claim there passed. Measured, not reasoned: the mutation survived at 61/0.
# A file may legitimately carry both a quotation of the old rule and a live claim,
# so the exemption has to be the quotation itself.
#
# The repo quotes with `*"…"*`, so text carrying that is history; text asserting
# one of these phrases bare is a claim.
#
# PER PARAGRAPH, and that is the third scope this guard has had — each change
# fixed a real, measured blindness rather than a suspected one:
#   per FILE  -> a file explaining its own correction was exempt as a whole, so
#                re-introducing the claim there passed. Mutation survived at 61/0.
#   per LINE  -> the exemption worked, but `grep` is line-based and prose wraps:
#                docs/ROADMAP.md's live claim spans a line break and scored 0
#                line-based against 1 flattened, so the guard reported `ok` while
#                the claim sat in the tree.
#   per PARA  -> joins wrapped lines so a claim is one record, WITHOUT flattening
#                the whole file, which would put every historical quotation into
#                the same record as every live claim and void the exemption.
#
# THE RESIDUAL BOUND, stated rather than discovered later: a paragraph carrying
# THE EXEMPTION IS THE QUOTED SPAN, NOT THE PARAGRAPH HOLDING IT — third scope,
# and the second one was hiding a live claim. `grep -v '*"'` dropped any
# paragraph containing a quotation, so a paragraph that quoted something AND
# asserted something false was exempted on the strength of the quotation. That is
# exactly the shape Gate B found in `docs/VISION.md`: a stale present-tense claim
# about Phase 0c sitting two clauses from a quoted design smell. Re-introducing
# that claim with the paragraph exemption in place left the guard green; with the
# span exemption it reds. So the quoted text is now REMOVED before matching and
# the rest of the paragraph is read normally.
#
# The phrasings are the ones that OCCURRED, each
# verified to have no live instance and no false positive across every tracked
# .md before being added.
#
# TWO MORE WERE ADDED AT GATE B, and how they were found is the point: not by
# this guard, which reported clean, but by an adversarial reader grepping the
# docs by hand. Two files still asserted in the present tense that Phase 0c
# "gives two reasons for inline invocation" — a claim about the very thing this
# change removed — and none of the five phrasings came close, because they were
# derived from the sentences that happened to exist when the guard was written.
# A guard built from the instances you already found catches the instances you
# already found. It is still worth having; it is not a sweep, and the file it
# lives in should not be read as one.
para() {  # filename:paragraph, newlines squeezed to spaces, quotations removed
  awk -v f="$1" 'BEGIN{RS=""} {gsub(/\n/," "); gsub(/  +/," ");
                               gsub(/\*"[^"]*"\*/,"");   # the quoted span only
                               print f ": " $0}' "$1"
}
stale=""
for f in "$ROOT"/docs/*.md "$ROOT"/skills/*/SKILL.md "$ROOT"/skills/*/references/*.md; do
  [ -f "$f" ] || continue
  hit="$(para "$f" \
         | grep -E 'still mandates inline|invokes the workflow inline|no file implements this|invoke the workflow[^.]*synchronously|VERBATIM, synchronously|gives two reasons for inline' \
         || true)"
  [ -n "$hit" ] && stale="$stale$hit"$'\n'
done
expect "no doc still mandates the inline invocation" "" "$(printf '%s' "$stale" | sed 's/:.*//' | sort -u | tr '\n' ' ' | sed 's/ *$//')"

# --- no variable may cross the turn the spawn ends -------------------------
# THE ASSERTION THIS STEP HAS NEEDED THREE TIMES. Phase 1's discovery has been
# written three ways and the first two died the same death: a shell variable
# assigned before the spawn and read after it, where shell state no longer
# exists. The third moved the snapshot's CONTENTS into a file and left its PATH
# in a variable — the same defect, one level up, and Gate A caught it. Prose
# saying "re-derive it" did not hold, because the bullet named the wrong variable.
#
# So the rule is mechanical now: extract the two fenced blocks that bracket the
# spawn, and refuse any name assigned in the first and read in the second.
# Verified to FAIL on the pre-fix text before being trusted — reconstructing that
# text and running this check reports `CROSS-TURN $snap`.
P1M="$(awk '/^## Phase 1 — Hand the task over/{f=1} /^## Phase 2/{f=0} f' "$SKILL")"
PRE="$(printf '%s\n' "$P1M"  | awk '/Before the spawn/{f=1} /After the notification/{f=0} f' | awk '/^```/{c++;next} c==1')"
POST="$(printf '%s\n' "$P1M" | awk '/After the notification/{f=1} f' | awk '/^```/{c++;next} c==1')"
crossed=""
# THE DETECTOR'S OWN SPELLING WAS THE SEVENTEENTH INSTANCE. The first version was
# `^[a-z_]+=` — anchored to column 0 and lowercase-only — so it caught the exact
# spelling it had been mutation-tested against and walked past `  SNAP=`,
# `local snap=` and `printf -v snap`. Gate A proved it: an indented uppercase
# crossing variable passed at 63/0. A guard that only sees the bug it was written
# from is the class this whole change is about, so the shapes are enumerated.
for v in $(printf '%s\n' "$PRE" \
           | grep -oE '(^|[[:space:]]|local |export |declare )[A-Za-z_][A-Za-z0-9_]*=|printf -v [A-Za-z_][A-Za-z0-9_]*' \
           | sed -E 's/^.*(local|export|declare|printf -v) //; s/^[[:space:]]+//; s/=$//' \
           | sort -u); do
  grep -q "\$$v" <<< "$POST" && crossed="$crossed \$$v"   # herestring: no SIGPIPE race
done
expect "no variable crosses the turn the spawn ends" "" "${crossed# }"

# The self-check that keeps the one above honest: if either extraction comes back
# empty the loop runs zero times and reports clean, which is the exact shape this
# file has been bitten by before.
expect "…and both blocks actually extracted" "yes" \
  "$( [ -n "$PRE" ] && [ -n "$POST" ] && echo yes || echo no )"

# EXTRACTION TAKES THE FIRST FENCE AFTER ITS ANCHOR, so a second anchor would
# silently hijack it and leave every assertion above green against the wrong
# block. tests/resume.test.sh:395 carries this same guard with a recorded proof
# that a planted duplicate does exactly that. One of each exists today; this is
# what keeps it so.
expect "each block has exactly one anchor to extract from" "1 1" \
  "$(printf '%s\n' "$P1M" | grep -c 'Before the spawn') $(printf '%s\n' "$P1M" | grep -c 'After the notification')"

# ---------------------------------------------------------------------------
# THE POST-NOTIFICATION BLOCK IS EXECUTED, NOT READ. Every assertion above this
# point greps the protocol's prose; none of them runs it. That gap is exactly
# how all three escalation arms came to be EMPTY — `*) ;;` with the escalation
# written as a trailing comment — while the paragraph below the block claimed
# they were "written so they are reachable rather than only described", and both
# suites stayed green. A `case` arm that only a human reads is prose with
# syntax highlighting, and this file's whole history says prose is what fails.
#
# So the block is lifted out of the skill and run against stubs, on the four
# inputs whose handling is the safety argument: one new run (proceed), zero
# (escalate), two (escalate and NEVER pick one), and a run whose state does not
# parse (escalate). The wrong-run case is the one that matters — falling through
# to `.[0]` drives somebody else's run, which is a gate-integrity failure and
# not merely a bug.
STUB="$(mktemp -d)"   # cleaned by the single EXIT trap at the top of this file
cat > "$STUB/priest-dispatch" <<'EOF'
#!/bin/sh
exec printf '%s' "$STUB_DISPATCH_DIR"
EOF
cat > "$STUB/priest-run-list" <<'EOF'
#!/bin/sh
exec cat "$STUB_RUNS"
EOF
cat > "$STUB/priest-gate" <<'EOF'
#!/bin/sh
printf 'GATE-CALLED %s\n' "$2"
exit "${STUB_GATE_EXIT:-0}"
EOF
chmod +x "$STUB/priest-dispatch" "$STUB/priest-run-list" "$STUB/priest-gate"

# Returns "<exit-code> <last line of stderr, or the gate call>".
# `snapshot` is the literal string ABSENT to run with no snapshot file at all.
# That case is here because the first version of this harness always wrote one,
# and a harness that cannot express the input is a harness that hides it: round 2
# found a missing snapshot makes EVERY pre-existing run read as new, which with
# one run in the clone is `n=1` and drives a run the boundary never created. The
# `case` arms cannot catch it — by the time they count, the count is already a lie.
run_post() {
  snapshot="$1"; runs="$2"
  export STUB_DISPATCH_DIR="$STUB"
  export STUB_GATE_EXIT="${GATE_EXIT:-0}"
  export STUB_RUNS="$STUB/runs.json"
  printf '%s' "$runs" > "$STUB_RUNS"
  rm -f "$STUB/runs-before-t1"
  [ "$snapshot" = ABSENT ] || printf '%s' "$snapshot" > "$STUB/runs-before-t1"
  id=d1; clone=/nowhere; child=t1
  export id clone child
  out="$(PATH="${3:-$STUB}:$PATH" bash -c "$POST" 2>&1)"; rc=$?
  printf '%s | %s' "$rc" "$(printf '%s' "$out" | tail -1)"
}

# A stub set whose priest-dispatch DIES, for the one hazard the main set cannot
# express. Everything else is the working stub.
DEAD="$STUB/dead"; mkdir -p "$DEAD"
cp "$STUB/priest-run-list" "$STUB/priest-gate" "$DEAD/"
printf '#!/bin/sh\nexit 1\n' > "$DEAD/priest-dispatch"; chmod +x "$DEAD/priest-dispatch"

# Full output rather than the last line, for the assertions about WHICH state the
# gate was called on. Both facts matter and they are on different lines: the code
# is the reading, the path is the run it was read from.
post_out() { PATH="$STUB:$PATH" bash -c "$POST" 2>&1; }

R1='[{"branch":"f/new","state_path":"/s/new","parse_ok":true}]'
R2='[{"branch":"f/new","state_path":"/s/new","parse_ok":true},{"branch":"f/other","state_path":"/s/other","parse_ok":true}]'
R0='[]'
RBAD='[{"branch":"f/new","state_path":"/s/new","parse_ok":false}]'

expect "one new run: the gate is called on ITS state" "0 | GATE-EXIT 0" \
  "$(run_post 'f/old' "$R1")"
run_post 'f/old' "$R1" >/dev/null   # set the fixture up, then read it whole
expect "…on the state of that run, not another" "GATE-CALLED /s/new" \
  "$(post_out | grep -o 'GATE-CALLED /s/new' || true)"

# THE GATE'S EXIT CODE IS THE READING, and the block must hand it back. A bare
# `|| rc=$?` captures the status into a variable nothing prints, so the block
# exits 0 whatever the gate said and every one of the nine codes looks alike at
# the tool-call boundary — leaving only the command's prose, which §2a forbids
# routing on. Gate B found this after three rounds had hardened everything about
# REACHING priest-gate and nothing about its answer getting back out. So the two
# codes that must never be confused with a gate are asserted directly.
expect "a finished run surfaces 11, not 0" "11 | GATE-EXIT 11" \
  "$(GATE_EXIT=11 run_post 'f/old' "$R1")"
expect "a truncated run surfaces 10, not 0" "10 | GATE-EXIT 10" \
  "$(GATE_EXIT=10 run_post 'f/old' "$R1")"

expect "zero new runs: escalates, and no gate call" "1 | ESCALATE: the boundary returned but produced no run" \
  "$(run_post 'f/old' "$R0")"

# The one that was falling through. The assertion is deliberately on the exit
# code AND the message: a block that printed the escalation and then carried on
# to `.[0]` would still emit the line, so the message alone would not catch it.
expect "two new runs: escalates and never picks one" "1 | f/other" \
  "$(run_post 'f/old' "$R2")"
expect "…and the two-run escalation reaches no gate" "" \
  "$(run_post 'f/old' "$R2" | grep -o 'GATE-CALLED' || true)"

expect "unreadable run state: escalates, and no gate call" "1 | ESCALATE: the run's state is unreadable" \
  "$(run_post 'f/old' "$RBAD")"

# A DEAD `priest-dispatch` INSIDE $( ) IS SILENT, and Gate B raised the
# branch-recording write as unguarded against it. Measuring says the write is
# already covered: the SAME substitution builds $snap earlier in the same block,
# so `[ -f "$snap" ]` escalates first and the write is never reached. Two guards
# were written for it before this was measured — one testing `[ -d "$(dirname
# "$ref")" ]`, which cannot fail at all because an empty substitution makes the
# dirname `/` — and both were reverted as unreachable. What the block owes is
# that a dead dispatch escalates, not that it escalates at a particular line, so
# that is what this asserts. The main stub set cannot express a failing command,
# which is why there is a second one.
expect "a dead priest-dispatch escalates before anything is written" "1 | ESCALATE: no pre-spawn snapshot at /runs-before-t1" \
  "$(run_post 'f/old' "$R1" "$DEAD")"


# A run already present before the spawn is not "new" — the snapshot is what
# makes the discovery observational rather than a guess, so an empty diff must
# read as zero rather than as the first row.
expect "a pre-existing run is excluded by the snapshot" "1 | ESCALATE: the boundary returned but produced no run" \
  "$(run_post 'f/new' "$R1")"

expect "no snapshot: escalates rather than reading every run as new" "1 | ESCALATE: no pre-spawn snapshot at $STUB/runs-before-t1" \
  "$(run_post ABSENT "$R1")"
expect "…and the no-snapshot escalation reaches no gate" "" \
  "$(run_post ABSENT "$R1" | grep -o 'GATE-CALLED' || true)"


# ---------------------------------------------------------------------------
# THE RE-ENTRY BLOCK IS EXECUTED TOO, and it is the one that needed it most:
# §2·0 says outright that re-entry is the common path, since every answered gate
# goes back through it, yet it was the block with no coverage. It was also added
# in the round that was fixing the "prose is not a check" class, and round 3
# found it shipped $branch with no durable source — read across a turn boundary,
# the exact mistake this file guards Phase 1 against. The guard could not see it:
# it extracts Phase 1's fences, and this block is in §2·0.
S20="$(awk '/^### 2·0/{f=1} /^### 2a/{f=0} f' "$SKILL")"
REENTRY="$(printf '%s\n' "$S20" | awk '/the run is named rather than discovered/{f=1} f' | awk '/^```/{c++;next} c==1')"
expect "the re-entry block was extracted" "yes" \
  "$( [ -n "$REENTRY" ] && echo yes || echo no )"

# Same stubs as the post-notification harness: the enumerator and the gate are
# the only two commands it calls, plus the dispatch path it reads the branch from.
run_reentry() {
  rows="$1"; recorded="$2"
  export STUB_DISPATCH_DIR="$STUB"
  export STUB_GATE_EXIT="${GATE_EXIT:-0}"
  export STUB_RUNS="$STUB/runs.json"
  printf '%s' "$rows" > "$STUB_RUNS"
  rm -f "$STUB/run-t1"
  [ "$recorded" = ABSENT ] || printf '%s\n' "$recorded" > "$STUB/run-t1"
  id=d1; clone=/nowhere; child=t1
  export id clone child
  out="$(PATH="$STUB:$PATH" bash -c "$REENTRY" 2>&1)"; rc=$?
  printf '%s | %s' "$rc" "$(printf '%s' "$out" | tail -1)"
}

ONE='[{"branch":"f/run","state_path":"/s/run","parse_ok":true}]'
TWICE='[{"branch":"f/run","state_path":"/s/a","parse_ok":true},{"branch":"f/run","state_path":"/s/b","parse_ok":true}]'
GONE='[{"branch":"f/other","state_path":"/s/other","parse_ok":true}]'
UNREADABLE='[{"branch":"f/run","state_path":"/s/run","parse_ok":false}]'

expect "re-entry reads the recorded branch and gates on ITS state" "0 | GATE-EXIT 0" \
  "$(run_reentry "$ONE" f/run)"
run_reentry "$ONE" f/run >/dev/null
expect "…on the state of the recorded branch" "GATE-CALLED /s/run" \
  "$(PATH="$STUB:$PATH" bash -c "$REENTRY" 2>&1 | grep -o 'GATE-CALLED /s/run' || true)"
expect "re-entry surfaces the gate's code too" "12 | GATE-EXIT 12" \
  "$(GATE_EXIT=12 run_reentry "$ONE" f/run)"

# The finding that made the block wrong: with no durable record there is nothing
# to read, and the previous version would have taken $branch from the last turn.
expect "no recorded branch: escalates rather than remembering one" "1 | ESCALATE: no recorded run for t1" \
  "$(run_reentry "$ONE" ABSENT)"

expect "run gone from the enumerator: escalates" "1 | ESCALATE: run f/run is no longer enumerated" \
  "$(run_reentry "$GONE" f/run)"

# A bare `-n "$state"` passed here and handed the gate a newline-joined path.
expect "branch enumerating twice: escalates, and names the ambiguity" "1 | ESCALATE: f/run enumerates more than once" \
  "$(run_reentry "$TWICE" f/run)"
expect "…and the ambiguous case reaches no gate" "" \
  "$(run_reentry "$TWICE" f/run | grep -o 'GATE-CALLED' || true)"

expect "unreadable state on re-entry: escalates" "1 | ESCALATE: f/run has unreadable state" \
  "$(run_reentry "$UNREADABLE" f/run)"

# --- priest-prowler in the pipeline ---------------------------------------
# The QA stage sits between the workflow and priest-gleaner. Nothing executes a
# protocol here, so what is held is the source's claims, each as a function run
# on the real file AND on a mutated copy — a check that cannot fail on the
# mutation is not a check.
PSKILL="$ROOT/skills/priest/SKILL.md"
PSTAGE="$ROOT/skills/priest/references/stage-prowler.md"

# The pipeline line in Phase 0c, in order: crusher, then prowler, then gleaner.
prowler_in_order() { # <file> -> 0 when the diagram names crusher → prowler → gleaner
  grep -qE 'priest-crusher \(×N\)  ──►  priest-prowler  ──►  priest-gleaner' "$1"
}
expect "the /priest pipeline runs priest-prowler between the workflow and gleaner" "0" \
  "$(prowler_in_order "$PSKILL"; printf '%s' "$?")"
sed 's/priest-prowler  ──►  priest-gleaner/priest-gleaner  ──►  priest-prowler/' "$PSKILL" > "$W/skill-swapped.md"
expect "…and a diagram with the two swapped is caught" "1" \
  "$(prowler_in_order "$W/skill-swapped.md"; printf '%s' "$?")"

expect "SKILL.md points at the stage reference as a MANDATORY READ" "1" \
  "$(grep -c 'MANDATORY READ before this step:\*\* \[`references/stage-prowler.md`\]' "$PSKILL")"
expect "the landing surface runs priest-prowler after the final review" "1" \
  "$(grep -c 'Then run `priest-prowler` for that child' "$PSKILL")"

# The key: prowler_rungs is read, and `off` skips the stage.
key_turns_off() { # <file> -> 0 when the reference reads prowler_rungs and names off as a skip
  grep -q 'bin/priest-config get prowler_rungs' "$1" \
    && grep -q '| `off` | \*\*nothing — the stage is skipped\*\*' "$1"
}
expect "the stage reads prowler_rungs, and off skips it" "0" \
  "$(key_turns_off "$PSTAGE"; printf '%s' "$?")"
grep -v 'nothing — the stage is skipped' "$PSTAGE" > "$W/stage-nooff.md"
expect "…and a reference without the off arm is caught" "1" \
  "$(key_turns_off "$W/stage-nooff.md"; printf '%s' "$?")"

# Routing: every reopen escalates, nothing measures agreement, a fix is a
# directive, never a write.
routes_honestly() { # <file>
  local flat; flat="$(tr '\n' ' ' < "$1" | tr -s ' ')"
  case "$flat" in *'Every finding with `reopen: true` escalates to the human.'*) ;; *) return 1 ;; esac
  case "$flat" in *'Nothing measures agreement'*) ;; *) return 1 ;; esac
  case "$flat" in *'A fix is a directive that resumes the `priest-crusher` run'*) ;; *) return 1 ;; esac
  case "$flat" in *'Never a write to the run'*'STATE.json'*) ;; *) return 1 ;; esac
  case "$flat" in *'until agreement is measured'*) return 1 ;; esac
  return 0
}
expect "every reopen escalates, and a fix is a directive, never a write" "0" \
  "$(routes_honestly "$PSTAGE"; printf '%s' "$?")"
{ cat "$PSTAGE"; echo 'Every reopen escalates until agreement is measured.'; } > "$W/stage-promise.md"
expect "…and a promise with no mechanism behind it is caught" "1" \
  "$(routes_honestly "$W/stage-promise.md"; printf '%s' "$?")"
# The stage's own skill must not make the promise the reference refuses.
expect "priest-prowler's skill makes no until-agreement-is-measured promise" "0" \
  "$(tr '\n' ' ' < "$ROOT/skills/priest-prowler/SKILL.md" | tr -s ' ' | grep -ci 'until agreement is measured')"

# The stage writes no decision row and never reads the plan.
expect "the stage reference states it writes no decision row" "1" \
  "$(grep -c 'It writes \*\*no decision row\*\*' "$PSTAGE")"
expect "the stage is never handed the plan" "1" \
  "$(grep -c '^\*\*Never hand it the plan\*\*' "$PSTAGE")"

# The docs that name the stage set.
expect "PIPELINE.md's stage table has a priest-prowler column" "1" \
  "$(grep -c '^| | `priest-lurker` | `priest-ripper` | `priest-prowler` | `priest-gleaner` |$' "$ROOT/docs/PIPELINE.md")"
expect "CLAUDE.md's layering list names priest-prowler" "1" \
  "$(grep -c '^skills/priest-prowler/SKILL.md ' "$ROOT/CLAUDE.md")"

# THE SUMMARY AND THE EXIT CHECK LIVE AT EOF, and this comment is here because
# they have been lost twice in this file's short history — once by appending new
# cases after them, once by a refactor that moved a block past them. Either way
# the suite prints its results and then exits on whatever the last command
# returned, so a FAIL is reported and ignored. Anything added below this line is
# not gating.
printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
