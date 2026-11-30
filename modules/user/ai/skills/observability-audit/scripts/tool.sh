#!/usr/bin/env bash
# Print the path of a usable binary for the observability-audit skill.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: bash tool.sh <name>

Print the absolute path of a usable <name> binary on stdout.
Order: PATH, Nix (nixpkgs). Nothing is downloaded or installed system-wide.

Names: kubectl pint promtool amtool mimirtool jq yq helm kustomize jsonnet
       vendir

Exit codes: 0 found, 1 not available (reason on stderr), 2 unknown name.
Example: "$(bash tool.sh promtool)" --version
EOF
}

die() {
  echo "tool.sh: $*" >&2
  exit 1
}

[ $# -eq 1 ] || { usage >&2; exit 2; }
name=$1
case $name in
  -h | --help) usage; exit 0 ;;
  pint | jq | kustomize | vendir) attr=$name ;;
  # Multi-output packages: the first output printed is not the one with bin/.
  kubectl) attr='kubectl^out' ;;
  promtool) attr='prometheus^cli' ;;
  amtool) attr=prometheus-alertmanager ;;
  mimirtool) attr=mimir ;;
  yq) attr=yq-go ;;
  helm) attr=kubernetes-helm ;;
  jsonnet) attr=go-jsonnet ;;
  *) echo "tool.sh: unknown name '$name'" >&2; usage >&2; exit 2 ;;
esac

if path=$(command -v "$name"); then
  echo "$path"
  exit 0
fi

command -v nix >/dev/null || die "$name not on PATH and nix not available"
out=$(nix --extra-experimental-features 'nix-command flakes' build --no-link --print-out-paths "nixpkgs#$attr" 2>/dev/null) ||
  die "$name not on PATH and 'nix build nixpkgs#$attr' failed"
[ -x "${out%%$'\n'*}/bin/$name" ] || die "nixpkgs#$attr has no bin/$name"
echo "${out%%$'\n'*}/bin/$name"
