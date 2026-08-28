# CODE-REVIEW — logical and behavioral defects across the repo

A whole-repo defect hunt over `bin/`, `lib/`, `adapters/*.jq`, `tests/` and the
enforcement claims in `CLAUDE.md` and `docs/`. Run as the disciplined 5-phase
`code-review` pass (Investigate → Define → Execute → Prevent → Verify).

**Status: for review. Nothing in here has been applied.** Every finding carries the
line it rests on and a reproduction that was run, so a disagreement can be settled
by re-running it rather than by argument.

**Measured 2026-08-28** against: `~/.claude/priest/decisions.jsonl` (35 rows),
`/Users/sergeylabut/project/priest/decisions.jsonl` (1 row), the frozen 60-run
corpus at `~/.claude/priest/corpus/state`, the 36 suites in `tests/`, and
`adapters/crusher/*.jq` at HEAD `91282d0`.

**Calibration rule applied throughout:** a fail-open path with zero observed
instances in the corpus is reported as latent, not as a live misroute. Where a
count is given, the population is stated.

---

## Scope and framing

| | |
|---|---|
| **Scope** | 31 commands in `bin/`, `lib/priest-lib.sh`, 4 adapter jq programs, `lib/schema/*.json`, 36 suites in `tests/`, enforcement claims in `CLAUDE.md` and `docs/` |
| **Blast radius** | `decisions.jsonl` (the corpus that gates every ROADMAP step), `snapshots/`, `handoff.jsonl`, the config stores, `tests/run-all.sh`'s exit status |
| **Risk** | **high** — persistence, a closed vocabulary routed on, and test guards standing in for stated invariants |
| **Dimensions** | correctness, bugs, edge cases, regressions against stated contracts, consistency |
| **Skipped** | performance (nothing is hot), style and naming |
| **Out of scope** | `plugins/crusher/` (vendored), prose quality in `docs/` |

## Summary — all findings

| # | Finding | Severity |
|---|---|---|
| **F1** | `state_sig` omits the repo — one label lands on two runs | **blocker** |
| **F2** | Two of six sections in `no-silent-invocation.test.sh` sit after the exit gate | **blocker** |
| **F3** | `priest-purge` runs invalid jq, then `mv`s the empty result over `handoff.jsonl` | **blocker** |
| **F4** | `--stats` counts `outcome:"none"` rows as decisions | required |
| **F5** | `by surface` reports one outcome for a mixed group | required |
| **F6** | The decisions log resolves differently for its writer and its readers | required |
| **F7** | `priest-inquest` reports corruption on healthy runs and files itself as a defect | required |
| **F8** | Four unchecked truncate-then-copy rewrites; no locking anywhere | required |
| **F9** | The merge gate fails open on a missing `required` | suggestion (latent) |
| **F10** | `push-prompt` and `terminal` precede the hard-stop block | suggestion (latent) |
| **F11** | The clarify stop reads `pending`, not the bucket | suggestion (latent) |
| **F12** | `settings-drift.test.sh:124` greps for a `\|` in a file that has none | required |
| **F13** | `lifecycle-skills.test.sh:118` is a registered test that is `return 0` | required |
| **F14** | `lifecycle-skills.test.sh:255` — the append guard matches zero files | required |
| **F15** | `flow-drift.test.sh:124` — the rate guard's alternation has holes | suggestion |
| **F16** | `handoff.test.sh:72` — schema validation degrades to a syntax check | suggestion |
| **F17** | `install.test.sh:68` — the catch-all arm passes on empty output | suggestion |
| **F18** | The egress sweep does not cover `git`, `ssh`, `scp`, `rsync` | suggestion |
| **F19** | `LESSONS.md` names two enforcers that are not in this suite | suggestion |

---

# Blockers — the calibration corpus is corruptible

## F1 · `lib/priest-lib.sh:781` — `state_sig` omits the repo, so one label lands on two runs

```bash
priest_state_signature() {
  jq -S -c '{ branch, phase, approved, ena: .expected_next_action, ...
```

`repo` is not in the slice. The schema itself says otherwise —
`lib/schema/decisions.schema.json`:

> "priest polls other repositories, so run identity is (repo, branch) and not
> branch alone."

At the plan gate nearly every field in the slice is null or zero, so the signature
reduces to roughly `{branch, phase, approved, ena}`.

**Reproduced** — two clones, same branch name, different work:

```
repoA sig: 3a05cf8ab116087f
repoB sig: 3a05cf8ab116087f
```

Three consequences, each reproduced:

### (a) Label bleed

`bin/priest-label:144` rewrites *every* matching row —

```bash
jq -c --arg s "$SIG" --arg l "$LABEL" --arg w "$WHY" '
  if .state_sig == $s
  then .human = $l | .human_reason = (if $w == "" then null else $w end)
  else . end' "$LOG" > "$TMP"
```

— while `show_blind` reads one (`| head -1`). Labelling once after reviewing
repo-A's plan:

```json
{"repo":"/w/repo-A","verdict":"approve","human":"approve","human_reason":"reviewed repo-A's plan"}
{"repo":"/w/repo-B","verdict":"reject", "human":"approve","human_reason":"reviewed repo-A's plan"}
```

One human answer, written onto a second run's decision — and it **fabricated a
disagreement no human expressed**. The command prints both outcomes in one breath:

```
labelled 3a05cf8ab116087f → approve
  agrees with priest (approve)
  DISAGREES — priest would have: reject (plan-approval)
```

### (b) Snapshot overwrite

`bin/priest-decide:194`:

```bash
SNAP_REL="snapshots/$sig.$ext"
cp "$SNAPSHOT" "$REPO_ROOT/$SNAP_REL" || priest_die "cannot copy snapshot"
```

No existence check. Run B's plan silently replaces run A's, so the blind label is
later formed against the wrong plan — which defeats the property `snapshot` exists
for (**R28**).

### (c) Dropped decisions

`bin/priest-shadow:312` dedups on the bare signature across the whole log:

```bash
case $'\n'"$SEEN"$'\n' in
  *$'\n'"$sig"$'\n'*) skipped=$((skipped + 1)); continue ;;
esac
```

with `SEEN` built from every row in the log regardless of repo (`:201`). The second
run's decision is never written.

**Why this is the top finding.** Agreement per surface class is the mechanism the
whole project rests on, and this can silently merge two runs' rows, duplicate one
human's label across both, or drop one entirely. **No test exercises a duplicate
signature** — every fixture hardcodes unique sigs (`testsig0000000001`,
`aaaa000000000001`), so the case is untested by construction.

---

## F2 · `tests/no-silent-invocation.test.sh:266` — two of six sections sit after the exit gate

```bash
printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1          # line 266; the file is 307 lines
```

Sections 5 (*"priest's own installer never wires a vendored plugin's hooks"*) and 6
(*"only the two named read-only plugin paths are reached"*) run at lines 272–307.
There is no `exit` after line 266 — `awk 'NR>266 && /exit/'` returns nothing. Their
`bad` calls print FAIL and cannot change the status, and `tests/run-all.sh:17` keys
entirely off exit status.

**Empirical proof of the ordering**, from running the suite:

```
56 passed, 0 failed          ← the summary prints first
ok   installer wires no vendored plugin hooks
ok   only the two named read-only plugin paths are reached
```

This is the file that enforces the repo's most emphatic invariant — *"priest must
never run except when a human runs it… Enforced by
`tests/no-silent-invocation.test.sh`, not by this paragraph."* For two of its six
checks, the paragraph is all there is.

**Fix:** move the gate to the end of the file. One line, and it re-arms both
sections.

---

## F3 · `bin/priest-purge:205` — invalid jq, then an unconditional `mv` over the store

```bash
jq "map(select(.artifact_ref as \$ref | -f \$ref | not))" "$HANDOFF_FILE" > "$HANDOFF_FILE.tmp"
mv "$HANDOFF_FILE.tmp" "$HANDOFF_FILE"
```

`-f $ref` is shell test syntax inside a jq program. It is a **compile error on every
input**:

```
jq: error: syntax error, unexpected BINDING, expecting ';' or ')' at <top-level>, line 1:
map(select(.artifact_ref as $ref | -f $ref | not))
jq: 1 compile error
```

With no `set -e` the failure is ignored, `.tmp` is a zero-byte file, and line 206
moves it over `handoff.jsonl`. The decisions path in the same command archives
first; this path does not.

Reached when `PURGE_ARTIFACTS -gt 0` — i.e. a `handoff.jsonl` row whose
`artifact_ref` names a missing file — under `priest-purge --confirm`.

---

# Required before merge — measurements that misreport

## F4 · `bin/priest-shadow:104` — the exit-gate count includes rows that are not decisions

```jq
map(select(.surface != "terminal" and .surface != "unparseable")) as $d0
```

The filter keys on `surface`, but the documented marker for "not a decision" is
`outcome: "none"`. In the live corpus, 2 of the 33 counted "decisions" carry it:

```json
{"surface":"awaiting-agent","outcome":"none","mode":"act","run":"fix/blog-heading-scale"}
{"surface":"live-turn",     "outcome":"none","mode":"act","run":"fix/cost-md-ranked-followups"}
```

`live-turn` is in the log at all, which `decisions.schema.json` says cannot happen:

> "`terminal` and `live-turn` carry outcome `none` and are never written to the log
> — they are not decisions."

`bin/priest-shadow:278` guards against writing them:

```bash
case "$(printf '%s' "$cls" | jq -r '.outcome')" in
  none) ... skipped=$((skipped + 1)); continue ;;
esac
```

`bin/priest-decide` has no equivalent guard, and both rows are `mode:"act"`. This is
**R49**'s exact failure — rows that were never decisions inflating the count that
opens Step 1's exit gate.

## F5 · `bin/priest-shadow:63` — `by surface` reports one outcome for a mixed group

```jq
"  \(.[0].surface): \(length) (\(.[0].outcome))..."
```

`.[0].outcome` labels the whole group from its first row. Four of ten groups in the
live corpus are mixed:

| `--stats` prints | the group actually holds |
|---|---|
| `plan-approval: 6 (judge)` | escalate×3, judge×3 |
| `push-prompt: 8 (policy)` | escalate×4, policy×4 |
| `convergence: 4 (park)` | escalate×1, park×3 |
| `docs-ask: 2 (escalate)` | escalate×1, policy×1 |

`judge` vs `escalate` is precisely the distinction the plan-gate exception rule and
the Step 4 gate turn on.

## F6 · The decisions log resolves differently for its writer and its readers

| command | env `PRIEST_LOG` | `priest_setting log` | `--log` |
|---|---|---|---|
| `priest-decide` (writer) | yes, via the chain | **yes** | yes |
| `priest-send` | yes, via the chain | **yes** | yes |
| `priest-label` | **yes, only this** | no | no |
| `priest-shadow --stats` | no | no | yes |
| `priest-analyze` | no | no | yes |
| `priest-report` | no | no | no |

`bin/priest-shadow:58` hardcodes it:

```bash
LOG="$REPO/decisions.jsonl"
```

while `bin/priest-decide:61` resolves it through the chain:

```bash
LOG="$(priest_setting log "$REPO_ROOT/decisions.jsonl")"
```

**Reproduced** — the env var moves the writer and the labeller, and the gate reader
ignores it:

```
$ PRIEST_LOG=~/.claude/priest/decisions.jsonl bin/priest-shadow --stats
log             : /Users/sergeylabut/project/priest/decisions.jsonl
decisions       : 1
```

That is the state of this machine now: **35 rows in `~/.claude/priest/`, 1 in the
clone**, and the command that answers *"is Step 1 done?"* reads the near-empty one.
Setting `log` in `~/.claude/priest/config.json` would move the writer and silently
strand four readers.

Note also that `priest_repo_root()` (`lib/priest-lib.sh:21`) is the directory of the
priest **installation**, not of the clone being dispatched for — so which store a
row lands in depends on which copy of priest was invoked.

## F7 · `bin/priest-inquest` — reports corruption on healthy runs and files itself as a defect

`check_result` (`:92`) branches on `"pass"` and routes everything else to the
failure arm:

```bash
if [ "$result" = "pass" ]; then
  CHECKS_PASSED=$((CHECKS_PASSED + 1))
else
  CHECKS_FAILED=$((CHECKS_FAILED + 1))
  echo "  ✗ $check_name"
fi
```

Four call sites pass `"skip"` — `:161`, `:165`, `:175`, `:185`. Run in this repo:

```
$ bin/priest-inquest --all
  ✗ STATE.json has required fields
Results: 1 passed, 1 failed, 0 skipped
✗ Corruption detected — see details above          rc=1
```

The non-zero return also trips the ERR trap installed by `priest_trap_errors`,
writing to the defect log (captured here in a throwaway store):

```json
{"kind":"err","cmd":"return 1","fn":null,"line":215}
```

`lib/priest-lib.sh` defines `kind:"err"` as *"an unhandled non-zero return… These
are the defects."* Every normal invocation manufactures one, and
`priest-send --errors` would transmit it.

## F8 · Four unchecked truncate-then-copy rewrites, and no locking anywhere

```
bin/priest-label:147    cat "$TMP" > "$LOG"
bin/priest-config:219   cat "$tmp" > "$target"
bin/priest-config:240   cat "$tmp" > "$target"
bin/priest-policy:136   cat "$tmp" > "$target"
```

Each is preceded by a **guarded** jq and followed by an **unguarded** `cat` that
does the actual mutation:

```bash
jq --arg k "$k" --arg v "$v" '.[$k] = $v' "$target" > "$tmp" || priest_die "failed to write $target"
cat "$tmp" > "$target"
```

`>` truncates before a byte is written, and with no `set -e` the command prints
success and exits 0 on a partial write. `grep -rn flock bin/ lib/` returns nothing,
so `priest-label`'s read-modify-write also races any concurrent `priest-shadow`
append — the appended row lands at an offset the rewrite then erases, with no error
and no count mismatch.

`bin/priest-policy` additionally skips the `jq empty` pre-flight that
`bin/priest-config:216` performs, so it can be pointed at a hand-edited
`.priest.json` and lose the gate keys — a policy reverting to a default is a change
in what priest is authorised to do, reported as a successful `set`.

---

# Classifier fail-open paths — real defects, zero observed instances

Four routes defeat stated non-negotiables. All reproduced against `classify.jq` with
`--argjson cap 3 --argjson age_sec 10 --argjson stale_sec 600`; the control confirms
the classifier is correct on well-formed state.

```
merge gate, no 'required'         → {"surface":"docs-ask","outcome":"policy"}
merge gate + push-prompt          → {"surface":"push-prompt","outcome":"policy"}
clarify questions, no pending      → {"surface":"release-ask","outcome":"policy"}
phase:done + merge + clarify       → {"surface":"terminal","outcome":"none"}
CONTROL: required:true acked:false → {"surface":"merge-gate","outcome":"escalate"}  ok
```

## F9 · `adapters/crusher/classify.jq:522` — the merge gate fails open on a missing `required`

```jq
elif ((.gates.merge.required == true) and (.gates.merge.acked != true)) then
```

`.acked != true` is correctly fail-closed; `.required == true` is not. Null or absent
`required` yields `false` and falls through. A `gates.merge` object carrying `reason`
and `disclaimer` — the gate demonstrably exists — routes to a docs policy answer.

## F10 · `classify.jq:500` and `:442` — `push-prompt` and `terminal` precede the hard-stop block

The hard-stop block is gated on `$ena == "user-approval"`; the `$ena` arms above it
are not. The comment at `:509` promises the opposite:

> "Precedence is deliberate … Hard stops first."

For `terminal` (`:442`, the first arm of the ladder) the result is worse than a
misroute: `outcome:"none"` means the caller must not log it, so an unacked merge gate
plus a pending clarify bucket is neither escalated **nor recorded**.

## F11 · `classify.jq:515` — the clarify stop reads `pending`, not the bucket

```jq
elif (.clarify_forward_pending.pending == true) then
```

The invariant is *"never auto-answer a non-empty clarify **Asked bucket**"*; the
non-empty bucket is not what is tested. With `approved:true` the
`phase1-preapproval` net at `:537` is also gone, so nothing else catches it.

## Calibration — why these three are latent and not blockers

Measured over the frozen 60-run corpus:

```
gates.merge:  required:false acked:false ×51 · required:true acked:true ×5
              absent ×3 · PRESENT-BUT-NO-required ×1
clarify:      pending:false questions:0 ×58 · absent ×2
phase=done still owing a merge gate:                      0
ena=user-push-prompt with an unacked required merge gate:  0
```

The one malformed `gates.merge` is `051.STATE.json`:

```json
{"phase":"done","ena":null,
 "merge":{"passed":true,"at":"2026-07-27T15:38:00Z","evidence":"merged c680e102 clean; re-verify green"}}
```

An already-completed merge, where `terminal` is the correct route. **Zero runs have
actually been misrouted.** These are latent, and the plugin's current output shape is
the only thing keeping them latent — which is exactly the dependency **Rule 0** says
priest may not rely on.

---

# Vacuous guards

## F12 · `tests/settings-drift.test.sh:124` — greps for a `|` in a file that has none

```bash
for k in push docs_update release; do
  grep -qE "^$k\|" "$TMP/registry.keys" \
    && bad "gate key '$k' is duplicated into the priest-config registry" \
    || ok "gate key '$k' is not duplicated — priest-policy still owns it"
done
```

`registry.keys` is built at `:37` by
`awk -F'|' 'NF>=4 && $1 != "" {print $1}'` — **bare key names, no pipe character**.
`^push\|` can never match, so all three iterations print `ok`.

**Undetectable mutation:** append `push|ask,never|ask|Whether to push.` to
`PRIEST_CONFIG_KEYS` in `bin/priest-config:64`. The gate vocabulary is now duplicated
into the config registry — the drift this file says it exists to prevent — and the
check still says ok.

## F13 · `tests/lifecycle-skills.test.sh:118` — a registered test that is `return 0`

```bash
test_inquest_all() {
  "$INQUEST_BIN" --all --corpus "$REPO_ROOT" >/dev/null 2>&1 || true
  # Exit code is not reliable since we don't have actual runs; just verify it runs
  return 0
}
```

`|| true`, output discarded, and an unconditional return — registered at `:506` and
printed as a pass. Replacing `bin/priest-inquest` with `exit 3` leaves it green. This
is why **F7** has gone unnoticed.

## F14 · `tests/lifecycle-skills.test.sh:255` — the append guard matches zero files

```bash
if grep -qE '>>[[:space:]]*"?[^"]*decisions\.jsonl' "$f"; then
```

Run verbatim over `bin/priest-*` and `lib/*.sh`: **no matches.** Both real writers use
a variable:

```
bin/priest-decide:263   printf '%s\n' "$row" >> "$LOG" || priest_die "cannot append to $LOG"
bin/priest-shadow:309   printf '%s\n' "$row" >> "$LOG"
```

The same file's `STATE.json` guard deliberately matches both the variable and the
literal form, with a comment saying the variable form alone *"is evadable by renaming
it."* That lesson was not carried across. Also uncovered: `>` truncating writes,
`tee -a`, and `jq … > file`.

## F15 · `tests/flow-drift.test.sh:124` — the rate guard's alternation has holes

```bash
grep -nE '[0-9]+ ?% |[0-9]+/[0-9]+ (of|runs|measurable)|\bn=[0-9]+'
```

`[0-9]+ ?% ` requires a **trailing space**, and the fraction arm requires one of three
exact words. Verified — this line passes the guard:

```
Capture held on 47/62 clones, an agreement rate of 71%.   → NO MATCH
```

This is the single check that makes "a rendering of the flow is safe" true.

## F16 · `tests/handoff.test.sh:72` — schema validation degrades to a syntax check

```bash
if [ "$HAS_AJV" = true ]; then
  ajv validate -s "$schema_file" -d "$json_file" >/dev/null 2>&1
else
  # Fallback: just check valid JSON structure
  jq empty "$json_file" >/dev/null 2>&1
fi
```

`ajv` is not on PATH here, so five positive conformance tests assert only that
`jq -n` emitted valid JSON — and are printed as **PASS**, not skipped. Deleting
`required` and every `enum` from `lib/schema/handoff.schema.json` leaves the suite
green.

## F17 · `tests/install.test.sh:68` — the catch-all arm passes on empty output

```bash
e="$("$BIN/$c" --help 2>&1)"
case "$e" in
  *"No such file or directory"*|*"command not found"*)
    bad "$c cannot resolve lib/ through the symlink" ;;
  *) ok "$c resolves lib/ through the symlink" ;;
esac
```

Any command that dies quietly yields `e=""` and takes the catch-all — the exact
regression this file's header says it exists for.

---

# Doc-vs-code drift

## F18 · The egress sweep does not cover git

`CLAUDE.md`, `docs/FLOW.md` and `docs/SETTINGS.md` all state that `priest-send` is
*"the only command in the repo that can open a socket."*
`tests/no-silent-invocation.test.sh` check 4d matches
`(curl|wget|nc|telnet|ncat|socat)` and `/dev/tcp/`. Three commands make remote calls
today:

```
bin/priest-release:118        git push -q origin HEAD
bin/priest-check-version:94   git ls-remote --tags --refs origin
bin/priest-update:181         git -C "$ROOT" fetch --tags --quiet origin
```

`ssh`, `scp`, `rsync`, `openssl s_client` and interpreter one-liners are also absent
from the alternation. `docs/FLOW-REVIEW.md` already records this; the three doc
claims are still stated unqualified.

## F19 · `docs/LESSONS.md` names two enforcers that are not in this suite

`tests/enforcement-spine.test.sh` and `tests/spec-inventory.sh` do not exist under
`tests/`. Both live in `plugins/crusher/tests/` — inside the vendored plugin — and
are not run by `tests/run-all.sh`.

---

# Prevent — tags, sibling sweeps, guardrails

| Tag | Findings | Sibling sweep |
|---|---|---|
| `state` / identity | F1 | Local to one function; all three consumers of `state_sig` inherit it — dedup, label, snapshot filename |
| `validation` | F4, F5, F9–F11 | Swept all four adapter jq programs. Same class found in `findings.jq:126` (a path regex capturing `3.5x` out of prose) and `findings.jq:161` (`test("weakly-satisfied")` firing on *"this is not weakly-satisfied at all"*) |
| `persistence` | F3, F8 | Swept — 4 unchecked-`cat` sites, 0 locks repo-wide |
| `test-vacuity` | F2, F12–F17 | Swept all 36 suites |
| `api-contract` | F6, F18, F19 | Swept every `bin/` log resolution |

**Confirmed sound, and worth keeping as the pattern:** `void-floor.test.sh`,
`settings-drift.test.sh` (extractions 1–3), `flow-drift.test.sh` (self-checks),
`one-prompt.test.sh`, `harvest.test.sh`, `classify.test.sh`, `send.test.sh`. Each
asserts its own extraction non-empty before comparing, and would catch a mutation.

## Guardrails — described, not implemented

1. **F1** — add `repo` to the signature slice, or key the snapshot and the label on
   `(repo, state_sig)`. The test that matters is a fixture with two same-branch runs
   in different clones.
2. **F2** — move `[ "$fail" -eq 0 ] || exit 1` to the end of the file.
3. **F4** — filter `--stats` on `outcome != "none"` rather than on surface names, and
   give `priest-decide` the guard `priest-shadow:278` already has.
4. **F6** — route the decisions log through `priest_setting log` in all four readers.
5. **F9–F11** — add a near-miss fixture per hard stop with the discriminating field
   **absent** rather than false. Absent is the case none of them covers.
6. **F8** — `mv` instead of `cat >`, with `|| priest_die`, and a `chmod` after, since
   `mktemp` creates `0600`. Note `bin/priest-contract-drift:483` already uses `mv` and
   pays the mode cost; nowhere in the repo is both atomic and mode-preserving.

---

# Verify

Every finding above carries a quoted line and a reproduction run in-session. Four
independent fresh-context sweeps were run as the cross-check — shell safety, test
vacuity, doc-vs-code enforcement, and classifier logic — and every claim was
re-verified before inclusion.

**Three candidates did not survive verification and are not reported:** a
`void-floor.jq` trap said to orphan a temp file (it re-lists the file, so it does
not), a `local x="$(cmd)"` status-masking class (zero instances in the repo), and
unquoted path expansions (the two found are deliberate word-splitting, documented at
the call site).

## Out-of-scope observations

- `lib/route-sources.jq:15` is dead **and** broken — `test(.match)` indexes a string
  (`Cannot index string with string "match"`), and `bin/priest-route-sources:26`
  assigns `FILTER` to it and never uses it; the bin inlines a corrected filter.
- `adapters/crusher/observations.jq:96` coerces a malformed container to `[]` before
  its own readability test, so "could not read it" is byte-identical to "looked and
  found nothing" — the R9/R11 split the module exists for.
- `bin/priest-release:118` pushes after the commit and annotated tag already exist,
  and the retry is then refused by its own `:78` guard.

---

# Verdict

**Not clean.** Three blockers (F1, F2, F3), six required before merge (F4–F8, plus
F14, which is what makes F1 undetectable), ten suggestions.

The pattern worth naming: **this repo's rigor is real, and it is unevenly enforced.**
`void-floor`, `flow-drift`, `settings-drift` and `harvest` self-check their
extractions and would catch a mutation. But the invariant with the most emphatic
prose in `CLAUDE.md` is guarded by two sections that cannot fail the suite; the
corpus every published rate rests on has no repo in its identity; and the command
that answers *"is Step 1 done?"* is reading a file with one row in it while
thirty-five sit elsewhere.

None of the classifier fail-opens has misrouted a real run — all 60 were checked, and
the honest number is zero. **F1 is different:** it needs only two clones with the
same branch name at a plan gate, and it corrupts the number the whole project is
gated on.

---

# How to reproduce

```bash
# F1 — signature collision
. lib/priest-lib.sh
priest_state_signature <(jq '.repo="/w/repo-A"' fixtureA.json)
priest_state_signature <(jq '.repo="/w/repo-B"' fixtureA.json)

# F1(a) — label bleed: two rows sharing a sig, then one label
PRIEST_LOG=/tmp/two.jsonl bin/priest-label <sig> approve "reviewed repo-A's plan"
jq -c '{repo,verdict,human,human_reason}' /tmp/two.jsonl

# F2 — post-gate sections
awk 'NR>266 && /exit/' tests/no-silent-invocation.test.sh   # empty
bash tests/no-silent-invocation.test.sh | tail -4           # summary prints BEFORE two oks

# F3 — the jq does not compile
echo '[{"artifact_ref":"/nope"}]' | jq "map(select(.artifact_ref as \$ref | -f \$ref | not))"

# F4/F5 — non-decisions counted, mixed groups collapsed
bin/priest-shadow --stats --log ~/.claude/priest/decisions.jsonl
jq -s -r 'map(select(.surface!="terminal" and .surface!="unparseable"))
          | group_by(.surface)[]
          | "\(.[0].surface): \(map(.outcome)|group_by(.)|map("\(.[0])×\(length)")|join(", "))"' \
  ~/.claude/priest/decisions.jsonl

# F6 — the reader ignores the setting the writer honours
PRIEST_LOG=~/.claude/priest/decisions.jsonl bin/priest-shadow --stats | head -2

# F7 — corruption on a healthy repo, plus a false defect row
PRIEST_ERROR_LOG=/tmp/err.jsonl bin/priest-inquest --all; jq -c . /tmp/err.jsonl

# F9–F11 — the fail-open routes, with the control
jq --argjson cap 3 --argjson age_sec 10 --argjson stale_sec 600 \
   -f adapters/crusher/classify.jq state.json | jq -c '{surface,outcome}'

# F9–F11 calibration — do these shapes occur?
jq -s -r 'map(.gates.merge) | map(if . == null then "absent"
          elif (has("required")|not) then "PRESENT-BUT-NO-required"
          else "required:\(.required) acked:\(.acked)" end)
          | group_by(.)|map("\(.[0])  ×\(length)")[]' ~/.claude/priest/corpus/state/*.STATE.json

# F12 — the guard greps for a pipe the file does not contain
grep -qE '^push\|' <(awk -F'|' 'NF>=4 && $1!="" {print $1}' <<< 'push|a|b|c') && echo match || echo "no match"

# F15 — the rate guard's hole
printf 'Capture held on 47/62 clones, an agreement rate of 71%%.\n' \
  | grep -nE '[0-9]+ ?% |[0-9]+/[0-9]+ (of|runs|measurable)|\bn=[0-9]+' || echo "MISSED"
```
