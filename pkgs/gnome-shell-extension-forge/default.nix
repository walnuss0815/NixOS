{
  lib,
  stdenvNoCC,
  fetchurl,
  unzip,
}:

# https://github.com/jcrussell/forge
#
# The Claude-maintained fork of Forge, linked from the upstream
# (forge-ext/forge) README while upstream looks for a new maintainer. It ships
# under its own UUID, so it is not a drop-in for nixpkgs' gnomeExtensions.forge.
# Its Makefile build needs git history and python3, so this installs the
# prebuilt release zip (schemas already compiled) instead. Bump version and
# hash together when updating.
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "gnome-shell-extension-forge";
  version = "2026.12.0";

  src = fetchurl {
    url = "https://github.com/jcrussell/forge/releases/download/v${finalAttrs.version}/forge%40jcrussell.github.io.zip";
    hash = "sha256-H+FgOPHC5vcdK/5ftvkQBnFnr/KyB6gOcgfSmEm3Of8=";
  };

  nativeBuildInputs = [ unzip ];

  # The zip has no top-level directory.
  unpackCmd = "unzip -q $curSrc -d source";
  sourceRoot = "source";
  dontConfigure = true;
  dontBuild = true;

  uuid = "forge@jcrussell.github.io";

  installPhase = ''
    runHook preInstall

    target=$out/share/gnome-shell/extensions/${finalAttrs.uuid}
    mkdir -p "$target"
    cp -r ./* "$target/"

    runHook postInstall
  '';

  passthru.extensionUuid = finalAttrs.uuid;

  meta = {
    description = "Tiling and window manager for GNOME (Claude-maintained fork)";
    homepage = "https://github.com/jcrussell/forge";
    changelog = "https://github.com/jcrussell/forge/releases/tag/v${finalAttrs.version}";
    license = lib.licenses.gpl3Only;
    platforms = lib.platforms.linux;
  };
})
