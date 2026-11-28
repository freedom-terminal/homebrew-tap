# typed: strict
# frozen_string_literal: true

require "livecheck/strategy"

# Checks every cask in a tap against two rules in docs/spec.md:
#
# - Rule 9: the livecheck block skips appcast items that carry a Sparkle
#   channel. Each cask's own block runs on a fixture where a canary item sits
#   above a default item, and must report the default item.
# - Rule 6: every uninstall and zap entry is an exact string. It may hold no
#   glob character, because Homebrew expands `*` in bundle ids and globs every
#   trash path, and it may not match a path that contains `.appstore`, because
#   an App Store build id such as `com.vishutdhar.koegaki.mac.appstore` begins
#   with the direct build id.
#
# Usage: brew ruby tests/cask_rules_test.rb <user>/<tap>
class CaskRulesTest
  FIXTURE = File.join(__dir__, "fixtures", "appcast-canary-above-default.xml").freeze
  FIXTURE_DEFAULT_SHORT = "1.9"
  FIXTURE_DEFAULT_BUILD = "190"
  FIXTURE_NEWEST = "2.0,200"
  FIXTURE_URL = "https://example.com/appcast.xml"
  GLOB_CHARACTERS = /[*?\[\]{}]/
  KEPT_EXTENSIONS = [".plist", ".savedState"].freeze

  sig { params(tap: Tap).void }
  def initialize(tap)
    @tap = tap
    @failures = T.let(0, Integer)
  end

  # Runs every check and returns the number of failures.
  sig { returns(Integer) }
  def run
    sparkle = Homebrew::Livecheck::Strategy::Sparkle
    fixture = File.read(FIXTURE)

    # The fixture must put the canary item first, or the channel check proves nothing.
    newest = sparkle.find_versions(url: FIXTURE_URL, content: fixture)[:matches].keys
    check("fixture: without a filter the canary item wins", newest == [FIXTURE_NEWEST], "got #{newest.inspect}")

    casks = @tap.cask_files.map { |path| Cask::CaskLoader.load("#{@tap.name}/#{path.basename(".rb")}") }
    check("tap has casks", casks.any?, "no casks in #{@tap.name}")

    casks.each do |cask|
      # Rule 9: the cask's own livecheck block must report the default item.
      livecheck = cask.livecheck
      check("#{cask.token}: livecheck uses the Sparkle strategy", livecheck.strategy == :sparkle,
            "strategy is #{livecheck.strategy.inspect}")
      expected = if cask.version&.csv&.second
        "#{FIXTURE_DEFAULT_SHORT},#{FIXTURE_DEFAULT_BUILD}"
      else
        FIXTURE_DEFAULT_SHORT
      end
      found = sparkle.find_versions(url: livecheck.url.to_s, content: fixture, &livecheck.strategy_block)[:matches]
                     .keys
      check("#{cask.token}: livecheck skips the canary item", found == [expected],
            "expected [#{expected.inspect}] got #{found.inspect}")

      # Rule 6: every uninstall and zap entry is exact.
      entries = cask.artifacts
                    .grep(Cask::Artifact::AbstractUninstall)
                    .flat_map { |artifact| directive_strings(artifact.directives) }
      check("#{cask.token}: has uninstall or zap entries", entries.any?)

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
    end

    puts(@failures.positive? ? "#{@failures} failed" : "all passed")
    @failures
  end

  private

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

tap_name = ARGV.fetch(0) { abort "Usage: brew ruby tests/cask_rules_test.rb <user>/<tap>" }
tap = Tap.fetch(tap_name)
abort "#{tap_name} is not tapped" unless tap.installed?
failures = CaskRulesTest.new(tap).run
exit 1 if failures.positive?
