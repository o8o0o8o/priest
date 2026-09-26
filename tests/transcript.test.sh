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
# The protocol as ONE text: SKILL.md plus the references it sends the reader to.
# This file asserts what the protocol says, not which file says it — see
# tests/lib/priest-spec.sh.
. "$REPO/tests/lib/priest-spec.sh"
SKILL="$TMP/priest-spec.md"; priest_spec "$REPO" > "$SKILL"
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

# --- priest's own plumbing runs in subagent steps, with nothing to bridge ----
# THIS BLOCK REPLACED EIGHT PROSE GREPS, and the replacement is the point. The
# defect was a run bridging the gap between a plumbing subagent and the file it
# wrote — `until [ -f … ]` polls and waiting lines — forbidden in five places
# before it happened. The gap existed because priest had a next command of its
# own to run after the spawn (read the file). The section now keeps the subagent
# boundary and removes that next command: a step's result IS its return, the
# spawn is the last tool call of its turn, and the notification is the only
# resume. What is asserted is that structure, not a rule against polling.
awk '/^## Priest.s own plumbing runs in subagent steps/{f=1} /^## Phase 0 — Pre-flight/{f=0} f' \
  "$SKILL" > "$TMP/plumbing.md"
PL="$(wc -l < "$TMP/plumbing.md" | tr -d ' ')"
if [ "$PL" -gt 20 ]; then
  ok "self-check: the subagent-step section extracted ($PL lines)"
else
  bad "self-check: the subagent-step section did not extract — the assertions below are vacuous"
  printf '\n%d passed, %d failed\n' "$pass" "$fail"; exit 1
fi
flat "$TMP/plumbing.md" > "$TMP/plumbing.flat"

grep -qi 'last tool call of its turn' "$TMP/plumbing.flat" \
  && ok "a subagent step is the last tool call of its turn" \
  || bad "nothing says a spawn ends the turn — a run can plan a next command after it"
grep -qi 'names no command to run between a spawn and its notification' "$TMP/plumbing.flat" \
  && ok "the protocol names no command between a spawn and its notification" \
  || bad "the section no longer rules out a command between spawn and notification"
grep -qi 'nothing to poll' "$TMP/plumbing.flat" \
  && ok "the section states there is nothing to poll" \
  || bad "the no-poll consequence is gone from the section"
grep -qi 'at most one subagent step is outstanding' "$TMP/plumbing.flat" \
  && ok "one step outstanding at a time" \
  || bad "concurrent steps are no longer ruled out — notifications could arrive out of order"
grep -qiE 'synchronous|foreground' "$TMP/plumbing.flat" \
  && bad "the section mentions a synchronous/foreground spawn — the Agent tool has neither" \
  || ok "the section claims no synchronous or foreground spawn"

# The parts that produced the defect must be absent, not merely deprecated.
for part in 'scratch path' 'phase0-plumbing' 'Read` the file'; do
  if grep -qF "$part" "$TMP/plumbing.md"; then
    bad "the subagent hand-off is back in the section: $part"
  else
    ok "the subagent hand-off part stays gone: $part"
  fi
done

# The stage rule keeps its own no-poll clause. Stages are still subagents, and so
# is the workflow now — the boundary is load-bearing because a gate put to a
# subagent is never ASKED at all (it has no AskUserQuestion), so the rule that
# governs the wait must survive the plumbing one going.
#
# This comment used to give the old reason — "a gate put to a subagent gets
# answered, not surfaced" — which a spike falsified and which the assertions
# thirty lines below now contradict directly. It is corrected rather than deleted
# because a reader meeting the dead argument first is the failure it caused.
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
tr '\n' ' ' < "$REPO/skills/priest/references/stage-ripper.md" \
  | grep -qi 'exactly one' \
  && ok "the order question is skipped when there is no order to choose" \
  || bad "a pass-through still asks a vacuous order question"

tr '\n' ' ' < "$REPO/skills/priest/references/stage-ripper.md" \
  | grep -qi 'exception to the \*question\*, never' \
  && ok "the exception is scoped to the question, not the gate" \
  || bad "nothing stops the pass-through exception being read as skipping the gate"

# --- a child's name carries its parent's ----------------------------------
# The only link from a child run back to its split is text: priest-resume folds a run
# under a dispatch when the run's title contains `<parent title> · `. So the handover
# has to put that name in front of the workflow, and it has to do so without a field —
# a plugin field read only by the dispatcher is the AP3 smell. Lifted from the
# paragraph itself, so a sentence elsewhere in the file cannot satisfy it.
awk '/\*\*The child.s name carries its parent.s\.\*\*/{f=1} /\*\*This gate writes no/{f=0} f' \
    "$REPO/skills/priest/references/stage-ripper.md" | tr '\n' ' ' > "$TMP/handover-name.flat"
grep -qF '<parent .title> · <child title>' "$TMP/handover-name.flat" \
  && ok "the child handover names the run <parent .title> · <child title>" \
  || bad "the child handover no longer names the run after its parent"
grep -qF 'state.title' "$TMP/handover-name.flat" \
  && grep -qi 'branch slug' "$TMP/handover-name.flat" \
  && ok "the handover says crusher derives state.title and the branch slug from it" \
  || bad "the handover no longer says where the run's name and branch come from"
if grep -qi 'adds no field' "$TMP/handover-name.flat" \
   && ! grep -qiE 'state\.[a-z_]*parent|parent_|dispatch_id|--parent' "$TMP/handover-name.flat"; then
  ok "the handover names no new plugin or STATE.json field"
else
  bad "the handover asks the workflow for a field — the link must stay text (AP3)"
fi
awk '/could run in parallel/{f=1} f' "$REPO/skills/priest/references/stage-ripper.md" \
  | head -n 6 | tr '\n' ' ' | grep -qi 'advisory, not concurrent' \
  && ok "the split gate calls the parallel suggestion advisory, not concurrent" \
  || bad "the parallel suggestion reads as a promise to run children at once"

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
grep -qF "priest-progress\`'s line form" "$TMP/contract.md" \
  && ok "the progress row is delegated to priest-progress's line form" \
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

# Captured first: under pipefail, `grep -q` exiting on an early match SIGPIPEs
# the awk feeding it, and the pipeline then reads as a miss.
P0_TEXT="$(awk '/^## Phase 0 — Pre-flight/{f=1} /^## Phase 0a/{f=0} f' "$SKILL")"
printf '%s\n' "$P0_TEXT" | grep 'verbosity=' >/dev/null \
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
the progress row|when you hand it `progress=line`|block** form instead of its line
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
#
# CAPTURE FIRST, DO NOT PIPE INTO `grep -q` — a latent SIGPIPE race, and this
# change is what exposed it. `grep -q` exits on the FIRST match, closing the pipe;
# `awk` then takes SIGPIPE and returns 141, and `set -o pipefail` (line 35) makes
# that the pipeline's status, so the `if` takes the else branch on a section that
# DOES contain its line. It bit `priest-gleaner` and not the other two purely on
# timing: that section's match is at its second line while awk still has ~290
# lines to write, and the section grew when Phase 1 did. Measured — the same loop
# under `set -uo pipefail` returns 0, 0, 141.
#
# The sibling suite carries the same note for the same reason; this is the second
# file in this change to lose that race.
for stage in priest-lurker priest-ripper priest-gleaner; do
  sect="$(awk -v s="### $stage" '$0 ~ "^"s{f=1;next} /^### /{f=0} f' "$SKILL")"
  if grep -q "summoning $stage" <<< "$sect"; then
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

# --- and the workflow is behind the boundary too ---------------------------
# INVERTED when the workflow moved. This block used to assert the opposite — that
# Phase 1 said "synchronously", "not a subagent" and forbade `run_in_background` —
# on an argument a spike falsified: a subagent cannot answer a gate at all, so the
# feared invisible auto-answer was never reachable, and the hazard it dismissed
# (a stop that looks like finishing) is the one that is.
#
# THE DIRECTION THAT MATTERS IS UNCHANGED, which is why this is an inversion and
# not a deletion. Then: a gate must not become an auto-answer nobody can see. Now:
# a gate must not become a SILENCE nobody can see. Both are the same guarantee —
# the human is asked — and the assertions below pin the mechanism that carries it.
PHASE1="$TMP/phase1.md"
awk '/^## Phase 1 — Hand the task over/{f=1} /^## Phase 2/{f=0} f' "$SKILL" > "$PHASE1"
P="$(wc -l < "$PHASE1" | tr -d ' ')"
if [ "$P" -gt 15 ]; then
  ok "self-check: Phase 1 extracted ($P lines)"
else
  bad "self-check: Phase 1 did not extract — the boundary assertions are vacuous"
  printf '\n%d passed, %d failed\n' "$pass" "$fail"; exit 1
fi

# THE SPAWN, not the word — and this assertion took three tries, which is why the
# working is left here. v1 was `grep -qi boundary`: Gate A found the OLD Phase 1
# matched it too, saying the workflow does NOT run behind a subagent boundary.
# v2 added `spawn a .*subagent`, which scored ZERO — grep is line-based and the
# phrase wraps in the prose, so the whole test still rested on the literal words
# `behind the boundary`. Code review found that.
#
# v3 read the extracted section FLAT, so a wrapped sentence is one line, and
# required the spawn AND its object. Code review found it still did not hold the
# instruction: Phase 1 contains a SECOND matching phrase — the re-entry sentence
# "re-enters the boundary by spawning a fresh subagent" — which satisfies the
# pattern on its own, so deleting the hand-over spawn left the suite at 83/0.
# The v3 comment claimed the negative below made the pair discriminate; it does
# not, because a revert written in fresh words carries neither "synchronously"
# nor "not a subagent".
#
# v4 anchors to the hand-over instruction's OWN context — "behind the boundary"
# is the phrase only that sentence uses, where re-entry says "re-enters the
# boundary" — so the pattern cannot be satisfied by the other occurrence. The
# mutation that separated v4 from v3 is deleting ONLY the hand-over sentence,
# which is the cheapest form of the general rule: where an assertion names a
# specific instruction, mutate that instruction alone.
tr '\n' ' ' < "$PHASE1" | tr -s ' ' > "$TMP/phase1.flat"
grep -qiE 'behind the boundary[^.]{0,80}spawn[^.]{0,60}subagent' "$TMP/phase1.flat" \
  && ok "Phase 1 spawns a subagent to carry the workflow" \
  || bad "Phase 1 no longer spawns the workflow — the run is back in the main thread"

grep -qiE 'not a subagent|synchronously' "$PHASE1" \
  && bad "Phase 1 still carries the inline mandate — the boundary and the old rule cannot both hold" \
  || ok "…and the inline mandate it replaced is gone"

# THE INVOCATION, not the word. A first version grepped for `priest-gate` and a
# mutant that deleted the actual call from the worked loop SURVIVED, because the
# name still appeared in the prose around it. That is the same substring-green
# this block was rewritten to stop: what must be present is the run being READ.
# THE READING, and specifically BY PATH. `--repo <clone> --run <branch>` resolves
# against the clone priest is standing in, but a run lives in its OWN worktree, so
# that form returns exit 3 — "the run's state has gone" — on every dispatch. The
# state path comes from the enumerator row instead. Both halves are asserted
# because either alone is satisfiable by a protocol that cannot work.
grep -qE 'priest-gate .*--state' "$TMP/phase1.flat" \
  && ok "Phase 1 reads the run's state by PATH (priest-gate … --state)" \
  || bad "nothing reads the run's own state by path; --repo/--run resolves to the wrong worktree"

grep -q 'state_path' "$TMP/phase1.flat" \
  && ok "…and takes that path from the enumerator row rather than constructing it" \
  || bad "the state path is constructed rather than read — it will point at the clone, not the run"

# No sleep. This same file says a bare one is refused by the harness, and the
# refusal is itself a line in the transcript — the cost this change exists to cut.
#
# THIS ONE DOES NOT DISCRIMINATE against the base commit, and that is correct
# rather than a gap: the old Phase 1 was inline, so it had no poll and no sleep
# either. It is a regression guard, not a change-check — a first draft of the
# boundary DID prescribe `sleep 30`, copied from bin/priest-gate's header where it
# is right for a shell caller and wrong as an instruction to an agent here. Code
# review caught it. This keeps it from coming back.
grep -qE '^ *sleep |`sleep [0-9]' "$PHASE1" \
  && bad "Phase 1 prescribes a sleep, which the harness refuses and this file says so" \
  || ok "Phase 1 waits on the completion notification, not on a sleep"

# The half that keeps a gate a gate. Without it the boundary is only quieter.
grep -qiE 'main thread|where a human is|to the person' "$PHASE1" \
  && ok "Phase 1 puts the gate question where a human is" \
  || bad "the gate question has no stated destination — it can be answered nowhere"

grep -q 'priest-run-list' "$PHASE1" \
  && ok "Phase 1 says how the run is discovered (the branch does not exist at spawn)" \
  || bad "no discovery step — priest-gate would be pointed at a branch that does not exist yet"

# THIS BLOCK WAS INVERTED WHEN THE WORKFLOW MOVED BEHIND THE BOUNDARY, and the
# inversion is the point rather than a rename. It used to assert that the rule
# recorded what would break IF the workflow moved — an "invisible auto-answer",
# breaking non-negotiables #1 and #2 — with AP3 as a second, plugin-side blocker.
# A spike falsified the first half: a subagent has no AskUserQuestion, so it
# cannot answer a gate at all, and the hazard is the opposite one the old text
# dismissed — it STOPS, and stopping is indistinguishable from finishing.
#
# WHY THIS IS NOT A STRING RENAME. The old assertions kept passing after the
# rewrite, because the rewrite quotes the superseded argument while overturning
# it — so `invisible auto-answer` was still present while the claim it stood for
# had reversed. That is a test green on a substring and blind to the property,
# which is worse than a red one. Each assertion below now names the property the
# prose must actually carry.
grep -qi 'cannot answer' "$TMP/stages.flat" \
  && ok "the rule records that a subagent CANNOT answer a gate — the guarantee is by construction" \
  || bad "the by-construction guarantee is gone; the boundary's safety is back to discipline"

grep -qiE 'silent truncation|looks like success' "$TMP/stages.flat" \
  && ok "the rule names the hazard that IS reachable (a stop that looks like finishing)" \
  || bad "the truncation hazard is unnamed — a later editor will not know what the boundary risks"

grep -qi 'non-negotiables #1 and #2' "$TMP/stages.flat" \
  && ok "the rule still names the invariants the boundary must not cost" \
  || bad "the invariants are unattributed — nothing tells a later editor what is at stake"

# The plugin-side clause, which the boundary CLEARS rather than trips. AP3 must
# still be cited: the argument moved from "this is blocked" to "this mechanism and
# no other clears it", and an uncited version of either reads as an oversight.
grep -qi 'AP3' "$TMP/stages.flat" \
  && ok "the rule cites AP3 — the plugin must still never require a dispatcher" \
  || bad "AP3 is not cited; the plugin-side half of the argument is gone"

echo
printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
