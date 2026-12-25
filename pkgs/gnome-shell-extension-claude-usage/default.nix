{
  lib,
  stdenvNoCC,
  fetchFromGitHub,
  glib,
}:

# https://github.com/dvdstelt/ClaudeCodeUsage
#
# Not (yet) packaged in nixpkgs, even though it's published on
# extensions.gnome.org (https://extensions.gnome.org/extension/10086/). The
# upstream repo has no git tags, so this is pinned to a `main` commit instead
# of a release tag; bump the rev/hash together when updating. The version is
# derived from the rev, because Renovate can only bump the rev itself.
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "gnome-shell-extension-claude-usage";
  version = "0-unstable-${lib.substring 0 7 finalAttrs.src.rev}";

  src = fetchFromGitHub {
    owner = "dvdstelt";
    repo = "ClaudeCodeUsage";
    rev = "b8c8d07ea6f8f3a7c27b65718e87f668bb24e0c6";
    hash = "sha256-ni6C/ZpX4H2O5GaKF6xrKAAcsQ4LsvlqlkJjlKy2Y+U=";
  };

  nativeBuildInputs = [ glib ];

  dontConfigure = true;
  dontBuild = true;

  uuid = "claude-usage@dvdstelt.github.io";

  installPhase = ''
    runHook preInstall

    target=$out/share/gnome-shell/extensions/${finalAttrs.uuid}
    mkdir -p "$target"
    cp -r src/* "$target/"
    glib-compile-schemas "$target/schemas"

    runHook postInstall
  '';

  passthru.extensionUuid = finalAttrs.uuid;

  meta = {
    description = "Shows your Claude subscription tier and live usage limits in the GNOME top bar";
    homepage = "https://github.com/dvdstelt/ClaudeCodeUsage";
    changelog = "https://github.com/dvdstelt/ClaudeCodeUsage/blob/${finalAttrs.src.rev}/CHANGELOG.md";
    license = lib.licenses.gpl2Plus;
    platforms = lib.platforms.linux;
  };
})
