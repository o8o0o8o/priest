#!/usr/bin/env bash
# no-global-config.test.sh — no rule that governs priest or priest-crusher may live in
# machine-global config. CLAUDE.md's invariant; this file is its enforcement.
#
# WHY IT IS AN INVARIANT AND NOT A PREFERENCE. `priest` is a public repo, so a
# clone on a machine with an empty `~/.claude` must behave exactly as it does on
# the author's. A rule kept only in a personal instruction file breaks that in the
# one way nobody catches: the clone looks complete, nothing errors, the behaviour
# is merely different — and the person who has the file is the last one able to
# notice. It also goes stale invisibly. This project renamed its plugin, and a
# global file still naming the old reviewer skill (`auto-task-code-review`) and the
# old gate token aimed every run at a value `enforce-gates.sh` rejects, which
# deadlocks the run at handover. A checked-in rule moves with the rename in the
# same commit; a global one cannot, because the commit cannot reach it.
#
# ─────────────────────────────────────────────────────────────────────────────
# TWO SECTIONS, AND ONLY ONE OF THEM IS MACHINE-INDEPENDENT. The split is stated
# here rather than blurred, because a suite that reports one number over both
# would be claiming a guarantee it does not have.
#
#   Section 1 — THE REPO'S SELF-CONTAINMENT. Checkable in any clone, on any
#               machine, forever. Asserts that no tracked file defers a rule to a
#               global instruction file, and that `install.sh` writes none. This is
#               the half that actually protects a stranger's clone: it holds even
#               on a machine whose global config is a disaster.
#
#   Section 2 — THIS MACHINE'S GLOBAL CONFIG. Only meaningful where such a file
#               exists. Asserts that it names neither project. A clone with no
#               `~/.claude/CLAUDE.md` reports exactly that and checks nothing —
#               following `tests/no-silent-invocation.test.sh`, which says "no CI
#               workflows to check" rather than manufacturing a pass.
#
# Section 2 cannot travel and is not trying to. Its job is to catch the thing that
# actually happened: a rule about this project, written into a personal file,
# quietly becoming load-bearing.
#
# WHAT IS DELIBERATELY NOT FLAGGED, because each is registration or user data
# rather than a rule, and conflating them would make this test cry wolf:
#
#   - `${CLAUDE_CONFIG_DIR:-$HOME/.claude}/skills/…`  — where install.sh symlinks
#     the skills. Every install puts something there; that is how a skill is found.
#   - `${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/cache/…` — where the loaded
#     plugin lives. `lib/priest-lib.sh` resolves it; reading it is the point.
#   - `~/.claude/settings.json` and `${CRUSHER_HOME:-$HOME/.claude}/priest-crusher/**` —
#     hook wiring on the manual-install fallback, and priest-crusher's own settings store,
#     which `references/settings.md` places outside the repo ON PURPOSE so a user's
#     preferences are not commits. Settings are choices; this test is about rules.
#
# So the needle is narrow and on purpose: a global **instruction** file, `CLAUDE.md`
# under a home-config path, cited by tracked code or prose as a source of rules.
#
# Usage: bash tests/no-global-config.test.sh

set -uo pipefail

# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG
HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
SELF="tests/$(basename "${BASH_SOURCE[0]}")"

pass=0; fail=0
ok()   { printf '  ok   %s\n' "$1"; pass=$((pass+1)); }
bad()  { printf '  FAIL %s\n' "$1"; fail=$((fail+1)); }
note() { printf '       %s\n' "$1"; }

cd "$REPO" || { printf 'cannot cd to %s\n' "$REPO" >&2; exit 1; }

# The files allowed to MENTION a global instruction file, each with the reason.
# Declared, not pattern-matched, and checked in BOTH directions below — the
# ratchet shape tests/plugin-knowledge.test.sh (deleted) established: an undeclared mention
# means a new dependency, and a declared file that stopped mentioning one means the
# entry is stale and should be pruned rather than left as a standing permission.
#
#   CLAUDE.md                     states the invariant, so it must name the thing
#                                 it forbids.
#   CHANGELOG.md                  records what a change did, including the path a
#                                 change REMOVED a dependency on. A changelog is
#                                 history, not instruction: it is never read to
#                                 decide behaviour, and an entry describing the
#                                 removal cannot be written without naming it.
#                                 Caught as a false positive the first time an
#                                 entry for this very rule was written.
#   docs/PROCESS-RULES.md         argues the repo-versioned-vs-personal trade and
#                                 says copying to global is the reader's own call.
#   ARCHITECTURE.md               its file inventory lists the global file in order
#                                 to say the pipeline reads nothing from it.
#   phase-5-handover.md           states the attribution ban as the plugin's own and
#                                 forbids deferring it.
#   <this file>                   spells the patterns out.
ALLOWED="CLAUDE.md
CHANGELOG.md
docs/PROCESS-RULES.md
plugins/priest-crusher/skills/priest-crusher/ARCHITECTURE.md
plugins/priest-crusher/skills/priest-crusher/references/phase-5-handover.md
$SELF"

# A home-config path immediately followed by an instruction filename. Anchored to
# the two together: `~/.claude/skills/x` must not match, `~/.claude/CLAUDE.md` must.
GLOBAL_RULE_RE='(~|\$HOME|\$\{?HOME|CLAUDE_CONFIG_DIR[^)]*)/\.?[Cc]laude/[A-Za-z0-9_./-]*CLAUDE\.md'

printf '\n--- 1. the repo is self-contained (machine-independent) ---\n'

# 1a. Nothing outside the declared set may cite a global instruction file.
hits=""
while IFS= read -r f; do
  case "$ALLOWED" in *"$f"*) continue ;; esac
  m="$(LC_ALL=C grep -nE "$GLOBAL_RULE_RE" -- "$f" 2>/dev/null || true)"
  [ -z "$m" ] || hits="$hits
  $f:$m"
done < <(git ls-files)
if [ -z "$hits" ]; then
  ok "no undeclared tracked file cites a global instruction file"
else
  bad "a tracked file has taken a dependency on machine-global config:$hits"
  note "state the rule in the repo and cite its in-repo enforcement instead."
fi

# 1b. Direction two of the ratchet: every declared file must still mention one.
stale=""
while IFS= read -r f; do
  [ -n "$f" ] || continue
  [ -f "$f" ] || { stale="$stale $f(missing)"; continue; }
  LC_ALL=C grep -qE "$GLOBAL_RULE_RE" -- "$f" 2>/dev/null \
    || stale="$stale $f"
done <<EOF
$ALLOWED
EOF
if [ -z "$stale" ]; then
  ok "every declared exemption still cites one — none is a stale permission"
else
  bad "declared but no longer citing a global instruction file:$stale"
  note "the dependency is gone; delete the entry so the list describes the code."
fi

# 1c. No tracked file may tell a reader to go READ their global instructions for a
# rule. The pointer is the dependency — checking in a file that says "see the
# untracked file" moves nothing.
ptr="$(git ls-files -z | xargs -0 LC_ALL=C grep -niE \
        'per the global rule|see your global|in your global CLAUDE|global CLAUDE\.md (for|says|carries)' \
        2>/dev/null | grep -v "^$SELF:" || true)"
if [ -z "$ptr" ]; then
  ok "no tracked file defers a rule to the reader's global instructions"
else
  bad "a tracked file points at global instructions for a rule:"
  printf '%s\n' "$ptr" | sed 's/^/         /'
fi

# 1d. Neither installer may write an instruction file. Both may symlink skills and
# put executables on PATH — CLAUDE.md's invariant permits exactly that — and
# neither may create or edit a file that carries rules.
inst_hits=""
for inst in install.sh plugins/priest-crusher/install.sh; do
  [ -f "$inst" ] || continue
  # Writes: a redirect, cp/mv/ln/tee/sed -i targeting an instruction file.
  w="$(LC_ALL=C grep -nE '(>>?[[:space:]]*[^|;]*CLAUDE\.md|(cp|mv|ln|tee|install)[[:space:]][^|;]*CLAUDE\.md|sed[[:space:]]+-i[^|;]*CLAUDE\.md)' \
        -- "$inst" 2>/dev/null || true)"
  [ -z "$w" ] || inst_hits="$inst_hits
  $inst:$w"
done
if [ -z "$inst_hits" ]; then
  ok "no installer writes an instruction file (skills + PATH only)"
else
  bad "an installer writes a rule-carrying file:$inst_hits"
fi

printf '\n--- 2. this machine (only checkable where a global file exists) ---\n'

# PRIEST_GLOBAL_CONFIG_DIR lets a developer point this at a sandbox; the default is
# the same resolution every other command in this repo uses.
GDIR="${PRIEST_GLOBAL_CONFIG_DIR:-${CLAUDE_CONFIG_DIR:-$HOME/.claude}}"
GFILE="$GDIR/CLAUDE.md"

# The project vocabulary. `priest` needs a word boundary — it appears inside
# unrelated English (`priesthood`) far less often than it would appear inside a
# path, but the boundary keeps the check about the name rather than the substring.
PROJECT_RE='\bcrusher|\bpriest\b|\bpriest-[a-z]|auto-task|expected_next_action|gates\.(code_review|gate_[ab]|self_verify|merge|loop_budget)|\.priest/'

if [ ! -f "$GFILE" ]; then
  ok "no global CLAUDE.md on this machine ($GFILE) — nothing to check"
  note "section 1 still held; that is the half a stranger's clone depends on."
else
  # Follow `@file` includes one level, because that is how a global file composes
  # and a rule moved into an include is the same rule.
  files="$GFILE"
  while IFS= read -r inc; do
    [ -n "$inc" ] || continue
    case "$inc" in /*) p="$inc" ;; *) p="$GDIR/$inc" ;; esac
    [ -f "$p" ] && files="$files
$p"
  done < <(LC_ALL=C grep -oE '^@[A-Za-z0-9_./-]+' "$GFILE" 2>/dev/null | sed 's/^@//')

  gh=""
  while IFS= read -r p; do
    [ -n "$p" ] || continue
    m="$(LC_ALL=C grep -nEi "$PROJECT_RE" -- "$p" 2>/dev/null || true)"
    [ -z "$m" ] || gh="$gh
  $p:$m"
  done <<EOF
$files
EOF

  n_files="$(printf '%s\n' "$files" | grep -c .)"
  note "read $n_files file(s) under $GDIR (CLAUDE.md + its @ includes)"
  if [ -z "$gh" ]; then
    ok "this machine's global config names neither project"
  else
    bad "this machine's global config carries project-specific rules:$gh"
    note "move each into the repo — CLAUDE.md, a SKILL.md, or a hook — and delete"
    note "it there. A global copy cannot travel with the clone and goes stale silently."
  fi
fi

# --- the exit gate -----------------------------------------------------------
# LAST LINE, for the reason tests/no-silent-invocation.test.sh spells out: a `bad`
# call below an exit gate prints FAIL and cannot change the exit status, and
# tests/run-all.sh keys entirely off exit status. Add sections ABOVE this.
printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
