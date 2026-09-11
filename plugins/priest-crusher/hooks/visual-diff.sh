#!/usr/bin/env bash
# visual-diff.sh — render the delta between a before/after screenshot pair, and
# refuse a pair that does not have one.
#
# NOT a hook. A helper the priest-crusher orchestrator invokes from Phase 3 (right after
# the "after" shot is captured) and Phase 5 (to embed the result).
#
# WHY THIS EXISTS. Two side-by-side screenshots put the whole burden of finding
# the delta on the reviewer, and they do not fail when there is no delta to find.
# A real run shipped a pair whose two images were visually identical — only the
# caption differed — and every prose rule demanding "a real before/after pair"
# was satisfied by it. Prose could not catch that; a byte comparison can.
#
# Two outputs, because they answer different questions:
#   visual-diff.png     WHERE to look — changed pixels in magenta over a dimmed
#                       shot, boxed. Reads a colour/size/spacing change.
#   visual-overlay.png  WHAT moved — the pair blended 50/50. Reads a shifted
#                       baseline or a resized box, which a mask flattens.
#
# Usage:
#   visual-diff.sh --before <png> --after <png> --out-dir <dir> [--threshold N]
#                  [--min-pct F] [--no-images]
#
# Exit codes (the load-bearing output — see PROOF below):
#   0  comparable, and the pair genuinely differs   -> a usable visual proof
#   2  comparable, and the pair is IDENTICAL        -> the pair proves nothing
#   3  not comparable (missing / undecodable / size mismatch), or no python3
#   1  usage error
#
# PROOF. Exit 2 and exit 3 both mean the run has NO visual proof. Neither may be
# reported as a passing visual AC: 2 is "the pair shows nothing", 3 is "there was
# no pair to compare". Per the INCONCLUSIVE floor a visual AC in either state is
# INCONCLUSIVE — never PASS on the strength of a code proxy, and never a STOP.
#
# Failure policy: FAIL LOUD ON THE EXIT CODE, FAIL OPEN ON THE RENDERS. A missing
# python3 or an unwritable out-dir never aborts a run — but it never returns 0
# either, because 0 is the claim "a reviewer can see the change here".

set -uo pipefail

self_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
py="$self_dir/lib/visual-diff.py"

emit_unavailable() {
  printf '{\n  "comparable": false,\n  "engine": "unavailable",\n  "reason": "%s"\n}\n' "$1"
}

if [[ $# -eq 0 || " $* " == *" --help "* || " $* " == *" -h "* ]]; then
  sed -n '2,40p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
  exit 1
fi

if [[ ! -f "$py" ]]; then
  emit_unavailable "helper not found at $py"
  exit 3
fi

python_bin=""
for cand in python3 python; do
  if command -v "$cand" >/dev/null 2>&1; then
    # Reject a python2 that answers to `python`.
    if "$cand" -c 'import sys; sys.exit(0 if sys.version_info[0] >= 3 else 1)' >/dev/null 2>&1; then
      python_bin="$cand"
      break
    fi
  fi
done

if [[ -z "$python_bin" ]]; then
  emit_unavailable "no python3 on PATH — cannot compute a pixel diff, so this run has no rendered visual delta (the AC is INCONCLUSIVE, not a pass)"
  exit 3
fi

exec "$python_bin" "$py" "$@"
