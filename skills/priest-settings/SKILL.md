---
name: priest-settings
description: View and edit priest's settings and gate policies through priest-config and priest-policy — every key with its resolved value and where it came from, then a picker to change one, globally or for this repo. Use when asked to "show settings", "change a setting", "priest settings", "set the push policy", "turn priest-lurker off", or "what is X set to".
---

# settings — the two settings commands, with pickers in front of them

`priest` already has everything this skill does: `priest-config` owns the
settings and `priest-policy` owns the three gate answers. Both print every
value with the file or default it came from, and both refuse a value outside
their vocabulary. This skill adds nothing to that. It runs those commands so
you do not have to remember their sub-commands, and it turns the edit into a
picker so the key and the value you choose are the ones the command accepts.

**First check that the commands are installed.** If `command -v priest-config`
finds nothing, priest's commands are not on `PATH`; say so and stop —
`install.sh` puts them there. Everything below runs `priest-config` and
`priest-policy` by name from `PATH`; the two repo paths this document names,
`plugins/priest-crusher/hooks/settings.sh` and `docs/SETTINGS.md`, are pointers for
the reader and are relative to the priest install root, which is one level up
from the directory `command -v priest-config` resolves to.

## Non-negotiables

- **The commands write, this skill never does.** Every change goes through
  `priest-config set`, `priest-config unset` or `priest-policy set`. Never open
  `config.json`, `.priest.json` or `telemetry.json` for writing, and never
  work around a refusal by editing the file the command refused to touch.
- **The commands' vocabulary is the vocabulary.** The key picker and the value
  picker are built from `priest-config keys` and `priest-policy keys` at run
  time, never from a list kept in this file. A key added or removed later is
  picked up without editing the skill.
- **A refusal is the answer.** When a command exits non-zero — unknown key,
  refused value, malformed config file, `--repo` not a directory — print its
  stderr verbatim and stop.
- **Some things are not settable, and this skill does not pretend otherwise.**
  `apply_suggestions` has no `always` — `priest-config` refuses it, because
  without an explicit yes priest applies nothing (GOALS L5). There is no key at
  all for the merge gate, a clarify Asked bucket, an unresolved INCONCLUSIVE
  AC, or a destructive-op confirmation; `priest-policy keys` says so in its
  footer, and that footer is shown, not paraphrased.
- **The priest-crusher plugin's own keys are not here.** `autonomy`,
  `landing_model`, `review_in_subagent` and the rest are
  read and written by `plugins/priest-crusher/hooks/settings.sh get|set|keys`. Point
  there; do not mirror them — a proxy key is a second copy of the plugin's
  vocabulary, which is the drift `docs/SETTINGS.md` argues against.
  Docs and release are the exception, and not a mirror: the plugin has no key
  for them any more, and reads `priest-policy`'s `docs_update` / `release`.
- **Runs only when typed.** No hook, no poller, nothing ambient.

## View

Run both and print the output verbatim, one after the other:

```bash
priest-config show          # every setting, its resolved value, its source
priest-policy show          # push · docs_update · release, and the footer
```

Inside a git repository, run each with `--repo "$(git rev-parse --show-toplevel)"`
as well when the user asks about *this repo*, so a repo-level `.priest.json`
override is resolved rather than the global default.

Two things to read out of the `show` output before offering an edit:

- the **source** column. `from built-in default`, `from config.json`,
  `from .priest.json`, or an environment variable. A setting that "is not
  taking effect" is usually an environment variable shadowing the file.
- the **NOTE** block, if any.

## Edit

Three pickers, asked with `AskUserQuestion`, one decision each:

1. **Which key.** Options are the key names from `priest-config keys` and
   `priest-policy keys`, each described in that command's own words (the
   CONTROLS column). If more than four fit, ask which group first —
   *stages* (`lurker`, `ripper`, `gleaner`, `stage_proposal`), *when you are asked* (`send`,
   `apply_suggestions`, `auto_update`), *gate answers* (`push`,
   `docs_update`, `release`), *notifications*, *paths and thresholds* — then
   the key. The user typed a key name? Skip the picker and check it appears in
   the KEY column of `priest-config keys` or `priest-policy keys`; if it does
   not, say so and offer the picker — do not guess a near match.
2. **Which value.** For a key whose ALLOWED column lists values, the options
   are exactly those values, the current one marked; for a `priest-config` key
   add **Unset** (fall back to the next level). For a free-form key (`*`),
   ask for the value as text and pass it through whole — paths, commands and
   numbers included. Mark the current value in the description so the user
   can see what they are changing from — take it from the `show` line already
   printed in **View**, which reports the token's length and source. `get` masks
   it too, as `(set)`/`(unset)`, so running it is no longer a leak — but `show`
   is still the right reader here because it names the source. Never read a
   config file directly to find a current value: `show` has it.
3. **Which scope.** *Global default* writes the user-wide file. *This repo*
   is offered only when `git rev-parse --show-toplevel` succeeds, and passes
   that path as `--repo`. The command then writes `.priest.json` next to the
   code, which is gitignored on purpose because a policy is a choice, not a
   default.

Then run exactly one command:

```bash
priest-config set <key> <value> [--repo <dir>]
priest-config unset <key>       [--repo <dir>]
priest-policy set <key> <value> [--repo <dir>]
```

**`telemetry_token` is a secret. `show`, `get` and the `unset` receipt all mask
it; `set` does not.** `set` echoes the value it wrote — which the operator just
typed, so it is a materially weaker exposure than the others were — so for that
key run the command with its output captured and print only the file it named,
never the value — a token in the transcript is a disclosure. (`unset` used to be
the worse of the two, because its receipt re-resolved and printed a token the
user never typed; it masks that now, so only `set` still needs this handling.) For every other key, print the command's
own receipt — it says which file it wrote. Then run `priest-config show` (or
`priest-policy show`) with the same `--repo` and print the line for that key:
it carries the value that will actually resolve **and where it came from**, so
a shadowing environment variable (`PRIEST_<KEY>` for a setting,
`PRIEST_POLICY_<KEY>` for a gate key) or a repo-level override is visible
immediately. **Prefer `show` for reading a value back**, because it carries the
source and `get` does not. `get` prints the bare value for scripts — except for
a secret key, where it prints `(set)` or `(unset)`; `show` masks the token more
richly, as `(set, N chars — hidden)`.

## What this skill does not do

- It does not edit the priest-crusher plugin's settings. Say where they live
  (`plugins/priest-crusher/hooks/settings.sh`) and stop.
- It does not read a run. That is `priest-progress`. It does not migrate a store,
  because no store migration exists any more. It does not send telemetry either —
  `bin/priest-send` does — but it does show and edit the settings that govern that
  send: `send` and the `telemetry_*` keys.
- It does not decide anything in a human's place, and priest records no decisions
  at all now, so nothing it writes is routed on.

The reference for every key, its default and its precedence is
`docs/SETTINGS.md`; `priest-config keys` is the same table from the source of
truth.
