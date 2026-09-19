#!/usr/bin/env bash
# Presentation only: these decide nothing and route nothing.
#
# Part of the priest shell library. Sourced by lib/priest-lib.sh, which is the
# umbrella every command loads; nothing sources this file directly.
#
# shellcheck shell=bash


# A path with $HOME collapsed to `~`, for printing only. Never for resolving:
# the shortened form is display text, and feeding it back to a command would
# depend on the reader's shell expanding it.
priest_short() {
  case "$1" in
    "$HOME"/*) printf '~%s' "${1#"$HOME"}" ;;
    *)         printf '%s' "$1" ;;
  esac
}


# ---------------------------------------------------------------------------
# THE MAIN-THREAD EVENT LINE, and why it is built by a command rather than typed
# by the model that just ran one.
#
# skills/priest/SKILL.md closes the vocabulary of lines priest may write and then
# tells it to "forward the command's bytes, never type a count". Those two rules
# only meet in the model's hands: priest reads a command's output and re-types
# the event underneath it. That retyping is the one place a wrong count or a
# tidied task title can enter, and prose is all that stands there — the failure
# mode docs/ and this repo's own memory record six times over.
#
# So the command prints the event. The count is then verbatim by construction,
# there is nothing to forward, and the main thread carries one artifact per step
# instead of a block plus a restatement of it.

# Presentation only: a glyph decides nothing and routes nothing, which is why
# this is not one of the lib/*.jq modules that CLAUDE.md scopes plugin knowledge
# to. It lives here rather than in a skill's bullet list because a hand-written
# list forgets a component — SKILL.md declared four glyphs and priest-gleaner was
# not among them, so its event line had no shape a reader could find it by.
#
# Geometric Shapes, one codepoint each, no variation selector: they render in any
# monospace font beside a run's own output. Emoji are double-width and
# terminal-dependent, which is why none is used here.
priest_glyph() { # <component>
  case "${1:-}" in
    priest)                 printf '◇' ;;
    lurker|priest-lurker)   printf '○' ;;
    ripper|priest-ripper)   printf '△' ;;
    gleaner|priest-gleaner) printf '□' ;;
    crusher|priest-crusher) printf '▶' ;;
    *)                      printf '◇' ;;
  esac
}


# The stage's full name, so a caller may pass either `lurker` or `priest-lurker`
# and the emitted line always spells the component the way the rest of the
# transcript does.
priest_stage_fullname() { # <stage>
  case "${1:-}" in
    lurker|ripper|gleaner) printf 'priest-%s' "$1" ;;
    *)                     printf '%s' "${1:-}" ;;
  esac
}


# One human-readable clause describing what a stage artifact actually contains,
# read out of the file rather than passed in.
#
# It reads the same fields priest-handoff reads when it builds its corpus row,
# and that overlap is the artifact's schema being the single source for both —
# not two copies of one derivation. The outputs are different things for
# different readers: a row a detector queries, and a clause a person scans.
#
# An unreadable or absent artifact yields the empty string rather than a guess,
# so the caller prints the outcome with no parenthetical instead of a count it
# could not take.
priest_artifact_summary() { # <path>
  local f="${1:-}"
  [ -n "$f" ] && [ -f "$f" ] || return 0
  jq -r '
    if (.findings? and .sources?) then
      "\(.findings|length) findings, \(.gaps//[]|length) gaps, \(.sources|length) sources"
    elif .tasks? then
      "\(.tasks|length) task\(if (.tasks|length) == 1 then "" else "s" end)" +
      (if .assessment.verdict? then ", \(.assessment.verdict)" else "" end)
    elif .rows? then
      "\(.rows|length) row\(if (.rows|length) == 1 then "" else "s" end)"
    else empty end
  ' "$f" 2>/dev/null || true
}
