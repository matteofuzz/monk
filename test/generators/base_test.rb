require_relative "../test_helper"
require "net/http"
require "socket"

# `monk new shop`: the bare app every module is added on top of
# (docs/history/plan-scaffold.md, "base").
class GeneratorsBaseTest < Minitest::Test
  include GeneratorTestHelpers

  def test_writes_the_bare_app_from_the_templates
    with_new_app do |dest|
      %w[Gemfile config.ru config/settings.rb config/load.rb app/app.rb app/views/layouts/app.erb
         app/views/index.erb Dockerfile Rakefile test/test_helper.rb test/app_test.rb].each do |path|
        assert_equal template("base/#{path}"), generated(dest, path), path
      end
      assert File.executable?(File.join(dest, "bin/server"))
      %w[models presenters helpers mailers broadcasts jobs routes].each do |role|
        assert File.exist?(File.join(dest, "app/#{role}/.keep")), role
      end
    end
  end

  # WebSocket is a module of its own now (docs/adr/0017).
  # The app needs Monk's APIs from this version on (monk_head, log_out!,
  # Monk::Bin): an older monkrb installed on the machine must not satisfy
  # the Gemfile, and the requirement must accept the version being built.
  def test_the_gemfile_asks_for_this_monk_or_newer
    requirement = template("base/Gemfile")[/^gem "monkrb", "([^"]+)"/, 1]

    refute_nil requirement, "monkrb is pinned"
    assert Gem::Requirement.new(requirement).satisfied_by?(Gem::Version.new(Monk::VERSION))
    refute Gem::Requirement.new(requirement).satisfied_by?(Gem::Version.new("0.21.1"))
  end

  def test_has_no_websocket_server
    with_new_app do |dest|
      refute File.exist?(File.join(dest, "bin/websocket_server"))
    end
  end

  def test_writes_setup_md_agents_md_and_a_claude_md_that_imports_it
    with_new_app do |dest|
      assert generated(dest, "SETUP.md").start_with?("<!-- monk:module base -->\n# Setting up shop\n")
      assert_includes generated(dest, "AGENTS.md"), "# shop: notes for coding agents"
      assert_includes generated(dest, "AGENTS.md"), "## Modules\n"
      assert_equal "@AGENTS.md\n", generated(dest, "CLAUDE.md")
    end
  end

  def test_adding_base_again_changes_nothing
    with_new_app do |dest|
      result = add_modules(dest, :base)

      refute result.written
      assert_equal "base is already installed — nothing to do.\n", result.to_text
    end
  end

  def test_the_new_apps_own_tests_pass
    with_new_app { |dest| assert_generated_tests_pass(dest) }
  end

  # The bare app as config.ru runs it: its page and stylesheet, a route in
  # app/routes/ (docs/adr/0017), a helper in app/helpers/, and app code
  # loaded by role, in config/load.rb's order (docs/adr/0015).
  def test_the_app_serves_its_page_and_loads_routes_helpers_and_code_by_role
    with_new_app do |dest|
      write_file(dest, "app/routes/extra.rb", %(class App\n  get("/extra") { probe_greeting }\nend\n))
      write_file(dest, "app/helpers/probe_helpers.rb", <<~RUBY)
        module ProbeHelpers
          def probe_greeting = "hello from app/helpers"
        end
        Monk::Context.include(ProbeHelpers)
      RUBY
      write_file(dest, "app/models/probe.rb", "LOAD_ORDER = [:models]\n")
      %w[presenters helpers mailers broadcasts jobs].each do |role|
        write_file(dest, "app/#{role}/probe_order.rb", "LOAD_ORDER << :#{role}\n")
      end
      write_file(dest, "test/base_probe_test.rb", <<~RUBY)
        require_relative "test_helper"
        require "rack"

        class BaseProbeTest < Minitest::Test
          def get(path) = APP.call(Rack::MockRequest.env_for(path))

          def test_the_page_and_its_stylesheet
            status, headers, body = get("/")
            assert_equal [200, "text/html; charset=utf-8"], [status, headers["content-type"]]
            assert_includes body.join, "<h1>It works</h1>"
            assert_equal "text/css; charset=utf-8", get("/css/app.css")[1]["content-type"]
          end

          def test_a_route_in_app_routes_calling_an_app_helper
            assert_equal "hello from app/helpers", get("/extra")[2].join
          end

          def test_code_loads_by_role_in_order
            assert_equal %i[models presenters helpers mailers broadcasts jobs], LOAD_ORDER
          end
        end
      RUBY

      assert_generated_tests_pass(dest)
    end
  end

  # config/settings.rb loads on its own: without the dotenv gem it's a
  # no-op, and Monk::Settings' built-in :monk_env is readable afterwards.
  def test_config_settings_loads_standalone
    with_new_app do |dest|
      out, status = Open3.capture2e(RbConfig.ruby, "-I", File.expand_path("../../lib", __dir__), "-e",
        %(load "config/settings.rb"; print Monk::Settings[:monk_env].class), chdir: dest,)

      assert status.success?, out
      assert_equal "String", out
    end
  end

  # config/load.rb requires the module configs that exist, in Monk's fixed
  # order, whatever order they were added in (docs/history/plan-scaffold.md
  # decision 6): stub configs print their names.
  def test_config_load_requires_the_module_configs_that_exist_in_monks_order
    Dir.mktmpdir do |dir|
      write_file(dir, "config/load.rb", template("base/config/load.rb"))
      write_file(dir, "config/settings.rb", %(print "settings "\n))
      %w[live jobs mail persistence].each { |name| write_file(dir, "config/#{name}.rb", %(print "#{name} "\n)) }

      out, status = Open3.capture2e(RbConfig.ruby, "-e", %(require "./config/load"), chdir: dir)

      assert status.success?, out
      assert_equal "settings persistence mail jobs live ", out
    end
  end

  # config/recurring.rb (monk add jobs) declares schedules for job
  # classes, so it loads after app/, when they exist
  # (docs/history/plan-scheduled-jobs.md decision 2).
  def test_config_load_requires_config_recurring_last
    Dir.mktmpdir do |dir|
      write_file(dir, "config/load.rb", template("base/config/load.rb"))
      write_file(dir, "config/settings.rb", "")
      write_file(dir, "config/jobs.rb", %(print "config/jobs "\n))
      write_file(dir, "app/jobs/hello_job.rb", %(print "app/jobs "\n))
      write_file(dir, "config/recurring.rb", %(print "config/recurring "\n))

      out, status = Open3.capture2e(RbConfig.ruby, "-e", %(require "./config/load"), chdir: dir)

      assert status.success?, out
      assert_equal "config/jobs app/jobs config/recurring ", out
    end
  end

  # Bound beyond the machine with MONK_ENV unset, the app would run as
  # development: bin/server warns, and still starts.
  def test_bin_server_warns_when_listening_publicly_without_monk_env
    with_new_app do |dest|
      assert_includes server_stderr(dest, %w[--bind 0.0.0.0]), "MONK_ENV unset"
      assert_includes server_stderr(dest, %w[-b 10.0.0.5]), "listening on 10.0.0.5"
      assert_includes server_stderr(dest, %w[--bind=0.0.0.0]), "MONK_ENV unset"
      assert_empty server_stderr(dest, %w[--bind 0.0.0.0], "MONK_ENV" => "production")
      assert_empty server_stderr(dest, [])
      assert_empty server_stderr(dest, %w[--bind 127.0.0.1])
      File.write(File.join(dest, ".env"), "MONK_ENV=staging\n")
      assert_empty server_stderr(dest, %w[--bind 0.0.0.0])
    end
  end

  # In development, bin/server serves an edited route on the next request,
  # with no restart by hand: the real kino, under Monk::Bin.reload.
  def test_bin_server_reloads_an_edited_route_in_development
    with_new_app do |dest|
      port = TCPServer.open("127.0.0.1", 0) { |server| server.addr[1] }
      env = { "BUNDLE_GEMFILE" => File.expand_path("../../Gemfile", __dir__), "MONK_ENV" => nil,
              "PORT" => port.to_s, }
      pid = Process.spawn(env, File.join(dest, "bin/server"), chdir: dest, out: File::NULL, err: File::NULL,
        pgroup: true,)
      assert_equal "hello from monk", wait_for_body(port, "/hello") { |body| body == "hello from monk" }

      app = generated(dest, "app/app.rb").sub(%("hello from monk" }), %("hello again" }))
      File.write(File.join(dest, "app/app.rb"), app)
      File.utime(Time.now + 2, Time.now + 2, File.join(dest, "app/app.rb"))

      assert_equal "hello again", wait_for_body(port, "/hello") { |body| body == "hello again" }
    ensure
      if pid
        Process.kill("TERM", -pid)
        Process.wait(pid)
      end
    end
  end

  def test_the_dockerfile_runs_in_production
    assert_includes template("base/Dockerfile"), "ENV MONK_ENV=production\n"
  end

  private

  # The body of GET path once the block accepts it, retrying while the
  # server starts or restarts.
  def wait_for_body(port, path, timeout: 30)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + timeout
    loop do
      body = begin
        Net::HTTP.get(URI("http://127.0.0.1:#{port}#{path}"))
      rescue SystemCallError, EOFError, Net::ReadTimeout
        nil
      end
      return body if body && yield(body)

      flunk "GET #{path} never answered as expected (last: #{body.inspect})" if
        Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline

      sleep 0.2
    end
  end

  # bin/server's stderr, with a stand-in `bundle` that records it was
  # called instead of starting kino.
  def server_stderr(dest, args, env = {})
    Dir.mktmpdir do |fake|
      File.write(File.join(fake, "bundle"), "#!/bin/sh\necho started >&2\n")
      File.chmod(0o755, File.join(fake, "bundle"))
      env = { "PATH" => "#{fake}:#{ENV.fetch("PATH")}", "MONK_ENV" => nil }.merge(env)
      _out, err, status = Open3.capture3(env, File.join(dest, "bin/server"), *args, chdir: dest)

      assert status.success?, err
      assert_includes err, "started", "bin/server still starts"
      err.sub("started\n", "")
    end
  end
end
