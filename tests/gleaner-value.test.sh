#!/usr/bin/env bash
# gleaner-value.test.sh — the final value verdict in the priest-report artifact.
#
# What is held here: the report's `value` object reads the recorded statement from
# the dispatch record rather than retyping it; with nothing recorded the verdict is
# `not-assessable`; any other verdict must quote evidence found verbatim in a named
# file (R25), and `--validate` refuses it otherwise; quote text is never executed;
# the verdict is worded "capability delivered" and changes no exit code; and
# `--value-record`/`--value-verdict` are refused when more than one run is in scope.
#
# Usage: bash tests/gleaner-value.test.sh

set -uo pipefail
export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

command -v jq >/dev/null 2>&1 || { printf 'FAIL jq is required for this suite\n'; exit 1; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
report() { bash "$REPO/bin/priest-report" "$@"; }

# A finished run with one followup, so a report over it is valid on its own.
cat > "$TMP/state.json" <<'JSON'
{ "branch": "feat/value", "title": "value fixture", "phase": "done",
  "followups": [ { "source": "code-review-round-1", "note": "a parked note", "at": "2026-09-01T00:00:00Z" } ] }
JSON
# The evidence file. The metacharacter line is what a shell would execute if a
# quote ever reached a command line; the canary proves it never does.
cat > "$TMP/evidence.txt" <<'TXT'
The report now carries a value verdict.
Danger: $(touch CANARY) `touch CANARY` "quoted" 'single'
first half
second half
TXT
cat > "$TMP/dispatch-human.json" <<'JSON'
{ "value": { "basis": "human", "statement": "Reviewers can see whether a run delivered its capability." } }
JSON
cat > "$TMP/dispatch-nobody.json" <<'JSON'
{ "value": { "basis": "nobody-asked", "statement": null } }
JSON
echo '{ "id": "d1" }' > "$TMP/dispatch-novalue.json"
# $TMP is a git repo and evidence.txt is COMMITTED: evidence must be a tracked
# file at HEAD. Reports, verdict files and .priest/ written below stay untracked.
gsave() { # <repo> <msg> -- record the index as a new HEAD in a throwaway fixture repo
  git -C "$1" -c user.name=t -c user.email=t@t -c commit.gpgsign=false commit -qm "$2"
}
git init -q "$TMP"
git -C "$TMP" add evidence.txt
gsave "$TMP" evidence

verdict_file() { # <name> <json>
  printf '%s\n' "$2" > "$TMP/$1"
}
emit() { # <out> [flags...] -> rc
  local out="$1"; shift
  report --state "$TMP/state.json" --out "$TMP/$out" "$@" >"$TMP/$out.log" 2>&1
}
# Evidence is checked against the reported run's worktree: the one holding its state.
validate_rc() { report --state "$TMP/state.json" --validate "$1" >"$1.vlog" 2>&1; echo $?; }

# Build a report, then patch its value object, then validate.
patched() { # <name> <jq-filter>
  jq "$2" "$TMP/base.report.json" > "$TMP/$1"
  validate_rc "$TMP/$1"
}

# --- baseline: exit code with no value flags -----------------------------------
emit base.report.json; base_rc=$?
[ "$base_rc" -eq 0 ] && ok "--out with no value flags exits 0" || bad "baseline --out exited $base_rc: $(cat "$TMP/base.report.json.log")"

# --- R3: nothing recorded -> not-assessable ------------------------------------
v="$(jq -r '.value.verdict + "|" + .value.basis' "$TMP/base.report.json")"
[ "$v" = "not-assessable|none-recorded" ] && ok "no --value-record -> not-assessable, basis none-recorded" || bad "no --value-record gave $v"
emit novalue.json --value-record "$TMP/dispatch-novalue.json"
v="$(jq -r '.value.verdict + "|" + .value.basis' "$TMP/novalue.json")"
[ "$v" = "not-assessable|none-recorded" ] && ok "dispatch without .value -> not-assessable" || bad "dispatch without .value gave $v"
emit nobody.json --value-record "$TMP/dispatch-nobody.json"
v="$(jq -r '.value.verdict + "|" + .value.basis' "$TMP/nobody.json")"
[ "$v" = "not-assessable|nobody-asked" ] && ok "basis nobody-asked -> not-assessable" || bad "nobody-asked gave $v"

verdict_file delivered-nullstmt.json "{\"verdict\":\"delivered\",\"evidence\":[{\"quote\":\"The report now carries a value verdict.\",\"source\":\"$TMP/evidence.txt\"}]}"
emit nullstmt.json --value-record "$TMP/dispatch-nobody.json" --value-verdict "$TMP/delivered-nullstmt.json"; rc=$?
[ "$rc" -eq 2 ] && ok "delivered over a null statement is refused (exit 2)" || bad "delivered over null statement exited $rc"
[ "$(patched hand-null.json '.value.verdict = "delivered" | .value.evidence = [{"quote":"first half","source":"'"$TMP"'/evidence.txt"}]')" = 2 ] \
  && ok "hand-edited delivered with null statement is refused" || bad "hand-edited delivered with null statement passed"

# --- the statement is read, never retyped --------------------------------------
Q="The report now carries a value verdict."
verdict_file good.json "{\"verdict\":\"delivered\",\"evidence\":[{\"quote\":\"$Q\",\"source\":\"$TMP/evidence.txt\"}]}"
emit good.report.json --value-record "$TMP/dispatch-human.json" --value-verdict "$TMP/good.json"; rc=$?
[ "$rc" -eq "$base_rc" ] && ok "a valid delivered verdict exits $rc, the same as without one" || bad "valid delivered exited $rc: $(cat "$TMP/good.report.json.log")"
[ "$(jq -r '.value.statement' "$TMP/good.report.json")" = "$(jq -r '.value.statement' "$TMP/dispatch-human.json")" ] \
  && ok "statement is copied from the dispatch record" || bad "statement differs from the record"

# --- R4: wording, render, exit codes for every verdict -------------------------
for vd in delivered partial not-delivered not-assessable; do
  verdict_file "v-$vd.json" "{\"verdict\":\"$vd\",\"evidence\":[{\"quote\":\"$Q\",\"source\":\"$TMP/evidence.txt\"}]}"
  emit "r-$vd.json" --value-record "$TMP/dispatch-human.json" --value-verdict "$TMP/v-$vd.json"; rc=$?
  [ "$rc" -eq "$base_rc" ] && ok "$vd: --out exit $rc unchanged" || bad "$vd: --out exited $rc"
  [ "$(jq -r '.value.wording' "$TMP/r-$vd.json")" = "capability delivered" ] && ok "$vd: wording is capability delivered" || bad "$vd: wording wrong"
  out="$(report --state "$TMP/state.json" --value-record "$TMP/dispatch-human.json" --value-verdict "$TMP/v-$vd.json" 2>&1)"
  case "$out" in *"value: $vd — capability delivered"*) ok "$vd: render names the verdict under capability delivered" ;; *) bad "$vd: render missing the value line" ;; esac
  case "$out" in *"value realised"*) bad "$vd: render says value realised" ;; *) ok "$vd: render never says value realised" ;; esac
done
grep -q 'value realised' "$REPO/bin/priest-report" && bad "priest-report contains the phrase value realised" || ok "priest-report never emits value realised"

# --- R2: refusals ---------------------------------------------------------------
G="$TMP/good.report.json"
cp "$G" "$TMP/base.report.json"
ev() { printf '.value.evidence = [{"quote":%s,"source":"%s"}]' "$1" "${2:-$TMP/evidence.txt}"; }
check_refused() { # <label> <filter>
  local rc; rc="$(patched "$1.json" "$2")"
  [ "$rc" = 2 ] && ok "refused: $1" || bad "$1 was not refused (rc=$rc): $(cat "$TMP/$1.json.vlog")"
}
check_refused no-evidence '.value.evidence = []'
check_refused empty-quote "$(ev '""')"
check_refused whitespace-quote "$(ev '"   "')"
check_refused multiline-quote "$(ev '"first half\nsecond half"')"
check_refused cr-quote "$(ev '"first half\r"')"
check_refused nul-quote "$(ev '"first half\u0000 was NOT delivered"')"
check_refused tab-quote "$(ev '"first\thalf"')"
check_refused not-contained "$(ev '"this sentence is nowhere in the file"')"
check_refused spans-line-break "$(ev '"first half second half"')"
check_refused unreadable-source "$(ev '"first half"' "$TMP/no-such-file")"
# --- ONE rule: a source is a tracked file, read as committed at HEAD ---------------
[ "$(patched legit.json "$(ev '"first half"')")" = 0 ] && ok "a tracked, committed source validates" || bad "tracked source refused: $(cat "$TMP/legit.json.vlog")"
[ "$(patched legit-rel.json "$(ev '"first half"' evidence.txt)")" = 0 ] && ok "a repo-relative tracked source validates" || bad "relative tracked source refused: $(cat "$TMP/legit-rel.json.vlog")"
cp "$TMP/evidence.txt" "$TMP/untracked.txt"
check_refused untracked "$(ev '"first half"' "$TMP/untracked.txt")"
printf 'ignored.txt\n' > "$TMP/.git/info/exclude"; cp "$TMP/evidence.txt" "$TMP/ignored.txt"
check_refused gitignored "$(ev '"first half"' "$TMP/ignored.txt")"
mkdir -p "$TMP/.priest/x"; cp "$TMP/evidence.txt" "$TMP/.priest/x/notes.txt"
check_refused source-under-priest "$(ev '"first half"' "$TMP/.priest/x/notes.txt")"
check_refused source-under-PRIEST-case "$(ev '"first half"' "$TMP/.PRIEST/x/notes.txt")"
check_refused glob-pathspec "$(ev '"first half"' '*')"
OUTSIDE="$(mktemp "${TMPDIR:-/tmp}/gv-outside.XXXXXX")"; cp "$TMP/evidence.txt" "$OUTSIDE"
check_refused source-outside-repo "$(ev '"first half"' "$OUTSIDE")"
check_refused dotdot-escape "$(ev '"first half"' "../$(basename "$OUTSIDE")")"
ln -s "$OUTSIDE" "$TMP/link-out.txt"
check_refused symlink-to-outside "$(ev '"first half"' "$TMP/link-out.txt")"
# Even a symlink recorded at HEAD is not a regular file, so it is refused too.
ln -s "$OUTSIDE" "$TMP/tracked-link.txt"; git -C "$TMP" add tracked-link.txt; gsave "$TMP" link
check_refused tracked-symlink "$(ev '"first half"' "$TMP/tracked-link.txt")"
# The report citing itself: its own source string is always found in it.
self_rc="$(patched self.json '.value.evidence = [{"quote":"self.json","source":"'"$TMP"'/self.json"}]')"
[ "$self_rc" = 2 ] && ok "refused: report cites itself" || bad "report citing itself passed (rc=$self_rc)"
verdict_file vself.json "{\"verdict\":\"delivered\",\"evidence\":[{\"quote\":\"delivered\",\"source\":\"$TMP/vself.json\"}]}"
emit vself.report.json --value-record "$TMP/dispatch-human.json" --value-verdict "$TMP/vself.json"; rc=$?
[ "$rc" -eq 2 ] && ok "refused on --out: verdict file cites itself" || bad "verdict citing itself on --out exited $rc"
# The quote is matched against the blob at HEAD: a working-tree edit cannot add it.
printf 'only in the working tree\n' >> "$TMP/evidence.txt"
check_refused quote-only-in-worktree "$(ev '"only in the working tree"')"
git -C "$TMP" show HEAD:evidence.txt > "$TMP/evidence.txt"
# A staged file that is not yet at HEAD.
cp "$TMP/evidence.txt" "$TMP/staged.txt"; git -C "$TMP" add staged.txt
check_refused staged-not-at-head "$(ev '"first half"' "$TMP/staged.txt")"
# A forged .repo cannot pick the tree: the repo is where the report lives.
mkdir -p "$TMP/other"; git init -q "$TMP/other"; printf 'forged line\n' > "$TMP/other/f.txt"
git -C "$TMP/other" add f.txt; gsave "$TMP/other" f
check_refused forged-repo ".repo = \"$TMP/other\" | $(ev '"forged line"' f.txt)"
# The report lives in a DIFFERENT repo (the primary clone's dispatch store, whose
# HEAD is main) from the run's worktree: a line the run added and committed on its
# branch is still accepted, because the run's worktree HEAD is what counts.
STORE="$(mktemp -d "${TMPDIR:-/tmp}/gv-store.XXXXXX")"; git init -q "$STORE"
printf 'main only\n' > "$STORE/main.txt"; git -C "$STORE" add main.txt; gsave "$STORE" main
printf 'a line the run added\n' > "$TMP/run-added.txt"; git -C "$TMP" add run-added.txt; gsave "$TMP" run-added
mkdir -p "$STORE/.priest/dispatch/d9"
jq "$(ev '"a line the run added"' run-added.txt)" "$TMP/base.report.json" > "$STORE/.priest/dispatch/d9/r.json"
[ "$(validate_rc "$STORE/.priest/dispatch/d9/r.json")" = 0 ] && ok "a run-added line validates from a report in another repo" || bad "cross-repo report refused: $(cat "$STORE/.priest/dispatch/d9/r.json.vlog")"
# ...and the store's own HEAD is not the evidence tree.
jq "$(ev '"main only"' main.txt)" "$TMP/base.report.json" > "$STORE/.priest/dispatch/d9/r2.json"
[ "$(validate_rc "$STORE/.priest/dispatch/d9/r2.json")" = 2 ] && ok "refused: quote from the report's repo, not the run's" || bad "report-location repo was used as evidence tree"
# A standalone --validate with no run target fails closed: only not-assessable.
NOREPO="$(mktemp -d "${TMPDIR:-/tmp}/gv-norepo.XXXXXX")"
jq "$(ev '"first half"')" "$TMP/base.report.json" > "$NOREPO/r.json"
report --validate "$NOREPO/r.json" >/dev/null 2>&1; rc=$?
[ "$rc" = 2 ] && ok "refused: a verdict with no run target" || bad "no-run-target verdict passed (rc=$rc)"
jq '.value.verdict = "not-assessable" | .value.evidence = []' "$TMP/base.report.json" > "$NOREPO/na.json"
report --validate "$NOREPO/na.json" >/dev/null 2>&1; rc=$?
[ "$rc" = 0 ] && ok "not-assessable validates with no run target" || bad "not-assessable with no run target exited $rc"
# A run state outside any git repo cannot have its evidence checked.
cp "$TMP/state.json" "$NOREPO/state.json"
report --state "$NOREPO/state.json" --validate "$NOREPO/r.json" >/dev/null 2>&1; rc=$?
[ "$rc" = 2 ] && ok "refused: run state outside any git repo" || bad "run outside a repo passed (rc=$rc)"
rm -rf "$STORE"
rm -rf "$NOREPO" "$OUTSIDE"
check_refused nested-unknown-key '.value.extra = 1'
check_refused evidence-unknown-key "$(ev '"first half"') | .value.evidence[0].extra = 1"
check_refused bad-verdict '.value.verdict = "value-realised"'
check_refused bad-wording '.value.wording = "value realised"'
check_refused basis-mismatch '.value.basis = "nobody-asked"'
check_refused human-null-statement '.value.statement = null | .value.verdict = "not-assessable"'

# --- metacharacters are bytes, never syntax -------------------------------------
META="$(sed -n 2p "$TMP/evidence.txt")"
( cd "$TMP" && rc="$(patched meta.json ".value.evidence = [{\"quote\": $(jq -Rn --arg q "$META" '$q'), \"source\": \"$TMP/evidence.txt\"}]")"
  [ "$rc" = 0 ] && echo pass || echo "fail $rc" ) > "$TMP/meta.result"
[ "$(cat "$TMP/meta.result")" = pass ] && ok "a metacharacter quote contained in its source validates" || bad "metacharacter quote: $(cat "$TMP/meta.result") $(cat "$TMP/meta.json.vlog" 2>/dev/null)"
[ ! -e "$TMP/CANARY" ] && [ ! -e "$REPO/CANARY" ] && ok "no command ran from quote text" || bad "a command ran from quote text (CANARY exists)"

# --- a split report cannot carry one run's verdict ---------------------------------
out="$(report --dispatch d1 --repo "$TMP" --value-record "$TMP/dispatch-human.json" 2>&1)"; rc=$?
case "$rc:$out" in 1:*"apply to exactly one run"*) ok "--dispatch with --value-record is refused" ;; *) bad "--dispatch with --value-record: rc=$rc $out" ;; esac

# --- a report written before the field still validates --------------------------
jq 'del(.value)' "$G" > "$TMP/old.json"
[ "$(validate_rc "$TMP/old.json")" = 0 ] && ok "a report with no value object still validates" || bad "an old-shape report is refused"

# --- missing / malformed inputs ---------------------------------------------------
emit m1.json --value-record "$TMP/nope.json"; rc=$?
[ "$rc" -eq 2 ] && ok "missing --value-record file exits 2" || bad "missing --value-record exited $rc"
echo 'not json' > "$TMP/bad.json"
emit m2.json --value-record "$TMP/bad.json"; rc=$?
[ "$rc" -eq 2 ] && ok "malformed --value-record exits 2" || bad "malformed --value-record exited $rc"
emit m3.json --value-verdict "$TMP/bad.json"; rc=$?
[ "$rc" -eq 2 ] && ok "malformed --value-verdict exits 2" || bad "malformed --value-verdict exited $rc"

# --- R8: multi-run refusal ----------------------------------------------------------
git init -q "$TMP/multi"
for b in a b; do
  mkdir -p "$TMP/multi/.priest/priest-crusher/feat/$b"
  printf '{"branch":"feat/%s","phase":"done"}\n' "$b" > "$TMP/multi/.priest/priest-crusher/feat/$b/STATE.json"
done
export PRIEST_PLUGIN_ROOT="$REPO/plugins/priest-crusher"
for flag in --value-record --value-verdict; do
  arg="$TMP/dispatch-human.json"; [ "$flag" = --value-verdict ] && arg="$TMP/good.json"
  report --repo "$TMP/multi" "$flag" "$arg" --out "$TMP/multi-out" >"$TMP/multi.log" 2>&1; rc=$?
  if [ "$rc" -ne 0 ] && grep -q 'apply to exactly one run' "$TMP/multi.log" && [ ! -e "$TMP/multi-out" ]; then
    ok "multi-run $flag refused with a clear error, nothing written"
  else
    bad "multi-run $flag: rc=$rc, $(cat "$TMP/multi.log")"
  fi
done
report --repo "$TMP/multi" --run feat/a --value-record "$TMP/dispatch-human.json" --out "$TMP/one.json" >"$TMP/one.log" 2>&1 \
  && ok "--run narrows to one run and the flags apply" || bad "single run via --run failed: $(cat "$TMP/one.log")"

rm -f "${OUTSIDE:-}"
printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
