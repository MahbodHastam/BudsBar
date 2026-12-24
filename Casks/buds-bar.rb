# Written by scripts/update-cask.sh when a version is released.
cask "buds-bar" do
  version "1.1.0"
  sha256 "866e4ff802a673be54d6d9a60c23df4e04e42e7f36a5601c32b9b1888cca86fc"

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
