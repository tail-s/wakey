cask "wakey" do
  version "0.1.0"
  sha256 "200d18482234c13795ebe3418c11e83b43e1511f06f82db335cf12e30fec4d48"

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
