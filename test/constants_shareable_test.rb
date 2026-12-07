require_relative "test_helper"

# A worker Ractor (a route, a job) that reads a non-shareable constant
# raises Ractor::IsolationError, and only on the path that reads it: a
# `%w[...].freeze` or `{ k: "v" }.freeze` looks safe but leaves its
# strings unfrozen. So every Monk constant is shareable, except the ones
# below, which only boot, the CLI or the generators read, on the main
# Ractor. A new one goes in that list only if no worker ever touches it.
class ConstantsShareableTest < Minitest::Test
  MAIN_RACTOR_ONLY = %w[
    Monk::Bin::WEBSOCKET_GC_ENV
    Monk::CLI::OLD_FLAGS
    Monk::Generator::Definition::ENV_FILES
    Monk::Generator::TEMPLATES_DIR
    Monk::Jobs::Cron::FIELDS
    Monk::Jobs::Cron::SHORTCUTS
    Monk::Jobs::Runtime::DEFAULTS
    Monk::Live::HANDLER
    Monk::Mail::URL::STARTTLS_MODES
    Monk::Pwa::Manifest::DISPLAYS
    Monk::Pwa::Manifest::REQUIRED_SIZES
    Monk::Settings::DEFAULT_DECLARATIONS
    Monk::Settings::MONK_ENV_VALUES
    Monk::Storage::URL::S3_OPTIONS
  ].freeze

  # In a child process: requiring every file of lib/monk would leave this
  # test process with modules other tests expect not to be loaded.
  SCRIPT = <<~'RUBY'.freeze
    require "monk"
    files = Dir[File.join(ARGV[0], "monk/**/*.rb")].reject { |f| f.include?("/templates/") }.sort
    2.times { files.each { |f| require f rescue NameError } } # a second pass for load-order NameErrors
    seen = {}
    walk = lambda do |mod|
      next if seen[mod]

      seen[mod] = true
      mod.constants(false).each do |name|
        next if mod.autoload?(name)

        value = mod.const_get(name)
        if value.is_a?(Module)
          walk.(value) if value.name&.start_with?("Monk")
        elsif !Ractor.shareable?(value)
          puts "#{mod}::#{name}"
        end
      end
    end
    walk.(Monk)
  RUBY

  def test_every_constant_a_worker_can_read_is_shareable
    lib = File.expand_path("../lib", __dir__)
    out, err, status = Open3.capture3(RbConfig.ruby, "-I", lib, "-e", SCRIPT, lib)

    assert status.success?, err
    assert_empty out.lines.map(&:chomp) - MAIN_RACTOR_ONLY
  end
end
