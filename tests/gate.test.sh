#!/usr/bin/env bash
# gate.test.sh — bin/priest-gate, the single-run gate predicate.
#
# WHAT THIS HOLDS, and why the exit codes are the subject rather than the lines.
# The command exists so a caller OUTSIDE a boundary can loop on one run's state
# (docs/PIPELINE.md, "the gate relay"). That caller reads the exit code and
# nothing else, so every assertion below is on a code first and a line second.
# A test that checked only the printed text would pass on a command whose
# predicate was inverted.
#
# THE FIXTURES ARE SYNTHETIC AND THAT IS THE RIGHT CALL HERE, unlike
# tests/run-state.test.sh next door, which tests a validator and therefore had to
# run against the real corpus or it would only have proved the validator agreed
# with itself. This command adds no policy of its own — lib/classify.jq decides,
# and tests/classify.test.sh already holds that decision against real states.
# What is unproven here is the MAPPING from a surface to an exit code, and a
# fixture is the only way to reach every arm of it on demand: a clone does not
# contain a crashed run and a parked run to order.
#
# The one thing that would make these fixtures dishonest is drift in the
# classifier's surface vocabulary — a renamed surface would leave this file
# green while the command mapped nothing. The `vocabulary` block at the end is
# the guard: it reads every surface name out of lib/classify.jq and requires the
# ones this file maps to still be there.
#
# WHAT THAT GUARD DOES NOT BUY, stated because an earlier version of this header
# implied it did. It checks a NAME still exists in the classifier; it does not
# check this file has a fixture reaching it. Gate B found the gap that distinction
# hides: `awaiting-agent` was in the vocabulary block and in no fixture, so
# deleting its half of the `case` left this suite green while a real
# awaiting-agent run began reporting exit 0, a named gate. Section 6b does not
# close it either — that block compares distinct exit CODES, and an unbound arm
# sharing a code with a bound one is invisible to it. Coverage of an ARM is held
# by there being a fixture for it, and by nothing else in this file.
#
# Usage: bash tests/gate.test.sh

set -uo pipefail

export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"
# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins. See the long note in tests/run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
CMD="$REPO/bin/priest-gate"
CLASSIFY="$REPO/lib/classify.jq"
pass=0; fail=0

ok()   { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad()  { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }
check(){ if [ "$2" = "$3" ]; then ok "$1 ($3)"; else bad "$1 — want '$3', got '$2'"; fi; }

command -v jq >/dev/null 2>&1 || { echo "SKIP: jq not installed"; exit 77; }
[ -x "$CMD" ] || { echo "SKIP: $CMD is not executable"; exit 77; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

# --- fixtures -----------------------------------------------------------------
# One clone per case, each holding one run at branch f/x. The layout is written
# through the library's own resolver rather than spelled out, for the same reason
# the command resolves it that way: a literal here would be a second place the
# run layout is declared, and it would not move when lib/priest-paths.sh does.
# shellcheck source=../lib/priest-lib.sh
. "$REPO/lib/priest-lib.sh"

mk() { # mk <case> <state json>
  local dir; dir="$TMP/$1"
  local sp; sp="$(priest_state_path "$dir" f/x)"
  mkdir -p "$(dirname "$sp")"
  printf '%s\n' "$2" > "$sp"
  printf '%s' "$dir"
}

# Everything a state needs to reach the arm under test and nothing more. Written
# out rather than trimmed from a run, so these keep saying what they mean.
COMMON='"approved":true,"effort":{"tier":"standard","risk":1},"iteration":{"review":0,"fix":0},"requirements":[],"history":[],"settings":{"source":"s","resolved":{"risk_gate_threshold":6}},"autonomy":"autonomous"'
GATES='"loop_budget":{"acked_through":0,"reason":null},"gate_b":{"passes":[]},"code_review":{"rounds":[]},"merge":{"required":false,"acked":false}'

# A plan gate the classifier will recognise AS a plan gate: plan_assembled wants a
# non-empty requirements list, a define-requirements row with all_covered true,
# and a define-disclaimer row. Without all three it routes phase1-preapproval,
# which is a different surface and would make AC1's exact-match check pass for the
# wrong reason.
PLAN_HISTORY='[{"phase":"define-requirements","all_covered":true,"at":"2026-09-22T10:00:00Z"},{"phase":"define-disclaimer","result":"not-required","at":"2026-09-22T10:01:00Z"}]'
PLAN_REQS='[{"id":"R1","text":"t","covered_by_acs":[1],"status":"pending"}]'

d_plan="$(mk plan-gate "{\"phase\":\"define\",\"expected_next_action\":\"user-approval\",\"approved\":false,\"effort\":{\"tier\":\"standard\",\"risk\":1},\"iteration\":{\"review\":0,\"fix\":0},\"requirements\":$PLAN_REQS,\"history\":$PLAN_HISTORY,\"settings\":{\"source\":\"s\",\"resolved\":{\"risk_gate_threshold\":6}},\"autonomy\":\"autonomous\",\"gates\":{$GATES}}")"
d_push="$(mk push-prompt "{\"phase\":\"handover\",\"expected_next_action\":\"user-push-prompt\",$COMMON,\"landing\":\"direct\",\"pr_url\":null,\"gates\":{$GATES}}")"
d_merge="$(mk merge-gate "{\"phase\":\"handover\",\"expected_next_action\":\"user-approval\",$COMMON,\"gates\":{\"loop_budget\":{\"acked_through\":0,\"reason\":null},\"gate_b\":{\"passes\":[]},\"code_review\":{\"rounds\":[]},\"merge\":{\"required\":true,\"acked\":false,\"reason\":\"autonomous+direct\",\"disclaimer\":null}}}")"
d_run="$(mk running "{\"phase\":\"execute\",\"expected_next_action\":\"auto-continue\",$COMMON,\"gates\":{$GATES}}")"
d_done="$(mk finished "{\"phase\":\"done\",\"expected_next_action\":null,$COMMON,\"gates\":{$GATES}}")"
d_indet="$(mk indeterminate "{\"phase\":\"execute\",\"expected_next_action\":\"banana\",$COMMON,\"gates\":{$GATES}}")"
# `awaiting-agent` shares exit 10 with `live-turn` and is the OTHER half of the
# arm that reports it. Gate B caught that no fixture set it: deleting
# `|awaiting-agent` from the case left this suite at 93/0 while a real
# awaiting-agent run started reporting `GATE awaiting-agent`, exit 0 — a run
# nobody is waiting on, announced as a human gate. Section 6b could not see it
# either, because that block compares distinct CODES and this arm shares one.
d_agent="$(mk awaiting-agent "{\"phase\":\"execute\",\"expected_next_action\":\"awaiting-agent\",$COMMON,\"gates\":{$GATES}}")"
d_park="$(mk parked "{\"phase\":\"gate-b\",\"expected_next_action\":\"user-approval\",$COMMON,\"gates\":{\"loop_budget\":{\"acked_through\":0,\"reason\":null},\"gate_b\":{\"passes\":[{\"n\":1,\"scope\":\"main\",\"reopened\":1,\"self_inflicted\":true},{\"n\":2,\"scope\":\"main\",\"reopened\":1,\"self_inflicted\":true}]},\"code_review\":{\"rounds\":[]},\"merge\":{\"required\":false,\"acked\":false}}}")"
d_bad="$(mk malformed 'this is not json at all {{{')"

g() { # g <clone> [extra args…] → sets $out and $rc
  out="$("$CMD" --repo "$1" --run f/x "${@:2}" 2>&1)"; rc=$?
}

# --- 1. the yield set: three gate members, each reported -----------------------
# AC #3's first half. These are the states a human must answer, and the whole
# command exists so a caller learns about them from the run's own state.

g "$d_plan";  check "plan gate exits 0" "$rc" "0"
g "$d_push";  check "push prompt exits 0" "$rc" "0"
g "$d_merge"; check "merge gate exits 0" "$rc" "0"

# …and each names ITS OWN surface, exactly. A substring test would let
# plan-approval-exception satisfy the plan-approval case, which is a different
# stop with a different answer — the first draft of this criterion did exactly
# that and the critique caught it.
for c in "plan-gate:plan-approval" "push-prompt:push-prompt" "merge-gate:merge-gate"; do
  d="$TMP/${c%%:*}"; want="${c##*:}"
  got="$("$CMD" --repo "$d" --run f/x --json 2>/dev/null | jq -r '.surface')"
  check "${c%%:*} names exactly '$want'" "$got" "$want"
done

# --- 2. the two that are NOT gates --------------------------------------------
# AC #3's second half: "asserting the gate members are reported and the other two
# are not". A predicate that said "gate" here would have a caller summon a human
# to a run nobody is waiting on.

g "$d_run";  check "a running run exits 10" "$rc" "10"
case "$out" in *"not at a gate"*) ok "…and says so in the line" ;;
  *) bad "running run did not say 'not at a gate': $out" ;; esac
got="$("$CMD" --repo "$d_run" --run f/x --json 2>/dev/null | jq -r '.state_class')"
check "…and classes itself running" "$got" "running"

# The other half of the exit-10 arm, and the one Gate B found unbound.
g "$d_agent"; check "a run awaiting a spawned agent exits 10" "$rc" "10"
got="$("$CMD" --repo "$d_agent" --run f/x --json 2>/dev/null | jq -r '.surface')"
check "…via the awaiting-agent surface, not live-turn" "$got" "awaiting-agent"
case "$out" in *GATE*) bad "an awaiting-agent run was announced as a gate: $out" ;;
  *) ok "…and is not announced as a gate" ;; esac
# …and it reaches `crash` by its own route when it goes quiet, which is a second
# classifier arm nothing exercised.
g "$d_agent" --stale-sec 0; check "a quiet awaiting-agent run exits 12" "$rc" "12"

g "$d_done"; check "a finished run exits 11" "$rc" "11"
case "$out" in *"not at a gate"*) ok "…and says so in the line" ;;
  *) bad "finished run did not say 'not at a gate': $out" ;; esac
got="$("$CMD" --repo "$d_done" --run f/x --json 2>/dev/null | jq -r '.state_class')"
check "…and classes itself finished" "$got" "finished"

# (The distinctness of every code this command can return is checked in one place,
# section 6b, over codes OBSERVED rather than written down here.)

# --- 3. crashed is not finished ------------------------------------------------
# The hazard docs/PIPELINE.md names: inside a boundary a run can stop mid-pipeline
# with nothing objecting, because a subagent's turn-end is SubagentStop and the
# plugin registers none. A caller that read that as "done" would report success
# for a truncated run. Same fixture, two --stale-sec values, two answers.

g "$d_run" --stale-sec 999999; check "fresh auto-continue is still running" "$rc" "10"
g "$d_run" --stale-sec 0;      check "quiet auto-continue is crashed" "$rc" "12"
case "$out" in *crashed*) ok "…and the line says crashed" ;;
  *) bad "crash line did not say so: $out" ;; esac

# --- 4. parked is not blocked-on ----------------------------------------------
# `escalate != park` is a design principle (CLAUDE.md): park blocks nobody. The
# distinction has to live in the exit code, because the looping caller reads
# nothing else.

g "$d_park"; check "a parked surface exits 14, not 0" "$rc" "14"
got="$("$CMD" --repo "$d_park" --run f/x --json 2>/dev/null | jq -r '.outcome')"
check "…and the classifier's outcome really is park" "$got" "park"

# --- 5. indeterminate names no gate -------------------------------------------
# An expected_next_action outside the five contract values. The classifier
# returns `unclassified` — it declines to say — and the command must not turn
# that into a named gate.

g "$d_indet"; check "an unclassified state exits 13" "$rc" "13"
case "$out" in *indeterminate*) ok "…and the line says indeterminate" ;;
  *) bad "indeterminate line did not say so: $out" ;; esac
for s in plan-approval push-prompt merge-gate clarify-forwarded inconclusive-ac; do
  case "$out" in *"$s"*) bad "indeterminate line invented the gate name '$s': $out" ;;
    *) ok "…and does not name '$s'" ;; esac
done

# --- 6. malformed and absent are distinct, and neither is an answer ------------
# AC #4. The failure this prevents is the one that makes a predicate dangerous:
# an unreadable file answering "not at a gate", which a caller cannot tell from a
# genuine no.

g "$d_bad"; check "a malformed STATE.json exits 2" "$rc" "2"
out="$("$CMD" --repo "$d_run" --run f/nope 2>&1)"; rc=$?
check "an absent STATE.json exits 3" "$rc" "3"

# EVERY shape that is not one JSON object, enumerated — because both review
# rounds under-counted this set and the miss was load-bearing each time.
#
# Round 1 shipped an array fixture with a comment claiming `jq -r '.phase'`
# succeeds on it. It does not (exit 5), so the assertion passed via the parse read
# and never reached the guard it was named for. Round 2 shipped a `null` fixture
# claiming null was the ONLY shape reaching the guard. Also wrong: an empty file
# and a whitespace-only file reach it too. And under BOTH of those, a
# multi-document file passed every guard and was reported `exit 0 — GATE
# unclassified`, over four lines: an unreadable file telling a caller a human is
# blocked at a named gate.
#
# So the fixtures are the enumeration now, not an example of it. Each of these
# must be exit 2, and `multi-doc` is the one that was silently exit 0.
for shape in 'array:[1,2,3]' 'null:null' 'string:"a string"' 'number:42' \
             'empty:' 'whitespace:   ' 'trailing:{"phase":"x"}xx' \
             'multi-doc:{"phase":"a"}
{"phase":"b"}'; do
  name="${shape%%:*}"; body="${shape#*:}"
  d="$(mk "notobj-$name" "$body")"
  g "$d"; check "a $name STATE.json exits 2" "$rc" "2"
  n="$("$CMD" --repo "$d" --run f/x 2>&1 | wc -l | tr -d ' ')"
  check "…on exactly one line" "$n" "1"
done

# --- 6b. every state this command can report gets its OWN code -----------------
# The property the caller's loop actually rests on, and the one a copy-paste
# between two branches would break while every assertion above stayed green.
#
# The codes are COLLECTED FROM THE COMMAND, never written down here. An earlier
# draft of this block compared a list of literals against itself — `printf '0\n10\n11'
# | sort -u | wc -l` is 3 whatever the command does — which is a check that cannot
# fail, the exact defect AC pre-flight exists to catch, sitting inside the test
# meant to hold the mapping.
observed=""
for d in "$d_plan" "$d_run" "$d_done" "$d_indet" "$d_park" "$d_bad"; do
  "$CMD" --repo "$d" --run f/x >/dev/null 2>&1; observed="$observed$?"$'\n'
done
"$CMD" --repo "$d_run" --run f/x --stale-sec 0 >/dev/null 2>&1; observed="$observed$?"$'\n'
"$CMD" --repo "$d_run" --run f/nope >/dev/null 2>&1; observed="$observed$?"$'\n'
n_all="$(printf '%s' "$observed" | grep -c . )"
n_uniq="$(printf '%s' "$observed" | sort -u | grep -c . )"
check "eight distinguishable states returned eight distinct codes" "$n_uniq" "$n_all"
got="$(printf '%s' "$observed" | sort -n | tr '\n' ' ')"
check "…and they are the documented set" "$got" "0 2 3 10 11 12 13 14 "

# --- 7. flags ------------------------------------------------------------------
# AC #9. Each of these had no covering criterion until the critique asked.

got="$("$CMD" --repo "$d_merge" --run f/x --json 2>/dev/null | jq -e -r '.surface, .outcome, .exit' | tr '\n' ' ')"
check "--json carries surface, outcome and exit" "$got" "merge-gate escalate 0 "

out="$("$CMD" --repo "$d_run" --state /nowhere 2>&1)"; rc=$?
check "--state together with --repo is refused" "$rc" "1"
case "$out" in *"pass it alone"*) ok "…and says why" ;;
  *) bad "the conflict message did not explain: $out" ;; esac

out="$("$CMD" 2>&1)"; rc=$?
check "no --run and no --state is refused" "$rc" "1"

out="$("$CMD" --repo "$d_run" --run f/x --stale-sec abc 2>&1)"; rc=$?
check "a non-numeric --stale-sec is refused" "$rc" "1"

# The SETTING is the half that was unvalidated, and the exit code is the whole
# point of the case. `--argjson stale_sec` fails on a non-integer, the classifier
# evaluates to nothing, and the command used to report exit 2 — MALFORMED — for a
# state file that parses perfectly. That is the command accusing the run of a
# defect belonging to the operator's config, on the one channel the caller reads.
out="$(PRIEST_CRASH_STALE_SEC=600s "$CMD" --repo "$d_run" --run f/x 2>&1)"; rc=$?
check "a non-numeric crash_stale_sec SETTING exits 1, not 2" "$rc" "1"
case "$out" in *"crash_stale_sec setting"*) ok "…and names the setting, not the run" ;;
  *) bad "the refusal blamed the wrong thing: $out" ;; esac
# The same state with the setting sane still reads correctly — so the check above
# is about the setting and not about some unrelated breakage in the fixture.
g "$d_run"; check "…and the same state still reads 10 with the setting unset" "$rc" "10"

out="$("$CMD" --nonsense 2>&1)"; rc=$?
check "an unknown flag is refused" "$rc" "1"

out="$("$CMD" --help 2>&1)"; rc=$?
check "--help exits 0" "$rc" "0"
case "$out" in *"Exit:"*) ok "…and prints the Exit: contract, which is what a caller needs" ;;
  *) bad "--help did not reach the Exit: contract — the header slice is cutting it" ;; esac
for c in 10 11 12 13 14; do
  case "$out" in *"$c "*) ok "…and documents exit $c" ;;
    *) bad "--help does not document exit $c" ;; esac
done

# --- 8. --state reads the file directly ---------------------------------------
sp="$(priest_state_path "$d_merge" f/x)"
out="$("$CMD" --state "$sp" 2>&1)"; rc=$?
check "--state alone reads the file" "$rc" "0"

# --- 9. one line, every reporting path ----------------------------------------
# The transcript contract calls for one line or nothing from a command a caller
# runs for bookkeeping. A predicate that printed a paragraph would defeat the
# reason this command exists rather than priest-shadow.
for d in "$d_plan" "$d_push" "$d_merge" "$d_run" "$d_done" "$d_indet" "$d_park" "$d_bad"; do
  n="$("$CMD" --repo "$d" --run f/x 2>&1 | wc -l | tr -d ' ')"
  check "one line from $(basename "$d")" "$n" "1"
done

# …INCLUDING when the state is one valid object whose `.phase` is not a
# single-line scalar. This loop ran only over well-formed fixtures until round 3,
# so a `.phase` holding a container put pretty-printed JSON into the middle of the
# line — four lines where the caller is promised one — and every assertion here
# stayed green. The exit code was never wrong; the line was.
C_RUN='"expected_next_action":"auto-continue","approved":true,"effort":{"tier":"standard"},"iteration":{"review":0,"fix":0},"history":[],"requirements":[],"settings":{"source":"s","resolved":{}},"gates":{"loop_budget":{"acked_through":0},"gate_b":{"passes":[]},"code_review":{"rounds":[]},"merge":{"required":false,"acked":false}}'
for p in 'array:[1,2]' 'object:{"a":1}' 'newline:"a\nb"' 'tab:"a\tb"' 'number:7' 'bool:true'; do
  name="${p%%:*}"; val="${p#*:}"
  d="$(mk "phase-$name" "{\"phase\":$val,$C_RUN}")"
  n="$("$CMD" --repo "$d" --run f/x 2>&1 | wc -l | tr -d ' ')"
  check "one line with a $name .phase" "$n" "1"
  g "$d"; check "…and the exit code is still right" "$rc" "10"
done

# An unreadable state file is not a malformed one, and the line must not say it
# is — that sends an operator to edit a file whose contents are fine. The exit
# stays 2: from a caller's side, unopenable and unparseable are the same answer.
d_perm="$(mk unreadable "{\"phase\":\"execute\",$C_RUN}")"
perm_sp="$(priest_state_path "$d_perm" f/x)"
chmod 000 "$perm_sp"
if [ -r "$perm_sp" ]; then
  # Running as root, or on a filesystem that ignores the mode. Skipping loudly
  # rather than asserting something the environment cannot produce.
  printf 'note: this environment ignores chmod 000; the unreadable case is unverifiable here, not passing.\n'
else
  g "$d_perm"; check "an unreadable STATE.json exits 2" "$rc" "2"
  case "$out" in *"cannot read"*) ok "…and says it could not read it, not that it is malformed" ;;
    *) bad "the unreadable case blamed the file's shape: $out" ;; esac
fi
chmod 644 "$perm_sp"

# --- 10. read-only --------------------------------------------------------------
# Not a substitute for tests/lifecycle-skills.test.sh's static sweep — that reads
# the source, this watches the behaviour. Both directions have been wrong before.
before="$(find "$d_merge" -type f -exec shasum {} \; | sort | shasum | cut -d' ' -f1)"
"$CMD" --repo "$d_merge" --run f/x >/dev/null 2>&1
"$CMD" --repo "$d_merge" --run f/x --json >/dev/null 2>&1
after="$(find "$d_merge" -type f -exec shasum {} \; | sort | shasum | cut -d' ' -f1)"
check "reading a run changes no byte of it" "$after" "$before"

# --- 11. the vocabulary this file maps still exists ----------------------------
# The guard named at the top. These fixtures are synthetic, so a surface renamed
# in lib/classify.jq would leave every assertion above green while the command
# mapped a name that no longer occurs. Reading the names back out of the
# classifier is what keeps the fixtures bound to it.
#
# COMMENTS ARE STRIPPED FIRST, and that is the whole strength of this block. The
# first draft grepped the file as-is, and lib/classify.jq mentions several of
# these names in prose as well as in code — `terminal` and `push-prompt` each
# occur twice, only once outside a comment. So a rename in the code that left the
# comment mention behind would have kept this green while saying in its own
# header that it reads the names out of the classifier. Gate A's verifier caught
# that the guard was weaker than its header claimed.
classify_code="$(sed 's/#.*//' "$CLASSIFY")"
for s in terminal live-turn awaiting-agent crash unclassified merge-gate push-prompt plan-approval gate-b-self-inflicted; do
  if printf '%s\n' "$classify_code" | grep -q "\"$s\""; then ok "classify.jq still emits '$s'"
  else bad "classify.jq no longer emits '$s' — this file's mapping is stale"; fi
done

# --- 12. the header's worked loop is EXECUTED, not just read ------------------
# THREE published idioms in this header were wrong, and each was found by a
# reviewer rather than by a test: `until priest-gate …` (stops only on 0, so it
# spins on 11/12/14), then `cmd; rc=$?` (dies under a caller's `set -e` before it
# reads the status, exiting 10 without entering the loop body once). Both were
# written down without being run.
#
# So the example is lifted OUT of the header and executed, the way
# tests/resume.test.sh lifts the orphan-recovery commands out of a skill. The
# extraction is deliberately literal — it takes the commented block between the
# `while :; do` line and its `done`, strips the comment prefix, and runs THAT. If
# someone rewrites the example, this runs the rewrite; if they delete it, the
# extraction comes back empty and fails loudly rather than passing vacuously.
#
# Run under `bash -e`, because that is the caller this class of bug hides from.
#
# EXACTLY WHAT THIS HOLDS, AND WHAT IT DOES NOT — measured by Gate B, which
# mutated the header and watched this block stay green, so the bound is observed
# rather than reasoned:
#
#   It holds  — the example survives a caller's `set -e`, and it polls while the
#               run answers 10 and stops when the answer changes.
#   It misses — a break condition that is wrong for a code this fixture never
#               produces. `case "$rc" in 10|14) ;; *) break ;; esac` in the header
#               passes here and would loop forever on a parked run, which is the
#               SAME class as the `until` bug this block was added to end.
#   It misses — the example's flags. The stub below shadows `priest-gate` with a
#               function taking no `"$@"`, so the header's control flow is what
#               runs, never its invocation: a header naming `--clone`/`--branch`,
#               which the real command rejects with exit 1, also passes here.
#
# Closing either needs a stub sequence returning each non-10 code, and a stub that
# forwards and asserts its arguments. Both are recorded as follow-ups rather than
# built: this run is at its Gate B cap, so there is no pass left to verify a
# change to the thing that verifies. Writing the bound down is what keeps the next
# reader from taking this block for more than it is — which is the exact mistake
# the vocabulary block's header above records making.
loop_src="$(awk '/^#   while :; do/,/^#   done/ { sub(/^#   /, ""); print }' "$CMD")"
if [ -z "$loop_src" ]; then
  bad "could not extract the worked loop from $CMD — the header's example moved or went away"
else
  ok "extracted the header's worked loop ($(printf '%s\n' "$loop_src" | wc -l | tr -d ' ') lines)"
  # A fixture the loop will poll once and then leave: auto-continue reads 10 on
  # the first call, and `--stale-sec 0` makes the second call read 12, so the loop
  # terminates on its own rather than on a safety counter.
  loop_fix="$(mk loop-idiom "{\"phase\":\"execute\",\"expected_next_action\":\"auto-continue\",$COMMON,\"gates\":{$GATES}}")"
  # shellcheck disable=SC2016  # the single quotes are the point: these lines are
  # WRITTEN INTO a generated script and must expand when that script runs, not
  # when this one writes it. Expanding here would bake in $rc/$clone/$STALE from
  # the test's own shell and the extracted example would never see its own values.
  {
    printf 'set -e\n'
    printf 'clone=%s; branch=f/x\n' "$loop_fix"
    printf 'priest_gate() { "%s" --repo "$clone" --run "$branch" --stale-sec "$STALE" >/dev/null; }\n' "$CMD"
    # Shadow the command name the example calls, so the extracted text runs
    # verbatim against this fixture instead of needing a PATH install.
    printf 'STALE=999999\n'
    printf 'priest-gate() { priest_gate; }\n'
    printf 'sleep() { STALE=0; }\n'
    printf '%s\n' "$loop_src"
    printf 'echo "TERMINATED rc=$rc"\n'
  } > "$TMP/loop-idiom.sh"
  loop_out="$(bash "$TMP/loop-idiom.sh" 2>&1)"; loop_rc=$?
  check "the header's loop survives a caller's set -e" "$loop_rc" "0"
  case "$loop_out" in
    *"TERMINATED rc=12"*) ok "…and it polled, then stopped on the run going quiet (12)" ;;
    *) bad "the header's loop did not terminate as documented: ${loop_out:-<no output>}" ;;
  esac
fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
