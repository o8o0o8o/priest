#!/usr/bin/env bash
# settings-drift.test.sh — the registry, the doc, and the code must agree.
#
# A settings table has three copies of itself whether anyone intended that or not:
# the registry in `bin/priest-config`, the table in `docs/SETTINGS.md`, and the
# actual `priest_setting` calls in `bin/*`. Documentation drift is the cheap
# failure — a doc listing a key nobody reads is merely wrong. The expensive one is
# the other direction: a call site asking for a key the registry has never heard
# of resolves to its inline fallback forever, `priest-config set` refuses to write
# it, and the setting is undiscoverable and unchangeable while looking fine.
#
# SELF-CHECK FIRST. Every extraction below is asserted non-empty before it is
# compared. This follows tests/void-floor.test.sh, and for the reason stated
# there: a drift test whose extraction has stopped matching compares empty against
# empty and reports agreement it never checked. That is worse than no test, because
# it is a green tick over an unexamined claim.
#
# Usage: bash tests/settings-drift.test.sh

set -uo pipefail

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
CONFIG="$REPO/bin/priest-config"
DOC="$REPO/docs/SETTINGS.md"

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
export PRIEST_CONFIG="$TMP/config.json"; printf '{}\n' > "$PRIEST_CONFIG"

pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

# --- extraction 1: the registry (source of truth) -------------------------
sed -n "/^PRIEST_CONFIG_KEYS='/,/'$/p" "$CONFIG" \
  | sed "s/^PRIEST_CONFIG_KEYS='//; s/'$//" \
  | awk -F'|' 'NF>=4 && $1 != "" {print $1}' | sort -u > "$TMP/registry.keys"

# --- extraction 2: the doc ------------------------------------------------
sed -n '/^## The keys/,/^### The two with no default/p' "$DOC" \
  | grep -oE '^\| `[a-z_]+` \|' | tr -d '|` ' | sort -u > "$TMP/doc.keys"

# --- extraction 3: the code -----------------------------------------------
# Every literal key handed to priest_setting / priest_setting_resolve. Dynamic
# call sites (priest-policy passes "$key") cannot be read statically and are
# excluded by the [a-z_]+ literal match — that command has its own suite.
grep -rhoE 'priest_setting(_resolve)? +[a-z_]+' "$REPO/bin" "$REPO/lib" \
  | awk '{print $2}' | sort -u > "$TMP/code.keys"

# --- the self-check, before any comparison --------------------------------
for f in registry doc code; do
  n="$(wc -l < "$TMP/$f.keys" | tr -d ' ')"
  if [ "$n" -gt 0 ]; then
    ok "self-check: the $f extraction is non-empty ($n keys)"
  else
    bad "self-check: the $f extraction matched NOTHING — every comparison below is vacuous"
  fi
done
# A comparison against an extraction that broke is not evidence. Stop here.
[ "$fail" -eq 0 ] || { printf '\n%d passed, %d failed\n' "$pass" "$fail"; exit 1; }

# --- registry vs doc ------------------------------------------------------
if MISSING="$(comm -23 "$TMP/registry.keys" "$TMP/doc.keys")" && [ -z "$MISSING" ]; then
  ok "every registry key is documented"
else
  bad "keys in the registry but not in docs/SETTINGS.md: $(echo $MISSING)"
fi
if EXTRA="$(comm -13 "$TMP/registry.keys" "$TMP/doc.keys")" && [ -z "$EXTRA" ]; then
  ok "the doc invents no key the registry does not have"
else
  bad "keys documented but absent from the registry: $(echo $EXTRA)"
fi

# --- code vs registry -----------------------------------------------------
# The expensive direction: a key read by code but unknown to the registry is
# unsettable and undiscoverable while appearing to work.
if UNREG="$(comm -23 "$TMP/code.keys" "$TMP/registry.keys")" && [ -z "$UNREG" ]; then
  ok "every key read by code is in the registry"
else
  bad "read by code but unregistered (unsettable, undiscoverable): $(echo $UNREG)"
fi

# The other direction is a warning, not a failure: a registered key with no
# reader yet is how a setting gets declared before its call site lands.
UNUSED="$(comm -13 "$TMP/code.keys" "$TMP/registry.keys")"
if [ -n "$UNUSED" ]; then
  printf 'note registered with no literal reader (expected for the ask-timing keys,\n'
  printf '     which SKILL.md reads rather than bin/): %s\n' "$(echo $UNUSED)"
fi

# A bare note absorbs a REGRESSION as quietly as it reports the expected case.
# Measured: replacing a literal `priest_setting findings` with `priest_setting
# "$_fkey"` — behaviour identical — left this suite at 14/0 and moved that key
# into the note above, where nothing looks at it. The registry and the doc go on
# agreeing with each other, so neither comparison above can see it either.
#
# So the expected set is DECLARED, and compared in BOTH directions like the
# plugin-knowledge ratchet: an arrival means a key that used to have a literal
# reader lost one — OR that a newly registered SKILL.md-read key was not added
# here, which is the same assertion firing for the opposite reason and is how
# `verbosity` first tripped it — and a departure means this list is stale. The
# declared members are read by `skills/priest/SKILL.md` at ask time rather than
# by anything in `bin/`, which is why they legitimately have no literal call site.
printf '%s\n' apply_suggestions gleaner lurker ripper send verbosity | sort -u > "$TMP/skill-read.keys"
printf '%s\n' $UNUSED | sed '/^$/d' | sort -u > "$TMP/unused.keys"
if RATCHET="$(comm -3 "$TMP/skill-read.keys" "$TMP/unused.keys")" && [ -z "$RATCHET" ]; then
  ok "the no-literal-reader set is exactly the keys SKILL.md reads"
else
  bad "the no-literal-reader set drifted — a key gained or lost a literal reader in bin/: $(echo $RATCHET)"
fi

# --- every registered key actually resolves -------------------------------
# `get` must succeed for each. A key in the table that errors on read is a
# documented setting nobody can query.
while read -r k; do
  "$CONFIG" get "$k" >/dev/null 2>&1 || bad "registered key '$k' does not resolve"
done < "$TMP/registry.keys"
ok "every registered key resolves through priest-config get"

# --- the defaults are single-valued ---------------------------------------
# The defect that started this: three inline defaults for one corpus path. No
# key may be declared twice, and no two keys may claim the same env var.
DUPE="$(cut -d'|' -f1 <<<"$(sed -n "/^PRIEST_CONFIG_KEYS='/,/'$/p" "$CONFIG" | sed "s/^PRIEST_CONFIG_KEYS='//; s/'$//")" | sort | uniq -d)"
[ -z "$DUPE" ] && ok "no key is declared twice in the registry" \
               || bad "duplicate registry keys: $(echo $DUPE)"

# --- the old overloaded name is gone --------------------------------------
# PRIEST_CORPUS used to mean both the frozen corpus and the repo-local .priest
# store. The lifecycle commands must no longer read it, or the split is cosmetic.
if grep -rhE '^[^#]*PRIEST_CORPUS' "$REPO/bin" >/dev/null 2>&1; then
  bad "PRIEST_CORPUS is still read in bin/ — the corpus/repo_store split did not land"
else
  ok "the overloaded PRIEST_CORPUS is gone from bin/"
fi

# And the two concepts still resolve to genuinely different places, or splitting
# the name changed nothing.
C="$("$CONFIG" get corpus)"; R="$("$CONFIG" get repo_store)"
[ "$C" != "$R" ] && ok "corpus and repo_store resolve to different defaults" \
                 || bad "corpus and repo_store still resolve to the same path ($C)"

# --- the gate keys are NOT in this registry -------------------------------
# They belong to priest-policy. A second copy of their vocabulary here is the
# drift this whole file exists to prevent.
# `grep -qxF "$k"`, not `grep -qE "^$k\|"`. registry.keys is built at extraction 1
# by `awk -F'|' '{print $1}'` — BARE KEY NAMES, one per line, no pipe character
# anywhere in the file. So `^push\|` could never match and all three iterations
# printed ok unconditionally. Verified undetectable before the fix: appending
# `push|ask,never|ask|Whether to push.` to PRIEST_CONFIG_KEYS duplicates the gate
# vocabulary into the config registry — the exact drift this file exists to
# prevent — and the check still said ok.
#
# `-x` (whole line) and `-F` (literal) rather than a regex, because the thing
# being matched IS a bare literal line and a regex here is what went wrong.
#
# Self-check first: an extraction that has stopped matching compares nothing
# against nothing and reports agreement it never checked.
if [ "$(grep -c . "$TMP/registry.keys")" -lt 5 ]; then
  bad "extraction 1 produced $(grep -c . "$TMP/registry.keys") registry keys — the gate-key check below would be vacuous"
else
  ok "extraction 1 is non-empty ($(grep -c . "$TMP/registry.keys") registry keys), so the gate-key check is live"
  for k in push docs_update release; do
    grep -qxF "$k" "$TMP/registry.keys" \
      && bad "gate key '$k' is duplicated into the priest-config registry" \
      || ok "gate key '$k' is not duplicated — priest-policy still owns it"
  done
fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
