#!/usr/bin/env bash
# run-root.sh — the ONE place the on-disk run root is named.
#
# Runs live at `<worktree>/.priest/crusher/<branch>/`. They used to live at
# `<worktree>/.crusher/<branch>/`, and the move happened because crusher is part
# of priest and is never distributed alone: one gitignored directory holds both
# halves' state instead of two that have to be kept in sync.
#
# The legacy fallback is for RUNS ALREADY ON DISK, not for a supported second
# layout. A clone that has `.crusher/` and no `.priest/crusher/` keeps resolving
# to the old root, so a run in flight at the moment of the move stays reachable.
# Once `.priest/crusher/` exists, the new root wins and the old one is inert.
#
# Callers: source this and use `crusher_run_root <project_dir>`; spell the
# literal nowhere else.

CRUSHER_RUN_DIRNAME="${CRUSHER_RUN_DIRNAME:-.priest/crusher}"
CRUSHER_LEGACY_RUN_DIRNAME=".crusher"

# crusher_run_root [project_dir]
#   Echoes the run root for that worktree — the new path unless only the legacy
#   one exists. Never creates anything.
crusher_run_root() {
  local d="${1:-$PWD}"
  if [ ! -d "$d/$CRUSHER_RUN_DIRNAME" ] && [ -d "$d/$CRUSHER_LEGACY_RUN_DIRNAME" ]; then
    printf '%s/%s\n' "$d" "$CRUSHER_LEGACY_RUN_DIRNAME"
    return 0
  fi
  printf '%s/%s\n' "$d" "$CRUSHER_RUN_DIRNAME"
}
