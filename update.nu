#!/usr/bin/env nu
# Regenerate sources.json with the latest claude-desktop release from the
# official apt repository. The apt Packages index already carries the version,
# filename and SHA256 for every release, so no .deb download is needed.
#
# Writes sources.json into the current directory. Run this from the repo root
# (works both as `./update.nu` and as `nix run .#update`, since the script
# itself lives read-only in the Nix store under the latter).

def main [arch: string = "amd64"] {
  let base_url = "https://downloads.claude.ai/claude-desktop/apt/stable"
  let out = ($env.PWD | path join "sources.json")

  let packages = (http get $"($base_url)/dists/stable/main/binary-($arch)/Packages" | decode utf-8)

  # Split the index into package stanzas, pull the three fields we need from
  # each, then pick the highest version with a natural (version-aware) sort.
  let latest = (
    $packages
    | split row "\n\n"
    | where ($it | str trim | is-not-empty)
    | each {|stanza| {
        version: ($stanza | parse --regex '(?m)^Version: (?<x>.+?)\s*$' | get x.0?)
        filename: ($stanza | parse --regex '(?m)^Filename: (?<x>.+?)\s*$' | get x.0?)
        sha256: ($stanza | parse --regex '(?m)^SHA256: (?<x>.+?)\s*$' | get x.0?)
      }}
    | where {|r| ($r.version | is-not-empty) and ($r.filename | is-not-empty) and ($r.sha256 | is-not-empty)}
    | sort-by version --natural
    | last
  )

  if ($latest | is-empty) {
    error make {msg: "could not parse latest release from Packages index"}
  }

  {
    version: $latest.version
    url: $"($base_url)/($latest.filename)"
    sha256: $latest.sha256
  }
  | to json
  | save --force $out

  print $"Updated ($out) -> claude-desktop ($latest.version)"
}
