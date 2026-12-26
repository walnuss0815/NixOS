---
name: dev-diagnose
description: Find out from the stored transcripts why an OpenCode session was slow, expensive, stopped early or went wrong. Use when the user asks what happened in a session or why it took so long or cost so much.
---

# dev-diagnose

Answer what went wrong in one or more sessions, with evidence, and suggest what to change.

## Scope

Find out which session and what bothered the user: time, cost, stopping, repeated work, a bad result. Usually the message already says it. Ask only if you can't tell.

For a `dev-build` run, read `docs/development/log.md` and `plan.md` in the main checkout first. That often answers it.

## Data

The database is `~/.local/share/opencode/opencode.db`. It is live and large.

- Open it read-only, with a timeout: `timeout 60 nix-shell -p sqlite --run "sqlite3 'file:$HOME/.local/share/opencode/opencode.db?mode=ro' '<query>'"`
- Tables: `session_v2` (title, directory, `parent_id` for subagents, model, cost, tokens, times) and `session_message` (`session_id`, `seq`, `type`, JSON in `data`). Check the columns first, they change between versions.
- Types: `user`, `assistant` (with `content` parts for text and tools), `synthetic` (background results, `/goal`, plugins), `compaction`, `idle`. Only `user` messages can be from the user, and the skill text attached to them isn't.
- **Never read** the tables `account`, `account_state`, `control_account`, `credential` and `session_share`. Transcripts can contain secrets too: don't repeat them, and don't send transcript text anywhere.
- One message can be huge. Cut with `substr` and look at sizes before contents.

## Look at

Start with numbers for the session and all its subagents, then read the messages around what stands out.

| Complaint | Look first at |
|---|---|
| Too expensive | Cost per session in the tree, cache writes and context size of the main session, number of subagents |
| Too slow | Gaps between messages, waits for the user, long or repeated commands, overlapping subagents |
| Stopped early | The last assistant message, pending questions or permissions, errors, `/goal` state |
| Repeated work | Identical commands, files read again and again, what happened after a compaction |
| Bad result | Where the plan or decision went wrong, what the review and tests said, what was never checked |

Cost can be recorded as 0 for subscriptions. Then compare tokens, and call any price an estimate.

For several sessions or a long one, give parts to subagents in parallel, with the path, the rules above and one question each.

## Report

Lead with the answer. For each cause: what happened, where (session ID and `seq`), what it cost, and what would have prevented it. Separate what you measured from what you conclude. Suggest a change to a skill, the config or the way of working only if the evidence supports it, and don't apply it without being asked.

Delete extracts you made; they contain session text.
