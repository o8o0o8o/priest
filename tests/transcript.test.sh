#!/usr/bin/env bash
# transcript.test.sh — priest's half of the main thread is a closed vocabulary,
# and the `verbosity` key that selects it can never hide a gate.
#
# WHAT THIS PROTECTS. The transcript contract exists because an ask buried in a
# long report is an ask the human scrolls past, which §2d already argues for the
# two biggest surfaces. Generalising it to the whole run buys a readable
# transcript and introduces exactly one hazard: a verbosity setting is one edit
# away from being able to suppress something a human had to see. That edit reads
# as harmless — adding a value, or dropping an item from the floor — which is why
# the floor is asserted ITEM BY ITEM below rather than by one "the floor still
# applies" grep that would pass while an item had quietly left it.
#
# THE SECOND HAZARD is the stage/workflow split. Three stages moved behind a
# subagent boundary because their output is a validated artifact and their prose
# was never an input. The workflow did NOT move, because a gate put to a subagent
# gets answered rather than surfaced (non-negotiables #1 and #2). A later change
# that "finishes the job" by moving priest-crusher too would be a safety regression
# wearing a consistency argument, so both directions are asserted.
#
# SELF-CHECK FIRST, per tests/one-prompt.test.sh and tests/settings-drift.test.sh (deleted):
# a section that stopped extracting makes every assertion over it vacuously true,
# which is a green tick over an unexamined claim.
#
# MULTI-WORD PHRASES ARE MATCHED AGAINST A FLATTENED COPY, and that is not a
# convenience. These assertions are greps over prose, and prose gets reflowed:
# a phrase this file requires can sit across a line break without one word of it
# changing. Matching line-by-line makes every future paragraph edit a spurious
# failure, and a test that cries wolf on reflow is a test someone eventually
# reaches for `sed` to silence. So `flat()` squeezes newlines to spaces and the
# phrase checks run over that. Single-token checks stay line-oriented.
#
# Usage: bash tests/transcript.test.sh

set -uo pipefail

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
SKILL="$REPO/skills/priest/SKILL.md"
PREFLIGHT="$REPO/bin/priest-preflight"
CONFIG="$REPO/bin/priest-config"
DOC="$REPO/docs/SETTINGS.md"

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
export PRIEST_CONFIG="$TMP/config.json"; printf '{}\n' > "$PRIEST_CONFIG"
# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

# --- extract the contract section, and self-check the extraction -----------
awk '/^## The transcript contract/{f=1} /^## Phase 0 — Pre-flight/{f=0} f' "$SKILL" > "$TMP/contract.md"
N="$(wc -l < "$TMP/contract.md" | tr -d ' ')"
if [ "$N" -gt 20 ]; then
  ok "self-check: the transcript contract extracted ($N lines)"
else
  bad "self-check: the transcript contract did not extract — every assertion below is vacuous"
  printf '\n%d passed, %d failed\n' "$pass" "$fail"; exit 1
fi

# --- extract the stage-subagent rule, and self-check it too ----------------
awk '/^### Every stage runs in a subagent/{f=1} /^### priest-lurker/{f=0} f' "$SKILL" > "$TMP/stages.md"
M="$(wc -l < "$TMP/stages.md" | tr -d ' ')"
if [ "$M" -gt 15 ]; then
  ok "self-check: the stage-subagent rule extracted ($M lines)"
else
  bad "self-check: the stage-subagent rule did not extract — the split assertions are vacuous"
  printf '\n%d passed, %d failed\n' "$pass" "$fail"; exit 1
fi

# --- flattened copies, for the phrase assertions ---------------------------
flat() { tr '\n' ' ' < "$1" | tr -s ' '; }
flat "$TMP/contract.md" > "$TMP/contract.flat"
flat "$TMP/stages.md"   > "$TMP/stages.flat"

# --- the vocabulary is closed, and says so ---------------------------------
grep -q 'vocabulary is closed' "$TMP/contract.flat" \
  && ok "the contract states the vocabulary is closed" \
  || bad "the closed-vocabulary claim is gone — an open list is not a contract"

grep -q 'Everything else is silent' "$TMP/contract.flat" \
  && ok "the contract states everything outside the vocabulary is silent" \
  || bad "the silence rule is gone; a vocabulary with no exclusion clause constrains nothing"

# --- THE FLOOR, item by item ------------------------------------------------
# Five things no verbosity level may suppress. Asserted individually and by the
# words the protocol uses for them, because the failure this catches is one item
# being dropped from the list while the surrounding paragraph still reads right.
grep -qi 'floor' "$TMP/contract.md" \
  && ok "the contract names a floor" || bad "the floor is not named at all"

for item in "one prompt" "split gate" "escalation" "clarif" "Phase 3 report"; do
  if grep -qi "$item" "$TMP/contract.flat"; then
    ok "floor item present: $item"
  else
    bad "floor item MISSING from the contract: $item — a level could now hide it"
  fi
done

grep -qi 'consent form' "$TMP/contract.flat" \
  && ok "the contract states WHY a suppressible gate is disqualifying" \
  || bad "the argument for the floor is gone, leaving it a list someone may prune"

# --- the vocabulary has room for a non-fatal failure -----------------------
# The protocol tells priest to print a failed debug write's error and carry on.
# A closed vocabulary with no event for that forces either a broken contract or
# a swallowed error, and swallowing is the worse of the two.
grep -qi 'note' "$TMP/contract.flat" \
  && ok "the vocabulary carries an event for a non-fatal failure" \
  || bad "no event covers 'print the error and carry on' — the contract forces a swallow"

grep -qi 'never a substitute for an escalation' "$TMP/contract.flat" \
  && ok "the note event is bounded away from escalation" \
  || bad "nothing stops a note being used where an escalation is required"

# --- a stage's silence is declared, not merely tolerated -------------------
# Measured: one priest-lurker run went 4m20s between `summoning` and its outcome with
# nothing in between. The fix is NOT a heartbeat event — a row per poll is the
# defect the progress row is already bounded away from — so `summoning` must say
# it is the last line until the outcome, and the contract must admit that this
# does not distinguish a working stage from a hung one.
grep -qi 'no further line will appear until the outcome' "$TMP/contract.flat" \
  && ok "the summoning event declares the silence that follows it" \
  || bad "a long stage leaves unexplained silence — the reader cannot tell it is expected"

grep -qi 'does not let a reader tell a working stage from a hung one' "$TMP/contract.flat" \
  && ok "the contract is honest that silence carries no liveness signal" \
  || bad "the limitation is unstated, which invites inventing a liveness line priest cannot observe"

# --- priest's own plumbing has no turn boundary to bridge -------------------
# THIS BLOCK REPLACED EIGHT PROSE GREPS, and the replacement is the point. The
# defect was a run bridging the gap between a plumbing subagent and the file it
# wrote — `until [ -f … ]` polls and waiting lines — and it was forbidden in
# five places before it happened, once in a sentence the run then wrote almost
# verbatim. The sixth attempt was eight more greps asserting a seventh
# paragraph. It would have been green during the flood, like the other 70.
#
# What is asserted now is that the MECHANISM is gone: no subagent, no scratch
# file, and therefore no boundary a run can bridge. A rule needs a reader; a
# missing gap does not.
awk '/^## Priest.s own plumbing is one command/{f=1} /^## Phase 0 — Pre-flight/{f=0} f' \
  "$SKILL" > "$TMP/plumbing.md"
PL="$(wc -l < "$TMP/plumbing.md" | tr -d ' ')"
if [ "$PL" -gt 20 ]; then
  ok "self-check: the one-command section extracted ($PL lines)"
else
  bad "self-check: the one-command section did not extract — the assertions below are vacuous"
  printf '\n%d passed, %d failed\n' "$pass" "$fail"; exit 1
fi
flat "$TMP/plumbing.md" > "$TMP/plumbing.flat"

grep -qi 'one command and one line' "$TMP/plumbing.flat" \
  && ok "priest's own plumbing is one command and one line" \
  || bad "the one-command contract is gone — the phase can grow blocks again"

# The parts that produced the defect must be absent, not merely deprecated.
for part in 'scratch path' 'phase0-plumbing' 'Read` the file'; do
  if grep -qF "$part" "$TMP/plumbing.md"; then
    bad "the subagent hand-off is back in the section: $part"
  else
    ok "the subagent hand-off part stays gone: $part"
  fi
done

# The stage rule keeps its own no-poll clause. Stages are still subagents — that
# boundary is load-bearing (a gate put to a subagent gets answered, not
# surfaced), so the rule that governs it must survive the plumbing one going.
grep -qi 'nothing to sleep on' "$TMP/stages.flat" \
  && ok "the stage rule still carries the no-poll rule for its own spawn" \
  || bad "the stage rule's no-poll clause is gone, and stages are still spawned"

# Phase 0's install-root resolution used to be its first main-thread block,
# ahead of the boundary meant to cover it. It is now a clause of the one line.
awk '/^## Phase 0 — Pre-flight/{f=1} /^## Phase 0a/{f=0} f' "$SKILL" | tr '\n' ' ' | tr -s ' ' \
  > "$TMP/phase0.flat"
grep -qi 'root=' "$TMP/phase0.flat" \
  && ok "the install root arrives as a clause of the one line" \
  || bad "Phase 0 no longer reads the root off the line — it would compute it again"
if grep -qF 'command -v priest-shadow)")/..' "$TMP/phase0.flat"; then
  bad "the four-deep root substitution is back in Phase 0"
else
  ok "the four-deep root substitution stays gone"
fi

# --- the split gate does not manufacture an ordering choice ---------------
# Ripper runs on every dispatched task, so a pass-through is the common case. One
# task in one wave has exactly one permutation; asking anyway trains the user to
# click through the question that will one day carry a real choice.
awk '/^### priest-ripper/{f=1} /^### priest-gleaner/{f=0} f' "$SKILL" | tr '\n' ' ' \
  | grep -qi 'exactly one' \
  && ok "the order question is skipped when there is no order to choose" \
  || bad "a pass-through still asks a vacuous order question"

awk '/^### priest-ripper/{f=1} /^### priest-gleaner/{f=0} f' "$SKILL" | tr '\n' ' ' \
  | grep -qi 'exception to the \*question\*, never' \
  && ok "the exception is scoped to the question, not the gate" \
  || bad "nothing stops the pass-through exception being read as skipping the gate"

# --- the prefix that makes the workflow rule a real boundary ---------------
# Phase 1 tells the reader "everything until the next `priest ·` line is the
# workflow". That is only a boundary if the marker is defined somewhere, and the
# contract is the only place it can be.
grep -q 'priest ·' "$TMP/contract.flat" \
  && ok "the contract defines the event-line prefix the workflow rule relies on" \
  || bad "the prefix is undefined, so Phase 1's separator points at nothing"

awk '/^## Phase 1 — Hand the task over/{f=1} /^## Phase 2/{f=0} f' "$SKILL" \
  | tr '\n' ' ' | grep -q 'priest ·' \
  && ok "Phase 1 marks the workflow boundary with that same prefix" \
  || bad "Phase 1 no longer names the prefix — the two halves have drifted apart"

# --- counts are read, never narrated ---------------------------------------
grep -q 'priest-progress --line' "$TMP/contract.md" \
  && ok "the progress row is delegated to priest-progress --line" \
  || bad "the contract no longer names the command that prints the progress row"

grep -qi 'printed by a command, never typed by you' "$TMP/contract.flat" \
  && ok "the read-not-narrated rule (R7/R8) is stated for the transcript" \
  || bad "the read-not-narrated rule is gone — a narrated number looks like a read one"

# --- the key is still READ, by whatever now owns the reading ----------------
# A key nothing reads is the defect the priest-gleaner section calls out: `set`
# succeeds, changes nothing, and reports success. SKILL.md used to read it
# itself with `priest-config get verbosity`; the reading moved into
# priest-preflight --resolve when Phase 0 became one command, so the assertion
# follows the reader rather than the old call site. BOTH halves are checked,
# because either alone permits a broken chain: a command that reads a key
# nobody consumes, or a protocol consuming a clause nothing produces.
grep -q 'res_enum verbosity' "$PREFLIGHT" \
  && ok "priest-preflight resolves the verbosity key" \
  || bad "nothing resolves verbosity — the key would be unsettable in effect"

awk '/^## Phase 0 — Pre-flight/{f=1} /^## Phase 0a/{f=0} f' "$SKILL" \
  | grep -q 'verbosity=' \
  && ok "Phase 0 reads the value off the one line, before anything is printed" \
  || bad "Phase 0 does not read verbosity — it would be consulted after output began"

# --- the registry side ------------------------------------------------------
[ "$("$CONFIG" get verbosity)" = "quiet" ] \
  && ok "verbosity defaults to quiet" \
  || bad "verbosity does not default to quiet (got: $("$CONFIG" get verbosity))"

for v in quiet normal verbose; do
  "$CONFIG" set verbosity "$v" >/dev/null 2>&1 \
    && ok "verbosity accepts '$v'" || bad "verbosity rejects the documented value '$v'"
done
"$CONFIG" set verbosity loud >/dev/null 2>&1 \
  && bad "verbosity accepted an undeclared value — the enum is not enforced" \
  || ok "verbosity refuses a value outside the enum"

# No value may mean "say nothing". There is no run in which priest has nothing a
# human must see, so a silent level would contradict the floor above.
for v in off silent none no never; do
  if "$CONFIG" set verbosity "$v" >/dev/null 2>&1; then
    bad "verbosity accepted '$v' — a level meaning 'say nothing' contradicts the floor"
  fi
done
ok "no verbosity level means 'say nothing'"
"$CONFIG" set verbosity quiet >/dev/null 2>&1

# --- the doc does not keep a second copy of the vocabulary -----------------
# CLAUDE.md's rule: two copies of a mapping drift, and the copy no test holds is
# the one that goes stale. SETTINGS.md says how MUCH is shown; SKILL.md says WHAT
# the lines are. The event tokens must live in exactly one of them.
for tok in "handing over" "stopped at"; do
  if grep -qi "$tok" "$DOC"; then
    bad "docs/SETTINGS.md carries the event token '$tok' — that is the second copy"
  else
    ok "the event token '$tok' lives only in SKILL.md"
  fi
done
grep -q 'skills/priest/SKILL.md' "$DOC" \
  && ok "SETTINGS.md points at the contract instead of restating it" \
  || bad "SETTINGS.md does not point at the one place the vocabulary is defined"

# --- the stages moved -------------------------------------------------------
for stage in priest-lurker priest-ripper priest-gleaner; do
  if grep -B4 "skill:$stage" "$SKILL" | grep -qi 'spawn a subagent'; then
    ok "$stage is spawned as a subagent"
  else
    bad "$stage is invoked inline — its working output lands in the main thread"
  fi
done

grep -qi 'validated artifact' "$TMP/stages.flat" \
  && ok "the rule rests on the artifact, not the agent's account of it" \
  || bad "the artifact-not-prose argument is gone; the boundary now rests on convenience"

grep -qi 'cannot ask the user' "$TMP/stages.flat" \
  && ok "the cost of the boundary (a subagent cannot ask) is named" \
  || bad "the cost is unstated — the next gated component gets put behind it too"

# --- EVERY event is INSTRUCTED, not merely defined ------------------------
# THE RATCHET, and the reason it is one. The first version of this check
# hand-listed the three stage events and `stopped at`, which is how three more
# rows — `dispatch`, the progress row and `note` — sat in the table instructed
# NOWHERE while the suite went green. A subset asserted by memory tests the
# author's recall, not the document.
#
# So the table drives it: every row must be declared below with the literal
# phrase that proves its call site exists, and the counts must agree in BOTH
# directions. Add a row to the contract and this fails until you say where it is
# emitted; delete one and it fails until the declaration goes too.
#
# The phrases are literal and DISTINCTIVE on purpose. A generic sweep over the
# first column would grep for "dispatch", "note" and "ok" — words this document
# uses constantly for other things — and report agreement it never checked,
# which is the vacuous-green failure the self-checks in this file exist to avoid.
# Field 3 is the phrase proving `normal` is wired AT THAT SAME SITE. Only
# `normal` is checked: `verbose` is the uniform case (contract off, narrate
# freely) and is stated once in the contract, so a per-site clause for it would
# be eight copies of one sentence — the drift this file argues against elsewhere.
EVENT_SITES='dispatch|Emit the `dispatch` event once, here|the four pre-flight readings print with it
summoning <stage>|summoning priest-lurker|source list and its
<stage> ok|recorded outcome|per-category counts, read
handing over|handing over|names the bundle path and how many
the workflow rule|workflow rule|the debug store captures it verbatim
stopped at <surface>|stopped at|print with it on `answer`
the progress row|priest-progress --line|block** form instead of `--line`
note|as a `note`|name the failing command alongside it'

# Everything OUTSIDE the contract section: the protocol steps that would emit.
awk '/^## The transcript contract/{f=1} /^## Phase 0 — Pre-flight/{f=0;next} !f' "$SKILL" > "$TMP/outside.md"
OUT_N="$(wc -l < "$TMP/outside.md" | tr -d ' ')"
flat "$TMP/outside.md" > "$TMP/outside.flat"
if [ "$OUT_N" -gt 500 ]; then
  ok "self-check: the outside-the-contract extraction is non-empty ($OUT_N lines)"
else
  bad "self-check: the outside-the-contract extraction is only $OUT_N lines — every site check below is vacuous"
  printf '\n%d passed, %d failed\n' "$pass" "$fail"; exit 1
fi

# Count the declared rows in the contract's event table.
TABLE_N="$(awk '/^## The transcript contract/{f=1} /^## Phase 0 — Pre-flight/{f=0} f' "$SKILL" \
  | grep -E '^\| ' | grep -vE '^\| Event|^\|---' | grep -c .)"
DECL_N="$(printf '%s\n' "$EVENT_SITES" | grep -c .)"
if [ "$TABLE_N" -eq "$DECL_N" ]; then
  ok "every event in the table is declared here ($TABLE_N rows, $DECL_N declarations)"
else
  bad "the table has $TABLE_N events and this test declares $DECL_N — an undeclared row is an unchecked event"
fi

# And each declared event must be instructed somewhere a step performs it.
printf '%s\n' "$EVENT_SITES" | while IFS='|' read -r ev phrase lvl; do
  [ -n "$ev" ] || continue
  if grep -qF "$phrase" "$TMP/outside.md"; then
    printf 'ok   event instructed at a call site: %s\n' "$ev"
  else
    printf 'FAIL event DEFINED ONLY, never instructed: %s (looked for: %s)\n' "$ev" "$phrase"
    echo x >> "$TMP/site.fails"
  fi
  # The level must be wired at the SAME site. A site that emits at `quiet` and
  # says nothing about `normal` leaves the level a value with no effect there,
  # which is the "key nobody reads" defect one layer down.
  if grep -qF "$lvl" "$TMP/outside.flat"; then
    printf 'ok   normal wired at that site too: %s\n' "$ev"
  else
    printf 'FAIL event has no `normal` clause at its site: %s (looked for: %s)\n' "$ev" "$lvl"
    echo x >> "$TMP/site.fails"
  fi
done
if [ -f "$TMP/site.fails" ]; then
  fail=$((fail + $(grep -c . "$TMP/site.fails")))
else
  pass=$((pass + DECL_N * 2))
fi

# Every site carries exactly one level clause. The count is asserted because the
# per-phrase checks above would pass with all eight clauses piled into one site.
CLAUSES="$(grep -c 'At `normal`' "$TMP/outside.md")"
if [ "$CLAUSES" -eq "$DECL_N" ]; then
  ok "one \`At normal\` clause per declared site ($CLAUSES for $DECL_N events)"
else
  bad "$CLAUSES \`At normal\` clauses for $DECL_N events — a site is unwired or one is doubled"
fi

# `verbose` is stated once, in the contract, and must NOT be wired per-site.
VN="$(grep -c 'At `verbose`' "$TMP/outside.md")"
[ "$VN" -eq 0 ] \
  && ok "verbose is not restated per-site (it is the uniform case)" \
  || bad "$VN per-site \`verbose\` clauses — eight copies of one sentence is the drift this file argues against"

grep -qi 'verbose` needs no per-site clause' "$TMP/contract.flat" \
  && ok "the contract says why verbose is uniform" \
  || bad "nothing explains why only normal is wired per-site"

# The three stage sections individually, because "summoning priest-lurker" passing above
# says nothing about priest-ripper and priest-gleaner.
for stage in priest-lurker priest-ripper priest-gleaner; do
  if awk -v s="### $stage" '$0 ~ "^"s{f=1;next} /^### /{f=0} f' "$SKILL" \
       | grep -q "summoning $stage"; then
    ok "the $stage section instructs its own summoning event"
  else
    bad "the $stage section defines no emission — the event exists only in the table"
  fi
done

# Ordering at the yield point: the event must precede the route, or on `escalate`
# it lands after the payload and pushes the ask off screen (2d).
awk '/^### 2c\. Route/{f=1} /^### 2d\./{f=0} f' "$SKILL" | tr '\n' ' ' \
  | grep -q 'before you act on the route' \
  && ok "the yield event is ordered before the route is acted on" \
  || bad "the yield event is unordered — it can land after an ask and push it off screen"

# The progress row must NOT be a per-iteration display, which would scroll the
# gate away and defeat the whole contract.
awk '/^### 2g\./{f=1} /^### 2h\./{f=0} f' "$SKILL" | tr '\n' ' ' \
  | grep -qi 'not emit it every time round the loop' \
  && ok "the progress row is bounded away from a per-iteration display" \
  || bad "nothing stops a progress row per loop iteration — that scrolls the gate off screen"

# --- and the workflow did NOT ----------------------------------------------
# The direction that matters. If this ever flips, a gate becomes an auto-answer
# somewhere nobody can see it.
PHASE1="$TMP/phase1.md"
awk '/^## Phase 1 — Hand the task over/{f=1} /^## Phase 2/{f=0} f' "$SKILL" > "$PHASE1"
P="$(wc -l < "$PHASE1" | tr -d ' ')"
if [ "$P" -gt 15 ]; then
  ok "self-check: Phase 1 extracted ($P lines)"
else
  bad "self-check: Phase 1 did not extract — the priest-crusher-inline assertions are vacuous"
  printf '\n%d passed, %d failed\n' "$pass" "$fail"; exit 1
fi

grep -q 'synchronously' "$PHASE1" \
  && ok "the workflow is still invoked synchronously" \
  || bad "Phase 1 no longer says synchronously"

grep -qi 'not a subagent' "$PHASE1" \
  && ok "Phase 1 states the workflow is NOT a subagent" \
  || bad "Phase 1 does not exclude a subagent — the stage rule will be generalised onto it"

grep -qi 'run_in_background' "$PHASE1" \
  && ok "the async flags are still forbidden for the workflow" \
  || bad "the run_in_background prohibition is gone"

# The reason lives in the stage rule, in its own words. Both halves are checked:
# WHAT goes wrong (the gate is answered, not surfaced) and WHICH invariant that
# breaks. Without the second, "move priest-crusher too" reads as a consistency cleanup.
grep -qi 'invisible auto-answer' "$TMP/stages.flat" \
  && ok "the stage rule records what breaks if the workflow moves (an unseen auto-answer)" \
  || bad "the reason is gone — 'move priest-crusher too' now looks like a tidy-up"

grep -qi 'non-negotiables #1 and #2' "$TMP/stages.flat" \
  && ok "the stage rule names the invariants that a moved workflow would break" \
  || bad "the exception is unattributed — nothing tells a later editor what it costs"

# And the plugin-side blocker, which is a second independent reason.
grep -qi 'AP3' "$TMP/stages.flat" \
  && ok "the stage rule cites AP3 — priest-crusher may not be made to require a dispatcher" \
  || bad "AP3 is not cited; the plugin-side half of the argument is gone"

echo
printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
