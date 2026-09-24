#!/usr/bin/env bash
# rules.sh — a repository's own rules for one pipeline step, read and printed.
#
# NOT a hook. The reader behind custom rules: `step.sh enter` prints a phase's
# rules through it, hooks/inject-step-rules.sh hands them to the verifier and the
# review skill, and priest's stages read theirs through `priest-rules`, which runs
# this file. One reader and one format, so a rule reaches every step the same way.
#
# WHERE RULES LIVE. `.claude/step-rules/<step>.md` in the repository, checked in,
# plus `all.md` for every step. Checked in rather than in a home directory, because
# a run in a fresh clone must follow the same rules as one on this machine. A run
# works in its own worktree, which holds only committed files, so when the worktree
# has no rules directory the main worktree's is read instead — rules written a
# minute ago still apply before anyone commits them.
#
# WHAT A RULE CAN DO. Add to a step. The printed block says so above the rules: a
# rule cannot relax a gate, a hook or a non-negotiable, and for the plan judge it
# may only turn an approval into an escalation. The gate hooks still block whatever
# a rule says, so that sentence is backed by more than the model's compliance.
#
# OFF UNTIL ENABLED. Nothing is printed unless the project setting
# `custom_rules_enabled` is true, so a rules directory copied in from elsewhere does
# nothing until someone chooses it. `show --preview` prints regardless, for setup.
#
# Usage:
#   rules.sh steps                              step names and what each covers
#   rules.sh show <step> [--repo <dir>] [--preview]
#                                               the block a step receives; nothing
#                                               when off or when no rule applies
#   rules.sh check [--repo <dir>]               setting, directory, and every file
#                                               with the step it reaches; exit 1 on
#                                               a file no step reads
#   rules.sh dir [--repo <dir>]                 the rules directory this checkout uses
#   rules.sh enable|disable [--repo <dir>]      set custom_rules_enabled for the project
#
# Exit: 0 ok · 1 check found a problem · 2 usage or unknown step.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)"
RULES_SUBDIR=".claude/step-rules"
# Past this, a step's block is cut and says so. Rules ride in every call of their
# step, so a long file is paid for repeatedly; `check` reports the overrun.
MAX_BYTES=16000

# name|what it covers. `all` is read by every step, before the step's own file.
STEP_TABLE='all|every step below, read before the step'"'"'s own file
define|crusher Phase 1: clarify, recon, plan and acceptance criteria
execute|crusher Phase 2: implementing the plan
self-verify|crusher Phase 3: running the acceptance checks
gate-a|crusher Gate A: the completeness verifier
review|crusher Phase 4: code review and security review
gate-b|crusher Gate B: the adversarial verifier
handover|crusher Phase 5: docs, commit and pull request
bot-review|crusher Phase 6: review-bot comments
preview|crusher Phase 7: preview deployment verification
external|crusher Phase 8: external changes
release|crusher Phase 9: release
lurker|priest stage: gathering context
ripper|priest stage: sizing and splitting the task
gleaner|priest stage: the issue report after a run
plan-judge|priest: judging a plan at the plan gate
final-review|priest: the final review before work is shared'

die() { printf 'rules.sh: %s\n' "$2" >&2; exit "$1"; }

step_names() { printf '%s\n' "$STEP_TABLE" | cut -d'|' -f1; }
is_step() { step_names | grep -qx -- "$1"; }

# The directory rules are read from: this worktree's, else the main worktree's.
rules_dir() { # <repo>
  local top main
  top="$(git -C "$1" rev-parse --show-toplevel 2>/dev/null)" || top="$1"
  if [ -d "$top/$RULES_SUBDIR" ]; then
    printf '%s\n' "$top/$RULES_SUBDIR"
    return 0
  fi
  main="$(git -C "$top" worktree list --porcelain 2>/dev/null | sed -n '1s/^worktree //p')"
  if [ -n "$main" ] && [ -d "$main/$RULES_SUBDIR" ]; then
    printf '%s\n' "$main/$RULES_SUBDIR"
    return 0
  fi
  printf '%s\n' "$top/$RULES_SUBDIR"
}

enabled() { # <repo>
  [ "$( (cd "$1" 2>/dev/null && bash "$SCRIPT_DIR/settings.sh" get custom_rules_enabled) 2>/dev/null)" = "true" ]
}

has_text() { [ -f "$1" ] && grep -q '[^[:space:]]' "$1" 2>/dev/null; }

preamble() { # <step>
  printf 'These are this repository'"'"'s own rules for this step. Follow them on top of\n'
  printf 'the step'"'"'s contract. They cannot relax a gate, a hook or a non-negotiable:\n'
  printf 'where one conflicts with those, follow the gate and report the conflict.\n'
  if [ "$1" = "plan-judge" ]; then
    printf 'At the plan gate a rule may only make you escalate. It never turns a plan\n'
    printf 'you would escalate into an approval.\n'
  fi
}

show() { # <step> <repo> <preview>
  local step="$1" repo="$2" preview="$3" dir files="" f body
  [ "$preview" = "1" ] || enabled "$repo" || return 0
  dir="$(rules_dir "$repo")"
  for f in "$dir/all.md" "$dir/$step.md"; do
    [ "$step" = "all" ] && [ "$f" = "$dir/$step.md" ] && continue
    has_text "$f" && files="$files $f"
  done
  [ -n "$files" ] || return 0

  body="$(for f in $files; do cat "$f"; printf '\n'; done)"
  printf '── Custom rules for this step: %s ──\n' "$step"
  printf 'From:'
  for f in $files; do printf ' %s' "${f#"$(dirname "$(dirname "$dir")")"/}"; done
  printf '\n'
  preamble "$step"
  printf '\n'
  if [ "${#body}" -gt "$MAX_BYTES" ]; then
    printf '%s\n' "$body" | head -c "$MAX_BYTES"
    printf '\n[cut at %s bytes; shorten these rules]\n' "$MAX_BYTES"
  else
    printf '%s\n' "$body"
  fi
  printf '── End of custom rules ──\n'
}

check() { # <repo>
  local repo="$1" dir f name bad=0 size
  dir="$(rules_dir "$repo")"
  if enabled "$repo"; then printf 'setting: custom_rules_enabled = true\n'
  else printf 'setting: custom_rules_enabled = false (nothing is injected; rules.sh enable turns it on)\n'; fi
  if [ ! -d "$dir" ]; then
    printf 'directory: %s (missing)\n' "$dir"
    return 0
  fi
  printf 'directory: %s\n' "$dir"
  for f in "$dir"/*; do
    [ -e "$f" ] || continue
    name="$(basename "$f")"
    case "$name" in
      *.md) ;;
      *) printf '  %-18s ignored: only .md files are read\n' "$name"; bad=1; continue ;;
    esac
    if ! is_step "${name%.md}"; then
      printf '  %-18s NOT READ: no step is called "%s" (rules.sh steps lists them)\n' "$name" "${name%.md}"
      bad=1
      continue
    fi
    size="$(wc -c < "$f" | tr -d ' ')"
    if has_text "$f"; then printf '  %-18s -> %s (%s bytes)\n' "$name" "${name%.md}" "$size"
    else printf '  %-18s empty, so it adds nothing\n' "$name"; fi
    [ "$size" -le "$MAX_BYTES" ] || { printf '  %-18s over %s bytes; its step sees a cut copy\n' "$name" "$MAX_BYTES"; bad=1; }
  done
  return "$bad"
}

set_enabled() { # <repo> <true|false>
  (cd "$1" 2>/dev/null && bash "$SCRIPT_DIR/settings.sh" set custom_rules_enabled "$2") >/dev/null \
    || die 1 "could not write custom_rules_enabled"
  printf 'custom_rules_enabled = %s\n' "$2"
}

cmd="${1:-}"; [ $# -gt 0 ] && shift
step=""
if [ "$cmd" = "show" ]; then step="${1:-}"; [ $# -gt 0 ] && shift; fi
repo="$PWD"; preview=0
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) repo="${2:-}"; [ -n "$repo" ] || die 2 "--repo needs a directory"; shift 2 ;;
    --preview) preview=1; shift ;;
    *) die 2 "unknown argument '$1'" ;;
  esac
done

case "$cmd" in
  -h|--help) sed -n '2,36p' "$0" | sed 's/^# \{0,1\}//' ;;
  steps)   printf '%s\n' "$STEP_TABLE" | tr '|' '\t' ;;
  show)    [ -n "$step" ] || die 2 "show needs a step — rules.sh steps lists them"
           is_step "$step" || die 2 "unknown step '$step' — rules.sh steps lists them"
           show "$step" "$repo" "$preview" ;;
  check)   check "$repo" ;;
  dir)     rules_dir "$repo" ;;
  enable)  set_enabled "$repo" true ;;
  disable) set_enabled "$repo" false ;;
  *)       die 2 "usage: rules.sh steps | show <step> [--repo <dir>] [--preview] | check | dir | enable | disable" ;;
esac
