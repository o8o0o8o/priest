#!/usr/bin/env bash
# icons.test.sh — one glyph per component, and it never stands in for the prefix.
#
# WHAT THIS HOLDS. A dispatched transcript has two authors and, until this
# existed, one marker: the `priest ·` prefix, which says priest wrote a line and
# nothing about which component the line is about. So `summoning priest-lurker`,
# `summoning priest-ripper` and a `handing over` to priest-crusher all looked alike at a
# glance. Four glyphs fix that — but a glyph that DISPLACED the prefix would
# trade a machine-checkable boundary for a picture of one, because the prefix is
# what the workflow rule points at and a glyph is decoration a font may fail to
# draw. So the assertion that matters most here is a NEGATIVE.
#
# THE NEGATIVE IS ANCHORED TO THE LINE'S OPENING, and two earlier drafts of it
# were wrong in the same direction, which is why the anchor is spelled out:
#   - sweeping the whole Geometric Shapes block (U+25A0-U+25FF) failed on
#     arrival, because the pipeline diagram in SKILL.md already carries `►`
#     (U+25BA), on a line with no prefix;
#   - sweeping whole LINES for the four declared characters then failed on the
#     contract's own prose, which names all four in order to declare them.
# An emitted event line STARTS with its glyph. A mentioned glyph does not. So the
# rule lives at the line's opening, and this file says so rather than leaving a
# future reader to rediscover it by breaking it a third time.
#
# Groups:
#   0. self-checks — the extractions below are live, not matching empty
#   1. the declaration: one block, four components, one glyph each
#   2. the characters: geometric, single codepoint, no variation selector
#   3. the negative: no line OPENS with a declared glyph and lacks the prefix
#   4. the positive: each component has a canonical `<glyph> priest ·` line
#   5. what must not have moved: the prefix rule and the floor are still there
#
# Depends on `git` only — deliberately. A sibling test in this repo hard-depended
# on a third interpreter and failed on a clone without it, for a reason that had
# nothing to do with the code under review.
#
# Usage: bash tests/icons.test.sh

set -uo pipefail

# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
SKILL="$REPO/skills/priest/SKILL.md"

command -v git >/dev/null 2>&1 || { echo "SKIP: git not installed"; exit 77; }
[ -f "$SKILL" ] || { echo "FAIL: $SKILL is missing"; exit 1; }

pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }
check(){ if [ "$2" = "$3" ]; then ok "$1 ($3)"; else bad "$1 — want '$3', got '$2'"; fi; }

# The four, and their codepoints, named here so a change to the set is a change
# to this line rather than a silent drift in a regex.
GLYPHS='◇ ○ △ □ ▶'
COMPONENTS='priest priest-lurker priest-ripper priest-gleaner priest-crusher'

# --- 0. self-checks ----------------------------------------------------------
# A sweep whose extraction has stopped matching compares empty against empty and
# reports agreement it never checked. This run has produced FIVE such defects,
# one of them minutes before this file was written: a probe testing
# `line[:1] in GLYPHS` matched every BLANK line, because an empty string is a
# substring of everything, and reported 388 violations that did not exist.
check "self-check: the skill document is non-trivial" \
  "$([ "$(wc -l < "$SKILL" | tr -d ' ')" -gt 500 ] && echo yes)" "yes"
check "self-check: the glyph list is non-empty" \
  "$([ -n "$GLYPHS" ] && echo yes)" "yes"
# The empty-string trap, asserted rather than remembered: a zero-length needle
# must not be treated as present.
probe_empty=0
printf '%s\n' "" | grep -q '^[◇○△□▶]' && probe_empty=1
check "self-check: a blank line does not match the glyph anchor" "$probe_empty" "0"
[ "$fail" -eq 0 ] || { printf '\n%d passed, %d failed\n' "$pass" "$fail"; exit 1; }

# --- 1. the declaration ------------------------------------------------------
# One block, and it is a table so the binding is positional rather than prose.
# A LIST, not a table, and the test has to know which: a table row inside the
# transcript-contract section is counted by tests/transcript.test.sh against its
# own event vocabulary, so declaring components in a table there read as five
# extra events and broke a check that was right.
DECL_ROWS="$(grep -cE '^- `[◇○△□▶]` \*\*(priest|priest-lurker|priest-ripper|priest-gleaner|priest-crusher)\*\*' "$SKILL")"
check "each of the five components has a declaration row" "$DECL_ROWS" "5"
for c in $COMPONENTS; do
  n="$(grep -cE "^- \`[◇○△□▶]\` \*\*$c\*\*" "$SKILL")"
  check "$c is declared exactly once" "$n" "1"
done
# No component may carry two glyphs, and no glyph may be shared between two
# components — both directions, because either one makes the mark ambiguous.
# THE COMPLEMENT, and it is the half the first version missed. Every check above
# is anchored to the literal component names, so all of them can be present and
# correct while one MORE line declares something else entirely — Gate B planted
# `- `◆` **priest-gleaner**` and the suite still reported 24/0, because `◆` is not in
# $GLYPHS and `priest-gleaner` is not in the name alternation, so nothing looked at it.
# Counted on the declaration SHAPE, name-agnostic and glyph-agnostic.
#
# IT IS FIVE NOW, AND THE FIFTH IS THE ONE GATE B PLANTED. That is not the
# ratchet being loosened to admit the mutation it caught: priest-gleaner emits
# event lines like the other four and had no glyph, so its line had no shape a
# reader could find it by, and the hole existed because the set was written down
# in exactly one place — this list. It is now `priest_glyph` in lib/priest-lib.sh,
# and the check below binds the list to that function BY CONTENT rather than by
# count, which is the check that would have caught `◆ priest-gleaner` on its own.
DECL_ANY="$(grep -cE '^- `[^`]+` \*\*[A-Za-z][A-Za-z-]*\*\*' "$SKILL")"
check "the declaration block declares FIVE components and no sixth" "$DECL_ANY" "5"

# The doc list is a READING of the glyph table, so every row must carry the glyph
# the function actually returns. A row whose glyph drifts from lib/ — or a row for
# a component the function does not know, which is what a planted line is — fails
# here without anyone updating a number.
# shellcheck source=../lib/priest-lib.sh
. "$REPO/lib/priest-lib.sh"
while IFS= read -r row; do
  rc="${row##*\*\*}"; rc="${row#*\*\*}"; rc="${rc%%\*\**}"
  rg="${row#*\`}"; rg="${rg%%\`*}"
  want="$(priest_glyph "$rc")"
  check "doc row for $rc carries the glyph lib/priest-lib.sh returns" "$rg" "$want"
done < <(grep -E '^- `[^`]+` \*\*[A-Za-z][A-Za-z-]*\*\*' "$SKILL")

UNIQ_GLYPHS="$(grep -oE '^- `[◇○△□▶]` \*\*(priest|priest-lurker|priest-ripper|priest-gleaner|priest-crusher)\*\*' "$SKILL" \
  | grep -oE '[◇○△□▶]' | sort -u | wc -l | tr -d ' ')"
check "the five declaration lines use five DISTINCT glyphs" "$UNIQ_GLYPHS" "5"
# AND the declaration must not be a table inside this section, because that is
# what broke tests/transcript.test.sh's event count. Asserted, not remembered.
check "the declaration adds no table row to the transcript contract" \
  "$(awk '/^## The transcript contract/{f=1} /^## Phase 0 — Pre-flight/{f=0} f' "$SKILL" \
     | grep -cE '^\| (priest|priest-lurker|priest-ripper|priest-gleaner|priest-crusher) \|' || true)" "0"

# --- 2. the characters -------------------------------------------------------
# Geometric Shapes, single codepoint, no variation selector. Asserted on the
# codepoint rather than on a vague "not emoji": block membership does not
# separate emoji from non-emoji — Emoji_Presentation and variation selectors do
# — so the crisp form is the range plus the absence of U+FE0F.
for g in $GLYPHS; do
  cp="$(printf '%s' "$g" | od -An -tx1 | tr -d ' \n')"
  # UTF-8 for U+25A0..U+25FF is e296a0..e297bf, and BOTH ends are bounded here.
  # `e296??|e297??` was the first form and it was too wide: e296 also covers
  # U+2580..U+259F, the whole Block Elements block, so UPPER HALF BLOCK U+2580
  # (e29680) — or FULL BLOCK U+2588 (e29688) — would have passed a check whose
  # own message claims Geometric Shapes. An earlier draft of this comment paired
  # one character's NAME with another's NUMBER, which is worth fixing rather than
  # leaving: a boundary example a reader hand-checks has to be one character. It
  # happened to be harmless only because the four chosen glyphs are genuinely in
  # range. The third byte is what bounds it: a0-bf after e296, 80-bf after e297.
  # Anything astral is four bytes starting f0 and matches neither.
  case "$cp" in
    e296[ab]?|e297[89ab]?) ok "$g is a single codepoint in Geometric Shapes (U+25A0-U+25FF)" ;;
    *) bad "$g is not a single Geometric-Shapes codepoint (utf-8: $cp)" ;;
  esac
done
# The variation selector would make a glyph render as emoji on some terminals and
# occupy two columns. None may carry one.
VS16="$(grep -c $'️' "$SKILL" || true)"
check "no variation selector U+FE0F anywhere in the document" "$VS16" "0"

# --- 3. THE NEGATIVE, and it is the assertion that matters -------------------
# No line OPENS with a declared glyph unless the prefix is on that line. Anchored
# at the opening, per the header: an emitted line starts with its glyph, a
# mentioned one does not. `►` (U+25BA) in the pipeline diagram is deliberately
# NOT in the set and so is not swept.
# THE ANCHOR ADMITS MARKDOWN MARKERS, and this is the THIRD correction to it —
# which is why the shape is spelled out rather than left to the next reader. The
# first draft swept the whole Geometric Shapes block and failed on the pipeline
# diagram's `►`. The second swept whole lines and failed on the prose that
# declares the glyphs. The third anchored at `^[[:space:]]*` and still missed a
# glyph opening a line AFTER a list marker, a blockquote marker or a table pipe,
# because the character before it is `-`, `>` or `|` and none of those is
# whitespace. Gate B planted all three and the check stayed 0. So the anchor now
# skips any run of markdown openers and the whitespace around them.
NAKED="$(grep -nE '^[[:space:]]*([-*>|][[:space:]]*)*[◇○△□▶]' "$SKILL" | grep -vc 'priest ·' || true)"
check "no line opens with a declared glyph and lacks the prefix" "$NAKED" "0"
# And the discriminator: the sweep must be capable of firing. Proven against a
# synthetic line rather than asserted, so a regex that matched nothing could not
# pass this file quietly.
# THREE planted shapes, and the fourth is deliberately excluded rather than
# forgotten. A bare opening and the two markdown-wrapped openings the previous
# anchor missed all fire. Gate B also suggested a table cell — `| x | ◇ … |` —
# and that one is NOT a violation of this rule and must not be planted as if it
# were: the glyph there does not OPEN the line, it sits mid-row behind other
# content, and the invariant is about a line that begins with a glyph because
# that is what an emitted transcript line looks like. Expecting 4 here would have
# meant widening the anchor until it matched a glyph anywhere on a line, which is
# exactly the second draft that failed on this document's own prose. Measured: 3
# of the 4 fire, and the one that does not is the one that should not.
TMPF="$(mktemp)"
{ printf '◇ an emitted line with no prefix\n'
  printf -- '- ◇ after a list marker\n'
  printf '> ◇ after a blockquote marker\n'
} > "$TMPF"
FIRES="$(grep -nE '^[[:space:]]*([-*>|][[:space:]]*)*[◇○△□▶]' "$TMPF" | grep -vc 'priest ·' || true)"
check "self-check: the negative sweep fires on every planted line-opening shape" "$FIRES" "3"
rm -f "$TMPF"

# --- 4. the positive: the declaration SHOWS the shape ------------------------
# WHAT THIS CHECKS, AND WHAT IT DOES NOT, stated because the first version of
# this group claimed more than it did. It asserts that the declaration block
# renders the canonical shape for each component — a rule whose rendering a
# reader has to reconstruct is a rule everyone renders differently. It does NOT
# check any real emission site: the only lines in the document matching
# `<glyph> priest ·` are the four in the declaration itself, so this is a
# self-consistency check on that block and it can only fail if someone deletes
# the examples from the paragraph that declares them.
#
# THE ENFORCEMENT IS GROUP 3, not this. The negative sweep is a real per-line
# check over the whole document and is what actually holds "accompanies, never
# replaces". A review round found this group's first wording implied it covered
# every event named in EVENT_SITES; it never did, and claiming coverage a check
# does not have is the defect this run has produced six times.
for g in $GLYPHS; do
  n="$(grep -cF "$g priest ·" "$SKILL" || true)"
  if [ "${n:-0}" -ge 1 ]; then ok "$g's declaration renders the canonical '<glyph> priest ·' shape"
  else bad "$g is declared but its canonical shape is not shown"; fi
done

# --- 5. what must not have moved ---------------------------------------------
# The glyph accompanies the prefix; it does not get to replace the two rules the
# transcript contract already rested on.
grep -q 'Every event line is prefixed `priest ·`' "$SKILL" \
  && ok "the prefix rule itself is intact" \
  || bad "the prefix rule was rewritten, not extended"
grep -q 'no verbosity level may suppress' "$SKILL" \
  && ok "the floor is intact" \
  || bad "the floor was disturbed"
grep -q 'ACCOMPANIES it and' "$SKILL" \
  && ok "the contract states the glyph accompanies rather than replaces the prefix" \
  || bad "the accompany-not-replace rule is not stated"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
