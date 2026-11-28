cask "gamendori" do
  version "1.7"
  sha256 "dd2ff51eb38833d48b794b12a8931ea48ba9f59bef937ff5e9ad633520caaafa"

  url "https://gamendori.com/downloads/Gamendori-#{version}.dmg"
  name "Gamendori"
  desc "Screenshot tool with on-device detection and redaction"
  homepage "https://gamendori.com/"

  # Items with a Sparkle channel are early releases that only opted-in Macs
  # receive, so the cask follows the default channel.
  livecheck do
    url "https://gamendori.com/appcast.xml"
    strategy :sparkle do |items|
      items.find { |item| item.channel.nil? }&.short_version
    end
  end

  auto_updates true
  depends_on macos: :sonoma

  app "Gamendori.app"

  uninstall quit: "com.vishutdhar.gamendori"

  zap trash: [
    "~/Library/Application Support/Gamendori",
    "~/Library/Caches/com.vishutdhar.gamendori",
    "~/Library/HTTPStorages/com.vishutdhar.gamendori",
    "~/Library/Preferences/com.vishutdhar.gamendori.plist",
  ]
end
