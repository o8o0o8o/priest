# tokens.jq — the plugin-shaped names behind a tokens-so-far reading.
#
# WHAT THIS IS FOR. The plugin's usage hook — named by `tokens_hook_name` below,
# and deliberately not spelled as a path anywhere in this file — already measures
# tokens correctly. What was missing is a caller that scopes it to ONE RUN. Bare,
# it sums every session transcript on the machine — measured at 9,444,767,871
# tokens over 461 transcripts on the development machine — and that figure is
# worse than useless, because it looks like a measurement of the run in front of
# you. Given `--since <the run's earliest history timestamp>` the same hook
# returns something real. This module holds the names that scoping needs.
#
# WHY THIS IS A SEPARATE MODULE AND NOT INLINE IN bin/. Every string below is
# priest-crusher-shaped: the hook's own filename, the directory it lives in, and the
# field paths its JSON uses. `tests/plugin-knowledge.test.sh` (deleted) was a ratchet over
# `bin/` and `lib/` that fails in BOTH directions, and the design rule it holds is
# that plugin knowledge lives in `lib/*.jq` and nowhere else in those two trees.
# So the reader in `bin/` asks this module for a name and joins it to a root it
# resolved through `lib/priest-lib.sh`; it spells none of these itself. Same
# reason `lib/progress.jq` owns `progress_clock_file` rather than the command
# that reads the file.
#
# AND THIS FILE TRIPS THE SWEEP TOO, WHICH IS WHY IT NAMES NO PATH. The ratchet
# runs over `lib/` as well as `bin/`, and the design property it protects is that
# the jq modules hold plugin-shaped FIELD NAMES while spelling no plugin PATH —
# so they are the one place that needs no declaration. The first draft of this
# header quoted the hook's full path in prose and was caught for it. A comment is
# not exempt: declaring this file to silence that would have traded the property
# for a table entry.
#
# WHAT THE FIGURE MEANS, AND WHAT IT DOES NOT. Two constraints that are the
# point rather than caveats on it:
#
#   `--since` IS A WALL-CLOCK WINDOW, NOT A RUN FILTER. Anything else the session
#   did inside that window is counted. Observed on a real run: a dispatched child
#   whose window opened before its own Phase 1 included two upstream stages'
#   usage in its figure. So the reading is "tokens in this run's window", and no
#   caller may relabel it "this run's tokens".
#
#   IT IS NOT A QUALITY MEASURE. `docs/USE-CASES.md` §2.1 disqualifies
#   `actuals.tokens_*` as one and `docs/COST.md` forbids judging work by cost.
#   Nothing here ranks a run, and no renderer built on it may imply the number
#   says whether the work was good.

# The hook, by name and by the directory it sits in, relative to the plugin root.
# Split into two defs rather than one path so the caller joins them and this
# module never contains a path either.
def tokens_hook_dir:  "hooks";
def tokens_hook_name: "token-usage.sh";

# The flag that scopes it. Named here because it is the hook's interface, not
# ours, and a rename upstream should be a one-line change in one file.
def tokens_since_flag: "--since";

# THE FIGURE IS `output`, AND THAT WAS A HUMAN'S CHOICE rather than a default.
# Asked at a split gate, answered `tokens_breakdown.output`, over two rivals that
# fail differently: `tokens_total` is dominated by `cache_read` — 220.8M of
# 224.9M on one heavy run — so it tracks context size rather than work done; and
# `tokens_by_phase` is the interesting breakdown but only exists after Phase 5,
# so it is blank for the whole period somebody would want to watch. `output` is
# also the only figure the Phase-1 estimate has a counterpart for, which is what
# makes a ratio meaningful.
def tokens_figure_path: ["tokens_breakdown", "output"];

# Many windows in ONE transcript scan: a JSON array of `[since, until]` pairs in,
# `{windows: [...]}` out, in the same order. The per-window object carries the
# breakdown fields at its top level, so the figure's path there is not
# `tokens_figure_path` — it is that path's last segment. The hook rescans every
# transcript per call, so a reader asking for N spans one call each pays N scans.
def tokens_windows_flag: "--windows";
def tokens_window_figure_path: [tokens_figure_path[-1]];

# Read out of the hook's own JSON. `counting_rule` travels WITH the figure
# because a main-loop-only count and a subagent-inclusive one are two different
# measurements, and pooling them under one name is the defect this field
# prevents. Observed value: "main-loop+subagents".
def tokens_rule_path:  ["counting_rule"];
def tokens_since_path: ["since"];
def tokens_msgs_path:  ["messages"];

# The run's own window start: the earliest thing the run recorded about itself.
# `history` is append-only, so its minimum `at` is when the run began, and it is
# a field the run writes rather than one anybody derives.
def tokens_window_start: [(.history // [])[] | .at // empty] | min;

# THE WINDOW NEEDS AN UPPER BOUND ONCE THE RUN IS OVER, and leaving it off was a
# real defect rather than a tidiness point. `--since` alone means "from the run's
# start until now", so a FINISHED run's figure keeps absorbing everything the
# session does afterwards. Measured on one completed run: 382,897 while it was
# running, 991,609 an hour later and still climbing, against 839,087 when bounded
# by its own last recorded timestamp. The unbounded number is not merely stale, it
# is wrong in the direction that looks like the run cost more than it did.
#
# A LIVE run gets no upper bound, because "so far" is the question being asked.
# The terminal phase is the discriminator, and it comes from the run's own state.
def tokens_terminal_phase: "done";
def tokens_window_end:
  if (.phase // "") == tokens_terminal_phase
    then [(.history // [])[] | .at // empty] | max
    else null
  end;
def tokens_until_flag: "--until";

# WITHHELD IS THE REPO'S EXISTING ANSWER, NOT A NEW WORD. `lib/progress.jq`
# already renders an unbelievable reading as a withheld state with a NAMED
# reason, and this uses the same shape so two commands cannot disagree about what
# an absent number looks like. The five causes are kept apart on purpose: they
# are five different facts, and collapsing them would leave a reader unable to
# tell "too early to measure" from "the hook is broken".
#
# NONE of them is `0`. Zero is a measurement; these are its absence.
def tokens_withheld($why): { state: "withheld", figure: null, withheld_reason: $why };
# `until` travels with the figure so a reader can tell a CLOSED window from one
# still growing. Without it the two are indistinguishable on the row, and they
# mean different things: a closed figure is final, an open one will be larger
# next time it is asked.
def tokens_shown($n; $rule; $since; $msgs; $until):
  { state: "shown", figure: $n, withheld_reason: null,
    counting_rule: $rule, since: $since, until: $until, messages: $msgs };

def tokens_why_no_history: "the run recorded no history, so there is no window start to measure from";
def tokens_why_unreadable: "the run state could not be read as JSON";
def tokens_why_no_figure:  "the window is valid but the measurement carries no output figure — usually too early in the run for a transcript to fall inside it";
def tokens_why_hook_gone:  "the measuring hook could not be located, or it exited non-zero";
def tokens_why_bad_json:   "the measuring hook exited 0 but did not emit valid JSON";
# NOT AN ERROR — a deliberate refusal to spend 2s on a figure nobody asked for.
# The hook rescans every transcript on the machine per invocation, so reading
# every run cost 49 SECONDS on a clone with 22 of them while the sibling
# priest-progress renders in 2. And the expensive rows are the ones whose answer
# cannot change: a finished run's window is closed, so its figure is FINAL and
# re-deriving it on every listing buys nothing. The question this command exists
# to answer is "so far", which is a question about a run still going.
def tokens_why_finished:   "finished — its figure is final, so it is not re-read on every listing; ask for it by name with --run, or pass --all";
# THERE IS NO REASON FOR "THE MODULE COULD NOT BE READ", and its absence is the
# point. One was added and then removed: the reader validates this module once at
# startup, so a later read could only fail through a race, and a withheld reason
# reachable only by a race is unverified logic wearing the clothes of a closed
# gap. The reader now reads its flag names once, at startup, where a failure is
# fatal — so the branch that needed this reason does not exist.
#
# FIVE causes remain, which is the same five the block above enumerates: no
# history, unreadable state, no figure, hook gone, bad JSON. An earlier version
# of this note said "four", contradicting that block two screens up — the count
# had been decremented for the deletion when the deleted one was never in the
# five to begin with. All five are reachable and each is covered by a fixture in
# tests/tokens.test.sh group 4.

# Render one run's reading from the hook's raw JSON, or a withheld reason when it
# cannot. The caller has already decided the hook ran; this decides whether what
# came back is a figure.
def tokens_read($raw; $until):
  if ($raw | type) != "object" then tokens_withheld(tokens_why_bad_json)
  else (($raw | getpath(tokens_figure_path)) // null) as $n
    | if ($n | type) != "number" then tokens_withheld(tokens_why_no_figure)
      else tokens_shown($n;
                        ($raw | getpath(tokens_rule_path)) // null;
                        ($raw | getpath(tokens_since_path)) // null;
                        ($raw | getpath(tokens_msgs_path)) // null;
                        $until)
      end
  end;

# EVALUABLE, in the shape `lib/progress.jq` and `lib/observations.jq` already use.
# `priest_jq_module` verifies a module by referencing each named def AT TOP LEVEL,
# which can only be done to an arity-0 name — so the two defs above that take
# arguments cannot be listed by a caller and would go unchecked. This def calls
# them with throwaway inputs, so listing THIS name resolves their bodies too and
# a deleted `tokens_read` fails the load check instead of failing at first use.
def tokens_evaluable:
  [ tokens_withheld("probe")
  , tokens_read({tokens_breakdown: {output: 1}, counting_rule: "probe"}; null)
  , tokens_read(null; "2026-01-01T00:00:00Z")
  ] | length == 3;
