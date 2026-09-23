#!/usr/bin/env bash
# run-all.sh — every test in this repo, plus the contract drift check.
#
# The drift check is part of the suite on purpose: a classifier that passes its
# fixtures while the plugin has moved underneath it is passing against a contract
# nobody is holding up any more.
#
# TWO suites run here, and the second one used not to. `tests/*.test.sh` is priest's
# own; `plugins/priest-crusher/tests/*.test.sh` is the plugin's, and for a long time nothing
# ran it — a whole corpus written, maintained, and never executed by the thing that
# prints `all suites passed`. That is a worse failure than a red suite, because it reads
# exactly like a green one.
#
# HOW BIG EACH CORPUS IS, THIS RUN, IS PRINTED RATHER THAN WRITTEN HERE. A count in a
# comment is a second copy of something the glob below already knows, and it went stale
# without anyone noticing: this sentence said `34 files` while the directory held 33.
# The `corpus sizes:` line at the top of a run is derived from the same globs
# `suite_files` expands, so it cannot drift from what actually runs.
#
# It costs what it costs: measured at 251s for priest's tests alone and 342s for the
# plugin's, so a full run is around ten minutes. The repo has no CI (see CLAUDE.md), so
# that time is paid by a person who chose to type this command, and the honest trade is
# that a third of the repo's assertions were previously worth nothing.
#
# Usage: bash tests/run-all.sh
#        bash tests/run-all.sh --list    # print the files that WOULD run, run nothing
#
# Exit status, one per printed outcome: 0 `all suites passed`, 1 FAILURES, 77
# INCOMPLETE (every assertion that ran held, but some file skipped and asserted
# nothing). A caller that treats non-zero as "broken" is right about 1 and wrong
# about 77 — 77 means re-run with the missing tool installed.

set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
rc=0

# Both suites, in the order they run. Defined once so `--list` and the runner cannot
# disagree about what the suite covers — a list that is assembled separately from the
# loops is a list that eventually describes a suite nobody runs.
PRIEST_TESTS="$HERE"
PLUGIN_TESTS="$HERE/../plugins/priest-crusher/tests"

suite_files() {
  local t
  for t in "$PRIEST_TESTS"/*.test.sh; do [ -f "$t" ] && printf '%s\n' "$t"; done
  for t in "$PLUGIN_TESTS"/*.test.sh; do [ -f "$t" ] && printf '%s\n' "$t"; done
}

corpus_count() { local t n=0; for t in "$1"/*.test.sh; do [ -f "$t" ] && n=$((n+1)); done; printf '%s' "$n"; }

# NEITHER corpus may be empty, and this is the only check here with an outside reference.
#
# Everything else in this file derives "what should run" from the same glob it is
# checking, so an emptied directory is consistent with itself: `expected_n` is 0, `ran_n`
# is 0, they match, and the suite reports success while running half of what it should.
# That is the original defect — a third of the tests silently not running — reachable
# again by a bad merge, a partial checkout, or an `rm *.test.sh`. The count check below
# cannot see it, and neither can the coverage test, because both ask the filesystem the
# same question twice.
#
# A floor of "more than zero" is the independent fact available without reintroducing the
# hardcoded corpus size AC3 forbids: it does not care whether there are 34 files or 340,
# only that a directory which is supposed to hold tests holds some.
for _dir in "$PRIEST_TESTS" "$PLUGIN_TESTS"; do
  if [ ! -d "$_dir" ]; then
    printf 'run-all.sh: test directory missing: %s\n' "$_dir" >&2
    printf '  The suite covers two corpora and one of them is not here, so a green run\n' >&2
    printf '  would mean less than it appears to. Refusing to run.\n' >&2
    exit 1
  fi
  if [ "$(corpus_count "$_dir")" -eq 0 ]; then
    printf 'run-all.sh: no *.test.sh files in %s\n' "$_dir" >&2
    printf '  An empty corpus is self-consistent — nothing is listed, nothing runs, the\n' >&2
    printf '  counts agree — so nothing else in this runner can notice it. Refusing to run.\n' >&2
    exit 1
  fi
done
unset _dir

# CLOSED, by the outside reference this comment said the repo did not have: GIT'S INDEX.
# `git ls-files` over the two test directories is a committed manifest — not a hardcoded
# count, so AC3's objection does not apply, and not editable away invisibly, because
# removing a file from it is a staged deletion that shows in the diff. That is exactly
# the property the count lacked.
#
# So partial loss is now caught: a tracked test file missing from the working tree is
# named, rather than silently shrinking a glob that agrees with itself. A deliberate
# deletion still passes once it is committed, which is the correct bar — the deletion
# becomes visible in review instead of in a suite that quietly got smaller.
#
# Degrades to a skip outside a git checkout or with no git on PATH, because an
# unavailable manifest is not the same as a clean one (R9/R11).
if command -v git >/dev/null 2>&1 && git -C "$HERE/.." rev-parse --git-dir >/dev/null 2>&1; then
  missing=""
  while IFS= read -r tracked; do
    [ -n "$tracked" ] || continue
    [ -f "$HERE/../$tracked" ] || missing="$missing $(basename "$tracked")"
  done < <(git -C "$HERE/.." ls-files 'tests/*.test.sh' 'plugins/priest-crusher/tests/*.test.sh')
  if [ -n "$missing" ]; then
    printf '\n!! CORPUS: these test files are tracked in git and absent from the tree:\n' >&2
    printf '   %s\n' $missing >&2
    printf '   A suite that lost files is not a suite that passed. Restore them, or\n' >&2
    printf '   commit the deletion so it is visible in a diff rather than in a smaller glob.\n' >&2
    # REFUSES rather than warning, and it sits here rather than at the end for the
    # same reason the corpus floor above does: a run that is already known to cover
    # less than it should must not cost eight minutes before saying so.
    exit 1
  fi
fi

# --list prints and exits BEFORE anything else happens — before the error-log diversion
# below, before any test runs. It existed so `tests/run-all-coverage.test.sh` (deleted) could ask
# the runner what it covers without paying ten minutes to find out; that test is gone, so
# the only caller now is a human. Its contract is unchanged: it changes nothing about a
# bare invocation.
if [ "${1:-}" = "--list" ]; then
  suite_files
  exit 0
fi

# An unrecognised argument is refused rather than ignored, and the reason is the runtime:
# a bare invocation now takes about eight minutes, so `--lst` silently starting a full
# run is a typo that costs a coffee break before revealing itself. Ignoring unknown flags
# is only harmless when the default is cheap.
if [ "$#" -gt 0 ]; then
  printf 'run-all.sh: unknown argument %s\n' "$1" >&2
  printf 'Usage: bash tests/run-all.sh            # run both suites (~8 min)\n' >&2
  printf '       bash tests/run-all.sh --list     # print what would run, run nothing\n' >&2
  exit 2
fi

# The two corpus sizes, derived from the same globs `suite_files` expands rather than
# written into a comment where they go stale — the header above used to say `34 files`
# while the directory held 33.
#
# BELOW `--list`, not above it. `--list` prints the files that would run and nothing
# else, so a size line there would put a non-path into output whose whole contract is
# paths. It is also below the empty-corpus floor, so a zero can never be printed as a
# size: the floor has already refused.
printf 'corpus sizes: %s priest, %s plugin\n' \
  "$(corpus_count "$PRIEST_TESTS")" "$(corpus_count "$PLUGIN_TESTS")"

# --- the error log is an instrument; do not run the suite through it ---------
#
# Every command in bin/ installs an ERR trap that appends a row to
# `error_log` — a real usability signal about which refusals people hit. The
# suite deliberately provokes hundreds of failures (a whole file of them is
# "label must be one of…"), the log is a ROTATING 1000-row window, and it sits
# at that cap on any machine that has been used. So a bare suite run silently
# evicts the oldest real rows and replaces them with fixtures: the instrument
# measures the test suite instead of the user.
#
# Measured before this existed: one full run produced 74 rows, into a log
# already at 1000. Exactly ONE of the 35 test files THERE WERE THEN diverted the
# log for itself — the pattern was there, it was simply never applied suite-wide.
# That 35 is the corpus as it stood at the measurement and is left as history; the
# current sizes are the `corpus sizes:` line a run prints.
#
# THIS IS NO LONGER THE ONLY DIVERSION, and it was not enough on its own. A
# developer running ONE file directly bypasses this block entirely, and a later
# audit of the real log found 798 of its 1000 rows carrying an argv matching
# `tmp|test`: the rotating window had evicted almost every real row. Every test
# file now defaults its own log to /dev/null, and tests/error-capture.test.sh
# sweeps for one that does not. This block still wins where it is set, because
# the per-file default only applies when nothing supplied a value.
#
# A caller-supplied value wins, so a developer debugging the recorder can still
# point this wherever they like.
if [ -z "${PRIEST_ERROR_LOG:-}" ]; then
  PRIEST_ERROR_LOG="$(mktemp -t priest-suite-errors)" || {
    printf 'run-all.sh: could not create a scratch error log; refusing to run the\n' >&2
    printf 'suite through the real one. Set PRIEST_ERROR_LOG yourself.\n' >&2
    exit 1
  }
  trap 'rm -f "$PRIEST_ERROR_LOG"' EXIT
  printf 'error log diverted for this run: %s\n' "$PRIEST_ERROR_LOG"
fi
export PRIEST_ERROR_LOG

# Driven by suite_files() rather than by its own glob, so the set that runs is by
# construction the set `--list` reports. Basenames do not collide between the two
# directories today, so the header stays a bare basename; the banner below is what tells
# a reader of a ten-minute log which suite a failure came from.
expected_n="$(suite_files | grep -c '\.test\.sh$')"
slowest=""
ran_n=0
skipped_n=0
skipped_files=""
prev_dir=""
while IFS= read -r t; do
  d="$(cd "$(dirname "$t")" && pwd)"
  if [ "$d" != "$prev_dir" ]; then
    case "$d" in
      "$HERE") printf '\n########## priest tests ##########\n' ;;
      *)       printf '\n########## priest-crusher plugin tests ##########\n' ;;
    esac
    prev_dir="$d"
  fi
  printf '\n=== %s ===\n' "$(basename "$t")"
  # `</dev/null` is load-bearing, and its absence is not a hypothetical. This loop reads
  # the file list on stdin, and without the redirect each test INHERITS that stdin — so
  # the first test that reads stdin swallows the rest of the list. Measured when this
  # loop was first written: 25 of the 34 plugin files never ran, and the suite printed
  # `all suites passed` with exit 0, because a file that is never reached cannot fail.
  #
  # That is the exact defect this whole change exists to remove, reintroduced by the
  # mechanism removing it. The previous `for`-over-glob had no stdin channel to lose, so
  # switching to a fed loop is what opened it.
  # EXIT 77 IS "SKIPPED", NOT "PASSED", and the distinction is the whole point of this
  # branch. A test that cannot run — no `jq`, no `git`, no `shasum` — used to `exit 0`,
  # which this loop could not tell from a green run: on a machine without jq, 26 files
  # announced SKIP and the suite still printed `all suites passed`. The assertions had
  # not passed. They had not been attempted.
  #
  # 77 rather than 3: this runner already spends 3 on contract drift (further down), and
  # one number with two meanings in one file is how the next reader gets it wrong. 77 is
  # Automake's long-standing skip code, so it is a convention rather than an invention.
  # Per-file wall time, printed on the file's own closing line. A bare invocation runs
  # for minutes, and until this existed the only way to tell a slow file from a hung one
  # was to wait for the whole suite: every file announced itself on entry and nothing
  # announced how long it took. `date +%s` rather than $SECONDS because the arithmetic
  # has to survive `set -u` in a loop that already reassigns its own counters.
  _t0=$(date +%s)
  bash "$t" </dev/null
  _status=$?
  _elapsed=$(( $(date +%s) - _t0 ))
  case $_status in
    0)  _verdict=ok ;;
    77) _verdict=SKIPPED; skipped_n=$((skipped_n+1)); skipped_files="$skipped_files $(basename "$t")" ;;
    *)  _verdict=FAILED; rc=1 ;;
  esac
  printf -- '--- %s: %s in %ss\n' "$(basename "$t")" "$_verdict" "$_elapsed"
  slowest="$slowest$_elapsed $(basename "$t")\n"
  ran_n=$((ran_n+1))
done < <(suite_files)

# The ten slowest files, because "the suite takes ten minutes" is not actionable and
# "run-state.test.sh takes ninety seconds of it" is. Printed always, not only on failure:
# the cost of the suite is a standing fact about it, not an incident.
printf '\nslowest files:\n'
printf -- "$slowest" | sort -rn | head -10 | while read -r secs name; do
  printf '  %5ss  %s\n' "$secs" "$name"
done

# The suite counts what it ran against what it listed, because "all suites passed" is a
# claim about coverage as much as about assertions, and a file that never ran cannot fail.
#
# WHAT THIS CATCHES, stated narrowly because an earlier version of this comment said
# "ANY silent omission, including whatever the next one turns out to be" and that was an
# overclaim: it catches a file that was LISTED and then not RUN — the stdin-swallow class
# above, a stray `continue`, an early `break`. It does NOT catch a file that was never
# listed, because `expected_n` comes from the same list.
#
# The corpus floor at the top of this file covers only the DEGENERATE end of that other
# half: zero files, or a missing directory. **Partial loss is caught by nothing** — not
# by the floor and not by this check. `tests/run-all-coverage.test.sh` (deleted) did not catch it
# either, and has since been deleted.
#
# Measured before that deletion: with a plugin corpus cut to one file, the coverage test
# reported `ok plugin tests: all 1 are covered by the runner` and passed. Inferred from
# the code rather than executed: that this check also stays silent, since `expected_n`
# and `ran_n` are computed from the same glob and so cannot disagree about a file that
# was never in it. The distinction is kept because an earlier version of this comment
# claimed more coverage than it had, and claiming more measurement than was taken is the
# same fault.
#
# Partial loss is caught at the TOP of this file now, against git's index — see the
# corpus checks there. This count check remains for the different failure it does see:
# a file that was listed and then not executed by the loop.
#
# Not delegated to a test file: a test can only check this by running the whole suite,
# which takes minutes, so it would never be written. The runner already has both numbers.
if [ "$ran_n" -ne "$expected_n" ]; then
  printf '\n!! COVERAGE: ran %s of %s test files — %s were listed and never executed.\n' \
    "$ran_n" "$expected_n" "$((expected_n - ran_n))" >&2
  printf '   A file that does not run cannot fail, so this is reported as a FAILURE\n' >&2
  printf '   rather than left to look like a pass.\n' >&2
  rc=1
fi

# --- contract drift ---------------------------------------------------------
#
# Run bare, this check verifies the in-repo copy, exits 0, and prints that the
# LOADED plugin — the one a session actually runs — was not verified: "this is
# not a clean bill of health". A suite that accepts its own disclaimer as a pass
# cannot fail on the drift class that matters most, which is the whole reason
# `--loaded` exists.
#
# So: resolve the loaded plugin the way skills/priest/SKILL.md documents, pass
# `--loaded` when one is there, and say in one line which mode ran either way.
# The mode is reported rather than assumed, because "it passed" means two
# different things here and the difference is invisible otherwise.
#
# TWO variable names are read, and that is a wart with a reason. Everything else in the
# tree — bin/priest-contract-drift, bin/priest-preflight, docs/SETTINGS.md — reads
# $PRIEST_LOADED_PLUGIN_ROOT. This runner read only $PRIEST_LOADED_PLUGIN, so setting the
# documented name still produced BARE mode here. The canonical name now wins, and the
# short one is still honoured because this file has been PRINTING it as the instruction
# to follow: dropping it would break an instruction people were given, to fix a spelling.
loaded=""
cache="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/cache/priest-crusher-plugin/priest-crusher"
if [ -n "${PRIEST_LOADED_PLUGIN_ROOT:-}" ] && [ -d "${PRIEST_LOADED_PLUGIN_ROOT}" ]; then
  loaded="$PRIEST_LOADED_PLUGIN_ROOT"
elif [ -n "${PRIEST_LOADED_PLUGIN:-}" ] && [ -d "${PRIEST_LOADED_PLUGIN}" ]; then
  loaded="$PRIEST_LOADED_PLUGIN"
elif [ -d "$cache" ]; then
  # ANCHORED at both ends, and the `$` is the whole point. Unanchored, this matched
  # `0.41.0.bak-20260902113112` — a BACKUP directory — and the suite then reported
  # `mode: --loaded <that backup>`, which is a stronger claim than anything it ran.
  # A cache holding only backups must resolve to nothing, so the BARE block prints
  # and says so.
  d="$(ls -1 "$cache" 2>/dev/null | grep -E '^[0-9]+\.[0-9]+\.[0-9]+$' \
       | sort -t. -k1,1n -k2,2n -k3,3n | tail -1)"
  [ -n "$d" ] && [ -d "$cache/$d" ] && loaded="$cache/$d"
fi

# LAST, and only if the two above found nothing. The block above knows ONE installed
# layout — `cache/priest-crusher-plugin/priest-crusher/<semver>/` — and on this machine
# that directory holds a single entry named `unknown`, which the semver anchor correctly
# rejects. So a machine with a perfectly good install one directory over reports BARE,
# and the suite declines to check the drift class it exists for.
#
# The probe is by MANIFEST NAME, never by directory name, which is the same rule
# `priest_is_plugin_root` states and for the same reason: every installed plugin carries
# a `plugin.json`, so a name-shaped glob resolves whichever unrelated plugin it reaches
# first and calls it priest-crusher.
#
# IT RESOLVES ONLY WHEN THE ANSWER IS UNAMBIGUOUS, and that is what replaced a list of
# backup-directory names. A backup is a byte copy, so its manifest is identical to the
# original's and no manifest test can separate them; the first attempt skipped backups by
# NAME instead, and three rounds of review found nine shapes it had to learn — `.bak-`,
# then `.old`, `~`, `.backup-`, `.bak2` and an uppercase `.BAK-`, then `copy of …`,
# `… (copy)` and `.disabled`. Every one was a real convention, and the list was still a
# list: it is suffix-anchored, so no entry could ever match a PREFIX marker, and a tenth
# shape was always going to arrive.
#
# So the question changed from "which of these is the backup" to "is there exactly one
# candidate". One is an answer; more than one is a question this script cannot settle,
# and it says so rather than guessing. That also removes the need to ORDER candidates —
# the first attempt took the glob's lexicographic order and would have preferred `0.3.0`
# over `0.41.0`, the same stale-copy defect arriving by a third route.
if [ -z "$loaded" ]; then
  # shellcheck source=../lib/priest-lib.sh
  . "$HERE/../lib/priest-lib.sh"
  # The nested layouts come from the library's own enumerator rather than a second copy
  # of that glob — it already filters by manifest and already sorts by VERSION, which a
  # hand-rolled loop here got wrong. The two shallow layouts are not in it, so they are
  # globbed here and appended.
  _cands="$(priest_plugin_nested_candidates)"
  for _c in "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/plugins/marketplaces/*/ \
            "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/plugins/cache/*/; do
    [ -d "$_c" ] || continue
    _c="${_c%/}"
    priest_is_plugin_root "$_c" || continue
    # `$'\n'` and NOT `$(printf '\n')`: command substitution strips trailing newlines,
    # so the latter is the empty string and the separator silently vanishes. Written
    # that way first, it glued two paths into one line — counted as ONE candidate,
    # resolved, and then `cd -P` failed on a path that was two paths, leaving `loaded`
    # empty with no ambiguity reported and looking exactly like nothing installed.
    #
    # The precondition was exactly this: the loop appending to an already-non-empty
    # `_cands` — filled by the helper above, or by an earlier pass of this same loop, so
    # two shallow candidates alone were enough. The helper's own multi-entry output was
    # never at risk; it writes real newlines and does not pass through this expansion.
    _cands="$_cands${_cands:+$'\n'}$_c"
  done
  # COUNT PHYSICAL DIRECTORIES, not path strings. The two globs are disjoint by depth —
  # `*/` against `*/*/*/` — but that is a fact about directory structure, not about the
  # filesystem: a symlink at the shallow depth pointing into a nested tree makes ONE
  # install reachable by two different strings, and it was then counted as two and
  # refused as ambiguous. `cd -P` resolves each to its physical path and `sort -u`
  # collapses the aliases, so the count means what the reason line says it means.
  # `printf '%s\n'`, not `printf '%s'`: without the trailing newline `read` returns false
  # on the final entry and the loop DROPS it — written that way first, a single candidate
  # became zero and two became one. The `grep -c` and `head -1` below are unaffected
  # because neither needs the last line terminated, which is why only this one reader
  # cares.
  _cands="$(printf '%s\n' "$_cands" | while IFS= read -r _p; do
              [ -n "$_p" ] || continue
              (cd -P "$_p" 2>/dev/null && pwd)
            done | sort -u)"
  _n="$(printf '%s' "$_cands" | grep -c '[^[:space:]]' || true)"
  if [ "$_n" -eq 1 ]; then
    loaded="$(cd -P "$(printf '%s' "$_cands" | head -1)" && pwd)"
  elif [ "$_n" -gt 1 ]; then
    ambiguous_n="$_n"
  fi
  unset _c _cands _n
fi

# The root the FIELD checks will read, which is not necessarily the one resolved
# above. `priest_plugin_root()` returns the pin when set and otherwise falls through
# to the vendored copy, so a `--loaded` root that is neither produces a check about
# a different plugin than the mode line names. Mirrored here for those two cases
# rather than assumed.
checked="${PRIEST_PLUGIN_ROOT:-$(cd "$HERE/../plugins/priest-crusher" 2>/dev/null && pwd)}"

printf '\n=== contract drift ===\n'
if [ -n "$loaded" ]; then
  if [ -z "$checked" ]; then
    # An empty `checked` is a FAILED RESOLUTION, not a root that happens to differ.
    # Routing it through the mismatch template printed "the field checks read  — a
    # DIFFERENT root": a blank where a path should be, which reads as a comparison
    # that was made rather than one that could not be. Say which it was.
    printf 'mode: --loaded %s\n' "$loaded"
    printf '      but the root the field checks read could NOT be resolved here, so\n'
    printf '      whether it matches is unknown. Treat the check below as covering an\n'
    printf '      unidentified root.\n'
  elif [ "$loaded" != "$checked" ]; then
    printf 'mode: --loaded %s\n' "$loaded"
    printf '      but the field checks read %s — a DIFFERENT root.\n' "$checked"
    printf '      Two roots can carry one version, so the version match does not close\n'
    printf '      this. Set PRIEST_PLUGIN_ROOT to the same root to check what ran.\n'
  else
    printf 'mode: --loaded %s (the field checks read this same root)\n' "$loaded"
  fi
  bash "$HERE/../bin/priest-contract-drift" --loaded "$loaded" --scan "$HERE/.."
else
  # The REASON goes above the block, never inside it. Those four lines are what the
  # audit protects and they say what BARE means; this says which of the two ways of
  # arriving at it happened, and an ambiguous machine is the interesting one — it has
  # the plugin installed more than once and this script will not pick for you.
  if [ "${ambiguous_n:-0}" -gt 1 ]; then
    printf 'reason: %s directories carry a priest-crusher manifest, so which one a\n' "$ambiguous_n"
    printf '        session loaded cannot be told apart here. Set PRIEST_LOADED_PLUGIN_ROOT\n'
    printf '        to the one you mean.\n'
  fi
  printf 'mode: BARE — no loaded plugin could be resolved on this machine, so only\n'
  printf '      the vendored copy was checked and only prose was compared to prose.\n'
  printf '      A drift in the plugin a session actually runs would NOT fail here.\n'
  printf '      Set PRIEST_LOADED_PLUGIN=<plugin root> to close that gap.\n'
  bash "$HERE/../bin/priest-contract-drift" --scan "$HERE/.."
fi
status=$?
if [ "$status" -ne 0 ]; then
  if [ "$status" -eq 3 ]; then
    # Drift FAILS the suite. It used to print a note and exit 0, on the reasoning that a
    # drifted contract is not a broken test — but the suite's last line is the only thing
    # most readers see, and `all suites passed` over a drift report says the classifier
    # can be trusted against live runs when the check just said it cannot. A claim the
    # runner cannot stand behind should not be the claim it prints.
    printf '\nDRIFT IS A FAILURE: CONTRACT.md no longer matches the plugin, so the\n'
    printf 'classifier cannot be trusted against live runs. Re-verify CONTRACT.md\n'
    printf 'against the plugin, or correct the plugin, before relying on this suite.\n'
  fi
  rc=1
fi

printf '\n'
# THREE outcomes, not two. `all suites passed` is a claim that every assertion ran and
# held; a run with skips has not earned it, because the skipped files asserted nothing.
# Saying so is the entire point of this branch — the old summary had only pass and fail,
# so a skip had nowhere to go and silently became a pass.
#
# The skipped files are NAMED rather than counted. "26 skipped" tells a reader something
# is missing; the list tells them whether it is the thing they were relying on, and it is
# the difference between a number to shrug at and a fact to act on.
if [ "$rc" -ne 0 ]; then
  printf 'FAILURES\n'
elif [ "$skipped_n" -gt 0 ]; then
  printf 'INCOMPLETE — %s of %s test files were SKIPPED and asserted nothing:\n' \
    "$skipped_n" "$expected_n"
  printf '  %s\n' $skipped_files
  printf '\nThe rest passed. This is NOT `all suites passed`: install the missing tools\n'
  printf 'and re-run before treating this suite as evidence of anything.\n'
  # The SUMMARY said INCOMPLETE and the STATUS used to say 0, so every reader that
  # keys on `$?` rather than on the text saw a green suite — `bin/priest-release`
  # among them, which gated a tag on exactly this call. Three printed outcomes need
  # three statuses or the third one only exists for people.
  #
  # 77, not 1: a caller must be able to tell "assertions failed" from "assertions
  # never ran", because the second is fixed by installing a tool rather than by
  # editing code. It is the same 77 an individual file exits to skip, one level up.
  rc=77
else
  printf 'all suites passed\n'
fi
exit "$rc"
