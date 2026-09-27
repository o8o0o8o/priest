#!/usr/bin/env bash
# plugin-test-isolation.test.sh — no plugin test may read the developer's own settings.
#
# WHY THIS EXISTS. `plugins/priest-crusher/hooks/settings.sh` merges two files over its
# built-in defaults:
#
#     ${CRUSHER_HOME:-$HOME/.claude}/priest-crusher/<project-key>/settings.json   PROJECT
#     ${CRUSHER_HOME:-$HOME/.claude}/priest-crusher/settings.json                 GLOBAL
#
# A plugin test that runs it without pinning `CRUSHER_HOME`, `CRUSHER_SETTINGS_FILE`
# or `CRUSHER_GLOBAL_SETTINGS_FILE` therefore asserts against whatever the person
# running the suite happens to have configured. Measured: with a project file setting
# `release_mode: always`, `plugins/priest-crusher/tests/release-step.test.sh` reported
# `325 passed, 2 failed` — two assertions about what the DEFAULT is, reading a value
# no default produces.
#
# **The red direction is the harmless one, and that is the point of this sweep.** The
# same unpinned read makes a test PASS whenever a developer's config happens to agree
# with the expected default — so a genuine regression in `settings.sh`'s defaults is
# invisible on any configured machine, and nothing announces it. Two files here were
# green at the moment this was written purely because nobody had set the keys they
# assert on.
#
# WHAT IT ASSERTS, in three parts that do different jobs:
#
#   0. A RATCHET — every file that MENTIONS settings.sh is either in the swept set or
#      declared below as non-invoking, with a reason. This exists because `invokes()`
#      gates both layers beneath it, so a file it fails to match is checked by nothing
#      AND reports nothing. That matcher was widened three times for shapes nobody
#      predicted, and Gate B then found two more.
#
#      **What it does NOT close, stated because an earlier version of this comment
#      claimed otherwise.** The ratchet keys on the literal string `settings.sh`, so a
#      file that never spells it contiguously escapes — `BASE="$ROOT/hooks/settings"`
#      then `bash "${BASE}.sh" get x` is a real invocation with no mention, and it is
#      swept by nothing. Measured, not hypothesised: a fixture in that shape appears on
#      no line of this test's output. It is not closable by a wider grep either, since a
#      path can always be assembled from more pieces.
#
#      So the honest statement of what part 0 buys, counted rather than summarised: of
#      the two shapes Gate B demonstrated it catches ONE — `source "$S"`, which names the
#      file — and misses the other, which does not. More usefully, it catches every shape
#      that names the file, and every file in the real corpus names it. The concatenation
#      shape remains covered by no part of this test.
#
#      That distinction is laboured because a previous attempt at this same paragraph
#      said "the two shapes", which is wrong by one and contradicted the paragraph above
#      it. A claim that names a set has to be checked against the set.
#   1. A STATIC sweep — every plugin test that executes settings.sh pins one of the
#      three variables. Fast, and it names the offending file. It is a LOCATOR, not the
#      guarantee: three review rounds each broke a previous version of it with a
#      construct the text could not tell from a real pin, and one such shape is still
#      open by construction (an export inside a function nobody calls). Whether a line
#      executes is not a property of the text, so no regex closes that.
#   2. A BEHAVIOURAL check — each invoking file is run twice, once under a clean
#      settings root and once under a poisoned one, and its output must be identical.
#      This is the layer that actually holds the criterion, because it asks the question
#      directly instead of inferring it.
#
# One assertion per file in each layer, so a repo with three unpinned files fails three
# times rather than once.
#
# COST: layer 2 runs every invoking plugin test twice, which measured ~17s against ~1s
# for the static layer alone. That is real and it is the price of an answer that is not
# a guess about bash semantics; it is a few percent of a full suite run. If it ever
# becomes the reason someone skips the suite, cut the *corpus* (run layer 2 only for
# files layer 1 cannot clear) rather than deleting the layer — the static half is the
# one that has been wrong four times.
#
# THE DISTINCTION THAT MAKES THIS TEST WORTH ANYTHING: invoking settings.sh is not the
# same as MENTIONING it. `plugins/priest-crusher/tests/docs-step.test.sh` refers to it four
# times and executes it zero times — every reference is a `grep -c` over the file's own
# text, which no environment variable can affect. A sweep keyed to the string
# `settings.sh` reports that file, is wrong, and has to be silenced with an exemption
# list that then hides real cases. So the sweep matches EXECUTION — the file appearing
# followed by one of its subcommands — and the "a file that only greps settings.sh is
# not flagged" assertion below holds that behaviour, with docs-step as a live fixture
# rather than a synthetic one.
#
# Usage: bash tests/plugin-test-isolation.test.sh

set -uo pipefail

export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"
# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TESTDIR="${PLUGIN_TESTDIR:-$HERE/../plugins/priest-crusher/tests}"

pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

[ -d "$TESTDIR" ] || { bad "no plugin test directory at $TESTDIR"; printf '\n%d passed, %d failed\n' "$pass" "$fail"; exit 1; }

# --- the two primitives, defined once and reused by the fixtures below ----
#
# `invokes` matches settings.sh in COMMAND position, and does it in two passes because
# one is not enough. The obvious pattern — `bash` followed by a literal path or the
# name `$SETTINGS` — misses `plugins/priest-crusher/tests/settings.test.sh`, which assigns
#     SH="$(cd ... /hooks && pwd)/settings.sh"
# and then runs `bash "$SH"`. Hardcoding the variable name would make this sweep depend
# on every test author choosing the same one, and the file that breaks that assumption
# is already in the tree. So: read the variable names OUT of the file's own
# assignments, then look for those being run.
#
# Neither pass matches `grep -c ... "$SETTINGS"`, where the file is an operand rather
# than the program — see the discrimination test at the bottom.
#
# A third form has to be covered even though nothing uses it yet: `settings.sh` is
# MODE 0755, so `"$SETTINGS" get x` runs it with no `bash` in front. Keying on `bash`
# would miss that, and missing it is silent — the file simply drops out of the swept
# set and reports nothing, which is worse than a false positive. So the test is
# "settings.sh, or a variable holding it, followed by one of its SUBCOMMANDS". That
# is also what separates a call from a `grep -c … "$SETTINGS"`, where the path is the
# last word on the line and no subcommand follows.
SUBCMDS='path|get|present|set|all|init|keys|schema-status|unasked|reset'
#
# Comments are stripped first, for the same reason `pins()` strips them: a call that
# lives only in a comment is not a call. A removed invocation left as a historical note,
# beside an assignment the file still uses for grepping, is an ordinary shape — it is
# `docs-step.test.sh` with one line of history added — and matching it swept a file that
# reads nothing, then reported it as unpinned.
# WHOLE-LINE comments only, and this is a correctness fix rather than a tidy-up.
#
# `sed 's/#.*$//'` truncates at the FIRST `#` on a line, quoted or not. A real call line
# containing one — `run "$SH" get 'a#b'` — was cut before the call, dropped out of every
# sweep below, and the file read as clean. That is a false NEGATIVE in a guard: the sweep
# says "nothing to see" about a line it never looked at.
#
# Blanking only lines whose first non-space character is `#` cannot do that. It also
# cannot strip a trailing comment, so a fake call written in one would now MATCH — a
# false positive, which fails loudly and is the direction a guard should err in. Full
# quote-aware stripping needs a shell parser, which sed is not, and pretending otherwise
# is how the original got here.
#
# `s/^[[:space:]]*#.*$//` blanks the line rather than deleting it, so line numbers below
# still refer to the real file.
strip_comments() { sed 's/^[[:space:]]*#.*$//' "$1"; }

invokes() {
  local f="$1" body vars v
  body="$(strip_comments "$f")"
  # 1. a literal path, run directly or through bash
  grep -qE "settings\.sh\"?[[:space:]]+($SUBCMDS)\b" <<<"$body" && return 0
  # 2. any variable this file assigns a settings.sh path to, then runs. Read out of the
  #    file's own assignments rather than hardcoded: tests/settings.test.sh calls it
  #    "$SH", and a sweep that only knew "$SETTINGS" silently skipped that whole file.
  vars="$(grep -oE '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*=[^=]*settings\.sh' <<<"$body" \
          | sed -E 's/^[[:space:]]*([A-Za-z_][A-Za-z0-9_]*)=.*/\1/' | sort -u)"
  for v in $vars; do
    grep -qE "\\\$\{?$v\}?\"?[[:space:]]+($SUBCMDS)\b" <<<"$body" && return 0
  done
  return 1
}

# A pin must be an ASSIGNMENT, not a mention. Both placements are legitimate — exported
# once near the top, or prefixed per call as tests/settings.test.sh does inside a
# command substitution — so this does not care where the assignment sits, only that one
# exists.
#
# It cares because the bare-substring version was WRONG, and wrong in the direction that
# does not announce itself. Every file that pins also *explains* the pin, and those
# comments name the variable — release-step.test.sh mentions CRUSHER_HOME eight times in
# prose around a single export. A file whose export line was deleted while its comment
# survived — the realistic shape of an accidental regression — still matched, and the
# sweep reported "pins a settings root" about a file that pins nothing.
#
# Gate A caught this by deleting only the export line and keeping the comment. The
# negative control that had passed earlier used `grep -v CRUSHER_HOME`, which removed
# the prose too and so could never have shown the gap: the control was shaped to the
# fix rather than to the failure. The "a comment naming the pin variables is not
# mistaken for a pin" assertion at the bottom holds it permanently instead.
#
# Comments are stripped before matching, so a `#`-prefixed line naming the variable
# cannot satisfy this however it is written.
VARS='CRUSHER_HOME|CRUSHER_SETTINGS_FILE|CRUSHER_GLOBAL_SETTINGS_FILE'

# AC2 is about INVOCATIONS, not files, and the distinction is not pedantic: a file can
# hold a perfectly real assignment that covers none of its settings.sh calls.
# `release-step.test.sh` is that file — it has carried `CRUSHER_HOME="$tmp/…"` at :904,
# :918 and :924 since long before this change, each scoped to one `record-outcome.sh`
# subshell, none of them reaching the settings.sh calls at :833-836. "Does the file
# mention an assignment somewhere" answers yes for it whether or not those calls are
# pinned at all.
#
# So a call counts as pinned two ways, matching how the corpus actually pins:
#   - the file EXPORTS one of the variables, which covers every call in it; or
#   - the invocation's own line carries the assignment as a command prefix, which is
#     what tests/settings.test.sh does inside each command substitution.
# Anything else — an assignment in some unrelated subshell — is not a pin for this call.
#
# Comments are stripped first, because every file that pins also explains the pin in
# prose that names the variable. Gate A found the bare-substring version reporting
# "pins a settings root" for a file whose export line had been deleted and whose
# comment survived, which is the realistic shape of an accidental regression.
# The export must be at TOP LEVEL and must come BEFORE the first call, because an
# `export` is not a property of a file, it is a statement that runs at a point in time.
# A file ending with `export CRUSHER_HOME=…` after its settings.sh call reads as pinned
# to any whole-file check while being completely unpinned when it actually runs; so does
# one whose export sits inside a function nobody invokes.
#
# Column 0 catches the first of those and NOT the second, and the difference is worth
# being precise about because an earlier version of this comment claimed otherwise. An
# unindented one-line function body satisfies "starts at column 0", so a dead-code
# export still reads as a pin here. That is not a gap a better regex closes — whether a
# line executes is not a property of the text — and the behavioural layer at the bottom
# is what actually covers it.
#
# Line numbers survive the comment strip because `strip_comments` blanks content without
# deleting lines, so these numbers still refer to the real file.
# The line may carry any number of statements before the export — gate-b-loop.test.sh
# writes `CRUSHER_HOME=…; mkdir -p …; export CRUSHER_HOME`, three of them — so the only
# structural requirement is that the LINE begins at column 0.
first_export_line() {
  grep -nE "^([^[:space:]].*[[:space:];])?export[[:space:]]+($VARS)\b" \
    <(strip_comments "$1") | head -1 | cut -d: -f1
}

# ONE definition of "this line is a settings.sh call", used by every check that needs it.
# It was two byte-identical copies, and the copies were a live drift surface rather than
# a tidiness problem: this pattern has already been widened twice — once for variables
# named something other than $SETTINGS, once for execution without a `bash` prefix — and
# a third widening landing in one copy would make the ordering check and the inline-pin
# check disagree about which lines are calls, silently, in the accepting direction.
CALL_RE="(settings\.sh\"?|\\\$\{?[A-Za-z_][A-Za-z0-9_]*\}?\"?)[[:space:]]+($SUBCMDS)\b"

# Process substitution rather than `sed … | grep`: under this file's `set -o pipefail`,
# a `grep -q` that exits at the first match SIGPIPEs sed, pipefail then returns sed's
# 141, and a SUCCESSFUL match reads as failure — position-dependently, so some files
# report correctly and others do not.
call_lines() { grep -nE "$CALL_RE" <(strip_comments "$1"); }

first_call_line() { call_lines "$1" | head -1 | cut -d: -f1; }

exports_a_pin() {
  local e c
  e="$(first_export_line "$1")"; c="$(first_call_line "$1")"
  [ -n "$e" ] && [ -n "$c" ] && [ "$e" -lt "$c" ]
}

# Every invocation line must carry its own assignment. `|| true` because `grep -v` exits
# 1 when it filters everything out, which here means "all calls pinned" — the good case.
unpinned_call_lines() { call_lines "$1" | grep -vE "($VARS)=" || true; }

pins() {
  local f="$1"
  exports_a_pin "$f" && return 0
  # No file-wide export, so every call must pin inline. The call count is checked
  # rather than assumed: with no calls at all, `unpinned_call_lines` is empty and the
  # emptiness test alone would answer "all calls pinned" for a file that pins nothing.
  # An earlier version left that as a comment claiming the guard existed, and the
  # docs-step check had to be moved off this function when it turned out not to.
  [ -n "$(call_lines "$f")" ] || return 1
  [ -z "$(unpinned_call_lines "$f")" ]
}

# --- the ratchet: nothing may leave the swept set silently -----------------
#
# `invokes()` gates BOTH layers — a file it does not match is checked by nothing and
# reports nothing, which is the worst failure this file has, because there is no line to
# notice. It has already been widened three times for shapes nobody anticipated ($SH
# instead of $SETTINGS; execution with no `bash`; a call in a comment), and Gate B then
# found two more: a path built by concatenation (`BASE=…/settings; S="${BASE}.sh"`, so no
# line contains the literal `settings.sh` beside the variable) and `source "$S"`, which
# executes the file with no subcommand token after it.
#
# Enumerating shapes is the losing game this file already walked away from once. So this
# does not try. Instead: **every file that mentions settings.sh at all must either be in
# the swept set, or be DECLARED here as non-invoking with a reason.** Any future shape
# that NAMES the file lands in neither bucket and fails loudly.
#
# The bound is the word "names", and it is not a formality: the concatenation shape above
# never spells `settings.sh` contiguously, so it slips this check too — measured, and
# recorded in the header. Widening the grep does not help, because a path can always be
# built from more pieces. What this buys is that omissions become failures for every
# shape that mentions the file, which is all of them today.
#
# It fails in both directions, like tests/plugin-knowledge.test.sh (deleted): an undeclared,
# unswept file means a call escaped, and a declared file that no longer mentions
# settings.sh means the entry is stale and should be pruned.
declare -a NON_INVOKING=(
  # <basename>|<why it mentions settings.sh without running it>
  "docs-step.test.sh|four grep -c reads over the file's own text; zero executions"
  "analyzer-delta.test.sh|two prose comments citing settings.sh line numbers; zero executions"
  # These two name settings.sh in a comment explaining why they PIN CRUSHER_HOME:
  # record-outcome.sh reads `outcome_ledger` through settings.sh, so an unpinned
  # run of either file would resolve the developer's own ~/.claude and pass or
  # fail on a file that is not in the repo. They set the variable; they never run
  # the script.
  "record-outcome.test.sh|one prose comment naming settings.sh as the reason CRUSHER_HOME is pinned; zero executions"
  "metrics-integration.test.sh|one prose comment naming settings.sh as the reason CRUSHER_HOME is pinned; zero executions"
)

for f in "$TESTDIR"/*.test.sh; do
  [ -f "$f" ] || continue
  grep -q 'settings\.sh' "$f" || continue
  base="$(basename "$f")"
  invokes "$f" && continue
  declared=""
  for entry in "${NON_INVOKING[@]}"; do
    [ "${entry%%|*}" = "$base" ] && declared="${entry#*|}" && break
  done
  if [ -n "$declared" ]; then
    ok "$base mentions settings.sh but does not run it — declared: $declared"
  else
    bad "$base mentions settings.sh, is NOT in the swept set, and is NOT declared non-invoking — either it invokes in a shape invokes() misses (and is checked by nothing) or it needs a declaration"
  fi
done

# The stale half: a declaration for a file that no longer mentions settings.sh, or that
# now invokes it, is a lie the next reader would trust.
#
# Only meaningful against the REAL corpus, which is what the list describes. Under a
# PLUGIN_TESTDIR override — how every negative control in this file runs — a declaration
# for a file that fixture directory simply does not contain is not stale, it is
# out of scope, and reporting it would put a spurious failure in every control's output.
if [ "$TESTDIR" = "$HERE/../plugins/priest-crusher/tests" ]; then
for entry in "${NON_INVOKING[@]}"; do
  base="${entry%%|*}"
  if [ ! -f "$TESTDIR/$base" ]; then
    bad "declared non-invoking but no such file: $base — prune the entry"
  elif ! grep -q 'settings\.sh' "$TESTDIR/$base"; then
    bad "declared non-invoking but $base no longer mentions settings.sh — prune the entry"
  elif invokes "$TESTDIR/$base"; then
    bad "declared non-invoking but $base now INVOKES settings.sh — remove the declaration so it is swept"
  fi
done
fi

# --- self-check: the invocation matcher must actually match something ------
# Every assertion below is a no-op if `invokes` matches nothing — a sweep over an empty
# set passes silently and reports the same "ok" as a clean repo. Assert the corpus is
# non-empty first, exactly as tests/flow-drift.test.sh (deleted) did for its extraction.
n_invoking=0
for f in "$TESTDIR"/*.test.sh; do
  [ -f "$f" ] || continue
  invokes "$f" && n_invoking=$((n_invoking+1))
done
if [ "$n_invoking" -gt 0 ]; then
  ok "self-check: the invocation matcher found $n_invoking plugin test file(s) that run settings.sh"
else
  bad "self-check: no plugin test appears to invoke settings.sh — the matcher is stale and every check below is vacuous"
  printf '\n%d passed, %d failed\n' "$pass" "$fail"; exit 1
fi

# --- the sweep: one assertion per invoking file ---------------------------
for f in "$TESTDIR"/*.test.sh; do
  [ -f "$f" ] || continue
  invokes "$f" || continue
  base="$(basename "$f")"
  if pins "$f"; then
    ok "$base pins a settings root"
  else
    bad "$base runs hooks/settings.sh without pinning CRUSHER_HOME / CRUSHER_SETTINGS_FILE / CRUSHER_GLOBAL_SETTINGS_FILE — it reads the developer's own config"
  fi
done

# --- the discrimination, held as a test rather than asserted in a comment --
# A file that only greps settings.sh must NOT be swept, or the sweep needs an
# exemption list and an exemption list is where real cases go to hide.
GREPPER="$TESTDIR/docs-step.test.sh"
if [ ! -f "$GREPPER" ]; then
  bad "fixture missing: expected $GREPPER as the grep-only case"
elif exports_a_pin "$GREPPER"; then
  bad "fixture no longer discriminating: docs-step.test.sh now pins, so it cannot show that a grep-only file is left alone"
elif invokes "$GREPPER"; then
  bad "the matcher counts a grep-only file as an invocation — docs-step.test.sh executes settings.sh zero times, and flagging it would force an exemption list"
else
  ok "a file that only greps settings.sh is not flagged (docs-step.test.sh: unpinned, and correctly ignored)"
fi

# Scratch dir for the synthetic fixtures below — the corpus cannot express these shapes,
# because every real file is correct. Created here rather than at the first use further
# down, since two separate groups now need it.
SYNTH="$(mktemp -d)"; trap 'rm -rf "$SYNTH"' EXIT

# The same discrimination for a call that exists only in a COMMENT. `invokes()` used to
# grep the raw file while `pins()` stripped comments, so the two disagreed about what a
# call is — and a file with a removed invocation left as a note, beside an assignment it
# still uses for grepping, was swept and then reported as unpinned while reading nothing.
# Worth its own fixture rather than folding into the docs-step case: that one has no
# invocation text at all, and this one does.
cat > "$SYNTH/commented-out.test.sh" <<'SYNTH_EOF'
#!/usr/bin/env bash
SETTINGS="$ROOT/hooks/settings.sh"
# This used to be: v="$(bash "$SETTINGS" get release_mode)" -- removed, we grep instead.
n="$(grep -c release_mode "$SETTINGS")"
SYNTH_EOF

if invokes "$SYNTH/commented-out.test.sh"; then
  bad "a call appearing only in a comment counted as an invocation — the file would be reported unpinned while reading nothing"
else
  ok "a settings.sh call that survives only in a comment is not counted as an invocation"
fi

# --- a mention is not a pin, held as a test -------------------------------
# Gate A found the first version of `pins()` reporting "pins a settings root" for a file
# whose export line had been deleted but whose explanatory comment survived — and every
# file that pins does carry such a comment, so this is the realistic shape of an
# accidental regression rather than a contrived one. Two synthetic files, because the
# corpus cannot express the case: the real files all pin correctly.
cat > "$SYNTH/comment-only.test.sh" <<'SYNTH_EOF'
#!/usr/bin/env bash
# This file used to pin CRUSHER_HOME, and CRUSHER_HOME is named here several times.
# CRUSHER_HOME=/somewhere would even appear in prose. The export line, however, is gone.
S="$ROOT/hooks/settings.sh"
v="$(bash "$S" get release_mode)"
SYNTH_EOF

cat > "$SYNTH/inline-pinned.test.sh" <<'SYNTH_EOF'
#!/usr/bin/env bash
S="$ROOT/hooks/settings.sh"
v="$(CRUSHER_SETTINGS_FILE="$T/x.json" bash "$S" get release_mode)"
SYNTH_EOF

if pins "$SYNTH/comment-only.test.sh"; then
  bad "a file that only MENTIONS the pin variables counts as pinned — the check is matching prose, not an assignment"
else
  ok "a comment naming the pin variables is not mistaken for a pin"
fi

# The other direction, so the fix above cannot be "reject everything": a per-call prefix
# with no file-wide export is how tests/settings.test.sh pins, and must still count.
if pins "$SYNTH/inline-pinned.test.sh"; then
  ok "an inline per-call assignment counts as a pin, with no file-wide export"
else
  bad "an inline per-call pin was rejected — this is how tests/settings.test.sh pins and it is legitimate"
fi

# An export is a statement, not a property of a file: one that runs AFTER the call it is
# supposed to cover pins nothing. A whole-file check cannot see that, and reports the
# file as safe while it reads the developer's real settings at runtime.
cat > "$SYNTH/export-too-late.test.sh" <<'SYNTH_EOF'
#!/usr/bin/env bash
S="$ROOT/hooks/settings.sh"
v="$(bash "$S" get release_mode)"
export CRUSHER_HOME=/tmp/too-late
SYNTH_EOF

if pins "$SYNTH/export-too-late.test.sh"; then
  bad "an export placed AFTER the invocation counted as a pin — it does not run until the call is over"
else
  ok "an export that runs after the call it should cover is not accepted as a pin"
fi

# The static check's known limit is stated in the header, not asserted here. An earlier
# version of this file did assert it — with `ok` in BOTH branches, which is a test that
# cannot fail, in a file whose entire history is assertions that could not fail. It
# inflated the pass count with a sentence. The limit is real (an export inside a
# never-called function satisfies every textual rule and sets nothing at runtime), and
# what covers it is the behavioural layer below, whose assertion on this exact shape CAN
# fail — which is the one worth counting.

# --- the behavioural check, which is the one that actually holds AC2 ------
#
# Everything above is STATIC, and static analysis of bash keeps losing to bash. Three
# rounds of review each broke the previous shape of `pins()` with a construct the text
# could not distinguish from a real pin: a comment naming the variable; an assignment
# in an unrelated subshell; an `export` placed after the call. Gate A then found two
# more — an export inside a function nobody calls, and one inside a subshell, both
# textually before the invocation. Each fix was correct and each left the next shape
# open, because "is this export reached at runtime?" is not a question about text.
#
# So stop asking it. Run each file twice — once under a clean settings root, once under
# a POISONED one where every key settings.sh knows about is set to something it is not —
# and require the output to be identical. A file that reads ambient settings anywhere,
# by any construct, in a function or a subshell or a sourced helper, produces different
# output. One that is genuinely isolated cannot.
#
# The static sweep is kept because it is fast and it names the offending line, which
# this cannot. This is the check that makes the guarantee true.
printf '\n' >&2
CLEAN_ROOT="$(mktemp -d)"; POISON_ROOT="$(mktemp -d)"
trap 'rm -rf "$SYNTH" "$CLEAN_ROOT" "$POISON_ROOT"' EXIT
mkdir -p "$POISON_ROOT/priest-crusher"

SETTINGS_SH="$TESTDIR/../hooks/settings.sh"
# Built FROM the defaults rather than hand-listed, so a key added to settings.sh later
# is poisoned automatically instead of quietly escaping this check.
CRUSHER_HOME="$CLEAN_ROOT" bash "$SETTINGS_SH" all 2>/dev/null \
  | jq 'with_entries(select(.key | startswith("--") | not))
        | with_entries(.value |= (
            if type=="boolean" then (.|not)
            elif type=="number" then (.+1)
            else "ZZ-poison" end))' > "$POISON_ROOT/priest-crusher/settings.json" 2>/dev/null

# CONTROL: the poison must actually be reachable. If settings.sh does not resolve a
# poisoned value under this root, every comparison below is between two identical clean
# runs and passes while testing nothing — the vacuous-pass shape this whole file exists
# to prevent.
poisoned_value="$(CRUSHER_HOME="$POISON_ROOT" bash "$SETTINGS_SH" get preview_wait_mode 2>/dev/null)"
if [ "$poisoned_value" = "ZZ-poison" ]; then
  ok "control: the poisoned settings root is live (preview_wait_mode resolves to ZZ-poison)"
else
  bad "control: the poisoned root does not resolve — got [$poisoned_value], so every isolation check below would be vacuous"
fi

# Two things legitimately differ between any two runs of the same file, and neither is
# an ambient leak. Normalised NARROWLY, because every pattern added here is a place a
# real difference could hide:
#   1. the run's own mktemp path;
#   2. the project-key hash settings.sh derives FROM that path — `settings.test.sh`
#      builds a fake repo inside its temp dir, so the key changes when the dir does.
# A genuine leak shows up as a changed VALUE (a poisoned `ZZ-poison` where a default
# belongs) or as a PASS turning into a FAIL. Neither is touched by these two rules.
norm() {
  sed -E -e 's#(/private)?(/var/folders/[^ ]*/T|/tmp)/tmp\.[A-Za-z0-9]+#TMPDIR#g' \
         -e 's#repo-[0-9a-f]{8,}#repo-KEY#g'
}

for f in "$TESTDIR"/*.test.sh; do
  [ -f "$f" ] || continue
  invokes "$f" || continue
  base="$(basename "$f")"
  clean_out="$(CRUSHER_HOME="$CLEAN_ROOT"  bash "$f" 2>&1)"
  poison_out="$(CRUSHER_HOME="$POISON_ROOT" bash "$f" 2>&1)"
  if [ "$(printf '%s' "$clean_out" | norm)" = "$(printf '%s' "$poison_out" | norm)" ]; then
    ok "$base behaves identically under a poisoned settings root"
  else
    bad "$base CHANGES BEHAVIOUR when the ambient settings are poisoned — it is reading them: $(diff <(printf '%s' "$clean_out" | norm) <(printf '%s' "$poison_out" | norm) | grep -m1 '^[<>]')"
  fi
done

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
