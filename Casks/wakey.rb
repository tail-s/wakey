cask "wakey" do
  version "0.2.0"
  sha256 "d6d0dcb8f6af90185d9a194bb03081d26e3bbc7f723107e3f02004498bd778d9"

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
