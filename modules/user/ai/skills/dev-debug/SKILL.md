---
name: dev-debug
description: Find and prove the real cause of a bug or failing test, then fix it once with a regression test. Use when something is broken and the cause isn't obvious, when it fails only sometimes, or when a fix didn't work. Not for typos or errors that name their own cause.
---

# dev-debug

Fix the cause, not the symptom. The order matters more than the ceremony: a fix without a proven cause is a guess.

## 1. Reproduce

Get the failure in front of you with one short command, as close as possible to what the user saw. Read the complete error and the logs, not just the last line.

If it can't be reproduced, collect more evidence (logs, versions, environment, exact steps) before changing anything. If it only happens sometimes, run it in a loop and look for timing, order or shared state.

## 2. Find the cause

- **What changed?** Compare with the last working state: commits, dependencies, config, environment. `git bisect` is cheap once there is a command.
- **What is different?** Compare with a similar case that works.
- **Where does it go wrong?** Follow the bad value back to where it is created. With several components, check what goes in and out at each border first, then look inside one.

Write down one hypothesis and what you'd see if it were wrong. Test exactly that with the smallest possible change or a log line. If it doesn't hold, undo the change and form a new one from what you learned.

After three failed hypotheses, stop and question the assumption behind them: is this the right place, is the design itself the problem, is the test wrong? With a user present, show what you know. In a `dev-build` run, log it and follow its rules for blocked packages.

## 3. Fix

1. Write a test that fails because of this cause, and see it fail. If a test isn't possible (config, hardware, external service), keep the reproduction command as the check.
2. Look for all callers and for the same mistake elsewhere. Fix it once, where the cause is.
3. Remove debugging code and failed attempts.

Increasing a timeout, retrying, catching the error or loosening a test hides a bug. Only do it if that is the actual cause, and say so.

## 4. Verify

Run the reproduction from step 1, the new test and the tests around it. If the user saw the bug in the running program, check it there.

Report in a few lines: the cause, the fix, how it was checked, and what is still uncertain.
