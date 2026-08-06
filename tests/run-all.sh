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

for t in "$HERE"/*.test.sh; do
  printf '\n=== %s ===\n' "$(basename "$t")"
  bash "$t" || rc=1
done

printf '\n=== contract drift ===\n'
if bash "$HERE/../bin/priest-contract-drift"; then
  :
else
  status=$?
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
