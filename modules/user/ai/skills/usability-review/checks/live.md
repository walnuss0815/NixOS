# Live test

You run this yourself. Testers know only what a user would know; you know the end states and decide what happened.

## Start the application

1. Use the documented development start, with its own temporary data and a free port. Run it with the shell tool's `background` option, or in Docker. Without documented instructions, work it out from the code and note that as a documentation finding.
2. Check that it is a test instance: local address, own database, no real mail or payment service in its configuration. Names of settings are enough; don't read secret values.
3. Create test accounts through the application's own way (sign-up, seed, CLI), one per tester if it has logins. If another instance costs little, give each tester their own: then nobody trips over somebody else's data. Generate passwords with `openssl rand -base64 18`.
4. If this fails after a reasonable try, ask for a URL and test login in the question of step 3 of `SKILL.md`. No answer or no instance: the live test goes under "Not tested".

## Prepare the interfaces

**Web.** Start the browser once with the `background` option and wait for `ready`; `browser.sh --help` lists all commands:

`bash <skill-dir>/scripts/browser.sh serve <work>/browser localhost 127.0.0.1`

Name only hosts of the test instance. Inspectors and you use sessions named `expert-...`, testers any other name.

**CLI and TUI.** Install the application in a container named `ur-<run>-<n>`, one per tester, without source code in it. The first tester of a use case gets no docs, the second one gets the user docs as a file in the container. For a TUI also install tmux. Do this also for the inspection of a TUI: the sandbox can't open a terminal.

**API.** Testers get the base URL, a token if needed, and the published API reference, because that is their interface. They can't read files on this machine: paste the reference into the prompt, or give a URL that `curl` can open.

## Go through each use case first

Do it once yourself, in the shortest way. This proves that it is possible and gives the number of steps. If you can't finish, that is a finding already; send a tester only if their way of failing would teach something.

## Write the tasks

A task is a situation and a goal, in the words of the persona. It names no button, menu, command or path.

- Bad: "Click Invite and add Dana with the role Editor."
- Good: "Dana starts today. Make sure she can change texts. Her address is dana@example.org."

Compare each task with the visible labels and replace words that give the way away, unless they are everyday words nobody would avoid. Include all data the tester needs, and different data for each tester.

## Send the testers

Use the agent `usability-tester`. If it doesn't exist, use a general one and tell it to open nothing but its screenshots.

Start a session for each web tester, before you send the tester, with a step limit of twice your own steps plus 8:

`bash <skill-dir>/scripts/browser.sh start <work>/browser <session> <url> [375x800] <limit>`

(write the size out when you give a limit: `1280x800`). Run about a third of the web use cases at 375x800 if the audience uses phones.

The prompt holds only this, never the end state, hints, findings or the name of this skill:

```
You are: <persona: who, what they know, habits>
Situation and task: <task>
Interface:
  web: bash <skill-dir>/scripts/browser.sh do <work>/browser <session> <command>
       Begin with look. Commands:
       click <x> <y> | dblclick <x> <y> | hover <x> <y> | type '<text>' | key <Enter, Control+a, ...> |
       scroll <pixels> | choose <entry> | dialog accept|dismiss | upload <path> | back | reload | look |
       wait <seconds> | close-tab
  terminal: docker exec ur-<run>-<n> <command>   (no options before the name)
  TUI: docker exec ur-<run>-<n> tmux send-keys -t app <keys>, then ... tmux capture-pane -t app -p
  API: one plain curl per command, no pipes, no output files. Base URL: <base URL>; reference: <URL, or the text below>
Login: <account, if needed>
Patience: <limit> steps.
```

Keep only the line for the interface in question. Testers can't type addresses; if a case starts at a link from a mail, start the session there. Send at most 5 testers at once. Use cases that change shared state (settings, empty application, deleting everything) come last, one at a time, with the starting state restored before.

## Read the results

Check the end state yourself in the application. A tester's "done" is a claim. Then read `<work>/browser/<session>/log.jsonl` and `events.jsonl` and look at the screenshots around every detour.

| Result | Meaning |
|---|---|
| reached | end state correct, at most 1.5 × your steps |
| reached with difficulty | end state correct, but detours, wrong clicks or guesses |
| not reached | gave up, out of patience or wrong end state |
| false success | tester said done, end state wrong: usually the worst problem, because the application let them believe it |

Send a second tester, with a fresh session and another persona, for every use case that isn't `reached` (also `reached with difficulty`), and for the top 4 use cases of a large run. Both stumble at the same place: solid. Only one: keep it if you can explain it from the screen, and write "1 of 2".

Before you blame the application, rule out the test: a misread coordinate, a missing detail in the task, data left by another tester, a browser control the screenshot can't show. Repeat such a run instead of reporting it.
