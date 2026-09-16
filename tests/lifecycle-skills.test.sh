#!/bin/bash

# Test suite for priest lifecycle skills:
# - priest-sustain (resume runs)
# - priest-withhold (record a hold)
# - priest-inquest (verify integrity)
# - priest-reconcile (refuses — not implemented)
# - priest-amend (emit an amendment directive)
# - priest-purge (cleanup)
#
# ── WHY THIS FILE NOW GUARDS INVARIANTS AND NOT JUST EXISTENCE ───────────────
#
# It used to assert two things per command: the file is executable, and --help
# exits 0. Every one of those passed while all three of the following were true
# of the commands it covers:
#
#   1. bin/priest-amend and bin/priest-withhold wrote a run's STATE.json from
#      outside the run — named in CLAUDE.md as never permitted.
#   2. All three wrote rows into decisions.jsonl under `surface` values
#      (state-amendment, withhold-directive, reconciliation) that are not in
#      lib/schema/decisions.schema.json's enum, so operator actions counted
#      toward Step 1's exit criterion and every published agreement rate.
#   3. bin/priest-reconcile, whose own body said "this is a skeleton", wrote a
#      row claiming `evidence: "Corrupted state reverted"` at confidence 1.0.
#
# A suite that checks a command starts cannot see any of that. The guards below
# are the checkable form of the invariants the commands were violating, and each
# SELF-CHECKS ITS OWN EXTRACTION FIRST — the lesson tests/void-floor.test.sh
# states outright: a drift test whose pattern has stopped matching compares empty
# against empty and reports agreement it never checked. That failure mode is why
# these three went unnoticed, so a guard that could suffer it is not a guard.

set -euo pipefail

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


SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# Test binaries
SUSTAIN_BIN="$REPO_ROOT/bin/priest-sustain"
WITHHOLD_BIN="$REPO_ROOT/bin/priest-withhold"
INQUEST_BIN="$REPO_ROOT/bin/priest-inquest"
RECONCILE_BIN="$REPO_ROOT/bin/priest-reconcile"
AMEND_BIN="$REPO_ROOT/bin/priest-amend"
PURGE_BIN="$REPO_ROOT/bin/priest-purge"

BIN_DIR="$REPO_ROOT/bin"

# EVERY SWEEP BELOW READS THIS LIST, and lib/ is in it deliberately. The first
# version of these guards iterated bin/ alone. lib/priest-lib.sh is sourced by
# all 31 commands, so a STATE.json write, an off-enum surface, or a
# decisions.jsonl append placed there would execute in every one of them and be
# caught by none of the sweeps — a blind spot of exactly the kind the guards were
# written to close, in the file with the widest reach in the repo.
scanned_files() {
  local f
  for f in "$BIN_DIR"/priest-* "$REPO_ROOT"/lib/*.sh; do
    [ -f "$f" ] && printf '%s\n' "$f"
  done
}
DECISIONS_SCHEMA="$REPO_ROOT/lib/schema/decisions.schema.json"
OPERATIONS_SCHEMA="$REPO_ROOT/lib/schema/operations.schema.json"

test_count=0
pass_count=0
fail_count=0

run_test() {
  local name="$1"
  local fn="$2"

  test_count=$((test_count + 1))
  echo -n "  [$test_count] $name ... "

  if "$fn" >/dev/null 2>&1; then
    echo "PASS"
    pass_count=$((pass_count + 1))
  else
    echo "FAIL"
    fail_count=$((fail_count + 1))
  fi
}

# Test: All binaries exist and are executable
test_sustain_exists() { [ -x "$SUSTAIN_BIN" ]; }
test_withhold_exists() { [ -x "$WITHHOLD_BIN" ]; }
test_inquest_exists() { [ -x "$INQUEST_BIN" ]; }
test_reconcile_exists() { [ -x "$RECONCILE_BIN" ]; }
test_amend_exists() { [ -x "$AMEND_BIN" ]; }
test_purge_exists() { [ -x "$PURGE_BIN" ]; }

# Test: Help flags work
test_sustain_help() { "$SUSTAIN_BIN" --help >/dev/null 2>&1; }
test_withhold_help() { "$WITHHOLD_BIN" --help >/dev/null 2>&1; }
test_inquest_help() { "$INQUEST_BIN" --help >/dev/null 2>&1; }
test_reconcile_help() { "$RECONCILE_BIN" --help >/dev/null 2>&1; }
test_amend_help() { "$AMEND_BIN" --help >/dev/null 2>&1; }
test_purge_help() { "$PURGE_BIN" --help >/dev/null 2>&1; }

# Test: Inquest runs on corpus (may exit with 1 if no STATE files found)
# This is normal behavior when checking a corpus with no actual priest-crusher runs
# ASSERTS SOMETHING. This was `|| true`, output discarded, and an unconditional
# `return 0` — a registered test printed as a pass that replacing bin/priest-inquest
# with `exit 3` left green. It is why priest-inquest shipped reporting
# `✗ Corruption detected` and exiting 1 on a healthy repo: nothing was looking.
#
# Run against a purpose-built corpus, not $REPO_ROOT, so the assertion is about
# the command rather than about whichever runs this clone happens to hold.
test_inquest_all() {
  local dir out rc
  dir="$(mktemp -d)"
  # One terminal run, in the shape the plugin actually writes: phase done and
  # expected_next_action NULL. That is a HEALTHY run — `.phase and .ena` read it
  # as corrupt, which is the false positive this fixture pins.
  mkdir -p "$dir/.priest/priest-crusher/fix/x"
  printf '%s\n' '{"branch":"fix/x","phase":"done","expected_next_action":null}' \
    > "$dir/.priest/priest-crusher/fix/x/STATE.json"
  printf '%s\n' '{"schema":1,"at":"2026-08-01T00:00:00Z","run":"fix/x","repo":"'"$dir"'","surface":"plan-approval","outcome":"judge"}' \
    > "$dir/decisions.jsonl"

  out="$( cd "$dir" && "$INQUEST_BIN" --all --corpus "$dir" 2>&1 )"; rc=$?
  rm -rf "$dir"

  # Three assertions, and the exit status is one of them.
  [ "$rc" -eq 0 ] || { echo "priest-inquest exited $rc on a healthy corpus:" >&2
                       printf '%s\n' "$out" >&2; return 1; }
  printf '%s' "$out" | grep -q '0 failed' \
    || { echo "priest-inquest reported a failure on a healthy corpus:" >&2
         printf '%s\n' "$out" >&2; return 1; }
  printf '%s' "$out" | grep -q 'Run integrity verified' \
    || { echo "priest-inquest printed no verdict:" >&2; printf '%s\n' "$out" >&2; return 1; }
  return 0
}

# The other direction: a genuinely broken run must be REPORTED and must exit
# non-zero. A one-sided test would pass against a command hardwired to say ok.
test_inquest_reports_real_corruption() {
  local dir out rc
  dir="$(mktemp -d)"
  mkdir -p "$dir/.priest/priest-crusher/fix/y"
  printf '%s\n' 'this is not json' > "$dir/.priest/priest-crusher/fix/y/STATE.json"
  printf '%s\n' '{"schema":1,"at":"2026-08-01T00:00:00Z","run":"fix/y","repo":"'"$dir"'","surface":"plan-approval","outcome":"judge"}' \
    > "$dir/decisions.jsonl"

  out="$( cd "$dir" && "$INQUEST_BIN" --all --corpus "$dir" 2>&1 )"; rc=$?
  rm -rf "$dir"

  [ "$rc" -ne 0 ] || { echo "priest-inquest exited 0 on an unparseable STATE.json:" >&2
                       printf '%s\n' "$out" >&2; return 1; }
  printf '%s' "$out" | grep -q 'Corruption detected' \
    || { echo "priest-inquest did not report corruption it found:" >&2
         printf '%s\n' "$out" >&2; return 1; }
  return 0
}

# --- corpus isolation for purge -------------------------------------------
# Both of these pointed at $REPO_ROOT, whose `decisions.jsonl` is GITIGNORED:
# present in a clone that has driven real runs, absent in every fresh checkout and
# worktree. `priest-purge` dies on the missing file, so both assertions failed
# anywhere but the author's machine. Same defect and same fix as the `--log` pin
# in tests/error-capture.test.sh and the corpus fixture in tests/census.test.sh.
#
# `--list` and `--dry-run` are both read-only, so one fixture serves both. Built
# EAGERLY, at file scope, and reclaimed by an EXIT trap — this file installs no
# other trap, so there is nothing to collide with.
#
# A lazy `$(purge_corpus)` helper was tried first and was wrong twice over:
# command substitution runs in a SUBSHELL, so the `PURGE_CORPUS=` assignment never
# reached the parent. The trap therefore saw an empty variable and reclaimed
# nothing, and "built once" built one per call — two directories leaked per run,
# not one. A variable assigned inside `$( )` is not assigned.
PURGE_CORPUS="$(mktemp -d)"
trap 'rm -rf "$PURGE_CORPUS"' EXIT
cat > "$PURGE_CORPUS/decisions.jsonl" <<'ROWS'
{"schema":1,"at":"2026-08-20T09:00:00Z","run":"feat/alpha","repo":"/x","surface":"plan-approval","outcome":"judge","verdict":"approve","state_sig":"aaa1","mode":"act"}
{"schema":1,"at":"2026-08-21T10:00:00Z","run":"fix/beta","repo":"/x","surface":"merge-gate","outcome":"escalate","verdict":"approve","state_sig":"bbb2","mode":"act"}
ROWS

# Test: Purge --list works
test_purge_list() {
  "$PURGE_BIN" --list --corpus "$PURGE_CORPUS" >/dev/null 2>&1
}

# Test: Purge --dry-run works
test_purge_dryrun() {
  "$PURGE_BIN" --dry-run --corpus "$PURGE_CORPUS" >/dev/null 2>&1
}

# ── invariant guards ────────────────────────────────────────────────────────

# No bin may write a run's STATE.json. The extraction looks for a redirect, cp,
# mv or tee whose TARGET is a STATE.json path, in any bin. Self-check first: the
# pattern must find the writes in a known-bad sample, or it is not looking.
test_extraction_finds_state_writes() {
  local sample n
  sample="$(mktemp)"
  printf '%s\n' \
    'cp "$AMENDED_FILE" "$STATE_FILE" || die' \
    'mv "$STATE_FILE.tmp" "$STATE_FILE" || die' \
    'jq . x > "$STATE_FILE"' \
    'cp new .priest/priest-crusher/fix/x/STATE.json' \
    'jq . x > "$SOME_OTHER_NAME/STATE.json"' \
    'cp -R "$src" "$newwt/.priest/priest-crusher/$br"' \
    'mv "$(priest_run_root "$old")/$br" "$new/$br"' \
    'cp -R .crusher/fix/x "$elsewhere"' > "$sample"
  n="$(state_writes_in "$sample" | wc -l | tr -d ' ')"
  rm -f "$sample"
  [ "$n" -eq 8 ]
}

# THE WIDENING, ASSERTED ON ITS OWN. The three lines above are the shape the orphan
# recovery uses — a run's whole directory relocated, with no STATE.json ever named as a
# target. They are checked separately from the count so a regression in the new form
# cannot hide behind the five the old pattern already caught.
test_extraction_finds_directory_relocations() {
  local sample n
  sample="$(mktemp)"
  printf '%s\n' \
    'cp -R "$src" "$newwt/.priest/priest-crusher/$br"' \
    'mv "$(priest_run_root "$old")/$br" "$new/$br"' \
    'cp -R .crusher/fix/x "$elsewhere"' \
    'dest="$(priest_run_root "$newwt")/$br"' \
    'cp -R "$src_dir" "$dest"' > "$sample"
  n="$(state_writes_in "$sample" | wc -l | tr -d ' ')"
  rm -f "$sample"
  # 3 direct + the hoisted cp. The ASSIGNMENT is not counted and should not be: it names
  # a path, it does not write anything. The guard flags the write.
  [ "$n" -eq 4 ]
}

# CLAUDE.md's paragraph is checked against the PATTERN, not against itself. The forms the
# extraction matches are read out of `state_writes_in`'s own alternation; every one must be
# named in the paragraph that claims to describe it. A form added to the guard without a
# word in the doc fails here, which is the drift the paragraph is about.
test_claude_md_names_every_swept_form() {
  local body missing=""
  body="$(sed -n '/The sweep is narrower than the invariant/,/floor, not the guarantee/p' \
          "$REPO_ROOT/CLAUDE.md")"
  [ -n "$body" ] || return 1
  # READ OUT OF THE GUARD, not retyped beside it. The first version of this listed the
  # tokens by hand while its own comment claimed they came from the alternation — and a
  # form added to the pattern with no word in the doc stayed green, which is the coupling
  # the comment promised and the code did not have.
  #
  # The alternation lives in `state_writes_in`; the literal tokens are lifted from this
  # file's own source so the list cannot drift from the thing it describes.
  # THE DECLARATIONS THEMSELVES, split and unescaped — not a grep that enumerates the
  # tokens, which is the same fixed list wearing an extraction's clothes and is how the
  # first two versions of this stayed green while an undocumented form sat in the guard.
  # THE RULE, STATED EXACTLY, because two earlier versions of this comment claimed more
  # than the code did. What is read: a SINGLE-QUOTED assignment at two-space indent inside
  # `state_writes_in`, under any variable name. That covers both halves of the pattern —
  # the version that read only `alt` left the STATE.json tokens typed in here, under a
  # comment claiming they had been extracted — and a fourth form declared that way needs no
  # edit here.
  #
  # What is NOT read, and is therefore the way to defeat this check: a token appended in a
  # double-quoted continuation (`alt="$alt|NEW"`), or written inline in the big `grep`
  # rather than declared. Both are undocumented forms this test would call green. The
  # convention that keeps it honest is the one line above: every form is declared here.
  local toks
  toks="$(sed -n "/^state_writes_in()/,/^}/p" "${BASH_SOURCE[0]}" \
          | grep -E "^  [A-Za-z_][A-Za-z0-9_]*='" \
          | sed -e "s/^  [A-Za-z_][A-Za-z0-9_]*='//" -e "s/'$//" \
          | tr '|' '\n' \
          | tr -d '\\' | sed -e 's/^\$//' \
          | grep -v '^$' | sort -u)"
  [ -n "$toks" ] || { echo "could not read the swept forms out of state_writes_in" >&2; return 1; }
  local tok
  for tok in $toks; do
    printf '%s' "$body" | grep -qF "$tok" || missing="$missing $tok"
  done
  # And the two limits it must still name.
  printf '%s' "$body" | grep -qF 'priest_replace_file' || missing="$missing priest_replace_file"
  printf '%s' "$body" | grep -qiE 'never a skill|does not read a skill' || missing="$missing skill-limit"
  [ -z "$missing" ] || { echo "CLAUDE.md's sweep paragraph does not name:$missing" >&2; return 1; }
}

# THE HOISTED SPELLING ON ITS OWN. A `cp` whose target was computed one line earlier
# names nothing a per-line regex recognises — and that is the spelling the orphan recovery
# actually ships, so a guard blind to it guards nothing. Checked apart from the count so a
# regression here cannot hide behind the direct forms.
# A DECLARED ASSIGNMENT IS STILL AN ASSIGNMENT. `local dest=…` appears ~143 times in the
# swept tree, so if pass one only sees a bare `name=` the dominant idiom is the one that
# walks past the guard. The keyword forms are checked because the fix for them was written
# with nothing holding it, and the mutation reverting it passed.
test_extraction_sees_declared_assignments() {
  local sample n
  sample="$(mktemp)"
  printf '%s\n' \
    '  local dest="$(priest_run_root "$newwt")/$br"' \
    '  cp -R "$src" "$dest"' \
    '  export edst=".crusher/$br"' \
    '  mv "$old" "$edst"' > "$sample"
  n="$(state_writes_in "$sample" | wc -l | tr -d ' ')"
  rm -f "$sample"
  # Two writes: the cp and the mv. The declarations that named the paths are not writes.
  [ "$n" -eq 2 ]
}

# AND A NAME THAT PREFIXES ANOTHER MUST NOT WIDEN THE GUARD. With `run` collected, an
# unanchored fold matched inside `$runner_log` and reported an innocent line as a write —
# and a guard that cries wolf gets switched off, which this file says at its own head.
test_extraction_does_not_prefix_match() {
  local sample n
  sample="$(mktemp)"
  printf '%s\n' \
    '  run=".crusher/x"' \
    '  cp -R "$runner_log" /tmp/out' > "$sample"
  n="$(state_writes_in "$sample" | wc -l | tr -d ' ')"
  rm -f "$sample"
  [ "$n" -eq 0 ]
}

# A GUARD THAT CANNOT ANSWER MUST NOT ANSWER "CLEAN". The pattern grows with the swept
# file's own assignments, so a file can enlarge it until grep gives up — and the caller
# reads empty output as no writes, which would let a file silence the guard it defeated.
# `grep` is shadowed here rather than a 93 KB pattern built, because the contract under
# test is what happens on a non-zero exit, not which input produces one.
test_sweep_reports_a_scan_it_could_not_do() {
  local sample out
  sample="$(mktemp)"
  printf '%s\n' 'cp -R "$src" ".priest/priest-crusher/$br"' > "$sample"
  out="$( grep() { return 2; }; state_writes_in "$sample" )"
  rm -f "$sample"
  case "$out" in *"could not scan"*) return 0 ;; *) return 1 ;; esac
}

# THE REPO'S OWN SPELLING FOR A RUN DIRECTORY. `$run_dir` and `$RUN_DIR` appear NOWHERE in
# the swept tree. The two constants are how it names a run directory when it names one at
# all — two call sites in `bin/` over the comment-stripped text this guard reads, neither
# near a relocating command, so this adds no hit today and is not claimed to. It is here
# because the first list was drawn from the shapes the orphan recovery happens to use, and
# a guard keyed to one caller's habits is a guard over a population of zero.
test_extraction_sees_the_run_dir_constants() {
  local sample n
  sample="$(mktemp)"
  printf '%s\n' \
    'cp -R "$src" "$wt/$PRIEST_RUN_DIRNAME/$br"' \
    'dest="$wt/${PRIEST_RUN_LAYOUTS[0]}/$br"' \
    'mv "$old" "$dest"' > "$sample"
  n="$(state_writes_in "$sample" | wc -l | tr -d ' ')"
  rm -f "$sample"
  # Two: the cp naming the constant directly, and the mv through the hoisted name.
  [ "$n" -eq 2 ]
}

# THE OTHER RESOLVER, AND THE BUSIER ONE. Over the comment-stripped tree this guard reads,
# `priest_state_path` has ten `bin/` call sites across eight commands to `priest_run_root`'s
# three across two (its substring matches five, but one of those is a `command -v` presence
# check and one is `priest_run_root_of`, a different function) — so a relocation written through the resolver this tree actually
# reaches for would have walked past a guard keyed only to the one the recovery uses.
# (No command takes a `dirname` of it today; the earlier version of this comment said five
# did, which was invented rather than counted.)
test_extraction_sees_the_state_path_resolver() {
  local sample n
  sample="$(mktemp)"
  printf '%s\n' \
    'mv "$(dirname "$(priest_state_path "." "$r")")" "$elsewhere"' \
    'st="$(priest_state_path "." "$r")"' \
    'cp -R "$(dirname "$st")" "$elsewhere"' > "$sample"
  n="$(state_writes_in "$sample" | wc -l | tr -d ' ')"
  rm -f "$sample"
  # Two: the inline mv, and the cp through the hoisted name.
  [ "$n" -eq 2 ]
}

# THE OTHER TWO WAYS A RUN PATH GETS BOUND. `for _layout in "${PRIEST_RUN_LAYOUTS[@]}"` is
# how `bin/priest-gc` itself reaches a layout, and `printf -v` is the third; a guard that
# read only `name=` was blind to the idiom the swept tree already uses.
test_extraction_follows_for_and_printf_bindings() {
  local sample n
  sample="$(mktemp)"
  printf '%s\n' \
    '  for layout in "${PRIEST_RUN_LAYOUTS[@]}"; do' \
    '    mv "$layout" "$elsewhere"' \
    '  done' \
    '  printf -v pdest "%s/x" ".priest/priest-crusher"' \
    '  cp -R "$src" "$pdest"' > "$sample"
  n="$(state_writes_in "$sample" | wc -l | tr -d ' ')"
  rm -f "$sample"
  # Two writes: the mv through the `for` name, the cp through the `printf -v` name.
  [ "$n" -eq 2 ]
}

# AND A READ-ONLY COPY OF ONE FILE IS NOT A RELOCATION. `cp "$plan_file" ~/copy.md` names a
# run path and moves nothing — and `bin/priest-plan-summary` already binds exactly such a
# name, so flagging it would have put a false alarm one line away in a live command. The
# third arm is about DIRECTORY relocations, and a directory copy carries -R, -r or -a.
test_extraction_ignores_a_plain_file_copy() {
  local sample n
  sample="$(mktemp)"
  printf '%s\n' \
    '  plan_file=".priest/priest-crusher/PLAN.md"' \
    '  cp "$plan_file" "$HOME/plan-copy.md"' \
    '  cp -R "$plan_file" "$HOME/whole-run"' > "$sample"
  n="$(state_writes_in "$sample" | wc -l | tr -d ' ')"
  rm -f "$sample"
  # One: the recursive copy. The single-file copy is a read, and reads are not writes.
  [ "$n" -eq 1 ]
}

# AND RECURSIVE MEANS RECURSIVE, however it is spelled. The first version of this arm
# matched only a first option word ENDING in R, r or a — so `cp -Rp`, `cp -Rv` and
# `cp --recursive` all walked past a guard whose own comment said it required a recursive
# copy. A rule stated as a property of the command has to hold for the command's spellings.
test_extraction_reads_every_recursive_cp_spelling() {
  local sample n
  sample="$(mktemp)"
  printf '%s\n' \
    '  cp -Rp "$src" ".priest/priest-crusher/$br"' \
    '  cp -pR "$src" ".priest/priest-crusher/$br"' \
    '  cp -p -R "$src" ".priest/priest-crusher/$br"' \
    '  cp -f --recursive "$src" ".priest/priest-crusher/$br"' \
    '  cp --archive "$src" ".priest/priest-crusher/$br"' \
    '  cp "$src" ".priest/priest-crusher/one-file"' \
    '  cp --preserve=all "$src" ".priest/priest-crusher/one-file"' \
    '  cp --no-clobber "$src" ".priest/priest-crusher/one-file"' > "$sample"
  n="$(state_writes_in "$sample" | wc -l | tr -d ' ')"
  rm -f "$sample"
  # Five recursive spellings caught — including the flag in a LATER word, which the first
  # version of this arm missed. The last three are single-file reads: a bare `cp`, and two
  # long options that merely begin with `-` and contain an `a` or an `r`, which the first
  # version reported as relocations.
  [ "$n" -eq 5 ]
}

test_extraction_follows_hoisted_run_paths() {
  local sample n
  sample="$(mktemp)"
  printf '%s\n' \
    'dest="$(priest_run_root "$newwt")/$branch"' \
    'mkdir -p "$(dirname "$dest")"' \
    'cp -R "$src_dir" "$dest"' > "$sample"
  n="$(state_writes_in "$sample" | wc -l | tr -d ' ')"
  rm -f "$sample"
  # One: the cp. The assignment that named the path is not a write.
  [ "$n" -eq 1 ]
}

# BOTH SPELLINGS OF THE HOIST, because the recovery changed which one it uses. It asked
# the resolver until code review found that `priest_run_root` is a lib/ shell function a
# skill cannot call; it hoists the literal now. Pass one collects a variable assigned from
# EITHER, and this is the half that would have gone unchecked.
test_extraction_follows_a_hoisted_literal() {
  local sample n
  sample="$(mktemp)"
  printf '%s\n' \
    'dest="$newwt/.priest/priest-crusher/$branch"' \
    'mkdir -p "$(dirname "$dest")"' \
    'cp -R "$src_dir" "$dest"' > "$sample"
  n="$(state_writes_in "$sample" | wc -l | tr -d ' ')"
  rm -f "$sample"
  [ "$n" -eq 1 ]
}

# AND THE SWEEP REALLY READS THE TWO COMMANDS THE CRITERION NAMES. The glob covers all of
# bin/, which is right — but a future narrowing would silently drop them, and these two are
# the ones that move runs around: one enumerates them, the other deletes their worktrees.
test_sweep_covers_the_run_movers() {
  # THE GLOB THE SWEEP ITSELF USES, read out of this file and expanded — not a glob this
  # function writes. The first version globbed bin/ on its own and asserted the two names
  # were in the result, which proves those files exist and says nothing about what the
  # sweep reads; narrowing the sweep's loop left it passing.
  local pat expanded missing=""
  pat="$(grep -m1 -oE 'for f in "\$BIN_DIR"/[^ ]+' "${BASH_SOURCE[0]}" | sed 's|.*/||')"
  [ -n "$pat" ] || return 1
  expanded="$(eval "printf '%s\n' \"\$BIN_DIR\"/$pat" 2>/dev/null)"
  for c in priest-run-list priest-gc; do
    printf '%s\n' "$expanded" | grep -qx "$BIN_DIR/$c" || missing="$missing $c"
  done
  [ -z "$missing" ]
}

# A comment mentioning STATE.json must NOT count. Without this the guard fires on
# three existing bins, and a guard that cries wolf gets deleted.
test_extraction_ignores_comments() {
  local sample n
  sample="$(mktemp)"
  printf '%s\n' \
    '# priest-report --state <path>   report one STATE.json directly' \
    '#   `<clone>/.priest/priest-crusher/<branch>/STATE.json`, possibly under a worktree' > "$sample"
  n="$(state_writes_in "$sample" | wc -l | tr -d ' ')"
  rm -f "$sample"
  [ "$n" -eq 0 ]
}

state_writes_in() {
  # Comments stripped FIRST, then matched. Three bins mention STATE.json in
  # prose, and a guard that counted those would fire on every run and be
  # switched off — which is how a real hit would then be missed.
  #
  # The target is matched two ways on purpose: by the variable the current bins
  # use ($STATE_FILE / $state_file), AND by any literal path ending in
  # STATE.json. The variable form alone was the first version of this guard, and
  # it is evadable by renaming one variable — which is precisely the class of
  # near-miss this repo asks every drift test to hold out.
  # A THIRD FORM, and it is the one the orphan recovery uses: a DIRECTORY-level
  # relocation. `cp -R <run dir> <elsewhere>` moves a run's whole state with no STATE.json
  # ever appearing as a target, so neither of the two forms above can see it. Matched by
  # the run layouts and by the resolver that names one, because a command that relocates a
  # run will spell it one of those two ways or it is not naming a run at all.
  local stripped runvars alt svar sfile v
  stripped="$(sed 's/#.*//' "$1")"

  # DECLARED FIRST so pass one can use them. A second copy of this list lived in the pass
  # one grep and went stale the moment the constants were added here — which is the
  # list-in-two-places defect this file has now produced three times.
  # EVERY FORM THIS GUARD KNOWS IS DECLARED ON ONE OF THESE THREE LINES, in the same
  # `name='…'` shape, because the doc-coupling test below reads them out of this source.
  # The STATE.json half used to be spelled inside the pattern and retyped in that test —
  # so a token added to it was undocumented and unnoticed, which is precisely the drift
  # the coupling exists to catch.
  svar='STATE_FILE|state_file'
  sfile='STATE\.json'
  alt='\.priest/priest-crusher|\.priest/crusher|\.crusher|priest_run_root|priest_state_path|PRIEST_RUN_DIRNAME|PRIEST_RUN_LAYOUTS|\$run_dir|\$RUN_DIR'

  # PASS ONE: the names that hold a run path. `dest="$(priest_run_root "$w")/$br"` is the
  # same write as a `cp` naming the layout directly, one line apart — and a guard that only
  # reads the `cp` line is walked past by that refactor. Names are collected, not values: a
  # static sweep cannot evaluate, and does not need to.
  #
  # THREE BINDING FORMS, because a run path does not only arrive by `name=`. `local dest=…`
  # is the same assignment as `dest=…` and `local x=` appears ~143 times in the swept tree;
  # `for _layout in "${PRIEST_RUN_LAYOUTS[@]}"` is how `bin/priest-gc` itself reaches a
  # layout; `printf -v` is the third. A guard keyed to one of the three is a guard over the
  # idioms this tree does not use.
  collect_runvars() {  # collect_runvars <pattern>
    { printf '%s\n' "$stripped" \
        | grep -oE "^[[:space:]]*((local|export|declare|typeset|readonly)[[:space:]]+)?[A-Za-z_][A-Za-z0-9_]*\+?=.*($1)" \
        | sed -E 's/^[[:space:]]*((local|export|declare|typeset|readonly)[[:space:]]+)?([A-Za-z_][A-Za-z0-9_]*)\+?=.*/\3/'
      printf '%s\n' "$stripped" \
        | grep -oE "^[[:space:]]*for[[:space:]]+[A-Za-z_][A-Za-z0-9_]*[[:space:]]+in[[:space:]].*($1)" \
        | sed -E 's/^[[:space:]]*for[[:space:]]+([A-Za-z_][A-Za-z0-9_]*)[[:space:]]+in.*/\1/'
      printf '%s\n' "$stripped" \
        | grep -oE "^[[:space:]]*printf[[:space:]]+-v[[:space:]]+[A-Za-z_][A-Za-z0-9_]*[[:space:]].*($1)" \
        | sed -E 's/.*-v[[:space:]]+([A-Za-z_][A-Za-z0-9_]*)[[:space:]].*/\1/'
    } | sort -u
  }
  # ONE LEVEL, AND THAT IS A CHOICE THE TREE MADE. Following bindings to a fixpoint was
  # tried and reverted: it reached generic names — `TMP`, `DEST`, `ENTRIES` — through chains
  # that touch a run path somewhere, and then atomic `mv "$TMP.n" "$TMP"` lines across
  # `bin/` read as relocations, none of them a write to a run's state. No count is given
  # here: it depends on how the chase is scoped, and the figure first written was never
  # measured on this collector. A guard that cries wolf gets switched off, which this file says at its
  # own head, so the second level stays a stated limit rather than a false alarm.
  runvars="$(collect_runvars "$alt")"
  # ANCHORED AT THE END. Unanchored, a collected `run` matched inside `$runner_log` and
  # reported an innocent line as a write.
  for v in $runvars; do alt="$alt|\\\$$v([^A-Za-z0-9_]|\$)|\\\$\\{$v[^A-Za-z0-9_]"; done

  # `|| true` made every grep failure read as a clean file. The pattern grows with the
  # swept file's own assignments, so a file could enlarge it until grep gave up — and be
  # reported clean by the guard it had just defeated. A guard that cannot answer says so.
  local out rc
  out="$(printf '%s\n' "$stripped" \
    | grep -nE "(cp|mv|tee)[[:space:]][^|&]*(\"\\\$($svar)\"|[^[:space:]\"]*$sfile)|>[[:space:]]*(\"\\\$($svar)\"|\"?[^[:space:]\"]*$sfile)|(cp[[:space:]]+(-[A-Za-z]+[[:space:]]+)*(-[A-Za-z]*[Rra][A-Za-z]*|--recursive|--archive)|mv|rsync)[[:space:]][^|&]*($alt)")"
  rc=$?
  # 0 hits, 1 clean, anything else grep could not answer — which is not clean.
  [ "$rc" -le 1 ] || { echo "0:state_writes_in could not scan $1 (grep exit $rc)"; return 0; }
  [ -n "$out" ] && printf '%s\n' "$out"
  return 0
}

test_no_bin_writes_state() {
  local f hits=""
  while read -r f; do
    if [ -n "$(state_writes_in "$f")" ]; then
      hits="$hits $(basename "$f")"
    fi
  done <<< "$(scanned_files)"
  [ -z "$hits" ] || { echo "files writing STATE.json:$hits" >&2; return 1; }
}

# Every `surface` value any bin writes must be in the decisions schema enum.
# Self-check: the enum must be non-empty and the writer scan must find the one
# legitimate hardcoded surface (priest-shadow's "unparseable").
surfaces_written() {
  # `while read`, not `grep ... $(scanned_files)`. The unquoted form word-splits on
  # $IFS, so a checkout at a path containing a space fed grep filenames that do
  # not exist: the extraction came back empty and the enum comparison below then
  # PASSED, having compared nothing — reporting agreement it never checked, which
  # is the one thing tests/void-floor.test.sh says a drift test must never do.
  # The self-check catches the empty extraction, so it failed loudly rather than
  # silently; it should not have needed to. The other two sweeps already read the
  # list this way.
  local f
  while read -r f; do
    grep -hoE 'surface: *"[a-z-]+"|"surface" *: *"[a-z-]+"' "$f" 2>/dev/null || true
  done <<< "$(scanned_files)" \
    | grep -oE '"[a-z-]+"$' | tr -d '"' | sort -u
}

test_extraction_finds_enum_and_surfaces() {
  local n_enum n_surf
  n_enum="$(jq -r '.properties.surface.enum[]' "$DECISIONS_SCHEMA" | wc -l | tr -d ' ')"
  n_surf="$(surfaces_written | wc -l | tr -d ' ')"
  [ "$n_enum" -gt 10 ] && [ "$n_surf" -ge 1 ]
}

test_written_surfaces_are_in_enum() {
  local enum s bad=""
  enum="$(jq -r '.properties.surface.enum[]' "$DECISIONS_SCHEMA")"
  while read -r s; do
    [ -n "$s" ] || continue
    printf '%s\n' "$enum" | grep -qxF "$s" || bad="$bad $s"
  done <<< "$(surfaces_written)"
  [ -z "$bad" ] || { echo "surfaces written but not in the enum:$bad" >&2; return 1; }
}

# What counts as writing a decisions log. Extracted as a function, and widened,
# because the inline version — `grep -qE '>>[[:space:]]*"?[^"]*decisions\.jsonl'` —
# matched ZERO FILES in the whole repo. Both real writers use a VARIABLE:
#
#   bin/priest-decide   printf '%s\n' "$row" >> "$LOG"
#   bin/priest-shadow   printf '%s\n' "$row" >> "$LOG"
#
# so the guard was vacuous by construction, and a third command appending to the
# corpus would have sailed through. The same file's STATE.json guard already
# matches both the variable form and the literal path, with a comment saying the
# variable form alone "is evadable by renaming it" — that lesson simply was not
# carried across to this one.
#
# THE VARIABLE IS RESOLVED PER FILE, not guessed from a fixed list of names. A
# fixed list is what the first widening tried, and `$LOG` promptly matched
# bin/priest-retro and bin/priest-final-review — where it names retro.jsonl and
# final-review.jsonl, two DIFFERENT stores that exist precisely so a verdict and a
# cause do not ride in the decisions log. A guard that cannot tell those apart
# fires on the design it is meant to protect, which is how a guard gets deleted.
#
# So: find the variables THIS file assigns a value mentioning decisions.jsonl,
# then look for writes to those, or to the literal path. Redirect forms other than
# `>>` are included because the original missed them entirely — a truncating `>`,
# `tee`/`tee -a`, and a `jq … > file` rewrite.
#
# Comments are stripped first: several bins discuss decisions.jsonl at length in
# prose, and a guard that fires on its own rationale is one someone switches off.
decisions_log_vars_in() {
  sed 's/#.*//' "$1" \
    | grep -oE '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*=[^;]*decisions\.jsonl' \
    | sed -E 's/^[[:space:]]*([A-Za-z_][A-Za-z0-9_]*)=.*/\1/' \
    | sort -u
}

decisions_writes_in() {
  local f="$1" v alt=""
  while read -r v; do
    [ -n "$v" ] || continue
    alt="$alt|\\\$\\{?$v\\}?"
  done <<< "$(decisions_log_vars_in "$f")"
  sed 's/#.*//' "$f" \
    | grep -qE "(>>?|\|[[:space:]]*tee([[:space:]]+-a)?)[[:space:]]*\"?([^[:space:]\"]*decisions\\.jsonl$alt)"
}

# The guard on the guard. A pattern that matches nothing reports every file clean,
# which is exactly how the previous version passed for as long as it existed. So
# the two legitimate writers must be POSITIVELY detected before the absence of
# anyone else means anything — and the two same-shaped NON-writers must not be, or
# the widening has simply traded a vacuous guard for a noisy one.
test_decisions_write_pattern_is_live() {
  local f hits=0 false_hits=""
  for f in decide shadow; do
    decisions_writes_in "$REPO_ROOT/bin/priest-$f" && hits=$((hits + 1))
  done
  [ "$hits" -eq 2 ] || { echo "the decisions-write pattern matches only $hits of the 2 known writers — the guard below is vacuous" >&2; return 1; }
  # retro.jsonl and final-review.jsonl are separate stores held in a variable of
  # the same name. Matching them would be a false positive on the design.
  for f in retro final-review; do
    decisions_writes_in "$REPO_ROOT/bin/priest-$f" && false_hits="$false_hits priest-$f"
  done
  [ -z "$false_hits" ] || { echo "the decisions-write pattern fires on a different store:$false_hits" >&2; return 1; }
}

# Only priest-decide and priest-shadow may append to a decisions log. An
# operator action is not a decision made in a human's place: it has no absent
# human and no counterfactual answer to label against, so it cannot enter the
# corpus every published agreement rate is computed over.
test_only_decide_and_shadow_append_decisions() {
  local f base bad=""
  while read -r f; do
    base="$(basename "$f")"
    case "$base" in
      priest-decide|priest-shadow) continue ;;
      # DECLARED EXCEPTION, named rather than pattern-excluded so a second one has
      # to argue with this test. priest-purge REMOVES rows (archive, then rewrite
      # the complement) and appends none, so it adds nothing to the corpus every
      # agreement rate is computed over. That it never appends is asserted
      # separately below rather than assumed here.
      priest-purge) continue ;;
      # DECLARED WRITER, and it had to argue with this test to get here — which is
      # the guard working rather than being worked around.
      #
      # `priest-intervene` is the third mode (VISION V1). It APPENDS, and R49 is
      # what permits it: the rule is not "two commands may write" but "only a
      # decision made in a human's place may enter", and an intervention is
      # exactly that — a counterfactual a person could have answered differently
      # (would you have interrupted this run), which is what makes it scoreable
      # and therefore labellable.
      #
      # Two properties keep it from inflating anything, both held by
      # tests/intervene.test.sh rather than assumed here: it writes under its own
      # `intervention` surface, so no existing class's published rate moves; and
      # it writes at most one row per invocation, refusing before writing when
      # the class is unlicensed or is one of the never-answerable stops.
      priest-intervene) continue ;;
    esac
    if decisions_writes_in "$f"; then
      bad="$bad $base"
    fi
  done <<< "$(scanned_files)"
  [ -z "$bad" ] || { echo "files writing decisions.jsonl:$bad" >&2; return 1; }
}

# The other half of the priest-purge exception. It may rewrite the log; it may not
# grow it. An `>>` here would be a row entering the corpus from a cleanup command.
test_purge_never_appends_a_decision() {
  sed 's/#.*//' "$REPO_ROOT/bin/priest-purge" \
    | grep -qE '(>>|\|[[:space:]]*tee([[:space:]]+-a)?)[[:space:]]*"?([^[:space:]"]*decisions\.jsonl|\$\{?DECISIONS_FILE\}?)' \
    && { echo "bin/priest-purge appends to the decisions log — it may only prune it" >&2; return 1; }
  return 0
}

# The scan list must actually include lib/, or extending it was cosmetic. Asserted
# rather than assumed: this is the guard on the guard.
test_scan_covers_lib() {
  # Both halves named rather than a count: a bare "> 25" drifts every time a
  # command is added or removed, and passes at 26 files even if every one of them
  # is in bin/.
  local n_lib n_bin
  n_lib="$(scanned_files | grep -c '/lib/[^/]*\.sh$')"
  n_bin="$(scanned_files | grep -c '/bin/priest-')"
  scanned_files | grep -q '/lib/priest-lib\.sh$' \
    && [ "$n_lib" -ge 1 ] && [ "$n_bin" -ge 20 ]
}

# ── behavioural guards, against a real run fixture ──────────────────────────

FIXTURE=""
mkfixture() {
  FIXTURE="$(mktemp -d)"
  mkdir -p "$FIXTURE/.priest/priest-crusher/fix/demo"
  cat > "$FIXTURE/.priest/priest-crusher/fix/demo/STATE.json" <<'JSON'
{"branch":"fix/demo","title":"a demo run","phase":"execute",
 "expected_next_action":"continue","iteration":{"fix":1,"review":0},
 "gates":{"code_review":{"reviewed_diff_sha":"abc123","passed":false}}}
JSON
  jq '.phase="review" | .iteration.fix=2' \
    "$FIXTURE/.priest/priest-crusher/fix/demo/STATE.json" > "$FIXTURE/amended.json"
}
rmfixture() { [ -n "$FIXTURE" ] && rm -rf "$FIXTURE"; FIXTURE=""; }

sha_of() { shasum -a 256 "$1" | cut -d' ' -f1; }

# priest-amend must leave STATE.json byte-identical. This is the assertion whose
# absence let a `cp "$AMENDED_FILE" "$STATE_FILE"` sit in a passing suite.
test_amend_does_not_write_state() {
  mkfixture
  local st before after rc
  st="$FIXTURE/.priest/priest-crusher/fix/demo/STATE.json"
  before="$(sha_of "$st")"
  ( cd "$FIXTURE" && PRIEST_CONFIG=/dev/null "$AMEND_BIN" fix/demo "$FIXTURE/amended.json" ) >/dev/null 2>&1
  rc=$?
  after="$(sha_of "$st")"
  local ops_has_row=1
  [ -f "$FIXTURE/.priest/operations.jsonl" ] && \
    grep -q '"op":"amend-directive"' "$FIXTURE/.priest/operations.jsonl" && ops_has_row=0
  local no_decisions=0
  [ -f "$FIXTURE/.priest/decisions.jsonl" ] && no_decisions=1
  rmfixture
  [ "$before" = "$after" ] && [ "$rc" -eq 0 ] && [ "$ops_has_row" -eq 0 ] && [ "$no_decisions" -eq 0 ]
}

# It must also report the fields that changed. A directive that named no fields
# would be useless, and the first version of this diff silently reported none on
# every input because `getpath(.)` rebinds `.` to the object being indexed.
test_amend_names_changed_fields() {
  mkfixture
  local out
  out="$( cd "$FIXTURE" && PRIEST_CONFIG=/dev/null "$AMEND_BIN" fix/demo "$FIXTURE/amended.json" 2>&1 )"
  rmfixture
  printf '%s' "$out" | grep -q 'iteration\.fix' && printf '%s' "$out" | grep -q '^  phase$'
}

# A key with a SPACE and a key with a GLOB CHARACTER. The version of this suite
# that shipped alongside the bug asserted only on `phase` and `iteration.fix`,
# neither of which contains either — so it passed while `printf '%s\n' $CHANGED`
# split "my field" into two field names that do not exist and replaced "star*key"
# with a filename from the working directory. The touched file in the fixture is
# what makes the glob case bite.
test_amend_field_names_survive_spaces_and_globs() {
  local dir out
  dir="$(mktemp -d)"
  mkdir -p "$dir/.priest/priest-crusher/fix/k"
  printf '%s\n' '{"phase":"execute","expected_next_action":"go","my field":1,"star*key":1}' \
    > "$dir/.priest/priest-crusher/fix/k/STATE.json"
  jq '.["my field"]=2 | .["star*key"]=2' "$dir/.priest/priest-crusher/fix/k/STATE.json" > "$dir/am.json"
  # A file the glob would match if expansion were live.
  touch "$dir/starXkey"
  out="$( cd "$dir" && PRIEST_CONFIG=/dev/null "$AMEND_BIN" fix/k "$dir/am.json" 2>&1 )"
  rm -rf "$dir"
  printf '%s' "$out" | grep -qF 'my field' \
    && printf '%s' "$out" | grep -qF 'star*key' \
    && ! printf '%s' "$out" | grep -qF 'starXkey'
}

test_withhold_does_not_write_state() {
  mkfixture
  local st before after rc
  st="$FIXTURE/.priest/priest-crusher/fix/demo/STATE.json"
  before="$(sha_of "$st")"
  ( cd "$FIXTURE" && PRIEST_CONFIG=/dev/null "$WITHHOLD_BIN" fix/demo "holding for a test" ) >/dev/null 2>&1
  rc=$?
  after="$(sha_of "$st")"
  local ops=1
  [ -f "$FIXTURE/.priest/operations.jsonl" ] && \
    grep -q '"op":"withhold"' "$FIXTURE/.priest/operations.jsonl" && ops=0
  local no_decisions=0
  [ -f "$FIXTURE/.priest/decisions.jsonl" ] && no_decisions=1
  rmfixture
  [ "$before" = "$after" ] && [ "$rc" -eq 0 ] && [ "$ops" -eq 0 ] && [ "$no_decisions" -eq 0 ]
}

# The old write put `.withhold` into the run's state. Nothing reads that field —
# not the plugin, not priest — so its absence costs nothing and its presence
# would be the forbidden write returning.
test_withhold_adds_no_state_field() {
  mkfixture
  ( cd "$FIXTURE" && PRIEST_CONFIG=/dev/null "$WITHHOLD_BIN" fix/demo "holding" ) >/dev/null 2>&1
  local has
  has="$(jq -r 'has("withhold")' "$FIXTURE/.priest/priest-crusher/fix/demo/STATE.json")"
  rmfixture
  [ "$has" = "false" ]
}

# priest-reconcile has no implementation. It must exit non-zero and write
# NOTHING — not a decisions row, not an operations row, not a backup file.
test_reconcile_refuses_and_writes_nothing() {
  mkfixture
  local rc st before after
  st="$FIXTURE/.priest/priest-crusher/fix/demo/STATE.json"
  before="$(sha_of "$st")"
  ( cd "$FIXTURE" && PRIEST_CONFIG=/dev/null "$RECONCILE_BIN" fix/demo gate-a </dev/null ) >/dev/null 2>&1
  rc=$?
  after="$(sha_of "$st")"
  local clean=0
  [ -f "$FIXTURE/.priest/decisions.jsonl" ] && clean=1
  [ -f "$FIXTURE/.priest/operations.jsonl" ] && clean=1
  [ "$(find "$FIXTURE/.priest/priest-crusher/fix/demo" -name 'STATE.json.*' | wc -l | tr -d ' ')" -eq 0 ] || clean=1
  rmfixture
  [ "$rc" -ne 0 ] && [ "$before" = "$after" ] && [ "$clean" -eq 0 ]
}

# --dry-run used to exit 0 after printing the steps it "would" take. A preview of
# an unimplemented operation is the same claim in a quieter voice.
test_reconcile_dry_run_also_refuses() {
  mkfixture
  local rc
  ( cd "$FIXTURE" && PRIEST_CONFIG=/dev/null "$RECONCILE_BIN" --dry-run fix/demo gate-a </dev/null ) >/dev/null 2>&1
  rc=$?
  rmfixture
  [ "$rc" -ne 0 ]
}

# ── the operator log ────────────────────────────────────────────────────────

test_operations_rows_match_schema() {
  mkfixture
  ( cd "$FIXTURE" && PRIEST_CONFIG=/dev/null "$WITHHOLD_BIN" fix/demo "schema check" ) >/dev/null 2>&1
  local ok
  # Required fields present, op inside the closed vocabulary, no key the schema
  # does not declare (additionalProperties: false).
  ok="$(jq -s --slurpfile schema "$OPERATIONS_SCHEMA" '
    ($schema[0].properties | keys) as $allowed
    | ($schema[0].required) as $req
    | ($schema[0].properties.op.enum) as $ops
    | all(.[];
        (($req - (to_entries | map(select(.value != null) | .key))) | length == 0)
        and ((keys - $allowed) | length == 0)
        and (.op | IN($ops[]))
        and (.schema == 1))' "$FIXTURE/.priest/operations.jsonl")"
  rmfixture
  [ "$ok" = "true" ]
}

# The op vocabulary is closed at the helper, not at the call site — the same rule
# bin/priest-final-review applies to its verdicts. An out-of-vocabulary op that
# got stored is how the surface enum came to be missing three of its values.
test_unknown_op_is_refused() {
  local out rc
  out="$( cd "$REPO_ROOT" && PRIEST_CONFIG=/dev/null bash -c '
    . lib/priest-lib.sh
    priest_record_operation "fix/x" "not-a-real-op" "because" ' 2>&1 )"
  rc=$?
  [ "$rc" -ne 0 ] && printf '%s' "$out" | grep -q "unknown op"
}

# --- the vocabulary lives in ONE place, and the writer honours all of it ------
#
# The schema's own description says: "Add a value here, to the writer, and to
# tests/lifecycle-skills.test.sh in the same commit." These two tests are the
# third of those three, and they are written to fail if either of the other two
# is skipped — the enum is read FROM the schema and every value in it is
# exercised against the writer, so a value added to the schema alone is caught.
test_every_schema_op_is_accepted_by_the_writer() {
  local ops op rc bad=0
  ops="$(jq -r '.properties.op.enum[]' "$OPERATIONS_SCHEMA")"
  [ -n "$ops" ] || return 1   # self-check: an empty enum would pass vacuously
  mkfixture
  for op in $ops; do
    ( cd "$FIXTURE" && PRIEST_CONFIG=/dev/null bash -c '
        . "'"$REPO_ROOT"'/lib/priest-lib.sh"
        priest_record_operation "fix/demo" "'"$op"'" "vocabulary check" "" "'"$FIXTURE"'"' ) >/dev/null 2>&1
    rc=$?
    [ "$rc" -eq 0 ] || bad=1
  done
  local n
  n="$(grep -c . "$FIXTURE/.priest/operations.jsonl" 2>/dev/null || echo 0)"
  local want
  want="$(printf '%s\n' "$ops" | grep -c .)"
  rmfixture
  [ "$bad" -eq 0 ] && [ "$n" = "$want" ]
}

# The two suggestion ops specifically, because they are the ones Step 12d writes
# and 12d is the step that used to leave no trace at all.
test_suggestion_ops_are_in_the_vocabulary() {
  jq -e '.properties.op.enum | index("suggestion-offered")' "$OPERATIONS_SCHEMA" >/dev/null \
    && jq -e '.properties.op.enum | index("suggestion-applied")' "$OPERATIONS_SCHEMA" >/dev/null
}

# bin/priest-op is the entry point Phase 3 uses. It must refuse an
# out-of-vocabulary op WITHOUT writing, or the closed vocabulary is decorative.
test_priest_op_refuses_out_of_vocabulary() {
  mkfixture
  local rc n
  ( cd "$FIXTURE" && PRIEST_CONFIG=/dev/null "$REPO_ROOT/bin/priest-op" \
      --repo "$FIXTURE" --run fix/demo --op not-a-real-op --reason x ) >/dev/null 2>&1
  rc=$?
  n="$(grep -c . "$FIXTURE/.priest/operations.jsonl" 2>/dev/null || echo 0)"
  rmfixture
  [ "$rc" -ne 0 ] && [ "$n" = "0" ]
}

# And it must refuse a row with no reason — same rule as priest-retro refusing a
# row with no cause (R41): an action recorded with no stated why cannot be
# reviewed later, and the why is the half that decays first.
test_priest_op_requires_a_reason() {
  mkfixture
  local rc n
  ( cd "$FIXTURE" && PRIEST_CONFIG=/dev/null "$REPO_ROOT/bin/priest-op" \
      --repo "$FIXTURE" --run fix/demo --op suggestion-offered ) >/dev/null 2>&1
  rc=$?
  n="$(grep -c . "$FIXTURE/.priest/operations.jsonl" 2>/dev/null || echo 0)"
  rmfixture
  [ "$rc" -ne 0 ] && [ "$n" = "0" ]
}

# A HINT THAT DOES NOT RESOLVE MUST STOP THE WRITE, NOT REDIRECT IT.
#
# `priest_run_repo_root` used to rewrite an unresolvable hint to $PWD, and the
# "an explicit hint outranks CWD" branch then re-tested the REWRITTEN value — so
# `priest-op --repo /does/not/exist` reported "the directory you named: <your
# CWD>" and filed the row in whatever repository the operator was standing in.
# Silent misattribution into another project's audit trail: the exact defect
# class the repo_store anchoring exists to remove, reintroduced by its own fix.
# Found by the Phase-4 review, which reproduced it live.
test_unresolvable_hint_refuses_rather_than_falling_back() {
  mkfixture
  local rc n elsewhere
  elsewhere="$(mktemp -d)"
  ( cd "$elsewhere" && PRIEST_CONFIG=/dev/null "$REPO_ROOT/bin/priest-op" \
      --repo /definitely/does/not/exist/anywhere \
      --run fix/demo --op withhold --reason 'typo repro' ) >/dev/null 2>&1
  rc=$?
  n=0; [ -d "$elsewhere/.priest" ] && n=1
  rm -rf "$elsewhere"
  rmfixture
  # Non-zero exit AND nothing written anywhere near the CWD.
  [ "$rc" -ne 0 ] && [ "$n" = "0" ]
}

# The same at the library level, so the guarantee does not depend on one
# command's argument parsing.
# A CLONE WHOSE OWN ROOT IS NAMED `.priest/priest-crusher` must resolve to itself.
#
# The `.priest/priest-crusher` strip exists to turn a state path
# (`<repo>/.priest/priest-crusher/<branch>/STATE.json`) into `<repo>`. A bare trailing
# `/.priest/priest-crusher` was stripped too, so a clone literally named `.priest/priest-crusher` had its
# PARENT returned — filing operations.jsonl one level up, possibly into an
# unrelated sibling directory. The heuristic meant to prevent misattribution
# caused it. Found by Gate B; no fixture had ever used that directory name.
test_clone_named_dot_crusher_resolves_to_itself() {
  local base got
  base="$(mktemp -d)"
  mkdir -p "$base/outer/.priest/priest-crusher"
  # A REAL clone, `git init`ed. The first version of this test did not, so it
  # only ever exercised the not-a-clone fallback and proved nothing about the
  # git branch — which is the branch that actually resolves this in production.
  # Gate B pointed that out and closed the gap by hand; closing it here means the
  # suite holds it.
  git -C "$base/outer/.priest/priest-crusher" init -q
  got="$( cd "$REPO_ROOT" && bash -c '
    . lib/priest-lib.sh
    priest_run_repo_root "'"$base"'/outer/.priest/priest-crusher"' )"
  rm -rf "$base"
  # Must be the clone itself, not its parent.
  case "$got" in
    */outer/.priest/priest-crusher) return 0 ;;
    *) printf '    resolved to %s, expected .../outer/.priest/priest-crusher\n' "$got" >&2; return 1 ;;
  esac
}

# The nastier shape Gate B found on its second pass: a clone named `.priest/priest-crusher`
# that ALSO has a run dispatched from it, so the state path carries two
# `/.priest/priest-crusher/` components. No choice of `%%` (cut at the first) or `%` (cut at
# the last) is right for both this and a branch named `.priest/priest-crusher` — which is why
# git is now asked before any string surgery happens at all.
test_dot_crusher_clone_with_a_run_in_it() {
  local base got
  base="$(mktemp -d)"
  mkdir -p "$base/outer/.priest/priest-crusher/.priest/priest-crusher/fix/demo"
  git -C "$base/outer/.priest/priest-crusher" init -q
  printf '{}\n' > "$base/outer/.priest/priest-crusher/.priest/priest-crusher/fix/demo/STATE.json"
  got="$( cd "$REPO_ROOT" && bash -c '
    . lib/priest-lib.sh
    priest_run_repo_root "'"$base"'/outer/.priest/priest-crusher/.priest/priest-crusher/fix/demo/STATE.json"' )"
  rm -rf "$base"
  case "$got" in
    */outer/.priest/priest-crusher) return 0 ;;
    *) printf '    resolved to %s, expected .../outer/.priest/priest-crusher\n' "$got" >&2; return 1 ;;
  esac
}

# A NESTED GIT REPO INSIDE A RUN'S HISTORY FOLDER must not capture the answer.
#
# The fix for the case above asked git before stripping `/.priest/priest-crusher/`, and that
# was wrong whenever something inside `.priest/priest-crusher/<branch>/` is itself a repo — a
# scratch clone under `recon/` is exactly the kind of thing that ends up there.
# git answered with the nested repo and the operator log would have landed in an
# unrelated project. Found by Gate B pass 3, self-inflicted by the pass-2 fix.
# The resolution now strips at the LAST `/.priest/priest-crusher/` first, so the run's own
# clone wins.
test_nested_repo_under_crusher_does_not_capture() {
  local base got
  base="$(mktemp -d)"
  mkdir -p "$base/outer/.priest/priest-crusher/fix-demo/recon/scratch-clone/subdir"
  git -C "$base/outer" init -q
  git -C "$base/outer/.priest/priest-crusher/fix-demo/recon/scratch-clone" init -q
  got="$( cd "$REPO_ROOT" && bash -c '
    . lib/priest-lib.sh
    priest_run_repo_root "'"$base"'/outer/.priest/priest-crusher/fix-demo/recon/scratch-clone/subdir"' )"
  rm -rf "$base"
  case "$got" in
    */outer) return 0 ;;
    *) printf '    resolved to %s, expected .../outer (a nested repo captured it)\n' "$got" >&2; return 1 ;;
  esac
}

# AN INHERITED GIT_DIR MUST NOT OVERRIDE THE HINT.
#
# git's precedence puts $GIT_DIR / $GIT_WORK_TREE above `-C`, so an inherited
# GIT_DIR silently redirected every resolution — an explicit, already-validated
# --repo discarded without warning, the row filed in whatever repo the
# environment named, and reported with the same "the clone at" label a correct
# answer uses. Neither the run's clone nor the CWD: a third place.
#
# Found by Gate B pass 4, present since the function was written, and missed by
# four rounds of argument about the string surgery — all of which assumed
# `git -C <path>` reflects <path>.
test_inherited_git_dir_does_not_override_the_hint() {
  local base got
  base="$(mktemp -d)"
  mkdir -p "$base/target" "$base/elsewhere"
  git -C "$base/target" init -q
  git -C "$base/elsewhere" init -q
  got="$( cd "$REPO_ROOT" && GIT_DIR="$base/elsewhere/.git" GIT_WORK_TREE="$base/elsewhere" \
    bash -c '. lib/priest-lib.sh; priest_run_repo_root "'"$base"'/target"' )"
  rm -rf "$base"
  case "$got" in
    */target) return 0 ;;
    *) printf '    resolved to %s, expected .../target (GIT_DIR captured it)\n' "$got" >&2; return 1 ;;
  esac
}

# End to end through the command, since that is where it was reproduced: an
# explicit --repo must win over the environment.
test_priest_op_ignores_an_inherited_git_dir() {
  local base n_target n_elsewhere
  base="$(mktemp -d)"
  mkdir -p "$base/target" "$base/elsewhere"
  git -C "$base/target" init -q
  git -C "$base/elsewhere" init -q
  ( cd "$base" && PRIEST_CONFIG=/dev/null \
      GIT_DIR="$base/elsewhere/.git" GIT_WORK_TREE="$base/elsewhere" \
      "$REPO_ROOT/bin/priest-op" --repo "$base/target" --run fix/demo \
        --op suggestion-offered --reason 'env capture check' ) >/dev/null 2>&1
  n_target=0;    [ -f "$base/target/.priest/operations.jsonl" ] && n_target=1
  n_elsewhere=0; [ -f "$base/elsewhere/.priest/operations.jsonl" ] && n_elsewhere=1
  rm -rf "$base"
  [ "$n_target" = "1" ] && [ "$n_elsewhere" = "0" ]
}

# And the ordinary case must still work from inside the history folder of a real
# clone — the property that makes asking git first correct rather than lucky.
test_state_path_in_a_real_clone_resolves_via_git() {
  local base got
  base="$(mktemp -d)"
  mkdir -p "$base/repo/.priest/priest-crusher/fix/demo"
  git -C "$base/repo" init -q
  printf '{}\n' > "$base/repo/.priest/priest-crusher/fix/demo/STATE.json"
  got="$( cd "$REPO_ROOT" && bash -c '
    . lib/priest-lib.sh
    priest_run_repo_root "'"$base"'/repo/.priest/priest-crusher/fix/demo/STATE.json"' )"
  rm -rf "$base"
  case "$got" in
    */repo) return 0 ;;
    *) printf '    resolved to %s, expected .../repo\n' "$got" >&2; return 1 ;;
  esac
}

# And the strip must still work for the case it exists for.
test_state_path_still_strips_to_the_repo() {
  local base got
  base="$(mktemp -d)"
  mkdir -p "$base/repo/.priest/priest-crusher/fix/demo"
  printf '{}\n' > "$base/repo/.priest/priest-crusher/fix/demo/STATE.json"
  got="$( cd "$REPO_ROOT" && bash -c '
    . lib/priest-lib.sh
    priest_run_repo_root "'"$base"'/repo/.priest/priest-crusher/fix/demo/STATE.json"' )"
  rm -rf "$base"
  case "$got" in
    */repo) return 0 ;;
    *) printf '    resolved to %s, expected .../repo\n' "$got" >&2; return 1 ;;
  esac
}

test_run_repo_root_refuses_an_unresolvable_hint() {
  local rc
  ( cd "$REPO_ROOT" && bash -c '
      . lib/priest-lib.sh
      priest_run_repo_root "/definitely/does/not/exist/anywhere" >/dev/null' ) 2>/dev/null
  rc=$?
  [ "$rc" -ne 0 ]
}

# The row lands in the clone the RUN lives in, not in the process working
# directory. `repo_store` was a bare `.priest` joined to nothing, so the file
# written depended on where the operator was standing — and `cd docs &&
# priest-withhold --list` reported no holds in a clone that had them.
test_operation_lands_in_the_run_clone_not_the_cwd() {
  mkfixture
  local elsewhere n_here n_there
  elsewhere="$(mktemp -d)"
  ( cd "$elsewhere" && PRIEST_CONFIG=/dev/null "$REPO_ROOT/bin/priest-op" \
      --repo "$FIXTURE" --run fix/demo --op suggestion-offered --reason 'anchor check' ) >/dev/null 2>&1
  n_here="$(grep -c . "$FIXTURE/.priest/operations.jsonl" 2>/dev/null || echo 0)"
  n_there=0
  [ -d "$elsewhere/.priest" ] && n_there=1
  rm -rf "$elsewhere"
  rmfixture
  [ "$n_here" = "1" ] && [ "$n_there" = "0" ]
}

# `operator` is $USER or null, never the string "unknown" — an absence wearing a
# value's clothes is the shape bin/priest-send already carries a guard against.
test_operator_absence_is_null() {
  mkfixture
  ( cd "$FIXTURE" && env -u USER PRIEST_CONFIG=/dev/null "$WITHHOLD_BIN" fix/demo "no user" ) >/dev/null 2>&1
  local v
  v="$(jq -r '.operator | if . == null then "null" else . end' "$FIXTURE/.priest/operations.jsonl" | tail -1)"
  rmfixture
  [ "$v" = "null" ]
}

# The operator log must never reach the wire. priest-send reads the decisions
# log, the run envelopes and the issue feed; a fourth store appearing in its
# payload would ship an audit trail of who edited what, keyed to an account name.
test_send_does_not_read_operations() {
  ! grep -q "operations.jsonl" "$BIN_DIR/priest-send"
}

echo "Running lifecycle skills tests..."
echo ""

echo "Existence checks:"
run_test "priest-sustain exists" test_sustain_exists
run_test "priest-withhold exists" test_withhold_exists
run_test "priest-inquest exists" test_inquest_exists
run_test "priest-reconcile exists" test_reconcile_exists
run_test "priest-amend exists" test_amend_exists
run_test "priest-purge exists" test_purge_exists

echo ""
echo "Help text:"
run_test "priest-sustain --help" test_sustain_help
run_test "priest-withhold --help" test_withhold_help
run_test "priest-inquest --help" test_inquest_help
run_test "priest-reconcile --help" test_reconcile_help
run_test "priest-amend --help" test_amend_help
run_test "priest-purge --help" test_purge_help

echo ""
echo "Invariant guards — STATE.json is never written from outside a run:"
run_test "extraction self-check: the pattern finds known-bad writes" test_extraction_finds_state_writes
run_test "extraction self-check: a comment mentioning STATE.json is not a write" test_extraction_ignores_comments
run_test "extraction self-check: a run DIRECTORY relocation is a write too" test_extraction_finds_directory_relocations
run_test "extraction self-check: a hoisted run path is followed" test_extraction_follows_hoisted_run_paths
run_test "extraction self-check: a hoisted literal is followed too" test_extraction_follows_a_hoisted_literal
run_test "extraction self-check: the run-dir constants are seen" test_extraction_sees_the_run_dir_constants
run_test "extraction self-check: the state-path resolver is seen" test_extraction_sees_the_state_path_resolver
run_test "extraction self-check: for/printf -v bindings are followed" test_extraction_follows_for_and_printf_bindings
run_test "extraction self-check: a plain file copy is not a relocation" test_extraction_ignores_a_plain_file_copy
run_test "extraction self-check: every recursive cp spelling is read" test_extraction_reads_every_recursive_cp_spelling
run_test "the sweep says so when it could not scan a file" test_sweep_reports_a_scan_it_could_not_do
run_test "extraction self-check: local/export assignments are seen" test_extraction_sees_declared_assignments
run_test "extraction self-check: a prefixing name does not widen it" test_extraction_does_not_prefix_match
run_test "CLAUDE.md names every form the sweep matches" test_claude_md_names_every_swept_form
run_test "the sweep reads the two commands that move runs around" test_sweep_covers_the_run_movers
run_test "no bin writes a run's STATE.json" test_no_bin_writes_state
run_test "priest-amend leaves STATE.json byte-identical" test_amend_does_not_write_state
run_test "priest-amend names the fields that changed" test_amend_names_changed_fields
run_test "field names survive spaces and glob characters" test_amend_field_names_survive_spaces_and_globs
run_test "priest-withhold leaves STATE.json byte-identical" test_withhold_does_not_write_state
run_test "priest-withhold adds no .withhold field" test_withhold_adds_no_state_field

echo ""
echo "Invariant guards — decisions.jsonl holds only decisions:"
run_test "extraction self-check: enum and writers both non-empty" test_extraction_finds_enum_and_surfaces
run_test "every surface a bin writes is in the schema enum" test_written_surfaces_are_in_enum
run_test "only the declared writers append decisions" test_only_decide_and_shadow_append_decisions
run_test "the sweeps scan lib/ too, not only bin/" test_scan_covers_lib

echo ""
echo "Invariant guards — an unimplemented command reports nothing:"
run_test "priest-reconcile refuses and writes nothing" test_reconcile_refuses_and_writes_nothing
run_test "priest-reconcile --dry-run also refuses" test_reconcile_dry_run_also_refuses

echo ""
echo "The operator log:"
run_test "operations.jsonl rows match the schema" test_operations_rows_match_schema
run_test "an unknown op is refused, not stored" test_unknown_op_is_refused
run_test "every op in the schema enum is accepted by the writer" test_every_schema_op_is_accepted_by_the_writer
run_test "the two suggestion ops are in the vocabulary (12d leaves a trace)" test_suggestion_ops_are_in_the_vocabulary
run_test "priest-op refuses an out-of-vocabulary op and writes nothing" test_priest_op_refuses_out_of_vocabulary
run_test "priest-op refuses a row with no reason" test_priest_op_requires_a_reason
run_test "an operator action lands in the run's clone, not the CWD" test_operation_lands_in_the_run_clone_not_the_cwd
run_test "an unresolvable --repo refuses instead of writing to the CWD" test_unresolvable_hint_refuses_rather_than_falling_back
run_test "priest_run_repo_root returns non-zero on an unresolvable hint" test_run_repo_root_refuses_an_unresolvable_hint
run_test "a clone named .priest/priest-crusher resolves to itself, not its parent" test_clone_named_dot_crusher_resolves_to_itself
run_test "a state path still strips to the repo it lives in" test_state_path_still_strips_to_the_repo
run_test "a .priest/priest-crusher-named clone WITH a run in it resolves to the clone" test_dot_crusher_clone_with_a_run_in_it
run_test "a state path inside a real clone resolves via git, no strip needed" test_state_path_in_a_real_clone_resolves_via_git
run_test "a nested repo under .priest/priest-crusher/ does not capture the answer" test_nested_repo_under_crusher_does_not_capture
run_test "an inherited GIT_DIR does not override the hint" test_inherited_git_dir_does_not_override_the_hint
run_test "priest-op ignores an inherited GIT_DIR" test_priest_op_ignores_an_inherited_git_dir
run_test "absent \$USER records null, not \"unknown\"" test_operator_absence_is_null
run_test "priest-send never reads the operator log" test_send_does_not_read_operations

echo ""
echo "Corpus operations:"
run_test "the decisions-write pattern detects the known writers" test_decisions_write_pattern_is_live
run_test "priest-purge prunes the decisions log but never appends" test_purge_never_appends_a_decision
run_test "priest-inquest --all" test_inquest_all
run_test "priest-inquest reports real corruption" test_inquest_reports_real_corruption
run_test "priest-purge --list" test_purge_list
run_test "priest-purge --dry-run" test_purge_dryrun

echo ""
echo "Results: $pass_count passed, $fail_count failed out of $test_count tests"

if [ $fail_count -gt 0 ]; then
  exit 1
fi
