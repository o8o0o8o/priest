#!/usr/bin/env bash
# progress.test.sh — the readout, and the four ways it could quietly start lying.
#
# `priest-progress` is a display, and a display's failures are not loud. It does
# not crash when it is wrong; it prints a plausible number. So the cases below
# are weighted almost entirely toward the claims that would still LOOK fine:
#
#   1. It must not cap the bar at 100%. Thirteen of the twenty-three corpus runs
#      that carry both an estimate and an actual duration finished past it, two of
#      them past 500%. A bar that fills and stops reports the single most useful
#      fact — this run has burned five times what it predicted — as "nearly done".
#   2. It must WITHHOLD the bar rather than draw it at 0% when the run clock
#      cannot be believed. An empty bar is a claim that no time has passed, which
#      is a different statement from "I could not tell", and only one of them is
#      true when the clock is absent or stale.
#   3. It must not confuse "has not happened yet" with "was not written down".
#      An empty rounds[] at `execute` means review is ahead of the run; the same
#      empty array at `handover` means review already happened and recorded
#      nothing. Two corpus runs are in the second state, so this is observed.
#   4. It must write nothing. Checking on progress cannot add rows to the
#      calibration corpus, or the corpus counts how often somebody looked.
#
# The fifth case is structural rather than behavioural: the driver must not know
# anything about priest-crusher. That is checked twice — once by grep, and once by
# actually pointing it at a different adapter and watching it render.
#
# Usage: bash tests/progress.test.sh

set -uo pipefail

# --- settings isolation ---------------------------------------------------
# The resolver skips any path that is not a regular file, so /dev/null reads as
# "nothing configured" — and it needs no cleanup, which matters because the EXIT
# trap installed further down would overwrite one added here.
export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"
# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
PROG="$REPO/bin/priest-progress"
pass=0; fail=0

ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

command -v jq  >/dev/null 2>&1 || { echo "SKIP: jq not installed";  exit 77; }
command -v git >/dev/null 2>&1 || { echo "SKIP: git not installed"; exit 77; }
[ -x "$PROG" ] || { echo "FAIL: $PROG not executable"; exit 1; }

# The stub-adapter scaffolding that used to live here was removed with the adapter
# layer: it copied a fake adapter into a TRACKED directory, so it needed a signal
# trap rather than a trailing `rm` to keep an interrupt from leaving the fake
# behind for the next `git add -A`. Nothing is copied into the repo any more, so
# the trap only has to remove $TMP — which is why this is three lines instead of
# fifteen. See "driver carries no plugin knowledge" below for what replaced the
# case itself.
TMP="$(mktemp -d)"
cleanup() { rm -rf "$TMP"; return 0; }
trap cleanup EXIT INT TERM HUP
CLONE="$TMP/target"
mkdir -p "$CLONE"; git -C "$CLONE" init -q
git -C "$CLONE" config user.email t@t.t; git -C "$CLONE" config user.name t
echo x > "$CLONE/f"; git -C "$CLONE" add f; git -C "$CLONE" commit -qm init

mk() { mkdir -p "$CLONE/.priest/priest-crusher/$1"; printf '%s' "$2" > "$CLONE/.priest/priest-crusher/$1/STATE.json"; }
clock() { printf '%s' "$2" > "$CLONE/.priest/priest-crusher/$1/.run-clock.json"; }
run()  { "$PROG" --repo "$CLONE" "$@" 2>/dev/null; }

# Capture, then match — never `run | grep -q`. `grep -q` exits on its first hit
# and closes the pipe; under `pipefail` the SIGPIPE'd producer sets the whole
# pipeline non-zero, so a matching assertion reads as a failure. Every case below
# snapshots the render into a variable first.
has() { printf '%s' "$1" | grep -q -- "$2"; }

iso() { # epoch -> ISO-8601 Z
  date -u -r "$1" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -d "@$1" +%Y-%m-%dT%H:%M:%SZ
}
NOW="$(date +%s)"

# ── conventions ──────────────────────────────────────────────────────────────
# The prologue every bin/ command shares, plus the arg contract. A command that
# resolved its lib by a relative path works from the repo and breaks from an
# installed symlink, which is the failure this shape exists to prevent.
c_ok=1
grep -q 'priest_self()'           "$PROG" || c_ok=0
grep -q 'priest_trap_errors "\$@"' "$PROG" || c_ok=0
grep -q 'priest_require jq'        "$PROG" || c_ok=0
"$PROG" --help >/dev/null 2>&1     || c_ok=0
"$PROG" --nope >/dev/null 2>&1     && c_ok=0   # unknown args are refused
# --repo is repeatable, and an empty clone still exits 0 rather than failing.
# Two DISTINCT clones, because passing the same path twice proves only that the
# flag parses — the claim is that both targets are enumerated.
CLONE2="$TMP/target2"
mkdir -p "$CLONE2"; git -C "$CLONE2" init -q
git -C "$CLONE2" config user.email t@t.t; git -C "$CLONE2" config user.name t
echo y > "$CLONE2/f"; git -C "$CLONE2" add f; git -C "$CLONE2" commit -qm init
mkdir -p "$CLONE2/.priest/priest-crusher/feat/second"
printf '%s' '{"branch":"feat/second","phase":"execute","title":"second clone","gates":{}}' \
  > "$CLONE2/.priest/priest-crusher/feat/second/STATE.json"
mkdir -p "$CLONE/.priest/priest-crusher/feat/first"
printf '%s' '{"branch":"feat/first","phase":"execute","title":"first clone","gates":{}}' \
  > "$CLONE/.priest/priest-crusher/feat/first/STATE.json"
both="$("$PROG" --repo "$CLONE" --repo "$CLONE2" --json 2>/dev/null)"
printf '%s' "$both" | jq -e 'map(.branch) | (index("feat/first") != null) and (index("feat/second") != null)' \
  >/dev/null 2>&1 || c_ok=0
rm -rf "$CLONE/.priest/priest-crusher/feat/first" "$CLONE2"
[ "$c_ok" -eq 1 ] && ok "conventions" || bad "conventions — prologue, --help, arg refusal or repeatable --repo"

# ── the fixtures ─────────────────────────────────────────────────────────────

# At `execute`: review has genuinely not run yet.
mk "feat/early" '{
  "branch":"feat/early","phase":"execute","title":"early run","approved":true,
  "expected_next_action":"auto-continue","base":"aaa",
  "effort":{"tier":"light","difficulty":1,"risk":0},
  "estimate":{"duration_min":60},
  "requirements":[{"status":"pending"},{"status":"pending"}],
  "gates":{"code_review":{"rounds":[]},"gate_b":{"passes":[]},
           "loop_budget":{"acked_through":0},"merge":{"required":false,"acked":false}}}'

# At `handover` with the same empty array: review is already behind the run.
# Also carries a non-null `preview` object, so the ladder must grow a rung.
mk "feat/late" '{
  "branch":"feat/late","phase":"handover","title":"late run","approved":true,
  "expected_next_action":"user-approval","base":"bbb",
  "effort":{"tier":"standard","difficulty":3,"risk":2},
  "estimate":{"duration_min":100},
  "preview":{"status":"verified"},
  "requirements":[{"status":"done"}],
  "gates":{"code_review":{"rounds":[]},
           "gate_b":{"passes":[{"n":1,"scope":"full","blockers":0,"reopened":0,"self_inflicted":true},
                               {"n":2,"scope":"re-attack","blockers":0,"reopened":1,"self_inflicted":true}]},
           "loop_budget":{"acked_through":12},"merge":{"required":true,"acked":false}}}'

# A live clock: 1005 minutes against a 118-minute estimate — the real corpus
# shape that renders at 851%.
mk "feat/overrun" '{
  "branch":"feat/overrun","phase":"review","title":"overrun run","approved":true,
  "expected_next_action":"auto-continue","base":"ccc",
  "effort":{"tier":"standard","difficulty":4,"risk":3},
  "estimate":{"duration_min":118},
  "gates":{"code_review":{"rounds":[{"n":1,"blockers":0,"required":2,"reopened":1}]},
           "gate_b":{"passes":[]},"loop_budget":{"acked_through":4},
           "merge":{"required":false,"acked":false}}}'
clock "feat/overrun" "{\"created_at\":\"$(iso $((NOW - 60300)))\",\"updated_at\":\"$(iso "$NOW")\",\"base\":\"ccc\",\"sealed\":false}"

# ── ladder-conditional ───────────────────────────────────────────────────────
# The post-PR rungs are earned, not printed by default. feat/late entered
# `preview`, feat/early entered nothing, so their ladders differ in length —
# which is also why the position is "6 of 8" and never a percentage.
early_total="$(run --json | jq -r '.[] | select(.branch=="feat/early") | .total')"
late_total="$(run --json  | jq -r '.[] | select(.branch=="feat/late")  | .total')"
late_has_preview="$(run --json | jq -r '.[] | select(.branch=="feat/late") | (.ladder | index("preview") != null)')"
early_has_preview="$(run --json | jq -r '.[] | select(.branch=="feat/early") | (.ladder | index("preview") != null)')"
if [ "$early_total" = "8" ] && [ "$late_total" = "9" ] \
   && [ "$late_has_preview" = "true" ] && [ "$early_has_preview" = "false" ]; then
  ok "ladder-conditional"
else
  bad "ladder-conditional — early=$early_total late=$late_total preview(late)=$late_has_preview preview(early)=$early_has_preview"
fi

# ── not-yet-vs-not-recorded ──────────────────────────────────────────────────
# The same empty array, two different truths, decided by the phase pointer.
early_rev="$(run --json | jq -r '.[] | select(.branch=="feat/early") | (.loops[] | select(.label=="review")).state')"
late_rev="$(run --json  | jq -r '.[] | select(.branch=="feat/late")  | (.loops[] | select(.label=="review")).state')"
if [ "$early_rev" = "not-yet-run" ] && [ "$late_rev" = "not-recorded" ]; then
  ok "not-yet-vs-not-recorded"
else
  bad "not-yet-vs-not-recorded — execute gave '$early_rev' (want not-yet-run), handover gave '$late_rev' (want not-recorded)"
fi
# And the words reach the reader, not just the JSON.
BLK="$(run)"
if has "$BLK" 'not yet run' && has "$BLK" 'already past this phase'; then
  ok "not-yet-vs-not-recorded-rendered"
else
  bad "not-yet-vs-not-recorded-rendered — the block output does not distinguish them in words"
fi

# ── counters ─────────────────────────────────────────────────────────────────
# A non-zero acked_through is a denominator; a zero one is not a denominator at
# all, because "3 rounds of 0" reads as a bound that was blown rather than one
# nobody set. Two self-inflicted passes raise the stop signal (CONTRACT §231).
J="$(run --json)"
lp() { printf '%s' "$J" | jq -r --arg b "$1" --arg l "$2" --arg f "$3" \
        '.[] | select(.branch==$b) | (.loops[] | select(.label==$l)) | .[$f]'; }
over_budget="$(lp feat/overrun review budget)"
early_budget="$(lp feat/early  review budget)"
late_stop="$(lp feat/late      gate-b stop_signal)"
early_stop="$(lp feat/early    gate-b stop_signal)"
over_n="$(lp feat/overrun      review n)"
if [ "$over_budget" = "4" ] && [ "$early_budget" = "null" ] \
   && [ "$late_stop" != "null" ] && [ "$early_stop" = "null" ] && [ "$over_n" = "1" ]; then
  ok "counters"
else
  bad "counters — budget overrun=$over_budget early=$early_budget stop late=$late_stop early=$early_stop n=$over_n"
fi
BLK="$(run)"
if has "$BLK" 'of 4 acked' && has "$BLK" 'stop signal'; then
  ok "counters-rendered"
else
  bad "counters-rendered — the budget denominator or the stop signal never reaches the output"
fi

# ── bar-uncapped ─────────────────────────────────────────────────────────────
# The whole point. 1005 minutes against 118 is 851%, and it must render as a
# number above 100 rather than as a full bar.
pct="$(run --json | jq -r '.[] | select(.branch=="feat/overrun") | .bar.pct')"
BLK="$(run)"
if [ -n "$pct" ] && [ "$pct" -gt 800 ] 2>/dev/null && has "$BLK" "${pct}%"; then
  ok "bar-uncapped"
else
  bad "bar-uncapped — pct='$pct' (want >800 and present in the rendered output)"
fi

# ── bar-withheld ─────────────────────────────────────────────────────────────
# Three ways the clock stops being believable. None of them may print 0%.
w_noclock="$(run --json | jq -r '.[] | select(.branch=="feat/early") | .bar.withheld_reason')"

clock "feat/late" "{\"created_at\":\"$(iso $((NOW - 7200)))\",\"updated_at\":\"$(iso $((NOW - 7200)))\",\"base\":\"bbb\",\"sealed\":false}"
touch "$CLONE/.priest/priest-crusher/feat/late/STATE.json"
w_behind="$(run --json | jq -r '.[] | select(.branch=="feat/late") | .bar.withheld_reason')"

mk "feat/wrongclock" '{
  "branch":"feat/wrongclock","phase":"review","title":"stale folder","approved":true,
  "expected_next_action":"auto-continue","base":"NEW",
  "effort":{"tier":"light"},"estimate":{"duration_min":30},
  "gates":{"code_review":{"rounds":[]},"gate_b":{"passes":[]},"loop_budget":{"acked_through":0},"merge":{"required":false}}}'
clock "feat/wrongclock" "{\"created_at\":\"$(iso $((NOW - 600)))\",\"updated_at\":\"$(iso "$NOW")\",\"base\":\"OLD\",\"sealed\":true}"
w_other="$(run --json | jq -r '.[] | select(.branch=="feat/wrongclock") | .bar.withheld_reason')"

BLK="$(run)"
zero_pct=0
printf '%s' "$BLK" | grep -qE '(^|[^0-9])0%' && zero_pct=1

if [ "$w_noclock" = "no-clock" ] && [ "$w_behind" = "clock-behind-state" ] \
   && [ "$w_other" = "clock-from-another-run" ] && [ "$zero_pct" -eq 0 ] \
   && has "$BLK" 'bar withheld'; then
  ok "bar-withheld"
else
  bad "bar-withheld — noclock=$w_noclock behind=$w_behind other=$w_other printed-0%=$zero_pct"
fi

# ── calibration-once ─────────────────────────────────────────────────────────
# Once per invocation, not once per run. A caveat repeated on every row stops
# being read by the third one.
cal="$(run | grep -c 'elapsed is a lower' || true)"
rows="$(run --json | jq 'length')"
if [ "$cal" -eq 1 ] && [ "$rows" -ge 3 ]; then
  ok "calibration-once"
else
  bad "calibration-once — printed $cal times across $rows runs (want exactly 1)"
fi

# ── reqs-and-tier ────────────────────────────────────────────────────────────
# The requirements count carries its label wherever it appears, and the tier is
# read from where state actually puts it. The decoy matters: `.tier` looks like
# the obvious path and is not the one priest-crusher writes.
mk "feat/decoy" '{
  "branch":"feat/decoy","phase":"execute","title":"decoy","approved":true,
  "expected_next_action":"auto-continue","tier":"WRONG",
  "effort":{"tier":"heavy","difficulty":7,"risk":1},
  "gates":{"code_review":{"rounds":[]},"gate_b":{"passes":[]}}}'
decoy_tier="$(run --json | jq -r '.[] | select(.branch=="feat/decoy") | .tier')"
BLK="$(run)"
if [ "$decoy_tier" = "heavy" ] && has "$BLK" 'fills at handover'; then
  ok "reqs-and-tier"
else
  bad "reqs-and-tier — tier read as '$decoy_tier' (want heavy, not WRONG) or the handover label is missing"
fi

# ── unreadable-state ─────────────────────────────────────────────────────────
# Truncated mid-write, outright invalid, and present-but-unreadable all land on
# the same explicit row. The run stays on the board and the exit code does not
# move: a run that vanished from the display reads as "no such run", which is the
# one thing it is not.
#
# A FOURTH shape — the file absent entirely — is deliberately NOT asserted here,
# and the reason is worth recording rather than papering over. The enumerator
# lists a run only by finding its STATE.json, so a listed-but-missing path can
# only arise from a race between the listing and the read. The guard for it is
# real and correct, but no fixture can drive it, and a case that cannot fail is
# not evidence. The three shapes below are the ones a test can actually produce.
mk "feat/torn" '{"branch":"feat/torn","phase":"rev'
mk "feat/garbage" 'not json at all'
torn="$(run --json | jq -r '.[] | select(.branch=="feat/torn") | .readable')"
garb="$(run --json | jq -r '.[] | select(.branch=="feat/garbage") | .readable')"

# Present but unreadable. Skipped when the suite runs as a user that can read
# anything regardless of mode, since there the fixture proves nothing.
noperm_ok=1
mk "feat/noperm" '{"branch":"feat/noperm","phase":"execute","gates":{}}'
chmod 000 "$CLONE/.priest/priest-crusher/feat/noperm/STATE.json" 2>/dev/null || noperm_ok=0
if [ "$noperm_ok" -eq 1 ] && ! jq empty "$CLONE/.priest/priest-crusher/feat/noperm/STATE.json" >/dev/null 2>&1; then
  noperm="$(run --json | jq -r '.[] | select(.branch=="feat/noperm") | .readable')"
else
  noperm="false"   # running with override-everything privileges; not a real case here
fi
chmod 644 "$CLONE/.priest/priest-crusher/feat/noperm/STATE.json" 2>/dev/null || true
rm -rf "$CLONE/.priest/priest-crusher/feat/noperm"

run >/dev/null 2>&1; rc=$?
BLK="$(run)"
if [ "$torn" = "false" ] && [ "$garb" = "false" ] && [ "$noperm" = "false" ] \
   && [ "$rc" -eq 0 ] && has "$BLK" 'UNREADABLE'; then
  ok "unreadable-state"
else
  bad "unreadable-state — torn=$torn garbage=$garb unreadable=$noperm exit=$rc"
fi

# ── missing-fields ───────────────────────────────────────────────────────────
# Valid JSON, no fields. Every absence must stay an absence: a missing phase is
# not `define`, a missing rounds[] is not `0 rounds`, a missing tier is not
# `standard`. Each of those defaults is plausible, which is what makes it unsafe.
mk "feat/sparse" '{"branch":"feat/sparse","gates":{}}'
sparse="$(run --json | jq -c '.[] | select(.branch=="feat/sparse") | {phase,position,tier,rev:((.loops[]|select(.label=="review")).state),revn:((.loops[]|select(.label=="review")).n),est:.estimate_min}')"
if [ "$sparse" = '{"phase":null,"position":null,"tier":null,"rev":"unknown","revn":null,"est":null}' ]; then
  ok "missing-fields"
else
  bad "missing-fields — got $sparse"
fi

# ── stable-order ─────────────────────────────────────────────────────────────
# Two renders of an unchanged clone must be byte-identical, or a caller diffing
# the output sees churn that no run produced.
a="$(run)"; b="$(run)"
if [ "$a" = "$b" ] && [ -n "$a" ]; then
  ok "stable-order"
else
  bad "stable-order — two renders of an unchanged clone differ"
fi

# ── stale-sec-threshold ──────────────────────────────────────────────────────
# The flag has to CHANGE the answer, or it is decoration. feat/late's clock is
# two hours behind its state file: withheld under the 600s default, shown once
# the tolerance is widened past the lag. A flag that parses but never moves a
# decision is the shape a test should refuse to accept.
sv_default="$(run --json | jq -r '.[] | select(.branch=="feat/late") | .bar.state')"
sv_wide="$(run --stale-sec 99999 --json | jq -r '.[] | select(.branch=="feat/late") | .bar.state')"
if [ "$sv_default" = "withheld" ] && [ "$sv_wide" = "shown" ]; then
  ok "stale-sec-threshold"
else
  bad "stale-sec-threshold — default gave '$sv_default' (want withheld), --stale-sec 99999 gave '$sv_wide' (want shown)"
fi

# ── tick-alias ───────────────────────────────────────────────────────────────
# --tick is documented as an alias for --line. An alias nothing invokes is an
# alias nobody knows is broken.
if [ "$(run --tick)" = "$(run --line)" ] && [ -n "$(run --tick)" ]; then
  ok "tick-alias"
else
  bad "tick-alias — --tick and --line do not produce identical output"
fi

# ── sanitised-display ────────────────────────────────────────────────────────
# `--line` documents itself as one line per run. A run's own STATE.json supplies
# `branch` and `title`, so a newline in either lets one run print a second,
# forged status row — indistinguishable from a real run reported as blocked. The
# enumerator strips its own copies; these come from the state file and have to be
# stripped too.
# Every string a run controls, not just the obvious two: `expected_next_action`
# reaches the same one-line-per-run renderer through its fallback branch, and a
# round's `scope` reaches block mode. The first version of the fix cleaned three
# named fields and left `expected_next_action` open, so this fixture injects
# through four different paths at once.
#
# Three DIFFERENT separators, deliberately: a plain newline, U+2028 LINE
# SEPARATOR and U+2029 PARAGRAPH SEPARATOR. The second version of the fix used
# \p{Cc}, which covers the newline and neither of the others -- and JavaScript
# and Python both split lines on all three. A fixture that only ever injects a
# newline cannot tell a correct character class from a plausibly-named one.
mk "feat/inject" '{
  "branch":"feat/inject\nFAKE  ·  BLOCKED ON YOU  ·  handover 7/8",
  "title":"line one\u2029FAKE-TITLE-ROW",
  "phase":"execute","approved":true,
  "expected_next_action":"odd\u2028FAKE-ENA-ROW  ·  handover 7/8",
  "effort":{"tier":"light"},
  "gates":{"code_review":{"rounds":[{"n":1,"scope":"full\nFAKE-SCOPE-ROW","blockers":0,"reopened":0}]},
           "gate_b":{"passes":[]}}}'
LIN="$(run --line)"; BLKI="$(run)"
inject_row="$(printf '%s\n' "$LIN" | grep -c 'feat/inject' || true)"
forged_line="$(printf '%s\n' "$LIN" | grep -cE '^FAKE' || true)"
forged_blk="$(printf '%s\n' "$BLKI" | grep -cE '^FAKE' || true)"

# The `^FAKE` anchors above CANNOT see U+2028/U+2029: grep splits records on LF
# and nothing else, so those two assertions read 0 whether the separators were
# stripped or not. That is the whole defect they were added to catch, and on
# their own they would pass a revert of the character class straight through.
# So the real check is byte-level — the separators must not be in the output at
# all — plus a line count taken the way a non-shell consumer takes it.
sep_bytes="$(printf '%s' "$LIN$BLKI" | od -An -tx1 | tr -s ' ' '\n' | grep -cE '^(a8|a9)$' || true)"
if command -v python3 >/dev/null 2>&1; then
  py_lines="$(printf '%s' "$LIN" | python3 -c 'import sys; print(len(sys.stdin.read().splitlines()))')"
  sh_lines="$(printf '%s\n' "$LIN" | grep -c '' || true)"
else
  py_lines=0; sh_lines=0   # no python: the byte check below still binds
fi

if [ "$inject_row" -eq 1 ] && [ "$forged_line" -eq 0 ] && [ "$forged_blk" -eq 0 ] \
   && [ "$sep_bytes" -eq 0 ] && [ "$py_lines" -eq "$sh_lines" ]; then
  ok "sanitised-display"
else
  bad "sanitised-display — $inject_row rows, $forged_line forged tick lines, $forged_blk forged block lines, $sep_bytes separator bytes surviving, python saw $py_lines lines where the shell saw $sh_lines"
fi
rm -rf "$CLONE/.priest/priest-crusher/feat/inject"

# ── fallback-and-unreadable-sanitised ────────────────────────────────────────
# The path that survived five review rounds and two adversarial passes.
#
# Every sanitising fixture before this one set `.branch` in STATE.json, so the
# row always carried a cleaned value and `.branch = (.branch // $b)` never fired.
# But the fallback's value does not come from state at all — it comes from the
# run's DIRECTORY NAME, via the enumerator. Two rows reach a renderer carrying it:
# a readable run whose state omits `.branch`, and an unreadable state file, whose
# row is built from `$b` alone. Neither was covered, and both rendered raw.
#
# Two reviewers separately reasoned this path was unreachable, on the grounds that
# state and enumerator gate on the same condition. They were right about state and
# wrong about the directory name, which is why this case asserts rather than argues.
SEP="$(printf '\342\200\250')"     # U+2028, as bytes — portable to bash 3.2

FB="$CLONE/.priest/priest-crusher/feat/fb${SEP}FAKE-FALLBACK-ROW"
mkdir -p "$FB"
printf '%s' '{"phase":"execute","approved":true,"expected_next_action":"auto-continue",
  "effort":{"tier":"light"},"gates":{"code_review":{"rounds":[]},"gate_b":{"passes":[]}}}' \
  > "$FB/STATE.json"

UN="$CLONE/.priest/priest-crusher/feat/bad${SEP}FAKE-UNREADABLE-ROW"
mkdir -p "$UN"
printf '%s' 'not json' > "$UN/STATE.json"

FBL="$(run --line)"; FBJ="$(run --json)"
fb_sep="$(printf '%s' "$FBL" | od -An -tx1 | tr -s ' ' '\n' | grep -c '^a8$' || true)"
fb_forged="$(printf '%s\n' "$FBL" | grep -cE '^FAKE' || true)"
fb_rows="$(printf '%s' "$FBJ" | jq '[ .[] | select(.branch | test("FAKE-(FALLBACK|UNREADABLE)")) ] | length')"
fb_clean="$(printf '%s' "$FBJ" | jq '[ .[] | select(.branch | test("\u2028")) ] | length')"

if [ "$fb_sep" -eq 0 ] && [ "$fb_forged" -eq 0 ] && [ "$fb_rows" -eq 2 ] && [ "$fb_clean" -eq 0 ]; then
  ok "fallback-and-unreadable-sanitised"
else
  bad "fallback-and-unreadable-sanitised — $fb_sep separator bytes in output, $fb_forged forged lines, $fb_rows/2 rows found, $fb_clean rows still carrying U+2028"
fi
rm -rf "$FB" "$UN"

# ── freshness-unknown ────────────────────────────────────────────────────────
# An unreadable state mtime must WITHHOLD the bar, not pass the freshness test by
# default. This is the "absence rendered as a value" rule applied to a field the
# adapter takes on trust from the driver, so it is asserted against the module
# directly — the driver cannot be made to fail `stat` on demand.
FU_IN='{"state":{"phase":"review","base":"z","estimate":{"duration_min":60},
        "gates":{"code_review":{"rounds":[]},"gate_b":{"passes":[]}}},
        "clock":{"created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T01:00:00Z","base":"z"},
        "mtime":null,"stale_sec":600}'
fu="$(printf '%s' "$FU_IN" | jq -r -L "$REPO/lib" \
      'include "progress"; progress_row | "\(.bar.state)/\(.bar.withheld_reason // "-")"' 2>/dev/null)"
if [ "$fu" = "withheld/freshness-unknown" ]; then
  ok "freshness-unknown"
else
  bad "freshness-unknown — an unknown state mtime gave '$fu' (want withheld/freshness-unknown)"
fi

# A KNOWN, fresh mtime must still render, or the fix above would have withheld
# every bar and the suite would have called that a pass.
FRESH_IN="$(printf '%s' "$FU_IN" | jq -c '.mtime = (.clock.updated_at | fromdateiso8601)')"
fr="$(printf '%s' "$FRESH_IN" | jq -r -L "$REPO/lib" \
      'include "progress"; progress_row | .bar.state' 2>/dev/null)"
if [ "$fr" = "shown" ]; then
  ok "freshness-known-still-shows"
else
  bad "freshness-known-still-shows — a readable mtime gave '$fr' (want shown)"
fi

# ── modes ────────────────────────────────────────────────────────────────────
# Three renderers over ONE row. The tick must not recompute anything: if it
# disagreed with the block about a phase, one of them would be wrong and nothing
# would say which.
blk="$(run)"; lin="$(run --line)"; jsn="$(run --json)"
modes_ok=1
printf '%s' "$jsn" | jq -e 'type == "array"' >/dev/null 2>&1 || modes_ok=0
[ "$(printf '%s\n' "$lin" | grep -c 'feat/' || true)" -ge 3 ] || modes_ok=0
has "$blk" 'review   ' || modes_ok=0
# same phase for the same run in both human renderers
jp="$(printf '%s' "$jsn" | jq -r '.[] | select(.branch=="feat/overrun") | .phase')"
has "$lin" "feat/overrun.*$jp" || modes_ok=0
[ "$modes_ok" -eq 1 ] && ok "modes" || bad "modes — block/tick/json disagree or one is malformed"

# ── no-writes ────────────────────────────────────────────────────────────────
# Every file under the clone, and every log in the priest repo, byte-identical
# across a run of all three modes. This is the case that keeps the corpus from
# counting how often somebody looked.
snap() { find "$CLONE" -type f -exec shasum {} \; 2>/dev/null | sort; }
before="$(snap)"
before_logs="$(shasum "$REPO"/*.jsonl 2>/dev/null | sort)"
run >/dev/null 2>&1; run --line >/dev/null 2>&1; run --json >/dev/null 2>&1
after="$(snap)"
after_logs="$(shasum "$REPO"/*.jsonl 2>/dev/null | sort)"
if [ "$before" = "$after" ] && [ "$before_logs" = "$after_logs" ]; then
  ok "no-writes"
else
  bad "no-writes — the command changed something on disk"
fi

# ── driver carries no plugin knowledge ──────────────────────────────────────
# This used to be `adapter-swappable`: a stub adapter that knew nothing about
# priest-crusher was placed in adapters/, driven through `--adapter stubby`, and the
# sentinel it rendered proved the driver carried no plugin assumption. The adapter
# layer was collapsed into lib/, so there is no directory to swap a stub into and
# the case cannot be expressed here any more.
#
# It was NOT dropped silently, and it is not replaced by nothing.
# `tests/plugin-knowledge.test.sh` (deleted) was the replacement and was strictly broader (it is now deleted): it
# sweeps every file in bin/ and lib/ for the plugin's own literals and holds the
# set as a ratchet, failing in both directions. The old seam covered exactly one
# command; the sweep covers all of them. What was lost is the positive
# demonstration — a sentinel rendering through the driver — and what was gained is
# coverage. That trade is recorded in the replacement's own header, with the
# 1-vs-13 measurement that motivated keeping any check at all.
#
# The one property still asserted here: this file's driver holds no literal.
if grep -qE '\.priest/priest-crusher/|priest-crusher-resume-list\.sh' "$PROG"; then
  bad "the progress driver now spells out a plugin path — put it in lib/progress.jq"
else
  ok "driver carries no plugin literal"
fi

# ── no-footnote-in-tick ──────────────────────────────────────────────────────
# The tick exists to be re-run on a timer. A four-line caveat reprinted every
# interval crowds out the rows it qualifies, so it belongs in block mode and in
# --help, and nowhere in --line.
TICK="$(run --line)"; BLK2="$(run)"
tick_caveat="$(printf '%s' "$TICK" | grep -c 'guess a run made about itself' || true)"
blk_caveat="$(printf '%s' "$BLK2" | grep -c 'guess a run made about itself' || true)"
help_caveat="$("$PROG" --help 2>/dev/null | grep -c 'guess a run made about itself' || true)"
if [ "$tick_caveat" -eq 0 ] && [ "$blk_caveat" -ge 1 ] && [ "$help_caveat" -ge 1 ]; then
  ok "no-footnote-in-tick"
else
  bad "no-footnote-in-tick — tick=$tick_caveat (want 0), block=$blk_caveat (want >=1), help=$help_caveat (want >=1)"
fi

# ── no-sentinels-in-help ─────────────────────────────────────────────────────
# The CALIBRATION- markers exist so block mode can extract the span; they are not
# prose. Block mode drops them with `1d;$d`, and --help renders the whole header,
# so it has to drop them by name. Without this case they reach the reader — which
# they did, in the very run whose purpose was making this surface readable.
h_out="$("$PROG" --help 2>/dev/null)"
sentinels="$(printf '%s' "$h_out" | grep -c 'CALIBRATION-' || true)"
caveat_in_help="$(printf '%s' "$h_out" | grep -c 'guess a run made about itself' || true)"
if [ "$sentinels" -eq 0 ] && [ "$caveat_in_help" -ge 1 ]; then
  ok "no-sentinels-in-help"
else
  bad "no-sentinels-in-help — $sentinels sentinel line(s) in --help (want 0), caveat present=$caveat_in_help (want >=1)"
fi

# ── one-caveat-text ──────────────────────────────────────────────────────────
# One source, not two copies. Block mode renders the marked span of the header;
# --help renders the header. If someone edits one and not the other, this fails —
# which is the same two-copies defect this run removed from the status wording.
a="$(run | grep -A3 'elapsed is a lower' || true)"
b="$("$PROG" --help 2>/dev/null | grep -A3 'elapsed is a lower' || true)"
if [ -n "$a" ] && [ "$a" = "$b" ]; then
  ok "one-caveat-text"
else
  bad "one-caveat-text — block mode and --help render different bytes for the same caveat"
fi

# ── status-one-vocabulary ────────────────────────────────────────────────────
# The row carries ONE rendered status; both renderers print it and neither maps
# anything. Before this, --line had no user-push-prompt arm at all and printed the
# bare field value, while block mode printed a sentence. `.ena` stays alongside it
# so a --json consumer reading the raw field is unaffected.
mk "feat/pushprompt" '{"branch":"feat/pushprompt","phase":"handover","title":"held at the push prompt",
  "approved":true,"expected_next_action":"user-push-prompt","effort":{"tier":"light"},
  "gates":{"code_review":{"rounds":[]},"gate_b":{"passes":[]}}}'
J2="$(run --json)"
st="$(printf '%s' "$J2" | jq -r '.[] | select(.branch=="feat/pushprompt") | .status')"
raw="$(printf '%s' "$J2" | jq -r '.[] | select(.branch=="feat/pushprompt") | .ena')"
in_tick="$(run --line | grep -c "feat/pushprompt.*$st" || true)"
in_block="$(run | grep -cF "$st" || true)"
if [ "$st" = "BLOCKED ON YOU — push prompt" ] && [ "$raw" = "user-push-prompt" ] \
   && [ "$in_tick" -ge 1 ] && [ "$in_block" -ge 1 ]; then
  ok "status-one-vocabulary"
else
  bad "status-one-vocabulary — status='$st' ena='$raw' tick=$in_tick block=$in_block"
fi

# ── unknown-ena ──────────────────────────────────────────────────────────────
# Three outcomes, deliberately not two. A value this adapter does not know is a
# gap in the ADAPTER, most likely a plugin that moved ahead of it — it names what
# it saw. A null is a legitimate state, not a gap. Collapsing the two would report
# a missing field and a future plugin value identically.
mk "feat/future" '{"branch":"feat/future","phase":"review","title":"a value from a later plugin",
  "approved":true,"expected_next_action":"quantum-pending","effort":{"tier":"light"},
  "gates":{"code_review":{"rounds":[]},"gate_b":{"passes":[]}}}'
mk "feat/nullena" '{"branch":"feat/nullena","phase":"review","title":"no next action",
  "approved":true,"expected_next_action":null,"effort":{"tier":"light"},
  "gates":{"code_review":{"rounds":[]},"gate_b":{"passes":[]}}}'
J3="$(run --json)"
s_future="$(printf '%s' "$J3" | jq -r '.[] | select(.branch=="feat/future") | .status')"
s_null="$(printf '%s' "$J3" | jq -r '.[] | select(.branch=="feat/nullena") | .status')"
# The TYPE axis, which the string-only version of this case did not touch — and
# which Gate B found collapsing every non-string into the absent wording. A
# number, a boolean, an array and an object are all WRITTEN values; none of them
# may borrow the wording that means nothing was written.
type_ok=1
type_report=""
for spec in 'num:123' 'bool:true' 'arr:["user-approval"]' 'obj:{"a":1}' 'empty:""'; do
  key="${spec%%:*}"; val="${spec#*:}"
  printf '{"state":{"phase":"review","expected_next_action":%s,"gates":{}},"clock":null,"mtime":1,"stale_sec":600}' "$val" \
    > "$TMP/ena-$key.json"
  got="$(jq -r -L "$REPO/lib" 'include "progress"; progress_row | .status' < "$TMP/ena-$key.json" 2>/dev/null)"
  [ "$got" = "$s_null" ] && { type_ok=0; type_report="$type_report $key='$got'"; }
done

if printf '%s' "$s_future" | grep -q 'quantum-pending' \
   && [ "$s_future" != "running" ] && [ "$s_future" != "$s_null" ] \
   && [ "$s_null" = "no next action recorded" ] \
   && [ "$type_ok" -eq 1 ]; then
  ok "unknown-ena"
else
  bad "unknown-ena — unrecognised gave '$s_future' (must name the raw value, and differ from null), null gave '$s_null'; non-string shapes colliding with the absent wording:$type_report"
fi
rm -rf "$CLONE/.priest/priest-crusher/feat/pushprompt" "$CLONE/.priest/priest-crusher/feat/future" "$CLONE/.priest/priest-crusher/feat/nullena"

# ── neutrality ───────────────────────────────────────────────────────────────
# The grep half of the same claim. `progress` is the module name the driver
# resolves, so it is not evidence of plugin knowledge; a phase name or a gate
# path would be.
# Comments are stripped first: a comment explaining where the boundary is does
# not cross it, and a check that failed on its own documentation would be paid
# for by deleting the documentation.
# The `expected_next_action` values are in this pattern for a reason: the driver
# mapped all four, in two places with different coverage, for a whole release —
# and the earlier pattern could not see it, because it looked only for phase names
# and gate paths. A vocabulary is plugin knowledge exactly as much as a path is.
if sed 's/[[:space:]]*#.*$//' "$PROG" \
   | grep -qE 'self-verify|gate-a|gate_b|code_review|run-clock|loop_budget|\.priest/priest-crusher|user-approval|user-push-prompt|awaiting-agent|auto-continue'; then
  bad "neutrality — a priest-crusher phase name, gate path or sidecar path leaked into the driver"
else
  ok "neutrality"
fi

# ── phase-name decoupling ────────────────────────────────────────────────────
# Both defects this case guards are INVISIBLE at the shipped vocabulary: they bite
# only when a phase is renamed. So the case renames phases in a COPY of the module
# and drives that copy directly, comparing the module at HEAD against the one in
# the tree. A case exercising only the shipped names passes against both and
# proves nothing — which is exactly how both defects survived until now.
#
# SELF-CHECK FIRST, following tests/flow-drift.test.sh (deleted): every rename below is
# asserted to have applied before anything is compared. A sed that stopped
# matching would otherwise compare an unpatched module against an unpatched module
# and report agreement it never checked.
DEC="$TMP/decouple"; mkdir -p "$DEC/old" "$DEC/new"
cp "$REPO/lib/progress.jq" "$DEC/new/progress.jq"
cp "$REPO/lib/progress.jq" "$DEC/old/progress.jq"

# The "old" module is built by REVERSING the two constructs under test, not by
# reading them out of git. `git show HEAD:lib/progress.jq` was the obvious source
# and is wrong: it is the pre-change module only until the change is committed,
# after which HEAD carries the fix and the comparison silently becomes
# new-vs-new. That is not hypothetical — it fired on this run's own handover
# merge, and the self-check below is what caught it.
sed -i.bak 's#_TAIL_MAP\[\] | select( ($s\[\.state\] != null) or ($s\.phase == \.phase) ) | \.phase#_TAIL[] | select( ($s[(gsub("-"; "_"))] != null) or ($s.phase == .) )#' "$DEC/old/progress.jq"
sed -i.bak 's#_loop(_st\.gates\.code_review\.rounds; _REVIEW_RUNG)#_loop(_st.gates.code_review.rounds; "review")#' "$DEC/old/progress.jq"
sed -i.bak 's#_loop(_st\.gates\.gate_b\.passes; _GATE_B_RUNG)#_loop(_st.gates.gate_b.passes; "gate-b")#' "$DEC/old/progress.jq"

# Then rename phases in BOTH, so the two modules differ only by the constructs.
for d in old new; do
  sed -i.bak -e 's/"review", "gate-b"/"auditor", "inquisitor"/' "$DEC/$d/progress.jq"
  sed -i.bak -e 's/{ phase: "preview",    state: "preview"    }/{ phase: "scout",      state: "preview"    }/' "$DEC/$d/progress.jq"
done

renames_ok=yes
for d in old new; do
  grep -q '"auditor", "inquisitor"' "$DEC/$d/progress.jq" || renames_ok="core rename missed on $d"
  grep -q '"scout"' "$DEC/$d/progress.jq"                 || renames_ok="tail rename missed on $d"
  grep -q 'state: "preview"' "$DEC/$d/progress.jq"        || renames_ok="$d lost its preview state key"
done
# The reversals are what make old differ from new; assert each one landed.
grep -q 'gsub("-"; "_")'   "$DEC/old/progress.jq" || renames_ok="old module was not reverted to the gsub lookup"
grep -q '; "review")'      "$DEC/old/progress.jq" || renames_ok="old module was not reverted to the review literal"
grep -q '; "gate-b")'      "$DEC/old/progress.jq" || renames_ok="old module was not reverted to the gate-b literal"
grep -q '_TAIL_MAP\[\] | select' "$DEC/new/progress.jq" || renames_ok="new module lost its map lookup"
if [ "$renames_ok" = yes ]; then
  ok "decoupling self-check — both reversals and both renames applied"
else
  bad "decoupling self-check — $renames_ok (the comparison below would be vacuous)"
fi

# A run that entered `preview`, standing at handover with review rounds recorded
# nowhere. Under the rename the tail rung is `scout`, but the STATE key stays
# `preview` — the divergence the map exists to survive.
DEC_LATE='{"phase":"handover","branch":"x","base":"b",
           "preview":{"status":"verified"},
           "gates":{"code_review":{"rounds":[]},"gate_b":{"passes":[]}}}'
DEC_EARLY='{"phase":"execute","branch":"x","base":"b",
            "gates":{"code_review":{"rounds":[]},"gate_b":{"passes":[]}}}'

dec_ladder() { jq -rn -L "$DEC/$1" --argjson st "$2" \
  'include "progress"; ({state:$st, clock:null, mtime:0, stale_sec:600} | progress_ladder) | index("scout") != null'; }
dec_loop() { jq -rn -L "$DEC/$1" --argjson st "$2" \
  'include "progress"; ({state:$st, clock:null, mtime:0, stale_sec:600} | progress_row.loops[0].state)'; }

# AC 1 — the tail is still detected for a renamed post-PR phase.
old_tail="$(dec_ladder old "$DEC_LATE" 2>/dev/null || echo error)"
new_tail="$(dec_ladder new "$DEC_LATE" 2>/dev/null || echo error)"
if [ "$old_tail" = "false" ] && [ "$new_tail" = "true" ]; then
  ok "decoupling — renamed tail phase detected (the reverted module missed it)"
else
  bad "decoupling — tail detection: the reverted module gave '$old_tail' (want false), new gave '$new_tail' (want true)"
fi

# AC 2 — the three-way loop distinction survives a renamed CORE phase.
#
# HEAD passes "review"/"gate-b" as literals, so _idx returns null for them. Note
# what that does NOT produce: `unknown` is reserved for a run whose OWN phase is
# off the ladder, and this run's phase is fine. `$h <= null` is false for every
# number in jq, so the read falls through to `not-recorded` — a run at `execute` is
# told review already ran and recorded nothing. That is a false claim about the
# past, and it is the exact confusion this module's header says it refuses to make.
# The late run lands on `not-recorded` too, but there it happens to be correct, so
# the EARLY read is the whole discriminator.
old_early="$(dec_loop old "$DEC_EARLY" 2>/dev/null || echo error)"
old_late="$(dec_loop old "$DEC_LATE"  2>/dev/null || echo error)"
new_early="$(dec_loop new "$DEC_EARLY" 2>/dev/null || echo error)"
new_late="$(dec_loop new "$DEC_LATE"  2>/dev/null || echo error)"
if [ "$old_early" = "not-recorded" ] && [ "$new_early" = "not-yet-run" ] \
   && [ "$new_late" = "not-recorded" ]; then
  ok "decoupling — loop distinction survives a core rename (the reverted module mis-read execute as not-recorded)"
else
  bad "decoupling — loops: reverted gave early='$old_early' late='$old_late' (want not-recorded/not-recorded — the late read is coincidentally right, the early one is the defect), new gave early='$new_early' late='$new_late' (want not-yet-run/not-recorded)"
fi

# AC 6 — the rungs the module indexes into are pinned, so reordering _LADDER_CORE
# fails here rather than silently pointing _loop at the wrong gate.
rungs="$(jq -rn -L "$REPO/lib" 'include "progress";
  [(_LADDER_CORE|index("review")), (_LADDER_CORE|index("gate-b"))] | @csv' 2>/dev/null)"
if [ "$rungs" = "4,5" ]; then
  ok "decoupling — _loop rung indices pinned (4,5)"
else
  bad "decoupling — rung indices are '$rungs', want '4,5'; _REVIEW_RUNG/_GATE_B_RUNG now name the wrong gates"
fi

# AC 7 — every pair in the map is exercised, so a wrong `state` value cannot hide
# behind the one entry an older fixture happened to cover.
map_ok=yes
map_n="$(jq -rn -L "$REPO/lib" 'include "progress"; _TAIL_MAP | length')"
for i in $(seq 0 $((map_n - 1))); do
  got="$(jq -rn -L "$REPO/lib" --argjson i "$i" 'include "progress";
    _TAIL_MAP[$i] as $e
    | { state: ({ phase: "done" } + { ($e.state): {} }), clock: null, mtime: 0, stale_sec: 600 }
    | (progress_ladder | index($e.phase) != null)')"
  [ "$got" = "true" ] || map_ok="entry $i not detected via its state key"
done
if [ "$map_ok" = yes ] && [ "$map_n" = "4" ]; then
  ok "decoupling — all $map_n _TAIL_MAP entries detected by their state key"
else
  bad "decoupling — _TAIL_MAP coverage: n=$map_n, $map_ok"
fi

# ── elapsed-on-the-tick ──────────────────────────────────────────────────────
# The tick carried no elapsed figure at all: it lived only in the block form. The
# wording is `at least`, carried verbatim, because the clock advances only when a
# turn ends and this command will not stamp it — two phrasings of one hedge is
# how a hedge gets dropped.
TICK="$(run --line)"
tick_elapsed="$(printf '%s' "$TICK" | grep -c 'at least [0-9]\{1,\}m elapsed' || true)"
if [ "$tick_elapsed" -ge 1 ] && has "$TICK" 'at least '; then
  ok "elapsed-on-the-tick — $tick_elapsed rows carry a lower-bound elapsed figure"
else
  bad "elapsed-on-the-tick — no row carries 'at least Nm elapsed'"
fi

# ── elapsed-outlives-the-bar ─────────────────────────────────────────────────
# THE case, and the one a first draft got wrong. Four of the six reasons a bar is
# withheld also null the elapsed span — but `no-estimate` does not, and a run with
# no estimate is exactly the run where "at least 40m elapsed" is the only figure
# there is. Keying the cell on `.bar.state` would have hidden it, so it is keyed on
# the elapsed figure itself.
mk "feat/noestimate" '{
  "branch":"feat/noestimate","phase":"review","title":"no estimate recorded","approved":true,
  "expected_next_action":"auto-continue","base":"nnn",
  "effort":{"tier":"standard"},
  "gates":{"code_review":{"rounds":[]},"gate_b":{"passes":[]},
           "loop_budget":{"acked_through":0},"merge":{"required":false}}}'
clock "feat/noestimate" "{\"created_at\":\"$(iso $((NOW - 2400)))\",\"updated_at\":\"$(iso "$NOW")\",\"base\":\"nnn\",\"sealed\":false}"
ne_json="$(run --json | jq -r '.[] | select(.branch=="feat/noestimate") | "\(.bar.withheld_reason)|\(.elapsed_min)"')"
ne_line="$(run --line | grep 'feat/noestimate' || true)"
if [ "$ne_json" = "no-estimate|40" ] && has "$ne_line" 'bar withheld' \
   && has "$ne_line" 'at least 40m elapsed'; then
  ok "elapsed-outlives-the-bar — bar withheld for no-estimate, elapsed still read"
else
  bad "elapsed-outlives-the-bar — json='$ne_json' line='$ne_line'"
fi

# ── block-elapsed-wording-unchanged ──────────────────────────────────────────
# The tick borrowed this sentence; it must not have moved it.
BLK="$(run)"
if has "$BLK" 'at least .*m elapsed of a .*m estimate'; then
  ok "block-elapsed-wording-unchanged"
else
  bad "block-elapsed-wording-unchanged — the block renderer's elapsed sentence is gone or reworded"
fi

# ── the token slot ───────────────────────────────────────────────────────────
# A REAL COPY OF THE COMMAND, with the reader replaced by a stub that logs every
# call. The count is the assertion and the wording is not: a row that says
# "withheld" would read identically whether the reader was called or not, and a
# check that passes without checking is the defect this whole change is guarding
# against.
FAKE="$TMP/fake"
mkdir -p "$FAKE"
cp -R "$REPO/bin" "$FAKE/bin"; cp -R "$REPO/lib" "$FAKE/lib"
ln -s "$REPO/plugins" "$FAKE/plugins"
CALLS="$TMP/tokens-calls.log"
STUBOUT="$TMP/tokens-stub-out.json"
cat > "$FAKE/bin/priest-tokens" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$PRIEST_TEST_CALLS"
cat "$PRIEST_TEST_STUBOUT"
STUB
chmod +x "$FAKE/bin/priest-tokens"
export PRIEST_TEST_CALLS="$CALLS" PRIEST_TEST_STUBOUT="$STUBOUT"
frun() { "$FAKE/bin/priest-progress" --repo "$CLONE" "$@" 2>/dev/null; }
# `grep -c ''` exits 1 on an empty file, so an `|| printf 0` fallback appends a
# SECOND value to a line that already read 0 — which failed the zero case, the one
# assertion here that must be exact.
calls() { grep -c '' "$CALLS" 2>/dev/null || true; }

# The fake copy must render the same board the real one does, or every count
# below is measured against something else.
printf '{"rows":[]}' > "$STUBOUT"
: > "$CALLS"
if [ "$(frun --line | grep -c 'feat/noestimate')" = "1" ]; then
  ok "token-slot — the copied command renders the same board"
else
  bad "token-slot — the copied command does not render the fixture clone; every count below is void"
fi

# AC5, the half that matters: NOT ONE invocation without the flag.
: > "$CALLS"
DEF="$(frun --line)"
n_default="$(calls)"
if [ "$n_default" = "0" ] && has "$DEF" 'tokens not read — pass --tokens'; then
  ok "token-slot — 0 reader invocations by default, and the row names the flag"
else
  bad "token-slot — default run invoked the reader $n_default times (want 0)"
fi

# AC5, the other half: with the flag it is actually called, once per run rather
# than once per board — a single call could not have read twenty runs.
: > "$CALLS"
n_runs="$(frun --json | jq 'length')"
: > "$CALLS"
frun --line --tokens >/dev/null
n_flag="$(calls)"
if [ "$n_flag" = "$n_runs" ] && [ "$n_flag" -ge 2 ]; then
  ok "token-slot — --tokens invokes the reader once per run ($n_flag calls, $n_runs runs)"
else
  bad "token-slot — --tokens made $n_flag calls for $n_runs runs"
fi

# The stub proves it can discriminate: a figure it returns must actually appear,
# or the two withheld assertions below would pass against a renderer that ignores
# the reader entirely.
printf '{"rows":[{"state":"shown","figure":31337,"withheld_reason":null}]}' > "$STUBOUT"
SHOWN="$(frun --line --tokens)"
if has "$SHOWN" '31337 output tokens'; then
  ok "token-slot — a figure from the reader reaches the row"
else
  bad "token-slot — the reader returned 31337 and the row does not show it"
fi

# AC2: unreadable is WITHHELD, never 0. And the reason is FORWARDED, not
# re-mapped — the reader owns that vocabulary, and a second copy of it here is
# the copy that would go stale.
printf '{"rows":[{"state":"withheld","figure":null,"withheld_reason":"the run recorded no history, so there is no window start to measure from"}]}' > "$STUBOUT"
WH="$(frun --tokens)"
WHL="$(frun --line --tokens)"
zero_tok=0
printf '%s' "$WHL" | grep -qE 'tokens( withheld)? 0( |$)' && zero_tok=1
if has "$WH" 'no window start to measure from' && has "$WHL" 'tokens withheld' \
   && [ "$zero_tok" -eq 0 ]; then
  ok "token-slot — withheld forwards the reader's own reason, and never prints 0"
else
  bad "token-slot — withheld handling: block-has-reason/line-withheld/printed-0=$zero_tok"
fi

# A reader that dies takes its own row's figure down and nothing else. One
# unmeasurable run must not take the board with it.
cat > "$FAKE/bin/priest-tokens" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$PRIEST_TEST_CALLS"
echo "priest: no such run in the target clone(s)" >&2
exit 1
STUB
chmod +x "$FAKE/bin/priest-tokens"
DIE="$(frun --line --tokens)"
if [ "$(printf '%s' "$DIE" | grep -c 'feat/')" = "$n_runs" ] && has "$DIE" 'tokens'; then
  ok "token-slot — a reader exiting 1 leaves the board intact"
else
  bad "token-slot — a failing reader lost rows: got $(printf '%s' "$DIE" | grep -c 'feat/') of $n_runs"
fi

# ASKED AND NOT OBTAINABLE is a different fact from NOBODY ASKED, and the first
# draft printed the second for both — telling a user who had just passed --tokens
# to pass --tokens. Two distinct reasons, so the two cases cannot re-merge:
# a reader that cannot be run at all is the reachable case, because this command
# and the reader are separate files and an install can carry one without the other.
rm -f "$FAKE/bin/priest-tokens"
GONE="$(frun --line --tokens)"
GONE_BLK="$(frun --tokens)"
if has "$GONE" 'the reader could not be run' && has "$GONE_BLK" 'the reader could not be run' \
   && ! has "$GONE" 'pass --tokens' \
   && [ "$(printf '%s' "$GONE" | grep -c 'feat/')" = "$n_runs" ]; then
  ok "token-slot — an absent reader says so, and never says 'pass --tokens'"
else
  bad "token-slot — an absent reader under --tokens reported the wrong reason"
fi

# The discrimination is the module's, and it is asked for by name. `false` is the
# sentinel for asked-and-unobtainable; `//` treats false as empty and mapped it
# back onto the not-read branch, which is how the defect above survived its first
# fix. Both directions pinned.
sent_false="$(jq -rn -L "$REPO/lib" 'include "progress";
  { state: {}, tokens: false } | progress_tokens.withheld_reason')"
sent_absent="$(jq -rn -L "$REPO/lib" 'include "progress";
  { state: {} } | progress_tokens.withheld_reason')"
own_n="$(jq -rn -L "$REPO/lib" 'include "progress"; progress_tokens_own_reasons | length')"
if [ "$sent_false" = "$(jq -rn -L "$REPO/lib" 'include "progress"; progress_tokens_unreadable')" ] \
   && [ "$sent_absent" = "$(jq -rn -L "$REPO/lib" 'include "progress"; progress_tokens_not_read')" ] \
   && [ "$own_n" = "2" ]; then
  ok "token-slot — false and absent map to different reasons, both declared"
else
  bad "token-slot — sentinel mapping: false='$sent_false' absent='$sent_absent' own=$own_n"
fi

# The tick is bounded on purpose. A forwarded reason runs to ~150 characters, and
# a row somebody watches under `watch` must not have its status pushed off the
# screen — which is the noise this change exists to reduce. Full text in block
# mode, exactly where the bar puts its own reason.
if ! has "$WHL" 'no window start to measure from'; then
  ok "token-slot — the tick does not carry the long forwarded reason"
else
  bad "token-slot — the tick printed the full forwarded reason"
fi

# ── token-reason-not-duplicated ──────────────────────────────────────────────
# The one string this change authors is the not-read case. Every other reason
# belongs to lib/tokens.jq, and neither bin/priest-progress nor lib/progress.jq
# may spell one — a third copy of one vocabulary in a second file.
dup=0
while IFS= read -r r; do
  [ -n "$r" ] || continue
  grep -Fq -- "$r" "$REPO/bin/priest-progress" && dup=$((dup+1))
  grep -Fq -- "$r" "$REPO/lib/progress.jq"     && dup=$((dup+1))
done <<< "$(jq -rn -L "$REPO/lib" 'include "tokens";
  [tokens_why_no_history, tokens_why_unreadable, tokens_why_no_figure,
   tokens_why_hook_gone, tokens_why_bad_json, tokens_why_finished] | .[]')"
if [ "$dup" -eq 0 ]; then
  ok "token-reason-not-duplicated — no reader reason is spelled in the progress files"
else
  bad "token-reason-not-duplicated — $dup of the reader's reasons are copied into the progress files"
fi

# ── tokens-in-json ───────────────────────────────────────────────────────────
# The slot is on the row, in the bar's own three-field shape, so a machine reader
# can tell a figure from its absence without parsing the rendered line.
shape="$(run --json | jq -r '.[0] | [(.tokens|type), (.tokens.state), (.tokens.figure|type), (.tokens.withheld_reason|type)] | join(",")')"
if [ "$shape" = "object,withheld,null,string" ]; then
  ok "tokens-in-json — the slot carries state/figure/withheld_reason"
else
  bad "tokens-in-json — shape is '$shape'"
fi

# ── the blocker Gate B found: a span that is not this run's ──────────────────
# `at least Nm elapsed` is a LOWER BOUND CLAIM, and two of the six withheld-bar
# reasons leave a non-null span that bounds nothing: a sidecar left by an earlier
# run in the same branch folder measures a different run, and a backwards span
# measures nothing at all. The first draft keyed the cell on `elapsed_min != null`
# and printed 500 minutes for a run two minutes old. Both directions are pinned
# here, because the fix before this one over-corrected in the other direction —
# keyed on the bar, `no-estimate` lost the only figure it had.
mk "feat/foreignclock" '{
  "branch":"feat/foreignclock","phase":"review","title":"someone elses clock","approved":true,
  "expected_next_action":"auto-continue","base":"MINE",
  "effort":{"tier":"light"},"estimate":{"duration_min":30},
  "gates":{"code_review":{"rounds":[]},"gate_b":{"passes":[]},"loop_budget":{"acked_through":0},"merge":{"required":false}}}'
clock "feat/foreignclock" "{\"created_at\":\"$(iso $((NOW - 30000)))\",\"updated_at\":\"$(iso "$NOW")\",\"base\":\"THEIRS\",\"sealed\":false}"

mk "feat/negspan" '{
  "branch":"feat/negspan","phase":"review","title":"backwards clock","approved":true,
  "expected_next_action":"auto-continue","base":"nsp",
  "effort":{"tier":"light"},"estimate":{"duration_min":30},
  "gates":{"code_review":{"rounds":[]},"gate_b":{"passes":[]},"loop_budget":{"acked_through":0},"merge":{"required":false}}}'
clock "feat/negspan" "{\"created_at\":\"$(iso "$NOW")\",\"updated_at\":\"$(iso $((NOW - 1800)))\",\"base\":\"nsp\",\"sealed\":false}"

fc_line="$(run --line | grep 'feat/foreignclock' || true)"
ns_line="$(run --line | grep 'feat/negspan' || true)"
bounds="$(run --json | jq -r '[ .[] | select(.branch=="feat/foreignclock" or .branch=="feat/negspan")
                                | "\(.branch)=\(.elapsed_is_lower_bound)" ] | sort | join(" ")')"
neg=0
printf '%s' "$ns_line" | grep -q 'at least -' && neg=1
if has "$fc_line" 'elapsed not measurable' && has "$ns_line" 'elapsed not measurable' \
   && [ "$neg" -eq 0 ] && ! has "$fc_line" 'at least ' \
   && [ "$bounds" = "feat/foreignclock=false feat/negspan=false" ]; then
  ok "elapsed-is-a-real-bound — a foreign clock and a backwards span print no figure"
else
  bad "elapsed-is-a-real-bound — foreign='$fc_line' neg='$ns_line' bounds='$bounds'"
fi

# The predicate must still be TRUE for the two reasons that only make the figure
# stale, since "at least" is exactly the hedge staleness needs. Otherwise the fix
# above would have silently thrown away the case the earlier one existed for.
still="$(run --json | jq -r '[ .[] | select(.branch=="feat/noestimate" or .branch=="feat/late")
                               | "\(.branch)=\(.elapsed_is_lower_bound)" ] | sort | join(" ")')"
if [ "$still" = "feat/late=true feat/noestimate=true" ]; then
  ok "elapsed-is-a-real-bound — a stale or estimate-less run keeps its lower bound"
else
  bad "elapsed-is-a-real-bound — over-corrected: $still"
fi

# ── a wrong-shaped reading is not "nobody asked" ─────────────────────────────
# The reader always builds rows as objects today, so this is robustness rather
# than a live lie — but the two facts reached one string by a second route, and
# the whole point of two reasons is that they cannot re-merge.
shape_reason="$(jq -rn -L "$REPO/lib" 'include "progress";
  { state: {}, tokens: "oops" } | progress_tokens.withheld_reason')"
if [ "$shape_reason" = "$(jq -rn -L "$REPO/lib" 'include "progress"; progress_tokens_unreadable')" ]; then
  ok "token-slot — a valid-but-wrong-shaped reading reads as unobtainable, not unasked"
else
  bad "token-slot — wrong-shaped reading said: $shape_reason"
fi

# ── no apostrophe inside a single-quoted jq program ──────────────────────────
# A COMMENT with an apostrophe in it closes the shell string early. `bash -n`
# passes, the renderer silently emits nothing, and the failure looks like a jq
# bug. It happened three times while this change was written, so it is a check
# rather than a memory: every renderer must produce a non-empty line for every
# readable row, in both modes.
# One line per row, unreadable rows included — that is the tick contract, and it
# is the count a half-parsed program cannot satisfy.
rows_n="$(run --json | jq 'length')"
readable_n="$(run --json | jq '[.[] | select(.readable != false)] | length')"
tick_n="$(run --line | grep -c '[^[:space:]]' || true)"
# NON-EMPTY CELLS, not label lines. `printf '  tokens   %s\n' "$(jq …)"` prints the
# label whatever the substitution returns, so counting labels cannot go red for the
# empty-substitution class this group exists to catch — Gate B proved that by
# breaking the block program and watching this term stay at 9.
blk_n="$(run | grep -cE '^  tokens   [^[:space:]]' || true)"
if [ "$rows_n" -gt 0 ] && [ "$tick_n" = "$rows_n" ] && [ "$blk_n" = "$readable_n" ]; then
  ok "renderers-emit — $rows_n rows, $tick_n tick lines, $blk_n block token lines"
else
  bad "renderers-emit — rows=$rows_n readable=$readable_n tick=$tick_n block=$blk_n (a renderer went silent)"
fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
