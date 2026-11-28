cask "koegaki" do
  version "1.13.11"
  sha256 "81a21d9f0b231d75946dcff001364545939df60cba81949408f7472ec4b29786"

  url "https://github.com/vishutdhar/koegaki-releases/releases/download/v#{version}/Koegaki-#{version}.dmg"
  name "Koegaki"
  desc "On-device dictation that turns speech into text in any app"
  homepage "https://koegaki.com/"

  # Sparkle offers a Mac the highest build among the items it may receive.
  # Items with a Sparkle channel go only to Macs that opt in to early releases,
  # so the cask follows the highest item without one. Homebrew reads an empty
  # channel element as no channel, so it cannot tell such an item apart.
  livecheck do
    url "https://koegaki.com/appcast.xml"
    strategy :sparkle do |items|
      items.select { |item| item.channel.nil? && item.version.present? }
           .max_by { |item| Version.new(item.version) }
           &.short_version
    end
  end

  auto_updates true
  depends_on macos: :sonoma

  app "KoegakiMac.app"

  # The App Store build has its own id, com.vishutdhar.koegaki.mac.appstore.
  # Stop before Homebrew removes an app at this path that has an App Store
  # receipt or another bundle id.
  uninstall_preflight_steps do
    if_path_exists "KoegakiMac.app", base: :appdir do
      run "/bin/sh",
          args: [
            "-c",
            <<~SH,
              found="$(/usr/bin/plutil -extract CFBundleIdentifier raw -o - "$1/Contents/Info.plist" 2>/dev/null)"
              if [ -e "$1/Contents/_MASReceipt" ]; then
                reason="it has an App Store receipt"
              elif [ "$found" != "$2" ]; then
                reason="its bundle id is '$found', not $2"
              else
                exit 0
              fi
              echo "Homebrew did not install $1: $reason. Homebrew left it in place." >&2
              echo "To remove only the Homebrew record, move that app out of its folder, run brew uninstall again, then move it back." >&2
              exit 1
            SH
            "sh",
            "{{appdir}}/KoegakiMac.app",
            "com.vishutdhar.koegaki.mac",
          ]
    end
  end

  uninstall quit: "com.vishutdhar.koegaki.mac"

  zap trash: [
    "~/Library/Application Support/com.vishutdhar.koegaki.mac",
    "~/Library/Application Support/Koegaki",
    "~/Library/Caches/com.vishutdhar.koegaki.mac",
    "~/Library/HTTPStorages/com.vishutdhar.koegaki.mac",
    "~/Library/Preferences/com.vishutdhar.koegaki.mac.plist",
    "~/Library/WebKit/com.vishutdhar.koegaki.mac",
  ]
end
