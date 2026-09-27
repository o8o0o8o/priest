#!/usr/bin/env bash
# prowler-smoke.test.sh — the smoke list the priest-prowler smoke mode reads.
#
# Holds the three halves of t7 against bin/priest-smoke in throwaway git repos:
#   1. the format is defined (references/smoke.md) and validated by a command;
#   2. with no committed list the answer is not-assessable, never pass;
#   3. drafting writes nothing, and approval writes only on an explicit yes, once.
# What it cannot hold: that the prowler, a model, then reports smoke as
# not-assessable when `check` says so. The skill states it; review holds the rest.
#
# Usage: bash tests/prowler-smoke.test.sh

set -uo pipefail

export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
SMOKE="$REPO/bin/priest-smoke"
DOC="$REPO/skills/priest-prowler/references/smoke.md"
pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }
finish() { printf '\n%d passed, %d failed\n' "$pass" "$fail"; [ "$fail" -eq 0 ]; exit $?; }

command -v jq >/dev/null 2>&1 || { echo "SKIP: jq not installed"; exit 77; }
[ -x "$SMOKE" ] || { bad "bin/priest-smoke is missing or not executable"; finish; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
fresh() { # a new empty git repo; prints its path (mktemp: $(fresh) is a subshell, so a counter would not persist)
  local d; d="$(mktemp -d "$TMP/r.XXXXXX")"
  git init -q "$d" && git -C "$d" config user.email t@t && git -C "$d" config user.name t
  printf '%s' "$d"
}
land() { git -C "$1" add -A && git -C "$1" commit -qm fixture --allow-empty >/dev/null; }
run() { OUT="$("$SMOKE" "$@" 2>&1)"; RC=$?; }
expect() { # <label> <want rc> [grep regex that OUT must match]
  if [ "$RC" -ne "$2" ]; then bad "$1 — exit $RC, want $2: $OUT"; return; fi
  if [ -n "${3:-}" ] && ! printf '%s' "$OUT" | grep -qE "$3"; then bad "$1 — output lacks /$3/: $OUT"; return; fi
  ok "$1"
}
never_pass() { # the smoke answer is never a pass while not-assessable
  if printf '%s' "$OUT" | grep -qiE '\bpass\b|ready'; then bad "$1 — reads as a pass: $OUT"; else ok "$1 — not a pass"; fi
}
valid_list() {
  cat <<'EOF'
{"schema_version":1,"approved":{"by":"t","at":"2026-01-01T00:00:00Z"},
 "paths":[{"id":"sign-in","name":"Sign in","entry":"/login","steps":["open /login","submit"],"expect":"dashboard renders"}]}
EOF
}

# --- 1. the format is defined, and a command validates it --------------------
if [ -f "$DOC" ]; then
  for w in 'priest-smoke.json' 'schema_version' 'approved' '"paths"' 'committed' 'not-assessable'; do
    grep -qF -- "$w" "$DOC" && ok "smoke.md defines: $w" || bad "smoke.md does not define: $w"
  done
else bad "no format doc at skills/priest-prowler/references/smoke.md"; fi
grep -qF 'references/smoke.md' "$REPO/skills/priest-prowler/SKILL.md" \
  && ok "the prowler skill points at the format" || bad "SKILL.md does not point at references/smoke.md"

run --help; expect "--help exits 0" 0

r="$(fresh)"; valid_list > "$r/priest-smoke.json"; land "$r"
run check --repo "$r"; expect "a committed valid list is ready" 0 '^smoke: ready \(1 paths\)'

bad_list() { # <label> <json>
  local d; d="$(fresh)"; printf '%s' "$2" > "$d/priest-smoke.json"; land "$d"
  run check --repo "$d"; expect "rejects: $1" 2 'invalid smoke list'
}
bad_list "not JSON"            '{nope'
bad_list "no approval"         '{"schema_version":1,"paths":[{"id":"a","name":"a","entry":"/","steps":["x"],"expect":"y"}]}'
bad_list "empty paths"         '{"schema_version":1,"approved":{"by":"t","at":"x"},"paths":[]}'
bad_list "duplicate ids"       '{"schema_version":1,"approved":{"by":"t","at":"x"},"paths":[{"id":"a","name":"a","entry":"/","steps":["x"],"expect":"y"},{"id":"a","name":"b","entry":"/","steps":["x"],"expect":"y"}]}'
bad_list "empty steps"         '{"schema_version":1,"approved":{"by":"t","at":"x"},"paths":[{"id":"a","name":"a","entry":"/","steps":[],"expect":"y"}]}'
bad_list "unknown key (typo)"  '{"schema_version":1,"approved":{"by":"t","at":"x"},"paths":[{"id":"a","name":"a","entry":"/","steps":["x"],"expcet":"y"}]}'
bad_list "approved not an object" '{"schema_version":1,"approved":"x","paths":[{"id":"a","name":"a","entry":"/","steps":["x"],"expect":"y"}]}'
bad_list "wrong version"       '{"schema_version":2,"approved":{"by":"t","at":"x"},"paths":[{"id":"a","name":"a","entry":"/","steps":["x"],"expect":"y"}]}'

run check --repo "$TMP/not-a-repo"; expect "a path that is not a git repo is a usage error, not a verdict" 2 'not a git repository'

# --- 2. no committed list is not-assessable, never pass ----------------------
r="$(fresh)"
run check --repo "$r"; expect "no list is not-assessable" 3 'not-assessable \(no smoke list\)'; never_pass "no list"

r="$(fresh)"; valid_list > "$r/priest-smoke.json"
run check --repo "$r"; expect "an untracked list is not-assessable" 3 'not-assessable \(untracked\)'; never_pass "untracked"

r="$(fresh)"; printf 'priest-smoke.json\n' > "$r/.gitignore"; land "$r"; valid_list > "$r/priest-smoke.json"
run check --repo "$r"; expect "an ignored list is not-assessable" 3 'not-assessable \(ignored\)'; never_pass "ignored"

r="$(fresh)"; valid_list > "$r/priest-smoke.json"; land "$r"
jq '.paths[0].name = "edited, never approved"' "$r/priest-smoke.json" > "$r/x" && mv "$r/x" "$r/priest-smoke.json"
run check --repo "$r"; expect "a list edited since HEAD is not-assessable" 3 'not-assessable \(uncommitted\)'; never_pass "uncommitted"

# An index bit that hides an edit from `git diff` must not hide it from check: the
# bytes on disk are compared with the HEAD blob. Also a clean committed list still passes.
for bit in assume-unchanged skip-worktree; do
  r="$(fresh)"; valid_list > "$r/priest-smoke.json"; land "$r"
  git -C "$r" update-index "--$bit" priest-smoke.json
  run check --repo "$r"; expect "a committed list with --$bit and no edit is still ready" 0 'smoke: ready'
  jq '.paths[0].name = "hidden edit"' "$r/priest-smoke.json" > "$r/x" && cat "$r/x" > "$r/priest-smoke.json"
  git -C "$r" diff --quiet HEAD -- priest-smoke.json || bad "fixture: --$bit did not hide the edit from git diff"
  run check --repo "$r"; expect "an edit hidden by --$bit is not-assessable" 3 'not-assessable \(uncommitted\)'; never_pass "$bit"
done

r="$(fresh)"; valid_list > "$TMP/outside.json"; ln -s "$TMP/outside.json" "$r/priest-smoke.json"; land "$r"
run check --repo "$r"; expect "a committed symlink is not-assessable — its target was never checked in" 3 'not-assessable \(symlink\)'; never_pass "symlink"

# Each arm alone: a symlink only in the tree over a committed file, a symlink only in
# the index under a regular file, and one whose target is gone.
r="$(fresh)"; valid_list > "$r/priest-smoke.json"; land "$r"; rm "$r/priest-smoke.json"; ln -s "$TMP/outside.json" "$r/priest-smoke.json"
run check --repo "$r"; expect "a tree-only symlink over a committed list is not-assessable (symlink)" 3 'not-assessable \(symlink\)'
r="$(fresh)"; ln -s "$TMP/outside.json" "$r/priest-smoke.json"; land "$r"; rm "$r/priest-smoke.json"; valid_list > "$r/priest-smoke.json"
run check --repo "$r"; expect "an index-only symlink is not-assessable (symlink)" 3 'not-assessable \(symlink\)'
r="$(fresh)"; ln -s "$TMP/gone.json" "$r/priest-smoke.json"; land "$r"
run check --repo "$r"; expect "a dangling committed symlink is not-assessable (symlink)" 3 'not-assessable \(symlink\)'

# --- 3. draft writes nothing; approve writes only on yes, once ---------------
r="$(fresh)"; mkdir -p "$r/app/a b" "$r/pages"
: > "$r/app/page.tsx"; : > "$r/app/a b/page.tsx"; : > "$r/pages/about.tsx"
printf '# Title\n## Install it\n## $(touch pwned) usage\n' > "$r/README.md"; land "$r"
before="$(git -C "$r" status --porcelain --untracked-files=all)"
run draft --repo "$r"; draft_rc=$RC; printf '%s' "$OUT" > "$TMP/draft.json"
expect "draft proposes a list" 0 '"schema_version"'
[ "$(git -C "$r" status --porcelain --untracked-files=all)" = "$before" ] && ok "draft writes nothing" || bad "draft changed the tree"
[ -e "$r/pwned" ] || [ -e "$REPO/pwned" ] && bad "README text was executed" || ok "README text is data, never run"
if [ "$draft_rc" -eq 0 ]; then
  got="$(jq -r '[.paths[].entry] | join(" ")' "$TMP/draft.json")"
  case "$got" in *"/a b"*) ok "a route with a space is one entry" ;; *) bad "route with space lost: $got" ;; esac
  jq -e 'has("approved") | not' "$TMP/draft.json" >/dev/null && ok "a draft carries no approval" || bad "draft claims an approval"
fi

r="$(fresh)"; : > "$r/x.txt"; land "$r"
run draft --repo "$r"; expect "nothing to draft is not-assessable, not an empty list" 3 'not-assessable'

r="$(fresh)"
run approve --repo "$r" --from "$TMP/draft.json" --approved-by t
expect "approve with no answer refuses" 1 'nothing written'
[ -e "$r/priest-smoke.json" ] && bad "approve wrote without an answer" || ok "no answer, no file"
run approve --repo "$r" --from "$TMP/draft.json" --answer no --approved-by t
expect "approve --answer no refuses" 1 'nothing written'
[ -e "$r/priest-smoke.json" ] && bad "approve wrote on no" || ok "answer no, no file"

run approve --repo "$r" --from "$TMP/draft.json" --answer yes --approved-by t
expect "an unedited draft (TODO: placeholders) is refused even on yes" 2 'TODO'
[ -e "$r/priest-smoke.json" ] && bad "approve stamped placeholders nobody wrote" || ok "placeholders, no file"
jq '(.. | strings | select(startswith("TODO:"))) |= "written by a human"' "$TMP/draft.json" > "$TMP/edited.json"
run approve --repo "$r" --from "$TMP/edited.json" --answer yes --approved-by t
expect "approve --answer yes writes the list" 0 'wrote priest-smoke.json'
jq -e '.approved.by == "t" and (.approved.at | length > 0)' "$r/priest-smoke.json" >/dev/null \
  && ok "the written list carries the approval stamp" || bad "no approval stamp"
run check --repo "$r"; expect "an approved but uncommitted list is still not-assessable" 3 'untracked'
land "$r"; run check --repo "$r"; expect "committed, the approved list is ready" 0 '^smoke: ready'

snap="$(cat "$r/priest-smoke.json")"
run approve --repo "$r" --from "$TMP/draft.json" --answer yes --approved-by u
expect "a second approval without --replace refuses" 1 'already exists'
[ "$(cat "$r/priest-smoke.json")" = "$snap" ] && ok "the approved list is unchanged" || bad "second approve overwrote the list"

finish
