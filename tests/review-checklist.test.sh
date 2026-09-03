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
# WHAT IT ASSERTS ABOUT CLAUSES, AND WHAT IT ONLY REPORTS.
#
# There is a floor and there is a measurement, and the difference is the difference
# between a monotonic check and a threshold.
#
#   FLOOR (asserted)     every declared dimension carries at least one bullet. A
#                        dimension whose heading survives while its body is deleted
#                        is a gutted dimension, and it fails here.
#   COUNTS (reported)    the per-dimension bullet totals are printed and nothing
#                        compares them. A prose edit that moves a count from 5 to 4
#                        is ordinary work and must not redden the suite.
#
# The first version of this file had no floor, on the reasoning that asserting
# anything about counts would be an unmeasured threshold under docs/RULES.md R7/R8.
# That reasoning was wrong, and the correction is worth keeping because the mistake is
# an easy one: **R7/R8 forbids an ARBITRARY FIXED threshold, not a MONOTONIC check.**
# "At least one" needs no sample behind it — zero bullets is not a small number of
# bullets, it is an empty dimension. Skipping the floor did not avoid a threshold; it
# left the exact defect this file exists to catch alive one level down.
#
# WHAT THIS SUITE STILL DOES NOT COVER, so its silence is not read as coverage
# (docs/RULES.md R3). Between "all bullets" and "one bullet" it is blind: a dimension
# cut from five clauses to one passes, showing a printed 1. Closing that needs a
# committed baseline to compare against, which is a heavier mechanism than this file
# carries — and it would go red on work already parked against this checklist.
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

# --- the bullet counts: one FLOOR asserted, the values only reported ---------
# The counts are computed once and used twice, so the floor and the report cannot
# disagree about what they saw.
#
# Two things the counter has to get right, both found by an adversarial pass on an
# earlier version of this block that got them wrong:
#
#   FENCED LINES DO NOT COUNT. A `- ` inside a code fence is an example, not a
#   checklist item. Without this, a dimension emptied of every real bullet but left
#   with a fenced snippet containing one dash line satisfies the floor — which is the
#   gutted-dimension defect the floor exists to catch, wearing a disguise.
#
#   `*` IS A BULLET TOO. CommonMark accepts `-`, `*` and `+`. Counting only `-` makes
#   an editor's ordinary marker choice look like an emptied dimension, and a false
#   alarm here is worse than the hole: a ratchet that cries wolf gets deleted. Today
#   every bullet in the block uses `-`, so this is latent rather than active — which
#   is exactly when it is cheap to fix.
COUNTS="$(printf '%s\n' "$PHASE3" | awk -v disc='^\\*\\*[^*]+\\*\\*( —|$)' '
  /^```/          { fence = !fence; next }
  fence           { next }
  $0 ~ disc { if (name != "") printf "%s|%d\n", name, n
              name = $0; sub(/^\*\*/, "", name); sub(/\*\*.*$/, "", name); n = 0; next }
  name != "" && /^[-*+] / { n++ }
  END { if (name != "") printf "%s|%d\n", name, n }')"

# THE TWO EXTRACTORS MUST AGREE — asserted before the floor, because the floor cannot
# see a dimension that never reached it.
#
# `FOUND` is a grep over the block; `COUNTS` is an awk pass with its own control flow.
# They should always name the same set. An adversarial pass found the case where they
# do not: an UNBALANCED code fence — one opener, no closer, an ordinary authoring slip
# — makes the awk `fence { next }` rule consume every later line INCLUDING dimension
# headings, so those dimensions never enter `COUNTS` at all. The floor below iterates
# `COUNTS` entries, so such a dimension is not checked, not printed, and not reported
# as zero. It is invisible, and the suite still prints ok.
#
# The fix is not to teach the counter more markdown — that is a race with every future
# authoring construct. It is to require the two extractors to agree, so a divergence
# fails loudly whatever caused it.
COUNTED="$(printf '%s\n' "$COUNTS" | cut -d'|' -f1 | sort)"
LOST="$(comm -13 <(printf '%s\n' "$COUNTED") <(printf '%s\n' "$DECL") | tr '\n' ' ')"
if [ -z "${LOST// /}" ]; then
  ok "the heading scan and the bullet counter agree on the dimension set"
else
  bad "these dimensions were found as headings but never reached the counter:$LOST"
  printf '       They are absent from the count set, not zero in it — so the floor below\n'
  printf '       cannot see them. The usual cause is an UNBALANCED code fence earlier in\n'
  printf '       the block swallowing the headings after it. Close the fence.\n'
fi

# THE FLOOR — asserted. A dimension whose heading survives while its body is deleted
# would otherwise pass here, which is the defect this file exists to catch arriving one
# level down. "At least one" is a monotonic check, not a threshold: it needs no sample.
EMPTY="$(printf '%s\n' "$COUNTS" | awk -F'|' '$2 == 0 { print $1 }' | tr '\n' ' ')"
if [ -z "${EMPTY// /}" ]; then
  ok "every dimension carries at least one bullet — none has been gutted"
else
  bad "these dimensions have a heading and NO bullets under it:$EMPTY"
  printf '       The heading survived and the body did not, so the dimension is present in\n'
  printf '       name only. Restore its bullets, or remove the dimension and its declaration.\n'
fi

# THE VALUES — reported, never compared. A prose edit moving a count from 5 to 4 is
# ordinary work; reddening the suite for it is what R7/R8 actually rules out.
printf '  note dimensions declared: %s. Bullets per dimension (reported, not judged):\n' \
       "$(printf '%s\n' "$DECL" | wc -l | tr -d ' ')"
printf '%s\n' "$COUNTS" | awk -F'|' '{ printf "         %-14s %d\n", $1, $2 }'
printf '       Only the zero case is asserted, above. Between five clauses and one this\n'
printf '       suite is blind — see the header for why that boundary is where it is.\n'

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
