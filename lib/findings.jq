# findings.jq — priest-crusher's per-ITEM insight feed, defined once.
#
# WHAT THIS IS FOR. The run envelope already carries `followups: 12`,
# `deferred_findings: 3`, `reopened_total: 5`, `assumptions: 8`. Every one is a
# scalar, so a dashboard built on them can say how many issues a run produced and
# nothing whatever about what they were. 423 followups exist across the frozen
# corpus and no reader has ever seen one. This module turns those same arrays into
# one row per item, each marked with WHERE it came from and WHAT HAPPENED to it, so
# the count and the list are two views of a single extraction rather than two
# numbers that can disagree.
#
# WHY THIS IS A SEPARATE MODULE AND NOT INLINE IN bin/. Every path below is priest-crusher-shaped —
# `gates.code_review.deferred`, `followups[].source`, `assumptions[].kind`,
# `gates.gate_b.passes[].self_inflicted`. That is plugin knowledge, and CLAUDE.md
# names putting it in `lib/` or `bin/` as the design smell to watch for. Another
# adapter answers with its own extraction, or answers `findings_evaluable == false`
# and contributes no rows.
#
# WHAT IT DOES NOT DO, AND THIS IS THE LOAD-BEARING HALF.
#
# It does not judge, rank or score. A row is a record that a pass wrote something
# down, never a verdict on the run — the same SUGGEST-ONLY rule `observations.jq`
# carries (GOALS §F, R10). Nothing here decides, and no consumer may route on it.
#
# It does not distil. `kind` is derived from a structured field or from a literal
# string the plugin itself writes, never inferred from prose. LEDGER-SPEC §4.1:
# "a derivable mapping beats a judgement wherever one exists", and a judgement is
# not reproducible.
#
# ── THE VOCABULARY PROBLEM, MEASURED BEFORE IT WAS CODED ─────────────────────
#
# `history[].result` is NOT a closed enum. Measured over the 60-run frozen corpus:
# 1487 entries carrying 260+ distinct values, and the tail is free text —
# `110min/458000tok`, `round 2: 9 findings; <picture> design withdrawn after its
# premise measured false`, `unreliable-signal CORRECTED: naturalWidth is
# srcset-density-scaled`. Three values name a finding outright (`fail` 38, `drift`
# 10, `reopened` 21 = 69 entries) and dozens more plausibly do: `failed-syntax`,
# `blocker`, `blockers`, `reopen`, `reopened-then-fixed`, `incomplete`,
# `required-finding`, `unreliable-signal`.
#
# So an enumeration of this field is a losing game, and writing one anyway is the
# defect COST.md §5 records in this exact shape: "phase-keyed branches enumerate a
# plugin vocabulary partially", which passed its own review and was caught by the
# next round. This module therefore does NOT enumerate it. It matches the three
# named results and PUBLISHES ITS OWN READABILITY — `history` reports `seen` and
# `extracted` in `findings_sources`, so a reader sees 69 of 1487 and knows the rest
# is undecomposed rather than absent. That is R39's published-readability-rate rule
# applied at the point of extraction, and BLIND-SPOTS.md is where the field itself
# is recorded.
#
# The other five sources ARE closed-shape and were measured too, which is why they
# carry the feed:
#   followups[]                     407 entries: 403 objects {source, note, at}
#                                   plus 4 bare strings — see `_fu_obj`
#   gates.code_review.deferred[]     17 entries, 4 key sets, all bounded
#   assumptions[]                    84 entries, uniformly {at, kind, note}
#   checks[]                        573 entries, result is a closed 5-value enum
#   gates.gate_b.passes[]           `self_inflicted` where the entry carries it
#
# ── TEXT EXTRACTION: WHY EVERY FALLBACK TESTS LENGTH ─────────────────────────
#
# `.note // .finding` does NOT fall through when `.note` is `""`, because jq's only
# falsy values are `false` and `null` — `""` and `0` are truthy. That is three
# defects' worth of hard-won knowledge (LEDGER-SPEC "What Step 5 inherits"), and it
# is reachable HERE rather than parked: `bin/priest-harvest` could argue the frozen
# corpus holds 0 elements carrying both keys, and this module reads LIVE state where
# that argument evaporates. So `txt` below tests length explicitly, everywhere, and
# `//` is never used to choose between two text fields.
#
# `resolved: ""` is the same trap wearing the other hat: `if .resolved then` treats
# an empty string as RESOLVED. `has_txt` is what decides disposition, never
# truthiness.
#
# ── NO FLAG SHARES A FIELD WITH USER TEXT ────────────────────────────────────
#
# Six code-review rounds cleared the harvest and Gate B still found a sentinel
# travelling as the literal `__RESOLVED__` inside the same variable as a reviewer's
# free-text location — so a note whose location WAS that text lost a live finding
# while both invariants reported clean. Every marker below (`origin`, `kind`,
# `disposition`, `label`, `self_inflicted`) is its own key and none is ever encoded
# into `text` or parsed back out of it.

# ── containers ───────────────────────────────────────────────────────────────
# `// []` guards null and false and NOTHING ELSE, so a number reaches `to_entries`
# and dies. Not hypothetical: 1 of the 60 corpus runs writes
# `gates.code_review.rounds: 6` — a count where the schema says array — and the
# same class of write can reach any of the six containers below. Every one is read
# through `_arr`, so a malformed container contributes no rows and is reported as
# `seen: 0` rather than aborting the extraction mid-array and taking every later
# run's findings with it.
def _arr: if type == "array" then . else [] end;

# ── absence, and one definition of it ────────────────────────────────────────
# A string is text only if it survives trimming. Applied before every length test
# so a note of three spaces is an absence rather than a finding with no content.
def _s: if type == "string" then (sub("^[ \t\r\n]+"; "") | sub("[ \t\r\n]+$"; "")) else "" end;
def has_txt: (_s | length) > 0;

# First of a list of candidate values that actually carries text. Written as an
# explicit fold over `has_txt` rather than a chain of `//` — see the header.
def txt($cands): ([ $cands[] | select(has_txt) | _s ] | if length > 0 then .[0] else null end);

# A number, or null. `type == "number"` and not `!= null`: `!= null` admits every
# non-null type, and a string round number would sort above every integer in any
# later comparison — the same fail-open `observations.jq` documents on its two
# arithmetic clauses.
def num: if type == "number" then . else null end;

# ── anchors ──────────────────────────────────────────────────────────────────
# A path-and-line reference if one is present, else null. Deliberately NOT a
# best-effort path extractor: it matches a token carrying a slash or a dotted
# extension followed by an optional `:line`, and returns the FIRST one, because a
# note quoting three files has no single anchor and pretending otherwise would
# invent precision. Anything unmatched is null, which is what "not anchored"
# should read as.
# MATERIALISED INTO AN ARRAY, and the `g` flag is deliberately absent. Both halves
# of that are a bug this function already had: `match(re; "g")` emits ONE OUTPUT PER
# MATCH, and `match(re) as $m` binds each output separately, so every caller's row
# expression ran once per path mentioned in the note. Measured on one real run: 9
# followups produced 29 rows, all with `ordinal: 0`, and `extracted` exceeded `seen`
# — the one arithmetic that cannot be true. A fan-out inside a `def` is invisible at
# the call site, which is what made it worth a comment rather than a quiet fix.
def anchor_of($s):
  ($s | _s) as $t
  | if ($t | length) == 0 then null
    # THE EXTENSION MUST START WITH A LETTER. `[A-Za-z0-9]+` matched a digit, so
    # `a 3.5x speedup` yielded the anchor `3.5x` — a file path that does not exist,
    # attached to a finding, in a field a reader uses to locate the code. Verified:
    #   jq -n '"a 3.5x speedup" | [match(<old re>)] | .[0].string'  ->  "3.5x"
    # Every real extension in the corpus (.md .json .jq .sh .ts .tsx .js .yml)
    # begins with a letter, and requiring one costs nothing while ruling out every
    # `<digits>.<digits>` measurement in prose.
    else ([ $t | match("(?<p>[A-Za-z0-9_./-]*[A-Za-z0-9_-]+\\.[A-Za-z][A-Za-z0-9]*|[A-Za-z0-9_.-]+/[A-Za-z0-9_./-]+)(?<l>:[0-9]+)?") ]
           | if length > 0 then .[0] else null end) as $m
         | if $m == null then null
           else ([ $m.captures[] | select(.name == "p") | .string ] | if length > 0 then .[0] else null end) as $p
                | ([ $m.captures[] | select(.name == "l") | (.string // "") ] | if length > 0 then .[0] else "" end) as $l
                | if $p == null then null else ($p + $l) end
           end
    end;

# ── round and phase, out of a `source` string ────────────────────────────────
# Measured source values: `code-review`, `gate-b`, `gate-a`, `plan`, `docs`,
# `define`, `critique`, `self-verify`, plus suffixed forms `code-review-r3`,
# `code-review-round-8`, `gate-b-pass-2`, `gate-b-adversarial`.
#
# The round is read from the suffix ONLY when it is numeric, and the phase is the
# stem with that numeric suffix removed. `gate-b-adversarial` therefore keeps its
# whole string as the phase and reports no round, rather than having `adversarial`
# silently dropped to make it look like a plain `gate-b`.
def round_of($s):
  ($s | _s) as $t
  | if ($t | test("-(r|round|pass)-?([0-9]+)$")) then ($t | capture("-(r|round|pass)-?(?<n>[0-9]+)$").n | tonumber) else null end;
def phase_of($s):
  ($s | _s) as $t
  | if ($t | length) == 0 then null
    elif ($t | test("-(r|round|pass)-?([0-9]+)$")) then ($t | sub("-(r|round|pass)-?[0-9]+$"; ""))
    else $t end;

# ── caught_by: the gate that FIRST caught a finding ─────────────────────────
# Read from the entry's own `caught_by` key and nothing else. The plugin writes it
# once, when the finding is first recorded (state-schema.md, "First-catching
# gate"), so it survives a later park or re-label that rewrites `source`. It is
# NOT derived from `source` or `phase`: those say where an item was LAST handled,
# and reading them as the first catch would credit whichever gate parked it.
# A value outside the vocabulary is null, which the report counts as
# unattributed — never as a new gate and never as a zero for a real one.
def catch_gates: ["self-verify", "gate-a", "code-review", "security-review", "gate-b", "bot-review", "preview"];
def caught_by_of($v):
  ($v | if type == "object" then .caught_by else null end | _s) as $g
  | if ($g | IN(catch_gates[])) then $g else null end;

# ── kind: derived, never judged ──────────────────────────────────────────────
# TWO derivations only, and both are the ones `bin/priest-harvest` already makes
# for the same reason (LEDGER-SPEC §4.1) — a literal string the plugin writes, not
# a reading of what the prose means:
#   text carrying `weakly-satisfied`  ->  test-gap
#   a history entry with result drift ->  drift
# Everything else takes the kind of its SOURCE, which is a structural fact.
# NEGATED MENTIONS ARE EXCLUDED. A bare `test("weakly-satisfied")` fires on
# "this is not weakly-satisfied at all" and on "no longer weakly-satisfied" —
# turning a resolved or denied gap into a `test-gap` row, which is the same
# partial-enumeration defect as reading meaning out of prose. The negations are
# enumerated rather than parsed, and the list is deliberately short: this is a
# literal-string derivation (LEDGER-SPEC §4.1), not a reading of what the prose
# means, and a longer list would be the second thing pretending to be the first.
#
# An unmatched shape keeps the kind of its SOURCE, which is a structural fact —
# so a miss here loses a refinement, never a row.
def kind_of($text; $default):
  if ($text | type) == "string"
     and ($text | test("weakly-satisfied"))
     and (($text | test("(not|never|no longer|isn.t|wasn.t|nothing)[^.]{0,24}weakly-satisfied")) | not)
  then "test-gap" else $default end;

# ── the sources, each mapped to rows ─────────────────────────────────────────
# `ordinal` is the index within the source array and is part of the row's identity
# (the sender keys on `origin:ordinal`), so the arrays must be append-only for a
# resend to update rather than duplicate. They are, in every run measured — the
# plugin appends a followup and never rewrites the list. The failure mode if that
# ever changes is a re-keyed row, which shows up as a duplicate on the page rather
# than as a silent overwrite, and is the direction worth failing in.

# A BARE STRING IS A REAL ENTRY, and this guard is why the module does not lose it.
#
# Measured: 407 followup elements across the corpus are 403 objects and **4
# strings**. An unguarded `$v.note` on a string is a hard jq error, and jq's
# response to one is to emit the records it already produced and abort — so behind
# `2>/dev/null` the four bad elements would have truncated the extraction and every
# later run's findings would have vanished while the funnel still closed. That is
# LEDGER-SPEC hazard #2 exactly, and it is also how the "403 uniformly
# {source,note,at}" measurement this module was designed against came out wrong:
# the survey that produced it discarded stderr.
#
# So a string element is normalised into the object shape rather than skipped: the
# string IS the note, and it carries no source, which reads as an unattributed
# finding instead of a dropped one.
def _fu_obj: if type == "object" then . elif type == "string" then { note: ., source: null, at: null } else {} end;

def f_followups:
  [ (.followups | _arr) | to_entries[]
    | .key as $i | (.value | _fu_obj) as $v
    | ($v.source | _s) as $src
    | txt([$v.note]) as $t
    | select($t != null)
    | { origin: "followup",
        ordinal: $i,
        key: "followup:\($i)",
        # Parked BY DEFINITION: a followup is what a reviewer wrote down and the
        # run then declined to act on. That is the one disposition in this module
        # that needs no derivation.
        disposition: "parked",
        kind: kind_of($t; "defect"),
        subkind: null,
        label: null,
        dispatcher: false,
        phase: phase_of($src),
        round: round_of($src),
        source: (if ($src | length) > 0 then $src else null end),
        anchor: anchor_of($t),
        self_inflicted: null,
        caught_by: caught_by_of($v),
        text: $t,
        at: ($v.at | if type == "string" then . else null end) } ];

def f_deferred:
  [ (.gates.code_review.deferred | _arr) | to_entries[]
    | .key as $i | .value as $v
    | (if ($v | type) == "object" then $v else {} end) as $v
    # note THEN finding, both length-tested. The 4 measured key sets are
    # {at,label,location,note}, {at,n,note}, {at,location,note} and
    # {at,finding,grade,resolved,resolved_at} — so the text lives under `note` on
    # 16 of 17 and under `finding` on the other, and `//` would lose the one.
    | txt([$v.note, $v.finding]) as $t
    | select($t != null)
    | { origin: "code-review",
        ordinal: $i,
        key: "code-review:\($i)",
        # `resolved` carries prose on the one entry that has it ("fixed in the
        # Phase-4 batch at round 2 — ..."), so this is a length test and not a
        # boolean read. `resolved: ""` is truthy in jq and would otherwise mark an
        # unresolved finding resolved.
        disposition: (if ($v.resolved | has_txt) then "resolved" else "deferred" end),
        kind: kind_of($t; "defect"),
        subkind: (txt([$v.grade])),
        dispatcher: false,
        # Measured values: `required` (10), `follow-up` (2), absent (5). Carried
        # verbatim as its own key — it is the closest thing to a severity the
        # plugin writes, and inventing one where it wrote none would be worse than
        # reporting null.
        label: (txt([$v.label])),
        phase: "code-review",
        round: ($v.n | num),
        source: null,
        anchor: (txt([$v.location]) | if . == null then anchor_of($t) else anchor_of(.) end),
        self_inflicted: null,
        caught_by: caught_by_of($v),
        text: $t,
        at: ($v.at | if type == "string" then . else null end) } ];

# Everything decided in a human's absence. CLAUDE.md: "Every decision made in a
# human's place lands in assumptions[] so the human at the merge gate still sees
# it." The envelope counts them; this is the first reader that shows one.
def f_assumptions:
  [ (.assumptions | _arr) | to_entries[]
    | .key as $i | (.value | if type == "object" then . else {} end) as $v
    | ($v.kind | _s) as $k
    | txt([$v.note]) as $t
    | select($t != null)
    | { origin: "assumption",
        ordinal: $i,
        key: "assumption:\($i)",
        # Standing, not resolved: an assumption is live until a human sees it at
        # the merge gate, and nothing in state records that they did.
        disposition: "open",
        # `kind` STAYS CLOSED and the plugin's own string goes to `subkind`.
        #
        # It was written the other way first, and the corpus refuted it: 84
        # assumptions carry 14 distinct kind strings including
        # `dispatcher-judgment-call-1`, `-2` and `-3`, which are INSTANCES rather
        # than kinds. Folded into `kind` they turned a closed six-value axis into
        # an open one, so grouping by kind on the page would have produced a
        # bucket of size 1 per judgment call. Measured: kind went from 6 values to
        # 24 across the corpus, 12 of them singletons.
        kind: "assumption",
        subkind: (if ($k | length) > 0 then $k else null end),
        label: null,
        # ITS OWN KEY, not a value inside `label`. `label` already carries the
        # plugin's severity words (`required`, `follow-up`), and a marker sharing
        # a field with another producer's vocabulary is the sentinel defect this
        # module's header opens with. A boolean cannot collide with a severity.
        dispatcher: ($k | startswith("dispatcher-")),
        phase: null,
        round: null,
        source: null,
        anchor: anchor_of($t),
        self_inflicted: null,
        caught_by: null,
        text: $t,
        at: ($v.at | if type == "string" then . else null end) } ];

# `result` here IS a closed enum — pass/fail/info/skip/warn, 573 entries, no
# exceptions — which is what makes filtering it safe where filtering `history`
# is not.
def f_checks:
  [ (.checks | _arr) | to_entries[]
    | .key as $i | (.value | if type == "object" then . else {} end) as $v
    | select(($v.result | _s) == "fail")
    | txt([$v.evidence, $v.command, $v.name]) as $t
    | { origin: "check",
        ordinal: $i,
        key: "check:\($i)",
        disposition: "failed",
        kind: "check-failure",
        subkind: (txt([$v.category])),
        label: null,
        dispatcher: false,
        phase: (txt([$v.gate])),
        round: null,
        source: (txt([$v.name])),
        anchor: (if $t == null then null else anchor_of($t) end),
        self_inflicted: null,
        caught_by: caught_by_of($v),
        text: (if $t == null then (txt([$v.name])) else $t end),
        at: ($v.at | if type == "string" then . else null end) } ]
  | map(select(.text != null));

# Gate-B passes that found defects inside an earlier pass's own fix. Read from
# entries that CARRY `self_inflicted`, never from the contract shape — a pass with
# `n` and `reopened` but no `self_inflicted` is unmeasured, not a no, and reading
# it as a no is the exact defect `observations.jq` records under `gb_si_readable`.
def f_gate_b:
  [ (.gates.gate_b.passes | _arr) | to_entries[]
    | .key as $i | .value as $v
    | select(($v | type) == "object" and ($v | has("self_inflicted")))
    | select($v.self_inflicted == true)
    | { origin: "gate-b",
        ordinal: $i,
        key: "gate-b:\($i)",
        disposition: "reopened",
        kind: "regression",
        subkind: null,
        label: null,
        dispatcher: false,
        phase: "gate-b",
        round: ($v.n | num),
        source: null,
        anchor: null,
        self_inflicted: true,
        caught_by: caught_by_of($v),
        text: (txt([$v.verdict, $v.scope])
               | if . == null then "Gate-B pass found defects inside a fix from an earlier pass." else . end),
        at: ($v.at | if type == "string" then . else null end) } ];

# The three named results, and NOTHING inferred about the rest — see the header.
# `unknown` disposition is deliberate: a `fail` at gate-a on a run that reached
# `done` was probably fixed, but "probably" is a judgement and this module makes
# none. The row says a round found something; whether it was fixed is not in the
# field.
def _hist_named: ["fail", "drift", "reopened"];
def f_history:
  [ (.history | _arr) | to_entries[]
    | .key as $i | (.value | if type == "object" then . else {} end) as $v
    | ($v.result | _s) as $r
    | select($r | IN(_hist_named[]))
    # summary, then evidence, then ac — measured: 6 entries carry {ac, at,
    # evidence, phase, result} and NO summary, so a summary-only read loses them.
    | txt([$v.summary, $v.evidence, $v.ac]) as $t
    | select($t != null)
    | { origin: "history",
        ordinal: $i,
        key: "history:\($i)",
        disposition: "unknown",
        kind: (if $r == "drift" then "drift"
               elif $r == "reopened" then "regression"
               else kind_of($t; "defect") end),
        # The raw result, verbatim and in its own field — this is the one origin
        # whose producer vocabulary is OPEN (260+ values), so it may never be the
        # thing the page groups on.
        subkind: $r,
        label: null,
        dispatcher: false,
        phase: (txt([$v.phase])),
        round: (($v.round | num) // ($v.pass | num)),
        source: null,
        anchor: (txt([($v.files // [] | if type == "array" then (if length > 0 then .[0] else null end) else null end)])
                 | if . == null then anchor_of($t) else anchor_of(.) end),
        self_inflicted: null,
        caught_by: caught_by_of($v),
        text: $t,
        at: ($v.at | if type == "string" then . else null end) } ];

# ── the feed ─────────────────────────────────────────────────────────────────
def findings: (f_followups + f_deferred + f_assumptions + f_checks + f_gate_b + f_history);

# ── what was seen versus what became a row ───────────────────────────────────
# THE POINT OF THIS DEF. A feed that publishes only its rows reads as complete
# coverage, and for `history` it is 69 of 1487 by construction. `seen` counts the
# source array; `extracted` counts the rows it produced. Where they differ, the
# difference is real and belongs on the page — an item with no text, a Gate-B pass
# carrying no `self_inflicted`, a history result outside the three named ones.
#
# Same R9/R11 distinction the whole repo turns on: this is how "found nothing" and
# "could not read it" stay different claims.
def findings_sources: {
  followup:    { seen: ((.followups | _arr) | length),                    extracted: (f_followups | length) },
  "code-review": { seen: ((.gates.code_review.deferred | _arr) | length), extracted: (f_deferred | length) },
  assumption:  { seen: ((.assumptions | _arr) | length),                  extracted: (f_assumptions | length) },
  # PARENTHESES MATTER HERE and got this wrong once: `map(select(X) == "fail")`
  # applies `select` to a truthy string and then compares the RESULT, so every
  # check passed the filter and `seen` counted all 4 checks on a run with 0
  # failures — a gap line then claimed 4 elements "carried no text". The
  # comparison belongs INSIDE select.
  check:       { seen: ((.checks | _arr) | map(select((if type == "object" then .result else null end | _s) == "fail")) | length),
                 extracted: (f_checks | length) },
  "gate-b":    { seen: ((.gates.gate_b.passes | _arr) | length),          extracted: (f_gate_b | length) },
  history:     { seen: ((.history | _arr) | length),                      extracted: (f_history | length) }
};

# Did any source array carry anything at all?
#
# ANY source, not EVERY source — the same choice `observations_evaluable` makes and
# for the same measured reason: most runs carry some of the six and not others, so
# requiring all six would report null on nearly every run and destroy the only
# reading the count enables (zero versus non-zero). The price is stated rather than
# hidden, and `findings_sources` above is what pays it: a run whose `followups` is
# empty while `history` is populated reports that per source, so an inert source is
# never read as a clean one.
def findings_evaluable: ([ findings_sources[] | .seen ] | add) > 0;

# The count, or null when nothing could be read. NEVER 0 for the second case —
# `flags_raised` carries the identical rule, and the dashboard's false-quiet rate
# is computed from the difference.
def findings_extracted:
  if findings_evaluable then (findings | length) else null end;
