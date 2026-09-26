#!/usr/bin/env bash
# release-once.test.sh — R71: a split dispatch is released once, never per child.
#
# Three halves have to agree for the rule to hold, and each lives in prose a model
# executes, so each is asserted in prose. The failure this catches is one half
# drifting alone: priest handing a decline the workflow ignores under `always`
# (which is exactly how children kept releasing), or the workflow honouring it
# while Phase 3 never cuts the release the children deferred.
#
# Usage: bash tests/release-once.test.sh

set -uo pipefail

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
SKILL="$REPO/skills/priest/SKILL.md"
REFS="$REPO/plugins/priest-crusher/skills/priest-crusher/references"
# One test file run directly must not write to the real error log (see run-all.sh).
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }
has() { grep -qF -- "$2" "$1" && ok "$3" || bad "$3"; }

# The section between two headings, so a phrase in the wrong phase does not pass.
section() { awk -v a="$2" -v b="$3" 'index($0,a)==1{on=1} on&&index($0,b)==1&&!index($0,a){exit} on' "$1"; }

p1="$(section "$SKILL" '## Phase 1 ' '## Phase 2 ')"
p3="$(section "$SKILL" '## Phase 3 ' '## When to stop')"
[ -n "$p1" ] && [ -n "$p3" ] || { echo "FAIL could not extract Phase 1/3 from SKILL.md"; exit 1; }

grep -qF 'A child of a split always carries `release=decline`' <<<"$p1" \
  && ok "priest Phase 1 hands every split child release=decline" \
  || bad "priest Phase 1 hands every split child release=decline"
grep -qF 'One release per dispatch' <<<"$p3" \
  && ok "priest Phase 3 cuts the one release" \
  || bad "priest Phase 3 cuts the one release"
grep -qF 'priest-crusher:priest-crusher-release' <<<"$p3" \
  && ok "Phase 3 release names the release skill" \
  || bad "Phase 3 release names the release skill"

has "$REFS/phase-1-preamble.md" 'A handed `release=decline` is recorded even when `release_mode` is `always`' \
  "workflow Phase 1 records a handed decline under always"
has "$REFS/phase-9-release.md" '**unless `state.run_answers.release == "decline"`**' \
  "workflow Phase 9 honours a handed decline under always"
has "$REPO/docs/RULES.md" '| **R71** |' "RULES.md declares R71"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
