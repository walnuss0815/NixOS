#!/usr/bin/env bash
# Recomputes the Nix fetch hash for a pkgs/<name>/default.nix after its
# `version` has been bumped (e.g. by a Renovate PR) and rewrites the
# `hash = "...";` line in place. For packages with an `npmDepsHash`
# (git-mcp-server) it also regenerates the vendored package.json and
# package-lock.json from the release tarball and updates that hash, so a
# new version never runs with the old version's dependencies.
#
# Supports the fetcher shapes used under pkgs/:
#   - fetchurl from registry.npmjs.org: the new hash is read straight from
#     the npm registry's own `dist.integrity` field, no build required.
#   - fetchurl from anywhere else: the file is downloaded and hashed with
#     `nix store prefetch-file`.
#   - fetchFromGitHub: the new hash is computed with `nix flake prefetch`
#     on a `github:owner/repo/<tag or rev>` ref. GitHub's source-archive hashing
#     isn't exposed via a simple API, and fetchFromGitHub's hash is a NAR
#     hash of the unpacked tree, so it has to go through Nix's own
#     fetcher to match bit-for-bit. (nix-prefetch-github would also work,
#     but it evaluates `import <nixpkgs>` under the hood and so needs a
#     NIX_PATH, which install-nix-action doesn't set up on CI.)
#
# Usage: fix-pkg-hash.sh pkgs/<name>/default.nix
set -euo pipefail

file="$1"

version=$(grep -oP '^\s*version = "\K[^"]+' "$file" | head -1)
old_hash=$(grep -oP '^\s*hash = "\K[^"]+' "$file" | head -1)

if [ -z "$version" ] || [ -z "$old_hash" ]; then
  echo "::error file=$file::could not find version/hash fields" >&2
  exit 1
fi

echo "== $file: version=$version current hash=$old_hash"

new_hash=""

if grep -q 'fetchFromGitHub' "$file"; then
  owner=$(grep -oP '^\s*owner = "\K[^"]+' "$file" | head -1)
  repo=$(grep -oP '^\s*repo = "\K[^"]+' "$file" | head -1)
  ref_template=$(grep -oP '^\s*(tag|rev) = "\K[^"]+' "$file" | head -1)
  ref=${ref_template//\$\{version\}/$version}

  echo "Prefetching github:$owner/$repo/$ref"
  # The github: fetcher resolves the ref via the GitHub API and then
  # downloads a source tarball; both are occasionally flaky on shared CI
  # runner IPs (rate limiting, transient network errors), so retry a few
  # times before giving up. stderr is captured to a temp file and only
  # printed when an attempt fails, so a clean run stays quiet.
  attempt=0
  max_attempts=3
  err_log=$(mktemp)
  trap 'rm -f "$err_log"' EXIT
  until new_hash=$(nix flake prefetch --json "github:$owner/$repo/$ref" 2>"$err_log" | jq -r '.hash'); do
    attempt=$((attempt + 1))
    if [ "$attempt" -ge "$max_attempts" ]; then
      echo "::error file=$file::nix flake prefetch failed after $attempt attempts" >&2
      cat "$err_log" >&2
      exit 1
    fi
    sleep_for=$((attempt * 5))
    echo "nix flake prefetch attempt $attempt failed, retrying in ${sleep_for}s..." >&2
    cat "$err_log" >&2
    sleep "$sleep_for"
  done
elif grep -q 'fetchurl' "$file"; then
  url_template=$(grep -oP '^\s*url = "\K[^"]+' "$file" | head -1)
  url=${url_template//\$\{finalAttrs.version\}/$version}
  url=${url//\$\{version\}/$version}

  if [[ "$url" == https://registry.npmjs.org/* ]]; then
    # Greedy capture: package names can contain "/" (scoped packages like
    # "@cyanheads/git-mcp-server"), but never contain the "/-/" tarball
    # path separator npm inserts before the filename, so greedy matching
    # up to the last "/-/" in the URL is what we want here.
    pkg=$(sed -E 's#https://registry.npmjs.org/(.*)/-/.*#\1#' <<<"$url")
    echo "Fetching npm registry metadata for $pkg@$version"
    new_hash=$(curl -sfL "https://registry.npmjs.org/$pkg/$version" | jq -r '.dist.integrity')
  else
    echo "Prefetching $url"
    # An explicit --name, because a store path name cannot contain
    # characters such as the "%40" in the forge release URL.
    new_hash=$(nix store prefetch-file --json --name source "$url" | jq -r '.hash')
  fi
else
  echo "::error file=$file::unrecognised fetcher (expected fetchFromGitHub or fetchurl)" >&2
  exit 1
fi

if [ -z "$new_hash" ] || [ "$new_hash" = "null" ]; then
  echo "::error file=$file::failed to compute new hash for version $version" >&2
  exit 1
fi

if [ "$new_hash" = "$old_hash" ]; then
  echo "Hash already up to date."
else
  sed -i "s|hash = \"$old_hash\"|hash = \"$new_hash\"|" "$file"
  echo "Updated $file: $old_hash -> $new_hash"
fi

if grep -q 'npmDepsHash' "$file"; then
  dir=$(dirname "$file")
  tmp=$(mktemp -d)
  trap 'rm -r "$tmp"' EXIT

  echo "Regenerating $dir/package.json and package-lock.json"
  curl -sfL "$url" -o "$tmp/source.tgz"
  # devDependencies and scripts are only needed to develop the package, and
  # `scripts.prepare` would fail in the Nix build.
  tar -xzOf "$tmp/source.tgz" package/package.json | jq 'del(.devDependencies, .scripts)' >"$tmp/package.json"
  npm install --prefix "$tmp" --package-lock-only --ignore-scripts --no-audit --no-fund

  deps_hash=$(nix run --inputs-from "$PWD" nixpkgs#prefetch-npm-deps -- "$tmp/package-lock.json")
  if [[ "$deps_hash" != sha256-* ]]; then
    echo "::error file=$file::failed to compute npmDepsHash for version $version" >&2
    exit 1
  fi

  cp "$tmp/package.json" "$tmp/package-lock.json" "$dir/"
  sed -i "s|npmDepsHash = \"[^\"]*\"|npmDepsHash = \"$deps_hash\"|" "$file"
  echo "Updated $file: npmDepsHash -> $deps_hash"
fi
