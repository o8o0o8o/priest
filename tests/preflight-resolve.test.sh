#!/usr/bin/env bash
# preflight-resolve.test.sh — what `priest-preflight --resolve` costs, and what it
# is allowed to say.
#
# WHY THIS SUITE EXISTS, and it is not symmetry with the other preflight file.
# Phase 0's noise problem was addressed five times in prose — a transcript
# contract, a closed vocabulary, a "no waiting line" rule, a subagent boundary,
# and a "no waiting COMMAND either" rule that quoted the sentence a run then
# wrote almost verbatim the next day. Every one of those was held by a grep over
# SKILL.md, and every one was GREEN while a dispatch put eight command blocks,
# two background polls and three waiting lines on the screen. A grep over prose
# cannot fail because a run misbehaved.
#
# What CAN fail is a bound on a real command's real output. That is the whole
# reason the phase was collapsed into one command: `Phase 0 costs one line` is
# now a measurement, the same way tests/preflight-volume.test.sh bounds the
# attach reading at `records + 5`. Group 1 below is that measurement; it is the
# only assertion here that could not have been satisfied by writing a paragraph.
#
# The rest holds the CONTENT contract the skill now reads by name:
#   1. one line, and the flag is real (without it, no clauses);
#   2. every documented clause present, by name;
#   3. ask= — the row logic, in both directions, per row;
#   4. the two halves that are easy to get wrong: an endpoint-less `send`, and a
#      single profile, which is not a choice;
#   5. root= is the real install root, not a plausible-looking path;
#   6. an unreadable enum takes exit 1 and says `unreadable` rather than
#      printing a default that would be indistinguishable from the truth;
#   7. --verbatim still carries every input, including the nine settings the
#      line deliberately does not print.
#
# NOT TESTED, and named rather than left silent: the documented precedence of
# exit 3 over exit 1 needs a drifted contract fixture, which means a fake plugin
# root with a moved field — a fixture this suite does not build. The precedence
# is in bin/priest-preflight's exit block and in SKILL.md; nothing here holds it.
#
# Usage: bash tests/preflight-resolve.test.sh

set -uo pipefail

# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
BIN="$REPO/bin"
PF="$BIN/priest-preflight"

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

# ISOLATION IS $HOME, NOT JUST $PRIEST_CONFIG, and the difference is a real
# resolution level rather than caution. priest_setting_resolve consults FIVE
# sources, and the fifth is `~/.claude/priest/telemetry.json` — kept separate
# because it holds a bearer token — which `$PRIEST_CONFIG` does not shadow. On a
# machine with telemetry configured, `telemetry_endpoint` therefore resolves
# non-empty whatever the fixture says, and the `send` row's endpoint half cannot
# be exercised at all. Overriding $HOME moves every (claude)-rooted path,
# including the profile directory, so the fixture is the whole world.
export HOME="$TMP/home"
unset CLAUDE_CONFIG_DIR
mkdir -p "$HOME/.claude/priest"
PROFILES="$HOME/.claude/priest/profiles"

# AND THE VERSION CACHE MOVES WITH IT, or this suite goes to the network ~25
# times. priest-check-version throttles to one call per 24h against a cache
# under (claude)/priest — which the isolated $HOME empties — so every
# invocation below would take the network path. A pre-warmed cache with a
# current timestamp short-circuits it: measured, that is the difference between
# this file running in seconds and the whole suite timing out at ten minutes.
# It also makes the suite offline-safe, which a test that asserts a command's
# output shape has no business not being.
export PRIEST_VERSION_CACHE="$TMP/version-check"
printf '%s\n0.0.0\n' "$(date +%s)" > "$PRIEST_VERSION_CACHE"

# AND THE DRIFT-REPLAY CACHE, because the --scan check below counts its entries.
# It lives under $TMPDIR, which by default is shared by every suite and every
# session on the machine; another process writing an entry mid-check moved the
# count and failed this file under run-all. TMPDIR is the variable the command
# already reads, so pointing it here isolates both sides of the count.
export TMPDIR="$TMP/tmpdir"
mkdir -p "$TMPDIR"

# AND THE REPO MOVES TOO, which $HOME and $PRIEST_CONFIG together do not cover.
#
# priest_setting_resolve has FOUR levels and the second is `<repo>/.priest.json`
# — per-repo, and ABOVE the config file that $PRIEST_CONFIG stands in for. So
# passing `--repo "$REPO"` handed every assertion below the priest checkout's own
# settings, which outrank the fixture. On a clone carrying
# `{"release":"always","docs_update":"always"}` — an ordinary thing for a
# developer to have set once — the `docs_update=ask` and `release=ask` rows could
# never fire, and this file reported 43/2 while the code was correct.
#
# It passed everywhere it was written and failed on the one checkout that had the
# file, which is the shape this repo's own rules warn about: a green suite that
# depends on what is in somebody's working directory. The fixture repo is an
# EMPTY directory, so level 2 resolves to nothing and the fixture is the whole
# world — the same property the $HOME override buys for levels 3 and 5.
#
# It must not be the real checkout even when that checkout is clean today: the
# next person to run `priest-config set … --repo .` would break this file again,
# and the failure would look like a code defect.
FIXTURE_REPO="$TMP/repo"
mkdir -p "$FIXTURE_REPO"

# The workflow's start-time keys are answered in a GLOBAL crusher settings file for
# every group but the one that tests them, so a "fully resolved" fixture still
# reads ask=none. Group 8 below moves CRUSHER_HOME to an empty root.
export CRUSHER_HOME="$TMP/crusher-home"
mkdir -p "$CRUSHER_HOME/priest-crusher"
printf '{"autonomy":"supervised","landing_model":"pr","unattended_external":false}\n' \
  > "$CRUSHER_HOME/priest-crusher/settings.json"

cfg_write() { printf '%s\n' "$1" > "$TMP/config.json"; }
run() { PRIEST_CONFIG="$TMP/config.json" "$PF" --repo "$FIXTURE_REPO" "$@" 2>/dev/null; }

# --- 0. self-check ----------------------------------------------------------
# A command that cannot run at all makes every assertion below vacuous.
[ -x "$PF" ] || { echo "SKIP: $PF not executable"; exit 77; }
cfg_write '{}'
if base_line="$(run --resolve)" && [ -n "$base_line" ]; then
  ok "self-check: --resolve produced a reading"
else
  bad "self-check: --resolve produced nothing — every assertion below is vacuous"
  printf '\n%d passed, %d failed\n' "$pass" "$fail"; exit 1
fi

# --- 1. THE MEASUREMENT: one line -------------------------------------------
# The claim the whole redesign rests on. Not "the skill says one line" — the
# command's own stdout, counted.
n="$(printf '%s\n' "$base_line" | grep -c .)"
if [ "$n" -eq 1 ]; then
  ok "the resolve reading is exactly one line (got $n)"
else
  bad "the resolve reading is $n lines — Phase 0's one-line contract is broken at the source"
fi

# The flag has to be real. If the clauses appeared without it, every caller that
# just wants the three checks would be paying for the resolution.
plain="$(run)"
case "$plain" in
  *"ask="*|*"root="*) bad "the clauses appear WITHOUT --resolve — the flag governs nothing" ;;
  *)                  ok "without --resolve the line carries no resolution clauses" ;;
esac

# --- 2. every documented clause, by name ------------------------------------
# SKILL.md tells the reader to read these BY NAME rather than by position, so a
# renamed or dropped clause is a broken protocol, not a cosmetic change.
for clause in "verbosity=" "stages=" "stage_proposal=" "workflow=" "profiles=" "ask=" "root="; do
  case "$base_line" in
    *"$clause"*) ok "clause present: $clause" ;;
    *)           bad "clause MISSING: $clause — SKILL.md reads it by name" ;;
  esac
done

# workflow= is the declaration itself, not a copy: Phase 1 invokes the skill this
# names, so a value that drifted from PRIEST_WORKFLOW would start the wrong thing.
_wf_decl="$(bash -c '. "$1/lib/priest-paths.sh" >/dev/null 2>&1; printf %s "$PRIEST_WORKFLOW"' _ "$REPO")"
_wf_line="$(printf '%s' "$base_line" | tr '·' '\n' | sed -n 's/^ *workflow=//p' | sed 's/ *$//')"
if [ -n "$_wf_decl" ] && [ "$_wf_line" = "$_wf_decl" ]; then ok "workflow= carries PRIEST_WORKFLOW ($_wf_line)"
else bad "workflow= reads [$_wf_line], PRIEST_WORKFLOW is [$_wf_decl]"; fi

# The three stage keys are ONE clause. Three separate ones would read as three
# questions in a phase whose output is one line.
case "$base_line" in
  *"stages=lurker:"*",ripper:"*",gleaner:"*) ok "the three stage keys are one clause" ;;
  *) bad "the stage keys are not in the single documented clause shape" ;;
esac

# --- 3. ask= — the row logic, in both directions ----------------------------
# Nothing at `ask` must mean no prompt. This is the common path: a configured
# user's dispatch asks nothing, and "silence is the deliverable" depends on it.
cfg_write '{"lurker":"on","ripper":"on","gleaner":"on","send":"never","apply_suggestions":"never","clarify_route":"here","push":"push","docs_update":"always","release":"always"}'
case "$(run --resolve)" in
  *"ask=none"*) ok "every row resolved reads as ask=none" ;;
  *)            bad "a fully-resolved config does not read ask=none — there would be a prompt with nothing in it" ;;
esac

# THE CLAUSE IS EXTRACTED, NOT PATTERN-MATCHED AGAINST THE WHOLE LINE, and this
# is a defect this file shipped with for one review round. `*"ask="*"$token"*`
# matches the token ANYWHERE after `ask=` — so `unreadable=push`, a clause that
# comes later on the same line, satisfied a "the push row fires" assertion while
# `ask=` did not contain `push` at all. It reported 45 green over a contract it
# was not testing. Parse the clause, then test membership in it.
ask_clause() { # reads the ask= clause of the current fixture's line
  # Splitting on the separator leaves surrounding spaces, so both ends are
  # trimmed: an untrimmed clause makes the LAST row in the list unmatchable,
  # which is a green for every row but one.
  run --resolve | tr '·' '\n' | sed -n 's/^ *ask=//p' | head -1 | sed 's/ *$//'
}
clause_has() { # <clause> <token> — exact membership in a comma list
  case ",$1," in *",$2,"*) return 0 ;; *) return 1 ;; esac
}
check_row() { # <label> <config json> <expected token> <present|absent>
  local label="$1" json="$2" token="$3" want="$4" clause
  cfg_write "$json"
  clause="$(ask_clause)"
  if clause_has "$clause" "$token"; then
    if [ "$want" = present ]; then ok "ask row fires: $label"
    else bad "ask row fires when it must not: $label (ask=$clause)"; fi
  else
    if [ "$want" = absent ]; then ok "ask row correctly silent: $label"
    else bad "ask row does NOT fire: $label (ask=$clause)"; fi
  fi
}

check_row "lurker=ask → stages"        '{"lurker":"ask"}'            "stages"      present
check_row "ripper=ask → stages"        '{"ripper":"ask"}'            "stages"      present
check_row "gleaner=ask → stages"       '{"gleaner":"ask"}'           "stages"      present
check_row "all stages on → no stages"  '{"lurker":"on","ripper":"on","gleaner":"on"}' "stages" absent
check_row "push=ask → push"            '{"push":"ask"}'              "push"        present
check_row "docs_update=ask → docs"     '{"docs_update":"ask"}'       "docs"        present
check_row "release=ask → release"      '{"release":"ask"}'           "release"     present
check_row "apply_suggestions=ask → no 0b row" '{"apply_suggestions":"ask"}' "suggestions" absent

# --- 3b. a SAVED answer closes its row --------------------------------------
# The Phase 0b save form runs the row's own `priest-policy set … --repo <clone>`.
# It is only worth offering if the next preflight actually reads what it wrote, so
# this is the round trip rather than the two halves: the row fires, the save
# command runs exactly as the skill spells it, and the row is gone. The user-level
# config still says `ask` throughout — the repo file is what must win.
cfg_write '{"push":"ask"}'
if clause_has "$(ask_clause)" push; then ok "before the saved push answer, push=ask opens the push row"
else bad "push=ask did not open the push row — the saved push check below is vacuous"; fi
PRIEST_CONFIG="$TMP/config.json" "$BIN/priest-policy" set push push-and-pr --repo "$FIXTURE_REPO" >/dev/null 2>&1
if clause_has "$(ask_clause)" push; then bad "after the saved push answer the push row still fires (ask=$(ask_clause))"
else ok "after the saved push answer, the next --resolve omits push from ask="; fi
# The fixture repo must be EMPTY again for every group below: level 2 outranks the
# config file, and a leftover .priest.json is the exact failure the fixture exists
# to prevent (see the FIXTURE_REPO note above).
rm -f "$FIXTURE_REPO/.priest.json"

# --- 3c. the R65 proposal's off switch ---------------------------------------
# Whether priest PROPOSES is its own reading of the ask, which no command makes, so
# preflight's job is only to carry the switch to it — by name, on the line.
sp_clause() { run --resolve | tr '·' '\n' | sed -n 's/^ *stage_proposal=//p' | head -1 | sed 's/ *$//'; }
cfg_write '{}'
[ "$(sp_clause)" = "on" ] && ok "stage_proposal=on by default" \
  || bad "stage_proposal is not on by default (got: $(sp_clause))"
cfg_write '{"stage_proposal":"off"}'
[ "$(sp_clause)" = "off" ] && ok "stage_proposal=off is reported" \
  || bad "stage_proposal=off is not reported (got: $(sp_clause))"
# The one ask= interaction that can fail. The switch turns off priest's ADDITION; a
# row a stage key opened is the user's own `ask` and must still be asked.
check_row "stage_proposal=off does not close a stage key at ask" \
  '{"stage_proposal":"off","ripper":"ask"}' "stages" present

# --- 4. the two halves that are easy to get wrong ---------------------------
# `send` needs BOTH the key at `ask` and an endpoint. Asking someone whether to
# send telemetry to nowhere is a question with one possible answer. Reachable
# only because $HOME is isolated: the real telemetry.json would set an endpoint
# this fixture cannot clear.
check_row "send=ask, endpoint set"   '{"send":"ask","telemetry_endpoint":"https://example.invalid"}' "send" present
# The endpoint now ships a registry default, and an empty config value falls
# through to it, so "no endpoint" is no longer reachable from config: send=ask
# alone opens the row against the shipped endpoint.
check_row "send=ask, shipped endpoint" '{"send":"ask"}'                                              "send" present

# The profile row needs a CHOICE to exist. Zero profiles cannot be chosen
# between and neither can one — the same vacuous-question defect the priest-ripper
# order gate is bounded away from.
mkdir -p "$PROFILES"
check_row "priest-lurker on, 0 profiles"    '{"lurker":"on"}' "profile" absent
printf '{}\n' > "$PROFILES/one.json"
check_row "priest-lurker on, 1 profile"     '{"lurker":"on"}' "profile" absent
printf '{}\n' > "$PROFILES/two.json"
check_row "priest-lurker on, 2 profiles"    '{"lurker":"on"}' "profile" present
# And priest-lurker being off removes the question entirely: there is nothing to pick a
# profile FOR.
check_row "priest-lurker off, 2 profiles"   '{"lurker":"off"}' "profile" absent

# THE COUNT IS READ, NOT COUNTED, and this is the assertion that caught it.
# `priest-context --profiles --quiet` prints ONE summary line — `2 profile(s):
# a, b` — so an implementation that counts lines reports 1 for every non-empty
# case, which reads as "one profile" and can never open the row. That was the
# first version of bin/priest-preflight.
case "$(run --resolve)" in
  *"profiles=2"*) ok "the profile count is the number the owning command printed" ;;
  *)              bad "the profile count is not 2 with two profiles present — it is being counted, not read" ;;
esac
rm -f "$PROFILES"/*.json

# --- 5. root= is the real install root --------------------------------------
# The clause replaced a four-deep substitution over `command -v priest-shadow`
# that a run put on screen as its first block. A path that merely looks right
# would be worse than the substitution it replaced.
cfg_write '{}'
root="$(run --resolve | tr ' ' '\n' | sed -n 's/^root=//p')"
if [ -n "$root" ] && [ -x "$root/bin/priest-preflight" ]; then
  ok "root= names a directory that really holds bin/priest-preflight"
else
  bad "root= is not a priest install root (got: ${root:-<empty>})"
fi

# --- 6. THE DANGEROUS ONE: a key that cannot be read ------------------------
# A malformed settings file is NOT the way this happens — priest-config falls
# back to defaults and exits 0, which is its own deliberate behaviour. The
# reachable path is `priest-policy get`, which DIES on a value outside its
# vocabulary, and such a value reaches a reader from a hand-edited settings file
# or a PRIEST_POLICY_* variable because `set` refuses it.
#
# `push=merge` is that case and it is the worst one available: `merge` is the
# single value the merge-gate invariant exists to make impossible. The first
# version of --resolve read the failed value as "not ask, therefore resolved",
# dropped the row, and left exit 1 as the only trace — the most dangerous
# setting in the file becoming a silent pass. All three halves are asserted.
cfg_write '{"push":"merge"}'
bad_out="$(run --resolve)"; bad_rc=$?
case "$bad_out" in
  *"unreadable=push"*) ok "an unreadable key is NAMED on the line" ;;
  *)                   bad "the line does not say WHICH key was unreadable (line: $bad_out)" ;;
esac
# AND IT IS NOT A PROMPT ROW. Both wrong answers were shipped before this
# assertion existed: dropping the row entirely (silent pass on the one value
# non-negotiable #1 forbids), then folding it into `ask=` — which SKILL.md's
# policy-surface table forbids outright: "Escalate. Do not fall back to `ask`:
# an unreadable answer is not an unasked question." A row in the one prompt is
# something a human can answer past without ever seeing `merge` in their file.
if clause_has "$(ask_clause)" push; then
  bad "an unreadable key became an ask= row — that is the fallback SKILL.md forbids"
else
  ok "an unreadable key stays out of ask= (it escalates instead)"
fi
if [ "$bad_rc" = "1" ]; then
  ok "an unreadable resolution exits 1 (got $bad_rc)"
else
  bad "an unreadable resolution exited $bad_rc — a failed read reached the caller as clean"
fi

# And the reading stays one line even when it has to report a failure: a
# multi-line error path would break the phase's contract exactly when something
# has gone wrong and the human is about to be asked something.
n_bad="$(printf '%s\n' "$bad_out" | grep -c .)"
if [ "$n_bad" -eq 1 ]; then
  ok "the failure reading is still one line (got $n_bad)"
else
  bad "the failure reading is $n_bad lines — the contract breaks exactly when it matters"
fi

# --- 7. --verbatim keeps every input ----------------------------------------
# The line prints the ANSWER (`ask=`) and not the nine settings that produced
# it. That is only defensible if the inputs are kept where an investigation
# looks; otherwise the judgement is unauditable.
cfg_write '{"lurker":"ask","send":"ask","telemetry_endpoint":"https://example.invalid"}'
run --resolve --verbatim "$TMP/v.txt" >/dev/null
if [ -s "$TMP/v.txt" ]; then
  ok "--verbatim wrote a reading"
  block="$(sed -n '/=== resolution/,$p' "$TMP/v.txt")"
  for k in verbosity lurker ripper gleaner stage_proposal send apply_suggestions push docs_update release telemetry_endpoint profiles root ask; do
    case "$block" in
      *"$k="*) ok "verbatim keeps input: $k" ;;
      *)       bad "verbatim drops input: $k — the line's judgement becomes unauditable" ;;
    esac
  done
  # The inputs the line deliberately omits must be in the file. This is the
  # assertion that makes "only the answer goes on the line" honest rather than
  # a way of quietly dropping values.
  case "$(run --resolve)" in
    *"docs_update="*) bad "the line prints an input it said it would not (docs_update)" ;;
    *)                ok "the line omits the inputs, and the file has them" ;;
  esac
else
  bad "--verbatim wrote nothing with --resolve — the full reading is lost"
fi

# ==========================================================================
# THE REPLAY CACHE — the check must be skippable without becoming skippable.
#
# `priest-contract-drift` is ~90% of a pre-flight's wall time (measured 4.67s of
# 5.14s), and this file pre-flights dozens of times. It now replays a previous
# answer when every input it reads is byte-identical. The danger of any such cache
# is the one this block exists to refuse: that a real drift gets answered from a
# stale entry. So the assertion is not "it is faster" — it is that a MUTATED plugin
# contract is still caught on the very next call.
# ==========================================================================
echo
echo "=== drift replay cache ==="

CACHE_DIR="${TMPDIR:-/tmp}/priest.drift-replay"
SKILL_UNDER_TEST="$REPO/plugins/priest-crusher/skills/priest-crusher/SKILL.md"
SKILL_BACKUP="$(mktemp)"
cp "$SKILL_UNDER_TEST" "$SKILL_BACKUP"
# Restored on EVERY exit path, not just the happy one: a test that mutates a
# tracked file and dies leaves the tree broken for everything after it.
restore_skill() { cp "$SKILL_BACKUP" "$SKILL_UNDER_TEST" 2>/dev/null || true; rm -f "$SKILL_BACKUP"; }
trap restore_skill EXIT

rm -rf "$CACHE_DIR"
cold_out="$(cd "$REPO" && ./bin/priest-contract-drift --quiet 2>&1)"; cold_rc=$?
warm_out="$(cd "$REPO" && ./bin/priest-contract-drift --quiet 2>&1)"; warm_rc=$?

if [ "$cold_out" = "$warm_out" ] && [ "$cold_rc" = "$warm_rc" ]; then
  ok "a replayed answer is byte-identical to the one it replays"
else
  bad "replay differs from the original reading (rc $cold_rc vs $warm_rc)"
fi

# THE ONE THAT MATTERS. Mutate a needle the drift check greps for, and require the
# very next call to report it. If the cache keyed on anything weaker than the
# file's content — a clock, a session id, a path — this is where it shows.
sed -i '' 's/covered_by_acs/covered_by_MUTATED/g' "$SKILL_UNDER_TEST"
mutated_rc=0
(cd "$REPO" && ./bin/priest-contract-drift --quiet >/dev/null 2>&1) || mutated_rc=$?
if [ "$mutated_rc" -eq 3 ]; then
  ok "a mutated plugin contract is caught on the next call, not replayed"
else
  bad "the cache MASKED a real drift (expected rc 3, got $mutated_rc)"
fi

restore_skill
trap - EXIT
restored_rc=0
(cd "$REPO" && ./bin/priest-contract-drift --quiet >/dev/null 2>&1) || restored_rc=$?
if [ "$restored_rc" = "$cold_rc" ]; then
  ok "restoring the contract restores the original verdict"
else
  bad "after restore the verdict is $restored_rc, not the original $cold_rc"
fi

# --scan reads live run state, which is not a function of the cached inputs, so it
# must never be replayed. Asserted on the absence of a NEW cache entry rather than
# on timing, which would be flaky under load.
#
# SELF-CHECKED FIRST, because this assertion is the easiest in the file to make
# vacuous: it compares a count against itself, so if $CACHE_DIR names a directory
# nothing writes to, 0 == 0 passes forever. That is not hypothetical — a rename of
# the cache path left this variable pointing at the dead name, and the assertion
# went on reporting green while the real directory filled up beside it. So prove
# the directory is the live one before trusting what its emptiness means.
(cd "$REPO" && ./bin/priest-contract-drift --quiet >/dev/null 2>&1) || true
if [ -d "$CACHE_DIR" ] && [ "$(ls -1 "$CACHE_DIR" 2>/dev/null | wc -l | tr -d ' ')" -gt 0 ]; then
  ok "the cache directory under test is the one the command actually writes"
else
  bad "CACHE_DIR ($CACHE_DIR) is not where the command writes — the --scan check below is vacuous"
fi
before="$(ls -1 "$CACHE_DIR" 2>/dev/null | wc -l | tr -d ' ')"
(cd "$REPO" && ./bin/priest-contract-drift --scan "$REPO" --quiet >/dev/null 2>&1) || true
after="$(ls -1 "$CACHE_DIR" 2>/dev/null | wc -l | tr -d ' ')"
if [ "$before" = "$after" ]; then
  ok "--scan is never cached (entry count unchanged at $before)"
else
  bad "--scan wrote a cache entry ($before -> $after)"
fi


# --- 8. the workflow's start-time keys --------------------------------------
# t3: Phase 0b is the only settings picker of a dispatched run, so preflight names
# the workflow's unanswered first-run keys in ask= — read from the workflow's own
# reader, inside the clone — and drops each one once it is answered there.
cfg_write '{"push":"hold","docs_update":"skip","release":"skip","apply_suggestions":"never","clarify_route":"forward","lurker":"on","ripper":"on","gleaner":"on"}'
CH_SAVED="$CRUSHER_HOME"
export CRUSHER_HOME="$TMP/crusher-empty"
SETTINGS_SH="$REPO/plugins/priest-crusher/hooks/settings.sh"
clause="$(ask_clause)"
for k in autonomy landing_model unattended_external; do
  clause_has "$clause" "$k" && ok "crusher key: unanswered $k is an ask row" \
    || bad "crusher key: unanswered $k missing from ask= ($clause)"
done
line="$(run --resolve)"
cs="$(printf '%s\n' "$line" | tr '·' '\n' | sed -n 's/^ *crusher_settings=//p' | sed 's/ *$//')"
[ "$cs" = "$SETTINGS_SH" ] && ok "crusher_settings= names the workflow's reader" \
  || bad "crusher_settings= is '$cs', not $SETTINGS_SH"
# clarify_route: `ask` opens the row; a saved value closes it and rides the line.
cfg_write '{"lurker":"on","ripper":"on","gleaner":"on","send":"never","apply_suggestions":"never","clarify_route":"ask","push":"push","docs_update":"always","release":"always"}'
case "$(run --resolve)" in
  *"ask=clarify"*) ok "clarify_route=ask opens the clarify row" ;;
  *)               bad "clarify_route=ask did not open ask=clarify" ;;
esac
cfg_write '{"lurker":"on","ripper":"on","gleaner":"on","send":"never","apply_suggestions":"never","clarify_route":"here","push":"push","docs_update":"always","release":"always"}'
_l="$(run --resolve)"
_a="$(printf '%s' "$_l" | tr '·' '\n' | sed -n 's/^ *ask=//p' | sed 's/ *$//')"
case ",$_a,$_l" in
  *,clarify,*) bad "a saved clarify_route=here still opens the clarify row" ;;
  *"clarify_route=here"*) ok "a saved clarify_route=here is carried on the line and asks nothing" ;;
  *) bad "a saved clarify_route=here is not carried as clarify_route=here" ;;
esac

# Answer one: it leaves ask=, the other two stay — the row set is the reader's.
# Run FROM ANOTHER DIRECTORY, so a preflight that read the reader in its own cwd
# instead of inside --repo would answer for the wrong clone.
(cd "$FIXTURE_REPO" && bash "$SETTINGS_SH" set autonomy supervised >/dev/null)
clause="$(cd "$TMP" && ask_clause)"
clause_has "$clause" autonomy && bad "crusher key: answered autonomy still asked ($clause)" \
  || ok "crusher key: answered autonomy leaves ask="
clause_has "$clause" landing_model && ok "crusher key: landing_model still asked while unanswered" \
  || bad "crusher key: landing_model dropped before it was answered ($clause)"
# Phase 0b's writes: after all three, the workflow has nothing left to ask.
(cd "$FIXTURE_REPO" && bash "$SETTINGS_SH" set landing_model pr >/dev/null \
                    && bash "$SETTINGS_SH" set unattended_external false >/dev/null)
st="$(cd "$FIXTURE_REPO" && bash "$SETTINGS_SH" schema-status)"
[ "$st" = current ] && ok "crusher key: schema-status current after the writes" \
  || bad "crusher key: schema-status is '$st' after the writes"
allp=yes
for k in autonomy landing_model unattended_external; do
  [ "$(cd "$FIXTURE_REPO" && bash "$SETTINGS_SH" present "$k")" = true ] || allp=no
done
[ "$allp" = yes ] && ok "crusher key: present is true for every asked key" \
  || bad "crusher key: a written key does not read as present"
clause="$(ask_clause)"
[ "$clause" = none ] && ok "crusher key: ask=none once every start-time key is answered" \
  || bad "crusher key: ask= is '$clause' after every key was answered"
# No reader resolvable: no rows, and the clause says none.
line="$(PRIEST_PLUGIN_ROOT="$TMP/no-plugin" run --resolve)"
cs="$(printf '%s\n' "$line" | tr '·' '\n' | sed -n 's/^ *crusher_settings=//p' | sed 's/ *$//')"
[ "$cs" = none ] && ok "crusher_settings=none when the workflow does not resolve" \
  || bad "crusher_settings= is '$cs' with no workflow"
export CRUSHER_HOME="$CH_SAVED"

echo
printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
