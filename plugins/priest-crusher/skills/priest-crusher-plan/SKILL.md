---
name: priest-crusher-plan
description: Analyze requirements and create a structured implementation plan. Use when asked to "plan", "design a solution", "break down this task", "create a plan", or "how should I implement this".
license: MIT
metadata:
  author: ai-workflow
  version: "1.0"
---

# Plan

Create a structured implementation plan from requirements. Produces `.priest/priest-crusher/<branch>/PLAN.md` with numbered tasks and checkboxes.

> **Working directory.** Plan, state, and run history live under the gitignored `.priest/priest-crusher/<branch>/` root, where `<branch>` is the current git branch (`git branch --show-current`; if detached or not in a repo, fall back to a flat `.priest/priest-crusher/`). When invoked inside an `/priest-crusher` run, the orchestrator owns this directory — write to the exact path it references. **Never commit anything under `.priest/priest-crusher/`** (it is added to the common-dir exclude, `$(git rev-parse --git-common-dir)/info/exclude`, per-clone).

> **Caller note (do not strip):** When invoked from an orchestration protocol (e.g. `/priest-crusher` Phase 1), the caller has already run its own clarifying-questions gate, reconnaissance, and approach selection. If the caller has written an `## Approach` section to `PLAN.md`, break down ONLY the chosen approach — do not re-litigate the alternatives. Do NOT run a second `AskUserQuestion` round and do NOT present the plan for approval — write `PLAN.md` to the path the caller specifies and return. The caller appends Acceptance Criteria / Critique / AC pre-flight and owns the single approval gate. When a human runs `/priest-crusher-plan` directly, gather requirements and present the plan as described below.

## Process

### 1. Gather context

- Read `CLAUDE.md` in the project root (if it exists) for project conventions, tech stack, commands, and structure.
- Ask the user for requirements if not already provided. Use AskUserQuestion to clarify ambiguity before planning. Write those questions in plain language: no internal vocabulary, one decision per question, options phrased as the answer the user is choosing ("Keep the old URLs working", not "backward-compat mode"), and lead with the option you'd pick yourself, marked `(Recommended)`.

### 2. Explore the codebase

- Use Glob to understand project structure and find relevant files.
- Use Grep to find existing patterns, similar features, and conventions.
- Read key files to understand the current architecture.
- Identify files that will need modification and files to use as reference.

### 3. Check for past lessons

- If `.priest/priest-crusher/<branch>/fixes/` exists, read its `.md` files for past bug fixes and lessons learned on this branch.
- Note any relevant patterns or warnings in the plan's Context section.

### 4. Write the plan

Ensure the `.priest/priest-crusher/<branch>/` directory exists (create it if needed). Write `.priest/priest-crusher/<branch>/PLAN.md`:

```markdown
# Plan: <title>

**Created:** <date>
**Status:** IN PROGRESS

## Context
<Brief summary of requirements, relevant codebase findings, and any lessons from past patches>

## Tasks

- [ ] 1. <Task description>
  - Files: `path/to/file.js`
  - Details: <what to do and why>

- [ ] 2. <Task description>
  - Files: `path/to/file.js`
  - Details: <what to do and why>

<!-- DRIFT CHECKPOINT -->

- [ ] 3. <Task description>
  ...

## Notes
<Risks, open questions, dependencies>
```

### 5. Present the plan

Show the user the plan summary and tell them to run `/priest-crusher-implement` when ready to start.

## Rules

- Each task must be a single, atomic unit of work (one logical change).
- Include the specific files to modify in each task.
- For plans with 5+ tasks, insert `<!-- DRIFT CHECKPOINT -->` lines at logical boundaries (every 3-5 tasks).
- Order tasks by dependency -- things that must happen first come first.
- Do NOT start implementation. Planning only.
- If a `.priest/priest-crusher/<branch>/PLAN.md` already exists, ask the user whether to replace it or work on the existing one.
