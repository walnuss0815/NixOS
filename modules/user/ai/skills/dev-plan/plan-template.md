# Plan: <name>

Approved: <date, or "no">
Run: milestones <M1 to Mn> | <worktree or current checkout> | end point <pull request or local branch> | up to <3> in parallel
Base: `<branch>` | Branch: `<run branch>` | Worktree: <path, filled in by dev-build>

## Goals

<What it does and for whom, in one or two sentences. Then a list of what must be true at the end.>

## Non-goals

- <what is deliberately not done, although one might expect it>

## Anti-goals

- <what would make this a failure even if everything works, concrete enough to recognise>

## Design

<How the parts fit together: components, data model, interfaces, error handling. Only what a package needs to fit in. Decisions by number.>

## Commands

- Setup in a new worktree: `<command>`
- Tests for single files: `<command>`
- Full suite: `<command>`
- Checks CI runs (lint, format, types, commit rules): `<commands>`
- Start for real: `<command>`

## M1: <what can be tried out afterwards>

Milestone: open

| ID | Package | Needs | Touches | Risky | Status |
|---|---|---|---|---|---|
| 1.1 | <result, not activity> | - | <directories, shared parts> | <yes or -> | open |

Package status: `open`, `in progress`, `blocked (<reason>)`, `done (<commit>)`
Milestone status: `open`, `in review`, `blocked (<reason>)`, `done (<commit>)`, the last only after review and full suite

### 1.1 <package> (<D numbers>)

- Interfaces: <exact names, types, routes, formats>
- Mind: <constraints, affected existing tests, pitfalls>
- Done when:
  - <observable behaviour>
  - <error case>

**Real-use check:** <how to start it, which flow to go through, what should be seen>
**Only the user can check:** <list, or nothing>

## M2: <what can be tried out afterwards>

Milestone: open

Goal: <one or two sentences>
Design: <what the user will see, data model, shared interfaces>
Done when: <acceptance criteria of the milestone>

## Later

- <feature>: <what the current work keeps open for it, or "can simply be added">
