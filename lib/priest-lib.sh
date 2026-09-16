#!/usr/bin/env bash
# priest-lib.sh — shared helpers. Sourced, never executed.
#
# Everything here is read-only with respect to priest-crusher runs: nothing in this
# file writes inside a run directory.
#
# It touches exactly ONE plugin file, and executes NONE:
#   - hooks/lib/loop-budget.sh   SOURCED, in a subshell, for lb_cap_for_tier
#
# It was two, and the other was executed: the plugin's run-list hook, which
# priest_enumerate_runs shelled into. That enumerator is priest's own
# bin/priest-run-list now, so this file executes no plugin script at all —
# tests/no-silent-invocation.test.sh asserts that set is EMPTY.
#
# Sourcing runs the file's top level, so it is only acceptable because that lib is
# pure function definitions. It is preferred over hardcoding the tier caps because
# the caps are hook-enforced, and a private copy would drift from the authority
# that enforces them.

# THE ACTING CAPS, declared once.
#
# `answer` is the only outcome where priest acts rather than asks, and these two
# numbers are the entire bound on it: a third crash is a real problem rather than
# a flake, and a second loop-budget grant is the dispatcher deciding to keep going
# on its own. They were prose in exactly two places — skills/priest/SKILL.md 2c
# and docs/FLOW.md Step 7 — with no counter, no store and no test, so a resumed
# session started counting from zero and nothing noticed.
#
# Declared HERE rather than inline in the reading, for the same reason this file
# sources the plugin's own lb_cap_for_tier instead of copying the tier caps: a
# private copy drifts from the thing it claims to measure. tests/analyze.test.sh
# binds the two prose sites to this table, so changing one without the others
# fails.
#
# Format: <surface>=<max times priest may answer it in one run>.
PRIEST_SURFACE_CAPS="crash=2 loop-budget-ack=1"

# The cap for one surface, or empty when that surface is uncapped.
priest_surface_cap() {
  local s="$1" pair
  for pair in $PRIEST_SURFACE_CAPS; do
    [ "${pair%%=*}" = "$s" ] && { printf '%s' "${pair#*=}"; return 0; }
  done
  return 1
}

# GIT, ASKED ABOUT A PATH RATHER THAN ABOUT THE AMBIENT ENVIRONMENT.
#
# `git -C <path>` does NOT mean <path> when $GIT_DIR is set: git's own
# precedence puts GIT_DIR and GIT_WORK_TREE above `-C` and above the working
# directory. An inherited GIT_DIR — a leftover from an earlier
# `git --git-dir=… --work-tree=…`, a script that exported and never unset, a
# sourced profile — therefore silently redirects every answer, and priest acts
# on those answers: they decide which clone an operator row is filed in, and
# which `repo` identity is stamped into every decisions.jsonl, retro.jsonl and
# final-review.jsonl row.
#
# Reproduced end to end: an explicit `--repo`, already validated as an existing
# directory, discarded without a warning while the command reported success.
#
# ONE WRAPPER, not a guard sprinkled at each call site. The first fix here did
# it inline at two sites and a sibling sweep then found the same unguarded
# pattern at four more — including bin/priest-decide, the highest-frequency
# ledger writer in the system, whose own comment described itself as a copy of
# the same resolution. A guard that has to be remembered at every call site is
# one that will be forgotten at the next one, which is exactly what had already
# happened. tests/no-silent-invocation.test.sh binds this.
#
# The object-directory pair is cleared too: it does not affect
# `rev-parse --git-common-dir`, but it does affect blame/log/rev-list, which
# bin/priest-rework computes the Q1 reading from.
#
# The variable holds the same clearing as an ARGV PREFIX, for the one call site a
# function cannot serve: `xargs` execs a binary and cannot run a shell function,
# so `xargs -0 priest_git …` fails with "command not found" — caught by
# tests/rework.test.sh the first time this conversion ran. Use
# `xargs -0 $PRIEST_GIT_ENV git …` there. Same list, one definition.
#
# GIT_INDEX_FILE AND THE GIT_CONFIG_* TRIPLET ARE HERE FOR A REASON THAT DID NOT EXIST
# UNTIL bin/priest-gc. Every other caller of this wrapper is read-only — rev-parse, log,
# blame, merge-base, worktree list — and for those an inherited index is harmless. gc's
# WIP commit is the first index-MUTATING call routed through it, and it runs to preserve
# a user's uncommitted work moments before that worktree is deleted. git exports
# GIT_INDEX_FILE to every hook it runs, and this repo's own plugin runs in hook context,
# so the value is not exotic. Inherited, `add -A` stages into the foreign index and the
# commit is built from it: a sparse or partial index produces a commit that does not
# contain the work, reported as preserved, and the tree is then removed.
#
# GIT_CONFIG_COUNT is what activates the KEY_n/VALUE_n pairs, so clearing it disables the
# whole mechanism without needing to enumerate an unbounded set of indexed names; the
# file-level overrides are cleared beside it. Reachable settings include core.hooksPath
# and aliases.
PRIEST_GIT_ENV="env -u GIT_DIR -u GIT_WORK_TREE -u GIT_COMMON_DIR -u GIT_CEILING_DIRECTORIES -u GIT_OBJECT_DIRECTORY -u GIT_ALTERNATE_OBJECT_DIRECTORIES -u GIT_INDEX_FILE -u GIT_CONFIG_COUNT -u GIT_CONFIG_GLOBAL -u GIT_CONFIG_SYSTEM -u GIT_CONFIG_NOSYSTEM"

# `local IFS` IS LOAD-BEARING, and its absence was a silent fail-open rather than a
# style point. `$PRIEST_GIT_ENV` is deliberately unquoted so it splits into the
# `env -u …` words — which means it splits on whatever IFS the CALLER has in force.
#
# The shape that triggers it is one line, and it is a line this codebase writes
# everywhere:
#
#   IFS=$'\t' read -r a b <<< "$(priest_git …)"
#
# bash applies the `IFS=` assignment BEFORE it expands the here-string, so the
# command substitution runs with a tab-only IFS and the whole env prefix stays one
# word. The shell then looks for a command literally named
# `env -u GIT_DIR -u GIT_WORK_TREE …` and returns 127 — and because every call site
# wraps these in `$(… 2>/dev/null)`, the result is not an error. It is an empty
# answer. (A bare `IFS=$'\t' read` in a `while` HEADER does not leak into the body;
# that much is bash-correct, and a regression test written against that shape passes
# without this line. tests/lib-guards.test.sh uses the here-string.)
#
# Observed the moment `priest_landed_commits` moved here and picked up the guard:
# three runs sitting on the default branch reported as never-landed, which reads as
# "nothing to measure" rather than as "the lookup failed".
priest_git() {
  local IFS=$' \t\n'
  $PRIEST_GIT_ENV git "$@"
}

# EVERY CHECKOUT OF PRIEST ON THIS MACHINE, one per line, physical paths, deduped.
#
# Two commands need this list and they must not compute it separately:
# `priest-migrate-stores` acts on it, and `priest-config show` advises about it.
# They were written apart, and the advisory checked two locations while the tool
# checked four — so a legacy ledger sitting in a linked WORKTREE was silently
# absent from the notice while the tool would have found and merged it. Silence
# exactly where the tool would act.
#
# That is the fourth time in one change that two pieces of this codebase
# disagreed about the same fact, and the third that the narrower half was an
# advisory. Hence one function: a fifth divergence has to be introduced
# deliberately rather than by forgetting.
#
# A candidate counts only if it carries `lib/priest-lib.sh` — a stray
# decisions.jsonl in an unrelated directory is not a priest checkout.
priest_checkout_candidates() {
  local d seen="" code
  code="$(priest_repo_root)"
  {
    printf '%s\n' "$code"
    printf '%s\n' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/priest/src"
    # A linked worktree is a checkout too, and has been keeping its own ledger
    # since the day it was created.
    # `sed`, taking EVERYTHING after the prefix — not `awk '{print $2}'`.
    #
    # `git worktree list --porcelain` prints the path raw and unescaped, so a
    # second-field extraction truncates at the first space. The fragment then
    # fails the `[ -d ]` filter below and is dropped in silence: no error, no
    # warning, just absent. A worktree under `~/My Projects/` — an entirely
    # ordinary name — would therefore be invisible to BOTH consumers of this
    # list at once, which is precisely the failure this function was written to
    # eliminate, reintroduced by the extraction inside it. Found by Gate B.
    priest_git -C "$code" worktree list --porcelain 2>/dev/null \
      | sed -n 's/^worktree //p'
  } | while IFS= read -r d; do
        [ -n "$d" ] || continue
        [ -d "$d" ] || continue
        d="$(cd -P "$d" 2>/dev/null && pwd)" || continue
        [ -f "$d/lib/priest-lib.sh" ] || continue
        case ":$seen:" in *":$d:"*) continue ;; esac
        seen="$seen:$d"
        printf '%s\n' "$d"
      done
}

# A path with $HOME collapsed to `~`, for printing only. Never for resolving:
# the shortened form is display text, and feeding it back to a command would
# depend on the reader's shell expanding it.
priest_short() {
  case "$1" in
    "$HOME"/*) printf '~%s' "${1#"$HOME"}" ;;
    *)         printf '%s' "$1" ;;
  esac
}

# WHERE THE CODE IS. Resolves from this library's own path, which is correct for
# everything that ships WITH the code — VERSION, lib/, plugins/ — and wrong
# for everything the code WRITES. Keep the two apart; see priest_store_root below.
priest_repo_root() {
  cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd
}

# WHERE THE DATA IS. One location per machine, whichever checkout of priest is
# executing.
#
# The three cross-repo ledgers used to default to `(repo)/…`, resolved through
# priest_repo_root() — so they followed the CODE. priest is checked out in more
# than one place on a normal machine (an install under ~/.claude, a dev clone, a
# linked worktree per dispatched run), and each checkout therefore kept a
# SEPARATE corpus while every reading claimed to be over "the" corpus. Measured
# before this changed: 25 decisions over 10 surface classes in the dev clone, 7
# over 5 in the install, zero rows in common, and `--stats` — which opens
# ROADMAP Step 1's exit gate — reading whichever half it was launched from.
#
# A git-common-dir resolution would have healed the worktree split only, leaving
# the install and the clone as two corpora that can never be added up. The
# corpus is per-MACHINE, not per-checkout, so the path is too.
#
# This is also the shape the registry already uses for every other durable file
# priest owns: corpus, ledger, profile_dir, version_cache and error_log all
# default under (claude)/priest. These three were the exception, not the rule.
#
# NOT for `repo_store`. That one is deliberately repo-local — it holds operator
# actions against runs in one clone, carries that clone's branch names, and is
# gitignored there for exactly that reason. It is anchored to the run's own
# clone instead; see priest_run_repo_root.
priest_store_root() {
  printf '%s/priest' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
}

# The on-disk run root, named in ONE place on priest's side.
#
# A run's state lives at `<worktree>/.priest/priest-crusher/<branch>/STATE.json`. It used
# to live at `<worktree>/.crusher/<branch>/`, and the move happened because
# `priest-crusher` is part of `priest` and is never distributed alone — one gitignored
# directory holds both halves instead of two that have to be kept in sync.
#
# THE OLDER LAYOUTS ARE FOR RUNS ALREADY ON DISK, not supported second and third
# layouts. A clone holding an older root and not the current one still resolves to
# the old root, so a run in flight across a move stays readable; once the current
# root exists it wins. Sixteen `bin/` commands used to spell the literal themselves
# (docs/VISION.md V3a) — new callers use this.
#
# TWO MOVES ARE RECORDED HERE, NOT ONE, and the list is ordered newest first:
#
#   .crusher/               the original
#   .priest/crusher/        the workflow is part of priest and is never shipped
#                           alone, so one gitignored directory holds both halves
#   .priest/priest-crusher/ every shipped skill took the `priest-` prefix, and
#                           this segment names the plugin
#
# A LIST RATHER THAN A SECOND SCALAR, and that is the load-bearing choice. The
# previous shape was `PRIEST_RUN_DIRNAME` plus `PRIEST_LEGACY_RUN_DIRNAME`, which
# made every enumerating caller spell a two-clause `-path A -o -path B` by hand —
# four of them did. A third layout under that shape is a third clause in four
# places, and the one that gets forgotten does not error: it silently enumerates
# a smaller population, which is the exact failure `priest_run_state_files` below
# already documents having been bitten by. Callers iterate the list instead.
#
# NOTHING MIGRATES A RUN. A run in flight finishes where it started — moving its
# directory from outside is the write L3 forbids, wearing a tidy-up's clothes.
#
# The premise is the first clause, and an ORPHAN lacks it: its worktree is gone, so
# "where it started" no longer exists. Giving a run back the worktree it lost is a
# different act from moving a live one out from under itself, and the two are told apart
# by whether the original is still there. skills/priest-resume/SKILL.md carries the
# recovery and states the same distinction at the step; tests/lifecycle-skills.test.sh
# sweeps bin/ and lib/ for a relocation in either case, so a COMMAND that did it is caught
# regardless of which case it thought it was in — in the shapes that sweep knows. It reads
# a path hoisted one level — through an assignment, a `for … in` header or `printf -v` —
# and requires a recursive `cp`. A second level of hoisting, a second assignment sharing
# one `local`, a path arriving through `while read`, or a plain single-file `cp` out of a
# run all walk past it. One level is deliberate: chasing bindings to a fixpoint reached
# generic names and reported atomic `mv "$TMP.n" "$TMP"` lines across bin/ as relocations.
# The price is real and stated in CLAUDE.md: priest-gc's own stash-aside is the one
# relocation in this tree the guard cannot see — and it is `while read`, not depth, that
# hides it, so chasing bindings further would not have found it either.
PRIEST_RUN_LAYOUTS=(".priest/priest-crusher" ".priest/crusher" ".crusher")
# Where a NEW run's state goes: the head of the list, never a separate constant
# that could disagree with it.
PRIEST_RUN_DIRNAME="${PRIEST_RUN_LAYOUTS[0]}"

# priest_run_root [base_dir]
#   Echoes the run root for that worktree — the first layout that EXISTS, else the
#   current one. Creates nothing.
priest_run_root() {
  local d="${1:-$PWD}" layout
  for layout in "${PRIEST_RUN_LAYOUTS[@]}"; do
    [ -d "$d/$layout" ] && { printf '%s/%s\n' "$d" "$layout"; return 0; }
  done
  printf '%s/%s\n' "$d" "$PRIEST_RUN_DIRNAME"
}

# priest_state_path <base_dir> <run_id>
#   Echoes the STATE.json path for a run under that worktree, preferring one that
#   EXISTS so a legacy run is found even once the new root has been created for
#   something else. Echoes the new-root path when neither exists.
priest_state_path() {
  local d="${1:-$PWD}" rid="${2:-}" layout
  for layout in "${PRIEST_RUN_LAYOUTS[@]}"; do
    [ -f "$d/$layout/$rid/STATE.json" ] \
      && { printf '%s/%s/%s/STATE.json\n' "$d" "$layout" "$rid"; return 0; }
  done
  printf '%s/%s/%s/STATE.json\n' "$d" "$PRIEST_RUN_DIRNAME" "$rid"
}

# priest_outcomes_ledger <clone>
#   Echoes the clone-wide run-outcome ledger, the first layout that HOLDS one,
#   else the current layout's path. Creates nothing.
#
#   ITERATES THE LIST FOR THE REASON THE LIST EXISTS. The ledger is written by
#   `hooks/record-outcome.sh` beside the run roots, so it moved with them — and a
#   reader that spelled one layout would silently read an empty corpus on a clone
#   whose runs predate the rename, which is indistinguishable from a clone that
#   has completed no runs. That is the same silent-smaller-population failure
#   `priest_run_state_files` documents, arriving through the reader instead of
#   the enumerator.
#
#   CLONE-WIDE, NEVER PER-WORKTREE: surviving the per-run worktree it describes is
#   the ledger's entire purpose, so callers must pass the MAIN working tree.
priest_outcomes_ledger() {
  local d="${1:-$PWD}" layout
  for layout in "${PRIEST_RUN_LAYOUTS[@]}"; do
    [ -f "$d/$layout/outcomes.jsonl" ] \
      && { printf '%s/%s/outcomes.jsonl\n' "$d" "$layout"; return 0; }
  done
  printf '%s/%s/outcomes.jsonl\n' "$d" "$PRIEST_RUN_DIRNAME"
}

# priest_run_find_args [tail]
#   Sets PRIEST_RUN_FIND_ARGS to a `find` clause matching a run path under ANY
#   layout, each layout's `-archived` sibling included. `tail` is what follows the
#   layout segment, default `*`.
#
#   AN ARRAY, NOT AN ECHOED STRING. A string has to be word-split or eval'd back
#   into arguments at the call site, and both break on a clone path containing a
#   space — which is the bug `priest_checkout_candidates` already carries a
#   paragraph about, arriving by a different route. The array crosses no quoting
#   boundary.
priest_run_find_args() {
  local tail="${1:-*}" layout first=1
  PRIEST_RUN_FIND_ARGS=( '(' )
  for layout in "${PRIEST_RUN_LAYOUTS[@]}"; do
    [ $first -eq 1 ] || PRIEST_RUN_FIND_ARGS+=( -o )
    PRIEST_RUN_FIND_ARGS+=( -path "*/$layout/$tail" \
                         -o -path "*/${layout}-archived/$tail" )
    first=0
  done
  PRIEST_RUN_FIND_ARGS+=( ')' )
}

# priest_run_root_of <absolute_state_path>
#   Echoes the clone a run state path sits in, by stripping the layout segment.
#
#   THE ORDER IS THE INVARIANT, not exclusivity. A path can hold two of these
#   segments at once — a clone living under a directory literally named
#   `.crusher` is the ordinary case — and `%%` takes the EARLIEST match, so the
#   newest layout must be tried first. PRIEST_RUN_LAYOUTS is ordered newest
#   first for exactly this reason; reordering it silently returns the wrong clone.
priest_run_root_of() {
  local p="$1" layout head
  for layout in "${PRIEST_RUN_LAYOUTS[@]}"; do
    head="${p%%/"$layout"/*}"
    [ "$head" != "$p" ] && { printf '%s\n' "$head"; return 0; }
  done
  return 1
}

# priest_run_state_files <clone>
#   Every run STATE.json under a clone, deduped, **NUL-delimited**.
#
#   The output is NUL-delimited rather than newline-delimited because a path may
#   legally contain a newline, and a newline-delimited contract makes that path
#   unrepresentable — the caller must read it with `read -r -d ''`.
#
# TWO SOURCES, UNIONED, and neither is redundant.
#
# The plugin's enumerator reaches worktree copies, which a plain walk of the clone
# root can miss. But it resolves only the CURRENT root: measured against this clone
# it returned 7 runs where a both-layout walk finds 15 state files, because it does
# not reach the legacy `.crusher/` layout — and separately it returned 0 of a clone's
# `.priest/priest-crusher-archived/` run. A reader trusting either half alone silently
# loses a population, and the archived one is the population most likely to be old
# enough to matter.
#
# DEDUPED BY REALPATH, because a worktree copy and the clone copy of one run are the
# same notes twice and would double every count computed over them.
#
# THE PATH MATCH IS ANCHORED TO THE THREE REAL LAYOUTS, not to the substring
# `priest-crusher`, and that distinction is a correctness one rather than a tidiness one.
#
# A substring match harvests any `STATE.json` under any path merely CONTAINING
# `priest-crusher` — `docs/priest-crusher-notes/STATE.json`, `old-priest-crusher-configs/`, a vendored
# copy, another tool that happens to use the same filename. Demonstrated: a doc
# example and a real run both came back from the same call. For a read-only report
# that is a cosmetic over-count; here it feeds a WRITE into the findings ledger, so
# a non-run file with a `phase: "done"` and a plausible `branch` gets pinned,
# anchored and stored as a parked reviewer finding attributed to a branch it never
# belonged to. Fabricated rows in the corpus every published rate is computed over.
#
# This helper was lifted from an existing read-only reporting command's own walk,
# where the substring form is long-standing and safe BECAUSE that command only
# prints. Being identical to an accepted original is not the same as being safe in
# a new context, and the new context is a durable write.
#
# That command is deliberately not named here: **R45**'s guard sweeps this file for
# its name, and the sweep is name-based on purpose — `tests/prior-art.test.sh` says
# the guard "is tripped by NAMING the reader here at all, not only by calling it".
# Crediting the algorithm's origin is not wiring it into the handover, but a comment
# is exactly how a mention creeps in, so the rule holds without exception. Measured:
# an earlier draft of this comment named it and turned that suite red.
#
# NUL-DELIMITED, for the reason the rest of this diff already argues about tabs:
# POSIX forbids only `/` and NUL in a filename, so a path may legally contain a
# NEWLINE — and a newline-splitting `read` loop drops such a run entirely. Not
# skipped, not counted, no trace in any funnel: the silently-shrinking denominator
# this project refuses everywhere else.
priest_run_state_files() {
  local clone="${1:?priest_run_state_files needs a clone path}" p d b
  # A literal newline, held in a variable because `case` patterns cannot carry one
  # inline readably and because $'\n' is the one spelling bash 3.2 and 5.x agree on.
  local NL
  NL="$(printf '\nx')"; NL="${NL%x}"
  [ -d "$clone" ] || return 0
  { # The enumerator half, carried out of jq as BASE64 rather than as raw lines.
    #
    # `tr '\n' '\0'` cannot do this job and looked like it could: it converts EVERY
    # newline, with no way to tell jq's record separator from a newline that is part
    # of the path. Measured — one path `foo<LF>bar/STATE.json` became two records,
    # `foo` and `bar/STATE.json`, neither of which exists, so both failed the `-f`
    # test below and the run vanished with no funnel trace. That is the same silent
    # loss the `find` half was just fixed for, one branch over.
    #
    # jq cannot emit the NUL itself (measured: `+ "\u0000"` produces no separator at
    # all), so the path is base64-encoded inside jq — an alphabet with no newline in it —
    # and decoded here, with the NUL written by printf. `base64 -d` is piped rather
    # than captured in `$(...)`, because command substitution strips trailing
    # newlines and a path may legally end in one.
    priest_enumerate_runs "$clone" 2>/dev/null \
      | jq -r '.[]? | select(.parse_ok) | .state_path | @base64' 2>/dev/null \
      | while IFS= read -r b64; do
          [ -n "$b64" ] || continue
          # THE TERMINATOR IS CONDITIONAL ON THE DECODE, and that is the whole
          # point. Written unconditionally, a failed decode emits a bare NUL — an
          # EMPTY record, which the consumer's `[ -f "$p" ]` then drops with no
          # error, no count and no funnel trace: the silent loss this function
          # rejects twice already, arriving by a third route. jq's own @base64
          # never produces malformed base64 from a well-formed string, so this
          # fires only if the `base64` binary is missing or broken — narrow, and
          # invisible exactly when it matters. `bin/priest-harvest`'s own decode
          # site guards the same way.
          #
          # The complaint goes to stderr rather than a counter because this runs
          # inside a process substitution: a counter incremented here would be in
          # a subshell and discarded, which would be a second silent failure
          # dressed as a measurement.
          if printf '%s' "$b64" | base64 -d 2>/dev/null; then
            printf '\0'
          else
            printf 'priest: could not decode an enumerated run path; it was skipped\n' >&2
          fi
        done || true
    # The `find` half. ANCHORED to the run-state layouts, and DERIVED from the
    # constants above rather than re-spelling them: those exist precisely so a
    # layout rename does not need re-typing at every call site — it already happened
    # once, and sixteen commands had spelled the literal themselves. A hardcoded
    # glob here would keep matching the OLD name after such a rename while silently
    # missing the new one, which is this function's own failure class. The archived
    # layout has no constant of its own, so it is derived from the primary one.
    priest_run_find_args
    find "$clone" -maxdepth 8 \( -name .git -o -name node_modules \) -prune -o \
         -name STATE.json "${PRIEST_RUN_FIND_ARGS[@]}" \
         -print0 2>/dev/null || true
  } | while IFS= read -r -d '' p; do
        [ -f "$p" ] || continue
        # THE PATH IS SPLIT WITH PARAMETER EXPANSION, NOT `dirname`/`basename`, and
        # that is the third instance of one bug in this function rather than a style
        # preference. Command substitution strips ALL trailing newlines from its
        # output, so `$(dirname "$p")` on a directory whose own name ENDS in a
        # newline returns a path one byte short: `cd` then fails, `&&` short-circuits,
        # and the run is dropped with no funnel count and no diagnostic — the same
        # silent loss the `read` loop and the `tr` pipe were each fixed for.
        #
        # `${p%/*}` and `${p##*/}` are pure expansions: no subshell, no stripping,
        # byte-exact for every name a filesystem can hold. Measured — the fixtures
        # that caught the first two instances all placed the newline in the MIDDLE
        # of a directory name, which trailing-strip never touches, so this position
        # went unexercised through six review rounds and three Gate A passes.
        d="${p%/*}"; b="${p##*/}"
        [ "$d" = "$p" ] && d="."
        # AND `$(pwd -P)` IS COMMAND SUBSTITUTION TOO, so the same stripping applies
        # one step later: with `cd` fixed, a directory whose name ends in a newline
        # resolves fine but the CAPTURED realpath comes back a byte short. A shell
        # cannot represent such a path through a command substitution at all, so
        # realpath resolution is genuinely unavailable for it rather than merely
        # buggy.
        #
        # So that one case is emitted UNRESOLVED. The cost is that a worktree copy
        # and the clone copy of that run may not dedup, harvesting it twice — a
        # visible over-count, where every row is real and both are stored. The
        # alternative is emitting a path that does not exist, which the consumer
        # then drops with no count: a silent loss. This project prefers the
        # over-count every time, and says so in the funnel rather than hiding it.
        case "$d" in
          *"$NL")
            printf 'priest: a run path ends in a newline; realpath dedup skipped for it\n' >&2
            printf '%s\0' "$p"
            ;;
          *)
            ( cd "$d" 2>/dev/null && printf '%s/%s\0' "$(pwd -P)" "$b" ) || \
              printf 'priest: could not resolve the directory of a run state file; it was skipped\n' >&2
            ;;
        esac
      done | sort -zu
}

# The clone a RUN lives in, for anchoring `repo_store`.
#
# `repo_store` defaulted to a bare `.priest`, which the shell resolves against
# the process CWD — so the file an operator action was written to depended on
# where the operator happened to be standing. The observable failure is quiet
# rather than loud: `cd docs && priest-withhold --list` reported no holds in a
# clone that had them, because it looked for ./.priest/ under docs/.
#
# Resolution order, and the caller is told which rung answered:
#   1. an explicit path (a --worktree, or the directory holding a run's state)
#      → that path's git common dir, i.e. the CLONE, so every worktree of one
#        clone shares its operator log the way they share their history
#   2. the CWD's own clone, when no run was named
#   3. the CWD itself, when there is no clone at all
# TWO CHANNELS, not one delimited string — the same contract, and the same
# reason, as priest_setting_resolve() above: a caller that needs the SOURCE must
# call this WITHOUT `$( )` and read the globals in its own shell, because a
# command substitution runs in a subshell where the assignment is discarded.
# (Written the other way first, and the printed source came out empty.)
PRIEST_RUN_REPO_SOURCE=""; PRIEST_RUN_REPO_VALUE=""
priest_run_repo_root() {
  local hint="${1:-}" d stripped
  d="$hint"; [ -n "$d" ] || d="$PWD"

  # A hint may name a file — priest-withhold and priest-amend pass a STATE.json
  # path, since that is what they already hold.
  [ -d "$d" ] || d="$(dirname "$d")"

  # AN UNRESOLVABLE HINT IS AN ERROR, NOT A FALLBACK.
  #
  # This used to be `d="$(cd "$d" … )" || d="$PWD"`, which rewrote an
  # unresolvable hint to the working directory — and the "explicit hint outranks
  # CWD" branch below then re-tested the REWRITTEN value, so a typo'd
  # `--repo /does/not/exist` reported "the directory you named: <your CWD>" and
  # wrote the row into whatever repo the operator happened to be standing in.
  # Silent misattribution into another project's audit trail, which is the exact
  # class of bug this function exists to remove.
  #
  # Returning 1 lets the caller refuse. Callers that pass no hint are unaffected:
  # $PWD always resolves.
  if [ -n "$hint" ] && [ ! -d "$d" ]; then
    PRIEST_RUN_REPO_VALUE=""
    PRIEST_RUN_REPO_SOURCE="no such directory: $hint"
    return 1
  fi

  # ABSOLUTISE BEFORE MATCHING. The callers pass a RELATIVE state path when no
  # --worktree was given (`.priest/priest-crusher/<branch>/STATE.json`), and a `*/.priest/priest-crusher/*`
  # pattern does not match a string that starts with `.priest/priest-crusher/`. Resolving
  # first makes the strip below work on both forms.
  d="$(cd "$d" 2>/dev/null && pwd)" || d="$PWD"

  # A run's state lives at `<repo>/.priest/priest-crusher/<branch>/STATE.json`, so anything at
  # or under `.priest/priest-crusher/` is INSIDE the repo rather than being it. Cut there:
  # without this, a state-path hint anchors to `.priest/priest-crusher/<branch>/` and the
  # ASK GIT FIRST, BEFORE ANY STRING SURGERY.
  #
  # git resolves a clone from ANY directory inside it — including from inside
  # `.priest/priest-crusher/<branch>/`, which is an ordinary (gitignored) subdirectory of the
  # repo. So for a real clone the `.priest/priest-crusher` strip below is not needed at all,
  # and it is the strip that carries every corner case:
  #
  #   - a clone whose own path ENDS IN `/.priest/priest-crusher` had its PARENT returned
  #     (Gate B, pass 1);
  #   - such a clone that also has a run dispatched from it yields a path with TWO
  #     `/.priest/priest-crusher/` components, and neither `%%` (cut at the first) nor `%`
  #     (cut at the last) is right for both that and a branch literally named
  #     `.priest/priest-crusher` — a branch name may contain a slash (Gate B, pass 2).
  #
  # Trying to pick the correct occurrence is guessing at a layout git already
  # knows. So: ask git, and fall back to the strip only when git cannot answer —
  # which is exactly the non-git fixture case the strip was really added for.
  # `git -C <path>` DOES NOT MEAN <path> WHEN GIT_DIR IS SET — see priest_git.
  #
  # git's own precedence puts $GIT_DIR / $GIT_WORK_TREE above `-C` and above the
  # working directory, so an inherited GIT_DIR — an ordinary leftover from an
  # earlier `git --git-dir=… --work-tree=…`, a script that exported them and did
  # not unset, or anything in a sourced profile — silently overrides every hint
  # this function is given. Reproduced end-to-end against the real command:
  #
  #   export GIT_DIR=<other>/.git GIT_WORK_TREE=<other>
  #   priest-op --repo <the real target> --run … --op … --reason …
  #   → recorded in <other>/.priest/operations.jsonl
  #
  # An explicit `--repo`, already validated as an existing directory, discarded
  # without a warning, and reported with the same confident "the clone at" label
  # a correct resolution uses. That defeats the guarantee AC 3 and AC 19 exist to
  # state — the row lands neither in the run's clone nor in the CWD, but in a
  # third place named only by an environment variable.
  #
  # So the environment is cleared for these two probes. Nothing priest does here
  # wants an ambient git context: the whole point is to ask about a PATH.
  # GIT_CEILING_DIRECTORIES and GIT_COMMON_DIR go too — the first can truncate
  # the upward walk this relies on, the second redirects its answer.
  #
  # Found by Gate B pass 4. Present since this function was written, and missed
  # by four rounds of argument about the string surgery above it, every one of
  # which assumed a bare `git -C <path>` faithfully reflects <path>.
  resolve_via_git() {
    local at="$1" g
    g="$(priest_git -C "$at" rev-parse --git-common-dir 2>/dev/null)" || return 1
    case "$g" in /*) ;; *) g="$(cd "$at" && cd "$g" && pwd)" || return 1 ;; esac
    PRIEST_RUN_REPO_VALUE="$(dirname "$g")"
    PRIEST_RUN_REPO_SOURCE="the clone at"
    return 0
  }

  # THE STRIPPED FORM IS TRIED FIRST, AND THE STRIP CUTS AT THE **LAST**
  # `/.priest/priest-crusher/`, NOT THE FIRST.
  #
  # Three rounds of this function went wrong here, each fix exposing the next
  # corner, so the reasoning is written out rather than left in the diff:
  #
  #   - Strip-first at the FIRST occurrence: a clone whose path ends in
  #     `/.priest/priest-crusher` and that also
  #     has a run in it has two `/.priest/priest-crusher/` components, and cutting at the first
  #     returns the clone's parent.
  #   - Git-first on the unstripped path: correct for that, but wrong whenever
  #     something INSIDE a run's history folder is itself a git repo — a scratch
  #     clone under `.priest/priest-crusher/<branch>/recon/` is exactly the kind of thing that
  #     ends up there. git then answers with the nested repo, and the operator
  #     log lands in an unrelated project.
  #
  # What is actually true: a `.priest/priest-crusher/<branch>/` component means the repo is the
  # thing CONTAINING it, so cut there — and cut at the LAST such component, since
  # any `.priest/priest-crusher` further left belongs to a directory name rather than to the
  # run-history folder we are standing in.
  #
  # Then hand the result to git, which repairs an imperfect cut for free: git
  # resolves a clone from any directory inside it, so even a wrong-but-still-
  # inside-the-repo strip (a branch literally named `.priest/priest-crusher`) comes back with
  # the right clone. That is why this order needs no further special cases.
  stripped="$d"
  case "$d" in */.priest/priest-crusher/*) stripped="${d%/.priest/priest-crusher/*}" ;; esac

  if [ "$stripped" != "$d" ] && resolve_via_git "$stripped"; then
    printf '%s' "$PRIEST_RUN_REPO_VALUE"
    return 0
  fi

  # No `.priest/priest-crusher` component, or the stripped form is not in a clone. The path
  # itself may still be one — this is the `--repo <a clone>` case.
  if resolve_via_git "$d"; then
    printf '%s' "$PRIEST_RUN_REPO_VALUE"
    return 0
  fi

  # Not a clone at all. Prefer the stripped form for the non-git fixture case,
  # so the operator log lands beside the run rather than inside the run's own
  # history folder — a different file per run, in a directory `/priest-gc`
  # reclaims.
  d="$stripped"

  # AN EXPLICIT HINT OUTRANKS THE WORKING DIRECTORY, even when it is not a git
  # clone. Falling through to $PWD here silently discarded a --repo the caller
  # had just typed and wrote the row somewhere else — which is the same class of
  # bug as the CWD-relative default this function exists to fix, arriving by a
  # different door. Caught by tests/lifecycle-skills.test.sh, whose fixture is a
  # bare mktemp directory rather than a clone.
  if [ -n "$hint" ] && [ -d "$d" ]; then
    PRIEST_RUN_REPO_VALUE="$(cd "$d" && pwd)"
    PRIEST_RUN_REPO_SOURCE="not a clone, so the directory you named:"
    printf '%s' "$PRIEST_RUN_REPO_VALUE"
    return 0
  fi

  PRIEST_RUN_REPO_VALUE="$PWD"
  PRIEST_RUN_REPO_SOURCE="no clone here, so the working directory"
  printf '%s' "$PRIEST_RUN_REPO_VALUE"
}

# priest's own version, stamped on every decision row.
#
# `plugin_version` attributes a pattern to the pipeline; this attributes one to
# the CLASSIFIER, and they drift independently. It matters the moment a routing
# rule changes: rows written before the plan-gate exception rule carry the OLD
# meaning of the surface name `plan-approval`, so a firing rate computed across
# that boundary mixes two rules and reads as a measurement of one.
priest_version() {
  local v
  v="$(cat "$(priest_repo_root)/VERSION" 2>/dev/null | tr -d '[:space:]')"
  printf '%s' "${v:-unknown}"
}

# Resolve one of priest's own jq modules AND prove it loads and exports what its
# callers reference. Prints the directory holding it; the exit code says which
# thing failed:
#   2 no such module   3 it does not load, or does not export a name a caller
#                        references
#
# There is no "no such adapter" case any more: the modules ship in lib/ beside
# this file, so an absent one is a broken checkout rather than a user who wrote a
# bad adapter directory. That removal is the whole of what collapsing the adapter
# layer bought at the resolver.
#
# The export check REFERENCES the required names rather than only loading the
# module, because "it compiles" and "it exports what the callers call" are
# different claims: a module missing one def loads fine, and the caller then dies
# inside a per-run jq — which for priest-send is mute, and for priest-analyze is
# an exit-0 report of nothing. Both were real: `priest-send` swallows jq's stderr
# per-run, so it exited 1 printing nothing at all; `priest-analyze` let the error
# reach the terminal and still exited 0 with an empty report for a clone holding
# thirteen real runs. An analysis of zero runs where thirteen exist looks like an
# answer, which is the failure this refuses to fail open on.
#
# Probing with `-n` runs it against null input, so this costs one process at
# startup and cannot be confused with a data-dependent error later.
priest_jq_module() {
  local module="${1:?priest_jq_module needs a module name}" d probe
  shift
  d="$(priest_repo_root)/lib"
  [ -f "$d/$module.jq" ] || return 2
  # Every remaining argument is a def the callers reference. With none given this
  # degrades to a plain load check.
  if [ "$#" -eq 0 ]; then
    probe="include \"$module\"; empty"
  else
    # REFERENCED AT TOP LEVEL, not wrapped in a `def`. jq resolves a name only at
    # a call site, so `def _required: a, b; empty` compiles clean against a module
    # missing both — the first version of this check was inert for exactly that
    # reason, and proved it by passing a module with `flags_raised` deleted.
    # `[ … ] | empty` evaluates the names and discards the result; every export
    # here is a pure reader with `//` guards, so `-n` (null input) is safe. A
    # transitively-missing def is caught too: resolving `flags_raised` resolves
    # its body, which is how a missing `observations_evaluable` surfaces without
    # being named here.
    probe="include \"$module\"; [ $(printf '%s, ' "$@" | sed 's/, $//') ] | empty"
  fi
  jq -n -L "$d" "$probe" >/dev/null 2>&1 || return 3
  printf '%s' "$d"
}

# One definition of "this string is an absence, however a producer here writes it".
#
# NOT "however it was written" — that would overclaim. `_ws` below covers ASCII
# space, tab, LF and CR; the `gsub("\\s")` form it replaced also matched
# vertical tab, form feed and Unicode whitespace, so an NBSP-padded "unknown"
# now survives as a value where it used to be nulled. That is a real narrowing,
# taken deliberately: no producer in this repo writes those (priest-decide
# writes the bare literal), and the exotic classes are not worth putting a jq
# build option on the envelope path — see the note above the definition.
#
# priest-decide writes the literal "unknown" when it could not locate the plugin;
# a hand-edited or older row can carry an empty string or a padded one. All of
# them mean the same thing, and shipping any of them puts a non-version on the
# dashboard as though it were one. Defined here, in the same shape as
# $PRIEST_REC_JQ above, because priest-send needs it in TWO jq programs — the
# decision-log lookup and the envelope — and the guard being applied to only one
# of a pair of sources is exactly the defect this replaced.
# NO REGEX, deliberately. `gsub("^\\s+|\\s+$"; "")` was the obvious way to write
# the trim, and it put a jq-built-with-oniguruma dependency on the ENVELOPE path.
# Two other regex calls exist in this repo (bin/priest-pending, bin/priest-shadow)
# so the dependency is not new to priest — what would have been new is where it
# sat: an undefined `gsub` is a jq COMPILE error, priest-send swallows that jq's
# stderr per-run, and the send would have exited 1 having printed nothing. That
# is the exact mute failure the adapter guard was added to eliminate, arriving
# through a capability nothing checks: `priest_require jq` proves the binary
# exists, not what it was compiled with, and the module probe cannot see a shell
# variable. explode/implode are core builtins, so this version needs no build
# option — and the two older call sites fail loudly, which is why they stay.
PRIEST_KNOWN_JQ='def known:
  def _ws: . == 32 or . == 9 or . == 10 or . == 13;
  if type != "string" then null
  else ( explode
         | until(length == 0 or ((.[0] | _ws) | not); .[1:])
         | until(length == 0 or ((.[-1] | _ws) | not); .[:-1])
         | implode ) as $t
       | if $t == "" or $t == "unknown" then null else $t end
  end;'

# ─────────────────────────────────────────────────────────────────────────────
# ERROR CAPTURE
#
# WHY THIS IS A LOCAL LOG AND NOT A BEACON. The obvious shape for "tell us when a
# command breaks" is an HTTP call at the moment it breaks. priest cannot have one:
# there is no default endpoint and no bundled token, deliberately (docs/SETTINGS.md
# — "a pseudonymised payload is still not a publishable one"), so an automatic
# beacon would reach nobody for every user who has not configured telemetry, and
# would be an outbound call nobody invoked for the ones who have.
#
# So capture and transmission are split. Capture is unconditional, local, and needs
# no configuration: one JSON row appended to `error_log`. Transmission is
# `priest-send`, which a human runs, through the same salted-HMAC boundary that
# already pseudonymises every other row. Nothing here ever opens a socket.
#
# WHAT IS RECORDED, and the two kinds are not the same signal:
#
#   kind=die   a command reached `priest_die` — an error path its author WROTE.
#              Reading these tells you which refusals people actually hit, which is
#              a usability measurement, not a defect report.
#   kind=err   an unhandled non-zero return caught by the ERR trap — nobody wrote
#              that path. These are the defects.
#
# `set -E` (errtrace) is deliberately NOT set, so the trap does not reach inside
# shell functions or command substitutions. It would roughly triple what is caught
# and most of the extra would be false: a bare command inside a function whose
# CALLER handles the function's non-zero return still trips an inherited ERR trap,
# and `if some_func; then` is everywhere in this codebase. Top-level unhandled
# failures plus every `priest_die` is the honest, low-noise half.
#
# The ERR trap deliberately does NOT fire for a failure the author already handled:
# bash exempts commands in an `if` test, in a `while`/`until` condition, in a
# `&&`/`||` chain before the final link, and under `!`. That exemption is the
# feature — it is what makes `kind=err` mean "nobody was expecting this".
#
# IT MUST NEVER CHANGE AN EXIT CODE OR PRINT ANYTHING. Several commands contract to
# exit 0 on every path (`priest-check-version`, `priest-update --auto`); a recorder
# that leaked a status or a line would break them. Every path here ends `return 0`,
# every write is redirected, and jq's absence is a silent skip rather than a failure.
PRIEST_ERR_LOG_MAX="${PRIEST_ERR_LOG_MAX:-1000}"

priest_error_log() {
  priest_setting error_log "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/priest/errors.jsonl"
}

# The stashed arguments as a JSON array. `jq --args` encodes each element
# separately, which is the only way to keep one that CONTAINS A NEWLINE intact —
# joining on newlines and splitting them back turned `--cause "line1<LF>line2"`
# into two arguments, silently, in a log whose whole job is to be believed. The
# newline-join fallback stays for a jq too old for `--args` (pre-1.6), because the
# recorder may never fail; it is the lossy path and only that jq gets it.
# Redaction is applied HERE, at write time, and not where the arguments are
# stashed. The stash is a bare array assignment inside the trap installer, on the
# hot path of every command; putting a jq call there would make the cost of
# arming the recorder proportional to the arguments of runs that never fail. It
# also has to stay bare so `"$@"` survives verbatim — an element containing a
# newline is exactly what the `--args` encoding below exists to keep intact, and
# scrubbing before encoding would be scrubbing the thing before it is safe to
# split.
#
# WHAT THIS IS FOR. errors.jsonl is written on a failure, and `priest-config set
# telemetry_token <value>` or `priest-send --token <value>` puts a live credential
# in argv. The file is local and gitignored, which is not the same as harmless: it
# is read by a human debugging, copied into an issue, and passed to `priest-send`
# under `--identified`. A secret in cleartext there outlives the command that
# typed it.
#
# Two shapes are redacted, and only the VALUE in each. `--flag=value` keeps its
# flag so the row still says which option was given, and a value that FOLLOWS a
# secret-named argument is replaced whole. The predicate matches a bare key too
# (`set telemetry_token <value>`), because the settings CLI names its keys
# positionally rather than as flags.
PRIEST_ARGV_SCRUB_JQ='
def _secret_name:
  # `route` is in this alternation for a DIFFERENT reason from the rest, and the
  # difference is worth keeping. The others are credentials. A route is a scenario
  # a HUMAN typed (R53), which puts it in the same class as a run title rather than
  # a secret — but the treatment it needs is identical, so it belongs in the one
  # predicate both argv_secrets and scrub_argv read rather than in a second
  # derive-then-delete pipeline of its own. There was one: bin/priest-send grew a
  # copy that omitted the LONGEST-FIRST sort and the length floor below, and both
  # omissions became leaks — a prefix pair shipping its tail, and a one-character
  # value destroying the message. Two copies of this shape drift; one does not.
  #
  # ANCHORED AT THE END, no trailing characters. Unanchored, this matched
  # `--tokens` — the boolean flag in bin/priest-progress that takes no value —
  # and redacted whatever argument came next, destroying the field the row is
  # recorded to be grouped on.
  test("^(--)?[A-Za-z0-9._-]*(token|secret|password|passwd|api[-_]?key|route)$"; "i");
# The raw secret VALUES this argv carries. Same predicate, same two shapes, so
# what gets redacted in argv and what gets removed from the rest of the row are
# decided in one place rather than two.
def argv_secrets:
  . as $a
  | [ range(0; ($a | length)) as $i
      | $a[$i] as $v
      | if ($v | type) != "string" then empty
        elif ($v | test("^--[A-Za-z0-9._-]*(token|secret|password|passwd|api[-_]?key|route)[A-Za-z0-9._-]*="; "i"))
          then ($v | sub("^[^=]*="; ""))
        elif ($i > 0 and ($a[$i - 1] | type) == "string" and ($a[$i - 1] | _secret_name)
              and ($v | test("^--") | not))
          then $v
        else empty end ]
  # LONGEST FIRST, and it has to be. `unique` sorts ascending, so where one
  # secret is a prefix of another the short one was removed first and the long
  # one left its tail behind in cleartext — a partial credential on a row whose
  # neighbours read [redacted], which is the shape this whole change exists to
  # prevent.
  #
  # The length floor is a stated limit, not a guess. Removing every occurrence of
  # a one- or two-character string turns "unknown argument" into
  # "unknown [redacted]rgument" and destroys the diagnostic the row is written to
  # carry, and no credential is that short. A short value is therefore left in
  # `message` and `cmd` — it is still redacted in `argv`, which is where a secret
  # actually arrives.
  | map(select(length >= 6)) | unique | sort_by(length) | reverse;
def scrub_argv:
  . as $a
  | [ range(0; ($a | length)) as $i
      | $a[$i] as $v
      | if ($v | type) != "string" then $v
        elif ($v | test("^--[A-Za-z0-9._-]*(token|secret|password|passwd|api[-_]?key|route)[A-Za-z0-9._-]*="; "i"))
          then ($v | sub("=.*$"; "=[redacted]"))
        elif ($i > 0 and ($a[$i - 1] | type) == "string" and ($a[$i - 1] | _secret_name)
              # A value that is itself a flag is not the secret — it is the NEXT
              # option, and the secret flag was given without one. `--token
              # --json` used to redact `--json`.
              and ($v | test("^--") | not))
          then "[redacted]"
        else $v end ];
'

# The raw secret values in the stashed argv, as a JSON array. Used to strip them
# from the row's other string fields; never written anywhere itself.
priest_argv_secrets_json() {
  local out
  if out="$(jq -nc "$PRIEST_ARGV_SCRUB_JQ"'$ARGS.positional | argv_secrets' --args -- ${PRIEST_ERR_ARGV_ARR[@]+"${PRIEST_ERR_ARGV_ARR[@]}"} 2>/dev/null)" \
     && [ -n "$out" ]; then
    printf '%s' "$out"; return 0
  fi
  printf '%s\n' ${PRIEST_ERR_ARGV_ARR[@]+"${PRIEST_ERR_ARGV_ARR[@]}"} \
    | jq -Rsc "$PRIEST_ARGV_SCRUB_JQ"'rtrimstr("\n") | (if . == "" then [] else split("\n") end) | argv_secrets' 2>/dev/null \
    || printf '[]'
}

priest_argv_json() {
  local out
  # `--` is load-bearing: without it jq parses the first argument that starts with a
  # dash as one of its OWN options and exits 2 — and priest's arguments all start
  # with a dash, so the `--args` path failed for every real invocation and quietly
  # took the lossy fallback. A fallback that is always taken is not a fallback.
  if out="$(jq -nc "$PRIEST_ARGV_SCRUB_JQ"'$ARGS.positional | scrub_argv' --args -- ${PRIEST_ERR_ARGV_ARR[@]+"${PRIEST_ERR_ARGV_ARR[@]}"} 2>/dev/null)" \
     && [ -n "$out" ]; then
    printf '%s' "$out"; return 0
  fi
  printf '%s\n' ${PRIEST_ERR_ARGV_ARR[@]+"${PRIEST_ERR_ARGV_ARR[@]}"} \
    | jq -Rsc "$PRIEST_ARGV_SCRUB_JQ"'rtrimstr("\n") | (if . == "" then [] else split("\n") end) | scrub_argv' 2>/dev/null \
    || printf '[]'
}

# priest_record_error <exit> <line> <func> <command-text> <kind> [message]
priest_record_error() {
  # Re-entrancy guard. The recorder runs inside an ERR trap, so a failure INSIDE it
  # would trip the same trap and recurse until the shell dies — taking the caller
  # with it, which is the one thing this must never do.
  [ "${PRIEST_ERR_RECORDING:-0}" = "1" ] && return 0
  PRIEST_ERR_RECORDING=1

  local rc="${1:-0}" line="${2:-0}" fn="${3:-main}" cmd="${4:-}" kind="${5:-err}" msg="${6:-}"
  local log dir ver row

  # WHAT `err` CAN AND CANNOT MEAN HERE, because the log was read as if it meant
  # more than it does. No command in bin/ sets `set -e` — deliberately, so a
  # reading continues past a source it could not parse. The ERR trap therefore
  # fires on every non-zero status outside a condition context, whether or not the
  # author expected it, and a sample of the log came back dominated by
  # `X="$(collect | jq …)"` assignments over absent stores and by bare `return N`.
  # So a row is a DEFECT CANDIDATE, not a proven defect, and the honest reading of
  # `err` is "a command returned non-zero where no inline guard was written".
  #
  # One subset is decidable and is dropped rather than published: a bare `return`
  # or `exit` IS the author's control flow — the statement itself is what the
  # author wrote to leave, not a command that failed underneath them. Everything
  # else stays, because an assignment whose substitution failed may be either, and
  # a recorder that guessed would drop real defects to make its own rate look
  # cleaner.
  if [ "$kind" = "err" ]; then
    case "$cmd" in
      return|return\ *|exit|exit\ *) PRIEST_ERR_RECORDING=0; return 0 ;;
    esac
  fi
  {
    command -v jq >/dev/null 2>&1 || { PRIEST_ERR_RECORDING=0; return 0; }
    log="$(priest_error_log)"
    [ -n "$log" ] || { PRIEST_ERR_RECORDING=0; return 0; }
    case "$log" in /dev/null) PRIEST_ERR_RECORDING=0; return 0 ;; esac
    dir="$(dirname "$log")"
    mkdir -p "$dir" 2>/dev/null || { PRIEST_ERR_RECORDING=0; return 0; }
    ver="$(priest_version 2>/dev/null)"
    [ "$ver" = "unknown" ] && ver=""

    # `cmd` is $BASH_COMMAND: the command text with variables UNEXPANDED
    # (`git -C "$ROOT" fetch`), so it names what broke without carrying the path it
    # broke on. `argv` is the part that can carry one, and the two things it can
    # carry are scrubbed in DIFFERENT PLACES, deliberately:
    #
    #   a SECRET is redacted here, by priest_argv_json, before the row is written.
    #     A credential in cleartext on disk outlives the command that typed it,
    #     and this file being gitignored is not the same as it being harmless.
    #   a PATH is left alone here and scrubbed at the send boundary. This file is
    #     identified on disk by the same rule that keeps decisions.jsonl
    #     identified and gitignored, and a local reader wants the real path.
    row="$(jq -nc \
      --arg ts   "$(date -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null)" \
      --arg kind "$kind" \
      --arg command "${PRIEST_ERR_CMD:-unknown}" \
      --arg version "$ver" \
      --arg os   "$(uname -s 2>/dev/null | tr '[:upper:]' '[:lower:]')" \
      --arg fn   "$fn" \
      --arg cmd  "$cmd" \
      --arg msg  "$msg" \
      --arg cwd  "$PWD" \
      --argjson exit "$(printf '%d' "$rc" 2>/dev/null || echo 0)" \
      --argjson line "$(printf '%d' "$line" 2>/dev/null || echo 0)" \
      --argjson argv "$(priest_argv_json)" \
      --argjson secrets "$(priest_argv_secrets_json)" \
      '
      # ARGV IS NOT THE ONLY FIELD ON THIS ROW BUILT FROM AN ARGUMENT, and for a
      # while it was the only one scrubbed. `priest-send --token=<value>` is not a
      # form that parser accepts, so it falls through to
      # `priest_die "unknown argument: $1"` and the whole argument — value
      # included — lands in `message`, on the same row whose `argv` reads
      # "[redacted]". A row that looks scrubbed and is not is worse than one that
      # never claimed to be: the redacted neighbour is what tells a reader it is
      # safe to paste.
      #
      # Removed by VALUE rather than by pattern. The values come from the same
      # predicate that redacts argv, so there is no second idea of what a secret
      # is, and no prose heuristic that would mangle an ordinary message. `/` and
      # `join` split on a literal — jq has no literal-replace, and building a
      # regex out of a credential is its own hazard.
      def desecret:
        if type == "string"
        then reduce $secrets[] as $s (.; . / $s | join("[redacted]"))
        else . end;
      {ts: $ts, kind: $kind, command: $command, version: (if $version == "" then null else $version end),
        # `cmd` is scrubbed too, and this line is DELIBERATELY UNTESTED because
        # nothing can currently reach it: $BASH_COMMAND is the unexpanded command
        # text, which the assertion "cmd survives intact — unexpanded text names
        # what broke, not where" already holds, so an argv value cannot appear
        # here. It stays because that property belongs to bash rather than to
        # this file — an `eval` of an expanded string, or a future change to what
        # this field records, would carry a secret with nothing else to stop it.
        # A mutation pass will report it as a survivor; that is expected.
        os: $os, exit: $exit, line: $line, func: $fn, cmd: ($cmd | desecret),
        message: (if $msg == "" then null else ($msg | desecret) end),
        argv: $argv, cwd: $cwd}')" || {
      PRIEST_ERR_RECORDING=0; return 0
    }
    printf '%s\n' "$row" >> "$log" 2>/dev/null || { PRIEST_ERR_RECORDING=0; return 0; }

    # Bounded, because nothing ever prunes it otherwise and a log that fills a disk
    # is a worse failure than the one it was recording. Trimmed to the NEWEST rows.
    local n
    n="$(wc -l < "$log" 2>/dev/null | tr -d ' ')"
    case "$n" in ''|*[!0-9]*) n=0 ;; esac
    if [ "$n" -gt "$PRIEST_ERR_LOG_MAX" ]; then
      tail -n "$PRIEST_ERR_LOG_MAX" "$log" > "$log.trim" 2>/dev/null \
        && mv -f "$log.trim" "$log" 2>/dev/null
      rm -f "$log.trim" 2>/dev/null
    fi
  } >/dev/null 2>&1
  PRIEST_ERR_RECORDING=0
  return 0
}

# Install the ERR trap. Call ONCE, early, as `priest_trap_errors "$@"` so the row
# carries the arguments the command was actually given.
# THE HAPPY PATH MUST COST NOTHING. This runs at the top of every command, and
# almost every invocation of every command succeeds. So the arguments are stashed
# in an array — a pure-bash assignment — and only encoded to JSON inside the
# recorder, which by definition only ever runs when something already went wrong.
# An earlier version spent a jq subprocess here on every single invocation,
# including bin/priest-check-version, whose stated contract is never to noticeably
# slow whatever invoked it.
#
# `${a[@]+"${a[@]}"}` rather than `"${a[@]}"`: macOS ships bash 3.2, where `set -u`
# treats an empty array expansion as unbound and aborts.
priest_trap_errors() {
  PRIEST_ERR_CMD="${0##*/}"
  PRIEST_ERR_ARGV_ARR=( ${@+"$@"} )
  trap 'priest_record_error "$?" "$LINENO" "${FUNCNAME[0]:-main}" "$BASH_COMMAND" err' ERR
}

# An error path the author wrote, recorded before it exits. `$?` is captured first:
# the recorder runs commands of its own, and reading the status afterwards would
# report the recorder's own success as the failure that caused the exit.
priest_die() {
  local rc=$?
  [ "$rc" -ne 0 ] || rc=1
  priest_record_error "$rc" "${BASH_LINENO[0]:-0}" "${FUNCNAME[1]:-main}" "" die "$*"
  printf 'priest: %s\n' "$*" >&2
  exit 1
}

priest_require() {
  local missing=0 c
  for c in "$@"; do
    command -v "$c" >/dev/null 2>&1 || { printf 'priest: missing required command: %s\n' "$c" >&2; missing=1; }
  done
  [ "$missing" -eq 0 ] || exit 1
}

# ---------------------------------------------------------------------------
# Settings resolution — ONE precedence chain, used by every command.
#
# WHY THIS EXISTS. Configuration had spread across 33 PRIEST_* environment
# variables read at 40-odd sites, each carrying its own inline default. Three
# of those defaults disagreed about the same path and two names meant the same
# window, which is what happens when a default is written next to its reader
# instead of in one table. Nothing was documented, so the only way to discover a
# knob was to grep the source.
#
# Precedence, first match wins:
#   1. $PRIEST_<KEY>                       environment — one invocation
#   2. <repo>/.priest.json                 per-repo, next to the code it governs
#   3. ~/.claude/priest/config.json        your default across repos
#   4. the built-in default                always works, so zero-config runs
#
# Environment stays at the TOP on purpose. Every existing caller and every test
# that drives behaviour by exporting a PRIEST_* var keeps working unchanged, so
# adding a file layer underneath is not a behaviour change for anything that was
# already configured — it only gives an unset var somewhere better to look than
# a hardcoded literal.
#
# `policy.json` is read as a fallback alias of `config.json` so the three gate
# keys written by `priest-policy set` before this existed still resolve.

# The config file this process reads. $PRIEST_CONFIG is an explicit path and is
# honoured ahead of the ~/.claude location — tests set it to a scratch file so a
# suite can never pick up the developer's real settings and pass or fail on them.
priest_config_file() {
  if [ -n "${PRIEST_CONFIG:-}" ]; then printf '%s' "$PRIEST_CONFIG"; return; fi
  printf '%s/priest/config.json' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
}

# Read one key out of one JSON file. Empty output means "not set here" — which a
# malformed file also produces, deliberately: a settings file that cannot be
# parsed must not silently take precedence over the built-in that still works.
# `priest-config show` reports the unreadable file; resolution steps past it.
priest_config_read() {
  local file="$1" key="$2"
  [ -f "$file" ] || return 0
  command -v jq >/dev/null 2>&1 || return 0
  jq -r --arg k "$key" '.[$k] // empty' "$file" 2>/dev/null
}

# priest_setting_resolve <key> <builtin-default> [repo] [env-alias...]
#   -> "<value>" on stdout, AND in $PRIEST_SETTING_VALUE / $PRIEST_SETTING_SOURCE
#
# TWO CHANNELS, NOT ONE DELIMITED STRING. This returned "value|source" and the
# callers split on the first `|`. Every free-form setting whose value legitimately
# contains a pipe was then silently truncated — and `notify_cmd` is the case that
# makes it dangerous rather than merely wrong, because a notification channel is
# typically a pipeline and bin/priest-pending hands the result to `sh -c`. A
# configured `tr a-z A-Z | tee log` resolved to `tr a-z A-Z ` and ran as that. A
# token containing `|` would have failed auth with nothing to explain it.
#
# There is no delimiter that a free-form value cannot contain, so the fix is to
# stop packing. Both globals are set on every return path.
#
# The value is ALSO printed, because the ~40 call sites want `$(priest_setting …)`
# and a command substitution runs in a subshell where an assignment to a global is
# discarded. A caller that needs the SOURCE must therefore not use `$( )`: call
# this directly, discard stdout, and read the two variables in the same shell.
#
# The source half is what makes the sprawl navigable: `priest-config show` prints
# where each value came from, so "it is not taking effect" stops being a guess.
#
# ALIASES exist because the env var name and the file key are not always the same
# string, and for two reasons that are worth keeping apart:
#
#   - A rename. $PRIEST_STALE_SEC and $PRIEST_CRASH_STALE_SEC named one window.
#     The old name still resolves, because a rename that silently reverts someone
#     to the default is worse than the duplication it replaced.
#   - A prefix. The gate keys read $PRIEST_POLICY_PUSH but are stored as `push`,
#     so the file key and the env name genuinely differ.
#
# Aliases are checked in order, immediately after the canonical name and ahead of
# the files. The source names whichever variable actually carried the value —
# reporting the canonical name for a value that came from an alias would send the
# reader to unset a variable that was never set.
PRIEST_SETTING_SOURCE=""; PRIEST_SETTING_VALUE=""
priest_setting_resolve() {
  local key="$1" fallback="${2:-}" repo="${3:-}" v ev gcfg a
  shift 3 2>/dev/null || shift $#
  ev="PRIEST_$(printf '%s' "$key" | tr '[:lower:]' '[:upper:]')"
  v="${!ev:-}"
  if [ -n "$v" ]; then
    PRIEST_SETTING_SOURCE="environment \$$ev"; PRIEST_SETTING_VALUE="$v"; printf '%s' "$v"; return
  fi

  for a in "$@"; do
    [ -n "$a" ] || continue
    v="${!a:-}"
    if [ -n "$v" ]; then
      PRIEST_SETTING_SOURCE="environment \$$a"; PRIEST_SETTING_VALUE="$v"; printf '%s' "$v"; return
    fi
  done

  if [ -n "$repo" ] && [ -f "$repo/.priest.json" ]; then
    v="$(priest_config_read "$repo/.priest.json" "$key")"
    if [ -n "$v" ]; then
      PRIEST_SETTING_SOURCE="$repo/.priest.json"; PRIEST_SETTING_VALUE="$v"; printf '%s' "$v"; return
    fi
  fi

  gcfg="$(priest_config_file)"
  v="$(priest_config_read "$gcfg" "$key")"
  if [ -n "$v" ]; then
    PRIEST_SETTING_SOURCE="$gcfg"; PRIEST_SETTING_VALUE="$v"; printf '%s' "$v"; return
  fi

  # Backward compatibility: the three gate keys predate config.json and were
  # written to policy.json by `priest-policy set`. Only consulted when
  # $PRIEST_CONFIG is unset — a test pinning a scratch config must not fall
  # through to the developer's real policy file.
  if [ -z "${PRIEST_CONFIG:-}" ]; then
    gcfg="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/priest/policy.json"
    v="$(priest_config_read "$gcfg" "$key")"
    if [ -n "$v" ]; then
      PRIEST_SETTING_SOURCE="$gcfg"; PRIEST_SETTING_VALUE="$v"; printf '%s' "$v"; return
    fi
  fi

  # A FIFTH level that no other key has: the pre-existing
  # ~/.claude/priest/telemetry.json, read by bin/priest-send. It is kept as its
  # own file rather than folded into config.json — it holds a bearer token, and
  # merging a credential into the file `priest-config set` writes to would put it
  # one careless `cat` from a screen share.
  #
  # But `priest-config show` claiming a value that priest-send does not use is the
  # exact failure `show` exists to prevent, so resolution consults it here too,
  # below config.json and above the built-in. Same order priest-send applies.
  case "$key" in
    telemetry_endpoint|telemetry_token|telemetry_project)
      gcfg="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/priest/telemetry.json"
      v="$(priest_config_read "$gcfg" "${key#telemetry_}")"
      if [ -n "$v" ]; then
        PRIEST_SETTING_SOURCE="$gcfg"; PRIEST_SETTING_VALUE="$v"; printf '%s' "$v"; return
      fi ;;
  esac

  PRIEST_SETTING_SOURCE="built-in default"; PRIEST_SETTING_VALUE="$fallback"; printf '%s' "$fallback"
}

# The value alone, for the ~40 call sites that just want a resolved setting.
#
# A plain alias now that resolve returns only the value. Kept as its own name
# because it says at the call site that the source is not wanted, and because
# $PRIEST_SETTING_SOURCE does not survive the command substitution a caller
# wraps this in — a caller that needs the source must call resolve directly and
# read the variable in the same shell.
priest_setting() {
  priest_setting_resolve "$@"
}

# Locate the plugin. A candidate counts only if it carries the read-only
# enumerator — that is the single file we depend on being executable.
#
# `plugins/priest-crusher` is the vendored copy and is probed FIRST: priest-crusher is
# deprecated, and priest-crusher is the implementation this repo now owns. The sibling
# and cache candidates stay behind it so an existing checkout keeps resolving
# while the vendored copy is still being proven, and so a run that executed under
# the sibling can still be read by pinning PRIEST_PLUGIN_ROOT at it.
#
# The wire format is NOT renamed with the plugin. `.priest/priest-crusher/` as the state
# directory, `skill:priest-crusher-code-review` as the value of gates.code_review.tool,
# and the `priest-crusher-*` hook filenames are FROZEN IDENTIFIERS in STATE.json, not
# names. Tidying them is a schema change wearing a rename's clothes, and it resets
# every baseline in docs/ to n=0.
#
# An explicitly set plugin_root — $PRIEST_PLUGIN_ROOT or the config file — is a
# PIN, not a hint. If it does not carry
# the enumerator, resolution fails rather than quietly falling through to the
# sibling dev checkout or the cache. Silently using a different plugin than the
# one someone named is the same defect `--loaded` was added to fix: the tool
# reporting on a version that is not the one in play.
#
# It also made a regression test pass by accident of geography. The "unlocatable
# plugin fails the send" case set PRIEST_PLUGIN_ROOT to a nonexistent path and
# expected failure — which happened only on a checkout with no
# a sibling checkout beside it. In the real repo the probe below found the
# sibling and the send succeeded, so the assertion held in a worktree and failed
# at home. A test whose result depends on where the clone sits is not testing
# what it says. (That probe is now gone — see the loop — so the hazard is
# historical, but the reason it was a hazard is not.)
# Is $1 the priest-crusher plugin? The marker is the plugin's OWN manifest,
# `.claude-plugin/plugin.json`, carrying `"name": "priest-crusher"`.
#
# It used to be `hooks/priest-crusher-resume-list.sh`, and that was a file priest
# is in the middle of taking over — identifying the plugin by a script that is
# moving out of it would have left the probe keyed to an absence.
#
# THE NAME IS CHECKED, NOT JUST THE MANIFEST'S EXISTENCE, and that is the whole
# of why this is a function rather than a `[ -f ]`. The probe globs
# `~/.claude/plugins/{marketplaces,cache}/*/*/*/`, where EVERY installed plugin
# carries a `plugin.json` — so an existence test would resolve whichever
# unrelated plugin the glob reached first and report it as priest-crusher.
#
# A malformed or name-less manifest is a SKIP, never a failure: `jq -r` prints
# nothing and exits non-zero on unparseable input, `// empty` covers a valid
# manifest with no name, and stderr is discarded — so the candidate simply does
# not match and the caller carries on to the next one. A probe that aborted
# mid-glob on one broken plugin would make an unrelated install fatal to every
# priest command.
priest_is_plugin_root() {
  local d="${1:-}" name
  [ -n "$d" ] || return 1
  [ -f "$d/.claude-plugin/plugin.json" ] || return 1
  name="$(jq -r '.name // empty' "$d/.claude-plugin/plugin.json" 2>/dev/null || printf '')"
  [ "$name" = "priest-crusher" ]
}

priest_plugin_root() {
  local c pin
  # The pin may now come from config.json as well as the environment, so an
  # install can record where the plugin is once instead of every shell needing
  # the export. The PIN SEMANTICS are unchanged and deliberately so: whichever
  # level supplied it, a value that does not carry the marker fails rather
  # than falling through to a probe. A configured pin that silently resolved to
  # a different checkout would be the same defect as an exported one.
  pin="$(priest_setting plugin_root "")"
  if [ -n "$pin" ]; then
    if priest_is_plugin_root "$pin"; then
      ( cd "$pin" && pwd )
      return 0
    fi
    return 1
  fi
  # The vendored copy first — it is the implementation this repo owns.
  #
  # The named sibling and named-cache probes were removed with the rename: they
  # resolved a directory named for the deprecated plugin, and renaming someone
  # else's checkout from here is not this repo's business. The cache probe is
  # replaced by a GLOB rather than dropped, because dropping it was wrong: the
  # marketplace cache on a real machine does hold an installed plugin, and
  # removing the probe broke a test fixture that had been resolving through it.
  # A comment claiming the path "never existed" was written before that was
  # checked — it existed, with six versions in it.
  #
  # Matching on the plugin's OWN MANIFEST rather than on a directory name is
  # what makes this survive the next rename: the candidate is whatever declares
  # itself priest-crusher, whatever its directory is called. It used to match on
  # the enumerator for the same reason, and that file is now moving out of the
  # plugin — see priest_is_plugin_root.
  #
  # NOTE, so nobody debugs this twice: a marketplace copy of the DEPRECATED
  # plugin will not match, because its manifest names the old plugin. That is a
  # consequence of the rename, not a bug in the probe — priest reads
  # priest-crusher now, and an old install is reached by pinning
  # PRIEST_PLUGIN_ROOT at it, which bypasses this loop entirely.
  for c in \
    "$(priest_repo_root)/plugins/priest-crusher" \
    "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/plugins/marketplaces/*/ \
    "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/plugins/cache/*/
  do
    [ -n "$c" ] || continue
    c="${c%/}"
    priest_is_plugin_root "$c" || continue
    ( cd "$c" && pwd )
    return 0
  done
  # The nested layout, which is the one a real machine actually has. The globs
  # above are one level too shallow to see it: an installed plugin lives at
  # `<marketplaces|cache>/<marketplace>/<plugin>/<version>/`, so on this machine
  # every shallow candidate failed the probe while the enumerator sat at
  # `cache/priest-crusher-plugin/priest-crusher/0.41.0/hooks/`. The shallow probes are kept
  # rather than replaced — a flat install is still legal, and they are what the
  # existing fixtures resolve through.
  #
  # bin/priest-contract-drift already knew this depth (it reads the version out
  # of the same path segment to report what is cached); the knowledge just never
  # reached the probe.
  while IFS= read -r c; do
    [ -n "$c" ] || continue
    ( cd "$c" && pwd )
    return 0
  done < <(priest_plugin_nested_candidates)
  return 1
}

# Nested priest-crusher installs, newest version first, marketplaces before
# cache. One path per line, no trailing slash.
#
# It used to take a MARKER FILE as an argument and file-test it. The marker is
# now the plugin's own manifest and its `.name`, which is not a file test — so
# the check moved into priest_is_plugin_root and the parameter went with it.
# Filtering here rather than in the caller is what keeps the promise below that
# only real candidates reach the sort.
#
# Filtering on the marker BEFORE sorting rather than after is what keeps this
# honest. A depth-3 glob over ~/.claude/plugins matches ~80 directories on a real
# machine — `marketplaces/<mp>/skills/<skill>`, `hooks/lib`, and every other
# incidental subdirectory of a FLAT install. Sorting that list by version and
# handing it to the caller would rank `lib` against `0.41.0` and call the result
# an ordering. Only real candidates reach the sort.
#
# Two orderings matter, and neither is glob order:
#
#   - VERSION order, not lexicographic. `0.9.0` sorts AFTER `0.41.0` as a string,
#     so a plain glob prefers the older tree on any clone holding more than one
#     version — and the cache does hold them (four copies of one plugin here).
#   - marketplaces BEFORE cache, preserved from the shallow probe above. Ranking
#     the two trees together by version would let a stale cache copy outrank an
#     installed one, which is a different policy than the one already in force.
priest_plugin_nested_candidates() {
  local pdir tree d
  pdir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins"
  for tree in marketplaces cache; do
    for d in "$pdir/$tree"/*/*/*/; do
      d="${d%/}"
      priest_is_plugin_root "$d" || continue
      printf '%s\t%s\n' "${d##*/}" "$d"
    done | sort -t"$(printf '\t')" -k1,1 -V -r | cut -f2
  done
}

# Fix/review loop cap for an effort tier.
#
# Sourced from the plugin's own hooks/lib/loop-budget.sh when available, so the
# numbers cannot drift from the authority that enforces them. The fallback table
# is pinned to the same source and is what bin/priest-contract-drift checks.
priest_tier_cap() {
  local tier="${1:-standard}" plugin lb
  plugin="$(priest_plugin_root 2>/dev/null || true)"
  lb="$plugin/hooks/lib/loop-budget.sh"
  if [ -n "$plugin" ] && [ -f "$lb" ]; then
    # shellcheck disable=SC1090
    if ( set +u; . "$lb" >/dev/null 2>&1; declare -F lb_cap_for_tier >/dev/null ) 2>/dev/null; then
      ( set +u; . "$lb" >/dev/null 2>&1; lb_cap_for_tier "$tier" )
      return 0
    fi
  fi
  case "$tier" in
    light)   printf '2' ;;
    heavy)   printf '6' ;;
    *)       printf '4' ;;
  esac
}

# Enumerate runs in ONE target clone via the plugin's read-only enumerator.
# Emits a JSON array.
#
# The enumerator scans `git worktree list` for the clone it is INVOKED FROM, not
# the clone the plugin lives in. priest dispatches for other repositories, so the
# target is always explicit — running it from priest's own directory finds
# nothing, which reads as "no runs pending" and is the wrong kind of silence.
# Report top-level keys a record carries that its schema does not declare.
#
# WHY THIS EXISTS AT ALL. Every schema in lib/schema/ declares
# `"additionalProperties": false` at its root, and until this function nothing
# enforced it. Four commands validate against one of those schemas — dispatch,
# context, decompose and report — and all four accepted a record carrying an
# arbitrary unknown top-level key at exit 0, because each is hand-rolled bash
# checking required fields and a few enums rather than executing the schema. The
# constraint was declared in ten files and honoured in none.
#
# It reads `properties | keys` rather than restating the field list, so a command
# cannot drift from the schema it claims to enforce — the drift being the thing
# that produced the defect.
#
# It is a NO-OP unless the schema asks for the constraint. That keeps it a reader
# of the schema rather than a policy of its own: a schema that permits extra keys
# gets them.
#
# NOTE ON SCOPE, so nobody reads more into this than it does. It enforces exactly
# one constraint, at the ROOT only. Nested `additionalProperties`, `type`,
# `pattern` and the rest are still unenforced — no JSON-Schema validator is
# reachable here (jq is the only tool, and there is no package manifest), and a
# partial hand-rolled imitation of the rest is precisely how the original defect
# arose. `patternProperties` at the root would also need consulting; no schema
# has one there today, and that is luck of scope rather than handling.
#
# Prints the offending keys, one per line, and returns 1. Returns 0 silently when
# the record is clean or the schema does not ask.
priest_schema_unknown_keys() {
  local schema="${1:?priest_schema_unknown_keys needs a schema path}" \
        file="${2:?priest_schema_unknown_keys needs a file path}" n
  # `has()`, never `// false`: in jq the alternative operator treats `false` like
  # `null`, so `.additionalProperties // "absent"` reports EVERY schema here as
  # absent. That misread is the same shape as the bug this function fixes, and it
  # cost a survey before it was caught.
  jq -e 'has("additionalProperties") and .additionalProperties == false' "$schema" >/dev/null 2>&1 \
    || return 0
  # A record that is not an object has no keys to compare, and `keys` would error
  # on it. Refused rather than passed through: an array where an object belongs is
  # exactly the malformed input this is here to catch.
  jq -e 'type == "object"' "$file" >/dev/null 2>&1 || {
    printf '(the record is a JSON %s, not an object)\n' "$(jq -r 'type' "$file" 2>/dev/null || echo 'value that will not parse')"
    return 1
  }
  # THE COUNT DECIDES, NOT THE TEXT, and each key is printed @json-encoded. Both
  # halves close a real bypass rather than tidying:
  #
  #   - `$(...)` strips ALL trailing newlines, so a record whose only undeclared
  #     key is the string "\n" produced empty output, `[ -n "$extra" ]` read it as
  #     clean, and the function returned 0. The key was there; the transport ate
  #     it. Asking jq for a NUMBER cannot be eaten that way. This is the same
  #     class as the `//` versus `has()` trap in the guard above, one layer lower:
  #     trusting the transport instead of the payload.
  #   - The callers loop over this output with `while read`, so a key CONTAINING a
  #     newline would have arrived as two lines and reported one fake finding
  #     beside a real one. `@json` makes every key exactly one line, and renders
  #     an invisible one as "\n" rather than as blank space in a diagnostic.
  n="$(jq -r --slurpfile sch "$schema" \
    '($sch[0].properties // {} | keys) as $known | (keys - $known) | length' "$file" 2>/dev/null)" || return 0
  case "$n" in ''|0) return 0 ;; esac
  jq -r --slurpfile sch "$schema" \
    '($sch[0].properties // {} | keys) as $known | (keys - $known)[] | @json' "$file" 2>/dev/null
  return 1
}

# THE ENUMERATOR IS PRIEST'S OWN COMMAND, and this function no longer resolves the
# plugin to reach it. It used to execute the plugin's resume-list hook, which meant
# priest could not answer "which runs are on this clone" — its own question —
# without first locating the workflow. `bin/priest-run-list` is that script, moved.
#
# The old invocation is DESCRIBED here rather than quoted, and must stay that way:
# `tests/no-silent-invocation.test.sh` greps lib/ and bin/ for the SHAPE of a
# plugin-script execution and cannot tell a live call from one inside a comment. A
# comment quoting the literal keeps that sweep matching, so it reports an execution
# that no longer exists — a comment able to falsify the test that guards it.
#
# Two consequences worth stating, because each was a real cost:
#   - priest no longer executes ANY plugin script. `tests/no-silent-invocation.test.sh`
#     asserts that set is EMPTY, where it used to assert "exactly one".
#   - the `priest_plugin_root` call is gone from this path, so enumerating runs no
#     longer fails on a clone where the plugin cannot be located at all.
priest_enumerate_runs() {
  local repo="${1:?priest_enumerate_runs needs a target repo path}" self
  # $PRIEST_RUN_LIST is a TEST SEAM, and it exists because the failure this
  # function must not have — reporting "no runs" when it could not look — became
  # untestable the moment the lookup stopped going through $PRIEST_PLUGIN_ROOT.
  # tests/enumerate-runs.test.sh had exercised it by pointing the plugin root at
  # /nonexistent; with the enumerator resolved from this file's own directory
  # there was no way to make it absent without copying the tree.
  self="${PRIEST_RUN_LIST:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../bin" 2>/dev/null && pwd)/priest-run-list}"
  # A MISSING ENUMERATOR IS A FAILED LOOKUP, NOT AN EMPTY ANSWER, and it dies here
  # for the same reason the plugin lookup it replaced did. Returning `[]` would be
  # indistinguishable from "this clone has no runs" — the caller prints "no runs
  # found" and the user believes it. That is the exact confusion
  # tests/enumerate-runs.test.sh exists to catch, and it caught this: the first
  # draft of this move returned `[]` here and two assertions went red.
  [ -x "$self" ] || priest_die "cannot locate the run enumerator at bin/priest-run-list"
  [ -d "$repo" ] || { printf '[]'; return 0; }
  ( cd "$repo" && bash "$self" --json 2>/dev/null ) || printf '[]'
}

# Enumerate runs across SEVERAL target clones, annotating each row with the clone
# it came from, and emit one merged JSON array.
#
# THE POINT OF THIS FUNCTION IS THE ERROR PATH, not the merge. `priest_die` inside
# `priest_enumerate_runs` runs in whatever subshell the caller put it in, so a
# caller that reads it as a PIPELINE ELEMENT — `priest_enumerate_runs "$t" | jq …`
# — loses the status twice over: once to the pipe, once to the outer `done | jq -s`.
# The result was `[]`, and `[]` is indistinguishable from a clone that genuinely
# holds no runs. Measured before this existed: an unlocatable plugin and an empty
# clone printed the SAME `no runs found.` at exit 0.
#
# So the enumeration is a command-substitution ASSIGNMENT here, whose status the
# shell does propagate, and the die names the target rather than only the plugin —
# with several targets, which one failed is half the diagnosis.
#
# Seven callers already spell this guard out inline (priest-estimator, priest-report,
# priest-send twice, priest-rework, priest-void-floor); this is that same pattern for
# the callers that take more than one target, so it cannot be adopted in one and
# missed in the other again.
#
# The failure is ALL-OR-NOTHING across targets, deliberately: a reading that cannot
# be trusted must not be presented as a partial one. That is a behaviour change for a
# legitimate multi-target caller, and it is the intended direction.
priest_enumerate_runs_targets() {
  local t one parts=()
  for t in ${@+"$@"}; do
    # RETURN, never priest_die. The caller reads this function through a command
    # substitution, so a die here would run in that subshell and kill it rather
    # than the script — which is the very defect this function exists to close.
    # It would also file a SECOND error row on top of the one the inner die just
    # recorded. So: name the target, hand the status back, and let the caller stop.
    if ! one="$(priest_enumerate_runs "$t")"; then
      printf 'priest: cannot enumerate runs in %s — refusing to report an unreadable clone as '\''no runs'\''\n' "$t" >&2
      return 1
    fi
    # jq's own stderr stays suppressed, exactly as it was in the inline loops this
    # replaced — a raw `jq: parse error: Invalid numeric literal at line 1, column
    # 4` is noise the reader cannot act on. What changed is the STATUS, not the
    # redirect: a target whose run list cannot be parsed used to contribute nothing
    # and let the whole enumeration succeed, which is the same "unreadable read as
    # empty" this function exists to stop, arriving one stage later.
    if ! one="$(printf '%s' "$one" | jq -c --arg repo "$t" '[ .[] | . + {priest_repo: $repo} ]' 2>/dev/null)"; then
      printf 'priest: cannot read the run list for %s — the enumerator returned something jq could not parse\n' "$t" >&2
      return 1
    fi
    parts+=( "$one" )
  done
  printf '%s\n' ${parts[@]+"${parts[@]}"} | jq -s -c 'add // []'
}

# Seconds since a run's STATE.json was last WRITTEN, or -1 if that cannot be read.
#
# This is the only truthful "is the run moving right now" signal, and it is
# deliberately NOT the enumerator's last_activity_ts. That field is
# `(($lastat | fromdateiso8601?) // $mtime)` (`bin/priest-run-list`) — it
# PREFERS a timestamp the run wrote about itself and falls back to mtime only when
# that is unparseable. A run whose history entries are stamped at midnight reports
# "10h ago" for a file written seconds ago, which is exactly the case observed on
# the first live poll. Narrated activity is not observed activity.
#
# `stat -f` is BSD/macOS, `stat -c` is GNU; try both rather than assume a platform.
priest_state_age_sec() {
  local f="$1" m now age
  m="$(stat -f %m "$f" 2>/dev/null)" || m="$(stat -c %Y "$f" 2>/dev/null)" || true
  case "${m:-}" in ''|*[!0-9]*) printf -- '-1'; return 0 ;; esac
  now="$(date +%s)"
  age=$(( now - m ))
  # A future mtime means clock skew, not a stale run. Treat it as just-written:
  # the conservative reading, since it keeps a live turn out of the corpus.
  [ "$age" -lt 0 ] && age=0
  printf '%s' "$age"
}

# What a human's label is compared against — the ONE definition, shared.
#
# `outcome` records how a decision ROUTED; for most classes that is also what
# priest recommended, so the label can be compared against it directly. Two
# classes break that:
#
#   judge     — says only "this class gets judged", never what the judge said.
#   escalate  — says only "a human was asked". Comparing a label against it makes
#               every escalation agree with itself, which measures nothing: the
#               human's answer is approve/reject/descope, and the row's `verdict`
#               is what priest WOULD have answered (DESIGN §5, R33).
#
# Defined here because three commands need the same answer and a copy that drifts
# is how a fail-open survives — the exact lesson bin/priest-analyze records about
# itself. It had already happened to THIS rule: priest-shadow and priest-label
# carried the judge conditional while priest-analyze compared `.human == .outcome`,
# so a plan-approval row labelled `approve` scored there as a disagreement.
PRIEST_REC_JQ='if .outcome == "judge" or .outcome == "escalate" then .verdict else .outcome end'

PRIEST_CI_JQ=$(cat <<'PRIEST_CI_JQ_EOF'
# ---------------------------------------------------------------------------
# Exact binomial (Clopper–Pearson) intervals, as jq defs. ONE definition.
# ---------------------------------------------------------------------------
#
# WHY THIS EXISTS. Every rate this repo publishes was a bare point estimate.
# R8 makes the report name the sample a number came from, and the sample size is
# printed everywhere — but `n` beside a rate is not the same information as the
# range the rate is consistent with, and a reader who is handed `35%` reads a
# precision the data does not carry. Measured on the repo's own published
# baselines: Q1 rework 16/45 = 35% is [21.9%, 51.2%], a 29-point span; Q4 void
# floor 10/45 = 22% is [11.2%, 37.1%]; agreement 8/9 = 88% is [51.8%, 99.7%].
# Three of those spans are wider than the difference anyone would act on.
#
# CLOPPER–PEARSON RATHER THAN WILSON, and the choice is load-bearing here. The
# readings this repo needs most are at the edges — 0 disagreements out of n, or
# n-of-n approvals — and Wilson's closed form understates the interval exactly
# there: at k=n it returns an upper bound below 1 for a sample that cannot
# exclude 1. The whole point of B2's arithmetic ("what does a clean run to the
# exit gate actually license?") is the upper bound at k=0, so an approximation
# that is wrong at the boundary is wrong where it is used.
#
# Implemented by bisection on the binomial CDF rather than via an incomplete-beta
# routine, because jq has no gamma function. The CDF terms are generated
# iteratively — t(0) = (1-p)^n, t(i+1) = t(i) * (n-i)/(i+1) * p/(1-p) — which
# avoids computing a binomial coefficient that overflows for the n this corpus
# will reach. 200 bisection steps is far past double precision; it is cheap and
# the loop bound is what makes it obviously terminating.
#
# `p` is clamped away from 0 and 1 inside the CDF so the iterative ratio never
# divides by zero; the bisection brackets are what carry the exact endpoints
# (k=0 ⇒ lower is 0, k=n ⇒ upper is 1), which are returned directly rather than
# converged to.
def _binom_cdf(k; n; p):
  (k) as $k | (n) as $n | (p) as $p
  | if $p <= 0 then (if $k >= 0 then 1 else 0 end)
  elif $p >= 1 then (if $k >= $n then 1 else 0 end)
  else
    ($p / (1 - $p)) as $r
    | reduce range(0; $k + 1) as $i
        ({ t: (pow(1 - $p; $n)), s: 0 };
         { t: (.t * ($r * ($n - $i) / ($i + 1))), s: (.s + .t) })
    | .s
  end;

# Lower endpoint of the 1-a two-sided exact interval. Solves
# P(X >= k | p) = a/2 for p; that probability rises with p, so bisect upward.
# k, n and a are BOUND TO VARIABLES FIRST, and that is not tidiness.
# A jq def parameter is a closure re-evaluated against whatever `.` is at the
# point of use, and the point of use here is inside a `reduce` whose `.` is the
# bisection accumulator `{lo, hi}`. Passing `cp_upper95(.dis; .n)` from a
# surface-group object therefore evaluated `.dis` against `{lo, hi}` and got
# null — "null (null) number required", with the reading silently truncated.
def cp_lower(k; n; a):
  (k) as $k | (n) as $n | (a) as $a
  | if $n <= 0 then null
  elif $k <= 0 then 0
  else
    reduce range(0; 200) as $_ ({ lo: 0, hi: 1 };
      (((.lo + .hi) / 2) as $m
       | if (1 - _binom_cdf($k - 1; $n; $m)) > ($a / 2)
         then .hi = $m else .lo = $m end))
    | (.lo + .hi) / 2
  end;

# Upper endpoint. Solves P(X <= k | p) = a/2, which falls with p.
def cp_upper(k; n; a):
  (k) as $k | (n) as $n | (a) as $a
  | if $n <= 0 then null
  elif $k >= $n then 1
  else
    reduce range(0; 200) as $_ ({ lo: 0, hi: 1 };
      (((.lo + .hi) / 2) as $m
       | if _binom_cdf($k; $n; $m) > ($a / 2)
         then .lo = $m else .hi = $m end))
    | (.lo + .hi) / 2
  end;

# The ONE-SIDED 95% upper bound, which is the reading the promotion gate needs.
#
# The two-sided interval answers "what range is this rate consistent with"; the
# gate asks only "how bad could the disagreement rate be, at worst" — nobody is
# ever blocked by a class agreeing MORE than observed. Spending half the alpha on
# a lower bound nobody reads makes the upper bound looser than the evidence
# supports: from 0 disagreements in 9, the two-sided upper is 33.6% and the
# one-sided is 28.3%.
def cp_upper95(k; n): (k) as $k | (n) as $n | cp_upper($k; $n; 0.10);

# The rendering, so the format cannot drift between call sites. An interval is
# printed to one decimal place and never as a bare percentage: the brackets are
# the signal that the point estimate is not the finding.
def cp_ci(k; n):
  (k) as $k | (n) as $n
  | if $n <= 0 then "n=0 — no interval"
    else "[\((cp_lower($k; $n; 0.05) * 1000 | round) / 10)%, \((cp_upper($k; $n; 0.05) * 1000 | round) / 10)%]"
    end;
PRIEST_CI_JQ_EOF
)

# A stable fingerprint of the routing-relevant slice of a run's state. Two reads
# of the same undisturbed surface produce the same signature, which is what makes
# the shadow log idempotent instead of one row per poll.
# --- replacing a file that already exists -------------------------------------
#
# ONE definition, because there were four copies of the wrong version. The shape
# everywhere in bin/ was:
#
#   jq ... "$target" > "$tmp" || priest_die "failed to write"
#   cat "$tmp" > "$target"
#
# — a GUARDED jq followed by an UNGUARDED `cat` that does the actual mutation. `>`
# truncates the target before a single byte is written, and with no `set -e` a
# failed or partial copy printed success and exited 0. On `decisions.jsonl` that
# empties the calibration corpus; on `.priest.json` it drops the gate keys, and a
# policy reverting to a default is a change in what priest is authorised to do,
# reported as a successful `set`.
#
# `mv` is atomic within a filesystem, so the target is either the old bytes or the
# new ones and never a truncated prefix. The mode has to be restored explicitly:
# mktemp creates 0600, and mv carries the temp file's mode across with it.
#
# NOT A LOCK. `grep -rn flock bin/ lib/` still returns nothing, and this helper
# does not change that: a read-modify-write against a file some other process is
# appending to still loses the appended rows. What it does remove is the window in
# which the file is EMPTY, which is the difference between losing the rows written
# during one jq invocation and losing all of them.
priest_replace_file() {
  local tmp="$1" target="$2" mode="${3:-644}"
  [ -f "$tmp" ] || priest_die "internal: no staged file at $tmp"
  chmod "$mode" "$tmp" || priest_die "cannot set mode on $tmp"
  mv "$tmp" "$target" || priest_die "cannot replace $target"
}

# --- run identity is (repo, state_sig), never state_sig alone -----------------
#
# The signature below fingerprints a run's STATE.json. It cannot include the repo,
# because STATE.json does not carry one — all 60 corpus files lack the field, and
# the value the ledger records is derived by the caller from git. So the SIGNATURE
# is repo-blind by construction, and every consumer of it must supply the repo
# itself. `lib/schema/decisions.schema.json` already says so:
#
#   "priest polls other repositories, so run identity is (repo, branch) and not
#    branch alone."
#
# Why this is load-bearing rather than tidy. At a plan gate nearly every field in
# the slice is null or zero, so the signature reduces to roughly
# {branch, phase, approved, ena} — and two clones on the same branch name at the
# same gate produce the SAME 16 hex characters. Measured: two fixtures differing
# only in repo both hash to one value. Three things then break, and each was
# reproduced: `priest-label` rewrote EVERY matching row, writing one human's
# answer onto another run's decision and fabricating a disagreement nobody
# expressed; `priest-decide` overwrote run A's snapshot with run B's, so the blind
# label was later formed against the wrong plan (R28); and `priest-shadow`
# dedupped run B's decision away entirely.
#
# This helper is the one definition of the composite key, so the three consumers
# cannot drift on the separator. \037 is the unit separator — the same one
# priest-shadow's reader uses — and it cannot occur in a path or in a hex digest.
priest_row_key() {
  printf '%s\037%s' "${1:-}" "${2:-}"
}

# The same key read back off a ledger row, as a jq expression. Kept here beside
# the shell form for the same reason: a second copy of the separator is a drift
# that silently sends every future label to the wrong row.
PRIEST_ROW_KEY_JQ='((.repo // "") + "\u001f" + (.state_sig // ""))'

priest_state_signature() {
  local state="$1"
  jq -S -c '{
    branch, phase, approved,
    ena: .expected_next_action,
    fix: .iteration.fix, review: .iteration.review,
    self_verify: .gates.self_verify.passed,
    gate_a: .gates.gate_a.passed,
    code_review: .gates.code_review.passed,
    gate_b: .gates.gate_b.passed,
    merge_acked: .gates.merge.acked,
    acked_through: .gates.loop_budget.acked_through,
    history_n: ((.history // []) | length),
    assumptions_n: ((.assumptions // []) | length),
    checks_n: ((.checks // []) | length),
    passes_n: ((.gates.gate_b.passes // []) | length),
    rounds_n: ((.gates.code_review.rounds // []) | length),
    clarify_pending: .clarify_forward_pending.pending
  }' "$state" 2>/dev/null | shasum -a 256 2>/dev/null | cut -c1-16
}

# --- the operator log -------------------------------------------------------
#
# WHY THIS EXISTS AS A HELPER AND NOT AS TWO INLINE jq CALLS. The two callers
# (priest-amend, priest-withhold) are the two commands that used to write
# operator rows into `decisions.jsonl` under surface values that were never in
# `lib/schema/decisions.schema.json`'s enum. Both were hand-rolled `jq -n`
# blocks, and both had drifted from the schema in their own direction — one put a
# string in `evidence` where every other row has an object, both stamped
# `confidence: 1.0` on an action nobody had judged, and both wrote
# `plugin_version: "unknown"`, which priest-send already has a guard calling an
# absence wearing a value's clothes. Two copies is how that happened. One copy is
# the fix, and `lib/schema/operations.schema.json` is what it is a copy OF.
#
# The resolved repo-local store directory, for the writer AND every reader.
#
# ONE implementation, because the writer and the reader disagreeing about this
# path is the whole defect: whichever of them was invoked from a different
# directory looked somewhere the other had never written. A reader that
# re-derived the path itself would be free to drift again.
#
# An absolute `repo_store` is taken at its word; a relative one — the default
# `.priest` — is anchored to the clone the run lives in.
priest_repo_store_dir() {
  local hint="${1:-}" store root
  store="$(priest_setting repo_store .priest)"
  case "$store" in
    /*) printf '%s' "$store" ;;
    *)  # Propagate the refusal rather than anchoring somewhere plausible: a hint
        # that does not resolve must stop the write, not redirect it.
        root="$(priest_run_repo_root "$hint")" || return 1
        printf '%s/%s' "$root" "$store" ;;
  esac
}

# AN OPERATOR ACTION IS NOT A DECISION. Nobody was absent and nothing was
# answered in a human's place, so there is no counterfactual answer to label the
# row against — which means it cannot enter the corpus every published agreement
# rate is computed over, nor count toward Step 1's exit criterion. That is the
# whole reason for the separate store; the schema's description carries the
# argument in full.
#
# Usage: priest_record_operation <run> <op> <reason> [note] [repo-hint]
# Writes one row to "<repo>/$(priest_setting repo_store .priest)/operations.jsonl",
# where <repo> is the clone the RUN lives in — resolved from the hint (a
# worktree path, or the directory holding the run's state) via
# priest_run_repo_root, and falling back to the enclosing clone of the CWD.
#
# `repo_store` used to be joined to nothing at all, so a bare `.priest` was
# resolved by the shell against the process working directory. The write and the
# read then disagreed whenever the operator moved: `cd docs && priest-withhold
# --list` reported no holds in a clone that had them, because it looked under
# docs/.priest/. A silent wrong answer, not an error.
#
# Returns 0 on success, non-zero if the row could not be written. The CALLER
# decides whether that is fatal — for both current callers it is not, because
# the operator action itself has already happened and failing the command after
# the fact would report a rollback that did not occur.
priest_record_operation() {
  local run="$1" op="$2" reason="$3" note="${4:-}" hint="${5:-}" store root row
  case "$op" in
    amend-directive|withhold|suggestion-offered|suggestion-applied) ;;
    # Refused rather than written, and refused HERE rather than at the call site:
    # the same closed-vocabulary rule bin/priest-final-review applies to its
    # verdicts, for the same reason. An out-of-vocabulary op that got stored is
    # how `decisions.schema.json`'s enum came to be missing three values that
    # were being written to it.
    *) priest_die "priest_record_operation: unknown op '$op' — add it to lib/schema/operations.schema.json, here, and to tests/lifecycle-skills.test.sh in one commit" ;;
  esac

  store="$(priest_repo_store_dir "$hint")" || return 1
  [ -d "$store" ] || mkdir -p "$store" 2>/dev/null || return 1

  # `operator` is $USER or null — never the "unknown" string. An empty or unset
  # environment is an absence, and the string form is the one shape that reads as
  # a value downstream.
  row="$(jq -c -n \
    --arg at "$(date -u +'%Y-%m-%dT%H:%M:%SZ')" \
    --arg run "$run" --arg op "$op" --arg reason "$reason" --arg note "$note" \
    --arg operator "${USER:-}" \
    '{schema: 1, at: $at, run: $run, op: $op, reason: $reason,
      operator: (if ($operator | length) > 0 then $operator else null end),
      note: (if ($note | length) > 0 then $note else null end)}')" || return 1

  printf '%s\n' "$row" >> "$store/operations.jsonl"
}

# --- the dispatch workspace ---------------------------------------------------
#
# A DISPATCH IS NOT A DECISION, and this is not a fifth ledger. The four stores
# above are append-only records of things that happened, read back as corpora
# every published rate is computed over; a dispatch record is a mutable
# workspace note for one `/priest` invocation, holding where priest got to in
# its own protocol and which stage artifacts it produced. Opening one answers
# nothing in a human's place, so it must not reach any denominator (R49), and
# nothing sends it.
#
# It is keyed on a DISPATCH ID rather than on `(repo, state_sig)` because of an
# ordering fact rather than a preference: priest-lurker and priest-ripper run at Phase 0c,
# before Phase 1 hands the task over, so at the moment their artifacts exist
# there is no branch and no STATE.json to key them on. The run's branch is
# recorded into the dispatch once it exists.

# priest_dispatch_root [repo-hint]
#
# The directory holding every dispatch for one clone. Resolved exactly the way
# priest_repo_store_dir resolves `repo_store`, and for the reason recorded
# there: a relative store joined to nothing at all is resolved by the shell
# against the process working directory, so the write and the read disagree the
# moment the operator cd's somewhere else.
priest_dispatch_root() {
  local hint="${1:-}" store root
  store="$(priest_setting dispatch_store .priest/dispatch)"
  case "$store" in
    /*) printf '%s' "$store" ;;
    *)  root="$(priest_run_repo_root "$hint")" || return 1
        printf '%s/%s' "$root" "$store" ;;
  esac
}

# priest_dispatch_dir <id> [repo-hint]
#
# One dispatch's own directory. The id is validated here rather than at the call
# site: it names a directory, so an id carrying a slash or a `..` is a path
# traversal in a command that creates directories.
priest_dispatch_dir() {
  local id="${1:-}" root
  case "$id" in
    ''|*/*|*..*) return 1 ;;
  esac
  root="$(priest_dispatch_root "${2:-}")" || return 1
  printf '%s/%s' "$root" "$id"
}

# priest_dispatch_id <task>
#
# `<task-slug>-<UTC compact timestamp>`. The timestamp is part of the id rather
# than a field beside it so two dispatches of the same task text cannot collide
# — the same property bin/priest-decide gives a snapshot filename.
#
# The slug is derived from the task's first words and is a CONVENIENCE for
# reading `ls`; the task itself is stored verbatim in the record and nothing
# reconstructs it from here.
priest_dispatch_id() {
  local task="${1:-}" slug
  # NEWLINES ARE FLATTENED FIRST, and that is a correctness fix rather than
  # tidying. `sed` and `cut` are line-oriented, so a multi-line task produced a
  # slug — and therefore an ID, and therefore a DIRECTORY NAME — with a literal
  # newline inside it. Everything downstream enumerates that store one path per
  # line, so a single dispatch then read as TWO records: `priest-attach` rendered
  # two rows and reported a record count one too high, and `priest-dispatch
  # --list` split it the same way. Observed on a real dispatch whose task text ran
  # to two lines, and the record had to be renamed by hand to be addressable at
  # all. Fixing it at the point the id is MINTED is what makes the invariant
  # hold for every reader at once, rather than teaching each enumerator to cope.
  slug="$(printf '%s' "$task" \
    | tr '\n\r' '  ' \
    | tr '[:upper:]' '[:lower:]' \
    | sed -e 's/[^a-z0-9]\{1,\}/-/g' -e 's/^-*//' -e 's/-*$//' \
    | cut -c1-40 | sed -e 's/-*$//')"
  [ -n "$slug" ] || slug="dispatch"
  printf '%s-%s' "$slug" "$(date -u +'%Y%m%dT%H%M%SZ')"
}

# ─────────────────────────────────────────────────────────────────────────────
# DID A RUN'S WORK LAND, AND AS WHICH COMMITS
#
# Shared because two quality signals need the identical answer and a second copy
# would drift. Q1 (`bin/priest-rework`) asks whether a later commit modified the
# lines a run added; Q2 (`bin/priest-reversal`) asks whether one of those commits
# was reverted. Both questions are meaningless until "which commits on the default
# branch ARE this run" is resolved, and both are wrong in the same direction if it
# is resolved badly — a run reported as never-landed is reported as nothing to
# measure, which reads exactly like a clean corpus.
#
# These three functions were `bin/priest-rework`'s, and every comment below was
# earned there against real corpora. They are moved rather than copied for the
# reason CLAUDE.md gives about two copies of one rule: the copy is the one that
# drifts, and here it would drift into a fail-open.
#
# ONE THING DID CHANGE IN THE MOVE: every `git` call below now goes through
# `priest_git`. `bin/priest-rework` is on the GIT_ENV_EXEMPT list in
# tests/no-silent-invocation.test.sh and these calls were bare there; `lib/` is
# not exempt, and should not be. An inherited GIT_DIR would otherwise redirect
# the blame, log and rev-list these run on — which is the whole of how a run is
# placed on the default branch, so a misdirected one does not error, it answers
# about a different repository. The guard's own note says this file was the one
# most likely to be converted next; moving the code is what converted it.

# --- the default branch -------------------------------------------------------
# Resolved, never assumed to be `main`: a clone on `master`, or one whose work lands
# on a release branch, would otherwise report every run as never-landed — a fail-open
# that looks exactly like a clean corpus.
priest_default_branch() { # <repo>
  local r="$1" d
  d="$(priest_git -C "$r" symbolic-ref --short -q refs/remotes/origin/HEAD 2>/dev/null)" \
    && { printf '%s' "${d#origin/}"; return 0; }
  for c in main master trunk; do
    priest_git -C "$r" rev-parse --verify -q "$c" >/dev/null 2>&1 && { printf '%s' "$c"; return 0; }
  done
  return 1
}
# --- how a run's work reaches the default branch ------------------------------
#
# THREE PATHS, and building only the first is why the first version of this tool
# reported "0 measurable" across a repo with 155 landed changes. Checking the data
# rather than the assumption is the whole lesson (R21, four prior instances):
#
#   direct  the branch tip is an ancestor of the default branch and has commits
#           above the merge-base. The commits themselves landed.
#   merge   a "Merge pull request #N from org/<branch>" commit exists. The branch
#           side of that merge is the run's commits — precise, like `direct`.
#   squash  a commit on the default branch whose subject ends `(#N)` for the PR in
#           `pr_url`. The branch commits never landed; ONE new commit carries the
#           work, and blame attributes to that commit.
#
# Order is direct, merge, squash — most precise first. `squash` is last because it
# collapses a run into a single sha, so line-level provenance points at the squash
# rather than at the run's own commit. That is still correct attribution of the
# LANDED lines, which is what Q1 asks about, and the path is recorded so a reading
# can be filtered by how it was resolved.
#
# A ref reset to the default branch resolves to no commits under `direct` and looks
# unmerged — three runs in one clone did exactly that. Without `merge`/`squash` they
# would have been reported as never-landed, which reads as "nothing to measure"
# rather than as "the mapping failed".
priest_pr_number() { # <pr_url>
  printf '%s' "${1:-}" | sed -n 's|.*/pull/\([0-9][0-9]*\).*|\1|p'
}

priest_landed_commits() { # <repo> <branch> <default> <pr> -> "<path>\t<sha8> <sha8> ..."
  local r="$1" br="$2" def="$3" pr="$4" tip commits msha

  tip="$(priest_git -C "$r" rev-parse --verify -q "$br" 2>/dev/null \
         || priest_git -C "$r" rev-parse --verify -q "origin/$br" 2>/dev/null || printf '')"

  # MERGE first, and the order matters: merging makes the branch tip an ancestor of
  # the default branch, so `direct` would fire and return only the tip, silently
  # dropping the run'"'"'s other commits that the merge'"'"'s branch side carries in full.
  #
  # "Merge pull request #N from <org>/<branch>". Matched on the branch name after the
  # org, compared for EQUALITY rather than by regex, so `fix/a` cannot match `fix/ab`
  # and a branch containing regex metacharacters cannot misfire. No gensub: that is a
  # GNU-awk extension and macOS ships BWK awk, where it is a hard error.
  msha="$(priest_git -C "$r" log --merges --format='%H%x09%s' "$def" 2>/dev/null \
          | awk -F'\t' -v b="$br" '
              $2 !~ /^Merge pull request #[0-9]+ from / { next }
              { n = index($2, " from "); if (n == 0) next
                src = substr($2, n + 6)
                slash = index(src, "/"); if (slash == 0) next
                src = substr(src, slash + 1)
                if (src == b) { print $1; exit } }')"
  if [ -n "$msha" ]; then
    commits="$(priest_git -C "$r" rev-list --no-merges "$msha^1..$msha^2" 2>/dev/null | tr '\n' ' ')"
    case "${commits// /}" in ?*) printf 'merge\t%s' "$commits"; return 0 ;; esac
  fi

  # DIRECT: the tip is an ancestor of the default branch, so the work landed and the
  # tip IS the landed commit.
  #
  # The first version asked for `merge-base(tip, def)..tip` here, which is empty BY
  # DEFINITION whenever the tip is an ancestor — merge-base of an ancestor is the
  # ancestor itself. So the path could never resolve a landed branch, and priest'"'"'s
  # own `feat/decision-ledger-capture` reported not-landed while sitting on main.
  #
  # One commit, per priest-crusher'"'"'s single-commit rule. A run that landed several
  # fast-forwarded commits is under-counted here rather than guessed at: the fork
  # point is not recoverable from a linear history, and `--fork-point` reads the
  # reflog, which is local, expiring, and absent on a fresh clone.
  if [ -n "$tip" ] && priest_git -C "$r" merge-base --is-ancestor "$tip" "$def" 2>/dev/null; then
    printf 'direct\t%s ' "$tip"; return 0
  fi

  # SQUASH: the branch commits never landed; one new commit on the default branch
  # carries the work, so blame attributes to that commit. Last because it collapses
  # a run into a single sha.
  if [ -n "$pr" ]; then
    # %H, not %h. Every other path yields a full sha and provenance blames full
    # shas; a 7-character abbreviation here matched nothing, so a squash-merged run
    # resolved successfully and then reported zero rework — a clean-looking answer
    # produced by a string-length mismatch.
    commits="$(priest_git -C "$r" log --no-merges --format='%H%x09%s' "$def" 2>/dev/null \
               | awk -F'\t' -v pr="$pr" '$2 ~ ("\\(#" pr "\\)$") { print $1; exit }')"
    case "${commits// /}" in ?*) printf 'squash\t%s ' "$commits"; return 0 ;; esac
  fi

  printf 'unresolved\t'
  return 0
}

# ---------------------------------------------------------------------------
# THE MAIN-THREAD EVENT LINE, and why it is built by a command rather than typed
# by the model that just ran one.
#
# skills/priest/SKILL.md closes the vocabulary of lines priest may write and then
# tells it to "forward the command's bytes, never type a count". Those two rules
# only meet in the model's hands: priest reads a command's output and re-types
# the event underneath it. That retyping is the one place a wrong count or a
# tidied task title can enter, and prose is all that stands there — the failure
# mode docs/ and this repo's own memory record six times over.
#
# So the command prints the event. The count is then verbatim by construction,
# there is nothing to forward, and the main thread carries one artifact per step
# instead of a block plus a restatement of it.

# Presentation only: a glyph decides nothing and routes nothing, which is why
# this is not one of the lib/*.jq modules that CLAUDE.md scopes plugin knowledge
# to. It lives here rather than in a skill's bullet list because a hand-written
# list forgets a component — SKILL.md declared four glyphs and priest-gleaner was
# not among them, so its event line had no shape a reader could find it by.
#
# Geometric Shapes, one codepoint each, no variation selector: they render in any
# monospace font beside a run's own output. Emoji are double-width and
# terminal-dependent, which is why none is used here.
priest_glyph() { # <component>
  case "${1:-}" in
    priest)                 printf '◇' ;;
    lurker|priest-lurker)   printf '○' ;;
    ripper|priest-ripper)   printf '△' ;;
    gleaner|priest-gleaner) printf '□' ;;
    crusher|priest-crusher) printf '▶' ;;
    *)                      printf '◇' ;;
  esac
}

# The stage's full name, so a caller may pass either `lurker` or `priest-lurker`
# and the emitted line always spells the component the way the rest of the
# transcript does.
priest_stage_fullname() { # <stage>
  case "${1:-}" in
    lurker|ripper|gleaner) printf 'priest-%s' "$1" ;;
    *)                     printf '%s' "${1:-}" ;;
  esac
}

# One human-readable clause describing what a stage artifact actually contains,
# read out of the file rather than passed in.
#
# It reads the same fields priest-handoff reads when it builds its corpus row,
# and that overlap is the artifact's schema being the single source for both —
# not two copies of one derivation. The outputs are different things for
# different readers: a row a detector queries, and a clause a person scans.
#
# An unreadable or absent artifact yields the empty string rather than a guess,
# so the caller prints the outcome with no parenthetical instead of a count it
# could not take.
priest_artifact_summary() { # <path>
  local f="${1:-}"
  [ -n "$f" ] && [ -f "$f" ] || return 0
  jq -r '
    if (.findings? and .sources?) then
      "\(.findings|length) findings, \(.gaps//[]|length) gaps, \(.sources|length) sources"
    elif .tasks? then
      "\(.tasks|length) task\(if (.tasks|length) == 1 then "" else "s" end)" +
      (if .assessment.verdict? then ", \(.assessment.verdict)" else "" end)
    elif .rows? then
      "\(.rows|length) row\(if (.rows|length) == 1 then "" else "s" end)"
    else empty end
  ' "$f" 2>/dev/null || true
}
