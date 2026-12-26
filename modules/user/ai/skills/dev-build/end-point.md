# End point of a run

1. Fix every `Small` point still open in the log, in one last batch. Small fixes break things too, so `dev-tester` then goes through the main flows once (`dev-reviewer` checks the diff if there is nothing to use). Fix what the batch broke. Anything else found now goes into the final summary as a known point, not into another batch.
2. Rebase onto the current base branch if it moved. If the code changed since the last full suite, run it and the CI checks again; never hand over on an older result.
3. Tidy the commits: one or a few per package, following the project's commit rules. Check the messages against those rules.
4. If the end point is a pull request:
   - Check the CI config first. If pushing or opening the pull request could start a deployment or release, park it with the finished title and text.
   - Push. To rewrite a branch that is already pushed, log the old remote hash and use `--force-with-lease=<branch>:<old hash>`. If the remote has commits that aren't from this run, keep them and rebase onto them.
   - Open or update the pull request, watch CI for up to 30 minutes and fix what the branch broke. Never merge.
5. Change the first line of `log.md` to `Run finished <date>`. Remove package worktrees and stop what you started. Keep the run's worktree while its pull request is open.
6. Final summary, in the user's language, understandable without the session: what works now, links and paths; what needs an answer; decisions worth checking, with how to undo them; what only the user can check; what isn't tested.
