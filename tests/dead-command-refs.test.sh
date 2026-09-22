#!/usr/bin/env bash
# dead-command-refs.test.sh — no priest-* name in bin/ or hooks/ is a name with
# nothing behind it.
#
# WHY THIS SUITE EXISTS. Three commands printed the name of a deleted command, and
# every doc-consistency suite that would have caught it had itself been deleted:
#
#   bin/priest-pending      detail:   priest-analyze --repo <clone> --run <run>
#   bin/priest-config       Gather it with:  priest-migrate-stores
#   bin/priest-reconcile    Note: ... bin/priest-decide writes snapshots/<state_sig>
#
# The first is the one that earns a test rather than an edit: it is emitted for EVERY
# blocked run, and hooks/priest-notify.sh pipes it out at SessionStart. One of the three
# triggers priest is allowed to ship was telling people to run a command that is not
# installed. An edit fixes that once; this file is what stops it coming back.
#
# IT READS EVERY NON-COMMENT LINE, AND THAT IS THE DESIGN RATHER THAN A SHORTCUT.
# The obvious design is to read only lines that PRINT — a printf, an echo, a heredoc
# body, an error helper — since "shipped output must not name a dead command" is the
# actual rule. That design was built, and it failed four times in the same way, each
# time caught by a different reviewer and each time by missing one more shape:
#
#   a jq program's string literal        bin/priest-pending's `detail:` line, the very
#                                        site this file was written for
#   a heredoc body                       bin/priest-reconcile's refusal, naming three
#   a priest_die argument                ~10 call sites in bin/
#   a file-local print wrapper           `say() { printf … }` in bin/priest-release
#   ...called mid-line                   `|| say "… priest-check-version …"` (:187)
#   ...calling another local wrapper     bad() -> say() -> printf, in priest-contract-drift
#
# A grammar of output shapes is a thing you are always one shape behind on, and the
# comment describing it is a thing you are always one correction behind on. So there is
# no grammar. Every line that is not a whole-line comment is read, and a name is judged
# by whether the TREE has anything behind it. That over-reads — it sees names in code
# that never prints — and over-reading is the right direction: the cost is a false
# positive, which is loud and takes one minute to dismiss, against a false negative,
# which is silent and is the entire defect this file exists to catch.
#
# What it gives up, stated plainly: it is no longer a check about OUTPUT. It cannot tell
# a dead name a user is told to type from a dead name in an unreachable branch. Both are
# worth fixing, so it flags both, and the message says where the line is so a reader can
# judge which they have.
#
# Measured on the tree this landed against: 54 distinct names read, which the self-check
# below re-counts on every run. No comparison against the grammar's count is published
# here, because that number described an implementation that no longer exists and nothing
# can re-derive it — this repo's rule is that a published figure ships beside the command
# that re-counts it, and a figure about deleted code can never satisfy that.
#
# ONE KNOWN FALSE POSITIVE SHAPE, named because it is likelier to arrive than it looks.
# The heredoc-opener match keys on `<<` followed by a word, so an arithmetic shift with a
# bare identifier — `n=$(( 1 << k ))` — reads as a heredoc opening on delimiter `k`, and
# every line to EOF is then collected as body, comments included. A bare-word here-string
# (`<<<EOF`) does the same; conversely `<<\EOF` matches nothing, so that body is filtered
# as comments, which is the silent direction. None of the three occurs in bin/ or hooks/
# today. The first two over-read, which is this file's stated safe direction; the third
# does not, and is the one to fix first if heredoc handling is ever touched again.
#
# Usage: bash tests/dead-command-refs.test.sh

set -uo pipefail

export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"
# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
pass=0; fail=0

ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

TMP="$(mktemp -d)"; TMP="$(cd -P "$TMP" && pwd)"; trap 'rm -rf "$TMP"' EXIT

# Every line that is not a whole-line comment, as <file>:<line>:<text>. A TRAILING
# comment is not stripped either, because a `#` inside a string cannot be told from one
# starting a comment without parsing the shell — and a name in a trailing comment is
# worth flagging anyway, on the same over-read-rather-than-under-read argument above.
#
# HEREDOC BODIES ARE NOT COMMENTS, whatever they start with. This is the one piece of
# shell context the filter needs, and it is here because a `#`-led line inside a heredoc
# is printed text: `bin/priest-route-sources:83` is `  # Outputs which sources are
# relevant for that task`, a real line of that command's --help. Without this, a lexical
# `^[[:space:]]*#` filter drops it — a SILENT miss, which is the direction this file
# exists to not be wrong in. Found by mutating that exact line to name a command that
# does not exist and watching the suite stay green.
#
# This is not the shape grammar coming back. That grammar classified lines as output or
# not, and was always one shape short. This decides only whether a line is a COMMENT,
# which is a question with an answer: seven heredocs in bin/ and hooks/, one body line
# that starts with `#`, and the delimiter tells you exactly where each ends.
code_lines() {
  awk '
    BEGIN { heredoc = 0 }
    FNR == 1 { heredoc = 0 }
    heredoc == 1 {
        line = $0; sub(/^\t+/, "", line)
        if (line == delim) { heredoc = 0; next }
        print FILENAME ":" FNR ":" $0; next
    }
    /^[[:space:]]*#/ { next }
    match($0, /<<-?[ \t]*['"'"'"]?[A-Za-z_][A-Za-z0-9_]*/) {
        d = substr($0, RSTART, RLENGTH)
        sub(/^<<-?[ \t]*['"'"'"]?/, "", d)
        delim = d; heredoc = 1
    }
    { print FILENAME ":" FNR ":" $0 }
  ' "$@"
}

# Names come from the line's TEXT, never from the `<file>:<line>:` prefix code_lines
# adds for reporting. Without the strip, every file in bin/ contributes its own basename
# as a name — which always resolves, so it is not a false negative, but it inflates the
# count the self-check publishes and makes it disagree with a hand-run of the same sweep.
names_in() { sed 's|^[^:]*:[0-9]*:||' "$1" | grep -oE 'priest-[a-z][a-z0-9-]*' | sort -u; }

# Does this name have anything behind it in the tree? Derived from the tree rather than
# from a hand-written allowlist, which is the point — an allowlist is one more copy to
# drift, and drift is what this file exists to catch.
resolves() {
  local t="$1"
  [ -f "$REPO/bin/$t" ]      && return 0   # a command
  [ -f "$REPO/lib/$t.sh" ]   && return 0   # a library
  [ -f "$REPO/hooks/$t.sh" ] && return 0   # a hook
  [ -d "$REPO/plugins/$t" ]  && return 0   # a plugin
  [ -d "$REPO/skills/$t" ]   && return 0   # one of priest's own skills
  # The plugin's skills, which its own commands name: priest-crusher-code-review and
  # the rest live under the plugin rather than beside priest's.
  [ -d "$REPO/plugins/priest-crusher/skills/$t" ] && return 0
  # The plugin is called `priest-crusher-plugin` throughout CLAUDE.md and in two
  # priest_die messages, while it ships at plugins/priest-crusher. It is the packaged
  # name of a real thing, not a command anybody types.
  [ -d "$REPO/plugins/${t%-plugin}" ] && return 0
  return 1
}

# TWO NAMES ARE PATH FRAGMENTS, NOT NAMES OF ANYTHING, and they are listed here rather
# than pattern-matched away because a pattern that skipped them would skip real findings
# too. `bin/priest-decide` — one of the three references this file was written to catch —
# is also a `/`-preceded token, so a rule keyed to the punctuation before a name would
# have made this file blind to its own motivating defect. A two-entry list that a reader
# can check beats a clever rule that silently over-skips.
#
#   bin/priest-backup:74        DEST_ROOT="${PRIEST_BACKUP_DIR:-$HOME/.priest-backups}"
#   hooks/priest-gc-nudge.sh:85 STAMP="$COMMON/priest-gc-nudge-stamp"
#
# Both are directory/file names built from a command's own name. If either line goes,
# case 3 below fails and this list must shrink with it.
NOT_A_NAME="priest-backups priest-gc-nudge-stamp"
excused() {
  local t="$1" e
  for e in $NOT_A_NAME; do [ "$t" = "$e" ] && return 0; done
  return 1
}

# --- 0. self-check: the extraction and the resolver are both live ---------
# A pattern that stopped matching, or a resolver that said yes to everything, would make
# case 1 compare an empty set against an empty set and report agreement. Both are proven
# before they are trusted.
code_lines "$REPO"/bin/* "$REPO"/hooks/* > "$TMP/lines.txt"
names_in "$TMP/lines.txt" > "$TMP/names.txt"
N="$(wc -l < "$TMP/names.txt" | tr -d ' ')"
[ "$N" -gt 30 ] && ok "self-check: $N distinct priest-* names read from bin/ and hooks/" \
                || bad "self-check: only $N names read — the sweep is not reaching the tree"

# PER DIRECTORY, because a total is not evidence that both were read. bin/ alone yields
# 39 names, which clears the total floor above on its own — so an emptied or renamed
# hooks/ would leave awk writing "can't open file" to a stderr nobody reads, and this
# suite would pass having read no hook at all. That is the self-consistent-empty failure
# case 0 exists to prevent, aimed squarely at the directory whose SessionStart hook is
# the whole reason this file was written. A floor per directory is what makes "the sweep
# reaches the tree" a claim about the tree rather than about its larger half.
for d in bin hooks; do
  n_d="$(code_lines "$REPO/$d"/* 2>/dev/null | wc -l | tr -d ' ')"
  [ "$n_d" -gt 0 ] && ok "self-check: $d/ contributed $n_d lines" \
                   || bad "self-check: $d/ contributed NOTHING — it was not read, and the total above hid it"
done

# THE COMMENT FILTER IS CHECKED AGAINST A FIXTURE, NOT AGAINST THE TREE, and getting
# that wrong is what the three previous drafts of this check each did differently. The
# tree is the wrong subject: it legitimately contains a line that starts with `#` AND is
# output — bin/priest-route-sources:83, a heredoc body in that command's --help — so
# "nothing collected starts with #" is a false assertion about the real tree, and the
# draft that made it failed honestly rather than vacuously. A fixture can state both
# halves, which is what the filter actually promises: a shell comment is dropped, and a
# heredoc body line is kept whatever it starts with.
#
# The two greps below read a FILE, so `-q` would be safe here and the `>/dev/null` form
# is house style rather than necessity. The hazard it guards against is real and cost
# this file a round, but it needs a PIPE to bite: `-q` exits on the first match, the
# upstream writer dies of SIGPIPE, and `set -o pipefail` reports the pipeline as 141, so
# a FOUND match reads as a FAILED pipeline. Measured while that draft existed, on 11513
# real lines: 141 five times out of five with `-q`, 0 three out of three without. What
# fixed it was materialising to a file — removing the pipe — not changing the flag.
# tests/no-silent-invocation.test.sh's grep_code carries the same note at a site where
# the pipe is unavoidable and the flag choice does the work.
CF="$TMP/comment-fixture.sh"
cat > "$CF" <<'CFIX'
# priest-ghost-shell-comment — a whole-line shell comment. Must be DROPPED.
cat >&2 <<'HELP'
  # priest-ghost-heredoc-hash — printed help text that starts with a hash. Must be KEPT.
HELP
CFIX
code_lines "$CF" > "$TMP/comment-lines.txt"
if grep 'priest-ghost-shell-comment' "$TMP/comment-lines.txt" >/dev/null; then
  bad "self-check: a whole-line shell comment was collected — the comment filter is not working"
else
  ok "self-check: a whole-line shell comment is dropped"
fi
if grep 'priest-ghost-heredoc-hash' "$TMP/comment-lines.txt" >/dev/null; then
  ok "self-check: …and a heredoc body line starting with # is kept, because it is output"
else
  bad "self-check: a heredoc body line starting with # was dropped — printed text read as a comment"
fi

resolves priest-pending && ok "self-check: the resolver finds a command that exists" \
                        || bad "self-check: the resolver cannot find bin/priest-pending"
resolves priest-lib     && ok "self-check: …and a library, which is not a command" \
                        || bad "self-check: the resolver cannot find lib/priest-lib.sh"
resolves priest-ghost-nothing && bad "self-check: the resolver resolved a name that does not exist" \
                              || ok "self-check: a name with nothing behind it does not resolve"

# --- 1. THE ASSERTION ----------------------------------------------------
DEAD=""
while IFS= read -r t; do
  [ -n "$t" ] || continue
  excused "$t" && continue
  resolves "$t" || DEAD="$DEAD $t"
done < "$TMP/names.txt"

if [ -z "$DEAD" ]; then
  ok "every priest-* name in bin/ and hooks/ has something behind it in the tree"
else
  bad "these names have nothing behind them:$DEAD"
  for t in $DEAD; do
    grep -n "$t" "$TMP/lines.txt" | head -3 | sed 's|^[0-9]*:|       |'
  done
fi

# --- 2. the three it was written for ------------------------------------
# Named individually, because a general sweep that happened to stop matching would take
# these with it silently. These three are the defect; the sweep above is the guard
# against the next one.
for t in priest-analyze priest-migrate-stores priest-decide; do
  if grep -q "$t" "$TMP/names.txt"; then
    bad "$t is back in bin/ or hooks/ — it is deleted"
  else
    ok "$t is gone from bin/ and hooks/"
  fi
done

# --- 3. the excuse list is not a dumping ground --------------------------
# Every entry must still be a name the sweep actually finds. An entry for a line that
# has since been deleted is an excuse nobody is using, and the next reader would take it
# as evidence that the pattern is unreliable rather than that the tree moved on.
for e in $NOT_A_NAME; do
  if grep -qx "$e" "$TMP/names.txt"; then
    ok "the excuse for $e is still load-bearing"
  else
    bad "$e is excused but no longer appears — delete the entry, it is now misleading"
  fi
done

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
