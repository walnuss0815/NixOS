# Local LLM: llama.cpp serving an abliterated Qwen3.8-27B (Q8_0 GGUF),
# split across both RTX 5090s, started from the "LLM Server" GNOME
# launcher. The model file and API key are placed by hand; see
# ./LLM-SETUP.md.
{
  lib,
  pkgs,
  ...
}:

let
  # NCCL gives -sm tensor its fast GPU all-reduce; nixpkgs doesn't link it.
  llamaCpp = (pkgs.llama-cpp.override { cudaSupport = true; }).overrideAttrs (old: {
    buildInputs = old.buildInputs ++ [ pkgs.cudaPackages.nccl ];
  });

  # Every session gets the full native context: -c is split per slot.
  # Measured on owhug-pc1 (llama.cpp v0.8.0, CUDA 13.4).
  settingsFor = parallel: {
    host = "0.0.0.0";
    port = 8080;
    model = "/var/lib/llm/models/Huihui-Qwen3.8-27B-abliterated-Q8_0.gguf";
    alias = "qwen3.8-27b";
    # Vision encoder; on GPU1, which has more VRAM headroom than GPU0
    # (desktop).
    mmproj = "/var/lib/llm/models/mmproj-model-bf16.gguf";
    mmproj-device = "CUDA1";
    api-key-file = "/var/lib/llm/api-key.txt";
    # tensor vs layer: perplexity 3.7166 vs 3.7162 at q8_0 KV
    split-mode = "tensor";
    n-gpu-layers = 999;
    flash-attn = "on";
    inherit parallel;
    ctx-size = parallel * 262144;
    cache-type-k = "q8_0";
    cache-type-v = "q8_0";
    # MTP: 77.6 -> 168.9 tok/s, ~74% draft acceptance
    spec-type = "draft-mtp";
    spec-draft-n-max = 3;
    # Halves the draft model's per-session KV cache (~0.5 GiB saved).
    spec-draft-type-k = "q8_0";
    spec-draft-type-v = "q8_0";
    # Host-RAM prompt cache (default 8 GiB). qwen35 is hybrid, so a
    # conversation evicted from its slot can only resume from here; at
    # 8 GiB opencode subagents (>2 sessions) re-prefilled 60-110k tokens
    # per turn. 48 of 93 GiB RAM.
    cache-ram = 49152;
    jinja = true;
    # Qwen3.8 thinking-mode sampling preset
    temp = 1.0;
    top-p = 0.95;
    top-k = 20;
  };

  # Same "--option value" rendering as the services.llama-cpp module.
  toArgs = lib.cli.toCommandLineShell (optionName: {
    option = "--${optionName}";
    sep = null;
    explicitBool = false;
  });

  # Runs in the foreground: closing the terminal stops the server. The
  # inhibitor keeps GNOME's idle suspend from cutting off LAN clients.
  launcher = pkgs.writeShellApplication {
    name = "llm-server";
    text = ''
      exec systemd-inhibit --what=sleep:idle --who=llm-server --why="LLM server running" \
        ${lib.getExe' llamaCpp "llama-server"} ${toArgs (settingsFor 2)}
    '';
  };
in
{
  # Build CUDA code only for the RTX 5090.
  nixpkgs.config.cudaCapabilities = [ "12.0" ];

  environment.systemPackages = [
    llamaCpp
    launcher
    (pkgs.makeDesktopItem {
      name = "llm-server";
      desktopName = "LLM Server";
      exec = "llm-server";
      terminal = true;
    })
  ];

  # The key is readable only via the llm group (alexander is a member).
  users.groups.llm = { };
  systemd.tmpfiles.rules = [
    "d /var/lib/llm 0755 root root -"
    "d /var/lib/llm/models 0755 root root -"
  ];

  networking.firewall.allowedTCPPorts = [ 8080 ];
}
