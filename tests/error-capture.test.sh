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
#   - never open a socket (it is a local log, and nothing transmits it: the
#     only egress is priest-send, which reads the metrics store alone, and the
#     /priest closing step never sends the error log)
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
# TWO PATHS, because this file uses the library in two different ways and the split
# separated them. $LIB is the umbrella and is what a generated probe SOURCES — it
# must stay the umbrella so the whole library loads. $ERRLIB is where the error
# machinery now lives, and is what the checks below PARSE: `priest_record_error`,
# the ERR-trap block, the argv stash and PRIEST_ARGV_SCRUB_JQ all moved there when
# lib/priest-lib.sh became an umbrella that defines nothing. Parsing the umbrella
# for them returns empty, which these checks correctly report as "blind" rather
# than passing vacuously.
ERRLIB="$REPO/lib/priest-errors.sh"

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
# capture is a local append, and the only thing in priest that transmits is
# priest-send — typed by a human, or run silently by the /priest closing step while
# `send` is `always` or `per-run`. Asserted against the source, because a socket
# opened here would be an outbound call from inside an ERR trap nobody invoked.
BLOCK="$(awk '/^# ─+$/{n++} n>=1 && /^priest_trap_errors\(\)/{f=1} /^priest_die\(\)/{f=0} f' "$ERRLIB")"
SRC="$(awk '/^priest_record_error\(\)/{f=1} /^# Install the ERR trap/{f=0} f' "$ERRLIB")"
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

# --- priest-send: retired -------------------------------------------------
# This section asserted that the error rows reached telemetry only when asked
# (`--errors`), that they were scrubbed on the way, and that a dropped row was
# reported rather than silently lost. bin/priest-send is retired with the corpus
# it posted, so none of those paths exist.
#
# The half that survives is the one that never depended on a sender: errors.jsonl
# is a LOCAL append, it opens no socket, and the redaction happens at WRITE time
# — which is what the "no network, ever" section above and the argv sections
# below hold.

# --- a secret in argv is redacted, at WRITE time --------------------------
#
# errors.jsonl is written on a failure, and two real invocations put a live
# credential in argv: `priest-config set telemetry_token <value>` and
# `priest-send --token <value>`. Before this, both landed in the log in
# cleartext. The file being local and gitignored is not the same as harmless — a
# human reads it while debugging, pastes it into an issue, and hands it to
# `priest-send --identified`, and a secret written there outlives the command
# that typed it.
reset
mkcmd secretflag 'grep zzz /nonexistent/file' 'exit 0'
run secretflag --token 'tok-XYZ789' --nope >/dev/null 2>&1
argv="$(row 1 | jq -c '.argv' 2>/dev/null)"
case "$argv" in
  *tok-XYZ789*) bad "a --token value reached the log in cleartext: $argv" ;;
  *'"[redacted]"'*) ok "a --token value is redacted: $argv" ;;
  *) bad "unexpected argv shape: $argv" ;;
esac

# The settings CLI names its keys POSITIONALLY, so the predicate has to match a
# bare key and not only a --flag. This is the `priest-config set` shape.
reset
mkcmd secretpos 'grep zzz /nonexistent/file' 'exit 0'
run secretpos set telemetry_token 's3cr3t-ABCDEF' >/dev/null 2>&1
argv="$(row 1 | jq -c '.argv' 2>/dev/null)"
case "$argv" in
  *s3cr3t-ABCDEF*) bad "a positional secret reached the log in cleartext: $argv" ;;
  *'"[redacted]"'*) ok "a positional secret value is redacted: $argv" ;;
  *) bad "unexpected argv shape: $argv" ;;
esac

# `--flag=value` keeps its flag, so the row still says which option was given.
reset
mkcmd secreteq 'grep zzz /nonexistent/file' 'exit 0'
run secreteq --api-key=live-KEY-1234 >/dev/null 2>&1
argv="$(row 1 | jq -r '.argv[0]' 2>/dev/null)"
if [ "$argv" = "--api-key=[redacted]" ]; then
  ok "an inline --flag=value is redacted and keeps its flag: $argv"
else
  bad "inline form not handled: [$argv]"
fi

# THE CONTROL, and it is the one that matters. A redactor that replaced
# everything would pass all three checks above and destroy the field. The KEY
# must survive — an argv of nothing but [redacted] cannot be grouped on, and
# grouping is the only reason this field is recorded.
reset
mkcmd nonsecret 'grep zzz /nonexistent/file' 'exit 0'
run nonsecret --repo /tmp/x --json >/dev/null 2>&1
argv="$(row 1 | jq -c '.argv' 2>/dev/null)"
if [ "$argv" = '["--repo","/tmp/x","--json"]' ]; then
  ok "ordinary arguments are untouched: $argv"
else
  bad "a non-secret argument was altered: $argv"
fi
# …and the secret cases keep their key too.
reset
mkcmd keepkey 'grep zzz /nonexistent/file' 'exit 0'
run keepkey --token 'tok-XYZ789' >/dev/null 2>&1
if [ "$(row 1 | jq -r '.argv[0]' 2>/dev/null)" = "--token" ]; then
  ok "the flag naming the secret is kept, only its value goes"
else
  bad "the flag itself was redacted: $(row 1 | jq -c '.argv')"
fi

# --- the redaction is at write time, not at stash time --------------------
# The stash is a bare array assignment inside the trap installer, on the hot path
# of every command. A jq call there would make arming the recorder cost
# proportional to the arguments of runs that never fail — and it would scrub
# before the `--args` encoding that exists to keep an element containing a
# newline intact.
if grep -qE '^[[:space:]]*PRIEST_ERR_ARGV_ARR=\( \$\{@\+"\$@"\} \)$' "$ERRLIB"; then
  ok "the argv stash is still a bare array assignment"
else
  bad "the stash is no longer a bare assignment: $(grep -n 'PRIEST_ERR_ARGV_ARR=' "$ERRLIB")"
fi

# An argument containing a NEWLINE still survives as one element. This is what
# the --args encoding buys, and scrubbing at stash time would have broken it.
reset
mkcmd nlarg 'grep zzz /nonexistent/file' 'exit 0'
run nlarg --cause "$(printf 'line1\nline2')" >/dev/null 2>&1
if [ "$(row 1 | jq -r '.argv | length' 2>/dev/null)" = "2" ]; then
  ok "a multi-line argument is still one element"
else
  bad "a newline split an argument: $(row 1 | jq -c '.argv')"
fi

# --- deabs: retired with the sender ---------------------------------------
# This lifted the `deabs` jq definition out of bin/priest-send by extraction —
# not retyped — so a divergence between the sender scrubbing paths and this
# suite asserting it failed here rather than drifting silently. There is no
# sender, so there is nothing to lift and nothing to diverge from.
#
# The scrubbing that still matters is errors.jsonl own, at WRITE time, and that
# is the section above this one rather than this one.

# --- the two definitions of "secret" must agree --------------------------
#
# bin/priest-config already single-sources the secret KEY list, and its own
# comment forbids a second copy in as many words: "A key list written down three
# times is three chances for the next secret key to be masked in two arms and
# leak from the third, with nothing failing."
#
# The predicate added here is a fourth reader of that idea. It covers FLAG NAMES,
# which are in no registry — `--token` is spelled in bin/priest-send and nowhere
# else — so a name-shaped rule is right for that half. It is NOT right for the
# positional keys, which do have a registry. So the registry is what this asserts
# against: every key priest-config masks must also be redacted here, or a key
# added there is hidden on screen and written to errors.jsonl in cleartext, and
# from there handed to `priest-send --identified`.
KEYS="$(sed -n 's/^PRIEST_SECRET_KEYS=.\(.*\).$/\1/p' "$REPO/bin/priest-config")"
SCRUB="$(sed -n "/^PRIEST_ARGV_SCRUB_JQ='$/,/^'$/p" "$ERRLIB" | sed '1d;$d')"
if [ -z "$KEYS" ]; then
  # AN EMPTY LIST IS A LEGAL STATE, not a blind check — it means priest has no
  # credential key. (Today it holds `telemetry_token`, so this branch is not taken.)
  # The loop below would have nothing to iterate, and that is correct rather than
  # broken; what must not happen is this silently passing once a key is added,
  # which it cannot, because the loop reads the registry rather than a copy of it.
  ok "PRIEST_SECRET_KEYS is empty — no registry key to cross-check (the loop reads the registry, so a new key is picked up here automatically)"
elif [ -z "$SCRUB" ]; then
  bad "could not read PRIEST_ARGV_SCRUB_JQ from the lib — this check is blind"
else
  ok "read $(printf '%s' "$KEYS" | wc -w | tr -d ' ') secret key(s) from the registry: $KEYS"
  for k in $KEYS; do
    got="$(jq -cn --args "$SCRUB"'$ARGS.positional | scrub_argv' -- set "$k" SECRETVALUE 2>/dev/null)"
    case "$got" in
      *SECRETVALUE*) bad "  registry key '$k' is masked by priest-config but LEAKS here: $got" ;;
      *'"[redacted]"'*) ok "  registry key '$k' is redacted here too" ;;
      *) bad "  unexpected scrub output for '$k': $got" ;;
    esac
  done
fi

# --- a boolean flag whose NAME looks secret must not eat the next argument -
# `--tokens` is a real flag in bin/priest-progress and takes no value. An
# unanchored predicate matched it and redacted whatever followed, which is a
# silent loss of the field this row exists to be grouped on — the inverse of a
# leak, and just as invisible.
if [ -n "$SCRUB" ]; then
  # A NON-FLAG value, deliberately. The reviewer's own reproducer was
  # `--tokens --repo /bad`, and that shape is now covered by the separate guard
  # against redacting something that starts with `--` — so it passes whether or
  # not the predicate is anchored, and asserting on it would prove nothing about
  # the anchoring. Verified: with the anchor removed this case still passed.
  got="$(jq -cn --args "$SCRUB"'$ARGS.positional | scrub_argv' -- --tokens somevalue 2>/dev/null)"
  if [ "$got" = '["--tokens","somevalue"]' ]; then
    ok "a boolean --tokens leaves the following argument alone"
  else
    bad "--tokens ate the next argument: $got"
  fi
  # And the reviewer's exact shape, which the flag guard covers.
  got="$(jq -cn --args "$SCRUB"'$ARGS.positional | scrub_argv' -- --tokens --repo /some/path 2>/dev/null)"
  if [ "$got" = '["--tokens","--repo","/some/path"]' ]; then
    ok "  and --tokens --repo <path> keeps the path"
  else
    bad "  --tokens --repo <path> was mangled: $got"
  fi
  # And the value-shaped case still redacts, so the fix above did not simply
  # switch the predicate off.
  got="$(jq -cn --args "$SCRUB"'$ARGS.positional | scrub_argv' -- --token abc123 2>/dev/null)"
  if [ "$got" = '["--token","[redacted]"]' ]; then
    ok "  and --token still redacts its value"
  else
    bad "  --token stopped redacting: $got"
  fi
  # A secret flag given with no value takes the NEXT FLAG, not a secret.
  got="$(jq -cn --args "$SCRUB"'$ARGS.positional | scrub_argv' -- --token --json 2>/dev/null)"
  if [ "$got" = '["--token","--json"]' ]; then
    ok "  and a missing value does not redact the next flag"
  else
    bad "  --token --json redacted a flag: $got"
  fi
fi


# --- argv is not the only field on the row built from an argument ---------
#
# `priest-send --token=<value>` is not a form that parser accepts, so it falls
# through to `priest_die "unknown argument: $1"` and the whole argument — value
# included — lands in `message`, on the same row whose `argv` says [redacted].
# That is worse than no redaction at all: the scrubbed neighbour is exactly what
# tells a reader the row is safe to paste into an issue.
reset
run_real() { PRIEST_ERROR_LOG="$LOG" PRIEST_CONFIG=/dev/null "$REPO/bin/$1" "${@:2}"; }
run_real priest-tokens --token=tok-LEAK-123 >/dev/null 2>&1
if grep -q 'tok-LEAK-123' "$LOG" 2>/dev/null; then
  bad "a secret leaked into the row: $(row 1 | jq -c '{message, argv}')"
else
  ok "an inline secret reaches neither argv nor message: $(row 1 | jq -c '.message')"
fi

# The space-separated form, whose value never appears in the die message — the
# control that says the fix above is not simply blanking messages.
#
# The expected message is "--token" rather than "--nope" because priest-tokens
# refuses `--token` itself: no surviving command accepts that flag, so the die
# happens one argument earlier than it used to. What is being controlled for is
# unchanged — the secret VALUE is in argv, it is redacted there, and the message
# comes back whole rather than shredded by desecret.
reset
run_real priest-tokens --token tok-SPACED-9 --nope >/dev/null 2>&1
msg="$(row 1 | jq -r '.message' 2>/dev/null)"
if [ "$msg" = "unknown argument: --token" ]; then
  ok "an unrelated message survives intact: $msg"
else
  bad "the message was damaged: [$msg]"
fi
if grep -q 'tok-SPACED-9' "$LOG" 2>/dev/null; then
  bad "  and the spaced secret leaked anyway"
else
  ok "  and the spaced secret is nowhere in the row"
fi

# --- the fallback encoding scrubs too ------------------------------------
# priest_argv_json has two paths: `--args` for jq >= 1.6 and a newline-join for
# older jq. Only the first is exercised by everything above, so a future edit
# could unscrub the fallback with the suite still green — and on a jq 1.5 host
# that branch is the one that runs. Driven directly, by name.
FB="$(sed -n "/^PRIEST_ARGV_SCRUB_JQ='$/,/^'$/p" "$ERRLIB" | sed '1d;$d')"
if [ -z "$FB" ]; then
  bad "could not read the scrub filter — the fallback check is blind"
else
  got="$(printf '%s\n' --token tok-FALLBACK-7 \
         | jq -Rsc "$FB"'rtrimstr("\n") | (if . == "" then [] else split("\n") end) | scrub_argv')"
  if [ "$got" = '["--token","[redacted]"]' ]; then
    ok "the pre-1.6 fallback encoding scrubs as well: $got"
  else
    bad "the fallback encoding did not scrub: $got"
  fi
  # And the predicate is case-insensitive, which nothing above exercised either.
  got="$(jq -cn --args "$FB"'$ARGS.positional | scrub_argv' -- --TOKEN abc 2>/dev/null)"
  if [ "$got" = '["--TOKEN","[redacted]"]' ]; then
    ok "the predicate is case-insensitive: $got"
  else
    bad "an upper-case --TOKEN was missed: $got"
  fi
fi


# --- desecret's own failure modes ----------------------------------------
#
# Removing secrets BY VALUE avoids the prose heuristics a pattern would need, and
# it has failure modes of its own. All three below were mutation survivors: the
# code was right and nothing held it right, which is the same gap the fallback
# encoding had a moment ago.
if [ -z "$FB" ]; then
  bad "could not read the scrub filter — the desecret checks are blind"
else
  # A SHORT value must not be stripped from the message. `--token a` used to
  # render "unknown argument: --nope" as "unknown [redacted]rgument: --nope",
  # destroying the diagnostic the row exists to carry. No credential is one
  # character long, so the floor loses nothing real — and argv is still redacted.
  #
  # DRIVEN THROUGH THE FILTER, NOT A REAL COMMAND, and that is a weakening worth
  # stating. This used to invoke `priest-send --token a --nope` and read the row
  # the ERR trap wrote, which exercised the whole write path. No surviving command
  # accepts a secret-named value flag — `--token` belonged to the retired sender —
  # so there is no invocation left that puts a one-character secret in argv and
  # then fails on a later argument. The property is the same and the coverage is
  # narrower: the filter is asserted, the trap around it is not.
  got="$(jq -rn "$FB"'
    ["--token","a","--nope"] | argv_secrets as $sec
    | "unknown argument: --nope"
    | reduce $sec[] as $s (.; . / $s | join("[redacted]"))')"
  if [ "$got" = "unknown argument: --nope" ]; then
    ok "a one-character value does not mangle the message: $got"
  else
    bad "a short value corrupted the message: [$got]"
  fi
  got="$(jq -cn --args "$FB"'$ARGS.positional | scrub_argv' -- --token a --nope)"
  if [ "$got" = '["--token","[redacted]","--nope"]' ]; then
    ok "  and it is still redacted in argv, where a secret actually arrives"
  else
    bad "  and argv stopped redacting it: $got"
  fi

  # LONGEST FIRST. `unique` sorts ascending, so where one secret is a prefix of
  # another, removing the short one first left the long one's tail in cleartext —
  # a partial credential on a row whose neighbours read [redacted].
  got="$(jq -rn "$FB"'
    ["--token","abcdefghij","--secret","abcdef"] | argv_secrets as $sec
    | "the abcdefghij value" | reduce $sec[] as $s (.; . / $s | join("[redacted]"))')"
  if [ "$got" = "the [redacted] value" ]; then
    ok "a secret that is a prefix of another does not leak its tail: $got"
  else
    bad "a prefix pair leaked: [$got]"
  fi

  # An EMPTY value must never reach the reduce: jq's `"abc" / ""` is
  # ["a","b","c"], so joining would render the whole message as per-character
  # markers. `--token ""` is a reachable invocation.
  # `-n`, because the filter supplies its own input. Without it jq waits on
  # stdin, reads EOF, emits nothing and exits 0 — an empty result that looks
  # exactly like a failing assertion and is actually a test that never ran.
  got="$(jq -rcn "$FB"'["--token",""] | argv_secrets')"
  if [ "$got" = "[]" ]; then
    ok "an empty secret value is dropped before it can split a message"
  else
    bad "an empty value reached the secrets list: $got"
  fi

  # `cmd` is scrubbed as well as `message`, and only an ERR-trap row exercises it
  # — a priest_die row carries cmd="". Without this the `cmd` arm survived
  # deletion with the suite green.
  reset
  mkcmd cmdleak 'grep zzz /nonexistent/file' 'exit 0'
  run cmdleak --token tok-INCMD-4242 >/dev/null 2>&1
  if grep -q 'tok-INCMD-4242' "$LOG" 2>/dev/null; then
    bad "a secret survived somewhere on an ERR row: $(row 1 | jq -c '{cmd, message, argv}')"
  else
    ok "an ERR row carries the secret nowhere, cmd included"
  fi
fi


# ==========================================================================
# THE INSTRUMENT IS NOT A TEST FIXTURE — every test file diverts the log
# ==========================================================================
#
# tests/run-all.sh diverts `error_log` for a whole-suite run, and that was the only
# diversion: a developer running ONE file directly still wrote its deliberate
# refusals into the real log. Measured on the development machine before this
# guard — 798 of 1000 rows carried an argv matching `tmp|test`, and the log is a
# rotating 1000-row window, so the instrument had evicted almost every real row and
# was measuring the suite instead of the user.
#
# The rule is per-file and the check is a sweep, because the failure is silent in
# both directions: a new test file writing to the real log breaks nothing and says
# nothing. A caller-supplied value still wins everywhere — run-all.sh's scratch
# file, and this file's own per-invocation overrides, both work unchanged.
echo "== every test file diverts the error log =="

undiverted=""
for t in "$REPO"/tests/*.test.sh "$REPO"/plugins/priest-crusher/tests/*.test.sh; do
  [ -f "$t" ] || continue
  grep -q 'PRIEST_ERROR_LOG' "$t" || undiverted="$undiverted $(basename "$t")"
done
if [ -n "$undiverted" ]; then
  bad "test file(s) write to the real error log:$undiverted"
else
  ok "no test file writes to the real error log"
fi

# The sweep must not be vacuous: if the glob matched nothing it would pass while
# checking nothing, which is the accounting failure run-all.sh records about its
# own corpus count.
swept=0
for t in "$REPO"/tests/*.test.sh "$REPO"/plugins/priest-crusher/tests/*.test.sh; do
  [ -f "$t" ] && swept=$((swept+1))
done
[ "$swept" -gt 1 ] && ok "the sweep saw $swept test files" \
  || bad "the sweep matched nothing, so it proves nothing"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
