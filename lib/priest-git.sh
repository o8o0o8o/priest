#!/usr/bin/env bash
# Git, asked about a path rather than about the ambient environment.
#
# Part of the priest shell library. Sourced by lib/priest-lib.sh, which is the
# umbrella every command loads; nothing sources this file directly.
#
# shellcheck shell=bash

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
# tests/rework.test.sh (deleted) the first time this conversion ran. Use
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
# Observed rather than theorised, and the direction of the failure is the point: three
# runs sitting on the default branch were reported as never-landed, because the lookup
# that placed them came back empty instead of failing. An empty answer reads as a
# legitimate negative — "nothing to measure" — rather than as "the lookup failed", and
# a guard whose absence produces a plausible wrong answer is one no caller can catch.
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
