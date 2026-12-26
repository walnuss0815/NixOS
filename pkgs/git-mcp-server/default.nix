{
  lib,
  buildNpmPackage,
  fetchurl,
}:

# https://github.com/cyanheads/git-mcp-server
#
# Not (yet) packaged in nixpkgs. Upstream builds its published dist/index.js
# with bun (bun.lock, not npm's package-lock.json format) and doesn't ship a
# package-lock.json in the npm tarball, so buildNpmPackage can't vendor its
# runtime dependencies out of the box.
#
# ./package.json and ./package-lock.json are vendored: the published
# package.json without its "devDependencies" and "scripts" fields (only
# needed for development), and a package-lock.json generated from it. This makes
# npmDepsHash reproducible without a bun toolchain, and offline/pinned by
# Nix instead of fetched at MCP-server-startup time via
# `npx @cyanheads/git-mcp-server@<version>`.
#
# After changing the version, run .github/scripts/fix-pkg-hash.sh on this
# file. It regenerates both files and updates hash and npmDepsHash; Renovate
# PRs do this on their own.
buildNpmPackage rec {
  pname = "git-mcp-server";
  version = "3.0.5";

  src = fetchurl {
    url = "https://registry.npmjs.org/@cyanheads/git-mcp-server/-/git-mcp-server-${version}.tgz";
    hash = "sha512-cZa3dLdAI2iiQ0J9sZ1Yi1VHML3EDTWZbKSel+17kDGlu8gC5UfBlIEjSzxGh70RvkF5cWLGbta4F7qVlptNNw==";
  };

  postPatch = ''
    cp ${./package.json} package.json
    cp ${./package-lock.json} package-lock.json
  '';

  npmDepsHash = "sha256-wYKlsEOiRU778JZWFXbqbYRhfrpPj9ENTCdkaR7nvpU=";

  # dist/index.js is already built and published as-is; only the runtime
  # deps need vendoring, there's nothing left to build.
  dontNpmBuild = true;

  meta = {
    description = "Secure, scalable Git MCP server enabling AI agents to perform Git version-control operations via STDIO/HTTP";
    homepage = "https://github.com/cyanheads/git-mcp-server";
    changelog = "https://github.com/cyanheads/git-mcp-server/releases/tag/v${version}";
    license = lib.licenses.asl20;
    mainProgram = "git-mcp-server";
    platforms = lib.platforms.unix;
  };
}
