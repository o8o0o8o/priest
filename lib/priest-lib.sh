#!/usr/bin/env bash
# priest-lib.sh — shared helpers. Sourced, never executed.
#
# Everything here is read-only with respect to crusher runs: nothing in this
# file writes inside a run directory.
#
# It touches exactly two plugin files, both named in docs/CONTRACT.md §1:
#   - hooks/crusher-resume-list.sh   executed (documented read-only, exit 0 always)
#   - hooks/lib/loop-budget.sh         SOURCED, in a subshell, for lb_cap_for_tier
#
# Sourcing runs the file's top level, so it is only acceptable because that lib is
# pure function definitions. It is preferred over hardcoding the tier caps because
# the caps are hook-enforced, and a private copy would drift from the authority
# that enforces them.

# The plugin commit this repo's CONTRACT.md was verified against.
# Keep in sync with the pin table in docs/CONTRACT.md.
PRIEST_PINNED_PLUGIN_VERSION="0.41.0"
PRIEST_PINNED_PLUGIN_COMMIT="4715760"

priest_repo_root() {
  cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd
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

# Where one adapter's files live: classify.jq, observations.jq, ADAPTER.md.
#
# Plugin-neutral on purpose — it resolves a path in priest's own layout and knows
# nothing about what is inside. The adapter is the only layer allowed to know a
# particular plugin's state shape, so a command that needs plugin-shaped jq asks
# for the directory and includes from it rather than spelling the path out at the
# call site. Fails rather than printing a path that is not there, because the
# callers hand the result to `jq -L`, where a missing directory degrades into an
# unhelpful "module not found" instead of naming the real problem.
priest_adapter_dir() {
  local name="${1:-crusher}" d
  d="$(priest_repo_root)/adapters/$name"
  [ -d "$d" ] || return 1
  printf '%s' "$d"
}

# Resolve an adapter directory AND prove the named jq module inside it actually
# loads and exports what its callers reference. Prints the directory; the exit
# code says which thing failed:
#   1 no such adapter directory   2 no such module
#   3 the module does not load, or does not export a name a caller references
#
# The third check REFERENCES the required names rather than only loading the
# module, because "it compiles" and "it exports what the callers call" are
# different claims: a module missing one def loads fine, and the caller then dies
# inside a per-run jq — which for priest-send is mute, and for priest-analyze is
# an exit-0 report of nothing. Naming them is what makes the required export set
# a checked contract rather than a paragraph in ADAPTER.md.
#
# WHY THE DIRECTORY CHECK IS NOT ENOUGH. `jq -L <dir> 'include "m";'` resolves at
# COMPILE time: a missing or broken module is a jq error before a single byte of
# state is read, and both consumers fail badly at it in different ways.
# `priest-send` swallows jq's stderr per-run, so it exited 1 printing nothing at
# all; `priest-analyze` lets the error reach the terminal but still exited 0 with
# an empty report for a clone holding thirteen real runs. The second is the worse
# one: an analysis of zero runs where thirteen exist looks like an answer, and it
# is precisely the "read a stale dashboard as a current one" failure this tool
# refuses to fail open on.
#
# Probing with `-n` runs it against null input, so this costs one process at
# startup and cannot be confused with a data-dependent error later.
priest_adapter_module() {
  local name="${1:?priest_adapter_module needs an adapter name}" \
        module="${2:?priest_adapter_module needs a module name}" d probe
  shift 2
  d="$(priest_adapter_dir "$name")" || return 1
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

priest_die() { printf 'priest: %s\n' "$*" >&2; exit 1; }

priest_require() {
  local missing=0 c
  for c in "$@"; do
    command -v "$c" >/dev/null 2>&1 || { printf 'priest: missing required command: %s\n' "$c" >&2; missing=1; }
  done
  [ "$missing" -eq 0 ] || exit 1
}

# Locate the plugin. A candidate counts only if it carries the read-only
# enumerator — that is the single file we depend on being executable.
#
# `plugins/crusher` is the vendored copy and is probed FIRST: crusher is
# deprecated, and crusher is the implementation this repo now owns. The sibling
# and cache candidates stay behind it so an existing checkout keeps resolving
# while the vendored copy is still being proven, and so a run that executed under
# the sibling can still be read by pinning PRIEST_PLUGIN_ROOT at it.
#
# The wire format is NOT renamed with the plugin. `.crusher/` as the state
# directory, `skill:crusher-code-review` as the value of gates.code_review.tool,
# and the `crusher-*` hook filenames are FROZEN IDENTIFIERS in STATE.json, not
# names. Tidying them is a schema change wearing a rename's clothes, and it resets
# every baseline in docs/ to n=0.
#
# An explicitly set PRIEST_PLUGIN_ROOT is a PIN, not a hint. If it does not carry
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
priest_plugin_root() {
  local c
  if [ -n "${PRIEST_PLUGIN_ROOT:-}" ]; then
    if [ -f "$PRIEST_PLUGIN_ROOT/hooks/crusher-resume-list.sh" ]; then
      ( cd "$PRIEST_PLUGIN_ROOT" && pwd )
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
  # Globbing on the ENUMERATOR rather than on a name is what makes this survive
  # the next rename: the candidate is whatever carries the one read-only file
  # priest depends on, whatever its directory is called.
  #
  # NOTE, so nobody debugs this twice: a marketplace copy of the DEPRECATED
  # plugin will not match, because its enumerator is still under the old
  # filename. That is a consequence of the rename, not a bug in the probe —
  # priest reads crusher now, and an old install is reached by pinning
  # PRIEST_PLUGIN_ROOT at it, which bypasses this loop entirely.
  for c in \
    "$(priest_repo_root)/plugins/crusher" \
    "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/plugins/marketplaces/*/ \
    "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/plugins/cache/*/
  do
    [ -n "$c" ] || continue
    [ -f "$c/hooks/crusher-resume-list.sh" ] || continue
    ( cd "$c" && pwd )
    return 0
  done
  # The nested layout, which is the one a real machine actually has. The globs
  # above are one level too shallow to see it: an installed plugin lives at
  # `<marketplaces|cache>/<marketplace>/<plugin>/<version>/`, so on this machine
  # every shallow candidate failed the probe while the enumerator sat at
  # `cache/crusher-plugin/crusher/0.41.0/hooks/`. The shallow probes are kept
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
  done < <(priest_plugin_nested_candidates 'hooks/crusher-resume-list.sh')
  return 1
}

# Nested plugin installs carrying $1, newest version first, marketplaces before
# cache. One path per line, no trailing slash.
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
  local marker="${1:?priest_plugin_nested_candidates: marker file required}"
  local pdir tree d
  pdir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins"
  for tree in marketplaces cache; do
    for d in "$pdir/$tree"/*/*/*/; do
      d="${d%/}"
      [ -f "$d/$marker" ] || continue
      printf '%s\t%s\n' "${d##*/}" "$d"
    done | sort -t"$(printf '\t')" -k1,1 -V -r | cut -f2
  done
}

# Absolute physical path of $1, or nothing with a non-zero status.
#
# Exists because `cd ""` succeeds: it is a no-op that leaves you in $PWD, so
# `"$(cd "$maybe_empty" && pwd -P)"` yields the CURRENT directory rather than the
# empty string a caller comparing two paths is expecting. Refusing an empty
# argument here is what makes those comparisons safe to write inline.
priest_abspath() {
  local p="${1:-}"
  [ -n "$p" ] || return 1
  ( cd "$p" 2>/dev/null && pwd -P ) || return 1
}

# Is this plugin root a copy vendored INTO priest's own repository?
#
# The distinction is not cosmetic: a vendored copy has no independent git
# history, so `git -C <root> rev-parse HEAD` walks up and answers about PRIEST.
# bin/priest-contract-drift hit this on 2026-08-25 — the pin read a priest
# commit against CONTRACT.md's 4715760 and reported drift that was an artifact of
# geography. It grew a local predicate then; this is that predicate, moved here
# so the ledger writers cannot disagree with the drift checker about what
# "vendored" means.
priest_plugin_is_vendored() {
  local root="${1:-}" top top_abs repo_abs
  [ -n "$root" ] || return 1
  [ -f "$root/VENDORED" ] || return 1
  top="$(git -C "$root" rev-parse --show-toplevel 2>/dev/null)" || return 1
  # Both sides must RESOLVE before they may be compared. `cd ""` SUCCEEDS and
  # leaves you where you were, so an unguarded `cd "$(...)" && pwd` turns this
  # from "is the plugin vendored into priest" into "is the plugin's toplevel the
  # same as $PWD" the moment either side fails to resolve — answering yes from
  # inside the repo and no from /tmp. That is the accident-of-geography failure
  # this file already carries a scar about further up; priest_abspath is what
  # keeps it from recurring here.
  top_abs="$(priest_abspath "$top")"                   || return 1
  repo_abs="$(priest_abspath "$(priest_repo_root)")"   || return 1
  [ "$top_abs" = "$repo_abs" ]
}

# Provenance for a plugin root: the `plugin_version` / `plugin_commit` pair
# stamped on every decision row. Prints "<version>\t<commit>", each `unknown`
# rather than absent when it cannot be read (R9 — a missing value is not a value).
#
# Why this is not two lines of jq and git at the call site, which is what
# priest-decide and priest-shadow used to do:
#
#   - VENDORED case. Provenance comes from the VENDORED marker, which records the
#     upstream revision the tree was copied from. `git rev-parse` here returns
#     priest's own HEAD, which is already carried by `priest_version` — so the
#     naive read silently turns the pipeline axis into a duplicate of the
#     classifier axis, and DESIGN §5's "attribute a pattern to a plugin revision
#     rather than to noise" stops being true of rows written after the vendoring.
#   - FOREIGN-REPO case. A plugin root sitting inside some OTHER checkout has the
#     same failure with a different neighbour's commit. A commit is reported only
#     when the root is the toplevel of its own repository; anything else is
#     `unknown`, because a neighbour's revision is worse than no revision.
#
# The VENDORED marker is a claim, and validating it is priest-contract-drift's
# job (check 1b recomputes the tree hash). A row therefore inherits a stale
# claim if the vendored tree was edited without re-recording it — which is the
# right split: provenance stamping must not block a decision on a docs check.
priest_plugin_provenance() {
  local root="${1:-}" v c top root_abs
  v='unknown'; c='unknown'
  if [ -n "$root" ]; then
    # Three sources, most precise FIRST, because two of them can be true at once
    # and picking the wrong one loses information that was available.
    #
    # Note this is deliberately NOT keyed on priest_plugin_is_vendored. That
    # predicate answers "is this copy inside PRIEST's repo", which is the right
    # question for the drift checker (it decides whether `git rev-parse` here
    # would answer about the wrong project) and the wrong question here. Two
    # shapes prove it, and both were observed rather than imagined:
    #
    #   - an INSTALLED copy carries VENDORED and is not a git repo at all (the
    #     marketplace cache tree). Keyed on the strict predicate it reported
    #     `unknown`, so the same bytes attributed themselves to 4715760 through
    #     plugins/crusher and to nothing through the cache — fragmenting the very
    #     axis this function exists to keep continuous, and only reachable at all
    #     because the nested-probe fix above opened that path.
    #   - a standalone CLONE of the fork carries VENDORED *and* has its own
    #     history. Keyed on the marker first it reported the ancestry 4715760
    #     while git could name the revision that actually ran.
    #
    # Hence: own history wins, because it is the revision that executed. VENDORED
    # is a fallback for a copy that cannot answer for itself, and its own note is
    # explicit that upstream_commit records ancestry rather than current identity.
    top="$(priest_abspath "$(git -C "$root" rev-parse --show-toplevel 2>/dev/null)")" || top=''
    root_abs="$(priest_abspath "$root")" || root_abs=''
    if [ -n "$top" ] && [ -n "$root_abs" ] && [ "$top" = "$root_abs" ]; then
      # 1. The copy IS its own repository, so its HEAD is exactly what ran.
      v="$(jq -r '.version // "unknown"' "$root/.claude-plugin/plugin.json" 2>/dev/null)" || v='unknown'
      c="$(git -C "$root" rev-parse --short HEAD 2>/dev/null)" || c='unknown'
    elif [ -f "$root/VENDORED" ]; then
      # 2. Not its own repository, but it records where it came from.
      v="$(jq -r '.upstream_version // "unknown"' "$root/VENDORED" 2>/dev/null)" || v='unknown'
      c="$(jq -r '.upstream_commit  // "unknown"' "$root/VENDORED" 2>/dev/null)" || c='unknown'
    else
      # 3. Neither. A version if the manifest carries one, and never a
      #    neighbouring repository's commit.
      v="$(jq -r '.version // "unknown"' "$root/.claude-plugin/plugin.json" 2>/dev/null)" || v='unknown'
    fi
  fi
  # An empty string is an absence, never a value to ship (CLAUDE.md, on the same
  # two fields): jq prints "" for a present-but-empty key, which `// "unknown"`
  # does not catch.
  printf '%s\t%s' "${v:-unknown}" "${c:-unknown}"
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
priest_enumerate_runs() {
  local repo="${1:?priest_enumerate_runs needs a target repo path}" plugin
  plugin="$(priest_plugin_root)" || priest_die "cannot locate the crusher plugin at plugins/crusher (set PRIEST_PLUGIN_ROOT)"
  [ -d "$repo" ] || { printf '[]'; return 0; }
  ( cd "$repo" && bash "$plugin/hooks/crusher-resume-list.sh" --json 2>/dev/null ) || printf '[]'
}

# Seconds since a run's STATE.json was last WRITTEN, or -1 if that cannot be read.
#
# This is the only truthful "is the run moving right now" signal, and it is
# deliberately NOT the enumerator's last_activity_ts. That field is
# `(($lastat | fromdateiso8601?) // $mtime)` (crusher-resume-list.sh:130) — it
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

# A stable fingerprint of the routing-relevant slice of a run's state. Two reads
# of the same undisturbed surface produce the same signature, which is what makes
# the shadow log idempotent instead of one row per poll.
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
