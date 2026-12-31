---
name: dev-build
description: Carry out an approved docs/development/plan.md unattended with subagents, tests, reviews and a log. Use right after a plan is approved in dev-plan, or when the user asks to build, continue or resume one. Not without an approved plan.
---

# dev-build

Carry out the plan to its end point without the user. You coordinate: subagents write the code, you keep the plan true and your context small.

`plan.md`, `log.md` and `decisions.md` are in `docs/development/` of the main checkout. Always use their full paths, also from a worktree.

## Start or resume

1. Read `plan.md`, and `log.md` if there is one. Look up `decisions.md` only where the plan names a decision. Without a date after `Approved:`, stop and point to `@dev-plan`.
2. **Resuming** (also after compaction): compare the plan with branches, worktrees and commits. Git is right, the plan gets corrected. Continue unfinished packages from their existing work, set blocked ones to `open` if the user has answered, and go on with pending reviews and open findings from the log instead of reviewing again. A milestone whose packages are done but that isn't `done` itself still needs its end of milestone. If the log names another session as active and the log, branches or worktrees changed in the last 15 minutes, that session may still be running: ask before you take over.
3. Set up the place:
   - **Worktree:** `tools.opencode.worktree_create` makes one without a branch. Before anything else, check with `git worktree list` in the main checkout that it belongs there: with several clones of a project it can end up in another one. If so, remove it and use `git worktree add`. Then run `git switch -c <run branch> <base>` in it and move this session there with `tools.opencode.session.move`.
   - **Current checkout:** write the output of `git status --short` into the log first. These are the user's changes: never edit, stage, stash or commit them unless the plan says so, name them to every implementer, and commit files by name only. Then create the run branch.
4. Run the setup command and the full suite once. Tests that already fail go into the log; they aren't your problem unless a package touches them.
5. While the user may still be there, trigger what needs a login: for the signing key, `git commit --allow-empty --only -m "chore: start run"` (dropped later; `--only` leaves staged files alone). If the end point is a pull request, also `git push --dry-run origin <run branch>` and one read-only call to the GitHub or GitLab tools. If a login is needed, say so at once and go on. Wrap every commit and push in a timeout: 60 seconds, or more if the project has slow hooks.

## Packages

Repeat until nothing unblocked is left:

1. **Take all `open` packages whose "Needs" are done**, up to the parallel limit, without a common "Touches". Set them to `in progress` in the plan.
2. **Start one `dev-implementer` each**, all in the same step. One alone works in the run's worktree. Several get their own worktree and branch, based on the run branch. In the current checkout, run one at a time. For a risky package, pass your own model ID as `model`; the user has chosen that.

   Prompt: the plan's path and the package ID, the directory to work in and whether it is a new worktree, the branch, what earlier packages changed that matters here, and answers to anything the plan leaves open. Don't copy the plan into it.
3. **When it reports back**, compare the report with "Done when" and look at `git show --stat`. Leave reading the code and repeating the tests to the reviewer: your context has to last for the whole run. Missing parts go back to the same subagent by `sessionID`.
4. **Review now**, see below, if the package is marked risky or turned out to be: it touched a risky area after all, left the plan, changed existing tests, or has more than about 500 changed lines without tests. Later packages would build on its mistakes.
5. **Parallel branches:** `git cherry-pick <run branch>..<package branch>` onto the run branch, one after the other, then the scoped tests of the merged packages once. On a conflict, let the implementer rebase its branch. Remove the worktree afterwards.
6. Set the package to `done (<commit>)` and log what matters. Then go straight on; after the last package of a milestone, that means its end.

If a package turns out to be wrong or unnecessary, change the plan and log why.

## End of a milestone

A milestone has its own status in the plan. Set it to `in review` now. It is `done (<commit>)` only after step 3.

1. **Two reviews at the same time**, both fresh: `dev-reviewer` for the whole milestone and, if there is something to see or use (page, program, API, README), `dev-tester` with the plan's real-use check. Don't try it out yourself.
2. **Fix their findings** together, see below.
3. **Full suite and all CI checks** from the plan, after the last fix. If a fix changed a main flow, go through that flow once. If something fails, fix it, let the reviewer check that fix, and run them again, for up to three rounds. The result has to be for the final commit.
4. If there is a next milestone, cut its packages now like those of the first: check the goal against the code as it is, fill in the table and "Done when". Don't ask, go on. Leave out what needs a blocked package. If the approved design turns out not to work, park what depends on it instead of designing something new.

## Review and fixes

Give both only the directory, the commit range, the plan's path with the package or milestone, the test results so far, and decisions they might mistake for errors. They know what to look for: don't add a list of things to attack, try out or measure, and don't ask for the suite or test series. The same goes for a re-check and for the prompt with the fixes: name the findings, not extra checks.

Write `Review pending` into the log before you start a review, and every finding as soon as it arrives: a crash must not cost the review. Check each one at the place it names. A wrong one is rejected with a reason. All others get fixed, minor ones too, by one subagent in one batch: the implementer for a package, a new one for a milestone. It proves each fix with a test or a command.

- **Serious findings:** the reviewer that found them checks only these fixes. Up to three rounds; if something serious is still open then, the package it belongs to is blocked.
- **Minor findings never start a round.** Their fixes aren't checked again, unless a fix grew beyond about 30 lines or touched a risky area; then treat it as serious. New minor findings from a re-check go into the log as `Small` and join the next batch.

## Decide or park

Nobody is there to answer, so don't ask and don't wait.

- **Reversible** (a git revert restores it, nothing outside the project changes): decide what the user would most likely choose, log it, go on.
- **Park:** merging a pull request, deploying, releasing, deleting or migrating real data, messages to people, costs, credentials and permissions, contradicting a decision, a non-goal or an anti-goal. Prepare it as far as possible, log it, continue elsewhere.
- **Stuck:** the implementer reports it after three genuinely different attempts. Then the package is blocked: leave the branch working and log what was learned.

An open prompt stops the whole run. Use git in the shell, avoid interactive commands, use timeouts, and never call what asks for permission: the changing git MCP tools, restarting CI, issues and comments, creating repositories, Kubernetes, reading `.env`. Park it instead.

A finished milestone, a written summary or a long run is not a reason to stop. Stop only after the end point; it also comes when everything left is blocked.

## Log

Write to `log.md` when it happens; after compaction it is all you have. Its first line marks the active run, with the ID from `$OPENCODE_SESSION_ID`; update it when resuming. Short lines, newest last:

```markdown
Run active in session <ID>: after compaction, load the skill dev-build again

## <date, time> <package>
- Decided: <what>. Why: <reason>. Undo: <how>
- Parked: <question, options, recommendation>. Blocks: <what>
- Failed: <what was tried, what it showed>
- Review pending: <commit range>, round <n>
- Finding: [serious | minor] <file:line> <what> (open | fixed <commit> | rejected: <why>)
- Small: <new minor finding, file:line> (open | fixed <commit>)
- Review: <commit range> closed, open: <none, or which>
- Real use: <flow, what was seen>
- Full suite: <commit, result>
```

A package that needs a review is only `done` once its "Review" line is there.

Decisions that matter beyond this run also go into `decisions.md`.

## End point

When every milestone of the run is done or blocked, read [end-point.md](end-point.md) and follow it. It covers the last checks, tidying commits, pushing safely, the pull request and the final summary.
