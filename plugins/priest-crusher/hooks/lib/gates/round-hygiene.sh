# shellcheck shell=bash
# round-hygiene.sh — the shape of gates.code_review.rounds[] and gates.gate_b.passes[]
#
# SOURCED by hooks/enforce-gates.sh, never executed: it runs in that hook's shell,
# so `exit 2` here blocks the command exactly as it did when this block was inline,
# and falling off the end hands control to the next gate. The hook's header carries
# the failure policy (fail CLOSED) and the driver carries the order.
# Reads: $state.

# ---- Round hygiene ---------------------------------------------------------
# The Phase-4 and Gate-B loops are bounded by two things nothing verified: the
# per-row `reopened` count the convergence test compares, and the `scope` string
# Gate B groups its cap by. Both are written by the model into STATE.json, and a
# corpus of 28 completed runs says both drift:
#
#   - `reopened` was absent on 16 of 115 `rounds[]` rows. Absence fails CLOSED
#     (references/phase-3-gates.md: "An absent `reopened` field counts as
#     reopening"), so the run is never mis-advanced -- but the convergence test
#     compares a count it does not have, so the bound it exists to apply is
#     silently disarmed for the whole run. All 16 came from three runs that wrote
#     an INVENTED row shape (`{round, blockers, required, at, summary}`) instead of
#     the documented one. Nothing objected, because nothing read the shape.
#   - `scope` was off-vocabulary on 29 of 53 `gate_b.passes[]` rows -- `full` and
#     `delta` (9 each, evidently confusing Step 1's delta-scoping with Step 3's
#     scope), plus `re-attack`, `re-gate` and `regate`. This one is NOT fail-closed:
#     Step 3 counts "the passes already recorded for this scope", so an unrecognised
#     value is a scope with zero passes spent, and the cap never binds. Seven runs
#     exceeded their Gate B cap.
#
# WHY A COMMIT-TIME BLOCK RATHER THAN FIRMER PROSE. Both fields are already
# specified, in the row shape and in Step 3's vocabulary respectively. Prose is what
# produced the numbers above. The one field in the same row shape that IS reliably
# written -- `via`, at 89 of 115 -- is the one `record-outcome.sh` and
# `priest-crusher-stats.sh` actually read; the two that nothing reads are the two that
# drift. So this section reads them, which is the only thing that has ever kept a
# field honest here.
#
# WHAT IT DOES NOT DO. It does not check whether the values are RIGHT -- only that
# they are present, numeric, and drawn from the declared vocabulary. A wrong
# `reopened` is a judgment error this hook cannot see; an absent one is a contract
# breach it can. Nor does it bound anything: the caps stay exactly where they are.
#
# Fail policy, matching the fix-loop budget block below:
#   - A LEGACY run (no `rounds` / no `passes` key at all) is SKIPPED, never blocked.
#     That is the same "an absent array counts as zero rows" tolerance the spec
#     already grants, and it is probed by key ABSENCE rather than by emptiness, so a
#     run predating either contract lands unblocked.
#   - A present-but-malformed array BLOCKS, and the message names the row index and
#     the value found, because the repair is a row edit and the model needs to know
#     which row.
#   - A missing jq cannot happen here (every read above already needs it), but the
#     `|| echo` arms keep the failure a block rather than a silent pass.
# The Gate-B scope vocabulary, enumerated ONCE and derived into both the jq test and
# the message. It was written twice at first -- a jq array and a prose list two lines
# apart -- which is the drift this repo already legislates against elsewhere: the spine
# rule pinned by `tests/enforcement-spine.test.sh` reads "The legal values are
# enumerated ONCE ... defer to it, never restate it here." An error message is exactly
# where a stale copy does its damage, because a blocked run acts on what the message
# says, not on what the check tested.
gb_scopes='main regate:docs regate:merge regate:bot-fix regate:release'
# shellcheck disable=SC2086  # deliberate word-splitting: the list is a fixed literal
gb_scopes_json="$(printf '%s\n' $gb_scopes | jq -Rsc 'split("\n") | map(select(length > 0))')"
gb_scopes_list="$(printf '%s' "$gb_scopes" | sed 's/ /, /g')"

# Probe by KEY ABSENCE and then by CONTAINER TYPE, which are three outcomes rather than
# two. An earlier version collapsed them with `// null`, which quietly granted the
# legacy pass to a field corrupted to `null` and — because `to_entries` accepts an
# object as readily as an array — let `rounds: {}` through as "no rows". Neither is a
# legacy run. Measured over the corpus: 26 runs carry both as arrays, 1 carries neither
# key (the genuine legacy case, which must skip), and 1 carries `passes` as a NUMBER,
# which is exactly the corruption the collapsed probe waved through.
#   absent -> skip (legacy, never blocked)   array -> check the rows   anything else -> block
container_kind() {  # $1 = parent path fragment, $2 = key
  jq -r --arg k "$2" "
    if ((.gates? // null) | type) != \"object\" then \"absent\"
    elif ((.gates.$1? // null) | type) != \"object\" then \"absent\"
    elif (.gates.$1 | has(\$k) | not) then \"absent\"
    else (.gates.$1[\$k] | type) end" "$state" 2>/dev/null || echo "unreadable"
}
cr_rounds_kind="$(container_kind code_review rounds)"
gb_passes_kind="$(container_kind gate_b passes)"

for _probe in "rounds:gates.code_review.rounds:$cr_rounds_kind" "passes:gates.gate_b.passes:$gb_passes_kind"; do
  _kind="${_probe##*:}"; _path="${_probe#*:}"; _path="${_path%:*}"
  case "$_kind" in
    absent|array) ;;
    *)
      printf 'Blocked by priest-crusher-plugin: %s is present but is a %s, not an array.\nThe round record is an array of row objects; a value of any other type cannot be read by the convergence test, the Gate B cap, or this check — and it is not a legacy run, which is a MISSING key rather than a wrong-typed one.\nRewrite the field as an array of rows in the documented shape (or delete the key if this run never recorded any), then retry:\n  %s/STATE.json\n' \
        "$_path" "$_kind" "$run_dir" >&2
      exit 2 ;;
  esac
done

if [ "$cr_rounds_kind" = "array" ]; then
  # `--arg state` so each row carries a repair command with its OWN index already
  # substituted. Only `<count>` is left to fill, because the number of findings that met
  # the Step-A reopen test is the one value this hook genuinely cannot compute.
  # `.value` is guarded by the type test before it is indexed: jq's `or` short-circuits,
  # so a non-object row leaves the second clause unevaluated.
  bad_rounds="$(jq -r --arg state "$state" '
    (.gates.code_review.rounds // []) | to_entries[]
    | select((.value | type) != "object" or (.value.reopened | type) != "number")
    # A non-object row gets a DIFFERENT repair line on purpose: setting `.reopened` on a
    # string errors in jq, so offering that command would hand the reader an instruction
    # that cannot run. Such a row has to be rewritten to the documented shape instead.
    | if (.value | type) == "object"
      then "    rounds[\(.key)]: reopened=\(.value.reopened // "absent" | tojson)\n" +
           "      t=\"$(mktemp)\" && jq \u0027.gates.code_review.rounds[\(.key)].reopened = <count>\u0027 \($state) > \"$t\" && mv \"$t\" \($state)"
      else "    rounds[\(.key)]: the row is not an object (found \(.value | type)) -- rewrite it to the documented row shape"
      end
  ' "$state" 2>/dev/null || echo "    <unreadable>")"
  if [ -n "$bad_rounds" ]; then
    printf 'Blocked by priest-crusher-plugin: gates.code_review.rounds[] carries rows without a numeric `reopened`.\n%s\nThe convergence test (references/phase-3-gates.md, Phase 4 Step C) compares this count across rounds and is the only in-loop bound Phase 4 has. A row without it disarms that test for the rest of the run.\nThe documented row shape is { n, blockers, required, reopened, deferred, followups, batch, via, scope, analyzer, diff_sha, at, files } -- a row keyed `round`/`summary` instead is an invented shape and is what this check exists to catch.\nEach row above carries its own repair command; fill in <count> with the number of findings that met the Step-A reopen test (0 if the round reopened nothing), then retry.\n' "$bad_rounds" >&2
    exit 2
  fi
fi

if [ "$gb_passes_kind" = "array" ]; then
  bad_passes="$(jq -r --argjson vocab "$gb_scopes_json" --arg state "$state" '
    (.gates.gate_b.passes // []) | to_entries[] | . as $e
    # $e is bound before the vocabulary test because inside `index(...)` the input `.`
    # rebinds to $vocab, so a bare `.value.scope` there reads the ARRAY, not the row --
    # measured as "Cannot index array with string value" against three real states.
    # `($e.value.scope | type) == "string"` is NOT redundant with the index() test.
    # jq\u0027s `index()` treats an ARRAY needle as a SUBSEQUENCE search over the input,
    # so `["main","regate:docs",...] | index(["main"])` returns 0 — found — and a row
    # written `"scope": ["main"]` would pass the vocabulary check as legal. That is the
    # wrong-shaped value this block exists to catch, reproducing the very "cap never
    # binds" failure it was built to close. Any non-string scope is rejected outright.
    | select(($e.value | type) != "object" or ($e.value.reopened | type) != "number"
             or (($e.value.scope // null) != null
                 and (($e.value.scope | type) != "string"
                      or ($vocab | index($e.value.scope)) == null)))
    # This branch fires for TWO different faults, so the repair line is chosen by which
    # one the row actually has. A single scope-repair snippet would be the wrong
    # instruction for a row whose scope is fine and whose `reopened` is missing --
    # and a wrong instruction is worse than none, because it will be followed.
    | if ($e.value | type) != "object"
      then "    passes[\($e.key)]: the row is not an object (found \($e.value | type)) -- rewrite it to the documented row shape"
      else "    passes[\($e.key)]: scope=\($e.value.scope // "absent" | tojson) reopened=\($e.value.reopened // "absent" | tojson)\n" +
        (if (($e.value.scope // null) != null and ($vocab | index($e.value.scope)) == null)
         then "      t=\"$(mktemp)\" && jq \u0027.gates.gate_b.passes[\($e.key)].scope = \"<scope>\"\u0027 \($state) > \"$t\" && mv \"$t\" \($state)"
         else "      t=\"$(mktemp)\" && jq \u0027.gates.gate_b.passes[\($e.key)].reopened = <count>\u0027 \($state) > \"$t\" && mv \"$t\" \($state)"
         end)
      end
  ' "$state" 2>/dev/null || echo "    <unreadable>")"
  if [ -n "$bad_passes" ]; then
    printf 'Blocked by priest-crusher-plugin: gates.gate_b.passes[] carries rows with an unusable `scope` or `reopened`.\n%s\nThe legal scopes are exactly: %s.\nStep 3 counts the passes already recorded FOR THIS SCOPE against the cap, so a value outside that set reads as a scope with zero passes spent and the cap never binds. `full` and `delta` are the Step-1 delta-scoping vocabulary, not this field.\n`reopened` must be numeric for the same reason it must be on a Phase-4 round: it is what the convergence test compares.\nEach row above carries the repair command for the fault it actually has -- fill in <scope> with the scope that pass ran under, or <count> with its reopening-finding count -- then retry.\n' "$bad_passes" "$gb_scopes_list" >&2
    exit 2
  fi
fi
