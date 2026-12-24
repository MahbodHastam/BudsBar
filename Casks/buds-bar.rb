# Written by scripts/update-cask.sh when a version is released.
cask "buds-bar" do
  version "1.1.1"
  sha256 "667ae61a36a3b691e47290e805f512634c7fcd41a22d8329bb44cd1e57233030"

  url "https://github.com/MahbodHastam/BudsBar/releases/download/v#{version}/Buds-Bar-#{version}.zip"
  name "Buds Bar"
  desc "Menu bar controls for CMF Buds 2 Plus earbuds"
  homepage "https://github.com/MahbodHastam/BudsBar"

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
