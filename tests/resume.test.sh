#!/usr/bin/env bash
# tests/resume.test.sh — the priest-resume skill's contract.
#
# WHAT A TEST CAN AND CANNOT HOLD HERE, stated first because the split matters.
# A skill is prose a model follows; no test executes it. So this suite asserts two
# different KINDS of thing and does not pretend they are one:
#
#   1. BEHAVIOUR — the commands the skill is told to read really do produce what it
#      is told to read from them, over real fixtures built through bin/priest-dispatch.
#      A skill instructed to take the re-entry point from `priest-attach --json .next`
#      is only as good as that field, and this half tests that field.
#
#   2. INSTRUCTION — the skill's own text carries the clauses its criteria name: the
#      source it reads, the order it re-reads, the set it may offer, the verdict it
#      answers to. These are greps. A grep proves an instruction is PRESENT, never
#      that it is followed — which is why the behaviour half exists and why this file
#      says so rather than letting a reader assume more.
#
# The one thing no assertion here reaches: whether a model, handed the skill, does
# what it says. That is named in the plan as a limitation rather than implied away.

set -uo pipefail
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SKILL="$REPO/skills/priest-resume/SKILL.md"
CORE="$REPO/plugins/priest-crusher/skills/priest-crusher/SKILL.md"
PRIEST="$REPO/skills/priest/SKILL.md"
DISPATCH="$REPO/bin/priest-dispatch"
ATTACH="$REPO/bin/priest-attach"

command -v git >/dev/null 2>&1 || { echo "SKIP: git not installed"; exit 77; }
command -v jq  >/dev/null 2>&1 || { echo "SKIP: jq not installed";  exit 77; }
[ -f "$SKILL" ] || { echo "FAIL: $SKILL missing"; exit 1; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
export PRIEST_CONFIG=/dev/null

pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL %s\n' "$1"; }
# `is <label> <got> <want>` — the COMPARING form, added because this file's `ok` takes a
# label only while tests/gc.test.sh's takes three arguments and compares. Five assertions
# here were written in that other spelling and passed unconditionally; a suite that
# silently accepts a call it cannot honour is worse than one that errors.
is()  { if [ "$2" = "$3" ]; then ok "$1 ($2)"; else bad "$1 — got [$2], want [$3]"; fi; }
# NOT `printf … | grep -qF`. `-q` exits on the first match, the upstream printf takes
# SIGPIPE, and `set -o pipefail` turns a FOUND match into a failed pipeline — the
# hazard tests/no-silent-invocation.test.sh documents at its own grep_code helper,
# and which made four suites intermittently red before it was found. The text goes
# to a file and the file is grepped, with no pipe to break.
_hay="$TMP/.haystack"
has() { printf '%s' "$2" > "$_hay"
        if grep -F -- "$3" "$_hay" >/dev/null 2>&1; then ok "$1"; else bad "$1 — not found: $3"; fi; }
hasnt(){ printf '%s' "$2" > "$_hay"
        if grep -F -- "$3" "$_hay" >/dev/null 2>&1; then bad "$1 — present but should not be: $3"; else ok "$1"; fi; }

SK="$(cat "$SKILL")"

# ---------------------------------------------------------------------------
# A fixture clone with a real dispatch store.
# ---------------------------------------------------------------------------
FAKE="$TMP/repo"; mkdir -p "$FAKE"
( cd "$FAKE" && git init -q . && git commit -q --allow-empty -m x ) 2>/dev/null
mk() { "$DISPATCH" --open "$1" --repo "$FAKE" --quiet 2>/dev/null; }
nx() { "$ATTACH" --repo "$FAKE" --json 2>/dev/null | jq -r --arg i "$1" '.dispatches[]|select(.id==$i)|.next // ""'; }
orderof() { "$ATTACH" --repo "$FAKE" --json 2>/dev/null | jq -r --arg i "$1" '.dispatches[]|select(.id==$i)|(.order // []) | join(",")'; }

echo "== behaviour: every pipeline position has its own re-entry reading =="

# A dispatch with nothing recorded — the earliest position.
BARE="$(mk 'bare, nothing recorded')"
n_bare="$(nx "$BARE")"
[ -n "$n_bare" ] && ok "a bare dispatch reports a re-entry point" \
                 || bad "a bare dispatch reports a re-entry point (got empty)"

# A REAL decomposition, because `priest-dispatch --order` validates the order against
# `tasks[]` and refuses one it cannot check — a placeholder file makes every order
# assertion below pass vacuously by never recording an order at all. Both tasks
# depend on nothing, so the graph leaves the order free and `t2,t1` is a legal
# permutation that is NOT what an id-sorted default would produce. That is exactly
# the fixture AC 1 asks for: a recorded order differing from the derived one.
cat > "$TMP/decomp.json" <<'JSON'
{
  "assessment": {"verdict": "split-needed", "reason": "two independent pieces"},
  "tasks": [
    {"id": "t1", "title": "first piece", "tier": "standard", "difficulty": 2, "risk": 1,
     "acceptance": ["bash tests/X.test.sh exits 0 with the first piece asserted"],
     "depends_on": [], "writes": ["a.sh"]},
    {"id": "t2", "title": "second piece", "tier": "standard", "difficulty": 2, "risk": 1,
     "acceptance": ["bash tests/Y.test.sh exits 0 with the second piece asserted"],
     "depends_on": [], "writes": ["b.sh"]}
  ]
}
JSON
GATE="$(mk 'ripper ok, no order — the split gate')"
"$DISPATCH" --record "$GATE" --repo "$FAKE" --stage "ripper=ok:$TMP/decomp.json" --quiet 2>/dev/null
n_gate="$(nx "$GATE")"
has "the split gate is its own reading" "$n_gate" \
    "stand at the split gate: the decomposition is validated and no human has approved it yet"
[ "$n_gate" != "$n_bare" ] && ok "  and it differs from the bare reading" \
                           || bad "  and it differs from the bare reading (identical)"

# A stage recorded broken must not read as an artifact already produced.
BROKE="$(mk 'lurker invalid')"
"$DISPATCH" --record "$BROKE" --repo "$FAKE" --stage "lurker=invalid:$TMP/decomp.json" --quiet 2>/dev/null
n_broke="$(nx "$BROKE")"
hasnt "a broken stage does not read as already produced" "$n_broke" "already produced"
has   "  and it names the stage to re-run" "$n_broke" "lurker"

echo "== behaviour: the RECORDED order is what a resume reads =="

# THE FIXTURE THAT MATTERS. The recorded order is deliberately NOT the order a
# dependency-derived default would produce: t2 is recorded first. A resume that
# re-derived would name t1, which is the human's answer replaced by the default
# they chose instead of — silently, and visible only to someone who remembered.
ORD="$(mk 'recorded order differs from the default')"
"$DISPATCH" --record "$ORD" --repo "$FAKE" --stage "ripper=ok:$TMP/decomp.json" \
            --order t2,t1 --quiet 2>/dev/null
got_order="$(orderof "$ORD")"
[ "$got_order" = "t2,t1" ] && ok "the recorded order survives the round trip (t2,t1)" \
                           || bad "the recorded order survives the round trip — got '$got_order'"
n_ord="$(nx "$ORD")"
has   "the reading names the first child of the RECORDED order" "$n_ord" "t2"
hasnt "  and does not name the dependency default first" "$n_ord" "child t1"

# AND THE ARM THAT RANKS RECORDED CHILDREN, which is a different reading from the
# one above and the one where the bug was. `$children` iterates in the order the
# children were RECORDED; the human's order is `$ord`. So this fixture records t1
# first and t2 second under a recorded order of t2,t1 — a resume that ranked by the
# map would name t1, the default the human chose instead of.
for c in t1 t2; do
  mkdir -p "$TMP/pc-$c/.priest/priest-crusher/feat/child-$c"
  cat > "$TMP/pc-$c/.priest/priest-crusher/feat/child-$c/STATE.json" <<JSON
{"phase":"execute","expected_next_action":"auto-continue","title":"paused child $c"}
JSON
done
PAUSED="$(mk 'two paused children, recorded against the human order')"
"$DISPATCH" --record "$PAUSED" --repo "$FAKE" --stage "ripper=ok:$TMP/decomp.json" \
            --order t2,t1 --quiet 2>/dev/null
"$DISPATCH" --record "$PAUSED" --repo "$FAKE" --child t1 --run "feat/child-t1" \
            --worktree "$TMP/pc-t1" --quiet 2>/dev/null
"$DISPATCH" --record "$PAUSED" --repo "$FAKE" --child t2 --run "feat/child-t2" \
            --worktree "$TMP/pc-t2" --quiet 2>/dev/null
n_paused="$(nx "$PAUSED")"
has   "a paused child is ranked by the recorded order, not by insertion" "$n_paused" "child t2"
hasnt "  and the child recorded first does not lead"                     "$n_paused" "child t1"
has   "  and a paused child re-enters Phase 2, never Phase 1"            "$n_paused" "re-enter Phase 2"

# THE GLEANER READING, WHICH IS NOT RESUMABLE — and that is the whole point of the
# fixture. Gate A round 6 found gleaner was the one position of the five held by a bare
# word-grep, and driving it shows why that mattered: a split whose children have all
# finished and whose report never ran comes back `resumable: false`, so an entry rule
# keyed to `resumable` alone could never reach the bullet written for exactly this state.
for c in t1 t2; do
  mkdir -p "$TMP/gl-$c/.priest/priest-crusher/feat/done-$c"
  cat > "$TMP/gl-$c/.priest/priest-crusher/feat/done-$c/STATE.json" <<JSON
{"phase":"done","expected_next_action":null,"title":"a finished child $c"}
JSON
done
GL="$(mk 'every child finished, no issue report')"
"$DISPATCH" --record "$GL" --repo "$FAKE" --stage "ripper=ok:$TMP/decomp.json" \
            --order t1,t2 --quiet 2>/dev/null
"$DISPATCH" --record "$GL" --repo "$FAKE" --child t1 --run "feat/done-t1" \
            --worktree "$TMP/gl-t1" --quiet 2>/dev/null
"$DISPATCH" --record "$GL" --repo "$FAKE" --child t2 --run "feat/done-t2" \
            --worktree "$TMP/gl-t2" --quiet 2>/dev/null
n_gl="$(nx "$GL")"
r_gl="$("$ATTACH" --repo "$FAKE" --json 2>/dev/null \
        | jq -r --arg i "$GL" '.dispatches[]|select(.id==$i)|.resumable')"
has "a finished split still names the outstanding gleaner report" "$n_gl" "gleaner"
[ "$r_gl" = "false" ] \
  && ok "  and it is reported UNRESUMABLE, which is why the entry rule cannot key on resumable alone" \
  || bad "  expected resumable=false for a finished split, got '$r_gl'"

echo "== instruction: the skill reads, and does not re-derive =="

# GATE B'S TWO BLOCKERS, both reproduced against the real clone before they were fixed
# and both pinned here. They were one defect wearing two faces: the entry rule sorted on
# "does the STORE hold a resumable dispatch" when the picker's subject is "a RUN with no
# dispatch record", so one open dispatch anywhere hid every orphan — and Branch A then
# said "one block per dispatch" and acted on a singular `.next` with no step in between,
# so the skill picked a run for the human and started real work on it.
has "BOTH readings are taken, never one instead of the other" "$SK" '**Take both readings. Always.**'
# AND THE TWO SHAPES ARE NAMED. The rule now tells a reader to build one list out of two
# commands, so which shape each hands back stops being trivia: attach prints an object
# with a `dispatches` array, run-list a bare array. Both verified against the live
# commands, not against the prose.
has "  and names the shape each command returns"  "$SK" '`{store, dispatches: [...]}`'
# AND THAT THE TWO ARE SCOPED DIFFERENTLY. Gate B round 3: `priest-attach` takes --repo
# and `priest-run-list` does not, so a join across two clones covers nothing and every
# recorded child returns as a bare worktree. The instruction paired them as if the scopes
# matched.
has "  and that only attach takes --repo"        "$SK" '`priest-attach` takes `--repo`; `priest-run-list` does not'
# The Rules block claimed the skill computes nothing, which the unified list made false.
has "the Rules block owns the one derivation"    "$SK" '**What this skill does assemble is the one list**'
hasnt "  and no longer claims it computes none"  "$SK" 'This skill computes none of them'
has "  and says why choosing between them gets the second wrong" "$SK" \
    'choosing the dispatch reading *because a dispatch exists* hides every'
has "  and a run no dispatch covers is on the list"  "$SK" \
    'Any run `priest-run-list` offers that no dispatch on the list already covers'

# GATE B ROUND 2's SIX FINDINGS, every one of them introduced by round 1's own fix. They
# are pinned here because a restructure that closes two blockers by opening three is the
# failure this child has repeated most, and prose is where it keeps happening.
has "  covers is defined as branch == .run or .children[].run" "$SK" \
    'or any `.children[].run`'
has "  and says children[] is not the same set as .order"      "$SK" \
    '**`children[]` is not the same set as `.order`, and the gap is the dangerous one.**'
has "  and prefers the run over re-planning a stale record"    "$SK" \
    '**prefer the run row and say the record is stale**'
has "  and the order-missing split is a row too"               "$SK" \
    'children are recorded with **no order**'
has "  and says only the FIRST paused child is named"          "$SK" \
    '**And `.next` names only the FIRST paused child.**'
# REVIEW ROUND 3: two admitted rows had no downstream handling. The order-recovery row was
# admitted by the round-2 fix and the re-entry list — which claims each position has one —
# was never extended to meet it. And the unreadable record was admitted as SELECTABLE when
# priest-attach gives it no .task, no .updated_at and next: null, so nothing could label
# it, rank it or act on it.
has "  the order-recovery row has a re-entry"      "$SK" 'a split whose children are recorded with no order'
has "  the unreadable record is reported, not offered" "$SK" '**reported, never offered.**'
has "  and says why it cannot be a row"            "$SK" 'there is nothing to re-enter, so it'
has "  each row kind is labelled from its own fields"          "$SK" \
    '| a dispatch (`.dispatches[]`) | `.title` — its one-line name, never `.task` | `.next` — **verbatim**'
has "  and the run row from .title and .phase"                 "$SK" \
    '| a run (`priest-run-list`) | `.title` | `.phase`'
has "  the promoted question carries the cap it inherited"     "$SK" \
    '**Cap at about four**, most-recent activity first'
has "  and Branch B does not ask a second question"            "$SK" \
    'do **not** ask a second question here'
has "  and does not re-derive the set without covers"          "$SK" \
    'covered rows the one list deliberately removed'
has "the human picks, with no exception for a list of one" "$SK" \
    '**The human picks. This skill never picks for them, and there is no exception for a list'
has "  and the re-entry acts on the row THEY chose"  "$SK" \
    "the one the human picked, never a row you ranked first"

has "the skill reads priest-attach --json"        "$SK" 'priest-attach --repo <clone> --json'
has "  and the entry rule admits the unresumable gleaner reading" "$SK" \
    '`resumable: false` but whose `.next` still names gleaner'
has "  and says why keying on resumable alone is wrong" "$SK" 'finished run owes no phase, so `priest-attach` reports it unresumable'
has "the skill prints .next verbatim"             "$SK" '`.next` — **verbatim**, not re-worded'
has "the skill re-reads the recorded order"       "$SK" 'The order is READ, never recomputed'
has "  and says why re-deriving is wrong"         "$SK" 'the default they chose instead of'

# EVERY position .next can name — AND THE LOOP READS THE RE-ENTRY LIST, not the file.
# Gate A round 3 caught what a whole-file grep was worth here: `lurker` and `ripper`
# each appeared exactly once in the skill, inside one explanatory sentence, so the
# re-entry list could have been deleted entirely and every assertion still passed. The
# section is what the criterion is about, so the section is what gets searched.
RE="$(awk '/^### Then re-enter$/{f=1;next} /^#+ /{f=0} f' "$SKILL")"
[ -n "$RE" ] && ok "the skill has a 'Then re-enter' section to read positions from" \
             || bad "no 'Then re-enter' section — the position assertions below are vacuous"
for pos in lurker ripper 'split gate' 'an unstarted child' 'a paused child' gleaner; do
  has "the re-entry list names the '$pos' position" "$RE" "$pos"
done
# AND EACH BULLET IS ANCHORED TO SOMETHING ONLY IT SAYS. Naming the position is not
# enough: `split gate` also occurs inside the unstarted-child bullet, so deleting the
# gate's own bullet left all six green. A position's re-entry is what the criterion is
# about, so the re-entry is what each of these matches.
has "  the split gate's own re-entry"       "$RE" '→ put the decomposition in front of the user'
has "  the stage re-entry names its path"   "$RE" '→ run that stage, writing to the path'
has "  and gleaner's re-entry is the report" "$RE" '→ the report over the finished run'
# And the child position carries the one instruction that makes it different from the
# others: the criteria come from the split gate unchanged.
has "  and an unstarted child carries the approved criteria verbatim" "$RE" \
    'carrying the `acceptance[]` the split gate'

# THE GUARDRAIL THAT STOPS THIS CLASS, rather than another bullet found a round later.
# Two rounds running found the same defect — a row `priest-attach` can emit with no
# re-entry in a list that claims each position has one — and both times a grep for the
# bullet could not have caught it, because you cannot grep for a case nobody wrote a
# sentence for. So the reading is DRIVEN and its own text is what gets searched: build the
# bare dispatch, take the `.next` the command actually returns, and require the re-entry
# section to carry a phrase from it. The next arm added to priest-attach fails here.
n_bare_next="$(nx "$BARE")"
[ -n "$n_bare_next" ] || bad "the bare dispatch produced no .next to check the list against"
bare_phrase="$(printf '%s' "$n_bare_next" | sed -n 's/.*\(re-enter Phase 0c[^:.]*\).*/\1/p')"
# Compared against the section with its line wraps flattened: a phrase the skill states
# across two lines is the same statement, and a guardrail defeated by the width of a
# paragraph would be the same kind of false green it exists to prevent.
RE_FLAT="$(printf '%s' "$RE" | tr '\n' ' ' | tr -s ' ')"
[ -n "$bare_phrase" ] \
  && has "the re-entry list covers what a BARE dispatch's .next actually says" "$RE_FLAT" "$bare_phrase" \
  || bad "could not extract a phrase from the bare reading: $n_bare_next"
has "  and says every reported step is owed, none ranked" "$RE" 'all of them are owed'
# THE DISTINCTION, not just the two labels. priest-attach reports a paused child as
# `re-enter Phase 2`, and priest's own Phase 0a forbids re-opening Phase 1 there. The
# list gave the child ONE re-entry for two rounds, and the one it gave was Phase 1 —
# wrong for the commoner case, since a nine-way split spends most of its life with a
# child paused mid-run.
has "  and a paused child re-enters Phase 2 instead"  "$RE" '→ **Phase 2**, at the surface it is actually'
has "  and says why Phase 1 would be wrong there"     "$RE" 're-plan work'

echo "== instruction: the picker is a branch of THIS skill =="

has "the picker branch is in this file"           "$SK" 'Branch B — the picker'
# AND THE CALLER'S VERDICT DECIDES, which is the AP3 half of this criterion: a human
# typing /priest-crusher with no dispatcher anywhere must still reach a picker. The
# entry rule used to be unconditional on the dispatch store, so a clone holding any
# resumable dispatch handed Branch A to a caller that had already computed `picker`
# — and the workflow's hand-off only terminates because the picker enters the chosen
# worktree, which Branch A never does.
has "  and the picker verdict names this skill"      "$SK" 'this skill only on the **`picker`** verdict'
# THE VERDICT NARROWS THE INPUT; IT NEVER SKIPS THE QUESTION. Review round 3 found that
# scoping the list-building under "only when nobody named a branch" took the selection step
# off the picker route entirely — where Branch B then says the asking already happened and
# forbids asking, and "from the chosen run" consumes a choice nobody made. A regression
# against the skill this child deletes, which kept its question inside the picker.
has "  and the caller's answer narrows the input"   "$SK" 'that answer decides what goes on the list'
has "  and never skips the question"                "$SK" 'narrows the input; it never skips *Then ask*'
has "  and the picker route builds from runs alone" "$SK" 'the list is built from the **run reading alone**'
# ANCHORED, because the bare invocation occurs three times in the skill — the machine
# view, the selectable filter, and the read-nothing-yourself rule — so the needle passed
# without the picker branch's own line. Self-sweep, not a gate round.
has "  and enumerates through priest-run-list"    "$SK" 'priest-run-list --json       # the machine view of every run on the clone'
has "  and takes the selectable set from the JSON" "$SK" 'resumable == true and (.is_current | not)'

# AND THE FILTER IS RUN, not merely quoted. Gate A found this half was a grep where
# the plan promised a fixture: the skill SAYING the right jq filter is a different
# claim from that filter, over real rows, producing the right set. Three rows — done,
# current, resumable — and exactly one of them may be offered.
cat > "$TMP/runs.json" <<'JSON'
[ {"branch":"feat/finished","title":"finished","phase":"done","resumable":false,"is_current":false},
  {"branch":"feat/here","title":"the one I am in","phase":"execute","resumable":true,"is_current":true},
  {"branch":"feat/elsewhere","title":"pick me","phase":"gate-b","resumable":true,"is_current":false} ]
JSON
selectable="$(jq -r '[.[] | select(.resumable == true and (.is_current | not))] | map(.branch) | join(",")' "$TMP/runs.json")"
[ "$selectable" = "feat/elsewhere" ] \
  && ok "  and the filter, run over done+current+resumable rows, offers exactly the resumable non-current one" \
  || bad "  the filter offered '$selectable', want 'feat/elsewhere'"
n_sel="$(jq -r '[.[] | select(.resumable == true and (.is_current | not))] | length' "$TMP/runs.json")"
[ "$n_sel" = "1" ] && ok "    (exactly one, so neither the done nor the current run leaked in)" \
                   || bad "    the selectable set had $n_sel entries, want 1"
has "  and never offers a done or current run"    "$SK" \
    'offered as a resume target — the first has nothing to resume'
# The single-candidate rule MOVED when the selection was promoted to one question — it
# is stated once now, where the asking happens, and echoed in the Rules block. Both are
# asserted, because a rule stated in two places is how the two drift apart.
has "  and confirms even for a single candidate"  "$SK" 'there is no exception for a list'
has "  and the Rules block echoes it for entering" "$SK" 'Confirm before entering, always'
# THE WORKTREE-GONE SECTION, which described ONE shape where priest-attach reports two
# and named a field that is null in the only one reaching this branch. Code review found
# it as the same class round 7 closed for gleaner: a section listed is not a section
# routed to. Both shapes are asserted, because getting one right is how it went wrong.
has "the worktree-gone section routes a whole dispatch to Branch B" "$SK" \
    'that is not a Branch A record at all: it routes to **Branch B**'
has "  and reads a lost child through .children, not .worktree"     "$SK" \
    '`.children.<id>.state.worktree`, and `.unreadable_children` is the list'
# ---- the orphan recovery, DRIVEN (AC4) --------------------------------------
# The recovery is the one thing this skill does that writes to disk, and until now it was
# held by greps over its own prose. These two build a real orphan and run the steps.
ORPH="$TMP/orphan"; mkdir -p "$ORPH"
( cd "$ORPH" && git init -q -b main . \
  && git -c user.email=t@t -c user.name=t commit -q --allow-empty -m base ) 2>/dev/null
# A run that lived in a worktree which is then pruned, leaving its state behind in the
# main tree — exactly the shape priest-run-list reports as an orphan.
mkdir -p "$ORPH/.claude/worktrees"
( cd "$ORPH" && git worktree add -q .claude/worktrees/fix-lost -b fix/lost ) 2>/dev/null
mkdir -p "$ORPH/.priest/priest-crusher/fix/lost"
cat > "$ORPH/.priest/priest-crusher/fix/lost/STATE.json" <<'JSON'
{"phase":"execute","title":"an orphaned run","branch":"fix/lost",
 "expected_next_action":"auto-continue","effort":{"tier":"standard"}}
JSON
rm -rf "$ORPH/.claude/worktrees/fix-lost"
( cd "$ORPH" && git worktree prune ) 2>/dev/null

# Step 1 of the recovery: recreate the worktree from the surviving branch.
( cd "$ORPH" && git worktree add -q .claude/worktrees/fix-lost fix/lost ) 2>/dev/null
has "step 1 is a worktree add in the skill, not prose about one" "$SK" \
    'git worktree add ".claude/worktrees/<type>-<slug>" "<branch>"'
# EXACTLY ONE DESTRUCTIVE COMMAND IN THE FILE, at any indent. The gate pins the recovery
# block and says nothing about the rest of the document, so a second fenced block appended
# anywhere ships to a reader unread and a model following this skill runs what it finds.
# Counting `bash` fences was the wrong instrument and a false claim besides: this file ships
# five, four of them at column 0, which is the spelling an appended block would use. And
# the first version of THIS counted only a line's first word, so `cd "$x" && rm -rf .` kept
# the count at one — command position is what matters, not line position.
is "the skill issues exactly one destructive command" \
   "$(grep -cE '(^|[;&|(]|&&|\|\|)[[:space:]]*(rm|rmdir|mv|cp)[[:space:]]' "$SKILL")" "1"
is "step 1 actually recreated a worktree, not just a directory" \
   "$( [ -e "$ORPH/.claude/worktrees/fix-lost/.git" ] && echo worktree || echo plain-dir )" "worktree"
is "the orphan's branch ref survives its worktree" \
   "$( ( cd "$ORPH" && git rev-parse --verify --quiet fix/lost >/dev/null ) && echo yes || echo no)" "yes"

# Step 2, RUN FROM THE SKILL'S OWN BLOCK rather than hand-rolled. The first version of
# this fixture wrote its own `mkdir -p` + `cp -R` with a hardcoded destination and never
# read $SKILL — so deleting the recovery command from the skill left every assertion
# green. It asserted that `cp -R` works, which nobody doubted.
#
# The eight lines are lifted verbatim, the angle-bracket placeholders bound to this
# fixture, and executed. If the skill stops telling a reader to relocate the state, this
# stops relocating it and the assertions below fail.
NEWWT="$ORPH/.claude/worktrees/fix-lost"
# EXACTLY ONE BLOCK IN THE FILE. The extraction stops at the first match, so a duplicate
# above the real one is a hijack: the gate below validates the copy and the shipped step is
# unheld. Round 4 proved it by planting a byte-identical fence and then deleting the branch
# guard from the real block — every assertion stayed green.
is "the recovery block occurs exactly once in the skill" \
   "$(grep -c "^   br='<branch>'$" "$SKILL")" "1"
# AND NOTHING SITS ABOVE IT INSIDE THE FENCE. Uniqueness says nothing about what precedes
# the anchor, and the extraction starts AT the anchor — so a line planted between the
# fence and `br=` ships to a reader and is invisible to every assertion here.
is "  and the fence opens immediately above it" \
   "$(grep -B1 "^   br='<branch>'$" "$SKILL" | head -1)" '   ```bash'
# AND THE GUARD IS PINNED AGAINST THE FILE, not only against whatever the awk extracted.
has "the branch-name guard is in the skill itself" "$SK" \
    'case "$br" in ""|*[!A-Za-z0-9._/-]*)'

RECIPE_RAW="$(awk "/^   br='<branch>'/{f=1} f&&/^   \`\`\`/{exit} f{print; if (++n >= 10) exit}" "$SKILL" \
              | sed -e 's/^   //')"
bind_recipe() {  # bind_recipe <branch>
  printf '%s\n' "$RECIPE_RAW" \
    | sed -e "s|<newwt>|$NEWWT|g" \
          -e "s|<branch>|$1|g" \
          -e "s|<dirname of state_path>|$ORPH/.priest/priest-crusher/fix/lost|g"
}
RECIPE="$(bind_recipe 'fix/lost')"
is "the recovery's commands are extractable from the skill" \
   "$(printf '%s' "$RECIPE" | grep -c '^mv ')" "1"

# AND THE EXTRACTION IS GATED BEFORE IT RUNS, not described beside the thing that runs it.
# The security station put one line inside the skill's fenced block, watched it execute
# under the old `eval`, and watched every assertion here stay green — stderr was discarded
# and the only checks were reports, not gates. This repo has no CI and the suite is run by
# a human, so a docs-only edit was code execution as whoever typed `bash tests/run-all.sh`.
# AND THE PATHS ARE PINNED, NOT CLASSED. Excluding every expansion character still left
# both path regions free to be any path — `mv "docs"` in the skill passed all six patterns
# and moved the repository's docs/ into $TMP, which the EXIT trap deleted. The three
# assertions that noticed all run AFTER the move, which is the "detection after execution"
# this file condemns forty lines below. `cp -R` made that edit recoverable; the `mv` did
# not, so the move and this pin arrived together.
#
# BOTH COMMAND SUBSTITUTIONS ARE EXCLUDED, not only `$(…)`. The first version of these
# classes barred `$` and let the backtick through — and a backtick expands inside the same
# double quotes the patterns require, so a payload in the `mv` source line ran with the
# suite reporting 106 passed, 0 failed.
#
# LINE i MATCHES PATTERN i, BOTH ENDS ANCHORED, IN ORDER — not "the block contains these
# five shapes somewhere", which is what the first version asked and which is three
# questions short. A `…esac; touch X` appended to the guard line passed it with the suite
# fully green; so did a block with the guard moved below the `cp`.
BACKTICK='`'
# The two lines that carry a path are pinned to the paths this fixture binds, not to a
# character class. The class closed injection and left the `mv` SOURCE free to be any
# path at all — and `mv` deletes.
NEWWT_RX="${NEWWT//./\\.}"; ORPH_RX="${ORPH//./\\.}"
RECIPE_SHAPE=(
  "^br='[^']*'\$"
  '^case "\$br" in ""\|\*\[!A-Za-z0-9\._/-\]\*\) echo "unsafe branch name; stopping" >&2; exit 1;; esac$'
  "^\\[ -e \"$NEWWT_RX/\\.git\" \\] \\|\\| \\{ echo \"[^\"]*\" >&2; exit 1; \\}\$"
  "^\\[ \"\\\$\\(git -C \"$NEWWT_RX\" rev-parse --abbrev-ref HEAD 2>/dev/null\\)\" = \"\\\$br\" \\] \\|\\| \\{ echo \"[^\"]*\" >&2; exit 1; \\}\$"
  "^dest=\"$NEWWT_RX/\\.priest/priest-crusher/\\\$br\"\$"
  '^\[ -e "\$dest" \] && \{ echo "a run already sits at the destination; stopping" >&2; exit 1; \}$'
  '^mkdir -p "\$\(dirname "\$dest"\)"$'
  "^mv \"$ORPH_RX/\\.priest/priest-crusher/fix/lost\" \"\\\$dest\"\$"
)
# Echoes why it is not the block, and nothing when it is. A bare yes/no left a legitimate
# edit reading as `got [no], want [yes]` with no way to tell a stale pin from a breach.
recipe_shape_error() {
  local i=0 line
  while IFS= read -r line; do
    [ -n "${RECIPE_SHAPE[$i]:-}" ] || { printf 'line %d: the block has only %d lines' "$((i+1))" "${#RECIPE_SHAPE[@]}"; return 0; }
    grep -qE "${RECIPE_SHAPE[$i]}" <<< "$line" || { printf 'line %d does not match the block' "$((i+1))"; return 0; }
    i=$((i+1))
  done <<< "$1"
  [ "$i" -eq "${#RECIPE_SHAPE[@]}" ] || printf 'only %d of %d lines' "$i" "${#RECIPE_SHAPE[@]}"
}
RECIPE_WHY="$(recipe_shape_error "$RECIPE")"
is "the extracted recipe is exactly the block, line for line" "$RECIPE_WHY" ""
# EVERY COMMAND THE BLOCK INVOKES MUST EXIST WHERE A SKILL RUNS. This fixture used to
# define `priest_run_root` itself one line above the eval — which is exactly the
# environment a skill does NOT have, since the resolver is a function in lib/priest-lib.sh
# and no skill sources it. The recipe expanded to nothing and the assertions below passed
# on a stub. Supplying the environment is how a fixture hides a broken recipe; checking it
# is how it catches one. The check asks a clean shell, so a function defined here cannot
# answer for it. What it does NOT claim to be is complete: it reads a command at the start
# of a line and one after `$(`, which is every position these eight lines use and not
# every position shell has.
UNRESOLVED=""
for c in $( { printf '%s\n' "$RECIPE" | grep -oE '^[[:space:]]*[a-zA-Z_][a-zA-Z0-9_-]*[[:space:]]'
              printf '%s\n' "$RECIPE" | grep -oE '\$\([[:space:]]*[a-zA-Z_][a-zA-Z0-9_-]*' ; } \
            | sed -E 's/^\$\(//; s/^[[:space:]]*//; s/[[:space:]]*$//' | sort -u ); do
  # A CLEAN SHELL, not this one. `command -v` run here resolves a function defined in
  # this script — so re-adding the stub that hid the blocker would turn this green, and
  # the check would certify the same illusion it was written to break.
  env -i bash --noprofile --norc -c 'command -v "$1" >/dev/null 2>&1' _ "$c" \
    || UNRESOLVED="$UNRESOLVED $c"
done
is "every command in the recovery block resolves where a skill runs" "$UNRESOLVED" ""
# THE GATE'S OWN SELF-CHECK. A payload does not have to be a new line: a backtick inside
# either double-quoted path is a command substitution in a position the block legitimately
# has, and it got through an earlier set of patterns with the suite reporting 106 passed,
# 0 failed. Now that both paths are pinned rather than classed, this proves the stronger
# property — that NOTHING may be prepended to either path — and the backtick is the
# payload it is checked with.
for _line in 'dest="' 'mv "'; do
  is "  anything prepended to the ${_line%%[=\" ]*} path is rejected" \
     "$( [ -n "$(recipe_shape_error "$(printf '%s\n' "$RECIPE" \
          | sed "s|^$_line|$_line${BACKTICK}id${BACKTICK}|")")" ] \
        && echo rejected || echo accepted )" \
     "rejected"
done

# A CHILD SHELL, and only on a recipe that is exactly the block. `eval` ran it in this
# script's own shell with $REPO, $TMP and $PRIEST_CONFIG in scope.
[ -z "$RECIPE_WHY" ] && ( cd "$TMP" && bash -c "$RECIPE" ) 2>/dev/null
DEST="$NEWWT/.priest/priest-crusher/fix/lost"
is "the recovered worktree carries a readable STATE.json" \
   "$(jq -r '.phase' "$DEST/STATE.json" 2>/dev/null)" "execute"
is "  and it is the state for the now-current branch" \
   "$(jq -r '.branch' "$DEST/STATE.json" 2>/dev/null)" "fix/lost"
# AND THE ORIGINAL IS GONE, which is the half a copy does not deliver. The leftover's
# worktree_present flips true the moment step 1 recreates the worktree above it, so it
# stops reading as an orphan and starts reading as a second resumable run in the checkout
# it was rescued from — and both CLAUDE.md and the skill tell this act apart from the one
# the invariant forbids by exactly this: whether the original is still there.
is "  and the orphan's original directory is gone" \
   "$( [ -e "$ORPH/.priest/priest-crusher/fix/lost" ] && echo present || echo gone )" "gone"

# AND THE CONVENTION ITSELF IS CHECKED, because it is the one this child broke most. Every
# line in this file that runs the extracted block must carry `[ -z "$RECIPE_WHY" ] &&` — the
# canonical block being intact. Three fixtures shipped without it in one round and the fix
# for them missed a fourth, each time letting a line planted inside the fence execute on a
# plain `bash tests/run-all.sh`. A convention nobody checks is how that happened twice.
# Two gate spellings are equivalent and both are accepted: `$RECIPE_WHY`, which asks whether
# the SKILL's block is intact, and a direct `recipe_shape_error` on the recipe about to run.
# A line planted inside the fence reaches every binding, so either one refuses it.
UNGATED_RUNS="$(grep -n 'bash -c "\$[A-Z_]*RECIPE"' "${BASH_SOURCE[0]}" \
                | grep -cv -e '\[ -z "\$RECIPE_WHY" \] &&' -e '\[ -z "\$(recipe_shape_error' || true)"
is "every execution of the extracted block is gated" "$UNGATED_RUNS" "0"

# THE BRANCH-NAME GUARD, DRIVEN WITH A HOSTILE NAME. The security station showed that
# `git check-ref-format` rejects every traversal form and ACCEPTS `$ ( ) ; & |` — so the
# ordering that keeps the write inside the run root says nothing about what the line
# evaluates, and `<branch>` is an unvalidated `.branch` string out of the orphan's own
# STATE.json. A name that is both a valid ref and a substitution satisfies step 1.
EVIL_MARK="$TMP/evil-marker"
# GATED TOO, and that is not belt-and-braces. This call ran ungated, so a payload planted
# BEFORE the guard line executed here even while the gated call above refused it — and the
# assertion below still printed `refused`, which is detection after execution.
EVIL_RECIPE="$(bind_recipe "fix/\$(touch $EVIL_MARK)")"
[ -z "$(recipe_shape_error "$EVIL_RECIPE")" ] && ( cd "$TMP" && bash -c "$EVIL_RECIPE" ) >/dev/null 2>&1
is "a branch name carrying a command substitution is refused" \
   "$( [ -e "$EVIL_MARK" ] && echo ran || echo refused )" "refused"

# STEP 1 FAILING IS A REFUSAL, NOT A CARRY-ON. `mkdir -p` will happily materialise the
# destination as a plain untracked directory, and the `mv` then moves the orphan's only
# STATE.json into something no enumerator lists and no prune accounts for. Under `cp -R`
# the main copy survived that; as a `mv` it is the run, gone. Driven here because Gate B
# ran the shipped lines against a worktree that was never created and watched it happen.
# COMPOSITE, not guard-isolating: it stays green if either guard alone is removed, because
# a path that does not exist fails both. `PLAIN` isolates the `.git` test and `COLL` the
# branch test — those two are the ones a mutation map should read.
NOWT="$TMP/never-created"
NOWT_RECIPE="$(printf '%s\n' "$RECIPE_RAW" \
  | sed -e "s|<newwt>|$NOWT|g" -e "s|<branch>|fix/lost|g" \
        -e "s|<dirname of state_path>|$ORPH/.priest/priest-crusher/fix/lost|g")"
[ -z "$RECIPE_WHY" ] && ( cd "$TMP" && bash -c "$NOWT_RECIPE" ) >/dev/null 2>&1
is "with step 1 not done, the block refuses and leaves the run where it is" \
   "$( [ -e "$NOWT/.priest/priest-crusher/fix/lost/STATE.json" ] && echo moved || echo refused )" \
   "refused"

# AND THE ONE PAYLOAD THE BACKSTOP CANNOT STOP, driven rather than asserted in prose. A
# single quote closes `br='…'` and the substitution runs before the `case` sees anything;
# the `case` then inspects the harmless remainder and passes. This test exists to keep that
# limit visible: if it ever starts reporting `stopped`, the block gained a defence and the
# skill's ranking of pre-check over backstop needs revisiting.
QUOTE_MARK="$TMP/quote-marker"
# GATED ON THE CANONICAL BLOCK, like every other execution here — and that does not blunt
# it. $RECIPE_WHY asks whether the SKILL's block is intact, not whether this hostile binding
# of it is; so an untampered skill still runs this payload and still demonstrates the limit,
# while a tampered one runs nothing. Exempting this call was the hole: it was the fixture
# that still fired a planted line after the other three were gated.
QUOTE_RECIPE="$(bind_recipe "fix/'\$(touch $QUOTE_MARK)'x")"
[ -z "$RECIPE_WHY" ] && ( cd "$TMP" && bash -c "$QUOTE_RECIPE" ) >/dev/null 2>&1
is "  an apostrophe defeats the in-block backstop — the pre-check is the control" \
   "$( [ -e "$QUOTE_MARK" ] && echo "ran, as documented" || echo stopped )" \
   "ran, as documented"

# AND THE SLUG COLLISION, which is the case the first version of the check let through.
# `fix/lost` and `fix-lost` derive the same directory, so `git worktree add` exits 128 on
# an occupied path while the occupant's `.git` is right there — the old proxy passed, and
# the run landed inside a worktree on somebody else's branch with the original gone.
COLL="$TMP/collide"; mkdir -p "$COLL"
( cd "$COLL" && git init -q -b main . \
  && git -c user.email=t@t -c user.name=t commit -q --allow-empty -m base \
  && git branch fix-lost && git branch fix/lost \
  && mkdir -p .claude/worktrees \
  && git worktree add -q .claude/worktrees/fix-lost fix-lost ) 2>/dev/null
mkdir -p "$COLL/.priest/priest-crusher/fix/lost"
printf '{"phase":"execute","branch":"fix/lost"}\n' > "$COLL/.priest/priest-crusher/fix/lost/STATE.json"
is "  the collider really is a worktree on the other branch" \
   "$(git -C "$COLL/.claude/worktrees/fix-lost" rev-parse --abbrev-ref HEAD 2>/dev/null)" "fix-lost"
COLL_RECIPE="$(printf '%s\n' "$RECIPE_RAW" \
  | sed -e "s|<newwt>|$COLL/.claude/worktrees/fix-lost|g" -e "s|<branch>|fix/lost|g" \
        -e "s|<dirname of state_path>|$COLL/.priest/priest-crusher/fix/lost|g")"
[ -z "$RECIPE_WHY" ] && ( cd "$TMP" && bash -c "$COLL_RECIPE" ) >/dev/null 2>&1
is "  and the block refuses rather than moving the run into it" \
   "$( [ -e "$COLL/.priest/priest-crusher/fix/lost/STATE.json" ] && echo "left in place" || echo moved )" \
   "left in place"

# AND A PLAIN DIRECTORY AT THE SLUG, which is how `git -C` walking up to the enclosing
# checkout gets to answer for a worktree that does not exist. Built inside a real clone
# whose HEAD is on the branch being recovered, so the branch comparison alone would say yes.
PLAIN="$TMP/plain"; mkdir -p "$PLAIN"
( cd "$PLAIN" && git init -q -b fix/lost . \
  && git -c user.email=t@t -c user.name=t commit -q --allow-empty -m base \
  && mkdir -p .claude/worktrees/fix-lost ) 2>/dev/null
mkdir -p "$PLAIN/.priest/priest-crusher/fix/lost"
printf '{"phase":"execute","branch":"fix/lost"}\n' > "$PLAIN/.priest/priest-crusher/fix/lost/STATE.json"
is "  the enclosing checkout really is on the branch being recovered" \
   "$(git -C "$PLAIN/.claude/worktrees/fix-lost" rev-parse --abbrev-ref HEAD 2>/dev/null)" "fix/lost"
PLAIN_RECIPE="$(printf '%s\n' "$RECIPE_RAW" \
  | sed -e "s|<newwt>|$PLAIN/.claude/worktrees/fix-lost|g" -e "s|<branch>|fix/lost|g" \
        -e "s|<dirname of state_path>|$PLAIN/.priest/priest-crusher/fix/lost|g")"
[ -z "$RECIPE_WHY" ] && ( cd "$TMP" && bash -c "$PLAIN_RECIPE" ) >/dev/null 2>&1
is "  and a plain directory is refused, not treated as the worktree" \
   "$( [ -e "$PLAIN/.priest/priest-crusher/fix/lost/STATE.json" ] && echo "left in place" || echo moved )" \
   "left in place"

# THE REFUSAL. With the branch ref gone too there is nothing to recreate from, and the
# skill must say so rather than produce an empty worktree that reads as a run with no
# state — which is indistinguishable from a run that never existed.
GONE="$TMP/gone"; mkdir -p "$GONE"
( cd "$GONE" && git init -q -b main . \
  && git -c user.email=t@t -c user.name=t commit -q --allow-empty -m base ) 2>/dev/null
is "with the branch ref gone, worktree add refuses" \
   "$( ( cd "$GONE" && git worktree add -q .claude/worktrees/x fix/never-existed ) 2>/dev/null && echo added || echo refused)" \
   "refused"
has "  and the skill states that as the stopping condition" "$SK" \
    '**If the branch ref is gone too, the run'

# ---- AC1: the reconciliation is asserted, not commented ---------------------
# The criterion requires the chosen reconciliation be held by a test. These pin the three
# claims the skill makes at the recovery step, each anchored to a phrase unique to its own
# sentence.
has "the skill says a relocation is not an edit"     "$SK" 'It is a relocation, not an edit.'
has "  and why the run cannot do it itself"          "$SK" 'the state it needs in order to run.'
has "  and that the sweep does not read this file"   "$SK" '**It does not read this file.**'
# AND IT SPELLS THE PATH RATHER THAN CALLING lib/. The resolver is a shell function a
# skill cannot reach; the literal is what it would have returned into a freshly created
# worktree anyway. Pinned so the swap back is caught rather than re-argued.
has "the recovery spells the path, not a lib/ function" "$SK" 'dest="<newwt>/.priest/priest-crusher/$br"'
has "  and says why the resolver is not available here" "$SK" 'a skill cannot call it'

has "the orphan recovery relocates the run dir"   "$SK" 'This step is not optional'
# AND THE ORDERING THAT KEEPS THE WRITE INSIDE THE RUN ROOT. The security station found
# the only path-traversal control here is that step 1 runs first — `<branch>` goes into
# `mkdir -p` and `mv` with its slashes intact, and what bounds it is `git worktree
# add` having already refused anything `git check-ref-format` rejects. That was true and
# unwritten, which is a control nobody can follow.
has "  and says step 1 must have succeeded first"  "$SK" 'succeeded first.** That ordering is the only thing keeping'

echo "== the plugin's copy is gone =="
[ ! -e "$REPO/plugins/priest-crusher/skills/priest-crusher-resume" ] \
  && ok "plugins/priest-crusher/skills/priest-crusher-resume/ no longer exists" \
  || bad "the plugin still ships its own picker skill"

echo "== instruction: the workflow's picker verdict, and AP3 =="

CORETXT="$(cat "$CORE")"
has   "the picker verdict names the priest-owned skill" "$CORETXT" 'Invoke the **`priest-resume`** skill'
# AND THE CALLER NAMES THE BRANCH. The skill makes Branch B conditional on a fact only
# the caller holds; for a round the caller never stated it, so nothing readable told the
# callee apart from a bare /priest-resume and the branch rested on a model carrying its
# invoking context forward. Both halves are pinned now, or neither is worth pinning.
has "  and names the BRANCH, not just the skill"     "$CORETXT" 'for its picker branch'
hasnt "  and no longer names the plugin's copy"         "$CORETXT" 'priest-crusher-resume'
# AP3: the workflow must still work with no dispatcher in the loop, and must still
# fail open when the skill or the enumerator is missing. Asserted on the text
# because the fallback is an instruction; the ENGINE half is asserted below.
has "the workflow still documents the fail-open"        "$CORETXT" 'fall back to the original current-branch behavior'
# AND ITS CONDITION COVERS A MISSING SKILL. For one round the picker bullet pointed
# at this fail-open for the case where `priest-resume` is absent, while the fail-open
# named only the enumerator — a condition that is FALSE in exactly that case, since
# priest-run-list was found and answered `picker`. The rule is stated once, where the
# rule is, rather than pointed at from a bullet that widens it.
has "  and its condition covers the skill being absent" "$CORETXT" \
    'or the `priest-resume` skill is not installed'
hasnt "  and the picker bullet no longer points at it" "$CORETXT" 'the fail-open below'

# THE ENGINE HALF, DRIVEN TO EACH VERDICT rather than observed on whatever this
# clone happens to be. An earlier draft ran --resume-mode against the live worktree
# and accepted any of the three answers — which passes whatever the engine does, and
# never once exercised `picker`, the verdict this criterion is actually about. Gate A
# named that as a proxy standing in for the declared method. These fixtures drive it.
RL="$REPO/bin/priest-run-list"

# `picker`: resumable runs exist, but NOT in the worktree you are standing in.
PCLONE="$TMP/pclone"; mkdir -p "$PCLONE"
( cd "$PCLONE" && git init -q -b main . && git -c user.email=t@t -c user.name=t commit -q --allow-empty -m x ) 2>/dev/null
( cd "$PCLONE" && git worktree add -q "$TMP/pwt" -b feat/other ) 2>/dev/null
mkdir -p "$TMP/pwt/.priest/priest-crusher/feat/other"
cat > "$TMP/pwt/.priest/priest-crusher/feat/other/STATE.json" <<'JSON'
{"phase":"execute","title":"a run elsewhere","branch":"feat/other","effort":{"tier":"standard"},
 "history":[{"phase":"execute","at":"2026-09-15T10:00:00Z"}]}
JSON
mode_picker="$(cd "$PCLONE" && bash "$RL" --resume-mode 2>/dev/null)"
[ "$mode_picker" = "picker" ] && ok "--resume-mode returns 'picker' from a worktree with no run of its own" \
                              || bad "--resume-mode 'picker' — got '$mode_picker'"

# `direct`: the same clone, standing in the worktree that DOES hold the run.
mode_direct="$(cd "$TMP/pwt" && bash "$RL" --resume-mode 2>/dev/null)"
[ "$mode_direct" = "direct" ] && ok "  and 'direct' from the worktree that holds it" \
                              || bad "  and 'direct' from the worktree that holds it — got '$mode_direct'"

# `none`: a clone with no runs at all.
EMPTY="$TMP/empty"; mkdir -p "$EMPTY"; ( cd "$EMPTY" && git init -q . ) 2>/dev/null
mode_empty="$(cd "$EMPTY" && bash "$RL" --resume-mode 2>/dev/null)"
[ "$mode_empty" = "none" ] && ok "  and 'none' on a clone with no runs" \
                           || bad "  and 'none' on a clone with no runs — got '$mode_empty'"

# THE FAIL-OPEN'S OTHER HALF. The workflow's clause covers two conditions — the
# enumerator "not on PATH **or errors**" — and only the first is untestable here: a
# command that is absent cannot be driven, and an assertion that `command -v` finds
# nothing on an empty PATH is a fact about the shell, true in any repo at any commit.
# It stood here for one round saying more than it checked. What IS drivable is the
# second condition, and the answer turns out to be that it does not arise: outside a
# git repo the enumerator degrades to `none` on stdout and exits 0, so the caller gets
# a verdict rather than an error to fail open from.
NOREPO="$TMP/notarepo"; mkdir -p "$NOREPO"
mode_norepo="$(cd "$NOREPO" && bash "$RL" --resume-mode 2>/dev/null)"
rc_norepo=$?
[ "$mode_norepo" = "none" ] && [ "$rc_norepo" = "0" ] \
  && ok "outside a git repo the enumerator answers 'none' and exits 0, rather than erroring" \
  || bad "outside a git repo the enumerator gave '$mode_norepo' rc=$rc_norepo, want 'none' rc=0"

echo "== behaviour: the one list, lifted out of the skill and driven =="

# THE JOIN IS A PROGRAM NOW, so it is run rather than grepped. It is lifted from the
# skill's own `jq picker` fence — exactly one, or the extraction could validate a copy
# while the shipped one drifts — and driven over REAL readings: `priest-attach --json`
# over a real dispatch store and `priest-run-list --json` over real worktrees.
is "the skill carries exactly one jq picker block" \
   "$(grep -c '^```jq picker$' "$SKILL")" "1"
PICKER="$TMP/picker.jq"
awk '/^```jq picker$/{f=1;next} f&&/^```$/{exit} f' "$SKILL" > "$PICKER"
[ -s "$PICKER" ] && ok "the picker program was lifted" \
                 || bad "the picker program is empty — every assertion below would be vacuous"
pick() { jq -n --argjson attach "$1" --argjson runs "$2" -f "$PICKER" 2>/dev/null; }

# A split with TWO child runs: t1 recorded with --child and paused, t2 never recorded
# but named the way a child is handed over — `<parent title> · <child title>`. Plus a
# run that carries a child title and no parent link (the stale record), and one that is
# unrelated. The human's answer to g2: fold by name, else own row with the warning.
SPL="$TMP/split-clone"; mkdir -p "$SPL"
( cd "$SPL" && git init -q -b main . && git -c user.email=t@t -c user.name=t commit -q --allow-empty -m x ) 2>/dev/null
SPL_ID="$("$DISPATCH" --open 'a long ask that is split in two' --title 'Split into two children' --repo "$SPL" --quiet 2>/dev/null)"
SPL_DEC="$("$DISPATCH" --repo "$SPL" --path "$SPL_ID" --artifact decomposition)"
cat > "$SPL_DEC" <<'JSON'
{"schema":1,"assessment":{"verdict":"split-needed"},
 "tasks":[{"id":"t1","title":"the recorded child","tier":"standard","difficulty":3,"risk":3,"acceptance":["a"],"depends_on":[]},
          {"id":"t2","title":"the named child","tier":"standard","difficulty":3,"risk":3,"acceptance":["b"],"depends_on":[]},
          {"id":"t3","title":"the stale child","tier":"standard","difficulty":3,"risk":3,"acceptance":["c"],"depends_on":[]}]}
JSON
"$DISPATCH" --repo "$SPL" --record "$SPL_ID" --stage "ripper=ok:$SPL_DEC" --order t1,t2,t3 >/dev/null 2>&1
mkrun() {  # <branch> <title> <expected_next_action as JSON>
  local wt="$TMP/spl-wt-${1//\//-}"
  ( cd "$SPL" && git worktree add -q "$wt" -b "$1" ) 2>/dev/null
  mkdir -p "$wt/.priest/priest-crusher/$1"
  printf '{"phase":"execute","expected_next_action":%s,"title":"%s","branch":"%s","effort":{"tier":"standard"},"history":[{"phase":"execute","at":"2026-09-26T10:00:00Z"}]}\n' \
    "$3" "$2" "$1" > "$wt/.priest/priest-crusher/$1/STATE.json"
  printf '%s' "$wt"
}
WT1="$(mkrun feat/recorded-child 'the recorded child' '"user-approval"')"
mkrun feat/named-child 'Split into two children · the named child' '"user-approval"' >/dev/null
mkrun feat/stale-child 'the stale child' '"user-approval"' >/dev/null
mkrun feat/unrelated 'something else entirely' '"user-approval"' >/dev/null
"$DISPATCH" --repo "$SPL" --record "$SPL_ID" --child t1 --run feat/recorded-child --worktree "$WT1" >/dev/null 2>&1

SPL_A="$("$ATTACH" --repo "$SPL" --json 2>/dev/null)"
SPL_R="$(cd "$SPL" && bash "$REPO/bin/priest-run-list" --json 2>/dev/null)"
is "self-check: the run reading offers all four runs" \
   "$(jq '[.[] | select(.resumable == true and (.is_current | not))] | length' <<<"$SPL_R")" "4"
LIST="$(pick "$SPL_A" "$SPL_R")"
is "a split with two child runs yields exactly one row for the split" \
   "$(jq '[.[] | select(.kind == "dispatch" or (.branch == "feat/recorded-child") or (.branch == "feat/named-child"))] | length' <<<"$LIST")" "1"
is "  and that row is the dispatch, labelled by its title" \
   "$(jq -r '[.[] | select(.kind == "dispatch")][0].label' <<<"$LIST")" "Split into two children"
is "  the recorded child is never its own row" \
   "$(jq '[.[] | select(.branch == "feat/recorded-child")] | length' <<<"$LIST")" "0"
is "  the name-linked child is folded under the parent" \
   "$(jq -r '[.[] | select(.kind == "dispatch")][0].folded | map(.branch) | join(",")' <<<"$LIST")" "feat/named-child"
has "  and the fold warns before .next re-plans it, naming the record command" \
    "$(jq -r '[.[] | select(.kind == "dispatch")][0].folded[0].warning' <<<"$LIST")" \
    "priest-dispatch --repo $SPL --record $SPL_ID --child t2 --run feat/named-child"
is "an unlinked child-looking run keeps its own row, flagged stale" \
   "$(jq -r '.[] | select(.branch == "feat/stale-child") | .stale_record' <<<"$LIST")" "true"
has "  with the stale-record warning" \
    "$(jq -r '.[] | select(.branch == "feat/stale-child") | .warning' <<<"$LIST")" "the record is stale"
is "an unrelated run keeps its own row with no warning" \
   "$(jq -r '.[] | select(.branch == "feat/unrelated") | "\(.stale_record) \(.warning)"' <<<"$LIST")" "false null"
is "the row count is the dispatch plus the two unlinked runs" "$(jq length <<<"$LIST")" "3"
is "choosing the parent row re-enters at .next exactly as priest-attach computed it" \
   "$(jq -r '[.[] | select(.kind == "dispatch")][0].next' <<<"$LIST")" \
   "$(jq -r --arg i "$SPL_ID" '.dispatches[] | select(.id == $i) | .next' <<<"$SPL_A")"

# The rest of the link rule, over synthetic readings in the two commands' shapes —
# each branch of it, because a rule tested on one path is a rule tested once.
d() { local kids="${3:-}"; [ -n "$kids" ] || kids='{}'
      printf '{"id":"%s","title":"%s","readable":true,"resumable":true,"run":null,"children":%s,"next":"n","child_status":[]}' "$1" "$2" "$kids"; }
r() { printf '{"branch":"%s","title":"%s","resumable":true,"is_current":false}' "$1" "$2"; }
foldof() { jq -r --arg b "$1" '[.[] | select(.kind == "dispatch") | select(.folded | map(.branch) | index($b) != null) | .id] | join(",")'; }
L="$(pick "{\"dispatches\":[$(d P 'Resume one row per parent')]}" "[$(r feat/resume-one-row-per-parent-dispatch 'x')]")"
is "the branch-prefix form folds" "$(foldof feat/resume-one-row-per-parent-dispatch <<<"$L")" "P"
L="$(pick "{\"dispatches\":[$(d P 'Fix it')]}" "[$(r fix/fix-it-now 'x')]")"
is "a parent title under 12 characters does not fold by branch — the run stays its own row" \
   "$(foldof fix/fix-it-now <<<"$L") $(jq '[.[] | select(.branch == "fix/fix-it-now")] | length' <<<"$L")" " 1"
L="$(pick "{\"dispatches\":[$(d X 'Something unrelated here' '{"t1":{"run":"feat/both"}}'),$(d Y 'Both ways linked')]}" "[$(r feat/both 'Both ways linked · a child')]")"
is "a recorded link wins: the run is covered by its record and folded nowhere" \
   "$(jq '[.[] | select(.branch == "feat/both")] | length' <<<"$L") $(foldof feat/both <<<"$L")" "0 "
L="$(pick "{\"dispatches\":[$(d S 'Resume picker'),$(d T 'Resume picker rows per parent')]}" "[$(r feat/w 'Resume picker rows per parent · Resume picker · c')]")"
is "a run matching two parents folds under the longer title" "$(foldof feat/w <<<"$L")" "T"
L="$(pick "{\"dispatches\":[$(d S 'Same title here'),$(d T 'Same title here')]}" "[$(r feat/tie 'Same title here · c')]")"
is "an exact tie does not fold" "$(foldof feat/tie <<<"$L") $(jq '[.[] | select(.branch == "feat/tie")] | length' <<<"$L")" " 1"

# REVIEW ROUND 1's three reachable findings, each reproduced before it was fixed.
# A split whose children are recorded with NO order is a row (the prose above says so),
# and the child it recorded is covered by it — never folded under another dispatch by
# name, which would print a record command writing the wrong link.
L="$(pick '{"dispatches":[{"id":"X","title":"Order lost split parent","readable":true,"resumable":false,"run":null,"children":{"t1":{"run":"feat/c1"}},"next":"recover the order: priest-decompose --order d","child_status":null},{"id":"Y","title":"split parent here","readable":true,"resumable":true,"run":null,"children":{},"next":"n","child_status":[]}]}' \
           "[$(r feat/c1 'split parent here · first')]")"
is "a split recorded with no order is a row, and covers its own child" \
   "$(jq -r '[.[] | .id // .branch] | join(",")' <<<"$L") $(foldof feat/c1 <<<"$L")" "X,Y "
# A run recorded under a dispatch that is NOT on the list is not folded elsewhere by name.
L="$(pick '{"dispatches":[{"id":"X","title":"a finished split","readable":true,"resumable":false,"run":null,"children":{"t1":{"run":"feat/c1"}},"next":null,"child_status":null},{"id":"Y","title":"split parent here","readable":true,"resumable":true,"run":null,"children":{},"next":"n","child_status":[]}]}' \
           "[$(r feat/c1 'split parent here · first')]")"
is "a run recorded under an unlisted dispatch keeps its own row rather than folding by name" \
   "$(foldof feat/c1 <<<"$L") $(jq '[.[] | select(.branch == "feat/c1")] | length' <<<"$L")" " 1"
# The folded child is the one the title NAMES, not the first title that is a substring.
L="$(pick '{"dispatches":[{"id":"D","title":"Rework auth module","readable":true,"resumable":true,"run":null,"children":{},"next":"n","child_status":[{"id":"t1","title":"auth","state":"unstarted"},{"id":"t2","title":"auth tests","state":"unstarted"}]}]}' \
           "[$(r feat/x 'Rework auth module · auth tests')]")"
is "a fold names the child the title names, not a shorter substring" \
   "$(jq -r '.[0].folded[0].child' <<<"$L")" "t2"
# Stale only when the matched child is still unrecorded, and never on a short title
# that merely occurs inside an unrelated one.
L="$(pick '{"dispatches":[{"id":"D","title":"Parent title here","readable":true,"resumable":true,"run":null,"children":{"t1":{"run":"feat/other"}},"next":"n","child_status":[{"id":"t1","title":"the recorded child","state":"paused"},{"id":"t2","title":"Docs","state":"unstarted"}]}]}' \
           "[$(r feat/a 'the recorded child'),$(r feat/b 'Docs refresh for CLI')]")"
is "no stale warning for a run matching an already-recorded child, or a short title inside another" \
   "$(jq -r '[.[] | select(.kind == "run") | .stale_record] | join(",")' <<<"$L")" "false,false"

# REVIEW ROUND 2. A run recorded under an unlisted dispatch is not a stale child of a
# listed one just because its title carries that dispatch's unstarted child title — it
# is recorded, only elsewhere. And two equally long child titles name no child.
L="$(pick '{"dispatches":[{"id":"X","title":"old split","readable":true,"resumable":false,"run":null,"children":{"t1":{"run":"feat/c1"}},"next":null,"child_status":null},{"id":"Y","title":"new split parent","readable":true,"resumable":true,"run":null,"children":{},"next":"n","child_status":[{"id":"t4","title":"update the documentation","state":"unstarted"}]}]}' \
           "[$(r feat/c1 'old split · update the documentation')]")"
is "no stale warning for a run recorded under another dispatch" \
   "$(jq -r '.[] | select(.branch == "feat/c1") | .stale_record' <<<"$L")" "false"
L="$(pick '{"dispatches":[{"id":"D","title":"Parent title here","readable":true,"resumable":true,"run":null,"children":{},"next":"n","child_status":[{"id":"t1","title":"alpha feature one","state":"unstarted"},{"id":"t2","title":"gamma feature two","state":"unstarted"}]}]}' \
           "[$(r feat/z 'Parent title here · alpha feature one and gamma feature two')]")"
is "two equally long child titles name no child, so no --child is guessed" \
   "$(jq -r '.[0].folded[0].child' <<<"$L")" "null"

# GATE B PASS 1. A leaf dispatch has no children, so a run name-linked to it is not
# folded — it keeps its own row, as it did before this change, instead of hiding
# under a `.next` that re-enters the task from the top.
L="$(pick '{"dispatches":[{"id":"LEAF","title":"Resume one row per parent","readable":true,"resumable":true,"run":null,"children":{},"next":"re-enter Phase 0c/1 with the task verbatim","child_status":null}]}' \
           "[$(r feat/resume-one-row-per-parent-dispatch 'Resume one row per parent · work')]")"
is "a run name-linked to a leaf dispatch keeps its own row" \
   "$(foldof feat/resume-one-row-per-parent-dispatch <<<"$L") $(jq '[.[] | select(.branch == "feat/resume-one-row-per-parent-dispatch")] | length' <<<"$L")" " 1"

# GATE B PASS 2. The leaf still takes part in the title match: when it holds the longest
# title, the run stays its own row — it must not fold under the shorter-titled split that
# lost, whose `--child` suggestion would then write the wrong link. A split that wins
# over a shorter leaf still folds.
LEAFD='{"id":"LEAF","title":"Resume one row per parent dispatch","readable":true,"resumable":true,"run":null,"children":{},"next":"re-enter Phase 0c/1 with the task verbatim","child_status":null}'
SPLD='{"id":"SPL","title":"Resume one row","readable":true,"resumable":true,"run":null,"children":{},"next":"n","child_status":[{"id":"t1","title":"work item","state":"unstarted"}]}'
L="$(pick "{\"dispatches\":[$LEAFD,$SPLD]}" \
           "[$(r feat/leafwins 'Resume one row per parent dispatch · Resume one row · work item')]")"
is "a never-split dispatch with the longest title leaves the run unfolded, never folded under the shorter split" \
   "$(foldof feat/leafwins <<<"$L") $(jq '[.[] | select(.branch == "feat/leafwins")] | length' <<<"$L")" " 1"
is "  and the unfolded run is not flagged stale against the split that lost the title match" \
   "$(jq -r '.[] | select(.branch == "feat/leafwins") | "\(.stale_record) \(.warning)"' <<<"$L")" "false null"
L="$(pick "{\"dispatches\":[$(d P 'Resume one row per parent dispatch'),$(jq -c '.title = "Resume one row"' <<<"$LEAFD")]}" \
           "[$(r feat/splitwins 'Resume one row per parent dispatch · Resume one row · c')]")"
is "a split with the longer title still folds over a shorter leaf" "$(foldof feat/splitwins <<<"$L")" "P"

echo "== instruction: priest's own bare branch =="

PT="$(awk '/^## Phase 0a — Attach, or open a dispatch$/{f=1;next} /^## /{f=0} f' "$PRIEST")"
[ -n "$PT" ] && ok "priest's Phase 0a section is readable" \
             || bad "no Phase 0a section in $PRIEST — the assertions below would be vacuous"
has "the bare /priest branch names the skill"     "$PT" 'the **`priest-resume`** skill'
# AND THE CALLER STATES THE RULE THE SKILL HAS, not the one it used to have. Phase 0a
# carried the entry rule Gate B round 1 removed — an empty store as the picker's
# condition — for one round after the skill stopped working that way, and the stale copy
# is the one a reader meets first.
has "  and states the both-readings rule, not the old one" "$PT" \
    "the clone's runs **together**, not one"
hasnt "  and no longer conditions the picker on an empty store" "$PT" \
    'an empty store is the condition'
has "  R62 unchanged: no dispatch is opened"      "$PT" 'Open **no**'
has "  R62 unchanged: no attach on a task"        "$PT" 'is never offered an attach'

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
