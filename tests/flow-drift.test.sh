#!/usr/bin/env bash
# flow-drift.test.sh — docs/FLOW.md's two copies of the classifier must equal the
# classifier: the PRECEDENCE LADDER in its logic steps (in file order, duplicates
# included) and the surface → route table. Its surface vocabulary must equal the
# schema's enum.
#
# FLOW.md is a map of a flow that already lives in four places, and the previous
# standalone flow doc was removed from this repo precisely because it copied
# tables nothing held up. This test is the condition under which the copy is
# allowed to exist: a copy with a test on it is a cache, a copy without one is
# drift waiting to happen.
#
# SELF-CHECK FIRST. Every extraction is asserted non-empty before it is compared,
# following tests/void-floor.test.sh and tests/settings-drift.test.sh: a drift
# test whose extraction has stopped matching compares empty against empty and
# reports agreement it never checked.
#
# Usage: bash tests/flow-drift.test.sh

set -uo pipefail

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
DOC="$REPO/docs/FLOW.md"
CLS="$REPO/adapters/crusher/classify.jq"
SCHEMA="$REPO/lib/schema/decisions.schema.json"

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

for f in "$DOC" "$CLS" "$SCHEMA"; do
  [ -f "$f" ] || { bad "missing file: $f"; printf '\n%d passed, %d failed\n' "$pass" "$fail"; exit 1; }
done

# --- extraction 1: the classifier (source of truth for the routes) ---------
# Every out("<surface>"; "<outcome>"; …) call, as one "surface route" line.
grep -oE 'out\("[a-z0-9-]+"; *"[a-z]+"' "$CLS" \
  | sed 's/out("//; s/"; *"/ /; s/"$//' > "$TMP/cls.ladder"      # FILE ORDER, with duplicates
sort -u < "$TMP/cls.ladder" > "$TMP/cls.routes"

# --- extraction 2: FLOW.md's surface → route table ------------------------
# Rows of the "## Surface → route" table only: | `surface` | `route` | why |
sed -n '/^## Surface → route/,/^---$/p' "$DOC" \
  | grep -oE '^\| `[a-z0-9-]+` \| `[a-z]+` \|' \
  | tr -d '|`' | awk '{print $1, $2}' | sort -u > "$TMP/doc.routes"

# --- extraction 2b: FLOW.md's precedence ladder ---------------------------
# The fenced ```precedence block in the logic steps, marked by an HTML comment so
# the block cannot be confused with any other fenced block in the file. Columns:
# <order>  <surface>  <outcome>  <predicate…>
sed -n '/<!-- flow-logic:precedence -->/,/^```$/p' "$DOC" \
  | grep -E '^[0-9]+ +[a-z0-9-]+ +[a-z]+ ' \
  | awk '{print $2, $3}' > "$TMP/doc.ladder"

# --- extraction 3: the shared surface vocabulary --------------------------
jq -r '.properties.surface.enum[]' "$SCHEMA" | sort -u > "$TMP/enum.surfaces"

# --- self-check: nothing empty -------------------------------------------
for e in cls.ladder cls.routes doc.ladder doc.routes enum.surfaces; do
  if [ -s "$TMP/$e" ]; then
    ok "extraction non-empty: $e ($(wc -l < "$TMP/$e" | tr -d ' ') lines)"
  else
    bad "extraction EMPTY: $e — the pattern has stopped matching; fix the test, not the doc"
  fi
done
if [ ! -s "$TMP/cls.ladder" ] || [ ! -s "$TMP/doc.ladder" ] \
   || [ ! -s "$TMP/doc.routes" ] || [ ! -s "$TMP/enum.surfaces" ]; then
  printf '\n%d passed, %d failed\n' "$pass" "$fail"; exit 1
fi

# --- check 0: the ladder equals the classifier's branch order -------------
# IN ORDER, and with duplicates: the precedence IS the logic. `unclassified`
# appears four times on purpose — reordering the ladder changes which surface a
# run matching several branches gets, and that is the property this asserts.
if diff -u "$TMP/cls.ladder" "$TMP/doc.ladder" > "$TMP/ladder.diff"; then
  ok "docs/FLOW.md precedence ladder matches classify.jq branch-for-branch, in order"
else
  bad "precedence ladder has drifted from the classifier:"
  sed 's/^/       /' "$TMP/ladder.diff"
  printf '       (- classifier, + FLOW.md. The classifier wins.)\n'
fi

# --- check 1: the doc's table equals the classifier's routes --------------
if diff -u "$TMP/cls.routes" "$TMP/doc.routes" > "$TMP/routes.diff"; then
  ok "docs/FLOW.md surface → route table matches adapters/crusher/classify.jq"
else
  bad "surface → route table has drifted from the classifier:"
  sed 's/^/       /' "$TMP/routes.diff"
  printf '       (- classifier, + FLOW.md. The classifier wins.)\n'
fi

# --- check 2: every surface the doc names is in the shared vocabulary -----
cat "$TMP/doc.routes" "$TMP/doc.ladder" | awk '{print $1}' | sort -u > "$TMP/doc.surfaces"
if unknown="$(comm -23 "$TMP/doc.surfaces" "$TMP/enum.surfaces")" && [ -z "$unknown" ]; then
  ok "every surface named in FLOW.md is in decisions.schema.json's enum"
else
  bad "FLOW.md names surfaces outside the schema enum: $(echo "$unknown" | tr '\n' ' ')"
fi

# --- check 3: every enum surface is accounted for -------------------------
# The table carries the classifier's verdicts; `unparseable` is written by
# priest-shadow instead, and FLOW.md must say so in prose rather than drop it.
missing="$(comm -13 "$TMP/doc.surfaces" "$TMP/enum.surfaces")"
undocumented=""
for s in $missing; do
  grep -q "\`$s\`" "$DOC" || undocumented="$undocumented $s"
done
if [ -z "$undocumented" ]; then
  ok "every enum surface is either in the table or named in FLOW.md's prose"
else
  bad "enum surfaces absent from FLOW.md entirely:$undocumented"
fi

# --- check 4: FLOW.md publishes no rate, baseline or n --------------------
# The constraint that makes a fifth rendering of the flow safe. A bare `n=`, a
# percentage, or an `x/y` fraction means a published number has been copied here
# out of the doc that owns it, where no test can hold it.
# `100%` is masked first: "capture < 100%" is a completeness assertion about one
# run's own ledgers, not a rate published out of a corpus.
# THE ALTERNATION HAD TWO HOLES, and both were verified to let a real line
# through. `[0-9]+ ?% ` required a TRAILING SPACE, so a percentage ending a
# sentence or a clause — `an agreement rate of 71%.` — did not match. And the
# fraction arm required one of exactly three following words, so `47/62 clones`
# did not match either. This line passed the guard verbatim:
#
#   Capture held on 47/62 clones, an agreement rate of 71%.
#
# Now: a percentage is a number followed by `%` in any position, and a fraction is
# `x/y` bounded by non-digits — no word list, because the words are prose and the
# number is the thing being forbidden. `\bn=[0-9]+` is unchanged; it was sound.
RATE_RE='[0-9]+[[:space:]]?%|(^|[^0-9/])[0-9]+/[0-9]+([^0-9/]|$)|\bn=[0-9]+'
# `100%` is masked before the match, and so are the two shapes that are NOT
# published rates: a `x/y` inside a path or a date, and a bare version number.
if nums="$(sed 's/100%/PCT_FULL/g' "$DOC" \
           | grep -nE "$RATE_RE")"; then
  bad "FLOW.md appears to publish a rate or baseline — those belong in their owner doc:"
  printf '%s\n' "$nums" | sed 's/^/       /'
else
  ok "FLOW.md publishes no rate, baseline or n"
fi

# --- check 5: it names its authorities ------------------------------------
missing_auth=""
for a in DESIGN.md RULES.md USE-CASES.md classify.jq SKILL.md; do
  grep -q "$a" "$DOC" || missing_auth="$missing_auth $a"
done
if [ -z "$missing_auth" ]; then
  ok "FLOW.md points at every authority it defers to"
else
  bad "FLOW.md does not name:$missing_auth"
fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
