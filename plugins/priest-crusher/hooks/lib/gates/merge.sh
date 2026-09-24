# shellcheck shell=bash
# merge.sh — the merge gate, on a land action (git push / git merge / gh pr merge)
#
# SOURCED by hooks/enforce-gates.sh, never executed: it runs in that hook's shell,
# so `exit 2` here blocks the command exactly as it did when this block was inline,
# and falling off the end hands control to the next gate. The hook's header carries
# the failure policy (fail CLOSED) and the driver carries the order.
# Reads: $input, $cmd, $ENFORCE_SCRIPT_DIR and the rrs_* resolver. Reached only when the command matched land_re.

  if command -v rrs_resolve_state >/dev/null 2>&1; then
    rrs_resolve_state "$input"
    cand=""
    [ -f "$RRS_STATE" ] && cand="$RRS_STATE"
    # A non-zero status means the root was GUESSED (lib/run-root.sh did not load),
    # and the guess is wrong on precisely the legacy clones this change is about.
    # The merge gate is the pipeline's one mandatory human gate, so it refuses a
    # guess rather than scanning under a root that may not be the run's.
    if ! land_root="$(rrs_run_root "$RRS_PROJECT_DIR")"; then
      printf 'Blocked by priest-crusher-plugin: hooks/lib/run-root.sh could not be loaded, so the run root cannot be resolved and the merge gate cannot be verified before this push/merge.\nThis hook fails closed. Reinstall the plugin and retry.\n' >&2
      exit 2
    fi
    for br in $RRS_ACTIVE_OTHERS; do
      f="$land_root/$br/STATE.json"
      [ -f "$f" ] && cand="$cand
$f"
    done
    if [ -n "$cand" ]; then
      if ! command -v jq >/dev/null 2>&1; then
        printf 'Blocked by priest-crusher-plugin: a run state exists but `jq` is not installed, so the merge gate cannot be verified before this push/merge.\nInstall jq (a plugin prerequisite) and retry.\n' >&2
        exit 2
      fi
      # risk_gate_threshold, read the same way guard-dangerous-ops.sh reads its
      # setting. An unreadable setting falls back to the documented default (6)
      # rather than skipping the check — a gate that disables itself because a
      # config file could not be parsed is the fail-open this hook exists to
      # prevent.
      risk_threshold=6
      if [ -f "$ENFORCE_SCRIPT_DIR/settings.sh" ]; then
        rt="$(bash "$ENFORCE_SCRIPT_DIR/settings.sh" get risk_gate_threshold 2>/dev/null || echo "")"
        # Herestrings here too, for the reason the land detector above gives at
        # length. `$risk` below is a MODEL-WRITTEN field, so a multi-line value is
        # not hypothetical, and there the pipeline form fails in the dangerous
        # direction: the test reads "no match", the high-risk arm is skipped, and a
        # run whose merge gate was never armed lands with no human stop.
        LC_ALL=C grep -qE '^[0-9]+$' <<< "$rt" && risk_threshold="$rt"
      fi
      while IFS= read -r sf; do
        [ -n "$sf" ] || continue
        [ -f "$sf" ] || continue
        jq empty "$sf" 2>/dev/null || continue
        [ "$(jq -r '.approved // false' "$sf" 2>/dev/null || echo false)" = "true" ] || continue
        [ "$(jq -r '.phase // ""' "$sf" 2>/dev/null || echo "")" = "done" ] && continue
        req="$(jq -r '.gates.merge.required // false' "$sf" 2>/dev/null || echo false)"
        ack="$(jq -r '.gates.merge.acked // false' "$sf" 2>/dev/null || echo false)"
        # High-risk backstop — the mechanical half of "high risk forces the gate
        # on regardless of mode".
        #
        # Nothing mechanical sets `gates.merge.required`. It is written by the
        # Phase-5 prompt at step 7b, so when that step is skipped the flag stays
        # false and the land sails through — on precisely the runs the gate exists
        # for. Observed: two runs in the local corpus scored `effort.risk >= 6`
        # against a threshold of 6; one recorded the gate, the other reached
        # `phase: done` with `required: false` and was never stopped.
        #
        # So the trigger is recomputed here from the same two values the prompt
        # reads. The prompt keeps its job (set the flag, surface the disclaimer and
        # the assumptions ledger); this is the backstop for when it doesn't run.
        # A missing or non-numeric `effort.risk` blocks nothing — an unscored run
        # behaves exactly as it did before.
        risk="$(jq -r '.effort.risk // ""' "$sf" 2>/dev/null || echo "")"
        if [ "$req" != "true" ] && [ "$ack" != "true" ] \
           && LC_ALL=C grep -qE '^[0-9]+$' <<< "$risk" \
           && [ "$risk" -ge "$risk_threshold" ]; then
          printf 'Blocked by priest-crusher-plugin: this run is high-risk, so the merge gate is mandatory — but it was never armed.\n  state: %s\n  effort.risk = %s  >=  risk_gate_threshold = %s\n  gates.merge.required = %s   (expected true)\nPhase 5 step 7b should have set gates.merge.required = true for this run and did not, so the land was about to proceed with no human stop. Do step 7b now: surface the red risk disclaimer + the assumptions ledger, get the user'"'"'s explicit go-ahead, then set gates.merge.required = true and gates.merge.acked = true before landing.\n' "$sf" "$risk" "$risk_threshold" "$req" >&2
          exit 2
        fi
        if [ "$req" = "true" ] && [ "$ack" != "true" ]; then
          printf 'Blocked by priest-crusher-plugin: the merge gate is not acknowledged for this run.\n  state: %s\n  gates.merge.required = true, gates.merge.acked != true\nThis is the run'"'"'s single mandatory human gate. Surface the red risk disclaimer + assumptions ledger, get the user'"'"'s explicit go-ahead, then set gates.merge.acked = true before landing.\n' "$sf" >&2
          exit 2
        fi
      done <<EOF
$cand
EOF
    fi
  else
    # FAIL CLOSED, symmetrically with the commit path below. `lib/resolve-run-state.sh`
    # is sourced permissively at the top of this file (`|| true`), so a partial install,
    # an unreadable mode or a syntax error leaves `rrs_resolve_state` undefined. Without
    # this arm the whole merge-gate block above was skipped in silence, control fell to
    # the commit detector, and a pure `git push` / `gh pr merge` does not match
    # `commit_re` — so it took the `exit 0` there. The result was the exact asymmetry
    # this hook must not have: a broken install blocked every commit loudly and let the
    # run's ONE mandatory human gate through without a word.
    printf 'Blocked by priest-crusher-plugin: hooks/lib/resolve-run-state.sh could not be loaded, so no run state can be resolved and the merge gate cannot be verified before this push/merge.\nThis hook fails closed. Reinstall the plugin and retry.\n' >&2
    exit 2
  fi
