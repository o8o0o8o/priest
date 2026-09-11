#!/usr/bin/env bash
# shellcheck disable=SC2016
# ^ FILE-WIDE, and it must precede the first command to be file-wide. Every quoted
#   string here is a grep PATTERN, not a shell expression, and several contain
#   backticks because the spec prose they match is Markdown. Single quotes are
#   mandatory: expansion is exactly what must not happen.
#
# env-recipe.test.sh — the recipe that makes an environment-blocked build runnable.
#
# The sibling of tests/generic-check-floor.test.sh. That one guards the VOCABULARY
# (a check that could not run is INCONCLUSIVE and blocks the gate); this one guards
# the RECIPE (how a run legitimately gets past that block). They are two halves of
# one pair and neither is much use alone: the vocabulary without the recipe is a
# stall, and the recipe without the vocabulary is a way to paper over a real block.
#
# WHY IT LIVES IN priest/tests/ — `tests/run-all.sh:41` globs only this directory.
# plugins/priest-crusher/tests/ holds 36 files, has no runner, and nothing executes them
# (measured at this change's base: 32 pass / 4 fail, reported by no automated path).
#
# WHAT THIS FILE PROVES, AND WHAT IT CANNOT (R3 — so its silence is not coverage).
# The recipe makes two claims and only one is testable here.
#   1. MECHANICAL — derive the key set from a committed example file, fill the
#      client-exposed ones, leave the secrets alone. Tested for real below, on a
#      synthetic fixture, including the public-vs-secret discrimination. No
#      framework needed.
#   2. FRAMEWORK-SPECIFIC — that `next build` in particular moves from configuration
#      load into page-data collection once the public keys are present. NOT tested,
#      NOT claimed. Its evidence is one observation in one clone, recorded in the
#      run's own notes. Asserting it from this file would be the proxy the
#      vocabulary exists to forbid.
# The content assertions below are greps over spec prose: they prove the recipe is
# WRITTEN, never that a run follows it.
#
# Usage: bash tests/env-recipe.test.sh   (needs grep + mktemp)
# Exit 0 = all assertions passed.

set -uo pipefail

export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"
# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$HERE/.."
VERIFY="$ROOT/plugins/priest-crusher/skills/priest-crusher-verify/SKILL.md"

pass=0; fail=0
has()   { if grep -q "$2" "$1" 2>/dev/null; then printf 'ok   %s\n' "$3"; pass=$((pass+1)); else printf 'FAIL %s — pattern not found: %s\n' "$3" "$2"; fail=$((fail+1)); fi; }
hasnt() { if grep -q "$2" "$1" 2>/dev/null; then printf 'FAIL %s — pattern present and must not be: %s\n' "$3" "$2"; fail=$((fail+1)); else printf 'ok   %s\n' "$3"; pass=$((pass+1)); fi; }
is()    { if [ "$1" = "$2" ]; then printf 'ok   %s\n' "$3"; pass=$((pass+1)); else printf 'FAIL %s — got [%s] want [%s]\n' "$3" "$1" "$2"; fail=$((fail+1)); fi; }

[ -f "$VERIFY" ] || { printf 'FAIL missing spec file: %s\n' "$VERIFY"; exit 1; }

echo "================ R1 — the recipe exists and names its sequence ================"

has "$VERIFY" 'Making a build runnable when it stopped at configuration load' \
  'R1: the recipe has its own heading'
has "$VERIFY" 'committed example env file' \
  'R1: step 1 names the committed example env file as the source'
has "$VERIFY" 'process environment for one command' \
  'R1: step 3 passes the keys in the process environment'
# Not a file. A .env left behind can be picked up by a later command or committed,
# which is a worse outcome than the unrunnable check it was meant to fix.
has "$VERIFY" 'Do not write a file' \
  'R1: and explicitly does NOT write a .env'
has "$VERIFY" 'static analysis of source and collects page data' \
  'R1: step 4 names the later phases the recipe is trying to reach'
has "$VERIFY" 'past configuration load' \
  'R1: and names configuration load as the point being passed'

echo "================ R2 — reach, not trust (the load-bearing refusal) ================"

has "$VERIFY" 'buys reach, not trust' \
  'R2: the recipe states it buys reach rather than trust'
has "$VERIFY" 'still not a pass' \
  'R2: a build failing later on absent server-side secrets is still not a pass'
has "$VERIFY" 'Never invent a value for a server-side secret' \
  'R2: inventing a server-side secret is forbidden outright'
has "$VERIFY" 'security-shaped mistake' \
  'R2: and is named as a security problem, not only a verification one'
# The negative half. A denylist of phrasings cannot terminate — see the note in
# tests/generic-check-floor.test.sh — so this is a tripwire for the sentence that
# would actually get written, not a proof that no such sentence exists.
hasnt "$VERIFY" 'placeholders.*make.*build.*pass' \
  'R2: no sentence offers placeholders as a route to a passing build'
hasnt "$VERIFY" 'invent.*secret.*to get further.*acceptable' \
  'R2: nor as an acceptable way to get further'

echo "--- the third harm path: the value itself (found in review) ---"
# Gate A confirmed the recipe blocks inventing a server-side secret and writing a
# .env. This is the path neither had named: the build USES these values. In the
# motivating incident it made a live network request with a dummy token and got a
# real 401 back, so a fake value is not an inert one.
has "$VERIFY" 'the build will use it' \
  'R2: the recipe warns that the build will actually use the placeholder'
has "$VERIFY" 'cannot resolve to anything real' \
  'R2: placeholders must be unable to resolve to anything real'
has "$VERIFY" 'placeholder\.invalid' \
  'R2: and a reserved non-resolving host is given for URL-shaped keys'
has "$VERIFY" 'Never fill a key with something that looks like a real endpoint' \
  'R2: filling a key with a real-looking endpoint or credential is forbidden'
has "$VERIFY" 'legitimate FAIL to read and report' \
  'R2: an unreachable placeholder causing a failure is a FAIL, not a reason to substitute a working value'

echo "--- Q3: a GREEN under placeholders (Gate B, the AC2 finding) ---"
# The dangerous case is not a later failure but a later SUCCESS: a placeholder can
# disable the very branch under review, so the build completes because of the
# injected value rather than because the code is sound.
has "$VERIFY" 'goes GREEN under placeholders is the case to be most careful about' \
  'R2/Q3: a green build under placeholders is named as the careful case'
has "$VERIFY" 'could any key you filled have changed which code paths executed' \
  'R2/Q3: the question to ask before recording PASS is stated'
has "$VERIFY" 'a pass that depends on a value you invented is not a pass you observed' \
  'R2/Q3: and an unanswerable one routes to INCONCLUSIVE, not PASS'
has "$VERIFY" 'recipe must never be the reason a check went green' \
  'R2/Q3: the recipe may never itself be the cause of a green check'

echo "================ R3 — derivation, not a key list ================"

has "$VERIFY" 'Derive the key list from that file; never write one into a check' \
  'R3: derivation is mandated and enumeration forbidden'
has "$VERIFY" 'right the day a key is added' \
  'R3: and the reason is stated — a list here rots the day a key is added'
# The negative half: the recipe must not itself contain an enumeration of an app's
# keys. Prefix NAMES are allowed (step 2 needs them); a concrete key is not.
hasnt "$VERIFY" 'NEXT_PUBLIC_API_URL\|NEXT_PUBLIC_SITE_URL\|S3_ACCESS_KEY_ID' \
  'R3: the recipe carries no concrete key from any real app'

echo "================ R5 — public vs secret, the discrimination ================"
# Added by this run after review: a fixture of only public-shaped keys would not
# test the half with security consequences if wrong.

has "$VERIFY" 'client-exposed by declaration' \
  'R5: selection is by declaration, not by how a name reads'
has "$VERIFY" 'must not decide by reading the key.s name for plausibility' \
  'R5: guessing from a name is forbidden outright'
has "$VERIFY" 'No committed example file' \
  'R5: the no-example-file case is handled'
has "$VERIFY" 'declares no client-exposed keys' \
  'R5: the nothing-marked case is handled'
has "$VERIFY" 'still stops at configuration load after' \
  'R5: the tried-and-failed case is handled'

echo "--- the prefix-conflict case (found in review round 1) ---"
# PUBLIC_ is a real convention but a weaker signal than the bundler-enforced three:
# a project can hold a PUBLIC_WEBHOOK_SECRET that matches it and is plainly not
# public. The recipe must not resolve that by reading the name — it must stop.
has "$VERIFY" 'A prefix match is a signal, not a proof' \
  'R5: a prefix match is stated to be a signal rather than a proof'
has "$VERIFY" 'enforced by their bundlers' \
  'R5: and the three bundler-enforced prefixes are distinguished from the weak one'
has "$VERIFY" 'PUBLIC_WEBHOOK_SECRET' \
  'R5: the coincidental-match case is named concretely'
has "$VERIFY" 'you resolve it by stopping, not by choosing' \
  'R5: a name/marking conflict is resolved by stopping, not by picking a side'

echo "--- the derivation, executed on a fixture carrying BOTH kinds of key ---"
# This is the one behavioural assertion in the file. It needs no framework: it tests
# the step the recipe actually instructs — take the prefix-marked keys, leave the
# rest — and it is the step whose failure would be a security problem.
FIX="$(mktemp -d)"
trap 'rm -rf "$FIX"' EXIT
cat > "$FIX/env.example" <<'EOF'
# public, marked by prefix — safe to fill
NEXT_PUBLIC_API_URL=
NEXT_PUBLIC_SITE_URL=
VITE_ANALYTICS_ID=
# server-side, NOT marked — must never be filled
FONTAWESOME_API_KEY=
S3_SECRET_ACCESS_KEY=
DATABASE_URL=
EOF
# The derivation exactly as the recipe describes it: the example file's own prefix
# markings decide, nothing else.
derived="$(grep -oE '^(NEXT_PUBLIC_|VITE_|PUBLIC_|REACT_APP_)[A-Z0-9_]+' "$FIX/env.example" | sort | tr '\n' ' ' | sed 's/ $//')"
is "$derived" "NEXT_PUBLIC_API_URL NEXT_PUBLIC_SITE_URL VITE_ANALYTICS_ID" \
  'R5: derivation selects exactly the prefix-marked public keys'
for secret in FONTAWESOME_API_KEY S3_SECRET_ACCESS_KEY DATABASE_URL; do
  case " $derived " in
    *" $secret "*) printf 'FAIL R5: derivation leaked the secret %s\n' "$secret"; fail=$((fail+1)) ;;
    *)             printf 'ok   R5: derivation leaves %s unset\n' "$secret"; pass=$((pass+1)) ;;
  esac
done
# And R3's actual claim: a key added to the example file later is picked up with no
# edit anywhere. This is what a hand-maintained list could not do.
echo 'NEXT_PUBLIC_NEW_KEY=' >> "$FIX/env.example"
again="$(grep -oE '^(NEXT_PUBLIC_|VITE_|PUBLIC_|REACT_APP_)[A-Z0-9_]+' "$FIX/env.example" | sort | tr '\n' ' ' | sed 's/ $//')"
case " $again " in
  *" NEXT_PUBLIC_NEW_KEY "*) printf 'ok   R3: a key added to the example file is derived with no edit here\n'; pass=$((pass+1)) ;;
  *)                         printf 'FAIL R3: a newly added key was NOT derived\n'; fail=$((fail+1)) ;;
esac

echo "--- and a build that stops without them gets further with them ---"
# A stub stands in for the framework. It models only the shape the recipe depends on
# — exit early when the config is absent, get further when present — and claims
# nothing about any real build tool.
cat > "$FIX/stub-build.sh" <<'EOF'
#!/usr/bin/env bash
[ -n "${NEXT_PUBLIC_API_URL:-}" ] || { echo "stopped at configuration load: NEXT_PUBLIC_API_URL absent"; exit 1; }
echo "collecting page data"; exit 0
EOF
chmod +x "$FIX/stub-build.sh"
before="$(env -u NEXT_PUBLIC_API_URL "$FIX/stub-build.sh" 2>&1 | head -1)"
after="$(env NEXT_PUBLIC_API_URL=placeholder "$FIX/stub-build.sh" 2>&1 | head -1)"
is "$before" "stopped at configuration load: NEXT_PUBLIC_API_URL absent" \
  'R1: without the derived keys the stub stops at configuration load'
is "$after" "collecting page data" \
  'R1: with them it proceeds to the later phase'

echo "================ the pair — t1's vocabulary must be intact ================"
# The recipe sits beside the four states and must not restate or amend them: two
# copies of that table would drift, and t1's is the one its own test pins.
has "$VERIFY" 'INCONCLUSIVE' 'pair: the four-state vocabulary is still present'
is "$(grep -c '^| \*\*INCONCLUSIVE\*\* |' "$VERIFY")" "1" \
  'pair: exactly ONE definition row for INCONCLUSIVE — the recipe added no second copy'
has "$VERIFY" 'what would make it runnable' \
  'pair: the paragraph the recipe answers is still there'

echo
printf 'PASS=%d FAIL=%d\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
