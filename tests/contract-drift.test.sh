#!/usr/bin/env bash
# contract-drift.test.sh — the drift checker must not file an error row for its
# own clean run.
#
# THE POINT OF THIS FILE. `bin/priest-contract-drift` exits 0 on a healthy tree,
# and for one release it ALSO appended {"command":"priest-contract-drift",
# "kind":"err","line":166} to the error log every single time it ran. The command
# said it was fine and its own instrument said it had failed.
#
# Two bugs stacked, and only the second is the interesting one:
#
#   1. The cache probe named `plugins/cache/priest-crusher-plugin/priest-crusher`.
#      The v0.61.0 rename moved that path, so an install predating it — which is
#      every install on the machine this was found on — matched nothing and left
#      $cached empty. Fixed by probing BOTH layouts, the same move the run root
#      already makes with a list rather than a current-plus-legacy pair.
#
#   2. The guard was `[ -n "$cached" ] && warn …`, and it was the LAST statement
#      in its `if` branch. A false test there is status 1, the enclosing `if`
#      inherits it, and the ERR trap fires at `fi`. This is a shell idiom that is
#      correct everywhere except in tail position, which is exactly where it is
#      easiest to write and hardest to see.
#
# WHY THE TEST IS SHAPED THIS WAY. A false err row is worse than a missing one: the
# error log's whole job is to be the place a real failure shows up, and a command
# that writes to it on every clean run makes that log unreadable by burying the
# signal in its own noise. So the assertion is not "the command works" — it is the
# NEGATIVE one, that a clean run leaves the log byte-identical. Nothing else in the
# suite holds that for any command, and this is the second command found doing it.
#
# Usage: bash tests/contract-drift.test.sh

set -uo pipefail

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
CMD="$REPO/bin/priest-contract-drift"

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

# Settings isolation, for the reason every other suite gives: a developer's own
# config must not decide whether an assertion is vacuous.
export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"

# The error log is the SUBJECT here rather than a nuisance, so this file cannot
# take run-all.sh's usual /dev/null diversion — a log that discards everything
# would pass the central assertion without testing it. It gets a real file in the
# scratch dir instead, and never touches the machine's own log.
ERRLOG="$TMP/errors.jsonl"
: > "$ERRLOG"
export PRIEST_ERROR_LOG="$ERRLOG"

# An empty config dir is the condition that triggered the bug: no plugin cache
# under EITHER layout, so the probe finds nothing and $cached is empty. Pointing
# CLAUDE_CONFIG_DIR at a directory that exists but holds no cache is therefore the
# test's whole setup — not a convenience, the reproducer.
export CLAUDE_CONFIG_DIR="$TMP/claude"
mkdir -p "$CLAUDE_CONFIG_DIR"

# --- 1. a clean run exits 0 ------------------------------------------------
out="$(cd "$REPO" && "$CMD" 2>&1)"; rc=$?
if [ "$rc" -eq 0 ]; then
  ok "exits 0 with no plugin cache present"
else
  bad "expected exit 0 with no plugin cache, got $rc"
  printf '%s\n' "$out" | sed 's/^/     /'
fi

# --- 2. …and files no error row --------------------------------------------
# The assertion the whole file exists for. Counted rather than diffed so the
# failure message can say how many rows appeared.
rows="$(wc -l < "$ERRLOG" | tr -d ' ')"
if [ "$rows" -eq 0 ]; then
  ok "a clean run appends no row to the error log"
else
  bad "a clean run appended $rows row(s) to the error log"
  sed 's/^/     /' "$ERRLOG"
fi

# --- 3. and specifically no `err` row naming this command -------------------
# Narrower than 2 and kept separate, because a future change that legitimately
# records a `usage` row should not have to weaken the check that matters.
if command -v jq >/dev/null 2>&1; then
  errs="$(jq -r 'select(.command == "priest-contract-drift" and .kind == "err") | .line' \
            "$ERRLOG" 2>/dev/null | tr '\n' ' ')"
  if [ -z "$errs" ]; then
    ok "no kind=err row attributed to priest-contract-drift"
  else
    bad "kind=err row(s) attributed to priest-contract-drift at line(s): $errs"
  fi
else
  printf 'skip no jq — row-shape assertion not run\n'
fi

# --- 4. the probe names a layout that can actually exist --------------------
# Guards bug 1 directly. Both cache layouts must be named, because dropping either
# one silently reintroduces the empty-$cached condition on half the installs —
# and an empty $cached is only harmless now because bug 2 is fixed.
for layout in 'priest-crusher-plugin/priest-crusher' 'crusher-plugin/crusher'; do
  if grep -q "$layout" "$CMD"; then
    ok "cache probe names the $layout layout"
  else
    bad "cache probe no longer names the $layout layout"
  fi
done

# --- 5. the guard is not in tail position with `&&` -------------------------
# The mechanical half of bug 2, asserted against the source rather than against
# behaviour, because behaviour only reveals it when $cached happens to be empty —
# which is precisely the case a developer with a populated cache never hits.
if grep -qE '^\s*\[ -n "\$cached" \] &&' "$CMD"; then
  bad 'the `[ -n "$cached" ] && warn` tail-position guard is back — it leaks status 1'
else
  ok 'the cache-version warning is guarded by an `if`, not a tail-position `&&`'
fi

printf '\n%s: %d passed, %d failed\n' "$(basename "$0")" "$pass" "$fail"
[ "$fail" -eq 0 ]
