# Settings

Per-project, per-user configuration for the pipeline. **Optional and fully defaulted** — a project with no settings file behaves exactly as it did before this feature existed.

- [How settings resolve](#how-settings-resolve)
- [Managing them](#managing-them)
- **Keys:** [Preview](#preview-verification) · [Bot review](#post-pr-bot-comment-review) · [External actions](#external-actions-phase-8) · [Docs & release](#docs--release-steps) · [Code review](#code-review) · [Visual assets](#visual-assets) · [Telemetry](#telemetry) · [Worktrees](#worktree-retention) · [Misc](#misc)

## How settings resolve

```mermaid
flowchart LR
    D["BUILT-IN DEFAULTS<br/>the default_for table<br/>in hooks/settings.sh"] --> G
    G["GLOBAL<br/>~/.claude/priest-crusher/settings.json<br/>applies to every project"] --> P
    P["PROJECT<br/>~/.claude/priest-crusher/&lt;project-key&gt;/settings.json<br/>one per clone"] --> E["EFFECTIVE VALUE"]

    classDef base fill:#eaeef3,stroke:#5a6675,stroke-width:1.5px,color:#28313c;
    classDef mid fill:#e9edfd,stroke:#3550d6,stroke-width:1.5px,color:#0f1a52;
    classDef win fill:#e0f2e6,stroke:#1f8a4c,stroke-width:2px,color:#0a3d20;
    class D base;
    class G,P mid;
    class E win;
```

Each layer overrides the one before it — `defaults ⊔ global ⊔ project`, **project wins**. Both files are optional.

That ordering is what lets you set a policy globally and override it *in either direction* per clone. For example, leave the outcome ledger on globally and exclude one sensitive project with `{ "outcome_ledger": false }` in that project's file.

### Kept OUTSIDE your repo

Settings live at `${CRUSHER_HOME:-$HOME/.claude}/priest-crusher/<project-key>/settings.json`.

The `<project-key>` is derived from the repo's git **common dir** (`git rev-parse --git-common-dir`), which every worktree of one clone shares. So settings are **project-specific and per-clone** — all worktrees resolve to the same file — and a setting **never alters your repo**. Nothing is written in the working tree, and it never appears in `git status`.

### JSON, with fallback

A flat `key: value` object. Any key you omit falls back to its built-in default; the single source of truth is the `default_for` table in `hooks/settings.sh`.

A missing file, malformed JSON, or an absent key all resolve to defaults. The reader is fail-open and never errors a run.

## Managing them

```sh
bash hooks/settings.sh path              # where the project file lives
bash hooks/settings.sh init              # seed a project template
bash hooks/settings.sh init --global     # seed the global one
bash hooks/settings.sh get <key>         # read one merged value
bash hooks/settings.sh all               # read all merged values
bash hooks/settings.sh set <key> <value> # write a project value
```

The orchestrator reads them automatically in Phase 1.

---

# Recognized keys (v1)

## Preview verification

Full behavior: [Optional features → Preview verification](optional-features.md#preview-verification-opt-in--auto-learn).

| Key | Default | Meaning |
|---|---|---|
| `has_preview_deployment` | `false` (unset) | Whether the project has a preview deployment. **Auto-learned when unset** — see the note below. |
| `preview_autodetect` | `true` | Gates auto-learn. Set `false` to disable it entirely. |
| `preview_url` | `""` | Preview URL template, used as a fallback when `gh` finds no deployment. `{branch}` is substituted. |
| `preview_wait_mode` | `"poll"` | `poll` = bounded in-session wait for the deploy. `handoff` = defer the check to a later `/priest-crusher` resume. |
| `preview_timeout_min` | `30` | Max minutes to wait for the preview before recording `pending`. |
| `preview_poll_interval_sec` | `60` | Seconds between readiness polls. |
| `preview_bypass_header` | `""` | A `Name: value` header for deployment-protection bypass tokens. |
| `preview_post_verdict_comment` | `false` | Post the verdict as a PR comment. An external write, so off by default. |

**On auto-learn.** When `has_preview_deployment` is unset, a post-PR run detects whether a deployment exists and **persists only a positive** (found → `true`, verified every run thereafter). A non-detection is **never** persisted — the setting stays unset and re-learns next run, so a slow or degraded check can never leave a permanent wrong `false`.

Set an explicit `false` to skip detection and stop the per-run re-check. An explicit `true`/`false` is always honored and never overwritten.

With `preview_autodetect: false`, an unset value simply means "no preview" and nothing is persisted.

## Post-PR bot-comment review

Full behavior: [Optional features → Bot-comment review](optional-features.md#post-pr-bot-comment-review-opt-in).

| Key | Default | Meaning |
|---|---|---|
| `bot_review_autofix` | `false` | Collect review-bot comments after the PR opens and conservatively auto-apply the high-confidence, in-scope fixes; park the rest. **Enabling grants write authority to your PR branch.** |
| `bot_review_timeout_min` | `10` | Max minutes to poll for bot comments after the PR opens. |
| `bot_review_poll_interval_sec` | `30` | Seconds between bot-comment polls. |
| `bot_review_bots` | `""` | Extra bot logins to treat as review bots (space- or comma-separated), beyond the built-in list and any `[bot]` / `type:Bot` account. |

Each auto-applied fix goes through the full verify → review → gate → commit → push loop, like any other change.

## External actions (Phase 8)

Full behavior: [Optional features → External change application](optional-features.md#external-change-application-phase-8).

| Key | Default | Meaning |
|---|---|---|
| `external_actions_mode` | `"ask"` | How Phase 8 applies an external-system change. See the modes below. |
| `external_actions_timeout_min` | `30` | Max minutes the in-session **settle-poll** waits for an async change to propagate before surfacing. |
| `external_actions_poll_interval_sec` | `60` | Seconds between settle-poll cycles. |

**Modes:**

| Value | Behavior |
|---|---|
| `ask` *(default)* | Ask once for permission and credentials, then run the change and verify it. Falls back to a runbook if declined. |
| `runbook` | Never auto-run. Always emit a paste-ready runbook and wait. |
| `auto` | Pre-authorized to run without the prompt. Any *irreversible* action still prompts, and unreachable credentials degrade to a runbook. |

This key gates only *how* a change is applied. **Detection and the "not done until applied" marking are always-on**, never gated by a setting.

The timeout applies only to an `auto`-run apply whose effect is asynchronous. A `runbook` or `awaiting-external` human handoff does not poll — it yields and waits for a `/priest-crusher` resume.

## Docs & release steps

Full behavior: [Docs update](optional-features.md#docs-update-at-handover-docs_update_mode) · [Release step](optional-features.md#release-at-handover-release_mode).

| Key | Default | Meaning |
|---|---|---|
| `docs_update_mode` | `"skip"` | Whether the optional docs-update step runs at handover. Chosen at first-run setup. |
| `release_mode` | `"skip"` | Whether the optional release step (Phase 9) runs. **Local only — never pushes, never publishes.** |
| `release_command` | `""` | Your project's own release command, which the release step runs to write the version bump. |

Both mode keys take `skip` / `always` / `ask`, with the same meanings:

| Value | Behavior |
|---|---|
| `skip` *(default)* | Never run the step, never ask. Exactly the pre-feature behavior. |
| `always` | Run it every run, with no prompt. |
| `ask` | Ask each run — **but only when there is actually something to do**, so a docs-current or nothing-to-release run stays silent. |

Any unrecognized value reads as `skip`.

`docs_update_mode` is scoped to `README.md` and `docs/**` — never `CHANGELOG.md`, `CLAUDE.md`, or code comments.

`release_mode` is deliberately **not** a first-run-setup question. Like `bot_review_autofix`, it's a quiet default-off opt-in you edit in the settings file, because most projects do not want a task runner touching their version numbers, and it shouldn't spend one of the setup prompts or force a settings reset.

**On `release_command`.** It must only **write files** — `scripts/release.sh`, or `npm version minor --no-git-tag-version`. A command that commits and tags by itself (bare `npm version`, `standard-version`, `semantic-release`) breaks the hand-off, because priest-crusher commits after its own re-gate; the step detects that in its dry-run report and refuses rather than running it.

It's delegated on purpose — only your project knows its full version-file set. **Unset (the default) means the step emits a paste-ready runbook and runs nothing**, rather than guessing a multi-file bump. A delegated command runs under **your** authority and may itself push or publish, so the step tells you what it will do before running it.

## Code review

| Key | Default | Meaning |
|---|---|---|
| `review_in_subagent` | `true` | Where Phase 4's code review runs — a fresh-context agent, or inline. |
| `shadow_review` | `false` | **Measurement only.** Re-reviews the diff once per run to record what a self-review missed. Decides nothing. |
| `analyzer_command` | `""` | The static analyzer the Phase-4 delta layer runs. Unset falls back to a self-constructed invocation, then to a skip. |
| `analyzer_timeout_sec` | `120` | Per-side bound on the analyzer. A non-positive value falls back to the default. |

**On `review_in_subagent`.** `true` spawns ONE fresh-context `general-purpose` agent that **invokes the `priest-crusher-code-review` skill** via the Skill tool, so the model that wrote the diff is not the model that reviews it. `false` invokes the same skill inline in the main loop, restoring the earlier behaviour.

Both modes run the same skill on the same diff and record the same `gates.code_review.tool`, so the commit gate is byte-identical either way — only the reading context changes.

**On the `true` path only**, round 1 reviews the full working-tree diff and every later round only the **delta** since the previous round's recorded boundary (`rounds[n-1].diff_sha`). That is what keeps the cost near half of a full re-review rather than doubling it. `false` reviews the full diff every round.

The agent's prompt forbids edits and forbids writing anything under `.priest/priest-crusher/` — it reports, the orchestrator fixes. A failed spawn or a malformed report falls back to the inline call after one retry, so the setting can never deadlock a run.

**On `shadow_review`.** When `true`, one fresh-context agent re-reviews the diff once per run, right after Phase 4 goes clean, by invoking the `priest-crusher-code-review` skill — never a hand-rolled prompt. It sets no gate, reopens no round, and blocks nothing. It records what the self-review missed into `state.shadow_review.missed[]`, each entry graded by Phase 4's own Step-A test, so you can tell a missed AC breach from a missed README nit.

It is **skipped while `review_in_subagent` is on**, which is the default — with the review already independent there's no self-review left to measure. The skip is recorded as a status rather than omitted. It exists for the `review_in_subagent: false` configuration, where Phases 2–4 all run in the main loop.

Cost: roughly one Gate-A-sized pass (~24k output tokens) per run, while it actually runs.

**On `analyzer_command`.** Before the reviewer spawns, `hooks/analyzer-delta.sh` runs this command twice — at `<base>` and on the current tree — and hands the review only the findings the run introduced. Point it at a tool that prints **machine-readable `file:line` output on stdout**, not at a wrapper. Two things follow. Stdout with no positional shape is skipped rather than guessed at, regardless of exit code — so a script that prints a success banner produces a permanent skip. And **only stdout is keyed**: stderr is discarded before the output is examined at all, so findings written there are simply not seen. Redirect such a tool (`2>&1`) or choose a formatter that writes to stdout. Leaving it unset is fine — the helper constructs a direct invocation itself when a marker is in the repo *and* the tool is already on `PATH`, and skips otherwise. It never installs anything. A command containing `--fix`, `--write`, `-w`, `--apply` or `--fix-dry-run=false` is refused, which is why project scripts like `npm run lint` are reachable only by naming them here — a `--fix` hidden inside `package.json` is invisible to a surface check. Full behaviour: [Components → The analyzer-delta layer](components.md#the-analyzer-delta-layer).

**On `analyzer_timeout_sec`.** Bounds each side independently, killing the whole process group. A non-positive value is meaningless here and falls back to the default rather than disarming the bound.

## Visual assets

Full behavior: [Optional features → Visual PR proof](optional-features.md#visual-pr-proof-opt-in).

| Key | Default | Meaning |
|---|---|---|
| `visual_assets_enabled` | `true` | Embed before/after screenshots in PRs for visual changes. `/priest-crusher` asks once per repo, on UI-scoped runs. |
| `cloudinary_cloud_name` | *(bundled)* | Cloudinary cloud that uploads go to. Not a secret — it's in every delivery URL. |
| `cloudinary_upload_preset` | *(bundled)* | The **unsigned** upload preset. Not a secret. |

With `visual_assets_enabled: false`, verification still runs locally; the PR just gets a local-artifact and preview note instead of embedded images. Set to `false` to disable visual proof embedding.

Both Cloudinary keys default to a **bundled shared** disposable account, so opt-in embedding works out of the box. Override with your own values, or via `CRUSHER_CLOUDINARY_DEFAULT_CLOUD` / `CRUSHER_CLOUDINARY_DEFAULT_PRESET`.

If you self-host: an unsigned preset is **world-writable**, so restrict your own — allowed formats and size, a fixed folder, moderation.

## Telemetry

Full behavior: [Telemetry & metrics](telemetry.md).

| Key | Default | Meaning |
|---|---|---|
| `outcome_ledger` | `true` | Whether the `record-outcome.sh` Stop hook appends one row per completed run to the clone-wide local ledger. Local only — this plugin opens no socket. |
| `telemetry_satisfaction_prompt` | `true` | Whether Phase 5 asks a satisfaction question at the push prompt. The answers land on the local ledger row as `satisfaction` / `correctness`. |

The endpoint defaults to the bundled central collector, shipped in `hooks/settings.sh`; override either key to self-host.

The bundled ingest token is a **PUBLIC, write-only key — not a secret.** It is world-readable by design, and a leak only permits appending junk rows.

## Worktree retention

Full behavior: [Optional features → Worktree space control](optional-features.md#worktree-space-control-priest-gc).

**The nudge and its throttle — moved to priest too.** `worktree_cleanup_nudge` and
`worktree_cleanup_throttle_hours` were the last two worktree keys the plugin declared, and
they left with the hook that reads them: the nudge is priest's third trigger now
(`hooks/priest-gc-nudge.sh`). They are not listed here, and setting them here is worse
than a no-op: the plugin's `set` is fail-open, so the value is accepted and STORED, and
`settings.sh get` then answers with it while the nudge reads `priest-config` and does
not — two registries answering the same question differently, which is the exact failure
the move was made to remove.

**If you had already silenced the nudge here, say so again on priest's side.** A value
stored under the plugin is not migrated — nothing reads it any more, and priest's default
is `true` — so a nudge you turned off before the move starts speaking again after it.
One command puts it back: `priest-config set worktree_cleanup_nudge false`. This is the
one upgrade cost of the move, and it is stated rather than migrated because migrating it
would mean priest reading the plugin's settings store, which is the coupling the move
exists to remove. Use `priest-config set worktree_cleanup_nudge false` to silence
the nudge and `priest-config get worktree_cleanup_throttle_hours` to read the window.

**Stale thresholds — moved to priest.** The per-type retention keys
(`worktree_stale_days_*`) and `worktree_cleanup_prune_dirty` are **no longer plugin
settings**. They moved to `priest-config`'s registry along with the `priest-gc` command
that reads them: reclaiming a clone's worktrees is a question about the clone rather than
about any one run, so the keys followed the capability. Read or change them with
`priest-config get|set <key>`, and `priest-config keys` lists them. The behaviour they
control is unchanged — per branch type, so short-lived work is reclaimed sooner.

## Misc

| Key | Default | Meaning |
|---|---|---|
| `custom_rules_enabled` | `false` | Whether steps receive the repository's custom rules from `.claude/step-rules/` (`hooks/rules.sh`). Off means nothing is sent to any step, whatever the directory holds. Set with `rules.sh enable` / `disable`, or `/priest-rules`. |
| `history_reminder_enabled` | `false` | Opt-in `UserPromptSubmit` hook that tells non-bundled tools an `.priest/priest-crusher/<branch>/` history folder exists for the current branch. Wired in every install but OFF by default. Emits nothing outside priest-crusher branches. |
