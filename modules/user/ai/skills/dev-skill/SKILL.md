---
name: dev-skill
description: Create, change or shorten a skill or agent prompt, and check with real runs that it makes a difference. Use when the user wants to write or improve a SKILL.md or an agent prompt.
---

# dev-skill

A skill earns its place by changing what the model does. Text that changes nothing costs tokens and hides the rules that matter.

## Before writing

- **Is a skill the right place?** Rules for one project belong in its `AGENTS.md`, global rules in the global context, anything a permission, hook, linter or script can enforce belongs there. A skill is for judgement and know-how the model lacks.
- **What goes wrong without it?** Run two or three realistic tasks in a fresh context without the skill, or take failures from real sessions. If nothing goes wrong, don't write it.

## Writing

- State the goal and the reason, then what matters. The model fills in the rest. Give exact commands only where a deviation breaks something.
- Plain wording. "MUST", "NEVER" and "CRITICAL" make current models apply a rule everywhere, also where it doesn't fit. Keep a few firm rules for real damage.
- Say what to do, not what to avoid. For the shape of an output, show a template.
- Tie exceptions to something visible ("if the file exists") instead of "unless it matters".
- Put in only what the model doesn't know: this setup, these preferences, these traps.
- Aim for under 1,000 words. Templates and reference go into files next to `SKILL.md`, one level deep, named where they are needed.
- One fact, one place. Don't repeat what the global context or another skill says.

**Description:** what it does and when to use it, in the words the user would use. Every description is in every prompt, so keep it short. For skills only the user starts, set `disable-model-invocation: true`; they are called with `@id`, and other skills can still load them by ID.

## Checking

1. Run the same tasks with and without the skill, each in a fresh context, several times. Single runs mislead.
2. Read the results yourself and compare what was actually done, not whether the text was quoted.
3. Remove a rule and try again. If nothing changes, leave it out.
4. After a change, test the task that caused it and one that worked before.

A subagent is enough for a single rule: give it the file's path and a task that tempts it to go wrong, without saying what you are testing. A skill that starts subagents itself needs a real session, in a scratch repository.

Report what was tested, how often, and what wasn't.
