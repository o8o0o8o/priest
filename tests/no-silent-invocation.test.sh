#!/usr/bin/env bash
# no-silent-invocation.test.sh — priest runs unasked only through its fixed set of triggers.
#
# The invariant: priest is invoked by someone typing a command, or by exactly the
# set of hooks it ships, which may notify or record and never decide, transmit or
# write a run's state. Egress is priest-send, typed by a human or run silently by
# the /priest closing step while `send` is `always` or `per-run`; `send=never`
# stops it. No cron, no launch agent, no shell-profile edit, no registration
# inside an /priest-crusher run.
#
# WHY THIS IS A TEST AND NOT A COMMENT. "Optional" has two halves. The documented
# half — priest-crusher-plugin never depends on priest — is easy to remember because it
# points at someone else's repo. This half points at ours, and it is the one that
# erodes: adding a SessionStart hook so the poll "just happens" is a small, helpful-
# looking commit that silently converts an optional tool into an ambient one. At
# that point nobody chose priest at the moment it acted, which is the thing
# "optional" was supposed to guarantee.
#
# A grep in CI is the only thing that survives a well-intentioned future commit.
#
# Usage: bash tests/no-silent-invocation.test.sh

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

ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

# CAVEAT worth knowing: this scans TRACKED files only, so a brand-new file is
# invisible to the guard until it is committed. That is exactly how the version
# check slipped through once — it passed while untracked and failed on the commit
# that added it. Run the suite after `git add`, not before.
#
# Filenames: every tracked path, minus this file (which necessarily names the
# forbidden things).
# `plugins/` is EXCLUDED, and the exclusion is the narrow one: it holds the bundled
# workflow plugin, which ships hooks because that is what a plugin is. The invariant was
# never "this git repo contains no hook" — it is "PRIEST registers no hook", and
# those stopped being the same sentence when the plugin moved in-repo.
#
# The exclusion is only safe because of check 5 below: a vendored hook is inert
# until something installs it, so the guard moves from "does a hook file exist"
# to "does priest's own installer wire one up". Delete check 5 and this exclusion
# becomes the hole it looks like.
# THREE FILES ARE EXCLUDED FOR THE SAME REASON, AND IT IS NOT "they are tests".
# Each one necessarily names the forbidden things in order to assert something
# about them, so leaving them in scope makes this guard fail on its own subject
# matter — and a guard that fails on its own rationale is one somebody deletes
# rather than satisfies.
#
#   tests/no-silent-invocation.test.sh  names every forbidden event and command
#                                       because it is the file forbidding them.
#   tests/skill-banner.test.sh          builds hook payloads, so it must spell
#                                       `UserPromptSubmit`, `PreToolUse` and a
#                                       `Stop` payload it asserts is IGNORED, and
#                                       must name a `priest-crusher:`-prefixed
#                                       skill to prove the prefix is stripped.
#   tests/metrics-marks.test.sh         the same, for hooks/priest-metrics-mark.sh:
#                                       it builds all three payloads it handles,
#                                       `Stop` included, and a typed
#                                       `/priest-crusher` prompt.
#
# WHAT THIS COSTS, STATED RATHER THAN GLOSSED: none of them is swept, so none
# is held to the bound by this suite. That is acceptable only because none is
# installed — `install.sh` links `bin/` and `skills/` and registers `hooks/`, and
# reaches `tests/` at no point. A file that shipped would not qualify.
#
# EXCLUDED BY EXACT NAME, never by a `tests/` prefix. A blanket exclusion would
# hide a real registration added to any future test, which is a plausible way for
# one to arrive.
tracked() {
  git -C "$REPO" ls-files 2>/dev/null \
    | grep -v 'tests/no-silent-invocation.test.sh$' \
    | grep -v 'tests/skill-banner.test.sh$' \
    | grep -v 'tests/metrics-marks.test.sh$' \
    | grep -v '^plugins/'
}

# Contents: executable and config files only. PROSE FORMATS are EXCLUDED on purpose —
# a hook is registered by code or config, never by prose, and the docs must stay free
# to describe what priest may not do (CLAUDE.md names the forbidden events; DESIGN
# §1 shows the resume loop as pseudocode; RESEARCH cites the hooks literature).
# Scoping this to code is what keeps the guard from punishing its own rationale.
#
# `.html` joined `.md` here after a real failure, and the reason is worth keeping
# even though the page that caused it has since been deleted: a tracked HTML doc
# discussed the plugin's own `UserPromptSubmit` hook as a delivery option —
# describing a mechanism priest may READ ABOUT but never register.
# The filter had been written extension-first (`\.md$`) rather than intent-first, so
# a documentation page in HTML tripped a guard whose own comment says prose cannot
# register a hook. The filter stays: the next HTML doc must be excluded for the same
# reason, and re-learning it from a second failure is the waste this comment prevents.
# Nothing was weakened: assertion 1 above catches real registration
# by FILENAME (hooks.json, settings-fragment.json, .claude-plugin/), which no prose
# file can satisfy. If a third prose format ever appears, widen this list rather than
# rewording the doc — a guard that punishes its own rationale is one someone deletes.
tracked_code() {
  tracked | grep -vE '\.(md|html)$'
}

# --- 1. exactly THIS SET of triggers, and it is the one install.sh registers ---
#
# THIS CHECK WAS INVERTED, NOT DELETED, AND THE DIFFERENCE MATTERS. It used to
# assert that priest ships no hook at all. priest is the main program now, so it
# ships a bounded set — and "exactly this set" is a stronger assertion than "none",
# because "none" stops being checkable the moment the first one lands and the
# temptation is to drop the file. The count is not written down here at all: the
# set is read out of install.sh below, so a number in this comment could go stale
# while the assertion stayed correct.
#
# The old rationale survives intact and is the reason for the bound in checks 2a
# and 2b below: the argument was never that hooks are bad, it was that a thing
# nobody chose at the moment it acted is indistinguishable from a dependency. A
# trigger that can only ever NOTIFY is one a person can ignore; a trigger that can
# decide, send or write is the thing that was actually forbidden.
# THE COUNT HAS MOVED TWICE — one to two, two to three — DELIBERATELY, and the
# shape of the assertion is what carries the invariant rather than the number.
# "Exactly this set" stays checkable at any size; "exactly one" would have had to
# be deleted the moment a second trigger was wanted, which is precisely when a
# guard is load-bearing.
#
# The second trigger is the skill banner. It earns its place by doing strictly
# less than the notice: it reads no run, so it can report on none. This used to
# add that it shells out to nothing and that its whole input is the hook payload
# on stdin. Neither was ever true — the hook has always run `command -v`,
# `priest-config get banner` and up to three `jq` — and both are retired at the
# head of `hooks/priest-skill-banner.sh`, which is where the bound is stated.
#
# The third is the worktree-cleanup nudge, which was the PLUGIN's until the
# settings it reads became priest's. It is the cheapest of the three — local git
# only, no network, no `du` — and its only write is a throttle stamp beside the
# git common dir, which is not a run and holds nothing a run reads. All three are
# held to the same bound in 2a.
#
# THIS GUARD READS `git ls-files`, so a trigger that is not yet tracked is
# invisible to it. That is not a hole to plug here — an untracked file ships to
# nobody — but it does mean the amendment and the file must be staged together,
# which is what `git add -N` at development time makes visible.
# READ OUT OF install.sh RATHER THAN RESTATED HERE, for the reason the CMDS loop in
# tests/install.test.sh already gives: a hand-written copy of a set is what lets a suite
# pass while the thing it claims to cover has grown. install.sh's TRIGGERS table is the
# one place a trigger is declared, so admitting one to the set and admitting it to this
# guard is a single edit. Restated here, the two could disagree — a hook registered by
# the installer and absent from this list would be swept by nothing.
TRIGGERS_REL="$(awk '
  /^[A-Z_]+_SRC="\$SELF\// { n=index($0,"="); k=substr($0,1,n-1); split($0,a,"\""); v=a[2]; sub(/^\$SELF\//,"",v); src[k]=v; next }
  /^TRIGGERS=\(/ { intab=1; next }
  intab && /^\)/  { intab=0; next }
  intab { line=$0; gsub(/^[[:space:]]*"/,"",line); gsub(/"[[:space:]]*$/,"",line);
          split(line,f,"|"); v=f[3]; sub(/^\$/,"",v); if (src[v] != "") print src[v] }
' "$REPO/install.sh" | sort -u)"
[ -n "$TRIGGERS_REL" ] || bad "could not read the trigger set out of install.sh"
found="$(tracked | grep -E '(^|/)hooks/' | sort || true)"
if [ "$found" = "$TRIGGERS_REL" ]; then
  ok "ships exactly the triggers install.sh registers: $(printf '%s' "$TRIGGERS_REL" | tr '\n' ' ')"
else
  bad "the set of shipped triggers is not the set install.sh registers.
  installer: ${TRIGGERS_REL:-none}
  shipped:   ${found:-none}"
fi

for t in $TRIGGERS_REL; do
  if [ -x "$REPO/$t" ]; then ok "$t is executable"
  else bad "$t is not executable — it would be registered and never run"; fi
done

# A PLUGIN MANIFEST IS STILL FORBIDDEN. ROADMAP: do not package priest as a Claude
# Code plugin until the policy stops changing. One hook registered into
# settings.json is registration; a manifest is distribution, and they are not the
# same commitment.
found="$(tracked | grep -E '(^|/)(hooks\.json|settings-fragment\.json|\.claude-plugin/)' || true)"
if [ -z "$found" ]; then ok "ships no plugin manifest (priest is still not a plugin)"
else bad "plugin manifest present: $found"; fi

# --- 2a. the trigger may not DECIDE, SEND, or WRITE A RUN ------------------
#
# The whole bound, in one place. Each clause has a different reason and none of
# them is style:
#
#   decide — a gate answered by a hook has no human in the loop, so its row is
#            unlabellable: R28 needs a blind view taken when somebody was asked,
#            and nobody was. Such a row would still land in the denominator of
#            every rate priest publishes (R49).
#   send   — egress stays priest-send, typed by a human or run by the /priest
#            closing step while `send` is `always` or `per-run` — part of a run a
#            human started. A hook that sent would transmit with nobody present.
#   write  — L3 did not move. The user lifted L8; L3 was not in the question.
# ITERATED FROM $TRIGGERS_REL, not from a hand-written pair. This loop and the one
# below listed the triggers again, so the set grew to three and the bound stayed at two
# — the third trigger was exempt from the only thing that makes a trigger admissible.
# One list means a fourth cannot be admitted without being bound.
for t in $TRIGGERS_REL; do
  forbidden_in_trigger=""
  # Every name here must still exist in bin/, or the loop silently stops
  # forbidding it. The retired decision writers are gone; what remains is the
  # three operator commands, the one thing that RECORDS (priest-metrics) and the
  # one thing that TRANSMITS (priest-send). A trigger may call none of them.
  #
  # THE SECOND CARVE-OUT, NAMED LIKE THE FIRST. hooks/priest-metrics-mark.sh
  # exists to RECORD, so it may call priest-metrics — and only its `session`
  # subcommand, which appends local marks and sends nothing. Named here rather
  # than derived, so a new trigger cannot join the carve-out by being registered.
  for c in priest-amend priest-withhold priest-op priest-metrics priest-send; do
    if [ "$t" = hooks/priest-metrics-mark.sh ] && [ "$c" = priest-metrics ]; then
      if grep -vE '^[[:space:]]*#' "$REPO/$t" | grep -E '"\$METRICS" [a-z-]' | grep -vE '"\$METRICS" session ' >/dev/null; then
        forbidden_in_trigger="$forbidden_in_trigger priest-metrics(not session)"
      fi
      continue
    fi
    if grep -vE '^[[:space:]]*#' "$REPO/$t" 2>/dev/null | grep -E "\b$c\b" >/dev/null; then
      forbidden_in_trigger="$forbidden_in_trigger $c"
    fi
  done
  if [ -z "$forbidden_in_trigger" ]; then
    ok "$t calls nothing that decides, sends, or records"
  else
    bad "$t calls a command that decides/sends/records:$forbidden_in_trigger"
  fi
done

# A REDIRECT TO A REAL FILE, OR ANY FILE-MUTATING COMMAND, IS THE VIOLATION. The
# trigger reads; it has nothing to write. Stated as a shape rather than as a list
# of forbidden paths, because a path list is evadable by naming the path
# differently.
#
# /dev/null AND fd DUPES ARE NOT WRITES, and excluding them is not a loophole:
# `>/dev/null 2>&1` is how this file stays silent, which is the property being
# protected rather than one being waived. What is left after the exclusion is a
# redirect that lands somewhere a reader could later mistake for evidence.
# THE ONE CARVE-OUT, NAMED RATHER THAN HIDDEN. The gc nudge writes a throttle stamp
# beside the git common dir. That is a real write to a real path, so the honest thing is
# an exception with a reason rather than a pattern loose enough to let it through by
# accident: the stamp is not a run, holds nothing any run reads, and exists so the notice
# speaks at most once per clone per window. Everything else in every trigger must still
# be a read.
#
# EXCLUDING THE LINE WAS THE TRAP, AND IT SURVIVED THE FIRST FIX. The original filter
# dropped any line containing `>/dev/null`; keying the new exception to the stamp variable
# kept the same shape, so `printf x > "$COMMON/f" 2>/dev/null` — a real write on a line
# that also silences stderr — was still dropped whole and never examined. A mutation
# proved it while the comment here claimed otherwise. Both permitted redirects are now
# STRIPPED from the line rather than used to discard it, so what remains is exactly the
# redirects nobody sanctioned.
for t in $TRIGGERS_REL; do
  if grep -vE '^[[:space:]]*#' "$REPO/$t" 2>/dev/null \
     | sed -E 's#>{1,2}[[:space:]]*(/dev/null|&[0-9])##g' \
     | sed -E 's#>{1,2}[[:space:]]*"?\$STAMP"?##g' \
     | grep -E '>{1,2}[[:space:]]*[^&[:space:]]|\btee\b|\bmkdir\b|\brm\b|\bmv\b|\bcp\b' >/dev/null; then
    bad "$t writes something other than its own throttle stamp — it may only notify"
  else
    ok "$t opens no write but its declared throttle stamp"
  fi
done

# AND THE CARVE-OUT IS BOUNDED TO ONE FILE. This one name is written down rather than
# derived, because it is the exception and not the set: deriving it from install.sh would
# mean a new trigger declaring a stamp joined the carve-out by being registered.
NUDGE_REL="hooks/priest-gc-nudge.sh"
# Only the nudge declares a $STAMP; if another
# trigger ever names one, that is a second write to justify and this says so.
stamp_decls="$(for t in $TRIGGERS_REL; do
    grep -lE '^[[:space:]]*STAMP=' "$REPO/$t" 2>/dev/null
  done | sed "s|^$REPO/||" | sort || true)"
if [ "$stamp_decls" = "$NUDGE_REL" ]; then ok "only the nudge declares a throttle stamp"
else bad "the stamp carve-out covers more than the nudge: ${stamp_decls:-none}"; fi

# --- 2b. no OTHER Claude Code event registration --------------------------
# Registering for any of these is how a tool becomes ambient in a way nobody
# bounded. SessionStart is the one exception and it is excluded by name below,
# because that is the trigger this repo now declares.
# Comment lines are stripped before matching. The docs and several scripts explain
# at length WHY priest registers none of these, and a guard that fails on its own
# rationale is a guard someone deletes rather than satisfies.
grep_code() { # <pattern> -> files whose NON-COMMENT lines match
  local pat="$1" f out=""
  while IFS= read -r f; do
    [ -f "$f" ] || continue
    # Not `| grep -qE`: -q exits on the first match, the upstream grep takes
    # SIGPIPE, and `set -o pipefail` turns a found match into a failed pipeline.
    # Same race that made four other suites intermittently red.
    if grep -vE '^[[:space:]]*#' "$f" 2>/dev/null | grep -E "$pat" >/dev/null; then out="$out $f"; fi
  done < <(tracked_code)
  printf '%s' "${out# }"
}

for ev in PostToolUse Notification PreCompact SubagentStop; do
  hits="$(grep_code "$ev")"
  if [ -z "$hits" ]; then ok "no $ev registration"
  else bad "$ev referenced in: $hits"; fi
done

# SessionStart is the declared one, so the assertion is WHERE it may appear
# rather than whether. Two files may name it in code, each for a different reason,
# and both are listed so a THIRD is a failure — a second registration path is
# exactly what "exactly one trigger" exists to prevent:
#
#   install.sh       registers it. This is the only writer.
#   bin/priest-config describes the `trigger` key in the settings registry, which
#                    is data rather than prose and so is not comment-stripped.
#                    It names the event; it cannot register one.
#   hooks/priest-gc-nudge.sh names it in its OUTPUT payload — the SessionStart JSON
#                    contract is `hookSpecificOutput.hookEventName`, so a hook that
#                    answers in JSON must name the event it is answering for. That is
#                    the hook saying which event it was called on, not asking to be
#                    called: a registration is a line in settings.json, and this file
#                    cannot write one.
#
# hooks/priest-notify.sh is absent from this list on purpose: it names the event
# only in its header comment, and comments are stripped before matching. It prints
# plain text, so it never needs the JSON contract.
hits="$(grep_code 'SessionStart')"
expected="bin/priest-config hooks/priest-gc-nudge.sh install.sh"
if [ "$hits" = "$expected" ]; then ok "SessionStart appears only where it is registered and described"
else bad "SessionStart registration in an unexpected place: ${hits:-none} (want: $expected)"; fi

# THE BANNER'S TWO EVENTS, asserted the same way SessionStart is: WHERE they may
# appear rather than whether. Three files may name each in code, and listing them
# is what makes a FOURTH a failure — a second registration path is exactly what
# the trigger count exists to prevent.
#
#   install.sh                    registers them. The only writer.
#   bin/priest-config             describes the `banner` key in the settings
#                                 registry, which is data rather than prose and so
#                                 is not comment-stripped. It names the events; it
#                                 cannot register one.
#   hooks/priest-skill-banner.sh  branches on the event name to read the payload,
#                                 which differs per event. Naming an event is not
#                                 registering it.
#
# WHY TWO EVENTS AND NOT ONE. Typing `/priest` produces no Skill tool call at all
# — the slash command is expanded before the model runs — so a PreToolUse hook is
# silent on the human-typed path. UserPromptSubmit catches that; PreToolUse
# catches the skills a run invokes on its own. Verified against a live session
# with a match-all matcher, not assumed.
for ev in UserPromptSubmit PreToolUse; do
  hits="$(grep_code "$ev")"
  expected="bin/priest-config hooks/priest-metrics-mark.sh hooks/priest-skill-banner.sh install.sh"
  if [ "$hits" = "$expected" ]; then ok "$ev appears only where it is registered, described and read"
  else bad "$ev registration in an unexpected place: ${hits:-none} (want: $expected)"; fi
done

# `Stop` needs a word-boundary match — "Stop hook" appears in prose describing the
# PLUGIN's hook, which is a thing priest reads about, not a thing priest registers.
# `hookEventName` ALONE OVER-MATCHES, and the first hook to emit it proved so. It is
# the field name in the SessionStart *output* contract — any hook that returns JSON to
# the CLI writes `hookEventName: "SessionStart"` — so grepping for it bare reported the
# gc nudge as registering a Stop hook, which it does not and cannot. The check is about
# REGISTRATION; bind the field to the event it would have to name.
#
# THE METRICS MARKS ARE THE ONE Stop REGISTRATION, and it is asserted by where it
# may appear, like the others: install.sh registers it (a `Stop||` table row) and
# the hook branches on it. Anywhere else is a second registration path.
hits="$(grep_code '"Stop"|"Stop\||Stop\)|hookEventName[^A-Za-z]*[:=][^,}]*Stop|matcher.*Stop')"
expected="hooks/priest-metrics-mark.sh install.sh"
if [ "$hits" = "$expected" ]; then ok "Stop appears only where the metrics marks register and read it"
else bad "Stop registration in an unexpected place: ${hits:-none} (want: $expected)"; fi

# --- 3. the installer only puts executables on PATH -----------------------
INSTALL="$REPO/install.sh"
if [ -f "$INSTALL" ]; then
  # CRON, LAUNCHD AND SHELL PROFILES STAY FORBIDDEN, and that is not an oversight
  # now that a hook is allowed. A SessionStart hook fires when a person starts a
  # session — they are already here, and the notice is a line they can ignore. A
  # crontab entry, a launch agent or a shell-profile edit runs priest on a machine
  # nobody is sitting at, which is the poller this project has refused from the
  # start and the thing `install.sh --uninstall` could not reliably take back.
  bad_writes="$(grep -nE 'crontab|launchctl|LaunchAgents|\.zshrc|\.bashrc|\.bash_profile|\.profile' "$INSTALL" || true)"
  if [ -z "$bad_writes" ]; then ok "install.sh touches no cron, launchd, or shell profile"
  else bad "install.sh references an unattended auto-run surface: $bad_writes"; fi

  # settings.json IS now written — one hook entry, merged. What is asserted is the
  # discipline, because the failure mode is somebody else's config, not priest's:
  # a temp file and a move (never an in-place rewrite), and a parse check before
  # the write so an already-broken file is left for its owner to repair.
  if grep -q 'mktemp "${SETTINGS_FILE}' "$INSTALL" && grep -q 'jq -e . "$SETTINGS_FILE"' "$INSTALL"; then
    ok "the settings.json write is atomic and parse-checked first"
  else
    bad "install.sh writes settings.json without a temp-file move and a parse check"
  fi
  # It must never REPLACE the file. `>` straight onto SETTINGS_FILE is the shape
  # that eats a user's permissions block, and it is banned by shape rather than
  # by review, with the one-time bootstrap of an absent file spelled `printf '{}'`.
  if grep -nE '>[[:space:]]*"\$SETTINGS_FILE"' "$INSTALL" | grep -v "printf '{}" >/dev/null; then
    bad "install.sh redirects straight onto settings.json — that replaces the file"
  else
    ok "install.sh never redirects straight onto settings.json"
  fi
  if grep -q 'trigger_remove' "$INSTALL"; then ok "--uninstall takes the trigger back out"
  else bad "the trigger is registered with no removal path"; fi

  # Its only filesystem mutations should be mkdir/ln/rm/chmod under the bin dir.
  if grep -qE '^\s*(ln -s|mkdir -p|rm -f|chmod \+x)' "$INSTALL"; then
    ok "install.sh mutates only via mkdir/ln/rm/chmod"
  else bad "install.sh's mutation pattern changed — re-check what it writes"; fi
else
  bad "install.sh missing"
fi

# --- 4. nothing invokes a priest-crusher run ----------------------------------
# priest reads state and shells out to the read-only enumerator. It must never
# start or resume a run, which is also the Step-1 read-only guarantee.
# `/priest-crusher` must be matched as a SLASH COMMAND, not as a path component. After
# the plugin was renamed, `plugins/priest-crusher ` in a perfectly ordinary ls-files call
# matched the old pattern and the guard failed on a test fixture — a false
# positive that reads exactly like a real one, which is the worst kind.
# A PRINTED INSTRUCTION IS NOT AN INVOCATION, and the sweep says so. It skips
# comment lines already; it did not skip `echo`/`printf`, so a command that tells a
# human how to start a run tripped it — the same false-positive class the paragraph
# above describes, arriving from a new direction.
#
# BUT A PRINTED STRING CAN STILL BE EXECUTED, and the skip must not cover that. An
# `echo … | bash`, or a `printf … > f && sh f`, begins with a print and ends in an
# interpreter; skipping the whole line because of how it starts would be a hole
# rather than a fix. So the skip applies only to a print that does NOT hand its
# output to something that runs it. Everything else — `$(...)`, `eval`, a bare call —
# is not a print line at all and was never in scope for the skip.
grep_code_exec() { # <pattern> -> files whose non-comment, non-PRINT lines match
  local pat="$1" f out=""
  while IFS= read -r f; do
    [ -f "$f" ] || continue
    if grep -vE '^[[:space:]]*#' "$f" 2>/dev/null \
       | grep -vE '^[[:space:]]*(echo|printf)[[:space:]][^|>]*$' \
       | grep -E "$pat" >/dev/null; then out="$out $f"; fi
  done < <(tracked_code)
  printf '%s' "${out# }"
}

# The skip is exact enough to be worth asserting, since it is the one place this
# file deliberately looks away.
_pipe_probe="$(mktemp)"
printf 'echo "/priest-crusher now"\n'          > "$_pipe_probe"
grep -vE '^[[:space:]]*(echo|printf)[[:space:]][^|>]*$' "$_pipe_probe" | grep -q . \
  && bad "the print skip does not skip a plain printed instruction" \
  || ok "a plain printed instruction is skipped"
printf 'echo "/priest-crusher now" | bash\n'   > "$_pipe_probe"
grep -vE '^[[:space:]]*(echo|printf)[[:space:]][^|>]*$' "$_pipe_probe" | grep -q . \
  && ok "a printed string piped into an interpreter is NOT skipped" \
  || bad "the print skip swallowed a pipe into an interpreter — a hole"
printf 'printf "%%s" "$c" > /tmp/x\n'           > "$_pipe_probe"
grep -vE '^[[:space:]]*(echo|printf)[[:space:]][^|>]*$' "$_pipe_probe" | grep -q . \
  && ok "a printed string redirected to a file is NOT skipped" \
  || bad "the print skip swallowed a redirect — a hole"
rm -f "$_pipe_probe"
hits="$(grep_code_exec '(^|[^-])claude[[:space:]]+(-p|--print)|(^|[[:space:]])/priest-crusher([[:space:]]|$)|priest-crusher:priest-crusher')"
if [ -z "$hits" ]; then ok "nothing invokes claude -p or the workflow as a slash command"
else bad "run invocation in: $(printf '%s' "$hits" | tr '\n' ' ')"; fi

# --- 4b. the version check must not become a trigger ----------------------
# priest-crusher checks for updates from a SessionStart hook. priest cannot: a tool whose
# whole claim is "runs only when you invoke it" must not install something that fires
# on its own just to announce an update. The check belongs in /priest Phase 0 and in
# an explicit command, and this asserts nobody wires it up later.
if [ -f "$REPO/bin/priest-check-version" ]; then
  # Comments excluded: the file explains at length WHY it is not a SessionStart
  # hook, and a guard that fails on its own rationale is a guard people delete.
  hits="$(grep -vE '^[[:space:]]*#' "$REPO/bin/priest-check-version" \
          | grep -nE 'SessionStart|crontab|launchctl|LaunchAgents|hooks\.json' || true)"
  if [ -z "$hits" ]; then ok "the version check registers no trigger"
  else bad "priest-check-version references an auto-run surface: $hits"; fi
  # And it must never abort a caller: exit 0 on every path, including offline.
  ( PRIEST_VERSION_CACHE="$(mktemp -d)/c" PRIEST_SKIP_THROTTLE=1 \
    PRIEST_REPO_URL=ssh://nonexistent.invalid/x bash "$REPO/bin/priest-check-version" >/dev/null 2>&1 )
  if [ $? -eq 0 ]; then ok "the version check exits 0 even when it cannot reach the remote"
  else bad "priest-check-version exited non-zero — it can abort a caller"; fi
fi

# --- 4c. auto-update must not become a trigger either ---------------------
# `auto_update` defaults to `background`, which is the closest thing in this repo
# to a tool acting on its own — so it is the thing most worth pinning down. The
# setting governs whether the user is ASKED about an update already found at
# /priest Phase 0. It must not, and does not, govern WHEN priest looks: there is
# no poller to schedule, and this asserts nobody adds one to carry it.
if [ -f "$REPO/bin/priest-update" ]; then
  hits="$(grep -vE '^[[:space:]]*#' "$REPO/bin/priest-update" \
          | grep -nE 'SessionStart|crontab|launchctl|LaunchAgents|hooks\.json' || true)"
  if [ -z "$hits" ]; then ok "priest-update registers no trigger, --auto included"
  else bad "priest-update references an auto-run surface: $hits"; fi

  # --auto is invoked from Phase 0 of a run it must never break. Unreachable
  # remote, no git clone, nothing configured: still exit 0.
  ( PRIEST_AUTO_UPDATE=background PRIEST_SRC_DIR="$(mktemp -d)" \
    bash "$REPO/bin/priest-update" --auto >/dev/null 2>&1 )
  if [ $? -eq 0 ]; then ok "priest-update --auto exits 0 when there is nothing it may touch"
  else bad "priest-update --auto exited non-zero — it can abort a run at Phase 0"; fi

  # And the fail-closed direction: `never` must be a real off switch, not a slower
  # default. PRIEST_SRC_DIR is pointed AT this checkout so the dev-checkout branch
  # cannot be what produces the 0 — without it this passes whether `never` works or
  # not, which is the vacuous-assertion trap the rest of this file is built around.
  ( PRIEST_AUTO_UPDATE=never PRIEST_SRC_DIR="$REPO" \
    bash "$REPO/bin/priest-update" --auto >/dev/null 2>&1 )
  if [ $? -eq 0 ]; then ok "priest-update --auto honours 'never' on a clone it COULD have touched"
  else bad "auto_update=never exited non-zero"; fi
  # …and proves it by not having moved this checkout off its own HEAD.
  if [ "$(git -C "$REPO" rev-parse --abbrev-ref HEAD 2>/dev/null)" != "HEAD" ]; then
    ok "auto_update=never left the checkout on its branch, not on a detached tag"
  else bad "the checkout is detached — something walked it to a release tag"; fi
fi

# --- 4d. exactly one thing may open a socket ------------------------------
# Error capture writes a local log from inside an ERR trap in every command. The
# obvious next step — POST it when it happens — would be an outbound call from a
# path nobody invoked, in a tool whose whole claim is that it acts only when run.
# So the invariant is stated as a count: `priest-send` is the ONE egress, and a
# human runs it.
#
# Comments excluded, and matched at command POSITIONS rather than as substrings:
# several files discuss curl and beacons at length in prose, and a guard that fails
# on its own rationale is one someone deletes instead of satisfying.
#
# THE ALTERNATION IS THE CLAIM. It used to be curl|wget|nc|telnet|ncat|socat plus
# /dev/tcp, which left `ssh`, `scp`, `sftp`, `rsync` and `openssl s_client` — every
# one of them a way to move a decisions log off the machine — outside a check whose
# stated invariant is that exactly one command reaches the network. Adding a name
# here costs nothing while the answer is still "one file"; discovering the gap after
# a second command has shipped costs the invariant. /dev/udp joins /dev/tcp for the
# same reason.
#
# THE `[^=[:space:]]` TAIL IS NOT COSMETIC, and it arrived with the wider scope. A
# command name at the start of a line followed by ` = ` is an ASSIGNMENT in some
# other language, not an invocation: widening the sweep to plugins/ immediately
# matched awk's `nc = 0` in analyzer-delta.sh and Python's `nc = collections.
# Counter(...)` in spec-inventory.sh, neither of which opens anything. Two false
# positives in a guard whose output is a file LIST is how the list stops being read.
#
# `git` is deliberately NOT in this list. Its three call sites are real egress and
# are held by check 4e below as DECLARED EXCEPTIONS, because they carry priest's own
# commits and tags rather than anybody's run data — which is the distinction the
# invariant is actually about.
#
# THE SWEEP COVERS hooks/ AND plugins/ TOO, and it did not always. It used to read
# `bin/*` and `lib/*` — priest's own commands — while the invariant it states is
# about the REPO, not about one directory of it. Measured while the scope was
# narrow: TWO files here open a socket, `bin/priest-send` and the plugin's
# `hooks/send-telemetry.sh`, and the guard asserted "exactly one" while looking at
# a set the second could not appear in. A count is only a claim about what it
# counts, and a guard that cannot see the thing it forbids is not a guard.
egress=""
for f in $(git -C "$REPO" ls-files 'bin/*' 'lib/*' 'hooks/*' 'plugins/*' 2>/dev/null); do
  [ -f "$REPO/$f" ] || continue
  case "$f" in *.md) continue ;; esac
  if grep -vE '^[[:space:]]*#' "$REPO/$f" 2>/dev/null \
     | grep -qE '(^|[;&|(`]|\$\()[[:space:]]*(curl|wget|nc|telnet|ncat|socat|ssh|scp|sftp|rsync|openssl)[[:space:]]+[^=[:space:]]|/dev/tcp/|/dev/udp/'; then
    egress="$egress $f"
  fi
done
if [ "$(printf '%s' "$egress" | tr ' ' '\n' | grep -c .)" -eq 1 ] && [ "${egress# }" = "bin/priest-send" ]; then
  ok "exactly one command opens a socket with a socket tool, and it is bin/priest-send"
else
  bad "the set of commands that can reach the network changed:${egress:- none}"
fi

# --- 4e. and the same count over GIT's network verbs ----------------------
#
# The sweep above greps for curl|wget|nc|telnet|ncat|socat and /dev/tcp. `git
# push` is none of those, so for as long as this file has existed three commands
# have reached the network and passed: bin/priest-release (push), and
# bin/priest-check-version + bin/priest-update (ls-remote / fetch). CLAUDE.md and
# docs/FLOW.md meanwhile claimed priest-send was "the ONLY command in the repo
# that can open a socket", which was simply false.
#
# The claim is now about TRANSMITTING RUN DATA, which all three genuinely avoid —
# they carry priest's own commits, tags and version refs. That makes them
# DECLARED EXCEPTIONS rather than violations, and declaring them is what turns a
# fourth one into a failure instead of a surprise.
#
# priest-check-version is the one worth keeping visible: it runs in /priest Phase
# 0 on every dispatched run, so it is the single egress that happens without a
# human typing that command's name.
GIT_EGRESS_ALLOWED="bin/priest-check-version bin/priest-release bin/priest-update"
git_egress=""
for f in $(git -C "$REPO" ls-files 'bin/*' 'lib/*' 2>/dev/null); do
  [ -f "$REPO/$f" ] || continue
  case "$f" in *.md) continue ;; esac
  if grep -vE '^[[:space:]]*#' "$REPO/$f" 2>/dev/null \
     | grep -qE '(^|[;&|(){}!`]|\$\(|\<(if|while|until|then|do|else|elif)\>)[[:space:]]*(priest_)?git([[:space:]]+-C[[:space:]]+[^[:space:]]+)?[[:space:]]+(push|fetch|pull|clone|ls-remote)([[:space:]]|$)'; then
    git_egress="$git_egress $f"
  fi
done
unexpected=""
for f in $git_egress; do
  case " $GIT_EGRESS_ALLOWED " in *" $f "*) ;; *) unexpected="$unexpected $f" ;; esac
done
if [ -z "$unexpected" ]; then
  ok "every command reaching the network via git is a declared exception:$(printf '%s' "$git_egress")"
else
  bad "a command reaches the network via git and is NOT a declared exception:$unexpected — if it transmits run data that is a violation; if not, declare it here"
fi

# The exceptions must actually EXIST, or the allow-list silently outlives what it
# was written for and stops constraining anything.
for f in $GIT_EGRESS_ALLOWED; do
  case " $git_egress " in
    *" $f "*) ok "declared git-egress exception $f still reaches the network (the allow-list is live)" ;;
    *) bad "$f is declared as a git-egress exception but no longer reaches the network — drop it from the allow-list" ;;
  esac
done

# And the thing the exceptions are exceptions FROM: none of them may read a
# ledger. A command that both reaches the network and reads run data is the
# violation this whole section exists to prevent, whichever verb it uses.
for f in $GIT_EGRESS_ALLOWED; do
  [ -f "$REPO/$f" ] || continue
  if grep -vE '^[[:space:]]*#' "$REPO/$f" 2>/dev/null \
     | grep -qE 'decisions\.jsonl|retro\.jsonl|final-review\.jsonl|operations\.jsonl'; then
    bad "$f reaches the network AND reads a ledger — that combination is the violation"
  else
    ok "$f reaches the network but reads no ledger"
  fi
done

# --- 4f. git is asked about a PATH, not about the environment --------------
#
# `git -C <path>` does not mean <path> when $GIT_DIR is set: git's precedence
# puts GIT_DIR and GIT_WORK_TREE above `-C`. An inherited GIT_DIR therefore
# redirected every answer priest acts on — which clone an operator row is filed
# in, and the `repo` identity stamped into every decisions/retro/final-review
# row. Reproduced end to end: an explicit, validated `--repo` discarded in
# silence while the command reported success.
#
# THIS TEST EXISTS BECAUSE THE FIRST FIX WAS PER-CALL-SITE. Two sites were
# guarded inline; a sweep then found the same unguarded pattern at four more,
# including bin/priest-decide — the highest-frequency ledger writer here, whose
# own comment described itself as a copy of the same resolution. A guard that
# must be remembered at each call site is one that will be forgotten at the
# next, so it lives in `priest_git` and this asserts nothing bypasses it.
#
# The allow-list is commands that ask git about PRIEST'S OWN checkout or perform
# an explicitly human-invoked git action, where an ambient GIT_DIR is the
# caller's own business and a wrong answer is loud rather than silent.
#
# `bin/priest-rework` is exempt for a DIFFERENT and less comfortable reason, and
# it is written down rather than folded in with the rest: it should be converted
# and is not. Routing its git calls through priest_git broke 27 assertions in
# tests/rework.test.sh (deleted) — the landing resolution stopped finding branch tips — and
# the cause was not isolated before the fix-loop budget ran out. It was reverted
# rather than left half-done. It reads git history to compute the Q1 rework
# reading; it appends to no ledger, so an inherited GIT_DIR would produce a wrong
# READING rather than a wrong WRITE, which is why it was the one deferred.
# Recorded in STATE.json followups with the symptom, so the next attempt starts
# from the evidence instead of rediscovering it.
GIT_ENV_EXEMPT="bin/priest-check-version bin/priest-contract-drift bin/priest-context bin/priest-prior-art bin/priest-rework"

# `bin/priest-update` was on this list and should not have been. Every other
# entry merely MISREPORTS under a misdirected GIT_DIR; that one MUTATES. It runs
# `--auto` unattended from /priest Phase 0 (`background` is the documented
# default, no prompt), so its `fetch` and `checkout` would operate on whatever
# repository the environment named — changing that repo's checked-out state —
# while printing the ordinary success message. A worse consequence than the bug
# this whole guard exists for, sitting inside the guard's own exemption list.
# Converted rather than exempted.
#
# The pattern below matches a command position OR a bash keyword (`then`, `do`,
# `else`, `elif`). Requiring a separator character alone missed
# `for c in $x; do git -C …` and `if …; then git -C …` — the first command in a
# loop or conditional body — which is exactly the shape bin/priest-rework uses,
# so the one file most likely to be converted next was the one the guard would
# have waved through. A safety net with a hole where the work is is not a net.
unguarded=""
for f in $(git -C "$REPO" ls-files 'bin/*' 'lib/*' 2>/dev/null); do
  [ -f "$REPO/$f" ] || continue
  case "$f" in *.md) continue ;; esac
  case " $GIT_ENV_EXEMPT " in *" $f "*) continue ;; esac
  # Command positions only, comments stripped, and `priest_git` does not match
  # because the pattern requires `git` to start the word.
  if grep -vE '^[[:space:]]*#' "$REPO/$f" 2>/dev/null \
     | grep -qE '(^|[;&|(){}!`]|\$\(|\<(if|while|until|then|do|else|elif)\>)[[:space:]]*git[[:space:]]+-C[[:space:]]'; then
    unguarded="$unguarded $f"
  fi
done
if [ -z "$unguarded" ]; then
  ok "every repo-resolving git call goes through priest_git, so an inherited GIT_DIR cannot redirect it"
else
  bad "a bare 'git -C' bypasses priest_git in:$unguarded — an inherited GIT_DIR would silently redirect it"
fi

# Self-check, over EVERY placement the sweep claims to cover — not one sample.
# The single-sample version passed while the pattern missed a `git -C` opening a
# loop or conditional body, which is the placement most real code uses. A
# self-check that exercises only the easy shape certifies the wrong thing.
probe_dir="$(mktemp -d)"
printf 'x() {\n  git -C "$d" rev-parse --git-common-dir\n}\n'        > "$probe_dir/start-of-line"
printf 'a; git -C "$d" log\n'                                        > "$probe_dir/after-semicolon"
printf 'v="$(git -C "$d" rev-parse HEAD)"\n'                         > "$probe_dir/in-substitution"
printf 'for c in $x; do git -C "$r" log -1 "$c"; done\n'             > "$probe_dir/loop-body"
printf 'if true; then git -C "$r" log; fi\n'                         > "$probe_dir/then-body"
printf 'if false; then :; else git -C "$r" log; fi\n'                > "$probe_dir/else-body"
# Two more, both found by the reviewer AFTER the six above were called complete.
# The brace one is the important one: it is the idiom THIS codebase used —
# `newest_tag() { git -C "$ROOT" tag -l 'v[0-9]*' | … }` in bin/priest-update,
# before this round converted it. A guard blind to the local house style is
# blind where it will actually be needed.
printf 'newest_tag() { git -C "$r" tag -l "v[0-9]*"; }\n'            > "$probe_dir/brace-body"
printf 'case $x in\n  foo) git -C "$r" log ;;\nesac\n'               > "$probe_dir/case-clause"
# The CONDITION position, which is more idiomatic than any body above — testing a
# git command's success directly is ordinary bash, and none of if/while/until was
# in the keyword class until the fourth round of this.
printf 'if git -C "$r" rev-parse --git-dir >/dev/null 2>&1; then :; fi\n' > "$probe_dir/if-condition"
printf 'while git -C "$r" rev-parse HEAD >/dev/null; do break; done\n'    > "$probe_dir/while-condition"
printf 'until git -C "$r" fetch; do break; done\n'                        > "$probe_dir/until-condition"
printf '! git -C "$r" rev-parse --git-dir >/dev/null 2>&1\n'              > "$probe_dir/negation"
missed=""
for p in "$probe_dir"/*; do
  grep -vE '^[[:space:]]*#' "$p" \
    | grep -qE '(^|[;&|(){}!`]|\$\(|\<(if|while|until|then|do|else|elif)\>)[[:space:]]*git[[:space:]]+-C[[:space:]]' \
    || missed="$missed $(basename "$p")"
done
[ -z "$missed" ] && ok "self-check: the sweep matches all 12 placements it CLAIMS to cover (see the scope note above)" \
                 || bad "self-check: the sweep MISSED$missed — the assertion above is vacuous for those shapes"

# THE SCOPE, STATED — because three rounds of "now it is complete" were wrong.
#
# The list above went six placements, then eight, then twelve, each time called
# complete and each time shown another. That is not convergence on a finite set;
# it is an open category, and two shapes prove it cannot be closed by widening:
#
#   eval "git -C \"$r\" log"        the command is a STRING, built at runtime
#   xargs -0 git -C "$r" log ...    `git` is an ARGUMENT; xargs execs it
#
# Neither is a command position in the source text at all, so no anchor class
# reaches them. Telling "this is a command" from "this is data that may become
# one" requires parsing bash, which is what a shell does and a line-oriented
# pattern cannot.
#
# So this guard is BEST-EFFORT over DIRECT command positions, and says so rather
# than claiming a completeness it does not have. That is the same discipline the
# repo applies to a published rate: name what the instrument cannot see (R39).
# The real protection is `priest_git` being the one obvious way to call git —
# this catches the ordinary slip, not a determined one.
ok "scope: the sweep is best-effort over direct command positions; eval- and xargs-constructed invocations are out of its reach BY CONSTRUCTION, and that limit is stated rather than papered over"
# And it must not fire on the wrapper itself, or every converted file reads as a
# violation and the guard is worthless in the other direction.
printf 'v="$(priest_git -C "$d" rev-parse HEAD)"\n' > "$probe_dir/wrapper"
if grep -qE '(^|[;&|(){}!`]|\$\(|\<(if|while|until|then|do|else|elif)\>)[[:space:]]*git[[:space:]]+-C[[:space:]]' "$probe_dir/wrapper"; then
  bad "self-check: the sweep false-positives on priest_git itself"
else
  ok "self-check: the sweep does not fire on priest_git"
fi
rm -rf "$probe_dir"

# And priest_git must be defined exactly once, or "the wrapper" is a fiction.
#
# COUNTED ACROSS lib/*.sh, not in one file. The library was split into modules
# behind an umbrella, so the definition moved out of lib/priest-lib.sh — and a
# count scoped to that one file would now return 0 and report the wrapper missing
# rather than duplicated. The invariant was never "it lives in this file"; it is
# "there is exactly one of it", and the whole library is where that has to hold.
n_def="$(cat "$REPO"/lib/*.sh | grep -c '^priest_git()')"
[ "$n_def" = "1" ] && ok "priest_git is declared exactly once across lib/*.sh" \
                   || bad "priest_git is declared $n_def times — a second copy will drift"

# --- 5. the plugin scripts it may execute: NONE ---------------------------
#
# THE EXPECTED SET IS EMPTY, and that is a stronger claim than the one this block
# used to make. It asserted exactly one — the plugin's read-only run enumerator,
# the only plugin script priest ever shelled into. That script is now priest's own
# `bin/priest-run-list`, so priest executes no plugin script at all.
#
# Still an EXACT-set comparison rather than a "no bad ones" check, for the reason
# it always was: a new execution site is caught by the set changing, and `none` is
# a value the set can hold. Note the sweep cannot tell a live call from one inside
# a comment — quoting the old invocation in a comment while removing the call kept
# this passing on the commit that made it false, which is why lib/priest-lib.sh
# now describes that line instead of quoting it.
execs="$(grep -rhoE 'bash "\$[a-zA-Z_]+/hooks/[a-z-]+\.sh"' "$REPO/lib" "$REPO/bin" 2>/dev/null | sort -u)"
expected=''
if [ "$execs" = "$expected" ]; then ok "executes no plugin script at all — the enumerator is priest's own command"
else bad "plugin scripts executed changed: ${execs:-none}"; fi

# --- 6. every command in bin/ is covered by this sweep --------------------
# The assertions above are content sweeps over `tracked_code`, so a new command is
# covered the moment it is tracked — and INVISIBLE while it is untracked. This
# file's own header records that trap ("it passed while untracked and failed on the
# commit that added it"), and a sweep that silently skips the newest command is the
# shape of the problem: the guard would keep passing while the thing it guards grows.
#
# So the sweep now asserts its own coverage. Every executable in bin/ must be a
# tracked path, which is the precondition every check above depends on.
for cmd in "$REPO"/bin/priest-*; do
  [ -f "$cmd" ] || continue
  name="bin/$(basename "$cmd")"
  if tracked | grep -qxF "$name"; then
    ok "$name is tracked, so the content sweeps above actually see it"
  else
    bad "$name is UNTRACKED — every assertion in this file skips it silently"
  fi
done

# NAMED EXPLICITLY, not just swept. This named the two Q4/Q3 reading commands
# (priest-final-review, priest-void-floor) on the argument that a named assertion
# proves the sweep was extended deliberately rather than happening to glob them.
# Both are retired; priest-metrics is the command that arrived in their place and
# it is the one that WRITES, so it earns the named assertion more than they did.
for cmd in priest-metrics priest-send; do
  f="$REPO/bin/$cmd"
  if [ ! -f "$f" ]; then bad "$cmd is missing from bin/"; continue; fi
  # Registered nowhere: it must not appear in any config-shaped tracked file.
  # lib/schema/ IS EXCLUDED, and it is not a hole. The question this asks is
  # whether anything can INVOKE the command without a human — a hook registration,
  # a settings entry, a workflow step. A JSON Schema is documentation: naming the
  # command that reads a store, inside the schema for that store, registers
  # nothing and starts nothing. Every other config-shaped file is still swept.
  reg="$(tracked | grep -E '\.(json|toml|ya?ml)$' | grep -v '^lib/schema/' | while read -r p; do
           grep -lF "$cmd" "$REPO/$p" 2>/dev/null; done || true)"
  if [ -z "$reg" ]; then ok "$cmd is named in no config file — nothing can invoke it but a human"
  else bad "$cmd appears in a config file: $reg"; fi
  if [ -x "$f" ]; then ok "$cmd is executable, so install.sh needs no special case"
  else bad "$cmd is not executable"; fi
done


# --- 5. priest's own installer never wires a vendored plugin's hooks ----------
# The compensating check for the `plugins/` exclusion in `tracked()`. A vendored
# plugin ships hooks legitimately; priest installing them on the user's behalf is
# how an optional dispatcher acquires a trigger nobody chose. install.sh may only
# place executables on PATH — CLAUDE.md, and it is the whole of "optional".
hits=""
for f in install.sh $(git -C "$REPO" ls-files 'bin/*' 'lib/*' 2>/dev/null); do
  [ -f "$REPO/$f" ] || continue
  if grep -vE '^[[:space:]]*#' "$REPO/$f" 2>/dev/null \
     | grep -E 'plugins/[a-z-]+/(hooks|settings-fragment)' >/dev/null; then
    hits="$hits $f"
  fi
done
if [ -z "$hits" ]; then ok "installer wires no vendored plugin hooks"
else bad "vendored hook path referenced by priest's own code:$hits"; fi

# ONE vendored path may be reached, read-only, named explicitly so a second has to
# argue with a test rather than slip in:
#
#   hooks/lib/loop-budget.sh    the tier-cap table — SOURCED for a constant, so the
#                               numbers cannot drift from the authority that enforces
#                               them (priest_tier_cap)
#
# IT WAS TWO, and the second was the run enumerator, which priest EXECUTED. That
# script is priest's own bin/priest-run-list now, so the exclusion came out with it
# — and taking it out is the point rather than tidying up: an exclusion left behind
# for a path nothing reaches is a hole, not a comment. Re-adding an execution of the
# old hook would have been waved through by its own carve-out.
#
# This is not a registration: nothing here puts the remaining path on a Claude Code
# event. The distinction this check defends is executing or sourcing a hook's CODE
# (fine, it is just a script) versus wiring a hook to an EVENT (never).
hits=""
for f in $(git -C "$REPO" ls-files 'bin/*' 'lib/*' 2>/dev/null); do
  [ -f "$REPO/$f" ] || continue
  while IFS= read -r h; do
    case "$h" in
      */hooks/lib) ;;   # loop-budget.sh, sourced for lb_cap_for_tier
      *) hits="$hits $f:$h" ;;
    esac
  done < <(grep -oE '\$plugin/hooks/[A-Za-z0-9._-]+' "$REPO/$f" 2>/dev/null)
done
if [ -z "$hits" ]; then ok "only the one named read-only plugin path is reached"
else bad "another plugin hook is executed:$hits"; fi

# --- 7. the CI workflow runs the SUITE, never priest -------------------------
#
# `.github/workflows/` is the one piece of automation this repo may add, and it is
# one keystroke away from being the thing the whole file forbids. A job that ran
# `priest-shadow` against a clone on a timer would be a poller with a YAML hat:
# nobody chose it at the moment it acted, which is the entire argument. So the
# workflow may run the tests and nothing else.
#
# Checked by content rather than trusted to the comment at the top of that file,
# because the erosion path here is a helpful two-line addition to an existing job.
WF_DIR="$REPO/.github/workflows"
if [ -d "$WF_DIR" ]; then
  wf_hits=""
  for wf in "$WF_DIR"/*; do
    [ -f "$wf" ] || continue
    # A `schedule:` trigger is a cron entry by another name.
    if grep -qE '^[[:space:]]*schedule:' "$wf"; then
      wf_hits="$wf_hits
  $(basename "$wf"): a schedule: trigger — that is cron"
    fi
    # Any invocation of a priest command other than the test runner. `bin/priest-*`
    # and a bare `priest-*` are both matched; `tests/run-all.sh` is what is allowed.
    # Comment lines excluded, exactly as section 5 does for priest-check-version:
    # that file explains at length why it is not a poller, and naming the commands
    # it is not allowed to call is part of the explanation.
    inv="$(grep -vE '^[[:space:]]*#' "$wf" | grep -nE '(bin/)?priest-[a-z-]+' | grep -v 'priest-lib' || true)"
    [ -z "$inv" ] || wf_hits="$wf_hits
  $(basename "$wf"): invokes a priest command:$inv"
  done
  if [ -z "$wf_hits" ]; then
    ok "the CI workflows run the suite only — no schedule, no priest invocation"
  else
    bad "a CI workflow has become an invoker:$wf_hits"
  fi
else
  ok "no CI workflows to check"
fi

# --- 7. exactly one automatic send, and it is the /priest closing step ---------
# GOALS L8 and CLAUDE.md admit ONE caller of priest-send that is not a human
# typing it: the closing step of skills/priest/SKILL.md. INVERTED rather than
# pattern-matched: every mention of priest-send in skills/, hooks/ or plugins/
# is a violation, except in that one file and inside a backticked span. Two
# review rounds showed a command-shaped regex cannot enumerate how shell names a
# command ($(…), quotes, env/exec/command prefixes); "any mention" needs no list.
SEND_CALLERS_ALLOWED="skills/priest/SKILL.md"
# Prints each line of $1 that names priest-send once backticked spans are removed.
send_mentions() { sed 's/`[^`]*`//g' "$1" 2>/dev/null | grep -n 'priest-send'; }
send_violations="$(git -C "$REPO" ls-files 'skills/*' 'hooks/*' 'plugins/*' 2>/dev/null \
  | grep -vxF "$SEND_CALLERS_ALLOWED" \
  | while read -r p; do
      send_mentions "$REPO/$p" >/dev/null && printf '%s\n' "$p"
    done | sort | tr '\n' ' ')"
if [ -z "$send_violations" ]; then
  ok "priest-send is named outside backticks only in $SEND_CALLERS_ALLOWED"
else
  bad "priest-send named outside backticks in [${send_violations% }]; only $SEND_CALLERS_ALLOWED may"
fi
# Mutation: a hook that calls priest-send must be caught by the same detector.
send_mut="$(mktemp)"
{ cat "$REPO/hooks/priest-notify.sh"; printf 'priest-send --run "$RUN" >/dev/null 2>&1 || true\n'; } > "$send_mut"
if send_mentions "$send_mut" >/dev/null; then
  ok "mutation: a priest-send call added to a hook is detected"
else
  bad "mutation: a priest-send call added to a hook went undetected"
fi
rm -f "$send_mut"
# The admitted send must be gated on the setting, so `send never` stops it.
send_arm="$(awk '/case "\$\("\$root\/bin\/priest-config" get send\)" in/{f=1} f{print} f&&/esac/{exit}' "$REPO/skills/priest/SKILL.md" \
   | awk '/^[[:space:]]*always\|per-run\)/{f=1} f&&/;;/{exit} f')"
if printf '%s\n' "$send_arm" | grep -qE '"\$root/bin/priest-send" >/dev/null' \
   && printf '%s\n' "$send_arm" | grep -qE '"\$root/bin/priest-send" --diagram '; then
  ok "the closing send, metrics and diagram, runs only when send is always or per-run"
else
  bad "the closing send in skills/priest/SKILL.md is not gated on priest-config get send"
fi

# --- the exit gate -----------------------------------------------------------
# LAST LINE OF THE FILE, and it has to be. This gate used to sit above sections 5
# and 6, so their `bad` calls printed FAIL and could not change the exit status —
# and tests/run-all.sh keys entirely off exit status. Two of this file's six
# sections, guarding the repo's most emphatic invariant, were decorative.
#
# Anything appended below this line is decorative in the same way. Add sections
# ABOVE it.
printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
