#!/usr/bin/env bash
# security-review.test.sh — the security station is wired in, and is read-only.
#
# WHY THIS FILE EXISTS. Phase 4 of the spine has always graded a finding as
# round-costing if it "is a security/data-loss path" — arm (c) of its
# non-negotiable test. But the reviewer's dimensions are Correctness, Bugs,
# Regressions, Edge cases, Complexity, Consistency, Comments, and **none of them
# looks for a security defect**. Arm (c) was a grading rule waiting on findings
# that no station produced, so security reached the pipeline only as a severity
# qualifier on a bug someone happened to notice.
#
# `priest-crusher-security-review` is that station. What this file pins is not its
# prose — a checklist test over a checklist is a second copy of it — but the two
# properties whose failure is SILENT:
#
#   1. THE WIRING. A station the spine does not name is never invoked, and
#      nothing else would notice: the run passes, the gate goes green, and the
#      only symptom is that no security finding is ever raised. That is
#      indistinguishable from a codebase with no security defects.
#   2. THE SAFETY PROPERTIES. It must stay read-only, and it must not instruct
#      anyone to write a working exploit. Both are one careless edit away, and
#      both are worse than the gap they would be filling.
#
# It also pins that `gates.code_review.security` stays ADDITIVE against the
# schema priest validates, because a field that breaks validation on in-flight
# runs would be a regression paid by runs that predate it.
#
# Usage: tests/security-review.test.sh   (needs jq for the schema assertion)
# Exit 0 = all assertions passed. Exit 77 = skipped.

set -uo pipefail

# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PRIEST="$(cd "$ROOT/../.." && pwd)"
SKILL="$ROOT/skills/priest-crusher-security-review/SKILL.md"
SPINE="$ROOT/skills/priest-crusher/SKILL.md"
SCHEMA_DOC="$ROOT/skills/priest-crusher/references/state-schema.md"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  PASS  %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  FAIL  %s\n' "$1"; }

# ------------------------------------------------------------------ 1. the file
if [ -f "$SKILL" ]; then ok "the skill exists at skills/priest-crusher-security-review/"
else
  bad "skills/priest-crusher-security-review/SKILL.md is missing — the station the spine names does not exist"
  printf '\nSUMMARY: %d passed, %d failed\n' "$PASS" "$FAIL"; exit 1
fi

# The frontmatter `name` is what the Skill tool resolves. A mismatch between the
# directory and the declared name loads nothing, with no error.
_name="$(sed -n 's/^name: *//p' "$SKILL" | head -1)"
if [ "$_name" = "priest-crusher-security-review" ]; then ok "frontmatter name matches the directory"
else bad "frontmatter name is '$_name', not 'priest-crusher-security-review' — the Skill tool would not resolve it"; fi

# Under 500 lines is the documented guidance, and the reason is that a skill's
# body is a recurring per-turn cost once loaded. Printed either way; asserted,
# because this station is new and has no history of creeping yet.
_lines="$(wc -l < "$SKILL" | tr -d ' ')"
if [ "$_lines" -le 500 ]; then ok "SKILL.md is $_lines lines (guidance: under 500)"
else bad "SKILL.md is $_lines lines — over the 500-line guidance, and every line is a recurring cost"; fi

# --------------------------------------------------------------- 2. the wiring
#
# The spine must name the skill, or the station never runs. Checked as a literal
# because that is what the Skill tool is handed.
if grep -q 'priest-crusher-security-review' "$SPINE"; then ok "the spine names the security station"
else bad "the spine never names priest-crusher-security-review — the station is unreachable and nothing would report that"; fi

# It must be wired into Phase 4 specifically, not merely mentioned somewhere.
# Phase 4 is where the grading test with arm (c) lives, so a station wired
# anywhere else produces findings nothing grades.
# Same pipefail trap as the two checks below, and this range is a large one — so
# `| grep -q` here would fail on a spine that DOES name the station.
_phase4="$(awk '/^### Phase 4 — Code review/,/^### Gate B/' "$SPINE")"
case "$_phase4" in
  *priest-crusher-security-review*) ok "the station is wired into Phase 4, where arm (c) grades its findings" ;;
  *) bad "priest-crusher-security-review is not named inside Phase 4 — its findings would reach no grader" ;;
esac

# INSTALL WIRING. `install.sh` carries an explicit SKILLS=() array, so a skill
# that exists in the tree and is named by the spine is STILL unreachable in a real
# install if it is missing from that list. This assertion exists because the gap
# was real: the skill, the spine wiring and the docs were all in place while
# install.sh would have shipped without it, and the only symptom would have been
# a Skill tool that could not resolve the name the spine hands it.
_inst="$(sed -n 's/^SKILLS=(\(.*\))$/\1/p' "$ROOT/install.sh")"
case " $_inst " in
  *" priest-crusher-security-review "*) ok "install.sh installs the skill" ;;
  *) bad "priest-crusher-security-review is missing from install.sh SKILLS=() — the station would not be installed" ;;
esac

# The gate row must be required by the spine, or a skipped station is
# indistinguishable from a clean one.
if grep -q 'gates\.code_review\.security' "$SPINE"; then ok "the spine requires the gates.code_review.security row"
else bad "the spine does not require gates.code_review.security — a station that did not run reads as one that found nothing"; fi

# And it must be documented where the state shape is documented.
if grep -q 'gates\.code_review\.security' "$SCHEMA_DOC"; then ok "the field is documented in references/state-schema.md"
else bad "gates.code_review.security is undocumented in state-schema.md"; fi

# The honesty requirement: the field is NOT hook-enforced, and both the spine and
# the schema doc must say so. A field named `security` inside a `gates` object
# reads like a mechanical gate; this one is prose-trusted, and a reader who
# assumes otherwise is relying on a block that does not exist.
# NOTE ON THE SHAPE OF THESE TWO CHECKS — they match with `case`, and pipe into
# nothing. Under the `set -o pipefail` at the top of this file, `... | grep -q`
# is a trap: grep exits at the first match, the writer upstream dies of SIGPIPE
# (141), and pipefail then fails the PIPELINE even though the text was found.
#
# It is FLAKY rather than simply broken, which is what makes it worth a comment:
# whether it fires depends on whether the writer had finished before grep left,
# so a small range passes and a large one fails IN THE SAME RUN. Capturing to a
# variable first does not fix it either — `printf '%s' "$v" | grep -q` has the
# same shape and the same failure. Measured, bash 3.2.57:
#   set -uo pipefail; seq 1 100000 | grep -q '^1$'   -> 141
#   set -uo pipefail; printf '1\n'  | grep -q '^1$'   -> 0
#   set -uo pipefail; v="$(seq 1 100000)"; printf '%s' "$v" | grep -q '^1$' -> 141
# The two shapes that hold are a reader that reaches EOF (`grep -c >/dev/null`)
# and no pipe at all. This uses the second. See docs/PITFALLS.md.
_spine_sec="$(awk '/gates\.code_review\.security/,/^$/' "$SPINE")"
case "$_spine_sec" in
  *"not enforced"*|*"Not enforced"*) ok "the spine says plainly that the row is recorded, not enforced" ;;
  *) bad "the spine does not state that gates.code_review.security is unenforced — it reads as a mechanical gate" ;;
esac
_doc_sec="$(awk '/gates\.code_review\.security/,/^## /' "$SCHEMA_DOC")"
case "$_doc_sec" in
  *"recorded, not enforced"*) ok "state-schema.md says the field is recorded, not enforced" ;;
  *) bad "state-schema.md does not state that the field is unenforced" ;;
esac

# `enforce-gates.sh` must NOT read it — the hook or any gate module it sources. This
# is the other half of the same claim: if a future edit wires it into the hook, the
# docs above become false and this assertion is what says so.
if cat "$ROOT/hooks/enforce-gates.sh" "$ROOT"/hooks/lib/gates/*.sh 2>/dev/null | grep -q 'code_review\.security'; then
  bad "enforce-gates.sh now reads code_review.security — the docs claiming it is unenforced are stale"
else
  ok "enforce-gates.sh does not read the field, as the docs claim"
fi

# ----------------------------------------------------- 3. the safety properties
#
# Read-only. A reviewer that edits is not a reviewer, and under /priest-crusher it would
# be writing to the tree between the reviewed sha and the commit.
if grep -qi '^- \*\*Read-only\. No edits\.\*\*' "$SKILL"; then ok "declares itself read-only, no edits"
else bad "the skill does not declare Read-only / No edits — a reviewing station must not write"; fi

# No exploit code. The finding is for the author who will fix it, and the fix
# does not need a working weapon. This is the assertion most worth having: it is
# the one property whose loss would turn a defensive tool into an offensive one.
if grep -qi 'Never write a working exploit' "$SKILL"; then ok "forbids writing a working exploit"
else bad "the skill does not forbid writing a working exploit"; fi

# A path is required on every finding. Without it the station degrades into
# keyword-matching on scary function names, which produces findings that cost
# rounds and fix nothing — the fastest way to get a security gate switched off.
if grep -q 'A finding with no path is not a finding' "$SKILL"; then ok "requires a traced source-to-sink path on every finding"
else bad "the skill does not require a source-to-sink path — it would degrade to keyword matching"; fi

# The four required fields, because the grader reads them. `ac:` and `reachable:`
# are the reviewer's vocabulary and MUST match it, or Phase 4 grades this
# station's findings differently from the reviewer's.
for f in 'ac:' 'reachable:' 'class:' 'path:'; do
  if grep -q -- "\*\*\`$f\`\*\*" "$SKILL"; then ok "declares the required field $f"
  else bad "the required finding field $f is not declared — the Phase 4 grader reads it"; fi
done

# It must NOT restate the grading test. That test is single-sourced in
# phase-3-gates.md, and a second copy in a fresh-context reviewer is exactly how
# the two drift — the reviewer skill carries the same prohibition.
if grep -qi 'single-sourced there' "$SKILL"; then ok "defers the grading test rather than restating it"
else bad "the skill does not defer the grading test to phase-3-gates.md — a second copy will drift"; fi

# ------------------------------------------------- 4. the field stays additive
#
# An in-flight run predating the field must still validate. Checked against the
# schema priest actually reads, with the field ADDED to a real-shaped object:
# the assertion is that adding it introduces no new complaint.
if ! command -v jq >/dev/null 2>&1; then
  printf '\nSKIP: jq not on PATH — the schema assertion cannot run\n'
  printf 'SUMMARY: %d passed, %d failed\n' "$PASS" "$FAIL"
  [ "$FAIL" -eq 0 ] && exit 77 || exit 1
fi
RUNSTATE_SCHEMA="$PRIEST/lib/schema/run-state.schema.json"
if [ -f "$RUNSTATE_SCHEMA" ]; then
  _add="$(jq -r '.properties.gates.properties.code_review.additionalProperties' "$RUNSTATE_SCHEMA")"
  if [ "$_add" != "false" ]; then
    ok "gates.code_review accepts additional properties, so the row is additive (additionalProperties=$_add)"
  else
    bad "gates.code_review sets additionalProperties:false — writing .security would invalidate every run that carries it"
  fi
else
  bad "run-state schema not found at $RUNSTATE_SCHEMA — cannot prove the field is additive"
fi

printf '\nSUMMARY: %d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
