#!/usr/bin/env bash
# migrate-stores.test.sh — bin/priest-migrate-stores gathers ledgers left behind
# in old per-checkout stores WITHOUT losing a row.
#
# The thing under test is not really "does it concatenate". It is the four ways a
# merge of somebody's calibration corpus can quietly destroy it:
#
#   1. by reordering. These ledgers are append-only and their readers resolve a
#      run's newest row with `| last`, so a dedupe that sorts redefines which row
#      is newest. `unique_by(tojson)` does exactly that and was the first thing
#      written here.
#   2. by choosing. Two rows sharing an identity key but differing are two
#      DIFFERENT observations, one of which may carry a human's label. Collapsing
#      them silently is how the corpus loses the row somebody answered.
#   3. by half-finishing. An interruption must never leave a truncated
#      destination — the file every published rate is computed over.
#   4. by racing a live run. Another /priest session may be appending while this
#      runs; a source that grew must be left alone, not renamed away.
#
# Usage: bash tests/migrate-stores.test.sh

set -uo pipefail

# This file uses jq five times and had NO guard, which was not merely inconsistent: it
# HANGS without jq. Measured on the machine this was written on — with jq it finishes in
# 2s; with jq hidden and everything else on PATH it was still running at 90s. Since the
# suite's own criterion is "run with jq absent and see what is reported", one file that
# never terminates makes that run impossible to complete, so this guard is what lets the
# rest of the suite be measured at all.
#
# The hang itself is in `bin/priest-migrate-stores`, not here, and is recorded as a
# follow-up — skipping is the right behaviour for a missing tool either way, and fixing
# the command is a different change to a file this one does not own.
command -v jq >/dev/null 2>&1 || { echo "SKIP: jq not installed"; exit 77; }

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
BIN="$REPO/bin/priest-migrate-stores"

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
# Never touch the developer's real error log or config while testing.
export PRIEST_ERROR_LOG="$TMP/errors.jsonl"
export PRIEST_CONFIG="$TMP/config.json"; printf '{}\n' > "$PRIEST_CONFIG"

pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

# A fake priest checkout: the discovery rule is "has lib/priest-lib.sh".
mk_checkout() {
  local d="$1"
  mkdir -p "$d/lib" "$d/bin"
  cp "$REPO/lib/priest-lib.sh" "$d/lib/"
  cp "$BIN" "$d/bin/"
  printf '0.0.0\n' > "$d/VERSION"
}

row() { printf '{"schema":1,"at":"%s","repo":"%s","run":"%s","state_sig":"%s","surface":"%s","outcome":"escalate","human":null}\n' "$1" "$2" "$3" "$4" "$5"; }

# ---------------------------------------------------------------- 1. dry run
D="$TMP/case1"; mkdir -p "$D/home"
mk_checkout "$D/src"
row 2026-01-01T00:00:00Z /r a s1 crash > "$D/src/decisions.jsonl"
BEFORE="$(shasum -a 256 < "$D/src/decisions.jsonl")"
CLAUDE_CONFIG_DIR="$D/home" bash "$D/src/bin/priest-migrate-stores" >/dev/null 2>&1
AFTER="$(shasum -a 256 < "$D/src/decisions.jsonl")"
[ "$BEFORE" = "$AFTER" ] && [ ! -f "$D/home/priest/decisions.jsonl" ] \
  && ok "a dry run writes nothing at all" \
  || bad "the dry run modified something"

# ------------------------------------------------- 2. exact merge, disjoint
D="$TMP/case2"; mkdir -p "$D/home"
mk_checkout "$D/src"; mk_checkout "$D/other"
{ row 2026-01-01T00:00:00Z /r a s1 crash; row 2026-01-02T00:00:00Z /r a s2 convergence; } > "$D/src/decisions.jsonl"
row 2026-01-03T00:00:00Z /q b s3 push-prompt > "$D/other/decisions.jsonl"
CLAUDE_CONFIG_DIR="$D/home" bash "$D/src/bin/priest-migrate-stores" --apply --from "$D/other" >/dev/null 2>&1
N="$(grep -c . "$D/home/priest/decisions.jsonl" 2>/dev/null || echo 0)"
[ "$N" = "3" ] && ok "disjoint sources merge exactly (3 rows in, 3 out)" \
               || bad "expected 3 merged rows, got $N"
[ -f "$D/src/decisions.jsonl.bak" ] && [ -f "$D/other/decisions.jsonl.bak" ] \
  && ok "every source is retired to .bak, none deleted" \
  || bad "a source was not renamed to .bak"
[ ! -f "$D/src/decisions.jsonl" ] && ok "the source path itself is cleared, so a stale ledger cannot be read again" \
  || bad "the source ledger is still in place under its original name"

# ------------------------------------------------------ 3. ORDER is preserved
# The regression that motivated the test: sorting redefines `| last`.
FIRST="$(head -1 "$D/home/priest/decisions.jsonl" | jq -r .state_sig)"
LAST="$(tail -1 "$D/home/priest/decisions.jsonl" | jq -r .state_sig)"
[ "$FIRST" = "s1" ] && [ "$LAST" = "s3" ] \
  && ok "append order survives the merge (first=s1, last=s3)" \
  || bad "the merge reordered rows: first=$FIRST last=$LAST — '| last' now means something else"

# --------------------------------------------- 4. exact duplicates collapse
D="$TMP/case4"; mkdir -p "$D/home"
mk_checkout "$D/src"; mk_checkout "$D/other"
row 2026-01-01T00:00:00Z /r a s1 crash > "$D/src/decisions.jsonl"
row 2026-01-01T00:00:00Z /r a s1 crash > "$D/other/decisions.jsonl"
CLAUDE_CONFIG_DIR="$D/home" bash "$D/src/bin/priest-migrate-stores" --apply --from "$D/other" >/dev/null 2>&1
N="$(grep -c . "$D/home/priest/decisions.jsonl")"
[ "$N" = "1" ] && ok "a byte-identical row appearing twice collapses to one" \
               || bad "expected 1 row after collapsing an exact duplicate, got $N"

# ------------------------------- 5. same key, DIFFERENT row: both kept + told
D="$TMP/case5"; mkdir -p "$D/home"
mk_checkout "$D/src"; mk_checkout "$D/other"
row 2026-01-01T00:00:00Z /r a s1 crash > "$D/src/decisions.jsonl"
# Same (repo, run, state_sig, surface) — but this one carries a human's label.
printf '{"schema":1,"at":"2026-01-01T00:00:00Z","repo":"/r","run":"a","state_sig":"s1","surface":"crash","outcome":"escalate","human":"approve"}\n' > "$D/other/decisions.jsonl"
OUT="$(CLAUDE_CONFIG_DIR="$D/home" bash "$D/src/bin/priest-migrate-stores" --apply --from "$D/other" 2>&1)"
N="$(grep -c . "$D/home/priest/decisions.jsonl")"
[ "$N" = "2" ] && ok "two rows sharing an identity key are BOTH kept — the labelled one is not silently dropped" \
               || bad "expected both rows kept, got $N — a human's label may have been discarded"
printf '%s' "$OUT" | grep -q 'identity key' \
  && ok "the key collision is reported rather than resolved for you" \
  || bad "the collision was not reported"
printf '%s' "$OUT" | grep -qE '^ +/r +a +— 2 rows' \
  && ok "and the colliding (repo, run) is NAMED, not just counted" \
  || bad "the collision count printed but the detail listing did not"

# ----------- 5b. the collision report covers EVERY ledger, not just decisions
#
# The check was gated on `decisions` while the header claimed the behaviour
# generally. It matters most for the two it skipped: retro and final-review key
# identity on (repo, run), and every reader resolves a run's newest row with
# `| last`. Sources merge in DISCOVERY order, not timestamp order, so two
# checkouts each holding a row for one run can land in an order that makes
# `| last` read the stale one — with nothing printed to say so. Found by the
# Phase-4 review.
# NOTE the variable name: `DB`, not `D`. Case 6 below reuses case 5's `$D`, so
# a loop here that reassigned `D` would leave case 6 checksumming a file that
# does not exist — which compares empty against empty and PASSES. Caught on the
# first run of this block, and it is the same vacuous-assertion failure this
# suite's own header warns about.
for led in retro final-review; do
  DB="$TMP/case5b-$led"; mkdir -p "$DB/home"
  mk_checkout "$DB/src"; mk_checkout "$DB/other"
  printf '{"schema":1,"at":"2026-01-01T00:00:00Z","repo":"/r","run":"a","loop_cause":"original-defect"}\n' > "$DB/src/$led.jsonl"
  # Same (repo, run) — a genuinely DIFFERENT observation, not a duplicate.
  printf '{"schema":1,"at":"2026-02-02T00:00:00Z","repo":"/r","run":"a","loop_cause":"fix-induced"}\n' > "$DB/other/$led.jsonl"
  OUT="$(CLAUDE_CONFIG_DIR="$DB/home" bash "$DB/src/bin/priest-migrate-stores" --apply --from "$DB/other" 2>&1)"
  N="$(grep -c . "$DB/home/priest/$led.jsonl" 2>/dev/null || echo 0)"
  [ "$N" = "2" ] && ok "$led: two rows sharing (repo, run) are both kept" \
                 || bad "$led: expected 2 rows, got $N"
  printf '%s' "$OUT" | grep -q "identity key" \
    && ok "$led: the collision is REPORTED — it was silent before, and \`| last\` decides which one readers see" \
    || bad "$led: a (repo, run) collision was merged silently"
  # THE DETAIL LINE, not just the NOTE. The first version of this listing was a
  # jq program assembled inside a bash double-quoted string; it exited 3 on every
  # collision with its stderr discarded, so the count printed and the listing —
  # the actionable half — never did. Asserting only the NOTE is what let that
  # look green.
  printf '%s' "$OUT" | grep -qE '^ +/r +a +— 2 rows' \
    && ok "$led: and it NAMES the colliding (repo, run), so the operator can go look" \
    || bad "$led: the NOTE printed but the detail listing did not — the diagnostic is inert"
done

# ------------- 5c. a source with NO TRAILING NEWLINE still counts correctly
#
# `cat a >> p; cat b >> p` glues an un-terminated last line of `a` onto `b`'s
# first line. jq -s recovers every row regardless, so nothing is lost — but the
# raw line counts go wrong, and AC 5's conservation check is stated in terms of
# exactly those counts. A tool whose job is to prove nothing was lost must not
# have a counting mode that lies. Found by Gate B.
DN="$TMP/case5c"; mkdir -p "$DN/home"
mk_checkout "$DN/src"; mk_checkout "$DN/other"
{ row 2026-01-01T00:00:00Z /r a s1 crash; printf '{"schema":1,"at":"2026-01-02T00:00:00Z","repo":"/r","run":"a","state_sig":"s2","surface":"convergence","outcome":"escalate","human":null}'; } > "$DN/src/decisions.jsonl"
row 2026-01-03T00:00:00Z /q b s3 push-prompt > "$DN/other/decisions.jsonl"
# Confirm the fixture really is un-terminated, or this case proves nothing.
if [ "$(tail -c 1 "$DN/src/decisions.jsonl" | wc -l | tr -d ' ')" = "0" ]; then
  ok "fixture self-check: the source genuinely lacks a trailing newline"
else
  bad "fixture self-check: the source IS newline-terminated — this case would be vacuous"
fi
OUT="$(CLAUDE_CONFIG_DIR="$DN/home" bash "$DN/src/bin/priest-migrate-stores" --apply --from "$DN/other" 2>&1)"
N="$(grep -c . "$DN/home/priest/decisions.jsonl" 2>/dev/null || echo 0)"
[ "$N" = "3" ] && ok "an un-terminated source still yields 3 separate rows, not 2 glued ones" \
               || bad "expected 3 rows from an un-terminated source, got $N"
# The rows must be individually valid, i.e. no two were fused into one line.
V="$(jq -s 'length' "$DN/home/priest/decisions.jsonl" 2>/dev/null || echo 0)"
[ "$V" = "3" ] && ok "and all three parse as separate JSON values" \
               || bad "the merged file does not parse as 3 values (got $V) — two rows were glued"

# ------- 5d. one checkout reached by two spellings is ONE source, not two
#
# priest_self() resolves physically (`cd -P`); add_candidate() did not, so the
# same directory arriving as `/var/…` and `/private/var/…` was accepted twice.
# The ledger then entered the merge as two sources, the first mv renamed it
# away, and the second pass stat'd a vanished path and reported a false
# "it grew while we were merging" with exit 2. Found by Gate B.
DS="$TMP/case5d"; mkdir -p "$DS/home" "$DS/real"
mk_checkout "$DS/real/co"
row 2026-01-01T00:00:00Z /r a s1 crash > "$DS/real/co/decisions.jsonl"
ln -s "$DS/real" "$DS/link"
OUT="$(CLAUDE_CONFIG_DIR="$DS/home" bash "$DS/real/co/bin/priest-migrate-stores" --apply --from "$DS/link/co" 2>&1)"
RC=$?
printf '%s' "$OUT" | grep -q 'SKIP' \
  && bad "the same checkout was counted twice and reported a false concurrent-writer skip" \
  || ok "a checkout reached by two spellings is deduplicated to one source"
[ "$RC" = "0" ] && ok "and the run exits 0 rather than the false-race exit 2" \
                || bad "exit was $RC — a false race was reported"
N="$(grep -c . "$DS/home/priest/decisions.jsonl" 2>/dev/null || echo 0)"
[ "$N" = "1" ] && ok "and the single row is merged exactly once" \
               || bad "expected 1 row, got $N"

# ------- 5e. a source that COMES BACK after a migration is merged, not hidden
#
# A completed migration renames the source away, so `[ -f "$src" ]` alone makes a
# re-run a no-op. An extra `[ ! -f "$src.bak" ]` guard used to sit beside it, and
# it could only ever fire in the one case that matters: the file present AGAIN
# beside its .bak, i.e. rows written to the old location after the migration —
# reachable through a persisted PRIEST_LOG, which AC 18 contracts to keep
# honouring. Those rows were reported "already migrated" and never merged, on
# every future run, forever. Found by Gate B, parked, then un-parked when the
# reviewer reproduced it.
DR="$TMP/case5e"; mkdir -p "$DR/home"
mk_checkout "$DR/src"
row 2026-01-01T00:00:00Z /r a s1 crash > "$DR/src/decisions.jsonl"
CLAUDE_CONFIG_DIR="$DR/home" bash "$DR/src/bin/priest-migrate-stores" --apply >/dev/null 2>&1
[ -f "$DR/src/decisions.jsonl.bak" ] && [ ! -f "$DR/src/decisions.jsonl" ] \
  && ok "precondition: the first migration renamed the source away" \
  || bad "precondition failed — case 5e proves nothing"
# Now a row appears at the old path again, as a stale PRIEST_LOG would produce.
row 2026-06-06T00:00:00Z /r a s2 convergence > "$DR/src/decisions.jsonl"
OUT="$(CLAUDE_CONFIG_DIR="$DR/home" bash "$DR/src/bin/priest-migrate-stores" --apply 2>&1)"
printf '%s' "$OUT" | grep -q 'NEW since a previous migration' \
  && ok "a returned source is reported as NEW, not as 'already migrated'" \
  || bad "the returned source was reported as already migrated and skipped"
grep -q 's2' "$DR/home/priest/decisions.jsonl" 2>/dev/null \
  && ok "and its rows actually reach the destination" \
  || bad "the returned rows are stranded — invisible to every future migration"
# The first backup must survive: this fix must not become a data-loss bug.
[ -f "$DR/src/decisions.jsonl.bak" ] && grep -q 's1' "$DR/src/decisions.jsonl.bak" \
  && ok "the ORIGINAL backup is intact — the second rename did not overwrite it" \
  || bad "the second migration clobbered the first backup"
[ -f "$DR/src/decisions.jsonl.bak.2" ] \
  && ok "and the second backup took a fresh name (.bak.2)" \
  || bad "no .bak.2 — the returned source was not backed up separately"

# ------------------------------------------------------- 6. idempotent re-run
# Guarded: without this the assertion below compares two empty strings and passes
# when the file is absent, which is how a shadowed $D made it green for the wrong
# reason once already.
if [ ! -f "$D/home/priest/decisions.jsonl" ]; then
  bad "case 6 precondition: case 5's destination is missing — the comparison below would be vacuous"
else
  BEFORE="$(shasum -a 256 < "$D/home/priest/decisions.jsonl")"
  CLAUDE_CONFIG_DIR="$D/home" bash "$D/src/bin/priest-migrate-stores" --apply --from "$D/other" >/dev/null 2>&1
  AFTER="$(shasum -a 256 < "$D/home/priest/decisions.jsonl")"
  [ -n "$BEFORE" ] && [ "$BEFORE" = "$AFTER" ] \
    && ok "re-running --apply is a no-op (sources already have .bak siblings)" \
    || bad "a second --apply changed the destination"
fi

# --------------------------------------- 7. a source that grew is left alone
# Stand in for a concurrent /priest session appending mid-merge by making the
# source grow between the pre-read stat and the rename. The command re-stats
# immediately before renaming, so it must skip that source.
D="$TMP/case7"; mkdir -p "$D/home"
mk_checkout "$D/src"
row 2026-01-01T00:00:00Z /r a s1 crash > "$D/src/decisions.jsonl"
# A wrapper that appends a row the moment the merge has read the file: hook the
# rename by making the file grow via a background writer that fires on the
# .partial appearing.
( while [ ! -f "$D/home/priest/decisions.jsonl.partial" ] && [ ! -f "$D/home/priest/decisions.jsonl" ]; do :; done
  row 2026-06-06T00:00:00Z /r a s9 convergence >> "$D/src/decisions.jsonl" ) &
WATCHER=$!
OUT="$(CLAUDE_CONFIG_DIR="$D/home" bash "$D/src/bin/priest-migrate-stores" --apply 2>&1)"; RC=$?
wait "$WATCHER" 2>/dev/null
if printf '%s' "$OUT" | grep -q 'SKIP'; then
  [ -f "$D/src/decisions.jsonl" ] && [ ! -f "$D/src/decisions.jsonl.bak" ] \
    && ok "a source that grew mid-merge is left in place, not renamed away (exit $RC)" \
    || bad "the racing source was renamed anyway — the appended row is now orphaned"
  [ "$RC" = "2" ] && ok "a skipped-because-busy source exits 2, so a caller can tell" \
                  || bad "expected exit 2 for a busy source, got $RC"
else
  # The race did not land this time. Assert the invariant that must hold either
  # way rather than reporting a pass we did not observe.
  grep -q 's9' "$D/src/decisions.jsonl" "$D/src/decisions.jsonl.bak" 2>/dev/null \
    && ok "race did not trigger; the appended row still exists somewhere (no loss)" \
    || bad "the appended row vanished — that is the data loss this guards"
fi

# ------------------------------------- 8. destination is never left truncated
# Whatever else happened above, no .partial may survive a completed run.
if find "$TMP" -name '*.partial' | grep -q .; then
  bad "a .partial file survived a completed run — the destination can be read half-written"
else
  ok "no .partial survives a completed run"
fi

# ------------------------------------------------- 9. snapshots travel along
D="$TMP/case9"; mkdir -p "$D/home"
mk_checkout "$D/src"
row 2026-01-01T00:00:00Z /r a s1 crash > "$D/src/decisions.jsonl"
mkdir -p "$D/src/snapshots"; printf 'the plan\n' > "$D/src/snapshots/s1.md"
CLAUDE_CONFIG_DIR="$D/home" bash "$D/src/bin/priest-migrate-stores" --apply >/dev/null 2>&1
[ -f "$D/home/priest/snapshots/s1.md" ] \
  && ok "snapshots move with the ledger, so rows stay labelable blind (R28)" \
  || bad "the ledger moved without its snapshots — every row it carries is now unlabelable"

# --- 9b. a ledger in a LINKED WORKTREE is found, and both commands agree ------
#
# The tool enumerated four candidate locations while `priest-config show`'s
# advisory enumerated two, so a legacy ledger in a linked worktree was invisible
# to the notice and visible to the tool — silence exactly where the tool would
# act. Both now share `priest_checkout_candidates`.
#
# This case exists because the fix shipped without one: the mechanism was checked
# by hand and nothing in the suite would have caught a regression — the same
# "a self-check must exercise what it claims" standard applied everywhere else
# in this file.
DW="$TMP/case9b"; mkdir -p "$DW/home"
mk_checkout "$DW/src"
git -C "$DW/src" init -q 2>/dev/null
git -C "$DW/src" -c user.email=t@t.t -c user.name=t commit -q --allow-empty -m init 2>/dev/null
if git -C "$DW/src" worktree add -q "$DW/wt" -b wt-fixture 2>/dev/null; then
  mkdir -p "$DW/wt/lib"; cp "$DW/src/lib/priest-lib.sh" "$DW/wt/lib/"
  row 2026-01-01T00:00:00Z /r a s1 crash > "$DW/wt/decisions.jsonl"
  # mk_checkout copies only the command under test, so priest-config has to be
  # added here. It must be the FIXTURE's copy: priest-config resolves its
  # candidate list from its own library's path, so invoking the real repo's
  # binary would enumerate the real repo's worktrees and prove nothing.
  cp "$REPO/bin/priest-config" "$DW/src/bin/"
  cp "$REPO/bin/priest-policy" "$DW/src/bin/" 2>/dev/null || true

  OUT="$(CLAUDE_CONFIG_DIR="$DW/home" bash "$DW/src/bin/priest-migrate-stores" 2>&1)"
  printf '%s' "$OUT" | grep -q 'wt/decisions.jsonl' \
    && ok "the tool finds a ledger in a linked worktree" \
    || bad "the tool did not enumerate the linked worktree"

  CFG="$(cd "$DW/src" && CLAUDE_CONFIG_DIR="$DW/home" PRIEST_CONFIG=/dev/null \
         bash "$DW/src/bin/priest-config" show 2>&1)"
  printf '%s' "$CFG" | grep -q 'wt/decisions.jsonl' \
    && ok "and priest-config's advisory names it too — the tool and the advisory agree" \
    || bad "the advisory is silent about a ledger the tool would merge"
  # --- and the same, with a SPACE in the worktree path --------------------
  #
  # `git worktree list --porcelain` prints the path raw and unescaped, so an
  # `awk '{print $2}'` extraction truncated it at the first space; the fragment
  # then failed the `[ -d ]` filter and vanished without an error. A worktree
  # under `~/My Projects/` — an ordinary name — was therefore invisible to BOTH
  # consumers at once: exactly the failure the shared list exists to prevent,
  # reintroduced by the extraction inside it. A second, independent bug sat one
  # layer up: priest-config accumulated matches into a space-delimited string
  # and iterated with `for f in $LEGACY`, printing a spaced path as two broken
  # halves. Both found by Gate B's final pass.
  if git -C "$DW/src" worktree add -q "$DW/spaced dir" -b wt-spaced 2>/dev/null; then
    mkdir -p "$DW/spaced dir/lib"; cp "$DW/src/lib/priest-lib.sh" "$DW/spaced dir/lib/"
    row 2026-01-02T00:00:00Z /r b s2 convergence > "$DW/spaced dir/decisions.jsonl"

    OUT="$(CLAUDE_CONFIG_DIR="$DW/home" bash "$DW/src/bin/priest-migrate-stores" 2>&1)"
    printf '%s' "$OUT" | grep -qF 'spaced dir/decisions.jsonl' \
      && ok "a worktree path containing a SPACE is still found by the tool" \
      || bad "a spaced worktree path was truncated away — silently invisible"

    CFG="$(cd "$DW/src" && CLAUDE_CONFIG_DIR="$DW/home" PRIEST_CONFIG=/dev/null \
           bash "$DW/src/bin/priest-config" show 2>&1)"
    printf '%s' "$CFG" | grep -qF 'spaced dir/decisions.jsonl' \
      && ok "and the advisory prints it as ONE intact path, not word-split halves" \
      || bad "the advisory word-split the spaced path"
  else
    bad "fixture self-check: no spaced worktree could be created, so that case exercised nothing"
  fi
else
  bad "fixture self-check: no linked worktree could be created, so this case exercised nothing"
fi

# ------------------------------------------ 10. nothing to do says nothing to do
D="$TMP/case10"; mkdir -p "$D/home"; mk_checkout "$D/src"
OUT="$(CLAUDE_CONFIG_DIR="$D/home" bash "$D/src/bin/priest-migrate-stores" 2>&1)"
printf '%s' "$OUT" | grep -q 'Nothing to migrate' \
  && ok "a machine with no legacy store is told so, not walked through a no-op merge" \
  || bad "expected a 'Nothing to migrate' report"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
