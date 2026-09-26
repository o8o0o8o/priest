#!/usr/bin/env bash
# Where things are: the repo, the store, a run, a dispatch.
#
# Part of the priest shell library. Sourced by lib/priest-lib.sh, which is the
# umbrella every command loads; nothing sources this file directly.
#
# shellcheck shell=bash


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


# THE WORKFLOW priest drives — docs/CONTRACT.md §6 row 1, as data rather than prose.
#
# One name answers two questions, and that is a fact about this plugin rather than
# a shortcut: the skill a run is started with is `priest-crusher`, and the
# `.name` in the plugin's own `.claude-plugin/plugin.json` — which is how
# priest_is_plugin_root below tells this plugin apart from every other one
# installed — is `priest-crusher` too. `bin/priest-preflight --resolve` prints it
# as `workflow=`, and skills/priest/SKILL.md Phase 1 invokes the skill that
# clause names instead of spelling it.
#
# A V3 route (docs/PIPELINE.md, "The route shape") changes how this is invoked and
# nothing else, which is why it is the one row a route would extend.
PRIEST_WORKFLOW="priest-crusher"

# The on-disk run root, named in ONE place on priest's side — CONTRACT.md §6 row 2.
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
# its name, and the sweep is name-based on purpose — `tests/prior-art.test.sh` (deleted) says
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
  [ "$name" = "$PRIEST_WORKFLOW" ]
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


# The workflow's own settings reader — where its start-time keys (first-run
# setup: autonomy, landing_model, unattended_external) are read and written.
# Named here, beside PRIEST_WORKFLOW, because it is a plugin PATH and this file is
# where priest declares the plugin's shape. Phase 0b asks those keys in its one
# prompt and writes the answers through THIS file, never through a priest key: a
# proxy key would be a second store for the plugin's own answer, which is the
# docs/release duplication (fog g1) arriving from the other side.
#
# Prints the absolute path, or nothing (exit 1) when the plugin root does not
# resolve or carries no reader — fail-open for callers, which then ask nothing.
priest_workflow_settings() {
  local root
  root="$(priest_plugin_root)" || return 1
  [ -f "$root/hooks/settings.sh" ] || return 1
  printf '%s\n' "$root/hooks/settings.sh"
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
  printf '%s-%s' "$(priest_dispatch_slug "${1:-}")" "$(date -u +'%Y%m%dT%H%M%SZ')"
}

# priest_dispatch_slug <task>
#
# The slug half of a dispatch id. It is also the record's title when the caller
# gives none, so it lives in one function: a fallback derived a second way could
# drift from the id it is meant to echo.
priest_dispatch_slug() {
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
  printf '%s' "$slug"
}

# priest_dispatch_slug_of_id <id>
#
# The slug back out of an id, for a record written before `title` existed. An id
# without the trailing stamp — hand-written, or from somewhere else — is returned
# as it is, since there is nothing to strip.
priest_dispatch_slug_of_id() {
  local slug
  slug="$(printf '%s' "${1:-}" | sed -E 's/-[0-9]{8}T[0-9]{6}Z$//')"
  [ -n "$slug" ] || slug="dispatch"
  printf '%s' "$slug"
}

# priest_dispatch_title_of <record-file>
#
# The one-line name a dispatch record is shown by, for every reader that shows one
# — `priest-dispatch --show` and `priest-attach` — so two views of one record cannot
# name it differently. A stored title that is not a usable string reads as absent,
# a control character in a hand-edited one prints as a space (it is one row of a
# fixed-width block; `--validate` is what reports the record), and a record from
# before the field existed falls back to the id's slug.
priest_dispatch_title_of() {
  local rec="${1:-}" title
  title="$(jq -r 'if (.title | type) == "string" then .title | gsub("[\\p{Cc}\\p{Zl}\\p{Zp}]"; " ") else "" end' "$rec")"
  [ -n "${title// /}" ] || title="$(priest_dispatch_slug_of_id "$(jq -r '.id // ""' "$rec")")"
  printf '%s' "$title"
}
