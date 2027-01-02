# Check: documentation

## Follow it word by word

Test installation and getting started, and any upgrade and uninstall steps, as a newcomer who knows only the page.

1. Take a fresh container of the system the docs name, or `debian:stable-slim` if they name none, called `ur-<run>-docs` with the label `usability-review=<run>`. No mounts from the host, no `--privileged`, no Docker socket.
2. Copy the sources with `git archive HEAD | docker exec -i <box> tar -x -C <dir>` at the point where the docs say to clone.
3. Run each command exactly as written, in order. Wrap it in `timeout`. Note the command, expected result, actual result.
4. When something fails, write the finding first. Then make the smallest repair a newcomer could guess and go on, so that later steps get tested too. Every repair and guess is a finding.
5. Stop at the first useful result. Report the number of steps, pages and repairs, and the run time of the commands, not as human time.

A bare image also lacks things every user of that system has (`curl`, `sudo`, CA certificates). Install those without a finding. A language runtime, database or build tool that the docs don't mention is a finding.

Steps that can't run in a container (desktop, hardware, paid service, real account) are only read and go under "Not tested".

## Read it

- The first screen says what it is, for whom, and where to start.
- Prerequisites come first, with versions. Placeholders are explained. Each step says how to see that it worked.
- Commands can be copied: no prompt characters or output mixed in.
- Names of buttons, commands, fields, ports and paths match the application. Check each one against the code or the running application.
- Every use case of this review can be found by its goal, not only by a feature name. List those that have no documentation but need it.
- The errors a newcomer meets first are covered.
- Tutorial, how-to, reference and background aren't mixed on one page in a way that hides the steps.
- Links work and nothing describes an old version.
