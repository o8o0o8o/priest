#!/usr/bin/env bash
# metrics-report.test.sh — the clean handover rate and the escalation count in
# `priest-metrics report`, over a scratch store of hand-written marks.
#
# What it holds:
#   1. A run is clean when no span STARTS at or after its handover. A span that
#      straddles the handover stays clean; a start exactly at the handover, a
#      closed span after it and an unpaired start after it are all not clean.
#   2. Runs with no handover mark are outside the denominator and counted on
#      their own line.
#   3. The rate prints its n and the Clopper-Pearson interval, and an empty
#      denominator prints `n=0 — no interval`, never a percentage.
#   4. Each run reports how many `step: "escalate"` starts it has.
#   5. `--json` stays an array, every key it had before is still there, and the
#      new figures are additive. `--run` scopes the rate to that run.
#
# The expected rates are LITERALS worked out from the fixture, not recomputed
# from the report's own output — a check that took k and n from the thing it
# checks would pass with both wrong.
#
# Usage: bash tests/metrics-report.test.sh

set -uo pipefail

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
METRICS="$REPO/bin/priest-metrics"

pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

command -v jq >/dev/null 2>&1 || { printf 'SKIP: jq not found\n'; exit 0; }

TMP="$(cd -P "$(mktemp -d)" && pwd)"; trap 'rm -rf "$TMP"' EXIT
STORE="$TMP/metrics.jsonl"
mkdir -p "$TMP/home/.claude"

report() { # <args...> — the command, against the scratch store only
  env -u PRIEST_CONFIG HOME="$TMP/home" CLAUDE_CONFIG_DIR="$TMP/home/.claude" \
    PRIEST_METRICS_LOG="$STORE" PRIEST_ERROR_LOG=/dev/null \
    bash "$METRICS" report --no-tokens "$@"
}
mark() { # <run> <step> <edge> <minute> — one row, minutes past 10:00
  printf '{"schema":1,"at":"2026-01-01T10:%02d:00Z","run_id":"%s","step":"%s","edge":"%s","note":null}\n' \
    "$4" "$1" "$2" "$3"
}

# --- the fixture: seven runs ----------------------------------------------------
{
  # clean — work, then the handover, then nothing
  mark r-clean      crusher  start    0;  mark r-clean      crusher  end     10
  mark r-clean      task     handover 20
  # extra time — a closed span after the handover
  mark r-extra      crusher  start    0;  mark r-extra      crusher  end     10
  mark r-extra      task     handover 11
  mark r-extra      fix      start   15;  mark r-extra      fix      end     25
  # an unpaired start after the handover — never closed, still not clean
  mark r-unpaired   crusher  start    0;  mark r-unpaired   crusher  end      5
  mark r-unpaired   task     handover  6
  mark r-unpaired   fix      start    7
  # a start exactly AT the handover — "at or after", so not clean
  mark r-at         crusher  start    0;  mark r-at         crusher  end      5
  mark r-at         task     handover  8
  mark r-at         review   start    8;  mark r-at         review   end      9
  # no handover — outside the rate
  mark r-noho       crusher  start    0;  mark r-noho       crusher  end      5
  # two escalations before the handover — clean, escalations 2
  mark r-escalate   crusher  start    0
  mark r-escalate   escalate start    2;  mark r-escalate   escalate end      3
  mark r-escalate   escalate start    4;  mark r-escalate   escalate end      6
  mark r-escalate   crusher  end     10
  mark r-escalate   task     handover 12
  # a span that starts before the handover and ends after it — still clean
  mark r-straddle   crusher  start    0
  mark r-straddle   task     handover  5
  mark r-straddle   crusher  end     10
} > "$STORE"

# k = r-clean, r-escalate, r-straddle; n = the six runs with a handover.
J="$(report --json)"; rc=$?
[ "$rc" -eq 0 ] && printf '%s' "$J" | jq -e 'type == "array" and length == 7' >/dev/null \
  && ok "--json is still an array, one object per run" || bad "--json rc=$rc: $J"

clean_of() { printf '%s' "$J" | jq -c --arg r "$1" '.[] | select(.run_id == $r) | [.clean, .clean_withheld]'; }
[ "$(clean_of r-clean)"    = '[true,null]' ]  && ok "a run with nothing after the handover is clean" || bad "r-clean: $(clean_of r-clean)"
[ "$(clean_of r-straddle)" = '[true,null]' ]  && ok "a span straddling the handover leaves the run clean" || bad "r-straddle: $(clean_of r-straddle)"
[ "$(clean_of r-escalate)" = '[true,null]' ]  && ok "escalations before the handover leave the run clean" || bad "r-escalate: $(clean_of r-escalate)"
[ "$(clean_of r-extra)"    = '[false,null]' ] && ok "a closed span after the handover is not clean" || bad "r-extra: $(clean_of r-extra)"
[ "$(clean_of r-unpaired)" = '[false,null]' ] && ok "an unpaired start after the handover is not clean" || bad "r-unpaired: $(clean_of r-unpaired)"
[ "$(clean_of r-at)"       = '[false,null]' ] && ok "a start exactly at the handover is not clean" || bad "r-at: $(clean_of r-at)"
[ "$(clean_of r-noho)"     = '[null,"no handover mark"]' ] && ok "a run with no handover is withheld, named" || bad "r-noho: $(clean_of r-noho)"

rate="$(printf '%s' "$J" | jq -c '.[0].clean_handover_rate | [.clean, .n, .rate, .interval, .no_handover, .unreadable]')"
[ "$rate" = '[3,6,0.5,"[11.8%, 88.2%]",1,0]' ] && ok "the rate is 3 of 6 with its exact interval; 1 run outside it" \
  || bad "clean_handover_rate: $rate"
[ "$(printf '%s' "$J" | jq '[.[].clean_handover_rate] | unique | length')" = 1 ] \
  && ok "every run object carries the same store-wide rate" || bad "the rate differs between run objects"

# The literal above is the definition's, not a copy of the report's arithmetic:
# check it once against the ONE definition in lib/priest-schema.sh.
lib_ci="$(bash -c '. "$1/lib/priest-lib.sh"; jq -rn "$PRIEST_CI_JQ cp_ci(3;6)"' _ "$REPO")"
[ "$lib_ci" = "[11.8%, 88.2%]" ] && ok "the interval is lib/priest-schema.sh's cp_ci" || bad "cp_ci(3;6) = $lib_ci"

esc="$(printf '%s' "$J" | jq -cS 'map({(.run_id): .escalations}) | add')"
[ "$esc" = '{"r-at":0,"r-clean":0,"r-escalate":2,"r-extra":0,"r-noho":0,"r-straddle":0,"r-unpaired":0}' ] \
  && ok "escalations are counted per run from escalate starts" || bad "escalations: $esc"

# --- the keys that were there before are still there ---------------------------
old_run='["first_at","handover","handovers","last_at","run_id","seconds_extra","seconds_to_handover","spans","unpaired"]'
new_run='["clean","clean_handover_rate","clean_withheld","escalations"]'
keys="$(printf '%s' "$J" | jq -c --argjson new "$new_run" '[.[] | keys - $new] | unique')"
[ "$keys" = "[$old_run]" ] && ok "every pre-existing run key is unchanged" || bad "run keys: $keys"
added="$(printf '%s' "$J" | jq -c --argjson old "$old_run" '[.[] | keys - $old] | unique')"
[ "$added" = "[$new_run]" ] && ok "exactly four keys are added per run" || bad "added keys: $added"
skeys="$(printf '%s' "$J" | jq -c '[.[].spans[] | keys] | unique')"
[ "$skeys" = '[["extra","from","note","seconds","step","to","tokens"]]' ] && ok "span keys unchanged" || bad "span keys: $skeys"

# --- the text rendering ---------------------------------------------------------
T="$(report)"
printf '%s\n' "$T" | grep -qx 'clean handover rate        : 3/6 = 50% \[11.8%, 88.2%\] (n=6)' \
  && ok "text: the rate with its n and interval" || bad "text rate line: $(printf '%s\n' "$T" | grep 'clean handover rate')"
printf '%s\n' "$T" | grep -qx 'runs with no handover mark : 1 (not in the rate)' \
  && ok "text: the no-handover runs on their own line" || bad "text no-handover line missing"
printf '%s\n' "$T" | grep -q 'runs withheld, unreadable' \
  && bad "text: an unreadable line printed when nothing was unreadable" || ok "text: no unreadable line when there is none"
[ "$(printf '%s\n' "$T" | grep -c '^  clean handover  : yes$')" = 3 ] \
  && ok "text: three runs read clean" || bad "text: clean lines: $(printf '%s\n' "$T" | grep -c '^  clean handover  : yes$')"
[ "$(printf '%s\n' "$T" | grep -c '^  clean handover  : no (a span started at or after handover)$')" = 3 ] \
  && ok "text: three runs read not clean" || bad "text: not-clean lines wrong"
printf '%s\n' "$T" | grep -qx '  clean handover  : —(no handover mark)' \
  && ok "text: the no-handover run names why it has no verdict" || bad "text: withheld line missing"
printf '%s\n' "$T" | awk '/^r-escalate$/{f=1} f&&/escalations/{print; exit}' | grep -qx '  escalations     : 2' \
  && ok "text: the escalation count per run" || bad "text: r-escalate escalations line"

# --- --run scopes the rate -------------------------------------------------------
one="$(report --json --run r-clean | jq -c '.[0].clean_handover_rate | [.clean, .n, .interval, .no_handover]')"
[ "$one" = '[1,1,"[2.5%, 100%]",0]' ] && ok "--run scopes the rate to that run" || bad "--run rate: $one"
# Captured first: `report | grep -q` under pipefail fails on the SIGPIPE grep
# sends when it stops reading early, which reads as the line being absent.
T1="$(report --run r-clean)"
printf '%s\n' "$T1" | grep -qx 'clean handover rate        : 1/1 = 100% \[2.5%, 100%\] (n=1)' \
  && ok "text: --run prints the scoped rate" || bad "text --run rate line"

# --- a large n near 100% keeps an interval that contains the rate ----------------
# The expected strings are exact Clopper-Pearson bounds computed independently
# (log-space binomial via lgamma, outside jq). At these n the old seed
# (1-p)^n underflowed and 199/200 printed [97.2%, 97.6%], excluding its own rate.
: > "$STORE"
for i in $(seq 1 200); do
  mark "r-$i" crusher start 0 >> "$STORE"; mark "r-$i" task handover 5 >> "$STORE"
done
mark r-200 fix start 6 >> "$STORE"
TL="$(report)"
printf '%s\n' "$TL" | grep -qx 'clean handover rate        : 199/200 = 99.5% \[97.2%, 100%\] (n=200)' \
  && ok "a rate near 100% at n=200 keeps its exact interval" || bad "n=200 line: $(printf '%s\n' "$TL" | grep 'clean handover rate')"
big_ci="$(bash -c '. "$1/lib/priest-lib.sh"; jq -rn "$PRIEST_CI_JQ cp_ci(990;1000)"' _ "$REPO")"
[ "$big_ci" = "[98.2%, 99.5%]" ] && ok "cp_ci(990;1000) is the exact interval" || bad "cp_ci(990;1000) = $big_ci"

# --- a rate that is not a whole percentage ---------------------------------------
{ mark r-1 crusher start 0; mark r-1 task handover 5
  mark r-2 crusher start 0; mark r-2 task handover 5; mark r-2 fix start 6
  mark r-3 crusher start 0; mark r-3 task handover 5; mark r-3 fix start 7; } > "$STORE"
T3="$(report)"
printf '%s\n' "$T3" | grep -qx 'clean handover rate        : 1/3 = 33.3% \[0.8%, 90.6%\] (n=3)' \
  && ok "text: a non-whole rate prints to one decimal" || bad "1/3 line: $(printf '%s\n' "$T3" | grep 'clean handover rate')"

# --- an empty denominator is n=0, never 0% ---------------------------------------
{ mark r-a crusher start 0; mark r-a crusher end 5; mark r-b lurker start 1; } > "$STORE"
Z="$(report --json | jq -c '.[0].clean_handover_rate | [.clean, .n, .rate, .interval, .no_handover]')"
[ "$Z" = '[0,0,null,"n=0 — no interval",2]' ] && ok "--json: no handover anywhere is n=0 with a null rate" || bad "n=0 json: $Z"
line="$(report | grep '^clean handover rate')"
[ "$line" = 'clean handover rate        : n=0 — no interval' ] && ok "text: n=0 — no interval" || bad "n=0 text: $line"
case "$line" in *%*) bad "the n=0 line prints a percentage: $line" ;; *) ok "the n=0 line carries no percentage" ;; esac

# --- an unreadable timestamp withholds the verdict --------------------------------
{ mark r-ok crusher start 0; mark r-ok task handover 5
  printf '{"schema":1,"at":"not-a-time","run_id":"r-bad","step":"fix","edge":"start","note":null}\n'
  mark r-bad task handover 5; } > "$STORE"
U="$(report --json | jq -c '[(.[] | select(.run_id == "r-bad") | [.clean, .clean_withheld]), (.[0].clean_handover_rate | [.clean, .n, .unreadable])]')"
[ "$U" = '[[null,"unreadable timestamp"],[1,1,1]]' ] && ok "an unreadable start withholds that run's verdict, named" || bad "unreadable: $U"
TU="$(report)"
printf '%s\n' "$TU" | grep -qx 'runs withheld, unreadable  : 1 (not in the rate)' \
  && ok "text: the withheld run is counted on its own line" || bad "text: unreadable line missing"

# --- --help still reaches the end of the header -----------------------------------
last="$(bash "$METRICS" --help | tail -1)"
case "$last" in *'the store could not be read'*) ok "--help prints the whole header" ;;
                *) bad "--help ends early: $last" ;; esac

printf '\n%s passed, %s failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
