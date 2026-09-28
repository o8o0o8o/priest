# diagram-model.jq — the DATA step of bin/priest-diagram: a dispatch's records in,
# one JSON model out. A filter file, run as `jq -n -f`, never included.
#
# The render step (lib/diagram.html) draws whatever this emits and derives no
# figure of its own, so a new field is added HERE and read THERE — nothing else
# changes. The same model is what a later dashboard view reuses (`--model`).
#
# Inputs, every one optional except $dispatch, each bound by bin/priest-diagram:
#   $dispatch       dispatch.json
#   $decomposition  decomposition.json, or null when the ripper stage wrote none
#   $report         report.json, or null when the gleaner stage wrote none
#   $states         { "<task id>": <that child's STATE.json> } — a child with no
#                   readable state is absent, never an empty object. A dispatch
#                   that is not a split keys its own run's state as "run"
#   $pointers       [ "<task id>", … ] — the children the dispatch record points
#                   at a run for, readable or not. A pointer with no readable
#                   state (a reclaimed worktree, most often) is "not recorded",
#                   never "not started": the run existed, its record is gone.
#   $metrics        the dispatch's row from `priest-metrics report --json
#                   --no-tokens`, or null
#
# THE ONE RULE: an unmeasured figure is null, and the renderer prints null as
# "not recorded". Nothing here may turn a missing value into 0 — a 0 is a
# measurement, and a missing record is not one.

def arr: if type == "array" then . else [] end;
def num: if type == "number" then . else null end;
def ts: try (sub("\\.[0-9]+Z$"; "Z") | fromdateiso8601) catch null;

# First to last history entry, in minutes. Includes idle time, and the tooltip
# says so (t1's data-source table).
def span_min:
  (.history | arr | map(.at | strings | ts) | map(select(. != null))) as $t
  | if ($t | length) < 2 then null else (($t | max) - ($t | min)) / 60 | floor end;

def status_of($s; $pointed):
  if $s == null and $pointed then {key: "unknown", label: "state not recorded"}
  elif $s == null then {key: "idle", label: "not started"}
  elif $s.phase == "done" then {key: "done", label: "done"}
  elif ($s.gates.merge.required == true and $s.gates.merge.acked != true)
    then {key: "held", label: "waiting at merge gate"}
  else {key: "running", label: "in progress: \($s.phase // "unknown")"} end;

def stats_of($s):
  if $s == null then null else {
    time_min: ($s | span_min),
    measured_min: ($s.actuals.duration_min | num),
    rounds: ($s.gates.code_review.rounds | if type == "array" then length else null end),
    gate_b_passes: ($s.gates.gate_b.passes | if type == "array" then length else null end),
    fix_loops: ($s.iteration.fix | num),
    tokens_output: ($s.actuals.tokens_breakdown.output | num)
  } end;

# A stage artifact that parses but is not an object is treated as absent.
(if ($decomposition | type) == "object" then $decomposition else null end) as $decomposition
| (if ($report | type) == "object" then $report else null end) as $report
| ($dispatch.children // {} | if type == "object" then . else {} end) as $kids
| (if ($decomposition | type) == "object" then $decomposition.tasks | arr else [] end
   | map(select(type == "object" and (.id | type) == "string"))) as $tasks
| ((($dispatch.stages // {}).ripper.order // $dispatch.order // []) | arr) as $order
# The children to draw: the split's tasks when the split was recorded, else the
# dispatch's own children, else the dispatch itself as one piece of work.
| (if ($tasks | length) > 0 then
     $tasks | map({id, title, tier, deps: (.depends_on | arr | map(strings))})
   elif ($kids | length) > 0 then
     $kids | keys | map({id: ., title: null, tier: null, deps: []})
   else
     [{id: "run", title: $dispatch.title, tier: null, deps: []}]
   end) as $pieces
| {
    schema: 1,
    id: $dispatch.id,
    task: {
      title: ($dispatch.title // null),
      text: ($dispatch.task // null),
      opened_at: ($dispatch.opened_at // null),
      value: ($dispatch.value.statement // null),
      value_basis: ($dispatch.value.basis // null)
    },
    split: {
      recorded: (($decomposition | type) == "object"),
      verdict: ($decomposition.assessment.verdict // null),
      reason: ($decomposition.assessment.reason // null),
      order: (if ($order | length) > 0 then $order else null end),
      children: [ $pieces[] | . as $p | ($states[$p.id] // null) as $s | {
          id: $p.id,
          title: ($p.title // null),
          tier: ($p.tier // $s.effort.tier // null),
          deps: $p.deps,
          started: ($s != null),
          state_recorded: ($s != null or ($pointers | index([$p.id])) == null),
          status: status_of($s; ($pointers | index([$p.id])) != null),
          stats: stats_of($s)
        } ]
    },
    assembled: {
      report_recorded: (($report | type) == "object"),
      findings_total: ($report.summary.total | num),
      findings_open: ($report.summary.by_disposition.open | num)
    }
  }
| .split.children as $c
| ([ $c[] | select(.started) ]) as $st
| .assembled += {
    done: ([ $c[] | select(.status.key == "done") ] | length),
    pieces: ($c | length),
    unrecorded: [ $c[] | select(.state_recorded | not) | .id ],
    seconds_to_handover: ($metrics.seconds_to_handover | num),
    # Rounds and tokens are summed over the pieces that started. A started piece
    # with no figure makes the sum partial, and the pieces missing it are named.
    rounds: (if ([ $st[] | select(.stats.rounds != null) ] | length) == 0 then null
             else [ $st[] | .stats.rounds // 0 ] | add end),
    rounds_missing: [ $st[] | select(.stats.rounds == null) | .id ],
    tokens_output: (if ([ $st[] | select(.stats.tokens_output != null) ] | length) == 0 then null
                    else [ $st[] | .stats.tokens_output // 0 ] | add end),
    tokens_missing: [ $st[] | select(.stats.tokens_output == null) | .id ]
  }
