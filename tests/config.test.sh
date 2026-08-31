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
export CLAUDE_CONFIG_DIR="$TMP/claude"
mkdir -p "$CLAUDE_CONFIG_DIR/priest"
printf '{}\n' > "$PRIEST_CONFIG"

# Every PRIEST_* var this suite reasons about, cleared. Inherited state here
# would not fail the suite — it would silently satisfy the assertions that test
# an absence, which is the failure mode that stays hidden.
unset PRIEST_CRASH_STALE_SEC PRIEST_STALE_SEC PRIEST_TELEMETRY_PROJECT PRIEST_N_FLOOR \
      PRIEST_POLICY_PUSH PRIEST_PLUGIN_ROOT PRIEST_NOTIFY_CMD 2>/dev/null || true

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
is "telemetry.json is consulted for token"    "tok123"              "$("$CONFIG" get telemetry_token)"

# …but it sits BELOW config.json, matching priest-send's own order.
printf '{"telemetry_project":"fromconfig"}\n' > "$PRIEST_CONFIG"
is "config.json outranks telemetry.json" "fromconfig" "$("$CONFIG" get telemetry_project)"
printf '{}\n' > "$PRIEST_CONFIG"
is "and the environment outranks both" "fromenv" \
   "$(PRIEST_TELEMETRY_PROJECT=fromenv "$CONFIG" get telemetry_project)"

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
# `ask` default and their own env var name, or a settings refactor has quietly
# changed a gate — which is the one thing it was not allowed to do.
printf '{}\n' > "$PRIEST_CONFIG"
is "push still defaults to ask" "ask" "$("$POLICY" get push)"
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

printf '{"plugin_root":"%s/plugins/crusher"}\n' "$REPO" > "$PRIEST_CONFIG"
GOT="$( . "$REPO/lib/priest-lib.sh"; priest_plugin_root 2>/dev/null )"
is "a good configured plugin_root resolves" "$REPO/plugins/crusher" "$GOT"

printf '{}\n' > "$PRIEST_CONFIG"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
