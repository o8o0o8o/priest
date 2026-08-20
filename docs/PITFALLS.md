# PITFALLS — tool and language traps, with a reproducer for each

**This file is meant to be useful to someone who has never seen this project.**
Nothing in it names a repository, a client, a branch or a person. Every entry is
a property of a *tool* — `jq`, `awk`, `perl`, `sh`, `eslint` — so it applies
wherever that tool is used.

## The admission bar

An entry ships only with **a command a reader can run**, plus the versions it was
measured on. A citation to a commit is not enough here: a reader outside this
project cannot check it, and an unverifiable rule that reaches strangers is worse
than no rule — it is applied confidently, forever, by people with no way to tell
it is wrong.

The bar is not decoration. Drafting this file, one candidate rule — *"awk ERE
interval expressions are not portable"* — **failed its own reproducer** and had to
be rewritten (see the awk entry). It would have shipped as stated if the rule had
been trusted rather than run.

Measured on: `awk version 20200816` (BWK awk, macOS 26), `jq 1.7`, system `perl`,
`/bin/sh` (bash in POSIX mode). Where behaviour is version-dependent the entry
says so — an unqualified claim about a tool is a claim about every version of it,
which is almost never what was measured.

---

## `jq` — a bare `[]` iterates an object's *values*

`.[]` does not mean "iterate this array". It iterates an array **or** an object,
and on an object it yields the values. So a filter written for a list silently
accepts an object and keeps going, which turns a shape check into a no-op.

```console
$ jq -nc '{a:1,b:2} | [.[]]'
[1,2]
$ jq -nc '[{n:1},{n:2}] | [.[] | select(.n==1)] | length'
1
$ jq -nc '{"x":{"n":1}}  | [.[] | select(.n==1)] | length'
1          # an OBJECT where an array was required — same answer, no error
```

**Rule:** when the shape matters, assert it — `if type != "array" then error end`,
or `select(type=="array")`. A guard meant to reject an object-shaped input will
honour it instead.

*Why it bit: a permission grant recorded as an object rather than a list of
objects passed a check written to accept only a list.*

## `awk` — a terminator that does not match runs silently to EOF

A range extracted with a flag and a terminator pattern does not fail when the
terminator is wrong. It over-scopes to the end of the file and prints far more
than intended, with exit status 0 and nothing on stderr.

```console
$ printf 'A\nkeep1\nkeep2\nBOUNDARY\ndrop1\ndrop2\n' > sec.txt
$ awk '/^A$/{f=1;next} /^BOUNDARY$/{f=0} f' sec.txt
keep1
keep2
$ awk '/^A$/{f=1;next} /^BOUNDRY$/{f=0} f' sec.txt   # typo in the terminator
keep1
keep2
BOUNDARY
drop1
drop2
```

**Rule:** prefer a **literal** terminator over a pattern that can fail to match,
and assert the extracted region's size — not just its content. This is the reason
an interval-based terminator (`/^-{3,}$/`) is a hazard: **not** because intervals
are unsupported everywhere — the awk measured here supports them fine — but
because on an awk that lacks interval support the pattern silently never matches
and the extraction becomes the whole file.

*The original form of this rule claimed intervals are not portable. That claim
did not reproduce here. The hazard is the silent over-scope, which reproduces on
every awk.*

## `awk` — aborts on invalid multibyte input under a UTF-8 locale

A single stray byte makes `awk` abort the record under a UTF-8 locale. A scanner
built on `awk` therefore reports **nothing** for that line — which, for a
detector, reads as "clean".

```console
$ printf 'user\xffname: secret_KEY=abc123\n' > mb.txt
$ LC_ALL=C awk '/secret_KEY/ {print "FOUND: " $0}' mb.txt
FOUND: user?name: secret_KEY=abc123
$ LC_ALL=en_US.UTF-8 awk '/secret_KEY/ {print "FOUND: " $0}' mb.txt
awk: towc: multibyte conversion failure on: '?name: secret_KEY=abc123'
 input record number 1, file mb.txt
$ echo $?
2
```

**Rule:** pin `LC_ALL=C` for any `awk` used as a scanner or detector. Under the
default locale a file containing one invalid byte plus a real credential passes.

**This is the dangerous one in this file:** the failure direction is *toward*
passing, the exit status is non-zero but easy to discard in a pipeline, and the
message goes to stderr where a `$(...)` capture drops it.

## `perl` — `alarm 0` cancels the alarm, it does not fire immediately

`alarm 0` is the documented way to *disable* a pending alarm. So a timeout of `0`
means **no timeout at all** — and `0` passes any digits-only validator.

```console
$ perl -e 'alarm 0; $SIG{ALRM}=sub{die "fired\n"}; sleep 2; print "alarm 0 did NOT fire — it cancelled\n"'
alarm 0 did NOT fire — it cancelled
```

**Rule:** validate a timeout as **a positive integer**, not as digits. `^[0-9]+$`
accepts `0` and turns a bounded command into an unbounded one. Measured
consequence: a stub with a 60-second timeout ran without any bound at all.

## `sh -c` — a filename containing `$(...)` is executed

Interpolating a file list into a `sh -c` string re-parses it: the shell
word-splits it *and* performs command substitution. A filename is attacker- or
accident-controlled input in any repo that accepts contributions.

```console
$ f='$(echo INJECTED)'
$ sh -c "echo $f"
INJECTED
```

**Rule:** pass paths as **arguments**, never interpolated into the command
string — `sh -c 'cmd "$@"' _ "$file"`, or skip the shell entirely. And append
`--` only when the target list is non-empty: appended unconditionally it breaks
any command whose parser rejects a bare `--` with zero operands.

## `eslint` — a git worktree nested inside its own clone loads two configs

**This one is a recipe, not a one-liner**, and it is marked as such rather than
dressed up as a reproducer. In a worktree created *inside* the clone directory,
`eslint` discovers the config files of both trees and cannot resolve the shared
plugins uniquely.

```
# in a worktree at <clone>/.worktrees/<branch>
npx eslint .                                   # fails: plugin resolved twice
npx eslint --resolve-plugins-relative-to . .   # resolves against this tree only
```

**Rule:** either pass `--resolve-plugins-relative-to .`, or create worktrees
*outside* the clone. Version-dependent — the flag's behaviour has changed across
major eslint versions, so confirm against yours rather than trusting this line.

---

## Contributing an entry

1. **Run the reproducer, in a scratch directory, before writing it down.** One of
   the five candidates that started this file did not survive that step.
2. **Name the tool versions.** An unqualified claim is a claim about all versions.
3. **State the failure direction.** "Silently passes" and "loudly crashes" deserve
   different amounts of a reader's attention; say which one this is.
4. **No paths, no repo names, no branch names.** If the rule needs one to make
   sense, it belongs in a project-local lessons file instead — see
   [`LESSONS.md`](LESSONS.md), which holds exactly those and is not shareable.
5. **Delete an entry that stops reproducing.** A rule kept out of politeness is a
   rule someone will follow.
