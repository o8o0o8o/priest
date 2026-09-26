#!/usr/bin/env bash
# sound.test.sh — the terminal-state sound never costs a run anything.
#
# THE POINT OF THIS FILE. `bin/priest-sound` is a notification, and a notification
# that can fail the thing it is announcing is worse than no notification at all.
# So the contract is unusually strong for a command this small: on every path where
# the sound simply could not be played it exits 0 and prints NOTHING — not to
# stdout, not to stderr. The three ways that happens are enumerated below and each
# gets its own case, because "no player installed" is the only one anybody thinks
# of and it is not the only one that occurs.
#
# The one thing that IS loud is a usage error, and that asymmetry is deliberate: a
# bad state name is a typo in whoever calls it, not a condition of the host,
# and swallowing it would make a broken instruction undetectable forever.
#
# Usage: bash tests/sound.test.sh

set -uo pipefail

# --- settings isolation ---------------------------------------------------
# The same reason every other suite does this: notify_sound has a real default,
# and a developer who has set it to `off` would otherwise turn the "it plays"
# assertions vacuous while the file still reported green.
export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"
# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
CMD="$REPO/bin/priest-sound"
DOC="$REPO/docs/SETTINGS.md"
SKILL="$REPO/skills/priest/SKILL.md"

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

# A fake sound dir, so nothing here depends on /System/Library/Sounds existing.
mkdir -p "$TMP/sounds"; : > "$TMP/sounds/Hero.aiff"; : > "$TMP/sounds/Submarine.aiff"

# run <expected-exit> <label> -- env... -- args...
# Captures stdout and stderr SEPARATELY, because the whole claim is about stderr.
run_case() {
  local want="$1" label="$2"; shift 2
  local out err rc
  out="$TMP/out"; err="$TMP/err"
  ( "$@" ) >"$out" 2>"$err"; rc=$?
  local o e; o="$(cat "$out")"; e="$(cat "$err")"
  if [ "$rc" -ne "$want" ]; then bad "$label: exit $rc, wanted $want"; return; fi
  if [ "$want" -eq 0 ] && { [ -n "$o" ] || [ -n "$e" ]; }; then
    bad "$label: exited 0 but printed — stdout[$o] stderr[$e]"; return
  fi
  ok "$label"
}

# --- self-check first -----------------------------------------------------
# Every assertion below runs the command. If it is not executable they would all
# fail for one uninformative reason, so say that reason once.
[ -x "$CMD" ] && ok "self-check: bin/priest-sound exists and is executable" \
              || { bad "self-check: bin/priest-sound is missing or not executable"; printf '\n%d passed, %d failed\n' "$pass" "$fail"; exit 1; }

# --- the three environment failures: silent, exit 0 -----------------------
# (a) no player on PATH at all.
run_case 0 "no player installed: exit 0, silent" \
  env PRIEST_SOUND_PLAYER=priest-no-such-player-xyz PRIEST_SOUND_DIR="$TMP/sounds" "$CMD" done

# (b) a player that IS found and fails. `false` is a real binary that always
#     exits 1 — the case a `command -v` guard alone does not cover, and the one
#     the first review round caught as missing.
run_case 0 "player found but exits non-zero: exit 0, silent" \
  env PRIEST_SOUND_PLAYER=false PRIEST_SOUND_DIR="$TMP/sounds" "$CMD" done

# (c) a working player, but the sound file is not there.
run_case 0 "sound file missing: exit 0, silent" \
  env PRIEST_SOUND_PLAYER=true PRIEST_SOUND_DIR="$TMP/empty-dir" "$CMD" blocked

# --- both states work, and the switch is real -----------------------------
run_case 0 "state 'done' is accepted" \
  env PRIEST_SOUND_PLAYER=true PRIEST_SOUND_DIR="$TMP/sounds" "$CMD" done
run_case 0 "state 'blocked' is accepted" \
  env PRIEST_SOUND_PLAYER=true PRIEST_SOUND_DIR="$TMP/sounds" "$CMD" blocked
run_case 0 "notify_sound=off short-circuits, still exit 0 and silent" \
  env PRIEST_NOTIFY_SOUND=off PRIEST_SOUND_PLAYER=true PRIEST_SOUND_DIR="$TMP/sounds" "$CMD" done

# The off switch must actually reach the player, or `off` is decorative. A player
# that records being called tells the two apart.
# The probe records the FILE IT WAS HANDED, not merely that it was called. An
# earlier version recorded only "called", which left the state -> sound mapping in
# bin/priest-sound completely untested: swapping the two case arms so `done` played
# Submarine and `blocked` played Hero passed all 24 assertions. Gate B reproduced
# that. The `grep -q Hero.aiff "$CMD"` check below cannot catch it either — both
# names are present in the file whichever way round they are wired.
probe="$TMP/probe.sh"
printf '#!/bin/sh\necho "$1" >> "%s/calls"\n' "$TMP" > "$probe"; chmod +x "$probe"

: > "$TMP/calls"
( env PRIEST_NOTIFY_SOUND=on PRIEST_SOUND_PLAYER="$probe" PRIEST_SOUND_DIR="$TMP/sounds" "$CMD" done ) >/dev/null 2>&1
# Playback is backgrounded, so give the detached child a moment to land.
for _ in 1 2 3 4 5 6 7 8 9 10; do [ -s "$TMP/calls" ] && break; sleep 0.2; done
[ -s "$TMP/calls" ] && ok "notify_sound=on actually invokes the player" \
                    || bad "notify_sound=on never invoked the player — the 'on' path is dead"

# THE MAPPING ITSELF. This is the assertion whose absence Gate B caught: run each
# state for real and check which file actually reached the player.
for pair in "done:Hero.aiff:Submarine.aiff" "blocked:Submarine.aiff:Hero.aiff"; do
  state="${pair%%:*}"; rest="${pair#*:}"; want="${rest%%:*}"; wrong="${rest##*:}"
  : > "$TMP/calls"
  ( env PRIEST_NOTIFY_SOUND=on PRIEST_SOUND_PLAYER="$probe" PRIEST_SOUND_DIR="$TMP/sounds" "$CMD" "$state" ) >/dev/null 2>&1
  for _ in 1 2 3 4 5 6 7 8 9 10; do [ -s "$TMP/calls" ] && break; sleep 0.2; done
  got="$(cat "$TMP/calls")"
  case "$got" in
    *"$want")  ok "state '$state' plays $want" ;;
    *"$wrong") bad "state '$state' plays $wrong — THE TWO SOUNDS ARE SWAPPED" ;;
    "")        bad "state '$state' invoked the player with nothing recorded" ;;
    *)         bad "state '$state' played an unexpected file: $got" ;;
  esac
done

: > "$TMP/calls"
( env PRIEST_NOTIFY_SOUND=off PRIEST_SOUND_PLAYER="$probe" PRIEST_SOUND_DIR="$TMP/sounds" "$CMD" done ) >/dev/null 2>&1
sleep 0.5
[ -s "$TMP/calls" ] && bad "notify_sound=off STILL invoked the player — the switch is decorative" \
                    || ok "notify_sound=off does not invoke the player"

# --- playback does not block ----------------------------------------------
# The regression this guards: afplay is synchronous, so a foreground call would
# stall the terminal at every stopping point, and a player with no audio device
# behind it can block for good. A 5-second sleeper must not cost 5 seconds.
slow="$TMP/slow.sh"; printf '#!/bin/sh\nsleep 5\n' > "$slow"; chmod +x "$slow"
t0=$(date +%s)
( env PRIEST_SOUND_PLAYER="$slow" PRIEST_SOUND_DIR="$TMP/sounds" "$CMD" done ) >/dev/null 2>&1
t1=$(date +%s)
if [ $((t1 - t0)) -lt 3 ]; then
  ok "a slow player does not block the caller (returned in $((t1-t0))s, not 5)"
else
  bad "playback is blocking: took $((t1-t0))s against a 5s player — it is not detached"
fi

# --- a usage error IS loud ------------------------------------------------
# The asymmetry. These are caller bugs, not host conditions.
for badarg in "" "finished" "done blocked"; do
  # shellcheck disable=SC2086
  ( "$CMD" $badarg ) >/dev/null 2>"$TMP/uerr"; rc=$?
  lbl="$([ -z "$badarg" ] && echo '(no argument)' || echo "$badarg")"
  if [ "$rc" -eq 2 ] && [ -s "$TMP/uerr" ]; then
    ok "usage error is loud: '$lbl' exits 2 and says why"
  else
    bad "usage error swallowed: '$lbl' exited $rc, stderr $([ -s "$TMP/uerr" ] && echo nonempty || echo EMPTY)"
  fi
done

# --- the wiring the setting depends on ------------------------------------
# settings-drift.test.sh (deleted) proved registry/doc/code agree about the KEY. It could not
# prove the key is read for the right reason, which is what these check.
grep -q 'priest_setting notify_sound' "$CMD" \
  && ok "the key is read through priest_setting (a real, greppable call site)" \
  || bad "notify_sound is not read via priest_setting — the call site is invisible"

grep -q 'priest_trap_errors' "$CMD" \
  && ok "the error trap is installed (tests/error-capture.test.sh requires it)" \
  || bad "no priest_trap_errors — error-capture.test.sh will fail"

# --- the protocol no longer plays it --------------------------------------
# The sound was dropped from /priest's protocol: the main thread runs no command
# of its own any more (every command lives in a subagent step), and a sound played
# from inside a subagent would fire at the wrong moment — when the step returns,
# not when the human is asked. `bin/priest-sound` stays as a standalone command and
# everything above still holds it; what is asserted here is that no protocol file
# calls it, so a call site cannot creep back in without this test being edited.
n_sites="$(cat "$SKILL" "$REPO"/skills/priest/references/*.md | grep -c 'priest-sound')"
[ "$n_sites" -eq 0 ] && ok "the /priest protocol names no priest-sound call site ($n_sites)" \
                     || bad "the /priest protocol names priest-sound $n_sites times, expected 0"

grep -q 'Hero.aiff' "$CMD" && grep -q 'Submarine.aiff' "$CMD" \
  && ok "the two sounds are distinct and named in the command" \
  || bad "the command does not name both Hero.aiff and Submarine.aiff"

# --- the docs say BOTH sounds play, not merely that a Stop hook exists ----
# A bare `grep -i 'stop hook'` was the original check and it was too weak: a
# sentence saying "this does NOT touch the Stop hook" would satisfy it while
# contradicting the requirement. Both patterns must land in ONE paragraph.
para="$(awk 'BEGIN{RS=""} /[Ss]top hook/ && /both|in addition|as well|two sounds/' "$DOC")"
[ -n "$para" ] \
  && ok "docs/SETTINGS.md states in one paragraph that the Stop-hook sound and this one BOTH play" \
  || bad "docs/SETTINGS.md never says, in a single paragraph, that both sounds are heard"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
