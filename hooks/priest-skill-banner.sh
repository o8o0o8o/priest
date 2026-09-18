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
# This one is further bounded than the notice: it reads no run, shells out to
# nothing, and its whole input is the JSON on stdin. It cannot report on a run
# because it never looks at one.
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
case "$skill" in
  priest)                         glyph='📿'; note='driving the run' ;;
  priest-resume)                  glyph='🧭'; note='finding where work stopped' ;;
  priest-gc)                      glyph='🧹'; note='reclaiming worktrees' ;;
  priest-lurker)                  glyph='🔍'; note='reading, changing nothing' ;;
  priest-ripper)                  glyph='🔪'; note='splitting the work' ;;
  priest-gleaner)                 glyph='🌾'; note='gathering what the run left' ;;
  priest-settings)                glyph='🔧'; note='settings' ;;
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
