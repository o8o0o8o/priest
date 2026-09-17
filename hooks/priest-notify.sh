#!/usr/bin/env bash
# priest-notify.sh — the first of the triggers priest installs, and the whole of
# what any of them may do. The set is install.sh's TRIGGERS table and the count is
# not written here: hooks/priest-gc-nudge.sh cites this header for the argument in
# full, so a number stated here would be the one a reader trusts and the one that
# goes stale.
#
# WHAT CHANGED, AND WHAT DID NOT. priest used to ship no hook at all, and the
# invariant said so: "priest must never run except when a human runs it." That
# limit (GOALS L8) has been lifted deliberately — priest is the main program now,
# and a main program that only speaks when spoken to cannot tell you a run went
# to sleep waiting on you. GOALS §6 open question 6 named that gap for weeks: an
# escalation raised after you walked away reaches nobody until you next type
# `/priest`.
#
# What did NOT change is the reason the limit existed. The argument was never
# "hooks are bad"; it was that a thing nobody chose at the moment it acted is
# indistinguishable from a dependency. So the trigger is bounded rather than
# absent, and the bound is the new contract — held by
# `tests/no-silent-invocation.test.sh`, which was rewritten around it rather than
# deleted:
#
#   1. A TRIGGER MAY NOT DECIDE. It writes no `decisions.jsonl` row and calls
#      nothing that does. A gate answered by a hook has no human in the loop at
#      all, and its row would be unlabellable — R28 needs a blind view taken at
#      the moment a person was asked, and nobody was asked.
#   2. A TRIGGER MAY NOT TRANSMIT. It never calls `priest-send`. Egress stays a
#      command a human runs, which is the whole of the telemetry consent story.
#   3. A TRIGGER MAY NOT WRITE A RUN'S STATE. L3 does not move. This hook opens
#      no run, resumes nothing, and holds no write handle to anything under a
#      run root.
#
# So its only output is a notification. It surfaces; it does not act. That is a
# strictly smaller power than the one `/priest` already has when you type it.
#
# FAILING IS NOT ALLOWED TO COST ANYTHING. A SessionStart hook that errors, hangs
# or prints noise makes every session worse, including the sessions that have
# nothing to do with priest. So: exit 0 on every path, print nothing unless a run
# is actually blocked on this clone, and give up rather than wait.

set -uo pipefail

# EVERY EXIT IS 0, AND IT IS THE FINAL `exit 0` THAT GUARANTEES IT, not a trap.
# `set -e` is deliberately absent, so a failing command here does not end the
# script — it falls through to the bottom. An `ERR` trap was written on this line
# first and removed: without `set -e` (or `set -E` into functions) it is very
# nearly inert, so it would have been a comment claiming a guarantee that the
# shell was not providing. The guarantee is structural instead: no `exit`
# anywhere but the deliberate early returns below, all of which are 0.
#
# A trigger's failure mode must be silence, never a broken session — including
# the sessions that have nothing to do with priest.

# `off` silences it without uninstalling, which is the setting a person reaches
# for when the notice is right but the moment is wrong. Resolved through the one
# chain like every other key; a missing priest install resolves nothing and the
# hook simply stops.
command -v priest-config >/dev/null 2>&1 || exit 0
[ "$(priest-config get trigger 2>/dev/null || echo off)" = "on" ] || exit 0

command -v priest-pending >/dev/null 2>&1 || exit 0

# `--quiet` prints ONLY when something is blocked, which is what makes this
# tolerable at every session start. The default output would put a header on
# every session in every repo, and a notice you see when there is nothing to see
# is the one you stop reading.
#
# READ-ONLY BY CONSTRUCTION, not by intention: priest-pending writes nothing at
# all, "not even the decision log" — checking whether anything is blocked must
# not add rows to the corpus, or the corpus would count how often you looked.
#
# A TIMEOUT, because the enumerator shells out to the plugin and walks worktrees.
# On a large clone that is seconds, and seconds at session start is a tax on
# every session. `timeout` is not present everywhere, so its absence degrades to
# running uncapped rather than to not running — a slow notice beats none, and the
# cap is the belt rather than the braces.
if command -v timeout >/dev/null 2>&1; then
  timeout 5 priest-pending --repo "$PWD" --quiet 2>/dev/null || true
else
  priest-pending --repo "$PWD" --quiet 2>/dev/null || true
fi

exit 0
