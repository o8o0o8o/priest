#!/usr/bin/env bash
# guard-dangerous-ops.sh — the "destructive / out-of-envelope" interrupt gate.
#
# Registered as a PreToolUse hook on Bash. During an ACTIVE priest-crusher run, a
# command that falls OUTSIDE the safe action envelope (edit files, run
# tests/build/lint, git within the run's own worktree, read-only external calls)
# is BLOCKED (exit 2) so the model must surface it to the human instead of running
# it unattended. The insight: an autonomous code run should not need to run
# destructive / irreversible / external-side-effect commands, so rather than trying
# to detect "is this prod?", we deny a bounded set of dangerous verbs regardless of
# environment. The human either approves out of band, or the run is configured with
# `unattended_external: true` to opt the whole run out of this guard.
#
# FAIL POLICY (deliberately asymmetric — see hooks/lib/resolve-run-state.sh):
#   - fail-CLOSED on a MATCHED dangerous pattern (block), EVEN when jq is absent
#     (a raw-JSON matcher catches the pattern so a jq-less env can't defeat the
#     guard — mirrors enforce-gates' cmd_is_raw path);
#   - fail-OPEN for everything else (no run active, non-dangerous command, benign
#     target, the run's own-branch force-push, or `unattended_external:true`) —
#     the guard must NEVER police ordinary Bash, or users disable it and it is
#     worthless. A jq hiccup on a NON-matched command therefore just allows.

set -uo pipefail

input="$(cat)"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd)"
# shellcheck source=/dev/null
. "$SCRIPT_DIR/lib/resolve-run-state.sh" 2>/dev/null || exit 0   # no lib -> cannot resolve -> allow

rrs_decode_command "$input"     # -> RRS_CMD, RRS_CMD_IS_RAW, RRS_HAS_JQ
cmd="$RRS_CMD"

# --- Is an priest-crusher run active on the current branch? ------------------------
# The guard only engages during a run; otherwise it is a no-op so normal shell use
# is never policed. A destructive command runs in the worktree where the run lives,
# so the CURRENT-branch STATE is the right signal (the cross-branch scan is for
# enforce-gates' land-on-main case, not here).
rrs_resolve_state "$input"      # -> RRS_PROJECT_DIR, RRS_BRANCH, RRS_STATE
state="$RRS_STATE"
[ -f "$state" ] || exit 0       # no run here -> allow
if [ "$RRS_HAS_JQ" -eq 1 ]; then
  jq empty "$state" 2>/dev/null || exit 0     # unreadable state -> not our business -> allow
  [ "$(jq -r '.approved // false' "$state" 2>/dev/null || echo false)" = "true" ] || exit 0
  [ "$(jq -r '.phase // ""' "$state" 2>/dev/null || echo "")" = "done" ] && exit 0
else
  # No jq: we cannot confirm approved/phase, so we cannot prove a run is active.
  # Do NOT manufacture a block from an unprovable run state (that would police
  # normal shell). Only the dangerous-pattern match below fires in this mode, and
  # only when a state file physically exists for the branch (checked above).
  :
fi

# --- Run-level opt-out -------------------------------------------------------
# `unattended_external: true` grants the run authority to run side-effecting
# commands without stopping. Resolve via settings.sh (honors CRUSHER_* test env).
settings_sh="$SCRIPT_DIR/settings.sh"
if [ -f "$settings_sh" ]; then
  if [ "$(bash "$settings_sh" get unattended_external 2>/dev/null || echo false)" = "true" ]; then
    exit 0
  fi
fi

# --- The dangerous envelope (bounded deny-list) ------------------------------
# Each alternative is a high-signal destructive / irreversible / external verb.
# Matched case-insensitively against the command (or the raw payload when jq is
# absent — the leading-boundary anchor differs but the verbs are the same).
lc="$(printf '%s' "$cmd" | tr '[:upper:]' '[:lower:]')"

# Every detector below matches through this, and NOT through `printf … | grep -qE`.
# The pipeline form fails OPEN on exactly the commands this guard exists to catch:
# `grep -q` exits at its first match and closes the pipe, `printf` is a shell
# BUILTIN so SIGPIPE kills the subshell running it, and `set -o pipefail` (line 23)
# promotes 141 to the pipeline's status — which the surrounding `if` reads as "no
# match". It needs a MULTI-LINE command to fire, because BSD grep reads a single
# long line whole and never SIGPIPEs. Measured end to end against this hook:
# `rm -rf /` alone exited 2 (blocked), the same verb followed by 5000 further
# lines exited 0 (ALLOWED), and a 200 KB one-liner exited 2. A herestring is not
# a pipeline, so the status is grep's alone. This is the same defect and the same
# fix as the land/commit detectors in enforce-gates.sh; see the note there.
lc_match() { grep -qE "$1" <<< "$lc"; }

# Leading command-boundary for anchored patterns (rm). In raw mode (jq absent) the
# verb is preceded by the JSON string's `"`, so include it — mirrors enforce-gates'
# cmd_is_raw dual regex, and is what keeps a jq-less env from un-matching. In
# decoded mode we omit `"` so a literal quoted string (echo "rm -rf /") does not
# false-positive.
# `rm` must sit at a COMMAND position: a command boundary, then an optional command
# wrapper and/or leading env-assignments (mirrors enforce-gates' wrap/envp). This
# catches `sudo rm -rf /`, `env FOO=bar rm -rf /`, `time rm …` while NOT matching
# `rm` inside a quoted string argument (`echo "run rm -rf /"`) — a bare-whitespace
# boundary would false-positive on the latter.
# Wrappers that may precede `rm` at a command position. Includes a shell -c /
# eval prefix (`bash -c "rm -rf /"`, `eval rm -rf /`) — otherwise a verb inside a
# `-c "…"` string sits after a quote, never at a command boundary, and slips the
# anchor. The optional trailing quote lets `-c "rm …"` / `eval 'rm …'` match.
rmwrap='((sudo|command|env|nice|doas|time|xargs)[[:space:]]+|(bash|sh|zsh|dash|ksh)[[:space:]]+-[a-z]*c[[:space:]]+["'"'"']?|eval[[:space:]]+["'"'"']?)*'
rmenvp='([A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*[[:space:]]+)*'
if [ "$RRS_CMD_IS_RAW" -eq 1 ]; then rmbnd='(^|[;&|`"]|\$\()'; else rmbnd='(^|[;&|`]|\$\()'; fi

# Command-position prefix (raw-aware) for the CLI-based tiers below (SQL / infra /
# migration / deploy). Requiring the dangerous CLI to sit at a COMMAND boundary —
# start, a separator, or after a wrapper — is what stops ordinary read-only
# investigation (`grep "DELETE FROM …"`, `rg "drop table"`, `git grep …`, `sed`,
# `cat`) from tripping the guard: the SQL/migration verb inside a search tool's
# ARGUMENT is not at a command position. (The guard must never police read-only
# Bash — see the header.) `npx` is a wrapper so `npx prisma migrate deploy` matches.
# Command wrappers and leading env-assignments, INTERLEAVED in any order, so all of
# `sudo psql …`, `env PGPASSWORD=x psql …`, `VAR=v psql …`, and `DATABASE_URL=x npx
# prisma …` (env-assign THEN wrapper) resolve the client/CLI to a command position.
cpos="${rmbnd}[[:space:]]*(((sudo|command|env|nice|doas|time|xargs|npx)|[A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*)[[:space:]]+)*"

danger=""
# rm -rf on a DANGEROUS target: absolute path, home, root, wildcard, . / .. — NOT
# a relative build dir (node_modules/dist/build/.next/coverage/target). The target
# test keys on the first token after the flags.
# Dangerous rm target = absolute (/…), home (~ / $HOME), bare wildcard (*), the cwd
# itself (bare `.`), or a parent-escaping path (`..` / `../…`). A relative subdir
# like `./node_modules` or `dist` is BENIGN build cleanup and must NOT match.
rmflags='(-[a-z]*r[a-z]*f|-[a-z]*f[a-z]*r|-r[[:space:]]+-f|-f[[:space:]]+-r|-r[[:space:]]+--force|--force[[:space:]]+-r|-f[[:space:]]+--recursive|--recursive[[:space:]]+-f|--recursive[[:space:]]+--force|--force[[:space:]]+--recursive)'
if lc_match "${rmbnd}[[:space:]]*${rmwrap}${rmenvp}rm[[:space:]]+${rmflags}([[:space:]]+--?[a-z-]+)*([[:space:]]+--)?[[:space:]]+[\"']?(/|~|\\\$\{?(home|pwd)|\*([[:space:]]|\$)|\.([[:space:]]|\$)|\.\.(/|[[:space:]]|\$))"; then
  danger="rm -rf on a dangerous target"
fi
# Destructive git
# `git([flag [value]])* <subcommand>` — allow a value token after a global flag
# (`git -C <path> push …`, `git -c k=v push …`); a bare `-[^space]+`-only walk
# stops at the value and skips the subcommand (the enforce-gates `opts` sub-pattern
# handles this; the guard must too).
if [ -z "$danger" ] && lc_match 'git([[:space:]]+-[^[:space:]]+([[:space:]]+[^-[:space:]][^[:space:]]*)?)*[[:space:]]+(reset[[:space:]]+--hard|clean[[:space:]]+-[a-z]*f|push[[:space:]]+.*(--delete|--force(-with-lease)?|-f([[:space:]]|$)|--mirror|[[:space:]]\+[^[:space:]]))'; then
  # force-push / delete-push: dangerous ONLY when it targets a protected/default
  # branch (main/master). A force-push of the run's OWN worktree branch is fine.
  # `--mirror` and `--all …--force` clobber ALL branches (incl. main) without
  # naming it, so treat them as protected regardless of an explicit main/master.
  if lc_match 'push'; then
    if lc_match '(main|master)([[:space:]]|$|:)' \
       || lc_match 'push[[:space:]]+--force(-with-lease)?[[:space:]]*$' \
       || lc_match 'push[[:space:]]+.*--mirror' \
       || lc_match 'push[[:space:]]+.*--all([[:space:]]|$)' ; then
      danger="force/delete/mirror push to a protected branch"
    fi
  else
    danger="destructive git (reset --hard / clean -f)"
  fi
fi
# Working-tree overwrite — `git checkout` with a PATHSPEC, and `git restore` that
# touches the worktree. These discard uncommitted work silently: no confirmation, no
# recovery, and nothing in the output says a file was overwritten rather than a
# branch switched.
#
# THE DISCRIMINATOR IS THE PATHSPEC, NOT THE SUBCOMMAND, and that is the whole
# reason this is safe to guard. `git checkout <branch>` and `git checkout -b <new>`
# are the most common git operations in a run; blocking them would get the guard
# disabled within a day. What overwrites files is the `--` separator, or a pathspec
# that cannot be a branch name.
#
# `checkout .` / `checkout ./x` are matched on top of the `--` form because a branch
# may not be named `.`, so those two spellings are unambiguous. A pathspec with NO
# separator and NO leading dot (`git checkout HEAD src/`) is deliberately NOT matched:
# it is indistinguishable from `git checkout feature/foo` by the command text alone,
# and a rule that catches it also catches every slash-bearing branch name. That gap
# is recorded rather than closed badly.
#
# ALL FOUR BRANCHES BELOW ANCHOR AT A COMMAND POSITION (`$cpos`), unlike the
# destructive-git block above. That divergence from the immediate neighbour is
# deliberate: `git checkout -- <file>`, `git restore --staged` and `git stash pop`
# all appear as LITERAL PROSE in this repo's own documentation — a release reference
# hands the human `git checkout -- <files>`, and the orchestrator mandates `git
# restore --staged .priest/priest-crusher/` before every commit. Unanchored, `rg "git
# checkout -- " docs/` and `echo "run git stash pop"` are both refused, which is
# read-only investigation this hook is forbidden to police (see the header). The
# older block matches verbs that barely occur in prose, so it has never paid that
# cost; these would pay it on the first review pass that greps for the documented
# command. `$cpos` is not airtight — a `|` inside a quoted pattern can still satisfy
# the boundary — but it removes the common case rather than none of it.
# $gpos, NOT $cpos, and the difference is the whole reason this is safe to anchor.
# `$cpos`'s boundary set is `(^|[;&|`]|$()` plus a wrapper/env-assignment walk, which
# is enough for the SQL and deploy tiers but leaves four everyday shell idioms
# unmatched — and an ANCHOR THAT MISSES IS STRICTLY WORSE THAN NO ANCHOR, because the
# unanchored form caught all four. Measured against base 3a2711a, where the
# destructive-git block is unanchored: `(git reset --hard)` and `bash -c "git reset
# --hard"` both BLOCK there, while the same shapes around `checkout --` slipped
# straight through the first `$cpos` attempt at this. So the trade is not
# "false positives vs false negatives" — it is a wider boundary, which buys both.
#
# Four additions over `$cpos`:
#   `(` and `{`   — subshell and brace group: `(cd x && git checkout -- f)`.
#   shell keywords — `if …; then git checkout -- f; fi`; `then`/`else`/`do`/`elif`
#                    sit where a wrapper would and are not boundary characters.
#   `bash -c "…"` / `eval` — the same evasion `$rmwrap` already anticipated for `rm`
#                    (see its comment above); it was never carried over to `$cpos`.
# A quoted MENTION is still allowed, which is the point: `"` is not a boundary in
# decoded mode, and `echo`/`rg`/`grep` are not wrappers, so `rg "git checkout -- "`
# and `echo "run git stash pop"` stay allowed while every form above blocks.
# A SHELL KEYWORD IS ONLY A BOUNDARY AFTER PUNCTUATION, NEVER AT A LINE START, and
# that asymmetry is load-bearing rather than fussy. `grep` matches line by line, so
# `^` is satisfied at the start of EVERY line of a multi-line command — which means
# treating `then`/`else`/`elif`/`do` as line-start wrappers refuses a heredoc or
# multi-line string whose prose happens to open a line with one of those words before
# an example git command. That shape is routine in this repo's own docs. Real shell
# always punctuates first (`if x; then git …`, `while read f; do git …`, `case $1 in
# a) git …`), so requiring the punctuation costs the guard nothing and hands back the
# whole false-positive class.
if [ "$RRS_CMD_IS_RAW" -eq 1 ]; then gpunct='([;&|`"(){)]|\$\()'; else gpunct='([;&|`(){)]|\$\()'; fi
gkw='((then|else|elif|do)[[:space:]]+)*'
# Wrapper walk. Beyond `$cpos`'s list: `timeout`/`nohup`/`setsid` (how an unattended
# command is actually wrapped — `time` was already here and `timeout` is far more
# common), a `!` negation, a leading redirection (`>out git …`, `2>/dev/null git …`),
# and a run of wrapper OPTIONS so `xargs -I{} git …` resolves. Wrapper options that
# take a separate VALUE (`sudo -u bob git …`) stay unmatched — a pre-existing limit
# `enforce-gates.sh:73-81` names explicitly, not something this branch introduces.
gwrap='(((timeout|sudo|command|env|nice|doas|time|nohup|setsid|xargs|npx|exec|builtin)[[:space:]]+([-0-9][^[:space:]]*[[:space:]]+)*)|![[:space:]]*|[0-9]*[<>]&?[^[:space:]]*[[:space:]]+|[A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*[[:space:]]+|(bash|sh|zsh|dash|ksh)[[:space:]]+-[a-z]*c[[:space:]]+["'"'"']?|eval[[:space:]]+["'"'"']?)*'
gpos="((^[[:space:]]*)|(${gpunct}[[:space:]]*${gkw}))${gwrap}"
git_pfx="${gpos}git([[:space:]]+-[^[:space:]]+([[:space:]]+[^-[:space:]][^[:space:]]*)?)*"
wt_checkout="${git_pfx}[[:space:]]+checkout"
if [ -z "$danger" ] && { \
     lc_match "${wt_checkout}([[:space:]]+[^[:space:]]+)*[[:space:]]+--([[:space:]]|$)" \
  || lc_match "${wt_checkout}[[:space:]]+\.(/[^[:space:]]*)?([[:space:]]|$)"; }; then
  danger="git checkout over a pathspec — overwrites working-tree files"
fi
# The OTHER working-tree overwrite, and the pathspec discriminator above is blind to
# it: `-f` / `--force` / `--discard-changes` carries no pathspec at all. `git checkout
# -f <branch>` and `git switch --discard-changes <branch>` throw away every
# uncommitted change in the tree, and the plain forms REFUSE to do that — which is
# precisely why the forcing flag is the entire danger rather than an optimisation.
#
# The protocol already forbade this in prose with nothing enforcing it, the same gap
# the rest of this block closes: `references/phase-1-preamble.md` — "the one thing
# this exception must never do is destroy user work … do NOT discard them", and "do
# NOT force the switch" — while `tests/apply-update.test.sh` (deleted) already greps for
# `checkout -f` as a destructive pattern. Nothing under `bin/`, `lib/`, `hooks/` or
# `tests/` runs a force-checkout, so nothing legitimate loses.
#
# Bundled short flags (`-qf`) are covered. Branch creation (`-b`, `-c`, `-C`) and a
# plain `switch`/`checkout <branch>` are NOT, and must stay allowed — the orchestrator
# runs `git switch -c` at branch setup and both drift hooks tell the user to `git
# switch <branch>`.
force_wt="(checkout|switch)([[:space:]]+-[^[:space:]]+)*[[:space:]]+(-[a-z]*f[a-z]*|--force|--discard-changes)([[:space:]]|$)"
if [ -z "$danger" ] && lc_match "${git_pfx}[[:space:]]+${force_wt}"; then
  danger="git checkout/switch --force — discards every uncommitted working-tree change"
fi
# `git restore` defaults to --worktree, so it is dangerous UNLESS it is staged-only.
#
# THE EXCLUSION IS TWO CONDITIONS, and one is not enough: `--staged` PRESENT and
# `--worktree` ABSENT. Testing only for `--staged` allows `git restore --staged
# --worktree <path>`, which restores the index AND the working tree — exactly the
# class this branch exists to block. Both spellings of each flag are covered (`-S`,
# `-W`), because a short-flag bypass is the same hole wearing different letters.
#
# Staged-only must keep working: SKILL.md's commit path runs `git restore --staged
# .priest/priest-crusher/` before EVERY commit, so a guard that refused it would refuse the
# protocol that installs it.
#
# ONLY THE LONG `--staged` FORM IS ALLOWED, and `-S` is deliberately not, because
# this hook matches against `$lc` — the command LOWERCASED at :68. Lowercasing
# collapses `-S` (--staged, safe) and `-s` (--source, restores the worktree from a
# ref) into one indistinguishable token that means opposite things. The guard cannot
# tell them apart, so it fails closed on both. The cost is a false positive on the
# short staged-only spelling; the mandated command uses `--staged`, which is
# unambiguous either way, and `--worktree` below is matched long-form for the same
# reason `-W` alone cannot be trusted.
#
# AND THE EXCLUSION'S WALK MUST NOT MATCH A BARE `--`, or the pathspec separator
# itself counts as a token and a `--staged` sitting AFTER it satisfies the
# present-test: `git restore -- --staged <path>` then reads as staged-only while
# restoring the working tree. The walk therefore accepts a flag (dashes THEN a
# letter) or a bare value token, and a bare `--` is neither — so `--staged -- <path>`
# (the mandated staged-only form) still matches and `-- --staged <path>` cannot.
#
# The value-token alternative is why the walk is not flags-only: `--source HEAD
# --staged <path>` spells its ref as a SEPARATE token, which is the form git's own
# documentation uses, and a flags-only walk stopped dead at `HEAD` and refused a
# staged-only command. Both spellings now allow, and `--source=HEAD` never broke.
#
# The `--worktree` veto is token-anchored (`[[:space:]]`, `=`, or end) rather than a
# bare substring, so a PATHSPEC that merely begins with those letters — `git restore
# --staged -- --worktree-ish.txt` — is not mistaken for the flag. Same class of bug
# as the bare `--` above, one field over: presence-anywhere is not presence-as-token.
if [ -z "$danger" ] && lc_match "${git_pfx}[[:space:]]+restore([[:space:]]|$)"; then
  if lc_match 'restore([[:space:]]+(--?[a-z][^[:space:]]*|[^-[:space:]][^[:space:]]*))*[[:space:]]+--staged([[:space:]]|$)' \
     && ! lc_match 'restore.*(--worktree([[:space:]]|=|$)|[[:space:]]-w([[:space:]]|$))'; then
    :   # staged-only: the index, not the working tree. Allowed.
  else
    danger="git restore over the working tree — discards uncommitted changes"
  fi
fi
# Shared stash — the stack is shared between the main checkout and every linked
# worktree of a clone, and concurrent sessions push and pop it. So `pop` can apply
# and DROP an entry belonging to someone else, and `drop`/`clear` destroy entries
# outright with no recovery.
#
# A BARE `git stash` is in the blocked set on purpose: it is an implicit push with no
# message, so the entry cannot be found by tag afterwards — which is what makes the
# safe form safe. `push`, `apply`, `list`, `show` and the deprecated `save` are
# allowed; `push -m <tag>` plus `apply <sha>` is the prescribed way to set work aside
# on a shared stack, and blocking it would push callers toward the bare commands
# this branch exists to stop.
if [ -z "$danger" ] && lc_match "${git_pfx}[[:space:]]+stash([[:space:]]|$)" \
   && ! lc_match 'stash[[:space:]]+(push|apply|list|show|save)([[:space:]]|$)'; then
  danger="git stash pop/drop/clear or a bare stash — the stash stack is shared across worktrees and sessions"
fi
# SQL DDL / mass delete — require a DB CLIENT at command position AND a destructive
# SQL verb, so `grep "DELETE FROM …"` / `rg "drop table"` (verb inside a search
# arg, no DB client at command position) do NOT false-positive.
sqlcli='(psql|mysql|mariadb|sqlite3?|mongosh|mongo|cockroach|clickhouse-client|duckdb|pgcli|mycli|usql|sqlcmd|psql|bq)'
if [ -z "$danger" ] && lc_match "${cpos}${sqlcli}([[:space:]]|$)" \
   && lc_match '(drop[[:space:]]+(table|database|schema)[[:space:]]|truncate[[:space:]]+(table[[:space:]]+)?[a-z0-9_"]|delete[[:space:]]+from[[:space:]])'; then
  danger="destructive SQL (DROP/TRUNCATE/DELETE FROM)"
fi
# Infra deletes / applies — CLI at command position (so `grep "terraform destroy"`
# does not match); rm/delete matched as whole tokens after the CLI (so `aws
# cloudformation …` / `aws s3 ls …farm…` do not false-positive); flags between the
# CLI and the verb allowed (`kubectl -n prod delete …`).
if [ -z "$danger" ] && lc_match "${cpos}(kubectl([[:space:]]+[^[:space:]]+)*[[:space:]]+delete|terraform[[:space:]]+(destroy|apply)|aws([[:space:]]+[^[:space:]]+)*[[:space:]]+(rm|delete|delete-[a-z])|gcloud([[:space:]]+[^[:space:]]+)*[[:space:]]+delete|az([[:space:]]+[^[:space:]]+)*[[:space:]]+delete)"; then
  danger="infrastructure delete/apply"
fi
# Migration apply — migration CLI at command position + a WRITE migrate verb;
# read-only status/list (`npm run db:migrate:status`, `… migrate status`) is
# excluded (the npm-run form requires the script name to END at `migrate`).
if [ -z "$danger" ] && { \
     lc_match "${cpos}(prisma[[:space:]]+migrate[[:space:]]+(deploy|reset)|drizzle-kit[[:space:]]+push|alembic[[:space:]]+(upgrade|downgrade)|knex[[:space:]]+migrate:latest|sequelize[[:space:]]+db:migrate([[:space:]]|\$)|flyway[[:space:]]+migrate([[:space:]]|\$)|atlas[[:space:]]+migrate[[:space:]]+apply|goose[[:space:]]+up|dbmate[[:space:]]+up)" \
  || lc_match "${cpos}(bundle[[:space:]]+exec[[:space:]]+)?rails[[:space:]].*db:migrate([[:space:]]|\$)" \
  || lc_match "${cpos}php[[:space:]]+artisan[[:space:]]+migrate([[:space:]]|\$)" \
  || lc_match "${cpos}(npm|pnpm|yarn)[[:space:]]+run[[:space:]]+[^[:space:]]*migrate([[:space:]]|\$)" ; }; then
  danger="database migration apply"
fi
# Deploy / publish — CLI at command position; the read-only `--dry-run` form is
# excluded (`npm publish --dry-run`, `vercel deploy --dry-run`).
if [ -z "$danger" ] \
   && lc_match "${cpos}((npm|pnpm|yarn)[[:space:]]+publish|vercel[[:space:]]+.*(--prod|deploy)|netlify[[:space:]]+deploy.*--prod|gh[[:space:]]+release[[:space:]]+create|docker[[:space:]]+push|fly[[:space:]]+deploy|railway[[:space:]]+up)" \
   && ! lc_match '\-\-dry-run'; then
  danger="deploy/publish (external side effect)"
fi

if [ -n "$danger" ]; then
  printf 'Blocked by priest-crusher-plugin (dangerous-ops guard): this command is OUTSIDE the safe action envelope for an unattended run.\n  Detected: %s\n  Command: %s\n\nAn autonomous priest-crusher run should not run destructive / irreversible / external-side-effect commands without a human eye. Options:\n  1. Surface this to the user and get explicit approval before running it out of band; OR\n  2. If this whole run is trusted to act externally, set unattended_external=true for the project (bash hooks/settings.sh set unattended_external true) and retry.\n' "$danger" "$cmd" >&2
  exit 2
fi

exit 0
