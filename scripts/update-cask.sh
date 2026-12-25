#!/bin/bash
# Writes the Homebrew cask for a release: scripts/update-cask.sh 1.2.3 <sha256 of the zip>
set -euo pipefail
cd "$(dirname "$0")/.."

version="${1:-}"
sha256="${2:-}"
if ! [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$sha256" =~ ^[0-9a-f]{64}$ ]]; then
    echo "usage: scripts/update-cask.sh 1.2.3 <sha256>" >&2
    exit 64
fi

# GitHub Actions sets this, so the links stay right if the repository is renamed.
repository="${GITHUB_REPOSITORY:-MahbodHastam/BudsBar}"

mkdir -p Casks
cat > Casks/buds-bar.rb <<CASK
# Written by scripts/update-cask.sh when a version is released.
cask "buds-bar" do
  version "$version"
  sha256 "$sha256"

  url "https://github.com/$repository/releases/download/v#{version}/Buds-Bar-#{version}.zip"
  name "Buds Bar"
  desc "Menu bar controls for CMF Buds 2 Plus earbuds"
  homepage "https://github.com/$repository"

  depends_on macos: :sonoma

  app "Buds Bar.app"

  uninstall quit: "local.budsbar"

  zap trash: [
    "~/Library/Preferences/local.budsbar.plist",
    "~/Library/Preferences/local.cmfbudsbar.plist",
  ]

  caveats <<~EOS
    Buds Bar is not notarized by Apple, so macOS blocks it the first time.
    If you trust it, open System Settings > Privacy & Security and click Open Anyway.
  EOS
end
CASK
echo "Wrote Casks/buds-bar.rb for $version"
