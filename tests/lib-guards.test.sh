#!/usr/bin/env bash
# lib-guards.test.sh — two guards in lib/priest-lib.sh that every command depends
# on and nothing exercised.
#
# WHY THIS SUITE EXISTS. Both guards were found by mutation, not by reading: the
# lines were deleted, the full suite was run, and it passed. That is the whole
# case for the file — a guard no test fails without is a comment with a syntax
# error budget, and both of these are load-bearing in ways their call sites make
# invisible.
#
#   priest_require        35 calls across 31 files in bin/. The ONLY test that
#                         mentioned it was tests/progress.test.sh, which greps the
#                         source for the literal string `priest_require jq` — it
#                         asserts the call is WRITTEN, never that it REFUSES. So
#                         deleting the `exit 1` left every command running to
#                         completion without jq, and nothing went red.
#
#   priest_state_age_sec  the clock-skew floor. Its output is fed straight to
#                         classify.jq as $age_sec, and classify.jq routes ANY
#                         negative to the unknown branch (an escalation). So a
#                         file with a future mtime — an NFS mount, a VM resumed
#                         from a snapshot, a clock stepped back — turns a healthy
#                         live turn into a page for a human. The guard's own
#                         comment says it exists to keep a live turn out of the
#                         corpus; nothing held it there.
#
# Both are asserted BEHAVIOURALLY: the refusal is proven by a side effect that
# does not happen, and the floor by the value a caller actually receives. Neither
# reads the source, on purpose — reading the source is what missed them.
#
# Usage: bash tests/lib-guards.test.sh

set -uo pipefail

export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"
# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
LIB="$REPO/lib/priest-lib.sh"

[ -f "$LIB" ] || { echo "FAIL: $LIB not found"; exit 1; }

TMP="$(mktemp -d)"; TMP="$(cd -P "$TMP" && pwd)"; trap 'rm -rf "$TMP"' EXIT

pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

# A throwaway command that sources the lib and then runs whatever the caller
# wrote. Deliberately does NOT install the ERR trap: these two guards are about
# refusing and clamping, not about recording, and a trap here would couple this
# suite to tests/error-capture.test.sh's subject.
mkcmd() { # <name> <body...>
  local n="$1"; shift
  { printf '#!/usr/bin/env bash\nset -uo pipefail\n. "%s"\n' "$LIB"
    printf '%s\n' "$@"; } > "$TMP/$n"
  chmod +x "$TMP/$n"
}

# ==========================================================================
# A — priest_require refuses, and the refusal STOPS the command
# ==========================================================================
#
# The marker file is the whole point. Asserting only the exit code would pass
# against a guard that printed, returned 1, and let the caller carry on — which
# is exactly what the mutation produced, because the callers do not check its
# status. What must hold is that nothing after the call runs.

mkcmd needs_missing \
  'priest_require priest-no-such-dependency-xyz' \
  'printf proceeded > "$1"'
MARKER="$TMP/proceeded"
ERR="$("$TMP/needs_missing" "$MARKER" 2>&1)"; rc=$?

[ "$rc" -eq 1 ] && ok "a missing dependency exits 1" \
                || bad "a missing dependency exited $rc"

if [ -e "$MARKER" ]; then
  bad "execution continued past the guard — the refusal did not stop the command"
else
  ok "…and nothing after the guard runs (the refusal is a stop, not a warning)"
fi

case "$ERR" in
  *priest-no-such-dependency-xyz*)
    ok "…and the message names the command that is missing" ;;
  *) bad "the refusal does not name the missing command: $ERR" ;;
esac

# The other direction, so the check above is a discrimination rather than a
# command that always fails. `sh` is required by POSIX and present wherever bash
# is, so this cannot itself become an environment-dependent skip.
mkcmd needs_present \
  'priest_require sh' \
  'printf proceeded > "$1"'
MARKER2="$TMP/proceeded2"
"$TMP/needs_present" "$MARKER2" >/dev/null 2>&1; rc=$?
if [ "$rc" -eq 0 ] && [ -e "$MARKER2" ]; then
  ok "a satisfied dependency is silent and execution continues"
else
  bad "a present dependency was refused (rc=$rc, marker=$([ -e "$MARKER2" ] && echo yes || echo no))"
fi

# ==========================================================================
# B — priest_state_age_sec floors a future mtime at 0
# ==========================================================================
#
# Three values, and they are three different meanings rather than three numbers:
# a real age, the unknown sentinel, and the clamp. classify.jq reads < 0 as "this
# read could not tell", so the clamp is what keeps clock skew out of that branch.

age_of() { # <file> -> whatever a caller would receive
  mkcmd probe_age 'priest_state_age_sec "$1"'
  "$TMP/probe_age" "$1" 2>/dev/null
}

FRESH="$TMP/fresh.json"; printf '{}' > "$FRESH"
A_FRESH="$(age_of "$FRESH")"
case "$A_FRESH" in
  ''|*[!0-9-]*) bad "a fresh file produced a non-numeric age: '$A_FRESH'" ;;
  *) if [ "$A_FRESH" -ge 0 ] && [ "$A_FRESH" -lt 60 ]; then
       ok "self-check: a just-written file reads as a small non-negative age ($A_FRESH s)"
     else bad "a just-written file reads as ${A_FRESH}s — the probe is measuring something else"; fi ;;
esac

FUTURE="$TMP/future.json"; printf '{}' > "$FUTURE"
touch -t 203001010000 "$FUTURE"
A_FUTURE="$(age_of "$FUTURE")"
if [ "$A_FUTURE" = "0" ]; then
  ok "a future mtime is clamped to 0 — clock skew reads as just-written"
else
  bad "a future mtime produced '$A_FUTURE'; classify.jq routes any negative to the unknown branch, so this pages a human for a live run"
fi

# The sentinel must survive the clamp. Flooring at 0 too eagerly would erase the
# difference between "written in the future" and "could not be read at all", and
# the second must stay an escalation.
A_MISSING="$(age_of "$TMP/no-such-file.json")"
if [ "$A_MISSING" = "-1" ]; then
  ok "…while an unreadable file still returns -1, so 'unknown' stays distinct from 'fresh'"
else
  bad "an unreadable file returned '$A_MISSING', not the -1 sentinel classify.jq expects"
fi

# --- priest_git survives the caller's IFS ----------------------------------
#
# `$PRIEST_GIT_ENV` is unquoted on purpose — it has to split into the `env -u …`
# words — which means it splits on whatever IFS the CALLER left set. The standard
# idiom for reading a tab-separated row in this codebase is
# `while IFS=$'\t' read -r a b`, and inside one of those the whole string stayed a
# single word: the shell looked for a command literally named
# `env -u GIT_DIR -u GIT_WORK_TREE …`, got 127, and every call site swallowed it
# through `$(… 2>/dev/null)`. Not an error — an empty answer. Three runs sitting on
# the default branch reported as never-landed, which reads as "nothing to measure".
#
# Asserted behaviourally, from inside a loop that sets IFS, because that is the
# only shape that reproduces it. Reading the source is what let it through.
echo "== priest_git =="

GITREPO="$TMP/gitrepo"
mkdir -p "$GITREPO"
( cd "$GITREPO" && git init -q -b main 2>/dev/null || { git init -q; git checkout -q -b main; } )
printf 'x\n' > "$GITREPO/f.txt"
GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t.t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t.t \
  git -C "$GITREPO" add -A >/dev/null 2>&1
GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t.t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t.t \
  git -C "$GITREPO" commit -qm init >/dev/null 2>&1

# THE SHAPE THAT REPRODUCES IT is `IFS=$'\t' read … <<< "$(priest_git …)"`, and no
# other. A bare `IFS=$'\t' read` inside a while-loop header does NOT leak into the
# body — that much is bash-correct. What does leak is the assignment on the SAME
# simple command as the here-string: bash applies `IFS=` before it expands the
# command substitution, so the substitution runs with the tab IFS in force. That is
# how a library helper broke by being called correctly: the callers were using an
# ordinary idiom, and it was the callee that came apart.
#
# No caller pairs the two today — this test is the only place in the tree that unpacks
# `priest_git` through a here-string — so the shape below is the whole of what holds
# the guard. That makes it the test rather than an incidental way of writing one: a
# version written against the loop header passes with the guard removed, which is why
# the here-string is spelled out here instead of tidied into the more readable loop.
GOT="$(bash -c '
  . "$1" 2>/dev/null
  IFS=$'"'"'\t'"'"' read -r a b <<< "$(priest_git -C "$2" rev-parse --verify -q main 2>/dev/null)"
  printf "%s" "$a"' _ "$LIB" "$GITREPO")"
if [ -n "$GOT" ]; then
  ok "priest_git resolves a ref under the IFS the here-string idiom leaves in force"
else
  bad "priest_git returned nothing under IFS=tab — \$PRIEST_GIT_ENV split as one word"
fi

# And it still does what it is FOR: an inherited GIT_DIR must not redirect it.
OTHER="$TMP/other"
mkdir -p "$OTHER"
( cd "$OTHER" && git init -q -b main 2>/dev/null || { git init -q; git checkout -q -b main; } )
REDIR="$(bash -c '
  . "$1" 2>/dev/null
  export GIT_DIR="$3/.git"
  priest_git -C "$2" rev-parse --verify -q main 2>/dev/null' _ "$LIB" "$GITREPO" "$OTHER")"
if [ -n "$REDIR" ]; then
  ok "…and an inherited GIT_DIR still does not redirect it — the guard survived the fix"
else
  bad "an inherited GIT_DIR redirected priest_git; the env clearing is not working"
fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
