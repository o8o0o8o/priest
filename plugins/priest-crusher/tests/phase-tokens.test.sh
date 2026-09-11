#!/usr/bin/env bash
# Focused test for hooks/phase-tokens.sh — token cost per PHASE of one run.
#
# The fixture is the whole point, so it is described once here. A transcript with
# FIVE messages: one at 00:59:30 (output 50) which lands BEFORE the first phase
# boundary, then four at 01:00:30 / 01:01:30 / 02:30 / 03:30 with output
# 100/200/300/400. A phase log with FIVE rows and only FOUR distinct consecutive
# phases: define@01:00, execute@01:01, execute@01:01 (a deliberate duplicate,
# because the writer's dedup is check-then-act and races), review@01:02, done@01:04.
#
# Every expected number below is arithmetic over that fixture, computed independently
# of the helper:
#   define  [01:00,01:01) -> the 01:00:30 message            -> 100
#   execute [01:01,01:02) -> the 01:01:30 message            -> 200
#   review  [01:02,01:04) -> the 02:30 and 03:30 messages    -> 700
#   done    [01:04, open) -> nothing after 01:04             -> null, NOT 0
#   whole run                                                -> 1050
#   residual = 1050 - (100+200+700)                          -> 50, the pre-boundary message
#
# Usage: tests/phase-tokens.test.sh   Exit 0 = all passed.

set -uo pipefail

# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PT="$REPO/hooks/phase-tokens.sh"
command -v jq >/dev/null 2>&1 || { echo "SKIP: jq not installed"; exit 77; }
[ -f "$PT" ] || { echo "FAIL: $PT missing"; exit 1; }

PASS=0; FAIL=0
expect(){ if [ "$2" = "$3" ]; then PASS=$((PASS+1)); printf '  PASS  %-54s (%s)\n' "$1" "$2"
  else FAIL=$((FAIL+1)); printf '  FAIL  %-54s got=%s want=%s\n' "$1" "$2" "$3"; fi; }
field(){ printf '%s' "$1" | jq -r "$2"; }

echo "================ phase-tokens.sh ================"
T="$(mktemp -d)"; trap 'chmod -R u+w "$T" 2>/dev/null; rm -rf "$T"' EXIT
RUN="$T/run"; mkdir -p "$RUN"; printf '{"phase":"done"}\n' > "$RUN/STATE.json"
TR="$T/transcript.jsonl"

msg(){ printf '{"type":"assistant","attributionSkill":null,"timestamp":"%s","message":{"usage":{"input_tokens":%s,"output_tokens":%s,"cache_read_input_tokens":0,"cache_creation_input_tokens":0}}}\n' "$1" "$2" "$3"; }
{ msg "2026-07-07T00:59:30.000Z"  5  50
  msg "2026-07-07T01:00:30.000Z" 10 100
  msg "2026-07-07T01:01:30.000Z" 20 200
  msg "2026-07-07T01:02:30.000Z" 30 300
  msg "2026-07-07T01:03:30.000Z" 40 400; } > "$TR"
mklog(){ cat > "$RUN/.run-phases.jsonl"; }
# Restore the canonical fixture log. This exists because calling `mklog` bare — with
# no heredoc feeding it — makes `cat` read the SCRIPT'S stdin: it blocks until EOF and
# then truncates the log to empty. That produced both a spurious failure (a later
# assertion reading 0 windows) and the two-minute hangs that looked like a slow suite.
mklog_canonical(){ mklog <<'CANON'
{"phase":"define","at":"2026-07-07T01:00:00Z"}
{"phase":"execute","at":"2026-07-07T01:01:00Z"}
{"phase":"execute","at":"2026-07-07T01:01:00Z"}
{"phase":"review","at":"2026-07-07T01:02:00Z"}
{"phase":"done","at":"2026-07-07T01:04:00Z"}
CANON
}
mklog <<'LOG'
{"phase":"define","at":"2026-07-07T01:00:00Z"}
{"phase":"execute","at":"2026-07-07T01:01:00Z"}
{"phase":"execute","at":"2026-07-07T01:01:00Z"}
{"phase":"review","at":"2026-07-07T01:02:00Z"}
{"phase":"done","at":"2026-07-07T01:04:00Z"}
LOG

OUT="$(bash "$PT" --state "$RUN/STATE.json" --transcript "$TR")"

# AC1 — a per-phase map keyed by the phases actually entered, each a full breakdown
# for [this stamp, next stamp).
expect "AC1 define window"          "$(field "$OUT" '.tokens_by_phase.define.output')"  "100"
expect "AC1 execute window"         "$(field "$OUT" '.tokens_by_phase.execute.output')" "200"
expect "AC1 review window"          "$(field "$OUT" '.tokens_by_phase.review.output')"  "700"
expect "AC1 breakdown is full"      "$(field "$OUT" '.tokens_by_phase.define | [has("input"),has("cache_read"),has("cache_creation"),has("total")] | all')" "true"
expect "AC1 each window names its bounds" "$(field "$OUT" '.tokens_by_phase.define.since')" "2026-07-07T01:00:00Z"

# AC2 — never-entered is ABSENT; entered-but-unmeasurable is present with nulls.
# These are different facts and a 0 would erase the difference.
expect "AC2 unentered phase is absent"    "$(field "$OUT" '.tokens_by_phase | has("handover")')" "false"
expect "AC2 entered-empty phase PRESENT"  "$(field "$OUT" '.tokens_by_phase | has("done")')"     "true"
expect "AC2 ...and its members are null"  "$(field "$OUT" '.tokens_by_phase.done.output')"       "null"
expect "AC2 ...not zero"                  "$(field "$OUT" '.tokens_by_phase.done.output == 0')"  "false"

# AC4 — the parts reconcile with an independently measured whole, or the gap is
# NAMED. The 00:59:30 message falls before every window; absorbing it would be a
# plausible number nobody can source.
expect "AC4 residual is named"      "$(field "$OUT" '.residual.output')" "50"
expect "AC4 parts + residual == whole" \
  "$(field "$OUT" '([.tokens_by_phase[].output // 0] | add) + .residual.output')" "1050"

# AC5 — consecutive duplicates collapsed. Asserted on the WINDOW COUNT, because a
# JSON object cannot hold two "execute" keys and so a key check pins nothing: an
# uncollapsed run computes five windows, one of them the zero-length [01:01,01:01).
expect "AC5 five rows collapse to four windows" "$(field "$OUT" '.windows')" "4"

# AC6 — the counting rule that produced the figures rides with them.
expect "AC6 counting_rule carried"  "$(field "$OUT" '.counting_rule')" "explicit-transcript"

# AC5 mutation guard — the duplicate really is in the fixture, so the collapse is
# doing work rather than being trivially satisfied.
expect "fixture really holds a duplicate row" "$(jq -r .phase < "$RUN/.run-phases.jsonl" | uniq -d)" "execute"

# THE LAST ROW ALWAYS OWNS AN OPEN WINDOW — `done` or not. An abandoned run is as
# valid an input as a completed one, and an earlier draft's rule was name-based.
mklog <<'LOG'
{"phase":"define","at":"2026-07-07T01:00:00Z"}
{"phase":"execute","at":"2026-07-07T01:01:00Z"}
LOG
AB="$(bash "$PT" --state "$RUN/STATE.json" --transcript "$TR")"
expect "abandoned run: last row window is OPEN" "$(field "$AB" '.tokens_by_phase.execute.until')" ""
expect "abandoned run: and it is measured"      "$(field "$AB" '.tokens_by_phase.execute.output')" "900"
mklog <<'LOG'
{"phase":"define","at":"2026-07-07T01:00:00Z"}
LOG
ONE="$(bash "$PT" --state "$RUN/STATE.json" --transcript "$TR")"
expect "one-row log: single open window"        "$(field "$ONE" '.windows')" "1"
expect "one-row log: covers everything after"   "$(field "$ONE" '.tokens_by_phase.define.output')" "1000"

# Backwards timestamps — a resumed run on a corrected clock. This degrades to an
# empty window rather than crashing, and that is a deliberate reliance on
# token-usage.sh's own inequality, stated so it is not rediscovered as a surprise.
mklog <<'LOG'
{"phase":"define","at":"2026-07-07T01:03:00Z"}
{"phase":"execute","at":"2026-07-07T01:01:00Z"}
LOG
BK="$(bash "$PT" --state "$RUN/STATE.json" --transcript "$TR")"
expect "backwards stamps: inverted window is null" "$(field "$BK" '.tokens_by_phase.define.output')" "null"
expect "backwards stamps: still exits 0"           "$(bash "$PT" --state "$RUN/STATE.json" --transcript "$TR" >/dev/null 2>&1; echo $?)" "0"

# A phase name outside any known vocabulary is carried through: the log is the
# source of truth and this file owns no enum.
mklog <<'LOG'
{"phase":"a-phase-nobody-has-added-yet","at":"2026-07-07T01:00:00Z"}
LOG
UNK="$(bash "$PT" --state "$RUN/STATE.json" --transcript "$TR")"
expect "unknown phase carried through" "$(field "$UNK" '.tokens_by_phase | keys | .[0]')" "a-phase-nobody-has-added-yet"

# AC7 — no log at all is an ABSENT map, not an empty one and not zeros.
rm -f "$RUN/.run-phases.jsonl"
NOLOG="$(bash "$PT" --state "$RUN/STATE.json" --transcript "$TR")"
expect "AC7 no log -> map is null"     "$(field "$NOLOG" '.tokens_by_phase')" "null"
expect "AC7 no log -> not an empty obj" "$(field "$NOLOG" '.tokens_by_phase == {}')" "false"
expect "AC7 no log -> windows 0"       "$(field "$NOLOG" '.windows')" "0"

# AC8 — fail-open on every path: exit 0, valid JSON, never a partial emission.
fo(){ # <label> <snippet>
  local out rc
  out="$( eval "$2" 2>/dev/null )"; rc=$?
  expect "AC8 [$1] exit 0"     "$rc" "0"
  expect "AC8 [$1] valid JSON" "$(printf '%s' "$out" | jq empty >/dev/null 2>&1; echo $?)" "0"
  expect "AC8 [$1] map null"   "$(printf '%s' "$out" | jq -r '.tokens_by_phase')" "null"
}
# A PATH holding bash and the coreutils the script needs, but NOT jq's directory.
# Setting PATH to an empty dir instead removes `bash` too and the case exits 127 —
# testing that the shell cannot start, not that the script fails open.
JQDIR="$(dirname "$(command -v jq)")"
NOJQ="$(printf '%s' "$PATH" | tr ':' '\n' | grep -v "^${JQDIR}$" | paste -sd: -)"
expect "no-jq PATH still has bash" "$(PATH="$NOJQ" command -v bash >/dev/null 2>&1; echo $?)" "0"
expect "no-jq PATH really lacks jq" "$(PATH="$NOJQ" command -v jq >/dev/null 2>&1; echo $?)" "1"
fo "absent jq"        "PATH='$NOJQ' bash '$PT' --state '$RUN/STATE.json'"
fo "no --state"       "bash '$PT' --transcript '$TR'"
fo "missing state"    "bash '$PT' --state /no/such/STATE.json"
printf 'not json at all\n' > "$RUN/.run-phases.jsonl"
fo "malformed log"    "bash '$PT' --state '$RUN/STATE.json' --transcript '$TR'"
printf '{"phase":"","at":""}\n' > "$RUN/.run-phases.jsonl"
fo "log rows unusable" "bash '$PT' --state '$RUN/STATE.json' --transcript '$TR'"

# AC3 — every existing reader of `actuals` sees unchanged paths and values. The new
# keys are additive, and the readers that matter address by name. Asserted the way
# priest-crusher-stats.sh:279-280 actually reads them, on a state with and without the new
# keys, rather than by inspecting the diff.
BEFORE='{"actuals":{"tokens_total":1050,"tokens_breakdown":{"input":105,"output":1050,"cache_read":0,"cache_creation":0}}}'
AFTER='{"actuals":{"tokens_total":1050,"tokens_breakdown":{"input":105,"output":1050,"cache_read":0,"cache_creation":0},"tokens_by_phase":{"define":{"output":100}},"tokens_by_phase_residual":{"output":50},"tokens_by_phase_counting_rule":"main-loop+subagents"}}'
reader(){ printf '%s' "$1" | jq -c '{act_tokens:(.actuals.tokens_total),act_tokens_output:(.actuals.tokens_breakdown.output)}'; }
expect "AC3 existing reader sees identical fields" "$(reader "$BEFORE")" "$(reader "$AFTER")"
expect "AC3 ...and that is a real pair, not empty" "$(reader "$AFTER")" '{"act_tokens":1050,"act_tokens_output":1050}'

# AC10 — a phase RE-ENTERED non-consecutively is SUMMED, never overwritten. The
# writer records `define,execute,review,execute` as four rows on purpose, because a
# review loop reopening a phase is a real second entry. Keying a map on the phase name
# and letting `from_entries` keep the last occurrence throws the earlier one away
# silently — and worse, breaks reconciliation, because the residual still counts every
# window. Measured before the fix: execute read 400 (the second occurrence alone) and
# parts+residual came to 850 against a whole of 1050.
mklog4(){ cat > "$RUN/.run-phases.jsonl" <<'L4'
{"phase":"define","at":"2026-07-07T01:00:00Z"}
{"phase":"execute","at":"2026-07-07T01:01:00Z"}
{"phase":"review","at":"2026-07-07T01:02:00Z"}
{"phase":"execute","at":"2026-07-07T01:03:00Z"}
L4
}
mklog4
RE="$(bash "$PT" --state "$RUN/STATE.json" --transcript "$TR")"
expect "AC10 re-entry summed, not overwritten" "$(field "$RE" '.tokens_by_phase.execute.output')" "600"
expect "AC10 occurrence count reported"        "$(field "$RE" '.tokens_by_phase.execute.occurrences')" "2"
expect "AC10 bounds span first to last"        "$(field "$RE" '.tokens_by_phase.execute.since')" "2026-07-07T01:01:00Z"
expect "AC10 reconciliation still holds"       "$(field "$RE" '([.tokens_by_phase[].output // 0] | add) + .residual.output')" "1050"

# AC11 — an UNBOUNDED whole-run call is refused. Without `--since` and without
# `--transcript`, the whole-run figure would glob every transcript under the project
# slug — every run this project has ever executed — and the residual would stop
# meaning "what fell outside this run's phases". Every test here passes `--transcript`,
# which is exactly what hid this: the production path takes neither by default.
UNB="$(bash "$PT" --state "$RUN/STATE.json")"
expect "AC11 unbounded call refuses"       "$(field "$UNB" '.tokens_by_phase')" "null"
expect "AC11 ...and reports zero windows"  "$(field "$UNB" '.windows')" "0"
expect "AC11 --since makes it acceptable"  "$(field "$(bash "$PT" --state "$RUN/STATE.json" --transcript "$TR" --since 2026-07-07T00:00:00Z)" '.windows')" "4"
mklog_canonical

# AC12 — an UNMEASURED whole yields a NULL residual, never a number derived from a
# missing one. token-usage.sh fail-opens to its null shape on ordinary paths, and
# `// 0` on the whole-run figure would substitute zero and emit a real-looking,
# usually negative, residual — the plausible-number-nobody-can-source failure this
# feature exists to prevent, arriving through its own reconciliation. Driven with a
# stub token-usage.sh that returns measurable windows and a null whole, because that
# combination cannot be produced from a fixture transcript.
STUB="$T/stub"; mkdir -p "$STUB"
cat > "$STUB/token-usage.sh" <<'SB'
#!/usr/bin/env bash
for a in "$@"; do [ "$a" = "--windows" ] && { printf '{"windows":[{"input":1,"output":100,"cache_read":0,"cache_creation":0,"total":101,"messages":1}],"counting_rule":"x"}\n'; exit 0; }; done
printf '{"tokens_total":null,"tokens_breakdown":{"input":null,"output":null,"cache_read":null,"cache_creation":null},"counting_rule":"x"}\n'
SB
chmod +x "$STUB/token-usage.sh"; cp "$PT" "$STUB/phase-tokens.sh"
printf '{"phase":"define","at":"2026-07-07T01:00:00Z"}\n' > "$RUN/.run-phases.jsonl"
NW="$(bash "$STUB/phase-tokens.sh" --state "$RUN/STATE.json" --since 2026-07-07T00:00:00Z)"
expect "AC12 unmeasured whole -> residual null"   "$(field "$NW" '.residual.output')" "null"
expect "AC12 ...total too"                        "$(field "$NW" '.residual.total')"  "null"
expect "AC12 ...not a fabricated number"          "$(field "$NW" '.residual.output | type')" "null"
expect "AC12 measured phases still reported"      "$(field "$NW" '.tokens_by_phase.define.output')" "100"

# AC13 — the REAL default path, end to end. Every other assertion here passes
# `--transcript`, and that is exactly what hid the unbounded-scan blocker: the
# production call per phase-5-handover.md passes `--since` only and reads the live
# project directory. Driven with a controlled HOME and cwd so the slug resolves to a
# throwaway projects dir.
WORK="$T/proj"; mkdir -p "$WORK"
slug="$(printf '%s' "$WORK" | sed 's/[^a-zA-Z0-9]/-/g')"
PROJ="$T/home/.claude/projects/$slug"; mkdir -p "$PROJ"
msg "2026-07-07T01:00:30.000Z" 10 100 >  "$PROJ/s.jsonl"
msg "2026-07-07T01:01:30.000Z" 20 200 >> "$PROJ/s.jsonl"
mkdir -p "$WORK/.priest"; printf '{"phase":"done"}\n' > "$WORK/STATE.json"
printf '{"phase":"define","at":"2026-07-07T01:00:00Z"}\n{"phase":"execute","at":"2026-07-07T01:01:00Z"}\n' > "$WORK/.run-phases.jsonl"
E2E="$(cd "$WORK" && HOME="$T/home" bash "$PT" --state "$WORK/STATE.json" --since 2026-07-07T00:00:00Z)"
expect "AC13 default path: define window"  "$(field "$E2E" '.tokens_by_phase.define.output')"  "100"
expect "AC13 default path: execute window" "$(field "$E2E" '.tokens_by_phase.execute.output')" "200"
expect "AC13 default path: reconciles"     "$(field "$E2E" '([.tokens_by_phase[].output // 0] | add) + .residual.output')" "300"
mklog_canonical

# AC14 — `--since` must PARSE, not merely be present. A non-empty but unreadable
# value clears a presence check while token-usage.sh treats an unreadable lower bound
# as NO lower bound — deliberately, and documented there — so the guard is bypassed
# and the whole-run call goes unbounded again. Gate B reproduced an unrelated
# transcript leaking 9999 tokens into the residual with no error and no null.
#
# The lesson, not just the case: presence is not validity, and this is the SECOND
# time in this child that a guard checked the weaker of the two.
for bad in "garbage-not-a-date" "2026-13-45T99:99:99Z" "yesterday" "0" "-"; do
  B="$(bash "$PT" --state "$RUN/STATE.json" --since "$bad")"
  expect "AC14 unparseable --since refused [$bad]" "$(field "$B" '.tokens_by_phase')" "null"
done
expect "AC14 a real timestamp still accepted" \
  "$(field "$(bash "$PT" --state "$RUN/STATE.json" --transcript "$TR" --since 2026-07-07T00:00:00Z)" '.windows')" "4"
# ...and the refusal is a refusal, not a crash.
expect "AC14 refusal still exits 0" "$(bash "$PT" --state "$RUN/STATE.json" --since 'garbage' >/dev/null 2>&1; echo $?)" "0"

# AC15 — a phase-log row whose timestamp does not PARSE is dropped, and the drop is
# COUNTED. Unvalidated, that `at` reaches --windows, which resolves an unreadable
# bound to NO bound for that window — the same rule that let an unparseable --since
# restore an unbounded scan, one hop upstream. A single corrupt stamp would widen the
# window starting there and the one ending there, and two widened neighbours can
# overlap and double-count.
#
# Dropping is not free and that is why it is surfaced: a dropped row carries no
# information about where its boundary was, so the previous window runs on to the
# next readable stamp and ABSORBS messages belonging to the dropped phase. The
# reconciliation still balances, which is exactly why the count has to be emitted
# rather than inferred — a non-zero `dropped_rows` means some phase is over-credited
# and another is missing entirely.
mklog <<'BAD'
{"phase":"define","at":"2026-07-07T01:00:00Z"}
{"phase":"execute","at":"not-a-timestamp"}
{"phase":"review","at":"2026-07-07T01:02:00Z"}
BAD
CORRUPT="$(bash "$PT" --state "$RUN/STATE.json" --transcript "$TR")"
expect "AC15 corrupt stamp dropped"        "$(field "$CORRUPT" '.windows')" "2"
expect "AC15 ...and the drop is counted"   "$(field "$CORRUPT" '.dropped_rows')" "1"
expect "AC15 ...that phase is absent"      "$(field "$CORRUPT" '.tokens_by_phase | has("execute")')" "false"
expect "AC15 ...reconciliation still holds" "$(field "$CORRUPT" '([.tokens_by_phase[].output // 0] | add) + .residual.output')" "1050"
mklog_canonical
CLEAN="$(bash "$PT" --state "$RUN/STATE.json" --transcript "$TR")"
expect "AC15 a clean log drops nothing"    "$(field "$CLEAN" '.dropped_rows')" "0"
expect "AC15 ...a consecutive duplicate is COLLAPSED, not dropped" "$(field "$CLEAN" '.windows')" "4"

# AC9 — ONE timestamp parser, not two. The argument for putting `--windows` inside
# token-usage.sh rather than in a helper was that a second copy of the `epoch` def is
# the drift the run-clock library refused when it kept one def for both bounds. The
# first implementation then wrote a verbatim second copy INSIDE that same file,
# reproducing the exact hazard the placement decision was made to avoid. Gate A caught
# it. This pins the fix so it cannot come back.
expect "AC9 exactly one epoch definition" \
  "$(grep -c 'def epoch:' "$REPO/hooks/token-usage.sh")" "1"
expect "AC9 ...and it is the shared variable" \
  "$(grep -c '^RC_EPOCH_DEF=' "$REPO/hooks/token-usage.sh")" "1"
expect "AC9 ...used by both jq programs" \
  "$(grep -c '"\$RC_EPOCH_DEF"' "$REPO/hooks/token-usage.sh")" "2"

echo ""
echo "================ SUMMARY: $PASS passed, $FAIL failed ================"
[ "$FAIL" -eq 0 ]
