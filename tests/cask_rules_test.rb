# typed: strict
# frozen_string_literal: true

require "livecheck/strategy"
require "tmpdir"

# Checks every cask in a tap against the rules in docs/spec.md:
#
# - Rule 9: the livecheck block reports the highest default-channel item.
#   Each cask's own block runs on appcast fixtures: a canary item above a
#   default item, only channel items, and default items whose dates are out
#   of version order.
# - Rule 6: every uninstall and zap entry is an exact string. It may hold no
#   glob character, because Homebrew expands `*` in bundle ids and globs every
#   trash path, and it may not match a path that contains `.appstore`, because
#   an App Store build id such as `com.vishutdhar.koegaki.mac.appstore` begins
#   with the direct build id. No entry may remove a login item by name.
# - Rule 10: the uninstall guard stops before Homebrew removes an app it did
#   not install. It runs through Homebrew's own install-steps runner against
#   fake app folders in a temporary folder; nothing is installed or launched.
# - With `--online`, the cask URL equals the enclosure URL of the appcast item
#   its livecheck block selects, whenever the cask is at that version.
#
# Usage: brew ruby tests/cask_rules_test.rb <user>/<tap> [--online]
class CaskRulesTest
  FIXTURES = T.let(
    {
      "appcast-canary-above-default.xml" => ["1.9", "190"],
      "appcast-only-channel-items.xml"   => nil,
      "appcast-default-out-of-order.xml" => ["2.0", "200"],
    }.freeze,
    T::Hash[String, T.nilable(T::Array[String])],
  )
  FIXTURE_DIR = File.join(__dir__, "fixtures").freeze
  FIXTURE_URL = "https://example.com/appcast.xml"
  GLOB_CHARACTERS = /[*?\[\]{}]/
  KEPT_EXTENSIONS = [".plist", ".savedState"].freeze

  sig { params(tap: Tap, online: T::Boolean).void }
  def initialize(tap, online:)
    @tap = tap
    @online = online
    @failures = T.let(0, Integer)
  end

  # Runs every check and returns the number of failures.
  sig { returns(Integer) }
  def run
    sparkle = Homebrew::Livecheck::Strategy::Sparkle

    # Without a filter the newest item by date wins, so each fixture must put
    # an item the casks have to skip on top, or the livecheck checks prove nothing.
    FIXTURES.each_key do |file|
      newest = sparkle.find_versions(url: FIXTURE_URL, content: fixture(file))[:matches].keys
      skipped_on_top = newest.any? && FIXTURES[file] != newest.first&.split(",")
      check("fixture #{file}: an item to skip is newest by date", skipped_on_top, "got #{newest.inspect}")
    end

    casks = @tap.cask_files.map { |path| Cask::CaskLoader.load("#{@tap.name}/#{path.basename(".rb")}") }
    check("tap has casks", casks.any?, "no casks in #{@tap.name}")

    casks.each do |cask|
      # Rule 9: the cask's own livecheck block reports the highest default item.
      livecheck = cask.livecheck
      check("#{cask.token}: livecheck uses the Sparkle strategy", livecheck.strategy == :sparkle,
            "strategy is #{livecheck.strategy.inspect}")
      FIXTURES.each do |file, default|
        expected = if default
          [version_for(cask, default.fetch(0), default.fetch(1))]
        else
          []
        end
        found = sparkle.find_versions(url: livecheck.url.to_s, content: fixture(file),
                                      &livecheck.strategy_block)[:matches].keys
        check("#{cask.token}: livecheck on #{file} reports #{expected.inspect}", found == expected,
              "got #{found.inspect}")
      end

      # Rule 6: every uninstall and zap entry is exact, and none is name based.
      uninstall_artifacts = cask.artifacts.grep(Cask::Artifact::AbstractUninstall)
      entries = uninstall_artifacts.flat_map { |artifact| directive_strings(artifact.directives) }
      check("#{cask.token}: has uninstall or zap entries", entries.any?)
      name_based = uninstall_artifacts.select { |artifact| artifact.directives.key?(:login_item) }
      check("#{cask.token}: no entry removes a login item by name", name_based.empty?)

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

      # Rule 10: the uninstall guard lets Homebrew remove only the copy it installed.
      app_name = cask.artifacts.grep(Cask::Artifact::App).first&.source&.basename.to_s
      bundle_id = uninstall_artifacts.grep(Cask::Artifact::Uninstall).first&.directives&.fetch(:quit, nil)
      has_guard = cask.artifacts.grep(Cask::Artifact::UninstallPreflightSteps).any?
      check("#{cask.token}: has an uninstall guard", has_guard && app_name.present? && bundle_id.is_a?(String))
      if has_guard && app_name.present? && bundle_id.is_a?(String)
        guard_cases = [
          ["no app at the target lets the uninstall continue", nil, false, true],
          ["this cask's app lets the uninstall continue", bundle_id, false, true],
          ["an App Store receipt stops the uninstall", bundle_id, true, false],
          ["another bundle id stops the uninstall", "#{bundle_id}.appstore", false, false],
          ["an app with no readable bundle id stops the uninstall", "", false, false],
        ]
        Dir.mktmpdir(["cask-guard-", ".noindex"]) do |root|
          guard_cases.each_with_index do |(name, app_id, receipt, continues), index|
            appdir = Pathname(root)/"case#{index}"
            appdir.mkpath
            write_app(appdir/app_name, app_id, receipt:) unless app_id.nil?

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
            check("#{cask.token}: #{name}", continued == continues)
          end
        end
      end

      next unless @online

      # The cask URL must be the enclosure URL of the item livecheck selects.
      content = Homebrew::Livecheck::Strategy.page_content(livecheck.url.to_s)[:content].to_s
      selected = sparkle.find_versions(url: livecheck.url.to_s, content:, &livecheck.strategy_block)[:matches]
                        .keys.first
      if selected != cask.version.to_s
        puts "SKIP #{cask.token}: feed selects #{selected.inspect}, cask is #{cask.version}; " \
             "the URL check runs once the bump pull request is merged"
        next
      end
      item = sparkle.filter_items(sparkle.items_from_content(content)).select do |candidate|
        candidate.channel.nil? && candidate.bundle_version &&
          version_for(cask, candidate.short_version.to_s, candidate.version.to_s) == selected
      end.max_by(&:bundle_version)
      check("#{cask.token}: url equals the appcast enclosure URL", item&.url == cask.url.to_s,
            "cask #{cask.url} feed #{item&.url.inspect}")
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
tap_name = ARGV.fetch(0) { abort "Usage: brew ruby tests/cask_rules_test.rb <user>/<tap> [--online]" }
tap = Tap.fetch(tap_name)
abort "#{tap_name} is not tapped" unless tap.installed?
failures = CaskRulesTest.new(tap, online:).run
exit 1 if failures.positive?
