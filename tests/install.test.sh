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

# THE TRIGGER TARGET, ISOLATED. install.sh writes hook registrations into
# PRIEST_SETTINGS_FILE, else $CLAUDE_CONFIG_DIR/settings.json, else ~/.claude/settings.json.
# This suite set none of them, so every run merged priest's triggers into the real file of
# whoever ran it — invisibly, because nothing here read it back. It is pointed at a temp
# file now, which is also what makes the registration assertions below possible at all.
export PRIEST_SETTINGS_FILE="$TMP/settings.json"
# A foreign hook and an unrelated key, so the merge can be shown to preserve what it
# found rather than rewrite the file. The foreign hook sits under an event priest never
# registers: `tests/no-silent-invocation.test.sh` sweeps tracked code for the event names
# priest may register, and naming SessionStart here made this file look like a second
# registration site. The within-event case is covered anyway — notify and the nudge are
# both SessionStart and both asserted present below, which a clobbering merge could not
# manage. The key is a name no hook event uses, because EVERY real event name is swept —
# which is the guard doing its job. What the fixture actually claims is that the merge
# preserves sibling entries under `hooks`, and an arbitrary key demonstrates exactly that.
cat > "$PRIEST_SETTINGS_FILE" <<'JSON'
{
  "permissions": {"allow": ["Bash(ls:*)"]},
  "hooks": {
    "ZZSomeOtherEvent": [
      {"hooks": [{"type": "command", "command": "/somebody/elses/hook.sh"}]}
    ]
  }
}
JSON
# Read out of install.sh rather than restated here. A literal subset is what let
# this suite pass while four INSTALLED commands were broken: the symlink loop
# below iterated eleven names, and priest-context, priest-decompose, priest-report
# and priest-route-sources — all linked, none in the list — resolved lib/ beside
# the symlink and ran on with the library unloaded. The check is only worth
# anything if it covers everything the installer actually links.
read -r -a CMDS <<< "$(sed -n 's/^CMDS=(\(.*\))$/\1/p' "$REPO/install.sh")"
[ "${#CMDS[@]}" -gt 0 ] || { echo "FAIL could not read CMDS out of install.sh"; exit 1; }

# The trigger set is read out of install.sh for the same reason, and it had the same
# defect: the two assertions that matter most — "--no-trigger registers no priest hook"
# and "uninstall removes every priest trigger" — matched a hand-written regex of three
# basenames, so a fourth trigger added to install.sh's table alone would have been
# registered and BOTH would have passed vacuously for it.
TRIGGER_RE="$(awk '
  /^[A-Z_]+_SRC="\$SELF\// { n=index($0,"="); k=substr($0,1,n-1); split($0,a,"\""); v=a[2]; sub(/^.*\//,"",v); src[k]=v; next }
  /^TRIGGERS=\(/ { intab=1; next }
  intab && /^\)/  { intab=0; next }
  intab { line=$0; gsub(/^[[:space:]]*"/,"",line); gsub(/"[[:space:]]*$/,"",line);
          split(line,f,"|"); v=f[3]; sub(/^\$/,"",v); if (src[v] != "") print src[v] }
' "$REPO/install.sh" | sort -u | sed 's/\./\\./g' | paste -sd'|' - )"
[ -n "$TRIGGER_RE" ] || { echo "FAIL could not read the trigger set out of install.sh"; exit 1; }
# A row whose source is an inline path rather than a *_SRC variable is skipped by the
# awk above, and an emptiness check cannot see a PARTIAL derivation — which would make
# every assertion below vacuous for exactly the trigger that was dropped.
#
# COMPARING SOURCES TO ROWS CANNOT SAY THIS, and the first version of this guard did:
# the sources are DEDUPLICATED and derived from the rows, so `srcs <= rows` holds by
# construction and dropping a row only lowers the left side. The banner alone makes the
# two differ legitimately, being two rows and one source. So the question is asked of the
# rows instead — how many did the awk RESOLVE — which a dropped row answers directly.
TRIGGER_ROWS="$(awk '/^TRIGGERS=\(/{t=1;next} t&&/^\)/{t=0} t&&/^[[:space:]]*"/{n++} END{print n+0}' "$REPO/install.sh")"
TRIGGER_RESOLVED="$(awk '
  /^[A-Z_]+_SRC="\$SELF\// { eq=index($0,"="); src[substr($0,1,eq-1)]=1; next }
  /^TRIGGERS=\(/ { intab=1; next }
  intab && /^\)/  { intab=0; next }
  intab && /^[[:space:]]*"/ { line=$0; gsub(/^[[:space:]]*"/,"",line); gsub(/"[[:space:]]*$/,"",line);
          split(line,f,"|"); v=f[3]; sub(/^\$/,"",v); if (src[v]) resolved++ }
  END { print resolved+0 }
' "$REPO/install.sh")"
[ "$TRIGGER_RESOLVED" -eq "$TRIGGER_ROWS" ] && [ "$TRIGGER_ROWS" -gt 0 ] \
  || { echo "FAIL the trigger derivation dropped a row: resolved $TRIGGER_RESOLVED of $TRIGGER_ROWS"; exit 1; }
TRIGGER_SRCS="$(printf '%s' "$TRIGGER_RE" | tr '|' '\n' | grep -c .)"

# --- retired skill names, planted BEFORE the install ----------------------
# An update is an install, and an update is the path across which a renamed skill
# leaves an orphan link behind. Two links are planted: one into this checkout under a
# retired name, which the install must remove, and one under a retired name pointing
# somewhere else entirely, which it must leave exactly alone. The second is the case
# the ownership check exists for — a generic name somebody else installed — and it is
# the half a sweep keyed only on the name would get wrong.
mkdir -p "$PRIEST_SKILL_DIR" "$TMP/not-ours"
ln -snf "$REPO/skills/priest-crusher-gc" "$PRIEST_SKILL_DIR/priest-crusher-gc"
ln -snf "$TMP/not-ours" "$PRIEST_SKILL_DIR/settings"

# --- install ---------------------------------------------------------------
out="$(bash "$REPO/install.sh" --prefix "$BIN" 2>&1)"; rc=$?
check "install exits 0" "$rc" "0"

check "the install removed a retired link into this checkout" \
      "$([ -e "$PRIEST_SKILL_DIR/priest-crusher-gc" ] || [ -L "$PRIEST_SKILL_DIR/priest-crusher-gc" ] && echo present || echo gone)" "gone"
check "  and named the skill it is now" \
      "$(printf '%s' "$out" | grep -c 'now /priest-gc')" "1"
check "  and left a retired name pointing somewhere else alone" \
      "$(readlink "$PRIEST_SKILL_DIR/settings")" "$TMP/not-ours"

# AND IT IS DRIVEN, NOT READ. The static checks below say the list EXISTS; they cannot
# say anything reads it, and the sweep is nine loose lines inside install() rather than a
# named constant — so deleting the sweep and keeping the list left the suite green. The
# orphan appears on the UPDATE path, and an update is an install, so this runs the
# plugin's installer for real against a temp skills dir with two links planted: one the
# plugin owns under a retired name, and one under a retired name pointing elsewhere.
#
# The plugin ships no install suite of its own, which is why this lives here.
PLUG_CLAUDE="$TMP/plugin-claude"; mkdir -p "$PLUG_CLAUDE/skills" "$TMP/plug-not-ours"
PLUG_ROOT="$REPO/plugins/priest-crusher"
ln -snf "$PLUG_ROOT/skills/priest-crusher-gc" "$PLUG_CLAUDE/skills/priest-crusher-gc"
ln -snf "$PLUG_ROOT/skills/priest-crusher-qa" "$PLUG_CLAUDE/skills/priest-crusher-qa"
ln -snf "$TMP/plug-not-ours" "$PLUG_CLAUDE/skills/priest-crusher-resume"
# `gh` is a prereq of that installer and is not needed by anything it does here.
PLUG_STUB="$TMP/plug-stub"; mkdir -p "$PLUG_STUB"
printf '#!/bin/sh\nexit 0\n' > "$PLUG_STUB/gh"; chmod +x "$PLUG_STUB/gh"
plug_out="$(CLAUDE_DIR="$PLUG_CLAUDE" PATH="$PLUG_STUB:$PATH" bash "$PLUG_ROOT/install.sh" 2>&1)"
check "the plugin installer removed its own retired link" \
      "$([ -L "$PLUG_CLAUDE/skills/priest-crusher-gc" ] && echo present || echo gone)" "gone"
check "  and named the skill it is now" \
      "$(printf '%s' "$plug_out" | grep -c 'it is /priest-gc now')" "1"
check "  and said the deleted QA skill was removed, not renamed" \
      "$(printf '%s' "$plug_out" | grep -c 'the skill was removed; QA is now /priest-prowler')" "1"
check "  and never called it /priest-qa" \
      "$(printf '%s' "$plug_out" | grep -c '/priest-qa')" "0"
check "  and left a retired name pointing somewhere else alone" \
      "$(readlink "$PLUG_CLAUDE/skills/priest-crusher-resume")" "$TMP/plug-not-ours"

# THE OTHER HALF OF THE SAME CLEANUP LIVES IN THE PLUGIN, and priest cannot do it.
# `priest-crusher-resume` and `priest-crusher-gc` moved here, but a link somebody has
# under either name points into the PLUGIN's checkout — so priest's ownership check
# correctly refuses it and the plugin's own installer is the only thing that can remove
# it. Asserted statically, from here, because the plugin ships no install suite of its
# own: without this, deleting that list leaves the orphan with nothing to catch it.
plugin_retired="$(sed -n 's/^RETIRED_SKILLS=(\(.*\))$/\1/p' "$REPO/plugins/priest-crusher/install.sh")"
for old_name in priest-crusher-resume priest-crusher-gc; do
  check "the plugin retires $old_name" \
        "$(printf '%s' "$plugin_retired" | tr ' ' '\n' | grep -cxF "$old_name")" "1"
  check "  and no longer ships it" \
        "$(sed -n 's/^SKILLS=(\(.*\))$/\1/p' "$REPO/plugins/priest-crusher/install.sh" | tr ' ' '\n' | grep -cxF "$old_name")" "0"
done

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
WANT="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/priest/metrics.jsonl"
e="$("$BIN/priest-config" get metrics_log 2>&1)"
case "$e" in
  *"$WANT"*) ok "default store path resolves to the machine-wide store, not the checkout" ;;
  *) bad "default store path did not resolve to $WANT: $e" ;;
esac

# And the same path from the repo itself — the property is that these AGREE.
e2="$(cd "$REPO" && "$REPO/bin/priest-config" get metrics_log 2>&1)"
case "$e2" in
  *"$WANT"*) ok "the installed copy and the checkout resolve to the SAME ledger" ;;
  *) bad "the checkout resolved a different store than the installed copy: $e2" ;;
esac
cd "$REPO"

# --- refuses to clobber a foreign file -----------------------------------
rm -f "$BIN/priest-metrics"
printf '#!/bin/sh\necho not ours\n' > "$BIN/priest-metrics"; chmod +x "$BIN/priest-metrics"
bash "$REPO/install.sh" --prefix "$BIN" >/dev/null 2>&1
check "refuses to overwrite a file it does not own" "$?" "1"
check "and leaves that file intact" "$("$BIN/priest-metrics")" "not ours"
rm -f "$BIN/priest-metrics"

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

# --- the triggers (AC1) ----------------------------------------------------
# priest ships three, and the nudge is the one that moved here from the plugin. The
# assertions are about the MERGE, not the count: it must add priest's entries, leave a
# foreign hook and an unrelated key alone, and take its own entries back out again.
reg_cmds() { jq -r '[.. | objects | select(has("command")) | .command] | .[]' "$PRIEST_SETTINGS_FILE" 2>/dev/null; }

check "settings.json still parses after the merge" \
      "$(jq -e . "$PRIEST_SETTINGS_FILE" >/dev/null 2>&1 && echo yes || echo no)" "yes"
# The banner is TWO entries because a skill starts by two routes and only one is a tool
# call — UserPromptSubmit for the typed path, PreToolUse for the ones a run invokes.
check "priest-notify.sh is registered once"     "$(reg_cmds | grep -c 'priest-notify.sh' | tr -d ' ')"      "1"
check "priest-skill-banner.sh is registered twice" "$(reg_cmds | grep -c 'priest-skill-banner.sh' | tr -d ' ')" "2"
check "priest-gc-nudge.sh is registered once"   "$(reg_cmds | grep -c 'priest-gc-nudge.sh' | tr -d ' ')"    "1"
check "the foreign hook survived the merge" \
      "$(reg_cmds | grep -c '/somebody/elses/hook.sh' | tr -d ' ')" "1"
check "an unrelated key survived the merge" \
      "$(jq -r '.permissions.allow[0]' "$PRIEST_SETTINGS_FILE" 2>/dev/null)" "Bash(ls:*)"

# --no-trigger: the same install, registering nothing.
NT="$TMP/settings-no-trigger.json"
printf '{}\n' > "$NT"
PRIEST_SETTINGS_FILE="$NT" bash "$REPO/install.sh" --prefix "$TMP/bin-nt" --no-trigger >/dev/null 2>&1
nt_rc=$?
# THE ABSENCE HAS TO MEAN "SKIPPED", NOT "NEVER RAN". $NT starts as {}, so the hook count
# is 0 before the installer is invoked at all — an install that aborted on its first line
# satisfied this assertion exactly as well as one that deliberately skipped registration.
# Pin the exit status and one thing the install does regardless, so the zero below is
# evidence.
check "--no-trigger install exits 0" "$nt_rc" "0"
check "--no-trigger still linked the commands" \
      "$([ -L "$TMP/bin-nt/priest-config" ] && echo yes || echo no)" "yes"
check "--no-trigger registers no priest hook" \
      "$(jq -r --arg re "$TRIGGER_RE" '[.. | objects | select(has("command")) | .command] | map(select(test($re))) | length' "$NT" 2>/dev/null)" "0"

# --check names each trigger's OWN off switch. The mapping used to be derived from the
# source path with a catch-all, so a trigger added to the table alone was reported
# against `trigger` — printing "currently off" for a nudge that is on and about to
# speak, and pointing the reader at a key that cannot silence it.
CHK="$(bash "$REPO/install.sh" --prefix "$BIN" --check 2>&1)"
check "--check offers the nudge its own off switch" \
      "$(printf '%s' "$CHK" | grep -c 'priest-config get worktree_cleanup_nudge')" "1"
check "--check offers the notice its own off switch" \
      "$(printf '%s' "$CHK" | grep -c 'priest-config get trigger')" "1"
check "--check names the nudge at all" \
      "$(printf '%s' "$CHK" | grep -c 'worktree-cleanup nudge')" "1"

# --- a checkout whose path contains a space -------------------------------
# The two sweeps that ask "is anything registered we cannot remove" iterated
# `$(trigger_sources)` UNQUOTED, so every hook path split on whitespace. The
# consumer greps settings.json for what it was handed, and `grep -F /Users` matches
# any absolute path in the file — so both --uninstall and --check named fragments
# instead of files, and counted one per fragment. BOTH ARE ONLY VISIBLE WITHOUT jq:
# trigger_unremovable returns 1 on its first line while jq exists, so it never reads
# the path it was handed. Every assertion here that is meant to hold the splitting
# therefore runs under NO_JQ below; a jq-ful run reads 0 whatever the sweep does.
SPACED="$TMP/a dir with spaces/priest"
mkdir -p "$SPACED"
cp "$REPO/install.sh" "$SPACED/"
# tests/ comes along because install.sh verifies itself by running the classifier and
# poller suites out of the checkout it was run from — an install that skipped that step
# would not be the install being tested.
#
# AND plugins/ COMES ALONG BECAUSE OF WHAT IT PROVED WHEN IT DID NOT. Without it, the
# poller suite resolved the plugin from the RUNNER'S OWN HOME, so this case passed on a
# developer's machine and failed under an empty $HOME — which is precisely the fresh
# clone `tests/no-global-config.test.sh` says must behave identically. A suite whose
# result depends on what the person running it happens to have installed is the failure
# that invariant exists to catch, and this harness was an instance of it.
cp -R "$REPO/bin" "$REPO/lib" "$REPO/hooks" "$REPO/skills" "$REPO/tests" "$REPO/docs" \
      "$REPO/plugins" "$SPACED/"
SP_SETTINGS="$TMP/spaced-settings.json"
sp_out="$(PRIEST_SETTINGS_FILE="$SP_SETTINGS" PRIEST_SKILL_DIR="$TMP/skills-sp" \
          bash "$SPACED/install.sh" --prefix "$TMP/bin-sp" 2>&1)"; sp_rc=$?
check "installs from a path containing a space" "$sp_rc" "0"
# One registration per TABLE ROW, not per hook file — the banner is registered on two
# events, so a count of hook files would be wrong here for the same reason the sweeps
# ask per source rather than per row.
SP_WANT="$(awk '/^TRIGGERS=\(/{t=1;next} t&&/^\)/{t=0} t&&/^[[:space:]]*"/{n++} END{print n+0}' "$REPO/install.sh")"
check "  and registers every trigger from it" \
      "$(jq -r --arg re "$TRIGGER_RE" '[.. | objects | select(has("command")) | .command] | map(select(test($re))) | length' "$SP_SETTINGS" 2>/dev/null)" "$SP_WANT"
sp_chk="$(PRIEST_SETTINGS_FILE="$SP_SETTINGS" bash "$SPACED/install.sh" --prefix "$TMP/bin-sp" --check 2>&1)"
check "  and --check does not claim it cannot tell" \
      "$(printf '%s' "$sp_chk" | grep -c 'cannot tell')" "0"
# WITHOUT jq, which is the only path where the splitting is visible: every other
# consumer of trigger_sources short-circuits while jq is present. A jq-less
# --uninstall cannot remove anything, so it must say so and name the file — and a
# split path makes it name a fragment. NO_JQ is a PATH with a `jq` that is not there.
NO_JQ="$TMP/nojq"; mkdir -p "$NO_JQ"
for c in bash sed awk grep cat mkdir rm cp mv ln chmod find sort uniq tr head basename dirname readlink git date printf; do
  p="$(command -v "$c" 2>/dev/null)" && ln -sf "$p" "$NO_JQ/$c"
done
# --check HAS ITS OWN SWEEP, and it had no assertion that could fail: the two checks
# above run with jq present, where trigger_unremovable short-circuits, so they read 0
# whether the sweep splits or not — mutating --check's loop back to the round-2 bug
# left the suite green. Its damage is a FALSE POSITIVE, and this is the fixture that
# shows one: a settings file holding no priest hook at all, and one foreign hook under
# the same spaced parent. Split, the first fragment is that shared prefix, `grep -F`
# matches the foreigner, and --check tells a user with nothing stuck that it cannot
# tell — on the one mode whose entire job is to report accurately.
FOREIGN_SP="$TMP/foreign-sp.json"
cat > "$FOREIGN_SP" <<JSON
{
  "hooks": {
    "ZZSomeOtherEvent": [
      {"hooks": [{"type": "command", "command": "$TMP/a dir with spaces/not-ours.sh"}]}
    ]
  }
}
JSON
sp_chk_nojq="$(PRIEST_SETTINGS_FILE="$FOREIGN_SP" PATH="$NO_JQ" \
               bash "$SPACED/install.sh" --prefix "$TMP/bin-sp" --check 2>&1)"
check "  a jq-less --check does not read a foreign hook as one of ours" \
      "$(printf '%s' "$sp_chk_nojq" | grep -c 'cannot tell')" "0"

sp_nojq="$(PRIEST_SETTINGS_FILE="$SP_SETTINGS" PRIEST_SKILL_DIR="$TMP/skills-sp" PATH="$NO_JQ" \
           bash "$SPACED/install.sh" --prefix "$TMP/bin-sp" --uninstall 2>&1)"
check "  a jq-less uninstall names the whole spaced path, not a fragment" \
      "$(printf '%s' "$sp_nojq" | grep -c "$SPACED/hooks/priest-notify.sh")" "1"
check "  and reports it once per source rather than once per fragment" \
      "$(printf '%s' "$sp_nojq" | grep -c 'could NOT be removed')" "$TRIGGER_SRCS"

sp_un="$(PRIEST_SETTINGS_FILE="$SP_SETTINGS" PRIEST_SKILL_DIR="$TMP/skills-sp" \
         bash "$SPACED/install.sh" --prefix "$TMP/bin-sp" --uninstall 2>&1)"
check "  and --uninstall removes every trigger from it" \
      "$(jq -r --arg re "$TRIGGER_RE" '[.. | objects | select(has("command")) | .command] | map(select(test($re))) | length' "$SP_SETTINGS" 2>/dev/null)" "0"
check "  and --uninstall names no truncated path" \
      "$(printf '%s' "$sp_un" | grep -c 'could NOT be removed')" "0"

# --- uninstall ------------------------------------------------------------
# A foreign file must survive it, same as install refuses to clobber one.
printf '#!/bin/sh\necho keep me\n' > "$BIN/priest-label.bak"
bash "$REPO/install.sh" --prefix "$BIN" --uninstall >/dev/null 2>&1
check "uninstall removes every link" "$(find "$BIN" -type l | wc -l | tr -d ' ')" "0"
check "uninstall removes the skill" "$([ -e "$PRIEST_SKILL_DIR/priest" ] && echo present || echo gone)" "gone"
check "uninstall leaves foreign files" "$(cat "$BIN/priest-label.bak")" "#!/bin/sh
echo keep me"
check "uninstall leaves the checkout intact" "$([ -f "$REPO/bin/priest-shadow" ] && echo yes)" "yes"
check "uninstall removes every priest trigger" \
      "$(jq -r --arg re "$TRIGGER_RE" '[.. | objects | select(has("command")) | .command] | map(select(test($re))) | length' "$PRIEST_SETTINGS_FILE" 2>/dev/null)" "0"
check "uninstall leaves the foreign hook" \
      "$(reg_cmds | grep -c '/somebody/elses/hook.sh' | tr -d ' ')" "1"
check "uninstall leaves an unrelated key" \
      "$(jq -r '.permissions.allow[0]' "$PRIEST_SETTINGS_FILE" 2>/dev/null)" "Bash(ls:*)"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
