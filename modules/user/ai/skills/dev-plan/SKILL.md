---
name: dev-plan
description: 'Turn decisions, a spec or a ticket into an approved plan with milestones and work packages. Use before larger development work with a clear goal: a new project, a feature or migration that spans several parts. Also use to change a plan or convert an old work-plan.md. Not for changes to a few files, bug fixes or questions.'
---

# dev-plan

Write a plan that a fresh session can carry out without this conversation and without asking the user. The result is `docs/development/plan.md` in the main checkout. Build nothing here.

If your current agent may not write files (plan mode), say so right away and ask the user to switch.

## 1. Understand

- Read `decisions.md`, an existing `plan.md`, the given spec or ticket, and the code the change touches, including its tests, CI checks and commit rules.
- **A running plan** (`log.md` starts with `Run active`): don't change it while that session works; ask first.
- **An unfinished `plan.md`:** update it instead of starting over. **A finished one:** rename it and `log.md` to `<name>-<date>.md` first.
- **An old `work-plan.md`:** convert it once. Keep finished work as one line per milestone, carry over open packages and decisions, and rename the old file to `work-plan.old.md`.
- **Small enough for one go** (you could build and test it in this session, roughly up to 500 lines): the full workflow costs about ten times the time and tokens and mostly adds edge cases. Say so, write no plan, and recommend building it directly on a branch, followed by one `dev-reviewer` pass if data, permissions or security are involved. Go on here only if the user still wants a plan.
- **Gaps:** ask only about what changes the result, in one round with the `question` tool and a recommendation for each. If goal or scope are largely open, suggest `@grill-me` instead.

- **No repository, no commit or no remote yet:** settle it before the approval. After it, create the repository with a first commit if the user agrees. Without a remote, the end point is a local branch.
- **No tests in the project:** settle one test tool and put its setup into the first package, or name the check that replaces tests.

New decisions go into `decisions.md`.

## 2. Goals and design

Start with three short lists, taken from the decisions, the request and what you found in the code:

- **Goals:** what must be true at the end.
- **Non-goals:** what is deliberately not done, although one might expect it.
- **Anti-goals:** what would make this a failure even if everything works, such as lost data, a weaker sandbox or a page that gets slower. Name only real dangers of this project, concrete enough to recognise. Where one can be checked, put the check into "Done when" of the package it concerns.

Settle how the parts fit together: components, data model, interfaces, error cases. Name real alternatives where the choice matters. Verify what you rely on (an API, a library version, a command) instead of writing it down from memory.

## 3. Cut milestones and packages

- **MVP line**, for a new project: a feature belongs in the MVP only if its goal can't be reached or judged without it. Never cut security, data safety or what is needed to run it. For each later feature, note what the MVP must keep open so that it can be added without a rewrite or data loss, and put that into "Done when" of the package it affects. Prepare only what is expensive to change later.
- **A milestone** is something the user can try out. The first is the smallest version that works from start to end. An assumption that could overturn the plan is tested before that.
- **A package** is one result that can be checked on its own, large enough to be worth a fresh subagent: usually a complete slice with its tests, not a single function. Join tiny ones. About 3 to 6 per milestone.
- **Needs:** packages that must be finished first. **Touches:** directories or shared parts it changes. Packages without a "Needs" between them and without a common "Touches" may run in parallel. Shared parts (data model, API, common types) come first, in their own package.
- **Risky:** data model, shared interfaces, login, permissions, secrets, deleting or migrating data, concurrency. These get the stronger model, test-first and their own review.

Plan the first milestone in detail. For later ones, settle what the user will see, the data model and shared interfaces, plus acceptance criteria; `dev-build` cuts their packages when it gets there. If one can't be settled yet, end the run before it.

Per package, write down what the implementer can't find out or might get wrong: interfaces with exact names and types, constraints, existing tests it affects, pitfalls. Leave out code, except for a tricky part you have actually run.

**"Done when"** decides everything later. Write observable behaviour, including error cases, so that tests can be derived from it without seeing the code. "Works correctly" is not a criterion.

**The real-use check** per milestone says how to start the thing for real and which main flow to go through, for web pages also at phone width. For something that can't be run here, such as infrastructure, it is a build, a plan or a dry run. What only the user can check (own devices, accounts, production) goes into a separate list.

Use [plan-template.md](plan-template.md).

## 4. Approval

Check first: every goal and decision is covered by a package, a later milestone or a non-goal; no package touches an anti-goal; names match across packages; no circular "Needs"; nothing is left that the user would have to answer during the run.

Then show the plan in short form: goals, non-goals and anti-goals, how it works, for every milestone what the user will see and how it is built, the packages, what is risky, your assumptions, and rejected alternatives where the choice matters. Ask once, in one `question` call, for the approval together with these settings. The first option is the default:

| Setting | Default | Alternatives |
|---|---|---|
| Milestones in this run | all | up to milestone N |
| Location | subagents in a worktree | current checkout |
| End point | branch pushed, one pull request | local branch |
| Parallel packages | up to 3 | another number |

Recommend the **current checkout** instead if the plan is one small package, the user wants to steer closely, the work needs files a new worktree lacks (ignored config, local database), or it builds on uncommitted changes. Say why.

The approval covers commits on the run's branch, and pushing and the pull request if that is the end point. Merging and deploying are never part of it.

## 5. Hand over

Write the settings and `Approved: <date>` into the plan. End with its full path and this, ready to copy into a **new session** in the same directory:

```
/goal @dev-build Carry out <full path to plan.md>. Finished when every milestone of the run is done, or blocked with nothing unblocked left, and the final summary is written.
```

Mention that opening another OpenCode window pauses `/goal`; `/goal resume` continues it. Without `/goal`, `@dev-build` alone works too, but nothing restarts it if it stops early.
