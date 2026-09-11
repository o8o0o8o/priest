#!/usr/bin/env bash
# run-root.sh — the ONE place the on-disk run root is named.
#
# Runs live at `<worktree>/.priest/priest-crusher/<branch>/`. They used to live at
# `<worktree>/.crusher/<branch>/`, and the move happened because priest-crusher is part
# of priest and is never distributed alone: one gitignored directory holds both
# halves' state instead of two that have to be kept in sync.
#
# The legacy fallback is for RUNS ALREADY ON DISK, not for a supported second
# layout. A clone that has `.crusher/` and no `.priest/priest-crusher/` keeps resolving
# to the old root, so a run in flight at the moment of the move stays reachable.
# Once `.priest/priest-crusher/` exists, the new root wins and the old one is inert.
#
# Callers: source this and use `priest_crusher_run_root <project_dir>`; spell the
# literal nowhere else.

CRUSHER_RUN_DIRNAME="${CRUSHER_RUN_DIRNAME:-.priest/priest-crusher}"

# Every layout a run may sit in, newest first. TWO MOVES ARE RECORDED, NOT ONE:
# `.crusher/` → `.priest/crusher/` when the workflow became part of priest and one
# gitignored directory started holding both halves, and `.priest/crusher/` →
# `.priest/priest-crusher/` when every shipped skill took the `priest-` prefix and
# this segment came to name the plugin.
#
# The head is spliced in rather than written twice, so the CRUSHER_RUN_DIRNAME
# test seam above still overrides where a NEW run goes.
CRUSHER_RUN_LAYOUTS=("$CRUSHER_RUN_DIRNAME" ".priest/crusher" ".crusher")

# priest_crusher_run_root [project_dir]
#   Echoes the run root for that worktree — the first layout that EXISTS, else the
#   current one. Never creates anything.
priest_crusher_run_root() {
  local d="${1:-$PWD}" layout
  for layout in "${CRUSHER_RUN_LAYOUTS[@]}"; do
    [ -d "$d/$layout" ] && { printf '%s/%s\n' "$d" "$layout"; return 0; }
  done
  printf '%s/%s\n' "$d" "$CRUSHER_RUN_DIRNAME"
}
