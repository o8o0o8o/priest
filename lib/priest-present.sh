#!/usr/bin/env bash
# Presentation only: these decide nothing and route nothing.
#
# Part of the priest shell library. Every command reaches it through the umbrella
# at lib/priest-lib.sh.
#
# THREE TRACKED FILES SOURCE IT DIRECTLY, and that is new with the stage registry
# rather than an exception that was always there: hooks/priest-skill-banner.sh,
# which has no umbrella and must not grow one (a non-zero exit there denies the
# tool call it is decorating), and tests/dispatch.test.sh and
# tests/skill-banner.test.sh, which read PRIEST_STAGES as data. So this file has
# to stay sourceable on its own: no side effects, no assumption that anything
# else is already loaded.
#
# The count is of TRACKED files on purpose. A run's own scripts under the
# gitignored store source it too, and counting those would publish a number a
# fresh clone cannot reproduce — the same reason a pointer to one was taken out
# of docs/SETTINGS.md earlier in this change.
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
# terminal-dependent, which is why `priest_glyph` uses none.
#
# THE FILE DOES CARRY EMOJI, in the registry's sixth column, and that is not a
# contradiction: those are the SESSION BANNER's glyphs, which the CLI renders on a
# line of its own where width costs nothing. The rule above is about the marks that
# sit beside a run's output in a transcript. Two tables, two constraints — the
# registry comment below says the same thing from the other side.

# THE STAGE SET, DECLARED ONCE. Everything that enumerates the three stages reads
# this rather than spelling them: both functions below, `bin/priest-preflight`'s
# two loops and its `stages=` clause, `bin/priest-attach`'s jq program, both of
# `bin/priest-dispatch`'s allow-lists and its `--to` seams, and
# `hooks/priest-skill-banner.sh`. `lib/schema/dispatch.schema.json` deliberately
# does NOT list them — its stage-keyed objects take any key, and the command
# refuses one this registry lacks.
#
# Shaped like `PRIEST_CONFIG_KEYS` in `bin/priest-config` — a newline-delimited
# `field|field|…` string read by small awk accessors — because that registry has
# three independent consumers already reading it as data, so the shape is proven
# here rather than invented.
#
# THE TWO GLYPH COLUMNS ARE NOT A DUPLICATE AND MUST NOT BE COLLAPSED. `glyph` is
# the Geometric Shapes mark a transcript line carries; `emoji` is what the session
# banner prints. They are different tables on purpose — the note above `priest_glyph`
# says why a transcript mark may not be an emoji — and the banner is an ALLOW LIST
# whose own comment says
# a skill not in it produces no output at all. One column would silently unbanner
# a stage, which is the failure mode hardest to notice.
#
# ORDER IS A COLUMN because the pipeline order is a fact about the stages, and
# `bin/priest-preflight`'s `stages=` clause serialises them in it.
#
# SIDE IS A COLUMN because where a stage sits relative to the workflow is what
# decides the hand-off seams: `bin/priest-dispatch --to` derives them as every
# `before` stage in ORDER, then the workflow, then the handover. A stage that is
# `after` the workflow runs past the handover and is not a seam — which is why
# `gleaner` is never a `--to` destination and never has been. Before this column
# the seams were a hand-written case in priest-dispatch that a fourth stage would
# have had to find.
#
# `priest` and `crusher` are NOT here. They are components, not stages: nothing
# dispatches them as a pipeline step, they have no artifact and no config key, and
# putting them in a stage registry to save two case arms would make the registry
# lie about what a stage is.
PRIEST_STAGES='lurker|1|bundle|lurker|○|🔍|reading, changing nothing|before
ripper|2|decomposition|ripper|△|🔪|splitting the work|before
gleaner|3|report|gleaner|□|🌾|gathering what the run left|after'

# Field accessors. `priest_stage_field <name> <n>` returns column n, empty if the
# name is not a stage — which is how every caller tests membership.
#
# THE NAME ARRIVES THROUGH THE ENVIRONMENT, NOT THROUGH `awk -v`, and the
# difference is not stylistic. `-v` runs escape processing over the value it
# assigns, so a name containing a backslash reaches the program as something
# else — `a\tb` becomes a tab — and the comparison then fails against a row that
# would otherwise have matched. `ENVIRON` hands the bytes over unchanged. It
# matters here because the name is not always ours: `hooks/priest-skill-banner.sh`
# passes a skill name straight out of a hook payload.
#
# THE COLUMN IS GUARDED BECAUSE awk WOULD NOT REFUSE IT. A non-numeric `n` is
# converted to 0, and `$0` is the WHOLE ROW — so `priest_stage_field lurker ""`
# would print `lurker|1|bundle|…` and every caller testing "is this empty" would
# read it as a hit. Refusing outright is the only safe answer: there is no column
# it could have meant.
priest_stage_field() { # <stage> <column 1..8>
  case "${2:-}" in
    [1-9]) ;;
    *) return 1 ;;
  esac
  printf '%s\n' "$PRIEST_STAGES" \
    | PRIEST_STAGE_NAME="${1:-}" awk -F'|' -v n="$2" '$1==ENVIRON["PRIEST_STAGE_NAME"]{print $n;exit}'
}
priest_stage_names() { printf '%s\n' "$PRIEST_STAGES" | awk -F'|' '{print $1}'; }
priest_is_stage()   { [ -n "$(priest_stage_field "${1:-}" 1)" ]; }

# The stages that run BEFORE the workflow, in pipeline order — the seams
# `priest-dispatch --to` may name, less the workflow and the handover it appends.
priest_stages_before_workflow() {
  printf '%s\n' "$PRIEST_STAGES" | awk -F'|' '$8=="before"{print $2"|"$1}' | sort -n | cut -d'|' -f2
}

# The set as one prose list, for an error that tells a human what was allowed.
# `paste -sd', '` is wrong here and was tried: the delimiter list is applied
# CYCLICALLY, so three names come back `a,b c` rather than `a, b, c`.
priest_stage_list() { priest_stage_names | paste -sd, - | sed 's/,/, /g'; }


priest_glyph() { # <component>
  local s="${1:-}" g
  s="${s#priest-}"
  g="$(priest_stage_field "$s" 5)"
  if [ -n "$g" ]; then printf '%s' "$g"; return; fi
  case "${1:-}" in
    crusher|priest-crusher) printf '▶' ;;
    *)                      printf '◇' ;;
  esac
}


# The stage's full name, so a caller may pass either `lurker` or `priest-lurker`
# and the emitted line always spells the component the way the rest of the
# transcript does.
priest_stage_fullname() { # <stage>
  if priest_is_stage "${1:-}"; then printf 'priest-%s' "$1"; else printf '%s' "${1:-}"; fi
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
