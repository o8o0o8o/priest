# progress.jq — where one priest-crusher run currently stands, as one row.
#
# WHAT THIS IS FOR. `priest-pending` answers "is a human blocked?" and
# `priest-analyze` answers "how did that run go?". Neither answers the question
# somebody watching a live run actually has, which is "where is it now, and is it
# still moving". This module is that reading, and it is deliberately a reading
# rather than a score: every field below is a position or a count, and nothing
# here ranks a run against another one.
#
# WHY THIS IS A SEPARATE MODULE AND NOT INLINE IN bin/. Every fact it needs is priest-crusher-shaped — the
# phase ladder and its ORDER, `gates.code_review.rounds`, `gates.gate_b.passes`,
# `gates.loop_budget.acked_through`, `effort.tier`, and the run-clock sidecar's
# field names. That is plugin knowledge, and CLAUDE.md names putting it in `lib/`
# or `bin/` as the design smell to watch for. Another adapter answers with its
# own module, or has none and contributes no rows.
#
# THE INPUT IS A DOCUMENT, NOT A SET OF GLOBALS:
#
#   { state:     <the parsed STATE.json>,
#     clock:     <the parsed .run-clock.json sidecar, or null>,
#     mtime:     <epoch seconds of the STATE.json file>,
#     stale_sec: <how far the clock may lag the state file before it is not believed> }
#
# Globals would have been shorter and are wrong here: `priest_adapter_module`
# probes a module by REFERENCING its exported defs under `jq -n`, with no
# `--argjson` in sight, so a def that reads `$clock` fails to compile during the
# probe and the adapter reads as broken. Taking the whole context as input keeps
# every def arity-0 and therefore probeable, which is the only way the probe is
# a real check rather than a formality.
#
# ─────────────────────────────────────────────────────────────────────────────
# THE THREE THINGS THIS MODULE REFUSES TO DO, each of which is the reason a
# progress display goes from useful to actively misleading.
#
# 1. IT NEVER TURNS AN ABSENCE INTO A VALUE. A missing `phase` is not "define".
#    A missing `rounds[]` is not "0 rounds". A missing `effort.tier` is not
#    "standard". Every one of those defaults is plausible, which is exactly what
#    makes it dangerous: the reader cannot tell the guess from the reading. So
#    absent is `null` all the way out, and the renderer says so in words.
#
# 2. IT NEVER CONFUSES "HAS NOT HAPPENED YET" WITH "WAS NOT WRITTEN DOWN". An
#    empty `rounds[]` on a run at `execute` means review has not run. The same
#    empty array on a run at `handover` means review ran and recorded nothing —
#    the run cannot have reached handover otherwise. Reporting the second as the
#    first is a false quiet: it claims a future for a phase that is already past.
#    A third state sits beside those two and is not the same as either: an array
#    that is ABSENT, or present but not an array at all, is `unknown` — nobody
#    wrote the counter down, which is not a claim about the phase.
#
#    Measured over the frozen corpus, and stated with its population because the
#    first version of this comment got it wrong: ONE run is at `done` with an
#    empty `rounds[]` and exercises `not-recorded`; TWENTY-FOUR have no usable
#    array (twenty-three absent, one carrying a stray number) and are `unknown`.
#    The earlier claim here — two runs at `handover`/`preview` with an empty
#    array — was an artifact of a survey that wrote `(… | length) // 0`, which
#    collapses ABSENT into EMPTY: the exact distinction this def exists to draw.
#
# 3. IT NEVER CAPS THE BAR AT 100%. A run that has burned three times its own
#    estimate is the single most useful thing this display can tell anyone, and
#    a bar that fills up and stops tells them the opposite — that the run is
#    merely "done-ish". Over-estimate renders as a real percentage above 100.
#
# WHY THE BAR IS WITHHELD RATHER THAN ZEROED. The run clock is a hook-stamped
# sidecar, and the plugin's own `hooks/lib/run-clock.sh` records two ways it goes
# wrong: it can stop refreshing partway through a run (one corpus run rejects a
# 131-minute reading as "a plausible-looking undercount of roughly half the run")
# and it is wall-clock, so an overnight run measures the night. A reader also may
# not stamp it — stamping is a write, and priest never writes inside a run — so
# what it reports is a LOWER BOUND on elapsed, never the elapsed time. When the
# reading cannot be believed the answer is a withheld bar with a named reason,
# because a bar sitting at 0% is a claim that no time has passed.

def _LADDER_CORE: ["define", "execute", "self-verify", "gate-a", "review", "gate-b", "handover"];

# Each post-PR phase paired with the state object that records it. The pairing is
# stated rather than derived because deriving it is wrong in general: `review` is
# recorded under `gates.code_review`, so no transformation of a phase name yields
# its state key. It happened to hold for these four, and that coincidence made the
# names un-renameable — rename one and the lookup missed silently, the tail stopped
# being detected, and the ladder length stopped varying.
#
# tests/phase-enum-ratchet.test.sh (deleted) counted the distinct phase names per def and
# treats >= 6 as an enumeration, failing when it finds more than one under lib/.
# This def holds 5 — bot-review, review (from bot_review), preview, external,
# release — so a fifth pair can push it over. That is the loud failure to want, not
# a reason to split the def in two.
def _TAIL_MAP: [ { phase: "bot-review", state: "bot_review" },
                 { phase: "preview",    state: "preview"    },
                 { phase: "external",   state: "external"   },
                 { phase: "release",    state: "release"    } ];
def _TAIL: [ _TAIL_MAP[].phase ];

# The rungs the two bounded loops belong to, held as POSITIONS rather than names.
# _empty_reason places a loop by comparing the run's position against its rung, so
# a name that has drifted off the ladder makes every loop read "unknown" instead of
# telling not-yet-run from not-recorded. Positions cannot drift that way — but they
# do mean reordering _LADDER_CORE changes which gate these describe, so
# tests/progress.test.sh pins both indices.
def _REVIEW_RUNG: _LADDER_CORE[4];
def _GATE_B_RUNG: _LADDER_CORE[5];

def _st:        .state;
def _clk:       .clock;
def _mtime:     (.mtime     | if type == "number" then . else null end);
def _stale_sec: (.stale_sec | if type == "number" then . else 600 end);

def _num:  if type == "number" then . else null end;
def _str:  if type == "string" and length > 0 then . else null end;
def _list: if type == "array"  then . else null end;

# A post-PR stage earns a rung only when the run actually entered it: its phase
# object is non-null, or the run is standing in it right now. This is what makes
# the ladder LENGTH vary between runs — and therefore why the position is
# rendered as "6 of 8" and never as a percentage. A denominator that grows by
# three when a run opens a PR is not a denominator.
def _tail_entered:
  _st as $s
  | [ _TAIL_MAP[] | select( ($s[.state] != null) or ($s.phase == .phase) ) | .phase ];

def progress_ladder: _LADDER_CORE + _tail_entered + ["done"];

# The phase vocabulary: every value `state.phase` may legally hold. Derived from
# the ladder rather than declared beside it, so a phase that exists is necessarily
# one `progress_ladder` can report -- there is no way to add one here without
# adding it to _LADDER_CORE or _TAIL first.
#
# `done` is appended rather than laddered because the two defs answer different
# questions: the ladder is HOW FAR ALONG a run is, and a terminal state is not a
# rung on it. This is the same shape as progress_ladder above, with one
# difference -- the full _TAIL, where progress_ladder uses the per-run filtered
# _tail_entered. So _VOCABULARY is a fixed 12 while progress_ladder's length
# varies by run, and the two are NOT equal for a run that has not entered every
# tail phase.
#
# No longer held by any test (the ratchet was deleted). It bound the prose declarations of
# this list to it. A phase added here and nowhere else fails that check.
#
# No path outside lib/ is named here on purpose: this module reads plugin-shaped
# FIELD NAMES and never spells a plugin PATH, which is what keeps it clear of
# tests/plugin-knowledge.test.sh (deleted). That ratchet caught an earlier draft of this very
# comment for naming one.
def _VOCABULARY: _LADDER_CORE + _TAIL + ["done"];

def _phase: _st.phase | _str;
def _idx($p): progress_ladder | index($p);
def _here: _phase as $p | if $p == null then null else _idx($p) end;

# Which side of the current position a phase sits on. `null` when the run's own
# phase is unreadable or is not a rung we know — an unknown position cannot
# support a claim about what is past.
def _empty_reason($self_phase):
  _here as $h
  | if $h == null then "unknown"
    elif $h <= _idx($self_phase) then "not-yet-run"
    else "not-recorded"
    end;

def _loop($arr; $self_phase):
  ($arr | _list) as $a
  | if $a == null           then { state: "unknown",                 n: null,       last: null }
    elif ($a | length) > 0  then { state: "counted",                 n: ($a|length), last: $a[-1] }
    else                         { state: _empty_reason($self_phase), n: 0,          last: null }
    end;

# A denominator only when a human granted one. `acked_through` is 0 on most runs,
# and "3 rounds of 0" reads as a bound that was exceeded rather than one that was
# never set.
def _budget:
  (_st.gates.loop_budget.acked_through | _num) as $b
  | if $b != null and $b > 0 then $b else null end;

# CONTRACT §231 — the second pass to find a defect inside a previous pass's fix
# is a stop signal, because the fixes have become the defect source. Null rather
# than false when there are no passes to look at: no passes is not evidence of
# absence.
def _self_inflicted_stop:
  (_st.gates.gate_b.passes | _list) as $p
  | if $p == null then null
    else ([ $p[] | select(.self_inflicted == true) ] | length) >= 2
    end;

# Carried and labelled by the renderer, never used as a position. Across the
# frozen corpus `requirements[]` is all-pending or all-done and almost never in
# between: it fills at handover, so a run at gate-b with every requirement
# pending is normal and a bar drawn over it would read 0% for the whole run.
def _reqs:
  (_st.requirements | _list) as $r
  | if $r == null then { done: null, total: null }
    else { done: ([ $r[] | select(.status == "done") ] | length), total: ($r | length) }
    end;

def _iso_secs: _str as $s | if $s == null then null else (try ($s | fromdateiso8601) catch null) end;

def _elapsed_min:
  _clk as $c
  | if ($c | type) != "object" then null
    else ($c.created_at | _iso_secs) as $a | ($c.updated_at | _iso_secs) as $b
    | if $a == null or $b == null then null else (($b - $a) / 60) end
    end;

def _estimate_min: _st.estimate.duration_min | _num;

# A SPAN EXISTS is not the same claim as A SPAN IS THIS RUN'S. What matters is
# not which reason `_bar` gave — a reason does not partition the span cleanly, and
# an earlier version of this comment claimed it did. `clock-from-another-run` is
# reported ahead of the null test, so it covers both a foreign clock with readable
# timestamps and one with unreadable ones, and `no-clock` covers the rest of the
# null cases. What partitions cleanly is the question this def asks directly:
#
#   the span is this run's and not negative   -> a real lower bound. The clock may
#       lag, or there may be no estimate to divide it by; a lag is exactly what a
#       stated LOWER bound already allows for, and `no-estimate` is the case where
#       the elapsed figure is the only one there is.
#   anything else                             -> not a bound on anything about this
#       row. A foreign clock measures a different run, a backwards span measures
#       nothing, and an absent one measures nothing.
#
# So this is not `_elapsed_min != null`. That predicate rendered `at least 500m
# elapsed` for a run two minutes old whose folder held an earlier run's sidecar,
# and `at least -30m elapsed` for a clock that spans backwards. `_bar` tests the
# identity BEFORE the span for this very reason; the elapsed cell has to make the
# same test rather than inherit the span the test was there to reject.
def _elapsed_is_bound:
  _clk as $c
  | ($c | type) == "object"
    and ($c.base == null or (_st.base | _str) == null or $c.base == _st.base)
    and (_elapsed_min != null) and (_elapsed_min >= 0);

# The order of these tests is the order in which a reason stops being worth
# reporting: a clock belonging to a different run tells you nothing about this
# one, so it is checked before the span it would otherwise contribute.
def _bar:
  _clk as $c
  | _elapsed_min as $e
  | _estimate_min as $est
  | ($c.updated_at | _iso_secs) as $u
  | _mtime as $m
  | (if ($c | type) != "object" then "no-clock"
     elif ($c.base != null and (_st.base | _str) != null and $c.base != _st.base) then "clock-from-another-run"
     elif $e == null then "no-clock"
     elif $e < 0 then "negative-span"
     # An unknown state mtime cannot clear the freshness test, only fail to run
     # it. Treating it as a pass would render a bar whose staleness was never
     # checked, which is indistinguishable from one that was checked and found
     # fresh — the exact substitution this module refuses to make.
     #
     # Only $m is tested. A null $u would already have made $e null above, so a
     # `$u == null` arm here would be unreachable — and an unreachable arm in a
     # guard reads as a handled case, which is worse than no arm at all.
     elif $m == null then "freshness-unknown"
     elif ($m - $u) > _stale_sec then "clock-behind-state"
     elif $est == null or $est <= 0 then "no-estimate"
     else null
     end) as $why
  | if $why == null
    then { state: "shown", pct: (($e / $est) * 100 | round), withheld_reason: null }
    else { state: "withheld", pct: null, withheld_reason: $why }
    end;

# The run clock is a priest-crusher sidecar, so its NAME is the adapter's to state. The
# driver has to read the file before it can hand anything to `progress_row`, so it
# asks for the name first — which is why this is arity-0 and usable under `jq -n`.
def progress_clock_file: ".run-clock.json";

# The words a human reads for "where is this run waiting", rendered HERE because
# the vocabulary being rendered is priest-crusher's. `expected_next_action` and its four
# values are named in this adapter's own ADAPTER.md as obligation 3, so mapping
# them is plugin knowledge — and it used to sit in the neutral driver, in TWO
# places with different coverage, so a run held at the push prompt printed the
# bare field value in the tick and a sentence in the block. One string on the row
# cannot disagree with itself.
#
# THREE OUTCOMES, and they are deliberately not two:
#
#   known        -> the words for that state.
#   null/absent  -> "no next action recorded". This is a LEGITIMATE state — a run
#                   before approval or already terminal — not a gap.
#   unreadable   -> a value that is not a string at all names its TYPE, and one
#                   that is the empty string says so. Both are written values, so
#                   neither may borrow the absence wording.
#   unrecognised -> names the raw value it saw. A value this adapter does not know
#                   is a gap in THIS adapter's knowledge, most likely a plugin that
#                   moved ahead of it, and it must not be quietly rendered as one
#                   of the states above. Reporting a future value as "running" is
#                   the same defect as reporting an absent one as zero.
def progress_status:
  # The RAW value, deliberately — not `_str`. `_str` maps every non-string to
  # null, so reading it here made a number, a boolean, an array or an object
  # indistinguishable from an absent field: all four rendered "no next action
  # recorded". That is the exact defect the comment above forbids, on the axis
  # the comment did not name, and it was inside this function from the moment it
  # was written. Branch on the raw type first, then on the string.
  _st.expected_next_action as $raw
  | ($raw | _str) as $e
  | if   $e == "user-approval"    then "BLOCKED ON YOU"
    elif $e == "user-push-prompt" then "BLOCKED ON YOU — push prompt"
    elif $e == "awaiting-agent"   then "waiting on a subagent"
    elif $e == "auto-continue"    then "running"
    # Absent, or an explicit JSON null. The one legitimate absence.
    elif $raw == null then (if _phase == "done" then "done" else "no next action recorded" end)
    # Written, but not the kind of thing this field holds. Names the type, because
    # "what shape did it have" is the question a reader of this row would ask.
    elif ($raw | type) != "string" then "next action unreadable — expected a string, got \($raw | type)"
    # Written as the empty string. A value was recorded and it says nothing, which
    # is not the same as no value being recorded.
    elif $e == null then "next action recorded as an empty string"
    else "unrecognised next action: \($raw)"
    end;

# THE TOKEN SLOT, in the bar's own shape and for the bar's own reason. A run's
# token figure is read by a SEPARATE command, so this module never measures it —
# it is handed the reading (`.tokens` on the input document) and places it, the
# same way it is handed the clock sidecar rather than stamping one.
#
# The reading arrives already worded: `priest-tokens` names five reasons a figure
# is unreadable, so a reason is FORWARDED and never re-mapped here. Mapping it
# again would put a third copy of one vocabulary in a second file, and the copy is
# the one that goes stale.
#
# TWO strings this module authors, because the reader has no concept of either
# and they are not the same fact. Nothing read, because reading costs seconds per
# run and the board is left running under `watch` — versus asked for and not
# obtainable, which is what a missing or unrunnable reader is.
#
# They were one string in the first draft, and that told a user who had just
# passed `--tokens` to pass `--tokens`. The case is reachable rather than
# theoretical: this command and the reader are separate files, so any install
# carrying one without the other lands here.
def progress_tokens_not_read: "not read — pass --tokens";
def progress_tokens_unreadable: "--tokens was passed, but the reader could not be run";

# The two authored reasons, for a renderer that has to tell them from a forwarded
# one. Asked for by name so a rewording cannot silently change which branch a row
# takes.
def progress_tokens_own_reasons: [progress_tokens_not_read, progress_tokens_unreadable];

def progress_tokens:
  # `.tokens` and not `.tokens // null`: the alternative operator treats `false`
  # as empty, so it mapped the unreadable-reader sentinel straight back onto the
  # nothing-was-asked branch — the exact message this discrimination exists to
  # stop printing. An absent key is already null.
  .tokens as $t
  | if $t == null
    then { state: "withheld", figure: null, withheld_reason: progress_tokens_not_read }
    elif ($t | type) != "object"
    then { state: "withheld", figure: null, withheld_reason: progress_tokens_unreadable }
    elif $t.state == "shown" and ($t.figure | type) == "number"
    then { state: "shown", figure: $t.figure, withheld_reason: null }
    else { state: "withheld", figure: null,
           withheld_reason: ($t.withheld_reason | _str // "not measurable") }
    end;

def progress_row:
  {
    readable:  true,
    phase:     _phase,
    ladder:    progress_ladder,
    position:  (_here | if . == null then null else . + 1 end),
    total:     (progress_ladder | length),
    title:     (_st.title | _str),
    branch:    (_st.branch | _str),
    tier:      (_st.effort.tier | _str),
    difficulty: (_st.effort.difficulty | _num),
    risk:      (_st.effort.risk | _num),
    # `ena` stays raw and additive: a --json consumer reading the field keeps it.
    # `status` is the rendered form, and the only thing a renderer prints.
    ena:       (_st.expected_next_action | _str),
    status:    progress_status,

    # A LIST, not two named fields. priest-crusher happens to have exactly two bounded
    # loops; another plugin may have one, or five, or none, and a driver carrying
    # `review` and `gate_b` as row keys would have this plugin's shape baked into
    # the neutral layer. The driver renders whatever loops it is handed and knows
    # none of their names.
    loops: [
      ( _loop(_st.gates.code_review.rounds; _REVIEW_RUNG)
        + { label: _REVIEW_RUNG, unit_one: "round", unit_many: "rounds",
            budget: _budget, stop_signal: null } ),
      ( _loop(_st.gates.gate_b.passes; _GATE_B_RUNG)
        + { label: _GATE_B_RUNG, unit_one: "pass", unit_many: "passes",
            budget: null,
            stop_signal: (if _self_inflicted_stop == true
                          then "TWO self-inflicted passes — stop signal" else null end) } )
    ],

    merge: {
      required: (_st.gates.merge.required | if type == "boolean" then . else null end),
      acked:    (_st.gates.merge.acked    | if type == "boolean" then . else null end)
    },

    reqs: _reqs,

    estimate_min: _estimate_min,
    elapsed_min:  (_elapsed_min | if . == null then null else (. | floor) end),

    # NOT "an elapsed figure exists" — see `_elapsed_is_bound`. A reader may not
    # stamp the clock, so `updated_at` is as of the last turn that ended and the
    # figure is a lower bound; but a foreign or backwards clock is not a bound at
    # all, and this field is what a renderer keys the `at least` wording on.
    elapsed_is_lower_bound: _elapsed_is_bound,
    clock_sealed: (_clk.sealed | if type == "boolean" then . else null end),

    bar: _bar,
    tokens: progress_tokens
  };

# What the driver checks before trusting anything above. A state file that parses
# but carries no phase and no gates is not a run this module can place on a
# ladder, and saying so is better than placing it at rung 1.
def progress_evaluable:
  (_st | type) == "object" and ((_st.phase | _str) != null or (_st.gates | type) == "object");
