# Install & update

- [Marketplace install (recommended)](#marketplace-install-recommended)
- [Updating](#updating)
- [Offline / development install (fallback)](#offline--development-install-fallback)
- [Optional / opt-in extras](#optional--opt-in-extras)
- [Hard prerequisites](#hard-prerequisites)

## Marketplace install (recommended)

`priest-crusher` is **not** a standalone marketplace, and this is the half of the install
that used to claim otherwise. It ships inside [`priest`](https://github.com/o8o0o8o/priest)
and is never distributed alone, so there is no `o8o0o8o/priest-crusher-plugin` to add — that
repository does not exist. The marketplace lives in this directory, and
`marketplace add` takes a **path** as readily as a GitHub repo:

```
/plugin marketplace add /path/to/priest/plugins/priest-crusher
/plugin install priest-crusher@priest-crusher-plugin
```

The `priest-crusher-plugin` half of that second command is the *marketplace* name from
`.claude-plugin/marketplace.json`, not a repository — which is why it survives the
move and why the command is unchanged.

That copies the plugin into your plugin cache and **auto-wires everything** — the thirteen skills, the `task-execution-verifier` agent, and all eleven hook commands (`hooks/hooks.json`). No `settings.json` editing, no symlinks, no `install.sh`.

Plugin skills are namespaced under the plugin name, so you invoke the orchestrator as:

```
/priest-crusher:priest-crusher <plain-English task description>
```

and the siblings as `/priest-crusher:priest-crusher-plan`, `/priest-crusher:priest-crusher-fix`, and so on.

## Updating

`priest-crusher` ships as part of [`priest`](https://github.com/o8o0o8o/priest) and is
never distributed on its own, so it has no version of its own to check and nothing
to update *from*. **You update the plugin by updating priest** — `priest-update` in
an `install.sh` clone, or `git pull` in the repo — and the plugin comes with it.

There is deliberately no update-notice hook and no auto-apply step. Both existed
while the plugin had an upstream repository of its own; polling that repository for
a version this build no longer publishes would report a release that does not
describe these bytes. Priest's own `priest-check-version` is the one updater in the
pair, and it already covers the plugin.

Restart Claude Code after updating: hooks load at session start, so a running
session keeps the old code until it is restarted.

## Offline / development install (fallback)

If you can't use the marketplace — air-gapped, or hacking on the plugin itself — `install.sh` symlinks the skills and agent into `~/.claude/` and prints a hooks snippet. You clone **priest**, not the plugin: there is nothing to clone on its own.

```sh
git clone https://github.com/o8o0o8o/priest.git
cd priest/plugins/priest-crusher
./install.sh
```

It symlinks the thirteen skills into `~/.claude/skills/` and the verifier agent into `~/.claude/agents/`, then prints a settings snippet with absolute paths for the hooks.

**Merge that snippet into `~/.claude/settings.json` yourself.** Preserve your existing keys, and append to the `hooks.PreToolUse` / `hooks.Stop` arrays if they already exist. The skills load without the merge, but the gate-enforcement and anti-stall hooks won't fire.

With this path the skills use their bare names (`/priest-crusher`), not the namespaced form.

**Flags and updates:**

- `--copy` copies files instead of symlinking.
- `--uninstall` removes the links.
- To update: `git pull` inside the priest clone. Symlinks pick up changes automatically; if you used `--copy`, re-run `./install.sh`.

## Optional / opt-in extras

### `inject-history-reminder.sh` (`UserPromptSubmit`)

Lets non-bundled tools discover the per-branch history folder so they honour the [read-before-review contract](usage.md#read-before-review-contract). Wired in every install but **gated OFF by default**:

```sh
bash hooks/settings.sh set history_reminder_enabled true    # false to disable
```

It emits nothing outside priest-crusher branches, so unrelated prompts pay no token cost.

Enabling via a settings key — rather than a pasted `settings.json` snippet — is what makes it reachable on a marketplace install, where the plugin lives in an opaque per-version cache dir that `${CLAUDE_PLUGIN_ROOT}` can't expand into `settings.json`.

### Recommended permissions

The inert `_optional_recommended_permissions` block in `settings-fragment.json` denies bare `git push` and asks before `gh pr create`, turning the Phase 5 push prompt into a mechanical gate.

It's opt-in for two reasons: the skill already prompts once, and the block affects all your work, not just priest-crusher runs.

## Hard prerequisites

- `git` ≥ 2.30
- `gh` (GitHub CLI) for PR creation
- `jq` (used by the hook scripts)
- `bash` ≥ 3.2 — the version macOS ships with works, but POSIX `sh` does not, since the hook scripts use bash features
