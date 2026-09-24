# shellcheck shell=bash
# priest-spec.sh — the /priest protocol as ONE text, for tests that assert what it SAYS.
#
# skills/priest/SKILL.md is the part loaded when /priest starts; the parts only some
# runs reach live in skills/priest/references/ and the main file sends the reader to
# each one at the point of use. A test asserting that the protocol states a rule, or
# instructs an event, should not care which of the files holds it — otherwise every
# move between them is a red suite that proves nothing. So those tests read this.
#
# A test asserting WHERE something lives — that a rule is in the always-loaded file,
# say — must read SKILL.md itself, not this.
#
# SKILL.md comes first, so a heading range keyed on a heading that stayed in the main
# file matches there before any reference is reached.
priest_spec() { # <repo root> -> the protocol text on stdout
  local f
  cat "$1/skills/priest/SKILL.md"
  for f in "$1"/skills/priest/references/*.md; do
    [ -f "$f" ] || continue
    printf '\n'
    cat "$f"
  done
}
