require_relative "../test_helper"
require "pg"

# bin/check, run in a generated app as an agent runs it after a change: it
# boots the app, migrates the test database, runs the tests, and exits 0
# only if all of that passed.
class GeneratorsCheckTest < Minitest::Test
  include GeneratorTestHelpers
  include PersistenceTestHelpers

  def test_a_new_app_passes
    with_new_app do |dest|
      out, status = run_generated_script(dest, "bin/check")

      assert status.success?, out
      assert_includes out, "bin/check: boot"
      assert_match(%r{bin/check: tests\n.*0 failures, 0 errors}m, out)
      assert_includes out, "bin/check: done"
    end
  end

  def test_a_failing_test_fails_the_check
    with_new_app do |dest|
      File.write(File.join(dest, "test/broken_test.rb"), <<~RUBY)
        require_relative "test_helper"
        class BrokenTest < Minitest::Test
          def test_broken = assert(false)
        end
      RUBY

      out, status = run_generated_script(dest, "bin/check")

      refute status.success?, out
      assert_includes out, "bin/check: failed at tests"
    end
  end

  def test_a_boot_error_stops_the_check_with_its_fix_before_the_tests
    with_new_app do |dest|
      File.write(File.join(dest, "app/routes/bad.rb"), <<~RUBY)
        class App
          seen = []
          get("/seen") { seen.size.to_s }
        end
      RUBY

      out, status = run_generated_script(dest, "bin/check")

      assert_equal 1, status.exitstatus, out
      assert_includes out, "GET /seen is not Ractor-shareable"
      assert_includes out, "Fix: `seen` holds a mutable value"
      assert_includes out, "bin/check: failed at boot"
      refute_includes out, "bin/check: tests"
    end
  end

  def test_postgres_not_running_says_so
    with_new_app(:postgres) do |dest|
      out, status = run_generated_script(dest, "bin/check", { "DB_HOST" => "127.0.0.1", "DB_PORT" => "5999" })

      assert_equal 1, status.exitstatus, out
      assert_includes out, "bin/migrate: can't connect to Postgres at 127.0.0.1:5999"
      assert_includes out, "bin/check: failed at test database"
      refute_match(/\.rb:\d+:in /, out, "no backtrace")
    end
  end

  def test_an_app_with_postgres_migrates_its_test_database_and_passes
    with_new_app(:postgres) do |dest|
      with_generated_database do |env|
        out, status = run_generated_script(dest, "bin/check", env)

        assert status.success?, out
        assert_includes out, "bin/check: test database"
        assert_includes out, "bin/check: development database"
        assert_includes out, "Pending: \n"
        assert_includes out, "bin/check: done"
      end
    end
  end
end
