#!/usr/bin/env bash
# Blocks commit messages / PR bodies containing AI-attribution markers.
#
# Registered as a PreToolUse hook on Bash. Reads the tool input via stdin
# (Claude Code hook contract: JSON on stdin with a `.tool_input.command` field).
# Exit 2 with a message on stderr blocks the tool call and surfaces the
# message to the model.
#
# SCOPE (why the marker scan is gated): the enforcement target is the text of a
# `git commit` or a `gh pr create|edit` (the commands that write a commit message
# or a PR body). Earlier this hook scanned EVERY Bash command for the marker
# strings, which false-positive-blocked innocuous commands that merely mention
# them — `git log --grep='Co-Authored-By: Claude'`, `grep -rn 'Co-Authored-By:
# Claude' .`, writing docs/tests that reference the markers — in every session.
# We now first confirm the command is a commit / PR-body writer, and only then
# scan it. This drops the false positives WITHOUT weakening real coverage: the
# old scan could only ever catch a marker present INLINE in the command text
# (never one in a `-F <file>` / `--body-file` / editor-driven message, which this
# hook has never seen), and every such inline case is a commit / gh-pr command.
#
# SCOPE, PART TWO (why the guard reads a REDUCED copy of the command): the guard
# above still matched on prose, because its command-boundary alternation admits a
# backtick (legacy `` `cmd` `` substitution) and a `|` (a pipeline) — and in
# MARKDOWN both are ordinary punctuation. A doc row mentioning `gh pr create` puts
# the verb behind a backtick; a table row starting `|` puts it behind a pipe.
# Either one, in a command that also mentions a marker anywhere, was blocked. It
# fired twice in one session on heredocs that were editing THIS HOOK'S OWN
# DOCUMENTATION, and that is the shape it will keep taking: this repo is mostly
# markdown, and markdown about git is full of both characters.
#
# The hook's two questions are answered from two different texts:
#
#   "is this a commit / PR-body writer?"  -> the SHELL-VISIBLE text: the command
#       with literal data blanked out — heredoc bodies and quoted spans. A
#       `git`/`gh` verb that survives that is one the shell will actually run. An
#       UNQUOTED heredoc keeps the lines that carry a substitution, since there
#       the shell really does invoke what it finds; every other line of one is as
#       literal as a quoted delimiter would make it.
#   "does the text carry a marker?"       -> the FULL command text, unchanged.
#       This half must NOT be narrowed: a heredoc body is exactly where a commit
#       message lives (`git commit -F -` fed by one), so blanking it here would
#       blow the hook's main case wide open.
#
# Direction of the trade: reducing the GUARD's input can only cause fewer tool
# calls to be scanned, never more, so it cannot introduce a new false block. What
# it could cost is a real block, so the forms that matter were each checked — a
# `git`/`gh` verb outside quotes survives in all of them (heredoc-fed message, an
# inline `-m` value, `-F file`, wrappers, env prefix, path-qualified git). The
# form it still misses, it missed before too: a verb wrapped inside `sh -c` was
# already invisible, because a single quote was never a boundary.
#
# Robustness: works with or without jq. With jq it extracts `.tool_input.command`;
# without jq (or on a parse failure) it falls back to the raw stdin payload — the
# command boundary alternation then also admits the JSON value's opening `"`, and
# the marker strings appear verbatim in the JSON-encoded command either way, so a
# missing jq can never silently let an attribution marker through on a commit/PR.
# The reduction above is applied ONLY on the jq path: the raw envelope is one
# JSON line whose every value is double-quoted, so blanking quoted spans there
# would erase the payload and the guard would never fire again.

set -uo pipefail

input="$(cat)"

cmd_is_raw=0
if command -v jq >/dev/null 2>&1; then
  cmd="$(printf '%s' "$input" | jq -r '.tool_input.command // ""' 2>/dev/null || true)"
  # jq failed to parse (malformed payload) or the field was empty -> fall back to
  # the raw input so we still scan a commit/PR rather than an empty string.
  if [ -z "$cmd" ]; then cmd="$input"; cmd_is_raw=1; fi
else
  cmd="$input"; cmd_is_raw=1
fi

# --- The shell-visible copy of the command (jq path only) ---------------------
# Blanks what the shell treats as literal data, so the scope guard reads only what
# the shell would execute. Line-oriented, because a heredoc body is a range of
# LINES. Never used for the marker scan — see SCOPE, PART TWO.
#
# `-v q=` carries the single-quote character. The program is itself inside a
# single-quoted shell string, so it can contain no such character at all — not
# even in a comment, which is how the first draft of this broke — and the regexes
# needing one are built as strings rather than written as /literals/.
shell_visible() {
  awk -v q="'" '
    # Inside a quoted-delimiter heredoc body: blank the line, and watch for the
    # terminator. `<<-` lets the terminator be indented, so compare it trimmed.
    hd != "" {
      t = $0; sub(/^[ \t]+/, "", t); sub(/[ \t]+$/, "", t)
      if (t == hd) { hd = ""; print ""; next }
      if (hd_lit)                     { print ""; next }
      # Unquoted delimiter: the shell DOES expand this body, but only a
      # substitution can run a command in it. A plain line — a markdown table row,
      # say — is as literal as it would be under a quoted delimiter, so blank it;
      # a line carrying a substitution is kept verbatim, because there the verb is
      # one the shell really does invoke.
      if ($0 ~ /\$\(/ || index($0, "`") > 0) { print $0; next }
      print ""; next
    }
    {
      # Does this line OPEN a heredoc? Both delimiter forms are tracked, and
      # they are treated differently in the body rule above: a quoted delimiter
      # makes the whole body literal, an unquoted one makes only its
      # substitution-bearing lines executable.
      #
      # Only the FIRST opener on a line is tracked. With two on one line the
      # second body would be scanned as executable text; that shape does not
      # occur here, and erring this way costs coverage rather than causing a
      # false block.
      if (match($0, "<<-?[ \t]*(" q "[^" q "]+" q "|\"[^\"]+\")")) {
        # ...but not when the `<<` is itself inside a quoted span. An odd number
        # of either quote before it means we are inside one, and opening a
        # heredoc region there would blank the lines that follow — which could
        # hide a real verb the shell does run.
        pre = substr($0, 1, RSTART - 1)
        if (gsub(q, q, pre) % 2 == 0 && gsub(/"/, "\"", pre) % 2 == 0) {
          hd = substr($0, RSTART, RLENGTH)
          sub(/^<<-?[ \t]*/, "", hd)
          gsub("^[" q "\"]|[" q "\"]$", "", hd)
          hd_lit = 1
        }
      }
      # An UNQUOTED opener, `<<EOF`. Matched only after the quoted form, and the
      # pattern cannot reach a herestring: after `<<`, a third `<` is neither `-`,
      # whitespace, nor a word character, so `<<<` never matches.
      else if (match($0, "<<-?[ \t]*[A-Za-z_][A-Za-z0-9_]*")) {
        pre = substr($0, 1, RSTART - 1)
        if (gsub(q, q, pre) % 2 == 0 && gsub(/"/, "\"", pre) % 2 == 0) {
          hd = substr($0, RSTART, RLENGTH)
          sub(/^<<-?[ \t]*/, "", hd)
          hd_lit = 0
        }
      }
      # Blank quoted spans, keeping the quote characters so token structure
      # survives. An UNTERMINATED quote is kept verbatim: it opens a multi-line
      # quote, and guessing where it ends could hide a verb the shell does run.
      out = ""; rest = $0
      while (length(rest) > 0) {
        i = index(rest, q); j = index(rest, "\"")
        if (i == 0 && j == 0) { out = out rest; break }
        if (i > 0 && (j == 0 || i < j)) { qc = q; k = i } else { qc = "\""; k = j }
        out = out substr(rest, 1, k)
        rest = substr(rest, k + 1)
        e = index(rest, qc)
        if (e == 0) { out = out rest; break }
        out = out qc
        rest = substr(rest, e + 1)
      }
      print out
    }
  '
}

# --- Scope guard: is this a commit-message / PR-body writer? -------------------
# The commit sub-patterns MIRROR enforce-gates.sh's detector VERBATIM so this hook
# catches the same commit forms (global opts / env prefix / wrappers / quoted
# values / path-qualified git) without re-introducing a bypass; a `gh pr
# create|edit` branch is added for PR bodies. Kept inline (not a shared lib) to
# hold this fix to one file — a future hooks/lib/ split should dedupe it against
# enforce-gates.sh (see audit finding P6). If the two ever drift, THIS hook merely
# fails safe by scanning fewer commands; enforce-gates.sh remains authoritative.
sq="'"
# A shell "value" token: double-quoted span, single-quoted span, or a run of
# non-space chars — so a quoted value containing spaces does not break the walk.
val="(\"[^\"]*\"|${sq}[^${sq}]*${sq}|[^[:space:]])+"
# Optional leading command wrappers (bounded allowlist; engage only at a boundary).
wrap="((sudo|command|env|nice|doas|time|xargs)[[:space:]]+)*"
# Optional leading environment assignments (value may be quoted-with-spaces).
envp="([A-Za-z_][A-Za-z0-9_]*=${val}?[[:space:]]+)*"
# git / gh, optionally path-qualified (`/usr/bin/git`, `./gh`).
gitq="([^[:space:]]*/)?git"
ghq="([^[:space:]]*/)?gh"
# global options before the subcommand: each a -token, optionally followed by one
# value arg. grep matching is existential, so a flag directly before the verb
# still leaves the verb to match.
opts="([[:space:]]+-[^[:space:]]+([[:space:]]+${val})?)*"
commit_mid="${wrap}${envp}${gitq}${opts}[[:space:]]+commit(\\b|\$)"
pr_mid="${wrap}${envp}${ghq}${opts}[[:space:]]+pr${opts}[[:space:]]+(create|edit)(\\b|\$)"
# `git`/`gh` anchored to a command boundary (start / shell separator `; & |` /
# backtick / `$(` / — raw only — the JSON value's opening `"`). Mirrors
# enforce-gates.sh's leading alternation VERBATIM. Two of those boundaries are
# also markdown punctuation, which is why this runs a second time over the
# shell-visible text: the alternation stays identical to enforce-gates.sh and the
# INPUT is narrowed instead.
if [ "$cmd_is_raw" -eq 1 ]; then
  target_re="(^|[;&|\`]|\\\$\\(|\")[[:space:]]*(${commit_mid}|${pr_mid})"
else
  target_re="(^|[;&|\`]|\\\$\\()[[:space:]]*(${commit_mid}|${pr_mid})"
fi
# HERESTRINGS below, not `printf … | grep -qE` — the same defect and the same fix as
# the land/commit detectors in enforce-gates.sh, whose comment carries the full
# argument. `grep -q` exits at its first match and closes the pipe, SIGPIPE kills the
# `printf` BUILTIN, and `set -o pipefail` (line 27) promotes 141 to the pipeline's
# status, which both tests below read as "no match". It takes a MULTI-LINE command to
# fire, which is the ordinary shape here — a commit message with a body, or
# `git commit -F - <<EOF` with one. On the first test that means a harmless exit 0; on
# the second it means a commit carrying a banned marker is ALLOWED, which is the whole
# job of this hook.
# Not a commit / PR-body writer -> nothing to enforce (this is the fix: unrelated
# commands that merely mention the markers are no longer blocked).
# CHEAP TEST FIRST. This hook fires on every Bash call and `shell_visible` walks
# the command a character at a time, so run it only when the raw text could match
# at all. Reduction only ever REMOVES matches, so a raw non-match is already
# definitive — and the walk is skipped entirely for the overwhelming majority of
# commands, which mention neither verb.
LC_ALL=C grep -qE "$target_re" <<< "$cmd" || exit 0

# Raw match confirmed. Now ask whether the verb survives in the text the SHELL
# would execute, or was only ever markdown punctuation. A pipe is fine HERE (awk
# drains its input); the herestrings are not optional, for the `grep -q` +
# pipefail reason above.
if [ "$cmd_is_raw" -eq 0 ]; then
  LC_ALL=C grep -qE "$target_re" <<< "$(printf '%s\n' "$cmd" | shell_visible)" || exit 0
fi

# --- The command writes a commit message / PR body: enforce the marker ban ----
if LC_ALL=C grep -qE 'Co-Authored-By:[[:space:]]*Claude|Generated with \[Claude Code\]|🤖 Generated' <<< "$cmd"; then
  printf 'Blocked by priest-crusher-plugin: commit messages and PR bodies must NOT contain "Co-Authored-By: Claude", "🤖 Generated with [Claude Code]", or any other AI-attribution marker. Rewrite the command without those lines and try again.\n' >&2
  exit 2
fi

exit 0
