#!/usr/bin/env bash
# Playwright browser for the live test, see --help.
set -euo pipefail

usage() {
  cat <<'EOF'
browser.sh serve <dir> <host>...      Start the browser; runs until stop. Only pages on these
                                      hosts open (e.g. localhost 127.0.0.1). Prints "ready".
browser.sh stop <dir>
browser.sh start <dir> <session> <url> [<width>x<height>] [<max steps>]
                                      New isolated session, default 1280x800, no step limit.
browser.sh do <dir> <session> <command> [<argument>]

Each command prints the address, notes and the path of a new screenshot.
  click|dblclick|hover <x> <y>    pixels in the last screenshot
  type <text>                     into the focused field
  key <key>                       Enter, Tab, Shift+Tab, Escape, Control+a, ...
  scroll <pixels>                 positive = down
  choose <entry>                  after clicking a dropdown or date field
  dialog accept [<text>] | dialog dismiss
  upload <path>                   after a click opened a file dialog
  back | reload | look | wait <seconds> | close-tab
Only in sessions named expert...:
  open <url> | size <width>x<height> | scheme dark|light | tree | eval <js> | axe

<dir>/<session>/ holds NNN.png, log.jsonl (every step) and events.jsonl (page
and console errors, HTTP errors, requests over 1 s, blocked external links).
Exit codes: 0 done, 1 refused or failed (reason printed), 2 bad usage.
EOF
}

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
mode=${1:-}
case $mode in
  -h | --help) usage; exit 0 ;;
  serve | start | do) [ $# -ge 3 ] || { usage >&2; exit 2; } ;;
  stop) [ $# -eq 2 ] || { usage >&2; exit 2; } ;;
  *) usage >&2; exit 2 ;;
esac
dir=$2
shift 2

case $mode in
  serve)
    command -v nix >/dev/null || { echo "nix is not available" >&2; exit 1; }
    mkdir -p "$dir/home"
    dir=$(cd "$dir" && pwd)
    # Both from the same nixpkgs, so that Playwright and its browser match.
    nix build --out-link "$dir/python" --impure --expr \
      'with import (builtins.getFlake "nixpkgs") { }; python3.withPackages (p: [ p.playwright ])'
    nix build --out-link "$dir/browsers" nixpkgs#playwright-driver.browsers
    (cd "$dir" && npm pack --silent axe-core@4.14.1 >/dev/null &&
      tar -xzf axe-core-4.14.1.tgz --strip-components=1 package/axe.min.js) ||
      echo "axe-core could not be fetched: the axe command will fail" >&2
    export PLAYWRIGHT_BROWSERS_PATH="$dir/browsers" PLAYWRIGHT_SKIP_VALIDATE_HOST_REQUIREMENTS=true
    export HOME="$dir/home" XDG_CONFIG_HOME="$dir/home/.config" XDG_CACHE_HOME="$dir/home/.cache"
    exec "$dir/python/bin/python3" "$here/browser.py" serve "$dir" "$@"
    ;;
  stop) set -- - stop ;;
  start) set -- - start "$@" ;;
esac
[ -S "$dir/sock" ] || { echo "no browser is running in $dir" >&2; exit 1; }
exec "$dir/python/bin/python3" "$here/browser.py" send "$dir" "$@"
