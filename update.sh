#!/usr/bin/env bash
# Refresh sources.json to the newest claude-desktop in Anthropic's APT repo.
#
# The repo's Packages index already publishes a SHA256 for every .deb, so this
# never has to download the ~160 MB payloads — it just reads the index.
set -euo pipefail

repo="https://downloads.claude.ai/claude-desktop/apt/stable"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

declare -A deb_arch=(
  [x86_64-linux]=amd64
  [aarch64-linux]=arm64
)

# Find the newest version present in every architecture's index, so the two
# systems never drift apart mid-rollout.
versions=""
for system in "${!deb_arch[@]}"; do
  arch="${deb_arch[$system]}"
  index="$(curl -fsSL "$repo/dists/stable/main/binary-$arch/Packages")"
  printf '%s' "$index" >"${TMPDIR:-/tmp}/claude-desktop-packages-$arch"
  # Lexical sort here: `comm` needs its inputs ordered the same way it compares.
  # The version-aware sort happens once, below, when picking the maximum.
  arch_versions="$(printf '%s\n' "$index" | awk '/^Version: /{print $2}' | sort -u)"
  if [[ -z $versions ]]; then
    versions="$arch_versions"
  else
    versions="$(comm -12 <(printf '%s\n' "$versions") <(printf '%s\n' "$arch_versions"))"
  fi
done

version="$(printf '%s\n' "$versions" | sort -V | tail -n1)"
[[ -n $version ]] || {
  echo "no version common to all architectures" >&2
  exit 1
}
echo "latest: $version" >&2

entries=()
for system in "${!deb_arch[@]}"; do
  arch="${deb_arch[$system]}"

  # Pull the stanza for this exact version and read its Filename/SHA256.
  read -r filename sha256 < <(
    awk -v RS='' -v want="Version: $version" '
      index($0, want "\n") == 1 || index($0, "\n" want "\n") { print }
    ' "${TMPDIR:-/tmp}/claude-desktop-packages-$arch" |
      awk '/^Filename: /{f=$2} /^SHA256: /{s=$2} END{print f, s}'
  )

  [[ -n $filename && -n $sha256 ]] || {
    echo "missing Filename/SHA256 for $arch $version" >&2
    exit 1
  }

  hash="$(nix hash convert --hash-algo sha256 --to sri "$sha256")"
  entries+=("$(
    jq -n --arg s "$system" --arg a "$arch" --arg u "$repo/$filename" --arg h "$hash" \
      '{($s): {debArch: $a, url: $u, hash: $h}}'
  )")
done

printf '%s\n' "${entries[@]}" |
  jq -s --arg v "$version" '{version: $v, systems: add}' >"$here/sources.json.new"
mv "$here/sources.json.new" "$here/sources.json"

echo "wrote $here/sources.json" >&2
