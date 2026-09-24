#!/usr/bin/env bash
# skill-references.test.sh — a skill's reference files are reachable, and what must
# be read on every turn stayed in the file that is.
#
# WHY THIS EXISTS. A skill's SKILL.md is loaded when the skill starts; a file under
# its references/ is read only because SKILL.md sends the reader there. So a
# reference nothing points at is protocol no run ever reads — and nothing errors,
# the steps in it just stop happening. And a pointer to a file that is not there
# sends the reader to nothing at the one moment it was told it must read.
#
# The /priest skill keeps the steps only some runs reach — each stage, and judging
# a plan — in skills/priest/references/, so a new stage is a new file rather than
# more of the always-loaded one. That split is only safe if the rules that govern
# EVERY turn stay behind: the non-negotiables and the transcript contract. A test
# asserting that the protocol says something reads tests/lib/priest-spec.sh; this
# one asserts WHERE, which is the other half.
#
# Usage: bash tests/skill-references.test.sh
set -uo pipefail
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG
HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"

pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

# --- 1. every reference is pointed at, and every pointer resolves -----------
n_refs=0
for ref in "$REPO"/skills/*/references/*.md; do
  [ -f "$ref" ] || continue
  n_refs=$((n_refs+1))
  skill_dir="$(dirname "$(dirname "$ref")")"
  name="references/$(basename "$ref")"
  if grep -qF "($name)" "$skill_dir/SKILL.md"; then
    ok "$(basename "$skill_dir")/SKILL.md links $name"
  else
    bad "$(basename "$skill_dir")/$name is linked from nowhere in its SKILL.md — no run would ever read it"
  fi
done
[ "$n_refs" -gt 0 ] && ok "found $n_refs reference file(s)" \
                   || bad "no skills/*/references/*.md found — every check above was vacuous"

for skill in "$REPO"/skills/*/SKILL.md; do
  skill_dir="$(dirname "$skill")"
  while IFS= read -r target; do
    [ -f "$skill_dir/$target" ] && ok "$(basename "$skill_dir")/SKILL.md → $target resolves" \
      || bad "$(basename "$skill_dir")/SKILL.md points at $target, which does not exist"
  done < <(grep -oE '\]\(references/[^)#]+' "$skill" | sed 's/^](//' | sort -u)
done

# --- 2. /priest: each moved step is still announced where it happens --------
# The stub keeps the heading, so an anchor, a range and a reader scanning the
# phase all still find the step — and says it must be read, because a pointer
# that reads as optional is skipped under pressure.
PRIEST="$REPO/skills/priest/SKILL.md"
for ref in "$REPO"/skills/priest/references/*.md; do
  [ -f "$ref" ] || continue
  name="references/$(basename "$ref")"
  if grep -F "($name)" "$PRIEST" | grep -q 'MANDATORY READ'; then
    ok "/priest names $name as a MANDATORY READ"
  else
    bad "/priest links $name without saying it must be read"
  fi
done

# --- 3. /priest: what governs every turn stayed in the always-loaded file ---
for heading in '## Non-negotiables' '## The transcript contract' '## When to stop and hand back'; do
  if grep -q "^$heading" "$PRIEST"; then ok "SKILL.md still carries '$heading'"
  else bad "'$heading' is no longer in SKILL.md — it applies to every turn, so it cannot live in a file read on demand"; fi
  for ref in "$REPO"/skills/priest/references/*.md; do
    [ -f "$ref" ] || continue
    grep -q "^$heading" "$ref" && bad "'$heading' appears in $(basename "$ref") as well — two copies of an every-turn rule drift"
  done
done

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
