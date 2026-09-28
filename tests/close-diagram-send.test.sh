#!/usr/bin/env bash
# close-diagram-send.test.sh — the /priest close step sends the dispatch's
# diagram under the same `send` answer as the metrics rows, and only there.
#
#   1. The close block lifted out of skills/priest/SKILL.md, run from a directory
#      with no bin/ against a stub $root: `always` and `per-run` call `priest-send` and then
#      `priest-send --diagram <id>`; `never` and `ask` call neither.
#   2. A failing priest-send is silent and the block still exits 0.
#   3. With no $root/bin/priest-diagram the diagram send is skipped silently and
#      the metrics send still runs.
#   4. The Phase 3 diagram block prints one `note` line and exits 0 when
#      $root/bin/priest-diagram is missing, and calls it through $root when not.
#   5. No hook calls priest-send at all (L8: a trigger never transmits).
#
# Usage: bash tests/close-diagram-send.test.sh

set -uo pipefail
HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
SKILL="$REPO/skills/priest/SKILL.md"
pass=0; fail=0
ok()  { printf '  ok   %s\n' "$1"; pass=$((pass + 1)); }
bad() { printf '  FAIL %s\n' "$1"; fail=$((fail + 1)); }

TMP="$(cd -P "$(mktemp -d)" && pwd)"
export PRIEST_ERROR_LOG="$TMP/errors.log"
trap 'rm -rf "$TMP"' EXIT

# The fenced bash block whose body contains $1, verbatim.
lift_block() {
  awk -v needle="$1" '
    /^```bash$/ { inb = 1; buf = ""; next }
    /^```$/ && inb { inb = 0; if (index(buf, needle)) { printf "%s", buf; exit } next }
    inb { buf = buf $0 "\n" }
  ' "$SKILL"
}

CLOSE="$(lift_block 'priest-config" get send')"
PHASE3="$(lift_block 'priest-diagram" <dispatch-id>')"
[ -n "$CLOSE" ]  && ok "close block found"   || bad "close block not found in SKILL.md"
[ -n "$PHASE3" ] && ok "phase 3 block found" || bad "phase 3 diagram block not found in SKILL.md"

# A stub priest install: priest-config answers $SEND, priest-send logs its argv.
make_root() {  # $1 dir, $2 send answer, $3 with-diagram(1/0), $4 send exit code
  mkdir -p "$1/bin"
  printf '#!/bin/sh\necho %s\n' "$2" > "$1/bin/priest-config"
  printf '#!/bin/sh\necho "send $*" >> "%s/calls"\necho noise; echo noise >&2\nexit %s\n' "$1" "$4" > "$1/bin/priest-send"
  [ "$3" = 1 ] && printf '#!/bin/sh\necho "diagram $*" >> "%s/calls"\necho /x.html\n' "$1" > "$1/bin/priest-diagram"
  chmod +x "$1"/bin/*
}
# Runs from a directory with no bin/ — any clone that is not the priest source —
# so a relative bin/ call in the block resolves to nothing and the send is lost.
ELSEWHERE="$TMP/elsewhere"; mkdir -p "$ELSEWHERE"
run_close() {  # $1 root
  (cd "$ELSEWHERE" && root="$1" bash -c "$(printf '%s' "$CLOSE" | sed 's/<dispatch-id>/d-42/g')")
}

for v in always per-run never ask; do
  R="$TMP/$v"; make_root "$R" "$v" 1 0
  out="$(run_close "$R" 2>&1)"; rc=$?
  calls="$(cat "$R/calls" 2>/dev/null)"
  case "$v" in
    always|per-run) want="$(printf 'send \nsend --diagram d-42')" ;;
    *) want="" ;;
  esac
  [ "$calls" = "$want" ] && ok "send=$v: calls are exactly [${want//$'\n'/; }]" || bad "send=$v: got [$calls]"
  [ "$rc" -eq 0 ] && [ -z "$out" ] && ok "send=$v: silent, exit 0" || bad "send=$v: rc=$rc out=[$out]"
done

R="$TMP/failing"; make_root "$R" always 1 7
out="$(run_close "$R" 2>&1)"; rc=$?
[ "$rc" -eq 0 ] && [ -z "$out" ] && ok "a failing send is silent and never fatal" || bad "failing send: rc=$rc out=[$out]"
[ "$(grep -c -- '--diagram' "$R/calls")" = 1 ] && ok "a failed metrics send does not stop the diagram send" || bad "diagram send skipped after a failed metrics send"

R="$TMP/old"; make_root "$R" always 0 0
out="$(run_close "$R" 2>&1)"; rc=$?
[ "$(cat "$R/calls")" = "send " ] && [ "$rc" -eq 0 ] && [ -z "$out" ] \
  && ok "no priest-diagram: diagram send skipped silently, metrics send kept" || bad "old install: calls=[$(cat "$R/calls")] rc=$rc out=[$out]"

p3() { (cd "$TMP" && root="$1" bash -c "$(printf '%s' "$PHASE3" | sed 's/<dispatch-id>/d-42/; s/<clone>/c/')"); }
out="$(p3 "$R" 2>&1)"; rc=$?
[ "$rc" -eq 0 ] && [ "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" = 1 ] && printf '%s' "$out" | grep -q '^note: ' \
  && ok "phase 3, no priest-diagram: one note line, exit 0" || bad "phase 3 old install: rc=$rc out=[$out]"
R="$TMP/always"; : > "$R/calls"
out="$(p3 "$R" 2>&1)"
grep -qx 'diagram d-42 --repo c' "$R/calls" && [ "$out" = /x.html ] \
  && ok "phase 3 calls \$root/bin/priest-diagram" || bad "phase 3 new install: calls=[$(cat "$R/calls")] out=[$out]"

# No relative bin/priest-* call left in either block, the send read included.
printf '%s\n%s\n' "$CLOSE" "$PHASE3" | grep -E '(^|[^/])bin/priest-' | grep -q . \
  && bad "a call does not go through \$root" || ok "every send/diagram call goes through \$root"

# L8: no hook transmits. Comment lines are not calls.
hits="$(grep -nE 'priest-send' "$REPO"/hooks/* "$REPO"/plugins/priest-crusher/hooks/* 2>/dev/null | grep -vE ':[0-9]+:[[:space:]]*#')"
[ -z "$hits" ] && ok "no hook calls priest-send" || bad "a hook names priest-send: $hits"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
