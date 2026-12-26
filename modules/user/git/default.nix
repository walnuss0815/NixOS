{
  pkgs,
  lib,
  config,
  ...
}:
let
  name = "Alexander Weidemann";
  email = "walnuss0815@gmail.com";
  signingKeys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIP9agMLuqQcDPEzPnTTT48UYrsqgyvW3VtfG8JQW3wr2"
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILiJPICLeqhAWEuoM9d+IUvM7uDk4kLmgQwowRuybKDn"
  ];
  signingKeyPath = "${config.home.homeDirectory}/.ssh/id_ed25519.pub";
  allowedSignersFile = "${config.home.homeDirectory}/.config/git/allowed_signers";
in
{
  home.packages = with pkgs; [
    ghq
  ];
  home.file.".config/git/allowed_signers".text = lib.concatMapStrings (
    key: "${email} ${key}\n"
  ) signingKeys;
  programs.git = {
    enable = true;
    settings = {
      ghq = {
        root = "~/Projects";
      };
      user = {
        inherit name;
        inherit email;
        signingkey = signingKeyPath;
      };
      gpg.format = "ssh";
      gpg.ssh.allowedSignersFile = allowedSignersFile;
      commit.gpgsign = true;
      # Annotated tags only; gpgSign would turn lightweight tags into annotated ones
      tag.forceSignAnnotated = true;
      lfs.enable = true;
      alias = {
        co = "checkout";
        br = "branch";
        ci = "commit";
        st = "status";
        unstage = "reset HEAD --";
        up = "fetch --prune --all";
        graph = "log --oneline --graph --decorate";
        fpush = "push --force-with-lease";
        mr = "push --push-option=merge_request.create --push-option=merge_request.draft";
        wip = "commit --message='WIP'";
        track = "add --intent-to-add";
        tow = "pull --recurse-submodules=on-demand";
        irb = "rebase --interactive --autosquash";
        repo = "remote --verbose";
        fuck = "commit --fixup";
        pfuck = "commit --patch --fixup";
        fix = "commit --amend --no-edit";
        pfix = "commit --amend --no-edit --patch";
        hash = "rev-parse HEAD";
        sub = "submodule";
        edit = "commit --amend --only";
        cf = "diff-tree --no-commit-id --name-only";
        cfr = "cf -r";
        asq = "rebase --autosquash";
        cb = "rev-parse --abbrev-ref HEAD";
      };
      core.eol = "lf";
      core.autocrlf = false;
      merge.ff = "only";
      pull.ff = "only";
      push.autoSetupRemote = true;
      init.defaultBranch = "main";
      credential.helper = [ "cache --timeout 21600" ];
    };
  };
  programs.git-credential-oauth = {
    enable = true;
    # shortcut: pinned for GHSA-vcv3-8jrf-g6v3, drop once nixpkgs has >= 0.18.2
    package = pkgs.git-credential-oauth.overrideAttrs {
      version = "0.18.2";
      src = pkgs.fetchFromGitHub {
        owner = "hickford";
        repo = "git-credential-oauth";
        rev = "v0.18.2";
        hash = "sha256-f7epctqXqtY2qaEBGOjwUhblDDugk56NLDTTTzyZy90=";
      };
    };
  };
}
