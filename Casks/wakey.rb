cask "wakey" do
  version "0.3.0"
  sha256 "3d0df54f079636de38cd72202a79b345a8e1b351fb8d08346a78fd67b8f311bf"

  url "https://github.com/tail-s/wakey/releases/download/v#{version}/Wakey-#{version}.dmg"
  name "Wakey"
  desc "Menu bar app that prevents sleep while AI agents work"
  homepage "https://github.com/tail-s/wakey"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: :ventura

  app "Wakey.app"

  uninstall quit: "app.wakey.Wakey"

  zap trash: "~/Library/Preferences/app.wakey.Wakey.plist"
end
