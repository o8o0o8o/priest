#!/usr/bin/env bash
# Focused test for bin/priest-gc — the on-demand worktree reporter/pruner.
#
# IT MOVED HERE FROM THE PLUGIN, with the engine and the skill. Reclaiming a clone's
# worktrees is priest's question, not the workflow's, and the retention thresholds
# moved with it into bin/priest-config's registry — which is why the settings fixture
# below writes a PRIEST config rather than the plugin's settings.json.
#
# Asserts: bash -n clean; report mode lists worktrees + a totals line and is
# read-only (AC#7); `--prune` WITHOUT `--yes` is a dry-run that deletes nothing
# (AC#9 engine guard); `--prune --yes` removes a merged+clean worktree, PRESERVES
# its branch ref, prunes the matching main-tree .priest/priest-crusher/<branch>/ + empty
# parents, and KEEPS a dirty worktree by default (AC#8); with
# worktree_cleanup_prune_dirty=true it WIP-commits a dirty worktree (BOTH a
# tracked edit AND an untracked file) then removes it, WIP retrievable on the
# branch (AC#13); the current worktree is never removed; and the SKILL exists and
# instructs confirmation and locates the engine on PATH (AC#9 skill half).
#
# Hermetic: temp git repos + PRIEST_CONFIG. No network (gh is unauthenticated in CI
# -> local-ancestry only). Exit 0 = passed.

set -uo pipefail

# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

ROOTDIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SH="$ROOTDIR/bin/priest-gc"
SKILL="$ROOTDIR/skills/priest-gc/SKILL.md"
command -v git >/dev/null 2>&1 || { echo "SKIP: git not installed"; exit 77; }
[ -f "$SH" ] || { echo "FAIL: $SH missing"; exit 1; }

PASS=0; FAIL=0
ok(){ if [ "$2" = "$3" ]; then PASS=$((PASS+1)); printf '  PASS  %-52s (%s)\n' "$1" "$2"
  else FAIL=$((FAIL+1)); printf '  FAIL  %-52s got=[%s] want=[%s]\n' "$1" "$2" "$3"; fi; }
contains(){ case "$2" in *"$3"*) ok "$1" yes yes ;; *) ok "$1" "[$2]" "contains:$3" ;; esac; }

echo "================ bin/priest-gc ================"
bash -n "$SH"; ok "bash -n clean" "$?" "0"

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
# CRUSHER_HOME no longer reaches settings — the engine says so in its own header.
# Kept only because the report still writes its throttle stamp under it.
export CRUSHER_HOME="$T/home"; mkdir -p "$CRUSHER_HOME"
# The settings the engine reads are priest's now. A scratch config keeps this
# hermetic: priest_config_path returns $PRIEST_CONFIG when it is set, so nothing
# here can read or write the developer's real one.
SETTINGS_FILE="$T/priest.conf"; export PRIEST_CONFIG="$SETTINGS_FILE"
: > "$SETTINGS_FILE"
put(){ printf '%s\n' "$1" > "$SETTINGS_FILE"; }
put '{"worktree_cleanup_prune_dirty": false}'
wtcount(){ git -C "$1" worktree list | wc -l | tr -d ' '; }

mkbase(){ # $1=dir
  local r="$1"; git init -q -b main "$r"
  git -C "$r" config user.email t@t; git -C "$r" config user.name t
  ( cd "$r" && echo base > f && git add -A && git commit -qm base ) >/dev/null 2>&1
}

# ---- report + dry-run guard (AC#7, AC#9-engine) ----
R="$T/r1"; mkbase "$R"
# real-world: priest-crusher ignores .priest/priest-crusher/ via the common-dir info/exclude, and an
# auto-created worktree carries its own .priest/priest-crusher/<branch>/ inside it. Reproduce
# that so the prune path is exercised as it runs in production (ignored files must
# NOT block `git worktree remove`).
echo '.priest/priest-crusher/' >> "$R/.git/info/exclude"
git -C "$R" worktree add -q .claude/worktrees/chore-done -b chore/done main >/dev/null 2>&1  # merged+clean
mkdir -p "$R/.claude/worktrees/chore-done/.priest/priest-crusher/chore/done"                              # ignored, inside the worktree
echo instate > "$R/.claude/worktrees/chore-done/.priest/priest-crusher/chore/done/STATE.json"
mkdir -p "$R/.priest/priest-crusher/chore/done"; echo x > "$R/.priest/priest-crusher/chore/done/STATE.json"          # main-tree history copy
# the engine's clean-check must read this worktree as CLEAN despite the .priest/priest-crusher/ dir
ok "worktree w/ ignored .priest/priest-crusher reads clean" \
  "$(git -C "$R/.claude/worktrees/chore-done" ls-files --others --exclude-standard | head -1)" ""

n0="$(wtcount "$R")"
rep="$(cd "$R" && bash "$SH" 2>/dev/null)"
contains "report: header" "$rep" "worktree disk report"
contains "report: totals line" "$rep" "total:"
ok "report: read-only (count)" "$(wtcount "$R")" "$n0"

if command -v jq >/dev/null 2>&1; then
  js="$(cd "$R" && bash "$SH" --json 2>/dev/null)"
  ok "--json: parses" "$(printf '%s' "$js" | jq -e 'type' 2>/dev/null)" '"object"'
  ok "--json: lists the merged worktree as reclaim" \
    "$(printf '%s' "$js" | jq -r '.worktrees[] | select(.branch == "chore/done") | .status')" "reclaim"
  ok "--json: counts agree with rows" \
    "$(printf '%s' "$js" | jq -r '(.reclaim_n + .kept_n) == (.worktrees | length)')" "true"
  ok "--json: read-only (count)" "$(wtcount "$R")" "$n0"
  (cd "$R" && bash "$SH" --json --prune >/dev/null 2>&1); ok "--json --prune: refused" "$?" "2"
  ok "--json --prune: deletes nothing" "$(wtcount "$R")" "$n0"
fi

dry="$(cd "$R" && bash "$SH" --prune 2>/dev/null)"
contains "prune w/o --yes: DRY-RUN" "$dry" "DRY-RUN"
ok "prune w/o --yes: deletes nothing" "$(wtcount "$R")" "$n0"

# ---- prune --yes: merged removed, branch preserved, .priest/priest-crusher pruned, dirty kept (AC#8) ----
git -C "$R" worktree add -q .claude/worktrees/chore-dirty -b chore/dirty main >/dev/null 2>&1
( cd "$R/.claude/worktrees/chore-dirty" && echo dirty >> f )   # uncommitted -> dirty (merged branch)
n1="$(wtcount "$R")"
out="$(cd "$R" && bash "$SH" --prune --yes 2>/dev/null)"
ok "prune: merged worktree gone" "$([ -d "$R/.claude/worktrees/chore-done" ] && echo yes || echo no)" "no"
ok "prune: branch ref preserved" "$(git -C "$R" rev-parse --verify --quiet chore/done >/dev/null 2>&1 && echo yes || echo no)" "yes"
ok "prune: .priest/priest-crusher/<branch> pruned" "$([ -d "$R/.priest/priest-crusher/chore/done" ] && echo yes || echo no)" "no"
ok "prune: empty parent pruned" "$([ -d "$R/.priest/priest-crusher/chore" ] && echo yes || echo no)" "no"
ok "prune: dirty worktree KEPT (default)" "$([ -d "$R/.claude/worktrees/chore-dirty" ] && echo yes || echo no)" "yes"

# ---- current worktree never removed ----
R2="$T/r2"; mkbase "$R2"
git -C "$R2" worktree add -q .claude/worktrees/chore-cur -b chore/cur main >/dev/null 2>&1  # merged+clean
out="$(cd "$R2/.claude/worktrees/chore-cur" && bash "$SH" --prune --yes 2>/dev/null)"
ok "current worktree not removed" "$([ -d "$R2/.claude/worktrees/chore-cur" ] && echo yes || echo no)" "yes"

# ---- dirty prune with prune_dirty=true: WIP-commit tracked+untracked, then remove (AC#13) ----
put '{"worktree_cleanup_prune_dirty": true}'
R3="$T/r3"; mkbase "$R3"
git -C "$R3" worktree add -q .claude/worktrees/feat-wip -b feat/wip main >/dev/null 2>&1     # merged+clean, then dirty it
( cd "$R3/.claude/worktrees/feat-wip" && echo MOD >> f && echo NEW > newfile.txt )           # tracked edit + untracked file
out="$(cd "$R3" && bash "$SH" --prune --yes 2>/dev/null)"
ok "dirty-prune: worktree removed" "$([ -d "$R3/.claude/worktrees/feat-wip" ] && echo yes || echo no)" "no"
ok "dirty-prune: branch still resolves" "$(git -C "$R3" rev-parse --verify --quiet feat/wip >/dev/null 2>&1 && echo yes || echo no)" "yes"
# the WIP commit tip must contain BOTH the tracked modification and the untracked file
tracked="$(git -C "$R3" show feat/wip:f 2>/dev/null | tail -1)"
ok "dirty-prune: tracked edit in WIP commit" "$tracked" "MOD"
ok "dirty-prune: untracked file in WIP commit" "$(git -C "$R3" cat-file -e feat/wip:newfile.txt 2>/dev/null && echo yes || echo no)" "yes"

# ---- the per-type staleness thresholds (the retention path) ----------------
# THE SUITE HAD NO FIXTURE HERE AND THAT IS HOW A REGRESSION SHIPPED GREEN. Every other
# branch in this file is merged or gated on prune_dirty, so the threshold comparison was
# dead code for the whole suite — and the move briefly made the engine read its
# thresholds through a resolver that knows nothing of the registry, returning empty for
# all nine keys and falling back to a hardcoded 14. `feat` went 30 -> 14 on any clone
# with no user config, and 21 assertions stayed green.
#
# The discriminating case is a CLEAN, UNMERGED `feat/` worktree aged between the two
# numbers: at 30 days it is kept, at 14 it is reclaimed. Nothing else tells the two
# engines apart. Age comes from CRUSHER_NOW moved FORWARD, the same seam the rest of the
# file uses, rather than from backdating a commit.
put '{}'
SR="$T/stale"; mkbase "$SR"; mkdir -p "$SR/.claude/worktrees"
git -C "$SR" worktree add -q "$SR/.claude/worktrees/feat-old" -b feat/old >/dev/null 2>&1
( cd "$SR/.claude/worktrees/feat-old" && echo work > w && git add -A && git commit -qm work ) >/dev/null 2>&1

TWENTY_D="$(( $(date +%s) + 20 * 86400 ))"   # 20 days on: past fix (14), short of feat (30)
rep_feat="$(cd "$SR" && CRUSHER_NOW="$TWENTY_D" bash "$SH" 2>/dev/null)"
feat_row="$(printf '%s\n' "$rep_feat" | grep 'feat/old' | head -1)"
contains "staleness fixture produces a feat/old row" "$feat_row" "feat/old"

# THE ASSERTION THAT DISCRIMINATES. Under the broken resolver this row read `reclaim`,
# because the engine saw 14 where the registry declares 30.
case "$feat_row" in
  *keep*)    ok "feat/ at 20d is KEPT — the registry's 30, not a hardcoded 14" "keep" "keep" ;;
  *)         ok "feat/ at 20d is KEPT — the registry's 30, not a hardcoded 14" "$feat_row" "keep" ;;
esac

# And the engine really reads the registry rather than any inline number: override the
# key to 1 day and the same worktree must flip to reclaimable.
put '{"worktree_stale_days_feat": 1}'
over_row="$(cd "$SR" && CRUSHER_NOW="$TWENTY_D" bash "$SH" 2>/dev/null | grep 'feat/old' | head -1)"
case "$over_row" in
  *reclaim*) ok "a user override of 1 day flips it to reclaim" "reclaim" "reclaim" ;;
  *)         ok "a user override of 1 day flips it to reclaim" "$over_row" "reclaim" ;;
esac

# And a SHORT-LIVED type, at an age that DISCRIMINATES. 20 days was the first attempt
# and it proved nothing: 20 exceeds 14 as well as 7, so the assertion passed identically
# under the parenthetical's value. Ten days is strictly between the two — stale under
# chore's real threshold of 7, and NOT stale under the 14 the parenthetical would have
# given it. This is the half that would have broken in the opposite direction.
put '{}'
git -C "$SR" worktree add -q "$SR/.claude/worktrees/chore-old" -b chore/old >/dev/null 2>&1
( cd "$SR/.claude/worktrees/chore-old" && echo work > w && git add -A && git commit -qm work ) >/dev/null 2>&1
TEN_D="$(( $(date +%s) + 10 * 86400 ))"
chore_row="$(cd "$SR" && CRUSHER_NOW="$TEN_D" bash "$SH" 2>/dev/null | grep 'chore/old' | head -1)"
case "$chore_row" in
  *reclaim*) ok "chore/ at 10d is RECLAIMABLE — the registry's 7, and NOT the 14 the parenthetical gave it" "reclaim" "reclaim" ;;
  *)         ok "chore/ at 10d is RECLAIMABLE — the registry's 7, and NOT the 14 the parenthetical gave it" "$chore_row" "reclaim" ;;
esac
put '{"worktree_cleanup_prune_dirty": false}'

# ---- the WIP commit never carries run state ---------------------------------
# THE ONE COMMIT IN THIS SYSTEM WITH NO UNSTAGING DEFENSE until now. When
# worktree_cleanup_prune_dirty is true the engine runs `add -A` to preserve a dirty
# worktree's work before deleting it — and `.priest/priest-crusher/` must never be
# committed, which is one of priest's own invariants rather than a preference.
#
# It was safe only because Phase 1 writes that path into the common-dir exclude for
# every run. A worktree predating that, or created by hand, is dirty BECAUSE of those
# files, and `add -A` would put STATE.json, PLAN.md and the plan text onto the user's
# branch. This fixture is exactly that worktree: run state present, nothing excluding it.
put '{"worktree_cleanup_prune_dirty": true}'
WR="$T/wiprepo"; mkbase "$WR"; mkdir -p "$WR/.claude/worktrees"
git -C "$WR" worktree add -q "$WR/.claude/worktrees/chore-wip" -b chore/wip main >/dev/null 2>&1
WPATH="$WR/.claude/worktrees/chore-wip"
mkdir -p "$WPATH/.priest/priest-crusher/chore/wip"
printf '{"phase":"execute"}\n' > "$WPATH/.priest/priest-crusher/chore/wip/STATE.json"
# A SECOND STORE, OUTSIDE THE RESOLVED RUN LAYOUT. priest_run_root names the first layout
# that exists, so a fix written against it alone left these committing: the context bundle
# carries other people's message text and ticket titles, and operations.jsonl is the
# operator audit trail. Both are the identity CLAUDE.md forbids committing.
mkdir -p "$WPATH/.priest/context"
printf '{"messages":[]}\n' > "$WPATH/.priest/context/bundle.json"
printf '{"op":"noted"}\n'  > "$WPATH/.priest/operations.jsonl"
printf 'real work\n' > "$WPATH/keepme.txt"
( cd "$WR" && CRUSHER_NOW="$(date +%s)" bash "$SH" --prune --yes --all ) >/dev/null 2>&1
wip_tree="$(git -C "$WR" ls-tree -r --name-only chore/wip 2>/dev/null)"
case "$wip_tree" in
  *".priest/priest-crusher"*) ok "the WIP commit excludes run state" "[committed run state]" "excluded" ;;
  *)                          ok "the WIP commit excludes run state" "excluded" "excluded" ;;
esac
case "$wip_tree" in
  *keepme.txt*) ok "  and still preserves the real work" "yes" "yes" ;;
  *)            ok "  and still preserves the real work" "[$wip_tree]" "yes" ;;
esac

# AND THE WORKTREE IS ACTUALLY GONE. This assertion is the one whose absence let a
# security fix break the core function: the version above it checked only the COMMIT'S
# CONTENTS, so excluding run state by unstaging it after `add -A` passed here while
# leaving those files untracked — and `git worktree remove`, correctly refusing a tree
# with untracked files, declined. The wip commit was written, nothing was reclaimed, and
# the user's branch kept a commit they never asked for.
#
# The sibling fixture that DOES assert removal carries no run state, so the two halves of
# "WIP-commit then remove" were each covered by a fixture blind to the other.
ok "  and the worktree is actually reclaimed" \
   "$([ -d "$WPATH" ] && echo present || echo gone)" "gone"

# Nothing from any priest store reached the branch — not just the one layout a resolver
# would have named. Both are checked because layouts co-exist (nothing migrates a run) and
# the plugin's per-clone exclude covers `.priest/priest-crusher/` alone.
case "$wip_tree" in
  *.priest*|*.crusher*) ok "  and no priest store of any layout is in the commit" "[$wip_tree]" "clean" ;;
  *)                    ok "  and no priest store of any layout is in the commit" "clean" "clean" ;;
esac
put '{"worktree_cleanup_prune_dirty": false}'

# ---- a TRACKED file under a store root is not deleted ----------------------
# EVERY STORE FIXTURE IN THIS FILE CREATES THEM UNTRACKED, which is how an unconditional
# `rm -rf` of the store roots shipped: it deleted tracked content out of the working
# tree, left the worktree dirty, and `git worktree remove` then refused it — on the CLEAN
# path, where no WIP commit runs at all. The engine reported `FAILED to remove … (left in
# place)` for a worktree the base removed without comment.
#
# A repository may legitimately track something under `.priest/` — it is only the RUN
# STATE that must never be committed, and run state is untracked by construction.
put '{}'
TR="$T/trackrepo"; mkbase "$TR"; mkdir -p "$TR/.claude/worktrees"
mkdir -p "$TR/.priest/notes"
printf 'a decision\n' > "$TR/.priest/notes/decisions.md"
( cd "$TR" && git add -A -f .priest/notes/decisions.md && git commit -qm "track a note" ) >/dev/null 2>&1
git -C "$TR" worktree add -q "$TR/.claude/worktrees/chore-done" -b chore/done main >/dev/null 2>&1
( cd "$TR" && CRUSHER_NOW="$(date +%s)" bash "$SH" --prune --yes --all ) >/dev/null 2>&1
ok "a tracked file under a store root does not block removal" \
   "$([ -d "$TR/.claude/worktrees/chore-done" ] && echo present || echo gone)" "gone"
ok "  and is still on the branch" \
   "$(git -C "$TR" ls-tree -r --name-only chore/done 2>/dev/null | grep -c 'decisions.md')" "1"

# ---- a worktree dirty ONLY because of a store is still reclaimable ----------
# The round-2 fixture put real work beside the stores, so its WIP commit always had
# something to stage and could not see this: with only store content dirty, excluding it
# left an empty index, the commit failed, and the engine took the KEPT arm — for good,
# blaming the commit rather than the exclusion.
put '{"worktree_cleanup_prune_dirty": true}'
SO="$T/storeonly"; mkbase "$SO"; mkdir -p "$SO/.claude/worktrees"
git -C "$SO" worktree add -q "$SO/.claude/worktrees/chore-store" -b chore/store main >/dev/null 2>&1
mkdir -p "$SO/.claude/worktrees/chore-store/.crusher/chore/store"
printf '{"phase":"execute"}\n' > "$SO/.claude/worktrees/chore-store/.crusher/chore/store/STATE.json"
( cd "$SO" && CRUSHER_NOW="$(date +%s)" bash "$SH" --prune --yes --all ) >/dev/null 2>&1
ok "a worktree dirty only because of a store is reclaimed" \
   "$([ -d "$SO/.claude/worktrees/chore-store" ] && echo present || echo gone)" "gone"
ok "  and left no wip commit behind" \
   "$(git -C "$SO" log --oneline chore/store 2>/dev/null | grep -c '^.* wip:')" "0"
put '{"worktree_cleanup_prune_dirty": false}'

# ---- nothing irreversible before the removal is known to be accepted --------
# GATE B'S DIAGNOSIS, HELD BY A TEST RATHER THAN BY CARE. Three rounds moved this defect
# instead of removing it — `add -A` before anything asked whether run state should be
# committed, `rm -rf` before the dirty test chose the path, `git clean` before
# `worktree remove` showed it would accept the tree. One invariant broken three ways:
# the loop ran the deleting half before establishing it was warranted.
#
# Both causes of a refused removal are knowable BEFORE any mutation, and these two
# fixtures are the ones the gate reproduced.
put '{"worktree_cleanup_prune_dirty": true}'

# (a) A LOCKED worktree. The flag was in the porcelain stream all along and was being
# dropped on the floor. A lock is a human saying keep this, so it outranks every reading
# including --all — and a worktree the engine will not remove must never be classified
# reclaimable, because the prune loop clears store content on that classification.
LK="$T/lockrepo"; mkbase "$LK"; mkdir -p "$LK/.claude/worktrees"
git -C "$LK" worktree add -q "$LK/.claude/worktrees/chore-lock" -b chore/lock main >/dev/null 2>&1
mkdir -p "$LK/.claude/worktrees/chore-lock/.priest/priest-crusher/chore/lock"
printf '{"phase":"execute"}\n' > "$LK/.claude/worktrees/chore-lock/.priest/priest-crusher/chore/lock/STATE.json"
git -C "$LK" worktree lock "$LK/.claude/worktrees/chore-lock" --reason keep >/dev/null 2>&1
lk_rep="$(cd "$LK" && CRUSHER_NOW="$(date +%s)" bash "$SH" 2>/dev/null | grep 'chore/lock' | head -1)"
contains "a locked worktree is never classified reclaimable" "$lk_rep" "keep"
contains "  and says why"                                   "$lk_rep" "locked"
( cd "$LK" && CRUSHER_NOW="$(date +%s)" bash "$SH" --prune --yes --all ) >/dev/null 2>&1
ok "  and its store survives the prune it was never eligible for" \
   "$([ -f "$LK/.claude/worktrees/chore-lock/.priest/priest-crusher/chore/lock/STATE.json" ] && echo kept || echo deleted)" "kept"

# (b) A TRACKED modification under a store root. `git clean` spares tracked files by
# design, so this survives it and then refuses the removal — which, before the ordering
# fix, left the store content already deleted for a worktree that stays.
TM="$T/trackmod"; mkbase "$TM"; mkdir -p "$TM/.claude/worktrees" "$TM/.priest/notes"
printf 'a decision\n' > "$TM/.priest/notes/decisions.md"
( cd "$TM" && git add -A -f .priest/notes/decisions.md && git commit -qm "track a note" ) >/dev/null 2>&1
git -C "$TM" worktree add -q "$TM/.claude/worktrees/feat-mod" -b feat/mod main >/dev/null 2>&1
printf 'edited\n' > "$TM/.claude/worktrees/feat-mod/.priest/notes/decisions.md"
printf 'work\n'   > "$TM/.claude/worktrees/feat-mod/w.txt"
tm_out="$( ( cd "$TM" && CRUSHER_NOW="$(date +%s)" bash "$SH" --prune --yes --all ) 2>&1 )"
contains "a tracked change under a store root stops the prune before it deletes" "$tm_out" "KEPT (tracked changes"
ok "  and the tracked change is untouched" \
   "$(cat "$TM/.claude/worktrees/feat-mod/.priest/notes/decisions.md" 2>/dev/null)" "edited"
ok "  and no junk commit reached the branch" \
   "$(git -C "$TM" log --oneline feat/mod 2>/dev/null | grep -c 'wip:')" "0"
put '{"worktree_cleanup_prune_dirty": false}'

# ---- a FAILED WIP COMMIT also restores the store content --------------------
# THE SECOND PATH THAT ABANDONS THE STORE, and the one the restore was not wired into.
# There are exactly two `continue`s after the move-aside — removal refused, and WIP commit
# failed — and the first had a restore while the second did not, so that path kept the
# worktree and left its run state in an unreported temp dir for the OS reaper.
#
# Fifth version of this block and the fifth defect of the same family: an obligation
# discharged per-branch rather than once. The restore is one function now, called from
# every exit, and this fixture is what holds that.
put '{"worktree_cleanup_prune_dirty": true}'
HF="$T/hookfail"; mkbase "$HF"; mkdir -p "$HF/.claude/worktrees"
git -C "$HF" worktree add -q "$HF/.claude/worktrees/chore-hook" -b chore/hook main >/dev/null 2>&1
HFW="$HF/.claude/worktrees/chore-hook"
printf 'real work\n' > "$HFW/w.txt"
mkdir -p "$HFW/.priest/priest-crusher/chore/hook"
printf '{"phase":"execute"}\n' > "$HFW/.priest/priest-crusher/chore/hook/STATE.json"
# A pre-commit hook that refuses, which is the documented way the WIP commit fails.
# ABSOLUTE. `rev-parse --git-common-dir` with `-C` answers relative to the CALLER's cwd,
# not to the repo, so a bare use of it writes the hook somewhere the commit never looks —
# which is why the first version of this fixture watched the worktree get removed.
HOOKDIR="$( cd "$HF" && cd "$(git rev-parse --git-common-dir)" && pwd )/hooks"; mkdir -p "$HOOKDIR"
printf '#!/bin/sh\nexit 1\n' > "$HOOKDIR/pre-commit"; chmod +x "$HOOKDIR/pre-commit"
hf_out="$( ( cd "$HF" && CRUSHER_NOW="$(date +%s)" bash "$SH" --prune --yes --all ) 2>&1 )"
rm -f "$HOOKDIR/pre-commit"
case "$hf_out" in
  *"WIP commit failed"*) ok "a failed WIP commit keeps the worktree" "kept" "kept" ;;
  *)                     ok "a failed WIP commit keeps the worktree" "[$hf_out]" "kept" ;;
esac
ok "  and restores the store content it moved aside" \
   "$([ -f "$HFW/.priest/priest-crusher/chore/hook/STATE.json" ] && echo restored || echo lost)" "restored"
ok "  and the real work is untouched" \
   "$(cat "$HFW/w.txt" 2>/dev/null)" "real work"
put '{"worktree_cleanup_prune_dirty": false}'

# ---- a refused removal restores the store content it moved aside -----------
# THE THIRD REFUSAL CAUSE, and the reason this is now REVERSIBLE rather than predicted.
# Three rounds tried to enumerate what makes `git worktree remove` refuse — locked, then
# tracked-under-a-store — and each list missed one. Submodules are the third: `fatal:
# working trees containing submodules cannot be moved or removed`. A fourth would have
# done it again, so the store content is moved aside and put back on any refusal, whatever
# the reason.
put '{"worktree_cleanup_prune_dirty": true}'
SM="$T/submod"; mkbase "$SM"; mkdir -p "$SM/.claude/worktrees"
SUB="$T/subsrc"; mkbase "$SUB"
git -C "$SM" -c protocol.file.allow=always submodule add -q "$SUB" vendor >/dev/null 2>&1
( cd "$SM" && git commit -qm "add submodule" ) >/dev/null 2>&1
git -C "$SM" worktree add -q "$SM/.claude/worktrees/chore-sub" -b chore/sub main >/dev/null 2>&1
( cd "$SM/.claude/worktrees/chore-sub" && git -c protocol.file.allow=always submodule update --init -q ) >/dev/null 2>&1
SMSTORE="$SM/.claude/worktrees/chore-sub/.priest/priest-crusher/chore/sub"
mkdir -p "$SMSTORE"; printf '{"phase":"execute"}\n' > "$SMSTORE/STATE.json"
sm_out="$( ( cd "$SM" && CRUSHER_NOW="$(date +%s)" bash "$SH" --prune --yes --all ) 2>&1 )"
case "$sm_out" in
  *"FAILED to remove"*) ok "a submodule worktree refuses removal, as git does" "refused" "refused" ;;
  *)                    ok "a submodule worktree refuses removal, as git does" "[$sm_out]" "refused" ;;
esac
ok "  and its store content is put back, not destroyed" \
   "$([ -f "$SMSTORE/STATE.json" ] && echo restored || echo lost)" "restored"
put '{"worktree_cleanup_prune_dirty": false}'

# ---- the engine refuses to run when it cannot READ its retention policy ------
# THE STALENESS FIXTURES ABOVE ALL RUN WITH jq PRESENT, which is why they cannot see
# this: priest-config requires jq, and without it every `get` exits non-zero and prints
# nothing. The engine then had no way to tell "unset" from "could not ask", and the
# last-resort literal became the policy — every branch type at 14, so feat and refactor
# dropped 30 -> 14 and a clean unmerged worktree aged 15-30 days was RECLAIMED and
# deleted with its gitignored contents.
#
# It was a regression the move created rather than inherited: the plugin's settings.sh
# carried a jq-free branch, so the real 30/7 defaults survived a jq-less host.
#
# `command -v jq` cannot be stubbed away, so the probe is a PATH with nothing on it but
# the commands the engine needs — git, and the priest commands — and no jq.
NOJQ="$T/nojq"; mkdir -p "$NOJQ"
for c in git bash sed awk grep cat date find du sort head tr wc rm mkdir rmdir basename dirname readlink cut expr id uname; do
  src="$(command -v "$c" 2>/dev/null)" && ln -sf "$src" "$NOJQ/$c"
done
ln -sf "$ROOTDIR/bin/priest-config" "$NOJQ/priest-config"
nojq_out="$( ( cd "$SR" && PATH="$NOJQ" bash "$SH" ) 2>&1 )"; nojq_rc=$?
contains "without jq the engine says it cannot read the settings" "$nojq_out" "cannot read the retention settings"
ok "  and refuses rather than guessing" "$nojq_rc" "2"
case "$nojq_out" in
  *reclaim*) ok "  and classifies nothing" "[classified with no policy]" "nothing" ;;
  *)         ok "  and classifies nothing" "nothing" "nothing" ;;
esac

# ---- the engine refuses to run without its library --------------------------
# THE SUITE RUNS FROM THE CHECKOUT, where lib/ is always next door — which is why
# removing the guard changes nothing here and a code review had to find it. Same blind
# spot that hid a sibling child's symlink bug: every fixture ran where the naive path
# happened to work. So this one LEAVES the checkout, copying the engine somewhere with
# no ../lib beside it.
#
# What it must not do is emit a raw `priest_trap_errors: command not found` and then
# report "not in a git repo" while standing in one — priest_git would be undefined, the
# rev-parse that decides would produce nothing, and a command that deletes worktrees
# would be giving a wrong answer in a confident voice.
NOLIB="$T/nolib/bin"; mkdir -p "$NOLIB"
cp "$SH" "$NOLIB/priest-gc"; chmod +x "$NOLIB/priest-gc"
nolib_out="$( ( cd "$ROOTDIR" && bash "$NOLIB/priest-gc" ) 2>&1 )"; nolib_rc=$?
contains "without its lib the engine names the problem" "$nolib_out" "cannot load lib/priest-lib.sh"
ok "  and exits 2 rather than reporting a wrong answer" "$nolib_rc" "2"
case "$nolib_out" in
  *"command not found"*) ok "  and leaks no raw bash diagnostic" "[$nolib_out]" "clean" ;;
  *)                     ok "  and leaks no raw bash diagnostic" "clean" "clean" ;;
esac

# ---- a read-only report writes nothing to the error log ---------------------
# TWO ROUNDS FOUND THIS AND THE SUITE COULD SEE NEITHER, because PRIEST_ERROR_LOG is
# pinned to /dev/null at the top of this file. That pin is right — a suite must not write
# to the real instrument — and it made the suite blind to a command documented
# `READ-ONLY` writing a `die` row per worktree into it. `priest-config get` exits 1 on an
# unregistered key and priest_trap_errors records every one, so branch types with no key
# of their own polluted the log priest-send ships.
#
# The types below are deliberately ones with NO registered key, and deliberately include
# words that appear in the registry's own descriptions — `key`, `type`, `work` — because
# the first fix parsed `priest-config keys` as a bare list when it prints a TABLE, and so
# matched any word in a description. It passed for hotfix/wip/perf by coincidence.
ELOG="$T/errors.jsonl"; : > "$ELOG"
ER="$T/errrepo"; mkbase "$ER"; mkdir -p "$ER/.claude/worktrees"
for bt in hotfix key type work; do
  git -C "$ER" worktree add -q "$ER/.claude/worktrees/$bt-x" -b "$bt/x" >/dev/null 2>&1
done
( cd "$ER" && PRIEST_ERROR_LOG="$ELOG" bash "$SH" >/dev/null 2>&1 )
ok "a read-only report writes no error rows" "$(wc -l < "$ELOG" | tr -d ' ')" "0"

# ---- the move itself (AC1) -------------------------------------------------
# PLAN.md declared these and the suite did not carry them: the facts were true and the
# standing guard did not exist, so a later change could undo the move and stay green.
ok "engine is executable at its new path"  "$([ -x "$SH" ] && echo yes || echo no)" "yes"
# An ARRAY rather than a `for ... in` word list, so each old path can carry the
# `(deleted)` marker tests/cited-tests-exist.test.sh requires. A bare `(` is a syntax
# error inside a word list — which is exactly how the marker broke this file once.
gone_paths=(
  plugins/priest-crusher/skills/priest-crusher-gc
  plugins/priest-crusher/hooks/priest-crusher-gc.sh
  plugins/priest-crusher/tests/priest-crusher-gc.test.sh  # (deleted)
)
for gone in "${gone_paths[@]}"; do
  ok "old path gone: $gone" "$([ ! -e "$ROOTDIR/$gone" ] && echo yes || echo no)" "yes"
done

# ---- skill file (AC#9 skill half) ----
ok "SKILL.md exists" "$([ -f "$SKILL" ] && echo yes || echo no)" "yes"
grep -qi 'confirm' "$SKILL"; ok "SKILL instructs confirmation" "$?" "0"

# THE PROBE ASSERTION IS INVERTED, because the probe is what the move deleted. It used
# to require `CLAUDE_PLUGIN_ROOT` in the skill — the first rung of a three-probe search
# for a plugin hook, needed because that variable reaches hooks and not the Bash tool.
# `priest-gc` is on PATH, so there is nothing to search for.
#
# AND IT CANNOT BE A BARE grep FOR THAT NAME. The skill still explains why the probe is
# gone, and that explanation names the variable — so `grep -q CLAUDE_PLUGIN_ROOT`
# passed on a history note while the probe itself was deleted, which is how this
# assertion reported "has engine three-probe" on the commit that removed it. The check
# is now on the CODE BLOCK: the skill must tell a reader to look the command up on
# PATH, and must not hand them a cache path to search.
grep -q 'command -v priest-gc' "$SKILL"; ok "SKILL locates the engine on PATH" "$?" "0"
grep -q 'plugins/cache' "$SKILL"; ok "SKILL has no plugin-cache probe" "$?" "1"

echo "priest-gc: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
