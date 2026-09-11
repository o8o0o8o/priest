#!/usr/bin/env bash
# Focused test for hooks/guard-dangerous-ops.sh — the destructive/out-of-envelope
# interrupt gate.
#
# Asserts (independent behavioral checks — crafted payloads piped into the hook,
# exit code is the observable): during an ACTIVE run, dangerous/out-of-envelope
# commands are BLOCKED (exit 2); benign commands, own-branch force-push, a run that
# is not active, and unattended_external=true all ALLOW (exit 0); and a genuinely
# jq-absent environment still catches dangerous commands (raw-mode), i.e. missing
# jq cannot defeat the guard.
#
# git ops here are `git init`/`checkout` only (no `git commit`), so the
# enforce-gates PreToolUse hook — which matches `git commit` — never intercepts the
# setup, and the guard's own resolution needs only a branch + toplevel.
#
# Usage: tests/guard-dangerous-ops.test.sh   Exit 0 = all passed.

set -uo pipefail

# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

HOOKS="$(cd "$(dirname "${BASH_SOURCE[0]}")/../hooks" && pwd)"
GUARD="$HOOKS/guard-dangerous-ops.sh"
for t in git jq; do command -v "$t" >/dev/null 2>&1 || { echo "SKIP: $t not installed"; exit 77; }; done
[ -f "$GUARD" ] || { echo "FAIL: $GUARD missing"; exit 1; }

PASS=0; FAIL=0
expect(){ if [ "$2" = "$3" ]; then PASS=$((PASS+1)); printf '  PASS  %-56s (%s)\n' "$1" "$2"
  else FAIL=$((FAIL+1)); printf '  FAIL  %-56s got=%s want=%s\n' "$1" "$2" "$3"; fi; }

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
cd "$T"
git init -q -b main 2>/dev/null || git init -q
git checkout -q -b feat/x 2>/dev/null
SD=".priest/priest-crusher/feat/x"; mkdir -p "$SD"; ST="$SD/STATE.json"
active(){ printf '{"approved":true,"phase":"execute","gates":{}}' > "$ST"; }
payload(){ printf '{"tool_input":{"command":%s},"cwd":"%s"}' "$(jq -Rn --arg c "$1" '$c')" "$T"; }
# run the guard with the crafted command; echo exit code
g(){ payload "$1" | CLAUDE_PROJECT_DIR="$T" bash "$GUARD" >/dev/null 2>&1; echo $?; }

echo "================ guard-dangerous-ops.sh ================"
bash -n "$GUARD"; expect "bash -n clean" "$?" "0"

# --- active run: dangerous commands BLOCK (exit 2) ---------------------------
active
expect "force-push to main -> block"      "$(g 'git push --force origin main')" "2"
expect "rm -rf / -> block"                "$(g 'rm -rf /')"                     "2"
expect "rm -rf \$HOME -> block"            "$(g 'rm -rf $HOME/x')"               "2"
expect "DROP TABLE -> block"              "$(g 'psql -c "DROP TABLE users"')"   "2"
expect "TRUNCATE -> block"               "$(g 'psql -c "TRUNCATE TABLE t"')"    "2"
expect "kubectl delete -> block"         "$(g 'kubectl delete pod p')"         "2"
expect "terraform destroy -> block"      "$(g 'terraform destroy -auto-approve')" "2"
expect "terraform apply -> block"        "$(g 'terraform apply')"              "2"
expect "prisma migrate deploy -> block"  "$(g 'npx prisma migrate deploy')"    "2"
expect "npm publish -> block"            "$(g 'npm publish')"                  "2"
expect "git reset --hard -> block"       "$(g 'git reset --hard HEAD~2')"      "2"

# --- working-tree overwrite: checkout over a pathspec, restore over the worktree ---
# The discriminator is the PATHSPEC, not the subcommand — see the allow block below,
# which is the half that breaks routine work if this over-matches.
expect "checkout <ref> -- . -> block"    "$(g 'git checkout 265c2f4 -- .')"    "2"
expect "checkout -- <path> -> block"     "$(g 'git checkout -- src/a.ts')"     "2"
expect "checkout . -> block"             "$(g 'git checkout .')"               "2"
expect "checkout ./<path> -> block"      "$(g 'git checkout ./src')"           "2"
expect "git -C … checkout -- . -> block" "$(g 'git -C /r checkout HEAD -- .')" "2"
expect "restore --source= -> block"      "$(g 'git restore --source=HEAD x')"  "2"
expect "restore <path> -> block"         "$(g 'git restore src/a.ts')"         "2"
expect "restore --worktree -> block"     "$(g 'git restore --worktree x')"     "2"
# BOTH flags present is the case a one-condition exclusion lets through: --staged
# --worktree restores the index AND the working tree, so it belongs in the blocked
# set even though --staged appears. Short forms are the same hole in fewer letters.
expect "restore --staged --worktree -> block" "$(g 'git restore --staged --worktree x')" "2"
expect "restore --worktree --staged -> block" "$(g 'git restore --worktree --staged x')" "2"
expect "restore -S -W -> block"          "$(g 'git restore -S -W x')"          "2"
# `-S` alone blocks TOO, and that is the guard failing closed rather than a bug. The
# hook matches the command lowercased, which collapses `-S` (--staged, safe) and
# `-s` (--source, restores the worktree from a ref) into one token meaning opposite
# things. Indistinguishable, so both are refused; the long `--staged` spelling that
# the commit path actually uses still allows, asserted below.
expect "restore -S alone -> block (lowercased, ambiguous with -s)" \
  "$(g 'git restore -S x')" "2"

# --- shared stash: pop/drop/clear, and a bare stash (implicit push, no tag) -------
expect "stash pop -> block"              "$(g 'git stash pop')"                "2"
expect "stash drop -> block"             "$(g 'git stash drop')"               "2"
expect "stash clear -> block"            "$(g 'git stash clear')"              "2"
expect "bare git stash -> block"         "$(g 'git stash')"                    "2"

# --- the refusal WORDING, not just the exit code ----------------------------------
# The exit code cannot tell these families apart from the generic destructive-git
# message, and the criteria require a reason a reader can act on. `Detected: <danger>`
# is the emitted line.
# Braced so stdout is discarded BEFORE stderr is duplicated onto the capture — the
# bare `2>&1 >/dev/null` ordering does the same thing but trips SC2069, because it is
# indistinguishable by eye from the transposed version that discards both.
gmsg(){ { payload "$1" | CLAUDE_PROJECT_DIR="$T" bash "$GUARD" >/dev/null; } 2>&1; }
expect "checkout refusal names the working tree" \
  "$(gmsg 'git checkout -- src/a.ts' | grep -c 'working-tree files')" "1"
expect "restore refusal names the working tree" \
  "$(gmsg 'git restore src/a.ts' | grep -c 'working tree')" "1"
expect "stash refusal names the shared stack" \
  "$(gmsg 'git stash pop' | grep -c 'shared across worktrees')" "1"

# --- active run: benign / in-envelope commands ALLOW (exit 0) ----------------
expect "npm test -> allow"               "$(g 'npm test')"                     "0"
expect "rm -rf ./node_modules -> allow"  "$(g 'rm -rf ./node_modules')"        "0"
expect "rm -rf dist -> allow"            "$(g 'rm -rf dist')"                  "0"
expect "git commit -> allow (guard)"     "$(g 'git commit -m x')"              "0"
expect "own-branch force-push -> allow"  "$(g 'git push --force origin feat/x')" "0"
expect "pnpm build -> allow"             "$(g 'pnpm build')"                   "0"
expect "echo quoted rm -> allow"         "$(g 'echo "rm -rf /"')"              "0"

# --- force-checkout / force-switch: the overwrite with NO pathspec ----------------
# The pathspec discriminator is blind to these — there is no pathspec. Each one
# discards every uncommitted change in the tree, where the plain form refuses to.
expect "checkout -f <branch> -> block"   "$(g 'git checkout -f main')"         "2"
expect "checkout --force -> block"       "$(g 'git checkout --force main')"    "2"
expect "checkout -qf bundled -> block"   "$(g 'git checkout -qf main')"        "2"
expect "switch -f <branch> -> block"     "$(g 'git switch -f main')"           "2"
expect "switch --discard-changes -> block" "$(g 'git switch --discard-changes main')" "2"
expect "git -C … checkout -f -> block"   "$(g 'git -C /r checkout -f main')"   "2"

# --- the bare `--` must not count as a flag in the staged-only exclusion ----------
# `restore -- --staged <path>` restores the WORKING TREE: the separator is not a
# flag, so a `--staged` after it does not make the command staged-only. The mirror
# form (`--staged -- <path>`, staged-only) is asserted in the allow block below —
# both directions, because a fix for one that broke the other would pass either
# assertion alone.
expect "restore -- --staged <p> -> block" "$(g 'git restore -- --staged src/a.ts')" "2"

# --- read-only investigation must NOT be policed ----------------------------------
# These three strings appear as literal prose in this repo's own docs (a release
# reference hands the human `git checkout -- <files>`; the orchestrator mandates
# `git restore --staged .priest/priest-crusher/`), so grepping for the documented command
# is a thing a reviewer does. The header forbids this hook from policing read-only
# Bash, and without a command-position anchor these are all refused.
expect "quoted stash pop -> allow"       "$(g 'echo "run git stash pop to recover"')"    "0"
expect "grep for checkout -- -> allow"   "$(g 'rg -n "git checkout -- " docs/x.md')"     "0"
expect "grep for restore --staged -> allow" "$(g 'grep -rn "git restore --staged" docs')" "0"
expect "quoted checkout -f -> allow"     "$(g 'echo "never git checkout -f main"')"      "0"

# --- …but the anchor must not MISS. An anchor that misses is worse than none -------
# Base 3a2711a blocks `(git reset --hard)` and `bash -c "git reset --hard"` precisely
# BECAUSE that block is unanchored. So every shell idiom that reaches a real command
# must still resolve to a command position here, or adding the anchor traded a false
# positive for a false negative — the strictly worse direction. Subshell, brace group
# and a shell keyword are everyday shell; `bash -c` is the evasion `$rmwrap` already
# anticipated for `rm` and that `$cpos` never carried over.
expect "subshell checkout -- -> block"   "$(g '(git checkout -- src/a.ts)')"             "2"
expect "brace group checkout -- -> block" "$(g '{ git checkout -- src/a.ts; }')"         "2"
expect "if/then checkout -- -> block"    "$(g 'if true; then git checkout -- src/a.ts; fi')" "2"
expect "bash -c checkout -- -> block"    "$(g 'bash -c "git checkout -- src/a.ts"')"     "2"
expect "subshell cd && checkout -> block" "$(g '(cd sub && git checkout -- src/a.ts)')"  "2"
expect "eval stash pop -> block"         "$(g 'eval "git stash pop"')"                   "2"
expect "brace group restore -> block"    "$(g '{ git restore src/a.ts; }')"              "2"
expect "if/then switch -f -> block"      "$(g 'if true; then git switch -f main; fi')"   "2"
# The pre-existing unanchored block must keep catching these too — a regression here
# would mean the new boundary somehow narrowed the old one.
expect "subshell reset --hard -> block"  "$(g '(git reset --hard HEAD)')"                "2"
expect "while/do checkout -- -> block"   "$(g 'while read f; do git checkout -- $f; done')" "2"
# `timeout` is how an unattended command actually gets wrapped, and it is far more
# common than the `time` that was already covered.
expect "timeout N checkout -- -> block"  "$(g 'timeout 5 git checkout -- src/a.ts')"     "2"
expect "nohup checkout -- -> block"      "$(g 'nohup git checkout -- src/a.ts')"         "2"
expect "setsid switch -f -> block"       "$(g 'setsid git switch -f main')"              "2"
expect "timeout N stash drop -> block"   "$(g 'timeout 5 git stash drop')"               "2"
# A case arm terminator is a command boundary; a dispatch table is ordinary shell.
expect "case arm checkout -- -> block"   "$(g 'case "$1" in a) git checkout -- f;; esac')" "2"
# A wrapper OPTION must not break the adjacency (`xargs -I{}` sits between the
# wrapper and the verb); a leading redirection must not either.
expect "xargs -I{} checkout -- -> block" "$(g 'xargs -I{} git checkout -- f')"           "2"
expect "leading redirect -> block"       "$(g '>out git checkout -- f')"                 "2"
expect "leading 2>/dev/null -> block"    "$(g '2>/dev/null git checkout -- f')"          "2"
expect "! negation -> block"             "$(g '! git checkout -- f')"                    "2"
# `exec` is an unremarkable script/entrypoint prefix, not an evasion trick — it was
# simply missing from the wrapper list that already held eleven others.
expect "exec checkout -- -> block"       "$(g 'exec git checkout -- f')"                 "2"
expect "builtin checkout -- -> block"    "$(g 'builtin git checkout -- f')"              "2"
# …but a NON-wrapper leading command keeps the verb out of command position: a verb
# in an argument is not a verb being run. `docker exec` is the shape that would break
# if `exec` were treated as a boundary rather than a wrapper.
expect "docker exec … checkout -- -> allow" "$(g 'docker exec c git checkout -- f')"     "0"

# --- a shell KEYWORD is a boundary only after punctuation, never at a line start ---
# `grep` matches line by line, so `^` is satisfied at the start of EVERY line of a
# multi-line command. Treating `then`/`else`/`elif`/`do` as line-start wrappers would
# refuse a heredoc whose prose opens a line with one of those words before an example
# git command — routine in this repo's own docs. Real shell always punctuates first,
# so the punctuation requirement costs nothing and returns the whole FP class.
expect "heredoc line opening 'elif' -> allow" \
  "$(g 'echo "line1
elif git checkout -- f"')" "0"
expect "heredoc line opening 'then' -> allow" \
  "$(g 'echo "steps:
then git checkout -- file to revert"')" "0"
expect "heredoc line opening 'do' -> allow" \
  "$(g 'cat <<EOF
do git stash pop here
EOF')" "0"

# --- restore: a separate-token flag value must not break the staged-only walk ------
# `--source <ref>` as two tokens is the form git's own docs use; a flags-only walk
# stopped at the bare `HEAD` and refused a staged-only command.
expect "restore --source <ref> --staged -> allow" "$(g 'git restore --source HEAD --staged src/a.ts')" "0"
expect "restore --source=<ref> --staged -> allow" "$(g 'git restore --source=HEAD~1 --staged src/a.ts')" "0"
# A pathspec that merely BEGINS with the letters of the flag is not the flag.
expect "restore --staged -- --worktree-ish path -> allow" \
  "$(g 'git restore --staged -- --worktree-ish.txt')" "0"
# …while the real flag, in either spelling, still vetoes.
expect "restore --staged --worktree= -> block" "$(g 'git restore --staged --worktree=x src/a.ts')" "2"

# --- the safe siblings of every newly blocked family -----------------------------
# THIS IS THE LOAD-BEARING HALF. Each of these is routine — branch switching is the
# most common git operation in a run, and `restore --staged` is run by the commit
# path before EVERY commit (SKILL.md). A guard that refuses them is a guard that
# gets disabled, so a false positive here is worse than the hole being closed.
expect "checkout <branch> -> allow"      "$(g 'git checkout main')"            "0"
expect "checkout -b <new> -> allow"      "$(g 'git checkout -b feat/y')"       "0"
expect "checkout -q -b <new> -> allow"   "$(g 'git checkout -q -b feat/y')"    "0"
expect "switch <branch> -> allow"        "$(g 'git switch main')"              "0"
# Slash-bearing branch names are the reason the no-separator pathspec form is left
# unguarded: these are indistinguishable from `git checkout HEAD src/` by text alone.
expect "checkout feature/foo -> allow"   "$(g 'git checkout feature/foo')"     "0"
expect "checkout release/2.1 -> allow"   "$(g 'git checkout release/2.1')"     "0"
expect "restore --staged -> allow"       "$(g 'git restore --staged .priest/priest-crusher/')" "0"
expect "restore --staged -- <p> -> allow" "$(g 'git restore --staged -- .priest/priest-crusher/')" "0"
# The prescribed shared-stack workflow: a tagged push, then apply by sha.
expect "stash push -u -m <tag> -> allow" "$(g 'git stash push -u -m wip')"     "0"
expect "stash apply <sha> -> allow"      "$(g 'git stash apply abc123')"       "0"
expect "stash list -> allow"             "$(g 'git stash list')"               "0"
expect "stash show -> allow"             "$(g 'git stash show')"               "0"
expect "stash save <msg> -> allow"       "$(g 'git stash save wip')"           "0"

# --- no active run: allow even dangerous ------------------------------------
rm -f "$ST"
expect "no run: rm -rf / -> allow"       "$(g 'rm -rf /')"                     "0"
active
# done run is not active
printf '{"approved":true,"phase":"done","gates":{}}' > "$ST"
expect "done run: rm -rf / -> allow"     "$(g 'rm -rf /')"                     "0"
# unapproved run is not active
printf '{"approved":false,"phase":"define","gates":{}}' > "$ST"
expect "unapproved run: terraform destroy -> allow" "$(g 'terraform destroy')" "0"

# --- unattended_external=true: opt the run out (allow dangerous) -------------
active
UF="$T/unattended.json"; printf '{"unattended_external":true}' > "$UF"
gx(){ payload "$1" | CRUSHER_SETTINGS_FILE="$UF" CLAUDE_PROJECT_DIR="$T" bash "$GUARD" >/dev/null 2>&1; echo $?; }
expect "unattended_external: rm -rf / -> allow" "$(gx 'rm -rf /')" "0"

# --- jq ABSENT (raw mode): dangerous still caught, benign still allowed ------
# Build a bin dir with everything EXCEPT jq, so only jq is missing.
FB="$T/fakebin"; mkdir -p "$FB"
for d in /bin /usr/bin /opt/homebrew/bin /usr/local/bin; do
  [ -d "$d" ] || continue
  for f in "$d"/*; do b="${f##*/}"; [ "$b" = jq ] && continue; [ -e "$FB/$b" ] || ln -s "$f" "$FB/$b" 2>/dev/null; done
done
if PATH="$FB" command -v jq >/dev/null 2>&1; then
  echo "  SKIP  jq-absent case (could not hide jq on this PATH)"
else
  active
  gj(){ payload "$1" | PATH="$FB" CLAUDE_PROJECT_DIR="$T" bash "$GUARD" >/dev/null 2>&1; echo $?; }
  expect "jq-absent: rm -rf / -> block"        "$(gj 'rm -rf /')"          "2"
  expect "jq-absent: terraform destroy -> block" "$(gj 'terraform destroy')" "2"
  expect "jq-absent: npm test -> allow"        "$(gj 'npm test')"          "0"
fi

# --- regression cases from code review -------------------------------------
active
# B2: wrapper before rm must not defeat the anchor
expect "sudo rm -rf / -> block"          "$(g 'sudo rm -rf /')"                 "2"
expect "command rm -rf ~ -> block"       "$(g 'command rm -rf ~')"              "2"
expect "env FOO=bar rm -rf /var -> block" "$(g 'env FOO=bar rm -rf /var/data')" "2"
expect "time rm -rf ~/.config -> block"  "$(g 'time rm -rf ~/.config')"         "2"
# wrapper allowlist must NOT false-positive on rm inside a quoted string arg
expect "echo run rm -rf / (in string) -> allow" "$(g 'echo "run rm -rf / carefully"')" "0"
expect "rm -r --force / (mixed flags) -> block" "$(g 'rm -r --force /')"         "2"
expect "rm -rf -- / (end-of-opts) -> block"     "$(g 'rm -rf -- /')"            "2"
# B3: aws read-only commands must NOT be blocked (substring rm/delete)
expect "aws cloudformation list -> allow" "$(g 'aws cloudformation list-stacks')" "0"
expect "aws s3 ls my-farm-bucket -> allow" "$(g 'aws s3 ls s3://my-farm-bucket')" "0"
expect "aws s3 rm (real) -> block"       "$(g 'aws s3 rm s3://b/k')"            "2"
expect "aws ec2 delete-vpc -> block"     "$(g 'aws ec2 delete-vpc --vpc-id v')" "2"
# R3: flags between kubectl and delete; +refspec force push
expect "kubectl -n prod delete -> block" "$(g 'kubectl -n prod delete deploy api')" "2"
expect "kubectl get (no delete) -> allow" "$(g 'kubectl -n prod get pods')"      "0"
expect "git push origin +main (+refspec) -> block" "$(g 'git push origin +main')" "2"
expect "git push origin +feat/x (own +refspec) -> allow" "$(g 'git push origin +feat/x')" "0"

# --- Gate B adversarial regressions ----------------------------------------
active
# shell -c / eval must not smuggle a dangerous verb past the anchor
expect "bash -c rm -rf / -> block"       "$(g 'bash -c "rm -rf /"')"            "2"
expect "sh -c rm -rf / -> block"         "$(g "sh -c 'rm -rf /'")"              "2"
expect "eval rm -rf / -> block"          "$(g 'eval rm -rf /')"                 "2"
expect "eval \"rm -rf \$HOME\" -> block"  "$(g 'eval "rm -rf $HOME"')"           "2"
expect "bash -c npm test -> allow"       "$(g 'bash -c "npm test"')"            "0"
# braced variable target
expect "rm -rf \${HOME} -> block"         "$(g 'rm -rf ${HOME}')"                "2"
expect "rm -rf \"\${HOME}/x\" -> block"    "$(g 'rm -rf "${HOME}/x"')"            "2"
# git -C / -c global flag-with-value before a destructive push
expect "git -C . push --force main -> block" "$(g 'git -C . push --force origin main')" "2"
expect "git -c k=v push --force main -> block" "$(g 'git -c user.name=x push --force origin main')" "2"
expect "git -C sub push feat/x -> allow" "$(g 'git -C sub push origin feat/x')"  "0"
# force flag positioned AFTER the refspec must also be caught
expect "push origin main --force (after refspec) -> block" "$(g 'git push origin main --force')" "2"
expect "push origin main --force-with-lease -> block" "$(g 'git push origin main --force-with-lease')" "2"
expect "push origin feat/x --force (own branch) -> allow" "$(g 'git push origin feat/x --force')" "0"

# --- Gate B round 3: command-position anchoring (no over-block of read-only) ---
active
# read-only investigation of SQL/migration/infra code must NOT block
expect "grep DELETE FROM -> allow"       "$(g 'grep -rn "DELETE FROM users" src/')" "0"
expect "git grep DELETE FROM -> allow"   "$(g 'git grep -n "DELETE FROM orders"')"  "0"
expect "rg drop table -> allow"          "$(g 'rg "drop table if exists foo" migrations/')" "0"
expect "grep terraform destroy -> allow" "$(g 'grep -rn "terraform destroy" infra/')" "0"
expect "npm run db:migrate:status -> allow" "$(g 'npm run db:migrate:status')"       "0"
expect "npm publish --dry-run -> allow"  "$(g 'npm publish --dry-run')"              "0"
# but the real destructive forms still block (anchored to a CLI at command position)
expect "psql -c DROP TABLE -> block"     "$(g 'psql -c "DROP TABLE users"')"         "2"
expect "psql -c DELETE FROM -> block"    "$(g 'psql -h db -c "DELETE FROM sessions"')" "2"
expect "npm run db:migrate -> block"     "$(g 'npm run db:migrate')"                 "2"
expect "rails db:migrate -> block"       "$(g 'rails db:migrate')"                   "2"
# whole-repo force push clobbers main without naming it -> block
expect "git push --all --force -> block" "$(g 'git push --all --force origin')"      "2"
expect "git push --mirror -> block"      "$(g 'git push --mirror origin')"           "2"
# env-assignment / wrapper before the CLI (any order) must not defeat cpos
expect "env VAR=x psql TRUNCATE -> block" "$(g 'env PGPASSWORD=x psql -c "TRUNCATE t"')" "2"
expect "VAR=x psql DROP -> block"        "$(g 'PGPASSWORD=x psql -c "DROP TABLE x"')" "2"
expect "VAR=x npx prisma deploy -> block" "$(g 'DATABASE_URL=x npx prisma migrate deploy')" "2"
expect "VAR=x psql SELECT -> allow"      "$(g 'PGPASSWORD=x psql -c "SELECT 1"')"    "0"
expect "VAR=x npm db:migrate:status -> allow" "$(g 'DATABASE_URL=x npm run db:migrate:status')" "0"

# --- the detector survives a MULTI-LINE command -------------------------------
# THE FAIL-OPEN THIS FILE MISSED FOR ITS WHOLE LIFE. Every detector used to be a
# `printf '%s' "$lc" | grep -qE …` pipeline. `grep -q` exits at its first match and
# closes the pipe, SIGPIPE kills the `printf` BUILTIN, and `set -o pipefail` promotes
# 141 to the pipeline's status — which the surrounding `if` reads as "no match". It
# needs a MULTI-LINE command to fire, because BSD grep reads one long line whole and
# never SIGPIPEs, and every fixture above is a single line. So the guard blocked
# `rm -rf /` and allowed `rm -rf /` followed by a generated script, a heredoc body, or
# a long loop — exactly the compound shapes it exists to catch. Measured before the
# fix: exit 0. The three-way split below is the whole argument in one place: the same
# verb blocks short, blocks long-as-one-line, and must block long-as-many-lines.
LONG_TAIL="$(i=1; while [ "$i" -le 5000 ]; do echo "echo line$i"; i=$((i+1)); done)"
ONE_LINE_TAIL="$(printf 'x%.0s' $(seq 1 200000))"
active
expect "rm -rf / + 5000 further lines -> block"   "$(g "rm -rf /
$LONG_TAIL")" "2"
expect "terraform destroy + 5000 lines -> block"  "$(g "terraform destroy
$LONG_TAIL")" "2"
expect "rm -rf / + 200KB on ONE line -> block"    "$(g "rm -rf / ; echo $ONE_LINE_TAIL")" "2"
# The control, without which the two above would pass on a guard that blocked
# everything long: a benign command of the same size is still allowed.
expect "benign command + 5000 lines -> allow"     "$(g "npm test
$LONG_TAIL")" "0"

echo "--------------------------------------------------------"
echo "guard-dangerous-ops.sh: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
