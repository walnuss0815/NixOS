# Check: CLI and TUI

Run the real program in its container. Start with your use cases, then check these points.

## CLI

- No arguments, `-h`, `--help` and `help` on the program and every subcommand: purpose in one line, examples of common tasks before the list of flags.
- For each main command one success, one wrong value, one missing argument and one typo. The error says what was wrong and what to type instead, without a stack trace.
- Success says what changed and what usually comes next. Silence after a change is a finding.
- Same flag, same meaning in all subcommands; same pattern for names (`user add`, not `user add` and `create-group`).
- Something visible within a second; progress for longer work; Ctrl-C leaves nothing half done.
- Destructive commands ask in a terminal, have a flag for scripts, and ideally `--dry-run`.
- Piped: no colours or spinners, results on stdout, messages on stderr, exit code not 0 on failure. `NO_COLOR` works. Lists have a machine-readable form.
- Secrets aren't passed as flags, where the process list shows them.

## TUI

Drive it with tmux in the container:

```
docker exec -e LANG=C.UTF-8 <box> tmux new-session -d -s app -x 80 -y 24 '<program>'
docker exec <box> tmux send-keys -t app <keys>
docker exec <box> tmux capture-pane -t app -p       # -e keeps colours
docker exec <box> tmux resize-window -t app -x 60 -y 20
```

- The first screen shows which keys do something, and how to get help and out. Ctrl-C and Escape never trap the user.
- Focus and selection are visible without colour (compare with and without `-e`).
- 80×24 is usable; smaller and resized windows don't break the layout or lose input.
- Long lists scroll, show the position and can be searched.
- Errors stay visible long enough, and the terminal is intact after leaving, also after a crash.
