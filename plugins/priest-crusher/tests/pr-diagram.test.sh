#!/usr/bin/env bash
# Focused test for hooks/validate-pr-diagram.sh and hooks/lib/mermaid-lint.awk.
#
# THE REGRESSION THIS PINS. A run shipped a PR whose `## Change diagram` was a
# GitHub parse error (`got 'STR'`), because the block was authored with `&quot;`
# around a code fragment. GitHub decodes HTML entities in the fence BEFORE
# Mermaid parses; Mermaid never decodes them itself. The first fixture below is
# that block, and the first assertion is that it is refused.
#
# It also pins the mistake made while DEBUGGING it, which is the more useful
# half: a harness fed Mermaid the text as authored, passed, and was believed
# over the correct reasoning. So `broken.md` is asserted to fail specifically on
# the DECODED text (rule `text-after-label`, which only exists after decoding),
# and `entity-safe.md` is asserted to PASS — entities that decode to `<`, `>`
# or `&` render correctly, six tracked files rely on it, and a linter that
# blocked them would be switched off within a week.
#
# Also asserted: the false-positive floors — every tracked mermaid fence in this
# repo lints clean, a correctly quoted label is not a finding, and the four cases
# the first version of the linter got wrong (trailing `;` on `end`, CRLF input, a
# multi-line `@{ … }` block, and a `---` frontmatter block that silently switched
# every flowchart rule off) — plus the scope guard (only body-posting `gh`
# commands are scanned), fail-open on a body the hook cannot read, the no-jq
# degraded path, and registration at all three sites.
#
# Usage: tests/pr-diagram.test.sh   Exit 0 = all passed.

set -uo pipefail

# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SH="$REPO/hooks/validate-pr-diagram.sh"
AWKLIB="$REPO/hooks/lib/mermaid-lint.awk"
command -v jq >/dev/null 2>&1 || { echo "SKIP: jq not installed"; exit 77; }
[ -f "$SH" ]     || { echo "FAIL: $SH missing"; exit 1; }
[ -f "$AWKLIB" ] || { echo "FAIL: $AWKLIB missing"; exit 1; }

PASS=0; FAIL=0
expect(){ if [ "$2" = "$3" ]; then PASS=$((PASS+1)); printf '  PASS  %-52s (%s)\n' "$1" "$2"
  else FAIL=$((FAIL+1)); printf '  FAIL  %-52s got=[%s] want=[%s]\n' "$1" "$2" "$3"; fi; }

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT

# CLI mode: exit code only.
chk(){ bash "$SH" --check "$1" >/dev/null 2>&1; echo $?; }
# CLI mode: the rule names it fired, space separated, in order.
rules(){ bash "$SH" --check "$1" 2>&1 | sed -n 's/.*\[\([a-z-]*\)\].*/\1/p' | tr '\n' ' ' | sed 's/ $//'; }
# Hook mode: exit code for a Bash command.
hook(){ jq -nc --arg c "$1" '{tool_name:"Bash",tool_input:{command:$c}}' | bash "$SH" >/dev/null 2>&1; echo $?; }
# has <needle> <haystack> -> yes|no
has(){ case "$2" in *"$1"*) echo yes ;; *) echo no ;; esac; }

echo "================ validate-pr-diagram.sh ================"
bash -n "$SH"; expect "bash -n clean" "$?" "0"
awk -f "$AWKLIB" </dev/null >/dev/null 2>&1; expect "awk lib parses" "$?" "0"
expect "hook is executable" "$([ -x "$SH" ] && echo yes || echo no)" "yes"

# ---- fixture 1: the block that actually shipped -----------------------------
# Verbatim in SHAPE, with neutral labels: an entity-escaped quote inside a quoted
# label, and a `subgraph` whose `end` was dropped. Two independent defects, both
# invisible to every gate in the run because the commit was nine source files and
# carried no markdown. The original labels named another project's components and
# fields; the defect is in the punctuation, so nothing is lost by renaming them
# (see CLAUDE.md, "Never commit another project's identity").
cat > "$T/broken.md" <<'EOF'
The lede.

## Change diagram
```mermaid
flowchart LR
  subgraph Before
    A1[source<br/>1 field]
    A2["Before<br/>div className=&quot;&quot;<br/>contributes nothing"]

  subgraph After
    B1[source<br/>+ two fields]
    B1 --> B2[consumer]
  end
```
EOF
expect "shipped block is refused"            "$(chk "$T/broken.md")" "2"
r="$(rules "$T/broken.md")"
expect "…names the quote entity"             "$(has quote-entity "$r")"     "yes"
expect "…names the DECODED-text defect"      "$(has text-after-label "$r")" "yes"
expect "…names the unclosed subgraph"        "$(has unclosed-subgraph "$r")" "yes"

# ---- fixture 2: the same diagram, fixed -------------------------------------
cat > "$T/fixed.md" <<'EOF'
## Change diagram
```mermaid
flowchart TB
  subgraph Before
    direction LR
    A1["source · 1 field"]
    A2["consumer · empty className · contributes nothing"]
    A1 --> A2
  end
  subgraph After
    direction LR
    B1["source · + two fields"]
    B1 --> B2["consumer · resolves both to the wrapper"]
  end
  style B1 fill:#d2f8f2,stroke:#2ecfad
```
EOF
expect "the fixed diagram passes"            "$(chk "$T/fixed.md")" "0"

# ---- the false-positive floor ------------------------------------------------
# Entities that decode to something harmless must NOT be flagged. This is the
# half the first version of the linter got wrong, blocking six tracked files.
cat > "$T/entity-safe.md" <<'EOF'
```mermaid
flowchart TD
    Start(["/priest-crusher &lt;description&gt;"]) --> Recon["Recon · clarify Q&amp;A"]
    Recon --> Gate{{"HUMAN GATE<br/>FP &gt; 20%? STOP"}}
```
EOF
expect "harmless entities are not flagged"   "$(chk "$T/entity-safe.md")" "0"

# Directive lines carry their own quoting rules and must be exempt.
cat > "$T/directives.md" <<'EOF'
```mermaid
flowchart LR
  A["node"] -- "edge label" --> B(("round"))
  click A href "https://example.com" "a tooltip"
  classDef hot fill:#fee,stroke:#f00
  linkStyle 0 stroke:#333
  A@{ shape: rect }
```
EOF
expect "directives / edge labels are clean"  "$(chk "$T/directives.md")" "0"

# Non-flowchart diagrams: `end` closes a loop, and free text follows a colon.
cat > "$T/sequence.md" <<'EOF'
```mermaid
sequenceDiagram
    participant P as "priest"
    loop every gate
        P->>C: classify(stop)
    end
    Note over P: "answer" or escalate — both are recorded
```
EOF
expect "sequence diagram is not flowchart-linted" "$(chk "$T/sequence.md")" "0"

# Every mermaid fence tracked in this repo renders today. If a rule ever starts
# flagging one, that rule is wrong — this is the floor that says so.
tracked_fail=""
while IFS= read -r f; do
  grep -qE '^[[:space:]]*```+[[:space:]]*[mM]ermaid' "$REPO/../../$f" 2>/dev/null || continue
  bash "$SH" --check "$REPO/../../$f" >/dev/null 2>&1 || tracked_fail="$tracked_fail $f"
done < <(git -C "$REPO/../.." ls-files '*.md' '*.mmd' 2>/dev/null)
expect "every tracked fence lints clean"     "[$tracked_fail]" "[]"

# ---- the four false positives the first version shipped ----------------------
# Every one of these was a VALID diagram the linter blocked, or a real defect it
# waved through, and the original test suite passed with all four present — it
# asserted the broken fixture fails and the fixed one passes, and neither case
# touches any of them. They are pinned here because a blocking hook that fires on
# a good diagram is the failure mode that gets the hook switched off.
mmd(){ printf '%b' "$1" > "$T/probe.mmd"; }
probe(){ mmd "$1"; rules "$T/probe.mmd"; }

# Mermaid accepts a trailing semicolon; the `end` anchor did not.
expect "trailing semicolon on end"           "$(probe 'flowchart LR\n subgraph S\n  A["x"]\n end;\n')" ""
# A CRLF file left \r on every line, so `end\r` failed the anchor.
expect "CRLF file is not a false positive"   "$(probe 'flowchart LR\r\n subgraph S\r\n  A["x"]\r\n end\r\n')" ""
expect "CRLF still catches a real defect"    "$(probe 'flowchart LR\r\n A["x""y"] --> B\r\n')" "text-after-label"
# Mermaid v11's `A@{ … }` may span lines; a per-line bracket count cannot read it.
expect "multi-line @{} shape block"          "$(probe 'flowchart LR\n A@{\n  shape: rect\n }\n A --> B\n')" ""
expect "single-line @{} still scans"         "$(probe 'flowchart LR\n A@{ shape: rect }\n A --> B\n')" ""
# The worst of the four: frontmatter made `config:` the diagram type, `flow` went
# false, and EVERY flowchart rule switched itself off while the check exited 0.
expect "frontmatter does not disable the check" \
  "$(probe '---\nconfig:\n theme: dark\n---\nflowchart LR\n A["x""y"] --> B\n')" "text-after-label"
expect "frontmatter is not itself linted"    "$(probe '---\ntitle: "a [thing] (x"\n---\nflowchart LR\n A["ok"] --> B\n')" ""
# Frontmatter is anchored to the START of the fence. A `---` anywhere else must
# not skip the rest — that would be the same silent disable one level down.
expect "unterminated --- does not disable"   "$(probe 'flowchart LR\n---\n A["x""y"] --> B\n')" "text-after-label"
expect "stray --- mid-diagram stays clean"   "$(probe 'flowchart LR\n A["ok"] --> B\n---\n C["ok"] --> D\n')" ""
# A stray `end` with no `subgraph` is as much a parse error as a missing one.
expect "stray end with no subgraph"          "$(probe 'flowchart LR\n A --> B\n end\n')" "unclosed-subgraph"

# ---- individual rules --------------------------------------------------------
one(){ printf '```mermaid\nflowchart LR\n  %s\n```\n' "$1" > "$T/one.md"; rules "$T/one.md"; }
expect "bare quote inside a quoted label"    "$(one 'A["say "hi" now"] --> B')" "text-after-label"
expect "odd quote count"                     "$(one 'A["unclosed --> B')"       "unterminated-quote"
expect "unbalanced bracket"                  "$(one 'A[label --> B')"           "unbalanced-bracket"
expect "quote entity alone still fires"      "$(one 'A[&quot;x&quot;] --> B')"  "quote-entity"
expect "a plain unquoted label is fine"      "$(one 'A[plain label] --> B')"    ""
expect "a plain quoted label is fine"        "$(one 'A["plain label"] --> B')"  ""

# A bare .mmd needs no markdown wrapper — this is what Phase 5 step 2 checks.
printf 'flowchart LR\n  A["x""y"] --> B\n' > "$T/d.mmd"
expect "a bare .mmd is linted as a diagram"  "$(chk "$T/d.mmd")" "2"
printf 'flowchart LR\n  A["x"] --> B\n' > "$T/ok.mmd"
expect "a clean bare .mmd passes"            "$(chk "$T/ok.mmd")" "0"

# ---- LENGTH: the --check path failed open on a long file ---------------------
# `printf … | grep -qE` under `set -o pipefail` decided markdown-vs-bare here.
# `grep -q` exits at its first match, SIGPIPE kills the `printf` BUILTIN, 141
# becomes the pipeline status, the `if` reads it as no-match and set `raw=1` — so
# a markdown file WITH a fence was linted as one bare diagram, `kind` resolved to
# the first word of the prose, and every flowchart rule switched itself off.
#
# The trigger is length, and a short fixture cannot show it: the whole file fits
# in the pipe buffer before `grep` exits. Every assertion above is short, which is
# exactly why they all passed while the path Phase 5 actually runs was disarmed.
# These two are the same broken fence at two lengths, and they must agree.
fence_missing_end(){ # <n filler lines>
  {
    printf 'The lede.\n\n## Change diagram\n```mermaid\nflowchart LR\n'
    printf '  subgraph Before\n    A1["ok"]\n```\n\n'
    i=0; while [ "$i" -lt "$1" ]; do printf 'filler %s\n' "$i"; i=$((i+1)); done
  } > "$T/len.md"
}
fence_missing_end 0
expect "short file: missing end is caught"    "$(chk "$T/len.md")"   "2"
expect "…and the rule that caught it"         "$(rules "$T/len.md")" "unclosed-subgraph"
fence_missing_end 8000
expect "8000-line file: SAME verdict"         "$(chk "$T/len.md")"   "2"
expect "…and the SAME rule (flowchart rules still on)" "$(rules "$T/len.md")" "unclosed-subgraph"

# ---- hook mode: scope + the two body forms ----------------------------------
echo "---------------- hook mode ----------------"
expect "gh pr edit --body-file (broken)"     "$(hook "gh pr edit 77 --body-file $T/broken.md")"          "2"
expect "gh pr edit --body-file (fixed)"      "$(hook "gh pr edit 77 --body-file $T/fixed.md")"           "0"
expect "gh pr create --body-file (broken)"   "$(hook "gh pr create --title t --body-file $T/broken.md")" "2"
expect "gh pr create -F (broken)"            "$(hook "gh pr create -F $T/broken.md")"                   "2"
expect "gh pr comment --body-file (broken)"  "$(hook "gh pr comment 77 --body-file $T/broken.md")"       "2"
expect "gh issue create --body-file (broken)" "$(hook "gh issue create -F $T/broken.md")"                "2"

# Inline body — the form the sibling attribution hook covers and the file form
# it cannot. Both are covered here.
inline="$(printf 'gh pr create --title t --body "## Change diagram\n```mermaid\nflowchart LR\n  A[\"x&quot;y\"] --> B\n```\n"')"
expect "gh pr create --body inline (broken)" "$(hook "$inline")" "2"

# Scope guard: a command that is not posting a body is never scanned, even when
# the broken text is right there in its arguments.
expect "cat of the broken file passes"       "$(hook "cat $T/broken.md")"            "0"
expect "git commit passes"                   "$(hook "git commit -m 'feat: x'")"     "0"
expect "gh pr view passes"                   "$(hook "gh pr view 77")"              "0"
expect "gh pr merge passes"                  "$(hook "gh pr merge 77")"             "0"

# Fail-open on a body the hook cannot read: better a missed check than a run
# stalled over a file that was never seen.
expect "unreadable --body-file passes"       "$(hook "gh pr edit 77 --body-file /no/such/file.md")" "0"
expect "--body-file - (stdin) passes"        "$(hook "gh pr edit 77 --body-file -")"                "0"
expect "gh pr create --fill passes"          "$(hook "gh pr create --fill")"                        "0"

# Degraded path: no jq on PATH. The body-file path survives JSON escaping, so
# the file form is still checked.
nojq(){ jq -nc --arg c "$1" '{tool_name:"Bash",tool_input:{command:$c}}' \
  | env PATH=/usr/bin:/bin bash "$SH" >/dev/null 2>&1; echo $?; }
expect "no jq: body-file still blocked"      "$(nojq "gh pr edit 77 --body-file $T/broken.md")" "2"
expect "no jq: clean body-file still passes" "$(nojq "gh pr edit 77 --body-file $T/fixed.md")"  "0"

# A missing linter must allow the call rather than stall the run — and must not
# report clean either, which is why it exits before printing anything.
mv "$AWKLIB" "$AWKLIB.bak"
expect "missing linter fails open"           "$(hook "gh pr edit 77 --body-file $T/broken.md")" "0"
expect "missing linter prints no PASS"       "[$(bash "$SH" --check "$T/fixed.md" 2>&1)]"       "[]"
mv "$AWKLIB.bak" "$AWKLIB"

# ---- registration: three copies of one list, the installer's generated -----
echo "---------------- registration ----------------"
json_pre(){ jq -r '(.hooks.PreToolUse[0].hooks // []) | map(.command | sub(".*/hooks/"; "")) | index("validate-pr-diagram.sh") // -1' "$1" 2>/dev/null || echo -1; }
for f in hooks/hooks.json settings-fragment.json; do
  expect "$f: registered on PreToolUse/Bash" \
    "$([ "$(json_pre "$REPO/$f")" -ge 0 ] && echo yes || echo no)" "yes"
done
# install.sh GENERATES its block from hooks/hooks.json now, so it is read the way a
# user receives it — the JSON it prints — rather than grepped out of its source.
CLAUDE_DIR="$T/claude-install" bash "$REPO/install.sh" 2>/dev/null | awk '/^\{/,/^\}/' > "$T/install-hooks.json"
expect "install.sh: in the PreToolUse block" \
  "$([ "$(json_pre "$T/install-hooks.json")" -ge 0 ] && echo yes || echo no)" "yes"

# The step that writes the diagram must name the checker, or the CLI mode is a
# command nobody runs.
P5="$REPO/skills/priest-crusher/references/phase-5-handover.md"
# ---- the HOOK path, which every assertion above skips -----------------------
# `chk` calls `--check <file>`, so nothing here had ever exercised the stdin path or
# the scope guard that decides whether the hook engages at all. That guard was
# `printf '%s' "$cmd" | grep -qE … || exit 0` under `set -o pipefail`: grep exits at
# its first match and closes the pipe, SIGPIPE kills the `printf` BUILTIN, and
# pipefail promotes 141 to the pipeline's status, which `||` reads as "no match".
# It takes a MULTI-LINE command to fire — and here that is not an edge case, it is the
# SUBJECT, since a PR body carrying a Mermaid fence is necessarily several lines long.
# Measured with this file's own regex before the fix: the verb alone gave rc=0, the
# same verb with a 5000-line body gave rc=141 and the hook did nothing.
#
# Asserted in three directions, because the first alone would pass on a hook that
# blocked everything, and the second alone on one that blocked nothing.
hookrun(){ printf '{"tool_input":{"command":%s},"cwd":"%s"}' "$(jq -Rn --arg c "$1" '$c')" "$T" \
             | bash "$SH" >/dev/null 2>&1; echo $?; }
BROKEN_BODY="$(cat "$T/broken.md")"
FIXED_BODY="$(cat "$T/fixed.md")"
LONG_TAIL="$(i=1; while [ "$i" -le 5000 ]; do echo "detail line $i"; i=$((i+1)); done)"

if command -v jq >/dev/null 2>&1; then
  expect "hook path: broken fence in --body -> refused" \
    "$(hookrun "gh pr create --title t --body \"$BROKEN_BODY\"")" "2"
  expect "hook path: SAME body + 5000 further lines -> still refused" \
    "$(hookrun "gh pr create --title t --body \"$BROKEN_BODY

$LONG_TAIL\"")" "2"
  expect "hook path: valid fence + 5000 lines -> allowed" \
    "$(hookrun "gh pr create --title t --body \"$FIXED_BODY

$LONG_TAIL\"")" "0"
  expect "hook path: unrelated long command -> allowed" \
    "$(hookrun "npm test

$LONG_TAIL")" "0"
else
  printf '  skip  hook-path cases need jq\n'
fi

expect "phase-5 render check names the validator" \
  "$([ "$(grep -c 'validate-pr-diagram.sh' "$P5")" -ge 1 ] && echo yes || echo no)" "yes"

echo "validate-pr-diagram.sh: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
