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
`/bin/sh` (bash in POSIX mode), `biome` 2.x. Where behaviour is version-dependent the entry
says so — an unqualified claim about a tool is a claim about every version of it,
which is almost never what was measured.

---

## `sh` — `pipefail` + `grep -q` fails a pipeline that *did* match

`grep -q` exits at the first match without draining its input. The writer
upstream then dies of `SIGPIPE` (141), and `set -o pipefail` reports the
**pipeline** as failed — so a search that succeeded reads as a search that found
nothing.

The trap is that it fires **only when `grep` leaves before the writer has
finished** — so it is a property of *where the match falls*, not of the input's
size alone. The same command, the same stream, three match positions:

```console
$ bash -c 'set -uo pipefail; seq 1 100000 | grep -q "^1$";     echo $?'
141          # matched line 1, and seq still had 99,999 lines to write
$ bash -c 'set -uo pipefail; seq 1 100000 | grep -q "^100000$"; echo $?'
0            # matched the last line — seq was already done
$ bash -c 'set -uo pipefail; seq 1 100000 | grep -q "^nope$";   echo $?'
1            # no match, so grep read to EOF: the honest "not found"
```

Which is why it is worse than a plain bug: a check written when the match was
near the end, or when the input was one buffer's worth, works — and starts
failing the day the file grows or the matching line moves earlier. Note the last
line above: the **failure** case is the one that stays correct, so the trap only
ever shows up as a false negative.

Line structure matters for the same reason. A single long line cannot trip it,
because `grep` cannot match until it has read the whole line, by which point the
writer is done:

```console
$ bash -c 'set -uo pipefail; v=$(head -c 70000 /dev/zero | tr "\0" a); printf "%s" "$v" | grep -q a; echo $?'
0            # 70 KB, one line — no early exit is possible
$ bash -c 'set -uo pipefail; seq 1 5000 | grep -q "^1$"; echo $?'
141          # 24 KB, 5000 lines — early exit, and the writer is mid-flight
```

```console
$ bash -c 'set -uo pipefail; printf "1\n" | grep -q "^1$"; echo $?'
0            # short input: the writer finished first

$ bash -c 'set -uo pipefail; seq 1 100000 | grep -q "^1$"; echo $?'
141          # same match, same code — SIGPIPE, and pipefail surfaces it
```

**Capturing to a variable first does not help**, which is the correction worth
having: the obvious fix keeps the pipe and therefore keeps the bug.

```console
$ bash -c 'set -uo pipefail; v="$(seq 1 100000)"; printf "%s" "$v" | grep -q "^1$"; echo $?'
141          # `printf | grep -q` has the same shape and the same failure
```

Two shapes hold. Give the pipeline a reader that reaches EOF:

```console
$ bash -c 'set -uo pipefail; seq 1 100000 | grep -c "^1$" >/dev/null; echo $?'
0
```

…or use no pipe at all, which is preferable when the text is already in a
variable, because it cannot regress as the input grows:

```console
$ bash -c 'set -uo pipefail; v="$(seq 1 100000)"; case "$v" in *"1"*) echo 0 ;; *) echo 1 ;; esac'
0
```

The same applies to every early-exiting reader — `head`, `grep -m1`, `sed q` —
and to `awk … | grep -q`, which is how it is usually met in a test file.

**Check what `grep` resolves to before trusting your own measurement.** Some
environments define a `grep` *shell function* that dispatches to another
implementation. It applies in the interactive shell but not inside `sh -c`/`bash -c`,
so `grep --version` typed at a prompt can describe a different program than the one a
script just ran — and the version line in a note like this one is then wrong about
what was tested. Resolve it with `type grep` and `/usr/bin/grep --version`.

Measured on `GNU bash 3.2.57(1)-release (arm64-apple-darwin25)`. The exit status
is `128 + SIGPIPE`, so `141` assumes `SIGPIPE == 13`, as it is on macOS and Linux.

*Why it bit: a test asserting that a validator PRINTS a particular line piped the
validator straight into `grep -q`. The line was printed and did match; the assertion
failed anyway. Its neighbours in the same file captured to a variable first and
passed — output small enough for capture to hide it — which made the failure look
like a bug in the validator rather than in the assertion. A later draft named capture
as the fix, and its own reproducer refuted it.*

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

## Tooling breaks in a git worktree nested inside its own clone

Two tools, two different mechanisms, one class: a config written for the clone
root does not mean the same thing when the working directory is
`<clone>/.claude/worktrees/<branch>/`. Both were found the hard way, in separate
runs.

**Ignore globs swallow the whole worktree.** A pattern meant to skip an agent's
scratch directory (`!**/.claude`) also matches every file inside a worktree living
under it — so the check examines **zero files**:

```console
$ mkdir -p bt/.claude/worktrees/wt/src bt/src && cd bt
$ echo '{"files":{"includes":["**","!**/.claude"]},"formatter":{"enabled":true}}' > biome.json
$ printf 'const x   =    1\n' > src/a.ts
$ printf 'const y   =    2\n' > .claude/worktrees/wt/src/b.ts

$ biome check .                      # from the clone root
  - src/a.ts                         # found, needs formatting

$ cd .claude/worktrees/wt
$ biome check . --config-path=../../..
Checked 0 files in 177µs. No fixes applied.
  × No files were processed in the specified paths.
$ echo $?
1
```

**Failure direction — and this is the part to get right.** Biome is *well
behaved*: it exits **1** and says "No files were processed", so a check run this
way fails loudly rather than passing vacuously. The hazard is not a false green
from the tool; it is (a) a wrapper script or CI step that treats "nothing to do"
as success, and (b) a developer running the repo's `format` task inside a
worktree, getting silence, and assuming the tree is clean — the unformatted code
surfaces much later, somewhere else. Do not assume every tool is this polite:
check your own tool's exit code for the zero-file case before relying on it.

**Plugin resolution finds two configs.** Separately, `eslint` in a nested
worktree discovers the config of both trees and cannot resolve shared plugins
uniquely:

```
npx eslint .                                   # fails: plugin resolved twice
npx eslint --resolve-plugins-relative-to . .   # resolves against this tree only
```

This half is a **recipe, not a verified reproducer** — it needs a real nested
worktree with installed plugins, and the flag's behaviour has changed across
eslint major versions. Confirm against yours.

**Rule:** create worktrees **outside** the clone if you can. If you cannot, then
for every lint/format/scan tool in the repo, check what it does from inside one —
and assert the file count, not just the exit code. A tool that reports zero files
is reporting that it looked nowhere.

*Measured: biome 2.x from a real monorepo checkout; the eslint half on a separate
run and not re-verified here.*

---

## `grep` — filtering a test's output can hide the lines you are inspecting

A failing assertion often prints a **header** and then indented **detail** beneath
it. Grepping that output for the header's wording keeps the header and drops the
detail — so the failure looks like it printed nothing, and the natural conclusion
is that the *diagnostic* is broken rather than the *filter*.

```console
$ cat > /tmp/t.sh <<'EOF'
printf 'FAIL tables differ\n'
printf '  only in A:\n'
printf '    alpha\tone\n'
printf '  only in B:\n'
printf '    alpha\ttwo\n'
EOF

$ sh /tmp/t.sh | grep -E 'FAIL|only in'
FAIL tables differ
  only in A:
  only in B:
                      # the two detail lines are GONE — the report looks empty

$ sh /tmp/t.sh | grep -A2 -E 'FAIL'
FAIL tables differ
  only in A:
    alpha	one       # -A/-B/-C keep the surrounding lines
```

The detail lines contain neither `FAIL` nor `only in`, so they never match. Nothing
warns you: `grep` exits 0, having found the headers.

**So: never diagnose a diagnostic from filtered output.** Re-run it unfiltered, or
use `-A`/`-B`/`-C` and be sure the window covers the whole block. The cost of the
mistake is not the wasted minute — it is that a fix gets written for the wrong
cause, and the comment explaining that cause is then wrong forever.

*Measured: `ugrep 7.8.4` standing in as `grep` on macOS 26, `/bin/sh`. Version-independent
by construction — the detail lines simply do not contain the pattern, so any conforming
`grep` drops them. Not re-run under BSD or GNU grep, and the entry does not claim it was.*

---

## Markdown host + Mermaid — the host decodes HTML entities *before* Mermaid parses

A fenced ```` ```mermaid ```` block is not handed to Mermaid verbatim. A markdown
host that renders diagrams decodes HTML character references in the fence first,
and **Mermaid does not decode them itself** — so an entity written as an escape
arrives at the parser as the character it stands for. Escaping a quote inside a
node label with `&quot;` therefore produces a *bare* quote, which closes the
label early.

```console
$ printf 'A["div className=&quot;&quot; contributes nothing"]\n' > lbl.txt
$ python3 -c 'import html;print(html.unescape(open("lbl.txt").read()),end="")'
A["div className="" contributes nothing"]
$ python3 -c 'import html
a=open("lbl.txt").read()
print(a.count(chr(34)), "quotes authored ->", html.unescape(a).count(chr(34)), "after decode")'
2 quotes authored -> 4 after decode
```

Two of those four are now syntax the author never wrote. The observed host error
for that line was `Expecting 'SQE', 'DOUBLECIRCLEEND', 'PE', … got 'STR'` — the
parser reached the second quote, ended the label there, and met a string where a
shape terminator belongs.

**Failure direction: loud, but only in the host's renderer — i.e. after the change
has shipped.** Every local check passes, which is the trap. A harness that feeds
Mermaid the text *as authored* PASSES, because Mermaid never performs the decode
the host does; the harness disagrees with production on exactly the character
under suspicion, and it disagrees while printing a green result.

**Rule:** lint a fence against the **decoded** text, and keep code punctuation out
of node labels altogether. Paraphrase ("empty className") rather than escape.
Mermaid's own escape is `#quot;`, not `&quot;` — the `#` form survives the host's
decode pass because it is not an HTML entity. And when checking a fence
programmatically, reproduce the host's decode step first, or the check is a
component test standing in for a pipeline it does not model.

*Measured on: Python 3.11.9 (`html.unescape`, which implements the WHATWG named
and numeric reference tables the hosts use). The parser-side half is the error
text a host actually returned, quoted above, not a local measurement.*

*Why it bit: a diagram in a PR body shipped unrenderable, and no check could see
it — the body is not part of a diff, so a pipeline whose every gate reads
`git diff <base>` never reads it at all.*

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
