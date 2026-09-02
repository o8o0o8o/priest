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

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
pass=0; fail=0

ok()   { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad()  { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }
check(){ if [ "$2" = "$3" ]; then ok "$1 ($3)"; else bad "$1 — want '$3', got '$2'"; fi; }

command -v jq >/dev/null 2>&1 || { echo "SKIP: jq not installed"; exit 0; }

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
# The regression: fourteen bin/ commands and skills/gleaner were once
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
check "the gleaner skill is linked" "$(readlink "$PRIEST_SKILL_DIR/gleaner")" "$REPO/skills/gleaner"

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

# --- the plugin install: link it, never leave a stale copy -----------------
# The regression: Claude Code installs a `directory`-source marketplace by
# COPYING the tree into its plugins dir and re-copies only on an explicit
# update. plugin.json's version keys that path, so a plugin whose version does
# not move is never refreshed AND never gets a new directory — the copy ages
# silently while every run executes it. Measured on this repo: eight days and
# ~40 files behind, three files missing outright.
#
# Every case below builds its own CLAUDE_CONFIG_DIR under $TMP and passes it
# per-invocation, so the assertions above keep the environment they were
# written for and the developer's real ~/.claude/plugins is never touched.
# `plugin_fixture <dir> <registered-src|"">` writes the two registration files
# Claude Code keeps; an empty second argument registers the marketplace as a
# github source, which is the "not ours" case.
plugin_fixture() {
  local cfg="$1" src="$2" installpath="$3"
  mkdir -p "$cfg/plugins"
  if [ -n "$src" ]; then
    cat > "$cfg/plugins/known_marketplaces.json" <<JSON
{ "crusher-plugin": { "source": { "source": "directory", "path": "$src" } } }
JSON
  else
    cat > "$cfg/plugins/known_marketplaces.json" <<JSON
{ "crusher-plugin": { "source": { "source": "github", "repo": "someone/elsewhere" } } }
JSON
  fi
  cat > "$cfg/plugins/installed_plugins.json" <<JSON
{ "version": 2, "plugins": { "crusher@crusher-plugin": [ { "scope": "user", "installPath": "$installpath", "version": "0.41.0" } ] } }
JSON
}

# 1. a stale COPY the registration claims -> becomes a link, copy preserved
PC="$TMP/pc-stale"; PCC="$PC/plugins/cache/crusher-plugin/crusher/0.41.0"
mkdir -p "$(dirname "$PCC")"
cp -R "$REPO/plugins/crusher" "$PCC"
printf 'stale\n' > "$PCC/STALE-PROOF.txt"
plugin_fixture "$PC" "$REPO/plugins/crusher" "$PCC"
env CLAUDE_CONFIG_DIR="$PC" PRIEST_SKILL_DIR="$TMP/skills-pc1" bash "$REPO/install.sh" --prefix "$TMP/bin-pc1" >/dev/null 2>&1
check "plugin cache: stale copy relinked to the checkout" \
  "$(readlink "$PCC")" "$REPO/plugins/crusher"
# The copy is MOVED, never deleted — the one property that makes a wrong
# relink recoverable. Assert the bytes survived, not merely that a path exists.
check "plugin cache: displaced copy preserved" \
  "$(cat "$PCC".bak-*/STALE-PROOF.txt 2>/dev/null)" "stale"

# 2. a real directory the registration does NOT claim -> untouched, no link
PF="$TMP/pc-foreign"; PFC="$PF/plugins/cache/crusher-plugin/crusher/0.41.0"
mkdir -p "$(dirname "$PFC")"
cp -R "$REPO/plugins/crusher" "$PFC"
printf 'foreign\n' > "$PFC/OWNER.txt"
# Registered as a github source: it carries the marker the locator searches on,
# so it IS enumerated — the case would be vacuous if the locator skipped it.
plugin_fixture "$PF" "" "$PFC"
env CLAUDE_CONFIG_DIR="$PF" PRIEST_SKILL_DIR="$TMP/skills-pc2" bash "$REPO/install.sh" --prefix "$TMP/bin-pc2" >/dev/null 2>&1
check "plugin cache: foreign install left untouched" \
  "$([ -L "$PFC" ] && echo relinked || cat "$PFC/OWNER.txt")" "foreign"
check "plugin cache: no backup taken of a foreign install" \
  "$(ls -d "$PFC".bak-* 2>/dev/null | wc -l | tr -d ' ')" "0"

# 3. no plugin installed at all -> nothing created, still exits 0
PN="$TMP/pc-absent"; mkdir -p "$PN/plugins"
env CLAUDE_CONFIG_DIR="$PN" PRIEST_SKILL_DIR="$TMP/skills-pc3" bash "$REPO/install.sh" --prefix "$TMP/bin-pc3" >/dev/null 2>&1
rc=$?
check "plugin cache: absent install is a clean no-op" \
  "$rc:$(find "$PN/plugins" -mindepth 1 2>/dev/null | wc -l | tr -d ' ')" "0:0"

# 4. already a symlink, pointing somewhere else -> target NOT rewritten
# A link is somebody's deliberate act and its target may be a checkout this
# installer knows nothing about. Distinct from the directory case: `mv` on a
# symlink moves the link, not what it points at, so without its own branch this
# would displace someone's link and silently repoint it.
PS="$TMP/pc-otherlink"; PSC="$PS/plugins/cache/crusher-plugin/crusher/0.41.0"
OTHER="$TMP/pc-otherlink-target"
mkdir -p "$(dirname "$PSC")"
cp -R "$REPO/plugins/crusher" "$OTHER"
ln -s "$OTHER" "$PSC"
plugin_fixture "$PS" "$REPO/plugins/crusher" "$PSC"
env CLAUDE_CONFIG_DIR="$PS" PRIEST_SKILL_DIR="$TMP/skills-pc4" bash "$REPO/install.sh" --prefix "$TMP/bin-pc4" >/dev/null 2>&1
check "plugin cache: foreign symlink target preserved" \
  "$(readlink "$PSC")" "$OTHER"

# --- the plugin link in --check and --uninstall ----------------------------
# Every link install.sh places is reported by --check and removed by
# --uninstall. The plugin link was the exception. Note both mode blocks run
# BEFORE install.sh's `jq` dependency check, so neither may depend on jq —
# which is why they test the link with readlink rather than with the
# ownership predicate that needs it.
#
# plugin_link_fixture <cfg> — a cfg dir whose cache path is a link to THIS repo.
plugin_link_fixture() {
  local cfg="$1" path="$1/plugins/cache/crusher-plugin/crusher/0.41.0"
  mkdir -p "$(dirname "$path")"
  ln -s "$REPO/plugins/crusher" "$path"
  printf '%s\n' "$path"
}

# 1. --check reports it, with the target
PL="$TMP/pl-ours"; PLP="$(plugin_link_fixture "$PL")"
out="$(env CLAUDE_CONFIG_DIR="$PL" PRIEST_SKILL_DIR="$TMP/sk-pl1" bash "$REPO/install.sh" --prefix "$TMP/bin-pl1" --check 2>&1)"
check "plugin link: reported by --check with its target" \
  "$(printf '%s' "$out" | grep -c "^  ok    plugin install → $REPO/plugins/crusher$")" "1"
# ... and the not-installed line must NOT appear in that same run. Without this,
# deleting the `[ "$plugin_ours" -gt 0 ] ||` guard in install.sh would make the
# line print unconditionally and every other case here would still pass: the
# not-installed case runs against a DIFFERENT fixture, so it never observes the
# two lines together. The plan claims they are mutually exclusive; this is the
# assertion that makes the claim checkable.
check "plugin link: --check does not also claim it is not installed" \
  "$(printf '%s' "$out" | grep -c 'plugin install not linked to this checkout')" "0"

# 2. --check says so distinctly when no link of ours is present
PLN="$TMP/pl-none"; mkdir -p "$PLN/plugins"
out="$(env CLAUDE_CONFIG_DIR="$PLN" PRIEST_SKILL_DIR="$TMP/sk-pl2" bash "$REPO/install.sh" --prefix "$TMP/bin-pl2" --check 2>&1)"
check "plugin link: reported by --check as not installed" \
  "$(printf '%s' "$out" | grep -c 'plugin install not linked to this checkout')" "1"

# 3. --check is read-only over the plugin tree. Same shape as the bin-link
# assertion above: a manifest of every path plus what each link points at.
# Hashes symlinks (path + target), directories (path), AND regular files
# (path + content digest). The file arm is load-bearing rather than thorough:
# with only the link and directory arms, a stray write of a regular file INSIDE
# an existing directory changes nothing the manifest sees, so "changed nothing"
# would stay green while --check had stopped being read-only. The criterion says
# byte-identical, so the comparison has to be able to see bytes.
plugin_manifest() {
  find "$1" -mindepth 1 -maxdepth 6 \( -type l -o -type d -o -type f \) -exec sh -c '
    for p in "$@"; do
      if [ -L "$p" ]; then printf "%s L %s\n" "$p" "$(readlink "$p")"
      elif [ -d "$p" ]; then printf "%s D\n" "$p"
      else printf "%s F %s\n" "$p" "$(shasum < "$p" 2>/dev/null | cut -d" " -f1)"
      fi
    done' _ {} + 2>/dev/null | sort | shasum
}
# A FRESH fixture, not $PL. Case 1 already ran --check against $PL, so a
# baseline taken there would be captured AFTER that run — and any write --check
# makes idempotently would already be present in `before`, matching `after` and
# passing while --check was not read-only at all. Verified by mutation: with the
# shared fixture, a stray file write went undetected; with this one it fails.
PLR="$TMP/pl-readonly"; plugin_link_fixture "$PLR" >/dev/null
before="$(plugin_manifest "$PLR/plugins")"
env CLAUDE_CONFIG_DIR="$PLR" PRIEST_SKILL_DIR="$TMP/sk-pl3" bash "$REPO/install.sh" --prefix "$TMP/bin-pl3" --check >/dev/null 2>&1
check "plugin link: --check changed nothing" "$(plugin_manifest "$PLR/plugins")" "$before"

# 4. --uninstall removes ours and leaves everything else. One fixture carries
# all four survivors at once, so a branch that over-reaches is caught here
# rather than in a case that only looks at its own path.
PLU="$TMP/pl-uninstall"; PLUP="$(plugin_link_fixture "$PLU")"
cp -R "$REPO/plugins/crusher" "$PLUP.bak-20260101000000"
PLU_OTHER="$TMP/pl-uninstall-target"; cp -R "$REPO/plugins/crusher" "$PLU_OTHER"
PLU_FS="$PLU/plugins/cache/other-mp/other/1.0.0"; mkdir -p "$(dirname "$PLU_FS")"; ln -s "$PLU_OTHER" "$PLU_FS"
PLU_FD="$PLU/plugins/cache/third-mp/third/1.0.0"; mkdir -p "$(dirname "$PLU_FD")"; cp -R "$REPO/plugins/crusher" "$PLU_FD"
env CLAUDE_CONFIG_DIR="$PLU" PRIEST_SKILL_DIR="$TMP/sk-pl4" bash "$REPO/install.sh" --prefix "$TMP/bin-pl4" --uninstall >/dev/null 2>&1
check "plugin link: --uninstall removed ours" \
  "$([ -e "$PLUP" ] && echo present || echo gone)" "gone"
check "plugin link: --uninstall left the backup" \
  "$([ -d "$PLUP.bak-20260101000000" ] && echo intact)" "intact"
check "plugin link: --uninstall left a foreign symlink" \
  "$(readlink "$PLU_FS")" "$PLU_OTHER"
check "plugin link: --uninstall left a foreign directory" \
  "$([ -d "$PLU_FD" ] && [ ! -L "$PLU_FD" ] && echo intact)" "intact"

# 5. The mv-failure guard has regression cover.
# Gate B on the run that added the guard mutated it into a bare
# `mv ... 2>/dev/null` falling through to `ln -s` — the one sequence that
# destroys the copy the step exists to preserve — and this suite stayed green,
# because no fixture ever made the mv fail. An unwritable PARENT makes it fail:
# renaming within a directory needs write permission on that directory.
# The mode is restored immediately after the run, before any assertion can
# fail out and leave $TMP unremovable for the EXIT trap.
PLM="$TMP/pl-mvfail"; PLMP="$PLM/plugins/cache/crusher-plugin/crusher/0.41.0"
mkdir -p "$(dirname "$PLMP")"
cp -R "$REPO/plugins/crusher" "$PLMP"
printf 'stale\n' > "$PLMP/STALE-PROOF.txt"
plugin_fixture "$PLM" "$REPO/plugins/crusher" "$PLMP"
chmod 555 "$(dirname "$PLMP")"
env CLAUDE_CONFIG_DIR="$PLM" PRIEST_SKILL_DIR="$TMP/sk-pl5" bash "$REPO/install.sh" --prefix "$TMP/bin-pl5" >/dev/null 2>&1
mvrc=$?
chmod 755 "$(dirname "$PLMP")"
check "plugin cache: unwritable parent aborts non-zero" \
  "$([ "$mvrc" -ne 0 ] && echo nonzero || echo "zero($mvrc)")" "nonzero"
check "plugin cache: unwritable parent leaves the copy intact" \
  "$([ -L "$PLMP" ] && echo relinked || cat "$PLMP/STALE-PROOF.txt")" "stale"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
