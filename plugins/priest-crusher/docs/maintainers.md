# Maintainers

## Releasing (maintainers)

`priest-crusher` has no release of its own. It ships as part of
[`priest`](https://github.com/o8o0o8o/priest), carries no version field, and is
never published on its own — so there is no version to bump here, no notes file to
regenerate, and no tag to cut. **Cut the release from priest** (`priest-release`),
which tags the repository the plugin lives in.

What is still owed when you change the plugin: an entry in this directory's
`CHANGELOG.md`, describing the change under `## [Unreleased]`. That file is kept as
the plugin's own history — the versioned headings below `## [Unreleased]` record
the releases it had while it was published separately, and are not re-keyed.

## Pruning history & worktrees

Per-branch folders under `.priest/priest-crusher/` never auto-prune during a run.

Reclaim them — and the far larger worktree checkouts — with **`/priest-gc`** *(priest's skill, not this plugin's)*, which removes reclaimable worktrees and prunes their matching `.priest/priest-crusher/<branch>/` in one pass. See [Worktree space control](optional-features.md#worktree-space-control-priest-gc).

For a `.priest/priest-crusher/<branch>/` folder that has no worktree, remove it by hand:

```sh
rm -rf .priest/priest-crusher/<old-branch>/
```

Nothing in the plugin depends on stale folders being present.
