# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/).

## [0.18.0] — 2026-08-27

### Added
- `bin/priest-send` is **anonymous by default**, at the send boundary only. `repo` and `run` leave as salted-HMAC pseudonyms (`repo-<12 hex>` / `run-<12 hex>`, salt at `~/.claude/priest/telemetry-salt`, 0600, generated once, never sent); `title` and `state_path` are dropped; `evidence.pr_url` is redacted in place. `decisions.jsonl` on disk stays identified, because a human reviewing a label needs to know which run a reading came from
- No published reading changes, and that is the property under test rather than under discussion: the pseudonyms are deterministic, so `(project, repo, run, state_sig)` still upserts and a label posted days later still lands on its own row. `tests/send.test.sh` asserts collision-freedom against the identified payload and stability across two sends — an anonymisation that broke identity would not drop a column, it would send every future label to the wrong row
- `--identified` opts out, for a dashboard on localhost. A flag rather than a setting: the anonymous path is the one you get by not thinking about it

### Changed
- Human free text is **kept** on purpose — `reason`, `human_reason`, the G7 summary, the retrospective's cause. It is the only record of *why* a human disagreed, which is the calibration signal itself (**R28**). Pseudonymised is not publishable, so there is still no default endpoint and no bundled token
- `CLAUDE.md` now states that priest's telemetry shares no route, table or page with the plugin's own run telemetry, and that the two rows for one supervised run **cannot** be joined: the plugin's payload carries no branch, and adding a field to the plugin "for the dispatcher" is the design smell this repo is built to avoid

### Fixed
- `priest_plugin_root` globbed one level too shallow for the layout a real machine has. An installed plugin lives at `<marketplaces|cache>/<marketplace>/<plugin>/<version>/`, so every candidate failed the probe while the enumerator sat at `cache/crusher-plugin/crusher/0.41.0/hooks/`, and every command needing the enumerator died on a machine with a working install. The shallow probes are kept — a flat layout is still legal and is what the existing fixtures resolve through. `PRIEST_PLUGIN_ROOT` stays a pin and not a hint, so a wrong pin is reported rather than silently overruled. Held by `tests/plugin-root.test.sh`

## [0.17.3] — 2026-08-27

### Removed
- `docs/WORKFLOW.md`, `docs/WORKFLOW-DIAGRAM.html` and `docs/WORKFLOW-VISUAL.html` — three renderings of one workflow map, each restating the phases from `DESIGN.md`, the invariants and rules from `RULES.md`, the phase status from `ROADMAP.md`, and the Q1/Q3/Q4 baselines from `USE-CASES.md`. Two of the three were referenced by nothing. A second copy of a published rate is a drift surface no test holds, which is the one thing this repo's measurement discipline cannot afford

### Fixed
- `CLAUDE.md`'s "when adding a surface class" instruction pointed at `lib/classify.jq`; the classifier has been per-adapter at `adapters/crusher/classify.jq` since it was moved out of core, and putting it back in `lib/` is the design smell the same file warns about. `docs/ROADMAP.md`'s directory tree and `docs/CONTRACT.md` §Classifier carried the same stale path
- `CLAUDE.md` described `RULES.md` as holding "R1–R26 and R41+" with "R29–R40 are not here" — R27 and R28 (the plan-gate exception rule and blind labelling) are defined there, and so are R33 and R34, which `RULES.md` itself flags at the point it jumps to R41
- `docs/HANDOFF.md` declared itself load-bearing for `handoff.jsonl` without recording that nothing writes the file: it has three readers (`priest-census`, `priest-inquest`, `priest-purge`) and no producer, so no reading it specifies has run against real data. It now states that, and names the writer that is missing
- Three references to `ACTION-POINTS.md` survived its deletion in `b886c79` — two in `docs/HANDOFF.md` §8, one in `bin/priest-census`'s own output, where it told the operator to "run Action Point 1"
- `docs/ROADMAP.md` claimed the suite was 58 tests; it is 1134 across 26 suites, so the figure is no longer stated as a number that goes stale silently

### Changed
- `README.md`'s docs table listed 4 of 20 documents and its code table 7 of 29 commands. Both now cover the set, with the read-on-demand files in their own table and each entry saying what it is for
- `CLAUDE.md` indexes the five documents reachable from nowhere else — `PIPELINE.md`, the two `LEDGER-*` files, `findings-ledger.html`, `HANDOFF.md` and `RESEARCH.md`

## [0.17.2] — 2026-08-27

### Fixed
- Phase 0 no longer reads a healthy install as a missing adapter interface: `SKILL.md` now states that its relative paths resolve against the priest install root, not the skill directory, and gives the command that resolves it
- `VERSION` now matches the release tag — v0.17.1 was tagged without bumping the file, so every install reported itself as 0.17.0

### Changed
- Re-recorded `plugins/crusher/VENDORED`'s `tree_sha` against the current fork, so `priest-contract-drift` stops gating on provenance the last three commits invalidated

## [0.17.1] — 2026-08-27

### Fixed
- Crusher now properly surfaces telemetry and image upload consent prompts when invoked through `/priest`, ensuring both features work correctly in nested skill contexts

## [0.17.0] — 2026-08-27

### Added
- Deterministic source routing for multi-source context gathering in priest core

### Changed
- Visual assets now enabled by default for visual changes (crusher plugin)
- Visual verification rules now prioritize deployed environments (prod → preview → local dev fallback)

## [0.16.0] — 2026-08-25

- Previous release
