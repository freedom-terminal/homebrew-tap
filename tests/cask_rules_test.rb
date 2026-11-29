# typed: strict
# frozen_string_literal: true

require "livecheck/strategy"
require "rexml/document"
require "timeout"
require "tmpdir"

# Checks every cask in a tap against the rules in docs/spec.md:
#
# - Rule 9: the livecheck block reports the highest complete default-channel
#   item whose enclosure is the cask's download URL. Each cask's own block runs
#   on appcast fixtures that each set a trap. One fixture pins a Homebrew error.
# - Rule 6: every uninstall and zap entry is an exact string. It may hold no
#   glob character, because Homebrew expands `*` in bundle ids and globs every
#   trash path, and it may not match a path that contains `.appstore`, because
#   an App Store build id such as `com.vishutdhar.koegaki.mac.appstore` begins
#   with the direct build id. Each zap path ends in the cask's own bundle id or
#   product folder, no zap names a shared folder, and no entry removes a login
#   item by name.
# - Rule 10: the uninstall guard stops before Homebrew removes an app that has
#   an App Store receipt or another bundle id, in any app folder, including one
#   whose name holds glob characters. It runs through Homebrew's own
#   install-steps runner against fake app folders; nothing is installed.
# - Rule 3: the cask URL equals the enclosure URL of the appcast item its
#   livecheck block selects, and no newer default item has an enclosure the
#   cask cannot download. Generated feeds test the check itself. With
#   `--online` it runs on the live feeds: for the casks named in `--changed`
#   (or every cask with `--changed=all`) every problem fails, and for the
#   other casks a problem is logged.
# - Every cask has a row in EXPECTED_APPS, every row has a cask, and every
#   install command in the README names a cask.
#
# Usage: brew ruby -- tests/cask_rules_test.rb <user>/<tap> [--online] [--changed=<token>,<token>|all]
class CaskRulesTest
  # Each cask's app bundle, bundle id and product folder names, as read from
  # its shipped disk image and a real install. The test holds them itself, so
  # a typo copied into a cask cannot pass.
  EXPECTED_APPS = T.let(
    {
      "gamendori" => ["Gamendori.app", "com.vishutdhar.gamendori", ["Gamendori"]],
      "koegaki"   => ["KoegakiMac.app", "com.vishutdhar.koegaki.mac", ["Koegaki"]],
    }.freeze,
    T::Hash[String, T::Array[T.untyped]],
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
  # What each fixture must yield: [short version, build], nil for no version,
  # or :raises where Homebrew itself raises before the block runs.
  FIXTURES = T.let(
    {
      "appcast-canary-above-default.xml"    => ["1.9", "190"],
      "appcast-only-channel-items.xml"      => nil,
      "appcast-default-out-of-order.xml"    => ["2.0", "200"],
      "appcast-title-only-item.xml"         => ["1.9", "190"],
      "appcast-build-only-top-item.xml"     => ["2.0", "200"],
      "appcast-text-sort-trap.xml"          => ["1.10", "100"],
      "appcast-build-over-short.xml"        => ["1.9.9", "210"],
      "appcast-undated-incomplete-item.xml" => :raises,
    }.freeze,
    T::Hash[String, T.nilable(T.any(Symbol, T::Array[String]))],
  )
  FIXTURE_DIR = File.join(__dir__, "fixtures").freeze
  FIXTURE_URL = "https://example.com/appcast.xml"
  README = File.join(__dir__, "..", "README.md").freeze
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
  # Prefix put on each real enclosure URL, so an item whose URL came from its
  # <link> can be told apart.
  ENCLOSURE_MARK = "enclosure:"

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
      next if default == :raises

      plain = sparkle.find_versions(url: FIXTURE_URL, content: fixture(file))[:matches].keys
      wanted = default.is_a?(Array) ? [default.join(",")] : []
      check("fixture #{file}: the plain Sparkle check gives another answer", plain != wanted, "got #{plain.inspect}")
    end
    # Two fixtures must also defeat ranking shortcuts.
    trap_items = sparkle.items_from_content(fixture("appcast-text-sort-trap.xml"))
    shortcuts = [trap_items.max_by { |item| item.version.to_s }&.short_version,
                 trap_items.max_by { |item| item.short_version.to_s }&.short_version]
    check("fixture appcast-text-sort-trap.xml: text sorting picks another item", shortcuts.none?("1.10"),
          "got #{shortcuts.inspect}")
    build_items = sparkle.items_from_content(fixture("appcast-build-over-short.xml"))
    by_short = build_items.max_by { |item| Version.new(item.short_version.to_s) }&.short_version
    check("fixture appcast-build-over-short.xml: ranking by short version picks another item", by_short != "1.9.9",
          "got #{by_short.inspect}")

    # Inventory: the casks, the table and the README agree.
    tokens = @tap.cask_files.map { |path| path.basename(".rb").to_s }
    EXPECTED_APPS.each_key do |token|
      check("the cask #{token} in the table exists", tokens.include?(token))
    end
    File.read(README).scan(%r{brew install --cask freedom-terminal/tap/([a-z0-9-]+)}).flatten.uniq.each do |token|
      check("the README install command for #{token} names a cask", tokens.include?(token))
    end

    casks = tokens.map { |token| Cask::CaskLoader.load("#{@tap.name}/#{token}") }
    check("tap has casks", casks.any?, "no casks in #{@tap.name}")

    casks.each do |cask|
      expected_app, expected_id, product_folders = EXPECTED_APPS[cask.token]
      check("#{cask.token}: the test lists its app and bundle id", expected_app.present? && expected_id.present?)
      next if expected_app.nil? || expected_id.nil?

      # Rule 9: the cask's own livecheck block reports the highest complete default item.
      livecheck = cask.livecheck
      check("#{cask.token}: livecheck uses the Sparkle strategy", livecheck.strategy == :sparkle,
            "strategy is #{livecheck.strategy.inspect}")
      FIXTURES.each do |file, default|
        found = begin
          sparkle.find_versions(url: livecheck.url.to_s, content: fixture(file, cask),
                                &livecheck.strategy_block)[:matches].keys
        rescue ArgumentError => e
          [:raises, e.message]
        rescue => e
          ["raised #{e.class}: #{e.message}"]
        end
        if default == :raises
          check("#{cask.token}: Homebrew's sort raises on #{file} before the block runs", found.first == :raises,
                "got #{found.inspect}")
          next
        end
        expected = if default.is_a?(Array)
          [version_for(cask, default.fetch(0), default.fetch(1))]
        else
          []
        end
        check("#{cask.token}: livecheck on #{file} reports #{expected.inspect}", found == expected,
              "got #{found.inspect}")
      end

      # Rule 6: every uninstall and zap entry is exact, none is name based, each
      # zap path is the cask's own, and no zap names a shared folder.
      uninstall_artifacts = cask.artifacts.grep(Cask::Artifact::AbstractUninstall)
      entries = uninstall_artifacts.flat_map { |artifact| directive_strings(artifact.directives) }
      check("#{cask.token}: has uninstall or zap entries", entries.any?)
      name_based = uninstall_artifacts.select { |artifact| artifact.directives.key?(:login_item) }
      check("#{cask.token}: no entry removes a login item by name", name_based.empty?)
      quit = uninstall_artifacts.grep(Cask::Artifact::Uninstall).first&.directives&.fetch(:quit, nil)
      check("#{cask.token}: uninstall quits #{expected_id}", quit == expected_id, "quit is #{quit.inspect}")
      app = cask.artifacts.grep(Cask::Artifact::App).first
      check("#{cask.token}: the app is #{expected_app}", app&.source&.basename.to_s == expected_app,
            "app is #{app&.source&.basename.inspect}")
      # The guard checks the app by its source name, so the installed name must be the same.
      check("#{cask.token}: the app has no target override", app&.target&.basename.to_s == expected_app,
            "target is #{app&.target&.basename.inspect}")

      own_names = [expected_id, "#{expected_id}.plist", "#{expected_id}.savedState", *product_folders]
      uninstall_artifacts.grep(Cask::Artifact::Zap)
                         .flat_map { |artifact| directive_strings(artifact.directives) }
                         .each do |entry|
        path = entry.squeeze("/").sub(%r{/+\z}, "")
        shared = SHARED_FOLDERS.select { |folder| folder == path || folder.start_with?("#{path}/") }
        check("#{cask.token}: zap #{entry.inspect} names no shared folder", shared.empty?, "covers #{shared.inspect}")
        check("#{cask.token}: zap #{entry.inspect} is this cask's own path", own_names.include?(File.basename(path)),
              "not one of #{own_names.inspect}")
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
      short = cask.version.csv.first.to_s
      build = cask.version.csv.second || "1"
      other_url = url_for(cask, "999.0", "999")
      {
        "a matching enclosure passes"           => [feed_item(short, build, url), nil],
        "an enclosure equal to the link passes" => [feed_item(short, build, url, link: url), nil],
        "a different enclosure URL fails"       => [feed_item(short, build, "https://example.com/other.dmg"), String],
        "a missing enclosure fails"             => [feed_item(short, build, nil, link: url), String],
        "a feed at another version is reported" => [feed_item("999.0", "999", other_url), :other_version],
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
      special_url = "https://example.com/get?app=#{cask.token}&version=1"
      escaped = sparkle.items_from_content(feed_item("1.0", "1", special_url)).first&.url
      check("#{cask.token}: generated feeds escape XML", escaped == special_url, "got #{escaped.inspect}")

      # How a live result is reported, including a feed that times out.
      timeout = -> { raise Timeout::Error, "timed out" }
      check("#{cask.token}: a feed timeout fails a changed cask",
            live_outcome(cask, changed: true, fetch: timeout).first == :fail)
      check("#{cask.token}: a feed timeout is logged for an unchanged cask",
            live_outcome(cask, changed: false, fetch: timeout).first == :skip)
      check("#{cask.token}: a matching feed passes",
            live_outcome(cask, changed: true, fetch: -> { feed_item(short, build, url) }).first == :pass)

      next unless @online

      # Rule 3 on the live feed: only a cask this change touches can fail here.
      changed = @changed == ["all"] || @changed.include?(cask.token)
      fetch = -> { Homebrew::Livecheck::Strategy.page_content(livecheck.url.to_s)[:content] }
      outcome, message = live_outcome(cask, changed:, fetch:)
      case outcome
      when :pass then check("#{cask.token}: url equals the live appcast enclosure URL", true)
      when :fail then check("#{cask.token}: url equals the live appcast enclosure URL", false, message)
      else puts "SKIP #{cask.token}: #{message}"
      end
    end

    puts(@failures.positive? ? "#{@failures} failed" : "all passed")
    @failures
  end

  private

  # A fixture's text. Given a cask, each URL(short,build) becomes that cask's
  # download URL for that version.
  sig { params(file: String, cask: T.nilable(Cask::Cask)).returns(String) }
  def fixture(file, cask = nil)
    content = File.read(File.join(FIXTURE_DIR, file))
    return content if cask.nil?

    content.gsub(/URL\(([^,)]+),([^)]+)\)/) do
      REXML::Text.normalize(url_for(cask, T.must(Regexp.last_match(1)), T.must(Regexp.last_match(2))))
    end
  end

  # The cask's download URL for another version: its URL with each part of its
  # own version replaced.
  sig { params(cask: Cask::Cask, short: String, build: String).returns(String) }
  def url_for(cask, short, build)
    url = cask.url.to_s.gsub(cask.version.csv.first.to_s, short)
    second = cask.version.csv.second
    return url if second.nil?

    url.gsub(second, build)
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

    # Parse again with every real enclosure URL marked, so an item whose URL
    # came from its <link> shows. Homebrew keeps the item order.
    document = REXML::Document.new(content)
    document.root&.each_recursive do |node|
      next if node.name != "enclosure" || node.attributes["url"].blank?

      node.attributes["url"] = "#{ENCLOSURE_MARK}#{node.attributes["url"]}"
    end
    complete = sparkle.sort_items(sparkle.filter_items(sparkle.items_from_content(document.to_s))).select do |item|
      bundle = item.bundle_version
      item.channel.nil? && bundle&.short_version.present? && bundle&.version.present?
    end

    # A newer complete default item that the block skipped has an enclosure the
    # cask cannot download, for example after a release renamed its file.
    newest = complete.max_by { |item| Version.new(item.bundle_version&.version.to_s) }
    newest_version = newest && version_for(cask, newest.bundle_version&.short_version.to_s,
                                           newest.bundle_version&.version.to_s)
    if newest_version && newest_version != selected
      return "the newest default item, #{newest_version}, has the URL #{newest.url}, " \
             "which is not the cask's download URL for it"
    end
    return :other_version if selected.to_s != cask.version.to_s

    # The block keeps the first item with the highest build in Homebrew's sorted
    # order; take the same item among the complete items at that version.
    at_selected = complete.select do |item|
      version_for(cask, item.bundle_version&.short_version.to_s, item.bundle_version&.version.to_s) == selected &&
        item.url.to_s.delete_prefix(ENCLOSURE_MARK) == cask.url.to_s
    end
    item = at_selected.max_by { |candidate| Version.new(candidate.bundle_version&.version.to_s) }
    return "the feed has no item at #{selected} with the cask URL" if item.nil?
    return "the item at #{selected} has no enclosure" unless item.url.to_s.start_with?(ENCLOSURE_MARK)

    nil
  rescue => e
    "the feed could not be read: #{e.message}"
  end

  # Fetches a live feed and decides how its enclosure check is reported:
  # [:pass], [:fail, message] for a changed cask, or [:skip, message].
  sig {
    params(cask: Cask::Cask, changed: T::Boolean, fetch: T.proc.returns(T.nilable(String)))
      .returns([Symbol, String])
  }
  def live_outcome(cask, changed:, fetch:)
    result = enclosure_check(cask, fetch.call)
    return [:pass, ""] if result.nil?
    return [:skip, "the live feed selects another version than #{cask.version}; the feed audit covers that"] if
      result == :other_version
    return [:fail, result.to_s] if changed

    [:skip, "not changed here, so this is logged, not failed: #{result}"]
  rescue => e
    # Only the fetch can raise here; enclosure_check reports its own problems.
    return [:fail, "the feed could not be fetched: #{e.message}"] if changed

    [:skip, "not changed here, so this is logged, not failed: the feed could not be fetched: #{e.message}"]
  end

  # One default-channel appcast item, with an enclosure when `url` is given.
  sig { params(short: String, build: String, url: T.nilable(String), link: String).returns(String) }
  def feed_item(short, build, url, link: "https://example.com/notes")
    escape = ->(text) { REXML::Text.normalize(text) }
    enclosure = url ? %Q(<enclosure url="#{escape.call(url)}" length="1" type="application/octet-stream"/>) : ""
    <<~XML
      <?xml version="1.0"?>
      <rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" version="2.0"><channel>
      <item><title>#{escape.call(short)}</title><link>#{escape.call(link)}</link>
      <sparkle:version>#{escape.call(build)}</sparkle:version>
      <sparkle:shortVersionString>#{escape.call(short)}</sparkle:shortVersionString>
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
