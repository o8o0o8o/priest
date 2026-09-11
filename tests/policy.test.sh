#!/usr/bin/env bash
# policy.test.sh — the standing answers, and the gates that must never get one.
#
# `bin/priest-policy` had no suite at all until the settings rework, which is a
# strange gap for the command that decides whether priest answers a gate in a
# human's place. It is now also the front end for the shared resolver, so a
# regression here is a regression in every command's configuration.
#
# The assertions split in two, and the second half is the load-bearing one:
#
#   WHAT IT DOES. Three keys, a closed vocabulary each, `ask` as the built-in.
#   `ask` is not a placeholder — it is the claim that priest never acts on a
#   procedural gate it was not told to act on, and a rework that quietly changed
#   a default from `ask` to an acting value would move a decision from the human
#   to the dispatcher without anyone choosing that.
#
#   WHAT IT MUST NEVER DO. There is no key for the merge gate, the clarify Asked
#   bucket, an unresolved INCONCLUSIVE AC, or a destructive-op confirmation.
#   Non-negotiables #1 and #2. A standing answer to an irreversible action is
#   precisely what GOALS L1/L2 forbid, so the absence of those keys is a property
#   worth testing rather than a thing nobody got round to adding.
#
# Usage: bash tests/policy.test.sh

set -uo pipefail

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
POLICY="$REPO/bin/priest-policy"

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
export PRIEST_CONFIG="$TMP/config.json"
# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG
export CLAUDE_CONFIG_DIR="$TMP/claude"
mkdir -p "$CLAUDE_CONFIG_DIR/priest"
printf '{}\n' > "$PRIEST_CONFIG"
unset PRIEST_POLICY_PUSH PRIEST_POLICY_DOCS_UPDATE PRIEST_POLICY_RELEASE 2>/dev/null || true

pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }
is()  { if [ "$2" = "$3" ]; then ok "$1 ($3)"; else bad "$1 — expected '$2', got '$3'"; fi; }

CLONE="$TMP/clone"; mkdir -p "$CLONE"

# --- the built-in defaults, one expected value per key --------------------
# Checked per key rather than once, and the expected values are deliberately NOT
# uniform: `push` defaults to `push-and-pr` because a branch push and an open PR
# are undone by one human command, while `docs_update` and `release` default to
# `ask`. Pinning each key separately is what makes this a guard — a loop
# asserting one value for all three could not express the difference, and a loop
# that only ever tested `push` would not notice a release key that had drifted.
for kv in push:push-and-pr docs_update:ask release:ask; do
  k="${kv%%:*}"; want="${kv##*:}"
  is "$k defaults to $want" "$want" "$("$POLICY" get "$k")"
done

# --- the vocabulary is closed --------------------------------------------
is "push accepts hold" "hold"               "$("$POLICY" set push hold >/dev/null && "$POLICY" get push)"
is "push accepts push" "push"               "$("$POLICY" set push push >/dev/null && "$POLICY" get push)"
is "push accepts push-and-pr" "push-and-pr" "$("$POLICY" set push push-and-pr >/dev/null && "$POLICY" get push)"

"$POLICY" set push merge >/dev/null 2>&1 \
  && bad "push accepted 'merge' — the merge gate is not a push option" \
  || ok "push refuses 'merge', which is not in its vocabulary"
"$POLICY" set push yes >/dev/null 2>&1 \
  && bad "an out-of-vocabulary push value was stored" \
  || ok "an out-of-vocabulary push value is refused"
"$POLICY" set docs_update maybe >/dev/null 2>&1 \
  && bad "docs_update accepted an invalid value" \
  || ok "docs_update refuses an invalid value"

# A refused value must leave the previous one intact. Half-applying a rejected
# write is worse than rejecting it, because the reported state and the stored
# state then disagree.
is "a refused write leaves the stored value alone" "push-and-pr" "$("$POLICY" get push)"

# A successful write must EXIT 0, for every value and not just the chatty one.
# This regressed once: the push-and-pr notice was a bare trailing conditional, so
# its false test became the command's exit status and every other successful set
# reported failure. A caller chaining on `&&` saw a write that had happened as a
# write that had not.
for v in ask hold push push-and-pr; do
  "$POLICY" set push "$v" >/dev/null 2>&1 \
    && ok "set push $v exits 0" || bad "set push $v succeeded but exited non-zero"
done
"$POLICY" set docs_update skip >/dev/null 2>&1 \
  && ok "set docs_update skip exits 0" || bad "set docs_update skip exited non-zero"

# --- push-and-pr says what it just authorised -----------------------------
# The one value that makes priest act without asking should say so at the moment
# it is set, and should say what it still does NOT authorise.
OUT="$("$POLICY" set push push-and-pr 2>&1)"
case "$OUT" in *"without asking"*) ok "setting push-and-pr says priest will now act unasked" ;;
               *) bad "push-and-pr was set with no notice of what it authorises" ;; esac
case "$OUT" in *"merge gate is"*) ok "and that the merge gate is still never acked" ;;
               *) bad "the notice did not mention the merge gate" ;; esac

# --- there is no key for a gate that carries consequence ------------------
# Non-negotiables #1 and #2. Each is asserted by name: a single "unknown key is
# refused" case would pass against a build that had added exactly one of them.
for forbidden in merge merge_gate clarify asked inconclusive destructive; do
  "$POLICY" get "$forbidden" >/dev/null 2>&1 \
    && bad "a policy key exists for '$forbidden' — that gate must always escalate" \
    || ok "no policy key for '$forbidden'"
done
for forbidden in merge clarify inconclusive; do
  "$POLICY" set "$forbidden" always >/dev/null 2>&1 \
    && bad "'$forbidden' was settable — a standing answer to it is forbidden" \
    || ok "'$forbidden' cannot be set to a standing answer"
done

# And the command says so where someone will read it, rather than only failing.
case "$("$POLICY" keys 2>&1)" in
  *"merge gate"*"always escalate"*) ok "keys states which gates have no policy, and why" ;;
  *) bad "keys does not mention the gates that always escalate" ;;
esac
case "$("$POLICY" show 2>&1)" in
  *"always escalate"*) ok "show repeats it, so it is visible without asking for keys" ;;
  *) bad "show omits the always-escalate gates" ;;
esac

# --- precedence, and per-repo scoping -------------------------------------
printf '{}\n' > "$PRIEST_CONFIG"
"$POLICY" set push hold >/dev/null
is "the global value applies to a repo with no file" "hold" "$("$POLICY" get push --repo "$CLONE")"

"$POLICY" set push push-and-pr --repo "$CLONE" >/dev/null
is "a repo value overrides the global one" "push-and-pr" "$("$POLICY" get push --repo "$CLONE")"
is "and does not leak into the global value" "hold" "$("$POLICY" get push)"

OTHER="$TMP/other"; mkdir -p "$OTHER"
is "nor into a different repo" "hold" "$("$POLICY" get push --repo "$OTHER")"

is "the environment overrides both" "push" \
   "$(PRIEST_POLICY_PUSH=push "$POLICY" get push --repo "$CLONE")"

# --- the source attribution ----------------------------------------------
# What someone reads when a setting "isn't taking effect".
case "$("$POLICY" show --repo "$CLONE")" in
  *"push-and-pr"*".priest.json"*) ok "show names the repo file a value came from" ;;
  *) bad "show did not attribute the repo value" ;;
esac
case "$(PRIEST_POLICY_RELEASE=skip "$POLICY" show)" in
  *"skip"*'$PRIEST_POLICY_RELEASE'*) ok "show names the environment variable" ;;
  *) bad "show did not attribute the environment value" ;;
esac

# --- a repo file written by priest-config is read by priest-policy --------
# The two commands share one file. If they diverged, `priest-config show` would
# report a value that the gate never reads.
printf '{"push":"hold","telemetry_project":"crusher"}\n' > "$CLONE/.priest.json"
is "one file serves both commands" "hold" "$("$POLICY" get push --repo "$CLONE")"
is "and priest-config reads the same file" "crusher" \
   "$("$REPO/bin/priest-config" get telemetry_project --repo "$CLONE")"

# --- usage errors are errors ---------------------------------------------
"$POLICY" get >/dev/null 2>&1 && bad "get with no key succeeded" || ok "get with no key is an error"
"$POLICY" set push >/dev/null 2>&1 && bad "set with no value succeeded" || ok "set with no value is an error"
"$POLICY" frobnicate >/dev/null 2>&1 && bad "an unknown command succeeded" || ok "an unknown command is an error"

# === the READ path validates too, not only the write path ==================
# `set` refuses a value outside the closed vocabulary, which made the vocabulary
# look enforced. It is not the only way a value arrives: a hand-edited
# `.priest.json` and a `PRIEST_POLICY_*` variable both bypass `set` entirely, and
# the reader returned whatever they held at exit 0.
#
# The cost is not tidiness. SKILL.md's routing says that on a `policy` surface
# priest reads the standing answer and ACTS on it, so a file carrying
# `push=merge` — the one value the whole merge-gate invariant exists to make
# impossible, and one `set` refuses by name — was a standing instruction to land.
echo "== get validates the value, not only the key =="

HAND="$TMP/handedited"; mkdir -p "$HAND"
COMMA="$TMP/commajoined"; mkdir -p "$COMMA"; printf '{"push":"ask,hold"}\n' > "$COMMA/.priest.json"
printf '{"push":"merge"}\n' > "$HAND/.priest.json"
out="$("$POLICY" get push --repo "$HAND" 2>&1)"; rc=$?
if [ "$rc" -ne 0 ]; then ok "a hand-edited out-of-vocabulary value is refused, not returned"
else bad "get returned an out-of-vocabulary value at exit 0"; fi
# THE CRITERION SAYS "prints no out-of-vocabulary value", AND THE REFUSAL NAMES IT.
# Those look contradictory and are not, but only because the two streams differ,
# so the reading is written down here rather than left to be re-derived. What the
# criterion protects is that no caller can CONSUME the bad value: `$(priest-policy
# get push)` must come back empty, and it does — priest_die writes only to stderr.
# What stderr carries is a diagnostic for the human, and naming the offending value
# is what makes it actionable; a refusal that withheld it would send someone to
# search three settings sources for a value the tool had already read. Both
# properties are asserted, separately, because they are separate claims.
case "$out" in
  *merge*allowed*) ok "  and the refusal names the value found and the vocabulary" ;;
  *) bad "  the refusal does not name both: $out" ;;
esac
first="$("$POLICY" get push --repo "$HAND" 2>/dev/null)"
[ -z "$first" ] && ok "  and prints nothing on stdout for a caller to consume" \
                || bad "  it still printed '$first' on stdout"

envout="$(PRIEST_POLICY_PUSH=merge "$POLICY" get push 2>&1)"; envrc=$?
[ "$envrc" -ne 0 ] && ok "the same value from the environment is refused the same way" \
                   || bad "an environment override bypassed the check (rc=$envrc)"

# The control. Without it a reader that refused everything would pass every
# assertion above.
legal="$(PRIEST_POLICY_PUSH=hold "$POLICY" get push 2>/dev/null)"; legalrc=$?
[ "$legalrc" -eq 0 ] && [ "$legal" = "hold" ] \
  && ok "a value inside the vocabulary still returns at exit 0" \
  || bad "a legal value was refused (rc=$legalrc, got '$legal')"

# The membership test used to be a SUBSTRING match against a comma-joined string,
# so any contiguous run of legal tokens passed it: `,ask,hold,` is a substring of
# `,ask,hold,push,push-and-pr,`. A caller told to act on `ask,hold` matches no
# documented arm, which is the same standing-instruction-of-unknown-meaning the
# value check exists to stop. Asserted on BOTH paths, because the read path copied
# the predicate from the write path and fixing one would have left the other live.
"$POLICY" get push --repo "$COMMA" >/dev/null 2>&1
[ "$?" -ne 0 ] && ok "a comma-joined run of legal values is not a legal value (read path)" \
               || bad "get accepted a comma-joined run of legal tokens"
"$POLICY" set push ask,hold >/dev/null 2>&1
[ "$?" -ne 0 ] && ok "…nor on the write path it was copied from" \
               || bad "set accepted a comma-joined run of legal tokens"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
