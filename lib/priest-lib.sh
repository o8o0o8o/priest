#!/usr/bin/env bash
# The priest shell library — the umbrella every command sources.
#
# THIS FILE DEFINES NOTHING. It loads six modules that do, and it stays at this
# path because 31 commands in bin/ name it directly. Splitting the library behind
# an umbrella is what let the modules exist without touching a single one of
# those bootstraps or their `# shellcheck source=` directives.
#
# WHY THE MODULES ARE FLAT FILES UNDER lib/. Several sweeps in tests/ glob
# `lib/*.sh` NON-recursively — tests/lifecycle-skills.test.sh builds its scan list
# that way, and it is what holds the rule that nothing writes a run's STATE.json
# from outside the run. A module in a subdirectory would take the relocated code
# out of that sweep silently: no suite would go red, and the guard would simply
# stop covering it. Flat is load-bearing, not tidy.
#
# ORDER IS DOCUMENTATION, NOT A DEPENDENCY. Nothing here runs at source time —
# every top-level line in every module is a constant assignment — and bash
# resolves a function call when it is called, not when it is defined. So a
# module may call into one loaded after it. The order below reads bottom-up
# through the layers (what everything fails through, then what it reads, then
# where things are) because that is how the library is easiest to learn, not
# because a different order would break.
#
# THE ONE REAL ORDERING RULE IS INSIDE A MODULE, not between them:
# lib/priest-paths.sh assigns PRIEST_RUN_DIRNAME from PRIEST_RUN_LAYOUTS at source
# time, so those two lines must stay together and in that order. Separate them and
# the dirname is read from an array that does not exist yet. All 31 bootstraps run
# under `set -u`, so on every real path it aborts there with
# `PRIEST_RUN_LAYOUTS[0]: unbound variable` — loud, and measured rather than
# assumed: AC4(b) of the split reversed the two lines on a copy and watched it
# happen. Without `set -u` the same reversal is silent, the dirname comes back
# empty, and every run-path resolution points somewhere wrong.

# The directory this file lives in, with symlinks resolved. `cd -P … && pwd`
# rather than a bare `dirname`, matching the resolver every bin/ command already
# uses: this file is only ever reached by a real path today (install.sh symlinks
# bin/ and never copies lib/), and the defensive form costs nothing if that
# changes.
_priest_lib_dir="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=./priest-errors.sh
. "$_priest_lib_dir/priest-errors.sh"
# shellcheck source=./priest-settings.sh
. "$_priest_lib_dir/priest-settings.sh"
# shellcheck source=./priest-git.sh
. "$_priest_lib_dir/priest-git.sh"
# shellcheck source=./priest-paths.sh
. "$_priest_lib_dir/priest-paths.sh"
# shellcheck source=./priest-schema.sh
. "$_priest_lib_dir/priest-schema.sh"
# shellcheck source=./priest-present.sh
. "$_priest_lib_dir/priest-present.sh"

unset _priest_lib_dir
