#!/usr/bin/env bash
# quiet-commands.test.sh — priest's own bookkeeping commands print one line or
# nothing, and the skill's call sites ask them to.
#
# THE DEFECT THIS HOLDS. The transcript contract in skills/priest/SKILL.md closed
# the vocabulary of lines priest may TYPE, and left the output of the commands it
# RUNS ungoverned — one sentence, "that is the harness rendering them, not you".
# But the same contract also forbids typing a count ("forward the command's
# bytes"), so every event line costs a command call. The two rules together made
# the transcript mostly command output: measured on one dispatch, four compliant
# event lines against sixteen command blocks. The pre-flight step alone spent 27
# lines on `priest-contract-drift` and 8 on `priest-context --profiles` to reach a
# step whose contract is an exit status.
#
# So each of these commands gained a quiet form, and this file holds BOTH halves,
# because either alone rots:
#   - a command that keeps its quiet form while the skill stops passing the flag
#     is a fix nobody uses (group 3);
#   - a call site that keeps the flag while the command's quiet form grows back to
#     a paragraph is a flag that no longer means anything (group 2).
#
# THE SECOND DEFECT, and it is the one that made a quiet form dangerous rather
# than merely absent: `priest-contract-drift` had NO drift verdict and NO `exit 3`.
# The file ended at the `if [ "$drift" -eq 0 ]` block, and a bash `if` whose
# condition is false with no `else` returns 0 — so a drifted contract printed its
# DRIFT lines and exited 0, byte-identical to in-sync, against the script's own
# documented "3 = drifted". A --quiet form over that would have printed one
# confident line about a plugin that had moved. Group 4 holds the exit codes, and
# holds them by FORCING A REAL DRIFT rather than by trusting the in-sync path,
# because in-sync was never the broken direction.
#
# WHAT QUIET MAY NOT DO is turn a qualified verdict into silence. R3's rule is
# that an unverified loaded root must not read as a clean bill of health, and
# silence is the strongest clean bill there is. Group 5 asserts that the only
# silent case is the unqualified pass.
#
# Usage: bash tests/quiet-commands.test.sh

set -uo pipefail

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
BIN="$REPO/bin"
SKILL="$REPO/skills/priest/SKILL.md"

command -v jq  >/dev/null 2>&1 || { echo "SKIP: jq not installed";  exit 77; }
command -v git >/dev/null 2>&1 || { echo "SKIP: git not installed"; exit 77; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
# The protocol as ONE text: SKILL.md plus the references it sends the reader to.
# This file asserts what the protocol says, not which file says it — see
# tests/lib/priest-spec.sh.
. "$REPO/tests/lib/priest-spec.sh"
SKILL="$TMP/priest-spec.md"; priest_spec "$REPO" > "$SKILL"
# Never through the real config, error log or decision log — all three are
# instruments, and a suite that provokes refusals into them measures itself.
export PRIEST_CONFIG=/dev/null
export PRIEST_ERROR_LOG="$TMP/errors.jsonl"
export PRIEST_LOG="$TMP/decisions.jsonl"

pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

# Counts NON-EMPTY lines. A quiet form that prints a bare newline has printed
# nothing a reader sees, and `wc -l` would call that one line — which would make
# the bound below fail for a command that is behaving.
lines() { printf '%s' "$1" | grep -c . ; }

CLONE="$TMP/clone"; mkdir -p "$CLONE"; git -C "$CLONE" init -q . 2>/dev/null

# --- 0. SELF-CHECK -----------------------------------------------------------
# Per tests/one-prompt.test.sh: a fixture that stopped being built makes every
# assertion over it vacuously true, which is a green tick over an unexamined
# claim. The forced-drift fixture is the one that matters — group 4 is meaningless
# against a plugin that is in sync.
[ -f "$SKILL" ] && ok "self-check: the priest skill is readable" \
                || bad "self-check: $SKILL missing — groups 3 are vacuous"

PLUGIN_SRC="$REPO/plugins/priest-crusher"
BROKEN="$TMP/priest-crusher-broken"
if [ -d "$PLUGIN_SRC" ]; then
  cp -R "$PLUGIN_SRC" "$BROKEN"
  # One needle, removed from the file priest-contract-drift checks it in. Chosen
  # because check_doc greps for it literally, so its absence is a genuine field
  # drift and not a synthetic exit code.
  BSKILL="$BROKEN/skills/priest-crusher/SKILL.md"
  if [ -f "$BSKILL" ] && grep -q 'define-requirements' "$BSKILL"; then
    perl -pi -e 's/define-requirements/DEFINE-REQ-REMOVED/g' "$BSKILL"
    ok "self-check: the forced-drift fixture really removed the needle"
  else
    bad "self-check: could not force a drift — group 4 is vacuous"
  fi
else
  bad "self-check: no plugin at $PLUGIN_SRC — group 4 is vacuous"
fi

# --- 1. THE ZERO BOUNDARY ----------------------------------------------------
# An empty dispatch store, first, for the same reason tests/preflight-volume.test.sh
# puts it first: it is the path a render change breaks without anything noticing.
out="$("$BIN/priest-pending" --repo "$CLONE" --quiet 2>&1)"; rc=$?
if [ "$(lines "$out")" -eq 0 ] && [ "$rc" -eq 0 ]; then
  ok "priest-pending --quiet on an empty store: silent, exit 0"
else
  bad "priest-pending --quiet on an empty store printed $(lines "$out") line(s), exit $rc: $out"
fi

# --- 2. THE ONE-LINE BOUND ---------------------------------------------------
# Every quiet form, bounded at one line. The bound is ONE and not "fewer than
# before": a two-line quiet mode is the verbose one with fewer lines, and the
# whole point of the form is that an event line's worth of output is one line.
bound1() { # <label> <output>
  local n; n="$(lines "$2")"
  if [ "$n" -le 1 ]; then ok "$1 prints $n line(s) (bound 1)"
  else bad "$1 prints $n line(s), bound is 1:
$2"; fi
}

bound1 "priest-contract-drift --quiet (in sync)" \
  "$("$BIN/priest-contract-drift" --quiet --loaded "$PLUGIN_SRC" 2>&1)"
bound1 "priest-contract-drift --quiet (loaded unverified)" \
  "$("$BIN/priest-contract-drift" --quiet 2>&1)"
bound1 "priest-route-sources --quiet" \
  "$("$BIN/priest-route-sources" --quiet "some task text" 2>&1)"
# BOTH SIZES, and the populated one is the point. The first draft of this file
# bounded --profiles only against a nonexistent profile dir — input size zero,
# the one case that is one line whatever the code does. The per-profile reading
# is a LOOP, so a quiet gate on the "no profiles" branch alone left the bound
# holding at n=0 and nowhere else, and this assertion reported `prints 1 line(s)`
# over a command that printed one line per profile. A bound tested only where the
# input is empty is not a bound.
bound1 "priest-context --profiles --quiet (empty)" \
  "$(PRIEST_PROFILE_DIR="$TMP/no-profiles" "$BIN/priest-context" --profiles --quiet 2>&1)"

PROFS="$TMP/profiles"; mkdir -p "$PROFS"
for pn in acme beta gamma; do
  printf '{"profile":"%s","sources":[{"id":"%s-slack","kind":"slack"}]}\n' "$pn" "$pn" > "$PROFS/$pn.json"
done
# A profile that will not parse, because it is the branch that prints a DIFFERENT
# line in the loop and so could grow the quiet form back to two.
printf 'not json at all\n' > "$PROFS/broken.json"
prof_out="$(PRIEST_PROFILE_DIR="$PROFS" "$BIN/priest-context" --profiles --quiet 2>&1)"
bound1 "priest-context --profiles --quiet (4 profiles, 1 unreadable)" "$prof_out"
# …and the one line must still carry what the four lines carried. A quiet form
# that meets the bound by dropping the answer is worse than one that overruns it.
case "$prof_out" in
  *"4 profile(s)"*) ok "the quiet profiles line carries the count" ;;
  *)                bad "the quiet profiles line has no count: '$prof_out'" ;;
esac
case "$prof_out" in
  *acme*beta*gamma*) ok "the quiet profiles line names the profiles" ;;
  *)                 bad "the quiet profiles line drops the names: '$prof_out'" ;;
esac
# NAMES the unreadable one, not just counts it: a count sends the reader to the
# verbose reading to find out which file to fix, which is the trip the quiet form
# exists to save.
case "$prof_out" in
  *"unreadable: broken"*) ok "the quiet profiles line names the unreadable one" ;;
  *)                      bad "the quiet profiles line hides which profile is unparseable: '$prof_out'" ;;
esac
# The verbose reading still gives a line each, so the fold is a quiet-form choice
# and not a loss of the per-profile detail.
prof_v="$(PRIEST_PROFILE_DIR="$PROFS" "$BIN/priest-context" --profiles 2>&1)"
if [ "$(lines "$prof_v")" -ge 4 ]; then
  ok "the verbose profiles reading still prints one line per profile ($(lines "$prof_v"))"
else
  bad "the verbose profiles reading collapsed too: $(lines "$prof_v") line(s)"
fi

DID="$("$BIN/priest-dispatch" --open "a bounded task" --repo "$CLONE" --quiet 2>&1)"
bound1 "priest-dispatch --open --quiet" "$DID"
# …and the one line it does print must still be the ID, not a note. A quiet form
# that drops the value instead of the note is worse than no quiet form.
if [ -d "$CLONE/.priest/dispatch/$DID" ]; then
  ok "priest-dispatch --open --quiet still prints the id, not the note"
else
  bad "priest-dispatch --open --quiet printed '$DID', which is not a dispatch id"
fi

out="$("$BIN/priest-dispatch" --record "$DID" --repo "$CLONE" --phase 1 --quiet 2>&1)"; rc=$?
if [ "$(lines "$out")" -eq 0 ] && [ "$rc" -eq 0 ]; then
  ok "priest-dispatch --record --quiet: silent, exit 0"
else
  bad "priest-dispatch --record --quiet printed $(lines "$out") line(s), exit $rc: $out"
fi
# The write still happened. A quiet form that skipped the work would pass every
# bound above, which is why silence is checked against the record and not alone.
if [ "$(jq -r '.phase' "$CLONE/.priest/dispatch/$DID/dispatch.json" 2>/dev/null)" = "1" ]; then
  ok "priest-dispatch --record --quiet still wrote the record"
else
  bad "priest-dispatch --record --quiet was silent because it did nothing"
fi

# --- 3. THE CALL SITES ASK FOR IT --------------------------------------------
# Bound to the skill, because a quiet form no call site passes is dead code. The
# needles are the invocation as the skill spells it, so a site that drops `--quiet`
# fails here even though the command still supports it.
site() { # <label> <needle>
  if grep -qF -- "$2" "$SKILL"; then ok "skill call site: $1"
  else bad "skill call site: $1 — no '$2' in $(basename "$SKILL")"; fi
}
site "pre-flight, one command"   'priest-preflight --repo <clone> --loaded "<dir>" --verbatim <tmpfile>'
site "dispatch --open"           'priest-dispatch --open "<the task verbatim>" --repo <clone> --quiet'
site "route-sources"             'bin/priest-route-sources "<task>" --quiet'
site "context --profiles"        "bin/priest-context --profiles --quiet"

# And the rule itself, so the sites are not five coincidences. Matched against a
# flattened copy per tests/transcript.test.sh: these are greps over prose, and
# prose reflows without one word changing.
flat="$(tr '\n' ' ' < "$SKILL" | tr -s ' ')"
for phrase in \
  "one line or nothing" \
  "No waiting line" \
  "No pre-flight conclusion" \
  "No exploratory re-reading of an artifact you have already validated" \
  "There is no agent type called"
do
  case "$flat" in
    *"$phrase"*) ok "contract states: $phrase" ;;
    *)           bad "contract no longer states: $phrase" ;;
  esac
done

# --- 3a. THE PRE-FLIGHT IS ONE COMMAND AND ONE LINE --------------------------
# The four-command block is what a run composed into `bash` blocks with `echo`
# separators, and then went past entirely — ~170 lines before the first stage,
# ~150 of them priest reading its own version and rules. A flag governs a call
# site; the call sites were correct. What was missing was a call site for the
# QUESTION. So this asserts the consolidated command exists, is bounded, and that
# the skill no longer offers the four-command form to compose.
pf_out="$("$BIN/priest-preflight" --repo "$CLONE" --loaded "$PLUGIN_SRC" 2>&1)"; pf_rc=$?
bound1 "priest-preflight (nothing to report)" "$pf_out"
case "$pf_out" in
  preflight:*) ok "the preflight line is prefixed and readable" ;;
  *)           bad "the preflight line is not recognisable: '$pf_out'" ;;
esac
[ "$pf_rc" -eq 0 ] && ok "preflight exits 0 when nothing needs the human" \
                   || bad "preflight exits $pf_rc on a clean tree, want 0"

# A drifted contract must reach the caller through preflight too, or the
# consolidation would have swallowed the very defect the last change fixed.
if [ -d "$BROKEN" ]; then
  pfd="$(PRIEST_PLUGIN_ROOT="$BROKEN" "$BIN/priest-preflight" --repo "$CLONE" 2>&1)"; pfd_rc=$?
  bound1 "priest-preflight (contract drifted)" "$pfd"
  [ "$pfd_rc" -eq 3 ] && ok "preflight exits 3 when the contract has drifted" \
                      || bad "preflight exits $pfd_rc on a drifted contract, want 3"
  case "$pfd" in
    *DRIFTED*) ok "the preflight line names the drift" ;;
    *)         bad "the preflight line hides the drift: '$pfd'" ;;
  esac
fi

# --verbatim KEEPS the reading rather than discarding it. A one-line command that
# threw the full output away would be hiding, which is the thing this change was
# explicitly told not to do.
VB="$TMP/preflight-verbatim.txt"
"$BIN/priest-preflight" --repo "$CLONE" --loaded "$PLUGIN_SRC" --verbatim "$VB" >/dev/null 2>&1
if [ -s "$VB" ] && grep -q '=== drift (exit' "$VB" && grep -q '=== version (exit' "$VB"; then
  ok "--verbatim keeps every check's reading and exit code ($(lines "$(cat "$VB")") lines, off-screen)"
else
  bad "--verbatim did not capture the full reading"
fi

# The class-level rules — the ones the per-site flags could not carry.
for phrase in \
  "The commands you run are a closed set too" \
  "never diagnose your own installation" \
  "nothing gets batched behind an" \
  "It spawns detached" \
  "Spend no \`note\` on it" \
  "Run no command here"
do
  case "$flat" in
    *"$phrase"*) ok "contract states: $phrase" ;;
    *)           bad "contract no longer states: $phrase" ;;
  esac
done

# THE FOREGROUND DEMAND MUST STAY WITHDRAWN. It asked for the live elapsed
# counter a foreground tool call renders — a real signal — but the stage spawn
# mechanism this contract mandates is a subagent, and the Agent tool has no
# foreground form. So every compliant run paid an off-vocabulary `note` saying it
# could not comply: a rule that costs the lines it was written to save. It reads
# as an obvious re-add ("give the human a progress signal"), which is why the
# withdrawal is pinned rather than left to memory.
if grep -qiF 'Spawn it in the FOREGROUND' "$SKILL"; then
  bad "the unsatisfiable foreground-spawn demand is back"
else
  ok "the foreground-spawn demand stays withdrawn"
fi

# PRIEST'S OWN PLUMBING RUNS IN SUBAGENT STEPS. A flag governs what a command
# prints; it cannot stop the command BLOCK from rendering, which is why eight quiet
# commands still filled a screen. The first answer ran them behind a subagent
# writing a scratch file — a spawn, a file and a TURN BOUNDARY between two things
# priest meant to do (spawn, then read the file) — and runs bridged it by hand with
# `until [ -f … ]` polls and waiting lines. The second answer put Phase 0 back
# inline. The third keeps the boundary and removes what invited bridging it: a
# step's result IS its return, so the spawn is the last tool call of its turn and
# the notification is the only resume.
#
# THE SCRATCH-FILE HAND-OFF MUST STAY GONE, not merely be discouraged. A file that
# still describes it leaves it available to re-adopt.
for phrase in \
  "Phase 0 is one command and one line" \
  "The main thread's allowed actions are three: Agent calls, AskUserQuestion and event lines" \
  "writes no file for the main thread to read" \
  "run a command this file does not name"
do
  case "$flat" in
    *"$phrase"*) ok "the subagent-step rule states: $phrase" ;;
    *)           bad "the subagent-step rule no longer states: $phrase" ;;
  esac
done

for gone in \
  "Spawn one **general-purpose** subagent for the whole phase" \
  "The subagent copies output; it never reports it" \
  "phase0-plumbing"
do
  case "$flat" in
    *"$gone"*) bad "the subagent plumbing hand-off is back in the file: $gone" ;;
    *)         ok "the subagent plumbing hand-off stays gone: $gone" ;;
  esac
done

# AND THE PHASE MUST REALLY BE ONE COMMAND, counted rather than claimed. A
# paragraph saying "one command" beside three fenced commands is the drift this
# check exists for — it is also how the phase grew to eight the first time.
P0="$(awk '/^## Phase 0 — Pre-flight/{f=1} /^## Phase 0a/{f=0} f' "$SKILL")"
P0_CMDS="$(printf '%s\n' "$P0" | grep -c '^```bash')"
if [ "$P0_CMDS" -eq 1 ]; then
  ok "Phase 0 instructs exactly one command block (counted: $P0_CMDS)"
else
  bad "Phase 0 instructs $P0_CMDS command blocks — its contract is one"
fi
case "$P0" in
  *"--resolve"*) ok "the one command is the resolving form" ;;
  *)             bad "Phase 0's command does not pass --resolve — the phase would need more commands" ;;
esac

# AND THE RULE HAS NO PHASE 2 CARVE-OUT ANY MORE. Phase 2 used to keep its
# recording commands inline, on the argument that a decision record beside a gate
# should not be hidden. The record now travels in the next step's prompt, so the
# carve-out must not come back as a quiet exception: the rule states where the
# answers go instead.
case "$flat" in
  *"Phase 2 keeps its commands inline"*)
    bad "the Phase 2 inline carve-out is back — the main thread would run commands again" ;;
  *)
    ok "no Phase 2 inline carve-out" ;;
esac
case "$flat" in
  *"Gate answers are recorded by the next subagent step"*)
    ok "the rule names where a gate answer is recorded" ;;
  *)
    bad "the rule no longer says gate answers are recorded by the next subagent step" ;;
esac

# PHASE 0b RUNS NO COMMAND AT ALL. Its table is the `ask=` clause Phase 0
# already read, so a reading here would be a second resolution of a question
# already answered — and the twelve-row `priest-config show` it used to run was
# one of the eight blocks. The hazard is a future edit "clarifying" the table by
# naming `show`, or a `get` per row, which is how the phase grew the first time.
# Scoped to the subsection that RESOLVES the table. Phase 0b's later
# subsections show commands a USER types — the `settled by` examples that make a
# row stop being asked, and priest-sound — and those are not this phase reading
# its own settings.
P0B="$(awk '/^### What goes in it/{f=1} /^### How to ask it/{f=0} f' "$SKILL")"
P0B_N="$(printf '%s\n' "$P0B" | grep -c .)"
if [ "$P0B_N" -gt 10 ]; then
  ok "self-check: Phase 0b's resolution subsection extracted ($P0B_N lines)"
else
  bad "self-check: Phase 0b's resolution subsection did not extract — the next check is vacuous"
fi
P0B_CMDS="$(printf '%s\n' "$P0B" | grep -c '^```bash')"
if [ "$P0B_CMDS" -eq 0 ]; then
  ok "Phase 0b resolves its table with no command block (counted: $P0B_CMDS)"
else
  bad "Phase 0b runs $P0B_CMDS command blocks to resolve a table the ask= clause already answered"
fi
case "$flat" in
  *"Run no command here"*) ok "Phase 0b says so outright" ;;
  *)                       bad "nothing stops Phase 0b resolving its table a second time" ;;
esac

# The four-command form must be GONE, not merely supplemented: leaving it in the
# file leaves it available to compose, which is the whole defect.
if grep -qF 'priest-pending --repo <clone> --quiet' "$SKILL"; then
  bad "the four-command pre-flight block is still in the skill to compose"
else
  ok "the four-command pre-flight block is gone, not just supplemented"
fi

# --- 3b. THE COMMAND THAT IS NO LONGER A CALL SITE (R66) ---------------------
# `priest-pending` used to run at Phase 0 and was deliberately exempt from the
# one-line bound: a blocked run is the user's own runs, so a one-line cap would
# have damaged the reading. R66 dropped the CALL SITE instead, which settles the
# bound question by removing its subject — several lines per blocked run, in front
# of the gates of a run they are not about, is the noise the contract exists to
# remove whether or not it is capped.
#
# Two directions, because the regression could arrive as either. The command must
# be gone from priest-preflight, and the skill must not reinstate it as a report:
# the first version of this drop was a DEMOTION from gate to report, and the
# report is what R66 removes.
if grep -q 'priest-pending' "$BIN/priest-preflight"; then
  case "$(grep 'priest-pending' "$BIN/priest-preflight")" in
    *run_check*) bad "priest-preflight runs priest-pending again — R66 dropped that call site" ;;
    *)           ok "priest-preflight names priest-pending only in prose" ;;
  esac
else
  ok "priest-preflight does not run priest-pending (R66)"
fi

case "$flat" in
  *"Blocked runs are not this run's subject, and you say nothing about them"*)
    ok "the contract states the R66 silence" ;;
  *)
    bad "the contract no longer states that a dispatch says nothing about blocked runs" ;;
esac
# …and it must still say WHAT WAS GIVEN UP, because an accepted cost recorded
# without its price is one a later edit reads as free. Same rule R62's own section
# keeps.
case "$flat" in
  *"through no other door"*) ok "the drop still names its cost" ;;
  *)                         bad "the drop no longer names what it gave up" ;;
esac

# --- 4. EXIT CODES, OVER A REAL DRIFT ----------------------------------------
# The half that was broken. Asserted quiet AND verbose, because the point is that
# they agree: a caller that branches on `$?` must get the same answer whichever
# form it ran, or `--quiet` has changed the meaning of the command.
if [ -d "$BROKEN" ]; then
  PRIEST_PLUGIN_ROOT="$BROKEN" "$BIN/priest-contract-drift" >/dev/null 2>&1; rcv=$?
  PRIEST_PLUGIN_ROOT="$BROKEN" "$BIN/priest-contract-drift" --quiet >/dev/null 2>&1; rcq=$?
  [ "$rcv" -eq 3 ] && ok "a real drift exits 3 (verbose)" \
                   || bad "a real drift exits $rcv (verbose), want 3 — the documented contract"
  [ "$rcq" -eq 3 ] && ok "a real drift exits 3 (--quiet)" \
                   || bad "a real drift exits $rcq (--quiet), want 3"
  [ "$rcv" -eq "$rcq" ] && ok "drift exit code agrees across --quiet ($rcv)" \
                        || bad "drift exit differs: verbose $rcv, quiet $rcq"

  # A drift must SAY so. The absent verdict was half the original defect: DRIFT
  # lines scrolled past and the run read the exit as clean.
  dv="$(PRIEST_PLUGIN_ROOT="$BROKEN" "$BIN/priest-contract-drift" 2>&1 | tail -n 1)"
  case "$dv" in
    DRIFTED*) ok "a real drift ends with a DRIFTED verdict (verbose)" ;;
    *)        bad "a real drift's last line is not a verdict: '$dv'" ;;
  esac
  dq="$(PRIEST_PLUGIN_ROOT="$BROKEN" "$BIN/priest-contract-drift" --quiet 2>&1)"
  bound1 "priest-contract-drift --quiet (drifted)" "$dq"
  case "$dq" in
    DRIFTED*) ok "the quiet drift line is the verdict" ;;
    *)        bad "the quiet drift line is not a verdict: '$dq'" ;;
  esac
  # It carries the COUNT. One line whose only content is "drifted" sends the
  # reader back to the full reading knowing nothing about how much moved.
  case "$dq" in
    *" 1 contract claim"*) ok "the quiet drift line carries the claim count" ;;
    *)                     bad "the quiet drift line has no count: '$dq'" ;;
  esac

  # In-sync still exits 0 in both forms, so group 4 is not passing because
  # everything exits 3.
  "$BIN/priest-contract-drift" --loaded "$PLUGIN_SRC" >/dev/null 2>&1; rc0=$?
  "$BIN/priest-contract-drift" --loaded "$PLUGIN_SRC" --quiet >/dev/null 2>&1; rc0q=$?
  { [ "$rc0" -eq 0 ] && [ "$rc0q" -eq 0 ]; } \
    && ok "in sync exits 0 in both forms" \
    || bad "in sync exits $rc0 verbose / $rc0q quiet, want 0"
fi

# --- 5. SILENCE IS RESERVED FOR THE UNQUALIFIED PASS -------------------------
# R3: an unverified loaded root must not read as a clean bill of health, and
# silence is the strongest clean bill there is. So exactly one case is silent.
clean="$("$BIN/priest-contract-drift" --quiet --loaded "$PLUGIN_SRC" 2>&1)"
[ "$(lines "$clean")" -eq 0 ] && ok "an unqualified pass is silent at --quiet" \
                              || bad "an unqualified pass printed: $clean"

unver="$("$BIN/priest-contract-drift" --quiet 2>&1)"
if [ "$(lines "$unver")" -eq 1 ] && printf '%s' "$unver" | grep -q 'not verified'; then
  ok "an unverified loaded root keeps its line at --quiet"
else
  bad "an unverified loaded root is silent or unqualified at --quiet: '$unver'"
fi

# --- 6. THE VERBOSE READING IS UNTOUCHED -------------------------------------
# The quiet forms exist for priest's own calls; a human who runs these gets what
# they always got. Checked against git HEAD~ where available — but STATICALLY, by
# asserting the verbose branch is still reached, because the live comparison stops
# discriminating the moment this change is history (the rule
# tests/preflight-volume.test.sh states for its own byte-identity check).
for pair in \
  "priest-contract-drift:QUIET" \
  "priest-route-sources:QUIET" \
  "priest-context:QUIET" \
  "priest-dispatch:QUIET"
do
  f="${pair%%:*}"; v="${pair##*:}"
  if grep -q "$v" "$BIN/$f"; then ok "$f declares its quiet gate"
  else bad "$f has no $v gate — the quiet form was removed, not the noise"; fi
done

# Each quiet gate must be a CONDITION and not a redirect: a quiet form built by
# sending output to /dev/null throws the reading away instead of choosing a
# shorter one, and would take the verbose reading with it if the flag ever leaked.
for f in priest-contract-drift priest-route-sources priest-context priest-dispatch; do
  if grep -nE '(QUIET|--quiet).*>[[:space:]]*/dev/null' "$BIN/$f" >/dev/null 2>&1; then
    bad "$f implements quiet by discarding output to /dev/null"
  else
    ok "$f implements quiet by choosing what to print"
  fi
done

# --- 7. A SUGGESTION IS RECORDED APPLIED ONLY WHEN ITS APPLY STEP SAYS SO -------
# The apply step used to be one unmarked sentence: no inputs, no return, and no
# way for `close` — handed only the suggestions and the answer — to learn whether
# a change landed. So a failed apply still produced a `suggestion-applied` row.
# Held here: the apply step is a real region with an applied|failed return, it
# sits before `close`, and `close` is handed those lines and gates the row on them.
APPLY="$(awk '/<!-- subagent-step:begin apply /{f=1} f; /<!-- subagent-step:end -->/{if(f)exit}' "$SKILL")"
CLOSE="$(awk '/<!-- subagent-step:begin close /{f=1} f; /<!-- subagent-step:end -->/{if(f)exit}' "$SKILL")"
[ -n "$APPLY" ] && ok "the apply step is a marked subagent-step region" \
                || bad "the apply step has no subagent-step region"
[ -n "$CLOSE" ] && ok "self-check: the close region extracted" \
                || bad "self-check: the close region did not extract — the checks below are vacuous"
a_line="$(grep -n 'subagent-step:begin apply ' "$SKILL" | head -1 | cut -d: -f1)"
c_line="$(grep -n 'subagent-step:begin close ' "$SKILL" | head -1 | cut -d: -f1)"
if [ -n "$a_line" ] && [ -n "$c_line" ] && [ "$a_line" -lt "$c_line" ]; then
  ok "the apply step is declared before close"
else
  bad "the apply step is not declared before close"
fi
for want in 'Handed:' 'target repo' '`applied <label>:' '`failed <label>:' \
            'git hash-object' '**before** the edit' 'never `git diff`' \
            'only when **every** named file' 'half-landed change is never'; do
  case "$APPLY" in
    *"$want"*) ok "the apply step states: $want" ;;
    *)         bad "the apply step no longer states: $want" ;;
  esac
done
for want in "each \`apply\`" "step's returned line verbatim" "only for a suggestion" "whose \`apply\` line begins \`applied\`" '<f> failed'; do
  case "$CLOSE" in
    *"$want"*) ok "close states: $want" ;;
    *)         bad "close no longer states: $want" ;;
  esac
done
# The read-back must not be a diff against HEAD: that misses a created file and
# credits a pre-existing dirty one — both measured by review, round 7.
case "$APPLY" in
  *'diff --stat'*) bad "the apply step reads back with diff --stat again (misses new files, credits dirty ones)" ;;
  *)               ok "the apply step does not read back with a diff against HEAD" ;;
esac
case "$CLOSE" in
  *'approved by the user at Phase 3'*) bad "close records applied on approval alone again" ;;
  *)                                   ok "close no longer records applied on approval alone" ;;
esac

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
