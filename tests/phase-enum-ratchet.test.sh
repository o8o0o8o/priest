#!/usr/bin/env bash
# phase-enum-ratchet — bind every declaration of the run-phase vocabulary to one
# authority, so a phase cannot be added in one place and missed in the others.
#
# WHY THIS EXISTS. `state.phase` was declared in five places that had to agree by
# hand, and at the moment this suite was written they DID NOT: the enum at
# plugins/crusher/skills/crusher/ARCHITECTURE.md:162 was missing `external` and
# `release`, silently, for as long as anyone can tell. Nothing caught it because
# nothing compared them. That single stale line is the whole argument.
#
# THE AUTHORITY IS DERIVED, NOT DECLARED. lib/progress.jq already held a
# machine-readable ladder (_LADDER_CORE + _TAIL), so `_VOCABULARY` is defined AS
# that ladder plus `done` rather than as a second list beside it. A second list
# would be one more thing to keep in sync — the defect, restated as its own fix.
# The consequence is the useful one: a phase that exists is necessarily a phase
# `progress_ladder` can report, because there is nowhere else to add it.
#
# WHAT IT ASSERTS, in both directions. A phase in the authority and missing from a
# declaration fails; a phase in a declaration and absent from the authority fails.
# One direction alone is not a ratchet — the first is satisfied by never adding a
# phase, the second by a stale entry nobody pruned.
#
# SELF-CHECK FIRST. Three of the four declarations are regexes over English prose.
# Every extraction is asserted non-empty and >= 6 values BEFORE it is compared,
# following tests/flow-drift.test.sh: a drift test whose extraction has stopped
# matching compares empty against empty and reports agreement it never checked.
# For this suite that failure is likelier than the drift it hunts, because a
# reworded sentence is a routine edit and a new phase is not.
#
# WHAT IT DOES NOT COVER, AND WHY. Roughly 70 phase-value literals exist across
# lib/, bin/ and plugins/crusher/hooks/. Most are terminal `== "done"` tests, and
# `done` is the one value guaranteed permanent — a new phase needs no edit there,
# so binding them would add noise and no guarantee. This covers the literals a new
# phase WOULD force an edit to: the four in lib/classify.jq that decide a route,
# and RC_SEED_PHASE, which decides what the run clock seeds.
#
# Sibling vocabularies are deliberately NOT matched: history phases
# (`self-verify-ac`, `define-requirements`), dispatch phases (`abandoned`),
# reconcile stop labels, AC gate labels, and the ledger's own set. Each extraction
# is anchored to its construct, never to a bare phase-name regex.
#
# Usage: bash tests/phase-enum-ratchet.test.sh

set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
cd "$ROOT" || exit 1

pass=0; fail=0; decls_checked=0
ok()  { pass=$((pass+1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL %s\n' "$1"; }

SKILL="plugins/crusher/skills/crusher/SKILL.md"
ARCH="plugins/crusher/skills/crusher/ARCHITECTURE.md"
CONTRACT="docs/CONTRACT.md"
CLASSIFY="lib/classify.jq"
RUNCLOCK="plugins/crusher/hooks/lib/run-clock.sh"

norm() { tr ' ' '\n' | sed '/^$/d' | sort -u | tr '\n' ' ' | sed 's/ $//'; }

printf '\nphase-enum-ratchet\n'

# --- the authority --------------------------------------------------------
AUTH="$(jq -rn -L lib 'include "progress"; _VOCABULARY | join(" ")' 2>/dev/null | norm)"
if [ -z "$AUTH" ]; then
  bad "authority: _VOCABULARY could not be read from lib/progress.jq"
  printf '\n%d passed, %d failed\n' "$pass" "$fail"; exit 1
fi
ok "authority: _VOCABULARY reads ($(printf '%s' "$AUTH" | wc -w | tr -d ' ') values)"

# --- AC4: the derivation, asserted semantically ---------------------------
# Source-text equality on the def would break on a reformat. These assert the
# VALUES, which survives any reformat and still catches an extra literal such as
# `+ ["done", "archived"]`.
if jq -en -L lib 'include "progress";
      ((_VOCABULARY - ["done"]) == (_LADDER_CORE + _TAIL))
      and ((_VOCABULARY|length) == ((_LADDER_CORE|length) + (_TAIL|length) + 1))' >/dev/null 2>&1
then ok "derivation: _VOCABULARY is exactly _LADDER_CORE + _TAIL + [\"done\"]"
else bad "derivation: _VOCABULARY is not the ladder plus exactly \"done\""
fi

# --- AC1: one enumeration under lib/, and it is the sanctioned one ---------
# A def whose RHS lists 6+ phase values is an enumeration. Exactly one may exist;
# a second would be the drift this suite prevents, one level down.
#
# The def is joined to ONE logical line before counting, from `def NAME:` to its
# terminating `;`. An earlier draft grepped `^def ` and counted only that first
# line, so a 12-value list spread over five lines -- the natural jq formatting for
# a list that long -- read as zero and passed green. Gate A demonstrated it.
#
# The anchor accepts every jq def form, not just `^def NAME:` -- a parameterized
# def (`def f($x):`), a space before the colon, and an indented (nested) def are
# all valid jq and all evaded an earlier anchor. 16 of the 101 defs under lib/ were
# already unreachable to it, and a parameterized def is the MOST natural form for
# the helper R1 forbids: `def is_phase($p): [ ...12 values... ] | index($p)`.
#
# A def is CLOSED at its own terminating `;`, and comment lines are skipped
# outright. Without both, a comment block following a single-line def was absorbed
# into that def's body -- so an explanatory sentence that merely NAMED the phases
# (which the comment in lib/progress.jq does) failed the check. A ratchet that
# cries wolf on a routine edit gets deleted, which is the failure this suite can
# least afford.
#
# The phase names below come from $AUTH, never from a literal list. An earlier
# draft hardcoded all twelve here, which put a thirteenth unbound copy of the
# vocabulary inside the suite whose entire thesis is that there is one.
AUTH_RE="$(printf '%s' "$AUTH" | tr ' ' '|')"
enums=""
while IFS= read -r rec; do
  [ -z "$rec" ] && continue
  loc="${rec%%$'\t'*}"; body="${rec#*$'\t'}"
  # Tokens, NOT individually-quoted values. Requiring each name to carry its own
  # quotes missed the pipe-joined form entirely --
  #   def is_phase($p): ("define|execute|...|done" | split("|")) | index($p);
  # -- which passed green while being a second full enumeration. That form is not
  # exotic: it is this repo|s own spelling of the list in the two schema
  # declarations, so a lib/ helper mirroring them is the natural way to write it.
  # Every character that cannot appear in a phase name becomes a separator, so the
  # array form and every delimited-string form count alike.
  n=$(printf '%s' "$body" | tr 'A-Z' 'a-z' | tr -c 'a-z-' '\n' | grep -xE "$AUTH_RE" | sort -u | wc -l | tr -d ' ')
  [ "$n" -ge 6 ] && enums="$enums$loc"$'\n'
done < <(
  awk '
    function flush() { if (buf != "") { print loc "\t" buf ; buf = "" } }
    /^[[:space:]]*#/                { next }
    { sub(/[[:space:]]+#.*$/, "") }
    /^[[:space:]]*def[[:space:]]+[A-Za-z0-9_]+/ {
                                      flush() ; loc = FILENAME ":" FNR " " $2 ; sub(/:$/, "", loc) ; buf = $0
                                      if (buf ~ /;[[:space:]]*$/) flush() ; next }
    buf != ""                       { buf = buf " " $0 ; if ($0 ~ /;[[:space:]]*$/) flush() }
    END                             { flush() }
  ' $(find lib -name '*.jq' | sort))
enum_count=$(printf '%s' "$enums" | sed '/^$/d' | wc -l | tr -d ' ')
enum_def=$(printf '%s' "$enums" | sed '/^$/d' | head -1)
# _VOCABULARY itself spells no phase literal -- that is the design. The def that
# DOES enumerate is _LADDER_CORE, which _VOCABULARY derives from, so the property
# asserted is "_LADDER_CORE is the only list of phase names under lib/".
if [ "$enum_count" -eq 1 ] && printf '%s' "$enum_def" | grep -q '^lib/progress.jq:.*_LADDER_CORE'; then
  ok "sole enumeration under lib/ is _LADDER_CORE ($enum_def)"
else
  bad "expected exactly 1 enumerating def under lib/ (_LADDER_CORE), found $enum_count: $(printf '%s' "$enums" | tr '\n' ' ')"
fi

# --- the four declarations ------------------------------------------------
# EVERY extraction is bounded at BOTH ends, and the bound is a LITERAL the docs
# carry rather than punctuation this file infers.
#
# The two free-prose declarations are delimited EXPLICITLY. Three Gate B passes
# each found the same defect and each of my three fixes was another punctuation
# heuristic -- `cut -f3-`, then a cut at ". ", then a cut at "`. ". Prose has no
# punctuation that reliably ends a declaration: a comma or an em-dash join
# resurrected the blocker verbatim, and a two-sentence rewrite put the boundary
# mid-declaration. A literal cannot bound free prose, so the docs carry the bound
# instead. The markers are HTML comments -- invisible when rendered, and an author
# may reword freely inside them.
#
# The two JSON schema declarations need no marker: their region is the quoted enum
# itself, and a second enum on the line is refused rather than guessed at.
# TWO RULES THE MARKERS IMPOSE ON A DOC AUTHOR, enforced here and stated in the
# pointer paragraph beside each declaration, because a constraint whose only
# statement is a red suite is one every author learns the expensive way:
#   1. exactly ONE pair per file -- so the convention cannot be DOCUMENTED inside
#      a file that uses it. That refusal is deliberate: a second pair is exactly
#      the input that silently corrupted the region before it was added.
#   2. only declaration tokens between them -- a backticked aside inside the
#      region reads as a phase not in the vocabulary.
MARK_B='<!-- phase-vocabulary:begin -->'
MARK_E='<!-- phase-vocabulary:end -->'

# raw_* return the region their declaration lives in: the marked span for the two
# prose declarations, the quoted enum for the two schema ones.
# File-wide, not -m1: a duplicate enum on ANOTHER line shadowed the declaration
# entirely and the suite reported ok while the protected line had lost a phase.
# The pattern requires at least one "|" so single-value examples elsewhere in the
# file (history rows carry "phase": "self-verify") are not counted as rivals.
raw_skill_schema() { grep -oE '"phase": "[a-z-]+(\|[a-z-]+)+"' "$SKILL"; }
raw_arch_schema()  { grep -oE '"phase": "[a-z-]+(\|[a-z-]+)+"' "$ARCH";  }
# grep -o with `.*` is leftmost-LONGEST, so a third occurrence of either marker
# anywhere later in the file silently extended the region to the LAST end-marker,
# swallowing unrelated document text -- which resurrected both halves of the very
# defect the markers replaced. awk takes the FIRST end-marker after the FIRST
# begin-marker, and a file carrying more than one pair is refused rather than
# merged, the same rule the schema path already applies to a second enum.
between_markers() {  # file -> exactly the delimited region, or nothing
  awk -v b="$MARK_B" -v e="$MARK_E" '
    { line = line " " $0 }
    END {
      nb = 0; n_end = 0
      t = line; while ((i = index(t, b)) > 0) { nb++ ; t = substr(t, i + length(b)) }
      t = line; while ((i = index(t, e)) > 0) { n_end++ ; t = substr(t, i + length(e)) }
      if (nb != 1 || n_end != 1) { print "AMBIGUOUS " nb " " n_end ; exit }
      i = index(line, b) ; if (i == 0) exit
      rest = substr(line, i + length(b))
      j = index(rest, e) ; if (j == 0) exit
      print substr(rest, 1, j - 1)
    }' "$1"
}
raw_skill_prose()  { between_markers "$SKILL"; }
raw_contract_row() { between_markers "$CONTRACT"; }

# A schema declaration is ONE quoted enum. Two matches on the line means a second
# "phase": "..." was added beside it and which one is the declaration is no longer
# decidable -- fail rather than pick.
schema_tokens() { sed 's/.*: "//;s/"$//' | tr '|' ' '; }
prose_tokens()  { grep -oE '`"[a-z-]+"`' | tr -d '`"'; }
row_tokens()    { grep -oE '`[a-z-]+`'   | tr -d '`'; }

check_decl() {
  local label="$1" rawfn="$2" tokfn="$3" bounded="$4"
  decls_checked=$((decls_checked + 1))
  local full region got n

  full="$($rawfn)"
  # The refusal comes back on the same channel as the region, so it is only
  # believed when both operands are actually numeric -- unquoted expansion of
  # attacker-shaped text here globbed against the repo root and reported
  # "CHANGELOG.md begin-marker(s)", and a bare sentinel aborted the run under
  # set -u, silently skipping four later assertions.
  case "$full" in
    "AMBIGUOUS "*)
      local nb="${full#AMBIGUOUS }"; local ne="${nb#* }"; nb="${nb%% *}"
      case "$nb$ne" in
        ''|*[!0-9]*) bad "$label: marker-count probe returned unparseable output — treat as undecidable" ;;
        *)           bad "$label: $nb begin-marker(s) and $ne end-marker(s) in the file — exactly one pair must delimit the declaration; the convention cannot be documented in a file that uses it" ;;
      esac
      return ;;
  esac
  if [ -z "$full" ]; then
    if [ "$bounded" = "marked" ]; then
      bad "$label: extraction matched nothing — the $MARK_B / $MARK_E pair has stopped matching, NOT agreement"
    else
      bad "$label: extraction matched nothing — the \"phase\" enum anchor has stopped matching, NOT agreement"
    fi
    return
  fi

  if [ "$bounded" = "marked" ]; then
    # The delimiters ARE the boundary; there is no remainder to adjudicate.
    region="$full"
  else
    # schema: the region IS the single quoted enum, counted across the WHOLE file, so nothing else on the line
    # can reach the comparison -- a second enum is refused above rather than picked.
    local hits; hits=$(printf '%s\n' "$full" | grep -c .)
    if [ "$hits" -gt 1 ]; then
      bad "$label: $hits multi-value \"phase\" enums in the file — which is the declaration is not decidable; exactly one must exist"
      return
    fi
    region="$full"
  fi

  got="$(printf '%s' "$region" | $tokfn | norm)"
  n=$(printf '%s' "$got" | wc -w | tr -d ' ')
  if [ "$n" -lt 6 ]; then
    if [ "$bounded" = "marked" ]; then
      bad "$label: only $n values between the markers — if the declaration was reworded across a wider span, move $MARK_E to its new end"
    else
      bad "$label: region yielded $n values — the extraction has stopped matching, NOT agreement"
    fi
    return
  fi

  if [ "$got" = "$AUTH" ]; then
    ok "$label: matches the authority ($n values, region bounded)"
  else
    local missing extra
    missing="$(comm -23 <(printf '%s' "$AUTH" | tr ' ' '\n') <(printf '%s' "$got" | tr ' ' '\n') | tr '\n' ' ')"
    extra="$(comm -13 <(printf '%s' "$AUTH" | tr ' ' '\n') <(printf '%s' "$got" | tr ' ' '\n') | tr '\n' ' ')"
    local hint=""
    [ "$bounded" = "marked" ] && [ -n "$missing" ] && hint=" (if those values are still in the doc, they are OUTSIDE $MARK_E — move it)"
    bad "$label: drifted from the authority${missing:+ — MISSING: $missing}${extra:+ — NOT IN VOCABULARY: $extra}$hint"
  fi
}

check_decl "$SKILL (schema)" raw_skill_schema schema_tokens enum
check_decl "$SKILL (prose)"  raw_skill_prose  prose_tokens  marked
check_decl "$CONTRACT (row)" raw_contract_row row_tokens    marked
check_decl "$ARCH (schema)"  raw_arch_schema  schema_tokens enum

# --- AC5: the literals a new phase would force an edit to -----------------
lits=""
while IFS= read -r v; do lits="$lits$v"$'\n'; done < <(
  grep -oE '\$phase == "[a-z-]+"' "$CLASSIFY" | sed 's/.*"\([a-z-]*\)"/\1/')
seed="$(grep -m1 -oE 'RC_SEED_PHASE="[a-z-]+"' "$RUNCLOCK" | sed 's/.*"\([a-z-]*\)"/\1/')"
[ -n "$seed" ] && lits="$lits$seed"$'\n'
lit_n=$(printf '%s' "$lits" | sed '/^$/d' | wc -l | tr -d ' ')
if [ "$lit_n" -lt 5 ]; then
  bad "routing literals: found only $lit_n — an extraction has stopped matching"
else
  bad_lit=""
  while IFS= read -r v; do
    [ -z "$v" ] && continue
    printf '%s\n' $AUTH | grep -qx "$v" || bad_lit="$bad_lit $v"
  done < <(printf '%s' "$lits")
  if [ -z "$bad_lit" ]; then ok "routing literals: all $lit_n are in the vocabulary"
  else bad "routing literals NOT in the vocabulary:$bad_lit"; fi
fi

# --- the authority pointers name this file; check they still resolve --------
# Three docs carry a sentence pointing at this test by name. Renaming or deleting
# it would strand all three with nothing failing -- a stale pointer to a check
# that no longer exists is worse than no pointer.
self_name="$(basename "${BASH_SOURCE[0]}")"
ptr_miss=""
for f in "$SKILL" "$ARCH" "$CONTRACT"; do
  grep -q "$self_name" "$f" || ptr_miss="$ptr_miss $f"
done
if [ -z "$ptr_miss" ]; then ok "authority pointers in all 3 docs still name $self_name"
else bad "docs whose authority pointer no longer names $self_name:$ptr_miss"; fi

# --- the count is reported, never asserted --------------------------------
# Following tests/plugin-knowledge.test.sh: the number is printed so a change is
# visible in a diff; nothing fails on its value. Asserting "twelve phases" would
# make a thirteenth phase fail a check unrelated to whether it was tracked.
printf '  note %s phases in the vocabulary; %s declarations bound; %s routing literals covered.\n' \
       "$(printf '%s' "$AUTH" | wc -w | tr -d ' ')" "$decls_checked" "$lit_n"
printf '       ~70 phase literals exist repo-wide; the uncovered ones are terminal\n'
printf '       `== "done"` tests, which a new phase does not force an edit to.\n'

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
