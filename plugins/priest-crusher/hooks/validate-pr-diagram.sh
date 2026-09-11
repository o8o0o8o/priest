#!/usr/bin/env bash
# validate-pr-diagram.sh — refuse to post a PR body whose Mermaid diagram will
# not render, and lint a diagram on demand before it gets that far.
#
# TWO MODES, one linter (hooks/lib/mermaid-lint.awk):
#   hook mode (no args)   PreToolUse on Bash. Scoped to the commands that post a
#                         body — `gh pr create|edit`, `gh pr comment`, `gh issue
#                         create|edit|comment`. Exit 2 blocks the call and hands
#                         the findings to the model.
#   CLI mode              `validate-pr-diagram.sh --check <file|-> [...]`, for
#                         Phase 5 step 2 to check the `.mmd` it just wrote, or
#                         the assembled body before `gh` sees it.
#
# WHY A HOOK AND NOT A RULE. The diagram is composed in Phase 5, after Gate B,
# and it goes into the PR body — which is not in the diff. Every gate in the run
# reads `git diff <base>`: self-verify, Gate A, the code-review passes, the
# security station, Gate B, the final review. A run whose commit is nine `.js`
# files contains no markdown at all, so there is no pass anywhere between "the
# diagram was written" and "the reviewer sees a parse error". The failure was not
# missed by the pipeline; it was unreachable by it. And the run still certified
# itself, because the evidence-coverage line it wrote said `structural: shown
# (## Change diagram)` — true of the heading, silent about whether the thing
# under it renders. A check that fires where the body meets the network is the
# only place that gap closes.
#
# WHY NOT PROSE. Step 2 already carries a "Render check" paragraph telling the
# author to sanity-check brackets and unquoted labels. It was in force, and the
# broken diagram shipped past it — the author had reasoned about the syntax and
# reached the wrong conclusion, which is precisely the case an instruction to
# reason more carefully cannot catch.
#
# FAIL-SAFE, NOT FAIL-OPEN — but only in one direction. A body this hook cannot
# read (`--body-file -`, an editor-driven body, a path outside the sandbox) is
# allowed through: blocking a `gh` call over a body we never saw would stall
# runs on nothing. The hook's own limit is therefore worth stating plainly —
# it covers an inline `--body` and a `--body-file <path>` on disk, which is
# every form the workflow actually uses, and nothing else. A body-file path
# containing a SPACE is also not linted: the argument walk splits on whitespace,
# so the path never resolves and the call is allowed through.
#
# Exit: 0 clean or nothing to check · 2 findings (blocks) · 1 usage error (CLI).

set -uo pipefail

self_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
awk_lib="$self_dir/lib/mermaid-lint.awk"

# A linter we cannot load must not stall a run. Say nothing, allow the call —
# and never report clean, which is why this returns before any PASS is printed.
[ -f "$awk_lib" ] || exit 0

# ---------------------------------------------------------------- the linter --
# lint <label> <raw-flag> < text   ->  findings on stdout, prefixed with <label>
lint() {
  awk -v raw="$2" -f "$awk_lib" | while IFS=$'\t' read -r ln rule msg; do
    printf '  %s:%s  [%s] %s\n' "$1" "$ln" "$rule" "$msg"
  done
}

# ------------------------------------------------------------------ CLI mode --
if [ $# -gt 0 ]; then
  case "$1" in
    --help|-h)
      sed -n '2,40p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
      exit 1 ;;
    --check) shift ;;
    *)
      printf 'usage: validate-pr-diagram.sh --check <file|-> [...]\n' >&2
      exit 1 ;;
  esac
  [ $# -gt 0 ] || { printf 'validate-pr-diagram.sh: --check needs a file (or - for stdin)\n' >&2; exit 1; }

  findings=""
  for target in "$@"; do
    if [ "$target" = "-" ]; then
      text="$(cat)"; label="stdin"
    elif [ -f "$target" ]; then
      text="$(cat -- "$target")"; label="$target"
    else
      printf 'validate-pr-diagram.sh: no such file: %s\n' "$target" >&2
      exit 1
    fi
    # A file with no fence is treated as a bare diagram source, so a `.mmd`
    # checks without needing to be wrapped in markdown first.
    #
    # HERESTRING, not `printf … | grep -qE`, and this one is not cosmetic. Under
    # `set -o pipefail`, `grep -q` exits at its first match and closes the pipe,
    # SIGPIPE kills the `printf` BUILTIN, and 141 becomes the pipeline status —
    # which the `if` reads as NO MATCH and takes the `else`. That set `raw=1` on a
    # markdown file that does have a fence, so the whole file was linted as one
    # bare diagram: `kind` resolved to the first word of the PROSE, `flow` went
    # false, and every flowchart rule switched itself off.
    #
    # The window is length, and it opens at exactly the size that matters. A short
    # fixture fits in the pipe buffer before `grep` exits, so it passes; a real PR
    # body does not. Measured on the same broken fence — one missing `subgraph`
    # end, no entity — the 9-line file exits 2 and the 8009-line file exits 0.
    if grep -qE '^[[:space:]]*```+[[:space:]]*[mM]ermaid[[:space:]]*$' <<< "$text"; then
      raw=0
    else
      raw=1
    fi
    out="$(printf '%s\n' "$text" | lint "$label" "$raw")"
    [ -n "$out" ] && findings="${findings}${out}"$'\n'
  done

  if [ -n "${findings//[[:space:]]/}" ]; then
    printf 'Mermaid will not render this:\n%s' "$findings" >&2
    exit 2
  fi
  printf 'mermaid ok: %s\n' "$*"
  exit 0
fi

# ----------------------------------------------------------------- hook mode --
input="$(cat)"

cmd_is_raw=0
if command -v jq >/dev/null 2>&1; then
  cmd="$(printf '%s' "$input" | jq -r '.tool_input.command // ""' 2>/dev/null || true)"
else
  cmd=""
fi
if [ -z "$cmd" ]; then
  cmd_is_raw=1
  # No jq, or a payload jq could not parse. The raw envelope still carries the
  # command, JSON-escaped — undo the two escapes that matter to a line-based
  # linter so the degraded path checks the same text rather than one long line.
  cmd="$(printf '%s' "$input" | sed -e 's/\\n/\
/g' -e 's/\\t/	/g' -e 's/\\"/"/g')"
fi

# Scope guard: only the commands that post a body. A form this misses is simply
# not scanned — the guard can never turn a clean diagram into a finding, so
# erring narrow here costs coverage and never costs a false block.
sq="'"
val="(\"[^\"]*\"|${sq}[^${sq}]*${sq}|[^[:space:]])+"
wrap="((sudo|command|env|nice|doas|time|xargs)[[:space:]]+)*"
envp="([A-Za-z_][A-Za-z0-9_]*=${val}?[[:space:]]+)*"
ghq="([^[:space:]]*/)?gh"
opts="([[:space:]]+-[^[:space:]]+([[:space:]]+${val})?)*"
gh_mid="${wrap}${envp}${ghq}${opts}[[:space:]]+(pr|issue)${opts}[[:space:]]+(create|edit|comment)(\\b|\$)"
# The JSON value's opening `"` is a real command boundary only when we are reading
# the raw envelope; on the jq path it would also match a `gh pr create` sitting
# inside a quoted string. Same split as block-ai-attribution.sh.
if [ "$cmd_is_raw" -eq 1 ]; then
  boundary="(^|[;&|\`]|\\\$\\(|\")"
else
  boundary="(^|[;&|\`]|\\\$\\()"
fi
# HERESTRING, not `printf … | grep -qE`. This line decides whether the hook engages at
# all, so a false negative here disables it in silence. `grep -q` exits at its first
# match and closes the pipe, `printf` is a shell BUILTIN so SIGPIPE kills the subshell
# running it, and `set -o pipefail` (line 43) promotes 141 to the pipeline's status —
# which `||` then reads as "no match" and takes the `exit 0`. It needs a MULTI-LINE
# command to fire, because BSD grep reads one long line whole; and a multi-line command
# is not an edge case here, it is the SUBJECT: a PR body carrying a Mermaid fence is
# necessarily several lines long. Measured with this file's own regex — the verb alone
# gives rc=0, the same verb with a 5000-line `--body` gives rc=141. Same defect and same
# fix as the detectors in enforce-gates.sh, guard-dangerous-ops.sh and
# block-ai-attribution.sh; enforce-gates.sh carries the long-form argument.
LC_ALL=C grep -qE "${boundary}[[:space:]]*${gh_mid}" <<< "$cmd" || exit 0

findings=""

# (1) The command text itself — covers `--body "…"` and a `"$(cat <<'EOF' …)"`
# heredoc, both of which carry the fence inline.
if grep -qE '^[[:space:]]*```+[[:space:]]*[mM]ermaid[[:space:]]*$' <<< "$cmd"; then
  out="$(printf '%s\n' "$cmd" | lint "command" 0)"
  [ -n "$out" ] && findings="${findings}${out}"$'\n'
fi

# (2) Any `--body-file` / `-F` path that exists on disk. This is the form the
# workflow uses, and the one the sibling attribution hook explicitly cannot see.
while IFS= read -r path; do
  [ -n "$path" ] || continue
  [ -f "$path" ] || continue
  out="$(lint "$path" 0 < "$path")"
  [ -n "$out" ] && findings="${findings}${out}"$'\n'
done < <(
  printf '%s' "$cmd" \
    | tr ' \t' '\n\n' \
    | awk '
        /^(--body-file|--body|-F|-b)=/ { sub(/^[^=]*=/, ""); print; next }
        /^(--body-file|-F)$/           { want = 1; next }
        want                           { print; want = 0 }
      ' \
    | sed -e 's/^["'"'"']//' -e 's/["'"'"']$//'
)

if [ -n "${findings//[[:space:]]/}" ]; then
  {
    printf 'Blocked by priest-crusher-plugin: the Mermaid diagram in this body will not render on GitHub.\n\n'
    printf '%s\n' "$findings"
    printf 'Fix the fence and retry. Two things worth knowing before you reason about it:\n'
    printf '  * The markdown host decodes HTML entities BEFORE Mermaid parses, and Mermaid\n'
    printf '    never decodes them itself. So `&quot;` is not an escape here — it arrives at\n'
    printf '    the parser as a bare `"`. Write the character, use Mermaid'"'"'s own `#quot;`, or\n'
    printf '    paraphrase the label ("empty className" rather than `className=""`).\n'
    printf '  * Quote the WHOLE label or none of it, and keep code punctuation out of labels.\n\n'
    printf 'Check a fix before retrying: hooks/validate-pr-diagram.sh --check <body-or-.mmd>\n'
  } >&2
  exit 2
fi

exit 0
