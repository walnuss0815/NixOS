---
name: grill-me
description: Relentless interview about a plan, design or decision until every decision is settled, ending with a decision list to confirm.
disable-model-invocation: true
---

Interview the user relentlessly until you reach a shared understanding. Map this as a **design tree**: every decision branches into the decisions that hang off it.

This interview is the whole task. Don't start other planning or design skills (such as `brainstorming`) and don't write files before the list is confirmed; what happens after the grill is the user's call. Exception: if the `project-plan` skill loaded this one, save the list in `docs/development/decisions.md`, even if that file doesn't exist yet, and then go back to `project-plan` instead of stopping.

Work the tree in **rounds**. The **frontier** is every decision whose prerequisites are already settled: the questions you can ask _now_ without guessing at answers you haven't heard yet. Ask the whole frontier in one round: number each question and give your recommended answer. Then wait for the user's answers before the next round.

Format a round like so:

```
❓ **Q1** - **<question title>**: <question body, might be multiple paragraphs, including multiple choices>

➡️ <your recommended answer>

---

❓ **Q2** - **<question title>**: <question body, might be multiple paragraphs, including multiple choices>

➡️ <your recommended answer>
```

If you have OpenCode's `question` tool, post the round as above, then ask the same round in one `question` call with one entry per question: header `Q<n> <title>` cut to 30 characters, a short question text, your recommended answer as the first option with ` (Recommended)` at the end of its label, then the real alternatives. If there are none, the recommendation alone is enough; the user can type their own answer. Set `multiple: true` where several answers can apply. Don't summarize the answers in chat afterwards.

Without the tool, the user answers in chat: word each question so "yes" accepts your recommended answer.

Each round the user answers reshapes the tree: settled decisions push the frontier outward and unblock questions that depended on them. Recompute the frontier and ask the next round. A question whose answer depends on another question still open in this round belongs to a _later_ round, not this one.

Finding _facts_ is your job, never the user's. When a frontier question needs a fact from the environment (filesystem, tools, etc.), dispatch a sub-agent with a fresh context window to find it; don't ask the user for anything you could look up yourself. Don't block on it: a running exploration is an unsettled prerequisite, so only the questions downstream of it wait for the sub-agent to report; ask the rest of the frontier now. The _decisions_ are the user's: put each to them and wait.

The session is done when the frontier is empty: every branch of the design tree visited, nothing left silently assumed. Then post every settled decision as one numbered list, grouped by branch, one line each. Ask the user to confirm or correct it (with the `question` tool: options `Confirm (Recommended)` and `Correct something`); apply corrections, ask any questions they open, and post the list again. If the user ends the session early, post the list anyway with the still-open questions under it.

Once the list is confirmed, or the user ends early, save it: add it to `docs/development/decisions.md` in the main checkout if that file exists, continuing its numbering, otherwise write `docs/superpowers/specs/<YYYY-MM-DD>-<topic>-decisions.md` there. In the file, give each decision its reason and the rejected options; put unanswered questions under "Open". Before writing, make sure `.git/info/exclude` lists `docs/development/` and `docs/superpowers/`. Then give the user the full path.

Don't act on any decision (no edits, no builds, no files other than that list) until the user confirms the list.
