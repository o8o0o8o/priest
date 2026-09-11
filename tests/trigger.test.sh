#!/usr/bin/env bash
# trigger.test.sh — the one thing priest runs without being typed.
#
# `tests/no-silent-invocation.test.sh` holds the BOUND — exactly one trigger, and
# it may not decide, transmit, or write a run's state. That is a static sweep over
# the source. This file holds the BEHAVIOUR, which a sweep cannot reach:
#
#   - it is silent when there is nothing to say, and when it is turned off
#   - it PASSES THROUGH what priest-pending prints when there IS something
#   - it exits 0 on every path, including the ones where its dependencies break
#
# WHY THE SECOND ONE NEEDED A TEST OF ITS OWN. It is the only reason the hook
# exists, and it is the one path that cannot be exercised by hand on a machine
# where nothing happens to be blocked — which is most machines, most of the time.
# Verifying the silent paths and calling the notifier done would have shipped a
# notifier nobody had ever seen notify.
#
# WHY STUBS RATHER THAN A FIXTURE CLONE. `priest-pending` resolves runs through
# the plugin enumerator, so a synthetic clone reports "nothing is blocked" no
# matter what state files it holds — the fixture would have tested the enumerator
# and reported a pass for this file. Stubbing the two commands the hook calls
# tests exactly the hook: its gate, its pass-through, and its failure behaviour.
#
# Usage: bash tests/trigger.test.sh

set -uo pipefail

export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
HOOK="$REPO/hooks/priest-notify.sh"
pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

[ -f "$HOOK" ] || { bad "no trigger at $HOOK"; printf '\n%d passed, %d failed\n' "$pass" "$fail"; exit 1; }
[ -x "$HOOK" ] || bad "the trigger is not executable — it would be registered and never run"

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
STUB="$TMP/stub"; mkdir -p "$STUB"

# stub_config <value>   — what `priest-config get trigger` answers
# stub_pending <body>   — what `priest-pending` prints; empty body prints nothing
stub_config() {
  printf '#!/usr/bin/env bash\n[ "$1" = get ] && [ "$2" = trigger ] && printf %%s "%s"\nexit 0\n' "$1" \
    > "$STUB/priest-config"; chmod +x "$STUB/priest-config"
}
stub_pending() {
  { printf '#!/usr/bin/env bash\n'
    printf 'printf %%s "$PENDING_BODY"\n'
    printf 'exit ${PENDING_RC:-0}\n'; } > "$STUB/priest-pending"
  chmod +x "$STUB/priest-pending"
}
runhook() { out="$(cd "$TMP" && PATH="$STUB:$PATH" PENDING_BODY="${1-}" PENDING_RC="${2-0}" bash "$HOOK" 2>&1)"; rc=$?; return 0; }

stub_pending

# --- 1. the gate -----------------------------------------------------------
stub_config off
runhook "BLOCKED: fix/a is waiting on you"
[ -z "$out" ] && ok "trigger=off says nothing even when a run IS blocked" \
              || bad "trigger=off still printed: $out"
[ "$rc" -eq 0 ] && ok "…and exits 0" || bad "trigger=off exited $rc"

stub_config ""    # unset resolves to the built-in, and the hook must not assume on
runhook "BLOCKED: fix/a is waiting on you"
[ -z "$out" ] && ok "an unresolvable trigger setting fails CLOSED (silent)" \
              || bad "an unresolvable setting printed anyway: $out"

# --- 2. the whole reason it exists ----------------------------------------
#
# The pass-through. Asserted on the CONTENT rather than on "it printed
# something", because a hook that printed a header and swallowed the body would
# satisfy the weaker check while telling the user nothing.
stub_config on
runhook "BLOCKED: fix/a is waiting on you at the merge gate"
case "$out" in
  *"BLOCKED: fix/a is waiting on you at the merge gate"*)
    ok "trigger=on passes the blocked-run notice through verbatim" ;;
  *) bad "the notice did not reach the user: '$out'" ;;
esac
[ "$rc" -eq 0 ] && ok "…and still exits 0" || bad "a speaking trigger exited $rc"

runhook ""
[ -z "$out" ] && ok "trigger=on is silent when nothing is blocked" \
              || bad "trigger=on printed on an empty reading: $out"

# --- 3. failure is silence, never a broken session ------------------------
#
# A SessionStart hook runs in every session, including every session that has
# nothing to do with priest. Each of these would otherwise put an error in front
# of somebody who never asked for priest at all.
runhook "" 1
[ "$rc" -eq 0 ] && ok "a failing priest-pending still exits 0" || bad "a failing dependency exited $rc"

runhook "partial output before dying" 2
[ "$rc" -eq 0 ] && ok "a dependency that dies mid-output still exits 0" || bad "exited $rc"

rm -f "$STUB/priest-pending"
stub_config on
runhook
[ "$rc" -eq 0 ] && [ -z "$out" ] && ok "priest-pending missing entirely: silent, exit 0" \
                                 || bad "missing priest-pending gave rc=$rc out='$out'"

rm -f "$STUB/priest-config"
# A REAL PATH MINUS PRIEST, not an empty one. `PATH="$STUB"` hides `bash` along
# with everything else, so the hook never starts and the test passes itself a
# 127 it mistook for the hook failing safely. What is being simulated is a
# machine where priest is not installed — not a machine with no shell.
out="$(cd "$TMP" && PATH="$STUB:/usr/bin:/bin" bash "$HOOK" 2>&1)"; rc=$?
[ "$rc" -eq 0 ] && [ -z "$out" ] && ok "priest not installed at all: silent, exit 0" \
                                 || bad "no priest gave rc=$rc out='$out'"

# --- 4. it writes nothing, and that is checked rather than read -----------
#
# The static sweep in no-silent-invocation.test.sh reads the source for a
# redirect. This watches the filesystem instead, which is the claim a reader
# actually cares about.
mkdir -p "$TMP/watch"; stub_config on; stub_pending
before="$(find "$TMP/watch" -type f | wc -l | tr -d ' ')"
runhook "BLOCKED: something"
after="$(find "$TMP/watch" -type f | wc -l | tr -d ' ')"
[ "$before" = "$after" ] && ok "the trigger created no file while notifying" \
                         || bad "the trigger wrote something"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
