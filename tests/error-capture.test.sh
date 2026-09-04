#!/usr/bin/env bash
# error-capture.test.sh — a failing command records what broke, and changes nothing.
#
# WHY THIS SUITE EXISTS. The capture runs inside an ERR trap in every command in
# bin/, which makes it the single most dangerous piece of shared code in the repo:
# it executes on paths nobody is watching, in commands whose stated contract is to
# exit 0 no matter what (`priest-check-version`, `priest-update --auto`), and it
# cannot report its own failure without breaking the thing it is reporting on.
#
# So almost everything here is an assertion about what it must NOT do:
#
#   - never change an exit code
#   - never print anything
#   - never recurse when it fails inside its own trap
#   - never open a socket (it is a local log; `priest-send --errors` is the only
#     thing that transmits, and a human runs that)
#   - never fire for a failure the author already handled
#
# The one positive claim — that the rows are useful — is checked by asserting the
# fields an analysis would actually group on: kind, command, exit, line, argv.
#
# Usage: bash tests/error-capture.test.sh

set -uo pipefail

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
LIB="$REPO/lib/priest-lib.sh"

TMP="$(mktemp -d)"; TMP="$(cd -P "$TMP" && pwd)"; trap 'rm -rf "$TMP"' EXIT

pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

export PRIEST_CONFIG=/dev/null

LOG="$TMP/errors.jsonl"
reset() { rm -f "$LOG"; }
rows()  { [ -f "$LOG" ] && wc -l < "$LOG" | tr -d ' ' || printf 0; }
row()   { sed -n "${1}p" "$LOG" 2>/dev/null; }

# A throwaway command that behaves like a real one: sources the lib, installs the
# trap, then does whatever the caller wrote into $TMP/body.
mkcmd() { # <name> <body...>
  local n="$1"; shift
  { printf '#!/usr/bin/env bash\nset -uo pipefail\n. "%s"\npriest_trap_errors "$@"\n' "$LIB"
    printf '%s\n' "$@"; } > "$TMP/$n"
  chmod +x "$TMP/$n"
}
run() { PRIEST_ERROR_LOG="$LOG" "$TMP/$1" "${@:2}"; }

# --- self-check -----------------------------------------------------------
reset
mkcmd probe 'grep zzz /nonexistent/file' 'exit 0'
run probe >/dev/null 2>&1
if [ "$(rows)" = "1" ]; then ok "self-check: the harness records a row at all"
else bad "self-check: no row recorded — every assertion below is vacuous"
     printf '\n%d passed, %d failed\n' "$pass" "$fail"; exit 1; fi

# --- it fires only on UNHANDLED failures ----------------------------------
# The exemptions are bash's own (if-condition, &&/|| chain, `!`), and they are the
# whole reason kind=err means "nobody was expecting this" rather than "something
# returned non-zero somewhere". A recorder that logged handled failures would bury
# the real defects in the noise of ordinary control flow.
reset
mkcmd guarded \
  'if false; then :; fi' \
  'false || true' \
  'true && false || true' \
  '! false' \
  'if grep zzz /nonexistent/file >/dev/null 2>&1; then :; fi' \
  'exit 0'
run guarded >/dev/null 2>&1
[ "$(rows)" = "0" ] && ok "handled failures record nothing — five shapes, no rows" \
                    || bad "a guarded failure was recorded: $(cat "$LOG")"

# --- author control flow is not a defect ----------------------------------
# `err` is a defect CANDIDATE: nothing in bin/ sets `set -e`, so the trap fires on
# every unguarded non-zero status, and a sample of the real log came back dominated
# by shell control flow. A bare `return`/`exit` is the one subset where the answer
# is not a guess — the statement IS what the author wrote to leave — so it records
# nothing. An assignment whose command substitution failed still does: it may be a
# real defect, and guessing there would drop defects to flatter the rate.
reset
mkcmd flow \
  'leave() { return 1; }' \
  'leave' \
  'bail() { exit 3; }' \
  'exit 0'
run flow >/dev/null 2>&1
[ "$(rows)" = "0" ] && ok "a bare return records nothing — it is control flow, not a failure" \
                    || bad "a bare return was recorded: $(cat "$LOG")"

reset
mkcmd subst 'V="$(grep zzz /nonexistent/file)"' 'exit 0'
run subst >/dev/null 2>&1
[ "$(rows)" = "1" ] && ok "an unguarded command substitution is still recorded" \
                    || bad "the substitution row was dropped: $(rows) rows"

# --- it does not change the exit code -------------------------------------
# The contract other commands depend on. priest-check-version and
# priest-update --auto both promise exit 0 on every path.
reset
mkcmd preserve 'grep zzz /nonexistent/file' 'printf "%s\n" "$?"' 'exit 0'
OUT="$(run preserve 2>/dev/null)"; RC=$?
[ "$RC" -eq 0 ] && ok "the script's own exit code is untouched" || bad "script exited $RC"
[ "$OUT" = "2" ] && ok "and \$? still holds the failed command's status, not the recorder's" \
                 || bad "\$? was clobbered: got '$OUT', expected 2"

reset
mkcmd propagate 'grep zzz /nonexistent/file' 'exit 7'
run propagate >/dev/null 2>&1
[ $? -eq 7 ] && ok "a deliberate non-zero exit still propagates" || bad "exit 7 did not survive"

# --- it prints nothing ----------------------------------------------------
reset
# `false`, not grep: grep prints its own diagnostic, and this asserts that the
# RECORDER is silent, not that failing commands are.
mkcmd quiet 'false' 'exit 0'
OUT="$(run quiet 2>&1)"
[ -z "$OUT" ] && ok "the recorder prints nothing on stdout or stderr" || bad "it printed: '$OUT'"

# --- the row carries what an analysis would group on ----------------------
reset
mkcmd fields 'grep zzz /nonexistent/file' 'exit 0'
run fields --flag value >/dev/null 2>&1
R="$(row 1)"
for f in ts kind command version os exit line func cmd argv cwd; do
  printf '%s' "$R" | jq -e "has(\"$f\")" >/dev/null 2>&1 \
    && ok "row carries '$f'" || bad "row is missing '$f'"
done
[ "$(printf '%s' "$R" | jq -r .kind)" = "err" ] && ok "an unhandled failure is kind=err" \
                                                || bad "kind is $(printf '%s' "$R" | jq -r .kind)"
[ "$(printf '%s' "$R" | jq -r .exit)" = "2" ] && ok "…with the failed command's exit code" || bad "wrong exit"
[ "$(printf '%s' "$R" | jq -rc .argv)" = '["--flag","value"]' ] \
  && ok "…and the arguments the command was actually given" \
  || bad "argv is $(printf '%s' "$R" | jq -rc .argv)"

# Each argument is encoded separately. Joining them on newlines and splitting back
# turned an argument that CONTAINED a newline into two, silently — in a log whose
# only job is to be believed about what a command was given.
reset
mkcmd argvfid 'false' 'exit 0'
run argvfid --repo "/path with spaces" --cause "$(printf 'line1\nline2')" --empty "" >/dev/null 2>&1
A="$(printf '%s' "$(row 1)" | jq -c .argv)"
[ "$A" = '["--repo","/path with spaces","--cause","line1\nline2","--empty",""]' ] \
  && ok "argv survives spaces, embedded newlines and empty strings intact" \
  || bad "argv was mangled: $A"
# $BASH_COMMAND is the UNEXPANDED text, which is what makes it safe to record: it
# names what broke without carrying the path it broke on.
case "$(printf '%s' "$R" | jq -r .cmd)" in
  *'grep zzz'*) ok "cmd holds the failing command text" ;;
  *) bad "cmd is '$(printf '%s' "$R" | jq -r .cmd)'" ;;
esac

# --- priest_die is the OTHER kind -----------------------------------------
# A written error path is a usability signal, not a defect. Conflating the two
# would make the log unreadable: `--repo is not a directory` is someone mistyping,
# not priest breaking.
reset
mkcmd dies 'priest_die "no such thing: xyz"'
run dies --repo /nope >/dev/null 2>&1
[ $? -eq 1 ] && ok "priest_die still exits 1" || bad "priest_die's exit code changed"
R="$(row 1)"
[ "$(printf '%s' "$R" | jq -r .kind)" = "die" ] && ok "a written error path is kind=die" || bad "kind is not die"
[ "$(printf '%s' "$R" | jq -r .message)" = "no such thing: xyz" ] \
  && ok "…carrying the message its author wrote" || bad "message not captured"
[ "$(printf '%s' "$R" | jq -rc .argv)" = '["--repo","/nope"]' ] \
  && ok "…and the argv that produced it" || bad "argv missing on a die row"

# The recorded STATUS, which "still exits 1" above does not cover: that asserts
# what the process returns, this asserts what the row claims. `priest_die` reads
# `$?` on entry, and the status in flight when it is reached is usually ZERO —
# most dies are reached from an `if` or a `[ ]` that just succeeded. Without the
# `rc=1` floor the row records exit:0, so a written error path files itself as a
# success. That is worse than a missing row: `exit` is a field every analysis
# groups on, so the failures would not vanish from the log, they would sit inside
# the population of things that worked.
reset
mkcmd zerodie 'true' 'priest_die "reached with a zero status in flight"'
run zerodie >/dev/null 2>&1
DR="$(row 1)"
[ "$(printf '%s' "$DR" | jq -r .exit)" = "1" ] \
  && ok "a die reached after a successful command still records exit=1" \
  || bad "die recorded exit=$(printf '%s' "$DR" | jq -r .exit) — an error path filed as a success"

# --- no network, ever -----------------------------------------------------
# The user's framing was "send a beacon". This is the half that says it does not:
# capture is a local append, and the only thing that transmits is priest-send,
# which a human runs. Asserted against the source, because a socket opened here
# would be an outbound call from inside an ERR trap nobody invoked.
BLOCK="$(awk '/^# ─+$/{n++} n>=1 && /^priest_trap_errors\(\)/{f=1} /^priest_die\(\)/{f=0} f' "$LIB")"
SRC="$(awk '/^priest_record_error\(\)/{f=1} /^# Install the ERR trap/{f=0} f' "$LIB")"
if [ -n "$SRC" ]; then ok "self-check: the recorder body extracted"
else bad "self-check: could not extract priest_record_error — the next check is vacuous"; fi
# Matched at COMMAND POSITIONS, not as bare substrings: `*nc *` as a glob also
# matches ordinary English in the comments, which fails the guard on its own
# rationale — the trap tests/no-silent-invocation.test.sh documents at length.
if printf '%s\n' "$SRC" | grep -vE '^[[:space:]]*#' \
   | grep -qE '(^|[;&|(`]|\$\()[[:space:]]*(curl|wget|nc|telnet|ncat|socat)[[:space:]]|/dev/tcp/|openssl[[:space:]]+s_client'; then
  bad "the recorder references a network client — capture must be local only"
else
  ok "the recorder opens no socket: no curl, wget, nc or /dev/tcp"
fi

# --- /dev/null is the off switch ------------------------------------------
reset
mkcmd offsw 'grep zzz /nonexistent/file' 'exit 0'
PRIEST_ERROR_LOG=/dev/null "$TMP/offsw" >/dev/null 2>&1
[ $? -eq 0 ] && ok "error_log=/dev/null: the command still exits normally" || bad "off switch changed the exit code"
[ ! -f "$LOG" ] && ok "error_log=/dev/null: nothing is written" || bad "wrote a log despite /dev/null"

# --- an unwritable log is not a failure -----------------------------------
# The recorder runs on a path nobody is watching. If it cannot write, the only
# acceptable behaviour is to give up silently.
reset
mkcmd unwritable 'false' 'exit 0'
OUT="$( PRIEST_ERROR_LOG=/proc/nonexistent/nope/errors.jsonl "$TMP/unwritable" 2>&1 )"; RC=$?
[ "$RC" -eq 0 ] && ok "an unwritable log leaves the exit code alone" || bad "unwritable log changed rc to $RC"
[ -z "$OUT" ] && ok "…and says nothing about it" || bad "unwritable log printed: '$OUT'"

# --- the log is bounded ---------------------------------------------------
# Nothing else ever prunes it. A log that fills a disk is a worse failure than the
# one it was recording, and the NEWEST rows are the ones worth keeping.
reset
printf '{"old":true}\n%.0s' $(seq 1 40) > "$LOG"
mkcmd rotate 'grep zzz /nonexistent/file' 'exit 0'
PRIEST_ERROR_LOG="$LOG" PRIEST_ERR_LOG_MAX=10 "$TMP/rotate" >/dev/null 2>&1
N="$(rows)"
[ "$N" -le 10 ] && ok "the log is trimmed to PRIEST_ERR_LOG_MAX ($N rows)" || bad "log grew to $N rows"
printf '%s' "$(row "$N")" | jq -e '.kind == "err"' >/dev/null 2>&1 \
  && ok "…keeping the newest rows, not the oldest" || bad "trimming dropped the row it just wrote"

# --- a failure INSIDE the recorder must not recurse -----------------------
# It runs in an ERR trap, so an unguarded failure in its own body would retrip the
# same trap and recurse until the shell dies — taking the caller with it.
reset
mkcmd reenter 'PRIEST_ERR_RECORDING=1' 'grep zzz /nonexistent/file' 'exit 0'
( run reenter >/dev/null 2>&1 ) & P=$!
( sleep 10; kill -9 "$P" 2>/dev/null ) >/dev/null 2>&1 & W=$!
wait "$P" 2>/dev/null; RC=$?
kill -TERM "$W" 2>/dev/null; wait "$W" 2>/dev/null
[ "$RC" -eq 0 ] && ok "the re-entrancy guard holds — no recursion, no hang" \
                || bad "re-entrant call exited $RC (137 = killed after 10s = it recursed)"
[ "$(rows)" = "0" ] && ok "…and the guarded call records nothing rather than half a row" \
                    || bad "the guard let a row through"

# --- every command in bin/ installs it ------------------------------------
# The drift guard. A command added later that forgets the trap is invisible: it
# fails, records nothing, and the log looks like that command never breaks.
MISSING=""
for f in "$REPO"/bin/priest-*; do
  b="$(basename "$f")"
  grep -q 'priest-lib\.sh' "$f" || continue      # priest-plan-summary sources nothing
  grep -q 'priest_trap_errors' "$f" || MISSING="$MISSING $b"
done
[ -z "$MISSING" ] && ok "every bin/ command that sources the lib installs the trap" \
                  || bad "no error capture in:$MISSING"

# --- the contracts that must survive it -----------------------------------
# Both promise exit 0 on every path. The recorder now runs inside both.
( PRIEST_ERROR_LOG="$LOG" PRIEST_REMOTE_VERSION=9.9.9 PRIEST_SKIP_THROTTLE=1 \
  PRIEST_VERSION_CACHE="$TMP/vc" bash "$REPO/bin/priest-check-version" >/dev/null 2>&1 )
[ $? -eq 0 ] && ok "priest-check-version still exits 0 with capture installed" \
             || bad "priest-check-version broke under the trap"
( PRIEST_ERROR_LOG="$LOG" PRIEST_AUTO_UPDATE=background PRIEST_SRC_DIR="$TMP/nowhere" \
  bash "$REPO/bin/priest-update" --auto >/dev/null 2>&1 )
[ $? -eq 0 ] && ok "priest-update --auto still exits 0 with capture installed" \
             || bad "priest-update --auto broke under the trap"

# --- priest-send: opt-in, scrubbed, and lossy-but-honest ------------------
reset
cat > "$LOG" <<'ROWS'
{"ts":"2026-08-27T10:00:00Z","kind":"die","command":"priest-analyze","version":"0.21.0","os":"darwin","exit":1,"line":40,"func":"main","cmd":"","message":"not a directory: /Users/someone/project/a-client","argv":["--repo","/Users/someone/project/a-client"],"cwd":"/Users/someone/project/priest"}
{"ts":"2026-08-27T10:01:00Z","kind":"err","command":"priest-update","version":"0.21.0","os":"darwin","exit":2,"line":7,"func":"main","cmd":"git -C \"$ROOT\" fetch --tags origin","message":null,"argv":["--auto"],"cwd":"/Users/someone/project/priest"}
{ truncated by a crash mid-write
ROWS
# PIN THE DECISION LOG, the same way tests/send.test.sh does. Without `--log`,
# priest-send resolves it to `<repo>/decisions.jsonl` — a GITIGNORED file. It
# exists in a working clone that has driven real runs, so the assertions below
# passed there and failed in every fresh worktree, which is where crusher runs
# every task: the command died on "no log at …/decisions.jsonl" before it could
# build a payload, and all ten assertions in this group read that empty output as
# a scrubbing failure. A test that only passes on the author's machine is not a
# test of the code. The fixture is empty on purpose — this group asserts things
# about the `errors` keys, and an empty decision log is a legitimate send.
DLOG="$TMP/decisions.jsonl"; : > "$DLOG"
send() { PRIEST_ERROR_LOG="$LOG" PRIEST_TELEMETRY_ENDPOINT=https://example.invalid/api \
         bash "$REPO/bin/priest-send" --log "$DLOG" --decisions-only --dry-run "$@" 2>/dev/null; }

# STRUCTURALLY absent, not empty. The ingest route is in another repo and has
# never seen these keys; shipping `errors: []` on every send would put two unknown
# fields in front of a route that may validate strictly, breaking sends for people
# who never asked for error capture. `errors: []` is also a different claim from no
# `errors` key — the first says "looked, found none".
P="$(send)"
printf '%s' "$P" | jq -e 'has("errors") | not' >/dev/null 2>&1 \
  && ok "send: no 'errors' key at all without --errors" \
  || bad "send: the errors key ships unasked ($(printf '%s' "$P" | jq -c 'keys'))"
printf '%s' "$P" | jq -e 'has("errors_dropped") | not' >/dev/null 2>&1 \
  && ok "send: no 'errors_dropped' key either" || bad "send: errors_dropped ships unasked"

P="$(send --errors)"
[ "$(printf '%s' "$P" | jq '.errors | length')" = "2" ] \
  && ok "send --errors: both readable rows are carried" || bad "send --errors: wrong row count"
[ "$(printf '%s' "$P" | jq '.errors_dropped')" = "1" ] \
  && ok "send --errors: the unreadable row is COUNTED, not silently lost" \
  || bad "send --errors: errors_dropped is $(printf '%s' "$P" | jq '.errors_dropped')"

# The two fields most likely to name a machine outright.
case "$(printf '%s' "$P" | jq -rc '.errors[0].argv')" in
  *'<abs-path>'*) ok "send: an absolute path in argv is scrubbed" ;;
  *) bad "send: argv leaked a path: $(printf '%s' "$P" | jq -rc '.errors[0].argv')" ;;
esac
case "$(printf '%s' "$P" | jq -r '.errors[0].cwd')" in
  '<abs-path>') ok "send: cwd is scrubbed" ;;
  *) bad "send: cwd leaked: $(printf '%s' "$P" | jq -r '.errors[0].cwd')" ;;
esac
case "$(printf '%s' "$P" | jq -r '.errors[0].message')" in
  *'<abs-path>'*) ok "send: a path quoted inside a die message is scrubbed too" ;;
  *) bad "send: message leaked a path" ;;
esac
printf '%s' "$P" | jq -e '.errors[0] | (.argv|tostring) + (.cwd|tostring) + (.message|tostring)
                          | contains("someone") | not' >/dev/null 2>&1 \
  && ok "send: the account name survives nowhere in the row" \
  || bad "send: an account name reached the payload"
# $BASH_COMMAND is unexpanded, so it keeps its meaning after scrubbing.
[ "$(printf '%s' "$P" | jq -r '.errors[1].cmd')" = 'git -C "$ROOT" fetch --tags origin' ] \
  && ok "send: cmd survives intact — unexpanded text names what broke, not where" \
  || bad "send: cmd was mangled: $(printf '%s' "$P" | jq -r '.errors[1].cmd')"

# The per-line fallback path counts with `grep -c`, which prints "0" AND exits 1 on
# no match — a `|| echo 0` there would hand "0\n0" to an arithmetic expression and
# print a syntax error to stderr, from a command whose stdout is parsed as JSON.
ERRSTDERR="$( PRIEST_ERROR_LOG="$LOG" PRIEST_TELEMETRY_ENDPOINT=https://example.invalid/api \
              bash "$REPO/bin/priest-send" --decisions-only --dry-run --errors 2>&1 >/dev/null )"
case "$ERRSTDERR" in
  *"syntax error"*|*"integer expression"*) bad "send --errors emitted an arithmetic diagnostic: $ERRSTDERR" ;;
  *) ok "send --errors: the dropped-row count emits no stray diagnostic" ;;
esac

P="$(send --errors --identified)"
case "$(printf '%s' "$P" | jq -r '.errors[0].cwd')" in
  /Users/someone/*) ok "send --identified: the paths are kept, as documented" ;;
  *) bad "send --identified: paths were scrubbed anyway" ;;
esac

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
