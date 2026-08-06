# classify.jq — pure surface classifier for one auto-task run.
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
#      TRACE `auto-task:surfaced` summary), this file does not guess at it — the
#      run lands in `unclassified` and escalates.
#
# `outcome` is the CLASS DEFAULT, not a final decision. The per-run caps in
# DESIGN §3 ("auto-resume ≤2", "retry once", "grant ≤1 then park") are counted
# across invocations and applied by the caller, which is the only layer that can
# see priest's own history. Shadow mode logs the class default and acts on
# nothing.

def num($v): if ($v | type) == "number" then $v else 0 end;

def loop_count: [ num(.iteration.fix), num(.iteration.review) ] | max;

# max(cap, acked_through) — mirrors lb_effective_budget(cap, acked).
def effective_budget: [ num($cap), num(.gates.loop_budget.acked_through) ] | max;

# Unresolved INCONCLUSIVE ACs — one of the two hard stops.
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
  [ (.requirements // [])[] | select(.status == "dropped") | (.covered_by_acs // [])[] ];

def latest_ac_verdicts:
  [ (.history // [])[] | select(.phase == "self-verify-ac" or .phase == "gate-a-ac") ]
  | group_by(.ac) | map(last);

def inconclusive:
  dropped_acs as $dropped
  | [ latest_ac_verdicts[]
      | select(.result == "inconclusive")
      | select((.ac as $a | $dropped | index($a)) == null) ];

def self_inflicted_passes:
  [ (.gates.gate_b.passes // [])[] | select(.self_inflicted == true) ];

def reopened_of($arr): [ ($arr // [])[] | num(.reopened) ];

# Loop rule clause 5: "a round whose count fails to DECREASE". One such round
# fires it, so only the latest adjacent pair is compared.
def non_decreasing($s):
  ($s | length) as $n
  | if $n < 2 then false else ($s[$n - 1] >= $s[$n - 2]) end;

# CONTRACT §3.1 — plan-assembly markers. All three are mandatory on BOTH
# branches of every Phase-1 sub-step and all land before the approval gate.
# `define-estimate` is deliberately excluded: its step is fail-open, so its
# absence would not prove the gate was unreached.
def plan_assembled:
  (((.requirements // []) | length) > 0)
  and ((.history // []) | any(.phase == "define-requirements" and .all_covered == true))
  and ((.history // []) | any(.phase == "define-disclaimer"));

def settings_known: (.settings.source != null);

def out($surface; $outcome; $reason; $evidence):
  { surface: $surface, outcome: $outcome, reason: $reason, evidence: $evidence };

# ---------------------------------------------------------------------------

def classify:
  (.expected_next_action) as $ena
  | (.phase) as $phase

  # --- terminal ------------------------------------------------------------
  | if $phase == "done" then
      out("terminal"; "none"; "Run reached phase:done — nothing to decide.";
          { phase: $phase })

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

  elif $ena == "user-push-prompt" then
      out("push-prompt"; "policy"; "The single Phase-5 push / PR / hold ask.";
          { landing: .landing, pr_url: .pr_url })

  elif $ena != "user-approval" then
      out("unclassified"; "escalate";
          "expected_next_action is not one of the four contract values — treat an unknown interrupt vector as unreadable, never as benign.";
          { expected_next_action: $ena, phase: $phase })

  # === ena == "user-approval" ==============================================
  # Precedence is deliberate and load-bearing. Hard stops first, then park
  # classes, then the classes that may be answered. A run matching several
  # branches gets the most conservative one.

  # --- hard stop: forwarded clarify / approach pause -----------------------
  elif (.clarify_forward_pending.pending == true) then
      out("clarify-forwarded"; "escalate";
          "Run is paused waiting on a task owner's answers. Never dispatcher-answerable.";
          { kind: .clarify_forward_pending.kind,
            questions: (.clarify_forward_pending.questions // []) })

  # --- hard stop: the merge gate ------------------------------------------
  elif ((.gates.merge.required == true) and (.gates.merge.acked != true)) then
      out("merge-gate"; "escalate";
          "The land gate. Irreversibility stays human — never acked by priest, not at any coverage level.";
          { reason: .gates.merge.reason, disclaimer: .gates.merge.disclaimer })

  # --- hard stop: unresolved INCONCLUSIVE AC ------------------------------
  elif ((inconclusive | length) > 0) then
      out("inconclusive-ac"; "escalate";
          "An AC could not be verified by its declared method. Resolves only by re-verification to pass or an explicit descope — never by priest.";
          { count: (inconclusive | length),
            acs: [ inconclusive[] | { ac, gate: .phase, evidence: .evidence } ],
            self_verify_passed: .gates.self_verify.passed,
            gate_a_passed: .gates.gate_a.passed })

  # --- Phase-1 pre-approval fan (CONTRACT §3.1) ---------------------------
  elif ($phase == "define" and .approved != true) then
      if plan_assembled then
        out("plan-approval"; "judge";
            "Plan is provably fully assembled, so this stop is the Phase-1 plan-approval gate — the one judgeable class.";
            # `requirements` and `acs` here are the APPROVAL-TIME SCOPE SNAPSHOT,
            # and this is the only moment it can be taken. By the time the run is
            # terminal, `requirements[]` is the OUTPUT ledger — comparing it
            # against itself would report zero drift for a run whose scope
            # doubled. Recorded as evidence (free-shaped per surface, routes
            # nothing) so `priest-send` can pair it with the terminal counts.
            { requirements: ((.requirements // []) | length),
              acs: ([ (.requirements // [])[] | (.covered_by_acs // [])[] ]
                    | unique | length),
              effort: .effort.tier,
              autonomy: .autonomy })
      else
        out("phase1-preapproval"; "escalate";
            "A Phase-1 human surface that is not provably plan approval — assume the clarify Asked bucket. Fail closed: never auto-answered, and never parked either, because parking would drop an under-specified task on the floor.";
            { requirements: ((.requirements // []) | length),
              have_define_requirements:
                ((.history // []) | any(.phase == "define-requirements" and .all_covered == true)),
              have_define_disclaimer:
                ((.history // []) | any(.phase == "define-disclaimer")),
              last_history_phase: ((.history // []) | last | .phase) })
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
  # So this branch fires only for a run already at handover. **Mid-loop flakiness is
  # NOT structurally detectable** — the clause exists only in the TRACE
  # `auto-task:surfaced` prose, which rule 2 forbids reading. Such a run correctly
  # falls through to `unclassified` and escalates.
  elif (.quality.flaky == true) then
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
  elif (settings_known and .settings.resolved.docs_update_mode == "ask") then
      out("docs-ask"; "policy";
          "Phase-5 docs-update ask. Cheaper to settle as a standing policy (always/skip) than to answer per run.";
          { docs_update_mode: .settings.resolved.docs_update_mode })

  elif (settings_known and .settings.resolved.release_mode == "ask") then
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
