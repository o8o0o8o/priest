#!/usr/bin/env bash
# config.test.sh — the settings resolver, and the ways a settings layer fails quietly.
#
# priest's configuration used to be 33 environment variables read at forty-odd
# sites, each with its own inline default. Three of those defaults disagreed about
# one path and two names meant one window. Consolidating them onto a single
# resolver is only an improvement if three properties hold, and none of them is
# visible from reading the output of a working command:
#
#   1. PRECEDENCE IS TOTAL AND ORDERED. Every level must beat every level below
#      it, checked pairwise rather than only at the top and bottom. A chain that
#      is right at the ends and wrong in the middle looks correct until the day
#      someone puts a value in the middle.
#   2. A BROKEN CONFIG FILE MUST NOT WIN. It has to step aside so the built-in
#      still answers. The alternative — dying, or returning empty — converts a
#      typo in a settings file into an outage in commands that have working
#      defaults, which is the opposite of what defaults are for.
#   3. THE SOURCE MUST BE TRUE. `show` reports where each value came from, and
#      that report is what someone reads when a setting "isn't taking effect".
#      A source line that names the wrong level sends them to edit a file that
#      was never consulted.
#
# Usage: bash tests/config.test.sh

set -uo pipefail

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
CONFIG="$REPO/bin/priest-config"
POLICY="$REPO/bin/priest-policy"

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

# Isolated from the developer's real settings AND from their real ~/.claude:
# the resolver falls back to policy.json under CLAUDE_CONFIG_DIR, so pinning only
# PRIEST_CONFIG would leave one live path into the home directory.
export PRIEST_CONFIG="$TMP/config.json"
# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG
export CLAUDE_CONFIG_DIR="$TMP/claude"
mkdir -p "$CLAUDE_CONFIG_DIR/priest"
printf '{}\n' > "$PRIEST_CONFIG"

# Every PRIEST_* var this suite reasons about, cleared. Inherited state here
# would not fail the suite — it would silently satisfy the assertions that test
# an absence, which is the failure mode that stays hidden.
# PRIEST_TELEMETRY_TOKEN is here because sections 2d/2e assert an ABSENT token,
# and `bin/priest-send`'s own setup instructions tell an operator to export it —
# so on a configured machine three of those assertions would pass from the
# environment rather than from the plant, and one would fail outright. That is
# exactly the silent-satisfaction failure the comment above describes.
unset PRIEST_CRASH_STALE_SEC PRIEST_STALE_SEC PRIEST_TELEMETRY_PROJECT PRIEST_N_FLOOR \
      PRIEST_POLICY_PUSH PRIEST_PLUGIN_ROOT PRIEST_NOTIFY_CMD \
      PRIEST_TELEMETRY_TOKEN 2>/dev/null || true

pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }
is()  { # is <label> <expected> <actual>
  if [ "$2" = "$3" ]; then ok "$1 ($3)"; else bad "$1 — expected '$2', got '$3'"; fi
}

CLONE="$TMP/clone"; mkdir -p "$CLONE"

# --- 1. precedence, checked pairwise --------------------------------------
# Built-in alone.
is "built-in answers when nothing is configured" "600" "$("$CONFIG" get crash_stale_sec)"

# Global file beats built-in.
printf '{"crash_stale_sec":"900"}\n' > "$PRIEST_CONFIG"
is "global config beats the built-in" "900" "$("$CONFIG" get crash_stale_sec)"

# Repo file beats global file. This is the pair that a chain checked only at its
# ends gets wrong, and the one a per-repo override depends on.
printf '{"crash_stale_sec":"111"}\n' > "$CLONE/.priest.json"
is "repo config beats global config" "111" "$("$CONFIG" get crash_stale_sec --repo "$CLONE")"

# Environment beats the repo file — the top of the chain over the level directly
# below it, not merely over the built-in.
is "environment beats the repo config" "42" \
   "$(PRIEST_CRASH_STALE_SEC=42 "$CONFIG" get crash_stale_sec --repo "$CLONE")"

# And the global file still applies to a repo that has no file of its own, rather
# than a --repo flag resetting resolution to the built-in.
OTHER="$TMP/other"; mkdir -p "$OTHER"
is "a repo with no file of its own still inherits the global" "900" \
   "$("$CONFIG" get crash_stale_sec --repo "$OTHER")"

# --- 2. the env alias -----------------------------------------------------
# PRIEST_STALE_SEC and PRIEST_CRASH_STALE_SEC named the same window. The old name
# must keep working: a rename that silently reverts someone to the default is
# worse than the duplication it replaced.
rm -f "$CLONE/.priest.json"; printf '{}\n' > "$PRIEST_CONFIG"
is "the deprecated env name still resolves" "77" \
   "$(PRIEST_STALE_SEC=77 "$REPO/bin/priest-config" get crash_stale_sec)"
is "and the canonical name wins over it" "88" \
   "$(PRIEST_STALE_SEC=77 PRIEST_CRASH_STALE_SEC=88 "$CONFIG" get crash_stale_sec)"

# --- 2b. a value is returned WHOLE, whatever characters it contains --------
# The resolver used to pack value and source into one "value|source" string and
# split on the first `|`. Every free-form value containing a pipe was silently
# truncated — and `notify_cmd` is the case that makes it dangerous rather than
# merely wrong, because a notification channel is typically a pipeline and
# bin/priest-pending hands the result to `sh -c`. A configured
# `tr a-z A-Z | tee log` resolved to `tr a-z A-Z ` and RAN as that.
#
# There is no delimiter a free-form value cannot contain, so these assert the
# characters most likely to appear in a real command, path, or token.
printf '{}\n' > "$PRIEST_CONFIG"
PIPEVAL='tr a-z A-Z | tee /tmp/out'
jq -n --arg v "$PIPEVAL" '{notify_cmd:$v}' > "$PRIEST_CONFIG"
is "a value containing a pipe survives whole" "$PIPEVAL" "$("$CONFIG" get notify_cmd)"

for v in 'a|b|c' 'echo $HOME' 'a "quoted" b' "it's" 'a\\b' '  padded  ';  do
  jq -n --arg v "$v" '{notify_cmd:$v}' > "$PRIEST_CONFIG"
  is "value survives: $v" "$v" "$("$CONFIG" get notify_cmd)"
done

# And the SOURCE must still be attributed correctly for such a value — the same
# split corrupted that half too, reporting a fragment of the value as the origin.
jq -n --arg v "$PIPEVAL" '{notify_cmd:$v}' > "$PRIEST_CONFIG"
case "$("$CONFIG" show)" in
  *"$PRIEST_CONFIG"*) ok "the source of a pipe-bearing value is still the config file" ;;
  *) bad "show attributed a pipe-bearing value to the wrong source" ;;
esac
printf '{}\n' > "$PRIEST_CONFIG"

# --- 2c/2d/2e. the telemetry keys, and what they were the vehicle for -------
# THREE SECTIONS STOOD HERE and all three are gone with `telemetry_endpoint`,
# `telemetry_token` and `telemetry_project`:
#
#   2c  telemetry.json as a FIFTH resolution level. The file is no longer
#       consulted by anything, and lib/priest-lib.sh no longer has the arm.
#   2d  `get` answering WHETHER a secret is set, never WHAT. `telemetry_token`
#       was the only secret key, so PRIEST_SECRET_KEYS is now empty.
#   2e  the `unset` receipt re-resolving and leaking what was underneath.
#
# THE MASKING CODE SURVIVES UNTESTED, AND THAT IS A REAL GAP rather than a tidy
# deletion. cfg_is_secret, cfg_mask_screen and cfg_mask_script are still in
# bin/priest-config against the next credential key, and nothing here exercises
# them any more because there is no key to exercise them with. Whoever adds that
# key adds it to PRIEST_SECRET_KEYS and restores 2d and 2e against it — the
# git history holds both sections intact.

# --- 3. a broken config file must not win ---------------------------------
# The built-in still answers, because a command with a working default must not
# be taken down by a typo in a settings file.
printf '{ this is not json\n' > "$PRIEST_CONFIG"
is "a malformed config falls through to the built-in" "600" "$("$CONFIG" get crash_stale_sec)"
is "and does not return an empty value" ".priest" "$("$CONFIG" get repo_store)"

# Silently ignoring it would be its own trap, so `show` has to say so out loud.
OUT="$("$CONFIG" show 2>&1)"
case "$OUT" in
  *"not valid JSON"*) ok "show reports the unreadable file rather than hiding it" ;;
  *) bad "a malformed config was skipped with no warning at all" ;;
esac

# A write into a broken file would destroy whatever the user meant to type.
SETOUT="$("$CONFIG" set repo_store .priest 2>&1)"; SETRC=$?
[ "$SETRC" -ne 0 ] && ok "set refuses to write over a malformed config" \
                   || bad "set clobbered a file it could not parse"
case "$SETOUT" in *"not valid JSON"*) ok "and says why" ;;
                  *) bad "the refusal did not name the problem: $SETOUT" ;; esac
printf '{}\n' > "$PRIEST_CONFIG"

# --- 4. the source line must be true --------------------------------------
printf '{"repo_store":"fromglobal"}\n' > "$PRIEST_CONFIG"
case "$("$CONFIG" show)" in
  *"fromglobal"*"$PRIEST_CONFIG"*) ok "show attributes a global value to the global file" ;;
  *) bad "show did not name the file the value came from" ;;
esac
case "$(PRIEST_REPO_STORE=fromenv "$CONFIG" show)" in
  *"fromenv"*'environment $PRIEST_REPO_STORE'*) ok "show attributes an env value to the variable" ;;
  *) bad "show did not name the environment variable" ;;
esac
printf '{"repo_store":"fromrepo"}\n' > "$CLONE/.priest.json"
case "$("$CONFIG" show --repo "$CLONE")" in
  *"fromrepo"*".priest.json"*) ok "show attributes a repo value to the repo file" ;;
  *) bad "show did not name the repo file" ;;
esac
rm -f "$CLONE/.priest.json"

# An environment override outranks a value just written, and someone who is not
# told that concludes the config file does not work.
case "$(PRIEST_REPO_STORE=fromenv "$CONFIG" set repo_store .priest 2>&1)" in
  *"takes precedence"*) ok "set warns when the environment will shadow the write" ;;
  *) bad "set reported success for a value that cannot take effect" ;;
esac

# --- 5. the vocabulary is enforced ----------------------------------------
printf '{}\n' > "$PRIEST_CONFIG"
"$CONFIG" set lurker bogus >/dev/null 2>&1 \
  && bad "an out-of-vocabulary value was stored" \
  || ok "an out-of-vocabulary value is refused, not stored"
"$CONFIG" set lurker on >/dev/null 2>&1 \
  && ok "an in-vocabulary value is accepted" || bad "a valid value was refused"
is "and reads back" "on" "$("$CONFIG" get lurker)"

"$CONFIG" get no_such_key >/dev/null 2>&1 \
  && bad "an unknown key returned a value" || ok "an unknown key is an error, not an empty string"

# `apply_suggestions` must not offer `always`. L5 — without an explicit yes,
# apply nothing — and a standing "always apply" is exactly that yes, pre-given.
"$CONFIG" set apply_suggestions always >/dev/null 2>&1 \
  && bad "apply_suggestions accepted 'always', pre-granting L5's explicit yes" \
  || ok "apply_suggestions has no 'always' — L5 keeps its explicit yes"

# --- 6. unset falls back rather than blanking -----------------------------
"$CONFIG" set crash_stale_sec 900 >/dev/null 2>&1
"$CONFIG" unset crash_stale_sec >/dev/null 2>&1
is "unset falls back to the built-in, not to empty" "600" "$("$CONFIG" get crash_stale_sec)"

# --- 7. the gate keys resolve through the same chain ----------------------
# priest-policy delegates to this resolver now. Its three keys must keep their
# own built-in default and their own env var name, or a settings refactor has
# quietly changed a gate — which is the one thing it was not allowed to do. The
# three defaults differ on purpose (`push` acts, the other two ask), so each is
# pinned to its own value rather than to a shared one.
printf '{}\n' > "$PRIEST_CONFIG"
is "push still defaults to push-and-pr" "push-and-pr" "$("$POLICY" get push)"
is "docs_update still defaults to ask" "ask" "$("$POLICY" get docs_update)"
is "release still defaults to ask" "ask" "$("$POLICY" get release)"
is "the policy env var name is unchanged" "hold" \
   "$(PRIEST_POLICY_PUSH=hold "$POLICY" get push)"

# The file key stays bare `push`, so policy files already on disk keep working.
printf '{"push":"push-and-pr"}\n' > "$PRIEST_CONFIG"
is "a bare 'push' key in the config file still resolves" "push-and-pr" "$("$POLICY" get push)"

# policy.json is still read, after config.json, so a file written before the two
# commands shared one keeps resolving.
printf '{}\n' > "$PRIEST_CONFIG"
printf '{"push":"hold"}\n' > "$CLAUDE_CONFIG_DIR/priest/policy.json"
is "a legacy policy.json still resolves" "hold" \
   "$(PRIEST_CONFIG= "$POLICY" get push)"
rm -f "$CLAUDE_CONFIG_DIR/priest/policy.json"

# And the merge gate has no key at all — not a key defaulting to ask, no key.
"$POLICY" get merge >/dev/null 2>&1 \
  && bad "a 'merge' policy key exists — the merge gate must never be policy-able" \
  || ok "there is no merge key, and never should be"
"$CONFIG" get merge >/dev/null 2>&1 \
  && bad "priest-config exposed a merge key" || ok "priest-config exposes no merge key either"

# --- 8. plugin_root keeps PIN semantics -----------------------------------
# A configured plugin_root that does not carry the enumerator must FAIL, not fall
# through to a probe. Resolving to a different checkout than the one someone
# named is the defect `--loaded` exists to catch.
printf '{"plugin_root":"%s/nowhere"}\n' "$TMP" > "$PRIEST_CONFIG"
( . "$REPO/lib/priest-lib.sh"; priest_plugin_root >/dev/null 2>&1 ) \
  && bad "a bad configured plugin_root fell through to a probe" \
  || ok "a configured plugin_root is a pin: wrong means fail, not fall through"

printf '{"plugin_root":"%s/plugins/priest-crusher"}\n' "$REPO" > "$PRIEST_CONFIG"
GOT="$( . "$REPO/lib/priest-lib.sh"; priest_plugin_root 2>/dev/null )"
is "a good configured plugin_root resolves" "$REPO/plugins/priest-crusher" "$GOT"

printf '{}\n' > "$PRIEST_CONFIG"


# --- the worktree-retention keys (moved in with priest-gc) -------------------
# THESE DEFAULTS ARE NOT UNIFORM AND THAT IS THE POINT. The acceptance criterion for
# the move said "defaults matching today's behaviour (14, and false)" — and today's
# behaviour was never 14 across the board. Implementing the parenthetical would have
# dropped `feat` and `refactor` from 30 days to 14 and raised four short-lived types
# from 7 to 14, making a worktree-DELETING command more aggressive on six branch types
# as a side effect of a move meant to change nothing.
#
# So every one is asserted individually, against the values read out of the plugin's
# settings.sh at the base commit. A single assertion that "the keys exist" would have
# passed on the wrong numbers.
# The last two arrived with the nudge, which was the plugin's SessionStart hook until
# the settings it reads became priest's. Their defaults were asserted in the plugin's
# own settings suite; that block now asserts their ABSENCE there and names this loop as
# where they are checked, so without these two rows nothing anywhere holds them.
for pair in worktree_cleanup_prune_dirty:false \
            worktree_cleanup_nudge:true \
            worktree_cleanup_throttle_hours:24 \
            worktree_stale_days_default:14 \
            worktree_stale_days_feat:30 \
            worktree_stale_days_refactor:30 \
            worktree_stale_days_fix:14 \
            worktree_stale_days_chore:7 \
            worktree_stale_days_deps:7 \
            worktree_stale_days_docs:7 \
            worktree_stale_days_cleanup:7; do
  k="${pair%%:*}"; want="${pair#*:}"
  is "retention default $k" "$want" "$(PRIEST_CONFIG=/dev/null "$CONFIG" get "$k" 2>/dev/null)"
done

# The one key with a closed vocabulary rejects a value outside it. The eight day-counts
# are declared `*` because a day count has no enumerable set.
is "prune_dirty rejects a non-boolean" "rejected" \
  "$(PRIEST_CONFIG="$TMP/reject.conf" "$CONFIG" set worktree_cleanup_prune_dirty maybe >/dev/null 2>&1 && echo accepted || echo rejected)"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
