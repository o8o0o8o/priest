#!/usr/bin/env bash
# The shape of a state file and of a ledger row.
#
# Part of the priest shell library. Sourced by lib/priest-lib.sh, which is the
# umbrella every command loads; nothing sources this file directly.
#
# shellcheck shell=bash


# One definition of "this string is an absence, however a producer here writes it".
#
# NOT "however it was written" — that would overclaim. `_ws` below covers ASCII
# space, tab, LF and CR; the `gsub("\\s")` form it replaced also matched
# vertical tab, form feed and Unicode whitespace, so an NBSP-padded "unknown"
# now survives as a value where it used to be nulled. That is a real narrowing,
# taken deliberately: no producer in this repo writes those (priest-decide
# writes the bare literal), and the exotic classes are not worth putting a jq
# build option on the envelope path — see the note above the definition.
#
# priest-decide writes the literal "unknown" when it could not locate the plugin;
# a hand-edited or older row can carry an empty string or a padded one. All of
# them mean the same thing, and shipping any of them puts a non-version on the
# dashboard as though it were one. Defined here, in the same shape as
# $PRIEST_REC_JQ above, because priest-send needs it in TWO jq programs — the
# decision-log lookup and the envelope — and the guard being applied to only one
# of a pair of sources is exactly the defect this replaced.
# NO REGEX, deliberately. `gsub("^\\s+|\\s+$"; "")` was the obvious way to write
# the trim, and it put a jq-built-with-oniguruma dependency on the ENVELOPE path.
# Two other regex calls exist in this repo (bin/priest-pending, bin/priest-shadow)
# so the dependency is not new to priest — what would have been new is where it
# sat: an undefined `gsub` is a jq COMPILE error, priest-send swallows that jq's
# stderr per-run, and the send would have exited 1 having printed nothing. That
# is the exact mute failure the adapter guard was added to eliminate, arriving
# through a capability nothing checks: `priest_require jq` proves the binary
# exists, not what it was compiled with, and the module probe cannot see a shell
# variable. explode/implode are core builtins, so this version needs no build
# option — and the two older call sites fail loudly, which is why they stay.
PRIEST_KNOWN_JQ='def known:
  def _ws: . == 32 or . == 9 or . == 10 or . == 13;
  if type != "string" then null
  else ( explode
         | until(length == 0 or ((.[0] | _ws) | not); .[1:])
         | until(length == 0 or ((.[-1] | _ws) | not); .[:-1])
         | implode ) as $t
       | if $t == "" or $t == "unknown" then null else $t end
  end;'



# Enumerate runs in ONE target clone via the plugin's read-only enumerator.
# Emits a JSON array.
#
# The enumerator scans `git worktree list` for the clone it is INVOKED FROM, not
# the clone the plugin lives in. priest dispatches for other repositories, so the
# target is always explicit — running it from priest's own directory finds
# nothing, which reads as "no runs pending" and is the wrong kind of silence.
# Report top-level keys a record carries that its schema does not declare.
#
# WHY THIS EXISTS AT ALL. Every schema in lib/schema/ declares
# `"additionalProperties": false` at its root, and until this function nothing
# enforced it. Four commands validate against one of those schemas — dispatch,
# context, decompose and report — and all four accepted a record carrying an
# arbitrary unknown top-level key at exit 0, because each is hand-rolled bash
# checking required fields and a few enums rather than executing the schema. The
# constraint was declared in ten files and honoured in none.
#
# It reads `properties | keys` rather than restating the field list, so a command
# cannot drift from the schema it claims to enforce — the drift being the thing
# that produced the defect.
#
# It is a NO-OP unless the schema asks for the constraint. That keeps it a reader
# of the schema rather than a policy of its own: a schema that permits extra keys
# gets them.
#
# NOTE ON SCOPE, so nobody reads more into this than it does. It enforces exactly
# one constraint, at the ROOT only. Nested `additionalProperties`, `type`,
# `pattern` and the rest are still unenforced — no JSON-Schema validator is
# reachable here (jq is the only tool, and there is no package manifest), and a
# partial hand-rolled imitation of the rest is precisely how the original defect
# arose. `patternProperties` at the root would also need consulting; no schema
# has one there today, and that is luck of scope rather than handling.
#
# Prints the offending keys, one per line, and returns 1. Returns 0 silently when
# the record is clean or the schema does not ask.
priest_schema_unknown_keys() {
  local schema="${1:?priest_schema_unknown_keys needs a schema path}" \
        file="${2:?priest_schema_unknown_keys needs a file path}" n
  # `has()`, never `// false`: in jq the alternative operator treats `false` like
  # `null`, so `.additionalProperties // "absent"` reports EVERY schema here as
  # absent. That misread is the same shape as the bug this function fixes, and it
  # cost a survey before it was caught.
  jq -e 'has("additionalProperties") and .additionalProperties == false' "$schema" >/dev/null 2>&1 \
    || return 0
  # A record that is not an object has no keys to compare, and `keys` would error
  # on it. Refused rather than passed through: an array where an object belongs is
  # exactly the malformed input this is here to catch.
  jq -e 'type == "object"' "$file" >/dev/null 2>&1 || {
    printf '(the record is a JSON %s, not an object)\n' "$(jq -r 'type' "$file" 2>/dev/null || echo 'value that will not parse')"
    return 1
  }
  # THE COUNT DECIDES, NOT THE TEXT, and each key is printed @json-encoded. Both
  # halves close a real bypass rather than tidying:
  #
  #   - `$(...)` strips ALL trailing newlines, so a record whose only undeclared
  #     key is the string "\n" produced empty output, `[ -n "$extra" ]` read it as
  #     clean, and the function returned 0. The key was there; the transport ate
  #     it. Asking jq for a NUMBER cannot be eaten that way. This is the same
  #     class as the `//` versus `has()` trap in the guard above, one layer lower:
  #     trusting the transport instead of the payload.
  #   - The callers loop over this output with `while read`, so a key CONTAINING a
  #     newline would have arrived as two lines and reported one fake finding
  #     beside a real one. `@json` makes every key exactly one line, and renders
  #     an invisible one as "\n" rather than as blank space in a diagnostic.
  n="$(jq -r --slurpfile sch "$schema" \
    '($sch[0].properties // {} | keys) as $known | (keys - $known) | length' "$file" 2>/dev/null)" || return 0
  case "$n" in ''|0) return 0 ;; esac
  jq -r --slurpfile sch "$schema" \
    '($sch[0].properties // {} | keys) as $known | (keys - $known)[] | @json' "$file" 2>/dev/null
  return 1
}


# Seconds since a run's STATE.json was last WRITTEN, or -1 if that cannot be read.
#
# This is the only truthful "is the run moving right now" signal, and it is
# deliberately NOT the enumerator's last_activity_ts. That field is
# `(($lastat | fromdateiso8601?) // $mtime)` (`bin/priest-run-list`) — it
# PREFERS a timestamp the run wrote about itself and falls back to mtime only when
# that is unparseable. A run whose history entries are stamped at midnight reports
# "10h ago" for a file written seconds ago, which is exactly the case observed on
# the first live poll. Narrated activity is not observed activity.
#
# `stat -f` is BSD/macOS, `stat -c` is GNU; try both rather than assume a platform.
priest_state_age_sec() {
  local f="$1" m now age
  m="$(stat -f %m "$f" 2>/dev/null)" || m="$(stat -c %Y "$f" 2>/dev/null)" || true
  case "${m:-}" in ''|*[!0-9]*) printf -- '-1'; return 0 ;; esac
  now="$(date +%s)"
  age=$(( now - m ))
  # A future mtime means clock skew, not a stale run. Treat it as just-written:
  # the conservative reading, since it keeps a live turn out of the corpus.
  [ "$age" -lt 0 ] && age=0
  printf '%s' "$age"
}


# What a human's label is compared against — the ONE definition, shared.
#
# `outcome` records how a decision ROUTED; for most classes that is also what
# priest recommended, so the label can be compared against it directly. Two
# classes break that:
#
#   judge     — says only "this class gets judged", never what the judge said.
#   escalate  — says only "a human was asked". Comparing a label against it makes
#               every escalation agree with itself, which measures nothing: the
#               human's answer is approve/reject/descope, and the row's `verdict`
#               is what priest WOULD have answered (DESIGN §5, R33).
#
# Defined here because three commands need the same answer and a copy that drifts
# is how a fail-open survives — the exact lesson bin/priest-analyze records about
# itself. It had already happened to THIS rule: priest-shadow and priest-label
# carried the judge conditional while priest-analyze compared `.human == .outcome`,
# so a plan-approval row labelled `approve` scored there as a disagreement.
PRIEST_REC_JQ='if .outcome == "judge" or .outcome == "escalate" then .verdict else .outcome end'

PRIEST_CI_JQ=$(cat <<'PRIEST_CI_JQ_EOF'
# ---------------------------------------------------------------------------
# Exact binomial (Clopper–Pearson) intervals, as jq defs. ONE definition.
# ---------------------------------------------------------------------------
#
# WHY THIS EXISTS. Every rate this repo publishes was a bare point estimate.
# R8 makes the report name the sample a number came from, and the sample size is
# printed everywhere — but `n` beside a rate is not the same information as the
# range the rate is consistent with, and a reader who is handed `35%` reads a
# precision the data does not carry. Measured on the repo's own published
# baselines: Q1 rework 16/45 = 35% is [21.9%, 51.2%], a 29-point span; Q4 void
# floor 10/45 = 22% is [11.2%, 37.1%]; agreement 8/9 = 88% is [51.8%, 99.7%].
# Three of those spans are wider than the difference anyone would act on.
#
# CLOPPER–PEARSON RATHER THAN WILSON, and the choice is load-bearing here. The
# readings this repo needs most are at the edges — 0 disagreements out of n, or
# n-of-n approvals — and Wilson's closed form understates the interval exactly
# there: at k=n it returns an upper bound below 1 for a sample that cannot
# exclude 1. The whole point of B2's arithmetic ("what does a clean run to the
# exit gate actually license?") is the upper bound at k=0, so an approximation
# that is wrong at the boundary is wrong where it is used.
#
# Implemented by bisection on the binomial CDF rather than via an incomplete-beta
# routine, because jq has no gamma function. The CDF terms are generated
# iteratively — t(0) = (1-p)^n, t(i+1) = t(i) * (n-i)/(i+1) * p/(1-p) — which
# avoids computing a binomial coefficient that overflows for the n this corpus
# will reach. 200 bisection steps is far past double precision; it is cheap and
# the loop bound is what makes it obviously terminating.
#
# The terms are carried as LOGARITHMS and exponentiated only when summed. The
# seed (1-p)^n underflows to 0 once n is large or p is near 1 — about n=1075 at
# p=0.5, and far sooner as p nears 1, which is where the upper bound of a rate
# near 100% is sought — and a zero seed zeroes every later term, so the CDF read 0 and the bisection converged
# on a false edge: 199/200 printed [97.2%, 97.6%], an interval excluding its
# own rate. In log space only the terms that are genuinely negligible vanish.
#
# `p` is clamped away from 0 and 1 inside the CDF so the iterative ratio never
# divides by zero; the bisection brackets are what carry the exact endpoints
# (k=0 ⇒ lower is 0, k=n ⇒ upper is 1), which are returned directly rather than
# converged to.
def _binom_cdf(k; n; p):
  (k) as $k | (n) as $n | (p) as $p
  | if $p <= 0 then (if $k >= 0 then 1 else 0 end)
  elif $p >= 1 then (if $k >= $n then 1 else 0 end)
  else
    (($p / (1 - $p)) | log) as $log_r
    | reduce range(0; $k + 1) as $i
        ({ log_t: ($n * ((1 - $p) | log)), s: 0 };
         { log_t: (.log_t + $log_r + ((($n - $i) / ($i + 1)) | log)),
           s: (.s + (.log_t | exp)) })
    | .s
  end;

# Lower endpoint of the 1-a two-sided exact interval. Solves
# P(X >= k | p) = a/2 for p; that probability rises with p, so bisect upward.
# k, n and a are BOUND TO VARIABLES FIRST, and that is not tidiness.
# A jq def parameter is a closure re-evaluated against whatever `.` is at the
# point of use, and the point of use here is inside a `reduce` whose `.` is the
# bisection accumulator `{lo, hi}`. Passing `cp_upper95(.dis; .n)` from a
# surface-group object therefore evaluated `.dis` against `{lo, hi}` and got
# null — "null (null) number required", with the reading silently truncated.
def cp_lower(k; n; a):
  (k) as $k | (n) as $n | (a) as $a
  | if $n <= 0 then null
  elif $k <= 0 then 0
  else
    reduce range(0; 200) as $_ ({ lo: 0, hi: 1 };
      (((.lo + .hi) / 2) as $m
       | if (1 - _binom_cdf($k - 1; $n; $m)) > ($a / 2)
         then .hi = $m else .lo = $m end))
    | (.lo + .hi) / 2
  end;

# Upper endpoint. Solves P(X <= k | p) = a/2, which falls with p.
def cp_upper(k; n; a):
  (k) as $k | (n) as $n | (a) as $a
  | if $n <= 0 then null
  elif $k >= $n then 1
  else
    reduce range(0; 200) as $_ ({ lo: 0, hi: 1 };
      (((.lo + .hi) / 2) as $m
       | if _binom_cdf($k; $n; $m) > ($a / 2)
         then .lo = $m else .hi = $m end))
    | (.lo + .hi) / 2
  end;

# The ONE-SIDED 95% upper bound, which is the reading the promotion gate needs.
#
# The two-sided interval answers "what range is this rate consistent with"; the
# gate asks only "how bad could the disagreement rate be, at worst" — nobody is
# ever blocked by a class agreeing MORE than observed. Spending half the alpha on
# a lower bound nobody reads makes the upper bound looser than the evidence
# supports: from 0 disagreements in 9, the two-sided upper is 33.6% and the
# one-sided is 28.3%.
def cp_upper95(k; n): (k) as $k | (n) as $n | cp_upper($k; $n; 0.10);

# The rendering, so the format cannot drift between call sites. An interval is
# printed to one decimal place and never as a bare percentage: the brackets are
# the signal that the point estimate is not the finding.
def cp_ci(k; n):
  (k) as $k | (n) as $n
  | if $n <= 0 then "n=0 — no interval"
    else "[\((cp_lower($k; $n; 0.05) * 1000 | round) / 10)%, \((cp_upper($k; $n; 0.05) * 1000 | round) / 10)%]"
    end;
PRIEST_CI_JQ_EOF
)



# --- run identity is (repo, state_sig), never state_sig alone -----------------
#
# The signature below fingerprints a run's STATE.json. It cannot include the repo,
# because STATE.json does not carry one — all 60 corpus files lack the field, and
# the value the ledger records is derived by the caller from git. So the SIGNATURE
# is repo-blind by construction, and every consumer of it must supply the repo
# itself. `lib/schema/decisions.schema.json` already says so:
#
#   "priest polls other repositories, so run identity is (repo, branch) and not
#    branch alone."
#
# Why this is load-bearing rather than tidy. At a plan gate nearly every field in
# the slice is null or zero, so the signature reduces to roughly
# {branch, phase, approved, ena} — and two clones on the same branch name at the
# same gate produce the SAME 16 hex characters. Measured: two fixtures differing
# only in repo both hash to one value. Three things then break, and each was
# reproduced: `priest-label` rewrote EVERY matching row, writing one human's
# answer onto another run's decision and fabricating a disagreement nobody
# expressed; `priest-decide` overwrote run A's snapshot with run B's, so the blind
# label was later formed against the wrong plan (R28); and `priest-shadow`
# dedupped run B's decision away entirely.
#
# This helper is the one definition of the composite key, so the three consumers
# cannot drift on the separator. \037 is the unit separator — the same one
# priest-shadow's reader uses — and it cannot occur in a path or in a hex digest.
priest_row_key() {
  printf '%s\037%s' "${1:-}" "${2:-}"
}


# The same key read back off a ledger row, as a jq expression. Kept here beside
# the shell form for the same reason: a second copy of the separator is a drift
# that silently sends every future label to the wrong row.
PRIEST_ROW_KEY_JQ='((.repo // "") + "\u001f" + (.state_sig // ""))'


# A stable fingerprint of the routing-relevant slice of a run's state. Two reads
# of the same undisturbed surface produce the same signature, which is what makes
# the shadow log idempotent instead of one row per poll.
priest_state_signature() {
  local state="$1"
  jq -S -c '{
    branch, phase, approved,
    ena: .expected_next_action,
    fix: .iteration.fix, review: .iteration.review,
    self_verify: .gates.self_verify.passed,
    gate_a: .gates.gate_a.passed,
    code_review: .gates.code_review.passed,
    gate_b: .gates.gate_b.passed,
    merge_acked: .gates.merge.acked,
    acked_through: .gates.loop_budget.acked_through,
    history_n: ((.history // []) | length),
    assumptions_n: ((.assumptions // []) | length),
    checks_n: ((.checks // []) | length),
    passes_n: ((.gates.gate_b.passes // []) | length),
    rounds_n: ((.gates.code_review.rounds // []) | length),
    clarify_pending: .clarify_forward_pending.pending
  }' "$state" 2>/dev/null | shasum -a 256 2>/dev/null | cut -c1-16
}


# AN OPERATOR ACTION IS NOT A DECISION. Nobody was absent and nothing was
# answered in a human's place, so there is no counterfactual answer to label the
# row against — which means it cannot enter the corpus every published agreement
# rate is computed over, nor count toward Step 1's exit criterion. That is the
# whole reason for the separate store; the schema's description carries the
# argument in full.
#
# Usage: priest_record_operation <run> <op> <reason> [note] [repo-hint]
# Writes one row to "<repo>/$(priest_setting repo_store .priest)/operations.jsonl",
# where <repo> is the clone the RUN lives in — resolved from the hint (a
# worktree path, or the directory holding the run's state) via
# priest_run_repo_root, and falling back to the enclosing clone of the CWD.
#
# `repo_store` used to be joined to nothing at all, so a bare `.priest` was
# resolved by the shell against the process working directory. The write and the
# read then disagreed whenever the operator moved: `cd docs && priest-withhold
# --list` reported no holds in a clone that had them, because it looked under
# docs/.priest/. A silent wrong answer, not an error.
#
# Returns 0 on success, non-zero if the row could not be written. The CALLER
# decides whether that is fatal — for both current callers it is not, because
# the operator action itself has already happened and failing the command after
# the fact would report a rollback that did not occur.
priest_record_operation() {
  local run="$1" op="$2" reason="$3" note="${4:-}" hint="${5:-}" store root row
  case "$op" in
    amend-directive|withhold|suggestion-offered|suggestion-applied) ;;
    # Refused rather than written, and refused HERE rather than at the call site:
    # the same closed-vocabulary rule bin/priest-final-review applies to its
    # verdicts, for the same reason. An out-of-vocabulary op that got stored is
    # how `decisions.schema.json`'s enum came to be missing three values that
    # were being written to it.
    *) priest_die "priest_record_operation: unknown op '$op' — add it to lib/schema/operations.schema.json, here, and to tests/lifecycle-skills.test.sh in one commit" ;;
  esac

  store="$(priest_repo_store_dir "$hint")" || return 1
  [ -d "$store" ] || mkdir -p "$store" 2>/dev/null || return 1

  # `operator` is $USER or null — never the "unknown" string. An empty or unset
  # environment is an absence, and the string form is the one shape that reads as
  # a value downstream.
  row="$(jq -c -n \
    --arg at "$(date -u +'%Y-%m-%dT%H:%M:%SZ')" \
    --arg run "$run" --arg op "$op" --arg reason "$reason" --arg note "$note" \
    --arg operator "${USER:-}" \
    '{schema: 1, at: $at, run: $run, op: $op, reason: $reason,
      operator: (if ($operator | length) > 0 then $operator else null end),
      note: (if ($note | length) > 0 then $note else null end)}')" || return 1

  printf '%s\n' "$row" >> "$store/operations.jsonl"
}

# The source kinds a priest-lurker bundle reads without leaving the machine, as a
# JSON array for `jq --argjson`. Every other kind is EXTERNAL. One definition,
# because two readers ask the same question of a bundle: priest-context refuses a
# `local-only` bundle carrying an external source, and priest-dispatch decides
# whether a finding seeds the run (R52). Two spellings of the list would let a new
# kind be external to one and internal to the other.
PRIEST_INTERNAL_SOURCE_KINDS='["git","prior-art","file"]'
