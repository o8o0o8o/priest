#!/usr/bin/env bash
# install.test.sh — install/uninstall into a temp prefix, and pin symlink safety.
#
# The regression this exists for: every bin/ script locates lib/ relative to
# itself, so a naive `dirname $BASH_SOURCE` looks beside the SYMLINK instead of
# beside the real script and the install produces three commands that die on
# "priest-lib.sh: No such file or directory". Installing is the only way that
# surfaces, so it has a test.
#
# Never touches the real ~/.local/bin — everything happens under mktemp.
#
# Usage: bash tests/install.test.sh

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

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
pass=0; fail=0

ok()   { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad()  { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }
check(){ if [ "$2" = "$3" ]; then ok "$1 ($3)"; else bad "$1 — want '$3', got '$2'"; fi; }

command -v jq >/dev/null 2>&1 || { echo "SKIP: jq not installed"; exit 77; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
BIN="$TMP/bin"
export PRIEST_SKILL_DIR="$TMP/skills"
# Read out of install.sh rather than restated here. A literal subset is what let
# this suite pass while four INSTALLED commands were broken: the symlink loop
# below iterated eleven names, and priest-context, priest-decompose, priest-report
# and priest-route-sources — all linked, none in the list — resolved lib/ beside
# the symlink and ran on with the library unloaded. The check is only worth
# anything if it covers everything the installer actually links.
read -r -a CMDS <<< "$(sed -n 's/^CMDS=(\(.*\))$/\1/p' "$REPO/install.sh")"
[ "${#CMDS[@]}" -gt 0 ] || { echo "FAIL could not read CMDS out of install.sh"; exit 1; }

# --- install ---------------------------------------------------------------
out="$(bash "$REPO/install.sh" --prefix "$BIN" 2>&1)"; rc=$?
check "install exits 0" "$rc" "0"

for c in "${CMDS[@]}"; do
  if [ -L "$BIN/$c" ]; then ok "$c linked"; else bad "$c not linked"; fi
done
check "links point back at the checkout" "$(readlink "$BIN/priest-shadow")" "$REPO/bin/priest-shadow"

# The /priest skill is the entry point the user types. It must be installed, and it
# must be a SKILL (user-invoked) and never a hook (fires on its own).
check "the /priest skill is linked" "$(readlink "$PRIEST_SKILL_DIR/priest")" "$REPO/skills/priest"
check "and carries its SKILL.md" "$([ -f "$PRIEST_SKILL_DIR/priest/SKILL.md" ] && echo yes)" "yes"
check "no hook was installed alongside it" \
  "$(find "$PRIEST_SKILL_DIR" "$BIN" -name 'hooks*' 2>/dev/null | wc -l | tr -d ' ')" "0"

# --- the actual regression: run THROUGH the symlink -----------------------
# Not from the repo. From a directory that has no lib/ anywhere near it.
cd "$TMP"
for c in "${CMDS[@]}"; do
  # THE OUTPUT MUST BE NON-EMPTY, and that is asserted before the case. Any
  # command that died quietly — a `set -u` unbound variable, a `priest_die` with
  # no message, an exec failure with stderr closed — yielded `e=""`, fell into the
  # catch-all arm, and was reported as resolving lib/ correctly. That is the exact
  # regression this file's header says it exists to catch, passing on an empty
  # string.
  #
  # The exit status is checked too. `--help` is a success path in every command
  # here, so a non-zero status means the resolver failed even when something was
  # printed.
  e="$("$BIN/$c" --help 2>&1)"; rc=$?
  case "$e" in
    *"No such file or directory"*|*"command not found"*)
      bad "$c cannot resolve lib/ through the symlink" ;;
    "")
      bad "$c printed nothing for --help (exit $rc) — died before it could resolve lib/" ;;
    *)
      if [ "$rc" -ne 0 ]; then
        bad "$c exited $rc for --help through the symlink"
      else
        ok "$c resolves lib/ through the symlink"
      fi ;;
  esac
done

# A symlink-to-a-symlink — the chain the resolver walks.
ln -s "$BIN/priest-shadow" "$TMP/chained"
e="$("$TMP/chained" --stats 2>&1)"
case "$e" in
  *"No such file or directory"*|*"command not found"*) bad "chained symlink breaks resolution" ;;
  *) ok "chained symlink resolves" ;;
esac

# The log must follow NEITHER the link nor the source: it is machine-wide.
#
# This used to assert it followed the SOURCE — "DESIGN §5 puts the corpus in the
# repo" — and the failure that reasoning missed is that there is more than one
# repo. priest is normally checked out several times on a machine (an install
# under ~/.claude, a dev clone, a linked worktree per dispatched run), so a
# per-checkout corpus is several corpora, and `--stats` answers Step 1's exit
# question over whichever one it was launched from. Measured before the change:
# 25 decisions in one, 7 in another, zero rows in common.
#
# The original intent — an installed priest must not scatter logs wherever the
# caller happened to be — is preserved and strengthened: it now resolves to ONE
# path, from anywhere, through any symlink chain.
WANT="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/priest/decisions.jsonl"
e="$("$BIN/priest-shadow" --stats 2>&1)"
case "$e" in
  *"$WANT"*) ok "default log path resolves to the machine-wide store, not the checkout" ;;
  *) bad "default log path did not resolve to $WANT: $e" ;;
esac

# And the same path from the repo itself — the property is that these AGREE.
e2="$(cd "$REPO" && "$REPO/bin/priest-shadow" --stats 2>&1)"
case "$e2" in
  *"$WANT"*) ok "the installed copy and the checkout resolve to the SAME ledger" ;;
  *) bad "the checkout resolved a different ledger than the installed copy: $e2" ;;
esac
cd "$REPO"

# --- refuses to clobber a foreign file -----------------------------------
rm -f "$BIN/priest-label"
printf '#!/bin/sh\necho not ours\n' > "$BIN/priest-label"; chmod +x "$BIN/priest-label"
bash "$REPO/install.sh" --prefix "$BIN" >/dev/null 2>&1
check "refuses to overwrite a file it does not own" "$?" "1"
check "and leaves that file intact" "$("$BIN/priest-label")" "not ours"
rm -f "$BIN/priest-label"

# --- idempotent -----------------------------------------------------------
bash "$REPO/install.sh" --prefix "$BIN" >/dev/null 2>&1
check "re-install over its own links exits 0" "$?" "0"
# Derived from install.sh's own CMDS rather than hardcoded. The claim being
# tested is "one link per command" — a literal count restates that as a constant
# that goes stale the next time a command is added, which is a test failure that
# teaches nothing about the invariant it was guarding.
N_CMDS="$(sed -n 's/^CMDS=(\(.*\))$/\1/p' "$REPO/install.sh" | tr ' ' '\n' | grep -c .)"
check "install.sh declares at least one command" "$([ "${N_CMDS:-0}" -gt 0 ] && echo yes)" "yes"
check "still exactly one link per command" \
  "$(find "$BIN" -type l | wc -l | tr -d ' ')" "$N_CMDS"

# --- every command and skill in the tree is actually linked ---------------
# The regression: fourteen bin/ commands and skills/priest-gleaner were once
# present in the repo and absent from install.sh, so they were working code a user
# could not invoke after installing. There is no repo-only tier — README.md
# documents all of them — so the check is a set comparison, and a command added to
# bin/ without a CMDS line fails here rather than silently going missing.
missing_cmds=""
for f in "$REPO"/bin/*; do
  b="$(basename "$f")"
  sed -n 's/^CMDS=(\(.*\))$/\1/p' "$REPO/install.sh" | tr ' ' '\n' | grep -qxF "$b" || missing_cmds="$missing_cmds $b"
done
check "every bin/ command is in CMDS" "${missing_cmds:-none}" "none"

missing_skills=""
for d in "$REPO"/skills/*/; do
  b="$(basename "$d")"
  sed -n 's/^SKILLS=(\(.*\))$/\1/p' "$REPO/install.sh" | tr ' ' '\n' | grep -qxF "$b" || missing_skills="$missing_skills $b"
done
check "every skill is in SKILLS" "${missing_skills:-none}" "none"

# AND THE OTHER DIRECTION, which is the one that was missing. The skill check above
# fails when a skill exists and is unregistered; it cannot fail when a name is
# REGISTERED AND GONE. That is the shape the bug actually took: a skill moved out of
# the plugin, its directory deleted, and both installers still listing it — a `--copy`
# install then dies on `cp: no such file or directory`, and the default symlink mode
# quietly creates a dangling link, which is worse because it installs.
#
# CMDS IS GUARDED HERE TOO, and the reason it was not before is the reason it is now:
# t5 parked it on the grounds that `CMDS` was untouched by that change, which was true
# then. This child adds `bin/priest-gc` to it, so the premise is gone and the guard
# belongs with the array it protects. The plugin's `AGENTS` array stays parked — that
# one really is untouched here, and guarding it would make this diff argue twice.
root_skills="$(sed -n 's/^SKILLS=(\(.*\))$/\1/p' "$REPO/install.sh" | tr ' ' '\n')"
check "the SKILLS array was readable" "$([ -n "$root_skills" ] && echo yes)" "yes"

dangling_skills=""
for b in $root_skills; do
  [ -d "$REPO/skills/$b" ] || dangling_skills="$dangling_skills $b"
done
check "every SKILLS entry has a directory" "${dangling_skills:-none}" "none"

root_cmds="$(sed -n 's/^CMDS=(\(.*\))$/\1/p' "$REPO/install.sh" | tr ' ' '\n')"
check "the CMDS array was readable" "$([ -n "$root_cmds" ] && echo yes)" "yes"

dangling_cmds=""
for b in $root_cmds; do
  [ -f "$REPO/bin/$b" ] || dangling_cmds="$dangling_cmds $b"
done
check "every CMDS entry has a file" "${dangling_cmds:-none}" "none"

# The plugin ships its OWN installer with its own SKILLS array, and nothing here
# looked at it until a skill left the plugin and the array kept the name. Both
# directions, since the plugin's list has the same two failure modes.
PLUGIN="$REPO/plugins/priest-crusher"
# A haystack on disk rather than through a pipe — under `set -o pipefail` a grep that
# FINDS its match can close the pipe and take the pipeline down with 141, which reads
# here as "not registered". tests/resume.test.sh documents the same hazard at its own
# helper. THE TWO LOOPS ABOVE STILL HAVE THE PIPE FORM: they are untouched by this
# change, and the hazard is flaky-RED rather than flaky-green, so they are a follow-up
# rather than a silent exception to what this comment claims.
TMP_LIST="$TMP/registration-list.txt"
plugin_skills="$(sed -n 's/^SKILLS=(\(.*\))$/\1/p' "$PLUGIN/install.sh" | tr ' ' '\n')"
check "the plugin's SKILLS array was readable" "$([ -n "$plugin_skills" ] && echo yes)" "yes"

plugin_dangling=""
for b in $plugin_skills; do
  [ -d "$PLUGIN/skills/$b" ] || plugin_dangling="$plugin_dangling $b"
done
check "every plugin SKILLS entry has a directory" "${plugin_dangling:-none}" "none"

plugin_missing=""
printf '%s\n' "$plugin_skills" > "$TMP_LIST"
for d in "$PLUGIN"/skills/*/; do
  b="$(basename "$d")"
  grep -qxF "$b" "$TMP_LIST" || plugin_missing="$plugin_missing $b"
done
check "every plugin skill is in its SKILLS" "${plugin_missing:-none}" "none"

# THE PUBLISHED FIGURE, PINNED TO WHAT IT COUNTS. plugins/priest-crusher/docs/install.md
# tells a fresh installer how many skills it is getting — twice, on the two pages they
# read first — and both figures were CORRECT until a skill moved out of the plugin. A
# count published beside nothing that re-counts it is how that happens, so it is held
# against the directories rather than against a literal.
NUMBER_WORDS="zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen"
n_plugin_skills="$(find "$PLUGIN/skills" -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' ')"
skill_word="$(printf '%s\n' $NUMBER_WORDS | sed -n "$((n_plugin_skills + 1))p")"
INSTALL_DOC="$PLUGIN/docs/install.md"
# `grep -c` OVERRIDES `-o` — both figures came back as LINE counts, so one line
# publishing "the twelve skills and the thirteen skills" satisfied both checks with a
# stale number in plain sight. Piping through `wc -l` is what makes them occurrences.
n_right="$(grep -oF "the $skill_word skills" "$INSTALL_DOC" | wc -l | tr -d ' ')"
n_any="$(grep -oE "the ($(printf '%s\n' $NUMBER_WORDS | paste -sd'|' -)|[0-9]+) skills" "$INSTALL_DOC" | wc -l | tr -d ' ')"
check "install.md publishes the skill count twice" "$n_right" "2"
check "  and no other figure is published beside it" "$n_any" "$n_right"
check "the priest-gleaner skill is linked" "$(readlink "$PRIEST_SKILL_DIR/priest-gleaner")" "$REPO/skills/priest-gleaner"
check "the settings skill is linked" "$(readlink "$PRIEST_SKILL_DIR/priest-settings")" "$REPO/skills/priest-settings"

# --- check mode changes nothing -------------------------------------------
before="$(find "$BIN" -type l -exec readlink {} \; | sort | shasum)"
bash "$REPO/install.sh" --prefix "$BIN" --check >/dev/null 2>&1
after="$(find "$BIN" -type l -exec readlink {} \; | sort | shasum)"
check "--check is read-only" "$after" "$before"

# --- uninstall ------------------------------------------------------------
# A foreign file must survive it, same as install refuses to clobber one.
printf '#!/bin/sh\necho keep me\n' > "$BIN/priest-label.bak"
bash "$REPO/install.sh" --prefix "$BIN" --uninstall >/dev/null 2>&1
check "uninstall removes every link" "$(find "$BIN" -type l | wc -l | tr -d ' ')" "0"
check "uninstall removes the skill" "$([ -e "$PRIEST_SKILL_DIR/priest" ] && echo present || echo gone)" "gone"
check "uninstall leaves foreign files" "$(cat "$BIN/priest-label.bak")" "#!/bin/sh
echo keep me"
check "uninstall leaves the checkout intact" "$([ -f "$REPO/bin/priest-shadow" ] && echo yes)" "yes"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
