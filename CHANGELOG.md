# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/).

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
