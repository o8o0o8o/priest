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
grep -qE '^touchpoints per task: [0-9]+\.[0-9]+ \(n=[0-9]+ of [0-9]+ tasks observed\)$' <<<"$out" \
  && ok "headline is touchpoints per task with n" || bad "headline is touchpoints per task with n"
grep -qE '^task +tp\.exp +tp\.obs +gb\.exp +gb\.obs' <<<"$out" \
  && ok "table shows expected vs observed" || bad "table shows expected vs observed"

# 3. n=0 prints no figure.
mkdir -p "$TMP/empty"
z="$("$EVAL" --runs "$TMP/empty")"
head="$(grep '^touchpoints per task:' <<<"$z")"
[ "$head" = "touchpoints per task: n=0 of $count tasks observed — no figure" ] \
  && ok "n=0 headline carries no figure" || bad "n=0 headline carries no figure: $head"
grep -q '^matched expected' <<<"$z" && bad "n=0 prints no match rate" || ok "n=0 prints no match rate"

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
