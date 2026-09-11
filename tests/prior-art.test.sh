#!/usr/bin/env bash
# prior-art.test.sh — the parked-note reader (ROADMAP, retrospective track R2).
#
# The input is PROSE, not a schema, so the four cases R2 fixes in advance are the
# spine of this suite: a `path.ext:line` reference, a bare path, one with no path at
# all (which must count as unextracted rather than vanish), and one whose path
# RESEMBLES the query but is a different file. The last is the one that matters — a
# reader that hands a planner a hazard from a different module has not given it prior
# art, it has given it a wrong answer with a citation attached.
#
# Also held here:
#
#   the extraction rate is published as TWO numbers (R39)
#   a bare basename is ambiguous only when the repo holds several of that name
#   ...and exact when it holds exactly one
#   `.priest/priest-crusher-archived` is read — the plugin enumerator does not reach it
#   a worktree copy and a clone copy of one run count once
#   gates.code_review.deferred[] is read alongside followups[]
#   read-only
#   R45 — nothing wires this into priest's handover
#
# Usage: bash tests/prior-art.test.sh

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


HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
pass=0; fail=0

ok()   { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad()  { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }
has()  { if grep -qF -- "$1" <<<"$2"; then ok "$3"; else bad "$3 — missing: $1"; fi; }
hasnt(){ if grep -qF -- "$1" <<<"$2"; then bad "$3 — present: $1"; else ok "$3"; fi; }

command -v jq  >/dev/null 2>&1 || { echo "SKIP: jq not installed";  exit 77; }
command -v git >/dev/null 2>&1 || { echo "SKIP: git not installed"; exit 77; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t.t
export GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t.t

C="$TMP/clone"
mkdir -p "$C/src/a" "$C/src/b" "$C/docs"
# TWO files share the basename `target.ts`, which is what makes a bare reference
# ambiguous. `unique.ts` has no twin, so a bare reference to it is exact. Both shapes
# exist in the live corpus: one clone holds three files named `consumer.ts`.
printf 'x\n' > "$C/src/a/target.ts"
printf 'x\n' > "$C/src/b/target.ts"
printf 'x\n' > "$C/src/unique.ts"
printf 'x\n' > "$C/docs/note.md"
git -C "$C" init -q -b main; git -C "$C" add -A; git -C "$C" commit -qm init

# followups <dir-under-clone> <branch> <json-array-of-notes> [deferred-array]
runstate() {
  local rel="$1" br="$2" notes="$3" deferred="${4:-[]}"
  mkdir -p "$C/$rel"
  jq -n --arg b "$br" --argjson n "$notes" --argjson d "$deferred" \
    '{branch:$b, phase:"done", title:"t", effort:{tier:"standard"},
      estimate:{}, actuals:{}, assumptions:[], requirements:[],
      followups:$n, gates:{code_review:{deferred:$d}}}' > "$C/$rel/STATE.json"
}

# --- the four cases R2 fixes in advance -----------------------------------
runstate ".priest/priest-crusher/fix/four" "fix/four" '[
  {"source":"code-review","note":"see src/a/target.ts:42 — the guard is placed too early","at":"2026-01-01T00:00:00Z"},
  {"source":"gate-b","note":"target.ts:99 leaks a listener on the error path","at":"2026-01-02T00:00:00Z"},
  {"source":"code-review","note":"the retry helper does Redis I/O in off mode where the result never reaches anyone","at":"2026-01-03T00:00:00Z"},
  {"source":"gate-a","note":"src/b/target.ts:7 mis-parses the header","at":"2026-01-04T00:00:00Z"}
]'

OUT="$("$REPO/bin/priest-prior-art" --repo "$C" --files src/a/target.ts 2>&1)"
J="$("$REPO/bin/priest-prior-art" --repo "$C" --files src/a/target.ts --json 2>&1)"

# 1 — a path.ext:line reference carrying a directory resolves exactly.
has "[exact]"                     "$OUT" "case 1: a path.ext:line reference with a directory matches exactly"
has "the guard is placed too early" "$OUT" "case 1: and its note is shown"
has ":42"                         "$OUT" "case 1: with the line it cited"

# 2 — a bare basename matches, but only as ambiguous: this repo has two target.ts.
has "[ambiguous]"                 "$OUT" "case 2: a bare basename matches as ambiguous, not as exact"
has "leaks a listener"            "$OUT" "case 2: and the note is still surfaced"
has "src/a/target.ts"             "$OUT" "case 2: with both candidates named"
has "src/b/target.ts"             "$OUT" "case 2: including the one that is not the query"

# 3 — no path at all: counted as unextracted and LISTED, never dropped. R39's whole
# point — a silently shrinking denominator is indistinguishable from a clean repo.
has "1 entry yielded no path at all" "$OUT" "case 3: an entry with no path is counted"
has "the retry helper does Redis I/O" "$OUT" "case 3: and listed rather than dropped"
has "could not key to any file"        "$OUT" "case 3: under a heading that says what happened to it"

# 4 — THE NEAR-MISS THAT MATTERS. src/b/target.ts resembles the query and is a
# different file. It must not appear as a match against src/a/target.ts.
if [ "$(jq -r '[.hits[0].entries[] | select(.note | test("mis-parses"))] | length' <<<"$J")" = "0" ]; then
  ok "case 4: a full path that resembles the query but is a different file does NOT match"
else
  bad "case 4: src/b/target.ts was matched against a query for src/a/target.ts"
fi
# ...and querying the OTHER file finds it, so case 4 is not passing by the reader
# simply dropping full paths.
OUTB="$("$REPO/bin/priest-prior-art" --repo "$C" --files src/b/target.ts 2>&1)"
has "mis-parses the header" "$OUTB" "case 4: and querying that file does surface it"

# --- 4b — the SAME near-miss one level up: a longer path, and a partial one
#
# The two-branch classifier answered "exact" wherever it answered at all, so a token
# LONGER than the query was attributed to it: a note reading
# `packages/x/src/a/target.ts:9 — PACKAGE copy only` was reported against
# `src/a/target.ts` and marked exact. Worse than the basename case it hedges, because
# a fully qualified path reads as unambiguous evidence. Monorepos with mirrored src/
# layouts are the common shape, not a contrived one.
# ==========================================================================
P2="$TMP/mirror"
mkdir -p "$P2/src/a" "$P2/packages/x/src/a"
printf 'x\n' > "$P2/src/a/target.ts"
printf 'x\n' > "$P2/packages/x/src/a/target.ts"
printf 'x\n' > "$P2/src/solo.ts"
git -C "$P2" init -q -b main; git -C "$P2" add -A; git -C "$P2" commit -qm init
mkdir -p "$P2/.priest/priest-crusher/fix/mirror"
jq -n '{branch:"fix/mirror", phase:"done", title:"t", effort:{tier:"standard"},
        estimate:{}, actuals:{}, assumptions:[], requirements:[], followups:[
          {source:"code-review", note:"packages/x/src/a/target.ts:9 — hazard in the PACKAGE copy only", at:"2026-01-01T00:00:00Z"},
          {source:"gate-b",      note:"a/target.ts:3 — a partial path matching BOTH files",             at:"2026-01-02T00:00:00Z"},
          {source:"gate-a",      note:"src/solo.ts:1 — unique basename",                                at:"2026-01-03T00:00:00Z"}],
        gates:{code_review:{deferred:[]}}}' > "$P2/.priest/priest-crusher/fix/mirror/STATE.json"

OUTM="$("$REPO/bin/priest-prior-art" --repo "$P2" --files src/a/target.ts 2>&1)"
JM="$("$REPO/bin/priest-prior-art" --repo "$P2" --files src/a/target.ts --json 2>&1)"
hasnt "PACKAGE copy only" "$OUTM" "4b: a token LONGER than the query is not attributed to it"
has "[ambiguous]"         "$OUTM" "4b: a PARTIAL path matching several files is ambiguous, not exact"
has "partial path matching BOTH" "$OUTM" "4b: and that note is still surfaced"
has "PARTIAL reference"   "$OUTM" "4b: the caveat names partial references, not just basenames"
if [ "$(jq -r '[.hits[0].entries[] | select(.confidence == "exact")] | length' <<<"$JM")" = "0" ]; then
  ok "4b: nothing in a mirrored layout is reported exact against the wrong copy"
else
  bad "4b: an exact match survived: $(jq -c '[.hits[0].entries[] | select(.confidence=="exact") | .note]' <<<"$JM")"
fi
# The other direction, so the fix is not "reject partial paths": querying the package
# copy finds its own note, and a unique basename is still exact.
OUTM2="$("$REPO/bin/priest-prior-art" --repo "$P2" --files packages/x/src/a/target.ts 2>&1)"
has "PACKAGE copy only" "$OUTM2" "4b: querying the longer path does surface its own note"
OUTM3="$("$REPO/bin/priest-prior-art" --repo "$P2" --files src/solo.ts 2>&1)"
has "[exact]"      "$OUTM3" "4b: a token resolving to exactly one file is still exact"
hasnt "[ambiguous]" "$OUTM3" "4b: and is not hedged"

# --- the extraction rate, as two published numbers (R39) ------------------
has "extraction (R39"                    "$OUT" "R39: the rate is published, not assumed"
has "yielded a path-shaped token"        "$OUT" "R39: the regex's reach is reported"
has "naming a file this repo tracks"     "$OUT" "R39: and so is the narrower resolvable count"
if [ "$(jq -r '.extraction.entries_with_path_token' <<<"$J")" = "3" ] \
   && [ "$(jq -r '.extraction.entries_unextracted' <<<"$J")" = "1" ] \
   && [ "$(jq -r '.repo_entries' <<<"$J")" = "4" ]; then
  ok "R39: 3 of 4 entries yielded a token, 1 did not, and the totals add up"
else
  bad "R39 counts wrong: $(jq -c '{repo_entries, extraction}' <<<"$J")"
fi

# --- a bare basename with exactly ONE candidate is exact, not ambiguous ---
# Without this the ambiguity rule could be "always hedge", which is not a measurement.
runstate ".priest/priest-crusher/fix/uniq" "fix/uniq" '[
  {"source":"code-review","note":"unique.ts:3 still swallows the error","at":"2026-01-05T00:00:00Z"}
]'
OUTU="$("$REPO/bin/priest-prior-art" --repo "$C" --files src/unique.ts 2>&1)"
has "[exact]"           "$OUTU" "a bare basename with one candidate in the repo is exact"
hasnt "[ambiguous]"     "$OUTU" "and is not hedged"
has "still swallows"    "$OUTU" "and its note is shown"

# --- deferred[] is read alongside followups[] -----------------------------
runstate ".priest/priest-crusher/fix/deferred" "fix/deferred" '[]' '[
  {"label":"required","note":"src/a/target.ts still needs the boundary check","location":"src/a/target.ts:11"}
]'
OUTD="$("$REPO/bin/priest-prior-art" --repo "$C" --files src/a/target.ts 2>&1)"
has "deferred"                      "$OUTD" "gates.code_review.deferred[] is read"
has "still needs the boundary check" "$OUTD" "and a deferred finding is surfaced"

# --- .priest/priest-crusher-archived is read: the enumerator does not reach it --------
# Measured on a clone holding one archived run: the plugin enumerator
# returned 0 of it. A reader trusting the enumerator alone loses every archived run's
# parked notes — the population most likely to be old enough to matter.
runstate ".priest/priest-crusher-archived/fix/old" "fix/old" '[
  {"source":"code-review","note":"src/a/target.ts:5 — archived run parked this one","at":"2025-12-01T00:00:00Z"}
]'
OUTA="$("$REPO/bin/priest-prior-art" --repo "$C" --files src/a/target.ts 2>&1)"
has "archived run parked this one" "$OUTA" "an .priest/priest-crusher-archived state file is read"

# --- one run seen twice counts once --------------------------------------
# A worktree copy and the clone copy of one run are the same notes twice; counting
# both would double every figure in the report.
# Both directions, because they are indistinguishable from one: an identical copy
# that is read-then-deduped looks exactly like a copy that was never read.
BEFORE_N="$(jq -r '.repo_entries' <<<"$("$REPO/bin/priest-prior-art" --repo "$C" --files src/a/target.ts --json 2>&1)")"

# (a) a worktree copy carrying a DIFFERENT note must be READ.
mkdir -p "$C/.claude/worktrees/wt/.priest/priest-crusher/fix/wtrun"
jq -n '{branch:"fix/wtrun", phase:"done", title:"t", effort:{tier:"standard"},
        estimate:{}, actuals:{}, assumptions:[], requirements:[],
        followups:[{source:"code-review",
                    note:"src/a/target.ts:77 — parked inside a worktree copy",
                    at:"2026-02-01T00:00:00Z"}],
        gates:{code_review:{deferred:[]}}}' \
  > "$C/.claude/worktrees/wt/.priest/priest-crusher/fix/wtrun/STATE.json"
OUTWT="$("$REPO/bin/priest-prior-art" --repo "$C" --files src/a/target.ts 2>&1)"
has "parked inside a worktree copy" "$OUTWT" "a state file under .claude/worktrees is read"

# (b) a BYTE-IDENTICAL copy of an existing run must add nothing. Path dedupe cannot
# do this — two distinct files hold the same notes — so the key is the content.
mkdir -p "$C/.claude/worktrees/wt2/.priest/priest-crusher/fix/four"
cp "$C/.priest/priest-crusher/fix/four/STATE.json" "$C/.claude/worktrees/wt2/.priest/priest-crusher/fix/four/STATE.json"
JDUP="$("$REPO/bin/priest-prior-art" --repo "$C" --files src/a/target.ts --json 2>&1)"
AFTER_N="$(jq -r '.repo_entries' <<<"$JDUP")"
WT_N="$(jq -r '.repo_entries' <<<"$("$REPO/bin/priest-prior-art" --repo "$C" --files src/a/target.ts --json 2>&1)")"
if [ "$AFTER_N" = "$WT_N" ] && [ "$AFTER_N" -gt "$BEFORE_N" ]; then
  ok "the worktree run added entries ($BEFORE_N -> $AFTER_N) and the identical copy added none"
else
  bad "counts wrong: before=$BEFORE_N after=$AFTER_N"
fi
if [ "$(jq -r '[.hits[0].entries[] | select(.note | test("guard is placed too early"))] | length' <<<"$JDUP")" = "1" ]; then
  ok "and an identical note from two paths is reported once, not twice"
else
  bad "a duplicated state file double-reported its note: $(jq -r '[.hits[0].entries[] | select(.note | test("guard is placed"))] | length' <<<"$JDUP")"
fi
# Reported in BOTH renderings: the JSON carries the count, the text says it in words.
# A collapse nobody can see is indistinguishable from notes that were never there.
if [ "$(jq -r '.duplicate_entries_collapsed > 0' <<<"$JDUP")" = "true" ]; then
  ok "the collapse count is carried in --json"
else
  bad "--json does not report the collapse: $(jq -r '.duplicate_entries_collapsed' <<<"$JDUP")"
fi
OUTDUP="$("$REPO/bin/priest-prior-art" --repo "$C" --files src/a/target.ts 2>&1)"
has "duplicate cop" "$OUTDUP" "and the text reading names it rather than staying silent"

# --- output discipline and read-only ------------------------------------
has "NOT CHECKED"            "$OUT" "R3: the section is present"
has "still true"             "$OUT" "R3: admits a parked note may no longer hold"
has "R45"                    "$OUT" "R45 is named in the report itself"
for w in "score:" "/100" "grade" "rating"; do
  hasnt "$w" "$OUT" "R5: no composite score ($w)"
done

SNAP_BEFORE="$(cd "$C" && find . -type f -not -path './.git/*' -exec shasum {} \; | sort)"
"$REPO/bin/priest-prior-art" --repo "$C" --files src/a/target.ts >/dev/null 2>&1
SNAP_AFTER="$(cd "$C" && find . -type f -not -path './.git/*' -exec shasum {} \; | sort)"
if [ "$SNAP_BEFORE" = "$SNAP_AFTER" ]; then ok "the target clone is byte-identical after the reading"
else bad "prior-art modified the target clone"; fi
has "nothing was injected into any run" "$OUT" "the report states it injected nothing"

if "$REPO/bin/priest-prior-art" --repo "$C" >/dev/null 2>&1; then
  bad "no --files exited 0"
else
  ok "no --files is a usage error, not an empty report"
fi

# --- R45: nothing wires this into priest's handover ----------------------
#
# The rule this guard exists for: context the retrospective identifies reaches a
# future run through the PLUGIN's own Phase 1 or through the HUMAN, never through
# priest's handover. Route C is the convenient one and it fails invisibly — a plan
# seeded by priest still looks independently produced when priest judges it at 2e.
#
# R45 is listed "unenforced" in docs/RULES.md. For this tool it is enforced here.
# If prior-art output ever legitimately belongs in SKILL.md — Phase 3's report is
# Route B and would qualify — this assertion has to be changed deliberately, which
# is the point: adding it becomes a decision about which route, not an accident.
if grep -qF 'priest-prior-art' "$REPO/skills/priest/SKILL.md"; then
  bad "R45: SKILL.md references priest-prior-art — decide the route deliberately before allowing this"
else
  ok "R45: no path in SKILL.md feeds prior art into a handover"
fi
# Nor may it appear where the handover is actually described. This used to sweep
# adapters/, which no longer exists — the adapter layer was collapsed into lib/.
# The obligations it held now live in docs/CONTRACT.md, and the invocation itself
# is in lib/priest-lib.sh, so those are what get swept.
wired=""
for f in "$REPO/docs/CONTRACT.md" "$REPO/lib/priest-lib.sh"; do
  [ -f "$f" ] && grep -qF 'priest-prior-art' "$f" && wired="$wired $(basename "$f")"
done
if [ -n "$wired" ]; then
  bad "R45: the handover path references priest-prior-art:$wired"
else
  ok "R45: nothing on the handover path wires it in either"
fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
