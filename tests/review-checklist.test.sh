#!/usr/bin/env bash
# shellcheck disable=SC2016
# ^ FILE-WIDE, and it must sit before the first command to be file-wide. Every
#   quoted pattern below is a grep/awk PATTERN, not a shell expression, and several
#   contain `*` and `$` because the spec prose they match is Markdown. Single quotes
#   are mandatory: expansion is exactly what must not happen.
#
# review-checklist.test.sh — a RATCHET on the Phase 3 dimensions of the code-review
# checklist.
#
# WHAT IT GUARDS, AND WHY NOTHING ELSE DOES.
#
# `plugins/crusher/hooks/enforce-gates.sh` blocks a run's commit unless
# `gates.code_review.tool == "skill:crusher-code-review"`. That checks **which**
# skill ran. It has never checked **what that skill checked** — so the checklist's
# dimensions could be deleted one by one and every gate in the pipeline would still
# report green. This file is the missing half: the skill's Phase 3 dimension set is
# declared here, and the declaration fails in BOTH directions.
#
#   a declared dimension no longer in the skill -> someone deleted a dimension, or
#                                                  reformatted its heading so the
#                                                  extractor stopped seeing it
#   a dimension in the skill not declared here  -> someone added one; declare it and
#                                                  say why, so the set stays a
#                                                  description of the code rather
#                                                  than of its history
#
# WHY IT LIVES IN priest/tests/ RATHER THAN plugins/crusher/tests/.
# `tests/run-all.sh` globs only `"$HERE"/*.test.sh` — priest's own suite. The plugin
# directory holds test files and no runner, and nothing executes them. An assertion
# placed there would be a comment with syntax. Precedent for asserting on plugin spec
# from here: `tests/generic-check-floor.test.sh` and `tests/ripper.test.sh`.
#
# THE EXTRACTOR IS THE HARD PART, AND THE OBVIOUS VERSIONS ARE ALL WRONG.
# Measured against the file this guards, inside the Phase 3 block:
#
#   `^\*\*[A-Z][a-z]+\*\*`     -> 6 of 7. Misses `**Edge cases**` (two words).
#   `^\*\*[A-Z][a-z ]+\*\*$`   -> misses `**Comments**`, which carries a trailing
#                                 em-dash annotation.
#   `^\*\*`                    -> 13 matches for 7 dimensions. The other six are
#                                 ordinary paragraphs with bold leads. Over-collects
#                                 by 86%, and direction 2 would fire on prose forever.
#
# A word-count filter separates them cleanly today (dimensions are 1-2 words, the
# decoys 5+) and is REJECTED anyway: it is an unmeasured threshold with no sample
# behind it, which docs/RULES.md R7/R8 forbid, and it breaks on the first three-word
# dimension. The discriminator used instead is structural, so it separates on shape
# rather than on size:
#
#   a dimension heading is a bold span that is THE WHOLE LINE,
#   or a bold span followed by an EM-DASH annotation.
#
# Every decoy is a bold span followed by a space and ordinary prose. Measured on the
# tree this was written against: 7 matched, 0 decoys.
#
# WHAT THIS SUITE DOES NOT COVER, so its silence is not read as coverage
# (docs/RULES.md R3). It pins the dimension SET. It does not pin the clauses inside a
# dimension: a bullet deleted from a dimension that keeps its heading changes a
# printed number here and fails nothing. That is deliberate — asserting clause counts
# would turn every prose edit into a red test, and two follow-ups already parked
# against this checklist would each change a count. The counts are therefore reported
# so a shrink is visible in a diff, and never asserted (R7/R8).
#
# It also cannot prove a run HONOURS the checklist. This is a grep over spec prose: it
# proves the contract is WRITTEN. Runtime behaviour needs a live review.
#
# Usage: bash tests/review-checklist.test.sh
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
SKILL="${REVIEW_CHECKLIST_SKILL:-$REPO/plugins/crusher/skills/crusher-code-review/SKILL.md}"
pass=0; fail=0
ok()  { printf '  ok   %s\n' "$1"; pass=$((pass+1)); }
bad() { printf '  FAIL %s\n' "$1"; fail=$((fail+1)); }

if [ ! -f "$SKILL" ]; then
  bad "the checklist is not at $SKILL — nothing to guard"
  printf '\n%d passed, %d failed\n' "$pass" "$fail"; exit 1
fi

# ---------------------------------------------------------------------------
# The declaration. Pipe-delimited, one per line: <dimension>|<what it covers>.
# NOT an associative array — macOS ships bash 3.2, which has none, and every other
# table in this repo (PRIEST_CONFIG_KEYS, plugin-knowledge.test.sh's DECLARED) is
# delimited text for the same reason.
#
# The reason column is not decoration: it is what a future reader needs in order to
# decide whether an entry may be removed.
# ---------------------------------------------------------------------------
DECLARED='
Correctness|does the logic match its stated intent — async, error paths, boundaries
Bugs|null derefs, races, logic errors, coercion traps, resource leaks
Regressions|public API, return shape, behaviour contract, existing callers
Edge cases|empty, single, max/min, off-by-one, duplicate and out-of-order input
Complexity|overengineering, dead code, and the duplication-search obligation
Consistency|divergence from neighbouring style, naming and project conventions
Comments|the one dimension with a positive clause: when a comment SHOULD exist, and the two-rule severity split
'

# --- extraction -------------------------------------------------------------
# Scoped to the Phase 3 block. Phase 4 and Phase 5 carry bold-lead paragraphs of
# their own, and an unscoped sweep would collect them.
PHASE3="$(awk '/^## Phase 3/{f=1;next} f && /^## /{exit} f' "$SKILL")"

# The structural discriminator. The em-dash is U+2014; a hyphen will not match, which
# is intended — the annotation style is part of the shape being recognised.
DISCRIMINATOR='^\*\*[^*]+\*\*( —|$)'

FOUND="$(printf '%s\n' "$PHASE3" \
         | grep -E "$DISCRIMINATOR" \
         | sed -E 's/^\*\*([^*]+)\*\*.*/\1/' \
         | sort)"

# --- SELF-CHECK FIRST -------------------------------------------------------
# A ratchet whose extraction has stopped matching compares empty against empty and
# reports agreement it never checked. tests/void-floor.test.sh and
# tests/plugin-knowledge.test.sh each guard the same failure.
if [ -n "$FOUND" ]; then
  ok "extraction is non-empty ($(printf '%s\n' "$FOUND" | wc -l | tr -d ' ') dimensions), so the checks below are live"
else
  bad "extraction matched NOTHING inside the Phase 3 block — the discriminator is stale,"
  printf '       and every check below would be vacuous. Fix the extractor before trusting a pass.\n'
  printf '\n%d passed, %d failed\n' "$pass" "$fail"; exit 1
fi

DECL="$(printf '%s\n' "$DECLARED" | grep -v '^$' | cut -d'|' -f1 | sort)"

# --- direction 1: a declared dimension must still be there -------------------
GONE="$(comm -13 <(printf '%s\n' "$FOUND") <(printf '%s\n' "$DECL"))"
if [ -z "$GONE" ]; then
  ok "every declared dimension is still in the checklist"
else
  bad "these dimensions are declared but the extractor no longer finds them:"
  printf '%s\n' "$GONE" | sed 's/^/         /'
  printf '       Either the dimension was DELETED, or its heading was REFORMATTED so the\n'
  printf '       discriminator stopped matching — a colon annotation (`**Name:** ...`) does\n'
  printf '       this, and reads identically to a human. Check the heading before concluding\n'
  printf '       the dimension is gone.\n'
fi

# --- direction 2: the declaration must not go stale --------------------------
NEW="$(comm -23 <(printf '%s\n' "$FOUND") <(printf '%s\n' "$DECL"))"
if [ -z "$NEW" ]; then
  ok "no undeclared dimension has appeared — the list describes the checklist"
else
  bad "these dimensions are in the checklist and not declared here:"
  printf '%s\n' "$NEW" | sed 's/^/         /'
  printf '       Add each above with the reason it exists, so the set keeps describing the\n'
  printf '       code rather than its history.\n'
fi

# --- every entry carries a reason -------------------------------------------
missing_reason="$(printf '%s\n' "$DECLARED" | grep -v '^$' \
                  | awk -F'|' '$2 == "" { print $1 }' | tr '\n' ' ')"
if [ -z "$missing_reason" ]; then
  ok "every declaration states what its dimension covers"
else
  bad "declared with no reason:$missing_reason"
fi

# --- the counts are reported, never asserted --------------------------------
# R7/R8: no threshold here has a sample behind it. The per-dimension bullet counts are
# printed so a deleted clause is visible in a diff of this test's own output; nothing
# fails on their value. This is the documented limit in the header, made observable.
printf '  note dimensions declared: %s. Bullets per dimension (reported, not judged):\n' \
       "$(printf '%s\n' "$DECL" | wc -l | tr -d ' ')"
printf '%s\n' "$PHASE3" | awk -v disc='^\\*\\*[^*]+\\*\\*( —|$)' '
  $0 ~ disc { if (name != "") printf "         %-14s %d\n", name, n
              name = $0; sub(/^\*\*/, "", name); sub(/\*\*.*$/, "", name); n = 0; next }
  name != "" && /^- / { n++ }
  END { if (name != "") printf "         %-14s %d\n", name, n }'
printf '       A clause deleted from inside a dimension moves one of these numbers and\n'
printf '       fails nothing — see the header. Asserting them would redden every prose edit.\n'

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
