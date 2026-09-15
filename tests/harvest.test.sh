#!/usr/bin/env bash
# harvest.test.sh — fixture tests for bin/priest-harvest.
#
# The harvester is a pure function of a corpus directory plus the git repos that
# corpus references, so it is testable without a plugin, a run, or the real
# machine ledger. Every test here builds its own throwaway git repo and its own
# corpus, and points the command at them with PRIEST_CORPUS / PRIEST_LEDGER.
#
# WHAT THIS SUITE IS ACTUALLY FOR, because a fixture-per-shape table is exactly
# the thing that passes vacuously. Three bugs got through a written plan, two
# rounds of plan critique and a plan-gate judge, and were caught only by RUNNING
# the command. All three were silent:
#
#   1. BSD `tr` does not understand `\x1f`; it maps tab to the letter `x`. Every
#      field split failed, all 492 findings were skipped, and the run printed a
#      cleanly-closing funnel of ZERO. So `funnel closes` is asserted here ONLY
#      alongside a positive `in` — closure at in=0 is vacuous and was observed.
#   2. The empty-text guard sat outside the counter, so six real findings vanished
#      without entering the funnel. Hence the `no-text` class is asserted by count,
#      not merely tolerated.
#   3. A filename was interpolated into a grep regex — leading dashes read as
#      options, and paths are full of metacharacters.
#
# So the assertions below are written to fail on a silent drop, not only on a
# crash. Each shape gets a positive fixture AND a near-miss asserting the shape is
# not being quietly ignored.
#
# Usage: bash tests/harvest.test.sh

set -uo pipefail

# --- settings isolation ---------------------------------------------------
# priest now resolves settings from a config file when an env var is unset. A
# suite that let that file be the real one would pass or fail on whatever the
# developer happens to have configured — and the cases that assert an ABSENCE
# (`env -u PRIEST_NOTIFY_CMD`, an unset telemetry endpoint) are exactly the ones
# a stray config would quietly satisfy.
#
# /dev/null, not a temp file. The resolver skips any path that is not a regular
# file, so this reads as "nothing configured" — and it needs no cleanup, which
# matters because most suites install their own EXIT trap further down and a trap
# added here would simply be overwritten by it.
export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"
# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HARVEST="$HERE/../bin/priest-harvest"
pass=0; fail=0

ok()  { printf 'ok   %s\n' "$1"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n  %s\n' "$1" "$2"; fail=$((fail+1)); }

eq() {  # <name> <expected> <actual>
  [ "$2" = "$3" ] && ok "$1" || bad "$1" "want [$2], got [$3]"
}
truthy() {  # <name> <jq-filter> <json>   -- one JSON value
  local out
  out="$(printf '%s' "$3" | jq -e "$2" 2>&1)" && ok "$1" || bad "$1" "filter gave: ${out:-false}"
}
truthy_all() {  # <name> <jq-filter> <jsonl-file>  -- the filter sees the whole array
  local out
  out="$(jq -e -s "$2" "$3" 2>&1)" && ok "$1" || bad "$1" "filter gave: ${out:-false}"
}

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# ---------------------------------------------------------------------------
# A throwaway origin repo. Anchors resolve against real git objects, so blame has
# something to blame — using a real repo rather than mocking git is the point.
# ---------------------------------------------------------------------------
REPO="$WORK/origin"
mkdir -p "$REPO/src"
cd "$REPO" || exit 1
git init -q .
git config user.email t@example.invalid
git config user.name  t
printf 'export function alpha() {\n  return 1;\n}\n' > src/alpha.ts
printf 'export function beta() {\n  return 2;\n}\n'  > src/beta.ts
printf 'dup\n' > src/dup.ts
# `data.json` and `data.jsonl` both TRACKED, on purpose: an unanchored extension
# alternation matched the shorter name inside the longer one and resolved a
# `.jsonl` citation to a different real file, with "exact" confidence.
# 12 lines, so a `:08` line cite lands INSIDE the file. Needed to prove the
# octal fix normalises rather than merely stops aborting: against a 3-line file
# line 8 is past EOF and correctly nulls the hint, which hides the normalisation.
printf 'l1\nl2\nl3\nl4\nl5\nl6\nl7\nl8\nl9\nl10\nl11\nl12\n' > src/long.ts
printf '{"a":1}\n' > data.json
printf '{"b":2}\n{"c":3}\n' > data.jsonl
mkdir -p src/nested && printf 'dup nested\n' > src/nested/dup.ts
git add -A && git commit -qm init
BRANCH=feat/fixture
git switch -qc "$BRANCH"
printf 'export function gamma() {\n  return 3;\n}\n' > src/gamma.ts
git add -A && git commit -qm second
cd "$HERE" || exit 1

# ---------------------------------------------------------------------------
# Corpus builder. `state` is the STATE.json body; the index row points at the
# throwaway repo and branch above.
# ---------------------------------------------------------------------------
mk_corpus() {  # <dir> <state-json>
  local d="$1" body="$2"
  mkdir -p "$d/state" "$d/meta"
  printf '%s' "$body" > "$d/state/001.STATE.json"
  {
    printf 'seq\trepo_root\tbranch\tphase\tbranch_tip_ts\tsrc_path\tsha256\n'
    printf '001\t%s\t%s\tdone\t0\tx\tx\n' "$REPO" "$BRANCH"
  } > "$d/meta/index-20260101T000000Z.tsv"
}

# run the harvester and return the --json funnel
harvest_json() {  # <corpus-dir> [extra args...]
  local c="$1"; shift
  local l="$c/.ledger"
  mkdir -p "$l"
  PRIEST_CORPUS="$c" PRIEST_LEDGER="$l" bash "$HARVEST" --from-corpus --json "$@" 2>/dev/null
}
ledger_of() { printf '%s/.ledger' "$1"; }

case_dir() { local d="$WORK/$1"; mkdir -p "$d"; printf '%s' "$d"; }

# ===========================================================================
# 1. followups[] — object shape (403 of 492 in the real corpus)
# ===========================================================================
D="$(case_dir c_fu_obj)"
mk_corpus "$D" '{"branch":"feat/fixture","base":"HEAD","followups":[
  {"at":"2026-01-01T00:00:00Z","source":"gate-b","note":"src/alpha.ts:2 — returns a bare 1 with no bounds check"}
],"gates":{"code_review":{"deferred":[]}},"history":[]}'
J="$(harvest_json "$D")"
truthy "followups object: in == 1"                  '.funnel.in == 1'       "$J"
truthy "followups object: stored == 1"              '.funnel.stored == 1'   "$J"
truthy "followups object: funnel closes"            '.closes == true'       "$J"

# NEAR-MISS: the same corpus with the note emptied must NOT still store a row.
# A reader that stopped honouring the object shape and fell back to some default
# would keep storing here; this is what makes the positive above non-vacuous.
D="$(case_dir c_fu_obj_nm)"
mk_corpus "$D" '{"branch":"feat/fixture","base":"HEAD","followups":[
  {"at":"2026-01-01T00:00:00Z","source":"gate-b","note":""}
],"gates":{"code_review":{"deferred":[]}},"history":[]}'
J="$(harvest_json "$D")"
truthy "near-miss: an empty note stores nothing"    '.funnel.stored == 0'         "$J"
truthy "near-miss: and is COUNTED as no-text"       '.funnel["no-text"] == 1'     "$J"
truthy "near-miss: funnel still closes"             '.closes == true'             "$J"

# ===========================================================================
# 2. followups[] — bare string (4 of 492; no `at`, no `source`)
# ===========================================================================
D="$(case_dir c_fu_str)"
mk_corpus "$D" '{"branch":"feat/fixture","base":"HEAD","followups":[
  "src/beta.ts:2 — beta() has no callers and no test"
],"gates":{"code_review":{"deferred":[]}},"history":[]}'
J="$(harvest_json "$D")"
truthy "followups bare string: read, not dropped"   '.funnel.in == 1'      "$J"
truthy "followups bare string: stored"              '.funnel.stored == 1'  "$J"

# NEAR-MISS: a reader that only handled objects would drop this silently. Assert
# the verbatim string reached raw.jsonl — the file that must never lose text.
RAWF="$(ledger_of "$D")/raw.jsonl"
eq "bare string is verbatim in raw.jsonl" "1" \
   "$(grep -c 'beta() has no callers' "$RAWF" 2>/dev/null | head -1)"

# ===========================================================================
# 3-6. deferred[] — all four real shapes
# ===========================================================================
D="$(case_dir c_def_all)"
mk_corpus "$D" '{"branch":"feat/fixture","base":"HEAD","followups":[],
"gates":{"code_review":{"deferred":[
  {"at":"2026-01-01T00:00:00Z","label":"required","location":"src/alpha.ts:2","note":"shape A: label+location+note"},
  {"at":"2026-01-01T00:00:00Z","n":2,"note":"shape B: src/beta.ts has n instead of a location"},
  {"at":"2026-01-01T00:00:00Z","location":"src/gamma.ts:2","note":"shape C: no label"},
  {"at":"2026-01-01T00:00:00Z","finding":"shape D: src/alpha.ts already fixed","grade":"deferred","resolved":"fixed in round 2","resolved_at":"2026-01-01T01:00:00Z"}
]}},"history":[]}'
J="$(harvest_json "$D")"
truthy "deferred: all four shapes read"             '.funnel.in == 4'                  "$J"
truthy "deferred: the resolved one is counted"      '.funnel["already-resolved"] == 1' "$J"
truthy "deferred: funnel closes"                    '.closes == true'                  "$J"
ENTF="$(ledger_of "$D")/entries.jsonl"
truthy "deferred: the resolved one is NOT stored (3 of 4)" '.funnel.stored == 3' "$J"
# The raw record for the resolved finding EXISTS (raw is written before any
# refusal), so "not stored" means no ENTRY points at it. Asserted through
# raw_ref rather than by grepping entries for note text: entries carry note text
# in no field, so that grep returned 0 unconditionally and survived a mutation
# that disabled the skip outright.
RIDRES="$(jq -Rr 'fromjson? | select((.verbatim // "") | test("already fixed")) | .id' \
          "$(ledger_of "$D")/raw.jsonl" 2>/dev/null | head -1)"
eq "deferred: the resolved finding has a raw record" "1" \
   "$(printf '%s' "$RIDRES" | grep -c . || true)"
eq "deferred: no ENTRY points at the resolved raw record" "0" \
   "$(jq -Rr --arg r "$RIDRES" 'fromjson? | select(.raw_ref == $r) | .id' "$ENTF" 2>/dev/null | grep -c . || true)"
eq "deferred: all four reach raw.jsonl verbatim" "4" \
   "$(grep -c 'shape [ABCD]:' "$(ledger_of "$D")/raw.jsonl" 2>/dev/null | head -1)"

# NEAR-MISS: drop `resolved` from shape D and it must now be stored — proving the
# skip is driven by that field and is not an accident of the fixture.
D="$(case_dir c_def_nm)"
mk_corpus "$D" '{"branch":"feat/fixture","base":"HEAD","followups":[],
"gates":{"code_review":{"deferred":[
  {"at":"2026-01-01T00:00:00Z","finding":"shape D: src/alpha.ts already fixed","grade":"deferred"}
]}},"history":[]}'
J="$(harvest_json "$D")"
truthy "near-miss: without .resolved it IS stored"  '.funnel["already-resolved"] == 0' "$J"
truthy "near-miss: and lands as an entry"           '.funnel.stored == 1'              "$J"

# ===========================================================================
# 7. history[] — the third source array, and the ONLY source of `drift`
# ===========================================================================
D="$(case_dir c_hist)"
mk_corpus "$D" '{"branch":"feat/fixture","base":"HEAD","followups":[],
"gates":{"code_review":{"deferred":[]}},"history":[
  {"at":"2026-01-01T00:00:00Z","phase":"execute-checkpoint","result":"drift","summary":"blast radius grew","files":["src/alpha.ts","src/beta.ts"]},
  {"at":"2026-01-01T00:00:00Z","phase":"review","result":"fail","summary":"src/beta.ts:1 round 1 had 2 required findings"},
  {"at":"2026-01-01T00:00:00Z","phase":"review","result":"pass","summary":"src/alpha.ts:1 this must NOT be harvested"}
]}'
J="$(harvest_json "$D")"
truthy "history: only fail/drift/reopened are read" '.funnel.in == 2'      "$J"
eq "history: a pass entry is never harvested" "0" \
   "$(grep -c 'must NOT be harvested' "$(ledger_of "$D")/raw.jsonl" 2>/dev/null | head -1)"
ENTF="$(ledger_of "$D")/entries.jsonl"
truthy_all "history: the drift entry carries kind=drift" \
  'map(select(.tags.kind == "drift")) | length == 1' "$ENTF"
truthy_all "history: drift consume_at is LOOKED UP, not authored" \
  'map(select(.tags.kind == "drift") | .tags.consume_at) | .[0] == ["plan"]' "$ENTF"

# ---------------------------------------------------------------------------
# The SECOND derivable kind. §4.1 names two deterministic mappings and R7
# promises both, but only `drift` shipped — 9 harvestable findings across 18 real
# state files carried `weakly-satisfied` and every one was stored with kind null.
# AC 13 missed it because it only asserted the drift case, so the criterion was
# as incomplete as the code. Both directions are asserted here now.
# ---------------------------------------------------------------------------
D="$(case_dir c_weak)"
mk_corpus "$D" '{"branch":"feat/fixture","base":"HEAD","followups":[],
"gates":{"code_review":{"deferred":[]}},"history":[
  {"at":"x","phase":"gate-a","result":"fail","summary":"src/alpha.ts:2 Gate A returned 1 weakly-satisfied AC"},
  {"at":"x","phase":"review","result":"fail","summary":"src/beta.ts:2 an ordinary failure with no marker"}
]}'
harvest_json "$D" >/dev/null
ENTF="$(ledger_of "$D")/entries.jsonl"
truthy_all "weakly-satisfied derives kind=test-gap" \
  'map(select(.tags.kind == "test-gap")) | length == 1' "$ENTF"
truthy_all "test-gap consume_at is LOOKED UP, not authored" \
  'map(select(.tags.kind == "test-gap") | .tags.consume_at) | .[0] == ["plan","verify"]' "$ENTF"
# NEAR-MISS: the sibling entry has no marker and must stay null-kind, proving the
# mapping is driven by the marker and not by the source array.
truthy_all "near-miss: an unmarked failure stays kind null" \
  'map(select(.tags.kind == null)) | length == 1' "$ENTF"

# ===========================================================================
# 8. The three source ARRAYS, each droppable independently. Bug 1 dropped all
#    three at once and still closed its funnel, so each is asserted alone.
# ===========================================================================
D="$(case_dir c_all_three)"
mk_corpus "$D" '{"branch":"feat/fixture","base":"HEAD",
"followups":[{"at":"x","source":"gate-b","note":"src/alpha.ts:2 from followups"}],
"gates":{"code_review":{"deferred":[{"at":"x","label":"required","location":"src/beta.ts:2","note":"from deferred"}]}},
"history":[{"at":"x","phase":"review","result":"fail","summary":"src/gamma.ts:2 from history"}]}'
J="$(harvest_json "$D")"
truthy "all three arrays read in one pass"          '.funnel.in == 3'     "$J"
truthy "all three stored"                           '.funnel.stored == 3' "$J"
RAWF="$(ledger_of "$D")/raw.jsonl"
for src in followups gates.code_review.deferred history; do
  eq "source_array recorded: $src" "1" \
     "$(jq -r --arg s "$src" 'select(.source_array == $s) | .id' "$RAWF" 2>/dev/null | grep -c . || printf 0)"
done

# ===========================================================================
# 9. Type-checks. rounds is an array in 36 runs, null in 23, and a NUMBER in 1.
# ===========================================================================
for shape in '6' 'null' '[]'; do
  D="$(case_dir "c_rounds_$(printf '%s' "$shape" | tr -dc 'a-z0-9')")"
  mk_corpus "$D" '{"branch":"feat/fixture","base":"HEAD","followups":[{"at":"x","source":"s","note":"src/alpha.ts:2 t"}],
  "gates":{"code_review":{"deferred":[],"rounds":'"$shape"'}},"history":[]}'
  J="$(harvest_json "$D")"
  truthy "rounds = $shape does not crash the run"    '.funnel.in == 1' "$J"
done

# a non-array in each SOURCE array must be counted, never iterated
D="$(case_dir c_src_nonarray)"
mk_corpus "$D" '{"branch":"feat/fixture","base":"HEAD","followups":7,
"gates":{"code_review":{"deferred":"nope"}},"history":{"not":"an array"}}'
J="$(harvest_json "$D")"
truthy "non-array sources yield in == 0, no crash"  '.funnel.in == 0'  "$J"
truthy "non-array sources still close the funnel"   '.closes == true'  "$J"

# ===========================================================================
# 10. Entry shape (AC 10 / 11 / 13 / 14 / 26)
# ===========================================================================
D="$(case_dir c_shape)"
mk_corpus "$D" '{"branch":"feat/fixture","base":"HEAD","followups":[
  {"at":"2026-01-01T00:00:00Z","source":"gate-b","note":"src/alpha.ts:2 — a finding"}
],"gates":{"code_review":{"deferred":[]}},"history":[]}'
harvest_json "$D" >/dev/null
E="$(cat "$(ledger_of "$D")/entries.jsonl")"
truthy "entry has schema/id/repo_key/anchor/raw_ref/tags" \
  '.schema and .id and .repo_key and .anchor and .raw_ref and .tags' "$E"
truthy "repo_key is 12 hex, no basename"            '.repo_key | test("^[0-9a-f]{12}$")' "$E"
truthy "anchor is content-addressed"                '.anchor.content_key != null'        "$E"
truthy "anchor confidence is exact for a real path" '.anchor.confidence == "exact"'      "$E"
truthy "line_hint recorded as a hint"               '.anchor.line_hint == 2'             "$E"
truthy "pending row: claim is null"                 '.claim == null'                     "$E"
truthy "pending row: kind is null"                  '.tags.kind == null'                 "$E"
truthy "pending row: consume_at is empty"           '(.tags.consume_at | length) == 0'   "$E"
truthy "pending row: distil_hops is 0"              '.distil_hops == 0'                  "$E"
truthy "pending row: flagged pending"               '.pending_distillation == true'      "$E"
truthy "pending row: scope fails closed to repo"    '.tags.scope == "repo"'              "$E"

# ===========================================================================
# 11. Ambiguity is reported, never promoted to a confident hit
# ===========================================================================
D="$(case_dir c_ambig)"
mk_corpus "$D" '{"branch":"feat/fixture","base":"HEAD","followups":[
  {"at":"x","source":"s","note":"dup.ts:1 — two files share this basename"}
],"gates":{"code_review":{"deferred":[]}},"history":[]}'
harvest_json "$D" >/dev/null
E="$(cat "$(ledger_of "$D")/entries.jsonl" 2>/dev/null || printf '{}')"
truthy "ambiguous basename is NOT called exact"     '.anchor.confidence != "exact"'   "$E"
truthy "ambiguous basename lists its candidates"    '(.anchor.candidates | length) >= 2' "$E"

# ===========================================================================
# 12. A path that no longer exists is refused, not invented
# ===========================================================================
D="$(case_dir c_gone)"
mk_corpus "$D" '{"branch":"feat/fixture","base":"HEAD","followups":[
  {"at":"x","source":"s","note":"src/deleted-long-ago.ts:9 — gone"}
],"gates":{"code_review":{"deferred":[]}},"history":[]}'
J="$(harvest_json "$D")"
truthy "vanished path counted as unclaimable/gone" \
  '(.funnel.unclaimable + .funnel["anchor-gone"]) == 1' "$J"
truthy "vanished path stores nothing"               '.funnel.stored == 0' "$J"

# ===========================================================================
# 13. Opt-in by existence (§7.3), dry-run, idempotence, clean undo
# ===========================================================================
D="$(case_dir c_optin)"
mk_corpus "$D" '{"branch":"feat/fixture","base":"HEAD","followups":[
  {"at":"x","source":"s","note":"src/alpha.ts:2 t"}],"gates":{"code_review":{"deferred":[]}},"history":[]}'
ABSENT="$D/never-created"
OUT="$(PRIEST_CORPUS="$D" PRIEST_LEDGER="$ABSENT" bash "$HARVEST" --from-corpus 2>&1)"
eq "opt-in: absent ledger exits 0"     "0"   "$?"
eq "opt-in: absent ledger not created" "no"  "$([ -d "$ABSENT" ] && printf yes || printf no)"
printf '%s' "$OUT" | grep -q 'mkdir -p' \
  && ok "opt-in: names the command that opts in" \
  || bad "opt-in: names the command that opts in" "no mkdir hint in output"

DRYL="$D/dryledger"; mkdir -p "$DRYL"
JDRY="$(PRIEST_CORPUS="$D" PRIEST_LEDGER="$DRYL" bash "$HARVEST" --from-corpus --dry-run --json 2>/dev/null)"
eq "dry-run writes nothing" "0" "$(ls -1 "$DRYL" | wc -l | tr -d ' ')"
truthy "dry-run still READ the corpus (not a vacuous zero)" '.funnel.in >= 1' "$JDRY"

D2="$(case_dir c_idem)"
mk_corpus "$D2" '{"branch":"feat/fixture","base":"HEAD","followups":[
  {"at":"x","source":"s","note":"src/alpha.ts:2 t"}],"gates":{"code_review":{"deferred":[]}},"history":[]}'
harvest_json "$D2" >/dev/null
N1="$(wc -l < "$(ledger_of "$D2")/entries.jsonl" | tr -d ' ')"
IDS1="$(jq -Rr 'fromjson? | .id' "$(ledger_of "$D2")/entries.jsonl" 2>/dev/null | sort | tr '\n' ' ')"
J2="$(harvest_json "$D2")"
N2="$(wc -l < "$(ledger_of "$D2")/entries.jsonl" | tr -d ' ')"
eq "idempotent: line count unchanged on re-run" "$N1" "$N2"
truthy "idempotent: the re-run counts a duplicate" '.funnel.duplicate >= 1' "$J2"

# clean undo: delete the ledger, re-harvest, reproduce it exactly
rm -rf "$(ledger_of "$D2")"
J3="$(harvest_json "$D2")"
N3="$(wc -l < "$(ledger_of "$D2")/entries.jsonl" | tr -d ' ')"
eq "clean undo: rebuild reproduces the line count" "$N1" "$N3"
# Counts are not content. A rebuild that produced the same NUMBER of rows with
# different ids would have passed the line-count check while having re-keyed
# every anchor — which is exactly what an unpinned blame commit does.
eq "clean undo: rebuild reproduces the same ids" "$IDS1" \
   "$(jq -Rr 'fromjson? | .id' "$(ledger_of "$D2")/entries.jsonl" 2>/dev/null | sort | tr '\n' ' ')"
truthy "clean undo: rebuild reports no duplicates" '.funnel.duplicate == 0' "$J3"

# a truncated trailing line is refused, not appended past
D3="$(case_dir c_trunc)"
mk_corpus "$D3" '{"branch":"feat/fixture","base":"HEAD","followups":[
  {"at":"x","source":"s","note":"src/alpha.ts:2 t"}],"gates":{"code_review":{"deferred":[]}},"history":[]}'
harvest_json "$D3" >/dev/null
printf '{"schema":1,"id":"f_trunc' >> "$(ledger_of "$D3")/entries.jsonl"
PRIEST_CORPUS="$D3" PRIEST_LEDGER="$(ledger_of "$D3")" bash "$HARVEST" --from-corpus >/dev/null 2>&1
eq "truncated trailing line is refused (nonzero exit)" "1" "$?"

# MID-FILE corruption, which is the worse case and was not covered. check_tail
# validated only the last line, so a corrupt line in the middle passed the check
# and then silently truncated the dedup set at that point.
D4="$(case_dir c_midcorrupt)"
mk_corpus "$D4" '{"branch":"feat/fixture","base":"HEAD","followups":[
  {"at":"x","source":"s","note":"src/alpha.ts:2 one"},
  {"at":"x","source":"s","note":"src/beta.ts:2 two"}
],"gates":{"code_review":{"deferred":[]}},"history":[]}'
harvest_json "$D4" >/dev/null
EF4="$(ledger_of "$D4")/entries.jsonl"
# a corrupt line in the MIDDLE, with a valid line after it
{ head -1 "$EF4"; printf '{"schema":1,"id":"f_bro\n'; tail -1 "$EF4"; } > "$EF4.new"
mv "$EF4.new" "$EF4"
eq "mid-file corruption: the last line is still valid (near-miss)" "0" \
   "$(tail -n 1 "$EF4" | jq -e . >/dev/null 2>&1; printf '%s' $?)"
PRIEST_CORPUS="$D4" PRIEST_LEDGER="$(ledger_of "$D4")" bash "$HARVEST" --from-corpus >/dev/null 2>&1
eq "mid-file corruption is refused too, not just a bad tail" "1" "$?"

# ===========================================================================
# 14. The round-1 code-review findings. Every one of these had a live reproducer
# and NONE of them failed the suite as it stood, which is the only reason this
# section exists. Two were blockers.
# ===========================================================================

# --- the raw-ledger invariant (was stated in a comment, guarded by nothing) ---
# `wc -l raw.jsonl` must equal the funnel's `in`. The code has claimed this since
# it was written; a mutation reinstating an early return before the raw write
# passed 57/57. It also catches the double-append blocker below.
D="$(case_dir c_rawinv)"
mk_corpus "$D" '{"branch":"feat/fixture","base":"HEAD","followups":[
  {"at":"x","source":"s","note":"src/alpha.ts:2 one"},
  {"at":"x","source":"s","note":""},
  {"at":"x","source":"s","note":"nothing resolvable in this note at all"}
],"gates":{"code_review":{"deferred":[]}},"history":[]}'
J="$(harvest_json "$D")"
RAWF="$(ledger_of "$D")/raw.jsonl"
truthy "raw invariant: in is 3 (one stored, one no-text, one unclaimable)" '.funnel.in == 3' "$J"
eq "raw invariant: one raw record per DISTINCT finding read" \
   "$(printf '%s' "$J" | jq -r '.funnel.in')" \
   "$(wc -l < "$RAWF" | tr -d ' ')"
truthy "raw invariant: the run reports its own raw ledger closing" '.raw_closes == true' "$J"

# BLOCKER: re-running appended a SECOND copy of every raw record. Entries were
# deduped; raw was not, and the two files are appended independently. The header
# invites the re-run ("a partial run can be re-run"), so this was reachable by
# following the documentation.
J2="$(harvest_json "$D")"
eq "re-run does NOT double raw.jsonl" \
   "$(printf '%s' "$J" | jq -r '.funnel.in')" \
   "$(wc -l < "$RAWF" | tr -d ' ')"
truthy "re-run counts the raw records it kept instead of rewriting" \
  '.funnel.raw_already_present == 3 and .funnel.raw_written == 0' "$J2"
truthy "re-run still reports the raw ledger closing" '.raw_closes == true' "$J2"

# --- the same run frozen TWICE contributes its findings once ------------------
# A real property of the real corpus, not a hypothetical: monorepo/fix/cdc-per-
# channel-resubscribe-liveness is frozen twice, so 492 emitted rows carry 488
# distinct findings. Dedup is by content, so the second snapshot adds nothing —
# and this is also why the raw invariant is `written + already_present == in`
# rather than a line count.
D="$(case_dir c_twicefrozen)"
mk_corpus "$D" '{"branch":"feat/fixture","base":"HEAD","followups":[
  {"at":"x","source":"s","note":"src/alpha.ts:2 the very same finding"}
],"gates":{"code_review":{"deferred":[]}},"history":[]}'
# a SECOND state file for the same repo+branch, carrying the same finding
cp "$D/state/001.STATE.json" "$D/state/002.STATE.json"
printf '002\t%s\t%s\tdone\t0\tx\tx\n' "$REPO" "$BRANCH" >> "$D/meta/index-20260101T000000Z.tsv"
J="$(harvest_json "$D")"
truthy "twice-frozen: both snapshots are READ" '.funnel.in == 2' "$J"
truthy "twice-frozen: the finding is stored once" '.funnel.stored == 1' "$J"
truthy "twice-frozen: one raw record written, one recognised" \
  '.funnel.raw_written == 1 and .funnel.raw_already_present == 1' "$J"
truthy "twice-frozen: the raw ledger still closes" '.raw_closes == true' "$J"
eq "twice-frozen: raw.jsonl holds ONE line, not two" "1" \
   "$(wc -l < "$(ledger_of "$D")/raw.jsonl" | tr -d ' ')"

# --- BLOCKER: a multi-path note must anchor to its FIRST-MENTIONED path -------
# `sort -u` anchored to the alphabetically-first path instead. src/beta.ts is
# cited first and src/alpha.ts second, so alphabetical order and mention order
# disagree — which is the only way this fixture can fail informatively.
D="$(case_dir c_multipath)"
mk_corpus "$D" '{"branch":"feat/fixture","base":"HEAD","followups":[
  {"at":"x","source":"s","note":"bug in src/beta.ts:2 — the equivalent pattern in src/alpha.ts is fine"}
],"gates":{"code_review":{"deferred":[]}},"history":[]}'
J="$(harvest_json "$D")"
ENTF="$(ledger_of "$D")/entries.jsonl"
truthy "multi-path: stored" '.funnel.stored == 1' "$J"
truthy_all "multi-path: anchors to the FIRST-mentioned file, not the alphabetical one" \
  '.[0].anchor.path == "src/beta.ts"' "$ENTF"
truthy_all "multi-path: and carries that file's own line" \
  '.[0].anchor.line_hint == 2' "$ENTF"

# --- a line cite must belong to the path it is attached to --------------------
# `grep -oE ':[0-9]+' | head -1` over the whole note took the first colon-number
# anywhere, so a clock time became the line number — and content_key is DERIVED
# from the line, so this silently re-keyed the anchor.
D="$(case_dir c_linecontam)"
mk_corpus "$D" '{"branch":"feat/fixture","base":"HEAD","followups":[
  {"at":"x","source":"s","note":"the window resets at 11:20 — see src/alpha.ts:2"}
],"gates":{"code_review":{"deferred":[]}},"history":[]}'
J="$(harvest_json "$D")"
truthy "contaminated line: still stored, not refused" '.funnel.stored == 1' "$J"
truthy_all "contaminated line: hint is the file's 2, not the clock's 20" \
  '.[0].anchor.line_hint == 2' "$(ledger_of "$D")/entries.jsonl"

# --- the extension must END the token ----------------------------------------
# An unanchored alternation matched `data.json` inside `data.jsonl` and resolved,
# with "exact" confidence, to a DIFFERENT tracked file.
D="$(case_dir c_extboundary)"
mk_corpus "$D" '{"branch":"feat/fixture","base":"HEAD","followups":[
  {"at":"x","source":"s","note":"data.jsonl:1 has no rotation policy"}
],"gates":{"code_review":{"deferred":[]}},"history":[]}'
J="$(harvest_json "$D")"
truthy "extension boundary: stored" '.funnel.stored == 1' "$J"
truthy_all "extension boundary: .jsonl resolves to data.jsonl, NOT data.json" \
  '.[0].anchor.path == "data.jsonl"' "$(ledger_of "$D")/entries.jsonl"

# --- a prose `location` must fall THROUGH to the note ------------------------
# The branch was exclusive, not a cascade, so a location naming no file suppressed
# a note that named an exactly-resolvable one and the finding was refused.
D="$(case_dir c_loccascade)"
mk_corpus "$D" '{"branch":"feat/fixture","base":"HEAD","followups":[],
"gates":{"code_review":{"deferred":[
  {"at":"x","label":"required","location":"the hostname section of the payload config",
   "note":"src/alpha.ts:2 is the actual site"}
]}},"history":[]}'
J="$(harvest_json "$D")"
truthy "prose location: falls through to the note instead of refusing" '.funnel.stored == 1' "$J"
truthy "prose location: NOT counted unclaimable" '.funnel.unclaimable == 0' "$J"
truthy_all "prose location: anchored via the note's path" \
  '.[0].anchor.path == "src/alpha.ts"' "$(ledger_of "$D")/entries.jsonl"

# --- a line hint past EOF must fall back, not destroy the anchor -------------
# `blame -L` is fatal when the START is past EOF (it only clamps the end), so a
# stale hint against a file that shrank refused a finding the headless branch
# would have anchored fine. src/alpha.ts is 3 lines; the note cites 900.
D="$(case_dir c_pasteof)"
mk_corpus "$D" '{"branch":"feat/fixture","base":"HEAD","followups":[
  {"at":"x","source":"s","note":"src/alpha.ts:900 stale hint from an older tree"}
],"gates":{"code_review":{"deferred":[]}},"history":[]}'
J="$(harvest_json "$D")"
truthy "past-EOF hint: anchored anyway, not anchor-gone" '.funnel.stored == 1' "$J"
truthy "past-EOF hint: anchor-gone stays 0" '.funnel["anchor-gone"] == 0' "$J"
# line_hint is nulled when the window could not be used, so it can never disagree
# with the content_key about what was actually hashed.
truthy_all "past-EOF hint: line_hint is null, matching the headless content_key" \
  '.[0].anchor.line_hint == null' "$(ledger_of "$D")/entries.jsonl"

# --- two identical findings in ONE pass store once ---------------------------
# The seen-set was loaded before the walk and never appended to during it, so both
# copies missed it and both stored — under the SAME id.
D="$(case_dir c_dupinpass)"
mk_corpus "$D" '{"branch":"feat/fixture","base":"HEAD","followups":[
  {"at":"x","source":"s","note":"src/alpha.ts:2 identical finding"},
  {"at":"x","source":"s","note":"src/alpha.ts:2 identical finding"}
],"gates":{"code_review":{"deferred":[]}},"history":[]}'
J="$(harvest_json "$D")"
truthy "same finding twice in one pass: both READ" '.funnel.in == 2' "$J"
truthy "same finding twice in one pass: stored once" '.funnel.stored == 1' "$J"
truthy "same finding twice in one pass: the second is counted duplicate" '.funnel.duplicate == 1' "$J"
# Total lines vs DISTINCT ids. The previous form counted distinct ids only, so
# two rows sharing one id — precisely the regression it names — read as 1 and it
# could never fail.
EF="$(ledger_of "$D")/entries.jsonl"
eq "same finding twice in one pass: lines on disk == distinct ids" \
   "$(wc -l < "$EF" | tr -d ' ')" \
   "$(jq -Rr 'fromjson? | .id' "$EF" | sort -u | grep -c . || true)"

# --- a jq type error must not silently drop the REST of the array ------------
# jq streams: on a type error mid-array it emits what it already produced and
# aborts. Behind process substitution the failure was invisible, so later findings
# vanished with no counter and the funnel still closed. `rounds` is already a
# number in one real run, so this shape drift is observed, not hypothetical.
D="$(case_dir c_jqtype)"
mk_corpus "$D" '{"branch":"feat/fixture","base":"HEAD","followups":[],
"gates":{"code_review":{"deferred":[]}},"history":[
  {"at":"x","phase":"review","result":"fail","summary":"src/alpha.ts:2 first"},
  {"at":"x","phase":2,"result":"fail","summary":"src/beta.ts:2 second, after a NUMERIC phase"},
  {"at":"x","phase":"review","result":"fail","summary":"src/gamma.ts:2 third"}
]}'
J="$(harvest_json "$D")"
truthy "numeric phase: all three findings still read" '.funnel.in == 3' "$J"
truthy "numeric phase: no source array failed to read" '.funnel.unreadable_source_arrays == 0' "$J"
truthy "numeric phase: funnel closes over the full 3" '.closes == true' "$J"
# a non-string element inside files[] is the other totalising case
D="$(case_dir c_jqfiles)"
mk_corpus "$D" '{"branch":"feat/fixture","base":"HEAD","followups":[],
"gates":{"code_review":{"deferred":[]}},"history":[
  {"at":"x","phase":"review","result":"fail","summary":"first","files":["src/alpha.ts",{"nested":1}]},
  {"at":"x","phase":"review","result":"fail","summary":"src/beta.ts:2 second"}
]}'
J="$(harvest_json "$D")"
# A NUMBER in files[] is not the hazard: jq's `join` stringifies numbers happily
# (`["a.ts",7]|join(" ")` -> "a.ts 7", measured). An OBJECT is what aborts the
# filter mid-array, so that is what this fixture carries.
truthy "object inside files[]: both findings still read" '.funnel.in == 2' "$J"
truthy "object inside files[]: no read failure" '.funnel.unreadable_source_arrays == 0' "$J"
truthy "object inside files[]: funnel closes over the full 2" '.closes == true' "$J"

# --- the raw record must carry the WHOLE source element ----------------------
# §4.1 makes the raw record the distiller's only input, and §3.4 needs `location`
# to normalise a phase. Storing only the extracted note dropped `at`, `label`,
# `location`, `grade` and `resolved` from the ledger entirely.
D="$(case_dir c_srcelem)"
mk_corpus "$D" '{"branch":"feat/fixture","base":"HEAD","followups":[],
"gates":{"code_review":{"deferred":[
  {"at":"2026-02-02T00:00:00Z","label":"required","location":"src/alpha.ts:2",
   "grade":"required","note":"the note text"}
]}},"history":[]}'
harvest_json "$D" >/dev/null
RAWF="$(ledger_of "$D")/raw.jsonl"
truthy_all "raw record keeps the source element's location" \
  '.[0].source_element.location == "src/alpha.ts:2"' "$RAWF"
truthy_all "raw record keeps the source element's grade" \
  '.[0].source_element.grade == "required"' "$RAWF"
truthy_all "raw record still carries verbatim alongside it" \
  '.[0].verbatim == "the note text"' "$RAWF"

# --- the blame commit is PINNED to the frozen tip, not the branch's head -----
# This is the one fixture that needs its own repo, because proving the pin means
# moving the branch under it. Without the pin, `content_key` and therefore `id`
# are a function of whatever anyone has committed since the corpus was frozen —
# six of the twelve real origin repos carry live work.
PINREPO="$WORK/pinorigin"
mkdir -p "$PINREPO/src"
# Explicit, distinct commit dates. `--before` is INCLUSIVE and the frozen index
# records whole seconds, so two commits in the same second are indistinguishable
# to the pin — a real limit worth stating, and one that made the first version of
# this fixture measure clock granularity instead of the pin.
( cd "$PINREPO" || exit 1
  git init -q .
  git config user.email t@example.invalid
  git config user.name t
  printf 'export function a() {\n  return "ORIGINAL";\n}\n' > src/alpha.ts
  GIT_AUTHOR_DATE="@1700000000 +0000" GIT_COMMITTER_DATE="@1700000000 +0000" \
    git commit -qam one 2>/dev/null || {
      git add -A
      GIT_AUTHOR_DATE="@1700000000 +0000" GIT_COMMITTER_DATE="@1700000000 +0000" \
        git commit -qm one
    } ) >/dev/null 2>&1
PINTS=1700000000

mk_pin_corpus() {  # <dir> — index row carrying the REAL frozen timestamp
  local d="$1"
  mkdir -p "$d/state" "$d/meta"
  printf '%s' '{"branch":"master","base":"HEAD","followups":[
    {"at":"x","source":"s","note":"src/alpha.ts:2 needs a bounds check"}
  ],"gates":{"code_review":{"deferred":[]}},"history":[]}' > "$d/state/001.STATE.json"
  {
    printf 'seq\trepo_root\tbranch\tphase\tbranch_tip_ts\tsrc_path\tsha256\n'
    printf '001\t%s\t%s\tdone\t%s\tx\tx\n' "$PINREPO" \
      "$(git -C "$PINREPO" rev-parse --abbrev-ref HEAD)" "$PINTS"
    # $PINTS is a raw epoch integer, matching the real index. Verified that
    # `git rev-list --before=<raw epoch>` parses it as a date rather than
    # ignoring it: all 60 real rows resolve to a commit.
  } > "$d/meta/index-20260101T000000Z.tsv"
}

DP1="$(case_dir c_pin_before)"; mk_pin_corpus "$DP1"
harvest_json "$DP1" >/dev/null
CK1="$(jq -Rr 'fromjson? | .anchor.content_key' "$(ledger_of "$DP1")/entries.jsonl" | head -1)"
ID1="$(jq -Rr 'fromjson? | .id' "$(ledger_of "$DP1")/entries.jsonl" | head -1)"

# Move the branch: rewrite the very line the finding cites, and commit.
( cd "$PINREPO" || exit 1
  printf 'export function a() {\n  return "CHANGED ENTIRELY";\n}\n' > src/alpha.ts
  git add -A
  GIT_AUTHOR_DATE="@1700003600 +0000" GIT_COMMITTER_DATE="@1700003600 +0000" \
    git commit -qm two ) >/dev/null 2>&1

DP2="$(case_dir c_pin_after)"; mk_pin_corpus "$DP2"
harvest_json "$DP2" >/dev/null
CK2="$(jq -Rr 'fromjson? | .anchor.content_key' "$(ledger_of "$DP2")/entries.jsonl" | head -1)"
ID2="$(jq -Rr 'fromjson? | .id' "$(ledger_of "$DP2")/entries.jsonl" | head -1)"
BS2="$(jq -Rr 'fromjson? | .anchor.blame_sha' "$(ledger_of "$DP2")/entries.jsonl" | head -1)"

eq "pinned tip: content_key survives a commit on the branch" "$CK1" "$CK2"
eq "pinned tip: and so does the id"                          "$ID1" "$ID2"
eq "pinned tip: blame_sha is the FROZEN commit, not the new head" \
   "$(git -C "$PINREPO" rev-parse HEAD~1)" "$BS2"
# The near-miss that makes the three above non-vacuous: the new head really does
# hash differently, so an unpinned implementation could not have passed them.
eq "pinned tip: the new head genuinely differs (near-miss)" "no" \
   "$([ "$(git -C "$PINREPO" rev-parse HEAD)" = "$BS2" ] && printf yes || printf no)"

# ===========================================================================
# 15. Round-2 review findings. All three were incompletenesses at the EDGE of a
# round-1 fix rather than new defects, which is why they needed their own
# fixtures: the round-1 tests all passed while these paths were broken.
# ===========================================================================

# --- a pin that cannot be established must not silently become the branch HEAD --
# git's approxidate NEVER REJECTS: `--before=0` and `--before=<garbage>` both exit
# 0 and return the live head. So `rev-list` succeeding is not evidence of a pin,
# and the round-1 measurement "all 60 rows resolve to a commit" could not fail.
# One real corpus row (007, gym-tracker) has an EMPTY branch_tip_ts and took this
# path. Each case below moves the branch after the first harvest and requires the
# id to survive.
PR2="$WORK/pinorigin2"
mkdir -p "$PR2/src"
( cd "$PR2" || exit 1
  git init -q .
  git config user.email t@example.invalid
  git config user.name t
  printf 'export function a() {\n  return "ORIGINAL";\n}\n' > src/alpha.ts
  git add -A
  GIT_AUTHOR_DATE="@1700000000 +0000" GIT_COMMITTER_DATE="@1700000000 +0000" \
    git commit -qm one ) >/dev/null 2>&1
PR2BR="$(git -C "$PR2" rev-parse --abbrev-ref HEAD)"
PR2BASE="$(git -C "$PR2" rev-parse HEAD)"

mk_ts_corpus() {  # <dir> <tip_ts-field>  — base carries a REAL SHA, as real state does
  local d="$1" ts="$2"
  mkdir -p "$d/state" "$d/meta"
  printf '{"branch":"%s","base":"%s","followups":[
    {"at":"x","source":"s","note":"src/alpha.ts:2 needs a bounds check"}
  ],"gates":{"code_review":{"deferred":[]}},"history":[]}' "$PR2BR" "$PR2BASE" \
    > "$d/state/001.STATE.json"
  {
    printf 'seq\trepo_root\tbranch\tphase\tbranch_tip_ts\tsrc_path\tsha256\n'
    printf '001\t%s\t%s\tdone\t%s\tx\tx\n' "$PR2" "$PR2BR" "$ts"
  } > "$d/meta/index-20260101T000000Z.tsv"
}

# harvest each shape BEFORE the branch moves
for shape in empty zero garbage; do
  case "$shape" in
    empty)   TSF="" ;;
    zero)    TSF="0" ;;
    garbage) TSF="not-a-timestamp" ;;
  esac
  DD="$(case_dir "c_ts_${shape}_before")"; mk_ts_corpus "$DD" "$TSF"
  J="$(harvest_json "$DD")"
  truthy "unpinnable ts ($shape): stored" '.funnel.stored == 1' "$J"
  truthy "unpinnable ts ($shape): NOT pinned to the branch head" \
    '.pins["branch-head"] == 0' "$J"
  truthy "unpinnable ts ($shape): fell back to the run's own recorded SHA" \
    '.pins["state-base"] == 1' "$J"
  eval "IDB_${shape}=\"\$(jq -Rr 'fromjson? | .id' \"\$(ledger_of \"\$DD\")/entries.jsonl\" | head -1)\""
done

# now MOVE the branch, rewriting the very line the finding cites
( cd "$PR2" || exit 1
  printf 'export function a() {\n  return "CHANGED ENTIRELY";\n}\n' > src/alpha.ts
  git add -A
  GIT_AUTHOR_DATE="@1700003600 +0000" GIT_COMMITTER_DATE="@1700003600 +0000" \
    git commit -qm two ) >/dev/null 2>&1

for shape in empty zero garbage; do
  case "$shape" in
    empty)   TSF="" ;;
    zero)    TSF="0" ;;
    garbage) TSF="not-a-timestamp" ;;
  esac
  DD="$(case_dir "c_ts_${shape}_after")"; mk_ts_corpus "$DD" "$TSF"
  harvest_json "$DD" >/dev/null
  AFTER="$(jq -Rr 'fromjson? | .id' "$(ledger_of "$DD")/entries.jsonl" | head -1)"
  eval "BEFORE=\"\$IDB_${shape}\""
  eq "unpinnable ts ($shape): the id SURVIVES the branch moving" "$BEFORE" "$AFTER"
done
# The near-miss that makes those three non-vacuous: an unpinned implementation
# would key off the new head, and the new head really does differ.
eq "unpinnable ts: the branch genuinely moved (near-miss)" "no" \
   "$([ "$(git -C "$PR2" rev-parse HEAD)" = "$PR2BASE" ] && printf yes || printf no)"

# --- the pin route is RECORDED, so a fallback row is distinguishable ----------
DD="$(case_dir c_pinroute)"; mk_ts_corpus "$DD" ""
harvest_json "$DD" >/dev/null
truthy_all "the row records WHICH pin route produced it" \
  '.[0].anchor.blame_pin == "state-base"' "$(ledger_of "$DD")/entries.jsonl"

# --- path resolution must use the PINNED tree, not the repo's live index -------
# resolve_path used `ls-files`, which reads today's index, while blame was pinned.
# So deleting a cited file in an origin repo made the same corpus rebuild a
# DIFFERENT ledger — breaking the header's determinism claim and AC 25's mechanism.
PR3="$WORK/pinorigin3"
mkdir -p "$PR3/src"
( cd "$PR3" || exit 1
  git init -q .
  git config user.email t@example.invalid
  git config user.name t
  printf 'export function z() {\n  return 9;\n}\n' > src/zeta.ts
  git add -A
  GIT_AUTHOR_DATE="@1700000000 +0000" GIT_COMMITTER_DATE="@1700000000 +0000" \
    git commit -qm one ) >/dev/null 2>&1
PR3BR="$(git -C "$PR3" rev-parse --abbrev-ref HEAD)"

mk_pr3_corpus() {
  local d="$1"
  mkdir -p "$d/state" "$d/meta"
  printf '{"branch":"%s","base":"%s","followups":[
    {"at":"x","source":"s","note":"src/zeta.ts:2 returns a bare 9"}
  ],"gates":{"code_review":{"deferred":[]}},"history":[]}' \
    "$PR3BR" "$(git -C "$PR3" rev-parse HEAD)" > "$d/state/001.STATE.json"
  {
    printf 'seq\trepo_root\tbranch\tphase\tbranch_tip_ts\tsrc_path\tsha256\n'
    printf '001\t%s\t%s\tdone\t1700000000\tx\tx\n' "$PR3" "$PR3BR"
  } > "$d/meta/index-20260101T000000Z.tsv"
}
DD="$(case_dir c_livetree_before)"; mk_pr3_corpus "$DD"
J="$(harvest_json "$DD")"
truthy "pinned tree: stored while the file exists" '.funnel.stored == 1' "$J"
IDLT="$(jq -Rr 'fromjson? | .id' "$(ledger_of "$DD")/entries.jsonl" | head -1)"

# DELETE the cited file in the origin and commit. The pinned tree still has it.
( cd "$PR3" || exit 1
  git rm -q src/zeta.ts
  GIT_AUTHOR_DATE="@1700007200 +0000" GIT_COMMITTER_DATE="@1700007200 +0000" \
    git commit -qm delete ) >/dev/null 2>&1

DD2="$(case_dir c_livetree_after)"; mk_pr3_corpus "$DD2"
J2="$(harvest_json "$DD2")"
truthy "pinned tree: STILL stored after the origin deleted the file" '.funnel.stored == 1' "$J2"
truthy "pinned tree: not misreported as anchor-gone" '.funnel["anchor-gone"] == 0' "$J2"
eq "pinned tree: and the id is unchanged" "$IDLT" \
   "$(jq -Rr 'fromjson? | .id' "$(ledger_of "$DD2")/entries.jsonl" | head -1)"
# near-miss: the file really is gone from the live tree, so an ls-files-based
# implementation could not have passed the three above.
eq "pinned tree: the file is genuinely gone from HEAD (near-miss)" "0" \
   "$(git -C "$PR3" ls-files -- src/zeta.ts | grep -c . || true)"

# --- a zero-padded line cite must not abort the anchor ------------------------
# `$(( 08 > 3 ? ... ))` is a bash octal error, and it killed the content_key
# subshell before the past-EOF fallback could run — so `:08` was refused as
# anchor-gone while `:8` stored fine.
D="$(case_dir c_octal)"
mk_corpus "$D" '{"branch":"feat/fixture","base":"HEAD","followups":[
  {"at":"x","source":"s","note":"src/alpha.ts:08 zero-padded line cite"}
],"gates":{"code_review":{"deferred":[]}},"history":[]}'
J="$(harvest_json "$D")"
truthy "zero-padded line: stored, not aborted into anchor-gone" '.funnel.stored == 1' "$J"
truthy "zero-padded line: anchor-gone stays 0" '.funnel["anchor-gone"] == 0' "$J"
# Against a 3-line file, line 8 is past EOF and the R8 fallback correctly nulls
# the hint — which is why the normalisation needs a file long enough to keep it.
truthy_all "zero-padded line: past EOF, so the hint is dropped (R8 still holds)" \
  '.[0].anchor.line_hint == null' "$(ledger_of "$D")/entries.jsonl"

D="$(case_dir c_octal_inrange)"
mk_corpus "$D" '{"branch":"feat/fixture","base":"HEAD","followups":[
  {"at":"x","source":"s","note":"src/long.ts:08 zero-padded, and inside the file"}
],"gates":{"code_review":{"deferred":[]}},"history":[]}'
J="$(harvest_json "$D")"
truthy "zero-padded in-range: stored" '.funnel.stored == 1' "$J"
truthy_all "zero-padded in-range: normalised to 8, not left as 08" \
  '.[0].anchor.line_hint == 8' "$(ledger_of "$D")/entries.jsonl"
# The near-miss proving the octal path is what is under test: 9 is the other digit
# bash rejects as octal, and 7 is one it accepts, so both must behave identically.
D="$(case_dir c_octal_nine)"
mk_corpus "$D" '{"branch":"feat/fixture","base":"HEAD","followups":[
  {"at":"x","source":"s","note":"src/long.ts:09 the other invalid octal digit"},
  {"at":"x","source":"s","note":"src/long.ts:07 a digit bash accepts as octal"}
],"gates":{"code_review":{"deferred":[]}},"history":[]}'
J="$(harvest_json "$D")"
truthy "zero-padded 09 and 07 both store" '.funnel.stored == 2' "$J"
truthy_all "zero-padded 09 normalised to 9" \
  'map(select(.anchor.line_hint == 9)) | length == 1' "$(ledger_of "$D")/entries.jsonl"
truthy_all "zero-padded 07 normalised to 7" \
  'map(select(.anchor.line_hint == 7)) | length == 1' "$(ledger_of "$D")/entries.jsonl"

# --- an absolute or URL token must not anchor by basename ---------------------
# A note citing only a URL anchored to an unrelated repo file by basename — the
# same wrong-anchor class as the alphabetical-path blocker.
D="$(case_dir c_urltoken)"
mk_corpus "$D" '{"branch":"feat/fixture","base":"HEAD","followups":[
  {"at":"x","source":"s","note":"see https://docs.example.com/alpha.ts for background"}
],"gates":{"code_review":{"deferred":[]}},"history":[]}'
J="$(harvest_json "$D")"
truthy "URL token: stores nothing" '.funnel.stored == 0' "$J"
truthy "URL token: refused as unclaimable, not anchored to a lookalike" \
  '.funnel.unclaimable == 1' "$J"
D="$(case_dir c_abstoken)"
mk_corpus "$D" '{"branch":"feat/fixture","base":"HEAD","followups":[
  {"at":"x","source":"s","note":"check /etc/hosts.sh on the box"}
],"gates":{"code_review":{"deferred":[]}},"history":[]}'
J="$(harvest_json "$D")"
truthy "absolute path token: stores nothing" '.funnel.stored == 0' "$J"

# ===========================================================================
# 16. Round-3 follow-ups. Neither broke an acceptance criterion and neither was
# reachable from the frozen corpus, so neither reopened the loop — but the first
# made a guarantee published in LEDGER-SPEC 6.2 (drifting anchors, target 0)
# silently false, which is a false quiet rather than untidiness.
# ===========================================================================

# --- a symbolic `.base` must not be recorded as the STABLE state-base route ----
# `rev-parse "HEAD^{commit}"` succeeds and returns a commit that MOVES. Labelling
# that `state-base` claims stability the value does not have, and suppresses the
# branch-head drift warning while pins reports `branch-head: 0`.
PR4="$WORK/pinorigin4"
mkdir -p "$PR4/src"
( cd "$PR4" || exit 1
  git init -q .
  git config user.email t@example.invalid
  git config user.name t
  printf 'export function q() {\n  return "FIRST";\n}\n' > src/q.ts
  git add -A
  GIT_AUTHOR_DATE="@1700000000 +0000" GIT_COMMITTER_DATE="@1700000000 +0000" \
    git commit -qm one ) >/dev/null 2>&1
PR4BR="$(git -C "$PR4" rev-parse --abbrev-ref HEAD)"

mk_base_corpus() {  # <dir> <base-value>  — empty tip_ts forces the base route
  local d="$1" bv="$2"
  mkdir -p "$d/state" "$d/meta"
  printf '{"branch":"%s","base":"%s","followups":[
    {"at":"x","source":"s","note":"src/q.ts:2 returns a bare string"}
  ],"gates":{"code_review":{"deferred":[]}},"history":[]}' "$PR4BR" "$bv" \
    > "$d/state/001.STATE.json"
  {
    printf 'seq\trepo_root\tbranch\tphase\tbranch_tip_ts\tsrc_path\tsha256\n'
    printf '001\t%s\t%s\tdone\t\tx\tx\n' "$PR4" "$PR4BR"
  } > "$d/meta/index-20260101T000000Z.tsv"
}

# a SYMBOLIC base must be refused as a pin source and fall through to branch-head,
# which is at least reported honestly as drifting
D="$(case_dir c_base_symbolic)"; mk_base_corpus "$D" "HEAD"
J="$(harvest_json "$D")"
truthy "symbolic .base: stored" '.funnel.stored == 1' "$J"
truthy "symbolic .base: NOT claimed as the stable state-base route" \
  '.pins["state-base"] == 0' "$J"
truthy "symbolic .base: reported honestly as a drifting branch-head pin" \
  '.pins["branch-head"] == 1' "$J"
truthy_all "symbolic .base: the row says branch-head, so the drift is visible" \
  '.[0].anchor.blame_pin == "branch-head"' "$(ledger_of "$D")/entries.jsonl"

# a REAL 40-hex base is still accepted, and is still stable across a commit
PR4SHA="$(git -C "$PR4" rev-parse HEAD)"
D="$(case_dir c_base_real_before)"; mk_base_corpus "$D" "$PR4SHA"
J="$(harvest_json "$D")"
truthy "40-hex .base: taken as the stable state-base route" '.pins["state-base"] == 1' "$J"
IDB4="$(jq -Rr 'fromjson? | .id' "$(ledger_of "$D")/entries.jsonl" | head -1)"
( cd "$PR4" || exit 1
  printf 'export function q() {\n  return "SECOND";\n}\n' > src/q.ts
  git add -A
  GIT_AUTHOR_DATE="@1700003600 +0000" GIT_COMMITTER_DATE="@1700003600 +0000" \
    git commit -qm two ) >/dev/null 2>&1
D="$(case_dir c_base_real_after)"; mk_base_corpus "$D" "$PR4SHA"
harvest_json "$D" >/dev/null
eq "40-hex .base: the id survives the branch moving" "$IDB4" \
   "$(jq -Rr 'fromjson? | .id' "$(ledger_of "$D")/entries.jsonl" | head -1)"
# near-miss: a short SHA is not a full object name and must be refused too
D="$(case_dir c_base_short)"; mk_base_corpus "$D" "$(printf '%s' "$PR4SHA" | cut -c1-7)"
J="$(harvest_json "$D")"
truthy "short .base: refused as a pin source (near-miss)" '.pins["state-base"] == 0' "$J"

# A 40-character NON-HEX ref is what makes the charset half of the guard
# load-bearing: `HEAD` and a short SHA are both caught by the length check alone,
# so without this fixture the charset clause could be deleted with the suite still
# green. A 40-char branch name resolves through rev-parse exactly like a SHA.
LONGREF="$(printf 'z%.0s' $(seq 40))"
git -C "$PR4" branch "$LONGREF" >/dev/null 2>&1
D="$(case_dir c_base_longref)"; mk_base_corpus "$D" "$LONGREF"
J="$(harvest_json "$D")"
eq "the decoy ref really is 40 chars (near-miss)" "40" "${#LONGREF}"
# The ref must actually EXIST, or this fixture goes silently vacuous: a name git
# refused to create fails `rev-parse` exactly as a REJECTED base does, so both
# assertions below would still pass while the charset half of the guard lost its
# only discriminator.
eq "the decoy ref was actually created (else this case is vacuous)" "0" \
   "$(git -C "$PR4" rev-parse --verify -q "refs/heads/$LONGREF" >/dev/null 2>&1; printf '%s' $?)"
truthy "40-char non-hex .base: refused as a pin source" '.pins["state-base"] == 0' "$J"
truthy "40-char non-hex .base: falls through to the honest branch-head route" \
  '.pins["branch-head"] == 1' "$J"

# --- a `:0` cite must not store a line_hint that cannot be true ---------------
D="$(case_dir c_linezero)"
mk_corpus "$D" '{"branch":"feat/fixture","base":"HEAD","followups":[
  {"at":"x","source":"s","note":"src/long.ts:0 is not a line number"}
],"gates":{"code_review":{"deferred":[]}},"history":[]}'
J="$(harvest_json "$D")"
truthy "line :0 — still stored" '.funnel.stored == 1' "$J"
truthy_all "line :0 — hint dropped rather than stored as 0" \
  '.[0].anchor.line_hint == null' "$(ledger_of "$D")/entries.jsonl"
# near-miss: :1 IS a line and must be kept, so the guard is not just deleting hints
D="$(case_dir c_lineone)"
mk_corpus "$D" '{"branch":"feat/fixture","base":"HEAD","followups":[
  {"at":"x","source":"s","note":"src/long.ts:1 is a real line"}
],"gates":{"code_review":{"deferred":[]}},"history":[]}'
harvest_json "$D" >/dev/null
truthy_all "line :1 — kept, so the guard drops only impossible hints (near-miss)" \
  '.[0].anchor.line_hint == 1' "$(ledger_of "$D")/entries.jsonl"

# ===========================================================================
# 17. Gate B's adversarial finding: an IN-BAND SENTINEL in a free-text field.
# Six code-review rounds attacked the SHAPE of the input and none attacked its
# CONTENT, which is why a magic string living in the same field as reviewer prose
# survived all of them — it is indistinguishable from that prose by construction.
# ===========================================================================

# --- the sentinel as ordinary reviewer prose must NOT drop the finding --------
D="$(case_dir c_sentinel_loc)"
mk_corpus "$D" '{"branch":"feat/fixture","base":"HEAD","followups":[],
"gates":{"code_review":{"deferred":[
  {"at":"x","label":"deferred","location":"__RESOLVED__",
   "note":"src/alpha.ts:2 real unresolved bug, still needs a fix"}
]}},"history":[]}'
J="$(harvest_json "$D")"
truthy "sentinel as location text: NOT dropped as already-resolved" \
  '.funnel["already-resolved"] == 0' "$J"
truthy "sentinel as location text: stored like any other finding" \
  '.funnel.stored == 1' "$J"

# --- and the same string reaching loc via history[].files ---------------------
D="$(case_dir c_sentinel_files)"
mk_corpus "$D" '{"branch":"feat/fixture","base":"HEAD","followups":[],
"gates":{"code_review":{"deferred":[]}},"history":[
  {"at":"x","phase":"review","result":"fail","summary":"src/alpha.ts:2 a real failure",
   "files":["__RESOLVED__"]}
]}'
J="$(harvest_json "$D")"
truthy "sentinel via history files[]: NOT dropped as already-resolved" \
  '.funnel["already-resolved"] == 0' "$J"
truthy "sentinel via history files[]: stored" '.funnel.stored == 1' "$J"

# --- the REAL resolved shape still skips (the near-miss that keeps AC 8 real) --
D="$(case_dir c_resolved_true)"
mk_corpus "$D" '{"branch":"feat/fixture","base":"HEAD","followups":[],
"gates":{"code_review":{"deferred":[
  {"at":"x","finding":"src/alpha.ts:2 fixed already","grade":"deferred",
   "resolved":"fixed in round 2","resolved_at":"x"}
]}},"history":[]}'
J="$(harvest_json "$D")"
truthy "a genuinely resolved finding is still skipped" \
  '.funnel["already-resolved"] == 1' "$J"
truthy "a genuinely resolved finding stores nothing" '.funnel.stored == 0' "$J"

# --- jq's truth table is not the expected one --------------------------------
# In jq ONLY false and null are falsy, so `resolved: ""` and `resolved: 0` are
# both TRUTHY (measured). An empty string is not a resolution, and a round-1
# follow-up claimed the opposite about it and was wrong.
D="$(case_dir c_resolved_empty)"
mk_corpus "$D" '{"branch":"feat/fixture","base":"HEAD","followups":[],
"gates":{"code_review":{"deferred":[
  {"at":"x","finding":"src/alpha.ts:2 empty resolved is not a resolution",
   "grade":"deferred","resolved":""}
]}},"history":[]}'
J="$(harvest_json "$D")"
truthy "resolved as an EMPTY string is not a resolution" \
  '.funnel["already-resolved"] == 0' "$J"
truthy "resolved as an EMPTY string: the finding is kept" '.funnel.stored == 1' "$J"

D="$(case_dir c_resolved_false)"
mk_corpus "$D" '{"branch":"feat/fixture","base":"HEAD","followups":[],
"gates":{"code_review":{"deferred":[
  {"at":"x","finding":"src/alpha.ts:2 explicitly not resolved","grade":"deferred",
   "resolved":false}
]}},"history":[]}'
J="$(harvest_json "$D")"
truthy "resolved:false is not a resolution" '.funnel["already-resolved"] == 0' "$J"

D="$(case_dir c_resolved_bool)"
mk_corpus "$D" '{"branch":"feat/fixture","base":"HEAD","followups":[],
"gates":{"code_review":{"deferred":[
  {"at":"x","finding":"src/alpha.ts:2 boolean true","grade":"deferred","resolved":true}
]}},"history":[]}'
J="$(harvest_json "$D")"
truthy "resolved:true IS a resolution" '.funnel["already-resolved"] == 1' "$J"

# ===========================================================================
# --from-findings — the ONGOING source (Step 5)
#
# Everything above reads a FROZEN corpus. This reads a log a Stop hook is still
# appending to, and the difference is not cosmetic: the last line can be torn
# mid-write, a recorded base commit can stop resolving, and the whole file is
# opt-in per clone. Each of those is asserted here in BOTH directions, because
# every one of them fails as a silently smaller denominator rather than as a
# crash — the failure mode this suite's header exists for.
# ===========================================================================
FREPO="$WORK/live"
mkdir -p "$FREPO/src"
( cd "$FREPO" && git init -q . \
  && git config user.email t@example.invalid && git config user.name t \
  && printf 'export function live() {\n  return 1;\n}\n' > src/live.ts \
  && printf '# doc\n' > NOTES.md \
  && git add -A && git commit -qm init ) >/dev/null 2>&1
FBASE="$(git -C "$FREPO" rev-parse HEAD)"

FLOG="$FREPO/.priest/priest-crusher/findings.jsonl"
mkdir -p "$FREPO/.priest/priest-crusher"

frow() {  # <text> <loc> <kind> <base> [resolved]
  jq -nc --arg t "$1" --arg l "$2" --arg k "$3" --arg b "$4" \
         --argjson r "${5:-false}" \
    '{schema:1,at:"",recorded_at:"",run_branch:"feat/live",base:$b,
      source_array:"followups",source_label:"review",
      text:$t,kind:$k,loc:$l,resolved:$r,source_element:{note:$t}}'
}

fharvest() {  # [extra args] -> the --json funnel
  local l="$WORK/live-ledger"; mkdir -p "$l"
  PRIEST_LEDGER="$l" bash "$HARVEST" --from-findings --repo "$FREPO" --json "$@" 2>/dev/null
}
freset() { rm -rf "$WORK/live-ledger"; : > "$FLOG"; }

# --- the opt-in gate, in both directions -----------------------------------
# Absent log is NOT an error and must not report as one. The opt-in gate is the
# same gate that makes the store empty, so its first honest reading is the rate.
rm -f "$FLOG"
J="$(fharvest)"
truthy "no findings log: reports opted_in false, not an error" '.opted_in == false' "$J"
truthy "no findings log: in == 0"                              '.funnel.in == 0'    "$J"
eq     "no findings log: still exits 0" "0" \
       "$(PRIEST_LEDGER="$WORK/live-ledger" bash "$HARVEST" --from-findings --repo "$FREPO" --json >/dev/null 2>&1; printf '%s' $?)"

# --- the `findings` setting: two readings of an absent log -------------------
# An absent log was ONE reported state and is really two. A clone that never
# opted in and a clone whose human ASKED for collection and whose artifact is
# missing produce identical silence — and only the second wants doing something
# about, which is how a feature nobody had enabled read as a healthy zero for a
# whole release. The setting is priest's record of the answer; the FILE stays the
# plugin's gate (AC6 below asserts that from the plugin's own side).
#
# BOTH directions, because "misconfigured" asserted alone passes just as happily
# on a reader that calls every absent log misconfigured.
PCONFIG="$HERE/../bin/priest-config"

# AC1 — the DEFAULT, which needs its own two assertions because the registry is
# not what the reader resolves. `priest_setting_resolve` never consults
# PRIEST_CONFIG_KEYS: its last line hands back the CALLER's fallback argument, so
# the registry's `off` and the `off` at the call site are two independent
# declarations that can silently disagree. Measured: flipping the registry to
# `on` left every suite green while `priest-config get findings` said `on` and
# the reader still said `off`. The first assertion holds the registry to AC1's
# stated default; the second holds the two declarations to EACH OTHER, which is
# the half no count or grep can catch.
FDEF="$(bash "$PCONFIG" get findings 2>/dev/null)"
eq "AC1: the registry declares the findings default off" "off" "$FDEF"
rm -f "$FREPO/.priest.json" "$FLOG"
eq "AC1: and a config-free clone's reader resolves that same default" \
   "$FDEF" "$(printf '%s' "$(fharvest)" | jq -r '.setting')"

# AC3 — `off` and no log is an honest opt-out, and stays one. Declared in the
# clone's own .priest.json rather than left to the built-in default, so the
# assertion is about the setting being READ and not about it being absent.
rm -f "$FLOG"
printf '{"findings":"off"}\n' > "$FREPO/.priest.json"
J="$(fharvest)"
truthy "AC3: findings=off + no log reports opted_in false" '.opted_in == false'      "$J"
truthy "AC3: findings=off + no log is NOT misconfigured"   '.misconfigured == false' "$J"
truthy "AC3: findings=off + no log reports the setting"    '.setting == "off"'       "$J"
eq     "AC3: findings=off + no log still exits 0" "0" \
       "$(PRIEST_LEDGER="$WORK/live-ledger" bash "$HARVEST" --from-findings --repo "$FREPO" --json >/dev/null 2>&1; printf '%s' $?)"
FOUT="$(PRIEST_LEDGER="$WORK/live-ledger" bash "$HARVEST" --from-findings --repo "$FREPO" 2>&1)"
case "$FOUT" in
  *MISCONFIGURED*)      bad "AC3: findings=off + no log reads as opted out, not broken" "got: $FOUT" ;;
  *"has not opted in"*) ok  "AC3: findings=off + no log reads as opted out, not broken" ;;
  *)                    bad "AC3: findings=off + no log reads as opted out, not broken" "got: $FOUT" ;;
esac

# The MISCONFIGURED reading. Collection was asked for, the artifact the plugin
# gates on is absent, so nothing is being written. Not a usage error, so the exit
# status stays 0 — but it must not be reportable as a healthy zero, and it must
# be told apart from the case above in the JSON as well as in the prose.
printf '{"findings":"on"}\n' > "$FREPO/.priest.json"
J="$(fharvest)"
truthy "findings=on + no log is named misconfigured"   '.misconfigured == true' "$J"
truthy "findings=on + no log keeps opted_in false"     '.opted_in == false'     "$J"
truthy "findings=on + no log reports the setting"      '.setting == "on"'       "$J"
eq     "findings=on + no log still exits 0" "0" \
       "$(PRIEST_LEDGER="$WORK/live-ledger" bash "$HARVEST" --from-findings --repo "$FREPO" --json >/dev/null 2>&1; printf '%s' $?)"
FOUT="$(PRIEST_LEDGER="$WORK/live-ledger" bash "$HARVEST" --from-findings --repo "$FREPO" 2>&1)"
case "$FOUT" in *MISCONFIGURED*) ok "findings=on + no log says so in the prose too" ;;
  *) bad "findings=on + no log says so in the prose too" "got: $FOUT" ;; esac

# --- AC4: `on` is CREATE-ONLY, asserted by ROW COUNT ------------------------
# `> file` and `: > file` both TRUNCATE, and this command's own help text used to
# recommend one of them — so an `on` written the obvious way destroys every
# collected finding on its second run, on a switch whose entire purpose is to
# make that corpus grow. An exit code proves nothing about that; the count does.
rm -f "$FREPO/.priest.json" "$FLOG"
bash "$PCONFIG" set findings on --repo "$FREPO" >/dev/null 2>&1
eq "findings=on creates the artifact the plugin gates on" "yes" \
   "$([ -f "$FLOG" ] && printf yes || printf no)"

{
  frow "src/live.ts optin row one"   "src/live.ts" "" "$FBASE"
  frow "src/live.ts optin row two"   "src/live.ts" "" "$FBASE"
  frow "src/live.ts optin row three" "src/live.ts" "" "$FBASE"
} >> "$FLOG"
FROWS="$(grep -c . "$FLOG")"
FSUM="$(cksum < "$FLOG")"
bash "$PCONFIG" set findings on --repo "$FREPO" >/dev/null 2>&1
bash "$PCONFIG" set findings on --repo "$FREPO" >/dev/null 2>&1
eq "AC4: a second and third findings=on leave every row in place" \
   "$FROWS" "$(grep -c . "$FLOG")"
eq "AC4: and the log is byte-identical after both" "$FSUM" "$(cksum < "$FLOG")"

# --- AC5: `off` REFUSES a populated log -------------------------------------
# If existence is the opt-in then a symmetric `off` means deleting reviewer prose
# about code someone else wrote, on a config change. It does not: the value is
# recorded, the path and row count are named, and the bytes are left alone.
FOFF="$(bash "$PCONFIG" set findings off --repo "$FREPO" 2>&1)"
case "$FOFF" in *"holding $FROWS row"*) ok "AC5: the refusal names the row count" ;;
  *) bad "AC5: the refusal names the row count" "got: $FOFF" ;; esac
case "$FOFF" in *"$FLOG"*) ok "AC5: the refusal names the path" ;;
  *) bad "AC5: the refusal names the path" "got: $FOFF" ;; esac
eq "AC5: the refused log is byte-identical afterwards" "$FSUM" "$(cksum < "$FLOG")"
eq "AC5: and the setting is still recorded as off" "off" \
   "$(jq -r '.findings // "<absent>"' "$FREPO/.priest.json" 2>/dev/null || printf '<unreadable>')"

# The SCOPE NOTE. This action writes a file somewhere the caller did not name,
# and the value it records does not share the file's scope: with no --repo the
# value is a global default while the artifact is one clone's. Saying so is the
# whole reason the block exists, and it was the one new output surface nothing
# asserted — deletable with every suite still green, which is how an affordance
# quietly stops being emitted.
FNOTE="$(bash "$PCONFIG" set findings on --repo "$FREPO" 2>&1)"
case "$FNOTE" in *"clone: $FREPO"*) ok "the apply action names the clone it acted on" ;;
  *) bad "the apply action names the clone it acted on" "got: $FNOTE" ;; esac
# This one needs a WRITABLE global config: the suite pins PRIEST_CONFIG to
# /dev/null so nothing leaks into a real one, and a `set` with no --repo writes
# globally — so without a scratch file here the command dies before it can emit
# the note, and the assertion would be measuring the harness.
FGCFG="$WORK/global-config.json"; printf '{}\n' > "$FGCFG"
FNOTE_G="$(cd "$FREPO" && PRIEST_CONFIG="$FGCFG" bash "$PCONFIG" set findings on 2>&1)"
case "$FNOTE_G" in *"NOTE:"*"global default"*) ok "and warns that value and file do not share a scope" ;;
  *) bad "and warns that value and file do not share a scope" "got: $FNOTE_G" ;; esac

# NEAR-MISS: an EMPTY log IS withdrawn. Without this, "off refuses" passes just
# as happily on an `off` that refuses everything and never withdraws an opt-in.
: > "$FLOG"
bash "$PCONFIG" set findings off --repo "$FREPO" >/dev/null 2>&1
eq "a log holding no rows is withdrawn rather than refused" "gone" \
   "$([ -e "$FLOG" ] && printf present || printf gone)"
rm -f "$FREPO/.priest.json"

# --- AC6: the setting is NOT a plugin dependency ----------------------------
# The non-negotiable, asserted from the PLUGIN's side rather than priest's. A
# human typing the workflow directly, with no dispatcher in the loop, must still
# get findings collection — so the plugin gates on the FILE and never on a priest
# setting. With no priest config anywhere (PRIEST_CONFIG is /dev/null for this
# whole suite, the fixture carries no .priest.json, and PRIEST_FINDINGS is
# unset) and the log present, the Stop hook must still write.
#
# This is the one assertion in this block whose failure would be a design
# regression rather than a bug: it goes red the moment anyone teaches the hook to
# read the setting.
FREC="$HERE/../plugins/priest-crusher/hooks/record-outcome.sh"
if [ -f "$FREC" ]; then
  AC6="$WORK/ac6"
  mkdir -p "$AC6/src"
  ( cd "$AC6" && git init -q . \
    && git config user.email t@example.invalid && git config user.name t \
    && git checkout -q -b feat/ac6 \
    && printf 'export function q() {\n  return 1;\n}\n' > src/q.ts \
    && git add -A && git commit -qm init ) >/dev/null 2>&1
  AC6SD="$AC6/.priest/priest-crusher/feat/ac6"; mkdir -p "$AC6SD"
  jq -nc '{phase:"done",approved:true,branch:"feat/ac6",base:"AC6BASE1",
           description:"ac6 fixture",effort:{tier:"light",history:[]},
           iteration:{review:0,fix:0},
           history:[{phase:"handover",result:"done",at:"2026-01-01T10:30:00Z"}],
           gates:{gate_b:{skipped_reason:"tier=light"}},
           followups:[{at:"2026-01-01T10:00:00Z",source:"code-review",
                       note:"src/q.ts:2 needs a bounds check"}]}' > "$AC6SD/STATE.json"
  # The findings log is the SOLE opt-in here: outcome recording is deliberately
  # switched OFF, so nothing but the findings gate can be keeping this hook alive.
  #
  # OFF IS NOW A SETTING, not an absent file. The outcome ledger used to be gated
  # on `outcomes.jsonl` already existing, which read as consent and behaved as an
  # off switch nobody knew they were holding down — 0 rows over 25 completed runs.
  # It is on by default now, so a fixture that merely omits the file gets one
  # created, and this case has to say what it means.
  AC6HOME="$(mktemp -d)"; mkdir -p "$AC6HOME/priest-crusher"
  printf '{"outcome_ledger":false}' > "$AC6HOME/priest-crusher/settings.json"
  AC6LOG="$AC6/.priest/priest-crusher/findings.jsonl"; : > "$AC6LOG"
  # ASSERTED, not assumed. "No priest config at all" is the whole premise of this
  # case, and a fixture that quietly grew one would make it pass for the wrong
  # reason while still printing ok.
  eq "AC6: the fixture really carries no priest config" "none" \
     "$([ -e "$AC6/.priest.json" ] && printf present || printf none)"
  AC6RC="$(printf '{"cwd":"%s"}' "$AC6" \
    | env -u PRIEST_FINDINGS CLAUDE_PROJECT_DIR="$AC6" PRIEST_CONFIG=/dev/null \
      CRUSHER_HOME="$AC6HOME" CRUSHER_TOKEN_USAGE_JSON="" \
      bash "$FREC" >/dev/null 2>&1; printf '%s' $?)"
  eq "AC6: the Stop hook exits 0 with no priest config" "0" "$AC6RC"
  eq "AC6: and it STILL WROTE the finding — the plugin gates on the FILE" \
     "1" "$(grep -c . "$AC6LOG" 2>/dev/null || true)"
  eq "AC6: findings was the sole opt-in (no outcome ledger appeared)" "none" \
     "$([ -e "$AC6/.priest/priest-crusher/outcomes.jsonl" ] && printf present || printf none)"
  rm -rf "$AC6HOME"
fi

freset
frow "src/live.ts leaks a handle" "src/live.ts" "" "$FBASE" >> "$FLOG"
J="$(fharvest)"
truthy "findings log present: in == 1"      '.funnel.in == 1'     "$J"
truthy "findings log present: stored == 1"  '.funnel.stored == 1' "$J"
truthy "findings log present: funnel closes on a POSITIVE in" \
       '.closes == true and .funnel.in > 0' "$J"
truthy "live rows are pinned record-base"   '.pins["record-base"] == 1' "$J"
truthy "live rows use NO drifting pin"      '.pins["branch-head"] == 0' "$J"
truthy "source is labelled findings, not corpus" '.source == "findings"' "$J"

# --- a torn final line is COUNTED, never dropped ---------------------------
# `while read` returns non-zero on a final line with no trailing newline and
# discards it. An unterminated last line is the NORMAL state of a log a Stop hook
# is still writing, so the drop is the steady state, not an edge case — measured:
# the torn line this reader exists to count was itself lost, and the funnel still
# closed over the shrunken denominator.
freset
frow "src/live.ts first finding" "src/live.ts" "" "$FBASE" >> "$FLOG"
printf '{"schema":1,"text":"torn' >> "$FLOG"        # NO trailing newline, on purpose
J="$(fharvest)"
truthy "torn final line is counted unreadable" '.funnel.unreadable_rows == 1' "$J"
truthy "torn final line does not eat the good row" '.funnel.in == 1 and .funnel.stored == 1' "$J"

# NEAR-MISS: a well-formed log must report ZERO unreadable rows. Without this the
# assertion above passes just as happily on a reader that calls everything torn.
freset
frow "src/live.ts second finding" "src/live.ts" "" "$FBASE" >> "$FLOG"
J="$(fharvest)"
truthy "a clean log reports no unreadable rows" '.funnel.unreadable_rows == 0' "$J"

# --- a base this clone cannot resolve is counted, never guessed around ------
# `git rev-parse "<garbage>^{commit}"` is the call that made a published corpus
# measurement unable to fail: for some inputs it succeeds and hands back a commit
# that MOVES. So the base is validated as 40-hex AND resolved, and a miss is a
# counted refusal rather than a fallback to whatever HEAD happens to be.
freset
frow "src/live.ts stale" "src/live.ts" "" "0000000000000000000000000000000000000000" >> "$FLOG"
J="$(fharvest)"
truthy "unresolvable base is counted stale"   '.funnel.stale_base == 1' "$J"
truthy "unresolvable base stores nothing"     '.funnel.stored == 0'     "$J"
truthy "unresolvable base does not fall back to HEAD" '.pins["record-base"] == 0' "$J"

freset
frow "src/live.ts fine" "src/live.ts" "" "$FBASE" >> "$FLOG"
J="$(fharvest)"
truthy "a resolvable base is NOT counted stale" '.funnel.stale_base == 0' "$J"

# --- re-reading a live log is idempotent -----------------------------------
# The corpus is read once by construction; this log is re-read forever. Identity
# is content-addressed, so a re-read must collapse into `duplicate` rather than
# into a second entry — and BOTH invariants must still close.
freset
frow "src/live.ts repeated" "src/live.ts" "" "$FBASE" >> "$FLOG"
fharvest >/dev/null
J="$(fharvest)"
truthy "re-read stores nothing new"        '.funnel.stored == 0'    "$J"
truthy "re-read counts the row duplicate"  '.funnel.duplicate == 1' "$J"
truthy "re-read closes both invariants"    '.closes == true and .raw_closes == true' "$J"

# --- a kind the run already derived survives the trip ----------------------
freset
frow "plan said X, diff did Y" "src/live.ts" "drift" "$FBASE" >> "$FLOG"
fharvest >/dev/null
truthy_all "a derived kind reaches the ledger with its consume_at routed" \
  'map(select(.tags.kind == "drift" and (.tags.consume_at | length) > 0)) | length == 1' \
  "$WORK/live-ledger/entries.jsonl"

# NEAR-MISS: an EMPTY kind must stay null and unservable, not be invented.
freset
frow "src/live.ts untyped note" "src/live.ts" "" "$FBASE" >> "$FLOG"
fharvest >/dev/null
truthy_all "an undistilled row stays null-kind and unservable" \
  'map(select(.tags.kind == null and (.tags.consume_at | length) == 0)) | length == 1' \
  "$WORK/live-ledger/entries.jsonl"

# --- resolved travels out of band ------------------------------------------
freset
frow "src/live.ts closed by the run" "src/live.ts" "" "$FBASE" true >> "$FLOG"
J="$(fharvest)"
truthy "resolved:true is a resolution"  '.funnel["already-resolved"] == 1' "$J"
freset
frow "src/live.ts still open" "src/live.ts" "" "$FBASE" false >> "$FLOG"
J="$(fharvest)"
truthy "resolved:false is not a resolution" '.funnel["already-resolved"] == 0' "$J"

# --- the two modes are separate populations --------------------------------
# One funnel over two populations with different refusal semantics is the
# unstated-population defect the funnel exists to prevent.
out="$(bash "$HARVEST" --from-corpus --from-findings 2>&1 || true)"
case "$out" in *"separate populations"*) ok "both sources at once is refused" ;;
  *) bad "both sources at once is refused" "got: $out" ;; esac
out="$(bash "$HARVEST" 2>&1 || true)"
case "$out" in *"is required"*) ok "no source at all is refused" ;;
  *) bad "no source at all is refused" "got: $out" ;; esac
out="$(bash "$HARVEST" --from-corpus --repo /tmp 2>&1 || true)"
case "$out" in *"applies only to --from-findings"*) ok "--repo is refused on the corpus path" ;;
  *) bad "--repo is refused on the corpus path" "got: $out" ;; esac

# --- the writer and the reader agree on WHERE the log lives ----------------
# Two copies of one path, in two repos, that must never drift: the adapter
# declares it for the reader, hooks/lib/clone-scope.sh for the writer. A rename
# on either side would make this command harvest nothing and report a clean
# `opted_in: false` — a silence indistinguishable from nobody having opted in.
ADAPTER_PATH="$(jq -r '.path' "$HERE/../lib/findings-log.json" 2>/dev/null || true)"
eq "the adapter declares the findings-log path" ".priest/priest-crusher/findings.jsonl" "${ADAPTER_PATH:-<none>}"
CS="$HERE/../plugins/priest-crusher/hooks/lib/clone-scope.sh"
if [ -f "$CS" ]; then
  WRITER_BASE="$(grep -oE '^CS_FINDINGS_BASENAME="[^"]+"' "$CS" | sed 's/.*="//;s/"//' || true)"
  eq "the writer's basename matches the adapter's declared path" \
     "$(basename "$ADAPTER_PATH")" "${WRITER_BASE:-<none>}"
fi

# ---------------------------------------------------------------------------
# The suite checks the DOC's claim about the suite. LEDGER-PLAN.md states this
# file's assertion count, and that number went stale twice in two review rounds
# because a fix added assertions and the prose did not follow. A hand-maintained
# count of something the suite already knows is a defect, not a chore, so it is
# enforced here: add an assertion and this goes red until the doc is updated.
#
# The +1 counts THIS assertion, which has not run yet at the point the total is
# computed.
# ---------------------------------------------------------------------------
# ===========================================================================
# --from-runs — the source that reads LIVE run state
#
# The population the other two cannot reach: the frozen corpus does not grow, and
# the findings log is gated on an opt-in. A finding parked in a run's own state had
# no route into the ledger at all.
# ===========================================================================
RUNSREPO="$WORK/runsrepo"
mkdir -p "$RUNSREPO/src"
( cd "$RUNSREPO" || exit 1
  git init -q .
  git config user.email t@example.invalid
  git config user.name t
  printf 'export function a() {\n  return 1;\n}\n' > src/alpha.ts
  printf 'export function b() {\n  return 2;\n}\n' > src/beta.ts
  git add -A
  GIT_AUTHOR_DATE="@1700000000 +0000" GIT_COMMITTER_DATE="@1700000000 +0000" git commit -qm one
) >/dev/null 2>&1
RUNS_C1="$(git -C "$RUNSREPO" rev-parse HEAD)"

# A SECOND commit that rewrites the very line the findings cite. Without it the
# frozen-ts pin and the state-base pin resolve to the same commit, the content_keys
# match, and the cross-pin case below cannot arise — the fixture would measure
# nothing while looking correct.
( cd "$RUNSREPO" || exit 1
  printf 'export function a() {\n  return 99;\n}\n' > src/alpha.ts
  git add -A
  GIT_AUTHOR_DATE="@1700003600 +0000" GIT_COMMITTER_DATE="@1700003600 +0000" git commit -qm two
  git branch feat/alpha ) >/dev/null 2>&1

mk_run() {  # <clone> <state-root> <branch> <phase> <base> <cited-path>
  local c="$1" root="$2" br="$3" ph="$4" base="$5" p="$6" d
  d="$c/$root/$br"; mkdir -p "$d"
  jq -nc --arg br "$br" --arg ph "$ph" --arg base "$base" --arg p "$p" \
    '{phase:$ph,branch:$br,base:$base,
      followups:[{at:"2026-01-01T00:00:00Z",source:"code-review",
                  note:($p+":2 needs a bounds check")}],
      gates:{code_review:{deferred:[{at:"2026-01-01T00:00:00Z",
                  note:($p+":2 deferred, out of scope")}]}},
      history:[]}' > "$d/STATE.json"
}

# One run per LAYOUT, plus one that is still in flight.
RCLONE="$RUNSREPO"
mk_run "$RCLONE" ".priest/priest-crusher" "feat/alpha" "done"   "$RUNS_C1" "src/alpha.ts"
mk_run "$RCLONE" ".crusher"        "fix/beta"   "done"   "$RUNS_C1" "src/beta.ts"
mk_run "$RCLONE" ".priest/priest-crusher" "feat/gamma" "review" "$RUNS_C1" "src/beta.ts"

runs_json() {  # <ledger-dir> [extra args]
  local l="$1"; shift
  # The ledger directory must exist first: an absent one is the OPT-IN gate, and
  # the command explains itself and exits rather than creating it. Same reason
  # harvest_json above mkdirs it.
  mkdir -p "$l"
  PRIEST_LEDGER="$l" bash "$HARVEST" --from-runs --repo "$RCLONE" --json "$@" 2>/dev/null
}

# ---------------------------------------------------------------------------
# THE DISCOVERY GATE FEEDS A WRITE, so what it matches is a correctness question.
#
# The walk this helper was lifted from matched the SUBSTRING `priest-crusher`, which is
# harmless in a read-only report and not harmless here: any STATE.json under any
# path containing that substring — a doc example, a vendored copy, another tool
# reusing the filename — gets pinned, anchored and stored as a parked finding
# attributed to a branch it never belonged to. Fabricated rows in the corpus every
# published rate is computed over. The match is anchored to the three real layouts.
# ---------------------------------------------------------------------------
mkdir -p "$RCLONE/docs/priest-crusher-notes" "$RCLONE/old-priest-crusher-configs"
printf '{"phase":"done","branch":"feat/alpha","base":"%s","followups":[{"at":"x","source":"s","note":"src/alpha.ts:2 decoy note that must never be harvested"}],"gates":{"code_review":{"deferred":[]}},"history":[]}\n' \
  "$RUNS_C1" > "$RCLONE/docs/priest-crusher-notes/STATE.json"
cp "$RCLONE/docs/priest-crusher-notes/STATE.json" "$RCLONE/old-priest-crusher-configs/STATE.json"

RLDEC="$WORK/.ledger-decoy"; mkdir -p "$RLDEC"
DECJ="$(runs_json "$RLDEC")"
case "$(jq -Rr 'fromjson? | .verbatim' "$RLDEC/raw.jsonl" 2>/dev/null | grep -c 'decoy note' || true)" in
  0) ok "a STATE.json under a priest-crusher-SUBSTRING path is not harvested as a run" ;;
  *) bad "a STATE.json under a priest-crusher-SUBSTRING path is not harvested as a run" \
         "the decoy note reached raw.jsonl" ;;
esac
rm -rf "$RCLONE/docs/priest-crusher-notes" "$RCLONE/old-priest-crusher-configs"

# A run under a directory whose name contains a NEWLINE. POSIX forbids only `/` and
# NUL in a filename, so this is legal — and a newline-delimited discovery contract
# makes it unrepresentable, dropping the run with no trace in any funnel. That is
# the silently-shrinking denominator this project refuses everywhere else, so the
# helper emits NUL and this asserts the run is actually reached.
NL_DIR="$RCLONE/.priest/priest-crusher/feat/new
line"
mkdir -p "$NL_DIR"
printf '{"phase":"done","branch":"feat/alpha","base":"%s","followups":[{"at":"x","source":"s","note":"src/beta.ts:2 newline-path run must be reached"}],"gates":{"code_review":{"deferred":[]}},"history":[]}\n' \
  "$RUNS_C1" > "$NL_DIR/STATE.json"
RLNL="$WORK/.ledger-newline"; mkdir -p "$RLNL"
NLJ="$(runs_json "$RLNL")"
case "$(jq -Rr 'fromjson? | .verbatim' "$RLNL/raw.jsonl" 2>/dev/null | grep -c 'newline-path run' || true)" in
  0) bad "a run under a newline-containing path is reached, not silently dropped" \
         "its finding never reached raw.jsonl" ;;
  *) ok "a run under a newline-containing path is reached, not silently dropped" ;;
esac
rm -rf "$NL_DIR"

# THE ENUMERATOR HALF OF THE UNION, exercised through a STUB.
#
# The newline fixture above reaches only the `find` half — a hand-made directory is
# not a registered worktree, so the plugin enumerator never reports it. That left
# the enumerator half untested, and it was broken for the same reason on a different
# mechanism: it piped jq's output through `tr '\n' '\0'`, which converts EVERY
# newline including one inside a path, splitting one logical path into two fragments
# that both fail `[ -f ]` and vanish with no funnel trace. jq cannot emit a NUL
# itself, so the path is carried out as base64 and decoded with the NUL written by
# printf. This stubs the enumerator so that decode path is actually run.
# THE STUBBED RUN MUST LIVE OUTSIDE THE CLONE, or this test proves nothing: the
# `find` half walks the clone root and would reach it on its own, so the assertion
# would pass with the enumerator half completely broken. Verified — a first version
# placed it inside the clone and passed against the very `tr` bug it was written
# for. Outside the clone, only the enumerator can deliver it, which is also that
# half's real purpose: reaching worktrees that do not live under the clone root.
STUB="$WORK/stub-plugin"
mkdir -p "$STUB/hooks" "$STUB/.claude-plugin"
# The marker priest_plugin_root keys on: the plugin's own manifest, naming it.
printf '{"name":"priest-crusher","version":"0.0.0"}\n' > "$STUB/.claude-plugin/plugin.json"
NLSTATE="$WORK/outside-clone/.priest/priest-crusher/feat/enum
newline"
mkdir -p "$NLSTATE"
printf '{"phase":"done","branch":"feat/alpha","base":"%s","followups":[{"at":"x","source":"s","note":"src/alpha.ts:2 enumerator-half newline path reached"}],"gates":{"code_review":{"deferred":[]}},"history":[]}\n' \
  "$RUNS_C1" > "$NLSTATE/STATE.json"
# The stub reports exactly that path, with the newline intact, in the shape the real
# enumerator uses (`--json`, objects carrying parse_ok and state_path).
{ printf '#!/usr/bin/env bash\n'
  printf 'jq -nc --arg p "%s" \x27[{parse_ok:true,state_path:$p}]\x27\n' "$NLSTATE/STATE.json"
} > "$STUB/hooks/priest-crusher-resume-list.sh"
chmod +x "$STUB/hooks/priest-crusher-resume-list.sh"

RLENUM="$WORK/.ledger-enum"; mkdir -p "$RLENUM"
ENUMJ="$(PRIEST_PLUGIN_ROOT="$STUB" PRIEST_LEDGER="$RLENUM" \
  bash "$HARVEST" --from-runs --repo "$RCLONE" --json 2>/dev/null)"
case "$(jq -Rr 'fromjson? | .verbatim' "$RLENUM/raw.jsonl" 2>/dev/null | grep -c 'enumerator-half newline' || true)" in
  0) bad "the enumerator half survives a newline in a reported path" \
         "the stubbed path's finding never reached raw.jsonl" ;;
  *) ok "the enumerator half survives a newline in a reported path" ;;
esac
rm -rf "$NLSTATE" "$STUB"

# A DECODE FAILURE must be REPORTED, and that is what this asserts — not that the
# good record survives.
#
# Written without a status check, the NUL terminator is emitted regardless, so a
# failed decode produces a bare NUL: an empty record the consumer drops silently.
# A first version of this test asserted the well-formed path still arrived, which
# passes either way — the empty record is invisible downstream, which is precisely
# the defect. The only observable difference the guard makes is the complaint on
# stderr, so the complaint is the assertion. Verified by mutation: emitting the NUL
# on the failure branch fails this and nothing else.
STUB2="$WORK/stub-plugin-baddecode"
mkdir -p "$STUB2/hooks" "$STUB2/.claude-plugin"
printf '{"name":"priest-crusher","version":"0.0.0"}\n' > "$STUB2/.claude-plugin/plugin.json"
GOODSTATE="$WORK/outside-clone-2/.priest/priest-crusher/feat/good"
mkdir -p "$GOODSTATE"
printf '{"phase":"done","branch":"feat/alpha","base":"%s","followups":[{"at":"x","source":"s","note":"src/alpha.ts:2 good record survives a sibling decode failure"}],"gates":{"code_review":{"deferred":[]}},"history":[]}\n' \
  "$RUNS_C1" > "$GOODSTATE/STATE.json"
# jq emits @base64 for the real path; the second element's path is crafted so the
# emitted line is not decodable.
{ printf '#!/usr/bin/env bash\n'
  printf 'printf %%s \x27[{"parse_ok":true,"state_path":"%s"}]\x27\n' "$GOODSTATE/STATE.json"
} > "$STUB2/hooks/priest-crusher-resume-list.sh"
chmod +x "$STUB2/hooks/priest-crusher-resume-list.sh"

# THE DECODE CANNOT BE MADE TO FAIL THROUGH THE STUB, and that is worth stating:
# jq base64-ENCODES whatever path it is handed, so the emitted line is always valid
# base64 no matter how hostile the path. The branch is reachable only when the
# `base64` binary itself is broken or missing — the reviewer's own reading. So the
# only faithful way to reach it is to shadow `base64` on PATH with one that fails.
BADBIN="$WORK/badbin"; mkdir -p "$BADBIN"
{ printf '#!/usr/bin/env bash\n'; printf 'exit 1\n'; } > "$BADBIN/base64"
chmod +x "$BADBIN/base64"
RLBD="$WORK/.ledger-baddecode"; mkdir -p "$RLBD"
BD_ERR="$(PATH="$BADBIN:$PATH" PRIEST_PLUGIN_ROOT="$STUB2" PRIEST_LEDGER="$RLBD" \
  bash "$HARVEST" --from-runs --repo "$RCLONE" --json 2>&1 >/dev/null)"
case "$BD_ERR" in
  *"could not decode an enumerated run path"*)
    ok "an undecodable enumerated path is reported, not silently swallowed" ;;
  *) bad "an undecodable enumerated path is reported, not silently swallowed" \
         "stderr carried no complaint: ${BD_ERR:-<empty>}" ;;
esac
# There is deliberately no companion "the good record still lands" assertion here:
# shadowing `base64` breaks EVERY decode in the run, the good one included, so such
# an assertion could not hold under this fixture — and under a working base64 it
# passed with the bug present, which made it worthless. One discriminating
# assertion is worth more than two that agree with whatever the code does.
rm -rf "$GOODSTATE" "$STUB2" "$BADBIN"

# LONG PATHS MUST NOT WRAP. jq's @base64 filter is not the base64 CLI and does not
# line-wrap, but that is a property of jq rather than of this code — a future jq
# that wrapped at 76 columns would split one path across two `read` iterations and
# corrupt it silently. Pinned here so the assumption is a regression test rather
# than a note in a review transcript.
LONGSEG="$(printf 'a%.0s' $(seq 1 300))"
eq "a 300-char path base64-encodes to a single unwrapped line" \
   "1" "$(printf '%s' "/tmp/$LONGSEG/.priest/priest-crusher/feat/x/STATE.json" \
            | jq -Rs -r '@base64' | grep -c . | tr -d ' ')"

# THE NEWLINE'S POSITION MATTERS, and testing one position hid a bug through six
# review rounds and three Gate A passes.
#
# Command substitution strips only TRAILING newlines, so a newline in the MIDDLE of
# a directory name — which is what every earlier fixture here used — never
# reproduces it. With the newline as the segment's LAST byte, `$(dirname "$p")`
# returned a path one byte short, `cd` failed, and the run was dropped with no
# funnel count and no diagnostic. The split is now pure parameter expansion, and
# realpath resolution is skipped for that one case because `$(pwd -P)` cannot
# represent such a path either — the run is emitted unresolved, with a complaint,
# so the cost is a possible visible over-count rather than a silent loss.
TRAIL_DIR="$RCLONE/.priest/priest-crusher/feat/trailing-nl
"
mkdir -p "$TRAIL_DIR"
printf '{"phase":"done","branch":"feat/alpha","base":"%s","followups":[{"at":"x","source":"s","note":"src/beta.ts:2 trailing-newline run must be reached"}],"gates":{"code_review":{"deferred":[]}},"history":[]}\n' \
  "$RUNS_C1" > "$TRAIL_DIR/STATE.json"
RLTR="$WORK/.ledger-trailnl"; mkdir -p "$RLTR"
TRJ="$(runs_json "$RLTR")"
case "$(jq -Rr 'fromjson? | .verbatim' "$RLTR/raw.jsonl" 2>/dev/null | grep -c 'trailing-newline run' || true)" in
  0) bad "a run whose directory name ENDS in a newline is reached" \
         "its finding never reached raw.jsonl" ;;
  *) ok "a run whose directory name ENDS in a newline is reached" ;;
esac
rm -rf "$TRAIL_DIR"

RL1="$WORK/.ledger-runs1"
RJ1="$(runs_json "$RL1")"
eq "--from-runs names its own population in the funnel" \
   "runs" "$(printf '%s' "$RJ1" | jq -r '.source')"
# BOTH layouts, and the in-flight run excluded: 2 runs x 2 arrays = 4.
eq "--from-runs drains both arrays from a run in EACH layout" \
   "4" "$(printf '%s' "$RJ1" | jq -r '.funnel.in')"
eq "--from-runs skips the unfinished run and COUNTS it" \
   "1" "$(printf '%s' "$RJ1" | jq -r '.runs_skipped_unfinished')"
truthy "--from-runs pins a live run by its own recorded base" \
   '.pins."state-base" >= 2' "$RJ1"
truthy "the funnel still closes with the new disposition class in the sum" \
   '.closes == true and .raw_closes == true' "$RJ1"

# Idempotence: the second pass adds nothing and says why.
RS1="$(printf '%s' "$RJ1" | jq -r '.funnel.stored')"
RJ2="$(runs_json "$RL1")"
eq "a second --from-runs pass stores nothing" \
   "0" "$(printf '%s' "$RJ2" | jq -r '.funnel.stored')"
eq "and reports the whole population as already present" \
   "$RS1" "$(printf '%s' "$RJ2" | jq -r '.funnel.duplicate')"

# The mutual exclusion: one funnel over two populations is the defect the funnel
# exists to prevent, and that argument does not weaken as sources are added.
# EXIT STATUS IS NOT ENOUGH, and AC2 says so: it asks for the refusal message to
# name the reason. A test that only checks a non-zero exit passes a regression that
# keeps the exit and loses the wording — and the wording is the whole point, since
# the refusal exists to explain that these are separate populations rather than to
# just say no. The sibling test for the pre-existing pair already asserts the
# substring; these two match it now.
XC_OUT="$(PRIEST_LEDGER="$WORK/.ledger-x" bash "$HARVEST" --from-runs --from-corpus 2>&1)" \
  && bad "--from-runs with --from-corpus was accepted" "expected a refusal" \
  || ok "--from-runs with --from-corpus is refused"
case "$XC_OUT" in
  *"separate populations"*) ok "and that refusal names the reason" ;;
  *) bad "and that refusal names the reason" "message was: $XC_OUT" ;;
esac
XF_OUT="$(PRIEST_LEDGER="$WORK/.ledger-x" bash "$HARVEST" --from-runs --from-findings 2>&1)" \
  && bad "--from-runs with --from-findings was accepted" "expected a refusal" \
  || ok "--from-runs with --from-findings is refused"
case "$XF_OUT" in
  *"separate populations"*) ok "and that refusal names the reason too" ;;
  *) bad "and that refusal names the reason too" "message was: $XF_OUT" ;;
esac

# ---------------------------------------------------------------------------
# CROSS-SOURCE dedup, in BOTH orders.
#
# `id` is hash(repo_key|content_key|text) and content_key blames the PINNED commit.
# The corpus pins by its recorded branch tip; a live run pins by its own `base`. So
# the SAME finding read through both sources gets two different ids and, guarded on
# `id` alone, is stored TWICE — inflating the population every published rate is
# computed over. `raw_id` carries no pin, which is what makes it the cross-source
# key; it stays run-scoped so identical wording in unrelated runs is not collapsed.
#
# This is a CONSTRUCTED fixture on purpose: measured against the real clone, the
# frozen corpus and the live tree had zero overlapping runs, so a live check would
# have reported success over a defect fully present in the code.
# ---------------------------------------------------------------------------
# THE INDEX MUST RECORD THE REALPATH, and this is not a detail.
#
# `raw_id` is hash(repo|branch|array|text), so the two sources agree only if they
# agree on `repo`. `mktemp -d` hands back `/var/folders/...` on macOS while git's
# `rev-parse --show-toplevel` returns `/private/var/folders/...` — the same
# directory through a symlink. A fixture recording the un-resolved form measures
# path normalisation instead of the pin, and reports the cross-source guard broken
# while it works. (The real frozen index records resolved paths, so this is a
# fixture hazard rather than a production one — the same shape of trap this file's
# `mk_pin_corpus` comment records for clock granularity.)
RUNSREPO_REAL="$(cd "$RUNSREPO" && pwd -P)"

mk_overlap_corpus() {  # <dir> — the same finding as feat/alpha, pinned at commit TWO
  local d="$1"
  mkdir -p "$d/state" "$d/meta"
  printf '%s' '{"branch":"feat/alpha","base":"HEAD","followups":[
    {"at":"2026-01-01T00:00:00Z","source":"code-review","note":"src/alpha.ts:2 needs a bounds check"}
  ],"gates":{"code_review":{"deferred":[]}},"history":[]}' > "$d/state/001.STATE.json"
  {
    printf 'seq\trepo_root\tbranch\tphase\tbranch_tip_ts\tsrc_path\tsha256\n'
    printf '001\t%s\tfeat/alpha\tdone\t1700003600\tx\tx\n' "$RUNSREPO_REAL"
  } > "$d/meta/index-20260101T000000Z.tsv"
}
OVC="$WORK/c_overlap"; mk_overlap_corpus "$OVC"

# Order 1 — corpus first, then live.
RLA="$WORK/.ledger-ord1"; mkdir -p "$RLA"
PRIEST_CORPUS="$OVC" PRIEST_LEDGER="$RLA" bash "$HARVEST" --from-corpus >/dev/null 2>&1
OJ1="$(runs_json "$RLA")"
truthy "corpus-then-live: the same finding is not stored a second time under another pin" \
   '.funnel."duplicate-other-pin" >= 1' "$OJ1"
# If this ever fails again, the first thing to check is whether the two sources
# agree on `repo` — two distinct `repo_key` values in the ledger means they do not,
# and no pin-independent key can match across them.

# Order 2 — live first, then corpus. The guard lives in the shared emit path, so it
# has to hold in this direction too; testing one order would leave the other
# untested through the same new code.
RLB="$WORK/.ledger-ord2"; mkdir -p "$RLB"
runs_json "$RLB" >/dev/null
OJ2="$(PRIEST_CORPUS="$OVC" PRIEST_LEDGER="$RLB" bash "$HARVEST" --from-corpus --json 2>/dev/null)"
truthy "live-then-corpus: the guard holds in the other direction too" \
   '.funnel."duplicate-other-pin" >= 1' "$OJ2"

# The closure assertion has to run on a funnel that ACTUALLY HAS the new class.
# Asserting `.closes` only where duplicate-other-pin is 0 is vacuous for this
# dimension: measured, deleting `+$dx` from the closes formula produced zero test
# failures, because the one closure assertion ran against a fixture with none.
truthy "the funnel closes on a pass that DID record a cross-pin duplicate" \
   '.funnel."duplicate-other-pin" >= 1 and .closes == true' "$OJ1"

# THE TEXT OUTPUT HAS ITS OWN CLOSURE SUM, computed independently of the --json
# one. A class added to one and not the other makes the default, human-readable
# output cry FUNNEL DOES NOT CLOSE over a funnel that closed — a false alarm on
# the output most people read. The --json-only fixtures above cannot see it.
OTXT="$(PRIEST_LEDGER="$RLA" bash "$HARVEST" --from-runs --repo "$RCLONE" 2>&1)"
case "$OTXT" in
  *"FUNNEL DOES NOT CLOSE"*) bad "the text funnel closes when a cross-pin duplicate is counted" \
                                 "printed the DOES NOT CLOSE alarm over a closed funnel" ;;
  *) ok "the text funnel closes when a cross-pin duplicate is counted" ;;
esac

# ---------------------------------------------------------------------------
# THE CROSS-PIN KEY MUST NOT BE ANCHOR-BLIND — this is about LOSING findings.
#
# A pin-free key alone (repo|branch|array|text) cannot tell "the same finding read
# through a different pin" from "two different findings that share wording". Keyed
# on that, the second is not merely deduped: it never reaches entries.jsonl OR
# raw.jsonl. A reviewer reusing one boilerplate note across two files is enough to
# trigger it, so this is ordinary, not contrived.
# ---------------------------------------------------------------------------
# Wording distinct from mk_run's, or the two findings collide with the ALPHA/BETA
# fixtures on the ordinary entry_id path and the test measures that instead — which
# is what the first version of this fixture did, reporting `duplicate: 2`.
SHAREDNOTE="reused boilerplate reviewer note"
SHARED_D="$RCLONE/.priest/priest-crusher/feat/shared"
mkdir -p "$SHARED_D"
# The path must come from the structured `location` field, NOT from inside the note
# — because the note text is what `raw_id` hashes. Embedding the path in the prose
# makes the two notes differ, `raw_id` differ, and the anchor-blind bug unreachable:
# the first version of this fixture did exactly that and passed against the very
# defect it was written for.
jq -nc --arg base "$RUNS_C1" --arg n "$SHAREDNOTE" \
  '{phase:"done",branch:"feat/shared",base:$base,
    followups:[],
    gates:{code_review:{deferred:[
      {at:"2026-01-01T00:00:00Z",location:"src/alpha.ts",note:$n},
      {at:"2026-01-01T00:00:00Z",location:"src/beta.ts", note:$n}
    ]}},
    history:[]}' > "$SHARED_D/STATE.json"

RLS="$WORK/.ledger-shared"; mkdir -p "$RLS"
SJ="$(runs_json "$RLS")"
eq "two findings sharing wording at DIFFERENT paths are both stored, not collapsed" \
   "2" "$(jq -Rr 'fromjson? | select(.origin.run_branch == "feat/shared") | .id' \
            "$RLS/entries.jsonl" 2>/dev/null | sort -u | grep -c . || true)"
truthy "and that pass's funnel still closes" '.closes == true' "$SJ"
rm -rf "$SHARED_D"

# ---------------------------------------------------------------------------
# THE PATH-DRIFT CASE — a STATED LIMIT, descoped by the human, and the mechanism
# that makes it visible instead of silent.
#
# `anchor.path` is not stable across pins: resolve_path finds a cited file's OLD
# name exactly at an older pin and its NEW name by unique basename at a newer one.
# So one finding about a RENAMED file carries two different anchor.path values, the
# cross-pin key misses, and the row is stored twice.
#
# No key decides this. Dropping the path is the anchor-blind key that DELETED
# findings; the basename collapses distinct findings wherever two files share a
# name (measured: three consumer.ts in one clone). So the row is STORED and the
# ambiguity is COUNTED. This asserts the counting, which is the whole mitigation —
# an unreported double-count would be indistinguishable from correct dedup.
# ---------------------------------------------------------------------------
DRIFT_D="$RCLONE/.priest/priest-crusher/feat/drift"
mkdir -p "$DRIFT_D"
# Same run, same array, same text, but TWO DIFFERENT resolved paths — which is
# exactly the shape a rename produces across two pins.
# The paths MUST go in `gates.code_review.deferred[]`, not `followups[]`:
# F_FOLLOWUPS hardcodes `loc:""` and never reads a `location` field, so a followup's
# path can only come from its prose. A first version of this fixture put them on
# followups, both notes fell back to path-free prose, both were counted
# `unclaimable`, and neither was stored — while a loosely-scoped `stored >= 2`
# assertion passed anyway on the OTHER runs in the same pass. Two vacuities at once.
jq -nc --arg base "$RUNS_C1" \
  '{phase:"done",branch:"feat/drift",base:$base,
    followups:[],
    gates:{code_review:{deferred:[
      {at:"2026-01-01T00:00:00Z",location:"src/alpha.ts",note:"path drifted between pins"},
      {at:"2026-01-01T00:00:00Z",location:"src/beta.ts", note:"path drifted between pins"}
    ]}},history:[]}' > "$DRIFT_D/STATE.json"

RLD="$WORK/.ledger-drift"; mkdir -p "$RLD"
DJ="$(runs_json "$RLD")"
# Scoped to THIS run's rows, not the pass total — the pass also carries alpha, beta
# and gamma, so a pass-wide count proves nothing about the drift pair.
eq "a finding whose resolved path differs is STORED, not suppressed" \
   "2" "$(jq -Rr 'fromjson? | select(.origin.run_branch == "feat/drift") | .id' \
            "$RLD/entries.jsonl" 2>/dev/null | sort -u | grep -c . || true)"
truthy "and the ambiguity is PUBLISHED rather than left silent" \
   '.stored_under_drifted_path >= 1' "$DJ"
rm -rf "$DRIFT_D"

PLANDOC="$HERE/../docs/LEDGER-PLAN.md"
if [ -f "$PLANDOC" ]; then
  DOCN="$(grep -oE 'harvest\.test\.sh` at [0-9]+ assertions' "$PLANDOC" \
          | grep -oE '[0-9]+' | head -1 || true)"
  eq "docs/LEDGER-PLAN.md states this suite's real assertion count" \
     "${DOCN:-<none found>}" "$((pass + fail + 1))"
fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
