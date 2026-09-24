#!/usr/bin/env bash
# qa-station.test.sh — the QA stations are wired in, bounded, and read-only.
#
# WHY THIS FILE EXISTS. Every other station in the run is bounded by what Phase 1
# thought to name: `/priest-crusher-verify` runs the declared checks, Gate A
# confirms they were really executed, Phase 4 reads the diff, Gate B attacks it.
# A change that breaks the screen NEXT to the one it touched passes all four,
# because no criterion mentions that screen. `priest-crusher-qa` is the station
# that opens the app and goes looking.
#
# What this file pins is not the skill's prose — a checklist test over a checklist
# is a second copy of it — but the properties whose failure is SILENT:
#
#   1. THE WIRING, AND ITS ORDER. A station the spine does not name never runs,
#      and nothing notices: the run passes, the gates go green, and the only
#      symptom is that no QA finding is ever raised — indistinguishable from an
#      application with no regressions. The pre-handover station must also sit
#      BETWEEN Gate B and Phase 5; moved earlier it exercises a build that will
#      not ship, moved later the diff is already committed and the one window
#      where a regression costs a fix rather than a follow-up run is gone.
#   2. ONE GRADING TEST, NOT A FOURTH. Phase 4, Gate B and both QA stations grade
#      findings with the same (a)/(b)/(c) test. A station that grew its own
#      severity vocabulary would be a fourth thing to drift, and the measured cost
#      of a drifting rule in this repo is four review rounds over one marker
#      grammar living in three places.
#   3. THE EXCEPTION IS PAID FOR. A Phase-7 QA fix commits after the PR is open,
#      which is Exception 4 to the single-commit rule. It is permitted ONLY
#      because it re-passes the full ladder first. A ladder that quietly lost a
#      rung would ship an un-re-reviewed commit and the run would still look
#      green.
#   4. IT IS BOUNDED. The Phase-7 loop waits on an external redeploy between
#      iterations. Without a cap and an at-cap surface, an app that regresses on
#      every fix spins on somebody else's CI indefinitely.
#   5. IT IS OFF BY DEFAULT, AND FAIL-SAFE. It drives a real application against
#      real data. An unrecognized `qa_mode` must read as OFF — the opposite of
#      settings.sh's fail-open default for an unknown KEY.
#
# WHAT THIS FILE DOES NOT HOLD, stated plainly because the gap matters more than
# the coverage: these are grep ratchets over spec prose. They hold that the words
# are PRESENT, never that a run obeys them. No test here reads a transcript, so a
# green result says nothing about whether a station actually ran, actually drove
# an app, or actually graded a finding the way the clause says. That half is held
# by review and by the run's own visible output, and by nothing else.
#
# Usage: tests/qa-station.test.sh   (needs jq for the schema assertion)
# Exit 0 = all assertions passed. Exit 77 = skipped.

set -uo pipefail

# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PRIEST="$(cd "$ROOT/../.." && pwd)"
SKILL="$ROOT/skills/priest-crusher-qa/SKILL.md"
SPINE="$ROOT/skills/priest-crusher/SKILL.md"
GATES_DOC="$ROOT/skills/priest-crusher/references/phase-3-gates.md"
POSTPR_DOC="$ROOT/skills/priest-crusher/references/phase-6-8-post-pr.md"
SCHEMA_DOC="$ROOT/skills/priest-crusher/references/state-schema.md"
SETTINGS_SH="$ROOT/hooks/settings.sh"
SETTINGS_DOC="$ROOT/skills/priest-crusher/references/settings.md"

# HERMETIC SETTINGS. `settings.sh get` resolves project -> global -> built-in, so a
# bare call reads the DEVELOPER'S own config and this file's default assertions would
# pass or fail on whatever they happen to have set. `plugin-test-isolation.test.sh`
# catches exactly that, and caught it here: pin the three resolution inputs at a
# scratch root so the defaults under test are the built-in ones and nothing else.
_QA_T="$(mktemp -d)"
trap 'rm -rf "$_QA_T"' EXIT
export CRUSHER_HOME="$_QA_T"
export CRUSHER_SETTINGS_FILE="$_QA_T/project-settings.json"
export CRUSHER_GLOBAL_SETTINGS_FILE="$_QA_T/global-settings.json"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  PASS  %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  FAIL  %s\n' "$1"; }

# NOTE ON THE SHAPE OF THE RANGE CHECKS BELOW — they capture with awk into a
# variable and match with `case`, never `... | grep -q`. Under the `set -o
# pipefail` above, a pipe into grep is a trap: grep exits at the first match, the
# writer upstream dies of SIGPIPE (141), and pipefail fails the PIPELINE even
# though the text WAS found. It is flaky rather than broken — whether it fires
# depends on whether the writer finished first — so a small range passes and a
# large one fails in the same run. Same reasoning as security-review.test.sh.

# ------------------------------------------------------------------ 1. the file
if [ -f "$SKILL" ]; then ok "the skill exists at skills/priest-crusher-qa/"
else
  bad "skills/priest-crusher-qa/SKILL.md is missing — the station the spine names does not exist"
  printf '\nSUMMARY: %d passed, %d failed\n' "$PASS" "$FAIL"; exit 1
fi

# The frontmatter `name` is what the Skill tool resolves. A mismatch between the
# directory and the declared name loads nothing, with no error.
_name="$(sed -n 's/^name: *//p' "$SKILL" | head -1)"
if [ "$_name" = "priest-crusher-qa" ]; then ok "frontmatter name matches the directory"
else bad "frontmatter name is '$_name', not 'priest-crusher-qa' — the Skill tool would not resolve it"; fi

_lines="$(wc -l < "$SKILL" | tr -d ' ')"
if [ "$_lines" -le 500 ]; then ok "SKILL.md is $_lines lines (guidance: under 500)"
else bad "SKILL.md is $_lines lines — over the 500-line guidance, and every line is a recurring cost"; fi

# ------------------------------------------------- 2. safety: read-only, no fix
_skill_body="$(cat "$SKILL")"
case "$_skill_body" in
  *"Read-only. No edits."*) ok "the skill declares itself read-only" ;;
  *) bad "the skill does not declare 'Read-only. No edits.' — a QA pass that edits is one nobody reviewed" ;;
esac
case "$_skill_body" in
  *"Never fix what you find"*) ok "the skill forbids fixing its own findings" ;;
  *) bad "the skill does not forbid fixing — the caller owns the fix loop and the re-gate ladder, not the station" ;;
esac
# The withheld-AC rule is the whole reason this station finds anything Gate A did
# not. If PLAN.md is handed over up front, the pass re-treads covered ground.
case "$_skill_body" in
  *"NOT \`PLAN.md\`, and not yet"*) ok "the skill withholds the AC table until annotation time" ;;
  *) bad "the skill no longer withholds PLAN.md — the pass would be steered onto ground Gate A already covered" ;;
esac
# An unreachable app must not be laundered into a clean bill of health.
case "$_skill_body" in
  *"Do not substitute a code reading for the pass"*) ok "an unreachable target reports INCONCLUSIVE rather than a proxy" ;;
  *) bad "the skill no longer forbids substituting a code reading — an unreachable app would read as a clean pass" ;;
esac

# --------------------------------------------------------------- 3. the wiring
if grep -q 'priest-crusher-qa' "$SPINE"; then ok "the spine names the QA station"
else bad "the spine never names priest-crusher-qa — the station is unreachable and nothing would report that"; fi

# ORDER. The pre-handover station must sit between Gate B and Phase 5. It is a
# bullet inside Gate B rather than a section of its own — it runs under
# `phase: "gate-b"`, so a peer heading would have claimed a phase value it does not
# have, and the always-loaded spine is byte-capped. The range check is what matters
# either way: earlier it exercises a build that will not ship, later the diff is
# already committed and the one window where a regression costs a fix is gone.
_between="$(awk '/^### Gate B —/,/^### Phase 5 — Handover/' "$SPINE")"
case "$_between" in
  *"QA station (opt-in, after this gate resolves, before Phase 5)"*) ok "the pre-handover station sits between Gate B and Phase 5" ;;
  *) bad "the pre-handover station is NOT between Gate B and Phase 5 — earlier it tests a build that will not ship, later the diff is already committed" ;;
esac

# The Phase-7 station, wired where the preview actually exists.
_phase7="$(awk '/^### Phase 7 —/,/^### Phase 8 —/' "$SPINE")"
case "$_phase7" in
  *priest-crusher-qa*|*"QA station"*) ok "the QA station is wired into Phase 7, where the deployed preview exists" ;;
  *) bad "Phase 7 never names the QA station — the preview half would never run" ;;
esac

# INSTALL WIRING. install.sh carries an explicit SKILLS=() array, so a skill that
# exists in the tree and is named by the spine is STILL unreachable in a real
# install if it is missing from that list.
_inst="$(sed -n 's/^SKILLS=(\(.*\))$/\1/p' "$ROOT/install.sh")"
case " $_inst " in
  *" priest-crusher-qa "*) ok "install.sh installs the skill" ;;
  *) bad "priest-crusher-qa is missing from install.sh SKILLS=() — the station would not be installed" ;;
esac

# ------------------------------------------- 4. one grading test, not a fourth
# The literal clause, asserted in three places. If a station ever grows its own
# severity vocabulary this is what catches it.
_grading='(a) breaks an approved AC, (b) is a runtime-reachable regression/bypass, or (c) is a security/data-loss path'
_n=0
for _f in "$SPINE" "$GATES_DOC" "$POSTPR_DOC"; do
  case "$(cat "$_f")" in *"$_grading"*) _n=$((_n+1)) ;; esac
done
if [ "$_n" -eq 3 ]; then ok "the same (a)/(b)/(c) grading clause appears in the spine and both QA contracts"
else bad "the grading clause appears in only $_n of 3 files — a station with its own severity path is a fourth thing to drift"; fi

# AND IT MUST BE IN THE QA BULLET ITSELF, not merely somewhere in the spine. Found by
# mutation: deleting the clause from the QA bullet left the check above green, because
# Gate B's own non-negotiable carries the identical sentence and the file-level search
# could not tell the two apart. A file-scoped assertion cannot hold a per-site claim.
_qa_bullet="$(grep -F -- '- **QA station (opt-in, after this gate resolves' "$SPINE")"
case "$_qa_bullet" in
  *"$_grading"*) ok "the QA bullet itself carries the verbatim grading clause" ;;
  *) bad "the QA bullet no longer carries the verbatim (a)/(b)/(c) clause — it would inherit Gate B's by proximity, which is how a second severity path starts" ;;
esac

# Parked observations must reach the EXISTING followups field, not a new store.
case "$(cat "$GATES_DOC")" in
  *'Do not invent a `qa_findings[]`'*) ok "parked observations go to the existing followups[], not a second store" ;;
  *) bad "the contract no longer forbids a separate QA findings store — a second store holding the same rows is the drift this repo removes elsewhere" ;;
esac

# ------------------------------------- 5. Exception 4 is paid for, and bounded
_sc="$(awk '/^### Single-commit rule/,/^### Phase 2 — Execute/' "$SPINE")"
case "$_sc" in
  *"Four exceptions"*) ok "the single-commit rule counts four exceptions" ;;
  *) bad "the single-commit rule does not say 'Four exceptions' — a Phase-7 QA commit would be an unlisted authored commit" ;;
esac
case "$_sc" in
  *"Phase-7 QA fix commits"*) ok "Exception 4 is named in the single-commit rule" ;;
  *) bad "Exception 4 (Phase-7 QA fix commits) is not named in the single-commit rule" ;;
esac

# THE LADDER. Each rung, asserted separately: a ladder that quietly loses one
# ships an un-re-reviewed commit while the run still looks green. The Gate B
# reset is the rung most likely to go, because the commit hook binds a freshness
# sha only to code_review — so without the reset nothing mechanical notices.
_post="$(cat "$POSTPR_DOC")"
for _rung in 'Re-run `/priest-crusher-verify`' 'clean pass' 'reviewed_diff_sha' 'gates.gate_b.passed = false'; do
  case "$_post" in
    *"$_rung"*) ok "the Phase-7 fix ladder keeps its rung: $_rung" ;;
    *) bad "the Phase-7 fix ladder has lost a rung: $_rung — the exception is no longer paid for" ;;
  esac
done

# THE CAP. The only loop in the run that waits on an external redeploy.
case "$_post" in
  *'`qa_fix_cycles`'*) ok "the Phase-7 loop is bounded by qa_fix_cycles" ;;
  *) bad "the Phase-7 loop names no cap — an app that regresses on every fix would spin on someone else's CI" ;;
esac
case "$_post" in
  *"Never self-grant a cycle"*) ok "at the cap the station surfaces and may not self-grant" ;;
  *) bad "the contract no longer forbids self-granting a cycle — the cap would be advisory" ;;
esac

# -------------------------------------------------- 6. the row, and its honesty
if grep -q 'gates\.qa' "$SPINE"; then ok "the spine requires the gates.qa row"
else bad "the spine does not require gates.qa — a station that did not run reads as one that found nothing"; fi
if grep -q 'gates\.qa' "$SCHEMA_DOC"; then ok "the field is documented in references/state-schema.md"
else bad "gates.qa is undocumented in state-schema.md"; fi
case "$(cat "$SCHEMA_DOC")" in
  *"recorded, not enforced"*) ok "state-schema.md says the row is prose-trusted, not hook-enforced" ;;
  *) bad "state-schema.md does not say gates.qa is unenforced — a field inside a 'gates' object reads like a mechanical gate" ;;
esac

# ------------------------------------------------- 7. off by default, fail-safe
_qa_default="$(bash "$SETTINGS_SH" get qa_mode 2>/dev/null)"
if [ "$_qa_default" = "off" ]; then ok "qa_mode defaults to off"
else bad "qa_mode defaults to '$_qa_default', not 'off' — a station that drives a real app must be opted into"; fi

_cycles_default="$(bash "$SETTINGS_SH" get qa_fix_cycles 2>/dev/null)"
if [ "$_cycles_default" = "2" ]; then ok "qa_fix_cycles defaults to 2"
else bad "qa_fix_cycles defaults to '$_cycles_default', not '2'"; fi

# `keys` is how the settings skill enumerates what a user can see and change; a key
# it does not list is invisible there even though `get` still resolves it. (`set`
# validates nothing, so this is about discoverability, not settability.)
_known=" $(bash "$SETTINGS_SH" keys 2>/dev/null | tr '\n' ' ')"
for _k in qa_mode qa_fix_cycles; do
  case "$_known" in
    *" $_k "*) ok "$_k is listed by settings.sh keys" ;;
    *) bad "$_k is missing from settings.sh keys — the setting would be invisible to enumeration" ;;
  esac
done

# default_for() and defaults_json() are declared in lockstep by that file's own
# comment; a key in one and not the other resolves differently through `get` than
# through `all`.
_sh_body="$(cat "$SETTINGS_SH")"
for _k in 'qa_mode: "off"' 'qa_fix_cycles: 2'; do
  case "$_sh_body" in
    *"$_k"*) ok "defaults_json carries $_k, in lockstep with default_for" ;;
    *) bad "defaults_json is missing $_k — `get` and `all` would disagree" ;;
  esac
done

# THE THIRD LOCKSTEP SITE. `get` resolves through defaults_json (merged_json), so
# default_for() is reached only when jq is absent or the key is unknown — which
# means the `get` assertions above CANNOT see a default_for that has drifted. This
# was found by mutation: flipping default_for's qa_mode to `both` left every other
# assertion in this file green. Assert the arm literally, or the jq-less path
# silently disagrees with every other path.
for _arm in "qa_mode)                      printf 'off' ;;" "qa_fix_cycles)                printf '2' ;;"; do
  case "$_sh_body" in
    *"$_arm"*) ok "default_for carries the arm: ${_arm%%)*}" ;;
    *) bad "default_for has drifted for ${_arm%%)*} — the jq-less path would resolve a different default than get/all" ;;
  esac
done

# THE FAIL-SAFE DIRECTION. This is the inverse of the file's fail-open default
# for an unknown KEY, and it is deliberate: a typo must not switch on a station
# that drives a real application.
case "$(cat "$SETTINGS_DOC")" in
  *"unrecognized value is read as \`off\`"*) ok "an unrecognized qa_mode reads as off (documented fail-safe)" ;;
  *) bad "settings.md does not document the fail-safe — a typo in qa_mode could switch the station on" ;;
esac

# ---------------------------------------------------- 8. the row stays additive
if ! command -v jq >/dev/null 2>&1; then
  printf '\nSKIP: jq not on PATH — the schema assertion cannot run\n'
  printf 'SUMMARY: %d passed, %d failed\n' "$PASS" "$FAIL"
  [ "$FAIL" -eq 0 ] && exit 77 || exit 1
fi
RUNSTATE_SCHEMA="$PRIEST/lib/schema/run-state.schema.json"
if [ -f "$RUNSTATE_SCHEMA" ]; then
  _add="$(jq -r '.properties.gates.additionalProperties' "$RUNSTATE_SCHEMA")"
  if [ "$_add" != "false" ]; then
    ok "gates accepts additional properties, so the qa row is additive (additionalProperties=$_add)"
  else
    bad "gates sets additionalProperties:false — writing .qa would invalidate every run that carries it"
  fi
  _padd="$(jq -r '.properties.preview.additionalProperties // "absent"' "$RUNSTATE_SCHEMA")"
  if [ "$_padd" != "false" ]; then
    ok "preview accepts additional properties, so preview.qa is additive (additionalProperties=$_padd)"
  else
    bad "preview sets additionalProperties:false — writing .qa would invalidate every run that carries it"
  fi
else
  bad "run-state schema not found at $RUNSTATE_SCHEMA — cannot prove the fields are additive"
fi

printf '\nSUMMARY: %d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
