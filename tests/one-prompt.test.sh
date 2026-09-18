#!/usr/bin/env bash
# one-prompt.test.sh — the Phase 0b prompt collects only what it may collect.
#
# Consolidating the pre-implementation asks into one prompt is a UX change with a
# safety edge. The whole argument for it is that it moved only questions that were
# ALREADY answerable — a blocked run, a drifted contract, a stage opt-in, a
# procedural policy. The moment something else drifts in, the prompt stops being a
# convenience and becomes a consent form for decisions whose subject does not exist
# yet, which is precisely what the Non-negotiables forbid.
#
# That boundary lives in prose, so it is asserted in prose. These are grep-shaped
# tests over `skills/priest/SKILL.md`, and they are worth having despite being
# shallow: the failure they catch is someone adding a row to the Phase 0b table,
# which is a one-line edit that reads as harmless and is not.
#
# The second half checks the settings side of the same boundary: no key may exist
# that pre-answers a gate, and `priest-config` must refuse to invent one.
#
# Usage: bash tests/one-prompt.test.sh

set -uo pipefail

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
SKILL="$REPO/skills/priest/SKILL.md"
CONFIG="$REPO/bin/priest-config"
POLICY="$REPO/bin/priest-policy"

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
export PRIEST_CONFIG="$TMP/config.json"; printf '{}\n' > "$PRIEST_CONFIG"
# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

# --- extract the prompt section, and self-check the extraction -------------
# Same discipline as tests/settings-drift.test.sh (deleted): a section that stopped matching
# would make every assertion below vacuously true.
awk '/^## Phase 0b — The one prompt/{f=1} /^## Phase 0c/{f=0} f' "$SKILL" > "$TMP/prompt.md"
N="$(wc -l < "$TMP/prompt.md" | tr -d ' ')"
if [ "$N" -gt 20 ]; then
  ok "self-check: the Phase 0b section extracted ($N lines)"
else
  bad "self-check: the Phase 0b section did not extract — every assertion below is vacuous"
  printf '\n%d passed, %d failed\n' "$pass" "$fail"; exit 1
fi

# --- the prompt exists and is genuinely one prompt -------------------------
grep -q 'asked here, once, or not at all' "$TMP/prompt.md" \
  && ok "the section states it asks once" || bad "the once-only claim is gone"

grep -q 'there is no prompt' "$TMP/prompt.md" \
  && ok "a fully-configured run is stated to produce NO prompt" \
  || bad "the zero-prompt path is not stated — that path is the point of the change"

# --- the forbidden subjects are named as forbidden -------------------------
# Named individually. A single "the non-negotiables still apply" sentence would
# pass while one of them had quietly been added to the table.
for term in "merge gate" "Asked bucket" "INCONCLUSIVE" "split" "destructive"; do
  grep -qi "$term" "$TMP/prompt.md" \
    && ok "the prompt names '$term' among what it may never collect" \
    || bad "'$term' is not excluded by name from the Phase 0b prompt"
done

# --- prior state is not one of the answerable asks -------------------------
# A blocked run WAS a row in this table, and it was the one row whose subject was
# not the run about to start. It could only ever be answered one way, so it read as
# the interruption this phase exists to remove rather than relocate. The row is
# gone; the enforcement of its absence is here, because a row is a one-line edit
# that reads as harmless. The gate half is held by tests/pending.test.sh.
# Scoped to the TABLE ROWS, not to the section: the prose around them names a
# blocked run on purpose — as history, and to state the R66 silence — and a
# section-wide grep would fail on the very sentences that state the rule.
grep -E '^\|' "$TMP/prompt.md" | grep -qi 'blocked' \
  && bad "the Phase 0b table has a blocked-run row again — prior state cannot be an ask" \
  || ok "no row of the Phase 0b table asks about a blocked run"

# The rule this held got STRONGER, not weaker. It was "reported, never asked
# about"; R66 dropped the report too, so the phrase to hold is the silence. Held
# on the stronger claim, because a file that only forbade the ASK would let the
# report back in and still pass.
grep -q "Blocked runs are not this run's subject" "$SKILL" \
  && ok "SKILL.md states a blocked run is neither asked about nor reported (R66)" \
  || bad "the R66 silence rule for a blocked run is gone from SKILL.md"

grep -q 'may never enter it' "$TMP/prompt.md" \
  && ok "there is an explicit may-never-enter section" \
  || bad "the exclusion section is missing"

# The closing claim: consolidating is only defensible because these did not move.
grep -q 'still stops at every one of these' "$TMP/prompt.md" \
  && ok "it states a fully-answered run still stops at all of them" \
  || bad "the 'still stops' guarantee is gone"

# --- a timeout is still not consent ---------------------------------------
grep -qi 'timeout is not consent' "$TMP/prompt.md" \
  && ok "non-negotiable #5 is restated at the prompt" \
  || bad "the prompt does not say a timeout is not consent"
grep -qi 'do not push, do not send' "$TMP/prompt.md" \
  && ok "and names the conservative default for an unanswered prompt" \
  || bad "an unanswered prompt has no stated fallback"

# --- the Non-negotiables themselves are untouched --------------------------
# The list this whole change had to leave alone.
NN="$(awk '/^## Non-negotiables/{f=1} /^## Phase 0 /{f=0} f' "$SKILL")"
[ -n "$NN" ] && ok "self-check: the Non-negotiables section extracted" \
             || bad "self-check: the Non-negotiables section did not extract"
case "$NN" in
  *"Never ack a merge gate"*) ok "non-negotiable #1 intact" ;;
  *) bad "the merge-gate non-negotiable is gone or reworded" ;;
esac
case "$NN" in
  *"Never auto-answer a clarify Asked bucket"*) ok "non-negotiable #2 intact" ;;
  *) bad "the Asked-bucket non-negotiable is gone or reworded" ;;
esac
case "$NN" in
  *"Never let a timeout stand for an approval"*) ok "non-negotiable #5 intact" ;;
  *) bad "the timeout non-negotiable is gone or reworded" ;;
esac

# --- no setting may pre-answer a gate --------------------------------------
# The prose boundary above is only as good as the config surface underneath it.
for k in merge merge_gate clarify asked inconclusive destructive; do
  "$CONFIG" get "$k" >/dev/null 2>&1 \
    && bad "priest-config exposes '$k' — a gate must not be settable" \
    || ok "priest-config has no '$k' key"
done

# `apply_suggestions` must have no standing yes. L5.
"$CONFIG" set apply_suggestions always >/dev/null 2>&1 \
  && bad "apply_suggestions accepts 'always' — L5's explicit yes is pre-grantable" \
  || ok "apply_suggestions has no standing yes"

# `priest-ripper` may be set to run every time, but that must not imply approving splits.
"$CONFIG" set ripper on >/dev/null 2>&1 \
  && ok "priest-ripper can be set to run every time" || bad "priest-ripper on was refused"
grep -q 'OUTPUT is always a human gate' "$CONFIG" \
  && ok "and the registry says its output is still a human gate regardless" \
  || bad "nothing records that ripper=on does not approve the split"
# The mechanism, not just the sentence: no --approve flag exists. Matched as an
# argument-parser CASE arm, not anywhere in the file — the command's own comments
# say the words "--approve" precisely to explain that it has none, and a naive
# grep therefore fails on the documentation that proves the point.
grep -qE '^\s*(--approve|\*?\|?--approve)\)' "$REPO/bin/priest-decompose" \
  && bad "priest-decompose grew an --approve flag" \
  || ok "priest-decompose still ships no --approve flag"
# And the refusal is still stated where someone reading the output will see it.
grep -q 'no --approve flag, on purpose' "$REPO/bin/priest-decompose" \
  && ok "and still says so in its own output" \
  || bad "the stated reason for having no --approve flag is gone"

# --- the ask-timing vocabulary is uniform and includes per-run -------------
# `per-run` is the escape hatch: it restores the pre-consolidation timing for
# anyone who wants it. Without it, this change would be a one-way door.
#
# `send` was the other key checked here and is retired with the sender.
for k in apply_suggestions; do
  case "$("$CONFIG" keys | grep -E "^$k ")" in
    *per-run*) ok "$k offers 'per-run', so the old timing is recoverable" ;;
    *) bad "$k has no 'per-run' — the consolidation is not opt-out-able" ;;
  esac
done

# --- the gate keys kept their own built-in --------------------------------
# The rework moved WHEN these are asked. It must not move what priest does when
# nobody has answered — so each key is pinned to its own default, which is what
# decides whether its row appears in the one prompt at all. `push` acts
# (`push-and-pr`, a reversible action); the other two ask.
for kv in push:push-and-pr docs_update:ask release:ask; do
  k="${kv%%:*}"; want="${kv##*:}"
  V="$("$POLICY" get "$k")"
  [ "$V" = "$want" ] && ok "$k still defaults to $want" \
                     || bad "$k's built-in default changed to '$V' during a settings rework"
done

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
