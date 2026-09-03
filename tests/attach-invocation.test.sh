#!/usr/bin/env bash
# attach-invocation.test.sh — Phase 0a offers an attach on a bare `/priest`, and
# on no other invocation. **R62.**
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
# resume branch's table, and `UNREADABLE` is the one that stays on both.
#
# MATCHING IS DONE ON A WHITESPACE-FLATTENED COPY of the section, deliberately. The
# subject is prose that gets rewrapped; a pattern anchored to a line break would fail
# on a reflow that changed no meaning, and a test that fails for the wrong reason gets
# deleted rather than fixed.
#
# Usage: bash tests/attach-invocation.test.sh
#        PRIEST_SKILL_UNDER_TEST=<file> bash tests/attach-invocation.test.sh

set -uo pipefail

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"

# A test-file-local override, defaulting to the real path — not a public surface and
# nothing in `bin/` reads it. It exists so the two negative cases are runnable: the
# pre-change prose, and a copy whose heading was renamed. Without it the self-check
# below could only be asserted to exist, never shown to fire.
SKILL="${PRIEST_SKILL_UNDER_TEST:-$REPO/skills/priest/SKILL.md}"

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
has "UNREADABLE is stated as applying on both branches" "applies on both"

# --- 6. the boundary is the ask, not the transport ---------------------------
# An empty or whitespace-only argument carried no task. Phrasing the condition on
# the host's rendering instead would assert something no test here can hold.
has "the empty/whitespace argument boundary is resolved" "empty or whitespace-only carried no task"
has "the condition is not keyed to how arguments are rendered" "not the transport"

# --- 7. the read survives on a task-carrying invocation, as a report ---------
# Dropping the offer must not turn into dropping the reading, and the reason is
# sharper than "an UNREADABLE record looks like no record". Gate B found the first
# draft of this section resting on a FALSE claim — that a dispatch only this reading
# can see has no run, so nobody is waiting on it. `priest-attach` marks a dispatch
# resumable whenever its run is paused at all, and `priest-pending` reports only
# escalations, so a run stopped at `push-prompt`, a `crash` or a judgeable
# `plan-approval` reaches a human through this line and nothing else. The section
# has to keep saying so, or the argument decays back to the comfortable version and
# the line becomes skippable.
# Matched on the case-stable half: the phrase opens a sentence in the current
# wording, and asserting the capital would break on a reflow that changed nothing.
has "a non-empty resumable set is reported rather than asked" "eported, never asked"
has "the report is mandatory, not a courtesy" "not a courtesy"
# Pinned on the CLASS, not on an enumeration. Round 3 found the first draft naming
# three surfaces in a sentence that read as the complete set, when 14 of the 19 in
# `lib/classify.jq` are non-escalate. So the assertion checks that the section
# states the class and names `priest-pending` as what does not cover it — a reword
# that dropped back to three examples would fail here.
has "the gap is stated as a class, not three examples" "most surfaces are not escalations"
has "priest-pending is named as what does not cover it" "priest-pending"
has "the class rule is spelled out" "is not an escalation reaches a human"

# --- 8. the rule is cited, not restated --------------------------------------
has "Phase 0a cites R62" "R62"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
