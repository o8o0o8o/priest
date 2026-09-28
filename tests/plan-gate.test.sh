#!/usr/bin/env bash
# plan-gate.test.sh — the design-conformance check at 2e, and the two rules that
# keep it from becoming architectural taste with a citation-shaped hole in it.
#
#   R25  a design objection quotes the invariant it violates, or it is not raised
#   R26  no written invariants -> `not-assessable`, changing no routing, reported anyway
#
# The failure this suite is built to catch is not "the check is missing". It is the
# check surviving in a weakened form: still spawning a judge, still reading well,
# and no longer requiring a citation — at which point the gate escalates on taste,
# which is the one thing DESIGN §3 refuses to route on.
#
# The other half is directional. Everything 2e adds may only turn an `approve` into
# an `escalate`. A future edit that lets a design verdict promote a rejection would
# pass every content assertion here, so the direction is asserted separately.
#
# Usage: bash tests/plan-gate.test.sh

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


# `printf ... | grep -q` is a SIGPIPE race under `set -o pipefail`, and it made
# this suite intermittently red on a PASSING assertion. grep -q exits the moment
# it matches; printf then dies of SIGPIPE (141); pipefail promotes that to the
# pipeline's status, so a found string reports "missing". Observed roughly one
# run in five once SKILL.md grew past ~500 lines. Herestrings have no pipeline
# and no second process to race with.
HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -P "$HERE/.." && pwd)"
SKILL="$REPO/skills/priest/SKILL.md"
_SPEC_T="$(mktemp -d)"; trap 'rm -rf "$_SPEC_T"' EXIT
# The protocol as ONE text: SKILL.md plus the references it sends the reader to.
# This file asserts what the protocol says, not which file says it — see
# tests/lib/priest-spec.sh.
. "$REPO/tests/lib/priest-spec.sh"
SKILL="$_SPEC_T/priest-spec.md"; priest_spec "$REPO" > "$SKILL"
RULES="$REPO/docs/RULES.md"
pass=0; fail=0

ok()  { printf 'ok   %s\n' "$*"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$*"; fail=$((fail+1)); }

for f in "$SKILL" "$RULES"; do
  [ -f "$f" ] || { echo "FAIL: $f not found"; exit 1; }
done

# 2e runs from its heading to the next same-or-higher heading (`### 2f`) — plus the
# reference its judging half moved to, which the section sends the reader to when
# the plan is theirs to judge. Both, and only these: the checks below are about the
# plan gate, not about the protocol at large.
BLOCK="$(sed -n '/^### 2e\./,/^### 2f\./p' "$SKILL"; cat "$REPO/skills/priest/references/plan-gate-judge.md")"
flatten() { printf '%s' "$1" | tr '\n' ' ' | sed 's/\\ / /g' | tr -s ' '; }
FLAT="$(flatten "$BLOCK")"

has()   { if grep -qiF -- "$1" <<<"$2"; then ok "$3"; else bad "$3 — missing: $1"; fi; }
hasnt() { if grep -qiF -- "$1" <<<"$2"; then bad "$3 — present: $1"; else ok "$3"; fi; }
hasre() { if grep -qiE -- "$1" <<<"$2"; then ok "$3"; else bad "$3 — no match: $1"; fi; }

# --- the check exists inside 2e, not merely somewhere in the file ----------
if [ -n "$BLOCK" ]; then ok "2e block is locatable"
else bad "2e heading missing or renamed — the design check has no home"; fi

hasre 'contradict'   "$FLAT" "2e asks whether the plan contradicts the design"
has   'invariant'    "$FLAT" "the thing being checked against is named"

# --- the three verdicts ----------------------------------------------------
has 'conforms'         "$FLAT" "verdict: conforms"
has 'contradicts'      "$FLAT" "verdict: contradicts"
has 'not-assessable'   "$FLAT" "verdict: not-assessable"

# --- R25: citation or silence ----------------------------------------------
hasre 'quote the invariant, or do not raise the finding' \
                      "$FLAT" "R25: the citation requirement is stated as a rule"
hasre 'quotes the specific invariant' \
                      "$FLAT" 'R25: the contradicts verdict is defined as carrying the quote'
hasre 'taste'         "$FLAT" "R25: the failure mode it prevents is named"
has 'R20'             "$FLAT" "R25: tied to the rule it mirrors"

# --- R26: absence is not conformance ---------------------------------------
hasre 'changes no routing' \
                      "$FLAT" "R26: not-assessable does not move the decision"
hasre 'reported, every time|reported every time' \
                      "$FLAT" "R26: it is surfaced rather than dropped"
has 'R3'              "$FLAT" "R26: tied to the not-checked rule"

# --- direction: this may only ever tighten ---------------------------------
# The load-bearing assertion. A design verdict must be able to escalate an
# approval and must never be able to rescue a rejection.
hasre 'one-way downgrade' "$FLAT" "direction: stated as a one-way downgrade"
hasre 'outranks an .approve.|whatever the three-way verdict said' \
                          "$FLAT" "direction: a contradiction beats an approve"
hasre 'never promote a reject into an approve' \
                          "$FLAT" "direction: nothing promotes a reject"

# --- R27: the exception rule runs BEFORE a judge is spawned ----------------
# The ordering is the rule. Judging first and escalating after would mean the
# judge's opinion had already been formed on a plan priest was never entitled to
# decide — and DESIGN §48 is explicit that a judge's approve cannot stand in for
# a human. Escalating first is what keeps that from being a question of restraint.
hasre 'plan-approval-exception' "$FLAT" "R27: the escalating surface is named in 2e"
hasre 'before any judge is spawned|Do not spawn a judge' \
                        "$FLAT" "R27: the exception is decided before the judge runs"
hasre 'exception_clauses' "$FLAT" "R27: the fired clauses are carried into the payload"
hasre 'only ever tightens|only ever tighten' \
                        "$FLAT" "R27: the direction is stated"
has 'R27'               "$FLAT" "R27: tied to its rule"
# The two signals that must never become clauses. Both would look like
# improvements and both invert the direction R27 exists to hold.
hasre 'DESIGN .101|§101'  "$FLAT" "R27: confidence is named as unavailable"
hasre 'DESIGN .48|§48'    "$FLAT" "R27: the judge's own verdict is named as unavailable"

# --- a named reservation is not the same signal as low confidence ----------
# The distinction is why the clause is usable at all: a reservation is content
# the judge produced, confidence is a self-report §101 says may only downgrade.
# Collapsing them back together would silently re-admit the case that shipped an
# accepted-but-unverified risk on the one dispatched plan gate on record.
hasre 'named reservation|with a named reservation' \
                        "$FLAT" "reservation: an approve-with-reservation is its own verdict"
hasre 'reservation verbatim|carrying the reservation' \
                        "$FLAT" "reservation: it is carried, not summarised"
hasre 'not the same signal as low confidence|is .*content' \
                        "$FLAT" "reservation: distinguished from confidence"

# --- 2f: the decision reaches the RUN, since it reaches nothing else -------
# WHAT THIS USED TO HOLD. 2f wrote the would-be decision to decisions.jsonl at
# the gate, before the resume — because the poller re-reads live state, so a
# decision logged afterwards was never the one priest actually made. That corpus
# is retired, and with it the tool, the verdict field, the approval-time snapshot
# and the blind-labelling rule (R28) that all hung off it.
#
# WHAT REPLACES IT IS STRICTER, not looser, and that is what is asserted now:
# `assumptions[]` used to be one of two places a decision made in a human's place
# was visible, and it is now the only one. So 2f must still say that every such
# decision reaches the run, must still forbid writing the state file directly,
# and the only ledger it may grow is the named, capture-only one.
BLOCK2F="$(sed -n '/^### 2f\./,/^### 2g\./p' "$SKILL")"
FLAT2F="$(flatten "$BLOCK2F")"
hasre 'assumptions\[\]'  "$FLAT2F" "2f: names the run's own record as the destination"
hasre 'directive'       "$FLAT2F" "2f: the decision travels in the resume directive"
hasre '[Nn]ever write the state file' \
                        "$FLAT2F" "2f: still forbids writing the state file directly"
# The would-be log is back (ROADMAP A0), as capture only: 2f must name it, and
# must say plainly that nothing is computed or licensed from it.
hasre 'priest-capture would-be' \
                        "$FLAT2F" "2f: logs the would-be decision through priest-capture"
hasre 'no agreement rate, no coverage and no licence' \
                        "$FLAT2F" "2f: says plainly that the capture licenses nothing"
hasnt 'bin/priest-shadow --repo <clone>' \
                        "$FLAT2F" "2f: the after-the-fact poller instruction is gone"

# --- the order of operations at the gate -----------------------------------
#
# WHY THIS EXISTS. Both clauses below were violated on one dispatched run, and
# each failure was invisible at the time:
#
#   (a) the decision was never logged, so an escalation carrying a real human
#       answer was lost to calibration (R33). BOTH the store and the rule are
#       retired now, so only (b) is still assertable — kept in the comment
#       because it is why the ordering below is pinned at all.
#   (b) the judge was spawned BEFORE the classifier ran, on a plan that then
#       classified `plan-approval-exception`. The route was identical (escalate),
#       so nothing looked wrong — but the judge's approve reached the escalation
#       payload, which is the substitution DESIGN §48 forbids. Same route is not
#       the same guarantee, which is why this is pinned on the ORDER and not on
#       the outcome.
#
# Both were prose-only when they broke. Prose the suite does not read is a
# comment, so these are the assertions that make the ordering checkable.
has 'classify'          "$FLAT" "2e: the order names classification as step 1"
# The LOG step between classify and judge is gone with the corpus, so what is
# pinned is the half that survived: classification comes before the judge, and
# forming an exception's verdict never licenses answering it.
hasre 'classify.*judge|judge.*plan-approval' \
                        "$FLAT" "2e: classification is ordered before the judge"
hasre 'does not license|not license a judge' \
                        "$FLAT" "2e: an exception verdict does not license judging it"

# The judge brief must carry the classifier's verdict verbatim. This is the
# ordering as a DATA dependency: an exception plan cannot produce the line, so a
# judge spawned early has nothing to quote. Pinned as the literal string a brief
# has to contain, because a paraphrase would let the dependency dissolve.
has 'surface: plan-approval, exception_clauses: []' \
                        "$FLAT" "2e: the judge brief quotes the classification verbatim"
hasre 'first line'      "$FLAT" "2e: and its position in the brief is fixed"
has 'DESIGN §48'        "$FLAT" "2e: names the rule a pre-classification judge breaks"

# The mutation that must fail: if the ordering block is deleted, every assertion
# above goes red rather than one. Verified by deleting the block during authoring.

# --- the locator is deterministic, not improvised --------------------------
has 'git -C'          "$FLAT" "the invariants are located by command, not by judgement"
has 'ls-files'        "$FLAT" "tracked files only"
for p in 'CLAUDE.md' 'AGENTS.md' 'ARCHITECTURE.md' 'docs/INVARIANTS.md'; do
  has "$p" "$FLAT" "locator covers $p"
done

# A docs/-rooted locator returned NOTHING for priest-crusher-plugin, whose architecture
# is at skills/priest-crusher/ARCHITECTURE.md. The nested forms are what fix that, so
# they are asserted rather than left to survive the next tidy-up.
for p in '*/CLAUDE.md' '*/ARCHITECTURE.md'; do
  has "$p" "$FLAT" "locator reaches nested $p"
done

# And the locator is RUN, not just read — R21: a fixture asserting the same wrong
# glob the protocol names would prove nothing. This repo must resolve non-empty.
if command -v git >/dev/null 2>&1 && [ -d "$REPO/.git" ]; then
  FOUND="$(git -C "$REPO" ls-files \
    'CLAUDE.md' '*/CLAUDE.md' 'AGENTS.md' '*/AGENTS.md' \
    'ARCHITECTURE.md' '*/ARCHITECTURE.md' \
    'docs/INVARIANTS.md' 'docs/CONVENTIONS.md' 'docs/DESIGN.md' 'docs/RULES.md' 2>/dev/null)"
  if [ -n "$FOUND" ]; then
    ok "locator resolves against a real repo ($(printf '%s' "$FOUND" | wc -l | tr -d ' ') files here)"
  else
    bad "locator returned nothing on this repo — it has a tracked CLAUDE.md"
  fi
  case "$FOUND" in
    *CLAUDE.md*) ok "locator picks up this repo's stated invariants" ;;
    *)           bad "locator missed CLAUDE.md, where this repo's invariants live" ;;
  esac
else
  printf 'skip  locator live check: not a git repo\n'
fi
hasre 'never summarise|never summarize' \
                      "$FLAT" "R14's logic carries: the invariants are passed whole"
hasre 'name every file you omitted|silent truncation' \
                      "$FLAT" "an oversized set is declared, not quietly cut"

# --- the judge's isolation must not have been widened to fit this ----------
# The new input is additive. Everything else 2e excluded stays excluded — if this
# regressed, the gate would be a self-signature again and every other test here
# would still pass.
hasre 'not the conversation' "$FLAT" "isolation held: the conversation is still withheld"
hasre 'different model'      "$FLAT" "isolation held: still a different model"
hasnt 'judge it yourself.'   "$(printf '%s' "$FLAT" | sed 's/Do not judge it yourself\.//')" \
                             "isolation held: inline judging still forbidden"

# --- the upstream gap is documented, so the check has a stated reason ------
hasre '\[Rollback\]'  "$FLAT" "names the critique dimensions that exist"
hasre 'none of them is|nothing upstream asks' \
                      "$FLAT" "names the gap this check fills"

# --- the value-signal check: stated, then run -----------------------------
# A plan whose ACs all pass while none watches the recorded value can ship green
# and deliver nothing. The rule is a written judge rule, not a program (the
# executable checker was descoped by a human). So this asserts the rule's text,
# the summary-line field, and the fixture plans' structure — reading every
# fixture as a file and never splicing plan text into a shell command.
JUDGE="$REPO/skills/priest/references/plan-gate-judge.md"
JFLAT="$(flatten "$(cat "$JUDGE")")"
has   'escalated, never approved' "$JFLAT" "value check: the rule is stated as escalate, never approve"
hasre 'value signal'              "$JFLAT" "value check: names the recorded value signal"
has   'value=<observed:'          "$JFLAT" "value check: the judge line carries the value field"
hasre 'not-assessable.*changes no routing, and is reported every time' \
                                  "$JFLAT" "value check: no recorded value is reported, not routed"

has   'cited number must be a row of the plan' "$JFLAT" "value check: the citation is checked against the AC table"
has   'a row elsewhere in the plan is not an AC' "$JFLAT" "value check: a row outside the AC table is not an AC"
hasre 'a malformed or absent citation, a cited row the plan does not have, or a quote that row does not contain all route as .unobserved.' \
                                  "$JFLAT" "value check: fails closed"
has   'is ever pasted into a shell command' "$JFLAT" "value check: plan text is never run"

# The judge's brief carries the value line, fetched by the judge step itself.
JREG="$(awk '/<!-- subagent-step:begin plan-judge /{f=1} f; /<!-- subagent-step:end -->/{if(f)exit}' "$JUDGE")"
case "$JREG" in *'priest-dispatch --value-line <id> --repo <clone>'*) ok "value check: the judge brief step names --value-line" ;;
  *) bad "value check: the judge brief step does not fetch --value-line" ;; esac
case "$JREG" in *'on every verdict'*) ok "value check: the judge always overwrites its citation" ;;
  *) bad "value check: a stale citation could be read as this gate's" ;; esac

# The citation check is a well-formed subagent-step region: a begin marker with
# a name and returns=one-summary-line, its italic step line, one end marker.
VREG="$(awk '/<!-- subagent-step:begin value-cite returns=one-summary-line -->/{f=1} f; /<!-- subagent-step:end -->/{if(f)exit}' "$JUDGE")"
[ -n "$VREG" ] && ok "value check: value-cite is a marked subagent-step region" \
               || bad "value check: value-cite has no subagent-step region"
case "$VREG" in *'*Subagent step `value-cite`.*'*) ok "value check: the region names its step" ;;
  *) bad "value check: the region does not name its step" ;; esac
case "$VREG" in *'one summary line'*) ok "value check: the region returns one summary line" ;;
  *) bad "value check: the region does not say what it returns" ;; esac
[ "$(grep -c 'subagent-step:begin' "$JUDGE")" = "$(grep -c 'subagent-step:end' "$JUDGE")" ] \
  && ok "value check: begin/end markers balance" || bad "value check: unbalanced subagent-step markers"
SKILLF="$REPO/skills/priest/SKILL.md"
grep -q 'value-cite' "$SKILLF" && grep -q 'value-line' "$SKILLF" \
  && ok "value check: §2e names the value line and the value-cite step" \
  || bad "value check: §2e does not name the value check"

# Run the block itself. It is lifted from the reference, not copied here, and
# run against fixture files with priest-dispatch stubbed to serve them.
FIX="$_SPEC_T/value-fix"; mkdir -p "$FIX/bin" "$FIX/rec" "$FIX/cwd"
awk '/^```sh value-cite$/{f=1;next} f && /^```$/{exit} f' "$JUDGE" > "$FIX/check.sh"
[ -s "$FIX/check.sh" ] && ok "value check: the block extracted" || bad "value check: the block did not extract"
cat > "$FIX/bin/priest-dispatch" <<EOF
#!/usr/bin/env bash
case "\$1" in --value-line) [ -e "$FIX/value-fails" ] && exit 1; cat "$FIX/value" ;; --path) echo "$FIX/rec/record.json" ;; esac
EOF
chmod +x "$FIX/bin/priest-dispatch"
cat > "$FIX/plan-with.md" <<'EOF'
## Acceptance Criteria

| # | Criterion | Verification method | Expected result | Gate |
|---|---|---|---|---|
| 1 | build passes | `make` | exit 0 | self-verify |
| 3 | checkout time [p50] drops below 2s $(touch ran) `touch ran2` | `curl /metrics \| jq .p50` | < 2 | gate-a |

## Critique
| 2 | not an AC row | - | - | - |
EOF
cat > "$FIX/plan-without.md" <<'EOF'
## Acceptance Criteria

| # | Criterion | Verification method | Expected result | Gate |
|---|---|---|---|---|
| 1 | build passes | `make` | exit 0 | self-verify |
EOF
recorded='Value: shoppers check out faster; signal: checkout time [p50] drops below 2s (basis: human)'
run_check() {  # <value-line text> <citation json> <plan>
  printf '%s' "$1" > "$FIX/value"; printf '%s' "$2" > "$FIX/rec/value-cite.json"
  (cd "$FIX/cwd" && PATH="$FIX/bin:$PATH" ID=d1 CLONE="$FIX" PLAN="$3" bash "$FIX/check.sh")
}
expect() {  # <name> <expected line prefix> <actual>
  case "$3" in "$2"*) ok "value check: $1" ;; *) bad "value check: $1 (got: $3)" ;; esac
}
HOSTILE='checkout time [p50] drops below 2s $(touch ran) `touch ran2`'
cite() { jq -cn --argjson r "$1" --arg q "$2" '{row:$r,quote:$q}'; }
expect 'a cited row containing the quote is observed' 'value=observed:3' \
  "$(run_check "$recorded" "$(cite 3 "$HOSTILE")" "$FIX/plan-with.md")"
expect 'no AC observing the value escalates' 'value=unobserved' \
  "$(run_check "$recorded" '{"row":null,"quote":null}' "$FIX/plan-without.md")"
expect 'cited row missing escalates' 'value=unobserved reason=no-such-ac-row' \
  "$(run_check "$recorded" "$(cite 3 'checkout time')" "$FIX/plan-without.md")"
expect 'a row outside the AC table is not an AC' 'value=unobserved reason=no-such-ac-row' \
  "$(run_check "$recorded" "$(cite 2 'not an AC row')" "$FIX/plan-with.md")"
expect 'quote not in the cited row escalates' 'value=unobserved reason=quote-not-in-row' \
  "$(run_check "$recorded" "$(cite 1 'checkout time')" "$FIX/plan-with.md")"
expect 'a malformed citation escalates' 'value=unobserved reason=malformed' \
  "$(run_check "$recorded" 'not json' "$FIX/plan-with.md")"
expect 'an empty quote escalates' 'value=unobserved reason=malformed' \
  "$(run_check "$recorded" "$(cite 1 '')" "$FIX/plan-with.md")"
expect 'a multi-line quote escalates' 'value=unobserved reason=malformed' \
  "$(run_check "$recorded" "$(cite 1 $'build\nzzz')" "$FIX/plan-with.md")"
expect 'no value recorded is not-assessable' 'value=not-assessable' \
  "$(run_check '' "$(cite 1 'x')" "$FIX/plan-with.md")"
expect 'nobody-asked is not-assessable' 'value=not-assessable' \
  "$(run_check 'Value: none recorded (basis: nobody-asked)' "$(cite 1 'x')" "$FIX/plan-with.md")"
touch "$FIX/value-fails"
expect 'a failing --value-line escalates, never not-assessable' 'value=unobserved reason=value-line-failed' \
  "$(run_check "$recorded" "$(cite 3 "$HOSTILE")" "$FIX/plan-with.md")"
rm -f "$FIX/value-fails"
HOSTILE_VL='Value: $(touch ran3) `touch ran4` (basis: human)'
expect 'a hostile value line is data' 'value=unobserved' \
  "$(run_check "$HOSTILE_VL" "$(cite 1 '$(touch ran5)`touch ran6`')" "$FIX/plan-with.md")"
if ls "$FIX/cwd" "$FIX" | grep -q '^ran'; then bad "value check: hostile text ran as a command"
else ok "value check: hostile quote and value line never execute"; fi

# --- the rules are written down and numbered -------------------------------
RSRC="$(cat "$RULES")"
has '**R25**' "$RSRC" "R25 is in RULES.md"
has '**R26**' "$RSRC" "R26 is in RULES.md"
if grep -F 'tests/plan-gate.test.sh' "$RULES" >/dev/null 2>&1; then
  ok "R25/R26 name this suite as their check"
else
  bad "R25/R26 do not name a check — a rule with no check is a preference"
fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
