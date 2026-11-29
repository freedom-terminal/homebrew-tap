cask "gamendori" do
  version "1.7"
  sha256 "dd2ff51eb38833d48b794b12a8931ea48ba9f59bef937ff5e9ad633520caaafa"

  url "https://gamendori.com/downloads/Gamendori-#{version}.dmg"
  name "Gamendori"
  desc "Screenshot tool with on-device detection and redaction"
  homepage "https://gamendori.com/"

  # Sparkle offers a Mac the highest build among the items it may receive.
  # Items with a Sparkle channel go only to Macs that opt in to early releases,
  # so the cask follows the highest item without one. Homebrew reads an empty
  # channel element as no channel, so it cannot tell such an item apart.
  # Items with no version data are skipped, because Homebrew raises on them,
  # and so are items without a short version, which the download URL needs.
  # Homebrew infers a short version from a title such as "Build 300", so the
  # block cannot tell an inferred short version from a real one. An item counts
  # only when its URL is this cask's download URL for its short version.
  livecheck do
    url "https://gamendori.com/appcast.xml"
    strategy :sparkle do |items|
      download = lambda do |short|
        "https://gamendori.com/downloads/Gamendori-#{short}.dmg"
      end
      items.select { |item| item.channel.nil? && item.bundle_version }
           .select { |item| item.short_version.present? && item.version.present? }
           .select { |item| item.url == download.call(item.short_version) }
           .max_by { |item| Version.new(item.version) }
           &.short_version
    end
  end

  auto_updates true
  depends_on macos: :sonoma

  app "Gamendori.app"

  # The App Store build also installs as Gamendori.app. Stop before Homebrew
  # removes an app there that has an App Store receipt or another bundle id.
  # The check always runs with the literal path, so an app folder whose name
  # looks like a pattern cannot skip it.
  uninstall_preflight_steps do
    run "/bin/sh",
        args: [
          "-c",
          <<~SH,
            [ -e "$1" ] || exit 0
            found="$(/usr/bin/plutil -extract CFBundleIdentifier raw -o - "$1/Contents/Info.plist" 2>/dev/null)"
            if [ -e "$1/Contents/_MASReceipt" ]; then
              reason="it has an App Store receipt"
            elif [ "$found" != "$2" ]; then
              reason="its bundle id is '$found', not $2"
            else
              exit 0
            fi
            echo "Homebrew stopped this uninstall and left $1 in place: $reason." >&2
            echo "See https://github.com/freedom-terminal/homebrew-tap#uninstall" >&2
            exit 1
          SH
          "sh",
          "{{appdir}}/Gamendori.app",
          "com.vishutdhar.gamendori",
        ]
  end

  uninstall quit: "com.vishutdhar.gamendori"

  zap trash: [
    "~/Library/Application Support/Gamendori",
    "~/Library/Caches/com.vishutdhar.gamendori",
    "~/Library/HTTPStorages/com.vishutdhar.gamendori",
    "~/Library/Preferences/com.vishutdhar.gamendori.plist",
  ]
end
