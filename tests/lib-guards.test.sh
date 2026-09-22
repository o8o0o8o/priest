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

# --- no function defined in lib/ is referenced nowhere else --------------------
#
# AUDIT.md finding 10: three functions in the library were called by nothing at all,
# including tests. All three are gone now and the sweep below finds no replacement —
# which is exactly why it needs a negative it carries itself. A sweep whose only
# assertion is "found none" on a tree where there are none is green whether or not it
# works, and this dispatch has already shipped three checks with that shape.
#
# SCOPED TO lib/*.sh, not lib/priest-lib.sh. The audit counted 48 functions in that
# one file; it now defines NONE — its own header says "THIS FILE DEFINES NOTHING. It
# loads six modules that do" — so the audit's literal subject would make this check
# permanently vacuous. The umbrella is still swept; it simply contributes zero.
#
# REFERENCES ARE COUNTED ON NON-COMMENT LINES ONLY. A plain grep counts a function
# merely *discussed* in prose as used, and this library's own header discusses
# priest_git at length. Counting comments would mean a function that became dead in
# code while staying famous in documentation is never flagged — the silent direction.
#
# WHAT THIS SWEEP CANNOT SEE. Four shapes, each measured absent from this tree today
# and recorded rather than engineered against — the same treatment this run's plan
# already gave two others (a function called through a dynamically built name, and
# `export -f`), because code to close a case that does not exist is code no test
# exercises:
#
#   two modules defining the SAME unreferenced name — each counts the other's
#     definition line as a caller, so neither is flagged. Zero duplicate names
#     across the seven modules today.
#   a NESTED definition — the extraction is anchored to column 1, so
#     lib/priest-paths.sh:413's `  resolve_via_git()` is not swept. That is why the
#     count below says TOP-LEVEL: there are 48 `() {` definitions in lib/ and 47 of
#     them are top-level. That one is called twice inside its own enclosing function.
#   a reference living only in skills/*.md PROSE — the comment filter drops shell
#     `#` lines, not markdown body text. All 47 have a non-comment reference under
#     bin/, lib/, hooks/, tests/ or install.sh, so none currently depends on prose.
#   a name reached only through `eval` or a dispatch table.
#
# The first three were found by review rather than by reading, and each is the
# false-NEGATIVE direction — a dead function going unflagged. Worth closing if any
# becomes reachable; not worth closing while none is.
lib_modules() { ls "$REPO"/lib/*.sh; }

# <module-dir> -> "<function> <module>" per function defined there
defs_in() {
  local m f
  for m in "$1"/*.sh; do
    [ -f "$m" ] || continue
    grep -oE '^[a-zA-Z_][a-zA-Z0-9_]*[[:space:]]*\(\)' "$m" | sed 's/[[:space:]]*()//' \
      | while read -r f; do [ -n "$f" ] && printf '%s %s\n' "$f" "$m"; done
  done
}

# <function> <its own module> -> reference count outside its own definition
refs_to() {
  local f="$1" own="$2" n
  n="$(grep -rhw "$f" "$REPO"/bin "$REPO"/lib "$REPO"/hooks "$REPO"/tests "$REPO"/skills "$REPO"/install.sh 2>/dev/null \
       | grep -vE '^[[:space:]]*#' | wc -l | tr -d ' ')"
  # its own definition line is not a reference to itself
  printf '%s' "$(( n - $(grep -cE "^${f}[[:space:]]*\(\)" "$own") ))"
}

N_MOD="$(lib_modules | wc -l | tr -d ' ')"
[ "$N_MOD" -ge 5 ] && ok "self-check: swept $N_MOD lib/ modules" \
                   || bad "self-check: only $N_MOD lib/ module(s) found — the glob is not reaching lib/"

DEFS="$TMP/defs.txt"; defs_in "$REPO/lib" > "$DEFS"
N_FN="$(wc -l < "$DEFS" | tr -d ' ')"
[ "$N_FN" -gt 20 ] && ok "self-check: …defining $N_FN top-level functions between them" \
                   || bad "self-check: only $N_FN function(s) extracted — the definition pattern stopped matching"

DEAD=""
while read -r f own; do
  [ -n "$f" ] || continue
  [ "$(refs_to "$f" "$own")" -le 0 ] && DEAD="$DEAD $f"
done < "$DEFS"
[ -z "$DEAD" ] && ok "every function defined in lib/ is referenced somewhere else" \
               || bad "these lib/ functions are referenced nowhere else:$DEAD"

# THE NEGATIVE. Planted into a temp module, never into a tracked one: the sweep must
# still flag a function that nothing calls, or the assertion above is decoration.
#
# THE GHOST SCORES ONE REFERENCE, AND IT COMES FROM THE CASE PATTERN BELOW — not from
# the printf that plants it. `refs_to` greps with -w, and the printf writes
# `\npriest_ghost_unreferenced()`, where the escaped newline leaves no word boundary
# before the name, so that line is never counted. The only -w hit refs_to COUNTS is the
# case arm below — this paragraph is a second -w hit, since the backticks around the
# name supply the boundary the printf's `\n` does not, and it is excluded only because
# refs_to drops comment lines first. That is what puts the ghost on n=1, which the
# definition-line subtraction then takes to zero — the same path a real
# single-definition function walks, which is the point of the plant.
#
# So the line to leave alone is the case arm. Rewrite it to match on something other
# than the literal name and the ghost scores zero, flags at -1, and the negative stops
# telling a working subtraction from a deleted one — measured by doing it: with the arm
# rewritten, the suite passes identically whether the subtraction is there or not.
PLANT="$TMP/plantlib"; mkdir -p "$PLANT"
printf '#!/usr/bin/env bash\npriest_ghost_unreferenced() { :; }\n' > "$PLANT/priest-ghost.sh"
GHOST_DEFS="$TMP/ghost-defs.txt"; defs_in "$PLANT" > "$GHOST_DEFS"
GHOST_DEAD=""
while read -r f own; do
  [ -n "$f" ] || continue
  [ "$(refs_to "$f" "$own")" -le 0 ] && GHOST_DEAD="$GHOST_DEAD $f"
done < "$GHOST_DEFS"
case "$GHOST_DEAD" in
  *priest_ghost_unreferenced*) ok "…and an unreferenced one is flagged, so the sweep can fail" ;;
  *) bad "a planted unreferenced function went unflagged — this sweep cannot fail" ;;
esac

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
