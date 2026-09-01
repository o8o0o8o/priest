#!/usr/bin/env bash
# contract-repin.test.sh — `priest-contract-drift --repin` may fix a stale pin, and
# may NEVER fix anything else.
#
# WHY THIS SUITE EXISTS. The pin records a plugin version and commit, so it goes
# stale on every plugin release, by construction. Two releases in one afternoon is
# enough to make the drift check read as noise — and a check that reads as noise is
# waved through, taking any real drift with it. `--repin` removes the chore so the
# check keeps its signal. That trade is only safe while the refusal holds, so the
# refusal is what this suite spends its assertions on.
#
# THE ASYMMETRY THAT MATTERS. A false refusal costs one manual edit. A false repin
# records "verified against <version>" for a contract nobody re-read, and every
# later check passes green against it — the exact laundering the drift check exists
# to prevent, made permanent and invisible. So every ambiguous case must refuse.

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

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$HERE/.."
DRIFT="$ROOT/bin/priest-contract-drift"
pass=0; fail=0

expect() { # name want got
  if [ "$2" = "$3" ]; then printf 'ok   %s (%s)\n' "$1" "$3"; pass=$((pass+1))
  else printf 'FAIL %s\n  want %s\n  got  %s\n' "$1" "$2" "$3"; fail=$((fail+1)); fi
}

SRC="${PRIEST_TEST_PLUGIN:-$ROOT/plugins/crusher}"
if [ ! -d "$SRC/.claude-plugin" ]; then
  printf 'SKIP contract-repin: no plugin checkout at %s\n' "$SRC"
  printf '\n0 passed, 0 failed (skipped)\n'; exit 0
fi

WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT

# An isolated copy of priest, so a repin under test can never touch the real pins.
# This is not tidiness: an earlier draft of this suite ran against the live checkout
# and silently rewrote lib/priest-lib.sh while "testing" the refusal path.
copy_priest() {
  rm -rf "$WORK/priest"; mkdir -p "$WORK/priest"
  cp -R "$ROOT/bin" "$ROOT/lib" "$ROOT/docs" "$WORK/priest/" 2>/dev/null
}
pins() { printf '%s|%s' \
  "$(sed -n 's/^PRIEST_PINNED_PLUGIN_VERSION="\(.*\)"/\1/p' "$WORK/priest/lib/priest-lib.sh")" \
  "$(sed -n 's/^PRIEST_PINNED_PLUGIN_COMMIT="\(.*\)"/\1/p' "$WORK/priest/lib/priest-lib.sh")"; }
con_pins() { printf '%s|%s' \
  "$(sed -n 's#^| Plugin version | `\([^`]*\)`.*#\1#p' "$WORK/priest/docs/CONTRACT.md")" \
  "$(sed -n 's#^| Commit | `\([^`]*\)` |#\1#p' "$WORK/priest/docs/CONTRACT.md")"; }
set_pin() { # version commit
  sed -i.bak -e "s/^PRIEST_PINNED_PLUGIN_VERSION=\".*\"/PRIEST_PINNED_PLUGIN_VERSION=\"$1\"/" \
             -e "s/^PRIEST_PINNED_PLUGIN_COMMIT=\".*\"/PRIEST_PINNED_PLUGIN_COMMIT=\"$2\"/" \
             "$WORK/priest/lib/priest-lib.sh"
  sed -i.bak -e "s#^| Plugin version | \`.*\` (\`.claude-plugin/plugin.json\`) |#| Plugin version | \`$1\` (\`.claude-plugin/plugin.json\`) |#" \
             -e "s#^| Commit | \`.*\` |#| Commit | \`$2\` |#" \
             "$WORK/priest/docs/CONTRACT.md"
  rm -f "$WORK/priest"/lib/*.bak "$WORK/priest"/docs/*.bak
}
run() { PRIEST_PLUGIN_ROOT="$1" bash "$WORK/priest/bin/priest-contract-drift" "${@:2}" >"$WORK/out" 2>&1; printf '%s' "$?"; }

# The EXTERNAL fixture is synthesised rather than borrowed. It used to be a copy
# of a sibling checkout, which gave it a real git history for free — and made the
# suite depend on a directory beside the repo. After the plugin was vendored and
# renamed, no such checkout exists under any name this file may write, so `cp -R`
# started copying the VENDORED fork instead: `rev-parse HEAD` then returned
# priest's own commit and nine assertions failed against a fixture that was no
# longer external at all.
#
# So: copy the plugin's FILES, then give the copy a git history of its own. That
# is what "external" means to the code under test — a root whose HEAD is its own
# — and it is now true by construction instead of by geography.
PLUG="$WORK/plugin"; cp -R "$SRC" "$PLUG"
rm -f "$PLUG/VENDORED"          # an external checkout carries no vendoring marker
rm -rf "$PLUG/.git"
git -C "$PLUG" init -q
git -C "$PLUG" config user.email t@t; git -C "$PLUG" config user.name t
git -C "$PLUG" add -A >/dev/null 2>&1
git -C "$PLUG" commit -qm "synthetic external plugin" >/dev/null 2>&1
REAL_V="$(jq -r '.version' "$PLUG/.claude-plugin/plugin.json")"
REAL_C="$(git -C "$PLUG" rev-parse --short HEAD 2>/dev/null || printf 'unknown')"

echo "== a stale pin with every field intact: repin is the correct answer =="
copy_priest; set_pin "0.0.1" "deadbee"
expect "plain check reports drift"            "3" "$(run "$PLUG")"
expect "repin succeeds"                       "0" "$(run "$PLUG" --repin)"
expect "lib pin now matches the plugin"       "$REAL_V|$REAL_C" "$(pins)"
expect "CONTRACT.md pin matches too"          "$REAL_V|$REAL_C" "$(con_pins)"
expect "and the check is now clean"           "0" "$(run "$PLUG")"

echo
echo "== a MOVED FIELD: repin must refuse, and must change nothing =="
# The mutation must not merely rename to a superstring: `expected_next_action_X`
# still CONTAINS the token, so a substring check keeps passing. An earlier draft of
# this test made exactly that mistake and reported a passing refusal that never ran.
copy_priest; set_pin "0.0.1" "deadbee"
BEFORE_LIB="$(pins)"; BEFORE_CON="$(con_pins)"
perl -0pi -e 's/expected_next_action/ENA_RENAMED/g' "$PLUG/skills/crusher/SKILL.md"
expect "repin REFUSES when a read field moved"   "3" "$(run "$PLUG" --repin)"
expect "  ...and says so"                        "1" "$(grep -c 'REFUSING TO REPIN' "$WORK/out")"
expect "  ...naming the drifted field"           "1" "$(grep -c 'DRIFT expected_next_action' "$WORK/out")"
expect "  ...leaving lib/priest-lib.sh alone"    "$BEFORE_LIB" "$(pins)"
expect "  ...leaving docs/CONTRACT.md alone"     "$BEFORE_CON" "$(con_pins)"
# The control that proves the refusal was caused by the FIELD, not by the stale pin:
# restore the field and the identical stale pin now repins.
cp -R "$SRC/skills" "$PLUG/" 2>/dev/null
expect "control: same stale pin repins once the field is back" "0" "$(run "$PLUG" --repin)"

echo
echo "== an already-current pin is a no-op, not a rewrite =="
# `--repin` on an in-sync repo takes the ordinary in-sync exit, before the repin block
# is reached. Asserted explicitly because the first draft of this suite expected a
# dedicated "nothing to repin" message, which exposed that branch as unreachable: an
# in-sync run exits 0 earlier, so pin_drift==0 could never hold there. The dead guard
# was removed rather than made reachable; this asserts the behaviour that replaced it.
copy_priest; set_pin "$REAL_V" "$REAL_C"
expect "repin is a no-op"                     "0" "$(run "$PLUG" --repin)"
expect "  ...taking the ordinary in-sync exit" "1" "$(grep -c 'in sync' "$WORK/out")"
expect "  ...claiming no repin happened"      "0" "$(grep -c 'REPINNED' "$WORK/out")"
expect "  ...pins untouched"                  "$REAL_V|$REAL_C" "$(pins)"

echo
echo "== --repin is opt-in: the plain check never writes =="
copy_priest; set_pin "0.0.1" "deadbee"
B="$(pins)"
expect "plain check drifts"                   "3" "$(run "$PLUG")"
expect "  ...and rewrote NOTHING"             "$B" "$(pins)"
# priest ships no hooks (GOALS L8): a repin that fired without being asked would be a
# trigger by another name, and would destroy the signal that says "re-read the contract".
expect "  ...and never claims to have repinned" "0" "$(grep -c 'REPINNED' "$WORK/out")"

echo
echo "== --scan: a malformed row gates a LIVE run, and only reports a finished one =="
# WHY THIS SPLIT EXISTS. A finished run's STATE.json lives in its worktree forever, so
# one malformed legacy row made --scan exit 3 on EVERY future /priest in that clone --
# not repinnable (the pin was fine), not fixable without editing another run's state
# (which the invariants forbid). A gate nobody can clear is one everybody waves
# through, and the live-run case gets waved through with it. So the exit code splits
# on run state while the REPORT stays complete either way.
copy_priest; set_pin "$REAL_V" "$REAL_C"
mkscan() { # $1 = phase
  rm -rf "$WORK/scan"; mkdir -p "$WORK/scan/.priest/crusher/feat/x"
  printf '{"phase":"%s","approved":true,"gates":{"gate_b":{"passes":[{"scope":"full","self_inflicted":false,"findings":{"required":1}}]}}}' \
    "$1" > "$WORK/scan/.priest/crusher/feat/x/STATE.json"
}
mkscan gate-b
expect "a malformed row in an UNFINISHED run drifts"  "3" "$(run "$PLUG" --scan "$WORK/scan")"
expect "  ...and names it as still-classifiable"      "1" "$(grep -c 'UNFINISHED runs lack n/reopened' "$WORK/out")"
mkscan done
expect "the SAME row in a finished run does not gate" "0" "$(run "$PLUG" --scan "$WORK/scan")"
expect "  ...but is still reported in full"           "1" "$(grep -c 'only in runs at phase=done' "$WORK/out")"
expect "  ...and is not silently downgraded to ok"    "0" "$(grep -c 'entries all carry the CONTRACT' "$WORK/out")"
# A well-formed row must still read ok, or the check has stopped distinguishing anything.
rm -rf "$WORK/scan"; mkdir -p "$WORK/scan/.priest/crusher/feat/x"
printf '{"phase":"done","approved":true,"gates":{"gate_b":{"passes":[{"n":1,"reopened":0,"scope":"full","self_inflicted":false}]}}}' \
  > "$WORK/scan/.priest/crusher/feat/x/STATE.json"
wf_rc="$(run "$PLUG" --scan "$WORK/scan")"   # `run` prints the exit code; capture it first
expect "a well-formed row does not drift"             "0" "$wf_rc"
expect "  ...and reads ok"                            "1" "$(grep -c 'entries all carry the CONTRACT' "$WORK/out")"

# --- vendored provenance ------------------------------------------------------
# WHY THIS BLOCK EXISTS. Vendoring the plugin into plugins/ broke the commit check
# in a way that read as an ordinary drift: `git rev-parse HEAD` inside the copy
# returns PRIEST'S head, not the plugin's, because the copy has no history of its
# own. Every FIELD check still passed, so the failure mode was not a red check —
# it was `--repin` cheerfully pinning CONTRACT.md to a priest commit, after which
# the pin advances on every commit to this repo and can never detect anything.
#
# So the assertions here are about PROVENANCE, and all three are negative: the
# marker must be believed only while it is verifiable, and refused when it names
# this repo's own HEAD.
VSRC="$ROOT/plugins/crusher"
if [ ! -f "$VSRC/VENDORED" ]; then
  printf '\nSKIP vendored provenance: no vendored plugin at %s\n' "$VSRC"
else
  printf '\n== vendored provenance ==\n'
  VREPO="$WORK/vrepo"
  mkvendored() { # rebuild a self-contained git repo that LOOKS like priest-with-crusher
    rm -rf "$VREPO"; mkdir -p "$VREPO/plugins"
    cp -R "$ROOT/bin" "$ROOT/lib" "$ROOT/docs" "$VREPO/"
    cp -R "$VSRC" "$VREPO/plugins/crusher"
    git -C "$VREPO" init -q
    git -C "$VREPO" config user.email t@t; git -C "$VREPO" config user.name t
    git -C "$VREPO" add -A >/dev/null 2>&1
    git -C "$VREPO" commit -qm init >/dev/null 2>&1
  }
  # The tree hash must be recomputed for THIS repo: ls-files -s hashes blobs, which
  # survive the copy, but a stale marker would make every case below fail for the
  # wrong reason and look like the check working.
  retree() {
    local t
    t="$(git -C "$VREPO" ls-files -s plugins/crusher | grep -v '/VENDORED$' | shasum | awk '{print $1}' | cut -c1-16)"
    jq --arg t "$t" '.tree_sha=$t' "$VREPO/plugins/crusher/VENDORED" > "$VREPO/v.tmp"
    mv "$VREPO/v.tmp" "$VREPO/plugins/crusher/VENDORED"
    git -C "$VREPO" add -A >/dev/null 2>&1; git -C "$VREPO" commit -qm retree >/dev/null 2>&1
  }
  vrun() { "$VREPO/bin/priest-contract-drift" "$@" > "$WORK/vout" 2>&1; printf '%s' "$?"; }

  mkvendored; retree
  vrc="$(vrun)"
  expect "vendored: provenance is read from VENDORED, not git HEAD" \
    "1" "$(grep -c 'provenance read from VENDORED' "$WORK/vout")"
  expect "vendored: the upstream commit is NOT this repo's HEAD" \
    "0" "$(grep -c "commit is $(git -C "$VREPO" rev-parse --short HEAD)" "$WORK/vout")"
  expect "vendored: a clean copy reports the tree as matching" \
    "1" "$(grep -cE 'tree matches VENDORED' "$WORK/vout")"
  # `forked` separates "the tree is what was recorded" from "what was recorded is
  # upstream verbatim". One hash cannot carry both, and after the wholesale rename
  # the second went false while the first stayed true — so a fork must SAY it is a
  # fork rather than keep describing itself by an upstream revision it no longer is.
  expect "vendored: a fork says so instead of claiming to be upstream" \
    "1" "$(grep -c 'is a FORK of' "$WORK/vout")"
  expect "vendored: ...and calls its pin ancestry, not identity" \
    "1" "$(grep -c 'records ANCESTRY' "$WORK/vout")"

  # 1. an edited copy invalidates its own provenance, and is FIELD drift — so it
  #    cannot be repinned away. An edited vendored tree is a local fork, not a
  #    stale pin, and those need opposite responses.
  mkvendored; retree
  printf '\n# local tweak\n' >> "$VREPO/plugins/crusher/hooks/crusher-resume-list.sh"
  git -C "$VREPO" add -A >/dev/null 2>&1; git -C "$VREPO" commit -qm edit >/dev/null 2>&1
  vrun >/dev/null
  expect "vendored: a locally edited copy drifts" \
    "1" "$(grep -c 'the copy changed since it was recorded' "$WORK/vout")"
  vrun --repin >/dev/null
  expect "vendored: an edited copy REFUSES the repin (field, not pin)" \
    "1" "$(grep -c 'a field the classifier reads has drifted' "$WORK/vout")"

  # 2. a marker naming a commit of THIS repo is refused even when every field is ok.
  #    Note the extra retree commit after the lie: the marker then names a commit
  #    that is no longer HEAD, which is what proved an equality check insufficient.
  #    This is the exact laundering the block exists to prevent: fields green, pin
  #    stale, repin available — and the value it would write is meaningless.
  mkvendored; retree
  head="$(git -C "$VREPO" rev-parse --short HEAD)"
  jq --arg h "$head" '.upstream_commit=$h' "$VREPO/plugins/crusher/VENDORED" > "$VREPO/v.tmp"
  mv "$VREPO/v.tmp" "$VREPO/plugins/crusher/VENDORED"
  git -C "$VREPO" add -A >/dev/null 2>&1; git -C "$VREPO" commit -qm lie >/dev/null 2>&1
  retree
  vrun --repin >/dev/null
  expect "vendored: a marker naming a commit of this repo REFUSES the repin" \
    "1" "$(grep -c "REFUSING TO REPIN — $head is a commit of THIS repo" "$WORK/vout")"
  # The pin compared against is the one THIS repo ships, not the synthetic
  # fixture's: VREPO is built from $ROOT, so a refusal leaving it untouched means
  # it still reads what lib/priest-lib.sh records.
  expect "vendored: ...and the pin is left untouched" \
    "$(sed -n 's/^PRIEST_PINNED_PLUGIN_COMMIT="\(.*\)"/\1/p' "$ROOT/lib/priest-lib.sh")" \
    "$(sed -n 's/^PRIEST_PINNED_PLUGIN_COMMIT="\(.*\)"/\1/p' "$VREPO/lib/priest-lib.sh")"

  # 3. a marker disagreeing with the copy's own plugin.json — one of the two is
  #    wrong and neither is authoritative over the other, so it drifts rather than
  #    picking a winner.
  mkvendored
  jq '.upstream_version="0.0.1-not-real"' "$VREPO/plugins/crusher/VENDORED" > "$VREPO/v.tmp"
  mv "$VREPO/v.tmp" "$VREPO/plugins/crusher/VENDORED"
  git -C "$VREPO" add -A >/dev/null 2>&1; git -C "$VREPO" commit -qm mismatch >/dev/null 2>&1
  retree; vrun >/dev/null
  # A FORK may legitimately carry its own version, so the mismatch is a warning
  # there and a drift on a verbatim vendoring. Both branches are asserted: a check
  # that only ever ran on one of them would go quietly dead the day the other
  # became the common case, which is exactly what the rename did here.
  expect "vendored: a FORK's own version mismatch is a warning, not drift" \
    "1" "$(grep -c 'VENDORED records ancestry' "$WORK/vout")"
  jq '.forked=false' "$VREPO/plugins/crusher/VENDORED" > "$VREPO/v.tmp"
  mv "$VREPO/v.tmp" "$VREPO/plugins/crusher/VENDORED"
  git -C "$VREPO" add -A >/dev/null 2>&1; git -C "$VREPO" commit -qm unfork >/dev/null 2>&1
  retree; vrun >/dev/null
  expect "vendored: the SAME mismatch on a verbatim vendoring drifts" \
    "1" "$(grep -c "VENDORED says 0.0.1-not-real but the copy's plugin.json says" "$WORK/vout")"

  # 4. THE NON-REGRESSION. An external checkout must still read git HEAD — the
  #    vendored path is an addition, not a replacement, and a sibling checkout is
  #    still how a run that executed under the old plugin gets read.
  if [ -d "$PLUG/.git" ]; then
    PRIEST_PLUGIN_ROOT="$PLUG" vrun >/dev/null
    expect "external: still reads git HEAD, no vendored note" \
      "0" "$(grep -c 'provenance read from VENDORED' "$WORK/vout")"
    expect "external: reports the sibling's own commit" \
      "1" "$(grep -c "$(git -C "$PLUG" rev-parse --short HEAD)" "$WORK/vout")"
  fi
fi

echo "== 2c: the field checks must cover the root that was loaded =="
#
# 2b compares VERSIONS, which is a different question. The gap between them is
# where a clean bill of health was actually issued for code nobody was running:
# --loaded named a root whose version matched the pin, so 2b said ok, while every
# check from 3 down read a different root. Two roots can carry the same version,
# so the version match cannot stand in for this.
copy_priest; set_pin "$REAL_V" "$REAL_C"

# A second root with IDENTICAL contents, so the only thing that differs is the
# path. That is the whole point: a version-based check cannot tell these apart.
TWIN="$WORK/twin"; rm -rf "$TWIN"; cp -R "$PLUG" "$TWIN"

expect "same root: the clean verdict still reads clean" \
  "0" "$(run "$PLUG" --loaded "$PLUG")"
expect "  …and says the field checks covered it" \
  "1" "$(grep -c 'field checks read the loaded root' "$WORK/out")"
expect "  …with the unqualified sentence" \
  "1" "$(grep -c '^in sync — CONTRACT.md may be trusted as written' "$WORK/out")"

# The observed failure, reproduced: same version, different root.
expect "different root: still exits 0, since this cannot mislead the run itself" \
  "0" "$(run "$PLUG" --loaded "$TWIN")"
expect "  …but REFUSES the unqualified 'in sync'" \
  "0" "$(grep -c '^in sync — CONTRACT.md may be trusted as written' "$WORK/out")"
expect "  …saying plainly it is not the loaded root" \
  "1" "$(grep -c 'NOT the root this session loaded' "$WORK/out")"
# Canonicalised, because the check compares roots with `cd -P` — on macOS
# mktemp hands back /var/... and the real path is /private/var/..., so an
# assertion on the raw fixture path would fail on the tool being RIGHT.
PLUG_CANON="$(cd -P "$PLUG" && pwd)"; TWIN_CANON="$(cd -P "$TWIN" && pwd)"
expect "  …and names the root that WAS checked" \
  "1" "$(grep -c "checked $PLUG_CANON\$" "$WORK/out")"
expect "  …and the root that was loaded, so the mismatch is actionable" \
  "1" "$(grep -c "loaded  $TWIN_CANON\$" "$WORK/out")"
# The version check must still pass here, or the test proves nothing about the
# gap between 2b and 2c — it would just be catching a version drift twice.
expect "  …while the version check itself still reads ok" \
  "1" "$(grep -c "loaded version $REAL_V matches the pin" "$WORK/out")"

# An unresolvable --loaded is the third case: identified, and still not checked.
expect "unresolvable --loaded: also refuses the clean bill" \
  "0" "$(grep -c '^in sync — CONTRACT' <<<"$(run "$PLUG" --loaded /nonexistent/nope >/dev/null; cat "$WORK/out")")"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
