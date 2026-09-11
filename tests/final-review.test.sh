#!/usr/bin/env bash
# final-review.test.sh — the clauses that make G7 an independent review.
#
# docs/RULES.md names R14 and R15 as enforced here. They used to name
# `skills/priest/SKILL.md` itself, which is not a check — it is the rule restated.
# The properties below are the ones whose removal would leave a review that still
# runs, still reads well, and is no longer independent:
#
#   R14  the reviewer gets the original ask VERBATIM
#   R15  the reviewer never sees this conversation — and never PLAN.md
#   G7   different model · disciplined reviewer · no veto · fires before the work
#        becomes shared, on all three triggers
#
# Plus one drift check: the diff command 2h reads with must stay byte-identical to
# the one the plugin hashes `reviewed_diff_sha` from. If the plugin changes its
# flags, a review reading a different byte-stream would still pass every other
# assertion here while quietly no longer reviewing what the gates covered.
#
# Usage: bash tests/final-review.test.sh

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


# `printf ... | grep -q` is a SIGPIPE race under `set -o pipefail`, and it made
# this suite intermittently red on a PASSING assertion. grep -q exits the moment
# it matches; printf then dies of SIGPIPE (141); pipefail promotes that to the
# pipeline's status, so a found string reports "missing". Observed roughly one
# run in five once SKILL.md grew past ~500 lines. Herestrings have no pipeline
# and no second process to race with.
HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
SKILL="$REPO/skills/priest/SKILL.md"
pass=0; fail=0

ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

[ -f "$SKILL" ] || { echo "FAIL: $SKILL not found"; exit 1; }
SRC="$(cat "$SKILL")"

# The 2h block itself, so a clause satisfied somewhere else in the file does not
# count. sed range: from the 2h heading to the next `## ` (Phase 3).
BLOCK="$(printf '%s' "$SRC" | sed -n '/^### 2h\./,/^## /p')"

# Prose in this file is hard-wrapped and the diff command is continued with a
# trailing backslash, so a phrase that spans a line break is still one phrase.
# Match against a flattened copy — otherwise the test measures where the wrap
# happens to fall, which is not a property worth enforcing.
flatten() { printf '%s' "$1" | tr '\n' ' ' | sed 's/\\ / /g' | tr -s ' '; }
FLAT="$(flatten "$BLOCK")"

has()   { if grep -qiF -- "$1" <<<"$2"; then ok "$3"; else bad "$3 — missing: $1"; fi; }
hasre() { if grep -qiE -- "$1" <<<"$2"; then ok "$3"; else bad "$3 — no match: $1"; fi; }
# The negative form. Added with the Q3 block below, which needs to assert that a
# suppressed rate prints NO percentage — and an absent helper is worse than an
# absent assertion: bash prints "command not found", the assertion never runs, and
# the suite still reports 0 failed. That happened here, once.
hasnt() { if grep -qiF -- "$1" <<<"$2"; then bad "$3 — present: $1"; else ok "$3"; fi; }

# --- the step exists and is reachable -------------------------------------
if [ -n "$BLOCK" ]; then ok "2h exists as its own step"
else bad "2h missing — G7 has no protocol step"; fi

hasre 'run 2h|2h first'  "$SRC" "2c routes landing surfaces into 2h (it is not orphaned)"
has   '(2h)'             "$SRC" "Phase 3 reports the review's verdict"

# --- R14: the ask reaches the reviewer intact -----------------------------
has   'verbatim'         "$FLAT" "R14: the ask is passed verbatim"
hasre 'never your summary|not your summary' \
                         "$FLAT" "R14: a priest-written summary is named and forbidden"
has   'R14'              "$FLAT" "R14: the step cites the rule it implements"

# --- R15: fresh context, and the PLAN.md carve-out ------------------------
has   'never sees this conversation' "$FLAT" "R15: the transcript is withheld"
has   'PLAN.md'                      "$FLAT" "R15: PLAN.md is named as withheld too"
has   'R15'                          "$FLAT" "R15: the step cites the rule it implements"

# PLAN.md matters on its own: a reviewer handed the plan grades the diff against
# the run's own account of its intent, which is Gate A's question, already answered.
hasre 'against the plan instead of against the ask' \
      "$FLAT" "R15: the reason PLAN.md is withheld is stated, not just the rule"

# --- independence mechanics ------------------------------------------------
has   'different model'  "$FLAT" "G7: a different model is required"
has   'subagent'         "$FLAT" "G7: it is spawned, not run inline"
hasre 'never review it inline|do not review it inline' \
                         "$FLAT" "G7: inline review is explicitly forbidden"
has   'code-review'      "$FLAT" "G7: a disciplined reviewer, not an improvised prompt"

# --- no veto ---------------------------------------------------------------
has   'no veto'          "$FLAT" "G7: the review cannot block"
hasre 'policy is still honoured|policy is still honored' \
                         "$FLAT" "G7: a standing push policy is not overridden by a finding"
has   'R24'              "$FLAT" "G7: the finding may not be softened on its way out"

# --- all three triggers, because two of them are the unwatched runs --------
has   'merge-gate'       "$FLAT" "trigger: the merge gate"
has   'push-prompt'      "$FLAT" "trigger: the push prompt"
has   'terminal'         "$FLAT" "trigger: a terminal run that hit neither"
hasre 'once per run'     "$FLAT" "the review runs once, not per surface"

# 20 of 24 real runs have no merge gate. A 2h that fires only there would skip
# exactly the runs with no human in the loop.
hasre 'gates\.merge\.required' "$FLAT" "the no-merge-gate case is named, not assumed away"

# --- read-only ------------------------------------------------------------
has 'Read-only'          "$FLAT" "the diff read is declared read-only"
hasre 'never .git add.|never `git add`' \
                         "$FLAT" "index-mutating reads are forbidden too"

# --- drift: the diff flags must match the plugin's hash command -----------
FLAGS='--no-color --no-ext-diff --no-textconv --no-renames --diff-algorithm=myers --src-prefix=a/ --dst-prefix=b/'
if tr -s ' \n' '  ' <<<"$FLAT" | grep -F -- "$FLAGS" >/dev/null; then
  ok "2h reads the diff with the gate-hash flag set"
else
  bad "2h's diff flags do not match the documented gate-hash flag set"
fi

# Pin against the HOOK, not the prose. `enforce-gates.sh` is what actually
# recomputes the hash and blocks the commit, and the skill's own wording is that
# the documented flags "MUST match those the enforce-gates.sh hook uses verbatim"
# — so the hook is the authority and the docs are the copy.
#
# This assertion first looked only at `skills/priest-crusher/SKILL.md` and went red at
# plugin v0.30.1, when the formula RELOCATED into `references/phase-3-gates.md`
# during the spine/references split. The flags had not moved at all. A drift check
# keyed on which file the prose happens to live in measures the docs' filing
# system; keyed on the hook it measures the thing that would actually make 2h
# review different bytes than the gates covered.
PLUGIN_HOOK="$REPO/../priest-crusher-plugin/hooks/enforce-gates.sh"
if [ -f "$PLUGIN_HOOK" ]; then
  if grep -F -- "$FLAGS" "$PLUGIN_HOOK" >/dev/null 2>&1; then
    ok "drift: the plugin's hook still hashes reviewed_diff_sha with those same flags"
  else
    bad "drift: the plugin hook's reviewed_diff_sha flags moved — 2h would review different bytes than the gates covered"
  fi
  # The documented copy must still agree with the hook somewhere in the spec, or
  # the plugin is telling its own runs to hash differently from what it enforces.
  PLUGIN_SPEC="$REPO/../priest-crusher-plugin/skills/priest-crusher"
  if grep -rF -- "$FLAGS" "$PLUGIN_SPEC" >/dev/null 2>&1; then
    ok "drift: the plugin's spec documents the same flag set as its hook"
  else
    bad "drift: the plugin's spec no longer documents the hook's flag set"
  fi
else
  printf 'skip  drift: sibling priest-crusher-plugin not present\n'
fi

# ==========================================================================
# Q3 — the verdict is RECORDED, and the recording is what makes it countable
#
# 2h produced a verdict long before any of this existed, and USE-CASES §6.2 still
# read "unmeasured — the review is built, the tally is not". The gap was never the
# review; it was that the verdict reached only `priest-send --final-review` as a
# free-text argument, so a run that was never sent contributed nothing and no two
# runs were guaranteed to use the same word. These assertions are about the part
# that closes that: a closed vocabulary, written at the moment the verdict exists.
# ==========================================================================
FR="$REPO/bin/priest-final-review"

# THE REPO KEY IS THE CLONE, NOT THE CHECKOUT THIS FILE LIVES IN.
#
# `--repo` is half of the run identity (repo, run), and the commands under test
# deliberately resolve it to the clone via `--git-common-dir` — every priest-crusher run
# works in its own linked worktree, so resolving to the worktree would make one
# clone look like a dozen repositories. `$REPO` above is the checkout this test
# lives in, which IS the clone only when the suite runs from the main working
# tree. Keying a fixture row or an expectation on it therefore passed there and
# failed from a worktree, and the failure read as the commands being broken
# rather than as this file assuming.
#
# Resolved with git rather than with priest's own resolver, so the expectation is
# independent of the code it checks. Falls back to $REPO outside a repo.
REPO_KEY="$( (cd -P "$REPO" 2>/dev/null && c="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" \
              && [ -n "$c" ] && cd "$c/.." && pwd) || printf '' )"
[ -n "$REPO_KEY" ] || REPO_KEY="$REPO"

# The step must live INSIDE 2h. Written as a Phase-3 step it becomes "do it at the
# end", which is how telemetry became never — the reason Phase 3 had to be made to
# offer `priest-send` at all.
has 'priest-final-review' "$BLOCK" "2h records the verdict, in the step where the verdict exists"
hasre 'delivers|shortfall|unsure' "$FLAT" "2h names the closed vocabulary rather than leaving the wording open"
hasre "reviewer's answer|from the reviewer" "$FLAT" \
      "2h records the reviewer's answer, not the dispatcher's reading of it (R24)"
# The field is worthless unless 2h tells the operator to pass it. judge_model is the
# cautionary case and it is why this assertion exists: that field has been available
# for some time and every judge row on record is still unaudited, so a recorder with
# no instruction beside it is half a fix.
has '--reviewer-model' "$BLOCK" \
    "2h instructs the reviewer model to be recorded, in the step that spawned it"
hasre 'findable|unauditable|unaudited' "$FLAT" \
      "and says what recording buys — a breach made findable, not a clause enforced"

if [ -f "$FR" ]; then
  ok "bin/priest-final-review exists"
  if [ -x "$FR" ]; then ok "and is executable"; else bad "priest-final-review is not executable"; fi

  # usage() prints the header by LINE RANGE, so the bound goes stale every time the
  # header grows — and the failure is silent: --help simply starts rendering source.
  # It shipped that way once, printing `set -uo pipefail` as documentation.
  HELP="$("$FR" --help 2>&1)"
  hasnt 'set -uo pipefail' "$HELP" "--help renders the header only, not the source below it"
  has   '--reviewer-model' "$HELP" "--help documents the reviewer-model flag"
  # The assertion above is keyed to ONE leaked line, so it only catches today's
  # off-by-one: grow the header past its bound and whatever now sits below it
  # leaks instead, silently. This guards the BOUND — the header's last line is
  # the `Exit:` line, so that is where --help must stop.
  if [ "$(printf '%s\n' "$HELP" | grep -c .)" -gt 0 ] &&
     printf '%s\n' "$HELP" | grep -v '^[[:space:]]*$' | tail -1 | grep -q '^Exit:'; then
    ok "--help stops at the header's last line, so the range bound is not stale"
  else
    bad "--help does not end at the Exit: line — the usage() line range is stale: $(printf '%s\n' "$HELP" | grep -v '^[[:space:]]*$' | tail -1)"
  fi

  if command -v jq >/dev/null 2>&1; then
    T3="$(mktemp -d)"
    export PRIEST_FINAL_REVIEW_LOG="$T3/final-review.jsonl"

    # An out-of-vocabulary verdict is REFUSED and nothing is written. A store that
    # accepts an unreadable value has moved the failure from one write to every
    # future read — which is precisely the free-text flag this replaces.
    if "$FR" --repo "$REPO_KEY" --run fix/vocab --verdict maybe-ish >/dev/null 2>&1; then
      bad "an out-of-vocabulary verdict was accepted"
    else
      ok "an out-of-vocabulary verdict is refused"
      if [ ! -s "$PRIEST_FINAL_REVIEW_LOG" ]; then ok "and nothing was appended on the refusal"
      else bad "the refused verdict still wrote a row"; fi
    fi

    "$FR" --repo "$REPO_KEY" --run fix/one --verdict shortfall --note n >/dev/null 2>&1
    if [ "$("$FR" --repo "$REPO_KEY" --run fix/one --show --json 2>/dev/null | jq -r '.verdict')" = "shortfall" ]; then
      ok "a recorded verdict reads back"
    else bad "a recorded verdict did not read back"; fi

    # One row per run: the review runs once per run, so a second verdict is either
    # a re-review or a mistake and the two must not be indistinguishable.
    if "$FR" --repo "$REPO_KEY" --run fix/one --verdict delivers >/dev/null 2>&1; then
      bad "a second verdict for one run was accepted without --replace"
    else ok "a second verdict needs --replace, so a re-review is explicit"; fi

    # --replace supersedes by APPENDING, and the reader takes the last. `first`
    # would ship a retracted verdict; double-counting would inflate the n.
    "$FR" --repo "$REPO_KEY" --run fix/one --verdict delivers --replace >/dev/null 2>&1
    if [ "$("$FR" --repo "$REPO_KEY" --run fix/one --show --json 2>/dev/null | jq -r '.verdict')" = "delivers" ]; then
      ok "--replace supersedes: the newest row wins"
    else bad "--replace did not supersede"; fi
    if [ "$("$FR" --tally --json 2>/dev/null | jq -r '.n')" = "1" ]; then
      ok "and the superseded row is not counted twice"
    else bad "--replace double-counted the run"; fi

    # ------------------------------------------------------------------
    # reviewer_model — G7's independence, recorded rather than asserted
    # ------------------------------------------------------------------
    export PRIEST_FINAL_REVIEW_LOG="$T3/reviewer.jsonl"

    # A row recorded WITHOUT the flag carries an explicit null, not a missing key
    # and not "". "" is truthy in jq and would win a `//` downstream, suppressing
    # the fallback that had the real answer — the same reading the note field gets.
    "$FR" --repo "$REPO_KEY" --run fix/nomodel --verdict delivers >/dev/null 2>&1
    RM="$("$FR" --repo "$REPO_KEY" --run fix/nomodel --show --json 2>/dev/null | jq -r '.reviewer_model')"
    if [ "$RM" = "null" ]; then ok "a verdict recorded with no reviewer carries an explicit null"
    else bad "reviewer_model was $RM, not null, when no model was passed"; fi

    "$FR" --repo "$REPO_KEY" --run fix/model --verdict shortfall --reviewer-model m-1 >/dev/null 2>&1
    if [ "$("$FR" --repo "$REPO_KEY" --run fix/model --show --json 2>/dev/null | jq -r '.reviewer_model')" = "m-1" ]; then
      ok "a recorded reviewer model reads back"
    else bad "the reviewer model did not read back"; fi

    # The null is announced at WRITE time, where the operator who could still fix
    # it is standing. Only at read time is the same shortfall reported to whoever
    # is left. This is the line bin/priest-decide prints for a judge row.
    OUTW="$("$FR" --repo "$REPO_KEY" --run fix/warn --verdict delivers 2>&1)"
    hasre 'unauditable|no reviewer model' "$OUTW" \
          "recording without a reviewer model says so at the moment of the write"

    # --show must not present an unaudited row as if it were checked.
    OUTS="$("$FR" --repo "$REPO_KEY" --run fix/nomodel --show 2>&1)"
    has 'unaudited' "$OUTS" "--show marks a row with no reviewer as unaudited"

    # THE LOAD-BEARING ONE. An unaudited verdict is still a verdict: it counts
    # toward Q3 exactly as an audited one does. Folding it into the numerator, or
    # dropping it from the denominator, computes the G7 negative rate over a
    # silently smaller corpus — R9/R11 arriving by a new route.
    JR="$("$FR" --tally --json 2>/dev/null)"
    if [ "$(jq -r '.n' <<<"$JR")" = "3" ] && [ "$(jq -r '.shortfall' <<<"$JR")" = "1" ]; then
      ok "an unaudited verdict still counts toward Q3 — coverage is not a fourth verdict"
    else bad "the unaudited row moved Q3's arithmetic: $(jq -c '{n,shortfall}' <<<"$JR")"; fi
    if [ "$(jq -r '.unaudited' <<<"$JR")" = "2" ] && [ "$(jq -r '.reviewer_recorded' <<<"$JR")" = "1" ]; then
      ok "and the coverage counts split the same rows the other way"
    else bad "coverage counts wrong: $(jq -c '{reviewer_recorded,unaudited}' <<<"$JR")"; fi

    # A row written BEFORE the field existed has no key at all. It must read as
    # unaudited rather than erroring or counting as recorded — it was no more
    # checkable than a row recorded without one.
    export PRIEST_FINAL_REVIEW_LOG="$T3/legacy.jsonl"
    printf '%s\n' '{"schema":1,"at":"2026-01-01T00:00:00Z","repo":"'"$REPO_KEY"'","run":"fix/old","verdict":"delivers"}' \
      > "$PRIEST_FINAL_REVIEW_LOG"
    JL="$("$FR" --tally --json 2>/dev/null)"
    if [ "$(jq -r '.unaudited' <<<"$JL")" = "1" ] && [ "$(jq -r '.n' <<<"$JL")" = "1" ]; then
      ok "a row predating the field reads as unaudited, and still counts as a verdict"
    else bad "a legacy row was mishandled: $(jq -c '{n,unaudited,reviewer_recorded}' <<<"$JL")"; fi

    # An empty-string reviewer is NOT a recorded one. The flag refuses an empty
    # value and the writer blanks it, so this row cannot be produced by the tool —
    # but the schema types the field `string|null`, and `("" // null) != null` is
    # TRUE in jq, so the obvious null-test counts it as audited. The reader must
    # not depend on the writer having blanked it.
    export PRIEST_FINAL_REVIEW_LOG="$T3/empty-model.jsonl"
    printf '%s\n' '{"schema":1,"at":"2026-01-01T00:00:00Z","repo":"'"$REPO_KEY"'","run":"fix/e","verdict":"delivers","reviewer_model":""}' \
      > "$PRIEST_FINAL_REVIEW_LOG"
    JE="$("$FR" --tally --json 2>/dev/null)"
    if [ "$(jq -r '.unaudited' <<<"$JE")" = "1" ] && [ "$(jq -r '.reviewer_recorded' <<<"$JE")" = "0" ]; then
      ok "an empty-string reviewer counts as unaudited, not as recorded"
    else bad "an empty reviewer_model was counted as recorded: $(jq -c '{reviewer_recorded,unaudited}' <<<"$JE")"; fi

    # And --show must say the SAME thing about that row. One store with two
    # readers disagreeing about one row is worse than either answer alone: a
    # bare `//` does not fire on "", so this printed a blank reviewer while
    # --tally counted the row unaudited.
    OUTE="$("$FR" --repo "$REPO_KEY" --run fix/e --show 2>&1)"
    has 'unaudited' "$OUTE" "--show agrees with --tally that an empty reviewer is unaudited"

    # And the flag itself refuses the empty value that would create such a row.
    if "$FR" --repo "$REPO_KEY" --run fix/empty --verdict delivers --reviewer-model "" >/dev/null 2>&1; then
      bad "--reviewer-model accepted an empty model id"
    else ok "--reviewer-model refuses an empty model id"; fi

    export PRIEST_FINAL_REVIEW_LOG="$T3/reviewer.jsonl"

    # The coverage pair is COUNTS, never a share — at any n. A percentage there
    # would invite the R8 floor and an interval for something that is not an
    # outcome rate, and the tally below n=5 must stay free of any '%'.
    OUTC="$("$FR" --tally 2>&1)"
    has   'unaudited' "$OUTC" "the tally prints the independence coverage"
    hasnt '%'         "$OUTC" "and prints it as counts, with no percentage at n=1"

    export PRIEST_FINAL_REVIEW_LOG="$T3/final-review.jsonl"

    # R8 on the tally, printed as a refusal rather than an omission.
    OUT4="$("$FR" --tally 2>&1)"
    has   'not reported' "$OUT4" "R8: below n=5 the Q3 rate is a printed refusal"
    hasnt '%'            "$OUT4" "R8: and no percentage appears anywhere in that output"

    # n=0 is the honest baseline for a store nobody has written to, and it is NOT a
    # zero rate: 0% would claim every review found the diff delivered.
    export PRIEST_FINAL_REVIEW_LOG="$T3/empty.jsonl"
    OUT0="$("$FR" --tally 2>&1)"
    has 'not reported' "$OUT0" "an empty store reports no rate"
    hasre 'corpus is empty|not a zero rate' "$OUT0" \
          "and says the corpus is empty rather than implying a measured zero"
    if [ "$("$FR" --tally --json 2>/dev/null | jq -r '.rate')" = "null" ]; then
      ok "json: the suppressed rate is null, never 0"
    else bad "json: an empty store emitted a numeric rate"; fi

    # Five verdicts, one shortfall: the rate becomes reportable, and `unsure` is
    # folded into neither side.
    export PRIEST_FINAL_REVIEW_LOG="$T3/five.jsonl"
    for i in 1 2 3; do "$FR" --repo "$REPO_KEY" --run "fix/d$i" --verdict delivers >/dev/null 2>&1; done
    "$FR" --repo "$REPO_KEY" --run fix/s1 --verdict shortfall >/dev/null 2>&1
    "$FR" --repo "$REPO_KEY" --run fix/u1 --verdict unsure    >/dev/null 2>&1
    J5="$("$FR" --tally --json 2>/dev/null)"
    if [ "$(jq -r '.n' <<<"$J5")" = "5" ] && [ "$(jq -r '.shortfall' <<<"$J5")" = "1" ] \
       && [ "$(jq -r '.unsure' <<<"$J5")" = "1" ] && [ "$(jq -r '.rate_reported' <<<"$J5")" = "true" ]; then
      ok "at n=5 the rate is reported, and unsure is counted separately from both sides"
    else bad "the n=5 boundary did not report: $(jq -c '{n,delivers,shortfall,unsure,rate_reported}' <<<"$J5")"; fi
    if [ "$(jq -r '.rate' <<<"$J5")" = "0.2" ]; then
      ok "Q3 is shortfall over verdicts — unsure is in the denominator, not the numerator"
    else bad "Q3's arithmetic folded unsure into a side: rate=$(jq -r '.rate' <<<"$J5")"; fi

    unset PRIEST_FINAL_REVIEW_LOG
    rm -rf "$T3"
  else
    printf 'skip  jq not installed — store behaviour not exercised\n'
  fi
else
  bad "bin/priest-final-review missing — 2h has nothing to record the verdict with"
fi

# The envelope must read the store, or a verdict recorded at 2h never reaches the
# dashboard and the tally is the only place it exists.
SEND="$REPO/bin/priest-send"
if [ -f "$SEND" ]; then
  SENDSRC="$(cat "$SEND")"
  has   'FINAL_REVIEW_LOG' "$SENDSRC" "priest-send reads the verdict store"
  hasre 'flag still wins|flag STILL WINS' "$SENDSRC" \
        "and the flag still wins over the store, so a deliberate override is honoured"
  # Without this the field is local-only and a fleet reading cannot stratify Q3 by
  # whether the review was independently spawned — which is the whole reason it
  # was added rather than left as a caveat in a docs table.
  has 'final_review_reviewer_model' "$SENDSRC" \
      "the envelope ships which model produced the verdict, so Q3 can be stratified"
else
  bad "bin/priest-send missing"
fi

# ── the repo key is the CLONE, written from inside a worktree ────────────────
# THE DEFECT THIS PINS, because it is invisible from the main working tree.
#
# `--repo` is half of the run identity, and the read paths resolve it to the clone
# via --git-common-dir. The WRITE path used `cd && pwd`, which yields an absolute
# PATH — the clone only when you are standing in the main working tree. Every
# priest-crusher run works in its own linked worktree, so a verdict recorded inside a run
# was stored under the worktree key while --show and --tally looked under the
# clone key. The row was there and the reader said "no verdict recorded", which is
# indistinguishable from the review never having happened.
#
# It could not be caught from the main tree, where the two resolutions coincide —
# which is why every assertion above passed while four rows in the real store sat
# keyed to `.claude/worktrees/...` paths and unreadable. So this case does the one
# thing the others cannot: it writes from inside a linked worktree.
#
# Self-contained in a throwaway repo. It must never make a worktree of the repo
# under test — a test that mutates its own checkout's worktree list is a test that
# can strand a developer's tree.
WT_TMP="$(mktemp -d)"
(
  cd "$WT_TMP" || exit 1
  git init -q clone && cd clone || exit 1
  git config user.email t@t && git config user.name t
  git commit -q --allow-empty -m init
  git worktree add -q -b wt-branch ../wt >/dev/null 2>&1
) >/dev/null 2>&1

if [ -d "$WT_TMP/wt" ] && [ -d "$WT_TMP/clone" ]; then
  WT_CLONE="$(cd -P "$WT_TMP/clone" && pwd)"
  export PRIEST_FINAL_REVIEW_LOG="$WT_TMP/wt.jsonl"

  # Written from INSIDE the worktree, spelled `.` — the shape a run uses.
  ( cd "$WT_TMP/wt" && "$FR" --repo . --run fix/wt --verdict delivers --note n ) >/dev/null 2>&1
  wt_key="$(jq -r 'select(.run=="fix/wt") | .repo' "$PRIEST_FINAL_REVIEW_LOG" 2>/dev/null | tail -1)"

  if [ "$wt_key" = "$WT_CLONE" ]; then
    ok "a verdict written from inside a worktree is keyed to the CLONE"
  else
    bad "worktree write keyed to '$wt_key', want the clone '$WT_CLONE' — the write path is not normalising"
  fi

  # And both spellings read it back: the worktree's own path, and the clone's.
  for wt_spelling in "$WT_TMP/wt" "$WT_CLONE"; do
    wt_out="$(cd "$WT_TMP/wt" && "$FR" --repo "$wt_spelling" --run fix/wt --show 2>&1)"
    case "$wt_out" in
      *delivers*) ok "  and reads back with --repo '$(basename "$wt_spelling")'" ;;
      *)          bad "  --show could not find it with --repo '$wt_spelling': $wt_out" ;;
    esac
  done

  unset PRIEST_FINAL_REVIEW_LOG
  ( cd "$WT_TMP/clone" && git worktree remove --force ../wt ) >/dev/null 2>&1
else
  bad "fixture: could not build a clone + linked worktree in $WT_TMP"
fi
rm -rf "$WT_TMP"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
