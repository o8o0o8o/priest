#!/usr/bin/env bash
# ledger-rates.test.sh — every rate priest-ledger publishes carries its interval.
#
# `--health` already ran every one of its proportions through a shared
# `pct()`/`cp_ci()` pair (R51). The precision rate did not: it printed a bare
# floor-percent. That was the wrong exception to make, twice over.
#
#   * It is the rate with the most riding on it. It is what labels a
#     (kind, phase) routing cell RETIRE, and retiring a cell stops a whole class
#     of finding being surfaced.
#   * It is computed over the smallest samples in the repo — the R8 floor is five
#     distinct entries — which is exactly where a point estimate misleads.
#     Measured on the fixture below: 2 not-useful of 6 prints "33% … RETIRE"
#     beside a 95% interval of [4.3%, 77.7%], which straddles BOTH thresholds.
#
# The checks below are about the presentation, not about the corpus. Per R7/R8
# the live rate is printed and nothing is asserted against it — a test that
# asserted a threshold would fail the day someone recorded a judgement, and would
# be measuring the corpus rather than the code.
#
# Usage: bash tests/ledger-rates.test.sh

set -uo pipefail
export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"
# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
LEDGER_BIN="$REPO/bin/priest-ledger"

pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

TMP="$(mktemp -d)"
cleanup() { rm -rf "$TMP"; return 0; }
trap cleanup EXIT INT TERM HUP

# make_ledger <dir> <n_not_useful> <n_acted> [n_already_fixed]
# One (kind, phase) cell. Each judgement gets its own entry_id, so the R8 floor
# counts distinct entries rather than repeat judgements of one finding.
#
# Arithmetic `for`, NOT `seq`. BSD `seq` counts DOWN when the first argument
# exceeds the second, so `seq 1 0` emits "1" and "0" — two iterations where GNU
# seq gives none. Every zero-count fixture below silently gained two rows of the
# wrong outcome, which is what made the n=0 cases look like they were failing.
make_ledger() {
  local d="$1" nu="${2:-0}" ac="${3:-0}" af="${4:-0}" i=0 id=0
  mkdir -p "$d"
  : > "$d/entries.jsonl"; : > "$d/feedback.jsonl"
  for ((i = 1; i <= nu + ac + af; i++)); do
    printf '{"entry_id":"e%s","tags":{"kind":"bug"},"origin":{"run_branch":"b"},"anchor":{"confidence":"exact"}}\n' \
      "$i" >> "$d/entries.jsonl"
  done
  for ((i = 0; i < nu; i++)); do id=$((id + 1))
    printf '{"entry_id":"e%s","outcome":"not-useful","phase":"code-review","kind":"bug"}\n' "$id" >> "$d/feedback.jsonl"
  done
  for ((i = 0; i < ac; i++)); do id=$((id + 1))
    printf '{"entry_id":"e%s","outcome":"acted","phase":"code-review","kind":"bug"}\n' "$id" >> "$d/feedback.jsonl"
  done
  for ((i = 0; i < af; i++)); do id=$((id + 1))
    printf '{"entry_id":"e%s","outcome":"already-fixed","phase":"code-review","kind":"bug"}\n' "$id" >> "$d/feedback.jsonl"
  done
}

metric() { bash "$LEDGER_BIN" --metric --ledger "$1" 2>&1; }

echo "== a published cell rate carries its interval =="
make_ledger "$TMP/scored" 2 4
out="$(metric "$TMP/scored")"
cell="$(printf '%s' "$out" | grep 'bug / code-review' || true)"
if [ -z "$cell" ]; then
  bad "no cell line was printed at all: $(printf '%s' "$out" | head -c 160)"
else
  ok "a cell is published: $(printf '%s' "$cell" | sed 's/^ *//')"
  # The shape --health uses: "<n>%  95% CI [<lo>%, <hi>%]".
  if printf '%s' "$cell" | grep -Eq '[0-9]+%  95% CI \[[0-9.]+%, [0-9.]+%\]'; then
    ok "  and carries a 95% interval in the same shape --health prints"
  else
    bad "  but publishes a bare percent with no interval"
  fi
fi

echo "== the interval is the one --health would print, not a second implementation =="
# Cross-check against cp_ci called directly, so a divergent copy of the formula
# inside priest-ledger would be caught rather than merely looking plausible.
. "$REPO/lib/priest-lib.sh" 2>/dev/null
want="$(jq -rn "$PRIEST_CI_JQ"'
  "\(((2 * 100) / 6) | floor)%  95% CI \(cp_ci(2; 6))"' 2>/dev/null)"
if [ -z "$want" ]; then
  bad "could not compute the expected interval — the shared jq defs did not load"
elif printf '%s' "$cell" | grep -qF "$want"; then
  ok "the cell prints exactly what cp_ci gives: $want"
else
  bad "the cell's interval differs from cp_ci — got [$(printf '%s' "$cell" | sed 's/^ *//')], want to contain [$want]"
fi

echo "== the interval is over judgements (n), not over distinct entries =="
# The fixture above cannot see this: it gives every judgement its own entry, so
# n and entries are both 6 and either field renders the same string. That is the
# one axis priest-ledger's own comment calls load-bearing — the rate is computed
# over ROWS because that is what precision means, while the R8 floor counts
# distinct ENTRIES so five judgements of one finding cannot retire a cell.
# A store where the two differ is what tells them apart.
mkdir -p "$TMP/repeat"
: > "$TMP/repeat/entries.jsonl"; : > "$TMP/repeat/feedback.jsonl"
for ((i = 1; i <= 5; i++)); do
  printf '{"entry_id":"e%s","tags":{"kind":"bug"},"origin":{"run_branch":"b"},"anchor":{"confidence":"exact"}}\n' \
    "$i" >> "$TMP/repeat/entries.jsonl"
done
# 5 distinct entries, judged twice each: 5 not-useful and 5 acted over 10 rows.
# 5/10 is 50%; 5/5 would be 100%, so the two denominators are not confusable.
for ((i = 1; i <= 5; i++)); do
  printf '{"entry_id":"e%s","outcome":"not-useful","phase":"code-review","kind":"bug"}\n' "$i" >> "$TMP/repeat/feedback.jsonl"
  printf '{"entry_id":"e%s","outcome":"acted","phase":"code-review","kind":"bug"}\n' "$i" >> "$TMP/repeat/feedback.jsonl"
done
rcell="$(metric "$TMP/repeat" | grep 'bug / code-review' || true)"
rwant="$(jq -rn "$PRIEST_CI_JQ"'"\(((5 * 100) / 10) | floor)%  95% CI \(cp_ci(5; 10))"' 2>/dev/null)"
if [ -z "$rcell" ]; then
  bad "no cell published for 5 entries judged twice each"
elif printf '%s' "$rcell" | grep -qF "$rwant"; then
  ok "10 judgements over 5 entries publishes $rwant — the denominator is n"
else
  bad "the denominator is not n — got [$(printf '%s' "$rcell" | sed 's/^ *//')], want to contain [$rwant]"
fi

echo "== --health still carries its own intervals =="
# The control. The fix adds a shared definition to a second jq program; if that
# went wrong, the file it was borrowed from is where it would show.
if bash "$LEDGER_BIN" --health --ledger "$TMP/scored" 2>&1 | grep -Eq '95% CI \[[0-9.]+%, [0-9.]+%\]'; then
  ok "--health is unaffected"
else
  bad "--health stopped printing intervals — the shared definition broke"
fi

echo "== an empty denominator renders n=0, never 0% =="
# Every row already-fixed: rows exist, but `already-fixed` is excluded from both
# halves, so the cell set is empty. This used to print a bare section header with
# nothing under it — absent and silent, which is the failure R9 names.
make_ledger "$TMP/nodenom" 0 0 3
out="$(metric "$TMP/nodenom")"
if printf '%s' "$out" | grep -q 'n=0'; then
  ok "a store with no scoreable rows says n=0"
else
  bad "no n=0 line for a store with no scoreable rows: $(printf '%s' "$out" | head -c 200)"
fi
# A RENDERED RATE, not the prose. Both n=0 branches contain the sentence "never
# as 0%", so a blanket search for the string matches the disclaimer that exists
# to promise the opposite. Match the two shapes a rate can actually take: through
# pct(), and the bare form this fix removed.
if printf '%s' "$out" | grep -Eq '0%  95% CI|: 0% '; then
  bad "  and it rendered a 0% rate: $(printf '%s' "$out" | grep -E '0%  95% CI|: 0% ' | head -1)"
else
  ok "  and renders no 0% rate"
fi

echo "== an empty feedback store is also n=0 =="
make_ledger "$TMP/empty" 0 0 0
out="$(metric "$TMP/empty")"
if printf '%s' "$out" | grep -q 'n=0'; then
  ok "an empty store says n=0"
else
  bad "an empty store did not say n=0: $(printf '%s' "$out" | head -c 200)"
fi

echo "== below the R8 floor, no rate is published at all =="
# Four distinct entries against a floor of five. An interval on a sample this
# small would be honest but the repo's own rule is not to publish the rate.
make_ledger "$TMP/thin" 1 3
out="$(metric "$TMP/thin")"
if printf '%s' "$out" | grep -q 'no rate below'; then
  ok "a cell under the floor is withheld rather than published wide"
else
  bad "a sub-floor cell published something: $(printf '%s' "$out" | grep 'code-review' | head -c 160)"
fi

echo "== the present corpus, printed and not asserted (R7/R8) =="
# No threshold is checked here on purpose. This prints what the real store says
# so a reader of the suite sees the actual number; asserting on it would make the
# test a measurement of the corpus, and it would fail on the next judgement.
real="$(bash "$LEDGER_BIN" --metric 2>&1 | sed -n '1,12p' | sed 's/^/       /')"
printf 'note the live ledger reads:\n%s\n' "$real"
ok "the live rate is reported, and nothing is asserted against it"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
