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
     "acceptance": ["bash tests/x.test.sh exits 0 with the first piece asserted"],
     "depends_on": [], "writes": ["a.sh"]},
    {"id": "t2", "title": "second piece", "tier": "standard", "difficulty": 2, "risk": 1,
     "acceptance": ["bash tests/y.test.sh exits 0 with the second piece asserted"],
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
    '| a dispatch (`.dispatches[]`) | `.task` | `.next` — **verbatim** |'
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
has "the orphan recovery relocates the run dir"   "$SK" 'This step is not optional'
# AND THE ORDERING THAT KEEPS THE WRITE INSIDE THE RUN ROOT. The security station found
# the only path-traversal control here is that step 1 runs first — `<branch>` goes into
# `mkdir -p` and `cp -R` with its slashes intact, and what bounds it is `git worktree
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
