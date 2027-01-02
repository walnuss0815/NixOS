# opencode configuration: global tool settings (permissions, providers,
# plugins), skills and context, plus the packaged claude-swap wrapper and
# the service/terminal client config. The MCP servers this talks to are
# defined in ./mcp.nix and merged in below via enableMcpIntegration.
#
# Filesystem sandboxing: programs.opencode.package below is swapped for a
# wrapper that runs the real opencode binary under `nono` (Landlock-enforced
# kernel sandbox - see nono.sh/docs). This replaces the plain `opencode` on
# PATH globally, so it can never be launched unsandboxed by accident.
# `permissions` config further down stays as an approval-workflow layer on
# top of that; nono is the actual security boundary
# (in particular, the shell "*" allow rule below is safe precisely because
# nono constrains what that shell can touch at the kernel level).
#
# Known, accepted gap: nono does not restrict connect() to Unix sockets here,
# so the agent reaches the host's rootless Docker daemon (used for container
# builds). That daemon runs outside the sandbox, so a container can mount
# paths nono blocks. Other session sockets (D-Bus, systemd, rbw) are reachable
# too. `linux.isolate.mounts` in the profile would hide them all.
{ pkgs, config, ... }:
let
  # One permission rule. MCP tool rules always use resource "*".
  rule = effect: action: resource: { inherit action resource effect; };
  tool = effect: action: rule effect action "*";

  # GitLab MCP servers (./mcp.nix, exact tool allowlist there): every
  # loaded get_*/list_* tool is a lookup. save_merge_request is allowed so
  # that an unattended dev-build run can open its merge request.
  # accept_merge_request is not loaded; the deny is a second line of
  # defense should the allowlist header ever be ignored.
  gitlabRules = server: [
    (tool "ask" "${server}_*")
    (tool "allow" "${server}_get_*")
    (tool "allow" "${server}_list_*")
    (tool "allow" "${server}_save_merge_request")
    (tool "deny" "${server}_accept_merge_request")
  ];

  # Model IDs for every agent below; bump here only.
  opus = "anthropic/claude-opus-5-6";
  sonnet = "anthropic/claude-sonnet-5-5";

  # Subagents of the dev-build skill run unattended: a question or a pending
  # approval prompt would block the whole run without a timeout. Everything
  # that would ask is therefore denied; they use git in the shell.
  unattended = [
    (tool "deny" "question")
    (tool "deny" "subagent")
    # Workflows for the main session; denied skills are also hidden.
    (rule "deny" "skill" "grill-me")
    (rule "deny" "skill" "dev-plan")
    (rule "deny" "skill" "dev-build")
    (tool "deny" "git_*")
    (tool "deny" "github_*")
    (tool "deny" "gitlab-com_*")
    (tool "deny" "gitlab-ocd_*")
    (tool "deny" "kubernetes_*")
    # Costs money, outlives the run or reaches into other sessions.
    (tool "deny" "generate_*")
    (tool "deny" "automation_*")
    (tool "deny" "opencode_session_interrupt")
    (rule "deny" "read" "*.env")
    (rule "deny" "read" "*.env.*")
    (rule "allow" "read" "*.env.example")
  ];

  # Kernel-enforced (Landlock) sandbox profile for opencode. Modeled on
  # nono's own bundled "opencode" preset (see nono.sh/docs/cli/features/
  # profiles-groups#opencode) but hand-written here because the nixpkgs-
  # pinned nono version predates that bundled preset, and adjusted for
  # NixOS: the upstream preset's "opencode_linux" group only grants
  # ~/.opencode/bin (the curl-installer layout), which is irrelevant here
  # since opencode and every tool it shells out to (git, rg, kubectl, ...)
  # live under unpredictable /nix/store/<hash>-<name>/bin paths instead.
  # "nix_runtime" is the group that actually covers that (verified via
  # `nono profile groups nix_runtime`: grants read on /nix/store,
  # /run/current-system/sw, /etc/profiles/per-user and ~/.nix-profile) -
  # without it, every bash-tool invocation of a store-packaged binary
  # fails with "directory is not readable inside the sandbox". Grants:
  # CWD (via --allow-cwd in the wrapper below), opencode's own XDG state/
  # config/cache/data dirs, ~/.claude (see the filesystem grants), $TMPDIR
  # (opencode writes editor-buffer/clipboard temp files with unpredictable
  # names there), and the shared package caches. No other fixed
  # directories are granted - add project-specific extras via a
  # ".opencode-sandbox.jsonc"/".json" file in the project root instead (see
  # the wrapper script below and `nono profile guide`).
  #
  # $XDG_STATE_HOME/opencode is load-bearing, not just a persistence
  # nicety: Flock's lock root is <state>/locks (packages/core/src/
  # global.ts), and every Npm.add() plugin install and the models.dev
  # catalog refresh take a lock there. If the directory is denied, those
  # mkdir/rename calls fail with EACCES, which breaks plugin installation
  # and leaves the model catalog stale. The TUI also keeps model.json,
  # kv.json, session.json and prompt history there; if it is denied, the
  # saved model history cannot be read or updated.
  #
  # OpenCode 2 normally starts one detached background service shared by
  # all projects, keeping its password in <state>/service.json and
  # <config>/service.json. That would be sandboxed to whichever project
  # launched it first, outlive the nono session, and expose the password
  # to the agent through the grants above (nono cannot carve out deny
  # paths inside an allowed directory). The service is therefore disabled
  # via ~/.config/opencode/service.json below, which makes every launch
  # run a private, non-detached server inside its own sandbox.
  nonoProfile = {
    meta = {
      name = "opencode-nixos";
      version = "1.0.0";
      description = "Kernel-enforced (Landlock) sandbox for opencode.";
    };
    groups.include = [
      "user_caches_linux"
      "node_runtime"
      "nix_runtime"
      "git_config"
      "unlink_protection"
    ];
    workdir.access = "readwrite";
    filesystem = {
      allow = [
        "$XDG_STATE_HOME/opencode"
        "$XDG_CONFIG_HOME/opencode"
        "$XDG_CACHE_HOME/opencode"
        "$XDG_DATA_HOME/opencode"
        "$XDG_DATA_HOME/opentui"
        "$TMPDIR"
        # Claude Code's login for the Anthropic provider. Claude Code
        # replaces .credentials.json on every token refresh, and Landlock
        # ties a single-file grant to the old inode, so it has to be the
        # whole directory. This also exposes the transcripts of all
        # projects, and a write to settings.json can add hooks that a
        # claude started outside the sandbox would run.
        "$HOME/.claude"
        # Package caches shared with the host. Only the cache subdirs:
        # ~/go/bin would let the agent plant binaries, and
        # ~/.gradle/gradle.properties can hold credentials. The wrapper
        # below creates them, since Landlock only grants existing paths.
        "$HOME/.npm"
        "$HOME/go/pkg"
        "$HOME/.local/share/pnpm/store"
        "$XDG_RUNTIME_DIR/pnpm-store-operation-locks-1000"
        "$HOME/.gradle/.tmp"
        "$HOME/.gradle/caches"
        "$HOME/.gradle/daemon"
        "$HOME/.gradle/native"
        "$HOME/.gradle/notifications"
        "$HOME/.gradle/wrapper"
      ];
      # Read-only exceptions to the (required, otherwise unconditional)
      # deny_credentials group, which blocks all of ~/.ssh so an agent can
      # never read a private key. This carves out *only*:
      #  - every public key (~/.ssh/*.pub, which covers the commit-signing
      #    key referenced by signingKeyPath in ../git/default.nix) so
      #    `git commit`/`ssh-keygen -Y sign` can embed it in the signature.
      #    Private keys have no .pub suffix, so they never match, stay
      #    unreadable and never enter the sandbox. The glob is expanded once
      #    at sandbox start (Linux), so a .pub created mid-session only
      #    becomes readable after restarting opencode. Goes in `read` since
      #    `read_file` takes no wildcards.
      #  - known_hosts, read-only, so sandboxed ssh/git can verify already
      #    trusted hosts. Only the file present at sandbox start stays
      #    readable (ssh replaces it on rewrite), so github.com and the
      #    GitLab hosts are also pinned system-wide, see
      #    ../../system/common. Deliberately not
      #    writable: a compromised agent
      #    could otherwise plant host keys that stay trusted outside the
      #    sandbox. New hosts must be added from outside opencode.
      # bypass_protection lifts the deny rule for exactly these paths - see
      # "Profile with deny overrides" in `nono profile guide` - it does not
      # grant access by itself, hence the matching read/read_file entries.
      read = [
        "$HOME/.ssh/*.pub"
      ];
      read_file = [
        "$HOME/.ssh/known_hosts"
      ];
      bypass_protection = [
        "$HOME/.ssh/*.pub"
        "$HOME/.ssh/known_hosts"
      ];
      # Connect-only: lets opencode's built-in attention sounds reach
      # PipeWire's pulse-compat socket (desktop popups are terminal escape
      # sequences handled by Ghostty, so no D-Bus access is needed), and
      # lets git/ssh-keygen request a commit signature from GNOME Keyring's
      # ssh-agent (gcr) - the same keyring trust boundary already relied on
      # for rbw auto-unlock (see ../bitwarden). None of these grant bind(),
      # so this cannot be used to stand up a rogue service, and the actual
      # private key material never crosses into the sandbox - only a
      # signature computed by the agent on the other end of the socket.
      unix_socket = [
        "$XDG_RUNTIME_DIR/pulse/native"
        "$XDG_RUNTIME_DIR/gcr/ssh"
      ];
    };
    network.block = false; # LLM provider APIs and MCP servers (GitHub, GitLab, k8s) need it
    session_hooks.before = {
      # Runs host-privileged, before the sandbox is applied - this is
      # deliberately outside the profile's filesystem grants above. It
      # fetches the GitHub MCP server's token and the API keys of the
      # owhug-pc1 llama.cpp and walnuss0815 LiteLLM providers from the
      # Bitwarden vault via rbw (possibly prompting through
      # GNOME pinentry) and hands only the resulting bare values to the
      # sandboxed process as env vars. This means the sandbox itself never
      # needs (and never gets) read access to ~/.cache/rbw - which holds
      # the *decrypted* vault cache - or to the pinentry/D-Bus machinery
      # that unlocking it requires. See ./mcp.nix for the github MCP
      # server and the "owhug-pc1" and "walnuss0815" providers below, which
      # just read these env vars.
      script = "${config.xdg.configHome}/nono/hooks/fetch-tokens.sh";
      timeout_secs = 20;
    };
  };

  # Wraps the real opencode binary so that plain `opencode` invocations
  # always run under the nono sandbox above. Detects an optional
  # ".opencode-sandbox.jsonc"/".json" file in the launch directory and, if
  # present, layers it on top via nono's native --extends mechanism - this
  # is how a specific project can be granted extra paths beyond its own
  # CWD without touching this Nix config.
  sandboxedOpencode = pkgs.writeShellApplication {
    name = "opencode";
    runtimeInputs = [
      pkgs.nono
      pkgs.coreutils
    ];
    meta.mainProgram = "opencode";
    # home-manager derives "is this OpenCode 2" (programs.opencode.cli vs
    # .tui) from the package version, which a bare wrapper does not have.
    derivationArgs.version = pkgs.opencode.version;
    text = ''
      # libpulse mkdir()s $XDG_RUNTIME_DIR/pulse before connecting and Landlock
      # denies it (the profile grants the socket, not its parent dir), so
      # sound playback fails. Naming the socket directly skips that check.
      if [ -z "''${PULSE_SERVER:-}" ] && [ -S "''${XDG_RUNTIME_DIR:-}/pulse/native" ]; then
        export PULSE_SERVER="unix:''${XDG_RUNTIME_DIR}/pulse/native"
      fi

      # libpulse reads its auth cookie from ~/.config/pulse, which the sandbox
      # denies, and warns on every connect. PipeWire ignores the cookie, so
      # point it at a throwaway one in the granted state dir; libpulse creates it.
      export PULSE_COOKIE="''${PULSE_COOKIE:-''${XDG_STATE_HOME:-$HOME/.local/state}/opencode/pulse-cookie}"

      # Shared package caches (see the profile above): Landlock can only grant
      # paths that exist at launch.
      mkdir -p "$HOME"/{.npm,go/pkg,.local/share/pnpm/store} \
        "$HOME"/.gradle/{.tmp,caches,daemon,native,notifications,wrapper} || true
      pnpm_locks="''${XDG_RUNTIME_DIR:-}/pnpm-store-operation-locks-1000"
      [ -d "$pnpm_locks" ] || mkdir -m 700 "$pnpm_locks" || true

      # pnpm can't probe $HOME in the sandbox and would pick another store.
      export pnpm_config_store_dir="''${pnpm_config_store_dir:-$HOME/.local/share/pnpm/store}"

      # ~/.docker is denied (registry logins), but buildx needs a writable
      # config dir. Only public images can be pulled this way.
      export DOCKER_CONFIG="''${XDG_STATE_HOME:-$HOME/.local/state}/opencode/docker"

      # SQLite otherwise falls back to /var/tmp, which the sandbox denies.
      export SQLITE_TMPDIR="''${SQLITE_TMPDIR:-''${TMPDIR:-/tmp}}"

      # The agent can't answer a prompt. SSH_ASKPASS (seahorse) would pop up a
      # GTK dialog that triggers GNOME's "allow inhibiting shortcuts?" popup,
      # so fail fast instead.
      unset SSH_ASKPASS
      export GIT_TERMINAL_PROMPT=0

      # The sandbox can't read the X auth cookie, so OpenTUI's X11 clipboard
      # fallback is refused on copy-on-select and the server's "Authorization
      # required" reply lands in the prompt. Copying goes through OSC 52.
      unset DISPLAY XAUTHORITY

      # Default level for the ponytail plugin (see the plugin list below).
      # Set via env rather than ~/.config/ponytail/config.json, which would
      # need an extra sandbox grant. A pre-set value still wins.
      export PONYTAIL_DEFAULT_MODE="''${PONYTAIL_DEFAULT_MODE:-full}"

      # nono refuses to grant $HOME or its ancestors (Landlock can't enforce the
      # credential denies beneath them), so start in a fixed private dir instead.
      # It must be stable: opencode scopes sessions by directory, so a random dir
      # per launch makes sessions started in ~ unrecoverable. It lives under the
      # already-granted opencode data dir, so no extra sandbox grant is needed.
      workdir_args=()
      case "$PWD" in
        / | "$(dirname "$HOME")" | "$HOME")
          home_workdir="''${XDG_DATA_HOME:-$HOME/.local/share}/opencode/home"
          mkdir -p "$home_workdir"
          workdir_args=(--workdir "$home_workdir")
          ;;
      esac

      extends_args=()
      for f in .opencode-sandbox.jsonc .opencode-sandbox.json; do
        if [ -f "$f" ]; then
          extends_args+=(--extends "$PWD/$f")
          break
        fi
      done
      # nono can't nest: its state dir is denied inside the sandbox. Already
      # sandboxed, so start opencode directly. A stray NONO_CAP_FILE must not
      # skip the sandbox, so also require the kernel flag Landlock needs,
      # which a process can't unset.
      if [ -n "''${NONO_CAP_FILE:-}" ] && [[ $(</proc/self/status) == *$'NoNewPrivs:\t1'* ]]; then
        [ -z "''${home_workdir:-}" ] || cd "$home_workdir"
        exec env LD_LIBRARY_PATH="${pkgs.lib.makeLibraryPath [ pkgs.libpulseaudio ]}" \
          ${pkgs.opencode}/bin/opencode "$@"
      fi

      # opencode's built-in attention sounds go through opentui's audio
      # engine, which dlopen()s libpulse.so.0. nono strips LD_LIBRARY_PATH
      # from the sandboxed environment, so set it inside via env; the nixpkgs
      # opencode wrapper then prefixes its own wayland path.
      exec nono run --profile opencode-nixos "''${workdir_args[@]}" "''${extends_args[@]}" --allow-cwd -- \
        env LD_LIBRARY_PATH="${pkgs.lib.makeLibraryPath [ pkgs.libpulseaudio ]}" \
        ${pkgs.opencode}/bin/opencode "$@"
    '';
  };
in
{
  home.packages = [
    (pkgs.callPackage ../../../pkgs/claude-swap { })
    # For manual profile inspection/debugging: `nono profile show
    # opencode-nixos`, `nono why --path ... --op ...`, etc.
    pkgs.nono
  ];

  programs.opencode = {
    enable = true;
    enableMcpIntegration = true;
    package = sandboxedOpencode;
    extraPackages = [
      pkgs.nodejs_24
    ];

    # Terminal client settings (~/.config/opencode/cli.json; OpenCode 2
    # no longer reads tui.json). Built-in attention: desktop popups are
    # terminal escape sequences shown by Ghostty when the window is
    # unfocused, sounds play through libpulse (see the wrapper above).
    cli = {
      attention = {
        notifications = true;
        sound = true;
      };
      tabs.mode = "off";
      # Off so it doesn't fight the title plugin, which writes the same
      # "OC | <title>" plus a "● " prefix while the session is running.
      terminal.title = false;
      plugins = [ "${./opencode-title}" ];
    };

    settings = {
      # Models per agent: Opus for planning and building (via
      # opencode-claude-auth).
      agents = {
        plan.model = opus;
        build.model = opus;
        # explore gets the git MCP tools directly (no Code Mode); keep it
        # read-only instead of falling through to the global "ask" rules.
        explore.permissions = [
          (tool "deny" "git_*")
          (tool "allow" "git_git_set_working_dir")
          (tool "allow" "git_git_status")
          (tool "allow" "git_git_log")
          (tool "allow" "git_git_show")
          (tool "allow" "git_git_diff")
          (tool "allow" "git_git_blame")
          (tool "allow" "git_git_list_refs")
        ];
        # Used by the dev-build skill, which passes its own (stronger) model
        # to dev-implementer for packages marked risky.
        dev-implementer = {
          description = "Implements one work package of a dev-plan plan, with tests and commits. Used by the dev-build skill.";
          mode = "subagent";
          model = sonnet;
          system = builtins.readFile ./agents/dev-implementer.md;
          permissions = unattended;
        };
        dev-reviewer = {
          description = "Reviews a work package or milestone against its plan without changing anything. Used by the dev-build skill.";
          mode = "subagent";
          model = opus;
          system = builtins.readFile ./agents/dev-reviewer.md;
          permissions = unattended ++ [ (tool "deny" "edit") ];
        };
        dev-tester = {
          description = "Tries out a milestone like a new user who only has the README, without changing anything. Used by the dev-build skill.";
          mode = "subagent";
          model = opus;
          system = builtins.readFile ./agents/dev-tester.md;
          permissions = unattended ++ [ (tool "deny" "edit") ];
        };
        # Used by the usability-review skill. Must not know more than a real
        # user, so it can open only its screenshots and reach only the
        # application (browser script, container, HTTP).
        usability-tester = {
          description = "Plays a user who tries to get one thing done with an application and reports where it was hard. Used by the usability-review skill.";
          mode = "subagent";
          model = sonnet;
          system = builtins.readFile ./agents/usability-tester.md;
          permissions = [
            (tool "deny" "*")
            (rule "allow" "external_directory" "/tmp/opencode/usability-review/*")
            (rule "allow" "read" "/tmp/opencode/usability-review/*/browser/*.png")
            (rule "allow" "shell" "bash */usability-review/scripts/browser.sh do *")
            (rule "allow" "shell" "docker exec ur-*")
            (rule "allow" "shell" "curl *")
          ];
        };
      };

      # Ordered rules, last match wins: each broad rule below comes before
      # the specific exceptions that override it. Approval-workflow layer
      # only; the nono sandbox is the actual boundary.
      permissions = [
        (rule "allow" "external_directory" "/nix/store/**")
        (rule "allow" "read" "/nix/store/**")
        (rule "deny" "edit" "/nix/store/**")

        # Shell access: allow everything without prompting, since the nono
        # sandbox (see the header) is the actual boundary, and hard-deny a
        # few footguns as a tripwire. These are plain pattern matches on
        # the command line and are trivially bypassed (`rm -fr`,
        # `/bin/rm ...`), so they are not a security control. Explicit
        # "deny" rules stay enforced even under `opencode --auto`.
        (rule "allow" "shell" "*")
        # The observability-audit skill's scripts/query.sh runs
        # `kubectl port-forward` internally by design (read-only request
        # allowlist, opt-in test alert); this rule still blocks kubectl
        # typed in the shell.
        (rule "deny" "shell" "kubectl*")
        (rule "deny" "shell" "rm -rf *")
        (rule "deny" "shell" "dd *")
        (rule "deny" "shell" "mkfs*")
        (rule "deny" "shell" "shutdown*")
        (rule "deny" "shell" "reboot*")
        (rule "deny" "shell" "systemctl poweroff*")
        (rule "deny" "shell" "systemctl reboot*")

        # Globally configured MCP servers (programs.mcp.servers in
        # ./mcp.nix, merged into opencode via enableMcpIntegration). MCP
        # tools are namespaced "<server>_<tool>" (our config key, "_",
        # then the tool's own name exactly as the upstream server defines
        # it).
        #
        # Rules of thumb applied per the upstream tool docs:
        #   - read-only lookups                         -> allow
        #   - anything that can return secret/credential
        #     material (k8s Secrets, kubeconfig, etc.)   -> ask
        #   - create/modify/delete operations            -> ask
        # Anything not explicitly listed below (including tools added by
        # a future server version) falls through to that server's "ask"
        # catch-all rather than an unreviewed "allow". Each catch-all is
        # listed before its own specific overrides.

        # mcp-nixos (github:utensils/mcp-nixos): exactly 2 tools, `nix`
        # and `nix_versions`, both pure query/search against public
        # NixOS/nixpkgs metadata APIs. No create/update/delete capability
        # exists in this server at all, so a blanket allow is safe.
        (tool "allow" "nixos_*")

        # kubernetes-mcp-server (github:containers/kubernetes-mcp-server).
        # Only the default "config" + "core" toolsets are enabled here
        # (no --toolsets flag set), so helm/kcp/kiali/kubevirt/netobserv/
        # tekton tools aren't exposed; if any of those get enabled later
        # they fall through to "ask" until reviewed.
        (tool "ask" "kubernetes_*")
        # config toolset - read-only
        (tool "allow" "kubernetes_configuration_contexts_list")
        (tool "allow" "kubernetes_targets_list")
        # configuration_view returns the kubeconfig, which can embed
        # client certs/tokens for cluster auth -> treated like
        # credential material, stays on the "ask" catch-all.
        # core toolset - read-only, typed to Pod/Node/Namespace/Event,
        # cannot return a Secret object
        (tool "allow" "kubernetes_namespaces_list")
        (tool "allow" "kubernetes_projects_list")
        (tool "allow" "kubernetes_events_list")
        (tool "allow" "kubernetes_nodes_stats_summary")
        (tool "allow" "kubernetes_nodes_top")
        (tool "allow" "kubernetes_pods_list")
        (tool "allow" "kubernetes_pods_list_in_namespace")
        (tool "allow" "kubernetes_pods_get")
        (tool "allow" "kubernetes_pods_top")
        # pods_log/nodes_log deliberately stay on the "ask" catch-all:
        # application and node logs routinely contain tokens, connection
        # strings or env dumps, and denied_resources cannot filter log
        # content the way it blocks Secret objects.
        # Generic get/list are safe to allow now: the server-side
        # `denied_resources` config (`--config` in ./mcp.nix) hard-blocks
        # v1 Secret before any handler runs, so these two tools can never
        # return credential material no matter what kind/args the client
        # passes. OpenCode's permission rules only match on tool names, so
        # this is the only place a per-resource-type distinction can be
        # enforced.
        (tool "allow" "kubernetes_resources_get")
        (tool "allow" "kubernetes_resources_list")
        # Lists the kinds a cluster knows, never their contents
        (tool "allow" "kubernetes_api_resources_list")
        # Stays on "ask": pods_log/nodes_log (may leak credentials, see
        # above); pods_delete/pods_exec/pods_run (delete/exec/create);
        # resources_create_or_update, resources_delete, resources_scale
        # (modify/create/delete).

        # @cyanheads/git-mcp-server (github:cyanheads/git-mcp-server), 30
        # tools. The server's own tool names already start with "git_",
        # so namespacing with our "git" server key doubles the prefix
        # (e.g. "git_git_status"); verified against the server's tool
        # list. The "ask" catch-all is the safety net for anything new.
        (tool "ask" "git_*")
        # History & inspection - read-only, never touches the working tree
        (tool "allow" "git_git_status")
        (tool "allow" "git_git_diff")
        (tool "allow" "git_git_log")
        (tool "allow" "git_git_show")
        (tool "allow" "git_git_blame")
        (tool "allow" "git_git_reflog")
        (tool "allow" "git_git_list_refs")
        (tool "allow" "git_git_changelog_analyze")
        # fetch only updates remote-tracking refs, it never touches your
        # current branch/working tree (unlike pull, which merges)
        (tool "allow" "git_git_fetch")
        # pull merges/rebases into the current branch; allowed since the
        # unprompted shell rule can already run `git pull`, and a bad
        # merge/rebase is recoverable via reflog
        (tool "allow" "git_git_pull")
        # clone/init only create new repos: git refuses to clone into a
        # non-empty dir, and init leaves an existing repo's data alone.
        # Both also make the new repo the session's working directory.
        (tool "allow" "git_git_clone")
        (tool "allow" "git_git_init")
        # worktree: add/move/prune are harmless; remove deletes ignored
        # files (e.g. .env) even without force, while other uncommitted
        # changes are captured under a recovery ref first
        (tool "allow" "git_git_worktree")
        # session/context bookkeeping only, no repository mutation
        (tool "allow" "git_git_set_working_dir")
        (tool "allow" "git_git_wrapup_instructions")
        # Stays on "ask": git_add/git_commit (modify); git_clean/git_reset
        # (destructive); git_branch/git_tag/git_remote/git_stash (each
        # bundles create+delete in one tool, and rules match tool names
        # only, not arguments; listing goes through git_list_refs);
        # git_switch/git_restore/git_revert/git_merge/git_rebase/
        # git_cherry_pick (modify); git_push (publish).

        # github-mcp-server (github:github/github-mcp-server). Only the
        # GITHUB_TOOLS allowlist in ./mcp.nix is loaded at all; tools
        # outside it (merge, delete, push, ...) do not exist in the
        # session. Of the loaded ones, read-only lookups are allowed and
        # everything else falls through to the "ask" catch-all.
        (tool "ask" "github_*")
        (tool "allow" "github_actions_list")
        (tool "allow" "github_actions_get")
        (tool "allow" "github_get_job_logs")
        (tool "allow" "github_issue_read")
        (tool "allow" "github_list_issues")
        (tool "allow" "github_search_issues")
        (tool "allow" "github_list_pull_requests")
        (tool "allow" "github_search_pull_requests")
        (tool "allow" "github_pull_request_read")
        (tool "allow" "github_list_commits")
        (tool "allow" "github_get_commit")
        (tool "allow" "github_list_branches")
        (tool "allow" "github_get_me")
        (tool "allow" "github_get_file_contents")
        (tool "allow" "github_search_repositories")
        # Opening and updating pull requests must not stop an unattended
        # dev-build run; merging is not possible with the loaded tools.
        (tool "allow" "github_create_pull_request")
        (tool "allow" "github_update_pull_request")
        # Stays on "ask": actions_run_trigger (re-run/cancel workflows);
        # add_issue_comment, issue_write (publish on GitHub);
        # create_repository, fork_repository (create a repository on
        # GitHub).
      ]
      ++ gitlabRules "gitlab-com"
      ++ gitlabRules "gitlab-ocd";
      # All plugins are pinned to an exact version (npm) or git tag rather
      # than @latest.
      # opencode caches each plugin under a directory keyed by this literal
      # spec string, with its own lockfile inside, so "@latest" does not
      # track anything: it resolves once on first install and then stays
      # frozen, with the resolved version recorded only in ~/.cache. That
      # makes it a per-machine accident - a fresh host, or a cleared cache,
      # resolves against whatever npm serves that day, so hosts can silently
      # end up on different versions. Pinning here keeps them identical and
      # puts the version under review. Bumps come from Renovate (see
      # .github/renovate.json5).
      "plugins" = [
        # 3.x targets OpenCode 2 only (2.2.1 is the last 1.x release).
        # After the first start run /connect, pick Anthropic, then
        # "Import Claude Code subscription".
        "opencode-claude-auth@3.0.1"
        # ponytail ("lazy senior dev" ruleset): appends ~1.3k tokens of
        # rules to the system prompt every turn that push the model to
        # reuse existing code, stdlib and platform features before writing
        # new code, and to keep explanations short. Validation, error
        # handling, security and explicitly requested work are exempt.
        # Levels: lite (build as asked, name the lazier option), full
        # (build the lazy version, state what was skipped), ultra (also
        # challenge the requirement), off. The default comes from
        # PONYTAIL_DEFAULT_MODE in the wrapper above; `/ponytail <level>`
        # overrides it persistently via ~/.config/opencode/.ponytail-active,
        # which lies inside the already-granted opencode config dir.
        "@dietrichgebert/ponytail@5.4.0"
      ];
      "providers" = {
        "anthropic" = {
          # The default 5m expires during pauses, forcing a full cache rewrite
          "settings"."cache"."ttl" = "1h";
        };
        "rpp-ai-proxy" = {
          "package" = "aisdk:@ai-sdk/openai-compatible";
          "name" = "RPP AI Proxy";
          "settings" = {
            "baseURL" = "https://ai-proxy.rpp.gmbh/v1";
          };
          "models" = {
            "Gemini 3.5 Flash" = {
              "name" = "Gemini 3.5 Flash";
            };
            "Gemini 3.5 Flash Lite" = {
              "name" = "Gemini 3.5 Flash Lite";
            };
            "Gemini 3.1 Flash Lite" = {
              "name" = "Gemini 3.1 Flash Lite";
            };
            "gemini-2.5-pro" = {
              "name" = "gemini-2.5-pro";
            };
            "Claude Sonnet 5" = {
              "name" = "Claude Sonnet 5";
            };
            "Claude Opus 4.8" = {
              "name" = "Claude Opus 4.8";
            };
            "Claude Haiku 4.5" = {
              "name" = "Claude Haiku 4.5";
            };
            "Claude Fable 5" = {
              "name" = "Claude Fable 5";
            };
            "Mistral Small" = {
              "name" = "Mistral Small";
            };
            "Mistral Medium" = {
              "name" = "Mistral Medium";
            };
            "Mistral Large" = {
              "name" = "Mistral Large";
            };
            "Devstral 2" = {
              "name" = "Devstral 2";
            };
            "Devstral Small" = {
              "name" = "Devstral Small";
            };
            "Qwen Turbo" = {
              "name" = "Qwen Turbo";
            };
            "Qwen Plus" = {
              "name" = "Qwen Plus";
            };
            "Qwen Max" = {
              "name" = "Qwen Max";
            };
            "Qwen 3 32B" = {
              "name" = "Qwen 3 32B";
            };
          };
        };
        # owhug-pc1's llama.cpp server ("LLM Server" launcher), serving an
        # abliterated (uncensored) Qwen3.8-27B Q8_0 GGUF across both GPUs.
        # See hosts/owhug-pc1/LLM-SETUP.md for the server-side setup. The
        # API key (same value as owhug-pc1's /var/lib/llm/api-key.txt;
        # the env var keeps its old NInfer name) lives in the Bitwarden
        # vault as "owhug-pc1-ninfer-key" and is injected by the nono
        # session hook (fetch-tokens.sh below): a {file:...} reference
        # can't work here, since nono's required deny_credentials group
        # blocks ~/.secrets and similar dirs inside the sandbox. If the
        # vault entry is missing, the env var resolves to "" and only this
        # provider fails (401); opencode itself still starts.
        "owhug-pc1" = {
          "package" = "aisdk:@ai-sdk/openai-compatible";
          "name" = "owhug-pc1";
          "settings" = {
            "baseURL" = "http://owhug-pc1.local:8080/v1";
            "apiKey" = "{env:OWHUG_PC1_NINFER_API_KEY}";
          };
          "models" = {
            "qwen3.8-27b" = {
              "name" = "Qwen3.8-27B abliterated (owhug-pc1, llama.cpp Q8_0)";
              "limit" = {
                # Full native context: each of the server's 2 slots gets
                # 262144 tokens (hosts/owhug-pc1/llm.nix).
                "context" = 262144;
                "output" = 65536;
              };
            };
          };
        };
        # LiteLLM proxy at d7fa1e54.walnuss0815.de, serving the same
        # Qwen3.8-27B model. The API key lives in the Bitwarden vault as
        # "walnuss0815-litellm-key" and is injected as an env var by the
        # nono session hook (fetch-tokens.sh below), for the same reason
        # as the "owhug-pc1" provider above. If the vault entry is
        # missing, the env var resolves to "" and only this provider fails
        # (401); opencode itself still starts.
        "walnuss0815" = {
          "package" = "aisdk:@ai-sdk/openai-compatible";
          "name" = "walnuss0815 (LiteLLM)";
          "settings" = {
            "baseURL" = "https://d7fa1e54.walnuss0815.de/v1";
            "apiKey" = "{env:WALNUSS0815_LITELLM_API_KEY}";
          };
          "models" = {
            "qwen3.8-27b" = {
              "name" = "Qwen3.8-27B";
              "limit" = {
                # Same as the server's --max-context.
                "context" = 245760;
                "output" = 65536;
              };
            };
          };
        };
      };
    };
    skills = {
      code-review = ./skills/code-review.md;
      git-commit = ./skills/git-commit.md;
      security-audit = ./skills/security-audit;
      observability-audit = ./skills/observability-audit;
      usability-review = ./skills/usability-review;
      # Idea -> plan -> unattended build, plus helpers. The model loads them
      # when their description fits; @mention starts them by hand.
      grill-me = ./skills/grill-me;
      dev-plan = ./skills/dev-plan;
      dev-build = ./skills/dev-build;
      dev-debug = ./skills/dev-debug;
      dev-skill = ./skills/dev-skill;
      dev-diagnose = ./skills/dev-diagnose;
    };
    context = ./context.md;
  };

  # Disables OpenCode 2's shared background service (see the comment above
  # nonoProfile): every launch runs a private server inside its own nono
  # sandbox instead of attaching to a detached one that outlives it.
  xdg.configFile."opencode/service.json".text = builtins.toJSON {
    disabled = true;
  };

  # nono sandbox profile + session hook (see the `let` block above for the
  # rationale). Declarative and Nix-managed: nono also supports an
  # interactive "save denied paths to profile" prompt after a run, but
  # accepting that would write outside of this config, so don't - port any
  # genuinely-needed paths it surfaces into nonoProfile above instead.
  xdg.configFile."nono/profiles/opencode-nixos.json".text = builtins.toJSON nonoProfile;

  xdg.configFile."nono/hooks/fetch-tokens.sh" = {
    executable = true;
    text = ''
      #!/bin/sh
      # Runs host-privileged via nono's session_hooks.before (see nonoProfile
      # above), i.e. entirely outside the opencode sandbox. Fetches secrets
      # from the Bitwarden vault (rbw, unlocked via GNOME pinentry if
      # needed) and exports only the resulting bare values into the
      # sandboxed process's environment.
      set -eu

      # Required: ./mcp.nix's github MCP server reads this directly.
      token="$(${pkgs.rbw}/bin/rbw get github-mcp-server)"
      printf 'GITHUB_PERSONAL_ACCESS_TOKEN=%s\n' "$token" >> "$NONO_ENV_FILE"

      # Best-effort: API key for the "owhug-pc1" llama.cpp provider. A missing
      # vault entry only disables that provider instead of blocking startup.
      if ninfer_key="$(${pkgs.rbw}/bin/rbw get owhug-pc1-ninfer-key 2>/dev/null)"; then
        printf 'OWHUG_PC1_NINFER_API_KEY=%s\n' "$ninfer_key" >> "$NONO_ENV_FILE"
      fi

      # Best-effort: API key for the "walnuss0815" LiteLLM provider. Same
      # reasoning as above.
      if litellm_key="$(${pkgs.rbw}/bin/rbw get walnuss0815-litellm-key 2>/dev/null)"; then
        printf 'WALNUSS0815_LITELLM_API_KEY=%s\n' "$litellm_key" >> "$NONO_ENV_FILE"
      fi
    '';
  };
}
