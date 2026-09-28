# classify.jq — pure surface classifier for one priest-crusher run.
#
# Input : the parsed STATE.json object.
# Args  : $cap       — the fix/review loop cap for this run's effort tier, resolved
#                      by the caller from the plugin's own hooks/lib/loop-budget.sh
#                      (never hardcoded here; see bin/priest-shadow).
#         $age_sec   — seconds since the state file was last WRITTEN, or -1 if
#                      unknown. Supplied by the caller because a pure filter cannot
#                      stat a file, and because the enumerator's last_activity_ts
#                      measures run-authored time, not writes (see priest-lib.sh).
#         $stale_sec — how quiet an `auto-continue` run must be before it counts as
#                      crashed rather than in flight.
# Output: { surface, outcome, reason, evidence }
#
# An `outcome` of "none" means THIS IS NOT A DECISION (a finished run, a turn still
# working). The caller must not log those — they are not surfaces, and recording
# them would inflate a corpus that is supposed to count decisions.
#
# Contracts this file implements, and must not drift from:
#   - docs/CONTRACT.md §2   which fields are readable
#   - docs/CONTRACT.md §3.1 the Phase-1 Asked-bucket discriminator
#   - docs/DESIGN.md   §3   the surface → route table
#
# Two rules govern every branch below:
#
#   1. FAIL CLOSED. The final fallback is `unclassified` → escalate. A surface
#      priest cannot name is a surface it must not answer. There is no branch
#      that returns `answer` by default.
#   2. STRUCTURED STATE ONLY. No branch reads PLAN.md, TRACE.md, or transcript
#      prose. Where a signal exists only as prose (the loop-rule clause in the
#      TRACE `priest-crusher:surfaced` summary), this file does not guess at it — the
#      run lands in `unclassified` and escalates.
#
# `outcome` is the CLASS DEFAULT, not a final decision. The per-run caps in
# DESIGN §3 ("auto-resume ≤2", "retry once", "grant ≤1 then park") are counted
# across invocations and applied by the caller, which is the only layer that can
# see priest's own history. Shadow mode logs the class default and acts on
# nothing.

def num($v): if ($v | type) == "number" then $v else 0 end;

# OFF-TYPE CONTAINERS. jq iterating a number is not a soft failure — it aborts
# the program, so the classifier exits 5 with no JSON at all and `priest-decide`
# dies rather than routing. A run whose state is malformed is exactly the run a
# dispatcher most needs a verdict on, and "no verdict" is the one answer that
# helps nobody.
#
# WHICH DIRECTION EACH COERCION FAILS IN IS THE WHOLE DESIGN, and it is not the
# same everywhere:
#
#   `as_list_or_empty` maps a malformed container to EMPTY. Every caller reads a
#     list to prove something is PRESENT — a requirement, a history entry, a
#     dropped AC. Empty therefore means "not proven", and the arms that depend on
#     it fall through to the escalating side. Absent already meant that, so a
#     malformed value joins it rather than inventing a third behaviour.
#
#     THE NAME IS NOT `as_list`, because this file already has one and it goes
#     the other way: `as_list($x)` wraps a scalar into a one-item list, which is
#     right for a disclaimer dimension and wrong for a container being iterated
#     to prove presence. Two coercions with opposite directions must not share a
#     name in one program.
#
#     AND EMPTY IS NOT ALWAYS THE SAFE DIRECTION. Where a container is read to
#     decide whether a HARD STOP fires, "not proven" and "not present" are
#     different facts and collapsing them answers confidently on data nobody
#     could read — see `history_unreadable` below, which is that case.
#
#   `as_obj` is used ONLY where the surrounding predicate then decides for
#     itself; it never stands in for a judgement.
#
# What neither does is turn unreadable into measured. `reopened_of` keeps its own
# third state (null = unevaluable) precisely because a convergence park read off
# [0,0] would be a fabricated series, and that distinction is extended below to
# the shapes that used to abort instead.
def as_list_or_empty: if type == "array" then . else [] end;
def as_obj:  if type == "object" then . else {} end;

def loop_count: [ num(.iteration.fix), num(.iteration.review) ] | max;

# max(cap, acked_through) — mirrors lb_effective_budget(cap, acked).
def effective_budget: [ num($cap), num(.gates.loop_budget.acked_through) ] | max;

# Unresolved INCONCLUSIVE ACs — one of the three hard stops.
#
# NOT read from checks[]. The plugin records an INCONCLUSIVE AC there as
# `result: "info"` (SKILL.md:474), and `info` is ALSO used for ordinary
# informational checks — a live run carries `info` rows with no inconclusive AC
# anywhere. So checks[] cannot distinguish the two without parsing the evidence
# prose, which rule 2 forbids. The AC verdict itself is structured, in history[]:
#
#   { phase: "self-verify-ac" | "gate-a-ac", ac, result: "pass|fail|inconclusive", … }
#
# history[] is append-only, so an inconclusive entry OUTLIVES its own resolution.
# Two things therefore have to be accounted for or this escalates forever:
#
#   1. Re-verification — take only the LATEST verdict per AC. group_by sorts by
#      the key and preserves input order within a group, and history is
#      chronological, so `last` is the current verdict.
#   2. Descope — the INCONCLUSIVE floor's other exit marks the covering
#      requirement `status: "dropped"` (phase-3-gates.md:86). A dropped AC is no
#      longer a criterion of this run.
def dropped_acs:
  [ (.requirements | as_list_or_empty)[]
    | select((type == "object") and .status == "dropped")
    | (.covered_by_acs | as_list_or_empty)[] ];

def latest_ac_verdicts:
  [ (.history | as_list_or_empty)[]
    | select((type == "object") and (.phase == "self-verify-ac" or .phase == "gate-a-ac")) ]
  | group_by(.ac) | map(last);

def inconclusive:
  dropped_acs as $dropped
  | [ latest_ac_verdicts[]
      | select(.result == "inconclusive")
      | select((.ac as $a | $dropped | index($a)) == null) ];

# Unresolved INCONCLUSIVE generic quality checks — the third hard stop.
#
# The plugin's floor covers typecheck/lint/build/unit/e2e as well as ACs
# (phase-3-gates.md, "The INCONCLUSIVE floor covers the GENERIC quality checks
# too"), and the structured verdict is again in history[], keyed by check name:
#
#   { phase: "self-verify-check", name, result: "pass|fail|inconclusive", … }
#
# Only ONE of an AC's two resolutions is readable here. Re-verification: the
# latest verdict per name. Descope is NOT: the plugin clears a descoped generic
# check only when it is recorded in TWO places — `descoped-by-user` in that
# check's checks[] evidence AND an entry under CONTEXT.md `## Human choices`
# (phase-3-gates.md, "How a descoped generic check is recorded"). The second is
# prose in a file, not a STATE field, and this classifier routes on structured
# state only. Clearing on the checks[] marker alone would be looser than the
# plugin: a one-sided descope would turn a floor stop off. So this FAILS CLOSED —
# an inconclusive check stays unresolved until a later verdict re-runs it, and a
# descoped one escalates for the human to confirm. If the plugin ever writes the
# second place as a structured field, read it here; do not invent one.
def inconclusive_checks:
  [ (.history | as_list_or_empty)[]
      | select((type == "object") and .phase == "self-verify-check") ]
  | group_by(.name) | map(last)
  | [ .[]
      | select(.result == "inconclusive") ];

# ── the three hard stops, as predicates ──────────────────────────────────────
#
# THESE ARE THE INVARIANTS, so they are predicates rather than inline tests in one
# branch of the ladder. Each used to live inside the `$ena == "user-approval"`
# section, which the comment there described as "hard stops first" — but that
# whole section sits BELOW the `terminal`, `auto-continue`, `awaiting-agent` and
# `user-push-prompt` arms, none of which is gated on user-approval. So a run
# carrying an unacked merge gate that also matched an earlier arm never reached
# the hard stop. Reproduced, before the hoist below:
#
#   merge gate + ena=user-push-prompt  → {"surface":"push-prompt","outcome":"policy"}
#   phase:done + merge gate + clarify  → {"surface":"terminal","outcome":"none"}
#
# The second is worse than a misroute: `outcome:"none"` tells the caller not to
# log the row at all, so an unacked merge gate plus a pending clarify bucket was
# neither escalated NOR recorded.
#
# Measured over the frozen 60-run corpus, hoisting these changes the route of
# ZERO runs. That is the point — the invariants are what they were, and they now
# hold on shapes the corpus does not happen to contain.

# The land gate. FAIL CLOSED ON `required`, which `.required == true` did not:
# null or absent yielded false and fell through, so a `gates.merge` carrying
# `reason` and `disclaimer` — a gate that demonstrably exists — routed to a docs
# policy answer. The test is now "not explicitly false".
#
# `passed != true` is the third term and it is load-bearing, not defensive.
# Corpus run 051 is `phase:"done"` with `merge:{passed:true, at:…, evidence:
# "merged c680e102 clean"}` and no `required` key at all: an ALREADY-MERGED run.
# Without this term the fail-closed `required` test would escalate it, turning a
# finished run into a permanent gate — the classic over-correction where fixing a
# fail-open manufactures a fail-closed on the commonest shape in the corpus.
def merge_gate_open:
  ((.gates.merge | type) == "object")
  and (.gates.merge.passed != true)
  and (.gates.merge.acked != true)
  and (.gates.merge.required != false);

# The answer-here Asked bucket (`clarify_asked`), written by the workflow's Step
# 4b-answer just before it asks. Two readers, and they fail in different
# directions on purpose.
#
# clarify_asked_questions — EVIDENCE: the question text a phase1-preapproval stop
# carries, so the page can be answered from where it arrives. A readable bucket
# gives its texts; anything else gives [] and `clarify_asked_type` names why.
def clarify_asked_questions:
  if (.clarify_asked | type) == "object"
     and ((.clarify_asked.questions // []) | type) == "array"
  then [ (.clarify_asked.questions // [])[]
         | if type == "object" then .text elif type == "string" then . else null end
         | select(type == "string") ]
  else [] end;

def clarify_asked_type:
  if .clarify_asked == null then null
  elif (.clarify_asked | type) != "object" then (.clarify_asked | type)
  elif ((.clarify_asked.questions // []) | type) != "array" then "questions:" + (.clarify_asked.questions | type)
  else null end;

# clarify_asked_open — the HARD STOP half, and it FAILS CLOSED like clarify_open.
# Only an APPROVED run reads it: before approval the phase1-preapproval arm
# already escalates, and routing it here would relabel an answer-here stop as a
# forwarded one. After approval nothing else would catch an unanswered bucket.
# An absent field (every run from before it existed) is closed.
#
# And only a run that is NOT done, on the INCONCLUSIVE-AC precedent (the comment
# above the `terminal` arm): on a finished run there is no gate left to answer,
# and nothing ever clears the bucket after approval, so escalating it would make
# the run a permanent stop. A done run routes terminal and reports the bucket in
# that row's evidence (`clarify_asked_unanswered`) instead.
def clarify_asked_unanswered:
  (.approved == true) and (.clarify_asked != null)
  and ( ((.clarify_asked | type) != "object")
        # A `questions` that is not a list is unreadable, whatever `length`
        # would say of it: 0 and {} have length 0, true has none at all.
        or (((.clarify_asked.questions // []) | type) != "array")
        or ( (.clarify_asked.answered != true)
             and (((.clarify_asked.questions // []) | length) > 0) ) );

def clarify_asked_open:
  clarify_asked_unanswered and (.phase != "done");

# The clarify Asked bucket. The invariant is "never auto-answer a NON-EMPTY
# clarify Asked bucket"; `.pending == true` is a different claim — it is the run's
# own summary flag, and the bucket is what the invariant names. A run that filled
# `questions` without setting `pending` was answerable, and with `approved:true`
# the `phase1-preapproval` net below is gone too, so nothing else caught it.
# FAILS CLOSED, unlike as_list_or_empty's callers. This is one of the two stops priest may
# never answer, so "the bucket is unreadable" must route the same way as "the
# bucket is full". A string here used to abort the classifier; treating it as
# empty would have been worse than the abort, because it would have produced a
# confident answer on a run whose Asked bucket nobody could read.
def clarify_open:
  if (.clarify_forward_pending != null)
     and ((.clarify_forward_pending | type) != "object")
  then true
  # `// []`, NOT `as_list_or_empty`, AND THE DIFFERENCE IS THE WHOLE POINT OF
  # THIS PREDICATE. `// []` catches only null, so a `questions` holding a string
  # or an object keeps its own non-zero `length` and the bucket reads OPEN.
  # `as_list_or_empty` collapses it to [] and the bucket reads CLOSED — which is
  # a fail-OPEN on one of the two stops that survive even autonomous mode.
  #
  # This is the coercion note above applied to the case it names: empty is the
  # safe direction for a container read to prove something is PRESENT, and the
  # wrong direction for one read to decide whether a hard stop fires. The
  # house-style helper was applied here anyway, and the two readings only
  # disagreed once both changes were on the same branch — `bin/priest-analyze`
  # keeps `// []` and its test compares the two, which is what caught it.
  else (.clarify_forward_pending.pending == true)
       or (((.clarify_forward_pending.questions // []) | length) > 0)
  end
  or clarify_asked_open;

def self_inflicted_passes:
  [ (.gates.gate_b.passes | as_list_or_empty)[]
    | select((type == "object") and .self_inflicted == true) ];

# A row that does not CARRY `reopened` is not a row whose count is zero, and the
# difference is the whole class. num() maps an absent field to 0 — correct for a
# counter, wrong here: two absent values compare as [0,0], `non_decreasing` reads
# 0 >= 0 as true, and a convergence park fires off data that never existed.
#
# Not hypothetical. A real run wrote `{scope, at, self_inflicted, findings:{...},
# resolution, reason}` instead of the CONTRACT §226 shape, so every row lacked
# `reopened` — and this classifier would have parked it as converged while
# reporting `gate_b_reopened: [0,0]`, which reads as measured data rather than as
# its absence. `priest-contract-drift --scan` is what catches the row; this is
# what stops the classifier acting on it.
#
# `null` means UNEVALUABLE and is deliberately distinct from `[]` (no passes yet).
# It flows into the evidence block too, so a row that cannot be judged shows null
# rather than a fabricated series.
def reopened_of($arr):
  if $arr == null then []
  # A container that is not a list cannot be a series of rounds. `null` here is
  # the file's existing word for "unevaluable", and non_decreasing already
  # refuses to fire on it — so a malformed loop counter ends the same way an
  # unreadable one does, rather than aborting the classifier or, worse, reading
  # as a converged [0,0].
  elif ($arr | type) != "array" then null
  else $arr as $a
    | if ($a | length) == 0 then []
      # A scalar element has no `reopened` to ask about, and `has` on a number is
      # itself a hard error — this is the shape that took the classifier down.
      elif ([ $a[] | type ] | any(. != "object")) then null
      elif ([ $a[] | has("reopened") ] | all) then [ $a[] | num(.reopened) ]
      else null
      end
  end;

# Loop rule clause 5: "a round whose count fails to DECREASE". One such round
# fires it, so only the latest adjacent pair is compared.
#
# An unevaluable series never fires. Refusing to claim convergence on data we
# cannot read is the conservative direction HERE, which is the opposite of the
# usual one: this class PARKS, so a false positive does not block a human, it
# silently ends a loop that had not converged and writes a wrong row into the
# corpus Step 1 exists to build.
def non_decreasing($s):
  if $s == null then false
  else ($s | length) as $n
    | if $n < 2 then false else ($s[$n - 1] >= $s[$n - 2]) end
  end;

# CONTRACT §3.1 — plan-assembly markers. All three are mandatory on BOTH
# branches of every Phase-1 sub-step and all land before the approval gate.
# `define-estimate` is deliberately excluded: its step is fail-open, so its
# absence would not prove the gate was unreached.
def plan_assembled:
  (((.requirements | as_list_or_empty) | length) > 0)
  and ((.history | as_list_or_empty) | any((type == "object") and .phase == "define-requirements" and .all_covered == true))
  and ((.history | as_list_or_empty) | any((type == "object") and .phase == "define-disclaimer"));

# THE STOP THIS CHANGE NEARLY BROKE. `inconclusive` reads `history` to decide
# whether an AC was left unverified, and that is one of the three things priest
# may never answer. Coercing an unreadable `history` to `[]` makes the list empty
# — which reads as "no inconclusive AC" and lets the run route to `policy` or to
# an unlogged `none`, on three of the four `expected_next_action` values. The old
# classifier ABORTED on the same input, which is louder and, on this one arm,
# safer.
#
# So the container's readability is tested where the stop is raised rather than
# inside the coercion: an unreadable history is unevaluable, and unevaluable
# escalates. Absent is still absent — a run with no history has nothing
# inconclusive in it, which is a fact rather than a gap.
# THE ELEMENT COUNTS TOO, and the first version of this predicate tested only the
# container. `select((type == "object") and …)` silently drops an unreadable ROW,
# and the dropped row may be the `gate-a-ac` entry carrying result:"inconclusive"
# or the `define-disclaimer` entry carrying the dimensions R36 reads. Both reads
# then run against a record with a hole in it and the plan gate answers `judge`.
# Measured: a history of two good entries plus a bare `7` aborted the old
# classifier and returned plan-approval/judge under the first fix.
#
# So the same argument this file already makes for the container applies to the
# row: dropping what cannot be read turns a gap into a clean record, and a clean
# record is answerable.
def rows_unreadable($c):
  ($c != null)
  and ((($c | type) != "array")
       or ([ $c[] | type ] | any(. != "object")));

def history_unreadable: rows_unreadable(.history);

# `requirements` is read the same way and feeds the same plan gate: an unreadable
# entry is dropped from `dropped_acs` while `approval_snapshot.requirements`
# still counts it with `length`, so the scope snapshot recorded at the gate shows
# a requirement whose ACs are structurally unknowable as one that simply has
# none.
def requirements_unreadable: rows_unreadable(.requirements);

def settings_known: (.settings.source != null);

# --- the plan-gate exception rule (DESIGN §3, R27) -------------------------
#
# Which plans priest may judge alone, and which must reach a human. Escalating
# every plan is not a rule, it is a pass-through; escalating none is Step 4
# declared rather than earned. The clauses below are the middle, and each one
# reads a value THE RUN WROTE — never a model's self-report.
#
# That constraint is the whole design. DESIGN §101 forbids a confidence number
# from promoting an escalate into an answer, so "confident enough, skip the
# human" is unavailable. DESIGN §48 forbids the judge's own approve from
# standing in for a human, so "it approved, ship it" is unavailable too. What
# is left is what the plugin recorded about the work before any judge spoke.
#
# The rule only ever TIGHTENS. There is no clause that turns an escalate into a
# judge, and adding one would invert R27.
def disclaimer_entries:
  [ (.history | as_list_or_empty)[] | select((type == "object") and .phase == "define-disclaimer") ];

# --- the dimension vocabulary (USE-CASES §5.2, R36) ------------------------
#
# The dimension names are written by a model, so they CLUSTER rather than
# enumerate. Measured over the 60-run frozen corpus: 44 occurrences across 14
# distinct strings once lowercased (17 as written — case alone accounts for
# three). The counts below sum to 44.
#
#   10 external integration        3 test-coverage      1 reversibility/rollback
#    7 test coverage               2 reversibility      1 reversibility-residue(additive column)
#    6 production blast            2 external-integration   1 reversibility(data)
#    5 rollback                    1 test coverage of touched code
#    3 tier                        1 production blast (cdc data-integrity surface)
#                                  1 difficulty/breadth
#
# Four canonical risk dimensions (`phase-1-preamble.md`'s disclaimer table),
# plus `rollback` — which is a real trigger there, the `[Rollback]` critique
# concern — plus a `tier`/`difficulty` PSEUDO-dimension that merely restates
# `effort.tier` and names no risk at all.
#
# AN ALIAS TABLE, NOT THE SUBSTRING MAP §5.2 NAMES, and the difference decides
# the one case the section was written about. A substring test for
# "reversibility" MATCHES `reversibility-residue(additive column)` — the exact
# string §5.2 calls out as "a name that looks like a dimension and is not one …
# exactly where guessing is worst". So the literal reading of the wording
# defeats the rule the wording exists to serve. Exact lookup does not: the
# residue misses the table and falls through to `unknown`.
#
# Confirmed by the user at the plan gate rather than decided here; `USE-CASES.md`
# §5.2's wording is corrected to match.
#
# Normalisation before lookup is exactly three steps, and no more:
#   lowercase · strip ONE trailing parenthetical · collapse whitespace
# One pass of one anchored pattern. It does not recurse into a nested
# parenthetical and does not chew through an earlier one — deliberately, because
# anything it leaves un-normalised misses the table and escalates, which is the
# safe direction and the one R36 asks for. `reversibility(data)` resolves;
# `reversibility-residue(additive column)` does not.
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

def dimension_canonical($raw):
  ($raw | if type == "string" then . else tostring end
        | ascii_downcase
        | gsub("\\s*\\([^()]*\\)$"; "")
        | gsub("\\s+"; " ")
        | sub("^ +"; "") | sub(" +$"; "")) as $key
  | canonical_dimensions[$key] // "unknown";

# Clause 1 — the run declared a risk worth disclosing. The primary clause.
#
# PRESENCE of a trigger, never a score parsed out of one. The strings are not a
# stable shape and CONTRACT.md does not pin them; across four real runs they
# appear as "risk-dimension-production-blast=2", "risk dimension 'External
# integration' scored 2 (third-party CustomerLabs)", "tier=heavy" and
# "risk>=5 (risk=6)". A rule that greps a number out of that stops firing the
# day the wording changes — fail-open, on the clause that carries the most.
#
# Absence is a real signal rather than a missing write: a not-warranted
# disclaimer still logs `{result:"not-required"}` with no triggers, explicitly
# so the call is auditable (CONTRACT §300).
# THE READ IS A LADDER (USE-CASES §5.2). `phase-1-preamble.md:508` specifies one
# shape for this record; across the 60-run frozen corpus it arrives as four. The
# old clause was rung 2 alone — `(.triggers // []) | length > 0` — so a run that
# declared a disclaimer REQUIRED and recorded why in the `result` string was
# judged by priest alone. Measured: 5 such runs, 4 of them firing no clause at
# all. One is `fix/payload-hostname-resolution`, whose result reads
# "required (external-integration=2, production-blast=2)" — two dimensions at
# maximum, including the one covering auth, payments, data integrity and
# multi-tenancy.
#
#   1. dimensions[] non-empty   -> declared, and decomposable          (26)
#   2. triggers[] non-empty     -> declared, dimensions unknown         (1)
#   3. result matches ^required -> declared, dimensions unknown         (5)  <- the fix
#   4. result == "not-required" -> clean                               (20)
#   5. no entry                 -> plan not assembled; plan_assembled owns it (8)
#
# PRECEDENCE IS FIRST-MATCH, TOP DOWN, and it is decidable rather than
# incidental — a real entry can satisfy several rungs at once. But rungs 1-3 all
# fire the SAME clause, so precedence changes only how much the evidence can
# say, never whether the run escalates. Higher rungs come first because they
# carry strictly more information. Rung 4 is reachable only when 1-3 all miss,
# so a `not-required` entry that somehow also carried a dimension escalates
# rather than going clean — the safe direction again.
#
# Read ACROSS every entry, not just the first: a re-scored run that logged twice
# is read on its strongest entry rather than its earliest.
#
# Rung 3 matches `^required`, never a score parsed out of the string. The
# strings are not a stable shape and CONTRACT.md does not pin them; across real
# runs they appear as "risk-dimension-production-blast=2", "risk dimension
# 'External integration' scored 2 (third-party CustomerLabs)", "tier=heavy" and
# "risk>=5 (risk=6)". A rule that greps a number out of that stops firing the
# day the wording changes — fail-open, on the clause that carries the most.
#
# Absence is a real signal rather than a missing write: a not-warranted
# disclaimer still logs `{result:"not-required"}` with no triggers, explicitly
# so the call is auditable (CONTRACT §300).
# SAID NOTHING vs SAID SOMETHING UNREADABLE — the two cases §5.2's five rungs do
# not separate, and they need opposite answers. Both were found by the existing
# near-miss fixtures rather than reasoned out in advance:
#
#   `{"triggers": []}` with no result   -> the run wrote the marker and declared
#                                          NOTHING. Not a declaration, so not an
#                                          escalation. `tests/classify.test.sh`
#                                          has asserted this since the clause
#                                          existed: "an empty triggers array is
#                                          not a declared risk".
#   `{"result": "<something else>"}`    -> the run declared SOMETHING and priest
#                                          cannot read it. That is precisely R36,
#                                          and it escalates.
#
# Collapsing the two either way is a real defect: treat the empty entry as a
# declaration and the rule escalates every plan that logs the marker; treat the
# unreadable string as silence and the fail-open this whole ladder exists to
# close reopens under a different spelling.
#
# Rung 4 matches `^not-required` rather than testing equality, because the plugin
# demonstrably DECORATES these strings — the corpus carries
# "required (external-integration=2, production-blast=2)", so
# "not-required (nothing scored 2)" is a shape to expect rather than to guess at.
# The two patterns cannot collide: `^required` does not match a string starting
# "not-".
# SHAPE GUARDS, and they are not defensive padding — they are the difference
# between a misrouted run and NO ROUTING AT ALL.
#
# Every field below is written from a model's output. `phase-1-preamble.md`
# describes their intended shapes in prose and nothing enforces them: the state
# schema does not constrain `history[]` entry bodies, so `result` arriving as a
# number, or `dimensions` as a bare string instead of a list of them, is a
# plausible model slip rather than a hypothetical.
#
# Unguarded, either one is a jq RUNTIME ERROR — `test()` refuses a non-string,
# and `[]` refuses to iterate one — which aborts the whole filter and emits no
# JSON at all. That is strictly worse than a wrong surface: `bin/priest-shadow`
# degrades an empty read to `unclassified`/escalate (fail-closed, survivable),
# but `bin/priest-decide` calls `priest_die` and takes the operator's command
# down with it. A classifier that cannot answer is not failing closed, it is
# failing absent.
#
# Coercion, never interpretation. A non-list becomes a one-item list and a
# non-string result becomes its `tostring` — both then face the same alias table
# and the same anchored patterns as any other value, so an unrecognisable one
# still falls through to `unknown` and still escalates (R36). Nothing here
# invents a meaning for a shape the run did not write.
def as_list($x):
  if ($x | type) == "array" then $x
  elif $x == null then []
  else [ $x ] end;

def result_text:
  (.result) as $x
  | if $x == null then ""
    elif ($x | type) == "string" then $x
    else ($x | tostring) end;

def disclaimer_rung:
  disclaimer_entries as $d
  | if ($d | length) == 0 then 5
    elif ($d | any((as_list(.dimensions) | length) > 0)) then 1
    elif ($d | any((as_list(.triggers) | length) > 0)) then 2
    elif ($d | any((result_text | test("^required")))) then 3
    elif ($d | any((result_text | test("^not-required")))) then 4
    elif ($d | all(result_text == "")) then 4
    else 3
    end;

# R36 — a risk declaration priest cannot decompose escalates. "The run said a
# disclaimer was required and did not say why" is the least safe reading
# available, not a missing value to default past.
def clause_disclaimer: (disclaimer_rung as $r | $r >= 1 and $r <= 3);

# The decomposed reading, carried into the escalation evidence so `SKILL.md` 2e
# can put "this plan declares an external-integration risk" into the payload
# instead of "priest escalated". Additive to `evidence`, which
# `lib/schema/decisions.schema.json:52-54` declares free-shaped per surface.
#
# `unknown_dimensions` is the standing trigger for the normaliser degrading
# quietly: a future crop of names that stops resolving shows up as a rising
# count here rather than only as extra escalations nobody attributes.
def disclaimer_reading:
  disclaimer_rung as $r
  | [ disclaimer_entries[] | as_list(.dimensions)[] ] as $raw
  | [ $raw[] | dimension_canonical(.) ] as $norm
  | { rung: $r,
      declared: ($r >= 1 and $r <= 3),
      dimensions: ($norm | map(select(. != "unknown")) | unique),
      unknown_dimensions:
        ([ $raw[] | select(dimension_canonical(.) == "unknown") ] | unique) };

# Clause 2 — this run is already bound for a human at the merge gate.
# A plan whose own risk score will stop a person at the land gate is not in the
# "everything else" bucket at the plan gate either.
#
# Backstop, not primary: `risk_gate_threshold` postdates plugin 0.17.1, so on an
# older run it reads null and this clause does not evaluate. That is deliberate
# rather than fail-open — clause 1 covers the same ground on every version, and
# the one real run with a null threshold also recorded `result:"not-required"`.
def clause_merge_bound:
  ((.effort.risk | type) == "number")
  and ((.settings.resolved.risk_gate_threshold | type) == "number")
  and (.effort.risk >= .settings.resolved.risk_gate_threshold);

# Clause 3 — the heaviest tier.
def clause_heavy: (.effort.tier == "heavy");

# NOT a clause: `history[]` entries with `watchlisted: true`.
#
# It looks like the best signal here — the run itself flagging a call it made on
# a thin cite with a high cost-if-wrong. It is excluded on measurement (R7/R8),
# not on taste. Across the six real runs on hand it fires on 4, including a
# risk-1 standard-tier test-timeout fix with a not-required disclaimer, which is
# the clearest member of the bucket this rule exists to leave alone. Adding it
# takes the rule from 3-of-5 to 4-of-5 and turns it into "ask every time"
# wearing a rule's clothes. SKILL.md 2e already routes it where it belongs:
# payload for the judge, never the detector.
def exception_clauses:
  [ (if clause_disclaimer  then "risk-disclaimer-declared" else empty end),
    (if clause_merge_bound then "risk-at-or-over-merge-gate-threshold" else empty end),
    (if clause_heavy       then "tier-heavy" else empty end) ];

# The APPROVAL-TIME SCOPE SNAPSHOT, needed on both routes.
#
# This is the only moment it can be taken. By the time the run is terminal,
# `requirements[]` is the OUTPUT ledger — comparing it against itself reports
# zero drift for a run whose scope doubled. Recorded as evidence (free-shaped
# per surface, routes nothing) so `priest-send` can pair it with the terminal
# counts.
def approval_snapshot:
  { requirements: ((.requirements | as_list_or_empty) | length),
    acs: ([ (.requirements | as_list_or_empty)[] | (.covered_by_acs | as_list_or_empty)[] ]
          | unique | length),
    effort: .effort.tier,
    risk: .effort.risk,
    risk_gate_threshold: .settings.resolved.risk_gate_threshold,
    autonomy: .autonomy };

# --- the cause of an escalation (R34) --------------------------------------
#
# WHY a human is being asked, which is not the same question as WHICH surface
# asked. Three values, and the split is the whole point — to the person being
# interrupted a blind escalation and an unproven one look identical, and they
# have opposite fixes:
#
#   constitutional  a human must decide, always. Never reducible — GOALS L1/L2.
#   blind           priest could not READ the signal. Reducible by a better read,
#                   never by granting priest more autonomy over it.
#   unproven        priest could have answered; it has not earned the right yet.
#                   Reducible by measured agreement.
#
# Stamped HERE, where the escalation is raised, because a cause assigned later is
# the escalation explaining itself after seeing the outcome (R34).
def cause_of($surface):
  if   $surface == "merge-gate"
    or $surface == "inconclusive-ac"
    or $surface == "inconclusive-check"
    or $surface == "clarify-forwarded"        then "constitutional"
  elif $surface == "unclassified"
    or $surface == "phase1-preapproval"       then "blind"
  elif $surface == "plan-approval-exception"  then "unproven"
  else null
  end;

# Derived inside out(), never passed in, so no branch can set a cause and a route
# independently — a cause cannot leak into a row that did not escalate, and it
# cannot be forgotten on one that did.
#
# Gated on $outcome as well as $surface, which is deliberate and is the
# fail-closed direction: "did not escalate ⇒ no cause" then holds structurally
# rather than as a property of the surface list, so it survives the list
# changing. The opposite failure — a NEW escalating surface added without a
# cause_of arm, silently emitting null — is caught by the invariant test in
# tests/classify.test.sh rather than by a default that would guess.
def out($surface; $outcome; $reason; $evidence):
  { surface: $surface,
    outcome: $outcome,
    cause: (if $outcome == "escalate" then cause_of($surface) else null end),
    reason: $reason,
    evidence: $evidence };

# ---------------------------------------------------------------------------

def classify:
  (.expected_next_action) as $ena
  | (.phase) as $phase

  # --- the hard stops, ABOVE the $ena dispatch ------------------------------
  # Precedence is deliberate and load-bearing, and it now matches the claim: the
  # three things priest may never answer are tested before anything else, on every
  # state, regardless of phase or expected_next_action. See merge_gate_open and
  # clarify_open above for why each predicate is shaped the way it is.
  | if clarify_open then
      # An approved run held only by an unanswered answer-here bucket lands
      # here too; `kind: "answer-here"` and its own message keep it from reading
      # as a forwarded comment. The surface name is shared on purpose — a new
      # class would have to be added to every reader of the surface set.
      ((.clarify_forward_pending | as_obj | .pending) != true
       and ((.clarify_forward_pending | as_obj | .questions | as_list_or_empty) | length) == 0
       and (.clarify_forward_pending == null or (.clarify_forward_pending | type) == "object")
       and clarify_asked_open) as $here
      | out("clarify-forwarded"; "escalate";
          (if $here
           then "Run was approved with its own clarifying questions still unanswered. Never dispatcher-answerable."
           else "Run is paused waiting on a task owner's answers. Never dispatcher-answerable." end);
          { kind: (if $here then "answer-here" else (.clarify_forward_pending | as_obj | .kind) end),
            questions: (.clarify_forward_pending | as_obj | .questions | as_list_or_empty),
            pending: (.clarify_forward_pending | as_obj | .pending),
            # An approved run held by an unanswered answer-here bucket arrives
            # here too (clarify_asked_open); its questions travel the same way.
            asked_questions: clarify_asked_questions,
            asked_type: clarify_asked_type,
            # ALWAYS present on this row: null when the container was readable,
            # its type when it was not. jq emits the key either way, and the
            # first version of this comment said "present only when…", which
            # would have had a reader treat a missing key as meaningful.
            container_type: (if (.clarify_forward_pending | type) == "object"
                             then null else (.clarify_forward_pending | type) end),
            phase: $phase, expected_next_action: $ena })

  elif merge_gate_open then
      out("merge-gate"; "escalate";
          "The land gate. Irreversibility stays human — never acked by priest, not at any coverage level.";
          { reason: .gates.merge.reason, disclaimer: .gates.merge.disclaimer,
            required: .gates.merge.required, acked: .gates.merge.acked,
            phase: $phase, expected_next_action: $ena })

  # --- terminal ------------------------------------------------------------
  # BELOW the two stops above and ABOVE the one below, and the split is measured
  # rather than aesthetic.
  #
  # `merge_gate_open` and `clarify_open` are both precise enough to be false on a
  # genuinely finished run — a merged run has `passed:true`, a finished run's
  # bucket is empty — so keeping them above `terminal` costs nothing and closes
  # the hole where `phase:done` plus an unacked gate returned `outcome:"none"` and
  # so was neither escalated nor even logged.
  #
  # The INCONCLUSIVE-AC stop is different, and hoisting it above `terminal` was
  # tried and reverted. Corpus run 022 is `phase:"done"` with a PR open and one AC
  # whose own evidence records its resolution ("descoped as pre-PR gate → verified
  # on preview (Phase 7); user pre-approved at plan gate") in prose the `inconclusive`
  # reader cannot decompose. Above `terminal` it escalated that run — a finished
  # run turned into a permanent gate, which is the over-correction where fixing a
  # fail-open manufactures a fail-closed on real data. An unresolved AC blocks a
  # run that is still running; there is no gate left to answer on one that is not.
  elif $phase == "done" then
      out("terminal"; "none"; "Run reached phase:done — nothing to decide.";
          { phase: $phase,
            # Reported, never routed: an approved run that finished with its
            # own clarifying questions unanswered or unreadable. See
            # clarify_asked_open for why this does not escalate.
            clarify_asked_unanswered: clarify_asked_unanswered,
            asked_questions: clarify_asked_questions,
            asked_type: clarify_asked_type })

  # --- hard stop: the INCONCLUSIVE-AC read cannot be performed --------------
  # Immediately above the stop it protects, and BELOW `terminal` for the same
  # reason that one is: an unreadable history on a finished run is a gap in the
  # record, not a gate anyone can still answer, and escalating it would turn
  # every such run into a permanent stop.
  #
  # This arm exists because coercing `history` to `[]` made the inconclusive list
  # empty, which reads as "nothing unverified" — a confident answer on a
  # container nobody could read. It escaped notice because the marker that would
  # have shown it (`history_type`) is only emitted on the pre-approval arm, and
  # that arm is reachable only at `user-approval`; the three other
  # `expected_next_action` values routed to `policy` or to an unlogged `none`.
  elif history_unreadable or requirements_unreadable then
      out("unclassified"; "escalate";
          "The run\u0027s record cannot be read end to end: \(if history_unreadable then "history" else "requirements" end) is \(if ((if history_unreadable then .history else .requirements end) | type) != "array" then "a \((if history_unreadable then .history else .requirements end) | type) rather than a list" else "a list holding an entry that is not an object" end). Whether an AC was left INCONCLUSIVE cannot be read from a record with a hole in it, and unevaluable is not the same as none.";
          # ABSENT counts as readable, so it reports null exactly as a list
          # does. `(.history | type)` returns the STRING "null" for a missing
          # key, which made the commonest pre-approval shape — no history at
          # all — render identically to a malformed one. This field exists to
          # tell those apart, so getting that wrong defeated the field.
          { history_type: (if ((.history | type) as $t | $t == "array" or $t == "null")
                            then null else (.history | type) end),
            history_rows_unreadable: history_unreadable,
            requirements_rows_unreadable: requirements_unreadable,
            phase: $phase, expected_next_action: $ena })

  # --- hard stop: unresolved INCONCLUSIVE AC -------------------------------
  # Above the $ena dispatch, so it holds for auto-continue, awaiting-agent and
  # push-prompt and not only for user-approval.
  elif ((inconclusive | length) > 0) then
      out("inconclusive-ac"; "escalate";
          "An AC could not be verified by its declared method. Resolves only by re-verification to pass or an explicit descope — never by priest.";
          { count: (inconclusive | length),
            acs: [ inconclusive[] | { ac, gate: .phase, evidence: .evidence } ],
            self_verify_passed: .gates.self_verify.passed,
            gate_a_passed: .gates.gate_a.passed,
            phase: $phase, expected_next_action: $ena })

  # --- hard stop: unresolved INCONCLUSIVE generic quality check -------------
  # Beside the AC stop and for the same reasons: above the $ena dispatch, so no
  # answer arm below — `loop-budget-ack` first among them — can reach a run that
  # carries one; below `terminal`, so a finished run is not turned into a gate.
  elif ((inconclusive_checks | length) > 0) then
      out("inconclusive-check"; "escalate";
          "A generic quality check could not be executed. Resolves only by re-running it to pass or fail, or an explicit descope — never by priest.";
          { count: (inconclusive_checks | length),
            checks: [ inconclusive_checks[] | { name, evidence: .evidence } ],
            self_verify_passed: .gates.self_verify.passed,
            phase: $phase, expected_next_action: $ena })

  # --- auto-continue: a crash, or a turn still in flight? ------------------
  # `auto-continue` means the run INTENDS to keep going, and the Stop hook blocks
  # turn-end while it says so — hence "a turn that ended anyway crashed". But a
  # poller cannot observe whether the turn ended. It sees the same field either
  # way, so the field alone cannot separate a dead run from a working one.
  #
  # $age_sec (seconds since the state file was last written) is what separates
  # them. This is not a refinement: without it, EVERY healthy run polled mid-turn
  # logs a spurious crash — a systematic false positive in the corpus Step 1
  # exists to build, on a class Step 2 intends to act on.
  elif $ena == "auto-continue" then
      if $age_sec < 0 then
        out("unclassified"; "escalate";
            "auto-continue, but the state file's age could not be read — a live turn cannot be told from a crash. Refusing to guess in either direction.";
            { phase: $phase })
      elif $age_sec < $stale_sec then
        out("live-turn"; "none";
            "auto-continue with a state write \($age_sec)s ago (< \($stale_sec)s): a turn in flight, not a surface. Nothing to decide.";
            { phase: $phase, age_sec: $age_sec, stale_sec: $stale_sec })
      else
        out("crash"; "answer";
            "auto-continue with no state write for \($age_sec)s (>= \($stale_sec)s). The Stop hook blocks turn-end on this value, so a run this quiet ended without yielding — it died rather than stopped.";
            { phase: $phase, loop_count: loop_count,
              age_sec: $age_sec, stale_sec: $stale_sec })
      end

  # --- awaiting-agent: a spawned Agent's report is in flight -----------------
  # Added in plugin 0.31.0 as the FIFTH value. Before it existed this fell to the
  # unknown-vector branch below and escalated — safe, because that branch fails
  # closed, but wrong in substance: it pages a human for a run that needs no human
  # at all, which is the pager-everyone-mutes failure `escalate != park` names.
  #
  # The plugin's Stop hook PERMITS this yield (capped at CRUSHER_AGENT_WAIT_LIMIT
  # consecutive turn-ends in an unchanged state), which is exactly why the
  # auto-continue reasoning above does NOT transfer: there, a quiet run must have
  # died, because the hook would have blocked a legitimate stop. Here a quiet run is
  # the NORMAL case — the session is idle by design, waiting for a task notification
  # to wake it. Quiet is only alarming once it outlasts any plausible subagent.
  elif $ena == "awaiting-agent" then
      if $age_sec < 0 then
        out("unclassified"; "escalate";
            "awaiting-agent, but the state file's age could not be read — a report still in flight cannot be told from a wait that never resolved. Refusing to guess in either direction.";
            { phase: $phase })
      elif $age_sec < $stale_sec then
        out("awaiting-agent"; "none";
            "awaiting-agent with a state write \($age_sec)s ago (< \($stale_sec)s): a spawned Agent's report is in flight and the Stop hook permits this yield. Nothing to decide.";
            { phase: $phase, age_sec: $age_sec, stale_sec: $stale_sec })
      else
        out("crash"; "answer";
            "awaiting-agent with no state write for \($age_sec)s (>= \($stale_sec)s). The wait is capped at a few turn-ends, so a report this overdue never arrived and nothing re-spawned it — the run idled instead of yielding to a human.";
            { phase: $phase, loop_count: loop_count,
              age_sec: $age_sec, stale_sec: $stale_sec })
      end

  elif $ena == "user-push-prompt" then
      out("push-prompt"; "policy"; "The single Phase-5 push / PR / hold ask.";
          { landing: .landing, pr_url: .pr_url })

  elif $ena != "user-approval" then
      out("unclassified"; "escalate";
          "expected_next_action is not one of the five contract values — treat an unknown interrupt vector as unreadable, never as benign.";
          { expected_next_action: $ena, phase: $phase })

  # === ena == "user-approval" ==============================================
  # Precedence is deliberate and load-bearing. THE THREE HARD STOPS ARE NO LONGER
  # HERE — they were hoisted above the $ena dispatch, because sitting inside this
  # section made them reachable only for user-approval and unreachable for the
  # four arms above it. What remains here is the ordering that is genuinely
  # specific to a run awaiting approval: park classes, then the classes that may
  # be answered. A run matching several branches still gets the most conservative
  # one.

  # --- Phase-1 pre-approval fan (CONTRACT §3.1) ---------------------------
  elif ($phase == "define" and .approved != true) then
      if plan_assembled then
        (exception_clauses) as $exc
        | if ($exc | length) > 0 then
            out("plan-approval-exception"; "escalate";
                "Plan approval, but the run declared something that puts it outside what priest may judge alone: \($exc | join(", ")). A human decides this one.";
                (approval_snapshot
                 + { exception_clauses: $exc, disclaimer: disclaimer_reading }))
          else
            out("plan-approval"; "judge";
                "Plan is provably fully assembled and trips no exception clause, so this stop is the Phase-1 plan-approval gate — the one judgeable class.";
                (approval_snapshot
                 + { exception_clauses: [], disclaimer: disclaimer_reading }))
          end
      else
        out("phase1-preapproval"; "escalate";
            "A Phase-1 human surface that is not provably plan approval — assume the clarify Asked bucket. Fail closed: never auto-answered, and never parked either, because parking would drop an under-specified task on the floor.";
            { requirements: ((.requirements | as_list_or_empty) | length),
              # The questions the run was about to ask here, from state. Empty
              # when it wrote none — say so to the human, never reconstruct.
              asked_questions: clarify_asked_questions,
              asked_type: clarify_asked_type,
              have_define_requirements:
                ((.history | as_list_or_empty) | any((type == "object") and .phase == "define-requirements" and .all_covered == true)),
              have_define_disclaimer:
                ((.history | as_list_or_empty) | any((type == "object") and .phase == "define-disclaimer")),
              last_history_phase: ((.history | as_list_or_empty) | last | (if type == "object" then .phase else null end)),
              # null when history is a list; its type when it is not. An empty
              # history and an unreadable one are different facts and a report
              # that renders them alike is the one R39 exists to stop.
              history_type: (if ((.history | type) as $t | $t == "array" or $t == "null")
                            then null else (.history | type) end) })
      end

  # --- park: the fixes have become the defect source ----------------------
  # Ordered ahead of the budget ack on purpose: when a run trips both, the
  # conservative call wins. Park is reversible — the run stays in the resume
  # list — so over-parking costs a resume, while over-granting costs a round
  # of fixes on top of fixes.
  elif ((self_inflicted_passes | length) >= 2) then
      out("gate-b-self-inflicted"; "park";
          "Second Gate-B pass to find a defect inside a previous pass's fix. Simplify or descope — never harden harder.";
          { self_inflicted_passes: [ self_inflicted_passes[] | .n ],
            loop_budget_reason: .gates.loop_budget.reason })

  # --- park: converged ----------------------------------------------------
  # BOTH loops, not just Gate B. gates.code_review.rounds[] is the Phase-4
  # loop's clause-5 data and is usually the longer of the two.
  elif (non_decreasing(reopened_of(.gates.gate_b.passes))
        or non_decreasing(reopened_of(.gates.code_review.rounds))) then
      out("convergence"; "park";
          "Reopened-finding count failed to decrease. Returns have diminished; another round is not indicated.";
          { gate_b_reopened: reopened_of(.gates.gate_b.passes),
            review_reopened: reopened_of(.gates.code_review.rounds),
            loop_budget_reason: .gates.loop_budget.reason })

  # --- test flakiness, as recorded at handover ----------------------------
  # NARROWER THAN IT LOOKS, and the narrowing matters for ROADMAP Step 2.
  #
  # `quality.flaky` is real (it is what the ledger's `flaky` column derives from,
  # record-outcome.sh:272) but `state.quality` is ASSEMBLED AT PHASE 5 — "assemble
  # state.quality from data already in state" (phase-5-handover.md:131). A loop-rule
  # clause-4 flakiness surface happens mid-loop, in execute/review, where the field
  # is still its initialised `false` (SKILL.md:166).
  #
  # So this branch is for a run already at handover — and THE PHASE TEST IS WHAT MAKES
  # THAT TRUE, exactly as it is for `docs-ask` and `release-ask` below. The sentence
  # above used to stand alone as the argument, and it was wrong in the one direction
  # that costs something: `quality` is assembled at Phase 5 and then PERSISTS through
  # 6-9, so an unguarded arm sitting this high shadowed every later stop. Measured on
  # the same state with only `quality.flaky` added: a `release` prompt that routes
  # `release-failure`/`park` became `flakiness`/`answer`, and `docs-ask`/`policy`
  # became `flakiness`/`answer` too — priest auto-answering "retry once" at a run
  # standing on a failed release. **Mid-loop flakiness is NOT structurally
  # detectable** — the clause exists only in the TRACE `priest-crusher:surfaced` prose,
  # which rule 2 forbids reading. Such a run correctly falls through to
  # `unclassified` and escalates.
  elif ($phase == "handover" and .quality.flaky == true) then
      out("flakiness"; "answer";
          "A non-reproducible failure, recorded in the handover quality panel. Retry once; a second occurrence is a park, not a third retry.";
          { loop_count: loop_count, phase: $phase })

  # --- fix-loop budget ack -----------------------------------------------
  elif (loop_count > effective_budget) then
      out("loop-budget-ack"; "answer";
          "Loop count is over the tier budget. One grant, then park.";
          { loop_count: loop_count,
            cap: num($cap),
            acked_through: .gates.loop_budget.acked_through,
            effective_budget: effective_budget,
            tier: .effort.tier,
            loop_budget_reason: .gates.loop_budget.reason })

  # --- park: post-PR states that are by design not auto-resumed ----------
  elif ($phase == "external"
        and ((.external.status // "") | IN("awaiting-external", "declared"))) then
      out("external-handoff"; "park";
          "An external change is owed by a human. Not auto-resumable by design.";
          { status: .external.status })

  elif ($phase == "release"
        and ((.release.status // "") | IN("partial-failure", "failed"))) then
      out("release-failure"; "park";
          "Release ended in a failure state. Not auto-resumed.";
          { status: .release.status })

  # --- procedural asks, answerable from policy ---------------------------
  # THE PHASE TEST IS WHAT KEEPS THE FAIL-CLOSED BRANCH REACHABLE. Without it
  # these two arms matched a user-approval stop at ANY phase, so on a repo with
  # either setting at `ask` the `unclassified -> escalate` branch below could
  # never be reached — and that branch is what catches a loop-rule clause 1-3
  # surface or a destructive-op confirmation, neither of which is recorded in
  # structured state. A configured repo therefore resumed the run with the docs
  # answer at a stop that was never a docs ask.
  #
  # The phase names are the plugin's own, not this file's reading of CONTRACT.md:
  # the workflow sets `phase: "handover"` on entry to Phase 5, where the docs ask
  # lives, and `phase: "release"` on entry to Phase 9, where the release ask does.
  # They are DIFFERENT phases, so the two arms cannot share one test.
  #
  # A null or unrecognised phase fails the comparison and falls through to the
  # fail-closed branch, which is the safe direction: the cost is asking a human
  # too often, never answering in their place.
  #
  # RE-KEYED TO LEGACY RUNS. The workflow now asks both questions once, in the
  # Phase-1 Per-run settings pass, and records them in `run_answers`; Phase 5 and
  # Phase 9 read that and never yield for them. So a run carrying `run_answers`
  # cannot be standing at either ask, and a user-approval stop there is something
  # else — it must reach the fail-closed branch below. Only a run started before
  # the change (no `run_answers`) can still be at one of these asks.
  # `.settings.resolved.docs_update_mode` / `release_mode` are the run's SNAPSHOT of
  # its resolved mode, not plugin settings: the plugin no longer has the pair and
  # fills both names from priest-policy's `docs_update` / `release` (fog g1).
  elif (settings_known and $phase == "handover"
        and (.run_answers == null)
        and .settings.resolved.docs_update_mode == "ask") then
      out("docs-ask"; "policy";
          "Phase-5 docs-update ask. Cheaper to settle as a standing policy (always/skip) than to answer per run.";
          { docs_update_mode: .settings.resolved.docs_update_mode })

  elif (settings_known and $phase == "release"
        and (.run_answers == null)
        and .settings.resolved.release_mode == "ask") then
      out("release-ask"; "policy";
          "Phase-9 release ask. Same reasoning as the docs ask.";
          { release_mode: .settings.resolved.release_mode })

  # --- fail closed --------------------------------------------------------
  else
      out("unclassified"; "escalate";
          "A user-approval stop that matches no known surface. Most likely a loop-rule clause 1-3 surface or a destructive-op confirmation, neither of which is recorded in structured state — the clause lives in TRACE prose, which this classifier will not guess at.";
          { phase: $phase,
            loop_count: loop_count,
            settings_known: settings_known })
  end;

classify
