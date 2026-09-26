#!/usr/bin/env bash
# Focused test for hooks/run-title.sh — the title a task hands to Phase 1.
#
# Two halves, matching the two paths the helper exists to separate:
#
#   HANDED. A task that carries a `Run title:` line keeps that title verbatim as
#   state.title. That is what priest's split handover relies on: priest-resume folds a
#   child run under its split only while the title still contains `<parent title> · `,
#   so a title shortened or re-worded at Phase 1 loses the link.
#
#   NOT HANDED. With no such line the title is the one the run distilled the ordinary
#   way, byte for byte — the direct `/priest-crusher` path (AP3) must not change.
#
# Both are checked twice: on the helper's own output, and by RUNNING the command Phase 1
# step 4 prescribes — lifted out of phase-1-preamble.md, not retyped here — against a
# STATE.json, and reading `.title` back, since that field is what priest-resume reads.
#
# Usage: tests/run-title.test.sh   Exit 0 = all assertions passed. Exit 77 = skipped.

set -uo pipefail

# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RT="$ROOT/hooks/run-title.sh"
PRE="$ROOT/skills/priest-crusher/references/phase-1-preamble.md"
command -v jq >/dev/null 2>&1 || { echo "SKIP: jq not installed"; exit 77; }
[ -f "$RT" ] || { echo "FAIL: $RT missing"; exit 1; }

PASS=0; FAIL=0
expect(){ if [ "$2" = "$3" ]; then PASS=$((PASS+1)); printf '  PASS  %-58s\n' "$1"
  else FAIL=$((FAIL+1)); printf '  FAIL  %-58s\n        got=[%s]\n       want=[%s]\n' "$1" "$2" "$3"; fi; }

rt(){ bash "$RT" "$@"; }

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT

PARENT='Resume should show only initial tasks'
CHILD='t2 fold child runs under their split in the picker, which pushes this well past sixty characters'
HANDED="$PARENT · $CHILD"
DISTILLED='Fold split children in the resume picker'

echo "================ run-title.sh: a handed title survives ================"

expect "first line, long, with the · separator: verbatim" \
  "$(rt --fallback "$DISTILLED" --text "$(printf 'Run title: %s\n\nDo the thing.\n' "$HANDED")")" "$HANDED"

expect "the handed title is not shortened to the ~60-char target" \
  "$(rt --text "Run title: $HANDED" | awk '{ print (length($0) > 60) ? "long" : "short" }')" "long"

expect "a later line still counts" \
  "$(rt --fallback "$DISTILLED" --text "$(printf 'Context first.\nRun title: %s\nMore.\n' "$HANDED")")" "$HANDED"

expect "leading blanks, extra blanks after the colon, trailing blanks" \
  "$(rt --text "$(printf '   Run title:    %s   \n' "$HANDED")")" "$HANDED"

expect "CRLF line endings" \
  "$(rt --text "$(printf 'Run title: %s\r\nbody\r\n' "$HANDED")")" "$HANDED"

expect "the first of two handed lines wins" \
  "$(rt --text "$(printf 'Run title: First · one\nRun title: Second · two\n')")" "First · one"

expect "an empty first line gives way to a later non-empty one" \
  "$(rt --text "$(printf 'Run title:\nRun title: Real · one\n')")" "Real · one"

expect "stdin" \
  "$(printf 'Run title: %s\nbody\n' "$HANDED" | rt --fallback "$DISTILLED")" "$HANDED"

# Stdin from a quoted heredoc: quotes, $, backticks and a leading dash stay literal.
# Kept outside $( ): bash 3.2 mis-parses a quoted heredoc holding an odd quote when
# it sits inside a command substitution.
rt --fallback "$DISTILLED" > "$T/heredoc.out" <<'RUN_TITLE_EOF'
Run title: Don't break · "quotes" $HOME `uname` -n and \n stay literal
- a bullet with $(whoami) that must never be expanded
RUN_TITLE_EOF
got="$(cat "$T/heredoc.out")"
expect "quoted heredoc: shell metacharacters stay literal" \
  "$got" 'Don'"'"'t break · "quotes" $HOME `uname` -n and \n stay literal'

# --state reads the description and the stored title from the run's own file.
mkstate(){ jq -n --arg d "$1" --arg t "$2" '{phase:"define", title:$t, description:$d, branch:"feat/x"}' > "$3"; }
mkstate "$(printf 'Run title: %s\nbody\n' "$HANDED")" "$DISTILLED" "$T/s1.json"
expect "--state: the handed title, verbatim" "$(rt --state "$T/s1.json")" "$HANDED"
mkstate 'plain task' "$DISTILLED" "$T/s2.json"
expect "--state, no line: the stored title unchanged" "$(rt --state "$T/s2.json")" "$DISTILLED"
expect "--state wins over --text and --fallback" \
  "$(rt --text 'Run title: Not · this' --fallback nope --state "$T/s2.json")" "$DISTILLED"
expect "--state on a missing file: prints nothing" "$(rt --state "$T/absent.json")" ""
printf 'not json' > "$T/bad.json"
expect "--state on a malformed file: prints nothing" "$(rt --state "$T/bad.json")" ""

echo "================ run-title.sh: no handed line, nothing changes ================"

expect "no line: the distilled title, byte for byte" \
  "$(rt --fallback "$DISTILLED" --text 'Fix the picker so split children fold.')" "$DISTILLED"

expect "no line, fallback with odd spacing and punctuation kept exactly" \
  "$(rt --fallback '  Odd  title — kept: exactly  ' --text 'no line here')" '  Odd  title — kept: exactly  '

expect "no line, no fallback: prints nothing" \
  "$(rt --text 'no line here')" ""

expect "empty value counts as no line" \
  "$(rt --fallback "$DISTILLED" --text "$(printf 'Run title:   \nbody\n')")" "$DISTILLED"

expect "a mention mid-sentence is not a handed line" \
  "$(rt --fallback "$DISTILLED" --text 'The handover passes a Run title: line to the child.')" "$DISTILLED"

expect "the label is case-sensitive" \
  "$(rt --fallback "$DISTILLED" --text 'run title: lower case is not the label')" "$DISTILLED"

expect "a bulleted line is not a handed line" \
  "$(rt --fallback "$DISTILLED" --text '- Run title: inside a list')" "$DISTILLED"

expect "empty input with a fallback: the fallback" \
  "$(rt --fallback "$DISTILLED" --text '')" "$DISTILLED"

echo "================ run-title.sh: fail-open ================"

rt --bogus-flag --text 'x' >/dev/null 2>&1; expect "unknown flag: exit 0" "$?" "0"
rt --text >/dev/null 2>&1;                     expect "--text with no value: exit 0" "$?" "0"
rt </dev/null >/dev/null 2>&1;                 expect "no input at all: exit 0" "$?" "0"
# A bare --text must not fall through to stdin: a caller's pipe that stays open would
# block it. The writer holds stdin open for 4s (process substitution, so the shell does
# not wait for it); returning sooner proves the helper never read it.
start=$SECONDS
rt --text >/dev/null 2>&1 < <(perl -e 'sleep 4')
expect "--text with no value does not wait on an open stdin" \
  "$(( SECONDS - start < 3 ? 1 : 0 ))" "1"
expect "unknown flag does not swallow the title" \
  "$(rt --bogus --text 'Run title: A · b')" "A · b"

echo "================ Phase 1 step 4: the prescribed command, run ================"

# The paragraph that follows step 4 — lifted by its own opening, so a sentence
# elsewhere in the file cannot satisfy these.
awk '/\*\*A handed title is kept verbatim\.\*\*/{f=1} /^5\. \*\*Initialize TRACE\.md\.\*\*/{f=0} f' "$PRE" > "$T/step4.md"
tr '\n' ' ' < "$T/step4.md" > "$T/step4.flat"
expect "step 4 carries the handed-title paragraph" "$([ -s "$T/step4.md" ] && echo yes || echo no)" "yes"
grep -qF 'hooks/run-title.sh' "$T/step4.flat"; expect "it names the helper" "$?" "0"
grep -qi 'never shortened' "$T/step4.flat"; expect "it says a handed title is never shortened" "$?" "0"
grep -qi 'unchanged' "$T/step4.flat"; expect "it says the no-line path is unchanged" "$?" "0"

# The one fenced command in that paragraph, exactly as a model would copy it.
awk '/^   ```sh$/{f=1; next} /^   ```$/{f=0} f' "$T/step4.md" | sed 's/^   //' > "$T/step4.sh"
expect "the paragraph holds exactly one command line" "$(grep -c . "$T/step4.sh")" "1"
# The task text must never be part of that command: it reads the run's file instead.
grep -qF -- '--state "$state_json"' "$T/step4.sh"; expect "the command reads the description via --state" "$?" "0"
grep -qE "<<|--text|description" "$T/step4.sh"; expect "the command carries no task text (no heredoc, no --text)" "$?" "1"

# The line must bind the state path itself: a model copies it with only the helper
# path located, so a name it leaves undefined expands to "" and the title is lost.
grep -qE '^state_json="\.priest/priest-crusher/<branch>/STATE\.json"; ' "$T/step4.sh"
expect "the command binds state_json on the same line" "$?" "0"

# Run it the way a model would: from the worktree, <branch> substituted, and
# run_title_sh the ONLY name set beforehand — state_json is unset, so the line has to
# bind it. The state file is copied in and back so each case keeps its own path.
WT="$T/wt"; BR="feat/x"
mkdir -p "$WT/.priest/priest-crusher/$BR"
sed "s|<branch>|$BR|g" "$T/step4.sh" > "$T/step4.run"
# shellcheck disable=SC2034
run_step4(){
  cp "$1" "$WT/.priest/priest-crusher/$BR/STATE.json"
  ( unset state_json; run_title_sh="$RT"; cd "$WT" && eval "$(cat "$T/step4.run")" ) >/dev/null 2>&1
  cp "$WT/.priest/priest-crusher/$BR/STATE.json" "$1"
}

mkstate "$(printf 'Run title: %s\n\nDo the thing.\n' "$HANDED")" "$DISTILLED" "$T/run1.json"
run_step4 "$T/run1.json"
expect "handed: state.title is the handed title, verbatim" "$(jq -r .title "$T/run1.json")" "$HANDED"
case "$(jq -r .title "$T/run1.json")" in *"$PARENT · "*) folded=yes ;; *) folded=no ;; esac
expect "handed: state.title keeps '<parent title> · ' (the fold link)" "$folded" "yes"
expect "handed: every other field untouched" \
  "$(jq -c 'del(.title)' "$T/run1.json")" \
  "$(jq -nc --arg d "$(printf 'Run title: %s\n\nDo the thing.\n' "$HANDED")" '{phase:"define", description:$d, branch:"feat/x"}')"

mkstate 'Fix the picker so split children fold.' "$DISTILLED" "$T/run2.json"
cp "$T/run2.json" "$T/run2.before"
run_step4 "$T/run2.json"
expect "no line: state.title is the distilled title" "$(jq -r .title "$T/run2.json")" "$DISTILLED"
cmp -s "$T/run2.before" "$T/run2.json"; expect "no line: the state file is byte-identical" "$?" "0"

# A description built to break out of a heredoc or an argument: it holds the old
# delimiter on a line of its own, a command substitution and quotes. None may run.
hostile="$(printf 'Run title: Safe · child\nRUN_TITLE_EOF\ntouch %s/pwned1\n$(touch %s/pwned2)\n" ; touch %s/pwned3 ; "\n' "$T" "$T" "$T")"
mkstate "$hostile" "$DISTILLED" "$T/run3.json"
run_step4 "$T/run3.json"
expect "hostile description: the title is still the handed one" "$(jq -r .title "$T/run3.json")" "Safe · child"
ls "$T"/pwned* >/dev/null 2>&1; expect "hostile description: nothing in it ran" "$?" "1"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
