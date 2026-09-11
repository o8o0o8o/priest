#!/usr/bin/env bash
# Structural regression guard for VISUAL VERIFICATION — the environment ordering,
# the never-hard-block rule, and the scoped mock/cut-corners allowance.
#
# v0.11.0 made "missing visual proof" a HARD BLOCKER in three spots and uploaded
# images via a fragile authenticated-browser user-attachments flow. v0.12.0
# reworks this: never hard-block (unreachable UI -> INCONCLUSIVE, embed failure ->
# note), mock/cut-corners to reach the REAL UI (scoped so it never replaces the
# visual observation), close Playwright sessions when done, and embed via an
# OPT-IN Cloudinary unsigned upload (cloud_name + upload_preset) instead of
# user-attachments or an assets repo.
#
# THE ORDERING THIS FILE GUARDS WAS REVERSED, and the file's name predates that.
# v0.12.0 established "verify on local dev first, then preview", which is what this
# file was built for and named after. `43347a1` ("update visual verification rules —
# prioritize deployed environments") replaced rule 9 with its opposite:
#
#   -  9. **Local dev first, then preview** — …
#   +  9. **Prod first, then preview, then local dev** — …
#
# That commit touched skills/priest-crusher/SKILL.md and nothing else, so the three
# assertions here kept asserting a retired policy and had been red ever since —
# unnoticed, because nothing runs plugins/priest-crusher/tests/. They now assert the rule
# actually in force. The filename is left alone deliberately: renaming it is a path
# change other work may reference, and this note is the durable way to explain why
# a file called local-dev-verify guards a prod-first rule.
#
# This pins the load-bearing literals so the rework can't silently regress.
# What it does NOT cover: runtime behavior (needs a live `/priest-crusher` run).
#
# Usage: tests/local-dev-verify.test.sh   (needs grep + the settings.sh helper)
# Exit 0 = all assertions passed.

set -uo pipefail

# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# Spec search is union-scoped: the priest-crusher spec is a spine
# (skills/priest-crusher/SKILL.md) plus skills/priest-crusher/references/*.md. $SKILL below is a
# regenerated temp concatenation of both, so the assertions in this file keep resolving
# wherever their prose lives. See tests/lib/spec.sh for the semantics.
. "$ROOT/tests/lib/spec.sh"
spec_concat_into SKILL
SPINE_ONLY="$ROOT/skills/priest-crusher/SKILL.md"   # for spine-only assertions

SETTINGS="$ROOT/hooks/settings.sh"

# Pin the settings root, or the `settings.sh get` calls below read the settings of
# whoever is running the suite. See tests/release-step.test.sh for the full argument;
# the short form is that these assertions check what the DEFAULTS are, and unpinned
# they resolve a developer's own project/global config instead.
#
# Nothing here fails on the machine this was written on, which is the point: the five
# calls below happen to ask about keys nobody has configured. That is a property of
# one developer's settings file, not of this test, and it would change silently.
#
# The trap CHAINS _spec_concat_cleanup because spec_concat_into (called above)
# registers its own EXIT trap, and a bare trap set after it would clobber that and
# leak the concatenated spec. tests/lib/spec.sh states this contract.
CRUSHER_HOME="$(mktemp -d)"; export CRUSHER_HOME
trap 'rm -rf "$CRUSHER_HOME"; _spec_concat_cleanup' EXIT

docs_concat_into README   # README.md + docs/*.md (see tests/lib/spec.sh)

PASS=0; FAIL=0

# assert_ge <file> <min-count> <fixed-string>
assert_ge() {
  local file="$1" min="$2" pat="$3"
  local n; n="$(grep -Fc -- "$pat" "$file" 2>/dev/null)"; n="${n:-0}"
  if [ "$n" -ge "$min" ]; then PASS=$((PASS+1)); else
    FAIL=$((FAIL+1)); echo "FAIL: expected >=$min of [$pat] in $(basename "$file"), got $n"; fi
}
# assert_gei <file> <min-count> <pattern>   (case-insensitive)
assert_gei() {
  local file="$1" min="$2" pat="$3"
  local n; n="$(grep -ic -- "$pat" "$file" 2>/dev/null)"; n="${n:-0}"
  if [ "$n" -ge "$min" ]; then PASS=$((PASS+1)); else
    FAIL=$((FAIL+1)); echo "FAIL: expected >=$min (ci) of [$pat] in $(basename "$file"), got $n"; fi
}
# assert_absent <file> <fixed-string>
assert_absent() {
  local file="$1" pat="$2"
  local n; n="$(grep -Fc -- "$pat" "$file" 2>/dev/null)"; n="${n:-0}"
  if [ "$n" -eq 0 ]; then PASS=$((PASS+1)); else
    FAIL=$((FAIL+1)); echo "FAIL: expected [$pat] ABSENT from $(basename "$file"), found $n"; fi
}
# assert_eq_cmd <expected> <description> <cmd...>
assert_eq_cmd() {
  local expected="$1" desc="$2"; shift 2
  local got; got="$("$@" 2>/dev/null)"
  if [ "$got" = "$expected" ]; then PASS=$((PASS+1)); else
    FAIL=$((FAIL+1)); echo "FAIL: $desc — expected [$expected], got [$got]"; fi
}

# --- AC1/AC2/AC8: the three v0.11.0 visual-proof HARD BLOCKS are gone ---
assert_absent "$SKILL" "the user chose blocking over silent degradation"
assert_absent "$SKILL" "this becomes a Phase 5 hard blocker"
# Only the 3 unrelated "hard blocker" mentions may remain (frontmatter, component
# preflight, bot-push fail-open) — none tied to visual proof. Guard the count.
hb="$(grep -c "hard blocker" "$SKILL" 2>/dev/null)"; hb="${hb:-0}"
if [ "$hb" -le 3 ]; then PASS=$((PASS+1)); else
  FAIL=$((FAIL+1)); echo "FAIL: expected <=3 'hard blocker' mentions (unrelated only), got $hb"; fi
# and the embedding step must explicitly never block
assert_ge "$SKILL" 1 "nothing in this step ever blocks the run"

# --- AC3 / rule 9: prod first, then preview, then local dev (AC contract + Phase 3) ---
# Two assertions with different jobs, and the split matters.
#
# The SECOND is the rule-9 detector: the literal, exact, once. Delete rule 9 from
# the spec and this is what fires.
#
# The FIRST guards the deployed-first FRAMING across the whole AC contract, not
# rule 9 alone. `deployed environments` appears three times — rules 8, 9 and the
# before/after rule — so the floor is 3 rather than 2 deliberately: at 2 it would
# survive rule 9's deletion (3 - 1 = 2) and guard nothing. The cost of 3 is that a
# rewording of rule 8 or the before/after rule fails it too. That is intended. A
# partial revert to local-dev-first would erode those mentions first, and it should
# be shown to a human rather than absorbed.
#
# assert_ge, not assert_gei: the retired assertion needed the case-insensitive
# helper because "local dev first" appeared in varying case. This phrase occurs in
# exactly one case, and assert_ge greps -F (fixed string) rather than -i (regex).
assert_ge "$SKILL" 3 "deployed environments"
assert_ge "$SKILL" 1 "Prod first, then preview, then local dev"

# --- AC4 / rule 8: mock/cut-corners scoped to reaching the REAL UI ---
assert_ge "$SKILL" 1 "mock/seed data or cut corners to reach the *real* UI"
assert_ge "$SKILL" 1 "may NEVER stand in *for* the visual observation"
assert_ge "$SKILL" 1 "data-dependent"

# --- AC5 / R4: dev-server reuse-or-improvise-else-surface + retained no-auto rule ---
assert_ge "$SKILL" 1 "reuse-or-improvise-else-surface"
assert_ge "$SKILL" 1 "auto-start the project's long-running dev server"
assert_ge "$SKILL" 1 "disposable render"

# --- AC6 / R5: close Playwright sessions when done ---
assert_ge "$SKILL" 2 "browser_close"

# --- AC7 / R6: Cloudinary REPLACES the GitHub assets-repo AND user-attachments everywhere ---
assert_absent "$SKILL" "user-attachments"
assert_absent "$SKILL" "raw.githubusercontent"
assert_absent "$SKILL" "visual_assets_repo"
assert_absent "$SKILL" "visual_assets_visibility"
assert_absent "$SKILL" "member-only blob-view links"
assert_ge "$SKILL" 1 "api.cloudinary.com"

# --- AC11/AC14: single inline embed via Cloudinary secure_url (public + private) ---
assert_ge "$SKILL" 1 "cloudinary_cloud_name"
assert_ge "$SKILL" 1 "cloudinary_upload_preset"
assert_ge "$SKILL" 1 "secure_url"
assert_ge "$SKILL" 1 "unsigned"

# --- AC15: embedding failure modes fall back to a note, never a STOP ---
assert_ge "$SKILL" 1 "fall back to a note, NEVER a STOP"
assert_ge "$SKILL" 1 "no secure_url"

# --- Rule 10: before/after REQUIRED for done + temp-wiring + mandatory cleanup ---
assert_ge "$SKILL" 1 "REQUIRED to call a visual change done"
assert_ge "$SKILL" 1 "ALWAYS clean up after yourself"
assert_ge "$SKILL" 1 "Temp-scaffold cleanup check"
assert_ge "$SKILL" 1 "Genuinely impossible"
# before/after proof is a first-class REQUIRED AC row, enforced by the self-check
assert_ge "$SKILL" 1 "explicit acceptance-criterion row"
assert_ge "$SKILL" 1 "before/after-capture-and-confirm row"

# --- AC17/AC18 / R9: per-project consent, on by default, gated ---
assert_ge "$SKILL" 1 "Visual-assets consent check"
assert_ge "$SKILL" 1 "visual_assets_enabled"
assert_ge "$SKILL" 1 "Consent gate"

# --- AC10/AC16: settings keys are first-class (defaults + discoverable) ---
# The key shipped as `false` and was later flipped to `true` in hooks/settings.sh,
# which settings.test.sh asserts. This assertion still read `false` and had been
# failing; it is corrected here rather than left red. The flip itself has no
# changelog entry, so treat the current code as the authority, not the history.
assert_eq_cmd "true" "visual_assets_enabled default"    bash "$SETTINGS" get visual_assets_enabled
assert_eq_cmd "idy02pku"   "cloudinary_cloud_name default (bundled)"    bash "$SETTINGS" get cloudinary_cloud_name
assert_eq_cmd "ml_default" "cloudinary_upload_preset default (bundled)" bash "$SETTINGS" get cloudinary_upload_preset
va_hit="$(bash "$SETTINGS" keys 2>/dev/null | grep -c '^visual_assets_')"; va_hit="${va_hit:-0}"
cl_hit="$(bash "$SETTINGS" keys 2>/dev/null | grep -c '^cloudinary_')"; cl_hit="${cl_hit:-0}"
if [ "$va_hit" -eq 1 ] && [ "$cl_hit" -eq 2 ]; then PASS=$((PASS+1)); else
  FAIL=$((FAIL+1)); echo "FAIL: expected 1 visual_assets_* + 2 cloudinary_* keys, got $va_hit / $cl_hit"; fi

# --- README documents the feature ---
assert_ge "$README" 1 "visual_assets_enabled"

echo "----------------------------------------"
echo "local-dev-verify: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
