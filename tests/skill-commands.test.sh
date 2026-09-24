#!/usr/bin/env bash
# skill-commands.test.sh — a command a skill tells you to run must exist, and be
# spelled the way the code accepts.
#
# WHY THIS EXISTS. The skills are the protocol: a model follows them literally,
# and every `priest-*` line in them is an instruction it will execute. Nothing
# checked that those instructions were runnable, and three kinds of rot had
# accumulated, each silent in a different way:
#
#   * A KEY ON THE WRONG COMMAND. `skills/priest-gleaner/SKILL.md` said
#     `priest-policy get send`. `send` is a settings key, not a policy key, so
#     the command exits with "unknown key: send" — and the step that reads it is
#     the one deciding whether the run's telemetry may be sent.
#   * A FLAG THAT DOES NOT EXIST. Four tracked files told a reader to re-run
#     `priest-contract-drift --repin`. That flag has never existed; the command
#     answers "unknown argument --repin". A remedy nobody can run is worse than
#     no remedy, because it reads as one.
#   * A STORE PATH RESOLVED FROM THE WRONG PLACE. `--repo` is what tells the
#     dispatch commands which clone they are recording against; without it they
#     resolve from the process working directory, which is whatever the model
#     happened to be standing in.
#
# WHAT THIS DOES NOT CHECK, stated because the gap is the interesting part. A
# flag is only matched when it appears on the SAME LINE as the command it belongs
# to. `--repin` was in prose two sentences away from any command name, so the
# flag sweep below is blind to it and a separate assertion names it directly.
# Widening the association to "anywhere near a command" produced false positives
# on every doc that discusses two commands in one paragraph; a stated limit plus
# a named exception beats a heuristic that cries wolf.
#
# Usage: bash tests/skill-commands.test.sh

set -uo pipefail
export PRIEST_CONFIG="${PRIEST_CONFIG_TEST_OVERRIDE:-/dev/null}"
# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
pass=0; fail=0
ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

# The reference files a skill sends its reader to are the same protocol and get the
# same check — a command a model is told to run is no less an instruction for living
# one file over. Skipping them left skills/priest-ripper/references/ unswept, and the
# /priest skill's stage and judging steps moved into skills/priest/references/.
SKILLS="$(ls "$REPO"/skills/*/SKILL.md "$REPO"/skills/*/references/*.md 2>/dev/null)"
[ -n "$SKILLS" ] || { echo "FAIL: no skills/*/SKILL.md found — this suite would be vacuous"; exit 1; }
ok "found $(printf '%s\n' "$SKILLS" | wc -l | tr -d ' ') skill file(s) to check"

# --- 1. every command named exists ------------------------------------------
# `priest-lib` is excluded by name: `lib/priest-lib.sh` is a sourced library, not
# a command, and the bare token appears when a doc names the file.
#
# SKILL NAMES ARE EXCLUDED TOO, and they have to be derived rather than listed.
# Every shipped skill now carries the `priest-` prefix — `priest-lurker`,
# `priest-crusher`, `priest-gleaner` — so the token pattern below cannot tell a
# skill from a command by shape any more, and a skill is not expected in `bin/`.
# The exclusion set is read from the skill directories THEMSELVES (priest's own
# and the plugin's) so that adding a skill cannot make this suite fail for the
# wrong reason, and renaming one cannot leave a stale name silently exempting a
# command that really is missing.
SKILL_NAMES="$( { ls -d "$REPO"/skills/*/ "$REPO"/plugins/*/skills/*/ 2>/dev/null; } \
                | sed 's:/*$::; s:.*/::' | sort -u )"
# HOOK SCRIPTS ARE EXCLUDED FOR THE SAME REASON AND ARE ALSO DERIVED. priest
# ships one — `hooks/priest-notify.sh` — and a skill may legitimately name it
# when explaining what runs unprompted. It is not a command and is not on PATH.
SKILL_NAMES="$SKILL_NAMES
$( ls "$REPO"/hooks/*.sh 2>/dev/null | sed 's:.*/::; s:\.sh$::' )
priest-crusher-plugin
priest-lib"
is_skill() { printf '%s\n' "$SKILL_NAMES" | grep -qx "$1"; }
NAMED="$(grep -ohE 'priest-[a-z][a-z-]+' $SKILLS | sort -u)"
[ -n "$NAMED" ] || bad "extracted no command names — the sweep below is vacuous"
missing=0
for c in $NAMED; do
  is_skill "$c" && continue
  [ -f "$REPO/bin/$c" ] || { bad "skills name $c, which does not exist in bin/"; missing=$((missing+1)); }
done
[ "$missing" -eq 0 ] && ok "every command the skills name exists in bin/ ($(printf '%s\n' "$NAMED" | wc -l | tr -d ' ') commands)"

# --- 2. every settings/policy key is a key of the command it is given to -----
# The two registries are read from the commands themselves rather than restated,
# so a key added to either is picked up without touching this file.
# THE REGISTRY, NOT THE RENDERED OUTPUT. Reading `priest-policy`'s printed table
# with "first word of any indented line" also swallowed its trailing prose, so
# the key set came back as `always docs_update merge priest push release` — six
# tokens for a command with three keys. `merge` was among them, which is the
# worst possible false accept: "never ack the merge gate" is this repo's first
# invariant, and a skill line reading `priest-policy get merge` would have
# sailed through the sweep while the real command answers "unknown key: merge".
#
# Both commands declare their keys in one place by design (CLAUDE.md: the
# registry in bin/priest-config is the only place a default may be declared), so
# that declaration is what this reads.
CONFIG_KEYS="$(sed -n "/^PRIEST_CONFIG_KEYS='/,/^'/p" "$REPO/bin/priest-config" \
               | grep -oE "^[a-z_]+\|" | tr -d '|' | sort -u)"
POLICY_KEYS="$(sed -n "/^POLICY_KEYS='/,/^'/p" "$REPO/bin/priest-policy" \
               | sed "s/^POLICY_KEYS='//" | grep -oE "^[a-z_]+\|" | tr -d '|' | sort -u)"
[ -n "$CONFIG_KEYS" ] && ok "read $(printf '%s\n' "$CONFIG_KEYS" | wc -l | tr -d ' ') settings key(s) from priest-config" \
                      || bad "could not read the settings registry — the key checks below are vacuous"
[ -n "$POLICY_KEYS" ] && ok "read $(printf '%s\n' "$POLICY_KEYS" | wc -l | tr -d ' ') policy key(s) from priest-policy" \
                      || bad "could not read the policy registry — the key checks below are vacuous"

# EVERY PARSED KEY IS REALLY A KEY, asked of the command itself. A parser that
# swept in a stray word would otherwise accept a skill line the command refuses,
# and a count alone cannot show that — "6 policy keys" read like a measurement
# and was a contradiction of a command that has 3.
for k in $POLICY_KEYS; do
  PRIEST_CONFIG=/dev/null "$REPO/bin/priest-policy" get "$k" >/dev/null 2>&1 \
    || bad "the policy registry parse yielded '$k', which priest-policy itself rejects"
done
for k in $CONFIG_KEYS; do
  PRIEST_CONFIG=/dev/null "$REPO/bin/priest-config" get "$k" >/dev/null 2>&1 \
    || bad "the settings registry parse yielded '$k', which priest-config itself rejects"
done
ok "every parsed key is one its own command accepts"

# …and the token that exposed the old parser, pinned by name. `merge` is not a
# policy key, and a line asking for one must be refused rather than waved past.
if printf '%s\n' "$POLICY_KEYS" | grep -qx merge; then
  bad "'merge' reads as a policy key — the invariant is that the merge gate is never policy"
else
  ok "…and 'merge' is not among them, so a policy lookup on the merge gate still fails"
fi

badkeys=0
while read -r file cmd sub key; do
  [ -n "$key" ] || continue
  case "$cmd" in
    priest-config) printf '%s\n' "$CONFIG_KEYS" | grep -qx "$key" \
                     || { bad "$(basename "$(dirname "$file")")/SKILL.md: \`$cmd $sub $key\` — not a settings key"; badkeys=$((badkeys+1)); } ;;
    priest-policy) printf '%s\n' "$POLICY_KEYS" | grep -qx "$key" \
                     || { bad "$(basename "$(dirname "$file")")/SKILL.md: \`$cmd $sub $key\` — not a policy key$(printf '%s\n' "$CONFIG_KEYS" | grep -qx "$key" && printf ' (it is a SETTINGS key — use priest-config)')"; badkeys=$((badkeys+1)); } ;;
  esac
done < <(for f in $SKILLS; do
           grep -ohE 'priest-(config|policy) +(get|set) +[a-z_]+' "$f" \
             | sed "s|^|$f |"
         done)
[ "$badkeys" -eq 0 ] && ok "every settings/policy key is a key of the command it is given to"

# --- 3. no tracked file names a flag that does not exist ---------------------
# `--repin` specifically: it is named in prose rather than beside a command, so
# the same-line sweep below cannot see it. The criteria call for the STEP to be
# deleted rather than replaced, so the assertion is that no tracked file mentions
# it at all.
# CHANGELOG.md IS EXEMPT, AND THAT IS A DELIBERATE DEVIATION FROM THE LITERAL
# ASK, which said no tracked file may name it. The flag was real: added in
# 65f17fd, removed in b6530e2 with the vendoring machinery. So the changelog
# entries describing it are TRUE records of releases that had it, and editing
# them would make the project lie about its own history to satisfy a sweep. A
# changelog is not an instruction — nobody follows it — and the hazard this
# assertion exists for is a reader running a flag that no longer works.
#
# This file is exempt for the ordinary reason: it names the string in order to
# search for it.
# `grep -r`, NOT `git grep`. The red check runs this suite against a COPY of the
# tree with older docs restored, and a copy is not a git repository — `git grep`
# there fails, `|| true` swallows it, and the assertion passes having searched
# nothing. It reported a clean tree on a tree that still named the flag four
# times, which is the vacuous pass this file exists to avoid elsewhere.
# The exemptions are filtered AFTER the search rather than passed as --exclude:
# this grep ignores --exclude when the pattern is given with a leading `--`, so
# the excluded files came back anyway. Filtering is one more line and cannot be
# silently ignored by an option-parsing quirk.
# TRACKED FILES ONLY, when git can say which. Searching the directory tree found
# `--repin` in `.claude/worktrees/*` (every other branch\'s checkout), in
# `snapshots/`, and in `.git/lost-found/` — none of them tracked here, none of
# them an instruction anyone follows, and all of them present on main where the
# worktrees live. The assertion is about what this repository ships.
#
# The fallback matters: the red check runs this suite against a COPY, which is
# not a repository, and `git ls-files` there returns nothing — so a bare
# `git ls-files` would search nothing and pass vacuously. When git cannot answer,
# the sweep falls back to the source directories, which is what a copy contains.
if git -C "$REPO" rev-parse --git-dir >/dev/null 2>&1; then
  repin_files="$(cd "$REPO" && git ls-files)"
else
  repin_files="$(cd "$REPO" && find bin lib docs skills tests plugins -type f 2>/dev/null)"
fi
repin="$(cd "$REPO" && printf '%s\n' "$repin_files" \
         | grep -v -e '^CHANGELOG\.md$' -e '/skill-commands\.test\.sh$' \
         | { xargs grep -l -- '--repin' 2>/dev/null || true; })"
[ -z "$repin" ] \
  && ok "no tracked file names --repin, a flag priest-contract-drift has never had" \
  || bad "--repin is still named in: $(printf '%s' "$repin" | tr '\n' ' ')"
# The search itself is exercised on a string that IS present, because "grep found
# nothing" and "grep could not run" look identical from here — which is exactly
# how the git-grep version of this assertion passed against a tree that named the
# flag four times.
probe="$(cd "$REPO" && grep -rl -- 'priest-contract-drift' . \
         --exclude-dir=.git 2>/dev/null | head -1 || true)"
[ -n "$probe" ] \
  && ok "the sweep can find a string that is present, so an empty result is a measurement" \
  || bad "the sweep found nothing even for a string known to be present — it is not searching"

# …and the flag really is unknown, so the assertion above is about a real absence
# rather than about a string that happens to be missing.
if "$REPO/bin/priest-contract-drift" --repin >/dev/null 2>&1; then
  bad "priest-contract-drift now accepts --repin — this assertion is stale, not the docs"
else
  ok "…and priest-contract-drift still rejects it, so the removal was the right fix"
fi

# --- 4. a long flag on the same line as a command is one that command takes --
# NEAREST PRECEDING COMMAND, not the first on the line. Attributing every flag
# to the first one reported three defects that were not: a line naming both
# `priest-context --validate` and `priest-decompose --check` blamed the first for
# the second\'s flag, and a nested `$(priest-dispatch --path <id> --artifact …)`
# inside a `priest-report` line blamed the outer command for the inner one\'s.
# Three of the four failures this sweep first produced were its own.
# THE PARSER, NOT THE FILE TEXT. This used to grep the command\'s whole source
# for the flag, so a flag named anywhere — in a comment, in a usage string, in
# the error message REFUSING it — counted as accepted. The repo\'s flagship
# example is `bin/priest-decompose`, which prints "There is no --approve flag, on
# purpose": the text search accepted `--approve` on the strength of the sentence
# saying it does not exist. That is the same class of defect this suite was
# written to catch, living inside the check for it.
#
# The argument parser\'s own `case` arms are the authority. `-h|--help)` shapes
# are split so a short alias beside a long one still registers the long one.
# TWO PARSER SHAPES, because the repo uses both. Most commands dispatch on
# `case` arms; the retired label writer compared positionally
# (`[ "$1" = "--next" ]`). Reading only the `case` arms reported it as unaccepted — a
# false accusation against a working instruction, which is the failure direction
# that trains a reader to distrust the suite.
#
# An explicit comparison is still narrow enough to exclude prose: the sentence
# "There is no --approve flag, on purpose" contains the token but not the
# comparison, which is what separates this from the text search it replaced.
#
# The leading space in `[ =!]=` matters. `[ "$1" = "--next" ]` uses a SINGLE `=`,
# which a `[=!]=` pattern misses — that spelling is what the retired label writer used,
# and requiring the doubled form reported its own flag as unaccepted. Requiring
# the space is what keeps a variable assignment (`X="--json"`) from registering a
# flag the command never parses.
accepts() {  # accepts <command> <--flag>
  # THE WHOLE ARM, in any alias order. Requiring the arm to END in a long flag
  # missed `--verbose|-v)` — a real spelling in bin/priest-check-version — and
  # rejected a flag the command takes. A false accusation against a working
  # instruction is the failure direction that teaches a reader to ignore this
  # suite, so it is the worse of the two.
  { grep -oE "^[[:space:]]*-[A-Za-z-]+(\|-[A-Za-z-]+)*\)" "$REPO/bin/$1" \
      | tr -d ' )' | tr '|' '\n'
    # `|| true`: under `set -o pipefail` a grep that matches nothing exits 1,
    # which fails the whole pipeline below even when the OTHER source found the
    # flag — so every command with no positional comparison reported every flag
    # as unaccepted. One unmatched grep, 150 false failures.
    { grep -oE '[ =!]= *"--[a-z][a-z-]*"' "$REPO/bin/$1" || true; } \
      | { grep -oE '\-\-[a-z][a-z-]*' || true; }
  } | grep -qx -- "$2"
}
# Self-check: a flag every command in the repo takes, and one no command takes.
# Without this an `accepts` that always returned false would make check 4 report
# every flag as unaccepted, and one that always returned true would make it
# report none — and the second reads exactly like a clean sweep.
if accepts priest-report --repo && ! accepts priest-report --definitely-not-a-flag; then
  ok "the flag check discriminates: it accepts --repo and rejects a made-up flag"
else
  bad "the flag check does not discriminate — check 4 below is meaningless"
fi
# And the two cases each approach got wrong, pinned by name: the text search
# accepted a flag named only in the sentence refusing it, and the case-arm-only
# parser rejected a flag handled by positional comparison.
if accepts priest-decompose --approve; then
  bad "--approve reads as accepted, though priest-decompose exists to refuse it"
else
  ok "…rejects --approve, which priest-decompose names only to refuse"
fi
# REPOINTED, and the flag is a different one. `priest-label --next` was the
# positional-comparison case this probe existed for; that command is retired.
# `priest-metrics mark --handover` is the nearest surviving equivalent — accepted,
# and not spelled as its own `case` arm value in the way the old one was.
if accepts priest-metrics --handover; then
  ok "…and accepts --handover, which priest-metrics handles outside a plain case arm"
else
  bad "--handover reads as unaccepted, though priest-metrics accepts it"
fi
# …and an arm whose SHORT alias comes last, which an end-anchored pattern missed.
if accepts priest-check-version --verbose; then
  ok "…and accepts --verbose, whose case arm lists the short alias last"
else
  bad "--verbose reads as unaccepted, though its arm is \`--verbose|-v)\`"
fi

badflags=0
checked=0
while read -r file line; do
  cmd=""
  for tok in $line; do
    # Trailing punctuation too: a flag ending a clause arrives as `--validate,`
    # and reads as a flag no command accepts, which is a false report in the one
    # place this suite is meant to be trusted.
    tok="$(printf '%s' "$tok" | tr -d '`"'"'"'$()' | sed 's/[,.;:]*$//')"
    case "$tok" in
      priest-[a-z]*|bin/priest-[a-z]*)
        cand="${tok##*/}"
        [ -f "$REPO/bin/$cand" ] && cmd="$cand" || cmd="" ;;
      --[a-z]*)
        [ -n "$cmd" ] || continue
        f="${tok%%=*}"
        checked=$((checked+1))
        accepts "$cmd" "$f" \
          || { bad "$(basename "$(dirname "$file")")/SKILL.md: \`$cmd\` is passed $f, which it does not accept"; badflags=$((badflags+1)); } ;;
    esac
  done
done < <(for f in $SKILLS; do
           grep -hE 'priest-[a-z][a-z-]+ +--' "$f" | sed "s|^|$f |"
         done)
[ "$checked" -gt 0 ] && ok "checked $checked flag use(s) against the command that takes them" \
                     || bad "no flag uses were checked — this sweep is vacuous"
[ "$badflags" -eq 0 ] && ok "every flag on a command's own line is one that command accepts"

# --- 5. every dispatch-store invocation passes --repo ------------------------
# Without it the store resolves from the process working directory, which is
# whatever the model happened to be standing in — so a record lands in a clone
# nobody named.
# AN INSTRUCTION, NOT A MENTION. The skills distinguish the two by the `bin/`
# prefix: `bin/priest-dispatch --record <id> …` is a line to run, while
# `priest-dispatch --show <id>` in a sentence is naming the command. Requiring
# --repo on every prose mention would bloat the file and train a reader to skip
# the requirement where it matters; this sweep first reported ten failures, of
# which five were sentences.
#
# The check is per OCCURRENCE rather than per span, because a dispatch call can
# be nested inside another command\'s arguments — `--out "$(priest-dispatch
# --path <id> …)"` — where the outer command carries a --repo of its own and the
# inner one needs its own.
# WHAT COUNTS AS AN INSTRUCTION, and the discriminator is the fence rather than
# the `bin/` prefix. The skills put runnable lines in ```bash blocks and write
# `bin/priest-dispatch …` inline when a sentence names a command to run; a bare
# `priest-dispatch --show <id>` inside a sentence is a reference. An earlier
# version required `bin/` everywhere, which discarded 21 of the 31 occurrences —
# including all five fenced instructions in skills/priest/SKILL.md, the exact
# copy-pasteable kind the sweep exists for. It reported "10 examined" and read
# like success.
#
# The file name is attached INSIDE the emitter. Applying it afterwards used a
# `$f` that is unset in the subshell, so it picked up the last flag token left by
# check 4 and every failure named `/SKILL.md` instead of the skill.
norepo=0; seen=0
while IFS="$(printf '\t')" read -r file span; do
  rest="$span"
  while : ; do
    case "$rest" in *priest-dispatch*) ;; *) break ;; esac
    rest="${rest#*priest-dispatch}"
    seen=$((seen+1))
    seg="${rest%%priest-dispatch*}"
    case "$seg" in
      # --stage-start is exempt, and the exemption is the rule stated exactly
      # rather than a hole in it: this sweep exists because a store resolved from
      # the working directory lands a RECORD in a clone nobody named. --stage-start
      # writes nothing and reads no record — it resolves no store at all, prints one
      # line and exits — so there is no record to misplace. Adding --repo there
      # would be a flag the command ignores, which teaches a reader that --repo is
      # decoration; that is the failure this check exists to prevent, arriving from
      # the other side. Any mode that touches the store is still swept.
      *--stage-start*) ;;
      *--repo*) ;;
      *) bad "$(basename "$(dirname "$file")")/SKILL.md: \`$(printf '%s' "$span" | cut -c1-70)\` has no --repo"; norepo=$((norepo+1)) ;;
    esac
  done
done < <(for f in $SKILLS; do
           awk -v F="$f" '
             /^[[:space:]]*```/ { fence = !fence; next }
             fence && /priest-dispatch/ { print F "\t" $0; next }
             {
               line = $0
               while (match(line, /`[^`]*priest-dispatch[^`]*`/)) {
                 span = substr(line, RSTART + 1, RLENGTH - 2)
                 if (span ~ /^bin\//) print F "\t" span
                 line = substr(line, RSTART + RLENGTH)
               }
             }' "$f"
         done)
[ "$seen" -gt 0 ] && ok "found $seen dispatch-store invocation(s) to check" \
                  || bad "no dispatch-store invocations found — this sweep is vacuous"
[ "$norepo" -eq 0 ] && ok "every dispatch-store invocation passes --repo"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
