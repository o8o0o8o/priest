# void-floor.jq — auto-task's read of Q4, the verification floor.
#
# USE-CASES §2.2 Q4: "Verification floor — `test-coverage = 2` on touched code",
# sourced from `dimensions[]`. §6.2 names the reading "Void-floor rate — runs with
# `test-coverage = 2` ÷ runs", and §2.2 says what it is for:
#
#   "It is not an outcome — it is the observation that a run's gates COULD NOT
#    HAVE FAILED. A run with no test coverage on touched code that passes
#    self-verify, Gate A, code-review and Gate B has cleared four gates against
#    evidence with no failure mode."
#
# WHY THIS FILE IS IN THE ADAPTER. It reads `history[]` entries whose `phase` is
# `define-disclaimer`, and the shape of that entry is auto-task's, not priest's.
# `CLAUDE.md`: "Adding plugin-specific knowledge to skills/, lib/, or bin/ is the
# design smell to watch for — it belongs in an adapter." `bin/priest-void-floor`
# resolves this module and knows none of the field names below.
#
# THE VOCABULARY BELOW IS A SECOND COPY, DELIBERATELY, AND A TEST BINDS IT.
# `classify.jq` holds the same alias table. Extracting a shared module both files
# include is the better design in the abstract — and it is rejected here for a
# measured reason rather than a stylistic one: `classify.jq` ends in a top-level
# expression, so it is a jq PROGRAM, not an includable module. Giving it an
# `include` makes `-L <adapter-dir>` mandatory at every invocation — 38 references
# across 18 files at the time of writing, eight of them documents, and
# `skills/priest/SKILL.md` 2b prints the bare `jq … -f adapters/<name>/classify.jq
# <state-file>` line for a human to type. That is a documented-interface change
# bought for an internal convenience, on the most load-bearing file in the repo.
#
# So the copy stands, and `tests/void-floor.test.sh` makes drift mechanical: it
# extracts both tables and fails if they differ. It also asserts each extraction
# returned a NON-EMPTY table before comparing, because a drift test whose
# extraction has stopped matching compares empty against empty and reports
# agreement it never checked. That is the failure `observations.jq`'s own header
# records for a drifting copy of `gb_readable`, arriving one level up.
#
# REVISIT TRIGGER: a THIRD consumer of the table. Two copies plus an equality
# test is defensible; three is not.

# --- the dimension vocabulary (mirror of classify.jq) ------------------------
#
# An ALIAS TABLE, not a substring map, and the difference is the whole point: a
# substring test for "reversibility" matches `reversibility-residue(additive
# column)`, the exact string USE-CASES §5.2 calls out as "a name that looks like a
# dimension and is not one … exactly where guessing is worst". Exact lookup lets
# the residue miss the table and fall through to `unknown`.
def canonical_dimensions:
  { "reversibility":                 "reversibility",
    "reversibility/rollback":         "reversibility",
    "rollback":                       "rollback",
    "external integration":           "external-integration",
    "external-integration":           "external-integration",
    "test coverage":                  "test-coverage",
    "test-coverage":                  "test-coverage",
    "test coverage of touched code":  "test-coverage",
    "production blast":               "production-blast",
    "tier":                           "tier",
    "difficulty/breadth":             "tier" };

# Normalisation before lookup is exactly three steps, and no more:
#   lowercase · strip ONE trailing parenthetical · collapse whitespace
# One pass of one anchored pattern. It does not recurse into a nested parenthetical
# and does not chew through an earlier one — deliberately, because anything it
# leaves un-normalised misses the table and reads as `unknown`, which is the safe
# direction here for the same reason it is in the classifier.
def dimension_canonical($raw):
  ($raw | if type == "string" then . else tostring end
        | ascii_downcase
        | gsub("\\s*\\([^()]*\\)$"; "")
        | gsub("\\s+"; " ")
        | sub("^ +"; "") | sub(" +$"; "")) as $key
  | canonical_dimensions[$key] // "unknown";

def disclaimer_entries:
  [ (.history // [])[] | select(.phase == "define-disclaimer") ];

# --- the per-entry classification -------------------------------------------
#
# FOUR OUTCOMES, MUTUALLY EXCLUSIVE, and the pairs that look mergeable are the
# ones that must not be:
#
#   decomposable    the dimensions are readable, so test-coverage is present or
#                   absent AS A MEASUREMENT
#   undecomposable  a risk WAS declared and this read cannot decompose it — not
#                   measurable, and never counted clean
#   clean           the run explicitly recorded `not-required`, which is a real
#                   measured negative rather than a silence
#   no-entry        nothing readable was written: no entry at all, or a marker
#                   that declared nothing
#
# `undecomposable` and `no-entry` have the same effect on the rate and completely
# different meanings — a run that declared a risk this read cannot decompose, vs a
# run whose plan was never assembled. Collapsing them would make the readability
# rate a statement about two populations at once.
#
# `clean` and `no-entry` are also kept apart, and that one is R9/R11: an explicit
# `not-required` is a run saying no risk dimension scored 2, while an absent or
# empty marker says nothing at all. Reading the second as a measured negative is
# the exact substitution those rules forbid.
def entry_outcome:
  (.dimensions // []) as $d
  | (.triggers // []) as $t
  | ((.result // "") | if type == "string" then . else tostring end) as $r
  | if ($d | length) > 0 then "decomposable"
    elif ($t | length) > 0 then "undecomposable"
    elif ($r | test("^required")) then "undecomposable"
    # A result string that is neither `^required` nor `not-required` is a run that
    # declared SOMETHING this read cannot parse. classify.jq escalates that case;
    # the analogue here is to refuse to call it clean.
    elif ($r != "" and $r != "not-required") then "undecomposable"
    elif $r == "not-required" then "clean"
    else "no-entry"
    end;

# Precedence, stated here rather than inherited, and total. A re-scored run logs
# more than one entry, so the run resolves on its STRONGEST one — the same
# first-match-top-down discipline classify.jq applies to the same field.
def outcome_rank:
  { "decomposable": 3, "undecomposable": 2, "clean": 1, "no-entry": 0 }[.] // 0;

# --- the run-level read ------------------------------------------------------
def void_floor:
  disclaimer_entries as $entries
  | ( [ $entries[] | entry_outcome ] ) as $outcomes
  | ( if ($outcomes | length) == 0 then "no-entry"
      else ($outcomes | max_by(outcome_rank)) end ) as $strongest
  # Dimensions are unioned across every decomposable entry, not taken from the
  # winning one alone. Two equal-strength entries can disagree, and the union is
  # what keeps one entry's silence from talking the run back into a negative.
  | ( [ $entries[]
        | select(entry_outcome == "decomposable")
        | (.dimensions // [])[]
        | dimension_canonical(.) ] | unique ) as $canon
  | ( [ $entries[] | select(entry_outcome == "decomposable") | (.dimensions // [])[] ] ) as $raw
  | ( $canon | index("test-coverage") != null ) as $tc
  | ( $canon | index("unknown") != null ) as $has_unknown
  | if $strongest != "decomposable" then
      { outcome: $strongest,
        test_coverage_2: null,
        measurable: false,
        dimensions: $canon,
        raw_dimensions: $raw,
        reason: ( if $strongest == "undecomposable"
                  then "a risk was declared and this read cannot decompose it into dimensions"
                  elif $strongest == "clean"
                  then "the run recorded result: not-required — no risk dimension scored 2"
                  else "no readable define-disclaimer entry: the marker is absent or declared nothing"
                  end ) }
    # A POSITIVE SURVIVES AN UNKNOWN; A NEGATIVE DOES NOT. If test-coverage is
    # named, the run counts however many other strings missed the table — nothing
    # can talk a named dimension away. But if it is NOT named and some string is
    # unreadable, test-coverage may be hiding inside that string, so the run is
    # not a measured negative. Ruling it out would be the one direction R9/R11
    # forbid, and it is also where the readability rate gets its teeth.
    elif $tc then
      { outcome: "decomposable", test_coverage_2: true, measurable: true,
        dimensions: $canon, raw_dimensions: $raw,
        reason: "dimensions[] names test coverage — the run's own gates had no failure mode on touched code" }
    elif $has_unknown then
      { outcome: "undecomposable", test_coverage_2: null, measurable: false,
        dimensions: $canon, raw_dimensions: $raw,
        reason: "dimensions[] carries a string that misses the vocabulary, so test coverage cannot be ruled out" }
    else
      { outcome: "decomposable", test_coverage_2: false, measurable: true,
        dimensions: $canon, raw_dimensions: $raw,
        reason: "dimensions[] is readable and does not name test coverage" }
    end;

# `clean` is measurable and negative; that is the one place `measurable` and the
# outcome name are easy to get backwards, so it is derived in one place.
def void_floor_measurable:
  void_floor as $v
  | if $v.outcome == "clean" then $v + { measurable: true, test_coverage_2: false }
    else $v end;
