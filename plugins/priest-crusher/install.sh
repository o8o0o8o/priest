#!/usr/bin/env bash
# install.sh — symlink priest-crusher skills + agent + hooks into ~/.claude/,
# and print the settings JSON to merge into ~/.claude/settings.json.
#
# Usage:
#   ./install.sh           # symlink + print settings to stdout
#   ./install.sh --copy    # copy files instead of symlinking (for offline use)
#   ./install.sh --uninstall
#
# Idempotent: re-running replaces existing symlinks that point into this repo
# and leaves unrelated files alone.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CLAUDE_DIR="${CLAUDE_DIR:-$HOME/.claude}"
SKILLS_DIR="$CLAUDE_DIR/skills"
AGENTS_DIR="$CLAUDE_DIR/agents"

SKILLS=(priest-crusher priest-crusher-plan priest-crusher-implement priest-crusher-verify priest-crusher-code-review priest-crusher-security-review priest-crusher-qa priest-crusher-commit priest-crusher-fix priest-crusher-docs priest-crusher-release priest-crusher-stats)
AGENTS=(task-execution-verifier.md)

# SKILLS THIS PLUGIN USED TO SHIP, kept so an update cleans up after itself. Both moved
# to priest — the resume picker and the worktree cleanup — and a link installed under
# the old name points into THIS checkout, so this installer is the only one that can
# remove it: priest's own retired list carries the same two names, and its ownership
# check correctly refuses to touch a link into somebody else's tree.
#
# Without this, updating across the move leaves `/priest-crusher-resume` and
# `/priest-crusher-gc` in a shared skills directory pointing at paths that no longer
# exist. Nothing errors — a broken skill link is a skill that does not load — so the
# user keeps a command that silently does nothing and has no reason to connect it to
# the update.
RETIRED_SKILLS=(priest-crusher-resume priest-crusher-gc)

MODE="link"
case "${1:-}" in
  --copy) MODE="copy" ;;
  --uninstall) MODE="uninstall" ;;
  "" ) ;;
  *) echo "Unknown flag: $1" >&2; exit 2 ;;
esac

check_prereqs() {
  local missing=()
  for tool in git gh jq bash; do
    command -v "$tool" >/dev/null 2>&1 || missing+=("$tool")
  done
  if (( ${#missing[@]} > 0 )); then
    echo "Missing required tools: ${missing[*]}" >&2
    echo "Install them before continuing. See README.md 'Hard prerequisites'." >&2
    exit 1
  fi
}

link_or_copy() {
  local src="$1" dest="$2"
  if [[ -L "$dest" || -e "$dest" ]]; then
    if [[ -L "$dest" ]] && [[ "$(readlink "$dest")" == "$src" ]]; then
      echo "  ok   $dest"
      return
    fi
    echo "  skip $dest (already exists, not managed by this installer)"
    return
  fi
  if [[ "$MODE" == "copy" ]]; then
    cp -R "$src" "$dest"
    echo "  copy $dest"
  else
    ln -s "$src" "$dest"
    echo "  link $dest"
  fi
}

# Tracks copy-mode (or foreign) leftovers that uninstall can't safely auto-remove.
LEFTOVERS=()

unlink_if_ours() {
  local dest="$1" expected_src="$2"
  if [[ -L "$dest" ]] && [[ "$(readlink "$dest")" == "$expected_src" ]]; then
    rm "$dest"
    echo "  rm   $dest"
  elif [[ -e "$dest" ]]; then
    # Could be a --copy install (a real file/dir, not a symlink) or a foreign
    # file the user manages. We never auto-delete real files — they may hold
    # user edits — but we DO surface them so a copy-mode uninstall isn't silent.
    echo "  skip $dest (not a symlink into this repo — left in place)"
    LEFTOVERS+=("$dest")
  fi
}

install() {
  cat <<'BANNER'
────────────────────────────────────────────────────────────────────
NOTE: The recommended install is the plugin marketplace, which auto-wires
the skills, agent, AND all hooks (no settings.json editing). priest-crusher ships
inside priest, so the marketplace is THIS DIRECTORY -- there is no separate
repository to add:

    /plugin marketplace add "$(cd "$(dirname "$0")" && pwd)"
    /plugin install priest-crusher@priest-crusher-plugin

This install.sh is the offline / development fallback (symlinks + a
hooks snippet you merge by hand). Continuing with that now.
────────────────────────────────────────────────────────────────────
BANNER
  mkdir -p "$SKILLS_DIR" "$AGENTS_DIR"
  echo "Installing skills into $SKILLS_DIR:"
  for s in "${SKILLS[@]}"; do
    link_or_copy "$REPO_ROOT/skills/$s" "$SKILLS_DIR/$s"
  done
  # Retired names, swept on INSTALL as well as uninstall — an update is an install, and
  # it is the path across which the orphans appear. A user who updates rather than
  # uninstalling would otherwise keep the dead link forever.
  for s in ${RETIRED_SKILLS[@]+"${RETIRED_SKILLS[@]}"}; do
    if [[ -L "$SKILLS_DIR/$s" ]] && [[ "$(readlink "$SKILLS_DIR/$s")" == "$REPO_ROOT/skills/$s" ]]; then
      rm "$SKILLS_DIR/$s"
      echo "  rm   $SKILLS_DIR/$s (retired — it is /priest-${s#priest-crusher-} now)"
    fi
  done
  echo "Installing agents into $AGENTS_DIR:"
  for a in "${AGENTS[@]}"; do
    link_or_copy "$REPO_ROOT/agents/$a" "$AGENTS_DIR/$a"
  done
  print_settings
}

uninstall() {
  echo "Removing symlinks from $SKILLS_DIR:"
  for s in "${SKILLS[@]}" ${RETIRED_SKILLS[@]+"${RETIRED_SKILLS[@]}"}; do
    unlink_if_ours "$SKILLS_DIR/$s" "$REPO_ROOT/skills/$s"
  done
  echo "Removing symlinks from $AGENTS_DIR:"
  for a in "${AGENTS[@]}"; do
    unlink_if_ours "$AGENTS_DIR/$a" "$REPO_ROOT/agents/$a"
  done
  echo
  if (( ${#LEFTOVERS[@]} > 0 )); then
    echo "These were installed with --copy (or are not managed by this installer)"
    echo "and were NOT removed (they may contain edits). Remove manually if desired:"
    for p in "${LEFTOVERS[@]}"; do echo "  rm -rf $p"; done
    echo
  fi
  echo "Note: hooks and permissions entries in ~/.claude/settings.json were"
  echo "not modified. Remove them manually if you no longer want them."
}

print_settings() {
  cat <<EOF

────────────────────────────────────────────────────────────────────
Next step: merge the following into ~/.claude/settings.json.
Do NOT replace the file — preserve your existing keys.
Paths below are absolute and point at this clone ($REPO_ROOT).
────────────────────────────────────────────────────────────────────

{
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "Bash",
        "hooks": [
          { "type": "command", "command": "$REPO_ROOT/hooks/stamp-run-clock.sh" },
          { "type": "command", "command": "$REPO_ROOT/hooks/block-ai-attribution.sh" },
          { "type": "command", "command": "$REPO_ROOT/hooks/validate-pr-diagram.sh" },
          { "type": "command", "command": "$REPO_ROOT/hooks/enforce-gates.sh" },
          { "type": "command", "command": "$REPO_ROOT/hooks/warn-checkout-drift.sh" },
          { "type": "command", "command": "$REPO_ROOT/hooks/guard-dangerous-ops.sh" }
        ]
      }
    ],
    "Stop": [
      {
        "matcher": "",
        "hooks": [
          { "type": "command", "command": "$REPO_ROOT/hooks/stamp-run-clock.sh" },
          { "type": "command", "command": "$REPO_ROOT/hooks/prevent-mid-protocol-stall.sh" },
          { "type": "command", "command": "$REPO_ROOT/hooks/record-outcome.sh" }
        ]
      }
    ],
    "UserPromptSubmit": [
      {
        "matcher": "",
        "hooks": [
          { "type": "command", "command": "$REPO_ROOT/hooks/inject-history-reminder.sh" }
        ]
      }
    ]
  }
}

If you already have entries under "hooks.PreToolUse", "hooks.Stop",
"hooks.SessionStart", or "hooks.UserPromptSubmit", append to the existing arrays
rather than overwriting them.

(inject-history-reminder.sh is wired but stays OFF until you enable it with
 settings.sh set history_reminder_enabled true — see README.)
EOF
}

check_prereqs

# Ensure hook scripts are executable.
chmod +x "$REPO_ROOT"/hooks/*.sh 2>/dev/null || true

case "$MODE" in
  link|copy) install ;;
  uninstall) uninstall ;;
esac
