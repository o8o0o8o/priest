# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/).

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
