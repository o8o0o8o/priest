# observations.jq — priest-crusher's abnormality detectors, defined once.
#
# WHY THIS IS A FILE AND NOT INLINE. Two commands need the same answer and they
# need it to be the SAME answer: `priest-analyze` renders these findings for a
# human, and `priest-send` reports how many of them fired as the run envelope's
# `flags_raised`. A count that disagreed with the list it counts would be worse
# than no count at all — the dashboard's false-quiet reading is "this run went
# wrong and priest flagged nothing", and that is only true if "nothing" means the
# same thing in both places. priest-analyze already carries a note about how a
# drifting copy of `gb_readable` produced a dead detector; this is that lesson
# applied before the second copy exists rather than after.
#
# WHY THIS IS A SEPARATE MODULE AND NOT INLINE IN bin/. Every clause below reads plugin-shaped state —
# `gates.code_review.rounds`, `gates.gate_b.passes`, `estimate.tokens_output`.
# That is priest-crusher knowledge, and CLAUDE.md names putting it in `lib/` or `bin/`
# as the design smell to watch for. Another adapter answers the same question
# with its own clauses, or answers `observations_evaluable == false` and reports
# nothing.
#
# SUGGEST ONLY, like everything else priest renders. A fired clause is a reason
# to open the run, never a verdict on it (GOALS §F, R10).

# A Gate-B pass entry is readable only if it carries the fields CONTRACT §226
# names. Defined once, at the top, because three separate places need the same
# answer and a copy that drifts is how the original fail-open survived: the
# mapper read the fields, the guard counted the array, and nothing compared the
# two.
# `// []` GUARDS null AND false, AND NOTHING ELSE — a number sails straight
# through it into `[]`-iteration and dies. Measured on the frozen corpus: 1 of 60
# runs writes `gates.code_review.rounds: 6`, a COUNT where the schema says array,
# and on that run `flags_raised` is not null and not a number — it is a hard jq
# error. On priest-send's path that error is swallowed per-run and surfaces as a
# bare `exit 1` with nothing printed, which is the failure mode this module's
# arithmetic clauses already carry a comment about; this is the same fail-open one
# level up, in the container read rather than in the value read.
#
# `_arr` is therefore applied to every container this module iterates. A non-array
# becomes an empty array, so the family reports "nothing to read" — which is what
# `observations_evaluable` then propagates as null rather than as a confident 0.
# Note `length` would NOT have caught it either: jq's `length` on a number is its
# absolute value, so `(6 // []) | length` is 6 and the evaluable test read that run
# as having six rounds to compare.
# COERCION LOSES A FACT, so the fact is captured separately before it is lost.
#
# `_arr` maps anything that is not an array to `[]` — which is right for the
# clauses (they must not error on a shape the run wrote badly), but it makes a
# MALFORMED container byte-identical to an EMPTY one: both give length 0, so
# `all > readable` is false and every unreadable predicate below reports "looked
# and found nothing". That is exactly the R9/R11 split this module exists to draw,
# collapsed by its own helper.
#
# `_malformed` is the missing half: present, and not a container the clause can
# read. `null` is NOT malformed — absent is "not measured", which the callers
# already render as its own state.
def _arr: if type == "array" then . else [] end;
def _malformed: (. != null) and (type != "array");

def gb_all:      (.gates.gate_b.passes | _arr);
def gb_readable: [ gb_all[] | select(has("n") and has("reopened")) ];
def gb_broken:   [ gb_all[] | select((has("n") and has("reopened")) | not) ];

# READABLE FOR THE CLAUSE, which is a different question from readable for the
# report — and conflating the two put a blind detector behind a confident number.
#
# `gb_readable` tests `n` and `reopened`: the CONTRACT §226 shape, which is the
# right question for the Gate-B panel priest-analyze renders and the wrong one
# for the only clause that consumes it. That clause reads `.self_inflicted`,
# which the predicate never checks. So a pass carrying `n` and `reopened` but no
# `self_inflicted` counted as readable, the clause read it as "not
# self-inflicted", `gb_broken` stayed 0 so no `not_checked` line appeared, and
# `observations_evaluable` counted the family as having inputs. The result was
# `flags_raised: 0` — "looked and found nothing" — with one detector inert and
# nothing saying so. Measured on 2 of 14 real runs, whose passes carry
# `{at, blockers, n, reopened, required, scope, verdict}` and no `self_inflicted`
# at all. The dashboard reads that 0 literally: its false-quiet rate is
# `verdict wrong/mixed AND flags_raised == 0`, so a run that went wrong with a
# blind detector scores as a quiet that never happened.
#
# The rule this encodes, which the rounds family already follows: a readability
# predicate must test the field its clause actually reads.
def gb_si_readable:   [ gb_all[] | select(has("self_inflicted")) ];
# `or _malformed`: a `passes` that is an object or a string reaches the clause as
# `[]`, and without this term the clause reported a clean read of data it never saw.
def gb_si_unreadable: ((gb_all | length) > (gb_si_readable | length))
                      or (.gates.gate_b.passes | _malformed);

# The Phase-4 round family, with the same readable/unreadable split — because it
# turned out to need one. `[ rounds[] | .reopened ]` on entries that never
# recorded one yields nulls, jq total-orders types, and `null >= null` is true,
# so the convergence clause below FIRED on a run whose input was never written.
# Filtering to numbers fixes that, but a filter alone would make the unreadable
# case silent, which R11 forbids just as much: `priest-analyze` renders
# `cr_unreadable` as its own `not_checked` line, so "logged nothing" and "logged
# something this cannot read" stay distinguishable here exactly as they are for
# Gate B.
def cr_all:      (.gates.code_review.rounds | _arr);
def cr_reopened: [ cr_all[] | .reopened | select(type == "number") ];
# Present, but carrying an entry this cannot read — the SAME test `gb_broken`
# applies, `all > readable`, and for the same reason.
#
# It was first written as "fewer than two readable values", which conflated two
# different facts and could only describe one of them. A single well-formed round
# tripped it, so the report alleged contract drift about a run whose one entry
# was perfectly readable — a false claim in the section whose entire job is
# honesty about what was not measured, and a regression against the base, which
# printed nothing there. Meanwhile the shape the split exists for — three rounds,
# one off-contract — has two readable values, so it said NOTHING while the clause
# silently compared round 3 against round 1 across the gap.
#
# "Too few rounds to compare" is deliberately NOT reported. One round is not a
# drifted contract, it is a short run, and the base said nothing about it.
# Same `_malformed` term, same reason: `rounds` written as anything but a list is
# unreadable, not empty.
def cr_unreadable: ((cr_all | length) > (cr_reopened | length))
                   or (.gates.code_review.rounds | _malformed);

# Signals worth naming at the plugin level, each with the evidence inline so a
# reader can dispute it rather than take it on faith.
#
# ── WHY EACH CLAUSE NOW CARRIES AN ID ────────────────────────────────────────
#
# The dashboard's "Not measured here" panel has said, correctly, that detection
# PRECISION — the share of raised flags a human agreed was real — is structurally
# unmeasurable because "priest's detectors emit prose" (R17). A prose string is not
# a thing a label can be attached to: reword it and every label collected against
# it is orphaned, so no corpus can accumulate.
#
# An `id` is the whole fix. It is stable across rewordings, it is what a label is
# keyed to, and it costs nothing at the point of raising. What it does NOT do is
# make precision measured — that still needs a human to judge raised flags one by
# one. It removes the STRUCTURAL blocker and leaves a collection gap, and those
# are different claims that the page must keep apart.
#
# THE PROSE LIST IS DERIVED FROM THIS ONE, never maintained beside it. Two
# hand-kept copies is exactly the drift this module was extracted to prevent —
# `priest-analyze` renders the prose and `priest-send` counts the flags, and a
# count that disagreed with the list it counts would make the false-quiet reading
# false. Same argument, one level down: an id that disagreed with the text it
# labels would make every precision reading false in the same way.
def observations_ided: [
  # Counted over entries that CARRY the field, not over contract-shaped ones —
  # see gb_si_readable. An entry without it is not a "no", it is unmeasured.
  (if ([ gb_si_readable[] | select(.self_inflicted == true) ] | length) >= 2
   then { id: "gb-self-inflicted-fixes", text: "Two or more Gate-B passes found defects inside a fix from an earlier pass — the fixes became the defect source. Suggests the task was too broad, not that the guard needs hardening." }
   else empty end),
  (if ((.gates.code_review.rounds | _arr) | length) >= 6
   then { id: "cr-long-loop", text: "\((.gates.code_review.rounds | _arr) | length) review rounds. A loop this long usually means the acceptance criteria were doing less work than they looked like." }
   else empty end),
  # READABLE rounds only — see `cr_reopened` above for why, and note that
  # filtering also changes which PAIR is compared, correctly: on [3, null, 1] the
  # unfiltered form compared (null, 1) and fired; the filtered one compares the
  # two readable values (3, 1) and does not.
  (if (cr_reopened | length) >= 2 and (cr_reopened | .[-1]) >= (cr_reopened | .[-2])
   then { id: "cr-no-clean-pass", text: "Reopened count did not decrease on the last round — converged without a clean pass." }
   else empty end),
  (if ((.gates.code_review.deferred | _arr) | length) >= 3
   then { id: "cr-deferred-batch", text: "\((.gates.code_review.deferred | _arr) | length) findings deferred as non-reopening. Worth a look as a batch: individually defensible, collectively a pattern." }
   else empty end),
  # TYPE-guarded, not merely null-guarded — the one deliberate departure from the
  # verbatim move, and it is a bug fix rather than a semantic change. `!= null`
  # admits every non-null type, and these two clauses hold the module's only
  # arithmetic. An object or array where a minute count belongs made `* 3` a hard
  # jq error, which on priest-send's path is swallowed per-run and surfaces as a
  # bare `exit 1` with nothing printed — the base version, where these clauses fed
  # only prose, returned the envelope with `est_duration_min: null` instead. A
  # string was quieter and worse: jq sorts strings above all numbers, so "52" > 120
  # fired the clause, and `"60" * 3` is string repetition rather than an error, so
  # a string estimate silently DISABLED it. Prose a reader discounts is one thing;
  # a number on a rate is another.
  (if ((.estimate.duration_min | type) == "number"
       and (.actuals.duration_min | type) == "number"
       and .actuals.duration_min > (.estimate.duration_min * 3))
   then { id: "est-duration-3x", text: "Ran more than 3x its own duration estimate (\(.actuals.duration_min)min vs \(.estimate.duration_min)min estimated)." }
   else empty end),
  (if ((.estimate.tokens_output | type) == "number"
       and (.actuals.tokens_breakdown.output | type) == "number"
       and .actuals.tokens_breakdown.output > (.estimate.tokens_output * 3))
   then { id: "est-tokens-3x", text: "Spent more than 3x its own output-token estimate (\(.actuals.tokens_breakdown.output) vs \(.estimate.tokens_output) estimated). Cost, not value (R10)." }
   else empty end),
  # THE RELEASE TERMINAL GUARD, OBSERVED RATHER THAN ENFORCED. The plugin defines
  # it at phase-5-handover.md:211 — no phase may write `phase: "done"` while
  # `release_mode` resolves to `always`/`ask`; it must set `phase: "release"` and
  # advance to Phase 9, which owns the terminal state. Measured over five landed
  # runs, three wrote `done` anyway with `release: null` and no Phase 9 marker, so
  # a configured release step was silently skipped on a majority of them.
  #
  # This OBSERVES it and nothing more, which is the only thing priest may do here:
  # the guard belongs to the plugin, priest does not control a run, and a
  # dispatcher that enforced a plugin's internal phase order would be deciding a
  # run's shape from outside it. What was missing was not enforcement — it was
  # anybody noticing.
  #
  # Guarded on the mode being READ, not on its absence. `settings` is the run's
  # own Phase-1 snapshot, so a run that recorded no snapshot cannot be judged
  # against a mode nobody knows it resolved; that is unmeasured, not compliant.
  # `.settings.resolved.release_mode`, NOT `.settings.release_mode`. The run's
  # Phase-1 snapshot is `{ source, resolved: {…}, at }` — the plugin's own state
  # skeleton, skills/priest-crusher/SKILL.md — and every sibling read in lib/classify.jq
  # goes through `.resolved`. This one was a level too shallow, so the detector
  # could not fire on any real run: the shape it read is one no phase ever writes.
  # It was invisible because the fixture in tests/self-recording.test.sh (deleted) used the
  # same wrong shape, which is why that test now writes the run's real one.
  (if .phase == "done"
      and ((.settings.resolved.release_mode // null) | IN("always", "ask"))
      and (.release == null)
      # A Phase-1 decline recorded in `run_answers` is a decision, not a skip.
      and ((.run_answers.release // null) != "decline")
   then { id: "release-guard-skipped", text: "Run reached `done` with `release_mode: \(.settings.resolved.release_mode)` and no release recorded. The plugin's release terminal guard says a run in this state should have gone to `phase: \"release\"` and Phase 9 instead, so a configured release step was skipped rather than declined." }
   else empty end)
];

# The prose view every existing reader already consumes, byte-for-byte unchanged.
# `priest-analyze` renders these and `flags_raised` counts them, so both keep
# working with no change at either call site.
def observations: [ observations_ided[] | .text ];

# Did the detectors have anything to read on this run?
#
# THIS IS WHAT KEEPS `flags_raised: 0` HONEST. Every clause above is guarded, so
# a run that recorded no rounds, no readable Gate-B passes, no deferrals and no
# actuals produces an empty list — and an empty list from detectors that never
# had inputs is "not measured", not "looked and found nothing". Those are
# different claims (R9, R11), and the dashboard's false-quiet rate is built on
# the second one: it counts runs that went wrong with nothing flagged, so an
# inert detector reported as a clean one manufactures a false quiet the run never
# had.
#
# ANY family, not EVERY family — and the cost of that choice is stated rather
# than hidden. Most real runs carry some of the four inputs and not others, so
# requiring all four would report null on nearly every run and destroy the one
# reading the count exists to enable (zero versus non-zero). The price is that a
# run whose Gate-B entries are unreadable can report `flags_raised: 0` while the
# self-inflicted-fix clause never got to run. That per-family gap is already
# reported where a human reads it: `priest-analyze`'s `not_checked` names each
# unreadable family individually — `gb_si_unreadable` for the Gate-B detector,
# `cr_unreadable` for the rounds, and `gb_broken` for the pass table, which is a
# question about rendering rather than about a clause — and counts
# "logged nothing" separately from
# "logged something this cannot read".
def observations_evaluable:
  (((.gates.code_review.rounds | _arr) | length) > 0)
  # gb_si_readable, not gb_readable: this term asks whether the Gate-B CLAUSE
  # could fire, and the clause reads `self_inflicted`. Using the contract-shape
  # predicate here counted a family with no readable input as having one, which
  # is how a blind detector produced a confident 0.
  or ((gb_si_readable | length) > 0)
  or (((.gates.code_review.deferred | _arr) | length) > 0)
  or ((.estimate.duration_min | type) == "number" and (.actuals.duration_min | type) == "number")
  or ((.estimate.tokens_output | type) == "number" and (.actuals.tokens_breakdown.output | type) == "number");

# The run envelope's `flags_raised`: a count when the detectors ran, null when
# they had nothing to read. Never 0 for the second case.
def flags_raised:
  if observations_evaluable then (observations | length) else null end;
