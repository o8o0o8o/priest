#!/usr/bin/env bash
# priest-skill-banner.sh — the second trigger priest installs, and the whole of
# what it may do.
#
# WHAT IT IS. One line in the main thread naming the skill that is starting, so a
# glance at the transcript says which component is talking. It surfaces; it does
# not act. That is a strictly smaller power than `/priest` already has when typed.
#
# WHY TWO EVENTS, WHICH LOOKS LIKE ONE TOO MANY. A skill starts by two different
# routes and only one of them is a tool call. Measured against a live `claude`
# rather than assumed:
#
#   typing `/priest <task>`  -> NO Skill tool call is made at all. The slash
#                               command is expanded before the model runs, so a
#                               PreToolUse hook never fires. Verified with a
#                               match-all matcher: the same run logged a Bash
#                               call and no Skill call.
#   the model choosing one   -> a Skill tool call with `.tool_input.skill`.
#
# A banner on PreToolUse alone would therefore be silent on the human-typed path,
# which is the only path that matters for `/priest`. A banner on UserPromptSubmit
# alone would be silent for every skill a run invokes on its own. So: one script,
# both events, one glyph table — rather than two scripts that drift.
#
# THE BOUND IS THE SAME BOUND, and it is hooks/priest-notify.sh's, restated
# because a second trigger is where a bound erodes:
#
#   1. MAY NOT DECIDE. Writes no `decisions.jsonl` row and calls nothing that
#      does. A gate answered by a hook has no human in the loop, so its row is
#      unlabellable (R28) while still landing in every published rate (R49).
#   2. MAY NOT TRANSMIT. Never calls `priest-send`. Egress stays a command a
#      human runs.
#   3. MAY NOT WRITE A RUN'S STATE. L3 did not move.
#
# This one is further bounded than the notice: it reads no run, and it cannot
# report on one because it never looks at one. That is the whole of the bound.
#
# IT USED TO SAY TWO MORE THINGS AND BOTH WERE WRONG — "shells out to nothing"
# and "its whole input is the JSON on stdin". Neither survived a reading: this
# hook has always run `command -v`, `priest-config get banner` and up to three
# `jq` (the cost comment below says so outright), and the settings read is input
# that does not arrive on stdin. The stage registry added a `dirname`, a source
# and an `awk` per accessor — to a list that was already non-empty.
#
# THE BOUND IS ASSERTED HERE. Everywhere else the two retired clauses appear they
# are named as retired, and the one place that is not true of is a released
# CHANGELOG entry, which records what was claimed at the time and is superseded by
# name rather than rewritten.
#
# THAT SENTENCE COST FOUR ATTEMPTS, and the reason is worth more than the fix. The
# claims were copied into five files. Each round of review named one more, each
# fix reached the copies it had been told about, and twice a comment was written
# here saying the correction was now complete — the second time in the words "and
# nowhere else", while a fifth copy sat in `bin/priest-config`'s own description of
# this hook's setting. Nobody grepped until the fourth round. So: this is the
# assertion, and anyone changing it re-runs the sweep rather than trusting this
# paragraph —
#
#   grep -rn 'shells out to nothing\|whole input is the' --include='*.sh' \
#        --include='*.md' --include='priest-*' . | grep -v '/\.priest/'
#
# FAILING MUST COST NOTHING. UserPromptSubmit fires on EVERY prompt in EVERY
# repo, including the ones with no priest in them. A hook there that errors,
# hangs or prints noise makes every session worse. So: exit 0 on every path,
# print nothing unless the skill is one of ours, and never block a prompt.

set -uo pipefail

# EVERY EXIT IS 0, and it is the structure that guarantees it rather than a trap:
# `set -e` is deliberately absent, so a failing command falls through to the
# bottom. Same reasoning as hooks/priest-notify.sh, where an ERR trap was written
# first and removed for being very nearly inert without `set -e`.

# STDIN IS DRAINED FIRST, AND UNCONDITIONALLY. Every early return below happens
# after this point. A hook that exits without reading leaves the writer holding a
# full pipe, and the cost of that lands on the session rather than on us.
input="$(cat 2>/dev/null || true)"

# THE CHEAP REJECT COMES FIRST, AND IT IS A CORRECTNESS GUARD AS WELL AS A COST
# ONE. This hook is registered on UserPromptSubmit, so it runs on EVERY prompt in
# EVERY repo on this machine, including every session that has nothing to do with
# priest. Everything below this line costs at least one subprocess — `priest-config`
# plus up to two `jq` — and paying that on every keystroke-submit is a tax on
# sessions that will never see a banner. A substring test is pure shell and costs
# none. Nothing this hook can ever print survives a payload with no "priest" in it,
# so rejecting here changes no behaviour.
case "$input" in *priest*) ;; *) exit 0 ;; esac

# `off` silences it without uninstalling — the setting for when the banner is
# right and the moment is wrong. A missing priest install resolves nothing and
# the hook simply stops, which is what makes this safe in an unrelated repo.
command -v priest-config >/dev/null 2>&1 || exit 0
[ "$(priest-config get banner 2>/dev/null || echo off)" = "on" ] || exit 0

# jq is required to read the payload and, more importantly, to BUILD the reply:
# the message is interpolated into JSON, and hand-assembling that with printf is
# how a quote in a skill name becomes a malformed hook response. No jq, no
# banner — a missing line is a far smaller failure than a broken hook contract.
command -v jq >/dev/null 2>&1 || exit 0

event="$(printf '%s' "$input" | jq -r '.hook_event_name // empty' 2>/dev/null)"

case "$event" in
  UserPromptSubmit)
    # The typed path. Only a prompt that STARTS with the slash command counts —
    # a prompt that merely mentions `/priest` while asking a question about it is
    # not a run starting, and a banner there is a false positive that teaches the
    # reader to ignore the true ones.
    prompt="$(printf '%s' "$input" | jq -r '.prompt // empty' 2>/dev/null)"
    # ANCHORED TO THE FIRST LINE, and the `1` is load-bearing rather than tidy.
    # sed applies the expression to every line, so without it a pasted document
    # whose fifth line happened to begin `/priest-gleaner` produced a banner for a
    # run nobody started — a false positive that teaches the reader to ignore the
    # true ones. A slash command is the first thing in the prompt or it is not one.
    skill="$(printf '%s' "$prompt" | sed -n '1s|^/\([A-Za-z0-9_-]\{1,64\}\).*|\1|p')"
    ;;
  PreToolUse)
    # The model-chosen path. A plugin skill arrives as `plugin:skill`, so the
    # prefix is stripped to leave the bare name the glyph table is keyed on.
    skill="$(printf '%s' "$input" | jq -r '.tool_input.skill // empty' 2>/dev/null)"
    skill="${skill##*:}"
    ;;
  *) exit 0 ;;
esac

[ -n "$skill" ] || exit 0

# THE GLYPH TABLE. Every glyph is a SINGLE codepoint with emoji presentation by
# default — no U+FE0F variation selector anywhere. That is not decoration: a
# `U+FE0F` sequence renders at an inconsistent width across terminals, and a
# glyph that is sometimes one column and sometimes two corrupts the alignment of
# the line it sits in. It is also why the obvious picks are absent: the bin
# (U+1F5D1) and the scissors (U+2702) are text-presentation by default and need
# the selector, so they are disqualified rather than unconsidered.
#
# All are Unicode 6.0-8.0 era. Newer glyphs (U+1F9E9 puzzle piece, U+1F9F9
# broom) were rejected for rendering as tofu in older terminal fonts.
#
# A skill NOT in this table produces no output at all. The table is the allow
# list: this hook fires on every prompt in every repo, and a banner for somebody
# else's skill would be priest talking about something that is none of its
# business.
#
# THE THREE STAGES ARE NOT IN THE TABLE; THEY COME FROM THE REGISTRY, and this
# hook now has a dependency it did not have before. That is a real change to its
# shape and is written down rather than left in the diff: it sourced nothing at
# all. The bound at the top of this file is where that is reconciled, and it is
# reconciled once rather than here as well — two copies of one correction drift,
# which is the failure this whole comment block exists to avoid.
#
# It is sourced GUARDED and fails to silence, never to error. If the library is
# unreachable the stage arms simply do not exist, which lands in the `*) exit 0`
# below — the same outcome an unlisted skill already gets, and a state this hook
# is already designed for. A non-zero exit here would DENY the tool call this
# line is decorating, so silence is the only acceptable failure.
#
# STDOUT IS REDIRECTED, NOT JUST STDERR, AND THAT IS THE LOAD-BEARING HALF. This
# hook's stdout IS its response channel: the CLI parses it as JSON. Before the
# registry, stdout had exactly one writer — the `jq` at the bottom. Sourcing gave
# it a second. A `2>/dev/null` alone covers the wrong stream, so one stray `echo`
# anywhere in `lib/priest-present.sh` turns every reply in every repo on this
# machine into `that line\n{"systemMessage":…}`, which is not JSON, with rc=0 and
# nothing to say what happened.
#
# WHAT THIS STILL CANNOT GUARD, said plainly: a library that calls `exit` takes
# this hook with it, and a PreToolUse hook exiting non-zero denies the tool call
# it was decorating. Sourcing in a subshell would contain that and would also
# discard the functions, which is the whole point of sourcing. So the constraint
# lives at the other end — `lib/priest-present.sh` declares itself side-effect
# free — and the reachable half, a library that merely prints, is closed here and
# held by a case in tests/skill-banner.test.sh.
_bl="${BASH_SOURCE[0]}"; _bl="$(cd -P "$(dirname "$_bl")/../lib" 2>/dev/null && pwd)"
[ -n "$_bl" ] && [ -r "$_bl/priest-present.sh" ] && . "$_bl/priest-present.sh" >/dev/null 2>&1

# THE PREFIX IS REQUIRED, and `${skill#priest-}` alone did not require it.
# Parameter expansion strips an OPTIONAL prefix, so a skill named plainly
# `lurker` — or `somebody-else:ripper`, since the PreToolUse arm above has already
# reduced any `plugin:skill` to its bare name — matched the registry and got a
# banner. The table this
# replaced keyed on `priest-lurker` and those spellings fell through to
# `*) exit 0`, so stripping widened the allow list. `lurker`, `ripper` and
# `gleaner` are this project's own retired skill names (`install.sh`), which may
# still sit in a shared `~/.claude/skills`, and the table's rule at the bottom of
# this comment block is that a banner for somebody else's skill is priest talking
# about something that is none of its business.
case "$skill" in
  priest-*) _stage="${skill#priest-}" ;;
  *)        _stage="" ;;
esac
# THE STAGE BRANCH SETS THE SAME TWO VARIABLES THE TABLE DOES and then falls
# through to the single emitter at the bottom. It had its own copy of that `jq`
# line for one round, which was worse than a duplication smell: the only
# assertion that checks the response SHAPE runs a stage, so the contract was
# being held against the copy while the commented original was held by nothing.
glyph=""; note=""
if [ -n "$_stage" ] && _sg="$(priest_stage_field "$_stage" 6 2>/dev/null)" && [ -n "$_sg" ]; then
  glyph="$_sg"
  note="$(priest_stage_field "$_stage" 7)"
fi

[ -n "$glyph" ] || case "$skill" in
  priest)                         glyph='📿'; note='driving the run' ;;
  priest-resume)                  glyph='🧭'; note='finding where work stopped' ;;
  priest-gc)                      glyph='🧹'; note='reclaiming worktrees' ;;
  priest-settings)                glyph='🔧'; note='settings' ;;
  priest-rules)                   glyph='📜'; note='custom rules' ;;
  priest-prowler)                 glyph='🐾'; note='exercising the running app' ;;
  priest-crusher)                 glyph='🔨'; note='the workflow' ;;
  priest-crusher-code-review)     glyph='👓'; note='reviewing the diff' ;;
  priest-crusher-commit)          glyph='📌'; note='committing' ;;
  priest-crusher-docs)            glyph='📖'; note='docs' ;;
  priest-crusher-fix)             glyph='🔩'; note='fixing' ;;
  priest-crusher-implement)       glyph='🚧'; note='implementing' ;;
  priest-crusher-plan)            glyph='📋'; note='planning' ;;
  priest-crusher-qa)              glyph='🔬'; note='exercising the app' ;;
  priest-crusher-release)         glyph='🚀'; note='releasing' ;;
  priest-crusher-security-review) glyph='🔒'; note='security review' ;;
  priest-crusher-stats)           glyph='📊'; note='stats' ;;
  priest-crusher-verify)          glyph='✅'; note='verifying' ;;
  *) exit 0 ;;
esac

# BUILT BY jq, NOT BY printf. `--arg` escapes the message into a JSON string, so
# a glyph, a dash or a quote cannot produce a malformed response. The harness
# prepends "<event> says: " to this line and there is no way to suppress that —
# it is hardcoded in the CLI's renderer — so the text is kept short enough that
# the prefix does not push it to a second line on a narrow terminal.
jq -n -c --arg m "$glyph $skill — $note" '{systemMessage: $m}' 2>/dev/null || true

exit 0
