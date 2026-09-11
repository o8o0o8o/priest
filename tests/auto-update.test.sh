#!/usr/bin/env bash
# auto-update.test.sh — `priest-update --auto` acts, asks, or does nothing, and
# never disturbs the run that called it.
#
# WHY THIS SUITE EXISTS. `auto_update` defaults to `background`, which makes it the
# only setting in the registry whose default is to ACT. Everything that keeps that
# defensible is a behaviour rather than a sentence:
#
#   - it never fires on its own (tests/no-silent-invocation.test.sh holds that half)
#   - it exits 0 on every condition but one, so a run is never gated by it
#   - the one exception, exit 3, is `ask` handing the decision back — not a failure
#   - it refuses a dirty tree, refuses a dev checkout, and is silent when idle
#   - an unreadable or unrecognised setting means DO NOTHING, never "use the default"
#
# The last one is the fail-closed direction and the easiest to lose: a resolver that
# fell back to the built-in `background` on a broken config would have an install
# too damaged to read its own settings rewriting itself unattended.
#
# THE FIXTURE IS A REAL GIT CLONE, not a mock. The command's whole job is a tag
# fast-forward with a dirty-tree guard, and both of those are git behaviours — a
# stubbed git would test the stub. Two tags, v0.1.0 and v0.2.0, differing in VERSION.
#
# The re-link step is stubbed, though, and deliberately: the real install.sh puts
# symlinks in ~/.local/bin and runs two suites. A test that invoked it would mutate
# the developer's PATH, so the fixture ships an install.sh that only records that it
# was called — which is the branch under test.
#
# Usage: bash tests/auto-update.test.sh

set -uo pipefail

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"

TMP="$(mktemp -d)"; TMP="$(cd -P "$TMP" && pwd)"; trap 'rm -rf "$TMP"' EXIT

pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

export PRIEST_CONFIG="$TMP/config.json"; printf '{}\n' > "$PRIEST_CONFIG"
# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG
# The throttle cache is SHARED with priest-check-version and lives under
# $CLAUDE_CONFIG_DIR by default. Pinned to the scratch dir here, because a suite
# that used the real one would both read the developer's throttle state — making
# every case below skip — and write to it.
export PRIEST_VERSION_CACHE="$TMP/version-check"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

# --- fixture --------------------------------------------------------------
# `cd -P` throughout: on macOS /tmp is a symlink to /private/tmp, and the command
# resolves its own root with `cd -P`. A fixture that set PRIEST_SRC_DIR to the
# unresolved path would look like a DEV CHECKOUT to every assertion below — which
# is a silent exit 0, so the suite would pass without testing anything.
build_upstream() {
  local work="$TMP/work"
  mkdir -p "$work"
  cp -R "$REPO/bin" "$REPO/lib" "$work/"
  printf '0.1.0\n' > "$work/VERSION"
  # The re-link stub, committed at BOTH tags. Written in rather than added later
  # because a file added to a clone dirties it, and a dirty clone takes the
  # skip-and-say branch — which would have every relink assertion below testing
  # the dirty-clone path while reading as if it tested the re-link.
  cat > "$work/install.sh" <<'STUB'
#!/bin/sh
[ -n "${PRIEST_TEST_RELINK_FLAG:-}" ] && printf relinked > "$PRIEST_TEST_RELINK_FLAG"
exit "${PRIEST_TEST_RELINK_RC:-0}"
STUB
  chmod +x "$work/install.sh"
  git -C "$work" init -q
  git -C "$work" add -A >/dev/null
  git -C "$work" commit -qm v0.1.0
  git -C "$work" tag -a v0.1.0 -m v0.1.0
  printf '0.2.0\n' > "$work/VERSION"
  git -C "$work" commit -qam v0.2.0
  git -C "$work" tag -a v0.2.0 -m v0.2.0
  git init -q --bare "$TMP/upstream.git"
  git -C "$work" remote add origin "$TMP/upstream.git"
  git -C "$work" push -q --tags origin HEAD >/dev/null 2>&1
}

# A managed clone parked at v0.1.0, one release behind. Fresh for every case, so a
# case that DOES apply the update cannot leak into the next one's premise.
fresh_clone() {
  local dst="$TMP/managed"
  rm -rf "$dst"
  git clone -q "$TMP/upstream.git" "$dst" >/dev/null 2>&1
  git -C "$dst" -c advice.detachedHead=false checkout -q refs/tags/v0.1.0
  printf '%s' "$(cd -P "$dst" && pwd)"
}

# Run --auto against the clone, with the clone declared as the managed one.
run_auto() { # [extra args...]
  ( export PRIEST_SRC_DIR="$CLONE" PRIEST_SKIP_THROTTLE=1
    "$CLONE/bin/priest-update" --auto "$@" 2>&1 )
}

build_upstream

# --- self-check: the fixture is what the assertions assume ----------------
CLONE="$(fresh_clone)"
V="$(tr -d ' \t\n\r' < "$CLONE/VERSION")"
[ "$V" = "0.1.0" ] && ok "self-check: the fixture clone is at 0.1.0, one release behind" \
                   || bad "self-check: fixture clone is at '$V', not 0.1.0 — every case below is vacuous"
[ -z "$(git -C "$CLONE" status --porcelain)" ] && ok "self-check: the fixture clone is clean" \
                                               || bad "self-check: fixture clone is already dirty"
[ -x "$CLONE/bin/priest-update" ] && ok "self-check: the command is executable in the fixture" \
                                  || bad "self-check: bin/priest-update is not executable in the fixture"
[ "$fail" -eq 0 ] || { printf '\n%d passed, %d failed\n' "$pass" "$fail"; exit 1; }

# --- never ----------------------------------------------------------------
CLONE="$(fresh_clone)"
OUT="$(PRIEST_AUTO_UPDATE=never run_auto)"; RC=$?
[ "$RC" -eq 0 ] && ok "never: exits 0" || bad "never: exited $RC"
[ -z "$OUT" ] && ok "never: prints nothing" || bad "never: printed '$OUT'"
[ "$(tr -d ' \t\n\r' < "$CLONE/VERSION")" = "0.1.0" ] \
  && ok "never: the clone is untouched" || bad "never: the clone MOVED"

# --- ask ------------------------------------------------------------------
CLONE="$(fresh_clone)"
OUT="$(PRIEST_AUTO_UPDATE=ask run_auto)"; RC=$?
[ "$RC" -eq 3 ] && ok "ask: exits 3, the hand-it-back code" || bad "ask: exited $RC, expected 3"
case "$OUT" in *0.1.0*0.2.0*) ok "ask: names both versions, so the prompt can quote them" ;;
               *) bad "ask: output does not carry both versions: '$OUT'" ;; esac
case "$OUT" in *auto_update=ask*) ok "ask: says which setting produced this" ;;
               *) bad "ask: does not name the setting" ;; esac
[ "$(tr -d ' \t\n\r' < "$CLONE/VERSION")" = "0.1.0" ] \
  && ok "ask: applies NOTHING before the human answers" || bad "ask: applied the update anyway"

# --- background -----------------------------------------------------------
CLONE="$(fresh_clone)"
OUT="$(PRIEST_AUTO_UPDATE=background run_auto)"; RC=$?
[ "$RC" -eq 0 ] && ok "background: exits 0" || bad "background: exited $RC"
[ "$(tr -d ' \t\n\r' < "$CLONE/VERSION")" = "0.2.0" ] \
  && ok "background: the clone is now at the newest release" \
  || bad "background: the clone did NOT move ($(tr -d ' \t\n\r' < "$CLONE/VERSION"))"
case "$OUT" in *"0.1.0"*"0.2.0"*) ok "background: says what it did, in one line, unprompted" ;;
               *) bad "background: silent about a change it made: '$OUT'" ;; esac
[ "$(printf '%s' "$OUT" | wc -l | tr -d ' ')" -le 1 ] \
  && ok "background: one line, not a report" || bad "background: printed more than one line"
case "$OUT" in *'?'*) bad "background: the output contains a question mark — it must not ask" ;;
               *) ok "background: asks nothing" ;; esac

# --- background is the built-in, with nothing configured ------------------
CLONE="$(fresh_clone)"
OUT="$( unset PRIEST_AUTO_UPDATE; run_auto )"; RC=$?
[ "$RC" -eq 0 ] && [ "$(tr -d ' \t\n\r' < "$CLONE/VERSION")" = "0.2.0" ] \
  && ok "unconfigured: the built-in default applies the update" \
  || bad "unconfigured: default did not apply (rc=$RC, out='$OUT')"

# --- an unrecognised value is NOT a licence to act ------------------------
CLONE="$(fresh_clone)"
OUT="$(PRIEST_AUTO_UPDATE=yes run_auto)"; RC=$?
[ "$RC" -eq 0 ] && ok "bad value: exits 0" || bad "bad value: exited $RC"
[ "$(tr -d ' \t\n\r' < "$CLONE/VERSION")" = "0.1.0" ] \
  && ok "bad value: fails CLOSED — nothing applied" || bad "bad value: applied the update anyway"
case "$OUT" in *unrecognised*) ok "bad value: says so, rather than no-opping in silence" ;;
               *) bad "bad value: a typo produces no diagnostic: '$OUT'" ;; esac

# --- a dev checkout is not ours to update ---------------------------------
CLONE="$(fresh_clone)"
OUT="$( PRIEST_AUTO_UPDATE=background PRIEST_SRC_DIR="$TMP/somewhere-else" \
        "$CLONE/bin/priest-update" --auto 2>&1 )"; RC=$?
[ "$RC" -eq 0 ] && ok "dev checkout: exits 0" || bad "dev checkout: exited $RC"
[ -z "$OUT" ] && ok "dev checkout: silent — the one user guaranteed not to want a notice" \
              || bad "dev checkout: printed '$OUT'"
[ "$(tr -d ' \t\n\r' < "$CLONE/VERSION")" = "0.1.0" ] \
  && ok "dev checkout: nothing applied" || bad "dev checkout: a working tree was MOVED"

# --- a dirty managed clone is a standing state, so it gets a line ---------
CLONE="$(fresh_clone)"
printf 'local edit\n' >> "$CLONE/VERSION"
OUT="$(PRIEST_AUTO_UPDATE=background run_auto)"; RC=$?
[ "$RC" -eq 0 ] && ok "dirty clone: still exits 0 — a run is never gated by this" \
                || bad "dirty clone: exited $RC"
case "$OUT" in *"local modifications"*) ok "dirty clone: says why it skipped" ;;
               *) bad "dirty clone: skipped silently, so it would fail forever unnoticed: '$OUT'" ;; esac
grep -q 'local edit' "$CLONE/VERSION" \
  && ok "dirty clone: the local edit survives" || bad "dirty clone: clobbered a local edit"

# …but ONLY when there is something it is actually blocking. Checked before the
# throttle, this guard fired on every run whether or not a release existed — two
# lines at every Phase 0, forever, announcing that an update had been "skipped"
# when there was none. Noise that is also false.
CLONE="$(fresh_clone)"
printf 'local edit\n' >> "$CLONE/VERSION"
printf '%s\n0.1.0\n' "$(date +%s)" > "$PRIEST_VERSION_CACHE"
OUT="$( PRIEST_SRC_DIR="$CLONE" PRIEST_AUTO_UPDATE=background \
        "$CLONE/bin/priest-update" --auto 2>&1 )"; RC=$?
[ "$RC" -eq 0 ] && [ -z "$OUT" ] \
  && ok "dirty clone: silent when no release exists — nothing is being blocked" \
  || bad "dirty clone: complained with nothing to apply (rc=$RC out='$OUT')"

# --- an unreachable remote is silent --------------------------------------
CLONE="$(fresh_clone)"
git -C "$CLONE" remote set-url origin "$TMP/no-such-upstream.git"
OUT="$(PRIEST_AUTO_UPDATE=background run_auto)"; RC=$?
[ "$RC" -eq 0 ] && ok "offline: exits 0" || bad "offline: exited $RC"
[ -z "$OUT" ] && ok "offline: silent — being offline is not news" || bad "offline: printed '$OUT'"

# --- already newest -------------------------------------------------------
CLONE="$(fresh_clone)"
git -C "$CLONE" -c advice.detachedHead=false checkout -q refs/tags/v0.2.0
OUT="$(PRIEST_AUTO_UPDATE=background run_auto)"; RC=$?
[ "$RC" -eq 0 ] && [ -z "$OUT" ] \
  && ok "up to date: exits 0 and says nothing" || bad "up to date: rc=$RC out='$OUT'"

# --- the re-link branch ---------------------------------------------------
# Stubbed, not the real installer — see the header. Present and succeeding: the
# update is announced normally. Present and failing: a new command may have no
# symlink, which is a feature that silently does not exist, so it must be loud.
CLONE="$(fresh_clone)"
rm -f "$TMP/relink.flag"
OUT="$(PRIEST_AUTO_UPDATE=background PRIEST_TEST_RELINK_FLAG="$TMP/relink.flag" run_auto)"; RC=$?
[ -f "$TMP/relink.flag" ] && ok "relink: install.sh is re-run, so a new command gets its symlink" \
                          || bad "relink: install.sh was never called"
[ "$RC" -eq 0 ] && ok "relink ok: exits 0" || bad "relink ok: exited $RC"

CLONE="$(fresh_clone)"
OUT="$(PRIEST_AUTO_UPDATE=background PRIEST_TEST_RELINK_RC=1 run_auto)"; RC=$?
[ "$RC" -eq 0 ] && ok "relink failure: STILL exits 0 — it must not gate a run" \
                || bad "relink failure: exited $RC"
case "$OUT" in *FAILED*) ok "relink failure: is loud about a half-finished install" ;;
               *) bad "relink failure: reported nothing: '$OUT'" ;; esac

# --- config-file and per-repo resolution ----------------------------------
# The env var is level 1 and the file is level 3, so this also proves --auto goes
# through the shared resolver rather than reading an inline default of its own.
CLONE="$(fresh_clone)"
printf '{"auto_update":"never"}\n' > "$PRIEST_CONFIG"
OUT="$( unset PRIEST_AUTO_UPDATE; run_auto )"; RC=$?
[ "$RC" -eq 0 ] && [ "$(tr -d ' \t\n\r' < "$CLONE/VERSION")" = "0.1.0" ] \
  && ok "config file: a global 'never' is honoured" || bad "config file: 'never' was ignored"

CLONE="$(fresh_clone)"
OUT="$(PRIEST_AUTO_UPDATE=background run_auto)"; RC=$?
[ "$(tr -d ' \t\n\r' < "$CLONE/VERSION")" = "0.2.0" ] \
  && ok "config file: the env var still outranks it" || bad "config file: env var did not win"

CLONE="$(fresh_clone)"
printf '{}\n' > "$PRIEST_CONFIG"
mkdir -p "$TMP/aclone"; printf '{"auto_update":"never"}\n' > "$TMP/aclone/.priest.json"
OUT="$( unset PRIEST_AUTO_UPDATE; run_auto --repo "$TMP/aclone" )"; RC=$?
[ "$RC" -eq 0 ] && [ "$(tr -d ' \t\n\r' < "$CLONE/VERSION")" = "0.1.0" ] \
  && ok "--repo: a clone's own .priest.json can switch it off" \
  || bad "--repo: the per-repo value was not read"

# --- the throttle -----------------------------------------------------------
# `background` is the DEFAULT, so without a throttle this command would put a
# network fetch in front of every single run, including every run made offline.
# It reads the cache priest-check-version writes rather than keeping a second one,
# so the two can never disagree about what the newest release is.
#
# "Did not touch the network" is asserted the only way it can be from outside:
# the remote genuinely HAS v0.2.0 and is genuinely reachable, so a clone still at
# 0.1.0 afterwards can only mean the fetch never happened.
CLONE="$(fresh_clone)"
printf '%s\n0.1.0\n' "$(date +%s)" > "$PRIEST_VERSION_CACHE"
OUT="$( PRIEST_SRC_DIR="$CLONE" PRIEST_AUTO_UPDATE=background \
        "$CLONE/bin/priest-update" --auto 2>&1 )"; RC=$?
[ "$RC" -eq 0 ] && ok "throttle: exits 0" || bad "throttle: exited $RC"
[ -z "$OUT" ] && ok "throttle: silent" || bad "throttle: printed '$OUT'"
[ "$(tr -d ' \t\n\r' < "$CLONE/VERSION")" = "0.1.0" ] \
  && ok "throttle: a fresh cache naming nothing newer short-circuits before the network" \
  || bad "throttle: fetched and updated despite a fresh cache saying there was nothing to get"

CLONE="$(fresh_clone)"
printf '%s\n0.2.0\n' "$(date +%s)" > "$PRIEST_VERSION_CACHE"
OUT="$( PRIEST_SRC_DIR="$CLONE" PRIEST_AUTO_UPDATE=background \
        "$CLONE/bin/priest-update" --auto 2>&1 )"
[ "$(tr -d ' \t\n\r' < "$CLONE/VERSION")" = "0.2.0" ] \
  && ok "throttle: a fresh cache naming a NEWER release does not suppress the update" \
  || bad "throttle: suppressed an update the cache said was there"

CLONE="$(fresh_clone)"
printf '1\n0.1.0\n' > "$PRIEST_VERSION_CACHE"   # stamp of 1 = 1970, unambiguously stale
OUT="$( PRIEST_SRC_DIR="$CLONE" PRIEST_AUTO_UPDATE=background \
        "$CLONE/bin/priest-update" --auto 2>&1 )"
[ "$(tr -d ' \t\n\r' < "$CLONE/VERSION")" = "0.2.0" ] \
  && ok "throttle: a stale cache falls through to a real fetch" \
  || bad "throttle: a stale cache suppressed the update forever"
[ "$(sed -n '2p' "$PRIEST_VERSION_CACHE")" = "0.2.0" ] \
  && ok "throttle: …and the shared cache is refreshed with what the fetch learned" \
  || bad "throttle: left the shared cache stale behind it: $(cat "$PRIEST_VERSION_CACHE")"
STAMP="$(sed -n '1p' "$PRIEST_VERSION_CACHE")"
[ "$STAMP" -gt 1 ] 2>/dev/null \
  && ok "throttle: …with a current stamp, so check-version sees it too" \
  || bad "throttle: the refreshed stamp is '$STAMP'"

CLONE="$(fresh_clone)"
rm -f "$PRIEST_VERSION_CACHE"
OUT="$( PRIEST_SRC_DIR="$CLONE" PRIEST_AUTO_UPDATE=background \
        "$CLONE/bin/priest-update" --auto 2>&1 )"
[ "$(tr -d ' \t\n\r' < "$CLONE/VERSION")" = "0.2.0" ] \
  && ok "throttle: no cache at all still works — --auto is usable standalone" \
  || bad "throttle: an absent cache disabled the command"

# --- the throttle cache is the one check-version uses -----------------------
# `version_cache` is resolved WITHOUT the --repo scope, because check-version
# resolves it without one. A repo-scoped value would hand the two commands
# different files and quietly falsify the shared-cache claim in docs/SETTINGS.md —
# in exactly the setup that went to the trouble of configuring it.
CLONE="$(fresh_clone)"
mkdir -p "$TMP/scoped"
printf '{"version_cache":"%s/decoy-cache"}\n' "$TMP" > "$TMP/scoped/.priest.json"
printf '%s\n0.1.0\n' "$(date +%s)" > "$PRIEST_VERSION_CACHE"
OUT="$( PRIEST_SRC_DIR="$CLONE" PRIEST_AUTO_UPDATE=background \
        env -u PRIEST_SKIP_THROTTLE "$CLONE/bin/priest-update" --auto --repo "$TMP/scoped" 2>&1 )"
[ "$(tr -d ' \t\n\r' < "$CLONE/VERSION")" = "0.1.0" ] \
  && ok "cache: a repo-scoped version_cache does not split it off from check-version" \
  || bad "cache: --repo redirected the throttle to a private file, so the shared cache was ignored"
[ ! -f "$TMP/decoy-cache" ] \
  && ok "cache: …and nothing was written to the repo-scoped path" \
  || bad "cache: wrote to the repo-scoped decoy path"
rm -f "$TMP/decoy-cache"

# --- the network is touched only when we are about to APPLY -----------------
# The earlier version fetched whenever the cache said a release existed. `ask` and
# a dirty clone never apply, so both went to the network on every single run — and
# when that fetch failed they silently dropped an update they ALREADY KNEW ABOUT.
# A user on `ask` got no prompt at all while offline.
#
# Asserted by warming the cache and then breaking the remote: anything that still
# needs the network now fails, so a correct answer proves none was needed.
CLONE="$(fresh_clone)"
printf '%s\n0.2.0\n' "$(date +%s)" > "$PRIEST_VERSION_CACHE"
git -C "$CLONE" remote set-url origin "$TMP/no-such-upstream.git"
OUT="$( PRIEST_SRC_DIR="$CLONE" PRIEST_AUTO_UPDATE=ask \
        "$CLONE/bin/priest-update" --auto 2>&1 )"; RC=$?
[ "$RC" -eq 3 ] && ok "ask: still exits 3 offline — it answers from the cache" \
                || bad "ask: offline dropped a known update (rc=$RC out='$OUT')"
case "$OUT" in *0.1.0*0.2.0*) ok "ask: …and still names both versions" ;;
               *) bad "ask: offline output lost the versions: '$OUT'" ;; esac

CLONE="$(fresh_clone)"
printf 'local edit\n' >> "$CLONE/VERSION"
printf '%s\n0.2.0\n' "$(date +%s)" > "$PRIEST_VERSION_CACHE"
git -C "$CLONE" remote set-url origin "$TMP/no-such-upstream.git"
OUT="$( PRIEST_SRC_DIR="$CLONE" PRIEST_AUTO_UPDATE=background \
        "$CLONE/bin/priest-update" --auto 2>&1 )"; RC=$?
[ "$RC" -eq 0 ] && ok "dirty: exits 0 offline" || bad "dirty: exited $RC offline"
case "$OUT" in *"local modifications"*) ok "dirty: reports from the cache without a fetch it cannot make" ;;
               *) bad "dirty: went to the network and lost the message: '$OUT'" ;; esac

# The other direction: `background` on a clean clone DOES need the tag objects, so
# it must still fetch — and a cache claiming a release the remote does not have
# must not be acted on. Warm cache naming 0.9.9, remote only has 0.2.0.
CLONE="$(fresh_clone)"
printf '%s\n0.9.9\n' "$(date +%s)" > "$PRIEST_VERSION_CACHE"
OUT="$( PRIEST_SRC_DIR="$CLONE" PRIEST_AUTO_UPDATE=background \
        "$CLONE/bin/priest-update" --auto 2>&1 )"
[ "$(tr -d ' \t\n\r' < "$CLONE/VERSION")" = "0.2.0" ] \
  && ok "background: re-reads the tags after fetching, rather than trusting a ≤24h-old cache" \
  || bad "background: acted on the cache's claim of 0.9.9 (now at $(tr -d ' \t\n\r' < "$CLONE/VERSION"))"
[ "$(sed -n '2p' "$PRIEST_VERSION_CACHE")" = "0.2.0" ] \
  && ok "background: …and corrects the cache to what the remote actually has" \
  || bad "background: left the cache claiming $(sed -n '2p' "$PRIEST_VERSION_CACHE")"

# --- the capture must not block ---------------------------------------------
# The watchdog that bounds the fetch runs as a background subshell, and killing it
# orphans its `sleep`. An orphan that still holds the caller's stdout keeps a
# `$( )` capture open for the FULL timeout after a fetch that already returned —
# which is exactly how /priest Phase 0 invokes this. Found by this suite taking
# 120s to report 45 passes.
CLONE="$(fresh_clone)"
T0="$(date +%s)"
OUT="$( PRIEST_SRC_DIR="$CLONE" PRIEST_SKIP_THROTTLE=1 PRIEST_AUTO_UPDATE=background \
        "$CLONE/bin/priest-update" --auto 2>&1 )"
T1="$(date +%s)"
[ "$((T1 - T0))" -lt 10 ] \
  && ok "capture: returns promptly ($((T1 - T0))s) — no orphaned watchdog holds the pipe" \
  || bad "capture: took $((T1 - T0))s, so something is still holding the caller's stdout"

# --- usage errors ARE errors ----------------------------------------------
# These are caller bugs, not runtime conditions. The exit-0 contract covers states
# the world can be in, not a command invoked with arguments that contradict.
CLONE="$(fresh_clone)"
( PRIEST_SRC_DIR="$CLONE" "$CLONE/bin/priest-update" --auto --check >/dev/null 2>&1 )
[ $? -ne 0 ] && ok "--auto --check is refused" || bad "--auto --check was accepted"
( PRIEST_SRC_DIR="$CLONE" "$CLONE/bin/priest-update" --auto --to 0.1.0 >/dev/null 2>&1 )
[ $? -ne 0 ] && ok "--auto --to is refused" || bad "--auto --to was accepted"
( PRIEST_SRC_DIR="$CLONE" "$CLONE/bin/priest-update" --repo "$TMP/aclone" >/dev/null 2>&1 )
[ $? -ne 0 ] && ok "--repo without --auto is refused, not silently ignored" \
             || bad "--repo without --auto was accepted"

# --- the interactive path still behaves -----------------------------------
CLONE="$(fresh_clone)"
OUT="$( PRIEST_SRC_DIR="$CLONE" "$CLONE/bin/priest-update" --check 2>&1 )"; RC=$?
[ "$RC" -eq 0 ] && ok "--check still exits 0" || bad "--check exited $RC"
case "$OUT" in *"0.1.0 → 0.2.0"*) ok "--check still reports the pending release" ;;
               *) bad "--check output changed: '$OUT'" ;; esac
[ "$(tr -d ' \t\n\r' < "$CLONE/VERSION")" = "0.1.0" ] \
  && ok "--check still changes nothing" || bad "--check applied the update"

OUT="$( PRIEST_SRC_DIR="$TMP/elsewhere" "$CLONE/bin/priest-update" 2>&1 )"; RC=$?
[ "$RC" -eq 1 ] && ok "a dev checkout still REFUSES loudly without --auto" \
                || bad "the interactive dev-checkout refusal changed (rc=$RC)"
case "$OUT" in *"dev checkout"*) ok "…and still says which two paths disagreed" ;;
               *) bad "the dev-checkout message is gone" ;; esac

# --- the fail-closed fallback when the lib will not load ------------------
# priest-update sources lib/priest-lib.sh defensively. If that source fails, the
# stub answers `never` — NOT the built-in `background`. An install too broken to
# read its own settings is the last one that should rewrite itself unattended.
CLONE="$(fresh_clone)"
mv "$CLONE/lib/priest-lib.sh" "$CLONE/lib/priest-lib.sh.off"
OUT="$( PRIEST_SRC_DIR="$CLONE" env -u PRIEST_AUTO_UPDATE "$CLONE/bin/priest-update" --auto 2>&1 )"; RC=$?
[ "$RC" -eq 0 ] && ok "no lib: exits 0" || bad "no lib: exited $RC"
[ "$(tr -d ' \t\n\r' < "$CLONE/VERSION")" = "0.1.0" ] \
  && ok "no lib: falls back to 'never', not to the built-in default" \
  || bad "no lib: updated itself while unable to read its own settings"
mv "$CLONE/lib/priest-lib.sh.off" "$CLONE/lib/priest-lib.sh"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
