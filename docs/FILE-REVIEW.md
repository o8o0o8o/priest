# FILE-REVIEW — does each file still earn its place?

A per-file audit of this repository, asking of every tracked file: **name the
failure its absence would cause.** That is **R20** ([`RULES.md`](RULES.md)) turned
on the repo itself — the same move [`FLOW-REVIEW.md`](FLOW-REVIEW.md) makes for the
flow's steps.

**Status: verdicts only. Nothing here has been applied to the code.** No file was
deleted, moved or edited by the audit that produced it. Acting on a row is a
separate decision.

**Audited against commit `5c2c41da94439cd21a14fed20d9aea4668ab9822`** — 245 tracked
files. Every figure below carries the command that produced it, so a disagreement is
settled by re-running rather than by argument.

## The bar, and why it is not "does code import it"

Import-reachability is the wrong test here and would have been actively
destructive: roughly a fifth of this repo is documentation that code cites *by
section number* (`bin/priest-estimator` and `bin/priest-rework` quote
[`USE-CASES.md`](USE-CASES.md) §2.1/§2.2 in their own output), and another slice is
read on demand by a human. A necessity audit keyed to imports would have proposed
deleting most of `docs/`.

So each file is judged on three signals, applied as a **ladder** — they are not peers:

1. **Reachability beats reference count.** Three loaders here find their inputs
   without ever naming them: `tests/run-all.sh:14` globs `*.test.sh`, `install.sh`
   carries `CMDS=(…)`/`SKILLS=(…)` array literals, and 31 of the 32 `bin/` commands
   source `lib/priest-lib.sh`. A file reached that way is needed regardless of a zero
   reference count. The exception is named by the pinned command in "How to re-derive
   every figure" below.
2. **Support from a dead file is not support.** Inbound references whose sources
   are themselves cut do not sustain a verdict.
3. **A third search before any cut.** The two signals are **not** claimed
   exhaustive — a file can be load-bearing through a mechanism neither anticipated.
   Nothing is cut until a bare-stem search across the whole tree, comments included,
   also comes back empty.
4. **`unclear` is the resting state, not `cut`.** A guess is worse than the gap
   (**R41**'s shape), and a wrong cut is the one verdict here that costs real work.

**Why the ladder exists, measured.** The reference graph alone nominates 7 files
with zero inbound references. Independently checking each, **5 of the 7 are wrong** —
they are test files that `tests/run-all.sh` runs by glob. A reference-only audit of
this repo would have had a **71% false-positive rate** on its own kill list.

### Verdict vocabulary — closed, four values

| verdict | meaning |
|---|---|
| **keep** | a failure can be named for its absence |
| **cut** | no failure can be named, and all three searches came back empty |
| **fold** | the content is needed, its location is not — merge it somewhere reachable |
| **unclear** | the evidence does not settle it |

(The verdict names are bolded rather than backticked here on purpose: the checks
below treat any row opening with a backticked cell as a data row, so an example
table written in the data table's shape would be counted as data.)

## What the audit found

**One file is dead, one is misplaced — and the dominant problem is not necessity at
all, it is reachability.**

| verdict | count |
|---|---|
| **keep** | 119 |
| **fold** | 1 |
| **cut** | 1 |
| **unclear** | 0 |

A cut rate of 1 in 121 is low, and the reason is visible in the repo's own habits:
`CLAUDE.md` records a standalone workflow diagram that "was tried and removed once
already", and the three harvest files carry an explicit exit rule ("a rule … leaves
when it stops matching"). Things here tend to be removed when they stop earning their
place, so few are left that have.

That low rate is not the same as a clean bill of health, and the single cut is worth
more than its share of the count — it was found only after the first draft of this
audit asserted the opposite. See finding 4.

**`unclear` is defined and unused, and that is a decision rather than an oversight.**
An intermediate draft parked three `lib/schema/` files there on the grounds that
nothing mechanical breaks when they are deleted. That was wrong twice over: rung 4
governs the boundary before a **cut**, not the one before a `keep`, and "nothing
mechanical breaks" is exactly the import-reachability bar this document opens by
rejecting — the bar under which `docs/LESSONS.md` would also fall, and it is kept.
Each of the three names a real consequence (a live citation left pointing at nothing,
a stage left with an unspecified output contract), so each is `keep`. The vocabulary
keeps the value because a future audit will need it; this one did not.

The findings, in the order they cost you something:

### 1. Fourteen of thirty-two `bin/` commands never reach `PATH`

`install.sh` links the commands named in its `CMDS` array. Fourteen are absent from
it: `priest-amend`, `priest-census`, `priest-config`, `priest-final-review`,
`priest-harvest`, `priest-inquest`, `priest-plan-summary`, `priest-purge`,
`priest-reconcile`, `priest-report`, `priest-route-sources`, `priest-sustain`,
`priest-void-floor`, `priest-withhold`.

None of them is a stub: they run 132–733 lines with no `TODO`/skeleton marker
(`wc -l` over the fourteen; `priest-route-sources` 132 is the smallest,
`priest-harvest` 733 the largest), they are documented in `README.md`, several are
described in `CLAUDE.md`'s Status section as built and working, and **six** of them are
bound by `tests/lifecycle-skills.test.sh` (`:53-58` declares sustain, withhold, inquest,
reconcile, amend, purge — every one of the six is also absent from `CMDS`). So this is mostly not dead code; it is **working
code a user cannot invoke after installing**. Five of them — `priest-config`,
`priest-final-review`, `priest-report`, `priest-void-floor`, `priest-harvest` — are
named in `CLAUDE.md` as instruments the project's own readings depend on.

**On the liveness probe, and a correction worth recording.** 29 of the 32 commands
answer `--help` with exit 0. Three do not, each for a different reason, and none of
the three is "the command is broken": `priest-census` rejects the flag outright
(`priest: Unknown option: --help`), `priest-plan-summary` treats it as a file path
(`Error: PLAN.md not found at --help`), and `priest-label` ignores it and falls
through to normal operation, then exits 1 because a fresh worktree has no decisions
log. The first draft of this audit reported all three as exit 0, because its probe
captured `rc=$?` after a pipeline and so read `head`'s status rather than the
command's. The corrected figure is above; a missing `--help` is a small UX
inconsistency across `bin/`, not a defect in these three.

### 2. `skills/gleaner/` is shipped but not installed

`install.sh` carries `SKILLS=(priest lurker ripper)`. `CLAUDE.md` describes gleaner
as the stage that wraps and sends the issue report. It is in the repo, it is not on
the machine after install.

### 3. `bin/priest-plan-summary` is broken on real input

It exits 0 on `--help`, but on an actual plan it fails:

```
bin/priest-plan-summary: line 132: [[: 0
0: syntax error in expression (error token is "0")
```

A multi-line value used in an arithmetic context. Its only functional consumer is
`plugins/crusher/skills/crusher/SKILL.md`, which calls it at the plan-approval gate.
It is simultaneously uninstalled and untested (`tests/plan-summary.test.sh` does not
exist), which is plausibly why nothing caught it.

### 4. `lib/route-sources.jq` is dead — and the first draft of this audit said it was not

The only reference to it in the whole tree is a variable nothing reads:

```sh
grep -n 'FILTER\|inline filter' bin/priest-route-sources
git grep -n 'route-sources\.jq'
```

`bin/priest-route-sources:26` sets `FILTER="$HERE/../lib/route-sources.jq"` and never
reads `FILTER` again. Line 81 says what happened instead: `# Route using jq with
inline filter`. The two are not interchangeable either — the `.jq` file takes
`{manifest, task}` on stdin, the inline filter takes the manifest on stdin with
`--arg task`, so the file is a superseded generation rather than a spare copy. And
`tests/route-sources.test.sh` never mentions it.

**This is the audit's own miss, and it is worth recording why**, because the reason
generalises. The file's inbound figure is `1/1` and re-derives perfectly — the
reference genuinely exists. What does not exist is a *load*. The same defect was found
twice inside `lib/schema/` (items 7 and 8 under "What to do with this"), but the sweep that
found them was scoped to that directory, so the file one level up with the identical
shape kept a `keep` verdict resting on a loader that does not load and a test that
does not cover it. A reference count cannot tell an assignment from a use, and neither
can a reader who stops at the reference.

### A smaller one, already visible in the table

`CLAUDE.md:72` opens *"Seven documents are **not** in any list above"* and then lists
**eight** — one bullet names both `LEDGER-PLAN.md` and `LEDGER-SPEC.md`. This audit
adds a ninth, so the word is corrected in the same commit.

And `FLOW-REVIEW.md` — 821 lines of verified audit — is referenced by **nothing**,
not even `CLAUDE.md`. It is kept (see its row), but it is the precise failure this
document was almost about to repeat, which is why `CLAUDE.md` now points here.

## How to re-derive every figure

Run from the repository root. None of these depends on the audit's own scratch files.

**Every command that reads the file tree is pinned to the audited commit**, and that
is load-bearing rather than tidy: this document names ~121 paths, so it becomes a
citer of nearly every file it reviews. Re-run against the *working* tree and each
inbound figure reads one higher, and the tracked-file count reads 246 instead of 245 —
the audit would appear wrong about itself. Pinning makes the figures reproducible for
good; drop `$B` from any command to see today's number instead.

**Two commands below are deliberately unpinned**, because they execute code rather
than read a tree and a historical commit is not runnable from here: the `--help` probe
and the line-count. Both therefore report *today*, and if `bin/` gains or loses a
command their figures will drift from the ones quoted above. That is a real limitation
rather than an oversight — the fix a reader wants is `git stash` to the audited commit
and re-run, not a different command.

```sh
B=5c2c41da94439cd21a14fed20d9aea4668ab9822
```

The inventory, by area (the 245 total and the 124/37/32/21/10/9/6/4/2 split):

```sh
git ls-tree -r --name-only $B | awk -F/ '{ if (NF==1) print "(root)"; else if ($1=="plugins") print $1"/"$2; else print $1 }' | sort | uniq -c | sort -rn
```

The inbound reference count for any one file — the `inbound` column's first number,
how many *other* tracked files name it by full path (`docs/RULES.md` → 10):

```sh
p=docs/RULES.md; git grep -l -F -- "$p" $B | sed "s/^$B://" | grep -vxF "$p" | wc -l
```

The 14 `bin/` commands `install.sh` never links onto `PATH`:

```sh
cmds="$(git show $B:install.sh | sed -n 's/^CMDS=(\(.*\))$/\1/p' | tr ' ' '\n' | sort -u)"
for f in $(git ls-tree -r --name-only $B -- bin); do b="$(basename "$f")"; echo "$cmds" | grep -qxF "$b" || echo "$b"; done
```

The one skill it never links (`gleaner`):

```sh
sk="$(git show $B:install.sh | sed -n 's/^SKILLS=(\(.*\))$/\1/p' | tr ' ' '\n' | sort -u)"
for d in $(git ls-tree -r --name-only $B -- skills | cut -d/ -f2 | sort -u); do echo "$sk" | grep -qxF "$d" || echo "$d"; done
```

The 13 `bin/` commands with no matching test file:

```sh
for f in $(git ls-tree -r --name-only $B -- bin); do b="$(basename "$f")"; s="${b#priest-}"; git cat-file -e "$B:tests/$s.test.sh" 2>/dev/null || echo "$b"; done
```

The documents `CLAUDE.md`'s "reachable only from here" section listed at the audited
commit, against the number it claimed there (`Seven` vs `8`):

```sh
git show $B:CLAUDE.md | awk '/documents are \*\*not\*\* in any list above/,/^The phases live in/' | grep -oE '\]\(docs/[A-Za-z-]+\.(md|html)\)' | sort -u | wc -l
```

Which `bin/` commands answer `--help` cleanly (29 of 32; the three that do not are
named above). **Capture the status directly, not after a pipeline** — reading `$?`
past a `| head` yields the pager's status and reports every command as passing,
which is exactly the mistake the first draft of this audit made:

```sh
for f in bin/*; do out="$(bash "$f" --help 2>&1)"; rc=$?; [ "$rc" = 0 ] || printf '%-24s rc=%s\n' "$(basename "$f")" "$rc"; done
```

The 132–733 line range across the fourteen uninstalled commands, and the sizes quoted
for individual files (`docs/FLOW-REVIEW.md` 821, `.claude/SOURCES.md` 185):

```sh
git ls-tree -r --name-only $B -- bin | while read -r f; do printf '%6s %s\n' "$(git show "$B:$f" | wc -l)" "$f"; done | sort -n
git show $B:docs/FLOW-REVIEW.md | wc -l; git show $B:.claude/SOURCES.md | wc -l
```

Which `bin/` command does not source `lib/priest-lib.sh` (ladder rung 1's exception):

```sh
for f in $(git ls-tree -r --name-only $B -- bin); do git show "$B:$f" | grep -q 'priest-lib.sh' || echo "$f"; done
```

And the dead `FILTER` variable behind finding 4 — assigned once, never read:

```sh
grep -n 'FILTER' bin/priest-route-sources; git grep -n 'route-sources\.jq'
```

## `plugins/crusher/**` — assessed as one unit

The vendored fork is **124 of the 245 tracked files** and is deliberately **not**
reviewed per-file. `plugins/crusher/VENDORED` pins a `tree_sha` whose own note says
it *"covers plugins/crusher minus this file and goes stale on any further edit,
which is the point"*, and `bin/priest-contract-drift` recomputes and compares it on
every run. Deleting a single file inside the directory would break that hash and the
drift check with it — so per-file necessity is not a question this fork admits.

As a unit: **keep**. Removing it breaks `bin/priest-contract-drift` (which reads the
plugin's prose to verify `CONTRACT.md`), the tier-cap authority `lib_lb_cap_for_tier`
that `bin/priest-shadow` resolves against, and every test that classifies a real
`STATE.json`. Verified in sync at this commit: `fork tree matches VENDORED
(d6700cc2c722850a)`.

The one thing worth flagging about it is not a file but a property: it is a **fork**,
not a vendoring, so `upstream_version`/`upstream_commit` record ancestry only and
upstream cannot be diffed against it. `VENDORED`'s own note says so.

---

## Verdicts

`inbound` is *by-path* / *by-basename* — how many other tracked files name this file,
counted precisely and then loosely. The two differ where a basename repeats
(`README.md`, `SKILL.md`, `ADAPTER.md`, `VERSION`), so the first number is the real
signal and the second is recall.

The `what breaks` column is the R20 test and the only thing a verdict rests on. It
names a consequence of the file's **absence** — never what the file is or how good it
is. Where the honest answer is "nothing mechanical breaks", the row says that, and the
verdict is not `keep`.

### Root

| path | verdict | inbound | loaded by | what breaks if it goes |
|---|---|---|---|---|
| `.gitignore` | keep | 7/7 | git, on every command | The identified stores — `decisions.jsonl`, `snapshots/`, context bundles — become committable, which is the one thing `CLAUDE.md`'s identity invariant forbids outright. |
| `CHANGELOG.md` | keep | 19/19 | nothing opens it — `bin/priest-release` does **not** touch it (`grep -in changelog bin/priest-release` is empty; it builds `--notes` from `git log --pretty` at `:50-57`) | The only human-written per-version record of what changed disappears; `git log` still has the commits but not the editorial summary. No command breaks — this is a documentary loss, and the reason the row is not stronger. |
| `CLAUDE.md` | keep | 44/44 | session-start load | Every agent and contributor loses the read-order for the four authorities, the invariants, and the only pointer to nine otherwise-unreachable docs — which is how `docs/FLOW-REVIEW.md` already became invisible. Second-highest inbound count in the repo, after `lib/priest-lib.sh` at 49. |
| `README.md` | keep | 33/33 | human entry point | The only place all 32 commands are described together goes, and the fourteen that `install.sh` never links lose their sole documentation — the evidence finding 1 rests on. |
| `VERSION` | keep | 35/35 | `bin/priest-check-version`, `bin/priest-update`, `install.sh` | The update path breaks: the version check has nothing to compare against the newest release tag, so `priest-update` can no longer tell whether it is behind. |
| `install.sh` | keep | 30/30 | entry point (`bash install.sh`) | Nothing reaches the machine — no command on `PATH`, no skill in `~/.claude/skills`. Also the file findings 1 and 2 are about. |

### `.claude/`

| path | verdict | inbound | loaded by | what breaks if it goes |
|---|---|---|---|---|
| `.claude/SOURCES.md` | fold | 0/0 | nothing | Anyone configuring source routing loses the only how-to that exists — `docs/SETTINGS.md:65` gives `sources_manifest` one table row and no instructions. `fold` rather than `keep` because nothing references it: not `CLAUDE.md`, not `README.md`, not `SETTINGS.md`, and a bare-stem search finds only unrelated all-caps matches in three comments. The content is needed and this location hides it. |
| `.claude/sources-manifest.json` | keep | 6/6 | `bin/priest-route-sources` reads it at runtime via `priest_setting sources_manifest` | Source routing stops working — `priest-route-sources` has no manifest to route against, and `tests/route-sources.test.sh` fails. |

### `adapters/`

**On how these load.** Only `classify.jq` is run as a jq *program* (`-f "$CLASSIFY"`,
at `bin/priest-decide:120` and `bin/priest-shadow:265`). The other four are jq
**modules**, pulled in with `-L <dir>` + `include` — `bin/priest-analyze:122`,
`bin/priest-progress:116,150`, `bin/priest-report:191,217`,
`bin/priest-void-floor:198`. The distinction is load-bearing rather than pedantic:
`CLAUDE.md` explains that `classify.jq` stays a program precisely because giving it an
`include` would make `-L` mandatory at 38 call sites.

| path | verdict | inbound | loaded by | what breaks if it goes |
|---|---|---|---|---|
| `adapters/crusher/ADAPTER.md` | keep | 3/9 | read by a human adding an adapter | Adapter #2 has no contract to meet — the five obligations exist nowhere else — and `docs/PIPELINE.md`'s stage-vs-adapter split loses the half that defines what an adapter is. |
| `adapters/crusher/classify.jq` | keep | 17/26 | jq **program**: `-f "$CLASSIFY"` at `bin/priest-decide:120`, `bin/priest-shadow:265` | priest cannot classify a surface at all, so `priest-shadow` and `priest-decide` stop routing; `tests/classify.test.sh` and `tests/flow-drift.test.sh` both fail. |
| `adapters/crusher/consume-at.json` | keep | 4/4 | `bin/priest-harvest` reads it | The findings ledger loses its taxonomy input and `tests/ledger-taxonomy.test.sh` fails. |
| `adapters/crusher/findings.jq` | keep | 2/6 | jq **module** (`-L`+`include`) at `bin/priest-report:217` and `bin/priest-send:719` | `priest-report` cannot extract anything, so the 641-row issue feed goes to zero and `report.schema.json` has no producer. |
| `adapters/crusher/observations.jq` | keep | 8/13 | jq **module** at `bin/priest-analyze:122` and `bin/priest-report:191` | The abnormality clauses stop firing, so `priest-analyze`'s prose list and the `flags_raised` count both empty out — and because they share this one source, a divergence between them would make the dashboard's false-quiet reading false. |
| `adapters/crusher/progress.jq` | keep | 3/6 | jq **module** at `bin/priest-progress:116,150` | `priest-progress` cannot render — the phase ladder, gate paths and loop list live only here — and `tests/progress.test.sh` fails. |
| `adapters/crusher/void-floor.jq` | keep | 2/3 | jq **module** at `bin/priest-void-floor:198` | Q4 cannot be read. It also carries the second, deliberate copy of the classifier's dimension vocabulary; losing it removes the thing `tests/void-floor.test.sh` binds against `classify.jq`, so a drift between them would stop being caught. |
| `adapters/lurker/ADAPTER.md` | keep | 0/8 | read by a human working on the stage | The argument for why a stage lives under `adapters/` disappears, and the next contributor re-litigates it — the file's own first paragraph exists to answer exactly that objection (a `stages/` directory would split the "anything plugin-shaped lives here" rule for no gain). Zero by-path is not absence: `CLAUDE.md` references this class by glob. |
| `adapters/ripper/ADAPTER.md` | keep | 0/9 | read by a human working on the stage | Ripper's four stage obligations from `docs/PIPELINE.md` go unrecorded, leaving nothing to check a change to the stage against. |

### `bin/` — installed onto `PATH`

| path | verdict | inbound | loaded by | what breaks if it goes |
|---|---|---|---|---|
| `bin/priest-analyze` | keep | 10/31 | `install.sh CMDS` | **R46**'s two capture rates go unmeasured, so nobody can tell whether a decision reached both ledgers — the check that catches a decision lost to calibration for good. |
| `bin/priest-check-version` | keep | 6/14 | `install.sh CMDS` | Nothing reports that a newer release exists. It also contracts to exit 0 on every path inside the error recorder, so `tests/error-capture.test.sh` loses one of the two commands it holds to that. |
| `bin/priest-context` | keep | 9/11 | `install.sh CMDS` | A context bundle can no longer be validated and `--require-profile`'s exit 3 stops firing, so the profile-mismatch guard is gone; `tests/pipeline.test.sh` can no longer hold the third-party-data rule. |
| `bin/priest-contract-drift` | keep | 10/16 | `install.sh CMDS` | `CONTRACT.md` can drift from the plugin with nothing to catch it, and the vendored fork's `tree_sha` stops being verified — the two checks that stand between a moved field and a confidently-wrong classification. |
| `bin/priest-decide` | keep | 13/25 | `install.sh CMDS` | No decision can be recorded *at* the gate, which is the only moment it can be. It is also one of exactly two commands allowed to append to a decisions log, so `tests/lifecycle-skills.test.sh` loses half of what it asserts. |
| `bin/priest-decompose` | keep | 9/11 | `install.sh CMDS` | A ripper split reaches its human gate with no well-formedness check — and that gate has no exception rule, so nothing else would catch a malformed one. |
| `bin/priest-estimator` | keep | 7/12 | `install.sh CMDS` | The one reading whose n grows per run with no human (**R47**) stops growing; estimate-versus-actual calibration has no instrument. |
| `bin/priest-label` | keep | 6/14 | `install.sh CMDS` | The corpus keeps priest's verdicts and loses the human answers to score them against, so every agreement rate becomes unmeasurable (**R28**). |
| `bin/priest-pending` | keep | 7/13 | `install.sh CMDS` | Nothing reports what is blocked on a human. Since priest ships no poller by design, this is the only notification there is — an escalation raised after the user walked away would reach nobody at all. |
| `bin/priest-policy` | keep | 9/18 | `install.sh CMDS` | The three gate keys lose their owner and their `ask` defaults, so the push prompt has no standing answer and `tests/one-prompt.test.sh` cannot assert which keys must *not* exist. |
| `bin/priest-prior-art` | keep | 12/17 | `install.sh CMDS` | The parked followups go back to 0 reads — 354 across 50 runs (`docs/RETROSPECTIVE.md:128`) — and `tests/prior-art.test.sh` loses the command it enforces **R45** on. |
| `bin/priest-progress` | keep | 6/9 | `install.sh CMDS` | Nothing reports where a run currently stands, and `tests/progress.test.sh` — which proves the core/adapter split by rendering a stub adapter — has nothing to render through. |
| `bin/priest-release` | keep | 4/6 | `install.sh CMDS` | No release can be cut: this is what bumps `VERSION`, tags, and builds notes from `git log --pretty` (`:50-57`). Note it does **not** write `CHANGELOG.md` — `grep -in changelog bin/priest-release` is empty. |
| `bin/priest-retro` | keep | 10/13 | `install.sh CMDS` | The 2i retrospective stops being recorded, and with it the two refusals that keep the store honest — a row with no cause (**R41**) and a context gap with no quoted finding (**R42**). |
| `bin/priest-rework` | keep | 11/17 | `install.sh CMDS` | Q1 goes unmeasured — the only independent quality signal the process readings have. Its blame-based content addressing is also what stops file overlap being counted as rework (**R48**). |
| `bin/priest-send` | keep | 26/38 | `install.sh CMDS` | Telemetry stops reaching the dashboard. More load-bearing than that: `tests/no-silent-invocation.test.sh` names this command as the sole permitted transmitter of run data, so the file's identity — not just its behaviour — is what the egress guarantee is written against. **State the invariant as transmission, not as sockets:** at this commit three other commands reach the network with git — `bin/priest-release:118-119` (`git push`), `bin/priest-check-version:94` (`git ls-remote --tags`) and `bin/priest-update:181,276` (`git fetch --tags`) — and the test's grep for `curl|wget|nc|telnet|ncat|socat` and `/dev/tcp` (`tests/no-silent-invocation.test.sh:215`) matches on none of them, because it never looks for `git`. Both are defensible — human-invoked, carrying priest's own source rather than run data — but "the only command that can open a socket" was false when this audit first repeated it from `CLAUDE.md`. |
| `bin/priest-shadow` | keep | 24/35 | `install.sh CMDS` | Nothing polls for runs sitting at a surface, and `--stats` — the only report of Step 1's exit criterion — disappears, so the gate blocking Step 2 can no longer be evaluated. |
| `bin/priest-update` | keep | 5/14 | `install.sh CMDS` | A managed install can no longer fetch a release. It also contracts to exit 0 on every `--auto` path so it never gates a run; `tests/auto-update.test.sh` loses what it binds. |

### `bin/` — present in the repo, **not linked by `install.sh`**

Every row here is `keep` on the R20 test and defective on reachability. The verdict
is about the file; finding #1 is about the installer.

| path | verdict | inbound | loaded by | what breaks if it goes |
|---|---|---|---|---|
| `bin/priest-amend` | keep | 5/9 | **not installed** | The only sanctioned way to change a run's state — emitting a directive the run applies to itself — disappears, which re-opens the forbidden mechanism it was rewritten to replace (it used to `cp` over a run's `STATE.json`). `tests/lifecycle-skills.test.sh` loses one of the **six** commands it binds (`:53-58` declares sustain, withhold, inquest, reconcile, amend, purge). |
| `bin/priest-census` | keep | 4/5 | **not installed** | Nothing reports on the run queue, and `tests/census.test.sh` — its only coverage — has nothing to test. Named in `docs/HANDOFF.md` as a `handoff.jsonl` reader, so that spec loses a consumer too. |
| `bin/priest-config` | keep | 11/20 | **not installed** | Every setting loses its declared default: `CLAUDE.md` calls this *the only place a default may be declared*, so removing it leaves the resolution chain with nothing to fall back to, and `tests/settings-drift.test.sh` can no longer bind `SETTINGS.md` to the call sites. Its absence from `CMDS` is the sharpest instance of finding 1. |
| `bin/priest-final-review` | keep | 11/13 | **not installed** | Q3 reverts to uncountable — the closed verdict vocabulary this command enforces is what replaced the free-text flag that made Q3 unmeasurable in the first place. |
| `bin/priest-harvest` | keep | 8/12 | **not installed** | The findings ledger has no backfill, so `LEDGER-PLAN.md` steps 0–2 stop being reproducible and its remaining steps have no working predecessor to build on. |
| `bin/priest-inquest` | keep | 3/6 | **not installed** | Nothing verifies run integrity or detects a corrupted run. `tests/lifecycle-skills.test.sh` loses a guarded command and `docs/HANDOFF.md` loses a named reader. |
| `bin/priest-plan-summary` | keep | 1/4 | **not installed**, and **broken** | `plugins/crusher/skills/crusher/SKILL.md` calls it at the plan-approval gate, so deleting it breaks a documented step of the fork's Phase 1. Keep and fix rather than remove — it crashes on a real `PLAN.md` (finding 3) and has no test. |
| `bin/priest-purge` | keep | 3/5 | **not installed** | Orphaned artifacts, temp snapshots and old decisions accumulate with no way to reclaim them. `tests/lifecycle-skills.test.sh` loses a guarded command; `docs/HANDOFF.md` loses a named reader. |
| `bin/priest-reconcile` | keep | 3/5 | **not installed** | The recorded reason a tempting implementation is *forbidden* is lost, and the working read-only `--list` half with it. Its header documents that the old body filed a `decisions.jsonl` row asserting *"Corrupted state reverted"* at confidence 1.0 for a revert that never happened — delete the file and the next person to want this feature rebuilds exactly that. |
| `bin/priest-report` | keep | 7/9 | **not installed** | The 641-row issue feed goes away and the envelope reverts to five scalars, so a reader can again learn how many issues a run produced and nothing about what they said — the state that left 354 parked followups unread. |
| `bin/priest-route-sources` | keep | 6/6 | **not installed** | `skills/priest/SKILL.md` Phase 0b step 1 invokes it by name, so lurker loses source routing and that documented step dead-ends. `tests/route-sources.test.sh` covers this command (though **not** `lib/route-sources.jq` — see finding 4). |
| `bin/priest-sustain` | keep | 2/7 | **not installed** | An interrupted run cannot be resumed at its last successful gate, and three commands that point at it as the recovery path — `priest-amend`, `priest-reconcile`, `priest-withhold` — start referring to something absent. |
| `bin/priest-void-floor` | keep | 7/10 | **not installed** | Q4 goes unmeasured, and with it the closed-population assertion (`decomposable · undecomposable · clean · no-entry` must sum to the runs seen) that stops a dropped run hiding inside an unstated denominator. |
| `bin/priest-withhold` | keep | 5/9 | **not installed** | The honest recording of a hold is lost — and its plain statement that priest *cannot* pause a run it does not control, which is what replaced a `.withhold` write nothing ever read. `tests/lifecycle-skills.test.sh` loses one of the six commands it binds. |

### `docs/`

**This block earns the most scrutiny and originally got the least.** The audit opens by
arguing that an import-based bar would have proposed deleting most of `docs/`; the
first draft then described these files instead of naming what their absence costs,
which is the same failure wearing a different hat. Every row below now states the
consequence, and where the honest consequence is "a human loses a reference nothing
mechanical depends on", it says that.

| path | verdict | inbound | loaded by | what breaks if it goes |
|---|---|---|---|---|
| `docs/BLIND-SPOTS.md` | keep | 3/8 | read on demand | **R39**'s published readability rates disappear, so a detector's silence can no longer be told apart from a clean run — every reading over a partly-unreadable population starts looking like one over a readable one. |
| `docs/CONTRACT.md` | keep | 12/19 | `bin/priest-contract-drift` validates it field by field | The drift check has nothing to validate, so a field the classifier reads can move in the plugin with nothing catching it — which is how a confidently-wrong classification gets shipped. |
| `docs/COST.md` | keep | 2/9 | read on demand | The measurement that subagent spend (≈911k tokens over 14 spawns) appears in **no** `actuals` field is lost, and cost readings silently revert to reporting runs as cheaper than they were. |
| `docs/DESIGN.md` | keep | 6/11 | authority for the phases | Two specific prohibitions the plan gate cites lose their source — §101 (a confidence number may not promote an escalate) and §48 (a judge's approve may not stand in for a human) — so the exception rule has nothing to rest on. |
| `docs/FLOW-REVIEW.md` | keep | 0/0 | nothing — see the note below this table | 821 lines of verified step-by-step audit, re-run against commit d566957 rather than carried forward: 76 ledger rows, 47 holding, 13 obsolete. Deleting it discards the evidence base for which flow steps earn their place. **But nothing references it** — not even `CLAUDE.md`. Same defect this document was about to repeat; it needs a pointer, which is a different fix from a fold. |
| `docs/FLOW.md` | keep | 3/4 | read on demand | The whole flow in one place. Its two copied tables are bound to `classify.jq` and the decisions schema by `tests/flow-drift.test.sh`, so it cannot silently drift. |
| `docs/GOALS.md` | keep | 2/9 | read on demand | G7 and the own-merits labels lose their definition, and so does the statement that value is not measurable from run state — the thing that stops a `quality.diff` ratio being rendered as a verdict (**R10**). |
| `docs/HANDOFF.md` | keep | 5/5 | read on demand | Three existing readers (`priest-inquest`, `priest-purge`, `priest-census`) are left with no definition of the row shape they read. Its own Status section discloses that no writer exists, so deleting it also erases the record that the gap is known. |
| `docs/LEDGER-PLAN.md` | keep | 4/4 | read on demand | The ledger's build order and exit criteria go, so steps 3+ have no stated next action and nothing marks 0–2 as done — the work restarts from an unknown position. |
| `docs/LEDGER-SPEC.md` | keep | 2/3 | read on demand, reachable only via LEDGER-PLAN | Whoever builds the ledger's remaining steps has no paths, formats, algorithms or failure policy to build against. Considered for `fold` into LEDGER-PLAN — rejected because the two are read at different times (PLAN for *what is next*, SPEC only while building), and merging them would put implementation detail in front of every reader who only wanted the next step. |
| `docs/LESSONS.md` | keep | 4/7 | read on demand | Path-keyed lessons are lost and the mistakes they record get repeated. Note the honest limit of this row: the file self-prunes by its own exit rule, so nothing *mechanical* breaks — the cost is repetition, not failure. |
| `docs/PIPELINE.md` | keep | 16/20 | read before touching `adapters/` | The stage-vs-adapter split loses its definition, and `CLAUDE.md` names that as the decision expensive to get wrong — a stage given gates manufactures yield points, and a stage writing a `decisions.jsonl` row inflates every published agreement rate. Highest by-path inbound count in `docs/` (16, against CONTRACT's 12 and RULES' 10) — the by-basename column ranks it second, but that is the recall number, not the signal. |
| `docs/PITFALLS.md` | keep | 4/9 | read on demand | Each tool trap loses its runnable reproducer, so the next person hits it and re-derives it. Also the only file here shareable outside the project, so the loss is not recoverable from project context. |
| `docs/PROCESS-RULES.md` | keep | 3/8 | read on demand | Six phase-keyed rules lose the sample they were measured on (6 of 11 clones), which is what lets a reader weigh whether one applies — a rule without its n is the thing **R8** exists to prevent. |
| `docs/RESEARCH.md` | keep | 2/3 | read on demand | Design choices lose their provenance and start reading as arbitrary, so the next contributor re-argues settled ground with no record of what shaped it. |
| `docs/RETROSPECTIVE.md` | keep | 3/10 | read on demand | The evidence the rules cite disappears — §4's parked entries with 0 reads are *why* **R45** and `priest-prior-art` exist, and §7.1 is what decides which retro fields are judged versus derived, so `priest-retro` loses the argument for its own shape. **Note the figure, because three other files get it wrong:** §4 (`:128`) counts **354** `followups[]` across **50** runs plus 16 deferred. The widely-quoted **423** is a different corpus — `docs/LEDGER-SPEC.md:17`, 60 runs across 12 repos — yet `CLAUDE.md:68`, `bin/priest-prior-art:7` and `docs/ROADMAP.md:84` all attribute 423 to RETROSPECTIVE §4. Find them with `git grep -n 423 docs bin CLAUDE.md`. |
| `docs/ROADMAP.md` | keep | 3/10 | read on demand | The gate blocking Step 2 until Step 1's exit criterion is met is gone, so the project can build ahead of its own evidence with nothing recording that it did. |
| `docs/RULES.md` | keep | 10/21 | authority for the rules | R1–R49 lose their single source, including **R20** at `:76` — the bar this entire audit rests on — and the eight rules that named tests enforce lose the text those tests are written against. |
| `docs/SETTINGS.md` | keep | 8/9 | read before adding a setting | `tests/settings-drift.test.sh` fails outright: it binds this doc to `bin/priest-config`'s registry and to the call sites, so removing it removes one of the three things that check must compare. |
| `docs/USE-CASES.md` | keep | 2/18 | **cited by section number from code** | `bin/priest-estimator` and `bin/priest-rework` quote its §2.1/§2.2/§5.5 definitions in their own output, so removing it makes both commands cite a section that does not exist — and the disqualification of `actuals.tokens_*` as a quality measure loses its authority. The clearest case against an import-based bar: only two files name its path. |
| `docs/findings-ledger.html` | keep | 3/6 | read on demand | The two ledger docs lose their evidence base — a corpus measured over 60 `STATE.json` files across 12 repositories — so a ledger decision can no longer be checked against why it was made. |

**Why `FLOW-REVIEW.md` is `keep` and `.claude/SOURCES.md` is `fold`, when both are
0/0 and referenced by nothing.** The two look identical on the signals and land
differently on the verdict, so the distinction has to be stated rather than assumed.
`fold` means *the content belongs inside another file*: `SOURCES.md` is setup
instructions for one setting, and `docs/SETTINGS.md` already owns that setting — the
content has a home that is not a file of its own, and merging it removes a file.
`FLOW-REVIEW.md` has no such home. It is a completed, commit-stamped audit
deliverable, the same shape as this document; merging 821 lines of evidence into
`FLOW.md` would corrupt the authority it audits. Its problem is purely that nothing
links to it — the fix is one line in `CLAUDE.md`, which adds no file and removes
none. Different defect, different verb.

That pointer is **not** added by this run: the approved scope was the audit plus its
own pointer, and quietly widening it would make the run's diff bigger than what was
agreed. It is listed under "What to do with this" instead.

### `lib/`

| path | verdict | inbound | loaded by | what breaks if it goes |
|---|---|---|---|---|
| `lib/priest-lib.sh` | keep | 49/51 | **sourced by 31 of the 32 `bin/` commands** — the pinned check returns only `bin/priest-plan-summary` | 31 commands stop working. It holds `priest_setting` — the single implementation of the settings precedence chain, where there used to be two that disagreed — and `priest_trap_errors`, so error capture disappears with it. Highest inbound count in the repo at 49. **The one exception matters:** `bin/priest-plan-summary` sources nothing, so it is outside `priest_trap_errors` — and it is the same command finding 3 reports as crashing on real input. The one command that fails is the one command whose failure is not recorded. |
| `lib/route-sources.jq` | cut | 1/1 | **nothing** — `bin/priest-route-sources:26` assigns `FILTER=…route-sources.jq` and never reads it; line 81 routes with an inline filter instead | **Nothing.** The one reference is a dead assignment, no test names the file, and it is a superseded generation rather than a spare: it takes `{manifest, task}` on stdin where the live inline filter takes the manifest with `--arg task`, so it could not be dropped back in unchanged. All three ladder rungs come back empty. See finding 4. |
| `lib/schema/context-bundle.schema.json` | keep | 2/2 | **nothing** — `bin/priest-context:41` assigns `SCHEMA=…` and never uses the variable again | The only written definition of a bundle's shape is lost, and `adapters/lurker/ADAPTER.md` — which points at it as the contract lurker's output must meet — is left citing nothing. No check fails, because `--validate` hand-rolls `jq -e "has(…)"` and the `--require-profile` exit 3 is custom code; that makes it undefended, not unnecessary. |
| `lib/schema/decisions.schema.json` | keep | 16/20 | `bin/priest-analyze:79`→`:87` at runtime; `tests/decide.test.sh:168`, `tests/flow-drift.test.sh:26`, `tests/lifecycle-skills.test.sh:74` read its enum | Four checks fail at once: `priest-analyze` can no longer read the surface enum so capture reports `n/a` instead of a rate, and the three tests that hold every writer inside that enum lose what they compare against — which is how three commands once wrote off-vocabulary surfaces into `decisions.jsonl` and inflated Step 1's exit criterion. The only schema with two independent consumers. |
| `lib/schema/decomposition.schema.json` | keep | 3/3 | `tests/ripper.test.sh:89` only | A ripper split loses its only shape contract, and since that gate has no exception rule and no confidence threshold, nothing else would catch a malformed decomposition before a human is asked to approve it. |
| `lib/schema/final-review.schema.json` | keep | 2/4 | **nothing** opens it | Two live citations start pointing at nothing: `bin/priest-void-floor:146` and `tests/void-floor.test.sh:303` both name this file as the authority for the (repo, run) identity rule they implement. Q3's closed verdict vocabulary also loses its written pin — `bin/priest-final-review` enforces it in code, so the enforcement survives and the definition does not. Same failure shape as `docs/USE-CASES.md`: a source cited by name that no longer exists. |
| `lib/schema/handoff.schema.json` | keep | 2/2 | `tests/handoff.test.sh:24` only | `tests/handoff.test.sh` fails, and the three existing `handoff.jsonl` readers lose the definition of the rows they read — the writer is absent by design, so this file is the whole specification. |
| `lib/schema/operations.schema.json` | keep | 7/7 | `tests/lifecycle-skills.test.sh:75` only | `tests/lifecycle-skills.test.sh` fails, and with it the closed `op` vocabulary that keeps operator actions out of `decisions.jsonl` — the exact mix-up that inflated every published agreement rate and Step 1's exit count (**R49**). `lib/priest-lib.sh:837` names the file in a `priest_die` message but does not read it. |
| `lib/schema/report.schema.json` | keep | 5/5 | **nothing** opens it | `skills/gleaner/SKILL.md:130` requires every emitted artifact to match this file, so deleting it leaves the gleaner stage with an unspecified output contract. `bin/priest-report:73-76` calls it *"the documentation of record"* — and in the same breath claims *"tests/report.test.sh binds the two"*, which is **false**: that test contains no reference to this file. So the contract is real, its stated guard is not, and removing the file would remove the definition while leaving the claim. |
| `lib/schema/retro.schema.json` | keep | 3/6 | `tests/retro.test.sh:380` only | `tests/retro.test.sh` fails — it validates written rows' keys and types against this file, so the 2i block loses the only thing checking which three fields are judged and which derived. Not read by `bin/priest-retro`, which writes the rows it describes. |

**A pattern worth naming, because it is easy to misread as rot.** Of the eight
schemas, exactly **one** is opened by a `bin/` command at runtime — `decisions`, via
`bin/priest-analyze:87`. **Four** are opened solely by a test (`decomposition`,
`handoff`, `operations`, `retro`). **Three** are opened by nothing at all
(`context-bundle`, `final-review`, `report`).

Hand-rolling the checks is a deliberate choice rather than neglect, and
`bin/priest-report:73-76` states it in full:

> Structural checks in jq rather than a JSON-schema validator: the repo depends on
> jq already, and adding a node toolchain to the critical path of a bash dispatcher
> for one schema is not a trade worth making. The schema file stays the documentation
> of record and tests/report.test.sh binds the two.

The reasoning is sound and the schemas are the documentation of record, exactly as it
says. **But the last clause is not true.** `tests/report.test.sh` contains no
reference to `lib/schema/report.schema.json`; nothing binds the two. So for the three
schemas nothing opens, a writer can drift from the shape its schema declares and no
test will notice — and for `report` specifically, a comment asserts the guard that
would have caught it.

`bin/priest-context:41` is the same shape of defect one step earlier: it assigns
`SCHEMA="$HERE/../lib/schema/context-bundle.schema.json"` and never reads the
variable. The file names its schema, looks like it validates against it, and does
not.

Neither is a reason to cut a schema. The fix in both cases is to make the binding
real — a test that reads the schema, and either a use for that variable or its
removal.

### `skills/`

| path | verdict | inbound | loaded by | what breaks if it goes |
|---|---|---|---|---|
| `skills/gleaner/SKILL.md` | keep | 2/74 | **not installed** (absent from `install.sh SKILLS`) | The issue report `bin/priest-report` produces loses the stage that wraps and sends it, so the 641 rows have no route to a reader. `CLAUDE.md` describes gleaner as a shipped stage, so removing the file would also make that description false — though today the installer already does, from the other direction (finding 2). |
| `skills/lurker/SKILL.md` | keep | 3/74 | `install.sh SKILLS` | Stage 1 disappears: no context bundle can be produced, `/priest`'s Phase 0b lurker branch dead-ends, and `tests/lurker.test.sh` has nothing to test. |
| `skills/priest/SKILL.md` | keep | 15/73 | `install.sh SKILLS` | `/priest` stops existing. This is the protocol the entire repository is built to serve — every command in `bin/` is either invoked from it or reports on runs it drove. |
| `skills/ripper/SKILL.md` | keep | 3/74 | `install.sh SKILLS` | Stage 2 disappears, so a task too large to run cannot be split, and the one gate with no exception rule and no timeout path loses the producer whose output it exists to check. |

### `tests/`

Every `*.test.sh` here is executed by `tests/run-all.sh:14`'s glob, so a zero inbound
count means nothing — this is the 71% false-positive class in full. The consequence
of deleting a test is uniform in shape: the claim it is the only guard for stops being
checked, and the next change that breaks that claim ships. Each row names the claim.

| path | verdict | inbound | loaded by | what breaks if it goes |
|---|---|---|---|---|
| `tests/run-all.sh` | keep | 6/8 | entry point (`bash tests/run-all.sh`) | The entire suite stops running, silently — every other row in this block becomes unreachable at once. |
| `tests/analyze.test.sh` | keep | 6/7 | `run-all.sh` glob | The capture reading and **R46**'s two-rate settlement stop being checked, so a decision lost to calibration would no longer be reported as lost. |
| `tests/auto-update.test.sh` | keep | 1/2 | `run-all.sh` glob | Nothing holds `priest-update --auto` to exiting 0 on every path, so a broken update could start gating the run it must never gate. |
| `tests/census.test.sh` | keep | 1/1 | `run-all.sh` glob | `priest-census` loses its only coverage entirely. |
| `tests/classify.test.sh` | keep | 9/10 | `run-all.sh` glob | Every surface loses its match and near-miss pair, so a classifier change could silently reroute runs. It is also what holds `watchlisted` *out* as an exception clause — remove it and a future promotion no longer has to argue with the measurement. |
| `tests/config.test.sh` | keep | 1/1 | `run-all.sh` glob | The settings registry loses its coverage, so a default could be declared in a second place with nothing objecting. |
| `tests/contract-repin.test.sh` | keep | 0/1 | `run-all.sh` glob | `--repin` could start recording "re-verified" for a contract nobody read — the check that it refuses when a field actually drifted stops running. |
| `tests/decide.test.sh` | keep | 2/3 | `run-all.sh` glob | The refusal to write a decision row with no verdict (**R33**) stops being enforced, so unscoreable rows re-enter the corpus. |
| `tests/error-capture.test.sh` | keep | 4/4 | `run-all.sh` glob | The recorder's prohibitions go unchecked — it could start changing an exit code, printing, recursing, or slowing the happy path, which are the four things that would make it unsafe to install everywhere. |
| `tests/estimator.test.sh` | keep | 1/1 | `run-all.sh` glob | `priest-estimator` loses its only coverage. |
| `tests/final-review.test.sh` | keep | 3/3 | `run-all.sh` glob | Q3's closed vocabulary stops being enforced and the n=0 reporting rule with it — so an empty corpus could start rendering as `0%`, which is the specific misreading that rule exists to prevent. |
| `tests/flow-drift.test.sh` | keep | 2/2 | `run-all.sh` glob | `FLOW.md`'s two copied tables stop being bound to `classify.jq`, so the precedence ladder could be reordered in code and left stale in the doc — and reordering it changes which surface a run gets. |
| `tests/handoff.test.sh` | keep | 1/1 | `run-all.sh` glob | The `handoff.jsonl` row shape loses its only check, and it is a spec with no writer, so nothing else would notice a drift. |
| `tests/harvest.test.sh` | keep | 2/2 | `run-all.sh` glob | The ledger backfill loses its coverage. |
| `tests/install.test.sh` | keep | 0/0 | `run-all.sh` glob | The **only** automated check on what `install.sh` actually links disappears — the thing findings 1 and 2 are about would then have nothing watching it at all. Zero inbound references and the highest stakes in this block: a textbook case for the ladder. |
| `tests/label.test.sh` | keep | 1/1 | `run-all.sh` glob | `--show` could stop withholding priest's verdict before the label is recorded, which would contaminate every label collected afterwards (**R28**). |
| `tests/ledger-taxonomy.test.sh` | keep | 1/1 | `run-all.sh` glob | `consume-at.json` stops being bound to the ledger's routing, so the taxonomy could drift from what actually consumes it. |
| `tests/lifecycle-skills.test.sh` | keep | 6/7 | `run-all.sh` glob | The never-edit-a-run's-state invariant loses its enforcement — this is the static sweep written *because* three commands had already violated it — and so does the rule that only two commands may append to a decisions log. |
| `tests/lurker.test.sh` | keep | 0/1 | `run-all.sh` glob | The lurker stage loses its only coverage. |
| `tests/no-silent-invocation.test.sh` | keep | 25/25 | `run-all.sh` glob | The claim that makes priest optional at all stops being enforced: that priest ships no hook, and that no command transmits run data except `priest-send`. A second transmitter could be added with nothing objecting. Note the limit of what it checks — it greps for `curl|wget|nc|telnet|ncat|socat` and `/dev/tcp`, so the `git push` at `bin/priest-release:118`, the `git ls-remote` at `bin/priest-check-version:94` and the `git fetch` at `bin/priest-update:181,276` all pass through it untouched; the guarantee is about run data, not about sockets. Highest-inbound test in the repo. |
| `tests/one-prompt.test.sh` | keep | 3/4 | `run-all.sh` glob | The settings keys that must **not** exist lose their guard, so a key that pre-answers the merge gate or an INCONCLUSIVE AC could be added — the design smell this repo is built to refuse. |
| `tests/pending.test.sh` | keep | 0/0 | `run-all.sh` glob | Nothing checks that `priest-pending` writes nothing, so a reporting command could start mutating state unnoticed. |
| `tests/pipeline.test.sh` | keep | 3/3 | `run-all.sh` glob | The rule that a context bundle never reaches `priest-send` stops being held — `CLAUDE.md` says this test holds it *"rather than this paragraph"*, so removing it leaves only prose between third-party message text and an outbound request. |
| `tests/plan-gate.test.sh` | keep | 3/3 | `run-all.sh` glob | The plan-approval exception clauses stop being checked, so the rule could quietly become a pass-through with no measurement objecting. |
| `tests/plugin-root.test.sh` | keep | 1/2 | `run-all.sh` glob | Plugin-root resolution loses its coverage, which is what the `--loaded` version gap depends on getting right. |
| `tests/policy.test.sh` | keep | 2/2 | `run-all.sh` glob | The three gate keys and their vocabulary lose their guard. |
| `tests/prior-art.test.sh` | keep | 4/4 | `run-all.sh` glob | **R45** stops being enforced, so prior art could start reaching a run through priest's handover — seeding a plan priest will later judge, which leaves no second opinion in the system and nothing able to tell that one was lost. |
| `tests/progress.test.sh` | keep | 2/2 | `run-all.sh` glob | The core/adapter split stops being proved — this is the test that renders a stub adapter through the unmodified driver, so plugin-specific knowledge could leak into the driver unnoticed. |
| `tests/report.test.sh` | keep | 1/1 | `run-all.sh` glob | `extracted` beside `seen` per source stops being checked, so a feed publishing only its own rows could again read as complete coverage. |
| `tests/retro.test.sh` | keep | 0/0 | `run-all.sh` glob | **R41** and **R42** lose their enforcement — a causeless row and an unquoted context gap could both be stored. It is also the **only** thing that opens `retro.schema.json`. |
| `tests/rework.test.sh` | keep | 1/1 | `run-all.sh` glob | Q1's content-addressed blame stops being checked, so file overlap could again be counted as rework and the 35% baseline would drift with nothing noticing. |
| `tests/ripper.test.sh` | keep | 0/0 | `run-all.sh` glob | The ripper stage loses its only coverage, and `decomposition.schema.json` loses the only file that opens it. |
| `tests/route-sources.test.sh` | keep | 0/0 | `run-all.sh` glob | `bin/priest-route-sources` loses its only coverage. Note it does **not** cover `lib/route-sources.jq` — it never mentions that file, which is part of how finding 4 went unnoticed. |
| `tests/send.test.sh` | keep | 5/5 | `run-all.sh` glob | The half that is easy to lose stops being checked: that the pseudonyms are collision-free and stable across sends. A broken anonymisation would not drop a column — it would send every future label to the wrong row. |
| `tests/settings-drift.test.sh` | keep | 4/4 | `run-all.sh` glob | `SETTINGS.md`, the registry and the call sites stop being bound to each other, so a default could be declared in two places and disagree. |
| `tests/shadow.test.sh` | keep | 3/3 | `run-all.sh` glob | The poller and `--stats` lose coverage, and `--stats` is the only report of Step 1's exit criterion. |
| `tests/void-floor.test.sh` | keep | 9/9 | `run-all.sh` glob | The two deliberate copies of the dimension vocabulary stop being bound, so `void-floor.jq` could drift from `classify.jq` silently. It also self-checks that its own extraction is non-empty first — the idiom this audit's own criteria borrowed after making exactly that mistake. |

---

## What to do with this

**Exactly one deletion is proposed**, and everything else is a reachability or
accuracy defect. In rough order of what it costs you to leave alone:

1. **Fourteen commands and one skill are unreachable after install.** Either add them
   to `install.sh`'s `CMDS`/`SKILLS`, or state in `README.md` which are deliberately
   repo-only development tools. Today the two groups are indistinguishable, and
   `tests/install.test.sh` is the place a decision either way would be pinned.
2. **`bin/priest-plan-summary` crashes on a real plan** and has a live consumer in the
   vendored fork. Fix line 132, and add `tests/plan-summary.test.sh` — it is one of
   13 commands with no matching test.
3. **`lib/route-sources.jq` can be deleted** — the only `cut` in the audit. Delete the
   dead `FILTER=` assignment at `bin/priest-route-sources:26` in the same change, or
   the next reader will find a variable pointing at a file that no longer exists.
4. **`.claude/SOURCES.md` should be folded** into `docs/SETTINGS.md` beside the
   `sources_manifest` row, or pointed at from `CLAUDE.md`.
5. **`docs/FLOW-REVIEW.md` needs a `CLAUDE.md` pointer** — the same one-line fix this
   commit applies to this document, deliberately left out of this run's diff to keep
   it to the approved scope.
6. **Three schemas are opened by nothing** — `context-bundle`, `final-review`,
   `report` — so each can drift from the writer it describes with no test noticing.
   All three are `keep` — each names a real consequence — but each is undefended: the
   fix is a test that reads the schema, which is what would catch a writer drifting
   from the shape its schema declares.
7. **`bin/priest-report:76` asserts a guard that does not exist:** *"tests/report.
   test.sh binds the two"*, when that test never opens the schema. Either write the
   binding or correct the comment — a comment claiming a safety net is worse than no
   comment, because it stops the next reader looking.
8. **`bin/priest-context:41` assigns a `SCHEMA` variable it never uses.** Give it a
   use or delete the line.
9. **Three commands do not support `--help`** — `priest-census`, `priest-label`,
   `priest-plan-summary` — where the other 29 do.

And one that this commit already handles: `CLAUDE.md`'s count is corrected, and this
document is added to the list so it does not repeat `FLOW-REVIEW.md`'s fate.
