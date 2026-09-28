#!/usr/bin/env bash
# install.sh — put priest's commands on PATH.
#
# Installs two things: the /priest skill (the entry point you type) and the
# commands in bin/. Most are read-only diagnostics; the exceptions are
# priest-policy, which writes priest's OWN files
# (the decision log, its snapshots, the policy file) and never a run's.
#
# DELIBERATELY NOT A CLAUDE CODE PLUGIN. ROADMAP.md: "Do not package it as a
# Claude Code plugin until the policy stops changing — a plugin buys distribution,
# and there is nothing to distribute yet." A locally-linked skill is not
# distribution; a published plugin is. The line still holds.
#
# A skill is safe to install because it is USER-INVOKED. A hook is not, and priest
# ships none — see tests/no-silent-invocation.test.sh.
#
# Symlinks rather than copies, on purpose: priest is under active development and
# a copy would go stale silently. The commands resolve their own symlink back to
# the checkout, so the CODE follows the source rather than the link.
#
# The LOG does not live there. `priest-config` is the only place a default may be
# declared, and it puts the decisions ledger at `(claude)/priest/decisions.jsonl`
# — machine-wide, because priest is installed once and cloned many times, and a
# per-checkout ledger splits the corpus every published rate is computed over.
# This comment used to say the log lands in the repo, which was a second copy of
# a default that had since moved.
#
# Usage:
#   ./install.sh                     link commands into ~/.local/bin and the skill into ~/.claude/skills
#   ./install.sh --prefix <dir>      symlink into <dir>
#   ./install.sh --check             report what is installed; change nothing
#   ./install.sh --uninstall         remove the symlinks priest owns
#
# Refuses to overwrite a file it does not own. Verifies with the real test suite
# and the contract drift check after linking, because an install that puts a
# broken classifier on PATH is worse than no install.

set -uo pipefail

SELF="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# ledger_path — where the decisions ledger actually lives, per the registry.
#
# `priest-config` is the only place a default may be declared, so this asks the
# library rather than spelling a path the registry could move underneath it. It
# is read in a SUBSHELL because the installer keeps its own scope clean of the
# library it is installing, and it falls back to the documented default rather
# than to an empty string: an empty substitution turned a user-facing sentence
# into "The log lands in  — one per MACHINE", which is worse than a stale path
# because it names nothing at all.
ledger_path() {
  local p
  # The source is silenced but still TESTED, via `&&`. Suppressing the error and
  # keeping the check is the point: a missing library is not something to shout
  # about from a status line, and it is not something to paper over either.
  #
  # The FALLBACK PASSED TO priest_setting is the registry's own default, spelled
  # the way every other reader spells it — `$(priest_store_root)/decisions.jsonl`.
  # Passing an empty string instead would have meant that on an unconfigured
  # machine, which is every fresh install, the printed path came from this file's
  # literal and the registry was never consulted at all. That is a second
  # declaration of a default, which is the exact thing this change is about.
  p="$( . "$SELF/lib/priest-lib.sh" 2>/dev/null \
        && priest_setting log "$(priest_store_root)/decisions.jsonl" 2>/dev/null )"
  # Reached only when the library itself could not be read, so the registry cannot
  # be asked. Naming the documented location beats naming nothing.
  [ -n "$p" ] || p="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/priest/decisions.jsonl"
  printf '%s' "$p"
}
# Every executable in bin/ is linked. There is no repo-only tier: README.md
# documents all of them as user-facing, and tests/install.test.sh asserts the two
# lists agree, so a command added to bin/ without a line here is a test failure
# rather than a command a user silently cannot invoke.
CMDS=(priest-amend priest-attach priest-backup priest-capture priest-check-version priest-config priest-context priest-contract-drift priest-decompose priest-diagram priest-dispatch priest-eval priest-gate priest-gc priest-inquest priest-metrics priest-op priest-pending priest-plan-summary priest-policy priest-preflight priest-progress priest-reconcile priest-release priest-report priest-route-sources priest-rules priest-send priest-run-list priest-run-state priest-shadow priest-smoke priest-sound priest-sustain priest-tokens priest-transcript priest-update priest-withhold)
# SKILLS are the user-typed entry points. `priest` is the front door; `priest-resume`
# picks up a run that stopped, either through its dispatch record or through the picker
# over every run in the clone; `priest-gc` reports what the run worktrees cost and
# reclaims the ones that are done with, on confirmation; `priest-lurker`, `priest-ripper` and `priest-gleaner` are
# the three pipeline stages, each default-on and each still callable alone
# (docs/PIPELINE.md); `priest-settings` views and edits the settings through
# priest-config and priest-policy; `priest-rules` sets up a repository's custom rules
# for any step.
#
# EVERY SKILL IS PREFIXED, AND THE FRONT DOOR IS NOT `priest-priest`. The prefix exists
# so these names do not collide in a flat ~/.claude/skills shared with every other tool
# a person has installed — `settings` in particular was squatting a global name. `priest`
# keeps its bare name because it IS priest.
#
# A SKILL IS STILL NOT A TRIGGER. Linking one does not make it ambient: a skill runs only
# when a human types its name. The one thing that runs unprompted is registered separately
# below, is bounded to notifying, and is refusable with --no-trigger — see the header and
# tests/no-silent-invocation.test.sh, which asserts the bound rather than an absence.
SKILLS=(priest priest-resume priest-gc priest-lurker priest-ripper priest-gleaner priest-prowler priest-settings priest-rules)

# NAMES THESE SKILLS USED TO HAVE, kept so an UPDATE cleans up after itself.
#
# Without this, updating across the rename leaves four dangling symlinks in a
# shared ~/.claude/skills: `lurker` -> .../skills/lurker, a path that no longer
# exists. Nothing errors — a broken skill link is simply a skill that does not
# load — so the user would keep a `/settings` that silently does nothing and
# would have no reason to connect it to a priest update.
#
# ONLY REMOVED WHEN IT IS OURS. The same ownership check the live links get: a
# link is deleted only if it points into THIS checkout's skills/ directory, so a
# `settings` skill somebody else installed under that very common name is left
# exactly alone. That is the case this list is most likely to meet, since
# squatting a generic name is the reason the prefix exists.
# The last two are a DIFFERENT kind of retirement: not a name priest's own skill used
# to have, but a capability that moved here FROM the plugin. A link under either name
# points into the PLUGIN's checkout, so the ownership check below leaves it alone and
# the plugin's own installer is what removes it — it carries the same list for that
# reason, and tests/install.test.sh drives it.
#
# SO THESE TWO ENTRIES CANNOT FIRE ON ANY LINK PRIEST MADE, and that is stated rather
# than dressed up: priest never shipped a skill under either name, so no priest update
# can leave one behind. They are here because AC1 asked for them and because they cost
# nothing, and they would catch a hand-made link into this checkout under an old name.
# The cleanup that matters is the plugin's.
RETIRED_SKILLS=(lurker ripper gleaner settings priest-crusher-resume priest-crusher-gc priest-crusher-qa)

# THE TELEMETRY COMMANDS, retired with the corpus they read. Unlike the skills
# above, priest DID ship every one of these, so an existing install certainly has
# a link for each — an update that only refreshed CMDS would leave twenty dead
# symlinks on PATH, each one still executable and pointing at a file that is no
# longer in the checkout.
RETIRED_CMDS=(priest-analyze priest-census priest-decide priest-distil priest-estimator
  priest-final-review priest-handoff priest-harvest priest-intervene priest-label
  priest-leakage priest-ledger priest-migrate-stores priest-prior-art priest-purge
  priest-retro priest-reversal priest-rework priest-void-floor)
SKILL_DIR="${PRIEST_SKILL_DIR:-${CLAUDE_CONFIG_DIR:-$HOME/.claude}/skills}"
BIN_DIR="${PRIEST_BIN_DIR:-$HOME/.local/bin}"
MODE="install"

REMOTE_URL="${PRIEST_REPO_URL:-git@github.com:o8o0o8o/priest.git}"
MANAGED="${PRIEST_SRC_DIR:-${CLAUDE_CONFIG_DIR:-$HOME/.claude}/priest/src}"
FROM_REMOTE=0

# The SessionStart notice. priest is the main program now, so this is registered
# by default — but it is one line in one file and `--no-trigger` skips it, because
# writing into somebody's global settings is the most invasive thing this script
# does and it should be refusable without reading the source to find out how.
#
# THE FILE IS MERGED, NEVER REPLACED. It carries permissions, enabled plugins and
# other people's hooks, and an installer that rewrote it would take those with it.
SETTINGS_FILE="${PRIEST_SETTINGS_FILE:-${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json}"
TRIGGER_SRC="$SELF/hooks/priest-notify.sh"
BANNER_SRC="$SELF/hooks/priest-skill-banner.sh"
NUDGE_SRC="$SELF/hooks/priest-gc-nudge.sh"
MARKS_SRC="$SELF/hooks/priest-metrics-mark.sh"
WITH_TRIGGER=1

# THE TRIGGER TABLE — `event|matcher|source|label|off-switch key`, and it is the whole list of
# things priest registers. Adding a row here is the deliberate act the invariant
# in CLAUDE.md and tests/no-silent-invocation.test.sh are written around; both
# must be amended in the same commit or the suite fails, which is the point.
#
# The banner takes TWO rows because a skill starts by two routes and only one is
# a tool call: typing `/priest` produces no Skill tool call at all (verified
# against a live session), so UserPromptSubmit catches the typed path while
# PreToolUse catches the skills a run invokes on its own.
#
# The nudge is the third, and it was the plugin's until it moved here with the settings
# it reads. It is the cheapest of the three: local git only, no network, no `du`,
# throttled per clone, and its only write is a throttle stamp beside the git common
# dir, which is not a run and holds nothing a run reads.
#
# The metrics marks are the fourth, on THREE events: a skill starting by either
# route, and the turn ending. They write the local metrics store through
# priest-metrics and nothing else, and they never send — priest-send is still a
# command a human runs.
# THE FIFTH FIELD IS THE OFF SWITCH, and it is here because it was hand-mapped
# elsewhere: `--check` derived the key with `case "$src" in "$BANNER_SRC") banner ;; *)
# trigger` — so the nudge, added to the table alone, was reported against `trigger`. It
# would print "currently off" for a nudge that is on and about to speak, and point the
# reader at a key that cannot silence it. A trigger is described once, here.
TRIGGERS=(
  "SessionStart||$TRIGGER_SRC|SessionStart notice|trigger"
  "UserPromptSubmit||$BANNER_SRC|skill banner (typed)|banner"
  "PreToolUse|Skill|$BANNER_SRC|skill banner (model-invoked)|banner"
  "SessionStart||$NUDGE_SRC|worktree-cleanup nudge|worktree_cleanup_nudge"
  "UserPromptSubmit||$MARKS_SRC|metrics marks (typed)|metrics_marks"
  "PreToolUse|Skill|$MARKS_SRC|metrics marks (model-invoked)|metrics_marks"
  "Stop||$MARKS_SRC|metrics marks (turn end)|metrics_marks"
)

# Every source in the table, once each — a two-event hook appears one time. The sweeps
# below iterate this rather than re-listing the sources, which is the mistake that left
# the nudge registered after an uninstall that reported success.
trigger_sources() {
  local row ev matcher src label key
  for row in "${TRIGGERS[@]}"; do
    IFS='|' read -r ev matcher src label key <<< "$row"
    printf '%s\n' "$src"
  done | sort -u
}

# The value that SILENCES a trigger, read out of that key's own enum in
# bin/priest-config. It was a `case "$key" in worktree_cleanup_nudge) false;; *) off`
# here, which is the shape the fifth field was added to remove: the next trigger with
# a boolean key would have been printed as `set <key> off`, a value its enum rejects.
# The enum is already the one declaration of the vocabulary, so it answers rather than
# being mapped.
trigger_off_value() { # <key>
  local allowed
  allowed="$(sed -n "s/^$1|\([^|]*\)|.*/\1/p" "$SELF/bin/priest-config" | head -1)"
  case ",$allowed," in
    *,false,*) printf 'false\n' ;;
    *)         printf 'off\n' ;;
  esac
}

while [ $# -gt 0 ]; do
  case "$1" in
    --from-remote) FROM_REMOTE=1 ;;
    --no-trigger)  WITH_TRIGGER=0 ;;
    --repo-url)  shift; REMOTE_URL="${1:-}"; [ -n "$REMOTE_URL" ] || { echo "install: --repo-url needs a URL" >&2; exit 1; } ;;
    --prefix)    shift; BIN_DIR="${1:-}"; [ -n "$BIN_DIR" ] || { echo "install: --prefix needs a dir" >&2; exit 1; } ;;
    --check)     MODE="check" ;;
    --uninstall) MODE="uninstall" ;;
    -h|--help)   sed -n '2,24p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *)           echo "install: unknown argument: $1" >&2; exit 1 ;;
  esac
  shift
done

# --- the trigger's three operations, in one place --------------------------
#
# OURS IS IDENTIFIED BY THE COMMAND PATH, not by position in the array. A hook
# list is shared with every other tool the user has installed, so "the priest
# entry" has to be findable by what it runs; removing by index would delete
# somebody else's hook the first time the order differed.
#
# Every one of these is a no-op without jq. Hand-editing JSON with sed is how an
# installer corrupts the file it was asked to add one line to, and a missing
# notice is a far smaller failure than a settings.json that no longer parses.
# Returns 1 for BOTH "not registered" and "cannot tell", which is safe for the
# install and check paths and NOT safe for uninstall — a machine without jq would
# have been told nothing while the registration stayed behind. So uninstall asks
# the separate question below instead of inferring from this one.
trigger_installed() { # <event> <src>
  [ -f "$SETTINGS_FILE" ] || return 1
  command -v jq >/dev/null 2>&1 || return 1
  jq -e --arg e "$1" --arg c "$2" \
     '[.hooks[$e][]?.hooks[]?.command] | index($c) != null' \
     "$SETTINGS_FILE" >/dev/null 2>&1
}

# trigger_unremovable — true when there is something to remove and we cannot.
# A grep, deliberately: it needs no jq, which is the whole case it exists for.
trigger_unremovable() { # <src>
  command -v jq >/dev/null 2>&1 && return 1
  [ -f "$SETTINGS_FILE" ] || return 1
  grep -qF "$1" "$SETTINGS_FILE" 2>/dev/null
}

trigger_write() { # <event> <src> <matcher> <jq filter>
  local ev="$1" src="$2" matcher="$3" filter="$4" tmp base
  base="/hooks/${src##*/}"
  command -v jq >/dev/null 2>&1 || { warn "jq is not installed — $SETTINGS_FILE was not changed"; return 1; }
  mkdir -p "$(dirname "$SETTINGS_FILE")" || return 1
  [ -f "$SETTINGS_FILE" ] || printf '{}\n' > "$SETTINGS_FILE"
  # A PARSE CHECK BEFORE A WRITE. If the file is already broken, adding to it
  # would either fail silently or replace a file the user still wants to repair.
  jq -e . "$SETTINGS_FILE" >/dev/null 2>&1 || {
    warn "$SETTINGS_FILE is not valid JSON — left alone, and nothing was registered"
    return 1
  }
  tmp="$(mktemp "${SETTINGS_FILE}.priest.XXXXXX")" || return 1
  # WRITTEN TO A TEMP AND MOVED, so an interrupted install cannot leave a
  # half-written settings.json — the one file whose corruption breaks every
  # session, including the ones that never heard of priest.
  if jq --arg e "$ev" --arg c "$src" --arg m "$matcher" --arg b "$base" \
        "$filter" "$SETTINGS_FILE" > "$tmp" 2>/dev/null \
     && jq -e . "$tmp" >/dev/null 2>&1; then
    mv "$tmp" "$SETTINGS_FILE"
    return 0
  fi
  rm -f "$tmp"
  warn "could not update $SETTINGS_FILE — left exactly as it was"
  return 1
}

# trigger_foreign — a priest hook registered from a DIFFERENT checkout.
#
# The dual-install path README documents makes this ordinary rather than exotic:
# `--from-remote` installs from ~/.claude/priest/src and a plain `./install.sh`
# installs from whatever checkout you are standing in. Doing both would register
# two hooks doing the same job on the same machine, so every session would show
# the notice — or the banner — twice, and a line you see twice is one you start
# skipping. That is the failure the whole trigger exists to avoid.
#
# Matched by BASENAME, not by path, because the point is "another priest, not
# another tool": somebody else's hook under a differently-named file is none of
# our business and is left alone.
trigger_foreign() { # <event> <src>
  [ -f "$SETTINGS_FILE" ] || return 1
  command -v jq >/dev/null 2>&1 || return 1
  jq -e --arg e "$1" --arg c "$2" --arg b "/hooks/${2##*/}" \
     '[.hooks[$e][]?.hooks[]?.command
       | select(endswith($b) and . != $c)] | length > 0' \
     "$SETTINGS_FILE" >/dev/null 2>&1
}

trigger_add() { # <event> <matcher> <src> <label>
  local ev="$1" matcher="$2" src="$3" label="$4"
  trigger_installed "$ev" "$src" && { ok "$label already registered"; return 0; }
  # A hook from another checkout is REPLACED rather than joined. Installing is a
  # claim of ownership over it; two of them is never what anybody meant.
  if trigger_foreign "$ev" "$src"; then
    warn "a $label from another priest checkout was registered — replacing it"
    trigger_write "$ev" "$src" "$matcher" '
      .hooks[$e] = [
        .hooks[$e][]
        | .hooks = [ .hooks[]? | select((.command // "") | endswith($b) | not) ]
        | select((.hooks | length) > 0)
      ]
    ' || return 1
  fi
  # The matcher is omitted entirely when empty rather than written as "", because
  # SessionStart entries carry no matcher and an empty one there is noise in
  # somebody's settings file.
  trigger_write "$ev" "$src" "$matcher" '
    .hooks //= {} | .hooks[$e] //= []
    | .hooks[$e] += [ (if $m == "" then {} else {matcher: $m} end)
                      + {hooks: [{type: "command", command: $c}]} ]
  ' && ok "$label → $src"
}

trigger_remove() { # <event> <src>
  trigger_installed "$1" "$2" || return 1
  trigger_write "$1" "$2" "" '
    .hooks[$e] = [
      .hooks[$e][]
      | .hooks = [ .hooks[]? | select(.command != $c) ]
      | select((.hooks | length) > 0)
    ]
    | if (.hooks[$e] | length) == 0 then del(.hooks[$e]) else . end
    | if (.hooks | length) == 0 then del(.hooks) else . end
  '
}

say()  { printf '%s\n' "$*"; }
ok()   { printf '  ok    %s\n' "$*"; }
warn() { printf '  warn  %s\n' "$*"; }
err()  { printf '  ERROR %s\n' "$*" >&2; }

# --- remote install: clone/refresh the managed clone, then run ITS installer ---
# Everything downstream is unchanged; the only difference is which checkout the
# symlinks point at. Pinned to the newest release TAG, never the branch tip: a tag
# is something someone decided to ship.
if [ "$FROM_REMOTE" -eq 1 ]; then
  command -v git >/dev/null 2>&1 || { echo "install: git is required for --from-remote" >&2; exit 1; }
  printf 'Installing priest from %s\n\n' "$REMOTE_URL"

  if [ -d "$MANAGED/.git" ]; then
    printf '  ok    reusing managed clone at %s\n' "$MANAGED"
    GIT_TERMINAL_PROMPT=0 git -C "$MANAGED" remote set-url origin "$REMOTE_URL" 2>/dev/null || true
    GIT_TERMINAL_PROMPT=0 git -C "$MANAGED" fetch --tags --quiet origin \
      || { echo "  ERROR cannot fetch from $REMOTE_URL" >&2; exit 1; }
  else
    mkdir -p "$(dirname "$MANAGED")" || { echo "install: cannot create parent of $MANAGED" >&2; exit 1; }
    printf '  ..    cloning into %s\n' "$MANAGED"
    GIT_TERMINAL_PROMPT=0 git clone --quiet "$REMOTE_URL" "$MANAGED" \
      || { echo "  ERROR clone failed - check access to $REMOTE_URL" >&2; exit 1; }
  fi

  tag="$(git -C "$MANAGED" tag -l 'v[0-9]*' | sed 's/^v//' | sort -V | tail -1)"
  if [ -n "$tag" ]; then
    git -C "$MANAGED" -c advice.detachedHead=false checkout --quiet "refs/tags/v$tag" \
      || { echo "  ERROR cannot check out v$tag" >&2; exit 1; }
    printf '  ok    at release v%s\n' "$tag"
  else
    printf '  warn  no release tags yet - using the default branch\n'
  fi
  printf '\n'

  # Hand over to the cloned installer so the links point into the clone.
  exec bash "$MANAGED/install.sh" --prefix "$BIN_DIR"
fi

# --- is a path a symlink we own? -------------------------------------------
owned() {
  [ -L "$1" ] || return 1
  case "$(readlink "$1")" in "$SELF"/bin/*) return 0 ;; *) return 1 ;; esac
}

# --- uninstall -------------------------------------------------------------
if [ "$MODE" = "uninstall" ]; then
  say "Removing priest from $BIN_DIR"
  n=0
  for c in "${CMDS[@]}"; do
    t="$BIN_DIR/$c"
    if owned "$t"; then rm -f "$t"; ok "removed $c"; n=$((n+1))
    elif [ -e "$t" ]; then warn "$c exists but is not ours — left alone"
    fi
  done
  for sk in "${SKILLS[@]}"; do
    if [ -L "$SKILL_DIR/$sk" ] && [ "$(readlink "$SKILL_DIR/$sk")" = "$SELF/skills/$sk" ]; then
      rm -f "$SKILL_DIR/$sk"; ok "removed the /$sk skill"; n=$((n+1))
    elif [ -e "$SKILL_DIR/$sk" ]; then
      warn "$SKILL_DIR/$sk exists but is not ours — left alone"
    fi
  done
  for sk in ${RETIRED_SKILLS[@]+"${RETIRED_SKILLS[@]}"}; do
    if [ -L "$SKILL_DIR/$sk" ] && case "$(readlink "$SKILL_DIR/$sk")" in "$SELF/skills/"*) true ;; *) false ;; esac; then
      rm -f "$SKILL_DIR/$sk"; ok "removed the retired /$sk skill"; n=$((n+1))
    fi
  done
  for row in "${TRIGGERS[@]}"; do
    IFS='|' read -r ev matcher src label key <<< "$row"
    if trigger_installed "$ev" "$src"; then
      if trigger_remove "$ev" "$src"; then ok "removed the $label"; n=$((n+1))
      else warn "the $label is registered but could not be removed — $SETTINGS_FILE"
      fi
    fi
  done
  # The one case trigger_installed cannot distinguish. Saying nothing here would
  # leave a hook behind after an uninstall that reported success, which is the
  # failure this whole section is supposed to make impossible. Asked per SOURCE
  # rather than per row, so a two-event hook is reported once.
  while IFS= read -r src; do
    [ -n "$src" ] || continue
    if trigger_unremovable "$src"; then
      warn "jq is not installed, so $(basename "$src") could NOT be removed."
      warn "  It is still registered in $SETTINGS_FILE."
      warn "  Install jq and re-run --uninstall, or delete the entry naming:"
      warn "  $src"
    fi
  done <<< "$(trigger_sources)"
  say ""
  say "Removed $n link(s). The checkout at $SELF is untouched, and so is the"
  say "decisions ledger — it is machine-wide, not per checkout:"
  say "  $(ledger_path)"
  exit 0
fi

# --- check -----------------------------------------------------------------
if [ "$MODE" = "check" ]; then
  say "priest install check"
  say "  source : $SELF"
  say "  bin dir: $BIN_DIR"
  say ""
  for c in "${CMDS[@]}"; do
    t="$BIN_DIR/$c"
    if owned "$t"; then ok "$c → $(readlink "$t")"
    elif [ -e "$t" ]; then warn "$c present but not ours: $(readlink "$t" 2>/dev/null || echo 'regular file')"
    else say "  ---   $c not installed"
    fi
  done
  for sk in "${SKILLS[@]}"; do
    if [ -L "$SKILL_DIR/$sk" ]; then ok "/$sk skill → $(readlink "$SKILL_DIR/$sk")"
    elif [ -e "$SKILL_DIR/$sk" ]; then warn "$SKILL_DIR/$sk present but not ours"
    else say "  ---   /$sk skill not installed"; fi
  done
  for row in "${TRIGGERS[@]}"; do
    IFS='|' read -r ev matcher src label key <<< "$row"
    if trigger_installed "$ev" "$src"; then
      ok "$label registered in $SETTINGS_FILE"
      say "  ---   and currently $(priest-config get "$key" 2>/dev/null || echo '?') (priest-config get $key)"
    else
      say "  ---   $label not registered"
    fi
  done
  _unremovable=0
  while IFS= read -r src; do
    [ -n "$src" ] || continue
    trigger_unremovable "$src" && _unremovable=1
  done <<< "$(trigger_sources)"
  if [ "$_unremovable" -eq 1 ]; then
    # trigger_installed answers 1 for BOTH "absent" and "cannot tell", and --check
    # is the one mode whose entire job is to report accurately — so reporting the
    # ambiguity as a clean "not registered" would be the single most misleading
    # line this script can print. Uninstall already distinguishes these; check
    # had been left inferring from the weaker question.
    warn "cannot tell: jq is not installed, but $SETTINGS_FILE names a priest hook"
    warn "  install jq and re-run --check to get a real answer"
  fi
  say ""
  if command -v priest-shadow >/dev/null 2>&1; then
    ok "priest-shadow resolves on PATH: $(command -v priest-shadow)"
  else
    warn "priest-shadow is not on PATH"
  fi
  exit 0
fi

# --- install ---------------------------------------------------------------
say "Installing priest from $SELF"
say ""

# 1. dependencies. jq and shasum are load-bearing (the classifier and the dedup
#    signature); git is needed to read the plugin commit for the drift pin.
say "Dependencies"
missing=0
for c in bash jq git shasum; do
  if command -v "$c" >/dev/null 2>&1; then ok "$c ($(command -v "$c"))"
  else err "$c not found"; missing=1; fi
done
[ "$missing" -eq 0 ] || { say ""; err "install aborted — install the missing tools first"; exit 1; }

# 2. the workflow. priest is a caller; without priest-crusher it has nothing to read.
#    It is NOT a sibling clone: it ships in this repo at plugins/priest-crusher, which
#    is the first place priest_plugin_root probes. So a miss here is a partial
#    checkout or a plugin_root pin aimed elsewhere, never something to go and
#    fetch — and the advice below says that instead of sending anyone cloning.
say ""
say "priest-crusher-plugin"
if plugin="$( . "$SELF/lib/priest-lib.sh"; priest_plugin_root 2>/dev/null )" && [ -n "$plugin" ]; then
  ok "found at $plugin"
else
  # Not fatal — the plugin may be installed later — but the old wording stopped
  # here, and "the install will still complete" was true in a way that misled:
  # eight commands hard-die on this, so the install completed and first use did
  # not. Name the one command that fixes it instead of the variable to export.
  warn "not found — every priest command needs it, and will fail until it resolves"
  warn "it ships in this repo at plugins/priest-crusher, so this means the checkout is"
  warn "incomplete, or plugin_root is pinned elsewhere. Check the pin first:"
  warn "  priest-config show | grep plugin_root"
fi

# 3. link
say ""
say "Linking into $BIN_DIR"
mkdir -p "$BIN_DIR" || { err "cannot create $BIN_DIR"; exit 1; }
for c in "${CMDS[@]}"; do
  src="$SELF/bin/$c"; t="$BIN_DIR/$c"
  [ -f "$src" ] || { err "missing source: $src"; exit 1; }
  chmod +x "$src"
  if [ -e "$t" ] || [ -L "$t" ]; then
    if owned "$t"; then rm -f "$t"        # ours: refresh it
    else err "$t exists and is not ours — refusing to overwrite"; exit 1; fi
  fi
  ln -s "$src" "$t" || { err "failed to link $c"; exit 1; }
  ok "$c"
done

# 4. the skills — the entry points the user actually types
say ""
say "Linking skills into $SKILL_DIR"
mkdir -p "$SKILL_DIR" || { err "cannot create $SKILL_DIR"; exit 1; }
for sk in "${SKILLS[@]}"; do
  [ -f "$SELF/skills/$sk/SKILL.md" ] || { err "missing skill source: skills/$sk/SKILL.md"; exit 1; }
  if [ -e "$SKILL_DIR/$sk" ] || [ -L "$SKILL_DIR/$sk" ]; then
    if [ -L "$SKILL_DIR/$sk" ] && [ "$(readlink "$SKILL_DIR/$sk")" = "$SELF/skills/$sk" ]; then
      rm -f "$SKILL_DIR/$sk"
    else
      err "$SKILL_DIR/$sk exists and is not ours — refusing to overwrite"; exit 1
    fi
  fi
  ln -s "$SELF/skills/$sk" "$SKILL_DIR/$sk" || { err "failed to link /$sk"; exit 1; }
  ok "/$sk available"
done
# Retired names, swept on INSTALL as well as uninstall — an update is an install,
# and it is the path across which the orphans appear.
for sk in ${RETIRED_SKILLS[@]+"${RETIRED_SKILLS[@]}"}; do
  if [ -L "$SKILL_DIR/$sk" ] && case "$(readlink "$SKILL_DIR/$sk")" in "$SELF/skills/"*) true ;; *) false ;; esac; then
    if [ "$sk" = priest-crusher-qa ]; then
      rm -f "$SKILL_DIR/$sk" && ok "removed the retired /$sk link (the skill was removed; QA is now /priest-prowler)"
    else
      rm -f "$SKILL_DIR/$sk" && ok "removed the retired /$sk link (now /priest-${sk#priest-crusher-})"
    fi
  fi
done
for c in ${RETIRED_CMDS[@]+"${RETIRED_CMDS[@]}"}; do
  if [ -L "$BIN_DIR/$c" ] && case "$(readlink "$BIN_DIR/$c")" in "$SELF/bin/"*) true ;; *) false ;; esac; then
    rm -f "$BIN_DIR/$c" && ok "removed the retired $c link"
  fi
done
say "        (restart Claude Code, or start a new session, to pick them up)"

# 4b. the trigger — the one thing priest installs that runs without being typed
say ""
say "triggers"
if [ "$WITH_TRIGGER" -eq 1 ]; then
  for row in "${TRIGGERS[@]}"; do
    IFS='|' read -r ev matcher src label key <<< "$row"
    if [ -x "$src" ]; then
      trigger_add "$ev" "$matcher" "$src" "$label" || true
    else
      warn "$(basename "$src") is missing or not executable — $label not registered"
    fi
  done
  say "        they surface things, and may do nothing else — no decision, no"
  say "        send, no write to a run. Silence them individually with:"
  for row in "${TRIGGERS[@]}"; do
    IFS='|' read -r ev matcher src label key <<< "$row"
    printf '%s\n' "$key"
  done | sort -u | while read -r key; do
    say "          priest-config set $key $(trigger_off_value "$key")"
  done
  say "        remove them all with --uninstall."
else
  say "  ---   skipped (--no-trigger)"
fi

# 5. PATH
say ""
say "PATH"
case ":$PATH:" in
  *":$BIN_DIR:"*) ok "$BIN_DIR is on PATH" ;;
  *) warn "$BIN_DIR is NOT on PATH — add this to your shell profile:"
     say "        export PATH=\"$BIN_DIR:\$PATH\"" ;;
esac

# 6. verify. An install that leaves a broken classifier on PATH is worse than no
#    install, so the real suite runs here rather than a smoke test.
say ""
say "Verifying"
if bash "$SELF/tests/classify.test.sh" >/dev/null 2>&1; then ok "classifier tests pass"
else err "classifier tests FAIL — the installed commands are not trustworthy"; exit 1; fi

if bash "$SELF/tests/shadow.test.sh" >/dev/null 2>&1; then ok "poller tests pass (incl. the read-only proof)"
else err "poller tests FAIL — the installed commands are not trustworthy"; exit 1; fi

# The symlink is the thing we just created, so exercise it rather than the source.
# `--help` rather than the old `--stats`: that flag went with the decision corpus,
# and what is being proved here is that the link resolves back to its lib/ — which
# any subcommand that loads the library demonstrates.
if "$BIN_DIR/priest-shadow" --help >/dev/null 2>&1; then ok "installed symlink resolves its lib correctly"
else err "the installed symlink cannot find lib/ — resolution is broken"; exit 1; fi

drift_note=""
if bash "$SELF/bin/priest-contract-drift" >/dev/null 2>&1; then ok "contract in sync with the installed plugin"
else
  case $? in
    3) warn "contract has DRIFTED from the installed plugin"
       drift_note="run priest-contract-drift and re-verify docs/CONTRACT.md before trusting a classification" ;;
    *) warn "drift check could not run (plugin missing?)" ;;
  esac
fi

say ""
say "Installed."
say ""
say "priest runs ONLY when you invoke it. It ships no hook, no cron, and no launch"
say "agent — /priest is a skill, which means it fires when you type it and never"
say "otherwise. The bin/ commands are read-only diagnostics."
say ""
say "  /priest <task>                 drive a plugin workflow end to end (the entry point)"
say ""
say "  priest-metrics report          time to handover, extra time, and tokens per step"
say "  priest-estimator --repo <c>    how well each run's own estimate predicted its cost"
say "  priest-rework --repo <c>       whether a later change rewrote a run's lines (Q1)"
say "  priest-reversal --repo <c>     whether a person undid it: revert, changes-requested, gate reject (Q2)"
say "  priest-leakage --repo <c>      whether the fix was already in the input the run was handed"
say "  priest-prior-art --repo <c> --files <p>   what earlier runs parked about those files"
say "  priest-retro --state <s> --loop-cause <c> why the loop ran as long as it did (2i)"
say "  priest-policy show             standing answers for the procedural gates"
say "  priest-shadow --repo <clone>   classify pending surfaces, log, act on nothing"
say "  priest-pending --repo <clone>  what is blocked on you right now"

say "  priest-label --next            label one blind, from the inputs priest had"
say "  priest-shadow --stats          progress toward the Step-1 exit criterion"
say "  priest-contract-drift          is CONTRACT.md still describing the plugin?"
say ""
say "The log lands in $(ledger_path) — one per MACHINE, not per checkout."
if [ -f "$SELF/VERSION" ]; then
  say ""
  say "Version $(tr -d ' \t\n\r' < "$SELF/VERSION") - check for updates with priest-check-version,"
  say "apply them with priest-update. There is still no background check: priest ships"
  say "no hooks, so /priest looks once at Phase 0 and otherwise only when you ask."
  say "What it does with what it finds is auto_update, which defaults to applying it"
  say "without asking. priest-config set auto_update ask|never changes that."
fi
[ -n "$drift_note" ] && say "NOTE: $drift_note"
exit 0
