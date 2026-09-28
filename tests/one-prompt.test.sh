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

# --- a settable row can be answered once and never asked again ------------
# A row that recurs every run while its key stays `ask` was the mitigation-by-prose
# problem: the stop-asking command was printed AFTER the picker, so the only way to
# stop being asked was to copy a command out of the transcript. Each settable row now
# carries a save form of each answer. The danger is the other direction: a save form
# is a standing answer, and a standing answer to a gate is exactly what the
# may-never-enter list forbids. Both halves are asserted, every line prefixed
# `save rule:` so the acceptance check can name them.
awk '/^### Saving an answer as the default/{f=1;print;next} /^### /{f=0} f' "$TMP/prompt.md" > "$TMP/save.md"
NS="$(wc -l < "$TMP/save.md" | tr -d ' ')"
if [ "$NS" -gt 10 ]; then
  ok "save rule: section extracted ($NS lines)"
else
  bad "save rule: the save section did not extract — every save assertion is vacuous"
fi

tr '\n' ' ' < "$TMP/save.md" | grep -qF 'applies the chosen value to this run and runs' \
  && ok "save rule: applies to this run and runs the set command" \
  || bad "save rule: the section no longer says a save applies the value to this run AND runs the command"

# THE BINDING, IN TWO DIRECTIONS. First, every key the Phase 0b table says is
# `Settled by` a command must appear in a save command — so a row added to the table
# without a save form goes red. The stage keys are named `<stage>` in the save
# section, because one save covers all three.
missing=""
# The rows of the table headed `| Ask | Include when | Settled by |`, read whole: a
# field split on `|` would cut the stage row at its escaped `\|` alternations.
SETTLED="$(awk '/^\| Ask \| Include when \| Settled by \|/{f=1;next} f&&!/^\|/{f=0} f' "$TMP/prompt.md" \
             | grep -oE 'priest-(config|policy) set [a-z_\\|]+' \
             | sed -E 's/priest-(config|policy) set //' | tr '|' '\n' | tr -d '\\' | grep . | sort -u)"
# Self-check: the table names eight settable keys today. Reading fewer means the
# extraction broke, and the loop below would pass over nothing.
NK="$(printf '%s\n' "$SETTLED" | grep -c .)"
[ "$NK" -ge 8 ] || bad "save rule: read only $NK Settled-by keys from the Phase 0b table — the binding is vacuous"
for k in $SETTLED; do
  case "$k" in lurker|ripper|gleaner) want='set <stage>' ;; *) want="set $k " ;; esac
  grep -qF "$want" "$TMP/save.md" || missing="$missing $k"
done
# Second, each row's two answers each have their own save form. One per KEY would
# let a row lose the save form of its second answer and stay green.
for cmd in 'priest-config set auto_update never' 'priest-config set auto_update background' \
           'priest-config set <stage> <on\|off>' 'priest-config set stage_proposal off' \
           'priest-config set <stage> on' 'priest-config set <stage> off' \
           'priest-policy set push hold' 'priest-policy set push push-and-pr' \
           'priest-policy set docs_update skip' 'priest-policy set docs_update always' \
           'priest-policy set release skip' 'priest-policy set release always' \
           'priest-config set clarify_route here' 'priest-config set clarify_route forward'; do
  grep -qF -- "$cmd --repo <clone>" "$TMP/save.md" || missing="$missing [$cmd]"
done
if [ -z "$missing" ]; then
  ok "save rule: every settable key has a save command per answer"
else
  bad "save rule: missing save form(s):$missing"
fi

# L5: no standing yes to applying suggestions. The registry refuses the value (below);
# this is the prompt never offering to write it.
grep -qE 'set apply_suggestions always' "$TMP/save.md" \
  && bad "save rule: the save section writes apply_suggestions always — L5's explicit yes is pre-grantable" \
  || ok "save rule: no apply_suggestions always"

# M7: suggestions are asked about once, in Phase 3. The list does not exist at
# Phase 0b, so neither 0b table may carry a row for it — and Phase 3 must still ask.
printf '%s\n' "$SETTLED" | grep -qx apply_suggestions \
  && bad "Phase 0b table has an apply_suggestions row — 0b asks about suggestions the run has not produced" \
  || ok "Phase 0b table has no apply_suggestions row"
grep -qE '^\| Apply Phase 3 suggestions\?' "$TMP/save.md" "$TMP/prompt.md" \
  && bad "a Phase 0b table still carries the 'Apply Phase 3 suggestions?' row" \
  || ok "no Phase 0b table carries the 'Apply Phase 3 suggestions?' row"
grep -qF 'which of these should I' "$SKILL" \
  && ok "Phase 3 still asks which suggestions to apply" \
  || bad "the Phase 3 suggestions question is gone — removing the 0b row must not remove the ask"

# No save COMMAND for any subject on the may-never-enter list. The section names
# them on purpose, to say they have none, so only a `set <subject>` counts.
# `clarify_route` is the one exception, named rather than pattern-matched: it
# sets where the questions go, never their answer (SKILL.md, the list itself).
grep -iE 'priest-(config|policy) set [a-z_]*(merge|clarify|asked|inconclusive|split|destructive|approve|escalat)' "$TMP/save.md" \
  | grep -qivE 'set clarify_route (here|forward) ' \
  && bad "save rule: a never-enter subject has a save command" \
  || ok "save rule: no save command for a never-enter subject"
grep -qF 'Nothing on *What may never enter it* has a save option' "$TMP/save.md" \
  && ok "save rule: the never-enter list is stated to have no save option" \
  || bad "save rule: the section no longer says the never-enter list has no save option"

grep -q 'is `—` has no save option' "$TMP/save.md" \
  && ok "save rule: a row with no command has no save option" \
  || bad "save rule: a row settled by nothing is not stated to have no save option"

# Under the switch there is no reading to offer. The first version of the save table
# still led the stage-key row with "Accept <reading>" when the proposal was off,
# contradicting the paragraph that says priest reads nothing then.
OFFROW="$(grep -E '^\| Which stages\? .*stage_proposal=off' "$TMP/save.md")"
if [ -n "$OFFROW" ] && ! printf '%s' "$OFFROW" | grep -q 'reading'; then
  ok "save rule: with stage_proposal=off the stage row offers no reading"
else
  bad "save rule: the stage_proposal=off stage row is missing or offers priest's reading"
fi

# The stage row's R65 half is gated on the switch. Priest's reading is the one
# addition no command can make, so this prose is the only thing that turns it off.
STAGEROW="$(grep -E '^\| \*\*Which stages for this run' "$TMP/prompt.md")"
# Both halves: the R65 include test, and the claim that priest's reading is the
# default. The second was left unconditional once while the off row offered none.
printf '%s' "$STAGEROW" | grep -q 'or\*\* `stage_proposal=on`' \
  && printf '%s' "$STAGEROW" | grep -q "reading as the default when \`stage_proposal=on\`" \
  && ok "save rule: the stage row is gated on stage_proposal" \
  || bad "save rule: the stage row's R65 addition or its reading-as-default claim is not gated on stage_proposal=on"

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

for k in send apply_suggestions; do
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

# --- t3: the workflow's start-time keys, and docs/release asked once ---------
# Phase 0b writes the workflow's first-run keys through the workflow's OWN reader,
# and priest grows no proxy key for them — a proxy would be a second store for one
# answer, which is exactly the docs/release duplication fog g1 removed.
grep -qF '"$crusher_settings" set <key> <value>' "$TMP/prompt.md" \
  && ok "t3: Phase 0b writes start-time keys through the workflow's settings.sh" \
  || bad "t3: Phase 0b does not name the workflow's reader as the write path"
for k in autonomy landing_model unattended_external; do
  "$CONFIG" keys 2>/dev/null | grep -qw "$k" && bad "t3: priest-config proxies the workflow key $k"
  "$POLICY" keys 2>/dev/null | grep -qw "$k" && bad "t3: priest-policy proxies the workflow key $k"
done
ok "t3: priest-config and priest-policy carry no workflow start-time key"
# Docs and release: one store, one asking. No Phase 0b row may ask the workflow's
# deleted pair, and Phase 1 hands the answer down so the run does not re-ask.
grep -qE 'docs_update_mode|release_mode' "$TMP/prompt.md" \
  && bad "t3: a Phase 0b row still names the workflow's docs/release keys" \
  || ok "t3: no Phase 0b row duplicates a workflow docs/release question"
awk '/^## Phase 1 — Hand the task over/{f=1} /^### 2·0/{f=0} f' "$SKILL" | grep -F 'Run answers: docs=<apply|decline> release=<apply|decline>' >/dev/null \
  && ok "t3: Phase 1 hands the Phase 0b docs/release answer to the workflow" \
  || bad "t3: Phase 1 does not hand the docs/release answer down — the run would ask again"
PRE="$REPO/plugins/priest-crusher/skills/priest-crusher/references/phase-1-preamble.md"
grep -qF 'A handed answer is not asked again' "$PRE" \
  && ok "t3: the workflow's per-run pass records a handed answer instead of asking" \
  || bad "t3: the workflow does not honour a handed Run answers line"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
