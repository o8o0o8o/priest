#!/usr/bin/env bash
# tokens.test.sh — the tokens-so-far reading, and the honesty it owes.
#
# THE DEFECT THIS HOLDS. The measurement already existed and was already right;
# nothing scoped it. `token-usage.sh` invoked bare sums EVERY session transcript
# on the machine — 9,444,767,871 tokens over 461 transcripts on the development
# machine — and that figure is worse than useless because it has the units and
# shape of a run reading. `bin/priest-tokens` scopes it to one run's window.
#
# What is asserted here, in six groups:
#   0. THE STUB RESOLVES. Every figure assertion below depends on intercepting
#      the hook, and the interception is easy to get wrong in a way that is
#      invisible: `priest_plugin_root` validates a pin against ONE marker —
#      `.claude-plugin/plugin.json` naming `priest-crusher`. A stub carrying only
#      the usage hook does not resolve at all. So the first thing this file does
#      is prove the stub took effect; without that, groups 1-3 could pass against
#      whatever plugin happens to be installed, or fail for a reason that is not
#      the code.
#   1. the window START is the run's earliest recorded timestamp, asserted by
#      reading back the argv the stub was handed;
#   2. the window END closes at the last recorded timestamp for a FINISHED run
#      and stays open for a live one — the defect being that an unbounded figure
#      keeps growing after a run ends (measured: 382,897 during a run, 991,609 an
#      hour later, 839,087 bounded);
#   3. `counting_rule` travels with the figure, asserted against BOTH shapes, so
#      a main-loop-only count is never pooled with a subagent-inclusive one;
#   4. every unreadable case is a NAMED withheld reason and never `0`, including
#      the valid-window-but-no-figure case that is the common early-run state;
#   5. the command writes NOTHING into the run, and several runs each get a row.
#
# DEPENDS ON `jq` AND `git` ONLY, and that is deliberate rather than incidental:
# a sibling test in this repo hard-depended on a third interpreter and failed on
# a clone without it, for a reason that had nothing to do with the code under
# review. Both dependencies SKIP politely below; nothing else is reached for.
#
# Usage: bash tests/tokens.test.sh

set -uo pipefail

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
BIN="$REPO/bin"

command -v jq  >/dev/null 2>&1 || { echo "SKIP: jq not installed";  exit 77; }
command -v git >/dev/null 2>&1 || { echo "SKIP: git not installed"; exit 77; }
# `shasum` is checked LATER, immediately before the one group that needs it, and
# NOT here. It was here for one round and that was worse than the bug it fixed:
# a top-of-file skip exits before ANY group runs, so a machine without a hash
# tool lost the windowing, counting-rule, withheld-reason and multi-run coverage
# too — none of which touches hashing. Closing a hole by removing five groups'
# worth of checking is a larger regression than the hole.

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
export PRIEST_CONFIG=/dev/null
export PRIEST_ERROR_LOG="$TMP/errors.jsonl"
export PRIEST_LOG="$TMP/decisions.jsonl"

pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }
check(){ if [ "$2" = "$3" ]; then ok "$1 ($3)"; else bad "$1 — want '$3', got '$2'"; fi; }

# --- the stub plugin ---------------------------------------------------------
# THREE files, and the marker is not optional: priest_plugin_root tests for
# `.claude-plugin/plugin.json` naming priest-crusher and returns failure on a pin
# without it. The enumerator is stubbed too, so the runs this file reports are
# the fixture's and not the machine's.
STUB="$TMP/stub"; mkdir -p "$STUB/hooks" "$STUB/.claude-plugin"
printf '{"name":"priest-crusher","version":"0.0.0"}\n' > "$STUB/.claude-plugin/plugin.json"
ARGV_LOG="$TMP/argv.log"
mk_usage_hook() {   # $1 = the JSON body to emit (or the literal NOTJSON / FAIL)
  cat > "$STUB/hooks/token-usage.sh" <<HOOK
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "$ARGV_LOG"
case '$1' in
  NOTJSON) printf 'this is not json\n' ;;
  FAIL)    exit 3 ;;
  *)       printf '%s\n' '$1' ;;
esac
HOOK
  chmod +x "$STUB/hooks/token-usage.sh"
}
mk_enumerator() {   # $@ = branch:worktree pairs
  { printf '#!/usr/bin/env bash\ncat <<'"'"'JSON'"'"'\n['
    local first=1 p
    for p in "$@"; do
      [ $first -eq 1 ] || printf ','
      first=0
      printf '{"branch":"%s","worktree":"%s"}' "${p%%:*}" "${p#*:}"
    done
    printf ']\nJSON\n'
  } > "$STUB/priest-run-list"
  chmod +x "$STUB/priest-run-list"
}
export PRIEST_PLUGIN_ROOT="$STUB"
# THE ENUMERATOR IS INTERCEPTED BY ITS OWN SEAM NOW, not by the plugin root. It was
# a plugin hook, so pointing PRIEST_PLUGIN_ROOT at the stub was enough to make
# priest_enumerate_runs read the fixture's runs instead of the machine's. The
# enumerator is priest's own bin/priest-run-list and the plugin is not consulted, so
# PRIEST_RUN_LIST is what redirects it. The plugin root stays set because the stub
# also carries the usage hook, which IS still resolved that way.
export PRIEST_RUN_LIST="$STUB/priest-run-list"

# A fixture run: a worktree with a STATE.json whose history timestamps are known.
mk_run() {  # $1=worktree $2=branch $3=phase $4..=history timestamps
  local wt="$1" br="$2" ph="$3"; shift 3
  mkdir -p "$wt/.priest/priest-crusher/$br"
  local hist="[]" t
  for t in "$@"; do hist="$(jq -c --arg a "$t" '. + [{phase:"x",at:$a}]' <<<"$hist")"; done
  jq -n --arg p "$ph" --argjson h "$hist" '{phase:$p, expected_next_action:null, history:$h}' \
    > "$wt/.priest/priest-crusher/$br/STATE.json"
}

CLONE="$TMP/clone"; mkdir -p "$CLONE"; git -C "$CLONE" init -q . 2>/dev/null
WT1="$TMP/wt1"
mk_run "$WT1" "feat/one" "execute" "2026-03-01T10:00:00Z" "2026-03-01T11:00:00Z"
mk_enumerator "feat/one:$WT1"
mk_usage_hook '{"tokens_breakdown":{"output":12345},"counting_rule":"main-loop+subagents","since":"2026-03-01T10:00:00Z","messages":42}'

T() { "$BIN/priest-tokens" --repo "$CLONE" "$@"; }

# --- 0. the stub actually resolved -------------------------------------------
: > "$ARGV_LOG"
out="$(T --json 2>&1)"
check "self-check: the stubbed enumerator is the one being read" \
  "$(jq -r '(.rows | length)' <<<"$out" 2>/dev/null)" "1"
check "self-check: the stubbed usage hook was invoked (argv captured)" \
  "$([ -s "$ARGV_LOG" ] && echo yes)" "yes"
# The marker's necessity, asserted rather than assumed — it is why the stub has
# two files, and a future reader deleting the "unused" one needs to see it fail.
#
# AND the assertion is on the REAL observable, which is not what the first draft
# guessed. A pin lacking the marker does not make the command error out of
# `priest_plugin_root` — that function returns 1, the enumerator's `priest_die`
# fires inside a command substitution where it cannot take the parent down, and
# the result used to be an empty enumeration rendered as "No runs found": an
# UNREADABLE plugin reported as an EMPTY clone. So this asserts both halves — a
# non-zero exit, and that the words "No runs found" are NOT what a reader gets.
NOMARK="$TMP/nomark"; mkdir -p "$NOMARK/hooks"
cp "$STUB/hooks/token-usage.sh" "$NOMARK/hooks/token-usage.sh"
nomark_out="$(PRIEST_PLUGIN_ROOT="$NOMARK" "$BIN/priest-tokens" --repo "$CLONE" 2>&1)"
nomark_rc=$?
check "a pin without the marker file fails loudly" "$nomark_rc" "1"
case "$nomark_out" in
  *"No runs found"*) bad "an unreadable plugin was reported as an empty clone" ;;
  *"cannot locate"*) ok "the failure names the cause instead of reporting no runs" ;;
  *) bad "unexpected output for an unresolvable plugin root: [$nomark_out]" ;;
esac
[ "$fail" -eq 0 ] || { printf '\n%d passed, %d failed\n' "$pass" "$fail"; exit 1; }

# --- 1. the window START is the earliest recorded timestamp ------------------
: > "$ARGV_LOG"; T --json >/dev/null 2>&1
argv="$(cat "$ARGV_LOG")"
case "$argv" in
  *"--since 2026-03-01T10:00:00Z"*) ok "--since is the run's earliest history .at" ;;
  *) bad "--since was not the earliest history .at — argv was [$argv]" ;;
esac
case "$argv" in
  *"11:00:00"*) bad "--since used the LATEST timestamp, not the earliest" ;;
  *) ok "--since is not the latest timestamp" ;;
esac

# --- 2. the window END closes only for a finished run ------------------------
# The defect: without an upper bound a finished run's figure keeps absorbing
# whatever the session does next. Measured on a real completed run at 382,897
# during it and 991,609 an hour later, against 839,087 bounded.
# POSITIVE ASSERTION FIRST. The `*--until*` check below reports ok when $argv is
# EMPTY as well as when the flag is genuinely absent, and it is the only check
# for this behaviour — so on its own it would pass vacuously if a regression
# stopped the hook being invoked at all. This pins that the hook DID run for the
# live fixture before drawing any conclusion from what is missing from its argv.
case "$argv" in
  *"--since"*) ok "the live fixture really did invoke the hook, so the next check is not vacuous" ;;
  *) bad "the hook was never invoked for the live fixture — argv was [$argv]" ;;
esac
case "$argv" in
  *--until*) bad "a live run (phase execute) was given an upper bound" ;;
  *) ok "a live run's window stays open — 'so far' is the question" ;;
esac
WT2="$TMP/wt2"; mk_run "$WT2" "feat/done" "done" "2026-03-02T10:00:00Z" "2026-03-02T12:00:00Z"
mk_enumerator "feat/done:$WT2"
# `--all` IS REQUIRED HERE NOW, and the requirement is the point rather than a
# workaround: after the cost fix a plain listing does not read a finished run at
# all, so this group's own premise moved. Asking for it explicitly is what keeps
# the terminal-window assertion testing the window rather than the skip.
: > "$ARGV_LOG"; T --all --json >/dev/null 2>&1
argv_done="$(cat "$ARGV_LOG")"
case "$argv_done" in
  *"--until 2026-03-02T12:00:00Z"*) ok "a finished run's window closes at its last recorded timestamp" ;;
  *) bad "a finished run got no upper bound — argv was [$argv_done]" ;;
esac
row="$(T --all 2>&1 | head -1)"
case "$row" in
  *"-> 2026-03-02T12:00:00Z"*) ok "the closed window is visible on the row" ;;
  *) bad "the row does not show the closed window: [$row]" ;;
esac
mk_enumerator "feat/one:$WT1"
row_live="$(T 2>&1 | head -1)"
case "$row_live" in
  *"still open"*) ok "an open window says so on the row, so it is not read as final" ;;
  *) bad "an open window is indistinguishable from a closed one: [$row_live]" ;;
esac

# --- 3. counting_rule travels with the figure, BOTH shapes -------------------
mk_usage_hook '{"tokens_breakdown":{"output":111},"counting_rule":"main-loop+subagents"}'
r_both="$(T 2>&1 | head -1)"
mk_usage_hook '{"tokens_breakdown":{"output":111},"counting_rule":"main-loop"}'
r_main="$(T 2>&1 | head -1)"
case "$r_both" in *"main-loop+subagents"*) ok "the subagent-inclusive rule is named verbatim" ;;
  *) bad "rule missing from the row: [$r_both]" ;; esac
case "$r_main" in *"main-loop"*) ok "the main-loop-only rule is named verbatim" ;;
  *) bad "rule missing from the row: [$r_main]" ;; esac
if [ "$r_both" = "$r_main" ]; then
  bad "two different counting rules rendered identically — the figures would pool"
else
  ok "the two rules render differently, so the figures cannot be pooled"
fi

# --- 4. every absence is a NAMED reason, never 0 -----------------------------
figure_is_zero() { case "$1" in *" 0 output tokens"*) return 0 ;; *) return 1 ;; esac; }

mk_usage_hook '{"tokens_breakdown":{}}'
r="$(T 2>&1 | head -1)"
case "$r" in *"withheld — "*) ok "a valid window with no output figure is withheld, with a reason" ;;
  *) bad "no-figure case was not withheld: [$r]" ;; esac
case "$r" in *"too early"*) ok "the no-figure reason names the early-run cause" ;;
  *) bad "the no-figure reason does not distinguish itself: [$r]" ;; esac
figure_is_zero "$r" && bad "the no-figure case printed 0" || ok "the no-figure case never prints 0"

mk_usage_hook NOTJSON
r="$(T 2>&1 | head -1)"
case "$r" in *"not emit valid JSON"*) ok "a hook that exits 0 with unparseable output has its own reason" ;;
  *) bad "bad-JSON case not distinguished: [$r]" ;; esac
figure_is_zero "$r" && bad "the bad-JSON case printed 0" || ok "the bad-JSON case never prints 0"

mk_usage_hook FAIL
r="$(T 2>&1 | head -1)"
case "$r" in *"exited non-zero"*) ok "a hook exiting non-zero has its own reason" ;;
  *) bad "non-zero exit not distinguished: [$r]" ;; esac

WT3="$TMP/wt3"; mk_run "$WT3" "feat/nohist" "execute"
mk_enumerator "feat/nohist:$WT3"
mk_usage_hook '{"tokens_breakdown":{"output":1}}'
r="$(T 2>&1 | head -1)"
case "$r" in *"no history"*) ok "a run with no history is withheld for the right reason" ;;
  *) bad "empty-history case not distinguished: [$r]" ;; esac
figure_is_zero "$r" && bad "the empty-history case printed 0" || ok "the empty-history case never prints 0"

printf '{ not json' > "$WT3/.priest/priest-crusher/feat/nohist/STATE.json"
r="$(T 2>&1 | head -1)"
case "$r" in *"could not be read as JSON"*) ok "an unreadable state file is withheld for the right reason" ;;
  *) bad "unreadable-state case not distinguished: [$r]" ;; esac

# --- 5. it writes nothing, and reports one row per run -----------------------
mk_usage_hook '{"tokens_breakdown":{"output":777},"counting_rule":"main-loop"}'
WT4="$TMP/wt4"; mk_run "$WT4" "feat/a" "execute" "2026-04-01T00:00:00Z"
WT5="$TMP/wt5"; mk_run "$WT5" "feat/b" "execute" "2026-04-02T00:00:00Z"
WT6="$TMP/wt6"; mk_run "$WT6" "feat/c" "execute" "2026-04-03T00:00:00Z"
# One fixture carries a run clock, one deliberately does not: a missing sidecar
# must be a stated convention (absent before, absent after) and not an error.
printf '{"started":"2026-04-01T00:00:00Z"}' > "$WT4/.priest/priest-crusher/feat/a/.run-clock.json"
mk_enumerator "feat/a:$WT4" "feat/b:$WT5" "feat/c:$WT6"

# THREE STATES, and the `&&`/`||` one-liner could only express two. The first
# draft was `[ -f ] && shasum | awk || printf absent`, whose `||` tests the
# PIPELINE's status — which is awk's, and awk exits 0 on empty input. So a
# missing or broken hash tool on an EXISTING file yielded neither a hash nor
# `absent` but the empty string, and the before/after comparison then passed by
# comparing "" against "" — a vacuous pass in the one assertion that proves the
# reader writes nothing. Reproduced with a nonexistent hash command.
# THE HASH DEPENDENCY, scoped to the group that has it. Only the write-nothing
# comparisons below need a hash tool, and a missing one is dangerous there
# specifically: it makes every comparison match a sentinel against itself and
# pass while checking nothing — first as "" == "" when a pipeline's exit status
# was misread, then as UNHASHABLE == UNHASHABLE when the first fix renamed the
# sentinel without changing the shape. So this group announces the gap and does
# not run its own comparisons, while every group above it still runs.
HASH_OK=yes
command -v shasum >/dev/null 2>&1 || HASH_OK=no
if [ "$HASH_OK" = no ]; then
  printf 'SKIP (group 5 write-nothing checks only): shasum not installed — the\n'
  printf '  hash comparisons cannot be evidence without it, and a sentinel matched\n'
  printf '  against itself would pass while checking nothing. Groups 0-4 above ran.\n'
fi

hash_or_absent() {
  [ -f "$1" ] || { printf 'absent'; return 0; }
  local out
  out="$(shasum "$1" 2>/dev/null)" || { printf 'UNHASHABLE'; return 0; }
  [ -n "$out" ] || { printf 'UNHASHABLE'; return 0; }
  printf '%s' "${out%% *}"
}
S_A="$WT4/.priest/priest-crusher/feat/a/STATE.json"; C_A="$WT4/.priest/priest-crusher/feat/a/.run-clock.json"
S_B="$WT5/.priest/priest-crusher/feat/b/STATE.json"; C_B="$WT5/.priest/priest-crusher/feat/b/.run-clock.json"
before_sa="$(hash_or_absent "$S_A")"; before_ca="$(hash_or_absent "$C_A")"
before_sb="$(hash_or_absent "$S_B")"; before_cb="$(hash_or_absent "$C_B")"
# ALL THREE fixtures, not two. WT6 is enumerated by mk_enumerator and therefore
# read by every invocation this group makes, but the first draft hashed and
# listed only WT4 and WT5 — so a write into WT6 would have gone unseen while
# this group reported "no file was created or removed anywhere under the runs".
# Gate B found it. Note the shape: rounds 1-3 all hardened the COMPARISON in
# this block and none of them asked whether the fixture set the comparison ran
# against was complete. A check can be non-vacuous and still be pointed at the
# wrong subject.
S_C="$WT6/.priest/priest-crusher/feat/c/STATE.json"; C_C="$WT6/.priest/priest-crusher/feat/c/.run-clock.json"
before_sc="$(hash_or_absent "$S_C")"; before_cc="$(hash_or_absent "$C_C")"
before_ls="$(find "$WT4/.priest" "$WT5/.priest" "$WT6/.priest" -type f | sort)"

check "three runs give three rows" "$(T --json 2>/dev/null | jq -r '.rows | length')" "3"
check "--run narrows to exactly one" "$(T --run feat/b --json 2>/dev/null | jq -r '.rows | length')" "1"
check "--run reports the run it was asked for" \
  "$(T --run feat/b --json 2>/dev/null | jq -r '.rows[0].run')" "feat/b"
if T --run no/such-run >/dev/null 2>&1; then
  bad "--run naming nothing exited 0 — an empty success is indistinguishable from a real one"
else
  ok "--run naming nothing refuses with a non-zero exit"
fi

if [ "$HASH_OK" = yes ]; then
check "STATE.json unchanged (fixture with a clock)"     "$(hash_or_absent "$S_A")" "$before_sa"
check "run clock unchanged (fixture with a clock)"      "$(hash_or_absent "$C_A")" "$before_ca"
check "STATE.json unchanged (fixture without a clock)"  "$(hash_or_absent "$S_B")" "$before_sb"
check "a missing run clock is still missing afterwards" "$(hash_or_absent "$C_B")" "$before_cb"
check "STATE.json unchanged (the third fixture, enumerated by every call here)" "$(hash_or_absent "$S_C")" "$before_sc"
check "run clock unchanged (the third fixture)"                                 "$(hash_or_absent "$C_C")" "$before_cc"
check "self-check: the no-clock fixture really had none" "$before_cb" "absent"
# THE SECOND LOCK, and the one that closes the SHAPE rather than an instance. The
# three comparisons above are only evidence if their operands are real hashes; a
# sentinel compared against itself passes without checking anything, which is how
# this exact group passed 33/0 on a machine with no hash tool. Asserted for each
# operand rather than once, because one real hash does not vouch for the others.
for _v in "$before_sa" "$before_ca" "$before_sb" "$before_sc"; do
  case "$_v" in
    UNHASHABLE|absent|"") bad "a hash comparison operand is the sentinel [$_v] — the check would pass without checking" ;;
    *) ok "a hash comparison operand is a real hash, not a sentinel" ;;
  esac
done
fi
if [ "$before_ls" = "$(find "$WT4/.priest" "$WT5/.priest" "$WT6/.priest" -type f | sort)" ]; then
  ok "no file was created or removed anywhere under the runs"
else
  bad "the run directories changed — the reader wrote something"
fi

# --- 7. a finished run is not re-read on a listing -----------------------------
# THE COST FIX, and it is a functional criterion rather than a performance nit:
# the ask was "readable DURING a run" and the hook rescans every transcript on
# the machine per invocation, so reading every run measured 49 SECONDS on a clone
# with 22 of them against 2s for priest-progress. Eight code-review rounds and
# two adversarial passes all missed it, because every one of them measured
# correctness and none measured cost. A finished run's window is closed and its
# figure final, so re-deriving it on a listing buys nothing.
FIN="$TMP/fin"; mkdir -p "$FIN"; git -C "$FIN" init -q . 2>/dev/null
WTD="$TMP/wt-done"; mk_run "$WTD" "feat/finished" "done" "2026-05-01T10:00:00Z" "2026-05-01T11:00:00Z"
WTL="$TMP/wt-live"; mk_run "$WTL" "feat/living"  "execute" "2026-05-02T10:00:00Z"
mk_enumerator "feat/finished:$WTD" "feat/living:$WTL"
mk_usage_hook '{"tokens_breakdown":{"output":555},"counting_rule":"main-loop"}'
F() { "$BIN/priest-tokens" --repo "$FIN" "$@"; }

: > "$ARGV_LOG"
fin_out="$(F 2>&1)"
# The hook must have been invoked for the LIVE run and not the finished one, so
# the argv log carries exactly one entry. Asserted on the count, because "the
# finished row says finished" would pass even if the hook had been called anyway.
check "the hook is invoked once, not twice, when one of two runs is finished" \
  "$(grep -c . "$ARGV_LOG" | tr -d ' ')" "1"
case "$fin_out" in
  *"finished — its figure is final"*) ok "a finished run says why it was not read" ;;
  *) bad "the finished run's row does not explain itself: [$fin_out]" ;;
esac
case "$fin_out" in
  *"555 output tokens"*) ok "the live run still gets its figure" ;;
  *) bad "the live run lost its figure: [$fin_out]" ;;
esac

# --all is the opt-in for the expensive form, and --run reads a finished run by
# name — both must actually invoke the hook for it.
: > "$ARGV_LOG"; F --all >/dev/null 2>&1
check "--all reads both runs" "$(grep -c . "$ARGV_LOG" | tr -d ' ')" "2"
: > "$ARGV_LOG"; fin_named="$(F --run feat/finished 2>&1)"
check "--run reads a finished run by name" "$(grep -c . "$ARGV_LOG" | tr -d ' ')" "1"
case "$fin_named" in
  *"555 output tokens"*) ok "naming a finished run gives its figure" ;;
  *) bad "naming a finished run withheld it: [$fin_named]" ;;
esac
# And the cost is STATED, not left for a user to discover by waiting.
help_out="$("$BIN/priest-tokens" --help 2>&1)"
case "$help_out" in
  *"49s"*) ok "the help states the measured cost" ;;
  *) bad "the help does not state what the command costs" ;;
esac

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
