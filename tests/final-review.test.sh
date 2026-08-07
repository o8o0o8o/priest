#!/usr/bin/env bash
# final-review.test.sh — the clauses that make G7 an independent review.
#
# docs/RULES.md names R14 and R15 as enforced here. They used to name
# `skills/priest/SKILL.md` itself, which is not a check — it is the rule restated.
# The properties below are the ones whose removal would leave a review that still
# runs, still reads well, and is no longer independent:
#
#   R14  the reviewer gets the original ask VERBATIM
#   R15  the reviewer never sees this conversation — and never PLAN.md
#   G7   different model · disciplined reviewer · no veto · fires before the work
#        becomes shared, on all three triggers
#
# Plus one drift check: the diff command 2h reads with must stay byte-identical to
# the one the plugin hashes `reviewed_diff_sha` from. If the plugin changes its
# flags, a review reading a different byte-stream would still pass every other
# assertion here while quietly no longer reviewing what the gates covered.
#
# Usage: bash tests/final-review.test.sh

set -uo pipefail

# `printf ... | grep -q` is a SIGPIPE race under `set -o pipefail`, and it made
# this suite intermittently red on a PASSING assertion. grep -q exits the moment
# it matches; printf then dies of SIGPIPE (141); pipefail promotes that to the
# pipeline's status, so a found string reports "missing". Observed roughly one
# run in five once SKILL.md grew past ~500 lines. Herestrings have no pipeline
# and no second process to race with.
HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
SKILL="$REPO/skills/priest/SKILL.md"
pass=0; fail=0

ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

[ -f "$SKILL" ] || { echo "FAIL: $SKILL not found"; exit 1; }
SRC="$(cat "$SKILL")"

# The 2h block itself, so a clause satisfied somewhere else in the file does not
# count. sed range: from the 2h heading to the next `## ` (Phase 3).
BLOCK="$(printf '%s' "$SRC" | sed -n '/^### 2h\./,/^## /p')"

# Prose in this file is hard-wrapped and the diff command is continued with a
# trailing backslash, so a phrase that spans a line break is still one phrase.
# Match against a flattened copy — otherwise the test measures where the wrap
# happens to fall, which is not a property worth enforcing.
flatten() { printf '%s' "$1" | tr '\n' ' ' | sed 's/\\ / /g' | tr -s ' '; }
FLAT="$(flatten "$BLOCK")"

has()   { if grep -qiF -- "$1" <<<"$2"; then ok "$3"; else bad "$3 — missing: $1"; fi; }
hasre() { if grep -qiE -- "$1" <<<"$2"; then ok "$3"; else bad "$3 — no match: $1"; fi; }

# --- the step exists and is reachable -------------------------------------
if [ -n "$BLOCK" ]; then ok "2h exists as its own step"
else bad "2h missing — G7 has no protocol step"; fi

hasre 'run 2h|2h first'  "$SRC" "2c routes landing surfaces into 2h (it is not orphaned)"
has   '(2h)'             "$SRC" "Phase 3 reports the review's verdict"

# --- R14: the ask reaches the reviewer intact -----------------------------
has   'verbatim'         "$FLAT" "R14: the ask is passed verbatim"
hasre 'never your summary|not your summary' \
                         "$FLAT" "R14: a priest-written summary is named and forbidden"
has   'R14'              "$FLAT" "R14: the step cites the rule it implements"

# --- R15: fresh context, and the PLAN.md carve-out ------------------------
has   'never sees this conversation' "$FLAT" "R15: the transcript is withheld"
has   'PLAN.md'                      "$FLAT" "R15: PLAN.md is named as withheld too"
has   'R15'                          "$FLAT" "R15: the step cites the rule it implements"

# PLAN.md matters on its own: a reviewer handed the plan grades the diff against
# the run's own account of its intent, which is Gate A's question, already answered.
hasre 'against the plan instead of against the ask' \
      "$FLAT" "R15: the reason PLAN.md is withheld is stated, not just the rule"

# --- independence mechanics ------------------------------------------------
has   'different model'  "$FLAT" "G7: a different model is required"
has   'subagent'         "$FLAT" "G7: it is spawned, not run inline"
hasre 'never review it inline|do not review it inline' \
                         "$FLAT" "G7: inline review is explicitly forbidden"
has   'code-review'      "$FLAT" "G7: a disciplined reviewer, not an improvised prompt"

# --- no veto ---------------------------------------------------------------
has   'no veto'          "$FLAT" "G7: the review cannot block"
hasre 'policy is still honoured|policy is still honored' \
                         "$FLAT" "G7: a standing push policy is not overridden by a finding"
has   'R24'              "$FLAT" "G7: the finding may not be softened on its way out"

# --- all three triggers, because two of them are the unwatched runs --------
has   'merge-gate'       "$FLAT" "trigger: the merge gate"
has   'push-prompt'      "$FLAT" "trigger: the push prompt"
has   'terminal'         "$FLAT" "trigger: a terminal run that hit neither"
hasre 'once per run'     "$FLAT" "the review runs once, not per surface"

# 20 of 24 real runs have no merge gate. A 2h that fires only there would skip
# exactly the runs with no human in the loop.
hasre 'gates\.merge\.required' "$FLAT" "the no-merge-gate case is named, not assumed away"

# --- read-only ------------------------------------------------------------
has 'Read-only'          "$FLAT" "the diff read is declared read-only"
hasre 'never .git add.|never `git add`' \
                         "$FLAT" "index-mutating reads are forbidden too"

# --- drift: the diff flags must match the plugin's hash command -----------
FLAGS='--no-color --no-ext-diff --no-textconv --no-renames --diff-algorithm=myers --src-prefix=a/ --dst-prefix=b/'
if tr -s ' \n' '  ' <<<"$FLAT" | grep -F -- "$FLAGS" >/dev/null; then
  ok "2h reads the diff with the gate-hash flag set"
else
  bad "2h's diff flags do not match the documented gate-hash flag set"
fi

# Pin against the HOOK, not the prose. `enforce-gates.sh` is what actually
# recomputes the hash and blocks the commit, and the skill's own wording is that
# the documented flags "MUST match those the enforce-gates.sh hook uses verbatim"
# — so the hook is the authority and the docs are the copy.
#
# This assertion first looked only at `skills/auto-task/SKILL.md` and went red at
# plugin v0.30.1, when the formula RELOCATED into `references/phase-3-gates.md`
# during the spine/references split. The flags had not moved at all. A drift check
# keyed on which file the prose happens to live in measures the docs' filing
# system; keyed on the hook it measures the thing that would actually make 2h
# review different bytes than the gates covered.
PLUGIN_HOOK="$REPO/../auto-task-plugin/hooks/enforce-gates.sh"
if [ -f "$PLUGIN_HOOK" ]; then
  if grep -F -- "$FLAGS" "$PLUGIN_HOOK" >/dev/null 2>&1; then
    ok "drift: the plugin's hook still hashes reviewed_diff_sha with those same flags"
  else
    bad "drift: the plugin hook's reviewed_diff_sha flags moved — 2h would review different bytes than the gates covered"
  fi
  # The documented copy must still agree with the hook somewhere in the spec, or
  # the plugin is telling its own runs to hash differently from what it enforces.
  PLUGIN_SPEC="$REPO/../auto-task-plugin/skills/auto-task"
  if grep -rF -- "$FLAGS" "$PLUGIN_SPEC" >/dev/null 2>&1; then
    ok "drift: the plugin's spec documents the same flag set as its hook"
  else
    bad "drift: the plugin's spec no longer documents the hook's flag set"
  fi
else
  printf 'skip  drift: sibling auto-task-plugin not present\n'
fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
