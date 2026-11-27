#!/usr/bin/env bash
# Regenerate sources.json with the latest claude-desktop release from the
# official apt repository. The apt Packages index already carries the version,
# filename and SHA256 for every release, so no .deb download is needed.
set -euo pipefail

BASE_URL="https://downloads.claude.ai/claude-desktop/apt/stable"
ARCH="${1:-amd64}"

# Write sources.json into the current directory. Run this from the repo root
# (works both as `./update.sh` and as `nix run .#update`, since the script
# itself lives read-only in the Nix store under the latter).
out="$PWD/sources.json"

packages="$(curl -fsSL "$BASE_URL/dists/stable/main/binary-$ARCH/Packages")"

# Collapse each package stanza into "version filename sha256", then pick the
# highest version with a version-aware sort.
read -r version filename sha256 < <(
  printf '%s\n' "$packages" | awk '
    /^Version: /  { v=$2 }
    /^Filename: / { f=$2 }
    /^SHA256: /   { s=$2 }
    /^[[:space:]]*$/ { if (v != "") print v, f, s; v=f=s="" }
    END           { if (v != "") print v, f, s }
  ' | sort -V | tail -n1
)

if [ -z "${version:-}" ] || [ -z "${filename:-}" ] || [ -z "${sha256:-}" ]; then
  echo "error: could not parse latest release from Packages index" >&2
  exit 1
fi

url="$BASE_URL/$filename"

cat > "$out" <<EOF
{
  "version": "$version",
  "url": "$url",
  "sha256": "$sha256"
}
EOF

echo "Updated $out -> claude-desktop $version"
