---
name: priest-gc
description: Report and reclaim disk used by priest-crusher git worktrees and artifacts. Shows per-worktree size, age, and merge status, then safely removes reclaimable ones (branch refs preserved) on explicit confirmation. Use when asked "gc", "priest gc", "clean up worktrees", "reclaim disk", "how much space do worktrees take", "prune old worktrees", or "worktree cleanup" — and the phrasings its users already type: "priest-crusher gc", "crusher gc".
---

# priest-gc (worktree/disk cleanup)

The priest-crusher pipeline creates one git worktree per run under `.claude/worktrees/<type>-<slug>` and **keeps it forever** — each worktree carries a full working tree (often a multi-GB `node_modules`), so they accumulate. This skill reports what they cost and safely reclaims the ones that are done with.

It runs `priest-gc`, priest's own engine. **The capability is priest's rather than the workflow's** — reclaiming the worktrees on a clone is a question about the clone, not about any one run — which is why the retention thresholds live in `priest-config`'s registry alongside every other priest setting. **Reporting is read-only. Deletion happens only after you show the user the plan and they confirm** — the engine also refuses to delete without an explicit `--yes`, so confirmation is enforced at both layers.

## What is safe to reclaim (defaults, user-overridable)

- **Merged + clean** worktrees — always reclaimable (branch merged into the default branch by local ancestry, or via a merged PR that `gh` reports).
- **Clean + unmerged** worktrees — reclaimable only once older than their **per-type** stale threshold (`worktree_stale_days_<type>`, fallback `worktree_stale_days_default`; defaults: `feat`/`refactor` 30d, `fix` 14d, `chore`/`deps`/`docs`/`cleanup` 7d).
- **Dirty** worktrees (uncommitted work) — **kept** by default. Only when `worktree_cleanup_prune_dirty=true` does `--prune --yes` WIP-commit the dirty tree (tracked + untracked, via `git add -A`) to its branch *before* removal.
- The **current** worktree and the **main** working tree are never removed.

Removal always **preserves the branch ref** (committed work is recoverable with `git worktree add <path> <branch>`) and prunes the matching `.priest/priest-crusher/<branch>/` history folder. **Caveat:** removing a worktree deletes its whole directory, so any **gitignored** files inside it go too — that's the point for `node_modules`, but it also means a local `.env` or other ignored scratch in a worktree is removed and is *not* captured by the dirty WIP-commit (`git add -A` never stages ignored paths). Always run the report first (it lists exactly which worktrees will be removed) so nothing you rely on is a surprise. Change any threshold with `priest-config set worktree_stale_days_feat 45`; `priest-config keys` lists every key, and `priest-config show` prints each with its resolved value.

## Usage

- `/priest-gc` — report only (sizes, ages, merge status, what is reclaimable). Read-only.
- `/priest-gc --prune` — preview the removal plan (deletes nothing).
- `/priest-gc --prune --yes` — actually remove the reclaimable worktrees.
- `/priest-gc --all` — widen "reclaimable" to every clean worktree regardless of merge/age (still never dirty unless `worktree_cleanup_prune_dirty=true`).

## What to do when invoked

1. **Locate the engine.** `priest-gc` is a priest command on `PATH`, installed by
   `install.sh`. There is nothing to probe for:

   ```bash
   command -v priest-gc >/dev/null 2>&1 || { echo "priest-gc is not installed"; exit 1; }
   ```

   **This used to be a three-probe search** — `$CLAUDE_PLUGIN_ROOT`, then the
   version-sorted plugin cache, then a symlink walk out of `~/.claude/skills` — because
   the engine was a plugin hook and `CLAUDE_PLUGIN_ROOT` is exported to hooks but not
   into the Bash tool's environment. Moving the capability to priest deleted the search
   rather than relocating it. If the command is missing, say so and stop: priest is not
   fully installed, and that is the only failure mode left.

2. **Always report first.** Run `priest-gc` (read-only) from the repo root and present its output verbatim — it is already a formatted table with sizes, ages, merge status, and a reclaimable total.

3. **If the user asked to prune** (`--prune` / "clean up" / "reclaim"):
   - Run `priest-gc --prune` (add `--all` only if they asked to reclaim everything). This prints the **dry-run plan** — it deletes nothing.
   - Present the plan and **ask the user to confirm** the exact worktrees to be removed. This is a destructive-action confirmation per the harness's "Executing actions with care" guideline — do not skip it, and do not pass `--yes` until the user has confirmed.
   - Only after explicit confirmation, run `priest-gc --prune --yes` (carrying `--all` if used) and report what was removed.

4. **Do not fabricate figures** — report only what the engine prints. Do not add `--force` or `--no-verify` to any git command.

## Rules

- **Report is read-only; prune requires confirmation.** Never run `--prune --yes` before showing the plan and getting the user's go-ahead.
- Removal preserves branch refs and prunes only the matching `.priest/priest-crusher/<branch>/`. Committed work is always recoverable.
- Dirty worktrees are protected: kept by default; only WIP-committed-then-removed when `worktree_cleanup_prune_dirty=true`, and if the WIP commit fails the worktree is kept, never force-removed. Tracked and untracked-non-ignored work is preserved; **gitignored** files inside a removed worktree are deleted with it (not WIP-committed) — surface this if the user might have ignored scratch (a local `.env`) in a worktree slated for removal.
- This skill never edits pipeline files, `STATE.json`, or settings (except when the user explicitly asks to change a retention setting via `priest-config set`).
