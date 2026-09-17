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

# --- 2c. telemetry.json is part of the chain, not invisible to it ----------
# priest-send reads ~/.claude/priest/telemetry.json directly. While the resolver
# did not, `priest-config get telemetry_project` answered `priest` for a machine
# where the send actually used `acme` — and a `show` that confidently reports a
# value the tool does not use is the exact failure `show` exists to prevent.
jq -n '{endpoint:"https://x.invalid/i",token:"tok123",project:"acme"}' \
  > "$CLAUDE_CONFIG_DIR/priest/telemetry.json"
is "telemetry.json is consulted for project"  "acme"                "$("$CONFIG" get telemetry_project)"
is "telemetry.json is consulted for endpoint" "https://x.invalid/i" "$("$CONFIG" get telemetry_endpoint)"
# The token's place in the chain is asserted through `show`'s SOURCE column, not
# through its value — `get` masks a secret key now, so the old assertion (that
# `get telemetry_token` equalled the planted "tok123") was both the proof of the
# chain AND the leak this change exists to close. The source column carries the
# same claim with nothing secret in it.
# LINE-SCOPED, and two-sided. A whole-output glob for
# *"telemetry_token"*"telemetry.json"* cannot discriminate: `show` prints
# telemetry_token unconditionally (it is a registry key), and telemetry_project
# — planted in telemetry.json by this very fixture — prints on a LATER line and
# satisfies the second half. That assertion reported ok with no token planted at
# all. Match the token's OWN line, and assert the negative too, or the positive
# proves only that `show` has a source column.
tokline() { "$CONFIG" show | grep -E '^ +telemetry_token +'; }
case "$(tokline)" in
  *"telemetry.json"*) ok "telemetry.json is consulted for token (via show's source)" ;;
  *) bad "show does not attribute the token to telemetry.json: $(tokline)" ;;
esac
mv "$CLAUDE_CONFIG_DIR/priest/telemetry.json" "$CLAUDE_CONFIG_DIR/priest/telemetry.json.off"
case "$(tokline)" in
  *"telemetry.json"*) bad "show still attributes the token to telemetry.json after it was removed" ;;
  *) ok "and stops attributing it there once the file is gone" ;;
esac
mv "$CLAUDE_CONFIG_DIR/priest/telemetry.json.off" "$CLAUDE_CONFIG_DIR/priest/telemetry.json"

# …but it sits BELOW config.json, matching priest-send's own order.
printf '{"telemetry_project":"fromconfig"}\n' > "$PRIEST_CONFIG"
is "config.json outranks telemetry.json" "fromconfig" "$("$CONFIG" get telemetry_project)"
printf '{}\n' > "$PRIEST_CONFIG"
is "and the environment outranks both" "fromenv" \
   "$(PRIEST_TELEMETRY_PROJECT=fromenv "$CONFIG" get telemetry_project)"

# A dedicated repo dir rather than $CLONE, which later assertions (the `show
# --repo` case near the end) still read — writing a token into it would couple
# two unrelated sections.
SECRET_REPO="$TMP/repo-scope"; mkdir -p "$SECRET_REPO"

# --- 2d. `get` answers WHETHER a secret is set, never WHAT it is --------------
# `show` masked the token from the start; `get` did not, and the rationale
# comment said so deliberately — "that path is for scripts, not for screens".
# Recon found the path has no script: bin/priest-send reads the token through
# priest_setting directly, and the only caller of `priest-config get
# telemetry_token` anywhere in the repo was the assertion above, which existed
# to prove the chain and leaked the value to do it.
#
# Two-sided, the same shape `show` is asserted in: the value must not appear,
# AND the output must still say a token exists. One side alone is passable by
# accident — printing nothing satisfies the first and destroys the second.
jq -n '{endpoint:"https://x.invalid/i",token:"tok123",project:"acme"}' \
  > "$CLAUDE_CONFIG_DIR/priest/telemetry.json"
printf '{}\n' > "$PRIEST_CONFIG"

case "$("$CONFIG" get telemetry_token)" in
  *tok123*) bad "get printed the telemetry token in plain text" ;;
  *) ok "get does not print the telemetry token" ;;
esac
is "but it does report that one is set" "(set)" "$("$CONFIG" get telemetry_token)"

# Unset must be distinguishable from set WITHOUT reading the value, or a script
# has no way to branch and every caller is pushed back to wanting the secret.
rm -f "$CLAUDE_CONFIG_DIR/priest/telemetry.json"
is "and reports an absent token as unset" "(unset)" "$("$CONFIG" get telemetry_token)"

# A repo-scoped override resolves through the masked path too — the masking wraps
# the resolved value, so scope cannot route around it.
jq -n '{telemetry_token:"repotok"}' > "$TMP/repo-scope/.priest.json"
is "a repo-scoped token is masked as well" "(set)" \
   "$("$CONFIG" get telemetry_token --repo "$SECRET_REPO")"

# Every non-secret key is untouched: `get` still returns values whole.
is "a non-secret key still returns its value" "acme" \
   "$(jq -n '{endpoint:"https://x.invalid/i",token:"tok123",project:"acme"}' \
      > "$CLAUDE_CONFIG_DIR/priest/telemetry.json"; "$CONFIG" get telemetry_project)"

# --- 2e. the `unset` receipt re-resolves, so it leaked what was UNDERNEATH ----
# The worst of the three sites: unsetting a repo-scoped override printed the
# token that then applied — one the operator never typed for this repo and may
# not know exists. Asserted with DIFFERENT values above and below, so a pass
# cannot come from the two happening to match.
printf '{"telemetry_token":"globaltok"}\n' > "$PRIEST_CONFIG"
jq -n '{telemetry_token:"repotok"}' > "$TMP/repo-scope/.priest.json"
RECEIPT="$("$CONFIG" unset telemetry_token --repo "$SECRET_REPO" 2>&1)"
case "$RECEIPT" in
  *globaltok*|*repotok*) bad "the unset receipt printed a token in plain text" ;;
  *) ok "the unset receipt does not print the token underneath" ;;
esac
case "$RECEIPT" in
  *"(set)"*) ok "but it still says a token remains in effect" ;;
  *) bad "the unset receipt hid the token so well it does not say one remains" ;;
esac
case "$RECEIPT" in
  *".priest.json"*) ok "and it still names the file it wrote" ;;
  *) bad "the unset receipt no longer reports which file it changed" ;;
esac
printf '{}\n' > "$PRIEST_CONFIG"

# A bearer token must not be printed by the command people run on a shared screen.
case "$("$CONFIG" show)" in
  *tok123*) bad "show printed the telemetry token in plain text" ;;
  *) ok "show does not print the telemetry token" ;;
esac
case "$("$CONFIG" show)" in
  *"telemetry_token"*"hidden"*) ok "but does report that one is set, and from where" ;;
  *) bad "show hid the token so well it does not say one exists" ;;
esac
rm -f "$CLAUDE_CONFIG_DIR/priest/telemetry.json"

# --- 3. a broken config file must not win ---------------------------------
# The built-in still answers, because a command with a working default must not
# be taken down by a typo in a settings file.
printf '{ this is not json\n' > "$PRIEST_CONFIG"
is "a malformed config falls through to the built-in" "600" "$("$CONFIG" get crash_stale_sec)"
is "and does not return an empty value" "priest" "$("$CONFIG" get telemetry_project)"

# Silently ignoring it would be its own trap, so `show` has to say so out loud.
OUT="$("$CONFIG" show 2>&1)"
case "$OUT" in
  *"not valid JSON"*) ok "show reports the unreadable file rather than hiding it" ;;
  *) bad "a malformed config was skipped with no warning at all" ;;
esac

# A write into a broken file would destroy whatever the user meant to type.
SETOUT="$("$CONFIG" set telemetry_project priest 2>&1)"; SETRC=$?
[ "$SETRC" -ne 0 ] && ok "set refuses to write over a malformed config" \
                   || bad "set clobbered a file it could not parse"
case "$SETOUT" in *"not valid JSON"*) ok "and says why" ;;
                  *) bad "the refusal did not name the problem: $SETOUT" ;; esac
printf '{}\n' > "$PRIEST_CONFIG"

# --- 4. the source line must be true --------------------------------------
printf '{"telemetry_project":"fromglobal"}\n' > "$PRIEST_CONFIG"
case "$("$CONFIG" show)" in
  *"fromglobal"*"$PRIEST_CONFIG"*) ok "show attributes a global value to the global file" ;;
  *) bad "show did not name the file the value came from" ;;
esac
case "$(PRIEST_TELEMETRY_PROJECT=fromenv "$CONFIG" show)" in
  *"fromenv"*'environment $PRIEST_TELEMETRY_PROJECT'*) ok "show attributes an env value to the variable" ;;
  *) bad "show did not name the environment variable" ;;
esac
printf '{"telemetry_project":"fromrepo"}\n' > "$CLONE/.priest.json"
case "$("$CONFIG" show --repo "$CLONE")" in
  *"fromrepo"*".priest.json"*) ok "show attributes a repo value to the repo file" ;;
  *) bad "show did not name the repo file" ;;
esac
rm -f "$CLONE/.priest.json"

# An environment override outranks a value just written, and someone who is not
# told that concludes the config file does not work.
case "$(PRIEST_TELEMETRY_PROJECT=fromenv "$CONFIG" set telemetry_project priest 2>&1)" in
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
