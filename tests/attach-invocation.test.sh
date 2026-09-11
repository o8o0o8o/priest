#!/usr/bin/env bash
# attach-invocation.test.sh — a bare `/priest` reads the dispatch store; a
# task-carrying `/priest` does not read it at all. **R62.**
#
# THE DEFECT THIS HOLDS. `bin/priest-attach` and the dispatch store arrived to fix
# a session lost at a gate: it could see that a run was blocked, was told not to
# start a second one on top of it, and had no path to continue the first. That
# session had no task of its own. What shipped with it was a stronger sentence than
# the defect needed — *if a dispatch is attachable, attaching is the default and
# starting fresh is the exception*, unconditional — so an invocation arriving with a
# freshly typed task was offered the old records instead. R62 retracts the
# generalisation and keeps the fix.
#
# AND THE RETRACTION LATER WENT FURTHER, WHICH IS WHY THIS FILE ASSERTS AN
# ACCEPTANCE RATHER THAN A GUARANTEE. R62 first kept the *reading* while dropping
# the *offer*, and reported its result as one line — the price for retracting the
# offer, since this reading is the only part of the protocol that can see a run
# paused at a surface which is not an escalation. A human then dropped that price
# too: a task-carrying invocation now reads nothing. So sections 7 and 9 below pin
# the shape of an accepted cost — the gap named as a class, no replacement claimed,
# and the superseded argument cited rather than deleted. That is a weaker thing to
# hold than a guarantee, and it is what the document now says; asserting the old
# obligation here would make the suite disagree with the protocol it checks.
#
# WHY IT IS GREP-SHAPED, AND WHY THAT IS WORTH HAVING. `skills/priest/SKILL.md` is
# the **only** reader of this behaviour: nothing in `bin/` or `lib/` consults it, so
# there is no code path to exercise and a runtime test would have nothing to call.
# Before this file, a sweep of `tests/` for the attach-default sentence returned
# nothing at all — the rule was prose with no assertion of any kind behind it. Shallow
# is the honest ceiling here; the failure it catches is someone restoring the
# unconditional sentence or un-scoping the routing bullets, each a small edit that
# reads as harmless and is not. Same reasoning, and the same shape, as
# `tests/one-prompt.test.sh`.
#
# THE ROUTING BULLETS ARE THE HALF WORTH GUARDING. Conditioning the *offer* alone
# does not fix anything: the four `attach:` outcome bullets are routing instructions
# ("`attach: YES` with a run → re-enter Phase 2"), so an invocation that carried a
# task and read the store would still be told to continue the old run. They are the
# resume branch's table — all four of them, `UNREADABLE` included, since a branch
# that does not read the store cannot report an unreadable record either.
#
# MATCHING IS DONE ON A WHITESPACE-FLATTENED COPY of the section, deliberately. The
# subject is prose that gets rewrapped; a pattern anchored to a line break would fail
# on a reflow that changed no meaning, and a test that fails for the wrong reason gets
# deleted rather than fixed.
#
# Usage: bash tests/attach-invocation.test.sh
#        PRIEST_SKILL_UNDER_TEST=<file> bash tests/attach-invocation.test.sh
#        PRIEST_RULES_UNDER_TEST=<file> PRIEST_FLOW_UNDER_TEST=<file> …

set -uo pipefail

# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"

# A test-file-local override, defaulting to the real path — not a public surface and
# nothing in `bin/` reads it. It exists so the two negative cases are runnable: the
# pre-change prose, and a copy whose heading was renamed. Without it the self-check
# below could only be asserted to exist, never shown to fire.
SKILL="${PRIEST_SKILL_UNDER_TEST:-$REPO/skills/priest/SKILL.md}"

# Section 9 sweeps two more documents, so each gets the same override for the same
# reason: without it the cross-doc negative case could only be asserted to exist.
RULES="${PRIEST_RULES_UNDER_TEST:-$REPO/docs/RULES.md}"
FLOW="${PRIEST_FLOW_UNDER_TEST:-$REPO/docs/FLOW.md}"

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

[ -f "$SKILL" ] || { printf 'FAIL the skill under test does not exist: %s\n' "$SKILL"; exit 1; }

# --- 0. self-check: the extraction is live -----------------------------------
# A section that stopped matching would make every assertion below vacuously true,
# which is worse than no test: it reports a rule as held over an empty string. So
# the extraction is asserted first and the run ABORTS rather than continuing.
awk '/^## Phase 0a/{f=1} /^## Phase 0b/{f=0} f' "$SKILL" > "$TMP/section.md"
N="$(wc -l < "$TMP/section.md" | tr -d ' ')"
if [ "$N" -gt 20 ]; then
  ok "self-check: the Phase 0a section extracted ($N lines)"
else
  bad "self-check: the Phase 0a section did not extract from $SKILL — every assertion below would be vacuous"
  printf '\n%d passed, %d failed\n' "$pass" "$fail"
  exit 1
fi

tr '\n' ' ' < "$TMP/section.md" | tr -s ' ' > "$TMP/flat.txt"

has() {  # has <description> <pattern>
  if grep -qF -- "$2" "$TMP/flat.txt"; then ok "$1"; else bad "$1 — not found: $2"; fi
}
lacks() {
  if grep -qF -- "$2" "$TMP/flat.txt"; then bad "$1 — still present: $2"; else ok "$1"; fi
}

# --- 1. the condition is stated on BOTH sides --------------------------------
# Both, individually. One sentence naming only the branch being introduced would
# leave the other to inference, and the inference is what was wrong before.
has "the bare invocation is named as the resume" "A bare \`/priest\` — no task — is the resume"
has "a task-carrying invocation is named as a new run, offered no attach" \
    "A \`/priest <task>\` is a new run, and is never offered an attach"

# --- 2. what each branch does about the dispatch record ----------------------
has "the resume branch opens no dispatch" "Open **no** dispatch"
has "the empty store has priest-attach's own answer, not an invented one" "Nothing to attach"

# --- 3. the sentence R62 retracts is gone ------------------------------------
lacks "the unconditional attach-default sentence is gone" \
      "attaching is the default and starting fresh is the exception"

# --- 4. the deferral to a Phase 0b row that does not exist is gone -----------
# Phase 0a used to defer the choice to Phase 0b, whose admission table has no row
# for it. Nothing is carried on either branch now, so the sentence goes rather than
# the table growing a row for a question that is not asked there.
lacks "the Phase 0b deferral sentence is gone" "Carry the choice into Phase 0b"

# --- 5. the routing bullets belong to the resume branch ----------------------
has "the outcome bullets are scoped to the bare branch" "the bare branch's routing table"
# UNREADABLE used to be carved out as applying on both branches, *because the read
# happened either way*. It does not any more, so the carve-out has to be gone AND
# the table has to say it covers all four — a section that merely dropped the
# carve-out would leave UNREADABLE's branch to inference, which is the failure
# section 1 exists to prevent, one bullet lower down.
lacks "the UNREADABLE both-branches carve-out is gone" "applies on both"
# Anchored on the claim, not on the adverb that happens to carry it. An earlier
# draft asserted the bare word `entirely`: unique in the range today, so it did
# discriminate, but one unrelated adverb anywhere between `## Phase 0a` and
# `## Phase 0b` — a span that includes the whole `## The debug store` section —
# from asserting nothing at all.
has "the routing table is stated as wholly the resume branch's" \
    "none of them fires on a task-carrying invocation"

# --- 6. the boundary is the ask, not the transport ---------------------------
# An empty or whitespace-only argument carried no task. Phrasing the condition on
# the host's rendering instead would assert something no test here can hold.
has "the empty/whitespace argument boundary is resolved" "empty or whitespace-only carried no task"
has "the condition is not keyed to how arguments are rendered" "not the transport"

# --- 7. the read is retracted, and the cost is named rather than covered -----
# This section used to assert the opposite: that the reading SURVIVED on a
# task-carrying invocation, reported as one line. A human dropped that too, so what
# is worth holding now is the shape of the acceptance — because an accepted cost
# decays in a specific direction. The comfortable version is "a dispatch only this
# reading can see has no run, so nobody is waiting", which Gate B established is
# FALSE: `priest-attach` marks a dispatch resumable whenever its run is paused at
# all, and `priest-pending` reports only escalations. A future edit that quietly
# reverted to the comfortable version would make the retraction look free, and a
# retraction that looks free is one nobody revisits.
# The pattern names the SUBJECT, not just the predicate. `does not read the dispatch
# store` alone also matches a sentence about `priest-send` in the debug-store section,
# which the Phase-0a extraction range includes — so the short form passed on the
# pre-change prose too, i.e. it asserted nothing. Caught by running this file against
# the pre-change tree, which is the whole reason that demonstration is required.
has "the store is not read on a task-carrying invocation" \
    "A task-carrying invocation does not read the dispatch store"
has "the retraction is named as overruling a written argument" "overrules a written argument"
has "nothing is claimed to replace the reading" "nothing replaces it"
# Pinned on the CLASS, not on an enumeration. Round 3 of the earlier version found a
# draft naming three surfaces in a sentence that read as the complete set, when 14 of
# the 19 in `lib/classify.jq` are non-escalate. The class has to survive the
# retraction: it is what makes the cost a real cost.
has "the gap is stated as a class, not three examples" "most surfaces are not escalations"
has "the class is spelled out rather than enumerated" "a class rather than a short"
# The SENTENCE, not the command name. The bare name used to discriminate, and this
# change is what stopped it: the retraction's own prose added a second occurrence in
# the range ("No widened `priest-pending`, no compact mode on `priest-attach`"), so
# deleting the coverage argument this assertion exists to guard would have left it
# green. A pattern can be made vacuous by the prose around it, without being touched.
has "priest-pending is named as what does not cover it" \
    "\`priest-pending\` selects only what classifies as an"
# The two things the retraction gives up. The second one fell out of the same
# decision without being asked about, so the section has to name it explicitly or it
# reads as an oversight rather than a choice.
has "the surviving door is named, and named as the only one" "no other door"
has "the UNREADABLE loss is named as the second thing given up" "the second thing the retraction gives up"

# --- 8. the rule is cited, not restated --------------------------------------
has "Phase 0a cites R62" "R62"

# --- 9. the other two documents agree, in both directions --------------------
# `docs/RULES.md` carries R62's argument and `docs/FLOW.md` renders the same branch
# four times. Neither is bound to Phase 0a by anything else: `tests/flow-drift.test.sh` (deleted)
# binds FLOW's classify.jq tables, not this prose. So a change that moved SKILL.md and
# left either of them asserting the retracted obligation would go green everywhere —
# which is what happened to be true of every phrase below before this section existed.
#
# BOTH directions, deliberately. The negative sweep alone can be satisfied by a reword
# that avoids these strings and still implies the obligation; the positive assertions
# are what require each document to say the new thing. Neither half is sufficient.
# The flat copy is keyed on the WHOLE path, not on its leaf. Keyed on `basename`,
# two overrides pointed at files sharing a leaf name — `PRIEST_RULES_UNDER_TEST=/a/RULES.md
# PRIEST_FLOW_UNDER_TEST=/b/RULES.md`, or any harness staging the three under mirrored
# trees — would have the second overwrite the first, and every later assertion would
# read the wrong document while REPORTING the intended name. That is a silent wrong
# answer rather than an error, which is the one failure shape a test must not have.
flat_key() { printf '%s/cross-%s.flat' "$TMP" "$(printf '%s' "$1" | tr -c 'A-Za-z0-9._-' '_')"; }

for f in "$SKILL" "$RULES" "$FLOW"; do
  [ -f "$f" ] || { bad "cross-doc: file under test does not exist: $f"; continue; }
  b="$(basename "$f")"
  flat_f="$(flat_key "$f")"
  tr '\n' ' ' < "$f" | tr -s ' ' > "$flat_f"
  for phrase in \
      'may not be skipped either' \
      'not a courtesy' \
      'eported, never asked' \
      'The one-line report is not' \
      'applies on both' \
      'The read happens either way' \
      'the reading still'; do
    if grep -qF -- "$phrase" "$flat_f"; then
      bad "cross-doc: $b still asserts the retracted obligation — found: $phrase"
    else
      ok "cross-doc: $b no longer asserts \"$phrase\""
    fi
  done
done

# And each document states the retraction positively, in its own vocabulary.
cross_has() {  # cross_has <label> <file> <pattern>
  local flat
  flat="$(flat_key "$2")"
  if grep -qF -- "$3" "$flat"; then ok "$1"; else bad "$1 — not found in $(basename "$2"): $3"; fi
}
cross_has "RULES.md states that nothing pays for the retraction" "$RULES" "nothing pays for it"
cross_has "RULES.md marks it an accepted cost rather than a solved one" "$RULES" "accepted cost, not a solved one"
cross_has "RULES.md names the two alternatives a human refused" "$RULES" "refused by name"
# The provenance split, and it is the assertion that earned its place the hard way.
# A draft of this section claimed a human had refused THREE alternatives by name,
# while the handover artifact recorded that two were put to them and the third was
# ruled out by the run by analogy — a decision attributed to a person who was never
# shown it, in the document whose whole job is the honest accounting, with a green
# test behind it. Pin the distinction, not just the refusal.
cross_has "RULES.md keeps the run's own ruling-out distinct from the human's" "$RULES" \
          "ruled out by the run rather than by the human"
# Anchored inside the RULE ROW, not on the sentence fragment: `does not read the
# dispatch store at all` occurs twice in this file — once in the row and once in the
# payment clause — so the short form would survive deleting the row it exists to pin.
cross_has "R62 itself now covers the read, not only the offer" "$RULES" \
          "is a new run and does not read the dispatch store at all"
# FLOW.md renders this branch FOUR times and each rendering gets its own assertion.
# Three did before; the Step 1b ELSE block — the rendering AC-3 names first — did not,
# because it spells the sentence "The dispatch store is NOT read" while the mermaid
# node spells it "the store is NOT read", so one pattern silently covered only the
# node. A reworded revert of the block alone would have gone green in both directions.
cross_has "FLOW.md Step 1b renders the task branch as reading nothing" "$FLOW" "The dispatch store is NOT read"
cross_has "FLOW.md's mermaid node renders it too" "$FLOW" "the store is NOT read"
cross_has "FLOW.md scopes UNREADABLE to the resume branch" "$FLOW" "the resume branch reports it"
cross_has "FLOW.md says nothing covers the difference" "$FLOW" "nothing now covers the difference"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
