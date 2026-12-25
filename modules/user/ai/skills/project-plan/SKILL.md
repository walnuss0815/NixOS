---
name: project-plan
description: Use when starting a new project from an idea or a list of decisions, splitting larger work into packages or milestones, planning an MVP, continuing or finishing a package from docs/development/work-plan.md, or when the user asks for a project plan, its status, what is running, what is next or what is blocked. Not for a single small change or bug fix.
---

# Project plan

Turn decisions into a work plan the user can follow, and keep it true while the work runs. Two files in `docs/development/` of the main checkout hold everything:

- `decisions.md`: what was decided. Read [decisions-template.md](decisions-template.md) before you create or restructure it.
- `work-plan.md`: packages, order and status. Read [work-plan-template.md](work-plan-template.md) before you create or restructure it.

Write both in the language of the project's docs. The plan stops at packages. File names, tests and code belong in the design and implementation plan each package gets when it starts, in `docs/superpowers/`.

## Create a plan

1. **Keep the files out of git.** Run this in the repository:

   ```sh
   root="$(git -C "$(git worktree list --porcelain | sed -n '1s/^worktree //p')" rev-parse --show-toplevel)"
   if [ -z "$root" ]; then
     echo "NO MAIN CHECKOUT"
   elif [ -n "$(git -C "$root" log --all --oneline -1 -- docs/development docs/superpowers; git -C "$root" ls-files -- docs/development docs/superpowers)" ]; then
     echo "TRACKED in $root"
   else
     f="$(git rev-parse --git-path info/exclude)"
     mkdir -p "$(dirname "$f")"
     for d in docs/development/ docs/superpowers/; do
       grep -qxF "$d" "$f" 2>/dev/null || printf '\n%s\n' "$d" >> "$f"
     done
     echo "main checkout: $root"
   fi
   ```

   - `TRACKED`: files there are or were in git. Unless `decisions.md` already settles it, stop, write nothing there and ask the user. After the answer, add what was agreed to `.git/info/exclude` (the single plan files if the directory itself stays in git) and record it in `decisions.md`, so that no later session asks again.
   - `NO MAIN CHECKOUT`: there is no repository, or none with a normal checkout. Ask whether to create one, or where the files should go.

   Never use `git add -f` on these files.

2. **Look for an existing plan** in the main checkout. If there is one, continue it with its own numbering. If the project has history but no plan, ask first: it may exist on another computer.
3. **Get the decisions** from the file `grill-me` saved, a file the user names, or the chat, and number them in `decisions.md`. Take the first case that applies:
   - **No idea, or unclear what should be built, for whom and why:** ask for that and wait for the answer. Don't guess it from the directory name.
   - **An idea, but no decisions:** load the `grill-me` skill and run its interview on the idea. It also has to settle what step 1 of the next section needs. When the user has confirmed its list, continue here in the same session. If the user ends it early, its unanswered questions become open decisions.
   - **Decisions with gaps or contradictions:** ask only about those, see step 1 of the next section.
4. **Derive the packages**, see below.
5. **Ask for approval** of the MVP line, the milestones, the packages and every assumption. Until then every package is `open` and has `approval` under "Needs".

## From decisions to packages

1. **Find what is missing or contradictory.** Needed: goal, users, what is not in scope, technical base, when the project is finished, MVP or not, and the choices under "How we work". Ask with the question tool; answers become decisions. If most of it is missing, load `grill-me` instead.
2. **List what has to exist** for each decision: which function, part or document? If there is code, check what is already there.
3. **Test risky assumptions first.** An assumption that could overturn the plan gets a small package in a "Tests first" group before milestone 1. It is done when the result is recorded and the user has decided what follows, whichever way it went.
4. **Draw the MVP line**, if the user wants an MVP, see below.
5. **Cut milestones.** The first is the smallest version that works from start to end. Each further one adds something the user can try out.
6. **Cut packages.** One checkable result, one design, one plan, one branch. Split what is larger; join what is too small for its own review.
7. **Set "Needs" and "Touches"**, see below.
8. **Check both directions.** Every decision is named in a package, in the "Later" table or under "No work needed" with a reason. Every package names its decisions; one without any is dropped or becomes a question. No work appears in two packages.

## MVP

Ask what the MVP should prove or make usable. Then:

1. Sort every feature into MVP, later or not planned, with a one-line reason. It belongs in the MVP only if the MVP's goal can't be reached or judged without it. Never cut security, data safety or what is needed to run it.
2. For every later feature, ask: what must the MVP already keep open, so that it can be added without a rewrite or losing data? Go through the data model, uniqueness rules, stored files, interfaces, login and permissions, and basic technology.
3. Copy each of these points into "Done when" of the MVP package it affects. A point that only stands in the "Later" table won't be built.
4. Prepare only what is expensive to change later. For the rest, write "Nothing, can be added later". Don't build later features ahead: no unused options, empty screens or half-finished code.
5. If a later feature forces a costly choice on the MVP, the user decides.

Example: "Later: several users, each with their own photos" means that every photo has an owner from the start, and duplicates are detected per owner. Both go into "Done when" of the data model package. Sharing, invitations and user management wait.

Later features are cut into packages only when the MVP is finished, because using it usually changes them. The MVP is finished when its goal is reached, the "Later" table has been checked against the real code, and the user has tried it.

## Dependencies

- **Needs:** packages, open decisions (`D54`), user actions or `approval` that must be finished first. Remove a user action or `approval` once you have it.
- **Touches:** main directories or shared parts the package changes, such as the database schema or the API. Two packages that touch the same part never run at the same time, in either order.

Shared parts (data model, API, common types) get their own early package. Packages that need each other are merged. There must be no circle.

## Status values

| Status | Meaning |
|---|---|
| `open` | Something under "Needs" is missing |
| `ready` | Everything under "Needs" is done |
| `in progress` | Being designed, planned or built |
| `in review` | Built; review or fixes are running |
| `waiting for merge` | Finished, pull request open. Doesn't release other packages. |
| `blocked` | Started, but stuck. Listed under "Blocked" with the reason, no longer under "Running now". |
| `done (<commit or pull request>)` | Merged, and "Done when" was checked |

Other sessions may change the plan too. Read it again right before each change, use targeted edits instead of rewriting the file, and change only your own packages, the ones they unblock, and the status block.

The table is the source. After every change, go through the table and bring each list of the status block in line with it, with a new time stamp.

## Work with the plan

**Session start and every status question:** first check open pull requests by their link, and compare running packages with their worktrees and branches. Local git alone doesn't recognise squash merges. If something can't be checked, say so and keep the old status. If `.opencode/away/` has a log that isn't in the plan yet, copy its decisions and parked questions into the two files, with new numbers. Then show the user the status block.

**"Continue":** show the status, then take `ready` packages in the listed order.

**Start a package:** set it to `in progress` before anything else and enter it under "Running now" with step, start time, branch, worktree and session (`$OPENCODE_SESSION_ID`). Then read the file again to confirm that no other session took it. Read its decisions, and give `brainstorming` the package with its "Done when". Link the design and the plan in the package.

**Parallel packages:** each gets its own worktree and branch from the current base branch, at most as many as "How we work" allows, and only if they don't touch the same part. Within one worktree, one implementer at a time.

**Tests:** while a package is built, reviewed and fixed, run only the tests for the code it changes and for what uses that code directly, selected by file or name. The full suite runs once at the end of a milestone, after its last package is merged and before the milestone counts as done. A package that changes shared parts (data model, API, test setup) also runs it once, before it is merged. A failure in the full suite is fixed before the next milestone starts.

This is the default; a different "Tests" setting under "How we work" wins. It is the user's instruction and replaces every step in other skills that asks for the full suite: as a baseline, before a commit, and before or after a merge. Reviewers use the existing results. Subagents don't know this rule, so put it into every prompt for one that may run tests, with the test files that belong to the package.

**Package of another session:** it may still be running or may have crashed. Ask before you take it over. If the user is away, leave it alone.

**Finish a package:**

1. After its final review, and before superpowers deletes its working files, copy the decisions agents made (`Ruling:` lines) to `decisions.md`.
2. Check "Done when" yourself, with the scoped tests.
3. Set `waiting for merge` with the pull request link, or `done` if it is merged.
4. Once it is `done`, set every package that needed it to `ready` if nothing else is missing.

**New work** found on the way, or an idea the user picks from `TODO.md`, gets a new ID, a note where it came from, and `approval` under "Needs". Existing IDs never change. A small fix needs no package; if it touches the same part as a running one, tell the user first.

**A decision changes:**

1. Update it in `decisions.md`; keep the earlier version with the date.
2. Find every package and every "Later" entry that names it.
3. Finished packages stay `done` and get a follow-up package if they no longer fit. Running ones pause. Open ones get new "Needs" and "Done when".
4. Set all affected and new packages to `open` with `approval` under "Needs", show the user the effects, and continue after approval.
