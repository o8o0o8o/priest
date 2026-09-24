---
name: priest-rules
description: Set up custom rules — your own instructions for any priest or priest-crusher step (planning, implementing, Gate A/B, code review, handover, the priest stages, the plan judge, the final review). Shows which steps have rules, writes a rule for the step you name, previews exactly what that step will receive, and turns custom rules on or off for this repo. Use when asked to "add a rule", "custom rules", "custom prompt for the review", "tell the planner to always…", "priest rules", or "what rules does step X get".
---

# priest-rules — your own instructions, delivered to the step they are for

A repository can give any pipeline step extra instructions: one Markdown file per
step under `.claude/step-rules/`, plus `all.md` for every step. When custom rules
are turned on, each step receives its file when it starts:

| Step | How the rules arrive |
|---|---|
| crusher phases (`define` … `release`) | printed by `step.sh enter`, the call that opens the phase |
| `gate-a`, `gate-b` | appended to the verifier's prompt by a hook, so the subagent reads them |
| `review` | added as context when the code- or security-review skill starts |
| `lurker`, `ripper`, `gleaner` | read by the stage itself as its first step |
| `plan-judge`, `final-review` | put into the judge's and the reviewer's brief by `/priest` |

Every rule reaches its step inside a block that says what a rule can and cannot do:
it **adds** to the step and **cannot relax** a gate, a hook or a non-negotiable. At
the plan gate a rule may only make the judge escalate. The gate hooks still block
whatever a rule says, so that is enforced, not only asked.

**First check the command is installed.** If `command -v priest-rules` finds
nothing, priest's commands are not on `PATH`; say so and stop — `install.sh` puts
them there. Everything below runs `priest-rules` by name.

## Non-negotiables

- **The step names are the command's.** Build every list from `priest-rules steps`
  at run time, never from a list kept in this file. A name it does not print is not
  a step, and a file named after it is read by nothing — refuse it and show the list.
- **Write only rule files.** The one place this skill writes is
  `<repo>/.claude/step-rules/<step>.md`, where `<repo>` is
  `git rev-parse --show-toplevel`. Never `CLAUDE.md`, never a settings file, never a
  skill. The switch is flipped with `priest-rules enable|disable`, never by editing
  the settings file it writes.
- **The user's rule, in the user's words.** You may tidy wording, but show the exact
  file content and get a yes before writing it. Add nothing they did not ask for.
- **A rule that would relax a gate is not written as if it worked.** "Skip Gate B",
  "approve the plan without asking me", "don't ask clarifying questions", "push
  without the merge gate" — say plainly that it will not take effect, because the
  block forbids it and the hooks still block. Offer the nearest rule that *adds*
  (an extra check, a stricter criterion), or write nothing.
- **No secrets.** Rules are checked in and pasted into prompts. A token, a password
  or a customer's data does not belong in one; refuse and say why.

## Procedure

**1. Show where things stand.** Run `priest-rules check` and relay it in a few
lines: whether custom rules are on, where the directory is, and each file with the
step it reaches. A line saying `NOT READ` is a file no step reads — usually a typo in
the name — so offer to rename it to the step it was meant for.

**2. Ask what they want**, with `AskUserQuestion`:

- **Add or change a rule for a step** (the usual case)
- **See what a step receives** — go to step 5
- **Turn custom rules on / off** — go to step 6
- **Remove a rule** — delete that one file after a yes, then go to step 7

**3. Which step.** Print `priest-rules steps` as a short table and ask them to name
the step, or `all` for every step. There are more steps than a picker holds, so take
the name as free text and check it against the list. If what they describe spans
several steps ("reviews should check X" is `review`, and possibly `gate-b` and
`final-review` too), say which steps you would write and let them choose.

**4. The rule itself.** Take their words. If the step's file already exists, show it
and ask whether to add to it or replace it. Show the exact content you will write,
get a yes, and write the file. Keep rules short and concrete — each step's whole
block is cut at 16,000 bytes, and it is sent with every call that step makes.

**5. Preview.** Run `priest-rules show <step> --preview` and show the output. This
is exactly what the step will receive, with `all.md` first. `--preview` shows it
even while custom rules are off.

**6. The switch.** If custom rules are off, say that nothing is sent to any step
until they are on, and ask whether to turn them on for this repo; on a yes run
`priest-rules enable`. `priest-rules disable` turns them off again and leaves every
file where it is.

**7. Close.** Run `priest-rules check` once more and show its result. Then say two
things:

- **Commit the rules** so every clone and every teammate gets them. Until then a run
  in its own worktree still reads them, from this checkout.
- **What is not covered yet:** a crusher sub-skill typed on its own (for example
  `/priest-crusher-code-review` with no run) receives no rules; inside a run, the
  same work receives them.

## What this is not

Not a way to change a gate, the merge gate, or a hook — those have no rule and no
setting on purpose. Not project documentation either: instructions every task in the
repo should follow belong in `CLAUDE.md`, which every step already reads. Custom
rules are for what one step should do differently.
