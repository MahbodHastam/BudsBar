# Written by scripts/update-cask.sh when a version is released.
cask "cmf-buds-bar" do
  version "1.0.0"
  sha256 "2cb0c34e7555bcae0167134b5bc958bcbea04e88f18ca506ab7d20e36cd5def1"

  url "https://github.com/MahbodHastam/CMFBudsBar/releases/download/v#{version}/CMF-Buds-Bar-#{version}.zip"
  name "CMF Buds Bar"
  desc "Menu bar controls for CMF Buds 2 Plus earbuds"
  homepage "https://github.com/MahbodHastam/CMFBudsBar"

  depends_on macos: :sonoma

  app "CMF Buds Bar.app"

  uninstall quit: "local.cmfbudsbar"

  zap trash: "~/Library/Preferences/local.cmfbudsbar.plist"

  caveats <<~EOS
    CMF Buds Bar is not notarized by Apple, so macOS blocks it the first time.
    If you trust it, open System Settings > Privacy & Security and click Open Anyway.
  EOS
end
