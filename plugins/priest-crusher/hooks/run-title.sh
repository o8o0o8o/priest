#!/usr/bin/env bash
# run-title.sh — the run title a task description hands to Phase 1, or the fallback.
#
# NOT a hook. A pure, deterministic helper the priest-crusher orchestrator calls in
# Phase 1 branch-setup step 4, where `state.title` is written.
#
# WHY IT EXISTS. A run is normally named by distilling its task into a short label.
# But a caller can hand the name down: priest's split handover opens a child's task
# with `Run title: <parent title> · <child title>` (skills/priest/references/
# stage-ripper.md), and priest-resume folds a child under its split only while the
# run's title still contains `<parent title> · `. A distilled name drops or shortens
# that prefix, so the link is lost. A handed title is therefore kept VERBATIM — and
# the rule lives in a script rather than in prose alone so a test can run it.
#
# THE RULE.
#   - The first line that starts with `Run title:` (leading blanks allowed) is the
#     handed line. The label is case-sensitive; a mention mid-sentence is not a line.
#   - Its value is everything after the label, with the blanks after the colon and
#     the trailing blanks / CR removed. Nothing else is changed — never shortened.
#   - An empty value counts as no line.
#   - No handed line → print the --fallback value exactly as given (the title the
#     run distilled the ordinary way), or nothing when no fallback was passed. This
#     is the direct `/priest-crusher` path, and it must behave exactly as before
#     (AP3): the helper never asks whether a dispatcher exists.
#
# Usage:
#   run-title.sh --state <STATE.json>      reads .description and, as the fallback, .title
#   run-title.sh --text "<task description>" [--fallback "<distilled title>"]
#   echo "$DESCRIPTION" | run-title.sh [--fallback "<distilled title>"]
#
# --state is the form Phase 1 uses, and the reason it exists is safety, not
# convenience: the description is untrusted text, and every way of putting it on a
# command line the model writes — an argument, a heredoc — can be broken out of by
# the text itself (a heredoc ends at any line equal to its delimiter). Reading it
# from the file the run has already written keeps it out of every command. --state
# wins over --text, --fallback and stdin.
#
# Failure policy: FAIL OPEN. Exit 0 on every path; unknown flags are ignored. Only
# --state needs jq; without jq, or with an unreadable file, it prints nothing and the
# caller keeps the title it already wrote. bash 3.2-safe (macOS default).

set -u

text=""
have_text=0
fallback=""
state=""
have_state=0
while [ $# -gt 0 ]; do
  case "$1" in
    # A bare --text still means "the text is on the command line": falling through to
    # stdin would block forever on a caller's open, never-closed pipe.
    --text)     have_text=1; [ $# -ge 2 ] && { text="$2"; shift; } ;;
    --fallback) [ $# -ge 2 ] && { fallback="$2"; shift; } ;;
    --state)    have_state=1; [ $# -ge 2 ] && { state="$2"; shift; } ;;
  esac
  shift
done

if [ "$have_state" -eq 1 ]; then
  command -v jq >/dev/null 2>&1 || exit 0
  jq -e 'type == "object"' "$state" >/dev/null 2>&1 || exit 0
  text="$(jq -r '.description // "" | tostring' "$state" 2>/dev/null || true)"
  fallback="$(jq -r '.title // "" | tostring' "$state" 2>/dev/null || true)"
  have_text=1
fi

if [ "$have_text" -eq 0 ] && [ ! -t 0 ]; then
  text="$(cat 2>/dev/null || true)"
fi

handed="$(printf '%s\n' "$text" | awk '
  /^[ \t]*Run title:/ {
    v = $0
    sub(/^[ \t]*Run title:[ \t]*/, "", v)
    sub(/[ \t\r]+$/, "", v)
    if (v != "") { print v; exit }
  }' 2>/dev/null || true)"

if [ -n "$handed" ]; then
  printf '%s\n' "$handed"
elif [ -n "$fallback" ]; then
  printf '%s\n' "$fallback"
fi
exit 0
