#!/usr/bin/env bash
# plugin-knowledge.test.sh — a RATCHET on how many files know the plugin by name.
#
# WHY THIS EXISTS, AND WHAT IT REPLACED.
#
# priest used to carry an adapter layer: plugin-shaped jq lived in
# adapters/<name>/, core resolved it through a setting, and `tests/progress.test.sh`
# proved the boundary by driving a STUB adapter — a module that knew nothing about
# crusher — through the unmodified driver. That seam was deleted when the layer was
# collapsed into lib/, because a swappable directory is the only thing a stub can be
# swapped into.
#
# The seam was worth something measurable, so it is worth replacing rather than
# mourning. At the moment of the collapse the numbers were:
#
#   commands WITH a stub-adapter test : 1  — and 0 of them held a `.priest/crusher/` literal
#   commands WITHOUT one              : 13 — and 13 of them did
#
# One command on the clean side is a hypothesis, not a proof (docs/RULES.md R12).
# But the mechanism is not mysterious: a failing test is what stops the cheaper
# shortcut, and reaching for the literal is always cheaper in the moment. So this
# suite keeps the property the seam was buying — *you can tell when core learns
# something new about the plugin* — and covers every command instead of one.
#
# WHAT IT ASSERTS. Each file below is DECLARED, with the reason it may know. The
# check fails in BOTH directions, which is the whole point of a ratchet:
#
#   a file with a literal that is NOT declared  -> the leak grew. Add the knowledge
#                                                  to lib/*.jq, or declare it and
#                                                  say why in one line.
#   a DECLARED file with no literal any more    -> the leak shrank. Delete the entry,
#                                                  so the list keeps describing the
#                                                  code rather than its history.
#
# The second direction is the one that makes this an instrument instead of a
# rubber stamp. An allowlist nobody prunes becomes a list of permissions, and a
# list of permissions cannot tell you the leak is closing.
#
# WHAT IT DOES NOT FLAG, AND WHY THAT IS THE POINT. The five jq modules in lib/ are
# the sanctioned home for plugin knowledge, and none of them trips this check —
# they read plugin-shaped FIELD NAMES (`expected_next_action`, `gates.code_review`)
# and never spell out a plugin PATH. So what this suite measures is precisely the
# leak worth measuring: shell files that hardcode the plugin's layout instead of
# asking a module. The first draft declared all five as exemptions; direction 2
# rejected them on the first run, which is the ratchet working before it shipped.
#
# THIS SUITE MAKES NO CLAIM THAT THE CURRENT SET IS CORRECT. It is a snapshot of a
# known leak, pinned so it cannot grow silently. docs/VISION.md V3a is the argument
# for shrinking it; this file is only the measurement.
#
# Usage: bash tests/plugin-knowledge.test.sh
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
pass=0; fail=0
ok()  { printf '  ok   %s\n' "$1"; pass=$((pass+1)); }
bad() { printf '  FAIL %s\n' "$1"; fail=$((fail+1)); }

# The literals that constitute "knowing crusher". Not a guess: each is a string
# only this plugin's layout produces.
#   .priest/crusher/               its state directory
#   crusher-resume-list.sh  its read-only run enumerator
#   plugins/crusher         the vendored fork's path
#   skill:crusher           how its workflow is invoked
LITERALS='\.priest/crusher/|crusher-resume-list\.sh|plugins/crusher|skill:crusher'

# ---------------------------------------------------------------------------
# The declaration. One line each, and the reason is not decoration — it is what
# a future reader needs in order to decide whether the entry may be removed.
# ---------------------------------------------------------------------------
# Pipe-delimited, one per line: <path>|<reason>. NOT an associative array —
# macOS ships bash 3.2, which has none, and every other table in this repo
# (PRIEST_CONFIG_KEYS is the model) is delimited text for the same reason.
#
# One line each, and the reason is not decoration: it is what a future reader
# needs in order to decide whether the entry may be removed.
DECLARED='
lib/priest-lib.sh|LEAK: plugin-root discovery, run enumeration, state-path strip, and priest_run_root/priest_state_path — the ONE place the run root is named on this side. VISION.md V3a
bin/priest-attach|LEAK: names the run-state layout in two explanatory comments only — the code resolves through priest_state_path and hardcodes no path, so this entry goes when those comments do
bin/priest-decide|LEAK: locates STATE.json by literal path
bin/priest-harvest|LEAK: reads the findings side-log by literal path
bin/priest-inquest|LEAK: locates STATE.json by literal path
bin/priest-pending|LEAK: strips the state dir out of a path for display
bin/priest-plan-summary|LEAK: default PLAN.md argument
bin/priest-prior-art|LEAK: reads parked followups by literal path
bin/priest-report|LEAK: derives the clone root from the state path
bin/priest-retro|LEAK: locates STATE.json by literal path
bin/priest-shadow|LEAK: literal path plus the plugin'"'"'s enumerator
bin/priest-contract-drift|by design: it checks priest'"'"'s claims against this plugin
bin/priest-void-floor|LEAK: reaches the enumerator directly
'

# --- extraction ------------------------------------------------------------
FOUND="$(cd "$REPO" && for f in bin/* lib/*.sh lib/*.jq; do
           [ -f "$f" ] || continue
           grep -qE "$LITERALS" "$f" 2>/dev/null && printf '%s\n' "$f"
         done | sort)"

# SELF-CHECK FIRST. A ratchet whose extraction has stopped matching compares
# empty against empty and reports agreement it never checked — the same failure
# tests/void-floor.test.sh and tests/flow-drift.test.sh each guard against.
if [ -n "$FOUND" ]; then
  ok "extraction is non-empty ($(printf '%s\n' "$FOUND" | wc -l | tr -d ' ') files), so the checks below are live"
else
  bad "extraction matched NOTHING — the literal set is stale, and every check below is vacuous"
  printf '\n%d passed, %d failed\n' "$pass" "$fail"; exit 1
fi

DECL="$(printf '%s\n' "$DECLARED" | grep -v '^$' | cut -d'|' -f1 | sort)"

# --- direction 1: the leak must not grow -----------------------------------
NEW="$(comm -23 <(printf '%s\n' "$FOUND") <(printf '%s\n' "$DECL"))"
if [ -z "$NEW" ]; then
  ok "no undeclared file knows the plugin by name"
else
  bad "these files learned about the plugin and are not declared:"
  printf '%s\n' "$NEW" | sed 's/^/         /'
  printf '       Put the knowledge in lib/*.jq, or declare it above with a reason.\n'
fi

# --- direction 2: the declaration must not go stale ------------------------
GONE="$(comm -13 <(printf '%s\n' "$FOUND") <(printf '%s\n' "$DECL"))"
if [ -z "$GONE" ]; then
  ok "every declared file still holds a literal — the list describes the code"
else
  bad "these are declared but no longer know the plugin — delete their entries:"
  printf '%s\n' "$GONE" | sed 's/^/         /'
  printf '       A list nobody prunes stops being a measurement of the leak.\n'
fi

# --- every entry carries a reason ------------------------------------------
missing_reason="$(printf '%s\n' "$DECLARED" | grep -v '^$' \
                  | awk -F'|' '$2 == "" { print $1 }' | tr '\n' ' ')"
if [ -z "$missing_reason" ]; then
  ok "every declaration states why that file may know"
else
  bad "declared with no reason:$missing_reason"
fi

# --- the count is reported, never asserted --------------------------------
# R7/R8: no threshold has a sample behind it. The number is printed so a shrink
# is visible in a diff; nothing fails on its value.
leaks=$(printf '%s\n' "$DECLARED" | grep -c '|LEAK:' | tr -d ' ')
printf '  note core files carrying plugin knowledge: %s declared, %s of them marked LEAK.\n' \
       "$(printf '%s\n' "$DECL" | wc -l | tr -d ' ')" "$leaks"
printf '       Reported, not judged — VISION.md V3a is the argument for shrinking it.\n'

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
