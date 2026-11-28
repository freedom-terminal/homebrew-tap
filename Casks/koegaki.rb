cask "koegaki" do
  version "1.13.11"
  sha256 "81a21d9f0b231d75946dcff001364545939df60cba81949408f7472ec4b29786"

  url "https://github.com/vishutdhar/koegaki-releases/releases/download/v#{version}/Koegaki-#{version}.dmg"
  name "Koegaki"
  desc "On-device dictation that turns speech into text in any app"
  homepage "https://koegaki.com/"

  # Items with a Sparkle channel are early releases that only opted-in Macs
  # receive, so the cask follows the default channel.
  livecheck do
    url "https://koegaki.com/appcast.xml"
    strategy :sparkle do |items|
      items.find { |item| item.channel.nil? }&.short_version
    end
  end

  auto_updates true
  depends_on macos: :sonoma

  app "KoegakiMac.app"

  uninstall quit:       "com.vishutdhar.koegaki.mac",
            login_item: "KoegakiMac"

  zap trash: [
    "~/Library/Application Support/com.vishutdhar.koegaki.mac",
    "~/Library/Application Support/Koegaki",
    "~/Library/Caches/com.vishutdhar.koegaki.mac",
    "~/Library/HTTPStorages/com.vishutdhar.koegaki.mac",
    "~/Library/Preferences/com.vishutdhar.koegaki.mac.plist",
    "~/Library/WebKit/com.vishutdhar.koegaki.mac",
  ]
end
