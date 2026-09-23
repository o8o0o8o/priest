#!/usr/bin/env bash
# cited-tests-exist.test.sh — a tracked file may not name a test that is not there.
#
# THE FAILURE THIS CATCHES. `docs/RULES.md`'s Checked column named eleven test files
# that do not exist, and `CLAUDE.md` twice claimed a test holds a rule when the file
# had been deleted — once with the word "still" in front of it. A citation of a
# deleted test is worse than no citation: it tells a reader the rule is enforced and
# sends them to a file that is not there, and this repo's own conventions say that
# naming a test which does not hold a rule is "the exact failure the rest of this
# document exists to prevent".
#
# THE MARKER. A deleted test may still be cited — its lesson often outlives it, and
# several comments in `tests/` quote one for the rule it established. What it may not
# do is read as live. So a citation of a file that is not in the tree must be followed
# by `(deleted)`, and this test fails in BOTH directions: an unmarked dead citation,
# and a `(deleted)` marker on a test that is alive.
#
# THE MARKER BINDS TO THE CITATION, NOT THE LINE, and that distinction is not
# pedantry — it was a live defect in the first version of this file.
# `tests/transcript.test.sh:21` cites two tests on one line, one live and one
# deleted:
#     # SELF-CHECK FIRST, per tests/one-prompt.test.sh and tests/settings-drift.test.sh (deleted):
# A line-scoped rule reads that as the live test being marked deleted and fails a
# correct line. So each occurrence is judged by the text that immediately follows it.
#
# WHY BOTH DIRECTIONS. A one-way check rots into a rubber stamp. If the marker could
# be applied freely, the cheapest way past the first half would be to mark every
# citation, which would then say nothing. The live-marked direction is what keeps the
# marker meaningful.
#
# CHANGELOG.md IS EXEMPT, and deliberately. It records what happened, so an entry
# saying a test was added is true of the moment it describes even after the file goes.
# Rewriting released history to satisfy a ratchet would be the ratchet corrupting the
# record it exists to protect.
#
# Usage: bash tests/cited-tests-exist.test.sh

set -uo pipefail
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd -P "$HERE/.." && pwd)"
cd "$ROOT" || exit 1

pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

command -v git >/dev/null 2>&1 || { echo "SKIP: no git"; exit 77; }
git rev-parse --git-dir >/dev/null 2>&1 || { echo "SKIP: not a git checkout"; exit 77; }

# The corpus is git's index, not a glob: a file nobody tracks is nobody's claim, and a
# glob would also sweep the untracked run stores under .priest/.
# TWO EXEMPTIONS, both about what a citation IS rather than about convenience.
#
# EVERY CHANGELOG, not just the root one. A changelog records what happened, so an
# entry saying a test was added is true of the moment it describes even after the file
# goes. Rewriting released history to satisfy a ratchet would be the ratchet corrupting
# the record it exists to protect. The plugin ships its own, and missing it was an
# oversight the first run caught — seven hits, all in landed entries.
#
# TEST FIXTURES, because the strings in them are DATA, not claims. `tests/fixtures/`
# holds sample decompositions whose acceptance criteria read like "unit tests in
# tests/BUCKET.test.sh pass" (uppercased here so this illustration is not itself a
# citation) — a fictional test in a fictional task, which is the whole point of a
# fixture. Demanding `(deleted)` there would mean editing the data a test asserts
# against in order to quiet a different test.
#
# THE EXEMPTION IS A FLOOR, NOT THE ANSWER, and the difference bit once. The same
# fictional criteria also appear INLINE in `tests/priest-ripper.test.sh` and
# `tests/resume.test.sh`, outside `tests/fixtures/`, where a mechanical marking pass
# stamped them `(deleted)` — asserting that `tests/BUCKET.test.sh` once existed and was
# removed, which is false; it never existed. A name's fictionality should be visible in
# the name, not inferred from its directory, so those were renamed to the uppercase
# convention instead. Prefer that for new fixture data wherever it lives; the directory
# exemption remains only for the JSON files, whose contents a test asserts against
# verbatim.
# NO EXTENSION GLOB, and that is the third thing this corpus got wrong. An earlier
# version listed `*.md *.sh *.jq *.json`, which silently omitted every command in
# `bin/` — 33 extensionless executables, several of which DO cite a deleted test. They
# happen to be marked correctly today, by hand, with nothing checking them. A ratchet
# whose corpus quietly excludes the directory most likely to cite a test is the kind of
# coverage hole this whole child exists to close, so the corpus is now every tracked
# file, minus the exemptions above, minus anything `grep` reports as binary.
tracked_files() {
  git ls-files \
    | grep -v '/CHANGELOG\.md$' | grep -v '^CHANGELOG\.md$' \
    | grep -v '^tests/fixtures/' \
    | grep -v '^\.priest/' \
    | while IFS= read -r f; do
        # -I makes grep skip binary files; a file it will not read is a file this
        # sweep cannot make a claim about, so it is left out rather than guessed at.
        [ -f "$f" ] && grep -Iq . "$f" 2>/dev/null && printf '%s\n' "$f"
      done
}

CITE_RE='tests/[a-z0-9][a-z0-9-]*\.test\.sh'

test_exists() { # <tests/NAME.test.sh> — uppercase so this placeholder is not itself a citation
  [ -f "$ROOT/$1" ] || [ -f "$ROOT/plugins/priest-crusher/$1" ]
}

# Every citation in the corpus, one per line, as `<file>\t<cite>\t<marked|unmarked>`.
# The marker must appear within the short run of text that follows the citation —
# long enough to clear a closing backtick, a comma or a quote, short enough that a
# `(deleted)` belonging to the NEXT citation on the same line cannot be claimed by
# this one.
citations() {
  tracked_files | while IFS= read -r f; do
    [ -f "$f" ] || continue
    LC_ALL=C awk -v F="$f" -v RE="$CITE_RE" '
      {
        line = $0
        while (match(line, RE)) {
          cite = substr(line, RSTART, RLENGTH)
          tail = substr(line, RSTART + RLENGTH, 14)
          printf "%s\t%s\t%s\n", F, cite, (tail ~ /\(deleted\)/ ? "marked" : "unmarked")
          line = substr(line, RSTART + RLENGTH)
        }
      }' "$f"
  done
}

# --- self-check the extraction FIRST ----------------------------------------
#
# The rule this repo already keeps: a sweep whose pattern has stopped matching
# compares empty against empty and reports agreement it never checked. Three tests
# written in this same sitting were vacuous for exactly that reason, so this one
# proves its own extraction finds something, finds BOTH marker states, and resolves
# at least one citation to a real file — before it trusts any zero below.
ALL="$(citations)"
n_cites="$(printf '%s' "$ALL" | grep -c '[^[:space:]]' || true)"
n_files="$(printf '%s' "$ALL" | cut -f1 | sort -u | grep -c '[^[:space:]]' || true)"
n_live=0
while IFS=$'\t' read -r _f c _m; do
  [ -n "${c:-}" ] || continue
  test_exists "$c" && { n_live=$((n_live+1)); break; }
done <<EOF
$ALL
EOF

if [ "$n_cites" -gt 0 ] && [ "$n_files" -gt 0 ] && [ "$n_live" -gt 0 ]; then
  ok "extraction is live: $n_cites citation(s) across $n_files file(s), at least one resolving to a real test"
else
  bad "extraction proved nothing (cites=$n_cites files=$n_files live=$n_live) — every check below would be vacuous"
  printf '\n%d passed, %d failed\n' "$pass" "$fail"
  exit 1
fi

# --- direction 1: a dead citation must be marked ----------------------------
unmarked=""
while IFS=$'\t' read -r f c m; do
  [ -n "${c:-}" ] || continue
  [ "$m" = "unmarked" ] || continue
  test_exists "$c" && continue
  unmarked="$unmarked$f: $c"$'\n'
done <<EOF
$ALL
EOF

if [ -z "$unmarked" ]; then
  ok "every citation of a missing test is followed by (deleted)"
else
  bad "these cite a test that is not in the tree and are not marked (deleted):"
  printf '%s' "$unmarked" | sort -u | sed 's/^/       /'
fi

# --- direction 2: a live test must NOT be marked deleted --------------------
#
# The half that keeps the marker honest: without it, marking everything is the
# cheapest way past direction 1, and a marker on every citation says nothing.
mismarked=""
while IFS=$'\t' read -r f c m; do
  [ -n "${c:-}" ] || continue
  [ "$m" = "marked" ] || continue
  test_exists "$c" && mismarked="$mismarked$f: $c"$'\n'
done <<EOF
$ALL
EOF

if [ -z "$mismarked" ]; then
  ok "no live test is marked (deleted)"
else
  bad "these mark a test that DOES exist as (deleted):"
  printf '%s' "$mismarked" | sort -u | sed 's/^/       /'
fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
