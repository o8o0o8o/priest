#!/usr/bin/env bash
# install.sh — put priest's commands on PATH.
#
# Installs two things: the /priest skill (the entry point you type) and the
# commands in bin/. Most are read-only diagnostics; the exceptions are
# priest-decide, priest-label and priest-policy, which write priest's OWN files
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
# a copy would go stale silently. It also keeps decisions.jsonl in the repo, where
# DESIGN §5 says the calibration corpus lives — the commands resolve their own
# symlink back to the checkout, so the log follows the source, not the link.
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
# Every executable in bin/ is linked. There is no repo-only tier: README.md
# documents all of them as user-facing, and tests/install.test.sh asserts the two
# lists agree, so a command added to bin/ without a line here is a test failure
# rather than a command a user silently cannot invoke.
CMDS=(priest-amend priest-analyze priest-attach priest-census priest-check-version priest-config priest-context priest-contract-drift priest-decide priest-decompose priest-dispatch priest-distil priest-estimator priest-final-review priest-harvest priest-inquest priest-label priest-ledger priest-migrate-stores priest-op priest-pending priest-plan-summary priest-policy priest-prior-art priest-progress priest-purge priest-reconcile priest-release priest-report priest-retro priest-rework priest-route-sources priest-send priest-shadow priest-sound priest-sustain priest-update priest-void-floor priest-withhold)
# SKILLS are the user-typed entry points. `priest` is the dispatcher; `lurker`,
# `ripper` and `gleaner` are the three optional pipeline stages (docs/PIPELINE.md). Linking a skill
# does NOT make it ambient — a skill runs only when a human types its name, which
# is exactly the distinction the note below draws and the reason all four may be
# installed without breaking "priest never runs except when a human runs it".
# Where the /priest skill goes so it is available in every project, not just this
# one. A skill runs ONLY when the user types /priest — installing it does not make
# priest ambient, which is the distinction tests/no-silent-invocation.test.sh
# enforces: skills are user-invoked, hooks fire on their own. We install the former
# and never the latter.
SKILLS=(priest lurker ripper gleaner)
SKILL_DIR="${PRIEST_SKILL_DIR:-${CLAUDE_CONFIG_DIR:-$HOME/.claude}/skills}"
BIN_DIR="${PRIEST_BIN_DIR:-$HOME/.local/bin}"
MODE="install"

REMOTE_URL="${PRIEST_REPO_URL:-git@github.com:o8o0o8o/priest.git}"
MANAGED="${PRIEST_SRC_DIR:-${CLAUDE_CONFIG_DIR:-$HOME/.claude}/priest/src}"
FROM_REMOTE=0

while [ $# -gt 0 ]; do
  case "$1" in
    --from-remote) FROM_REMOTE=1 ;;
    --repo-url)  shift; REMOTE_URL="${1:-}"; [ -n "$REMOTE_URL" ] || { echo "install: --repo-url needs a URL" >&2; exit 1; } ;;
    --prefix)    shift; BIN_DIR="${1:-}"; [ -n "$BIN_DIR" ] || { echo "install: --prefix needs a dir" >&2; exit 1; } ;;
    --check)     MODE="check" ;;
    --uninstall) MODE="uninstall" ;;
    -h|--help)   sed -n '2,24p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *)           echo "install: unknown argument: $1" >&2; exit 1 ;;
  esac
  shift
done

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
  # The plugin link, if this checkout placed one. Deliberately NOT decided by
  # priest_plugin_install_is_ours: that predicate needs `jq`, and this block
  # runs BEFORE the dependency check below, so on a jq-less machine it would
  # answer "not ours" about a link priest itself created and we would refuse to
  # remove it. The question here is narrower and needs no dependency — is this
  # path a symlink resolving to OUR plugins/crusher — which readlink answers.
  if [ -d "$SELF/plugins/crusher" ]; then
    plugin_src_abs="$( cd -P "$SELF/plugins/crusher" && pwd )"
    while IFS= read -r cand; do
      [ -n "$cand" ] || continue
      case "${cand##*/}" in *.bak-[0-9]*) continue ;; esac
      if [ -L "$cand" ] && [ "$( cd -P "$cand" 2>/dev/null && pwd )" = "$plugin_src_abs" ]; then
        rm -f "$cand"; ok "removed the plugin link"; n=$((n+1))
        say "        $cand"
        say "        the link is gone and nothing was restored in its place"
        # Name EVERY backup, not the first. The install step appends -2, -3 ...
        # when a timestamp name is taken, so several backups for one path is an
        # ordinary state, and pointing at an arbitrary one implies it is the only
        # one. An unmatched glob expands to the literal pattern, hence the -e test.
        nbak=0
        for b in "$cand".bak-*; do [ -e "$b" ] || continue; nbak=$((nbak+1)); done
        if [ "$nbak" -gt 0 ]; then
          say "        $nbak earlier backup(s) are still on disk, untouched:"
          for b in "$cand".bak-*; do [ -e "$b" ] || continue; say "          $b"; done
        fi
      elif [ -L "$cand" ]; then
        warn "$cand is a link elsewhere — left alone"
      elif [ -d "$cand" ]; then
        warn "$cand is a directory rather than our link — left alone"
      fi
    done <<EOF
$( . "$SELF/lib/priest-lib.sh"; priest_plugin_nested_candidates 'hooks/crusher-resume-list.sh' )
EOF
  fi
  say ""
  say "Removed $n link(s). The checkout at $SELF is untouched,"
  say "including decisions.jsonl if you had accumulated any."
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
  # The plugin install. Same readlink-only test as --uninstall, and for the same
  # reason: this block also runs before the `jq` dependency check.
  #
  # Every candidate is reported, not the first. The locator walks the
  # marketplaces tree AND the cache tree, so a machine can hold an owned link in
  # each — "the" candidate would under-report exactly the layout that motivated
  # the nested probe. The not-installed line therefore prints only when NONE of
  # them was ours, so it can never appear beside an `ok`.
  if [ -d "$SELF/plugins/crusher" ]; then
    plugin_src_abs="$( cd -P "$SELF/plugins/crusher" && pwd )"
    plugin_ours=0
    while IFS= read -r cand; do
      [ -n "$cand" ] || continue
      case "${cand##*/}" in *.bak-[0-9]*) continue ;; esac
      if [ -L "$cand" ] && [ "$( cd -P "$cand" 2>/dev/null && pwd )" = "$plugin_src_abs" ]; then
        ok "plugin install → $(readlink "$cand")"
        plugin_ours=$((plugin_ours+1))
      elif [ -L "$cand" ]; then
        warn "plugin install present but not ours: $cand → $(readlink "$cand")"
      elif [ -d "$cand" ]; then
        warn "plugin install present but not ours: $cand is a copy, not a link"
      fi
    done <<EOF
$( . "$SELF/lib/priest-lib.sh"; priest_plugin_nested_candidates 'hooks/crusher-resume-list.sh' )
EOF
    [ "$plugin_ours" -gt 0 ] || say "  ---   plugin install not linked to this checkout"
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

# 2. the sibling plugin. priest is a caller; without crusher-plugin it has
#    nothing to read. Not fatal — the plugin may be installed later — but a
#    warning, because every command needs it at runtime.
say ""
say "crusher-plugin"
if plugin="$( . "$SELF/lib/priest-lib.sh"; priest_plugin_root 2>/dev/null )" && [ -n "$plugin" ]; then
  ok "found at $plugin"
else
  # Not fatal — the plugin may be installed later — but the old wording stopped
  # here, and "the install will still complete" was true in a way that misled:
  # eight commands hard-die on this, so the install completed and first use did
  # not. Name the one command that fixes it instead of the variable to export.
  warn "not found — every priest command needs it, and will fail until it resolves"
  warn "clone crusher-plugin beside this repo, or point priest at an existing one:"
  warn "  priest-config set plugin_root /path/to/crusher-plugin"
fi

# 2b. the plugin INSTALL — link it, do not leave a copy.
#
# Claude Code installs a `directory`-source marketplace by COPYING the directory
# into its plugins tree, and re-copies only on an explicit update. The version
# in plugin.json keys that path, so a plugin whose version does not move is
# never refreshed and never gets a new directory either: the copy silently ages
# against the checkout it came from. Measured on this repo — the installed copy
# sat eight days and ~40 files behind, with three files absent from it entirely,
# while every run executed it.
#
# That is the same failure this installer already avoids for bin/ and skills/,
# for the reason stated at the top of this file, so the fix is the same one: a
# link instead of a copy. A symlink is passive — it runs nothing, schedules
# nothing, and registers nothing — which is why this is admissible here where a
# background refresh job would not be (CLAUDE.md; tests/no-silent-invocation.test.sh).
#
# It is deliberately NOT an install of the plugin. Nothing is created for a user
# who has never installed it; this only repairs a path Claude Code already made.
say ""
say "Plugin install"
if ! command -v jq >/dev/null 2>&1; then
  warn "jq unavailable — cannot read the plugin registration, skipping"
else
  plugin_src="$SELF/plugins/crusher"
  if [ ! -d "$plugin_src" ]; then
    say "  ---   no vendored plugin in this checkout — nothing to link"
  else
    linked=0; foreign=0; seen=0
    while IFS= read -r cand; do
      [ -n "$cand" ] || continue
      # Skip the backups this step itself makes. A displaced copy keeps the
      # marker file the locator searches on, so without this every backup ever
      # taken is re-reported as a foreign install on every subsequent run — the
      # warning list grows with the number of repairs, and a `warn` that is
      # really our own debris trains the reader to skim past the ones that are
      # not. They are deliberately left on disk, so they must be ignored here
      # rather than cleaned up.
      case "${cand##*/}" in *.bak-[0-9]*) continue ;; esac
      seen=$((seen+1))
      if [ -L "$cand" ]; then
        # A link is somebody's deliberate act. Ours is the one that already
        # points at this checkout; anything else is left exactly as it is —
        # its target may be a checkout this script knows nothing about.
        if [ "$(cd -P "$cand" 2>/dev/null && pwd)" = "$(cd -P "$plugin_src" && pwd)" ]; then
          ok "already linked: $cand"
        else
          warn "linked elsewhere, left alone: $cand -> $(readlink "$cand")"
          foreign=$((foreign+1))
        fi
        continue
      fi
      if ! ( . "$SELF/lib/priest-lib.sh"; priest_plugin_install_is_ours "$cand" ); then
        warn "not this checkout's install, left alone: $cand"
        foreign=$((foreign+1))
        continue
      fi
      # Ours, and a real directory: a stale copy. NEVER delete it — move it
      # aside and say where it went. Probe for a free name rather than
      # overwriting one: this loop can move several candidates inside a single
      # second, so a bare timestamp collides in ordinary use, not just in a
      # rerun.
      bak=""; ts="$(date -u +%Y%m%d%H%M%S)"
      for n in "" -2 -3 -4 -5 -6 -7 -8 -9; do
        if [ ! -e "$cand.bak-$ts$n" ]; then bak="$cand.bak-$ts$n"; break; fi
      done
      if [ -z "$bak" ]; then
        err "cannot find a free backup name beside $cand — refusing to overwrite one"
        exit 1
      fi
      # If this move fails, STOP. Falling through to create the link is the one
      # sequence here that would destroy the copy this step exists to preserve.
      if ! mv "$cand" "$bak"; then
        err "could not move the stale copy aside: $cand"
        exit 1
      fi
      if ! ln -s "$plugin_src" "$cand"; then
        err "moved the copy to $bak but could not link $cand — restore it with:"
        err "  mv \"$bak\" \"$cand\""
        exit 1
      fi
      ok "relinked $cand -> $plugin_src"
      say "        the copy it replaced is at $bak"
      say "        undo with: rm \"$cand\" && mv \"$bak\" \"$cand\""
      linked=$((linked+1))
    done <<EOF
$( . "$SELF/lib/priest-lib.sh"; priest_plugin_nested_candidates 'hooks/crusher-resume-list.sh' )
EOF
    if [ "$seen" -eq 0 ]; then
      say "  ---   the plugin is not installed — nothing to link"
      say "        (this step repairs an existing install; it never creates one)"
    fi
  fi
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
say "        (restart Claude Code, or start a new session, to pick them up)"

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
if "$BIN_DIR/priest-shadow" --stats >/dev/null 2>&1; then ok "installed symlink resolves its lib correctly"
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
say "  priest-analyze --repo <clone>  what happened, and what was decided without you"
say "  priest-estimator --repo <c>    how well each run's own estimate predicted its cost"
say "  priest-rework --repo <c>       whether a later change rewrote a run's lines (Q1)"
say "  priest-prior-art --repo <c> --files <p>   what earlier runs parked about those files"
say "  priest-retro --state <s> --loop-cause <c> why the loop ran as long as it did (2i)"
say "  priest-policy show             standing answers for the procedural gates"
say "  priest-shadow --repo <clone>   classify pending surfaces, log, act on nothing"
say "  priest-pending --repo <clone>  what is blocked on you right now"
say "  priest-decide --state <s>      record a decision AT the gate, before resuming"
say "  priest-label --next            label one blind, from the inputs priest had"
say "  priest-shadow --stats          progress toward the Step-1 exit criterion"
say "  priest-contract-drift          is CONTRACT.md still describing the plugin?"
say ""
say "The log lands in $SELF/decisions.jsonl (uncommitted, per DESIGN §5)."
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
