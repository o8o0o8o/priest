#!/usr/bin/env bash
# run-all.sh — every test in this repo, plus the contract drift check.
#
# The drift check is part of the suite on purpose: a classifier that passes its
# fixtures while the plugin has moved underneath it is passing against a contract
# nobody is holding up any more.
#
# Usage: bash tests/run-all.sh

set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
rc=0

# --- the error log is an instrument; do not run the suite through it ---------
#
# Every command in bin/ installs an ERR trap that appends a row to
# `error_log` — a real usability signal about which refusals people hit. The
# suite deliberately provokes hundreds of failures (a whole file of them is
# "label must be one of…"), the log is a ROTATING 1000-row window, and it sits
# at that cap on any machine that has been used. So a bare suite run silently
# evicts the oldest real rows and replaces them with fixtures: the instrument
# measures the test suite instead of the user.
#
# Measured before this existed: one full run produced 74 rows, into a log
# already at 1000. Exactly ONE of the 35 test files diverted the log for itself
# — the pattern was there, it was simply never applied suite-wide.
#
# A caller-supplied value wins, so a developer debugging the recorder can still
# point this wherever they like.
if [ -z "${PRIEST_ERROR_LOG:-}" ]; then
  PRIEST_ERROR_LOG="$(mktemp -t priest-suite-errors)" || {
    printf 'run-all.sh: could not create a scratch error log; refusing to run the\n' >&2
    printf 'suite through the real one. Set PRIEST_ERROR_LOG yourself.\n' >&2
    exit 1
  }
  trap 'rm -f "$PRIEST_ERROR_LOG"' EXIT
  printf 'error log diverted for this run: %s\n' "$PRIEST_ERROR_LOG"
fi
export PRIEST_ERROR_LOG

for t in "$HERE"/*.test.sh; do
  printf '\n=== %s ===\n' "$(basename "$t")"
  bash "$t" || rc=1
done

# --- contract drift ---------------------------------------------------------
#
# Run bare, this check verifies the in-repo copy, exits 0, and prints that the
# LOADED plugin — the one a session actually runs — was not verified: "this is
# not a clean bill of health". A suite that accepts its own disclaimer as a pass
# cannot fail on the drift class that matters most, which is the whole reason
# `--loaded` exists.
#
# So: resolve the loaded plugin the way skills/priest/SKILL.md documents, pass
# `--loaded` when one is there, and say in one line which mode ran either way.
# The mode is reported rather than assumed, because "it passed" means two
# different things here and the difference is invisible otherwise.
loaded=""
cache="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/cache/crusher-plugin/crusher"
if [ -n "${PRIEST_LOADED_PLUGIN:-}" ] && [ -d "${PRIEST_LOADED_PLUGIN}" ]; then
  loaded="$PRIEST_LOADED_PLUGIN"
elif [ -d "$cache" ]; then
  # ANCHORED at both ends, and the `$` is the whole point. Unanchored, this matched
  # `0.41.0.bak-20260902113112` — a BACKUP directory — and the suite then reported
  # `mode: --loaded <that backup>`, which is a stronger claim than anything it ran.
  # A cache holding only backups must resolve to nothing, so the BARE block prints
  # and says so.
  d="$(ls -1 "$cache" 2>/dev/null | grep -E '^[0-9]+\.[0-9]+\.[0-9]+$' \
       | sort -t. -k1,1n -k2,2n -k3,3n | tail -1)"
  [ -n "$d" ] && [ -d "$cache/$d" ] && loaded="$cache/$d"
fi

# The root the FIELD checks will read, which is not necessarily the one resolved
# above. `priest_plugin_root()` returns the pin when set and otherwise falls through
# to the vendored copy, so a `--loaded` root that is neither produces a check about
# a different plugin than the mode line names. Mirrored here for those two cases
# rather than assumed.
checked="${PRIEST_PLUGIN_ROOT:-$(cd "$HERE/../plugins/crusher" 2>/dev/null && pwd)}"

printf '\n=== contract drift ===\n'
if [ -n "$loaded" ]; then
  if [ -z "$checked" ]; then
    # An empty `checked` is a FAILED RESOLUTION, not a root that happens to differ.
    # Routing it through the mismatch template printed "the field checks read  — a
    # DIFFERENT root": a blank where a path should be, which reads as a comparison
    # that was made rather than one that could not be. Say which it was.
    printf 'mode: --loaded %s\n' "$loaded"
    printf '      but the root the field checks read could NOT be resolved here, so\n'
    printf '      whether it matches is unknown. Treat the check below as covering an\n'
    printf '      unidentified root.\n'
  elif [ "$loaded" != "$checked" ]; then
    printf 'mode: --loaded %s\n' "$loaded"
    printf '      but the field checks read %s — a DIFFERENT root.\n' "$checked"
    printf '      Two roots can carry one version, so the version match does not close\n'
    printf '      this. Set PRIEST_PLUGIN_ROOT to the same root to check what ran.\n'
  else
    printf 'mode: --loaded %s (the field checks read this same root)\n' "$loaded"
  fi
  bash "$HERE/../bin/priest-contract-drift" --loaded "$loaded" --scan "$HERE/.."
else
  printf 'mode: BARE — no loaded plugin could be resolved on this machine, so only\n'
  printf '      the vendored copy was checked and only prose was compared to prose.\n'
  printf '      A drift in the plugin a session actually runs would NOT fail here.\n'
  printf '      Set PRIEST_LOADED_PLUGIN=<plugin root> to close that gap.\n'
  bash "$HERE/../bin/priest-contract-drift" --scan "$HERE/.."
fi
status=$?
if [ "$status" -ne 0 ]; then
  if [ "$status" -eq 3 ]; then
    printf '\nNOTE: drift is not a test failure — it means CONTRACT.md needs re-verifying\n'
    printf 'against the plugin before the classifier can be trusted against live runs.\n'
  else
    rc=1
  fi
fi

printf '\n'
[ "$rc" -eq 0 ] && printf 'all suites passed\n' || printf 'FAILURES\n'
exit "$rc"
