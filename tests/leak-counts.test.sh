#!/usr/bin/env bash
# leak-counts.test.sh — the three plugin-knowledge counts, pinned to their own
# published commands, in every doc that repeats one.
#
# WHY THIS SUITE EXISTS. `tests/plugin-knowledge.test.sh` (deleted) used to declare every file
# in `bin/` and `lib/` that spelled a plugin literal and fail in both directions. It
# was deleted with the doc-consistency suites, and the docs adopted a weaker
# convention in its place: publish each figure beside the one-line command that
# re-counts it, so the next reader re-counts instead of trusting. `CLAUDE.md` states
# the consequence plainly — *"None of the three is checked, so each is only as good
# as the last person to count."*
#
# It went exactly as that sentence predicts. Measured on 2026-09-12: of the eleven
# published copies of these three figures, **six were wrong** — `CONTRACT.md` said
# seventeen where its own command returned sixteen (and carried two derived figures
# down with it), `CLAUDE.md`'s two cross-references were each a revision behind the
# doc they cite, and `VISION.md` still said fifteen for a set `README.md` had already
# recorded moving down to fourteen. No number was wrong at the moment it was
# written; each rotted when the code moved under it.
#
# WHAT THIS PINS, AND WHAT IT DELIBERATELY DOES NOT. It pins the PUBLISHED NUMBER to
# the PUBLISHED COMMAND — nothing more. It does not declare a file list, so it never
# has to be edited when a legitimate new command names the plugin; it fails only when
# a doc and the tree disagree. That is the narrow claim the old ratchet's deletion
# left uncovered, and the only one worth making by test: WHICH files leak is a design
# question for review, but WHETHER a published figure is true is arithmetic.
#
# THE THREE DENOMINATORS ARE DIFFERENT AND THE DOCS SAY SO. A decrement must name
# which set moved, so each is counted here by its own command, quoted from the doc
# that owns it:
#   by-name over bin/            — README.md owns it
#   the layout anywhere in bin/  — README.md owns it (CLAUDE.md, ROADMAP.md, VISION.md repeat it)
#   the layout on a running line — README.md owns it
#   the widest, across bin/ + lib/ + the plugin's hooks — CONTRACT.md owns it
# Every other mention is a REPEAT, and repeats are checked against the owner's
# command rather than against the owner's prose, so a stale owner cannot certify a
# stale copy.
#
# Usage: bash tests/leak-counts.test.sh

set -uo pipefail
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
cd "$REPO" || exit 2

pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

# The docs spell these in English, which is a deliberate house style and not
# something to "fix" — so the test speaks English too rather than asking the prose
# to change for the tooling's convenience.
word() {
  case "$1" in
    zero) echo 0;;
    one) echo 1;;    two) echo 2;;      three) echo 3;;    four) echo 4;;
    five) echo 5;;   six) echo 6;;      seven) echo 7;;    eight) echo 8;;
    nine) echo 9;;   ten) echo 10;;     eleven) echo 11;;  twelve) echo 12;;
    thirteen) echo 13;; fourteen) echo 14;; fifteen) echo 15;; sixteen) echo 16;;
    seventeen) echo 17;; eighteen) echo 18;; nineteen) echo 19;; twenty) echo 20;;
    # A figure already written as digits passes through. The coupling figures below
    # are in the sixties, where the English house style stops being a house style and
    # starts being an obstacle, and extending the table to "sixty-eight" would make
    # the next figure the one nobody added.
    ''|*[!0-9]*) echo "?";;
    *) echo "$1";;
  esac
}
# Case-insensitive, because a figure that opens a sentence is capitalised.
lword() { word "$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')"; }

# --- the four live counts, each command copied from the doc that publishes it ---
# `grep -c`, never `grep -q`, and the difference is not style. `grep -q` exits on its
# first match; the upstream `grep -v` then dies of SIGPIPE, and under `set -o pipefail`
# the pipeline reports failure, so the `&&` does not fire and a MATCHING file is not
# counted. It is a race, so it under-counts by a varying amount — the same command
# returned 14, 13 and 12 on three consecutive runs here. `grep -c` reads its input to
# the end, so there is no early exit to race. The docs' published commands were
# rewritten to this form for the same reason: a figure published beside a command
# that answers differently each time is worse than a figure that is merely stale.
hits() { local f="$1"; shift; [ "$(grep -v '^[[:space:]]*#' "$f" | grep -cE "$1")" -gt 0 ]; }
live_byname()  { local n=0 f; for f in bin/*; do hits "$f" 'priest-crusher' && n=$((n+1)); done; echo "$n"; }
live_layout()  { grep -rl -e '\.priest/priest-crusher' -e '\.crusher' bin/ | wc -l | tr -d ' '; }
live_running() { local n=0 f; for f in bin/*; do hits "$f" '\.priest/priest-crusher|\.crusher' && n=$((n+1)); done; echo "$n"; }
live_widest()  { local n=0 f; for f in $(find bin lib plugins/priest-crusher/hooks -type f); do hits "$f" '\.priest/priest-crusher' && n=$((n+1)); done; echo "$n"; }

# The other direction — the plugin naming core. These three are the same expressions
# `docs/CONTRACT.md` publishes as a one-liner, split across functions here for the same
# reason the four above are: the doc publishes a command a human can paste, and the
# suite re-runs it. The alternation is built from `ls bin` so the denominator is the
# live command set, never a constant.
CMDS="($(ls bin|awk '{print length,$0}'|sort -rn|cut -d' ' -f2-|paste -sd'|' -))"
SWEEP="(^|[^-A-Za-z0-9])$CMDS([^-A-Za-z0-9]|$)"
live_textual()    { grep -rhoE "$SWEEP" plugins/ | wc -l | tr -d ' '; }
live_executable() { find plugins -name '*.sh' -exec grep -hvE '^[[:space:]]*#' {} + | grep -coE "$SWEEP"; }
live_runtime()    { grep -rhoE "\`$CMDS [^\`]+\`" plugins/priest-crusher/skills | wc -l | tr -d ' '; }

BYNAME="$(live_byname)"; LAYOUT="$(live_layout)"; RUNNING="$(live_running)"; WIDEST="$(live_widest)"
TEXTUAL="$(live_textual)"; EXECUTABLE="$(live_executable)"; RUNTIME="$(live_runtime)"
printf 'live: by-name=%s layout=%s running=%s widest=%s | textual=%s executable=%s runtime=%s\n\n' \
  "$BYNAME" "$LAYOUT" "$RUNNING" "$WIDEST" "$TEXTUAL" "$EXECUTABLE" "$RUNTIME"

# A command that returns nothing would make every assertion below pass vacuously.
for n in "$BYNAME" "$LAYOUT" "$WIDEST" "$TEXTUAL" "$EXECUTABLE" "$RUNTIME"; do
  case "$n" in ''|*[!0-9]*|0) echo "FAIL a live count returned '$n' — refusing to certify docs against it"; exit 2;; esac
done
# RUNNING IS ALLOWED TO BE ZERO, because zero is what V3a drives it to — and a zero
# is then only believed if the counter demonstrably still counts. So it is probed
# with a planted running line before its reading is trusted: a pattern that stopped
# matching would read zero on the real tree and on the probe alike, and the probe
# is what tells "nothing left" apart from "nothing measured".
case "$RUNNING" in ''|*[!0-9]*) echo "FAIL the running count returned '$RUNNING' — refusing to certify docs against it"; exit 2;; esac
_probe="$(mktemp)"; printf 'x=".priest/priest-crusher/b"\n# .crusher in a comment\n' > "$_probe"
if hits "$_probe" '\.priest/priest-crusher|\.crusher'; then printf 'ok   %s\n' "the running counter still counts a planted running line (a probe, not a published copy — uncounted)"
else echo "FAIL the running counter missed a planted running line — its zero means nothing"; rm -f "$_probe"; exit 2; fi
printf '# .priest/priest-crusher in a comment only\n' > "$_probe"
if hits "$_probe" '\.priest/priest-crusher|\.crusher'; then echo "FAIL the running counter counted a comment — its figure is not the running one"; rm -f "$_probe"; exit 2
else printf 'ok   %s\n' "the running counter ignores a comment-only mention (a probe — uncounted)"; fi
rm -f "$_probe"

# extract <file> <ERE with one capture group> — via bash's own regex engine rather
# than sed, because `sed -E "s/$rx/\1/"` needs a delimiter the pattern does not
# contain, and every pattern here matches a path with slashes in it.
ex() {
  local file="$1" rx="$2" line
  while IFS= read -r line; do
    if [[ $line =~ $rx ]]; then printf '%s' "${BASH_REMATCH[1]}"; return 0; fi
  done < "$file"
  return 1
}

check() { # label file regex live
  local label="$1" file="$2" rx="$3" want="$4" got w
  w="$(ex "$file" "$rx")"
  if [ -z "$w" ]; then bad "$label — pattern did not match in $file (the prose moved; repoint this assertion)"; return; fi
  got="$(lword "$w")"
  [ "$got" = "$want" ] && ok "$label = $w ($want)" \
    || bad "$label — $file says '$w' ($got), the command returns $want"
}

# --- README.md: owner of the three bin/-scoped figures -----------------------
check "README by-name"        README.md 'by name in \*\*([a-z]+)\*\* commands'                  "$BYNAME"
check "README layout"         README.md 'the layout at all is \*\*([a-z]+)\*\*'                 "$LAYOUT"
check "README running"        README.md 'only figure that measures the leak, is \*\*([a-z]+)\*\*' "$RUNNING"

# README also states the residue in prose ("The other seven name it in prose"), which
# is layout minus running. A derived figure rots independently of the two it comes
# from, which is how CONTRACT.md ended up with three wrong numbers from one move.
check "README residue"        README.md 'The other ([a-z]+) name it in prose'                   "$((LAYOUT - RUNNING))"

# --- CONTRACT.md: owner of the widest figure, plus two derived from it -------
check "CONTRACT widest"       docs/CONTRACT.md '([A-Za-z]+) files under'                   "$WIDEST"
check "CONTRACT non-resolver" docs/CONTRACT.md 'That leaves \*\*([a-z]+)\*\* that merely'       "$((WIDEST - 3))"
check "CONTRACT code subset"  docs/CONTRACT.md 'name it, ([a-z]+) of them code'                 "$((WIDEST - 3 - 2))"
# CONTRACT's fourth figure is a REPEAT of the layout count, not one it owns — it sat
# outside this suite and said five against a live six, which is the one-file-outside-
# the-net failure the suite exists to catch, found in the file the suite already reads
# three other figures from.
check "CONTRACT row-2 literal" docs/CONTRACT.md '([A-Za-z]+) commands still'                     "$LAYOUT"
# The three coupling figures the same section publishes in prose. They are pinned for
# the reason the section itself argues: a figure nobody re-counts goes stale, and
# publishing three new ones beside a command without pinning them would have
# reproduced, in the same commit, the defect the rest of this change removes.
check "CONTRACT textual"      docs/CONTRACT.md '\*\*([0-9]+)\*\* textual'                         "$TEXTUAL"
check "CONTRACT executable"   docs/CONTRACT.md '\*\*([0-9]+)\*\* executable'                      "$EXECUTABLE"
check "CONTRACT runtime"      docs/CONTRACT.md 'and \*\*([0-9]+)\*\* runtime'                     "$RUNTIME"

# --- the repeats, each checked against the LIVE command ----------------------
# Never against the owning doc's prose: a stale owner must not be able to certify a
# stale copy, which is precisely how CLAUDE.md stayed a revision behind README.
check "CLAUDE state-path"     CLAUDE.md 'a literal in ([a-z]+) `bin/` commands'                 "$LAYOUT"
check "CLAUDE cites README"   CLAUDE.md 'in `README\.md` \(([a-z]+)\)'                          "$BYNAME"
check "CLAUDE cites CONTRACT" CLAUDE.md 'in `CONTRACT\.md` \(([a-z]+)\)'                        "$WIDEST"

check "VISION state-path"     docs/VISION.md 'subset of `bin/`, now ([a-z]+):'                  "$LAYOUT"
check "VISION by-name"        docs/VISION.md 'BY-NAME set over `bin/`, now ([a-z]+) '           "$BYNAME"
check "VISION widest"         docs/VISION.md 'hooks/` — now ([a-z]+): `CONTRACT\.md`'           "$WIDEST"

check "ROADMAP state-path"    docs/ROADMAP.md 'in ([a-z]+) `bin/` commands'                     "$LAYOUT"

# --- the guard that makes the rest non-vacuous -------------------------------
# Every assertion above is "a doc says N and the tree says N". If the extraction
# silently stopped matching, each would report a clean pass having read nothing —
# so the count of assertions is itself pinned. This is the failure the repo has
# already seen once: an `ask=` assertion satisfied by a different clause on the same
# line reported 45 green over an untested contract.
EXPECTED_CHECKS=18
[ "$((pass + fail))" = "$EXPECTED_CHECKS" ] \
  && ok "all $EXPECTED_CHECKS published copies were located and compared" \
  || bad "expected $EXPECTED_CHECKS comparisons, made $((pass + fail)) — an assertion stopped matching"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" = "0" ]
