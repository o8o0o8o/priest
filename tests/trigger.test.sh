#!/usr/bin/env bash
# trigger.test.sh — what priest runs without being typed.
#
# `tests/no-silent-invocation.test.sh` holds the BOUND — exactly this set of
# triggers, and none of them may decide, transmit, or write a run's state. That is a
# static sweep over the source. This file holds the BEHAVIOUR, which a sweep cannot
# reach, for two of the three: the SessionStart notice and the worktree-cleanup
# nudge. (The banner has `tests/skill-banner.test.sh` to itself.) For each:
#
#   - it is silent when there is nothing to say, and when it is turned off
#   - it PASSES THROUGH what priest-pending prints when there IS something
#   - it exits 0 on every path, including the ones where its dependencies break
#
# WHY THE SECOND ONE NEEDED A TEST OF ITS OWN. It is the only reason the hook
# exists, and it is the one path that cannot be exercised by hand on a machine
# where nothing happens to be blocked — which is most machines, most of the time.
# Verifying the silent paths and calling the notifier done would have shipped a
# notifier nobody had ever seen notify.
#
# WHY STUBS RATHER THAN A FIXTURE CLONE. `priest-pending` resolves runs through
# the plugin enumerator, so a synthetic clone reports "nothing is blocked" no
# matter what state files it holds — the fixture would have tested the enumerator
# and reported a pass for this file. Stubbing the two commands the hook calls
# tests exactly the hook: its gate, its pass-through, and its failure behaviour.
#
# Usage: bash tests/trigger.test.sh

set -uo pipefail

export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
HOOK="$REPO/hooks/priest-notify.sh"
pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

[ -f "$HOOK" ] || { bad "no trigger at $HOOK"; printf '\n%d passed, %d failed\n' "$pass" "$fail"; exit 1; }
[ -x "$HOOK" ] || bad "the trigger is not executable — it would be registered and never run"

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
STUB="$TMP/stub"; mkdir -p "$STUB"

# stub_config <value>   — what `priest-config get trigger` answers
# stub_pending <body>   — what `priest-pending` prints; empty body prints nothing
stub_config() {
  printf '#!/usr/bin/env bash\n[ "$1" = get ] && [ "$2" = trigger ] && printf %%s "%s"\nexit 0\n' "$1" \
    > "$STUB/priest-config"; chmod +x "$STUB/priest-config"
}
stub_pending() {
  { printf '#!/usr/bin/env bash\n'
    printf 'printf %%s "$PENDING_BODY"\n'
    printf 'exit ${PENDING_RC:-0}\n'; } > "$STUB/priest-pending"
  chmod +x "$STUB/priest-pending"
}
runhook() { out="$(cd "$TMP" && PATH="$STUB:$PATH" PENDING_BODY="${1-}" PENDING_RC="${2-0}" bash "$HOOK" 2>&1)"; rc=$?; return 0; }

stub_pending

# --- 1. the gate -----------------------------------------------------------
stub_config off
runhook "BLOCKED: fix/a is waiting on you"
[ -z "$out" ] && ok "trigger=off says nothing even when a run IS blocked" \
              || bad "trigger=off still printed: $out"
[ "$rc" -eq 0 ] && ok "…and exits 0" || bad "trigger=off exited $rc"

stub_config ""    # unset resolves to the built-in, and the hook must not assume on
runhook "BLOCKED: fix/a is waiting on you"
[ -z "$out" ] && ok "an unresolvable trigger setting fails CLOSED (silent)" \
              || bad "an unresolvable setting printed anyway: $out"

# --- 2. the whole reason it exists ----------------------------------------
#
# The pass-through. Asserted on the CONTENT rather than on "it printed
# something", because a hook that printed a header and swallowed the body would
# satisfy the weaker check while telling the user nothing.
stub_config on
runhook "BLOCKED: fix/a is waiting on you at the merge gate"
case "$out" in
  *"BLOCKED: fix/a is waiting on you at the merge gate"*)
    ok "trigger=on passes the blocked-run notice through verbatim" ;;
  *) bad "the notice did not reach the user: '$out'" ;;
esac
[ "$rc" -eq 0 ] && ok "…and still exits 0" || bad "a speaking trigger exited $rc"

runhook ""
[ -z "$out" ] && ok "trigger=on is silent when nothing is blocked" \
              || bad "trigger=on printed on an empty reading: $out"

# --- 3. failure is silence, never a broken session ------------------------
#
# A SessionStart hook runs in every session, including every session that has
# nothing to do with priest. Each of these would otherwise put an error in front
# of somebody who never asked for priest at all.
runhook "" 1
[ "$rc" -eq 0 ] && ok "a failing priest-pending still exits 0" || bad "a failing dependency exited $rc"

runhook "partial output before dying" 2
[ "$rc" -eq 0 ] && ok "a dependency that dies mid-output still exits 0" || bad "exited $rc"

rm -f "$STUB/priest-pending"
stub_config on
runhook
[ "$rc" -eq 0 ] && [ -z "$out" ] && ok "priest-pending missing entirely: silent, exit 0" \
                                 || bad "missing priest-pending gave rc=$rc out='$out'"

rm -f "$STUB/priest-config"
# A REAL PATH MINUS PRIEST, not an empty one. `PATH="$STUB"` hides `bash` along
# with everything else, so the hook never starts and the test passes itself a
# 127 it mistook for the hook failing safely. What is being simulated is a
# machine where priest is not installed — not a machine with no shell.
out="$(cd "$TMP" && PATH="$STUB:/usr/bin:/bin" bash "$HOOK" 2>&1)"; rc=$?
[ "$rc" -eq 0 ] && [ -z "$out" ] && ok "priest not installed at all: silent, exit 0" \
                                 || bad "no priest gave rc=$rc out='$out'"

# --- 4. it writes nothing, and that is checked rather than read -----------
#
# The static sweep in no-silent-invocation.test.sh reads the source for a
# redirect. This watches the filesystem instead, which is the claim a reader
# actually cares about.
mkdir -p "$TMP/watch"; stub_config on; stub_pending
before="$(find "$TMP/watch" -type f | wc -l | tr -d ' ')"
runhook "BLOCKED: something"
after="$(find "$TMP/watch" -type f | wc -l | tr -d ' ')"
[ "$before" = "$after" ] && ok "the trigger created no file while notifying" \
                         || bad "the trigger wrote something"

# ============================================================================
# THE WORKTREE-CLEANUP NUDGE — the third trigger, and the one that was the
# plugin's until the settings it reads became priest's.
#
# WHY A REAL FIXTURE CLONE HERE, WHERE THE NOTICE ABOVE NEEDED STUBS. The notice
# calls `priest-pending`, which resolves runs through the plugin enumerator — so a
# synthetic clone answers "nothing is blocked" whatever state files it holds, and
# the fixture would have tested the enumerator. The nudge reads `git worktree
# list` and per-worktree status directly, so a real clone with real worktrees
# exercises the real classification. Only `priest-config` is stubbed, because the
# thresholds are the thing being varied.
# ============================================================================

NUDGE="$REPO/hooks/priest-gc-nudge.sh"
[ -f "$NUDGE" ] || bad "no nudge at $NUDGE"
[ -x "$NUDGE" ] || bad "the nudge is not executable — it would be registered and never run"

# stub_nudge_config <nudge-on> [stale-default]  — answers the three keys the nudge
# reads, and DIES on anything else, exactly as the real priest-config does. That is
# what makes the "asks only for registered keys" behaviour testable: a nudge that
# asked for `worktree_stale_days_hotfix` would take the non-zero exit here.
stub_nudge_config() {
  { printf '#!/usr/bin/env bash\n'
    printf 'case "$1 $2" in\n'
    printf '  "get worktree_cleanup_nudge") printf %%s "%s"; exit 0 ;;\n' "$1"
    printf '  "get worktree_cleanup_throttle_hours") printf 24; exit 0 ;;\n'
    printf '  "get worktree_stale_days_default") printf %%s "%s"; exit 0 ;;\n' "${2:-14}"
    printf '  "get worktree_stale_days_feat") printf 30; exit 0 ;;\n'
    printf 'esac\n'
    printf 'case "$1" in keys) printf "worktree_stale_days_default\\nworktree_stale_days_feat\\n"; exit 0 ;; esac\n'
    printf 'echo "priest: unknown key: $2" >&2; exit 1\n'; } > "$STUB/priest-config"
  chmod +x "$STUB/priest-config"
}

# A clone with one main checkout and worktrees under .claude/worktrees/.
CLONE="$TMP/clone"; mkdir -p "$CLONE"
( cd "$CLONE" && git init -q -b main . \
  && git -c user.email=t@t -c user.name=t commit -q --allow-empty -m base ) 2>/dev/null
mk_wt() {  # mk_wt <branch> <slug> [--commit]
  ( cd "$CLONE" && git worktree add -q ".claude/worktrees/$2" -b "$1" ) 2>/dev/null
  if [ "${3:-}" = "--commit" ]; then
    printf 'x\n' > "$CLONE/.claude/worktrees/$2/f.txt"
    ( cd "$CLONE/.claude/worktrees/$2" && git add f.txt \
      && git -c user.email=t@t -c user.name=t commit -q -m work ) 2>/dev/null
  fi
}
# A REAL PATH MINUS PRIEST, and the second argument is why. Inheriting $PATH means
# `rm -f "$STUB/priest-config"` does not simulate absence — it unshadows the INSTALLED
# priest-config, so the "no priest-config" case below was answered by a real binary and
# the `command -v` guard it is named after had never run on a machine with priest
# installed. The idiom is already used for the notice eleven lines above; this helper
# was written with its own PATH and did not inherit it.
run_nudge() {  # run_nudge [now-epoch]
  nout="$(cd "$CLONE" && PATH="$STUB:${NUDGE_PATH_REST:-/usr/bin:/bin}" PRIEST_NUDGE_SKIP_THROTTLE=1 \
          PRIEST_NUDGE_OUTPUT=plain PRIEST_NOW="${1:-$(date +%s)}" bash "$NUDGE" 2>&1)"
  nrc=$?
  return 0
}

echo "== the nudge: the master switch =="
stub_nudge_config false
mk_wt feat/merged merged-wt
run_nudge
[ -z "$nout" ] && ok "silent when worktree_cleanup_nudge is false" \
               || bad "spoke while off: $nout"
[ "$nrc" -eq 0 ] && ok "  and exits 0" || bad "  exit $nrc while off"

echo "== the nudge: nothing to say =="
stub_nudge_config true
# feat/merged has no commits of its own, so it IS an ancestor of main — merged, and
# therefore reclaimable. Give it a commit so it is neither merged nor stale.
mk_wt feat/fresh fresh-wt --commit
run_nudge
case "$nout" in
  *"1 worktree"*) ok "counts the merged one and not the fresh one" ;;
  *) bad "expected exactly the merged worktree, got: ${nout:-<silent>}" ;;
esac

echo "== the nudge: staleness uses the per-type threshold =="
# feat/ is 30 days. 20 days old is not stale; 40 is.
run_nudge "$(( $(date +%s) + 20*86400 ))"
case "$nout" in
  *"2 worktree"*) bad "counted a 20-day-old feat/ worktree as stale (threshold is 30)" ;;
  *) ok "a 20-day-old feat/ worktree is not stale" ;;
esac
run_nudge "$(( $(date +%s) + 40*86400 ))"
case "$nout" in
  *"stale"*) ok "a 40-day-old feat/ worktree is stale" ;;
  *) bad "expected a stale count at 40 days, got: ${nout:-<silent>}" ;;
esac

echo "== the nudge: dirty is never reclaimable =="
printf 'dirty\n' > "$CLONE/.claude/worktrees/fresh-wt/untracked.txt"
run_nudge "$(( $(date +%s) + 40*86400 ))"
case "$nout" in
  *"2 worktree"*) bad "counted a worktree with untracked files" ;;
  *) ok "a worktree with untracked work is not counted" ;;
esac
rm -f "$CLONE/.claude/worktrees/fresh-wt/untracked.txt"

echo "== the nudge: the failure paths are silent and exit 0 =="
rm -f "$STUB/priest-config"
run_nudge
[ -z "$nout" ] && [ "$nrc" -eq 0 ] && ok "no priest-config: silent, exit 0" \
                                   || bad "no priest-config: rc=$nrc out=$nout"
# priest-config present but unable to answer — the jq-less host, where every
# subcommand fails. A threshold nobody can read must produce silence, not a default.
printf '#!/usr/bin/env bash\nexit 1\n' > "$STUB/priest-config"; chmod +x "$STUB/priest-config"
run_nudge
[ -z "$nout" ] && [ "$nrc" -eq 0 ] && ok "priest-config that cannot answer at all: silent, exit 0" \
                                   || bad "unreadable config: rc=$nrc out=$nout"

# AND THE CASE THE PROBE ACTUALLY EXISTS FOR, which the blanket failure above does not
# reach: a config that answers the MASTER SWITCH but not the thresholds. Without the
# probe the nudge falls through to its built-in 14, which silently shortens every
# longer-lived type — feat/ and refactor/ are 30 — and it would then advise reclaiming
# work that is not stale while `priest-gc` itself refuses to run for the same reason.
# The first version of this test stubbed a config that failed everything, so the
# silence came from the master switch and the probe could be deleted with the test
# still green.
{ printf '#!/usr/bin/env bash\n'
  printf 'case "$1 $2" in\n'
  printf '  "get worktree_cleanup_nudge") printf true; exit 0 ;;\n'
  printf '  "get worktree_cleanup_throttle_hours") printf 24; exit 0 ;;\n'
  printf 'esac\n'
  printf 'case "$1" in keys) exit 1 ;; esac\n'
  printf 'exit 1\n'; } > "$STUB/priest-config"
chmod +x "$STUB/priest-config"
run_nudge "$(( $(date +%s) + 40*86400 ))"
[ -z "$nout" ] && [ "$nrc" -eq 0 ] \
  && ok "a config that answers the switch but not the thresholds: silent, exit 0" \
  || bad "advised from an unreadable threshold: rc=$nrc out=$nout"

# AND THE SAME FAILURE ONE LEVEL DOWN: `get` answers everything, `keys` does not. The
# per-type list is then empty, feat/ falls from 30 days to the 14-day default, and a
# 20-day-old worktree is reported stale. The probe above cannot see this — it tests `get`.
{ printf '#!/usr/bin/env bash\n'
  printf 'case "$1 $2" in\n'
  printf '  "get worktree_cleanup_nudge") printf true; exit 0 ;;\n'
  printf '  "get worktree_cleanup_throttle_hours") printf 24; exit 0 ;;\n'
  printf '  "get worktree_stale_days_default") printf 14; exit 0 ;;\n'
  printf '  "get worktree_stale_days_feat") printf 30; exit 0 ;;\n'
  printf 'esac\n'
  printf 'case "$1" in keys) exit 1 ;; esac\n'
  printf 'exit 1\n'; } > "$STUB/priest-config"
chmod +x "$STUB/priest-config"
run_nudge "$(( $(date +%s) + 20*86400 ))"
[ -z "$nout" ] && [ "$nrc" -eq 0 ] \
  && ok "  and when only \`keys\` fails: silent rather than advising from the default" \
  || bad "keys failed and the nudge advised anyway: rc=$nrc out=$nout"
# AND A THIRD PATH TO THE SAME WRONG ANSWER: a per-type value that is registered but
# not a number. bin/priest-gc falls back to the DECLARED DEFAULT here and the nudge used
# to jump straight to the literal 14 — so with default=30 and feat=thirty, priest-gc
# read 30 and the nudge read 14, and the nudge advised reclaiming a 20-day-old feat/
# worktree that the engine it points at considers live. The two now climb one ladder.
{ printf '#!/usr/bin/env bash\n'
  printf 'case "$1 $2" in\n'
  printf '  "get worktree_cleanup_nudge") printf true; exit 0 ;;\n'
  printf '  "get worktree_cleanup_throttle_hours") printf 24; exit 0 ;;\n'
  printf '  "get worktree_stale_days_default") printf 30; exit 0 ;;\n'
  printf '  "get worktree_stale_days_feat") printf thirty; exit 0 ;;\n'
  printf 'esac\n'
  printf 'case "$1" in keys) printf "worktree_stale_days_default\\nworktree_stale_days_feat\\n"; exit 0 ;; esac\n'
  printf 'echo "priest: unknown key: $2" >&2; exit 1\n'; } > "$STUB/priest-config"
chmod +x "$STUB/priest-config"
# 20 days old: stale under the literal 14, live under the declared default of 30.
run_nudge "$(( $(date +%s) + 20*86400 ))"
case "$nout" in
  *"1 worktree"*) ok "  a corrupt per-type value falls back to the declared default, not to 14" ;;
  *) bad "expected only the merged worktree under a 30-day default, got: ${nout:-<silent>}" ;;
esac

echo "== the nudge: the paths that must still exit 0 =="
stub_nudge_config true
nout="$(cd "$TMP" && PATH="$STUB:$PATH" bash "$NUDGE" --plain 2>&1)"; nrc=$?
[ "$nrc" -eq 0 ] && ok "outside a git repo: exit 0" || bad "outside a repo: exit $nrc"
nout="$(cd "$CLONE" && PATH="$STUB:$PATH" PRIEST_NUDGE_SKIP_THROTTLE=1 \
        PRIEST_NOW=not-a-number bash "$NUDGE" --plain 2>&1)"; nrc=$?
[ "$nrc" -eq 0 ] && ok "junk PRIEST_NOW: exit 0" || bad "junk now: exit $nrc"
nout="$(cd "$CLONE" && PATH="$STUB:$PATH" bash "$NUDGE" --nonsense-flag 2>&1)"; nrc=$?
[ "$nrc" -eq 0 ] && ok "an unknown argument: exit 0" || bad "junk argument: exit $nrc"

echo "== the nudge: the throttle, and the only thing it writes =="
STAMP="$CLONE/.git/priest-gc-nudge-stamp"
rm -f "$STAMP"
NOW="$(( $(date +%s) + 40*86400 ))"
nout="$(cd "$CLONE" && PATH="$STUB:$PATH" PRIEST_NUDGE_OUTPUT=plain PRIEST_NOW="$NOW" bash "$NUDGE" 2>&1)"
[ -n "$nout" ] && ok "speaks the first time" || bad "silent on the first, unthrottled run"
[ -f "$STAMP" ] && ok "  and records the stamp beside the git common dir" \
                || bad "  no throttle stamp written"
nout="$(cd "$CLONE" && PATH="$STUB:$PATH" PRIEST_NUDGE_OUTPUT=plain PRIEST_NOW="$NOW" bash "$NUDGE" 2>&1)"
[ -z "$nout" ] && ok "  and is silent on the second within the window" \
               || bad "  spoke twice inside the throttle window: $nout"

# THE BOUND, BEHAVIOURALLY. The static sweep says it registers nothing that decides,
# sends or writes a run; this says it wrote nothing anywhere but its own stamp.
#
# MEASURED FROM A MARKER TAKEN BEFORE THE RUN. The first version compared against the
# STAMP, which the hook writes LAST — so anything it wrote earlier was never `-newer`
# than the thing being compared to, and the assertion could not fail. A planted
# `touch` immediately before the stamp write left it green.
MARK="$TMP/nudge-mark"; : > "$MARK"
rm -f "$STAMP"
nout="$(cd "$CLONE" && PATH="$STUB:$PATH" PRIEST_NUDGE_OUTPUT=plain \
        PRIEST_NOW="$(( $(date +%s) + 40*86400 ))" bash "$NUDGE" 2>&1)"
# git's own index is excluded, not because a write there would be acceptable, but
# because it is not the hook's: `git diff --quiet` is permitted to refresh the stat
# cache, so a fixture whose files were touched in the same second would fail this on
# a write the nudge never made.
stray="$(find "$CLONE" -newer "$MARK" -type f 2>/dev/null \
         | grep -v 'priest-gc-nudge-stamp' \
         | grep -vE '/\.git/(index|index\.lock)$' | wc -l | tr -d ' ')"
[ "$stray" = "0" ] && ok "the nudge wrote nothing but its own stamp" \
                   || bad "the nudge touched $stray other file(s)"

echo "== the nudge: what the deleted plugin suite used to hold =="

# CHEAPNESS IS THE WHOLE ADMISSIBILITY ARGUMENT for a SessionStart hook, and it is
# claimed in four places — the hook header, install.sh's trigger table, CLAUDE.md's
# invariant and the plugin's optional-features doc. `du` on a tree of node_modules is
# seconds of I/O; `gh` is a network round trip. Neither may appear.
body="$(grep -vE '^[[:space:]]*#' "$NUDGE")"
for expensive in '\bdu\b' '\bgh\b' '\bcurl\b' '\bwget\b'; do
  if printf '%s' "$body" | grep -qE "$expensive"; then
    bad "the nudge runs something expensive or networked: $expensive"
  else
    ok "no $expensive in the nudge body (the cheapness contract)"
  fi
done

# ONE CLONE'S NUDGE MUST NOT SUPPRESS ANOTHER'S — asserted in the hook, in CLAUDE.md and
# in priest-config's own registry text. The stamp is keyed to the git common dir, and the
# only way to see that is two clones.
CLONE2="$TMP/clone2"; mkdir -p "$CLONE2"
( cd "$CLONE2" && git init -q -b main . \
  && git -c user.email=t@t -c user.name=t commit -q --allow-empty -m base \
  && mkdir -p .claude/worktrees \
  && git worktree add -q .claude/worktrees/feat-x -b feat/x ) 2>/dev/null
rm -f "$CLONE/.git/priest-gc-nudge-stamp"
N2="$(( $(date +%s) + 40*86400 ))"
( cd "$CLONE"  && PATH="$STUB:$PATH" PRIEST_NUDGE_OUTPUT=plain PRIEST_NOW="$N2" bash "$NUDGE" ) >/dev/null 2>&1
out2="$(cd "$CLONE2" && PATH="$STUB:$PATH" PRIEST_NUDGE_OUTPUT=plain PRIEST_NOW="$N2" bash "$NUDGE" 2>&1)"
[ -n "$out2" ] && ok "a second clone speaks though the first just did" \
               || bad "one clone's stamp suppressed another's nudge"
[ -f "$CLONE2/.git/priest-gc-nudge-stamp" ] && ok "  and keeps its own stamp" \
                                            || bad "  no stamp in the second clone"

# THE ERROR LOG IS AN INSTRUMENT, and the regression the hook's comments describe at
# length is a `priest-config get` on an UNREGISTERED key writing a row per session start,
# in every clone, whether or not the nudge said anything. Every other test here pins
# PRIEST_ERROR_LOG to /dev/null, which is correct and makes this invisible — so this one
# points it at a real file.
ELOG="$TMP/nudge-errors.jsonl"; : > "$ELOG"
( cd "$CLONE" && git worktree add -q .claude/worktrees/hotfix-y -b hotfix/y ) 2>/dev/null
printf 'x\n' > "$CLONE/.claude/worktrees/hotfix-y/f.txt"
( cd "$CLONE/.claude/worktrees/hotfix-y" && git add f.txt \
  && git -c user.email=t@t -c user.name=t commit -q -m work ) 2>/dev/null
rm -f "$CLONE/.git/priest-gc-nudge-stamp"
# THE REAL priest-config, not the stub — this is the one assertion the stub cannot hold.
# What writes the row is the real command's own error trap when `get` is handed a key the
# registry does not declare, and a stub that merely exits 1 writes nothing however the
# hook behaves. With the stub, deleting the membership guard left this green.
if command -v jq >/dev/null 2>&1; then
  ( cd "$CLONE" && PATH="$REPO/bin:$PATH" PRIEST_CONFIG=/dev/null PRIEST_ERROR_LOG="$ELOG" \
    PRIEST_NUDGE_OUTPUT=plain PRIEST_NOW="$(( $(date +%s) + 40*86400 ))" bash "$NUDGE" ) >/dev/null 2>&1
  rows="$(wc -c < "$ELOG" | tr -d ' ')"
  [ "$rows" = "0" ] && ok "a branch type with no registered key writes no error rows" \
                    || bad "the nudge wrote $rows bytes into the error log"
else
  ok "SKIP: no jq, so the real priest-config cannot run (error-row check)"
fi

# IT NEVER DELETES. The whole point is that it suggests and `/priest-gc` acts.
wt_before="$(cd "$CLONE" && git worktree list | wc -l | tr -d ' ')"
rm -f "$CLONE/.git/priest-gc-nudge-stamp"
( cd "$CLONE" && PATH="$STUB:$PATH" PRIEST_NUDGE_OUTPUT=plain \
  PRIEST_NOW="$(( $(date +%s) + 40*86400 ))" bash "$NUDGE" ) >/dev/null 2>&1
wt_after="$(cd "$CLONE" && git worktree list | wc -l | tr -d ' ')"
[ "$wt_before" = "$wt_after" ] && ok "the nudge removed no worktree ($wt_after still there)" \
                              || bad "worktrees went from $wt_before to $wt_after"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
