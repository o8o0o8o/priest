#!/usr/bin/env bash
# Focused test for hooks/token-usage.sh — actual token measurement from transcripts.
#
# Asserts: exact sums + breakdown from a fixture transcript; --since numeric
# filtering (excludes older lines, ignores non-assistant lines); slug-based
# auto-discovery INCLUDING dot-mapping (`.` -> `-`) and multi-transcript
# summation across a slug dir; null-not-zero on a missing transcript/dir; and
# worktree resolution — a run executing in a linked worktree finds the MAIN
# tree's transcripts, its own dir still wins when it has one, a SIBLING
# worktree's are never summed, and an existing-but-empty target dir yields null
# rather than 0.
#
# Controls $HOME + cwd so slug discovery targets a throwaway projects dir. The
# worktree block additionally builds a real repo with real linked worktrees,
# because the defect it pins only exists when cwd and the projects dir disagree —
# which a fixture keyed to its own cwd can never reproduce.
# Usage: tests/token-usage.test.sh   Exit 0 = all passed.

set -uo pipefail

# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

TU="$(cd "$(dirname "${BASH_SOURCE[0]}")/../hooks" && pwd)/token-usage.sh"
command -v jq >/dev/null 2>&1 || { echo "SKIP: jq not installed"; exit 77; }
[ -f "$TU" ] || { echo "FAIL: $TU missing"; exit 1; }

PASS=0; FAIL=0
expect(){ if [ "$2" = "$3" ]; then PASS=$((PASS+1)); printf '  PASS  %-52s (%s)\n' "$1" "$2"
  else FAIL=$((FAIL+1)); printf '  FAIL  %-52s got=%s want=%s\n' "$1" "$2" "$3"; fi; }
field(){ printf '%s' "$1" | jq -r "$2"; }

echo "================ token-usage.sh ================"

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT

# A fixture transcript: 2 in-window assistant lines, 1 pre-since assistant line
# (must be excluded), 1 non-assistant line (must be ignored).
# CRITICAL: real Claude Code transcript timestamps carry MILLISECONDS
# (2026-07-07T05:46:30.170Z) which jq fromdateiso8601 cannot parse — the
# fixtures MUST use that format or they'd mask the --since filter breaking on
# every real run. --since itself is integer-second (as STATE.history .at is).
mk_line(){ # ts input output cread ccreate
  printf '{"type":"assistant","timestamp":"%s","message":{"usage":{"input_tokens":%s,"output_tokens":%s,"cache_read_input_tokens":%s,"cache_creation_input_tokens":%s}}}\n' "$1" "$2" "$3" "$4" "$5"
}
TR="$T/session1.jsonl"
mk_line "2026-07-07T01:00:00.170Z" 100 10 1000 50  >  "$TR"
mk_line "2026-07-07T02:00:00.500Z" 200 20 2000 80  >> "$TR"
mk_line "2026-07-06T00:00:00.000Z" 999 99 9999 99  >> "$TR"   # pre-since -> excluded
printf '{"type":"user","timestamp":"2026-07-07T03:00:00.000Z","message":{"role":"user"}}\n' >> "$TR"

SINCE="2026-07-07T00:00:00Z"   # integer-second, as the orchestrator passes it
OUT="$(bash "$TU" --transcript "$TR" --since "$SINCE")"
expect "explicit transcript valid JSON" "$(printf '%s' "$OUT" | jq empty >/dev/null 2>&1; echo $?)" "0"
# expected sums (only the two in-window lines): input 300, output 30, cread 3000, ccreate 130, total 3460
expect "input sum"          "$(field "$OUT" .tokens_breakdown.input)"          "300"
expect "output sum"         "$(field "$OUT" .tokens_breakdown.output)"         "30"
expect "cache_read sum"     "$(field "$OUT" .tokens_breakdown.cache_read)"     "3000"
expect "cache_creation sum" "$(field "$OUT" .tokens_breakdown.cache_creation)" "130"
expect "total sum"          "$(field "$OUT" .tokens_total)"                    "3460"
expect "messages counted"   "$(field "$OUT" .messages)"                        "2"

# No --since => includes the pre-window line too (total 3460 + 11196 = 14656; msgs 3).
ALL="$(bash "$TU" --transcript "$TR")"
expect "no-since includes all assistant lines" "$(field "$ALL" .messages)" "3"

# --- model + Claude Code version extraction (anonymous) ----------------------
MV="$T/mv.jsonl"
printf '{"type":"assistant","version":"2.1.205","timestamp":"2026-07-07T05:00:00.0Z","message":{"model":"claude-opus-4-8","usage":{"input_tokens":1,"output_tokens":1,"cache_read_input_tokens":0,"cache_creation_input_tokens":0}}}\n' > "$MV"
MVOUT="$(bash "$TU" --transcript "$MV")"
expect "model extracted"            "$(field "$MVOUT" .model)"               "claude-opus-4-8"
expect "claude_code_version extracted" "$(field "$MVOUT" .claude_code_version)" "2.1.205"
# tokens_by_skill: attribution buckets output tokens per skill (priest-crusher: prefix
# stripped; unattributed -> "base").
BS="$T/byskill.jsonl"
printf '{"type":"assistant","attributionSkill":"priest-crusher:priest-crusher-code-review","message":{"usage":{"output_tokens":40}}}\n{"type":"assistant","message":{"usage":{"output_tokens":10}}}\n' > "$BS"
BSOUT="$(bash "$TU" --transcript "$BS")"
expect "by_skill review bucket"     "$(field "$BSOUT" '.tokens_by_skill["priest-crusher-code-review"]')" "40"
expect "by_skill base bucket"       "$(field "$BSOUT" '.tokens_by_skill.base')"                       "10"
# absent model/version -> null (the original fixture has neither)
expect "model null when absent"     "$(field "$ALL" .model)"                 "null"
expect "cc-version null when absent" "$(field "$ALL" .claude_code_version)"   "null"
# missing-file path also yields null model/version (fail-open shape)
expect "missing-file model null"    "$(field "$(bash "$TU" --transcript /no/such.jsonl)" .model)" "null"

# Slug auto-discovery WITH a dotted cwd (tests the '.'->'-' mapping) + multi-file.
WORK="$T/work.dir/sub"; mkdir -p "$WORK"     # note the dot in 'work.dir'
slug="$(printf '%s' "$WORK" | sed 's/[^a-zA-Z0-9]/-/g')"
PROJ="$T/home/.claude/projects/$slug"; mkdir -p "$PROJ"
mk_line "2026-07-07T01:00:00.170Z" 1 0 0 0 > "$PROJ/a.jsonl"     # 1 msg, total 1
mk_line "2026-07-07T01:00:00.900Z" 0 2 0 0 > "$PROJ/b.jsonl"     # 1 msg, total 2
DISC="$(cd "$WORK" && HOME="$T/home" bash "$TU" --since "$SINCE")"
expect "slug discovery valid JSON"  "$(printf '%s' "$DISC" | jq empty >/dev/null 2>&1; echo $?)" "0"
expect "multi-transcript summed"    "$(field "$DISC" .tokens_total)" "3"
expect "multi-transcript file count" "$(field "$DISC" .transcripts)" "2"

# Fail-open: missing transcript / dir -> null (NOT 0), exit 0.
MISS="$(bash "$TU" --transcript /no/such/file.jsonl --since "$SINCE")"
expect "missing file -> total null"  "$(field "$MISS" .tokens_total)" "null"
expect "missing file -> breakdown null" "$(field "$MISS" .tokens_breakdown.input)" "null"
expect "missing file exit 0" "$(bash "$TU" --transcript /no/such.jsonl >/dev/null 2>&1; echo $?)" "0"
# Empty match window (future --since) -> null, not 0.
FUT="$(bash "$TU" --transcript "$TR" --since 2099-01-01T00:00:00Z)"
expect "no matching msgs -> total null" "$(field "$FUT" .tokens_total)" "null"
# Malformed --since (contains a double-quote) must still emit VALID JSON, exit 0
# (regression: raw interpolation produced {"since":"x"y"} -> parse error).
BADQ="$(bash "$TU" --transcript /no/such.jsonl --since 'x"y')"
expect "quote in --since -> valid JSON" "$(printf '%s' "$BADQ" | jq empty >/dev/null 2>&1; echo $?)" "0"
expect "quote in --since -> exit 0"     "$(bash "$TU" --transcript /no/such.jsonl --since 'x\"y' >/dev/null 2>&1; echo $?)" "0"

# --- Worktree resolution -----------------------------------------------------
# The projects dir is named after the directory the SESSION started in, but a
# priest-crusher run executes from its own linked worktree — so a $PWD-only slug found a
# dir that was never created and reported null for the whole run. These pin the
# candidate order that fixes it, including the cases where it must NOT resolve.
if ! command -v git >/dev/null 2>&1; then
  echo "  SKIP  worktree resolution (git not installed)"
else
  WT_HOME="$T/wthome"
  GT="$T/gitrepo"                      # the main worktree
  mkdir -p "$GT"
  ( cd "$GT" && git init -q -b main . && git config user.email t@t.t && git config user.name t \
      && echo x > f && git add f && git commit -qm init ) >/dev/null 2>&1
  ( cd "$GT" && git worktree add "$T/gitrepo-wt" -b run/x ) >/dev/null 2>&1
  ( cd "$GT" && git worktree add "$T/gitrepo-sib" -b run/sib ) >/dev/null 2>&1
  WT="$T/gitrepo-wt"; SIB="$T/gitrepo-sib"
  slugdir(){ printf '%s/.claude/projects/%s' "$1" "$(printf '%s' "$2" | sed 's/[^a-zA-Z0-9]/-/g')"; }

  # Transcripts under the MAIN tree's slug only. Total 100+10+1000+50 = 1160.
  MAIN_PROJ="$(slugdir "$WT_HOME" "$GT")"; mkdir -p "$MAIN_PROJ"
  mk_line "2026-07-07T01:00:00.170Z" 100 10 1000 50 > "$MAIN_PROJ/main.jsonl"

  W1="$(cd "$WT" && HOME="$WT_HOME" bash "$TU" --since "$SINCE")"
  expect "worktree cwd finds main-tree transcripts" "$(field "$W1" .tokens_total)" "1160"
  expect "worktree cwd counts one transcript"       "$(field "$W1" .transcripts)"  "1"

  # cwd IS the main worktree: candidate 1 wins and nothing about it changes.
  M1="$(cd "$GT" && HOME="$WT_HOME" bash "$TU" --since "$SINCE")"
  expect "main-tree cwd unchanged"                  "$(field "$M1" .tokens_total)" "1160"

  # A session genuinely started IN the worktree keeps its own dir. Total 1+1 = 2,
  # deliberately different from the main tree's so the winner is identifiable.
  WT_PROJ="$(slugdir "$WT_HOME" "$WT")"; mkdir -p "$WT_PROJ"
  mk_line "2026-07-07T01:00:00.500Z" 1 1 0 0 > "$WT_PROJ/own.jsonl"
  W2="$(cd "$WT" && HOME="$WT_HOME" bash "$TU" --since "$SINCE")"
  expect "worktree's own non-empty dir wins"        "$(field "$W2" .tokens_total)" "2"
  rm -rf "$WT_PROJ"

  # A SIBLING worktree's transcripts must never be summed. Total 5000+4000+500+499
  # = 9999, so the figure alone identifies which dir was read.
  SIB_PROJ="$(slugdir "$WT_HOME" "$SIB")"; mkdir -p "$SIB_PROJ"
  mk_line "2026-07-07T01:00:00.700Z" 5000 4000 500 499 > "$SIB_PROJ/sib.jsonl"
  W3="$(cd "$WT" && HOME="$WT_HOME" bash "$TU" --since "$SINCE")"
  expect "sibling worktree is not summed"           "$(field "$W3" .tokens_total)" "1160"

  # Target dir EXISTS but holds no transcripts -> null, never 0.
  E_HOME="$T/ehome"
  mkdir -p "$(slugdir "$E_HOME" "$GT")"
  W4="$(cd "$WT" && HOME="$E_HOME" bash "$TU" --since "$SINCE")"
  expect "empty target dir -> total null"           "$(field "$W4" .tokens_total)" "null"
  expect "empty target dir -> input null"           "$(field "$W4" .tokens_breakdown.input)" "null"
  expect "empty target dir -> exit 0" \
    "$(cd "$WT" && HOME="$E_HOME" bash "$TU" --since "$SINCE" >/dev/null 2>&1; echo $?)" "0"

  # Not a worktree of any repo holding transcripts -> the fail-open shape holds at
  # the new boundary too.
  NR="$T/norepo"; mkdir -p "$NR"
  W5="$(cd "$NR" && HOME="$E_HOME" bash "$TU" --since "$SINCE")"
  expect "non-repo cwd -> total null"               "$(field "$W5" .tokens_total)" "null"

  # GIT_DIR / GIT_COMMON_DIR must not be able to answer the topology question:
  # they name a repo, and the question is about this DIRECTORY. Point GIT_DIR at
  # an UNRELATED repo's linked worktree and the unhardened probe answers for that
  # repo — naming its main tree and summing its transcripts as this run's cost,
  # non-null and wrong rather than fail-open. Repo B's decoy totals 7777, a value
  # no other fixture here uses, so the figure alone says which repo was read.
  BMAIN="$T/repoB"; mkdir -p "$BMAIN"
  ( cd "$BMAIN" && git init -q -b main . && git config user.email t@t.t && git config user.name t \
      && echo y > g && git add g && git commit -qm init ) >/dev/null 2>&1
  ( cd "$BMAIN" && git worktree add "$T/repoB-wt" -b run/y ) >/dev/null 2>&1
  BPROJ="$(slugdir "$WT_HOME" "$BMAIN")"; mkdir -p "$BPROJ"
  mk_line "2026-07-07T01:00:00.800Z" 7000 700 70 7 > "$BPROJ/decoy.jsonl"
  W6="$(cd "$WT" && HOME="$WT_HOME" GIT_DIR="$T/repoB/.git/worktrees/repoB-wt" \
        bash "$TU" --since "$SINCE")"
  expect "GIT_DIR cannot redirect the probe"        "$(field "$W6" .tokens_total)" "1160"
  W7="$(cd "$WT" && HOME="$WT_HOME" GIT_COMMON_DIR="$T/repoB/.git" \
        bash "$TU" --since "$SINCE")"
  expect "GIT_COMMON_DIR cannot redirect it either" "$(field "$W7" .tokens_total)" "1160"
fi

# --- --until: the bounded window ---------------------------------------------
#
# The window is HALF-OPEN [since, until). $TR's three lines sit at 01:00:00.170Z,
# 02:00:00.500Z and 03:00:00.000Z with input 100/200/400. Line 2 is the boundary
# case ON PURPOSE: `epoch` strips its fractional part, landing it on exactly
# 02:00:00Z, so a strict `<` must exclude it. Expected sums below are arithmetic
# over the fixture, never a re-run of the script.
W="$(bash "$TU" --transcript "$TR" --since 2026-07-07T00:00:00Z --until 2026-07-07T02:00:00Z)"
expect "--until: window keeps only line 1"    "$(field "$W" .tokens_breakdown.input)" "100"
expect "--until: window message count"        "$(field "$W" .messages)"               "1"
expect "--until: boundary line EXCLUDED"      "$(field "$W" .tokens_breakdown.output)" "10"

# An empty window is UNMEASURABLE, not a measured zero — the same null-not-0 rule
# the --since path already holds, now reachable with both bounds set.
EW="$(bash "$TU" --transcript "$TR" --since 2026-07-07T02:30:00Z --until 2026-07-07T02:45:00Z)"
expect "empty window -> total null"           "$(field "$EW" .tokens_total)"                    "null"
expect "empty window -> input null"           "$(field "$EW" .tokens_breakdown.input)"          "null"
expect "empty window -> cache_creation null"  "$(field "$EW" .tokens_breakdown.cache_creation)" "null"

# A malformed --until must NOT fall back to summing everything. Before --until
# existed the flag was swallowed by the arg parser's catch-all and this same call
# returned 7999 — a full sum under a window the caller asked for and did not get.
BU="$(bash "$TU" --transcript "$TR" --since 2026-07-07T00:00:00Z --until 'not-a-date')"
expect "malformed --until -> total null"      "$(field "$BU" .tokens_total)" "null"
# The fail-open emission still names the bound it could not read, so a reader of
# artifacts/token-usage.json can tell WHICH window produced the null.
expect "malformed --until still echoed"       "$(field "$BU" .until)" "not-a-date"
expect "malformed --until exit 0" "$(bash "$TU" --transcript "$TR" --until 'not-a-date' >/dev/null 2>&1; echo $?)" "0"

# The echo is CONDITIONAL: present when a bound was applied, ABSENT when none was.
# Not empty-string, not null — those would collapse "no upper bound" into "this
# upper bound", and would change the bytes the --since-only caller reads.
expect "until echoed when set"   "$(field "$(bash "$TU" --transcript "$TR" --until 2026-07-07T02:00:00Z)" 'has("until")')" "true"
expect "until echoed value"      "$(field "$(bash "$TU" --transcript "$TR" --until 2026-07-07T02:00:00Z)" .until)" "2026-07-07T02:00:00Z"
expect "until key ABSENT unset"  "$(field "$(bash "$TU" --transcript "$TR")" 'has("until")')" "false"
expect "bare --until = not set"  "$(field "$(bash "$TU" --transcript "$TR" --until)" 'has("until")')" "false"

# BYTE-IDENTICAL to the pre-change script when --until is absent. The baseline is
# pinned from the pre-change binary at Phase-1 pre-flight; this is the guard on
# the one existing hook caller (record-outcome.sh, --since only).
# The expected bytes are arithmetic over $TR's two in-window lines (input 100+200,
# output 10+20, cache_read 1000+2000, cache_creation 50+80), which the individual
# assertions at the top of this file already establish independently. What this
# adds is the WHOLE emission: key order, and the absence of an `until` key.
#
# RE-PINNED, deliberately. This assertion originally pinned the pre-`--until`
# emission byte-for-byte, to guarantee the one existing caller saw no change. The
# subagents change then ADDED a `counting_rule` key, which alters those bytes on
# purpose. The guarantee it was protecting still holds — record-outcome.sh parses
# with `jq empty` and reads named fields, so an added key cannot break it — so the
# assertion is re-pinned to the new exact shape rather than deleted. Deleting it
# would remove the only check that catches an UNINTENDED shape change.
PIN='{"tokens_total":3460,"tokens_breakdown":{"input":300,"output":30,"cache_read":3000,"cache_creation":130},"model":null,"claude_code_version":null,"tokens_by_skill":{"base":30},"messages":2,"transcripts":1,"since":"2026-07-07T00:00:00Z","counting_rule":"explicit-transcript"}'
expect "no --until -> byte-identical output" "$(bash "$TU" --transcript "$TR" --since 2026-07-07T00:00:00Z)" "$PIN"

# Regression guard for the SAME bug class since_esc exists for: a quote in the
# echoed value once produced {"since":"x"y"} — invalid JSON from a script whose
# contract is to fail open to valid JSON. AC5 opens that hole for the new flag.
QU="$(bash "$TU" --transcript "$TR" --until 'x"y')"
expect "quote in --until -> valid JSON" "$(printf '%s' "$QU" | jq empty >/dev/null 2>&1; echo $?)" "0"
expect "quote in --until -> exit 0" "$(bash "$TU" --transcript "$TR" --until 'x\"y' >/dev/null 2>&1; echo $?)" "0"
expect "quote in --until -> total null" "$(field "$QU" .tokens_total)" "null"

# An inverted window is impossible, so it is UNMEASURABLE — no special case, the
# same half-open predicate yields zero matches.
INV="$(bash "$TU" --transcript "$TR" --since 2026-07-07T03:00:00Z --until 2026-07-07T01:00:00Z)"
expect "inverted window -> total null" "$(field "$INV" .tokens_total)" "null"

# The two bounds are independent, and this asserts BOTH halves of that at once.
# A malformed --since drops only ITS clause — the documented, deliberately-unfixed
# behaviour — so the 2026-07-06 line (input 999) that --since was excluding comes
# back; and the upper bound still applies, so the 02:00:00.500Z line stays out.
# Expected input is therefore 100 + 999 = 1099 over 2 messages. A run that ignored
# the upper bound would read 1299/3; one that nulled out on the bad --since, 0.
MIX="$(bash "$TU" --transcript "$TR" --since 'garbage' --until 2026-07-07T02:00:00Z)"
expect "bad --since: lower bound dropped, upper kept" "$(field "$MIX" .tokens_breakdown.input)" "1099"
expect "bad --since: msg count"                       "$(field "$MIX" .messages)"               "2"

# The window applies on the multi-file slug-discovery path too — the predicate is
# per-line and file-agnostic, but "low risk" is not "exercised".
DISCU="$(cd "$WORK" && HOME="$T/home" bash "$TU" --since "$SINCE" --until 2026-07-07T01:00:01Z)"
expect "discovery path: window keeps both"    "$(field "$DISCU" .tokens_total)" "3"
expect "discovery path still sees both files" "$(field "$DISCU" .transcripts)" "2"
DISCX="$(cd "$WORK" && HOME="$T/home" bash "$TU" --since "$SINCE" --until 2026-07-07T01:00:00Z)"
expect "discovery path: window excludes both" "$(field "$DISCX" .tokens_total)" "null"

# --until goes through the SAME `epoch` def as every line timestamp, so ITS
# fractional part is stripped too. Consequence worth pinning rather than
# discovering: a sub-second window is not expressible, and asking for one silently
# rounds down to the second. Both discovery-path lines sit at 01:00:00 after
# stripping, so a .900Z bound excludes them exactly as a flat 01:00:00Z does.
DISCF="$(cd "$WORK" && HOME="$T/home" bash "$TU" --since "$SINCE" --until 2026-07-07T01:00:00.900Z)"
expect "--until fractional part is stripped" "$(field "$DISCF" .tokens_total)" "null"

# --- subagent transcripts: the files the file list never opened -------------
#
# Two shapes in one fixture: the session's own transcript at the top level, and
# one spawned-agent file under <session>/subagents/. Expected sums are arithmetic
# over the fixture — top level output 100+200=300 over 2 messages, subagent
# 300+400=700 over 2 — so dropping EITHER shape fails. Baseline before the glob
# existed was [300,2] with transcripts=1.
SA="$T/sa"; mkdir -p "$SA"
sa_slug="$(printf '%s' "$SA" | sed 's/[^a-zA-Z0-9]/-/g')"
SAP="$T/sahome/.claude/projects/$sa_slug"
mkdir -p "$SAP/sess-1/subagents" "$SAP/sess-2/tool-results"
sa_line(){ printf '{"type":"assistant","isSidechain":%s,"attributionSkill":%s,"timestamp":"%s","message":{"usage":{"input_tokens":%s,"output_tokens":%s,"cache_read_input_tokens":0,"cache_creation_input_tokens":0}}}\n' "$1" "$2" "$3" "$4" "$5"; }
sa_line false '"priest-crusher:priest-crusher"'        "2026-07-07T01:00:00.100Z" 10 100 >  "$SAP/sess-1.jsonl"
sa_line false null                       "2026-07-07T01:00:01.100Z" 20 200 >> "$SAP/sess-1.jsonl"
sa_line true  '"priest-crusher:priest-crusher-verify"' "2026-07-07T01:00:02.100Z" 30 300 >  "$SAP/sess-1/subagents/agent-aaa.jsonl"
sa_line true  '"code-review"'            "2026-07-07T01:00:03.100Z" 40 400 >> "$SAP/sess-1/subagents/agent-aaa.jsonl"
# A .meta.json sidecar sits beside every real agent transcript on disk (185 of each
# were counted in one project). The .jsonl suffix is what excludes it — assert that,
# because a glob widened to agent-* would swallow it and emit garbage.
printf '{"not":"a transcript"}\n' > "$SAP/sess-1/subagents/agent-aaa.meta.json"
# tool-results/ is the only other directory shape under a session and holds no
# .jsonl at all. Assert the glob does not wander into it.
printf 'not a transcript\n' > "$SAP/sess-2/tool-results/x.txt"

SAOUT="$(cd "$SA" && HOME="$T/sahome" bash "$TU")"
expect "subagents: output summed across both shapes" "$(field "$SAOUT" .tokens_breakdown.output)" "1000"
expect "subagents: message count across both shapes" "$(field "$SAOUT" .messages)"                 "4"
expect "subagents: transcripts counts every file opened" "$(field "$SAOUT" .transcripts)"          "2"
expect "subagents: sidecar .meta.json excluded"   "$(field "$SAOUT" .transcripts)"                 "2"
# Attribution: a sidechain line is bucketed by its OWN attributionSkill, with the
# priest-crusher: prefix stripped exactly as a top-level line's is. Neither of these two
# skills appears at the top level, so a run that ignored subagents cannot produce them.
expect "subagents: prefixed skill attributed"    "$(field "$SAOUT" '.tokens_by_skill["priest-crusher-verify"]')" "300"
expect "subagents: bare skill attributed"        "$(field "$SAOUT" '.tokens_by_skill["code-review"]')"    "400"
expect "subagents: top-level skills unaffected"  "$(field "$SAOUT" '.tokens_by_skill["priest-crusher"]')"        "100"

# counting_rule names the RULE APPLIED, not what was found, so it is a usable
# corpus key: two runs under identical code carry the same value whether or not
# either happened to spawn an agent.
expect "counting_rule on the scan path"    "$(field "$SAOUT" .counting_rule)" "main-loop+subagents"
expect "counting_rule on --transcript"     "$(field "$(bash "$TU" --transcript "$SAP/sess-1.jsonl")" .counting_rule)" "explicit-transcript"
# Present on the fail-open path too, and still naming the branch that was taken —
# a null emission missing it would be indistinguishable from an OLD-rule figure.
expect "counting_rule survives emit_null (transcript)" "$(field "$(bash "$TU" --transcript /no/such.jsonl)" .counting_rule)" "explicit-transcript"
expect "counting_rule survives emit_null (scan)"       "$(field "$(cd / && HOME=/nonexistent bash "$TU")" .counting_rule)"   "main-loop+subagents"
# A scan finding no subagents/ anywhere still reports the rule it ran.
SB="$T/sb"; mkdir -p "$SB"; sb_slug="$(printf '%s' "$SB" | sed 's/[^a-zA-Z0-9]/-/g')"
mkdir -p "$T/sbhome/.claude/projects/$sb_slug"
sa_line false null "2026-07-07T01:00:00.100Z" 1 1 > "$T/sbhome/.claude/projects/$sb_slug/only.jsonl"
expect "counting_rule when no subagents exist" "$(field "$(cd "$SB" && HOME="$T/sbhome" bash "$TU")" .counting_rule)" "main-loop+subagents"

# AC4, in two halves — and the method here is deliberately NOT a bare
# grep-for-absence. That was the first design and Gate A broke it: a sweep whose
# patterns are fitted to the wording it already knows about misses a site phrased
# differently (docs/COST.md said "sub-agent sidechains ... approximate", a word
# order none of the patterns matched), and widening the patterns then flags the
# CORRECTIONS themselves, because "X is no longer true" contains "X". Absence of a
# phrase cannot distinguish asserting a claim from retiring it.
#
# Half 1 — the specific retired assertions are gone. Narrow and literal, because
# these exact strings only ever appeared as the old claim.
REPO="$(cd "$(dirname "$TU")/../../.." && pwd)"
gone="$(grep -rlE 'tokens are NOT in the transcript|do not appear in the transcript|approximate for sub-agent sidechains' \
  "$REPO/plugins/priest-crusher/hooks" "$REPO/plugins/priest-crusher/docs" "$REPO/plugins/priest-crusher/skills" "$REPO/docs" 2>/dev/null \
  | grep -vc CHANGELOG || true)"
expect "retired subagent-gap assertions gone" "$gone" "0"

# Half 2 — every file that substantively documents how token measurement treats
# sub-agent work now NAMES the new behaviour. This is the half that survives a
# reworded site: a file cannot pass by deleting a sentence, only by carrying the
# correction. Each must reference the subagents/ path or the counting_rule field.
for doc in \
  "$REPO/plugins/priest-crusher/hooks/token-usage.sh" \
  "$REPO/plugins/priest-crusher/hooks/estimate.sh" \
  "$REPO/plugins/priest-crusher/docs/telemetry.md" \
  "$REPO/plugins/priest-crusher/skills/priest-crusher/references/phase-5-handover.md" \
  "$REPO/docs/COST.md" ; do
  expect "correction present in $(basename "$doc")" \
    "$(grep -qE 'subagents/|counting_rule' "$doc" 2>/dev/null && echo yes || echo no)" "yes"
done

echo ""
echo "================ SUMMARY: $PASS passed, $FAIL failed ================"
[ "$FAIL" -eq 0 ]
