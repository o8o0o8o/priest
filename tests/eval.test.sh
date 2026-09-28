#!/usr/bin/env bash
# eval.test.sh — M10: bin/priest-eval scores the fixed task set in tests/evals/.
#
# Holds the three things the command promises: every task declares its expected
# touchpoints and Gate B verdict; the headline is touchpoints per task with n, and
# n=0 prints no figure; and two runs over an unchanged tree print the same bytes.
#
# Usage: bash tests/eval.test.sh

set -uo pipefail
HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
EVAL="$REPO/bin/priest-eval"
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

# 1. The set is fixed and declares its expectations.
count=0
for tf in "$REPO"/tests/evals/tasks/*.json; do
  [ -f "$tf" ] || continue
  count=$((count+1))
  jq -e '(.id|type=="string") and (.expected.touchpoints|type=="number" and floor==.)
         and (.expected.gate_b|IN("passed","skipped","failed","absent"))' "$tf" >/dev/null \
    && ok "$(basename "$tf") declares touchpoints + gate_b" \
    || bad "$(basename "$tf") declares touchpoints + gate_b"
done
[ "$count" -ge 2 ] && ok "task set holds $count tasks" || bad "task set holds >=2 tasks (got $count)"

# 2. Headline with n.
out="$("$EVAL")"; rc=$?
[ "$rc" -eq 0 ] && ok "exit 0 over the recorded runs" || bad "exit 0 over the recorded runs (rc=$rc)"
grep -qE '^touchpoints per task \(fixtures, not a measurement\): [0-9]+\.[0-9]+ \(n=[0-9]+ of [0-9]+ tasks observed\)$' <<<"$out" \
  && ok "default headline says fixtures, with n" || bad "default headline says fixtures, with n"
grep -q 'synthetic scorer fixtures' <<<"$out" && ok "default output labels the runs synthetic" || bad "default output labels the runs synthetic"
mkdir -p "$TMP/real"; cp "$REPO"/tests/evals/runs/*.json "$TMP/real/"
r="$("$EVAL" --runs "$TMP/real")"
grep -qE '^touchpoints per task: [0-9]+\.[0-9]+ \(n=[0-9]+ of [0-9]+ tasks observed\)$' <<<"$r" \
  && ok "--runs elsewhere drops the fixtures qualifier" || bad "--runs elsewhere drops the fixtures qualifier"
# Captured, not piped: grep -q exits on the headline while priest-eval still has a
# line to write, and under pipefail the SIGPIPE (141) failed a check that matched.
d="$("$EVAL" --runs "$REPO/tests/evals/runs/.")"
grep -qF '(fixtures, not a measurement)' <<<"$d" \
  && ok "--runs naming the default dir keeps the qualifier" || bad "--runs naming the default dir keeps the qualifier"
grep -qE '^task +tp\.exp +tp\.obs +gb\.exp +gb\.obs' <<<"$out" \
  && ok "table shows expected vs observed" || bad "table shows expected vs observed"

# 3. n=0 prints no figure.
mkdir -p "$TMP/empty"
z="$("$EVAL" --runs "$TMP/empty")"
head="$(grep '^touchpoints per task:' <<<"$z")"
[ "$head" = "touchpoints per task: n=0 of $count tasks observed — no figure" ] \
  && ok "n=0 headline carries no figure" || bad "n=0 headline carries no figure: $head"
grep -q '^matched expected' <<<"$z" && bad "n=0 prints no match rate" || ok "n=0 prints no match rate"

# 3b. Time to handover comes from the handover mark only.
grep -qE '^docs-typo .* 6 yes$' <<<"$out" && ok "minutes = handover mark - first mark" || bad "minutes from marks"
mkdir -p "$TMP/nomark"
printf '%s' '{"approved":true,"autonomy":"autonomous","actuals":{"duration_min":9},"marks":[{"at":"2026-01-01T10:00:00Z","edge":"start"}],"gates":{"gate_b":{"passed":true}}}' > "$TMP/nomark/docs-typo.json"
grep -qE '^docs-typo .* withheld +yes$' <<<"$("$EVAL" --runs "$TMP/nomark")" \
  && ok "no handover mark -> withheld, not actuals.duration_min" || bad "no handover mark -> withheld"

printf '%s' '{"approved":true,"autonomy":"supervised","marks":[{"edge":"start"},{"at":"2026-01-01T10:05:00.5Z","edge":"handover"}],"gates":{"gate_b":{"passed":true}}}' > "$TMP/nomark/docs-typo.json"
grep -qE '^docs-typo +0 +1 +passed +passed .* withheld +no$' <<<"$("$EVAL" --runs "$TMP/nomark")" \
  && ok "a bad mark timestamp withholds minutes, keeps the run" || bad "a bad mark timestamp withholds minutes, keeps the run"

printf '%s' '{"approved":true,"autonomy":"supervised","marks":[{"at":"2026-01-01T10:00:00.250Z","edge":"start"},{"at":"2026-01-01T10:03:00Z","edge":"handover"}],"gates":{"gate_b":{"passed":true}}}' > "$TMP/nomark/docs-typo.json"
grep -qE '^docs-typo .* 3 no$' <<<"$("$EVAL" --runs "$TMP/nomark")" \
  && ok "fractional-second marks still yield minutes" || bad "fractional-second marks still yield minutes"

# 3c. An escalated plan gate is a touchpoint whatever the autonomy.
grep -qE '^seeded-plan +1 +1 ' <<<"$out" && ok "autonomous + escalated plan gate counts 1" || bad "autonomous + escalated plan gate counts 1"
mkdir -p "$TMP/auto"
printf '%s' '{"approved":true,"autonomy":"autonomous","gates":{"gate_b":{"passed":true}}}' > "$TMP/auto/seeded-plan.json"
grep -qE '^seeded-plan +1 +0 ' <<<"$("$EVAL" --runs "$TMP/auto")" && ok "autonomous without escalation counts 0" || bad "autonomous without escalation counts 0"

# 4. Unrecorded tokens/time are withheld, never 0; a mismatch is reported.
id="$(jq -r .id "$(ls "$REPO"/tests/evals/tasks/*.json | head -1)")"
mkdir -p "$TMP/one"
printf '%s' '{"approved":true,"autonomy":"supervised","gates":{"merge":{"acked":true},"gate_b":{"passes":[{"n":1}]}}}' > "$TMP/one/$id.json"
o="$("$EVAL" --runs "$TMP/one")"
row="$(grep "^$id " <<<"$o")"
grep -qE "^$id +[0-9]+ +2 +[a-z]+ +failed +withheld +withheld +no$" <<<"$row" \
  && ok "observed row: 2 touchpoints, failed, withheld, no" || bad "observed row: $row"
grep -qF "(n=1 of $count tasks observed)" <<<"$o" && ok "n counts observed tasks only" || bad "n counts observed tasks only"

mkdir -p "$TMP/bad"; printf 'not json' > "$TMP/bad/$id.json"
grep -qE "^$id .* unreadable " <<<"$("$EVAL" --runs "$TMP/bad")" && ok "an unparseable run reads unreadable, not not-run" || bad "an unparseable run reads unreadable, not not-run"

# 5. Deterministic, including across locales.
[ "$(LC_ALL=de_DE.UTF-8 "$EVAL" 2>/dev/null)" = "$out" ] && ok "a comma-decimal locale prints the same bytes" || bad "a comma-decimal locale prints the same bytes"
[ "$("$EVAL")" = "$out" ] && ok "second run prints identical output" || bad "second run prints identical output"

# 6. The command is documented where every bin/ command is.
grep -qF '| `bin/priest-eval`' "$REPO/README.md" && ok "README lists bin/priest-eval" || bad "README lists bin/priest-eval"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
