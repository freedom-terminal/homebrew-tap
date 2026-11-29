# typed: strict
# frozen_string_literal: true

require "livecheck/strategy"
require "tmpdir"

# Checks every cask in a tap against the rules in docs/spec.md:
#
# - Rule 9: the livecheck block reports the highest complete default-channel
#   item. Each cask's own block runs on appcast fixtures that each set a trap.
# - Rule 6: every uninstall and zap entry is an exact string. It may hold no
#   glob character, because Homebrew expands `*` in bundle ids and globs every
#   trash path, and it may not match a path that contains `.appstore`, because
#   an App Store build id such as `com.vishutdhar.koegaki.mac.appstore` begins
#   with the direct build id. No zap may name a shared folder, and no entry may
#   remove a login item by name.
# - Rule 10: the uninstall guard stops before Homebrew removes an app that has
#   an App Store receipt or another bundle id, in any app folder, including one
#   whose name holds glob characters. It runs through Homebrew's own
#   install-steps runner against fake app folders; nothing is installed.
# - Rule 3: the cask URL equals the enclosure URL of the appcast item its
#   livecheck block selects. Generated feeds test the check itself. With
#   `--online` it runs on the live feeds: for the casks named in `--changed`
#   every problem fails, and for the other casks a problem is logged.
#
# Usage: brew ruby -- tests/cask_rules_test.rb <user>/<tap> [--online] [--changed=<token>,<token>]
class CaskRulesTest
  # Each cask's app bundle and bundle id, as read from its shipped disk image.
  # The test holds them itself, so a typo copied into a cask cannot pass.
  EXPECTED_APPS = T.let(
    {
      "gamendori" => ["Gamendori.app", "com.vishutdhar.gamendori"],
      "koegaki"   => ["KoegakiMac.app", "com.vishutdhar.koegaki.mac"],
    }.freeze,
    T::Hash[String, T::Array[String]],
  )
  # Folders that other apps share or that hold other apps' folders. No zap may
  # name one of them or a folder that contains one of them.
  SHARED_FOLDERS = [
    "~/Library",
    "~/Library/Application Support",
    "~/Library/Application Support/CrashReporter",
    "~/Library/Application Support/FluidAudio",
    "~/Library/Caches",
    "~/Library/Caches/org.sparkle-project.Sparkle",
    "~/Library/Containers",
    "~/Library/Group Containers",
    "~/Library/HTTPStorages",
    "~/Library/LaunchAgents",
    "~/Library/Logs",
    "~/Library/Preferences",
    "~/Library/Saved Application State",
    "~/Library/WebKit",
  ].freeze
  # The default item each fixture must yield, as [short version, build], or nil for none.
  FIXTURES = T.let(
    {
      "appcast-canary-above-default.xml" => ["1.9", "190"],
      "appcast-only-channel-items.xml"   => nil,
      "appcast-default-out-of-order.xml" => ["2.0", "200"],
      "appcast-title-only-item.xml"      => ["1.9", "190"],
      "appcast-build-only-top-item.xml"  => ["2.0", "200"],
      "appcast-text-sort-trap.xml"       => ["1.10", "100"],
    }.freeze,
    T::Hash[String, T.nilable(T::Array[String])],
  )
  FIXTURE_DIR = File.join(__dir__, "fixtures").freeze
  FIXTURE_URL = "https://example.com/appcast.xml"
  # App folder names that make a path a glob pattern, plus spaces and quotes.
  APPDIR_NAMES = [
    "Apps",
    "Apps [Work]",
    "Apps *",
    "Apps ?",
    "Apps {a,b}",
    "Apps With Space",
    %q(Apps 'single" double),
  ].freeze
  GLOB_CHARACTERS = /[*?\[\]{}]/
  KEPT_EXTENSIONS = [".plist", ".savedState"].freeze

  sig { params(tap: Tap, online: T::Boolean, changed: T::Array[String]).void }
  def initialize(tap, online:, changed:)
    @tap = tap
    @online = online
    @changed = changed
    @failures = T.let(0, Integer)
  end

  # Runs every check and returns the number of failures.
  sig { returns(Integer) }
  def run
    sparkle = Homebrew::Livecheck::Strategy::Sparkle

    # Each fixture must be a trap: Homebrew's plain Sparkle check, with no block,
    # must not give the answer the casks have to give.
    FIXTURES.each do |file, default|
      plain = sparkle.find_versions(url: FIXTURE_URL, content: fixture(file))[:matches].keys
      check("fixture #{file}: the plain Sparkle check gives another answer", plain != [default&.join(",")].compact,
            "got #{plain.inspect}")
    end
    # The ordering trap must also defeat sorting by build text and by short version text.
    trap_items = sparkle.items_from_content(fixture("appcast-text-sort-trap.xml"))
    by_build_text = trap_items.max_by { |item| item.version.to_s }&.short_version
    by_short_text = trap_items.max_by { |item| item.short_version.to_s }&.short_version
    check("fixture appcast-text-sort-trap.xml: text sorting picks another item",
          [by_build_text, by_short_text].none?("1.10"), "got #{[by_build_text, by_short_text].inspect}")

    casks = @tap.cask_files.map { |path| Cask::CaskLoader.load("#{@tap.name}/#{path.basename(".rb")}") }
    check("tap has casks", casks.any?, "no casks in #{@tap.name}")

    casks.each do |cask|
      expected_app, expected_id = EXPECTED_APPS[cask.token]
      check("#{cask.token}: the test lists its app and bundle id", expected_app.present? && expected_id.present?)
      next if expected_app.nil? || expected_id.nil?

      # Rule 9: the cask's own livecheck block reports the highest complete default item.
      livecheck = cask.livecheck
      check("#{cask.token}: livecheck uses the Sparkle strategy", livecheck.strategy == :sparkle,
            "strategy is #{livecheck.strategy.inspect}")
      FIXTURES.each do |file, default|
        expected = if default
          [version_for(cask, default.fetch(0), default.fetch(1))]
        else
          []
        end
        found = begin
          sparkle.find_versions(url: livecheck.url.to_s, content: fixture(file),
                                &livecheck.strategy_block)[:matches].keys
        rescue => e
          ["raised #{e.class}: #{e.message}"]
        end
        check("#{cask.token}: livecheck on #{file} reports #{expected.inspect}", found == expected,
              "got #{found.inspect}")
      end

      # Rule 6: every uninstall and zap entry is exact, none is name based, and no zap names a shared folder.
      uninstall_artifacts = cask.artifacts.grep(Cask::Artifact::AbstractUninstall)
      entries = uninstall_artifacts.flat_map { |artifact| directive_strings(artifact.directives) }
      check("#{cask.token}: has uninstall or zap entries", entries.any?)
      name_based = uninstall_artifacts.select { |artifact| artifact.directives.key?(:login_item) }
      check("#{cask.token}: no entry removes a login item by name", name_based.empty?)
      quit = uninstall_artifacts.grep(Cask::Artifact::Uninstall).first&.directives&.fetch(:quit, nil)
      check("#{cask.token}: uninstall quits #{expected_id}", quit == expected_id, "quit is #{quit.inspect}")
      app_name = cask.artifacts.grep(Cask::Artifact::App).first&.source&.basename.to_s
      check("#{cask.token}: the app is #{expected_app}", app_name == expected_app, "app is #{app_name.inspect}")

      zap_entries = uninstall_artifacts.grep(Cask::Artifact::Zap)
                                       .flat_map { |artifact| directive_strings(artifact.directives) }
      zap_entries.each do |entry|
        shared = SHARED_FOLDERS.select { |folder| folder == entry || folder.start_with?("#{entry}/") }
        check("#{cask.token}: zap #{entry.inspect} names no shared folder", shared.empty?, "covers #{shared.inspect}")
      end

      entries.each do |entry|
        check("#{cask.token}: #{entry.inspect} has no glob character", !entry.match?(GLOB_CHARACTERS))

        # Paths an App Store build would create next to the entry, for example
        # `com.vishutdhar.koegaki.mac.appstore` for `com.vishutdhar.koegaki.mac` and
        # `com.vishutdhar.koegaki.mac.appstore.plist` for `com.vishutdhar.koegaki.mac.plist`.
        # Glob syntax is dropped first, so `com.vishutdhar.koegaki.mac*` is tested
        # against `com.vishutdhar.koegaki.mac.appstore`.
        literal = entry.gsub(/\{[^}]*\}/, "").delete("*?[]")
        base = File.basename(literal)
        dir = literal.delete_suffix(base)
        extension = File.extname(base)
        extension = "" unless KEPT_EXTENSIONS.include?(extension)
        stem = base.delete_suffix(extension)
        variants = ["#{dir}#{stem}.appstore#{extension}", "#{dir}#{stem}.appstore"].uniq

        matched = variants.select { |variant| File.fnmatch?(entry, variant, File::FNM_EXTGLOB | File::FNM_DOTMATCH) }
        matched << entry if entry.include?(".appstore")
        check("#{cask.token}: #{entry.inspect} matches no .appstore path", matched.empty?,
              "matches #{matched.inspect}")
      end

      # Rule 10: in every app folder, the guard lets Homebrew remove only an app
      # with the expected bundle id and no App Store receipt.
      has_guard = cask.artifacts.grep(Cask::Artifact::UninstallPreflightSteps).any?
      check("#{cask.token}: has an uninstall guard", has_guard)
      if has_guard
        guard_cases = [
          ["no app lets the uninstall continue", nil, false, true],
          ["the expected app lets the uninstall continue", expected_id, false, true],
          ["an App Store receipt stops the uninstall", expected_id, true, false],
          ["another bundle id stops the uninstall", "#{expected_id}.appstore", false, false],
          ["an app with no readable bundle id stops the uninstall", "", false, false],
        ]
        Dir.mktmpdir(["cask-guard-", ".noindex"]) do |root|
          APPDIR_NAMES.each_with_index do |appdir_name, folder_index|
            guard_cases.each_with_index do |(name, app_id, receipt, continues), case_index|
              # A fresh parent per case keeps each app folder name exact.
              appdir = Pathname(root)/"#{folder_index}-#{case_index}"/appdir_name
              appdir.mkpath
              write_app(appdir/expected_app, app_id, receipt:) unless app_id.nil?

              # Run the cask's guard through Homebrew's runner with `appdir` as the target folder.
              cask.config = Cask::Config.new(explicit: { appdir: appdir.to_s })
              continued = begin
                cask.artifacts.grep(Cask::Artifact::UninstallPreflightSteps).each do |guard|
                  guard.uninstall_phase(command: SystemCommand)
                end
                true
              rescue ErrorDuringExecution, Cask::CaskError
                false
              end
              check("#{cask.token}: in #{appdir_name.inspect}, #{name}", continued == continues)
            end
          end
        end
      end

      # Rule 3: the enclosure check itself, on feeds built for this cask.
      url = cask.url.to_s
      short = cask.version.to_s
      {
        "a matching enclosure passes"           => [feed_item(short, "1", url), nil],
        "a different enclosure URL fails"       => [feed_item(short, "1", "https://example.com/other.dmg"), String],
        "a missing enclosure fails"             => [feed_item(short, "1", nil), String],
        "a feed at another version is reported" => [feed_item("999.0", "999", url), :other_version],
        "a malformed feed fails"                => ["<rss><channel><item><title>1.0</item></rss>", String],
      }.each do |name, (content, expected)|
        result = enclosure_check(cask, content)
        passed = if expected.is_a?(Class)
          result.is_a?(expected)
        else
          result == expected
        end
        check("#{cask.token}: enclosure check: #{name}", passed, "got #{result.inspect}")
      end

      next unless @online

      # Rule 3 on the live feed: only a cask this change touches can fail here.
      changed = @changed.include?(cask.token)
      content = Homebrew::Livecheck::Strategy.page_content(livecheck.url.to_s)[:content]
      result = enclosure_check(cask, content)
      if result.nil?
        check("#{cask.token}: url equals the live appcast enclosure URL", true)
      elsif result == :other_version
        puts "SKIP #{cask.token}: the live feed selects another version than #{cask.version}; " \
             "the feed audit covers that"
      elsif changed
        check("#{cask.token}: url equals the live appcast enclosure URL", false, result.to_s)
      else
        puts "SKIP #{cask.token}: not changed here, so this is logged, not failed: #{result}"
      end
    end

    puts(@failures.positive? ? "#{@failures} failed" : "all passed")
    @failures
  end

  private

  sig { params(file: String).returns(String) }
  def fixture(file)
    File.read(File.join(FIXTURE_DIR, file))
  end

  # The version string a cask compares, in the cask's own format.
  sig { params(cask: Cask::Cask, short: String, build: String).returns(String) }
  def version_for(cask, short, build)
    cask.version&.csv&.second ? "#{short},#{build}" : short
  end

  # Returns nil when the cask URL equals the enclosure URL of the item its
  # livecheck block selects from `content`, :other_version when the block
  # selects another version, or a message that describes the problem.
  sig { params(cask: Cask::Cask, content: T.nilable(String)).returns(T.nilable(T.any(Symbol, String))) }
  def enclosure_check(cask, content)
    return "the feed could not be fetched" if content.blank?

    sparkle = Homebrew::Livecheck::Strategy::Sparkle
    selected = sparkle.versions_from_content(content, &cask.livecheck.strategy_block).first
    return :other_version if selected.to_s != cask.version.to_s

    # The block keeps the first item with the highest build in Homebrew's sorted
    # order; take the same item among the complete items at that version.
    sorted = sparkle.sort_items(sparkle.filter_items(sparkle.items_from_content(content)))
    candidates = sorted.select do |candidate|
      bundle = candidate.bundle_version
      candidate.channel.nil? && bundle&.short_version.present? && bundle&.version.present? &&
        version_for(cask, bundle.short_version.to_s, bundle.version.to_s) == selected
    end
    item = candidates.max_by { |candidate| Version.new(candidate.bundle_version&.version.to_s) }
    return "the feed has no complete item at #{selected}" if item.nil?
    # Homebrew falls back to the item's <link> when it has no enclosure URL.
    return "the item at #{selected} has no enclosure URL" if item.url.blank? || item.url == item.link
    return "the cask URL #{cask.url} differs from the enclosure URL #{item.url}" if item.url != cask.url.to_s

    nil
  rescue => e
    "the feed could not be read: #{e.message}"
  end

  # One default-channel appcast item, with an enclosure when `url` is given.
  sig { params(short: String, build: String, url: T.nilable(String)).returns(String) }
  def feed_item(short, build, url)
    enclosure = url ? %Q(<enclosure url="#{url}" length="1" type="application/octet-stream"/>) : ""
    <<~XML
      <?xml version="1.0"?>
      <rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" version="2.0"><channel>
      <item><title>#{short}</title><link>https://example.com/notes</link>
      <sparkle:version>#{build}</sparkle:version><sparkle:shortVersionString>#{short}</sparkle:shortVersionString>
      #{enclosure}</item>
      </channel></rss>
    XML
  end

  # Writes a fake app folder holding only an Info.plist, so nothing in it can launch.
  sig { params(app: Pathname, bundle_id: String, receipt: T::Boolean).void }
  def write_app(app, bundle_id, receipt:)
    contents = app/"Contents"
    contents.mkpath
    unless bundle_id.empty?
      (contents/"Info.plist").write <<~XML
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict><key>CFBundleIdentifier</key><string>#{bundle_id}</string></dict></plist>
      XML
    end
    return unless receipt

    (contents/"_MASReceipt").mkpath
    (contents/"_MASReceipt/receipt").write("fixture")
  end

  # Every string in an uninstall or zap directive, including nested arrays and
  # hashes such as `signal:` pairs.
  sig { params(value: T.anything).returns(T::Array[String]) }
  def directive_strings(value)
    case value
    when String then [value]
    when Array then value.flat_map { |item| directive_strings(item) }
    when Hash then value.values.flat_map { |item| directive_strings(item) }
    else []
    end
  end

  sig { params(name: String, passed: T::Boolean, detail: T.nilable(String)).void }
  def check(name, passed, detail = nil)
    if passed
      puts "PASS #{name}"
      return
    end

    puts detail ? "FAIL #{name}: #{detail}" : "FAIL #{name}"
    @failures += 1
  end
end

online = ARGV.delete("--online").present?
changed_argument = ARGV.find { |argument| argument.start_with?("--changed=") }
ARGV.delete(changed_argument) if changed_argument
changed = changed_argument.to_s.delete_prefix("--changed=").split(",").map(&:strip).reject(&:empty?)
tap_name = ARGV.fetch(0) { abort "Usage: brew ruby -- tests/cask_rules_test.rb <user>/<tap> [options]" }
tap = Tap.fetch(tap_name)
abort "#{tap_name} is not tapped" unless tap.installed?
failures = CaskRulesTest.new(tap, online:, changed:).run
exit 1 if failures.positive?
